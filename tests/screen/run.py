"""run.py - tests T-COPY's screen and keys in MAME. Run build.ps1 first.
   python tests/screen/run.py [part of a test's name]
Each test works the keyboard, and compares the program's variables, and the picture
pixel for pixel, with what tools/screen.py draws for the same state."""
import importlib.util, os, re, shutil, subprocess, sys
from concurrent.futures import ThreadPoolExecutor
from PIL import Image, ImageChops
ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
sys.path.insert(0, os.path.join(ROOT, "tools"))
import screen as S
MAME = os.getenv("MAME", r"C:\mame287\mame.exe")
OUT = os.path.join(ROOT, "build", "test-screen")
SYM = {m[1]: int(m[2], 16) for m in re.finditer(r"^(\w+)\s+= \$([0-9A-F]+)", open(os.path.join(ROOT, "build", "tcopy.map")).read(), re.M)}
VARS = "mode start_track end_track sides verify copy_size format_size source target field errors stopped".split()
READY = "ARROWS: CHOOSE+CHANGE  G: GO  Q: QUIT"
KEYS = dict(left="Y8|#08", right="Y12|#02", up="Y9|#10", down="Y9|#80", space="Y1|#10", bryt="Y1|#04", s="Y3|#04", t="Y4|#20",
            v="Y4|#08", g="Y4|#40", r="Y4|#02", i="Y6|#02", h="Y5|#04", hjelp="Y7|#80", c="Y3|#80", d="Y3|#40", q="Y2|#40", y="Y5|#02", n="Y5|#08", a="Y2|#08", l="Y6|#40", f="Y4|#04", b="Y4|#80")

def key(*names, frames=6): return [x for n in names for x in (f"hold:{KEYS[n]}|{frames}", f"wait:{frames + 14}")]
def poke(name, *b): return "poke:%X:%s" % (SYM[name], bytes(b).hex())
SEE = ["peek:%X:1" % SYM[v] for v in VARS] + ["peek:%X:160" % SYM["cells"], "text:%X" % SYM["st_text"], "peek:%X:2" % SYM["seconds"], "snap"]

