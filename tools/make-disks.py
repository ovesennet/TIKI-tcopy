"""make-disks.py - makes build/tcopy90.dsk, tcopy200.dsk, tcopy400.dsk and tcopy800.dsk: disks
that start T-COPY by themselves, with TCOPY.COM as their only file. The boot sector is
build/boot.bin from src/boot/boot.asm."""
import importlib.util, os, re
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
BUILD = os.path.join(ROOT, "build")
spec = importlib.util.spec_from_file_location("dsk", os.path.join(ROOT, "tools", "dsk-addfile.py"))
dsk = importlib.util.module_from_spec(spec); spec.loader.exec_module(dsk)

boot = open(os.path.join(BUILD, "boot.bin"), "rb").read()
at = {m[1]: int(m[2], 16) - 0xFB00 for m in re.finditer(r"^(\w+)\s+= \$([0-9A-F]+)", open(os.path.join(BUILD, "boot.map")).read(), re.M)}
assert len(boot) <= 128, f"the boot sector is {len(boot)} bytes, and there is room for 128"
program = open(os.path.join(BUILD, "TCOPY.COM"), "rb").read()

for size, sides in ((92160, 1), (204800, 1), (409600, 2), (819200, 2)):
    image, g = bytearray(b"\xE5" * size), dsk.Geometry(size)
    dsk.add_file(image, g, program, b"TCOPY   COM")
    secs = g.spt // sides
    where = [g.phys(g.block_off(g.dir_blocks) + i) // g.sec for i in range(0, len(program), g.sec)]     # its sectors on the disk
    b = bytearray(boot)
    def put(name, *values): b[at[name]:at[name] + len(values)] = bytes(values)
    place = lambda n: (n // secs // sides, n % secs + 1 + 128 * (n // secs % sides))
    track, sector = place(where[0])
    put("first", sector, track); put("count", len(where)); put("size", g.sec & 255, g.sec >> 8)
    put("step", g.skew); put("last", secs); put("sides", 128 * (sides - 1))
    seen = [(track, sector)]                                                # the way that the boot sector goes
    while len(seen) < len(where):
        t, s = seen[-1]; n = (s & 127) + g.skew; side = s & 128
        if n > secs:
            n -= secs
            if n == 1:
                side ^= 128 * (sides - 1); t += not side
        seen.append((t, n | side))
    assert seen == [place(n) for n in where], size
    image[:len(b)] = b; image[len(b):g.sec] = bytes(g.sec - len(b))
    open(os.path.join(BUILD, f"tcopy{size // 1024}.dsk"), "wb").write(image)
print(f"boot sector {len(boot)} bytes, TCOPY.COM in {len(program) // 1024 + 1} KB")
