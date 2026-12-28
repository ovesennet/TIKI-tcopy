"""run.py - tests T-COPY's work on disks in MAME. Run build.ps1 first.
   python tests/copy/run.py [part of a test's name]
Each test puts disks in the drives, works the keyboard, and compares the disks sector for
sector, and the screen pixel for pixel, with what they should be."""
import importlib.util, os, random, re, shutil, subprocess, sys, zipfile
from concurrent.futures import ThreadPoolExecutor
ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
def load(name):
    spec = importlib.util.spec_from_file_location(name + "_run", os.path.join(ROOT, "tests", name, "run.py"))
    m = importlib.util.module_from_spec(spec); spec.loader.exec_module(m); return m
disk, screen = load("disk"), load("screen")
flux, content, flux_of, key, poke, SEE, SYM = disk.flux, disk.content, disk.flux_of, screen.key, screen.poke, screen.SEE, screen.SYM
OUT = os.path.join(ROOT, "build", "test-copy")
QD, DD, SS = "525qd", "525dd", "525ssdd"
ENDED = "until:%X:%02X:%d"
def ended(n=1, seconds=280): return [ENDED % (SYM["t_runs"], n, seconds * 50), "time", "wait:10"] + SEE
ASKED = [ENDED % (SYM["t_asking"], 1, 1500), "wait:5"]

def tcopy(name, steps, a=None, b=None, drives=(QD, QD), protect=(), command="tcopy", system=None, seconds=320, more=()):
    """Runs T-COPY from the system disk, puts in the disks (bytes = a .dsk, a dict = flux,
    "" = none, a = None leaves the system disk), and does the steps. more = disks for drive
    A: that are put in later: {0}, {1} in the steps are their files. Returns the states that
    were asked for, all the files, and the logged times."""
    d = os.path.join(OUT, name)
    if os.path.isdir(d):
        for f in os.listdir(d):
            if os.path.isfile(os.path.join(d, f)): os.chmod(os.path.join(d, f), 0o666)
        shutil.rmtree(d)
    os.makedirs(d); first = os.path.join(d, "system" + ((".mfi" if drives[0] == QD else ".imd") if isinstance(system, dict) else os.path.splitext(system or ".dsk")[1] or ".dsk"))
    if isinstance(system, dict): flux.write(first, system, 84) if drives[0] == QD else flux.write_imd(first, system)
    else: shutil.copy(system or os.path.join(ROOT, "build", "test.dsk"), first)
    files = []
    for i, x in enumerate((a, b, *more)):
        path, base = first if x is None and i == 0 else None, os.path.join(d, "abcdefg"[i])
        if isinstance(x, bytes): path = base + ".dsk"; open(path, "wb").write(x)
        elif isinstance(x, dict) and drives[i % 2 * (i < 2)] != QD: path = base + ".imd"; flux.write_imd(path, x)
        elif isinstance(x, dict): path = base + ".mfi"; flux.write(path, x, 84)
        if i in protect: os.chmod(path, 0o444)
        files.append(path)
    log = os.path.join(d, "log.txt")
    run = [] if command is None else ["until:CC06:C3:900", "wait:150", f"post:{command}\\n", "until:%X:01:900" % SYM["t_ready"], "wait:10"]    # (None = as the TIKI starts)
    if a is not None: run.append("disk:0|" + (files[0] or ""))
    run += ["wait:20"] + [re.sub(r"\{(\d)\}", lambda m: files[2 + int(m[1])], x) for x in steps] + ["quit"]
    env = dict(os.environ, TIKI_MAME_LOG=log, TIKI_MAME_STEPS=";".join(run))
    p = subprocess.Popen([disk.MAME, "tiki100", "-rompath", os.path.join(ROOT, "roms"), "-flop1", first, *(["-flop2", files[1]] if files[1] else []),
        "-slot1", "", "-slot2", "", "-fd1797:0", drives[0], "-fd1797:1", drives[1], "-skip_gameinfo", "-video", "none",
        "-keyboardprovider", "none", "-mouseprovider", "none", "-snapshot_directory", d, "-seconds_to_run", str(seconds),
        "-nothrottle", "-sound", "none", "-autoboot_script", os.path.join(ROOT, "tools", "mame-drive.lua")], env=env, cwd=os.path.dirname(disk.MAME),
        stdout=open(os.path.join(d, "out.txt"), "w"), stderr=subprocess.STDOUT)
    try: p.wait(400)
    except subprocess.TimeoutExpired: p.kill(); raise RuntimeError("MAME did not finish")
    text = open(log, encoding="latin-1").read()
    if "timed out" in text or "disk failed" in text or "exit" not in text: raise RuntimeError("see " + log)
    return screen.parse(text, d)[0], files, [float(x.replace(",", ".")) for x in re.findall(r"^time ([\d.,]+)", text, re.M)]

TESTS = {}
CHOICE = [ENDED % (SYM["t_asking"], 3, 6000), "wait:5"]        # an error: R, S or A
NEXT = [ENDED % (SYM["t_asking"], 0, 100)]                     # (the answer has been taken)
def test(f): TESTS[f.__name__] = f; return f
def need(ok, *what):
    if not ok: raise AssertionError(" ".join(map(str, what)))

DONE, PART, ERRORS = "DONE. NO ERRORS.", "THIS PART IS DONE. NO ERRORS.", "DONE, WITH ERRORS. L = LIST THEM"
SPACED = "DONE. 40-TRACK DISK IN 80-TRACK DRIVE"
def cells(kb, bad={}, sides=None, tracks=None):
    n, t = flux.FORMATS[kb][:2]
    return tuple("".join(" " if s >= (sides or n) or x not in (tracks or range(t)) else str(bad.get((x, s), 0)) for x in range(80)) for s in (0, 1))
def check(shot, kb, status, col="grey", clock=None, off=.05, errors_at=None, **want):
    """The state, the picture, and the clock against the emulated time."""
    v, snap = shot
    want = dict(dict(cells=cells(kb), sides=flux.FORMATS[kb][0], end_track=flux.FORMATS[kb][1] - 1, errors=0), **want) if kb else want
    need(v["status"] == status, repr(v["status"]), "not", repr(status))
    for k, x in want.items(): need(v[k] == x, k, "is", v[k], "not", x)
    screen.compare(v, snap, disk=f"{kb} KB" if kb else "DISK NOT READ", col=col, errors_at=errors_at)
    if clock:
        m, s = map(int, v["time"].split(":")); need(abs(m * 60 + s - clock) <= 1.5 + clock * off, "TIME is", v["time"], "after", round(clock, 1), "s")
def same(path, kb, image, spacing=1, **k):
    wrong = disk.same(path, kb, image, spacing, **k); need(not wrong, wrong)

# -- COPY ---------------------------------------------------------------------
GO = key("g")
YES = ASKED + ["time"] + key("y")
def copies(name, kb, a, b, drives, spacing=1, ask=False, status=None):
    (shot,), files, t = tcopy(name, ["time"] + GO + (YES if ask else []) + ended(), a, b, drives)
    check(shot, kb, status or (SPACED if spacing == 2 else DONE), clock=t[-1] - t[-2] if ask else None)
    same(files[1], kb, content(kb), spacing); return shot[0]["time"]
def copier(name, *a, **k): TESTS["copy_" + name] = lambda: copies("copy_" + name, a[0], *[x() if callable(x) else x for x in a[1:]], **k)
empty = lambda kb: b"\xE5" * len(content(kb))
copier("90", 90, lambda: flux_of(90), lambda: content(90, 3), (DD, DD), ask=True)
copier("90_doublestep", 90, lambda: flux_of(90), dict, (DD, QD), spacing=2)
copier("200", 200, lambda: content(200), lambda: content(200, 3), (DD, DD), ask=True)
copier("200_oneside", 200, lambda: content(200), lambda: content(200, 3), (DD, SS), ask=True)
copier("400", 400, lambda: content(400), lambda: content(400, 3), (DD, DD), ask=True)
copier("400_doublestep", 400, lambda: content(400), dict, (DD, QD), spacing=2)
copier("400_from_doublestep", 400, lambda: flux_of(400, spacing=2), lambda: empty(400), (QD, DD))
copier("800", 800, lambda: content(800), lambda: content(800, 3), (QD, QD), ask=True)
copier("200_over_400", 200, lambda: content(200), lambda: flux.make(400, content(400, 2)), (DD, QD), spacing=2, ask=True)

@test
def copy_b_to_a():                  # the drives change places, and a second copy with R
    (x, y), f, _ = tcopy("copy_b_to_a", key("s", "t") + GO + ended() + key("r") + YES + ended(2), empty(200), content(200), (DD, DD))
    for s in (x, y): check(s, 200, DONE, source=1, target=0)
    same(f[0], 200, content(200)); same(f[1], 200, content(200))
@test
def copy_batches():                 # the drives are changed only when memory is full: 8 tracks at a time, and once for the target's first look
    a = random.Random(7).randbytes(400 * 1024)
    (shot,), f, _ = tcopy("copy_batches", ["writes:FFC8:1"] + GO + ended(), a, empty(400), (DD, DD))
    check(shot, 400, DONE); need(open(f[1], "rb").read() == a, "the copy differs")
    drive = [int(x, 16) & 3 for x in re.findall(r"^write \S+ FFC8 (..)", open(os.path.join(OUT, "copy_batches", "log.txt"), encoding="latin-1").read(), re.M)]
    n = sum(x == 1 and y == 2 for x, y in zip(drive, drive[1:])); need(n == 11, "the target was selected", n, "times"); return f"{n} times"
@test
def copy_no_verify():
    (shot,), f, t = tcopy("copy_no_verify", key("v") + GO + YES + ended(), content(400), content(400, 3), (DD, DD))
    check(shot, 400, DONE, clock=t[-1] - t[-2], verify=0); same(f[1], 400, content(400)); return shot[0]["time"]
