-- mame-drive.lua: runs the TIKI-100 in MAME by a list of steps.
--
-- Loaded with MAME's -autoboot_script. It replays a list of steps against the
-- emulated machine using MAME's own facilities, so no input goes through
-- Windows: MAME ignores injected keystrokes.
--
-- Steps arrive in the TIKI_MAME_STEPS environment variable, separated by
-- semicolons, and run in order:
--
--   wait:<frames>   let the machine run for N frames (tiki100 is ~50 Hz)
--   until:A:V:N     run until the byte at hex address A is hex V, at most N
--                   frames (logs how long it took; if it timed out, quits)
--   post:<text>     type text via the natural keyboard; "\n" is RETURN,
--                   "\e" is ESC (BRYT)
--   hold:P|p  P|40  hold an ioport field down for N frames, then release it;
--                   the field can also be given by its mask, as in Y12|#02|8
--                   (for keys whose names are not ASCII, such as the arrows)
--   ports           list every ioport tag/field, to find hold targets
--   keys            list every ioport field with its bit mask, one per line
--   bind:<tag>|<f>  report the host key bound to a matrix key
--   clk:<tag>       report a device's clock in Hz
--   snap            write a PNG into the snapshot directory
--   peek:A:N        log N bytes of memory from hex address A
--   poke:A:<hex>    write bytes to memory from hex address A, all in one frame
--   pc, cpu         log the program counter, or all the Z80's registers
--   devs            list every device
--   ay              from now on, log every write to the AY: frame time, register, value
--   reads:A:N       log every read of N bytes from hex address A: time, address
--   writes:A:N      log every write to N bytes from hex address A: time, address, value
--   fdc             from now on, log every command to the floppy controller
--   disk:<drive>|<file>   change the disk in drive 0 or 1; no file = take it out
--   serve:<ask>:<which>:<runs>:<n>:<frames>|<drive>|<source>|<target>
--                   T-COPY with one drive: until the byte at <runs> is n, at most N frames,
--                   put in the disk it asks for and press SPACE (the byte at <ask> is 2; the
--                   word at <which> points to SOURCE or TARGET), press Y (it is 1), or press
--                   A for all errors (it is 3)
--   text:A          log the text at hex address A, up to a 0 byte
--   time            log the emulated time in seconds
--   quit            exit MAME
--
-- A hold step returns immediately, so a following wait runs while the key is
-- still down. That matters for a program that scans the keyboard matrix itself:
-- a natural-keyboard post taps a key for a frame or two only, which it can miss.
--
-- A post step is not considered finished until the keyboard queue has
-- drained, so a following wait measures from the last character actually
-- typed rather than from the moment the text was queued.

