"""run.py - tests the disk driver with DT.COM in MAME. Run build.ps1 first.
   python tests/disk/run.py [part of a test's name]"""
import os, random, re, shutil, subprocess, sys
from concurrent.futures import ThreadPoolExecutor
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import flux
ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
MAME = os.getenv("MAME", r"C:\mame287\mame.exe")
OUT = os.path.join(ROOT, "build", "test")
SYM = {m[1]: int(m[2], 16) for m in re.finditer(r"^(\w+)\s+= \$([0-9A-F]+)", open(os.path.join(ROOT, "build", "dt.map")).read(), re.M)}
LOG = 0xA000

def content(kb, seed=1):
    """A disk full of noise, with an empty directory where the format has it."""
    sides, tracks, secs, z, _ = flux.FORMATS[kb]
    d = bytearray(random.Random(seed).randbytes(sides * tracks * secs * (128 << z)))
    at = {90: 0x1B00}.get(kb, 0x2800); d[at:at + 2048] = b"\xE5" * 2048
    return bytes(d)

def mame(name, command, a=None, b=None, drives=("525qd", "525qd"), seconds=200, protect=(), more=(), trace=os.getenv("FDC")):
    """Runs DT. a, b: the disk in each drive when it starts to work: bytes = a .dsk, a
    dict = flux, "" = none; a = None leaves the system disk there. Returns the text, the
    seconds it took, and the two files as they are afterwards."""
    d = os.path.join(OUT, name)
    if os.path.isdir(d):
        for f in os.listdir(d): os.chmod(os.path.join(d, f), 0o666)
        shutil.rmtree(d)
    os.makedirs(d); system = os.path.join(d, "system.dsk"); shutil.copy(os.path.join(ROOT, "build", "test.dsk"), system)
    files = []
    for i, disk in enumerate((a, b)):
        path = None
        if disk is None and i == 0: path = system
        elif isinstance(disk, bytes): path = os.path.join(d, "ab"[i] + ".dsk"); open(path, "wb").write(disk)
        elif isinstance(disk, dict) and drives[i] != "525qd": path = os.path.join(d, "ab"[i] + ".imd"); flux.write_imd(path, disk)
        elif isinstance(disk, dict): path = os.path.join(d, "ab"[i] + ".mfi"); flux.write(path, disk, 84)
        if i in protect: os.chmod(path, 0o444)
        files.append(path)
    log = os.path.join(d, "log.txt")
    steps = ["until:CC06:C3:900", "wait:150", f"post:dt {command}\\n", "until:%X:5A:1500" % SYM["t_ready"], "wait:20"]
    if a is not None: steps.append("disk:0|" + (files[0] or ""))
    steps += ["wait:20", *(["fdc", "writes:%X:18" % SYM["fd_errors"], "writes:%X:1" % SYM["fd_status"]] if trace else []), "time", "post:\\n", "until:%X:01:%d" % (SYM["t_done"], seconds * 50), "time", "text:%X" % LOG, *more, "quit"]
    env = dict(os.environ, TIKI_MAME_LOG=log, TIKI_MAME_STEPS=";".join(steps))
    p = subprocess.Popen([MAME, "tiki100", "-rompath", os.path.join(ROOT, "roms"), "-flop1", system, *(["-flop2", files[1]] if files[1] else []),
        "-slot1", "", "-slot2", "", "-fd1797:0", drives[0], "-fd1797:1", drives[1], "-skip_gameinfo", "-video", "none",
        "-keyboardprovider", "none", "-mouseprovider", "none", "-snapshot_directory", d, "-seconds_to_run", str(seconds + 60),
        "-nothrottle", "-sound", "none", "-autoboot_script", os.path.join(ROOT, "tools", "mame-drive.lua")], env=env, cwd=os.path.dirname(MAME),
        stdout=open(os.path.join(d, "out.txt"), "w"), stderr=subprocess.STDOUT)
    try: p.wait(400)
    except subprocess.TimeoutExpired: p.kill(); raise RuntimeError("MAME did not finish")
    text = open(log, encoding="latin-1").read()
    if p.returncode: print(name, "MAME exit code", hex(p.returncode & 0xFFFFFFFF))
    if "disk failed" in text or "text <<" not in text: raise RuntimeError(f"see {log}")
    out = re.search(r"text <<(.*?)>>", text, re.S)[1].split("BRYT to stop.\n", 1)[-1].replace("Put the system disk in A: and press RETURN.", "")
    if "timed out" in text: raise RuntimeError("DT did not finish: " + out[-300:])
    t = [float(x.replace(",", ".")) for x in re.findall(r"^time ([\d.,]+)", text, re.M)]
    return out.strip(), t[1] - t[0], files

def digits(text, sides):
    """The grid as {(track, side): digit}."""
    rows = [r for r in text.split("\n") if re.fullmatch(r"( \d+)+", r)]
    cells = "".join(rows).split()
    return {(t, s): int(c[s]) for t, c in enumerate(cells) for s in range(len(c))}