@test
def copy_errors():                  # the target gets all that can be read, E5 for the rest
    steps = GO + CHOICE + SEE + key("a") + ended() + key("l") + ["wait:30"] + SEE + key("l") + ["wait:30"] + SEE
    (ask, end, listed, grid), f, _ = tcopy("copy_errors", steps, flux_of(400, change=disk.break_up), {})
    check(ask, 400, choice("A", 6, 5), "grey", cells=ask[0]["cells"]); need(ask[0]["cells"][0][5] == "6", ask[0])
    for x in (end, grid): check(x, 400, ERRORS, "red", cells=cells(400, BAD), errors=7, on_target=set())
    check(listed, 400, "L = BACK TO THE GRID", errors_at=screen.bad_tracks(end[0]), cells=cells(400, BAD), errors=7)
    same(f[1], 400, broken_up(), 2)
BAD = {(5, 0): 6, (6, 1): 1, (7, 0): 2, (8, 1): 4, (9, 0): 3, (10, 1): 5, (39, 1): 6}
def choice(drive, n, track): return f"{drive}: ERROR {n} IN {track:02d}. R=RETRY S=SKIP A=ALL"
@test
def choice_skip():                  # each one by itself
    steps = GO + sum([CHOICE + SEE + key("s") + NEXT for _ in BAD], []) + ended()
    shots, f, _ = tcopy("choice_skip", steps, flux_of(400, change=disk.break_up), {}, seconds=500)
    for (v, snap), ((t, s), n) in zip(shots, BAD.items()):
        text = choice("A", n, t)
        need(v["status"] == text, v["status"], "not", text); screen.compare(v, snap, disk="400 KB", col="grey")
    check(shots[-1], 400, ERRORS, "red", cells=cells(400, BAD), errors=7); same(f[1], 400, broken_up(), 2)
@test
def choice_retry():                 # again with the same disk, and then with a good one: no errors are left. TIME waits meanwhile
    steps = ["time"] + GO + ["until:%X:72:2000" % SYM["cells"], "time"] + CHOICE + ["time"] + key("r") + NEXT + CHOICE + SEE + ["disk:0|{0}", "time", "wait:1500", "time"] + key("r") + ended()
    (ask, end), f, t = tcopy("choice_retry", steps, flux_of(400, change=lambda t, s, x: disk.break_up(t, s, x) if t < 6 else x), {}, more=[flux.make(400, content(400))], drives=(QD, QD))
    check(ask, 400, choice("A", 6, 5), "grey", cells=ask[0]["cells"]); check(end, 400, SPACED, clock=t[-1] - t[1] - (t[-2] - t[-3])); same(f[1], 400, content(400), 2)
@test
def choice_stop():
    (shot,), f, _ = tcopy("choice_stop", GO + CHOICE + key("bryt") + ended(), flux_of(400, change=disk.break_up), {})
    check(shot, 400, "STOPPED. THE DISK IN B: IS NOT DONE.", cells=("0" * 4 + " " * 76,) * 2)
def broken_up():
    image = bytearray(content(400))
    def lost(t, s, *n):
        for i in n: at = ((t * 2 + s) * 10 + i - 1) * 512; image[at:at + 512] = b"\xE5" * 512
    lost(6, 1, 7); lost(7, 0, *range(1, 11)); lost(8, 1, 1); lost(9, 0, 10); lost(10, 1, *range(1, 11)); return bytes(image)
@test
def copy_damaged():                 # part of a track on the target cannot be written
    steps = GO + CHOICE + SEE + key("r") + NEXT + CHOICE + key("s") + ended() + key("l") + ["wait:30"] + SEE
    (ask, shot, listed), f, _ = tcopy("copy_damaged", steps, content(200), {(24, 0): ("damaged", .3, .4)}, (DD, QD))
    v = shot[0]; bad = v["cells"][0][12]; need(bad in "12345678", v); check(ask, 200, choice("B", bad, 12), "grey", cells=ask[0]["cells"])
    check(shot, 200, ERRORS, "red", cells=cells(200, {(12, 0): int(bad)}), errors=1, on_target={(12, 0)})
    check(listed, 200, "L = BACK TO THE GRID", errors_at=[(12, 0, True, int(bad))], errors=1, cells=v["cells"]); same(f[1], 200, content(200), 2, skip=[(24, 0)]); return bad + " in the grid"
@test
def copy_differs():                 # what is read back is not what was in memory, three times
    steps = GO + sum([busy(4, "v") + ["wait:1", poke_track(i)] + busy(4, "w") * (i < 2) for i in range(3)], []) + CHOICE + SEE + key("s") + ended()
    (ask, shot), _, _ = tcopy("copy_differs", steps, content(200), {}, (DD, QD))
    check(ask, 200, choice("B", 8, 4), "grey", cells=ask[0]["cells"]); check(shot, 200, ERRORS, "red", cells=cells(200, {(4, 0): 8}), errors=1, on_target={(4, 0)})
@test
def copy_rewrites():                # only once: the track is written again, and nobody is asked
    (shot,), f, _ = tcopy("copy_rewrites", GO + busy(4, "v") + ["wait:1", poke_track(0)] + busy(4, "w") + ended(), content(200), {}, (DD, QD))
    check(shot, 200, SPACED); image = bytearray(content(200)); image[4 * 5120:5 * 5120] = bytes(5120); same(f[1], 200, bytes(image), 2)
busy = lambda t, x: ["until:%X:%02X:2000" % (SYM["cells"] + t, ord(x))]
HELD = (SYM["__disk_data_tail"] + 255 & 0xFF00) + 36 * 512      # track 4 in memory: 36 sectors come before it, as four on track 2 are empty
poke_track = lambda x: "poke:%X:" % HELD + "%02X" % x * 5120  # (all of it: some sectors have been compared already. Not at once: while the cell is drawn it would hit video RAM)
@test
def copy_part():                    # START and END by hand: the other tracks are left alone
    steps = key("right") + key(*["up"] * 3) + key("right") + key(*["down"] * 33) + GO + ended()
    (shot,), f, _ = tcopy("copy_part", steps, content(400), {}, (DD, QD))
    check(shot, 400, PART, cells=cells(400, tracks=range(3, 7)), start_track=3, end_track=6)
    want, got = flux.make(400, content(400), 2), flux.read(f[1])
    for (c, h), secs in got.items():
        if c // 2 in range(3, 7) and c % 2 == 0: need(all(secs[s["n"]][3:] == (s["data"], True) for s in want[c, h][1]), "cylinder", c)
        else: need(not secs, "something is on cylinder", c)
@test
def copy_one_side():                # SIDE ONE by hand
    (shot,), f, _ = tcopy("copy_one_side", key("right", "right", "right", "up") + GO + ended(), content(400), {}, (DD, QD))
    check(shot, 400, PART, sides=1, cells=cells(400, sides=1))
    got = flux.read(f[1]); need(len(got[0, 0]) == 10 and not any(x for (_, h), x in got.items() if h), "side 1 is not blank")
@test
def copy_old_side():                # 200 KB with old headers on side 1: found, and overruled by hand
    d = flux_of(200); d.update({k: v for k, v in flux.make(400, content(400, 2)).items() if k[1] == 1}); disk.with_files(d)
    auto, hand = tcopy("copy_old_side", GO + ended() + key("right", "right", "right", "up", "g") + YES + ended(2), d, {}, (QD, QD))[0]
    check(auto, 200, SPACED); check(hand, 400, SPACED)
@test
def copy_system():                  # a copy of the start disk starts
    f = tcopy("copy_system", GO + ended(), None, empty(400), (DD, DD))[1]
    need(open(f[0], "rb").read() == open(f[1], "rb").read(), "the copy differs")
    (shot,), _, _ = tcopy("copy_system2", SEE, system=f[1]); check(shot, None, screen.READY)

# -- STOP and the question ----------------------------------------------------
def stop(name, hold, **k):
    steps = GO + ["until:%X:30:4000" % (SYM["cells"] + 6), "wait:%d" % hold, "time"] + key("bryt", **k) + ended()
    (shot,), f, t = tcopy(name, steps, content(400), {}, (DD, QD))
    v = shot[0]; n = sum(x.count("0") for x in v["cells"]); need(13 <= n <= 15 and not re.search("[a-z]", "".join(v["cells"])), v)
    check(shot, 400, "STOPPED. THE DISK IN B: IS NOT DONE.", cells=v["cells"]); return f"{t[-1] - t[-2]:.1f} s"
for i, wait in enumerate((1, 12, 22, 35, 48)): TESTS[f"stop_{i}"] = lambda i=i, wait=wait: stop(f"stop_{i}", wait, frames=25)
def kept(name, k):
    (shot,), f, _ = tcopy(name, GO + ASKED + SEE[:0] + key(k) + ended(), content(200), content(200, 3), (DD, DD))
    check(shot, 200, "STOPPED. NOTHING IS WRITTEN.", cells=(" " * 80,) * 2); need(open(f[1], "rb").read() == content(200, 3), "B: has changed")
TESTS["ask_no"] = lambda: kept("ask_no", "n"); TESTS["ask_bryt"] = lambda: kept("ask_bryt", "bryt")
@test
def ask_text():
    (shot, _), _, _ = tcopy("ask_text", GO + ASKED + SEE + key("n") + ended(), content(200), content(200, 3), (DD, DD))
    check(shot, 200, "B: IS NOT EMPTY. ERASE IT?  Y / N", cells=(" " * 80,) * 2)