local steps = {}
for item in (os.getenv("TIKI_MAME_STEPS") or ""):gmatch("[^;]+") do
    steps[#steps + 1] = item
end

local index = 1
local trace = {}       -- what the taps saw, written to the log at the end
local countdown = 0
local draining = false
local waiting = nil    -- an until step: { addr, value, frames left, frames taken }
local holds = {}
local serving = nil    -- a serve step

local function change_disk(drive, file)
    local found = false
    for tag, image in pairs(manager.machine.images) do
        if tag:match("^:fd1797:" .. drive .. ":") then
            found = true
            if file == "" then image:unload()
            else
                local err = image:load(file)
                if err then return "disk failed: " .. tostring(err) end
            end
        end
    end
    return found and ("disk " .. drive .. "|" .. file) or ("disk failed: no drive " .. drive)
end

local function find_field(tag, name)
    local port = manager.machine.ioport.ports[":" .. tag]
    if not port then
        return nil, "no port :" .. tag
    end
    local field = port.fields[name]
    local mask = name:match("^#(%x+)$")
    if not field and mask then
        for _, f in pairs(port.fields) do
            if f.mask == tonumber(mask, 16) then field = f end
        end
    end
    if not field then
        return nil, "no field " .. name .. " on :" .. tag
    end
    return field
end

local function unescape(text)
    return (text:gsub("\\n", "\n"):gsub("\\t", "\t"):gsub("\\e", "\27"))
end

local function log(message)
    print("[tiki] " .. message)
    -- Start-Process does not capture MAME's stdout, so mirror the trace into a
    -- file that the tests can read back.
    local path = os.getenv("TIKI_MAME_LOG")
    if path then
        local f = io.open(path, "a")
        if f then
            f:write(message .. "\n")
            f:close()
        end
    end
end

local function serve(s)
    -- One frame of a serve step. state: frames since it began to ask, 0 = it does not.
    local space = manager.machine.devices[":z80"].spaces["program"]
    local asks = space:read_u8(s.ask)
    s.left = s.left - 1
    if space:read_u8(s.runs) == s.n then
        log("served"); serving = nil
    elseif s.left <= 0 then
        log("serve timed out"); serving = nil; steps = { "quit" }; s.over = true
    elseif asks == 0 then
        s.state = 0
    else
        s.state = s.state + 1
        if asks == 2 and s.state == 10 then
            local want = string.char(space:read_u8(space:read_u16(s.which)))
            log(change_disk(s.drive, s[want]) .. string.format(" at %.1f", manager.machine.time:as_double()))
        elseif s.state == 30 then
            local field = asks == 2 and find_field("Y1", "#10") or asks == 3 and find_field("Y2", "#08") or find_field("Y5", "#02")
            field:set_value(1)
            holds[#holds + 1] = { field = field, frames = 6 }
        elseif s.state > 200 then
            s.state = 0         -- it asks again
        end
    end
    return s.over
end

local function run_step(step)
    local verb, argument = step:match("^(%a+):?(.*)$")

    if verb == "wait" then
        countdown = tonumber(argument) or 0
    elseif verb == "until" then
        local addr, value, frames = argument:match("^(%x+):(%x+):(%d+)$")
        if addr then
            waiting = { tonumber(addr, 16), tonumber(value, 16), tonumber(frames), 0 }
        else
            log("bad until step: " .. step)
        end
    elseif verb == "post" then
        local text = unescape(argument)
        log("post " .. string.format("%q", text))
        manager.machine.natkeyboard:post(text)
        draining = true
    elseif verb == "snap" then
        log("snapshot")
        manager.machine.video:snapshot()
    elseif verb == "hold" then
        -- hold:<tag>|<field>|<frames> -- press a matrix key and keep it down.
        local tag, name, frames = argument:match("^([^|]+)|([^|]+)|(%d+)$")
        if tag then
            local field, err = find_field(tag, name)
            if field then
                field:set_value(1)
                holds[#holds + 1] = { field = field, frames = tonumber(frames) }
                log(string.format("hold %s/%s for %s", tag, name, frames))
            else
                log("hold failed: " .. tostring(err))
            end
        else
            log("bad hold step: " .. step)
        end
    elseif verb == "pc" then
        local ok, result = pcall(function ()
            return string.format("%04X", manager.machine.devices[":z80"].state["PC"].value)
        end)
        log("pc = " .. tostring(result))
    elseif verb == "ports" then
        local ok, result = pcall(function ()
            local out = {}
            for tag, port in pairs(manager.machine.ioport.ports) do
                for name in pairs(port.fields) do
                    out[#out + 1] = tag .. "/" .. name
                end
            end
            table.sort(out)
            return table.concat(out, " | ")
        end)
        log("ports: " .. tostring(result))
    elseif verb == "cpu" then
        -- Log the Z80's registers, including I and the interrupt mode.
        local ok, result = pcall(function ()
            local out = {}
            local st = manager.machine.devices[":z80"].state
            for _, name in ipairs({ "PC", "SP", "AF", "BC", "DE", "HL", "IX", "IY", "I", "R", "IM", "IFF1", "IFF2" }) do
                if st[name] then
                    out[#out + 1] = string.format("%s=%X", name, st[name].value)
                end
            end
            return table.concat(out, " ")
        end)
        log("cpu: " .. tostring(result))
    elseif verb == "keys" then
        -- One line per ioport field with its mask: the keyboard matrix, as in
        -- src/plat/keys.inc.
        local ok, err = pcall(function ()
            local out = {}
            for tag, port in pairs(manager.machine.ioport.ports) do
                for name, field in pairs(port.fields) do
                    local bound = manager.machine.input:seq_name(field:input_seq("standard"))
                    out[#out + 1] = string.format("key %s %02X %s = %s", tag, field.mask, name, bound)
                end
            end
            table.sort(out)
            for _, line in ipairs(out) do log(line) end
        end)
        if not ok then log("keys failed: " .. tostring(err)) end
    elseif verb == "bind" then
        -- bind:<tag>|<field> -- report the host key currently bound to a
        -- matrix key, so controls can be documented without guessing.
        local tag, name = argument:match("^([^|]+)|(.+)$")
        local field, err = find_field(tag, name)
        if not field then
            log("bind: " .. tostring(err))
        else
            local ok, result = pcall(function ()
                local input = manager.machine.input
                return input:seq_name(field:input_seq("standard"))
            end)
            log("bind: " .. tag .. "/" .. name .. " = " .. tostring(result)
                .. " mask=" .. string.format("0x%02X", field.mask))
        end
    elseif verb == "clk" then
        -- clk:<tag> -- report a device's clock, e.g. to derive AY tone periods.
        local ok, result = pcall(function ()
            local dev = manager.machine.devices[argument]
            if not dev then return "no device " .. argument end
            return tostring(dev.clock)
        end)
        log("clk: " .. argument .. " = " .. tostring(result))
    elseif verb == "devs" then
        local ok, result = pcall(function ()
            local out = {}
            for tag in pairs(manager.machine.devices) do
                out[#out + 1] = tag
            end
            table.sort(out)
            return table.concat(out, " ")
        end)
        log("devs: " .. tostring(result))
    elseif verb == "peek" then
        -- peek:<hexaddr>:<count> -- dump Z80 memory, for inspecting game state
        -- without reading digits from a picture.
        local addr, count = argument:match("^(%x+):(%d+)$")
        if addr then
            local base = tonumber(addr, 16)
            local ok, result = pcall(function ()
                local space = manager.machine.devices[":z80"].spaces["program"]
                local out = {}
                for i = 0, tonumber(count) - 1 do
                    out[#out + 1] = string.format("%02X", space:read_u8(base + i))
                end
                return table.concat(out, " ")
            end)
            if ok then
                log(string.format("peek %04X = %s", base, result))
            else
                log("peek failed: " .. tostring(result))
            end
        else
            log("bad peek step: " .. step)
        end
    elseif verb == "poke" then
        -- poke:<hexaddr>:<hexbytes> -- write bytes of Z80 memory (two hex
        -- digits each, all in the same frame), to set up a state for a test.
        local addr, value = argument:match("^(%x+):(%x+)$")
        if addr and #value % 2 == 0 then
            local ok, result = pcall(function ()
                local space = manager.machine.devices[":z80"].spaces["program"]
                local base = tonumber(addr, 16)
                for i = 0, #value / 2 - 1 do
                    space:write_u8(base + i, tonumber(value:sub(2 * i + 1, 2 * i + 2), 16))
                end
            end)
            log(ok and string.format("poke %s = %s", addr, value)
                or ("poke failed: " .. tostring(result)))
        else
            log("bad poke step: " .. step)
        end
    elseif verb == "ay" then
        local io, reg = manager.machine.devices[":z80"].spaces["io"], 0
        tiki_ay = io:install_write_tap(0, io.address_mask, "ay", function (port, value)
            if port & 0xFE ~= 0x16 then return end      -- (OUT puts A in the address, too)
            if port & 1 == 0 then reg = value
            else trace[#trace + 1] = string.format("ay %.4f %d %d", manager.machine.time:as_double(), reg, value) end
        end)
        log("ay on")
    elseif verb == "reads" then
        local addr, count = argument:match("^(%x+):(%d+)$")
        local first = tonumber(addr, 16)
        tiki_reads = manager.machine.devices[":z80"].spaces["program"]:install_read_tap(first, first + tonumber(count) - 1, "reads", function (a)
            trace[#trace + 1] = string.format("read %.4f %04X", manager.machine.time:as_double(), a)
        end)
        log("reads on")
    elseif verb == "writes" then
        local addr, count = argument:match("^(%x+):(%d+)$")
        local first = tonumber(addr, 16)
        tiki_writes = manager.machine.devices[":z80"].spaces["program"]:install_write_tap(first, first + tonumber(count) - 1, "writes", function (a, value)
            trace[#trace + 1] = string.format("write %.4f %04X %02X", manager.machine.time:as_double(), a, value)
        end)
        log("writes on")
    elseif verb == "fdc" then
        local z80 = manager.machine.devices[":z80"]
        tiki_fdc = z80.spaces["io"]:install_write_tap(0, z80.spaces["io"].address_mask, "fdc", function (port, value)
            if port & 0xFF == 0x10 then
                trace[#trace + 1] = string.format("fdc %.4f %02X", manager.machine.time:as_double(), value)
            end
        end)
        log("fdc on")
    elseif verb == "disk" then
        log(change_disk(argument:match("^(%d)|(.*)$")))
    elseif verb == "serve" then
        local ask, which, runs, n, frames, drive, source, target =
            argument:match("^(%x+):(%x+):(%x+):(%d+):(%d+)|(%d)|(.*)|(.*)$")
        serving = { ask = tonumber(ask, 16), which = tonumber(which, 16), runs = tonumber(runs, 16), n = tonumber(n),
            left = tonumber(frames), drive = drive, S = source, T = target, state = 0 }
    elseif verb == "text" then
        local space, out = manager.machine.devices[":z80"].spaces["program"], {}
        for a = tonumber(argument, 16), 0xFFFF do
            local b = space:read_u8(a)
            if b == 0 then break end
            if b ~= 13 then out[#out + 1] = string.char(b) end
        end
        log("text <<" .. table.concat(out) .. ">>")
    elseif verb == "time" then
        log(string.format("time %.3f", manager.machine.time:as_double()))
    elseif verb == "quit" then
        if #trace > 0 then log(table.concat(trace, "\n")) end
        log("exit")
        manager.machine:exit()
    else
        log("unknown step: " .. step)
    end
end

-- The notifier subscription must stay referenced: MAME cancels the callback
-- when the returned token is garbage-collected, so this global is load-bearing
-- rather than decorative.
tiki_subscription = emu.add_machine_frame_notifier(function ()
    -- Release expired holds first, so a key held for N frames is down for
    -- exactly the N frames that follow the hold step.
    for i = #holds, 1, -1 do
        local entry = holds[i]
        entry.frames = entry.frames - 1
        if entry.frames <= 0 then
            entry.field:set_value(0)
            table.remove(holds, i)
        end
    end

    if index > #steps then
        return
    end

    -- Hold here until the natural keyboard has typed everything queued by the
    -- previous post step.
    if draining then
        if manager.machine.natkeyboard.is_posting then
            return
        end
        draining = false
    end

    if countdown > 0 then
        countdown = countdown - 1
        return
    end

    if serving then
        if serve(serving) then index = 1 end
        return
    end

    if waiting then
        local space = manager.machine.devices[":z80"].spaces["program"]
        if space:read_u8(waiting[1]) == waiting[2] then
            log(string.format("until %04X = %02X after %d frames", waiting[1], waiting[2], waiting[4]))
            waiting = nil
        elseif waiting[3] <= 0 then
            log(string.format("until %04X = %02X timed out", waiting[1], waiting[2]))
            waiting = nil
            index = #steps          -- nothing after it can work: go to the last step, quit
        else
            waiting[3] = waiting[3] - 1
            waiting[4] = waiting[4] + 1
            return
        end
    end

    local step = steps[index]
    index = index + 1
    run_step(step)
end)

log(#steps .. " steps queued")