summed = lambda data: "%04X" % (sum(data) & 0xFFFF)

def same(path, kb, image, spacing=1, skip=()):
    """What is wrong with the disk in a file, compared with a plain image. '' = nothing."""
    if path.endswith(".dsk"):
        got = bytearray(open(path, "rb").read())
        if kb == 90:                # MAME's own table has sector 12 twice and no 18, so
            image = bytearray(image)    # 13-17 are saved one place late, and 18 not at all
            for t in range(0, 92160, 2304):
                image[t + 13 * 128:t + 2304] = image[t + 12 * 128:t + 2176]
                image[t + 12 * 128:t + 13 * 128] = got[t + 12 * 128:t + 13 * 128]
        return "" if got == image else "the image differs"
    want, got = flux.make(kb, image, spacing), flux.read(path)
    for (c, h), (fm, track) in want.items():
        for s in track:
            if (c, h) in skip: continue
            if got[c, h].get(s["n"]) != (s["t"], s["s"], s["z"], s["data"], True): return f"cylinder {c} side {h} sector {s['n']} differs"
    return ""

TESTS = {}
def test(f): TESTS[f.__name__] = f; return f
def need(ok, *what):
    if not ok: raise AssertionError(" ".join(map(str, what)))

def reads(name, kb, disk, drive="525qd", extra="", bad={}, seconds=200, sides=None):
    text, t, _ = mame(name, "r b", b=disk, drives=("525qd", drive), seconds=seconds)
    need(f"{kb} KB{extra}\n" in text, text)
    grid = digits(text, 0); sides, tracks = flux.FORMATS[kb][:2]
    need(len(grid) == sides * tracks, "tracks:", len(grid), text)
    need({k: v for k, v in grid.items() if v} == bad, "errors:", {k: v for k, v in grid.items() if v}, "not", bad)
    if not bad: need("Sum " + summed(content(kb)) in text, "wrong sum", text)
    return f"{t:.0f} s"
def flux_of(kb, **a): return flux.make(kb, content(kb), **a)
DOUBLE = ", 40-track disk in 80-track drive"
def reader(name, *a, **k): TESTS["read_" + name] = lambda: reads("read_" + name, *[x() if callable(x) else x for x in a], **k)
reader("90", 90, lambda: flux_of(90))
for kb in (200, 400, 800): reader(str(kb), kb, lambda kb=kb: content(kb))
for kb in (90, 200, 400):
    reader(f"{kb}_40tracks", kb, lambda kb=kb: flux_of(kb), drive="525dd")
    reader(f"{kb}_doublestep", kb, lambda kb=kb: flux_of(kb, spacing=2), extra=DOUBLE)
reader("200_oneside", 200, lambda: flux_of(200), drive="525ssdd")

def break_up(t, s, track):
    by = {x["n"]: x for x in track}
    if (t, s) == (5, 0): by[3]["dcrc"] = 1
    if (t, s) == (6, 1): track.remove(by[7])
    if (t, s) == (7, 0): return None
    if (t, s) == (8, 1): by[1]["hcrc"] = 1
    if (t, s) == (9, 0): by[10]["nodata"] = 1
    if (t, s) == (10, 1):
        for x in track: x["t"] = 11
    if (t, s) == (39, 1): by[10]["dcrc"] = 1
    return track
reader("errors", 400, lambda: flux_of(400, change=break_up),
       bad={(5, 0): 6, (6, 1): 1, (7, 0): 2, (8, 1): 4, (9, 0): 3, (10, 1): 5, (39, 1): 6}, seconds=300)
@test
def detect_old_side():
    disk = flux_of(200); old = flux.make(400, content(400, 2))
    disk.update({k: v for k, v in old.items() if k[1] == 1})
    # a 200 KB disk with files: its directory on track 2
    text, _, _ = mame("detect_old_side", "i b", b=with_files(disk))
    need("200 KB, old headers on side 1" in text, text)
def with_files(disk):
    for s in disk[2, 0][1]:
        if s["n"] == 1: s["data"] = b"\0PROGRAM COM\0\0\0\x08" + bytes([2] + [0] * 15) + b"\xE5" * 480
    return disk
@test
def detect_blank():
    text, _, _ = mame("detect_blank", "i b", b={}); need("Not formatted" in text, text)
@test
def detect_foreign():               # an IBM PC-like disk with 256-byte sectors
    d = {(c, 0): (False, [dict(t=c, s=0, n=n, z=1, data=bytes(256)) for n in range(1, 17)]) for c in range(40)}
    text, _, _ = mame("detect_foreign", "i b", b=d); need("Not a TIKI format" in text, text)
@test
def detect_nodisk():
    text, t, _ = mame("detect_nodisk", "i b"); need("Error 1" in text, text); return f"{t:.1f} s"
@test
def detect_protected():
    text, _, _ = mame("detect_protected", "i b", b=content(400), protect=[1]); need("400 KB, write protected" in text, text)