# -- FORMAT -------------------------------------------------------------------
def formats(name, kb, b, drive=QD, spacing=1, ask=False, extra=(), **want):
    steps = key("space", "space", "left", *{90: ["up"] * 2, 200: ["down"], 400: [], 800: ["up"]}[kb]) + list(extra) + GO + (YES if ask else []) + ended()
    (shot,), f, t = tcopy(name, steps, None, b, (QD, drive))
    check(shot, kb, SPACED if spacing == 2 else DONE, clock=t[-1] - t[-2] if ask else None, mode=2, **want); same(f[1], kb, empty(kb), spacing); return shot[0]["time"]
def formatter(name, *a, **k): TESTS["format_" + name] = lambda: formats("format_" + name, *[x() if callable(x) else x for x in a], **k)
formatter("90", 90, lambda: content(90, 3), drive=DD, ask=True)
formatter("90_doublestep", 90, dict, spacing=2)
formatter("200", 200, lambda: content(200, 3), drive=SS, ask=True)
formatter("400", 400, lambda: content(400, 3), drive=DD, ask=True)
formatter("400_no_verify", 400, dict, spacing=2, extra=key("v"), verify=0)
formatter("800", 800, lambda: content(800, 3), ask=True)

@test
def format_damaged():               # a bad track on the disk to format
    (shot,), _, _ = tcopy("format_damaged", key("space", "space", "left", "down") + GO + CHOICE + key("s") + ended(), None, {(24, 0): ("damaged", .3, .4)})
    v = shot[0]; bad = int(v["cells"][0][12]); check(shot, 200, ERRORS, "red", mode=2, cells=cells(200, {(12, 0): bad}), errors=1, on_target={(12, 0)})

# -- The FORMAT command --------------------------------------------------------
AGAIN = {0: "DONE. NO ERRORS. REPEAT?  Y / N", 1: "DONE, WITH ERRORS. REPEAT?  Y / N"}
FINISHED = [ENDED % (SYM["t_asking"], 0, 300), ENDED % (SYM["t_asking"], 1, 280 * 50), "time", "wait:10"] + SEE       # it asks if there is one more
CHOSEN = {90: ["left", "left"], 200: ["left"], 400: [], 800: ["right"]}
def command(name, kb, b, drive=QD, spacing=1, ask=False, extra=(), **want):
    steps = key("f", "b", *CHOSEN[kb]) + list(extra) + GO + (YES if ask else []) + FINISHED + key("n") + ended()
    (question, end), f, t = tcopy(name, steps, None, b, (QD, drive))
    check(question, kb, AGAIN[0], clock=t[1] - t[0] if ask else None, mode=2, start_track=0, **want)
    last = SPACED if spacing == 2 else screen.READY; check(end, kb, last, mode=0, start_track=0, **want); same(f[1], kb, empty(kb), spacing); return question[0]["time"]
def commander(name, *a, **k): TESTS["command_" + name] = lambda: command("command_" + name, *[x() if callable(x) else x for x in a], **k)
commander("90", 90, lambda: content(90, 3), drive=DD, ask=True)
commander("200", 200, lambda: content(200, 3), drive=SS, ask=True)
commander("400", 400, lambda: content(400, 3), drive=DD, ask=True)
commander("800", 800, lambda: content(800, 3), ask=True)
commander("200_no_verify", 200, dict, spacing=2, extra=key("down", "right"), verify=0)
@test
def command_whole_disk():           # START, END and SIDE that were set by hand do not count
    steps = key("right", "up", "up", "right", "down", "right", "up", "f", "b") + GO + YES + FINISHED + key("n") + ended()
    (question, end), f, _ = tcopy("command_whole_disk", steps, None, content(400, 3), (QD, DD))
    check(end, 400, screen.READY, mode=0, start_track=0); same(f[1], 400, empty(400))
@test
def command_repeat():               # another disk in A:, with BRYT at the end, and then a copy to it
    again = ["disk:0|{0}", "wait:20"] + key("y") + ASKED + SEE + key("y") + FINISHED + ["disk:0|{1}", "wait:20"] + key("bryt") + ended() + key("t") + GO + ended(2)
    first = key("f", "a", "left") + GO + YES + FINISHED
    (one, erase, two, end, copy), f, _ = tcopy("command_repeat", first + again, content(200, 3), empty(200), (DD, DD), more=(content(200, 4), content(200)))
    check(one, 200, AGAIN[0], "grey", mode=2, target=0); check(erase, 200, "A: IS NOT EMPTY. ERASE IT?  Y / N", "grey", mode=2, target=0, cells=(" " * 80,) * 2, time="00:00")
    check(two, 200, AGAIN[0], "grey", mode=2, target=0); check(end, 200, screen.READY, mode=0, target=0); check(copy, 200, DONE, mode=0)
    for x in (f[0], f[2]): same(x, 200, empty(200))
    same(f[1], 200, content(200)); same(f[3], 200, content(200))
@test
def command_damaged():              # a bad track: the question says so, and the list can be shown afterwards
    steps = key("f", "b", "left") + GO + CHOICE + key("s") + FINISHED + key("n") + ended() + key("l") + ["wait:30"] + SEE
    (question, end, listed), _, _ = tcopy("command_damaged", steps, None, {(24, 0): ("damaged", .3, .4)})
    bad = int(question[0]["cells"][0][12]); want = dict(cells=cells(200, {(12, 0): bad}), errors=1, on_target={(12, 0)})
    check(question, 200, AGAIN[1], "red", mode=2, **want); check(end, 200, ERRORS, "red", mode=0, **want)
    check(listed, 200, "L = BACK TO THE GRID", errors_at=[(12, 0, True, bad)], **want)
def page_again(shot, status, disk, col="grey", **want):
    v, snap = shot; need(v["status"] == status, v["status"], "not", status); screen.need(v, mode=2, **want); screen.compare(v, snap, disk=disk, col=col, format=1)
@test
def command_forty():                # what cannot be done: the page is back, and another size can be chosen
    steps = key("f", "b", "right") + GO + ended() + key("left") + ["wait:20"] + SEE + GO + YES + FINISHED + key("n") + ended(2)
    (no, page, question, end), f, _ = tcopy("command_forty", steps, None, content(400, 3), (QD, DD))
    page_again(no, "DRIVE B: HAS ONLY 40 TRACKS", "DISK NOT READ", "red", format_size=3); page_again(page, screen.OPTIONS, "DISK NOT READ", format_size=2)
    check(question, 400, AGAIN[0], "grey", mode=2); check(end, 400, screen.READY, mode=0); same(f[1], 400, empty(400))
@test
def command_one_head():
    (no,), _, _ = tcopy("command_one_head", key("f", "b") + GO + ended(), None, empty(200), (QD, SS)); page_again(no, "DRIVE B: HAS ONLY ONE SIDE", "400 KB", "red")
@test
def command_kept():                 # N to the first question: nothing is written, and BRYT goes back to the empty grid
    (no, back), f, _ = tcopy("command_kept", key("f", "b", "left") + GO + ASKED + key("n") + ended() + key("bryt") + ["wait:40"] + SEE, None, content(200, 3), (QD, DD))
    page_again(no, "STOPPED. NOTHING IS WRITTEN.", "DISK NOT READ"); check(back, None, screen.READY, **dict(screen.DEFAULT, format_size=1)); need(open(f[1], "rb").read() == content(200, 3), "B: has changed")
@test
def command_stopped():
    steps = key("f", "b", "left") + GO + YES + ["until:%X:30:4000" % (SYM["cells"] + 6)] + key("bryt", frames=30) + ended() + key("bryt") + ["wait:40"] + SEE
    (no, back), _, _ = tcopy("command_stopped", steps, None, content(200, 3), (QD, DD)); page_again(no, "STOPPED. THE DISK IN B: IS NOT DONE.", "200 KB")
    n = back[0]["cells"][0].count("0"); need(7 <= n < 12, n); check(back, 200, screen.READY, mode=0, cells=("0" * n + " " * (80 - n), " " * 80))
@test
def command_no_disk():              # SPACE when there is one
    steps = key("f", "a", "left") + ["disk:0|", "wait:20"] + GO + [ENDED % (SYM["t_asking"], 2, 1500), "wait:5"] + SEE + ["disk:0|{0}", "wait:20"] + key("space") + YES + FINISHED + key("n") + ended()
    (none, question, end), f, _ = tcopy("command_no_disk", steps, None, None, (DD, DD), more=[content(200, 3)])
    need(none[0]["status"] == "NO DISK IN A: + SPACE", none[0]); check(end, 200, screen.READY, mode=0, target=0); same(f[2], 200, empty(200))
@test
def command_facts():                # the room that the page promises is what disk info finds
    for kb, fact in zip((90, 200, 400, 800), screen.S.FORMAT_FACTS):
        n, t, secs = flux.FORMATS[kb][:3]; known = facts(empty(kb)); need(fact[:2] == (str(n), str(t)) and fact[2].startswith(str(secs)) and fact[4] == known[6] and known[2:4] == list(fact[:2]), kb, fact, known)

# -- CHECK --------------------------------------------------------------------
CHECK = key("space", "space", "space")
@test
def check_ok():
    (shot,), f, _ = tcopy("check_ok", CHECK + key("s") + GO + ended(), None, content(800))
    check(shot, 800, DONE, mode=3, source=1); need(open(f[1], "rb").read() == content(800), "it has changed"); return shot[0]["time"]
@test
def check_errors():
    d = flux_of(400, change=disk.break_up)
    (shot,), _, t = tcopy("check_errors", CHECK + key("s") + GO + ["until:%X:30:2000" % SYM["cells"], "time"] + ended(), None, d)
    check(shot, 400, ERRORS, "red", clock=t[-1] - t[-2], off=.09, mode=3, source=1, cells=cells(400, BAD), errors=7)