def mame(name, steps, command="tcopy", seconds=90):
    d = os.path.join(OUT, name); shutil.rmtree(d, ignore_errors=True); os.makedirs(d)
    disk, log = os.path.join(d, "t.dsk"), os.path.join(d, "log.txt"); shutil.copy(os.path.join(ROOT, "build", "test.dsk"), disk)
    steps = ["until:CC06:C3:900", "wait:150", f"post:{command}\\n", "until:%X:01:900" % SYM["t_ready"], "wait:10"] + steps + ["quit"]
    env = dict(os.environ, TIKI_MAME_LOG=log, TIKI_MAME_STEPS=";".join(steps))
    p = subprocess.Popen([MAME, "tiki100", "-rompath", os.path.join(ROOT, "roms"), "-flop1", disk, "-slot1", "", "-slot2", "", "-skip_gameinfo",
        "-video", "none", "-keyboardprovider", "none", "-mouseprovider", "none", "-snapshot_directory", d, "-seconds_to_run", str(seconds),
        "-nothrottle", "-sound", "none", "-autoboot_script", os.path.join(ROOT, "tools", "mame-drive.lua")], env=env, cwd=os.path.dirname(MAME),
        stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    try: p.wait(100)
    except subprocess.TimeoutExpired: p.kill(); raise RuntimeError("MAME did not finish")
    log = open(log, encoding="latin-1").read()
    if "timed out" in log or "failed" in log or "exit" not in log: raise RuntimeError("see the log in " + d)
    return parse(log, d)

def parse(log, d):
    """The states that SEE has logged, each with its picture; the other pictures; the folder."""
    peeks = [bytes.fromhex(m) for m in re.findall(r"^peek \w+ = ([0-9A-F ]+)$", log, re.M)]
    texts = re.findall(r"^text <<(.*)>>$", log, re.M)
    folder = os.path.join(d, "tiki100"); snaps = [os.path.join(folder, f) for f in sorted(os.listdir(folder))] if os.path.isdir(folder) else []
    out, n = [], len(VARS) + 2
    for i, text in enumerate(texts):
        p = peeks[i * n:i * n + n]; v = {k: b[0] for k, b in zip(VARS, p)}
        cells = bytes(b & 0x7F for b in p[len(VARS)]).decode("latin-1"); v.update(on_target={(i % 80, i // 80) for i, b in enumerate(p[len(VARS)]) if b > 0x7F},  # (the errors that were there)
            cells=(cells[:80], cells[80:]), status=text.rstrip(), time="%02d:%02d" % (p[-1][1], p[-1][0]))
        out.append((v, snaps[i]))
    return out, snaps[len(texts):], d

def bad_tracks(v, page=0):
    """What the list shows of the tracks with errors."""
    return [(t, s, (t, s) in v["on_target"], int(v["cells"][s][t])) for t in range(80) for s in (0, 1) if v["cells"][s][t] in "12345678"][page * 8:page * 8 + 8]
def compare(v, snap, disk="DISK NOT READ", col="grey", errors_at=None, help=None, info=None, format=None):
    want = S.draw(mode=v["mode"], start=v["start_track"], end=v["end_track"], sides=v["sides"], verify=v["verify"], copy_size=v["copy_size"],
        format_size=v["format_size"], src=v["source"], dst=v["target"], field=v["field"], cells=v["cells"], disk=disk, time=v["time"], errors=v["errors"],
        status=v["status"], status_col=col, errors_at=errors_at, help=help, info=info, format=format).im
    got = Image.open(snap).convert("RGB"); assert got.size == (1024, 256), got.size
    want = want.resize((1024, 256), Image.NEAREST)                      # (MAME rounds the colours in its own way)
    bad = ImageChops.difference(got, want).point(lambda d: 255 if d > 6 else 0).getbbox()
    if bad:
        want.save(os.path.join(os.path.dirname(snap), "want.png"))
        raise AssertionError(f"wrong pixels in {bad} of 1024x256, see {snap}")

spec = importlib.util.spec_from_file_location("dsk", os.path.join(ROOT, "tools", "dsk-addfile.py")); dsk = importlib.util.module_from_spec(spec); spec.loader.exec_module(dsk)
NO_DISK = ["-", "NO DISK"] + ["-"] * 7
def facts(image, drive=80, starts="YES", write="OK"):
    """The column that disk info shows for a disk with these sectors."""
    g = dsk.Geometry(len(image)); used = len(dsk.used_blocks(image, g)) - g.dir_blocks; kb = {92160: 90, 204800: 200, 409600: 400, 819200: 800}[len(image)]
    return [f"{drive} TRACKS", f"{kb} KB", "1" if kb < 400 else "2", "80" if kb == 800 else "40", str(len(dsk.catalog(image, g))),
            f"{used * g.block // 1024} KB", f"{(g.total_blocks - g.dir_blocks - used) * g.block // 1024} KB", starts, write]
LOOKED = ["until:%X:FF:900" % SYM["list_at"], "wait:30"]
def need(v, **want):
    wrong = {k: v[k] for k, w in want.items() if v[k] != w}
    assert not wrong, f"is {wrong}, not { {k: want[k] for k in wrong} }"

DEFAULT = dict(mode=0, start_track=0, end_track=39, sides=2, verify=1, copy_size=0, format_size=2, source=0, target=1, field=0, errors=0)
TESTS = {}
def test(f): TESTS[f.__name__] = f

@test
def start():
    (v, s), = mame("start", SEE)[0]; need(v, **DEFAULT, status=READY); compare(v, s)

def walk(name, moves):
    """moves: (keys, what they change). After each, the state and the picture."""
    def check():
        steps = [x for keys, _ in moves for x in key(*keys) + ["wait:30"] + SEE]; state = dict(DEFAULT, status=READY)
        for (keys, change), (v, s) in zip(moves, mame(name, steps)[0], strict=True):
            state.update(change)
            try: need(v, **state); compare(v, s)
            except AssertionError as e: raise AssertionError(f"after {' '.join(keys)}: {e}")
        return f"{len(moves)} pictures"
    TESTS[name] = check

walk("modes", [(["space"], dict(mode=1)), (["space"], dict(mode=2)), (["space"], dict(mode=3)), (["space"], dict(mode=0)), (["down"], dict(mode=3)), (["up"], dict(mode=0))])
walk("fields", [(["right"], dict(field=1)), (["up", "up"], dict(start_track=2)), (["down"], dict(start_track=1)), (["down", "down"], dict(start_track=0)),
    (["right"], dict(field=2)), (["down"], dict(end_track=38)), (["up", "up"], dict(end_track=40)), (["down"], dict(end_track=39)),
    (["right"], dict(field=3)), (["up"], dict(sides=1)), (["down"], dict(sides=2)), (["right"], dict(field=4)), (["up"], dict(verify=0)), (["down"], dict(verify=1)),
    (["right"], dict(field=5)), (["up"], dict(copy_size=1)), (["up"], dict(copy_size=2)), (["up"], dict(copy_size=3)), (["up"], dict(copy_size=0)), (["down"], dict(copy_size=3)),
    (["right"], dict(field=0)), (["left"], dict(field=5))])
walk("drives", [(["s"], dict(source=1)), (["t"], dict(target=0)), (["s"], dict(source=0)), (["v"], dict(verify=0)), (["t"], dict(target=1)), (["v"], dict(verify=1)),
    (["space", "space", "s"], dict(mode=2, source=1)), (["left", "up"], dict(field=5, format_size=3)), (["up"], dict(format_size=0)), (["space"], dict(mode=3)), (["t"], dict(target=0))])
@test
def held():                         # an arrow key held down repeats, and stops at the ends
    steps = key("right", "right") + key("up", frames=250) + SEE + key("left") + key("up", frames=600) + SEE + key("down", frames=600) + SEE
    a, b, d = mame("held", steps)[0]
    assert 50 < a[0]["end_track"] <= 79, a[0]["end_track"]
    need(b[0], start_track=a[0]["end_track"]); need(d[0], start_track=0)
    for v, s in (a, b, d): compare(v, s)
    return f"END {a[0]['end_track']} after 5 s"

CHECK = key("space", "space", "space")
@test
def run():                  # CHECK of A:, a part of it, a picture while it runs, and R again
    steps = CHECK + [poke("start_track", 28), poke("end_track", 35), poke("end_hand", 1), poke("t_redraw", 1), "wait:60"] + key("g")
    steps += ["until:%X:30:2000" % (SYM["cells"] + 30)] + SEE + ["until:%X:01:2000" % SYM["t_runs"], "wait:20"] + SEE + key("r") + ["wait:200"] + SEE
    a, b, r = mame("run", steps)[0]
    done = " " * 28 + "0" * 8 + " " * 44
    assert a[0]["cells"] != b[0]["cells"] and a[0]["status"].startswith("A:  CHECKING 3"), a[0]
    need(b[0], cells=(done, done), status="THIS PART IS DONE. NO ERRORS.")
    compare(*b, disk="400 KB")
    assert r[0]["cells"][1] != done, "R did not start again"

@test
def stopped():                      # BRYT. C and D, which were keys once, do nothing
    steps = CHECK + key("g") + ["until:%X:30:2000" % (SYM["cells"] + 3)] + key("c", "d") + ["wait:20"] + key("bryt") + ["wait:60"] + SEE
    (v, s), = mame("stopped", steps)[0]; need(v, status="STOPPED."); compare(v, s, disk="400 KB")
    n = sum(x.count("0") for x in v["cells"]); assert 8 <= n < 60 and "r" not in "".join(v["cells"]), v["cells"]

@test
def results():                      # cells that a real copy will make, on all four shapes
    steps, shapes = [], ((2, 79), (2, 39), (1, 39), (1, 79))
    upper, lower = ("0" * 17 + "12345678" + "0" * 9 + "RRRRRr").ljust(80), ("0" * 16 + "-" * 4 + "8" * 10 + "v" + "w").ljust(79) + "6"
    for sides, end in shapes:
        steps += [poke("cells", *(upper + lower).encode()), poke("sides", sides), poke("end_track", end), poke("errors", 118), poke("seconds", 41, 73), poke("t_redraw", 1), "wait:90"] + SEE
    for v, s in mame("results", steps)[0]: need(v, errors=118, time="73:41"); compare(v, s)
    return "4 shapes"

@test
def listed():                       # L: the tracks with errors, eight at a time, from cells that are put there. Then the grid again
    upper, lower = [bytearray(x.ljust(80).encode()) for x in ("0" * 17 + "12345678" + "0" * 9 + "7", "6" + "0" * 20 + "81")]
    for i in (18, 22): upper[i] |= 0x80
    lower[21] |= 0x80
    steps = key("l") + SEE + [poke("cells", *(upper + lower)), poke("errors", 12), poke("t_redraw", 1), "wait:90"]
    steps += key("l") + ["wait:30"] + SEE + key("l") + ["wait:30"] + SEE + key("l") + ["wait:30"] + SEE + key("l", "bryt") + ["wait:30"] + SEE + key("l", "right", "right", "right", "up") + ["wait:60"] + SEE
    none, first, second, grid, back, shape = mame("listed", steps)[0]
    need(none[0], status=READY); compare(*none)
    need(first[0], status="L = MORE OF THE LIST"); assert len(bad_tracks(first[0])) == 8 and len(bad_tracks(first[0], 1)) == 4, first[0]
    compare(*first, errors_at=bad_tracks(first[0])); need(second[0], status="L = BACK TO THE GRID"); compare(*second, errors_at=bad_tracks(second[0], 1))
    for v, s in (grid, back): need(v, status=READY); compare(v, s)
    need(shape[0], sides=1, errors=0, status=READY); compare(*shape); return "6 pictures"

NEXT, AGAIN = "H = NEXT PAGE  BRYT = BACK", "I = LOOK AGAIN  BRYT = BACK"
@test
def helped():                       # H: every page and round to the first, HJELP is the same. BRYT: the grid and its message
    pages = [0, 1, 2, 3, 0]; steps = []
    for i in range(len(pages)): steps += key("hjelp" if i == 1 else "h") + ["wait:30"] + SEE
    steps += key("bryt") + ["wait:30"] + SEE + key("bryt") + SEE
    *shots, grid, still = mame("helped", steps)[0]
    for n, (v, s) in zip(pages, shots, strict=True): need(v, status=NEXT); compare(v, s, help=n)
    for v, s in (grid, still): need(v, **DEFAULT, status=READY); compare(v, s)
    return f"{len(shots) + 2} pictures"

@test
def informed():                     # I: what is in the drives. The list, the pages and the grid take over from each other
    steps = [poke("cells", *b"0060"), poke("errors", 1), poke("t_redraw", 1), "wait:90"] + key("i") + LOOKED + SEE + key("l") + ["wait:30"] + SEE + key("h") + ["wait:30"] + SEE + key("i") + LOOKED + SEE
    steps += key("right", "right", "right", "up") + ["wait:60"] + SEE
    a, bad, page, b, grid = mame("informed", steps)[0]
    known = facts(open(os.path.join(ROOT, "build", "test.dsk"), "rb").read()), NO_DISK
    for v, s in (a, b): need(v, status=AGAIN); compare(v, s, info=known)
    need(bad[0], status="L = BACK TO THE GRID"); compare(*bad, errors_at=[(2, 0, False, 6)])
    need(page[0], status=NEXT); compare(*page, help=0)
    need(grid[0], sides=1, status=READY); compare(*grid); return "5 pictures"

WHICH, OPTIONS = "FORMAT THE DISK IN WHICH DRIVE?  A / B", "G: FORMAT  BRYT: BACK"
@test
def format_page():                  # F: the drive, the options, and back to the mode, the grid and the message from before
    moves = [(["f"], 0, dict(mode=2)), (["g"], 0, {}), (["left"], 0, dict(target=0)), (["right"], 0, dict(target=1)), (["a"], 1, dict(target=0)), (["b"], 1, dict(target=1)),
        (["right"], 1, dict(format_size=3)), (["right"], 1, dict(format_size=0)), (["right"], 1, dict(format_size=1)), (["left", "left"], 1, dict(format_size=3)), (["down"], 2, {}),
        (["right"], 2, dict(verify=0)), (["a"], 1, dict(target=0)), (["up", "up"], 2, {}), (["left"], 2, dict(verify=1)), (["down"], 0, {}), (["down"], 1, {}),
        (["c", "d", "s", "i", "h", "l", "q"], 1, {})]
    first = [poke("cells", *b"0060"), poke("errors", 1), poke("t_redraw", 1), "wait:90"] + key("space", "l") + ["wait:30"]
    steps = first + sum([key(*keys) + ["wait:40"] + SEE for keys, *_ in moves], []) + key("bryt") + ["wait:40"] + SEE + key("bryt") + ["wait:40"] + SEE
    *shots, back, grid = mame("format_page", steps)[0]; state = dict(DEFAULT, errors=1)
    for (keys, row, change), (v, s) in zip(moves, shots, strict=True):
        state.update(change)
        try: need(v, **state, status=OPTIONS if row else WHICH); compare(v, s, format=row)
        except AssertionError as e: raise AssertionError(f"after {' '.join(keys)}: {e}")
    state["mode"] = 1
    for v, s in (back, grid): need(v, **state, status=READY); compare(v, s)
    return f"{len(shots) + 2} pictures"

@test
def quits():                        # Q: back at TIKO, with its own screen, and the program can start again
    _, snaps, d = mame("quits", key("s") + ["poke:CC06:00"] + key("q") + ["until:CC06:C3:900", "wait:200", "snap", "post:dir\\n", "wait:200", "snap",
        poke("t_ready", 0), "post:tcopy\\n", "until:%X:01:900" % SYM["t_ready"], "wait:10", "snap"])
    v = dict(DEFAULT, cells=(" " * 80,) * 2, status=READY, time="00:00"); compare(v, snaps[2])
    return "look at " + os.path.relpath(snaps[1], ROOT)

if __name__ == "__main__":
    want = sys.argv[1:] or [""]; jobs = [n for n in TESTS if any(w in n for w in want)]
    def one(n):
        try: return n, True, TESTS[n]() or ""
        except Exception as e: return n, False, f"{type(e).__name__}: {e}"
    good = 0
    with ThreadPoolExecutor(max(1, min(8, (os.cpu_count() or 2) // 2))) as pool:
        for n, ok, text in pool.map(one, jobs): good += ok; print("OK    " if ok else "FAILED", n, text, flush=True)
    print(f"{good} of {len(jobs)} passed"); sys.exit(good != len(jobs))