def formats(name, kb, disk, drive="525qd", spacing=1, error=None, protect=()):
    text, t, f = mame(name, f"f b {kb}", b=disk, drives=("525qd", drive), seconds=300, protect=protect)
    if error:
        need(f"Error {error}" in text, text); return
    need("0 bad." in text and text.endswith("OK"), text)
    wrong = same(f[1], kb, b"\xE5" * len(content(kb)), spacing); need(not wrong, wrong)
    return f"{t:.0f} s"
def formatter(name, *a, **k): TESTS["format_" + name] = lambda: formats("format_" + name, *[x() if callable(x) else x for x in a], **k)
formatter("90_doublestep", 90, dict, spacing=2)
formatter("200_doublestep", 200, dict, spacing=2)
formatter("400_doublestep", 400, dict, spacing=2)
formatter("800", 800, dict)
# In 40-track drives only .dsk can be written; MAME puts it in and reads it back.
formatter("90_40tracks", 90, lambda: content(90, 3), drive="525dd")
formatter("200_oneside", 200, lambda: content(200, 3), drive="525ssdd")
formatter("400_40tracks", 400, lambda: content(400, 3), drive="525dd")
formatter("800_dsk", 800, lambda: content(800, 3))
formatter("400_oneside", 400, lambda: content(200, 3), drive="525ssdd", error=12)
formatter("800_40tracks", 800, lambda: content(400, 3), drive="525dd", error=11)
formatter("protected", 400, lambda: content(400), drive="525dd", protect=[1], error=2)

def copies(name, kb, a, b, drives, spacing=1, seconds=300):
    text, t, f = mame(name, "c a b", a=a, b=b, drives=drives, seconds=seconds)
    need(text.endswith("OK") and "0 bad." in text, text)
    wrong = same(f[1], kb, content(kb), spacing); need(not wrong, wrong)
    return f"{t:.0f} s"
def copier(name, *a, **k): TESTS["copy_" + name] = lambda: copies("copy_" + name, a[0], *[x() if callable(x) else x for x in a[1:]], **k)
DD, QD = ("525dd", "525dd"), ("525qd", "525qd")
copier("90", 90, lambda: flux_of(90), lambda: content(90, 3), DD)
copier("90_doublestep", 90, lambda: flux_of(90), dict, ("525dd", "525qd"), spacing=2)
copier("200", 200, lambda: content(200), lambda: content(200, 3), DD)
copier("400", 400, lambda: content(400), lambda: content(400, 3), DD)
copier("800", 800, lambda: content(800), lambda: content(800, 3), QD)
copier("400_doublestep", 400, lambda: content(400), dict, ("525dd", "525qd"), spacing=2)
@test
def copy_damaged():                 # part of a track cannot be written
    text, _, f = mame("copy_damaged", "c a b", a=content(200), b={(24, 0): ("damaged", .3, .4)}, drives=("525dd", "525qd"), seconds=300)
    need("1 bad." in text, text)
    wrong = same(f[1], 200, content(200), 2, skip=[(24, 0)]); need(not wrong, wrong)
    return re.search(r"\n( \S+){10}\n( \S+){10}\n", text)[0].split()[12] + " in the grid"

@test
def tiko_reads_copy():              # after DT, TIKO lists the copy: 90 KB, two steps a track
    image = os.path.join(OUT, "files90.dsk"); os.makedirs(OUT, exist_ok=True); open(image, "wb").write(content(90))
    subprocess.run([sys.executable, "-I", os.path.join(ROOT, "tools", "dsk-addfile.py"), image, os.path.join(ROOT, "build", "DT.COM"),
        "--name", "COPYTEST.COM", "--replace"], check=True, stdout=subprocess.DEVNULL)
    text, _, f = mame("tiko_reads_copy", "c a b", a=flux.make(90, open(image, "rb").read()), b={}, drives=("525dd", "525qd"),
        more=["disk:0|" + os.path.join(OUT, "tiko_reads_copy", "system.dsk"), "wait:50", "post:\\n", "wait:300", "post:dir b:\\n", "wait:250", "snap"])
    return "see the picture in build/test/tiko_reads_copy"

if __name__ == "__main__":
    want = sys.argv[1:] or [""]
    jobs = [n for n in TESTS if any(w in n for w in want)]
    def one(n):
        try: return n, True, TESTS[n]() or ""
        except Exception as e: return n, False, f"{type(e).__name__}: {e}"
    jobs.sort(key=lambda n: ("800" not in n, "copy" not in n, "errors" not in n)); good = 0
    with ThreadPoolExecutor(max(1, min(8, (os.cpu_count() or 2) // 2))) as pool:
        for n, ok, text in pool.map(one, jobs):
            good += ok; print("OK    " if ok else "FAILED", n, text, flush=True)
    print(f"{good} of {len(jobs)} passed"); sys.exit(good != len(jobs))