@test
def quits_after():                  # Q after a run: TIKO starts from A:, and lists it
    steps = CHECK + [poke("start_track", 38), poke("end_hand", 1)] + GO + ended() + ["poke:CC06:00"] + key("q") + ["until:CC06:C3:900", "wait:200", "post:dir\\n", "wait:250", "snap"]
    tcopy("quits_after", steps); return "look at build/test-copy/quits_after/tiki100/0001.png"

# -- COPY with one drive ------------------------------------------------------
def serve(drive=0, n=1, seconds=600): return ["serve:%X:%X:%X:%d:%d|%d|{0}|{1}" % (SYM["t_asking"], SYM["msg_which"], SYM["t_runs"], n, seconds * 50, drive), "wait:10"] + SEE
def changes(name): return open(os.path.join(OUT, name, "log.txt"), encoding="latin-1").read().count("\ndisk ")
def swaps(name, kb, a, b, drive=QD, spacing=1, status=None, most=None, image=None, col="grey", **want):
    """One copy from start to end, with the disks changed as it asks for them."""
    (shot,), f, _ = tcopy(name, key("t") + GO + serve(), None, None, (drive, QD), more=(a, b), seconds=700)
    check(shot, kb, status or (SPACED if spacing == 2 else DONE), col, target=0, **want)
    same(f[3], kb, image or content(kb), spacing); n = changes(name); need(most is None or n <= most, n, "disk changes")
    return f"{shot[0]['time']}, {n} disks put in"
def swapper(name, *a, **k): TESTS["swap_" + name] = lambda: swaps("swap_" + name, a[0], *[x() if callable(x) else x for x in a[1:]], **k)
def filled(kb, part):               # only the first part of the disk is in use
    d = content(kb); n = int(len(d) * part) // 5120 * 5120; return d[:n] + b"\xE5" * (len(d) - n)
swapper("90", 90, lambda: flux_of(90), lambda: content(90, 3), drive=DD, most=4)
swapper("200", 200, lambda: content(200), lambda: content(200, 3), drive=DD, most=8)
swapper("400", 400, lambda: content(400), lambda: empty(400), drive=DD, most=16)
swapper("400_doublestep", 400, lambda: flux_of(400, spacing=2), dict, spacing=2, most=16)
swapper("800", 800, lambda: content(800), lambda: empty(800), most=30)
swapper("800_half", 800, lambda: filled(800, .5), lambda: content(800, 3), image=filled(800, .5), most=16)
swapper("400_mostly_empty", 400, lambda: filled(400, .25), lambda: empty(400), drive=DD, image=filled(400, .25), most=6)

def put(i, then=2):                 # puts in more[i], or nothing, or leaves what is there; and what it asks for next
    change = [] if i is None else ["disk:0|" + ("" if i == "" else "{%d}" % i), "wait:20"]
    return change + [f"hold:{screen.KEYS['space']}|6", "wait:4"] + asked(then)
def asked(then=2): return [ENDED % (SYM["t_asking"], 0, 100), ENDED % (SYM["t_asking"], then, 60 * 50), "wait:5"]
FIRST = key("t", "g")[:-1] + [ENDED % (SYM["t_asking"], 2, 300), "wait:15"]
def prompts(shots, *want, kb=200):
    for (v, snap), text in zip(shots, want, strict=True):
        need(v["status"] == text, repr(v["status"]), "not", repr(text))
        screen.compare(v, snap, disk=f"{kb} KB" if v["cells"][0].strip() or "SOURCE DISK" not in text else "DISK NOT READ",
                       col="grey" if text.startswith("PUT") or "EMPTY" in text else "red")
WRONG = "WRONG DISK. PUT %s IN A: + SPACE"
SRC, TGT = "PUT SOURCE DISK IN A: + SPACE", "PUT TARGET DISK IN A: + SPACE"
@test
def swap_wrong():                   # every wrong disk at every change: refused, and not touched
    disks = [content(200), content(200, 3), content(200, 5), content(200, 6)]
    steps = FIRST + SEE + put(0) + SEE + put("") + SEE + put(3) + SEE + put(0, 1) + SEE + key("n") + asked()[1:] + SEE
    steps += put(1, 1) + SEE + key("y") + asked()[1:] + SEE + put(None) + SEE + put(2) + SEE + put("") + SEE + put(0) + SEE + put(None) + SEE + put(2) + SEE + serve()
    shots, f, _ = tcopy("swap_wrong", steps, None, None, (DD, QD), more=disks, protect=[5], seconds=400)
    prompts(shots[:-1], SRC, TGT, "NO DISK. PUT TARGET IN A: + SPACE", "WRITE PROTECTED. TARGET IN A: + SPACE", "SAME AS THE SOURCE. ERASE IT?  Y / N", TGT,
        "A: IS NOT EMPTY. ERASE IT?  Y / N", SRC, WRONG % "SOURCE", WRONG % "SOURCE", "NO DISK. PUT SOURCE IN A: + SPACE", TGT, WRONG % "TARGET", WRONG % "TARGET")
    check(shots[-1], 200, DONE, target=0)
    for path, want in zip(f[2:], (disks[0], disks[0], disks[2], disks[3])): need(open(path, "rb").read() == want, path, "is not as it should be")
@test
def swap_part():                    # an older copy as the target: all of it but the part is the same as the source
    old = bytearray(content(400)); old[30 * 5120:50 * 5120] = content(400, 3)[30 * 5120:50 * 5120]
    steps = [poke("start_track", 15), poke("end_track", 24), poke("end_hand", 1), poke("t_redraw", 1), "wait:60"] + FIRST
    steps += put(0) + put(1, 1) + SEE + key("y") + asked()[1:] + put(None) + SEE + serve()
    (same_as, wrong, end), f, _ = tcopy("swap_part", steps, None, None, (DD, QD), more=[content(400), bytes(old)], seconds=400)
    prompts([same_as, wrong], "SAME AS THE SOURCE. ERASE IT?  Y / N", WRONG % "SOURCE", kb=400)
    check(end, 400, PART, target=0, start_track=15, end_track=24, cells=cells(400, tracks=range(15, 25)))
    for x in f[2:]: same(x, 400, content(400))
@test
def swap_system():                  # a copy of the start disk starts
    image = open(os.path.join(ROOT, "build", "test.dsk"), "rb").read(); text = swaps("swap_system", 400, image, empty(400), DD, image=image)
    (shot,), _, _ = tcopy("swap_system2", SEE, system=os.path.join(OUT, "swap_system", "d.dsk")); check(shot, None, screen.READY); return text
@test
def swap_errors():                  # as copy_errors
    return swaps("swap_errors", 400, flux_of(400, change=disk.break_up), {}, spacing=2, status=ERRORS, col="red", image=broken_up(), cells=cells(400, BAD), errors=7)   # (serve answers A)
@test
def swap_damaged():                 # a target with a bad first track is refused; the next one is used
    steps = FIRST + put(0) + put(2) + SEE + serve()
    (bad, end), f, _ = tcopy("swap_damaged", steps, None, None, (QD, QD), more=[flux_of(200, spacing=2), {}, {(0, 0): ("damaged", .3, .4)}], seconds=400)
    prompts([bad], "BAD DISK. ANOTHER TARGET IN A: + SPACE"); check(end, 200, SPACED, target=0); same(f[3], 200, content(200), 2)
@test
def swap_bad_track():               # a source and a target with a bad track each, and one that is bad on both: the source's number stays
    d = flux_of(200, spacing=2, change=lambda t, s, x: [dict(y, dcrc=y["n"] == 3) for y in x] if t in (12, 20) else x)
    (shot,), f, _ = tcopy("swap_bad_track", key("t") + GO + serve(), None, None, (QD, QD), more=[d, {(c, 0): ("damaged", .3, .4) for c in (24, 60)}], seconds=700)
    v = shot[0]; bad = int(v["cells"][0][30]); check(shot, 200, ERRORS, "red", target=0, cells=cells(200, {(12, 0): 6, (20, 0): 6, (30, 0): bad}), errors=3, on_target={(30, 0)})
    same(f[3], 200, content(200), 2, skip=[(24, 0), (60, 0)])
@test
def swap_asked():                   # the disk is changed while it asks what to do with an error: it is not written to, or read
    d = flux_of(200, spacing=2, change=lambda t, s, x: [dict(y, dcrc=y["n"] == 3) for y in x] if t == 3 else x); b = {(24, 0): ("damaged", .3, .4), (26, 0): ("damaged", .3, .4)}
    steps = FIRST + put(0)[:-3] + CHOICE + ["disk:0|{1}", "wait:20"] + key("r") + asked()[1:] + SEE + put(0, 3) + SEE + key("s") + asked()[1:]
    steps += put(1) + put(0) + put(1)[:-3] + CHOICE + ["disk:0|{0}", "wait:20"] + key("r") + asked()[1:] + SEE + put(1, 3) + ["disk:0|{0}", "wait:20"] + key("s") + asked()[1:] + SEE + serve()
    (a1, a2, b1, b2, end), f, _ = tcopy("swap_asked", steps, None, None, (QD, QD), more=[d, b], seconds=600)
    prompts([a1, b1, b2], WRONG % "SOURCE", WRONG % "TARGET", WRONG % "TARGET"); need(a2[0]["status"] == choice("A", 6, 3), a2[0])
    v = end[0]; bad = {t: int(v["cells"][0][t]) for t in (12, 13)}; check(end, 200, ERRORS, "red", target=0, cells=cells(200, {(3, 0): 6, **{(t, 0): n for t, n in bad.items()}}), errors=3, on_target={(12, 0), (13, 0)})
    same(f[3], 200, content(200), 2, skip=[(24, 0), (26, 0)]); got, want = flux.read(f[2]), flux.make(200, content(200), 2)
    for (c, h), (_, x) in want.items(): need(all(got[c, h][y["n"]][3] == y["data"] for y in x), "the source has changed on", c)
@test
def swap_b():                       # in B:, and once more with R, onto what is a copy now
    a, b = content(200), content(200, 3)
    steps = key("s") + GO + serve(1) + ["disk:1|{1}"] + key("r")[:-1] + [ENDED % (SYM["t_asking"], 2, 300), "wait:15"] + SEE + serve(1, 2)
    (x, ask, y), f, _ = tcopy("swap_b", steps, None, content(200, 5), (DD, DD), more=[a, b], seconds=500)
    for s in (x, y): check(s, 200, DONE, source=1)
    need(ask[0]["status"] == "PUT SOURCE DISK IN B: + SPACE", ask[0]["status"]); screen.compare(*ask, disk="200 KB", col="grey")
    same(f[3], 200, a); same(f[1], 200, content(200, 5))
def swap_stop(name, steps, status, written):
    (shot,), f, _ = tcopy(name, FIRST + steps + ended(), None, None, (DD, QD), more=[content(200), empty(200)], seconds=200)
    v = shot[0]; need(not re.search("[A-Za-z]", "".join(v["cells"])), v); check(shot, 200 if name[-1] != "0" else None, status, target=0, cells=v["cells"])
    need((open(f[3], "rb").read() != empty(200)) == written, "B: is" + " not" * written + " written to"); need(open(f[2], "rb").read() == content(200), "the source has changed"); return f[3]
NOTHING, HALF = "STOPPED. NOTHING IS WRITTEN.", "STOPPED. THE TARGET IS NOT DONE."
cell = lambda t, x, wait=3: ["until:%X:%02X:3000" % (SYM["cells"] + t, ord(x)), "wait:%d" % wait]
@test
def swap_texts():                   # while it reads and while it writes
    steps = FIRST + put(0)[:-3] + cell(3, "r", 6) + SEE + asked()[1:] + put(1)[:-3] + cell(2, "w", 6) + SEE + key("bryt", frames=25) + ended()
    shots, _, _ = tcopy("swap_texts", steps, None, None, (DD, QD), more=[content(400), empty(400)], seconds=200)
    for (v, snap), word in zip(shots, ("READING", "WRITING")):      # (it may have come to the next track before the picture)
        need(re.fullmatch(rf"A:  {word} 0\d (UPPER|LOWER)", v["status"]) and "R" in v["cells"][0], v)
    return "look at build/test-copy/swap_texts/tiki100"
@test
def swap_hidden():                  # main memory is full, and some of the tracks are in video RAM. They do not show, and are there again when the disk is taken out while 9 is written
    a = content(200)
    steps = FIRST + put(0) + SEE + ["until:%X:1A:5" % SYM["hidden"]]
    steps += put(1)[:-3] + cell(5, "w") + SEE + cell(9, "w", 12) + ["disk:0|"] + [ENDED % (SYM["t_asking"], 2, 3000), "wait:5"] + SEE + put(1)[:-3] + cell(10, "w") + SEE + serve()
    (full, early, out, late, end), f, _ = tcopy("swap_hidden", steps, None, None, (DD, QD), more=[a, empty(200)], seconds=400)
    prompts([full, out], TGT, "NO DISK. PUT TARGET IN A: + SPACE"); need(full[0]["cells"][0].strip() == "R" * 11, full[0])
    need(early[0]["cells"][0][1:4] == "000", early[0]); check(end, 200, DONE, target=0); same(f[3], 200, a); need(open(f[2], "rb").read() == a, "the source has changed")
@test
def swap_hidden_error():            # a bad place on the target where such a track goes: again, and then without it
    (ask, end), f, _ = tcopy("swap_hidden_error", FIRST + put(0) + put(1)[:-3] + CHOICE + key("r") + NEXT + CHOICE + SEE + serve(), None, None, (QD, QD), more=[flux_of(200, spacing=2), {(18, 0): ("damaged", .3, .4)}], seconds=400)
    bad = int(ask[0]["cells"][0][9]); check(ask, 200, choice("A", bad, 9), target=0, cells=ask[0]["cells"])
    check(end, 200, ERRORS, "red", target=0, cells=cells(200, {(9, 0): bad}), errors=1, on_target={(9, 0)}); same(f[3], 200, content(200), 2, skip=[(18, 0)])
TESTS["swap_stop_0"] = lambda: swap_stop("swap_stop_0", key("bryt"), NOTHING, False)                      # at the first question
TESTS["swap_stop_1"] = lambda: swap_stop("swap_stop_1", put(0)[:-3] + cell(4, "r") + key("bryt", frames=25), NOTHING, False)    # while it reads
TESTS["swap_stop_2"] = lambda: swap_stop("swap_stop_2", put(0) + key("bryt"), NOTHING, False)             # at the target's
TESTS["swap_stop_3"] = lambda: swap_stop("swap_stop_3", put(0) + put(1)[:-3] + cell(4, "w") + key("bryt", frames=25), HALF, True)
@test
def swap_unfinished():              # what is stopped at a disk change does not start, says why, and starts the next disk
    path = swap_stop("swap_stop_4", put(0) + put(1) + key("bryt"), HALF, True)
    _, f, _ = tcopy("swap_unfinished", ["wait:350", "snap", "peek:FB00:128", "disk:0|{0}", "wait:20"] + ["hold:Y1|#10|6", "until:CC06:C3:900", "wait:200", "snap"],
                    command=None, system=path, more=[open(os.path.join(ROOT, "build", "test.dsk"), "rb").read()], drives=(DD, QD), seconds=60)
    return "look at build/test-copy/swap_unfinished/tiki100"
@test
def quits_no_system():              # a disk that cannot start the TIKI: the ROM would hang on it
    disk_a = bytearray(empty(200)); steps = key("q") + ["wait:250"] + SEE + ["disk:0|{0}", "wait:20", "poke:CC06:00"] + key("q") + ["until:CC06:C3:900", "wait:200", "snap"]
    (shot,), _, _ = tcopy("quits_no_system", steps, bytes(disk_a), None, (DD, QD), more=[open(os.path.join(ROOT, "build", "test.dsk"), "rb").read()], seconds=90)
    check(shot, None, "NO SYSTEM ON A: CHANGE IT, THEN Q", "red"); return "look at build/test-copy/quits_no_system/tiki100/0001.png"

# -- What cannot be done: the message, and the disk in B: as it was -----------
def refused(name, status, a, b, drives=(DD, DD), steps=(), kb=None, col="red", ask=False, untouched=True, command="tcopy", **k):
    (shot,), f, _ = tcopy(name, list(steps) + GO + (YES if ask else []) + ended(seconds=60), a, b, drives, command=command, **k)
    v = shot[0]; need(v["status"] == status, repr(v["status"]), "not", repr(status))
    screen.compare(v, shot[1], disk=f"{kb} KB" if kb else "DISK NOT READ", col=col)
    if untouched and isinstance(b, bytes): need(open(f[1], "rb").read() == b, "B: has changed")
def refuse(name, *a, **k): TESTS["no_" + name] = lambda: refused("no_" + name, a[0], *[x() if callable(x) else x for x in a[1:]], **k)
c2, c4, c8 = (lambda kb: lambda: content(kb, 3))(200), (lambda: content(400, 3)), (lambda: content(800, 3))
WAITS = [ENDED % (SYM["t_asking"], 2, 1500), "wait:5"]
def fixed(name, status, a, b, drive, kb=None, **k):
    """Something that can be put right: it asks, also a second time, and then the copy is made."""
    good = [content(200), empty(200)][drive]; steps = GO + WAITS + SEE + key("space") + NEXT + WAITS + SEE + [f"disk:{drive}|{{0}}", "wait:20"] + key("space") + ended()
    (x, y, end), f, _ = tcopy(name, steps, a, b, (DD, DD), more=[good], **k)
    for s in (x, y): check(s, kb, status, "red", cells=(" " * 80,) * 2, **({} if kb else dict(end_track=39)))
    check(end, 200, DONE); same(f[2] if drive else f[1], 200, content(200))
    if drive and isinstance(b, bytes): need(open(f[1], "rb").read() == b, "the protected disk has changed")
def fix(name, *a, **k): TESTS["fixed_" + name] = lambda: fixed("fixed_" + name, a[0], *[x() if callable(x) else x for x in a[1:]], **k)
fix("no_source", "NO DISK IN A: + SPACE", "", lambda: empty(200), 0)
fix("no_target", "NO DISK IN B: + SPACE", lambda: content(200), "", 1, kb=200)
fix("protected", "B: WRITE PROTECTED. CHANGE IT + SPACE", lambda: content(200), lambda: content(200, 3), 1, kb=200, protect=[1])
@test
def fixed_not():                    # BRYT at that question
    (x, end), f, _ = tcopy("fixed_not", GO + WAITS + SEE + key("bryt") + ended(), content(200), content(200, 3), (DD, DD), protect=[1])
    check(end, 200, "STOPPED. NOTHING IS WRITTEN.", cells=(" " * 80,) * 2); need(open(f[1], "rb").read() == content(200, 3), "B: has changed")
refuse("format", "THE DISK IN A: IS NOT FORMATTED", dict, c4, (QD, DD))
refuse("tiki_format", "NOT A TIKI FORMAT IN A:", lambda: {(c, 0): (False, [dict(t=c, s=0, n=n, z=1, data=bytes(256)) for n in range(1, 17)]) for c in range(40)}, c4, (QD, DD))
refuse("80_tracks", "DRIVE B: HAS ONLY 40 TRACKS", c8, c4, (QD, DD), kb=800)
refuse("second_head", "DRIVE B: HAS ONLY ONE SIDE", c4, c2, (DD, SS), kb=400, ask=True, untouched=False)
refuse("start", "START IS PAST THE LAST TRACK", c2, c4, kb=200, steps=[poke("start_track", 60), poke("end_track", 70), poke("end_hand", 1), poke("t_redraw", 1), "wait:60"])
def taken_out(*drives):                    # a disk is taken out in the middle. Nobody knows if it is the same one that comes back: all of it again
    for drive in drives:
        steps = GO + ["until:%X:30:4000" % (SYM["cells"] + 4), f"disk:{drive}|"] + WAITS + SEE + [f"disk:{drive}|{{{drive}}}", "wait:20"] + key("space") + ["time"] + YES[:-2] + SEE + YES[-2:] + ended()
        (shot, ask, end), f, t = tcopy(f"taken_out{drive}", steps, content(400), empty(400), (DD, DD), more=[content(400), content(400, 3)]); v = shot[0]
        need(not re.search("[a-z]", "".join(v["cells"])) and v["cells"][0][3] == "0", v); check(shot, 400, f"NO DISK IN {'AB'[drive]}: + SPACE", "red", cells=v["cells"])
        check(ask, 400, "B: IS NOT EMPTY. ERASE IT?  Y / N", "grey", cells=(" " * 80,) * 2, time="00:00")
        check(end, 400, DONE, clock=t[-1] - t[-2]); same(f[1 if drive == 0 else 3], 400, content(400))
TESTS["taken_source"], TESTS["taken_target"] = lambda: taken_out(0), lambda: taken_out(1)
@test
def swap_taken_out():               # with one drive: it asks for that disk, and goes on where it was
    out = ["disk:0|"] + [ENDED % (SYM["t_asking"], 2, 3000), "wait:5"] + SEE
    steps = FIRST + put(0)[:-3] + cell(3, "r") + out + put(1) + SEE + put(0) + put(1)[:-3] + cell(4, "w") + out + put(0) + SEE + serve()
    (x, wrong, y, wrong2, end), f, _ = tcopy("swap_taken_out", steps, None, None, (DD, QD), more=[content(200), empty(200)], seconds=400)
    prompts([x, wrong, y, wrong2], "NO DISK. PUT SOURCE IN A: + SPACE", WRONG % "SOURCE", "NO DISK. PUT TARGET IN A: + SPACE", WRONG % "TARGET")
    need(y[0]["cells"][0][:7] == " 000RRR", y[0]); check(end, 200, DONE, target=0); same(f[3], 200, content(200)); need(open(f[2], "rb").read() == content(200), "the source has changed")
@test
def swap_taken_last():              # ... but the marker is gone when START's side 0 is written
    image, steps = filled(200, .1), FIRST + put(0) + put(1)[:-3] + cell(0, "w", 12) + ["disk:0|"] + ended()
    (shot,), f, _ = tcopy("swap_taken_last", steps, None, None, (DD, QD), more=[image, empty(200)], seconds=200)
    check(shot, 200, HALF, target=0, cells=(" " + "0" * 39 + " " * 40, " " * 80))

# -- Files: USED, and a bigger target -----------------------------------------
_spec = importlib.util.spec_from_file_location("addfile", os.path.join(ROOT, "tools", "dsk-addfile.py")); F = importlib.util.module_from_spec(_spec); _spec.loader.exec_module(F)
geometry = lambda kb: F.Geometry(len(empty(kb)))
SYS_LEN = {90: 6912, 200: 10240, 400: 10240, 800: 10240}
def system(kb):
    """The system tracks of the start disk, as they are on a disk of another size."""
    b = bytearray(open(os.path.join(ROOT, "build", "test.dsk"), "rb").read(10240))
    b[0x10:0x17] = bytes.fromhex({90: "00da1e09010a02", 200: "80d91e03010201"}.get(kb, "80d91e03018200")); b[0x30] = {90: 0x13, 200: 0x0B}.get(kb, 0x8B)
    b[0x29:0x2B] = b"\x80\0" if kb == 90 else b"\0\2"
    if kb == 90: b[0x16B8:0x16BA] = b"\x00\x11"
    table = {200: "2800030700bd003f00c00010000200", 800: "5000040f008a017f00c00020000100"}.get(kb, "5000040f01c2007f00c00020000100")
    for at in (0x1754, 0x1763): b[at:at + 15] = bytes.fromhex(table)
    return bytes(b[:SYS_LEN[kb]])
def filled_with(kb, files, sys=True, free=b"\xE5"):
    """A disk with files = [(name, user, data)]; data = None erases it. free = what lies in the blocks that no file has."""
    geo = geometry(kb); img = bytearray(empty(kb)); img[:SYS_LEN[kb]] = system(kb) if sys else b"\xE5" * SYS_LEN[kb]
    for name, user, data in files:
        if data is None: F.delete(img, geo, F.cpm_name(name)); continue
        old = {i for i, _, e in F.entries(img, geo) if F.live(e)}; F.add_file(img, geo, data, F.cpm_name(name))
        for i, at, e in F.entries(img, geo):
            if F.live(e) and i not in old: F.lwrite(img, geo, at, bytes([user]))
    if free != b"\xE5":
        used = F.used_blocks(img, geo)
        for b in range(geo.total_blocks):
            if b not in used: F.lwrite(img, geo, geo.block_off(b), (free * geo.block)[:geo.block])
    return bytes(img)
def noise(n, seed): return random.Random(seed).randbytes(n)
def some_files(kb, hole=True):
    """The programs, small and big files in pieces between each other, users, attributes, and a file with a hole."""
    prog = open(os.path.join(ROOT, "build", "TCOPY.COM"), "rb").read(); big = {90: 8, 200: 50, 400: 90, 800: 300}[kb] * 1024
    files = [("TCOPY.COM", 0, prog)] + [(f"SMALL{i}.DAT", i % 3, noise(n, i)) for i, n in enumerate((0, 1, 128, 1024, 1025, 2048, 2049, 5000))]
    files += [("OLD.TXT", 0, noise(3000, 50)), ("K16.DAT", 0, noise(16384, 51)), ("OLD.TXT", 0, None), ("BIG.DAT", 0, noise(big, 52)), ("SMALL5.DAT", 0, None), ("K17.DAT", 15, noise(16385, 53))]
    if kb != 90: files += [("K33.DAT", 0, noise(33000, 54))]
    img, geo = bytearray(filled_with(kb, files)), geometry(kb)
    for i, at, e in list(F.entries(img, geo)):
        if e[1:4] == b"K16": F.lwrite(img, geo, at + 9, bytes([e[9] | 0x80, e[10] | 0x80]))     # read only, system
        if hole and e[1:4] == b"K17" and e[12] == 0: F.lwrite(img, geo, at + 16 + 2, bytes(2))           # blocks 2 and 3
    return bytes(img)
def files_on(img, kb):
    """{(user, name with attributes): (records, {kilobyte: data})}, and the blocks in use. Complains if the directory is not right."""
    geo, out, taken = geometry(kb), {}, set(range(geometry(kb).dir_blocks))
    for _, _, e in F.entries(img, geo):
        if e[0] == 0xE5: need(e == b"\xE5" * 32 or kb, e); continue
        ext = e[12] & 31 | (e[14] & 63) << 5; f = out.setdefault((e[0], e[1:12]), [0, {}]); f[0] = max(f[0], ext * 128 + e[15])
        at = (ext & ~1 if kb == 400 else ext) * 16
        for i, b in enumerate(F.alloc_map(geo, e)):
            if not b: continue
            need(b < geo.total_blocks and b not in taken, "block", b, "of", e[1:12]); taken.add(b)
            for k in range(geo.block // 1024): f[1][at + i * geo.block // 1024 + k] = F.lread(img, geo, geo.block_off(b) + k * 1024, 1024)
    return out, taken
def image_of(path, kb, spacing=1):
    if path.endswith(".dsk"): return open(path, "rb").read()
    sides, tracks, secs, z, _ = flux.FORMATS[kb]; got = flux.read(path); need(all(got[t * spacing, s][n][4] for t in range(tracks) for s in range(sides) for n in range(1, secs + 1)), "bad sectors")
    return b"".join(got[t * spacing, s][n][3] for t in range(tracks) for s in range(sides) for n in range(1, secs + 1))
def moved(old, kb, new, to, starts=True, lost=()):
    """The new disk has the same files, the system for its size, and E5 for the rest. lost = pieces that are E5, (name, kilobyte)."""
    need(len(new) == len(empty(to)), "the size is", len(new)); (a, _), (b, taken) = files_on(old, kb), files_on(new, to); need(a.keys() == b.keys(), "files:", a.keys() ^ b.keys())
    for name, (n, parts) in a.items():
        need(b[name][0] == n, name, "has", b[name][0], "records, not", n)
        for k in parts.keys() | b[name][1].keys(): need((name[1][:8].strip(), k) in lost or b[name][1].get(k) == parts.get(k, b"\xE5" * 1024), name, "differs in KB", k)
    need(new[:10240] == (system(to)[:SYS_LEN[kb]].ljust(10240, b"\xE5") if starts else b"\xE5" * 10240) or kb == 90 and starts, "the system tracks differ")
    if kb == 90 and starts: want = bytearray(system(to)[:6912]); want[0x16B8:0x16BA] = b"\x00\x11"; need(new[:10240] == bytes(want).ljust(10240, b"\xE5"), "the system tracks differ")
    geo = geometry(to); need(all(F.lread(new, geo, geo.block_off(i), geo.block) == b"\xE5" * geo.block for i in range(geo.total_blocks) if i not in taken), "something is in a free block")
def grid_of(img, kb, bad={}, starts=True):
    """The grid for a disk where only what is in use is copied."""
    geo = geometry(kb); used, (sides, tracks) = set(), flux.FORMATS[kb][:2]; size = len(img) // tracks // sides
    for p in range(SYS_LEN[kb] if starts else 0): used.add(p // size)
    for b in files_on(img, kb)[1]:
        for r in range(0, geo.block, 128): used.add(geo.phys(geo.block_off(b) + r) // size)
    return tuple("".join(" " if s >= sides or t >= tracks else str(bad.get((t, s), 0)) if t * sides + s in used else "-" for t in range(80)) for s in (0, 1))
SIZE = lambda to: [poke("copy_size", {200: 1, 400: 2, 800: 3}[to]), poke("t_redraw", 1), "wait:60"]
SIZE_NO = {200: 1, 400: 2, 800: 3}
def starts_up(name, path, to):      # the new disk starts, and T-COPY loads from it
    (shot,), _, _ = tcopy(name + "_start", SEE, system=path, drives=(QD if to == 800 else DD, DD), seconds=60); check(shot, None, screen.READY)
def bigger(name, kb, to, one=False, old=None, start=True, mode=()):
    old = old or some_files(kb); far = to == 800 and one; a = flux.make(kb, old, 2 if far else 1) if kb == 90 or far else old
    if one: (shot,), f, _ = tcopy(name, list(mode) + SIZE(to) + key("t") + GO + serve(), None, None, (QD if far else DD, QD), more=(a, empty(to)), seconds=700); path = f[3]
    else: (shot,), f, _ = tcopy(name, list(mode) + SIZE(to) + GO + ended(), a, empty(to), (DD, QD if to == 800 else DD)); path = f[1]
    new = open(path, "rb").read(); moved(old, kb, new, to)
    check(shot, to, DONE, cells=grid_of(new, to), copy_size=SIZE_NO[to], target=int(not one), mode=1 if mode else 0)
    if start: starts_up(name, path, to)
    return shot[0]["time"] + (f", {changes(name)} disks put in" if one else "")
for kb, to in ((90, 200), (90, 400), (90, 800), (200, 400), (200, 800), (400, 800)):
    TESTS[f"big_{kb}_{to}"] = lambda kb=kb, to=to: bigger(f"big_{kb}_{to}", kb, to)
    TESTS[f"big_one_{kb}_{to}"] = lambda kb=kb, to=to: bigger(f"big_one_{kb}_{to}", kb, to, True)
TESTS["big_used"] = lambda: bigger("big_used", 200, 400, mode=key("space"), start=False)      # USED does the same
def full(kb):                       # every block and every entry is in use
    geo = geometry(kb); free, n = geo.total_blocks - geo.dir_blocks, geo.max_dir; one = geo.allocs * geo.block; files = []
    for i in range(n): size = min(one, max(0, free * geo.block - (n - i - 1) * geo.block)) if i < n - 1 else free * geo.block; size = max(0, min(size, free * geo.block)); files.append((f"F{i}.X", 0, noise(size, 100 + i))); free -= -(-size // geo.block)
    return filled_with(kb, files)
for kb, to in ((90, 200), (200, 400), (200, 800)): TESTS[f"big_full_{kb}_{to}"] = lambda kb=kb, to=to: bigger(f"big_full_{kb}_{to}", kb, to, old=full(kb), start=False)
TESTS["big_one_full"] = lambda: bigger("big_one_full", 200, 400, True, old=full(200), start=False)
@test
def big_no_start():                 # noise where the system should be: it is left out, and the message says so. A second time with R
    old = noise(10240, 7) + some_files(200)[10240:]
    (x, y), f, _ = tcopy("big_no_start", SIZE(400) + GO + ended() + key("r") + YES + ended(2), old, empty(400), (DD, DD)); new = open(f[1], "rb").read(); moved(old, 200, new, 400, starts=False)
    for s in (x, y): check(s, 400, "DONE. THE NEW DISK DOES NOT START", cells=grid_of(new, 400, starts=False), copy_size=2)
@test
def big_blank_system():             # there is none on the source: nothing to say about it
    old = filled_with(200, [("A.X", 0, noise(5000, 1))], sys=False)
    (shot,), f, _ = tcopy("big_blank_system", SIZE(400) + GO + ended(), old, empty(400), (DD, DD)); new = open(f[1], "rb").read(); moved(old, 200, new, 400, starts=False); check(shot, 400, DONE, cells=grid_of(new, 400, starts=False), copy_size=2)
def big_error(name, one):           # a sector with a bad sum (its data is kept), or one that is not there. The grid has the new disk's track
    old = some_files(200); geo, new_geo = geometry(200), geometry(400); track, n = 20, 4
    d = flux.make(200, old, change=lambda t, s, x: ([dict(y, dcrc=y["n"] == n) for y in x] if one else [y for y in x if y["n"] != n]) if t == track else x)
    image = bytearray(old); at = (track * 10 + n - 1) * 512; image[at:at + 512] = old[at:at + 512] if one else b"\xE5" * 512; number = 6 if one else 1
    if one: (shot,), f, _ = tcopy(name, SIZE(400) + key("t") + GO + serve(), None, None, (DD, QD), more=(d, empty(400)), seconds=500); path = f[3]
    else:
        (ask, shot), f, _ = tcopy(name, SIZE(400) + GO + CHOICE + SEE + key("s") + ended(), d, empty(400), (DD, DD)); path = f[1]
        need(re.fullmatch(r"A: ERROR 1 IN \d\d. R=RETRY S=SKIP A=ALL", ask[0]["status"]), ask[0]["status"])
    new = open(path, "rb").read(); moved(bytes(image), 200, new, 400); v = shot[0]; bad = [(t, s) for s in (0, 1) for t in range(40) if v["cells"][s][t] == str(number)]; need(len(bad) == 1, v)
    t, s = bad[0]; block = image[at - at % 1024:at - at % 1024 + 1024]; need(block in new[(t * 2 + s) * 5120:(t * 2 + s + 1) * 5120], "it is not on track", t, s)
    check(shot, 400, ERRORS, "red", cells=grid_of(new, 400, {bad[0]: number}), errors=1, copy_size=2, target=int(not one))
TESTS["big_error"], TESTS["big_one_error"] = lambda: big_error("big_error", False), lambda: big_error("big_one_error", True)
@test
def big_retry():                    # R at the error, with a good disk: nothing is lost
    old = some_files(200); d = flux.make(200, old, change=lambda t, s, x: [dict(y, dcrc=y["n"] == 4) for y in x] if t == 20 else x)
    (shot,), f, _ = tcopy("big_retry", SIZE(400) + GO + CHOICE + ["disk:0|{0}", "wait:20"] + key("r") + ended(), d, empty(400), (DD, DD), more=[old]); new = open(f[1], "rb").read(); moved(old, 200, new, 400)
    check(shot, 400, DONE, cells=grid_of(new, 400), copy_size=2)
@test
def big_doublestep():               # an unformatted disk in an 80-track drive
    old = some_files(90); (shot,), f, _ = tcopy("big_doublestep", SIZE(200) + GO + ended(), flux.make(90, old), {}, (DD, QD)); new = image_of(f[1], 200, 2); moved(old, 90, new, 200); check(shot, 200, SPACED, cells=grid_of(new, 200), copy_size=1)
def uses(name, kb, one=False, a=None, old=None, most=None, part=None):
    """USED: the free tracks of the source are full of noise, and must be E5 on the target."""
    old = old or filled_with(kb, USED_FILES[kb], free=noise(2048, 9)); grid = grid_of(old, kb); image = bytearray(old); sides = flux.FORMATS[kb][0]
    for i in range(len(old) // (2304 if kb == 90 else 5120)):
        size = 2304 if kb == 90 else 5120
        if grid[i % sides][i // sides] == "-": image[i * size:(i + 1) * size] = b"\xE5" * size
    need(sum(x.count("-") for x in grid) > 5, grid); src = flux.make(kb, old) if kb == 90 else old; drive = QD if kb == 800 else DD
    if one: (shot,), f, _ = tcopy(name, key("space", "t") + GO + serve(), None, None, (drive, QD), more=(src, empty(kb)), seconds=600); path = f[3]; n = changes(name); need(n <= most, n, "disk changes")
    else: (shot,), f, _ = tcopy(name, key("space") + GO + (YES if kb == 90 else []) + ended(), src, empty(kb), (drive, drive)); path = f[1]
    check(shot, kb, DONE, cells=grid, mode=1, target=int(not one)); same(path, kb, bytes(image))
    return shot[0]["time"] + (f", {n} disks put in" if one else "")
USED_FILES = {kb: [("A.X", 0, noise(3000, 1)), ("GONE.X", 0, noise({90: 12, 200: 40, 400: 100, 800: 300}[kb] * 1024, 2)), ("B.X", 3, noise(9000, 3)), ("GONE.X", 0, None)] for kb in (90, 200, 400, 800)}
for kb, most in ((90, 4), (200, 4), (400, 4), (800, 4)):
    TESTS[f"used_{kb}"] = lambda kb=kb: uses(f"used_{kb}", kb)
    TESTS[f"used_one_{kb}"] = lambda kb=kb, most=most: uses(f"used_one_{kb}", kb, True, most=most)
@test
def used_part():                    # with START and END by hand
    old = filled_with(400, USED_FILES[400], free=b"\x55"); grid = tuple(" " * 5 + x[5:36] + " " * 44 for x in grid_of(old, 400))
    steps = [poke("start_track", 5), poke("end_track", 35), poke("end_hand", 1), poke("t_redraw", 1), "wait:60"] + key("space") + GO + ended(); (shot,), f, _ = tcopy("used_part", steps, old, empty(400), (DD, DD))
    check(shot, 400, PART, cells=grid, mode=1, start_track=5, end_track=35); new = open(f[1], "rb").read(); need(new[:51200] == empty(400)[:51200] and all(new[(t * 2 + s) * 5120:(t * 2 + s + 1) * 5120] == (old[(t * 2 + s) * 5120:(t * 2 + s + 1) * 5120] if grid[s][t] == "0" else b"\xE5" * 5120) for t in range(5, 36) for s in (0, 1)), "it differs")
@test
def used_stop():                    # the grid after BRYT: '-' stays, and nothing is left at work
    old = filled_with(400, USED_FILES[400]); (shot,), _, _ = tcopy("used_stop", key("space") + GO + cell(6, "w") + key("bryt", frames=25) + ended(), old, empty(400), (DD, DD)); v = shot[0]
    need(not re.search("[A-Za-z]", "".join(v["cells"])) and "-" in v["cells"][0], v); check(shot, 400, "STOPPED. THE DISK IN B: IS NOT DONE.", cells=v["cells"], mode=1)
NO_DIR = "NO GOOD DIRECTORY IN A:. USE COPY+SAME"
def bad_directory(kind):
    d = bytearray(some_files(200))
    if kind == "noise": d[10240:10240 + 2048] = noise(2048, 4)
    if kind == "block": d[10240 + 16] = 190
    if kind == "own": d[10240 + 16] = 1                                    # a file that has the directory's block
    if kind == "sector": return flux.make(200, bytes(d), change=lambda t, s, x: [dict(y, dcrc=y["n"] == 3) for y in x] if t == 2 else x)
    return bytes(d)
def no_files(name, status, steps, a, b, **k): return refused(name, status, a, b, steps=steps, **k)
for kind in ("noise", "block", "own", "sector"):
    TESTS["no_used_" + kind] = lambda kind=kind: no_files("no_used_" + kind, NO_DIR, key("space"), bad_directory(kind), content(200, 3), kb=200)
    TESTS["no_big_" + kind] = lambda kind=kind: no_files("no_big_" + kind, NO_DIR, SIZE(400), bad_directory(kind), content(400, 3), kb=200)
@test
def no_room():                      # more than 128 files of up to 16 KB on 800 KB, where 400 KB has them up to 32
    old = filled_with(400, [(f"E{i}.X", 0, b"") for i in range(107)] + [(f"B{i}.X", 0, noise(17000, i)) for i in range(21)]); refused("no_room", "TOO MANY FILES FOR THAT SIZE", old, content(800, 3), (DD, QD), steps=SIZE(800), kb=400)
@test
def no_smaller(): refused("no_smaller", "TARGET IS SMALLER THAN THE SOURCE", content(400), content(200, 3), steps=SIZE(200), kb=400)
@test
def no_big_tracks():                # with one drive that is known before anything is asked
    (shot,), f, _ = tcopy("no_big_tracks", SIZE(800) + FIRST + put(0)[:-3] + ended(), None, None, (DD, QD), more=[some_files(400)]); check(shot, 400, "DRIVE A: HAS ONLY 40 TRACKS", "red", target=0, copy_size=3, cells=(" " * 80,) * 2)
@test
def big_same():                     # the size that the source has: an ordinary copy
    (shot,), f, _ = tcopy("big_same", SIZE(400) + GO + ended(), content(400), empty(400), (DD, DD)); check(shot, 400, DONE, copy_size=2); same(f[1], 400, content(400))

# -- T-COPY's own disks, and disk info -----------------------------------------
def own(kb): return open(os.path.join(ROOT, "build", f"tcopy{kb}.dsk"), "rb").read()
STARTED = ["time", "until:%X:01:900" % SYM["t_ready"], "time", "wait:10"]
def own_disk(kb):                   # it starts by itself, and once more with Q; T-COPY copies it; the copy starts too
    name = f"own_{kb}"; image = own(kb); disk_ = flux.make(90, image) if kb == 90 else os.path.join(ROOT, "build", f"tcopy{kb}.dsk")
    steps = STARTED + SEE + [poke("t_ready", 0)] + key("q") + STARTED[1:2] + ["wait:10"] + GO + ended()
    (start, end), f, t = tcopy(name, steps, None, {}, (QD, QD), command=None, system=disk_)
    check(start, None, screen.READY, **screen.DEFAULT); check(end, kb, DONE if kb == 800 else SPACED); same(f[1], kb, image, 1 if kb == 800 else 2)
    (copy,), _, _ = tcopy(name + "_copy", STARTED + SEE, None, command=None, system=f[1]); check(copy, None, screen.READY, **screen.DEFAULT)
    return f"starts in {t[1] - t[0]:.1f} s"
for kb in (90, 200, 400, 800): TESTS[f"own_{kb}"] = lambda kb=kb: own_disk(kb)
def released(kb, drive):             # the release disk, in its own kind of drive, and the same one from the zip
    path = os.path.join(ROOT, "release", f"T-COPY-{kb}.dsk"); image = open(path, "rb").read()
    need(image == own(kb), "it is not from this build: run release.ps1")
    need(zipfile.ZipFile(os.path.join(ROOT, "release", "T-COPY.zip")).read(os.path.basename(path)) == image, "the one in the zip differs")
    (start, info), _, _ = tcopy(f"release_{kb}", STARTED + SEE + key("i") + screen.LOOKED + SEE, None, None, (drive, drive), command=None, system=flux.make(90, image) if kb == 90 else path)
    check(start, None, screen.READY, **screen.DEFAULT); screen.compare(*info, info=(facts(image, 80 if kb == 800 else 40), NO_DISK))
for kb, drive in ((90, SS), (200, SS), (400, DD), (800, QD)): TESTS[f"release_{kb}"] = lambda kb=kb, drive=drive: released(kb, drive)
@test
def own_file():                     # TIKO can list it, and run the file on it
    steps = ["until:CC06:C3:900", "wait:150", "disk:0|{0}", "wait:20", "post:dir\\n", "wait:200", "snap", "post:tcopy\\n"] + STARTED[1:2] + ["wait:10"] + SEE
    d, _, _ = tcopy("own_file", steps, command=None, more=[own(400)]); need(d[0][0]["status"] == screen.READY, d); return "look at build/test-copy/own_file/tiki100/0000.png"
@test
def own_bigger():                   # its boot sector is not known: it says so
    (shot,), f, _ = tcopy("own_bigger", key("left", "up", "up") + GO + ended(), own(200), {}, (QD, QD))
    need(shot[0]["status"] == "DONE. THE NEW DISK DOES NOT START", shot[0]); return shot[0]["time"]

facts, NO_DISK = screen.facts, screen.NO_DISK
def told(name, a, b, columns, drives=(QD, QD), protect=(), **k):
    (shot,), _, _ = tcopy(name, key("i") + screen.LOOKED + SEE, a, b, drives, protect, **k); need(shot[0]["status"] == screen.AGAIN, shot[0]); screen.compare(*shot, info=columns)
def teller(name, *a, **k): TESTS["info_" + name] = lambda: told("info_" + name, *[x() if callable(x) else x for x in a], **k)
unlike = lambda what, kb, drive=80, write="OK": [f"{drive} TRACKS", what] + ["-"] * 6 + [write]
def bare(kb, drive=80, starts="NO", files=("-",) * 3): return [f"{drive} TRACKS", f"{kb} KB", "1" if kb < 400 else "2", "80" if kb == 800 else "40", *files, starts, "OK"]
teller("90_200", lambda: flux.make(90, own(90)), lambda: own(200), lambda: (facts(own(90)), facts(own(200))))
teller("400_800", lambda: own(400), lambda: own(800), lambda: (facts(own(400), 40), facts(own(800))), drives=(DD, QD))
teller("files", lambda: some_files(400), lambda: some_files(800), lambda: (facts(some_files(400)), facts(some_files(800))))
teller("blank_locked", dict, lambda: own(400), lambda: (unlike("BLANK", 0), facts(own(400), write="PROTECTED")), protect=(1,))
teller("empty_none", lambda: empty(200), "", lambda: (facts(empty(200), starts="NO"), NO_DISK))
teller("no_directory", lambda: random_disk(800), lambda: random_disk(200), lambda: (bare(800, starts="YES"), bare(200, starts="YES")))
def random_disk(kb): return random.Random(kb).randbytes(len(content(kb)))
@test
def info_unfinished():              # with T-COPY's marker instead of its first track
    marker = open(os.path.join(ROOT, "build", "TCOPY.COM"), "rb").read()[SYM["marker"] - 0x100:][:128]
    image = bytearray(own(400)); image[:5120] = marker * 40; told("info_unfinished", bytes(image), "", (facts(image, starts="NO"), NO_DISK))
@test
def info_stopped():                 # BRYT: nothing has changed
    (shot,), _, _ = tcopy("info_stopped", key("i") + ["wait:10"] + key("bryt", frames=60) + ["wait:150"] + SEE, content(400), content(400)); check(shot, None, screen.READY, **screen.DEFAULT)
@test
def info_then_copy():               # it leaves nothing behind for the copy
    steps = key("i") + screen.LOOKED + GO + YES + ended() + key("i") + screen.LOOKED + SEE + key("r") + YES + ended(2)
    (one, told_, two), f, _ = tcopy("info_then_copy", steps, own(400), content(400, 3), (DD, DD))
    screen.compare(told_[0], told_[1], disk="400 KB", info=(facts(own(400), 40), facts(own(400), 40))); check(two, 400, DONE); same(f[1], 400, own(400))

if __name__ == "__main__":
    want = sys.argv[1:] or [""]; jobs = [n for n in TESTS if any(w in n for w in want)]
    def one(n):
        try: return n, True, TESTS[n]() or ""
        except Exception as e: return n, False, f"{type(e).__name__}: {e}"
    jobs.sort(key=lambda n: ("800" not in n and n != "check_ok", "400" not in n)); good = 0
    with ThreadPoolExecutor(max(1, min(8, (os.cpu_count() or 2) // 2))) as pool:
        for n, ok, text in pool.map(one, jobs): good += ok; print("OK    " if ok else "FAILED", n, text, flush=True)
    print(f"{good} of {len(jobs)} passed"); sys.exit(good != len(jobs))
