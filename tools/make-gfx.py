"""make-gfx.py - makes build/gfx/*.bin and look.asm from the design in screen.py:
for each colour mode the picture and the lamps and disks (packed), the palette, the
colours and all texts that never change, with their places."""
import os, subprocess, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import screen as S

OUT = os.path.join(S.ROOT, "build", "gfx")
Z88DK = os.getenv("Z88DK_BIN", r"C:\z88dk\bin")
NAMES = list(S.P16); assert len(NAMES) == 16
PAL4 = list(S.P4)


def vram(s, bx=0, y=0, bw=128, h=256):
    """A part of the layout as it is in video RAM: the leftmost pixel in the low bits."""
    bx += S.LEFT
    bits = 8 // s.pp
    look = {S.rgb(v): i for i, v in reversed(list(enumerate((S.P16 if s.c == 16 else S.P4).values())))}
    return bytes(sum(look[s.px[x * s.pp + i, j]] << i * bits for i in range(s.pp)) for j in range(y, y + h) for x in range(bx, bx + bw))


def pack(data, name):
    """To build/gfx/<name>.bin in the ZX0 format, with the packer that comes with z88dk. It is
    slow, so what has not changed since the last time is not packed again."""
    raw, packed = os.path.join(OUT, name + ".raw"), os.path.join(OUT, name + ".bin")
    if not (os.path.exists(raw) and os.path.exists(packed) and open(raw, "rb").read() == data):
        if os.path.exists(raw): os.remove(raw)
        open(raw + "x", "wb").write(data)
        subprocess.run([os.path.join(Z88DK, "z88dk-zx0"), "-f", raw + "x", packed], check=True, stdout=subprocess.DEVNULL)
        os.replace(raw + "x", raw)
    out = open(packed, "rb").read()
    assert unpack(out) == data, "the packer makes another version of the format"
    return out


def unpack(p):
    """As unpack in video.asm: version 1 of the format."""
    out, at, bits, last = bytearray(), 0, [], 1
    def byte(): nonlocal at; at += 1; return p[at - 1]
    def bit():
        if not bits: b = byte(); bits.extend(b >> i & 1 for i in range(8))
        return bits.pop()
    def number(n=1):
        while not bit(): n = n * 2 + bit()
        return n
    def copy(n):
        for _ in range(n): out.append(out[-last])
    plain = True
    while True:
        if plain: out.extend(byte() for _ in range(number()))
        new = bit()
        if plain and not new: copy(number()); plain = False; continue
        if not new: plain = True; continue
        high = number()
        if high == 256: return bytes(out)
        low = byte(); last = high * 128 - (low >> 1)
        copy(2 if low & 1 else 1 + number(2 + bit())); plain = False


def colour(c, name):
    """A colour as four bytes, for the lines 0-3, 4-7 and so on."""
    if c == 16: return bytes([NAMES.index(name) * 0x11] * 4)
    s = S.Screen(c); s.rect(0, 0, 1, 4, name)
    return vram(s, 0, 0, 1, 4)


def thin_line(c):
    """The same for one more colour, COL_LINE: only the first pixel is blue."""
    s = S.Screen(c); s.rect(0, 0, 1 / s.pp, 4, "blue")
    return vram(s, 0, 0, 1, 4)


def texts(c, draw):
    """Asm lines for the texts a function draws: line, byte, pixel, colour (+128 = wide), text."""
    s = S.Screen(c, draws=False); draw(s)
    return [f'    defb {y}, {b}, {p}, {NAMES.index('g5' if col == 'grey' else col) + 128 * wide}, "{t}", 0' for y, b, p, col, wide, t in s.log] + ["    defb 255"]


def place(c, draw):
    s = S.Screen(c, draws=False); draw(s); _, b, p, *_ = s.log[-1]
    return f"{b}, {p}"


os.makedirs(OUT, exist_ok=True)
asm = ["; Made by tools/make-gfx.py from tools/screen.py.", "    PUBLIC look16, look4, dark16, " + ", ".join("COL_" + n.upper() for n in NAMES + ["LINE"]), "    SECTION data"]
asm += [f"COL_{n.upper()} equ {i}" for i, n in enumerate(NAMES + ["LINE"])]
asm += ["dark16:", "    defb " + ", ".join(str(S.DARK[n]) for n in NAMES)]
for c in (16, 4):
    s = S.Screen(c); S.picture(s)
    pic = pack(vram(s, -S.LEFT), f"pic{c}")
    parts = []
    for on, v in ((0, 0), (1, 0), (1, 1)): s = S.Screen(c); S.bulb(s, 0, 0, on, v); parts.append(vram(s, 0, 0, 5, 13))
    for on in (0, 1):               # on their own line: the dither goes by the screen's lines
        s = S.Screen(c); S.disk(s, 0, S.DISK_Y, None, on); parts.append(vram(s, 0, S.DISK_Y, S.DISK_W, S.DISK_H))
    parts = [pack(p, f"spr{c}_{i}") for i, p in enumerate(parts)]
    pal = [S.P16[n] for n in NAMES] if c == 16 else list(S.P4.values()) * 4
    L = f"_{c}"
    pp = S.Screen(c).pp
    first = (15 if c == 16 else 3)
    line = colour(c, "g4" if c == 16 else "grey")[0]
    asm += [f"look{c}:                         ; as LK_ in tcopy.inc",
            f"    defb {0x30 if c == 16 else 0x20}, {pp}, {int(c == 4)}, {line}, {line & first}, {255 ^ first}",
            f"    defb " + place(c, lambda s: s.text(S.CELL_TEXT[c], 0, "0", "g5")) + ", " + place(c, lambda s: S.disk(s, 0, 0, "A:"))
            + ", " + place(c, lambda s: s.text(48 + s.width("TIME "), 0, "0", "g5")) + f", COL_{'BLACK' if c == 16 else 'G5'}",
            f"    defw expand{L}, colours{L}, palette{L}, picture{L}, sprites{L}, labels{L}",
            f"    defw upper{L}, lower{L}, single{L}, rows0{L}, rows1{L}, heads{L}",
            f"palette{L}:", "    defb " + ", ".join(map(str, pal)),
            f"colours{L}:"] + ["    defb " + ", ".join(map(str, x)) for x in [colour(c, n) for n in NAMES] + [thin_line(c)]]
    bits = 8 // pp                  # the pixels of a byte -> its bits
    asm += [f"expand{L}:", "    defb " + ", ".join(str(sum((2 ** bits - 1) << i * bits for i in range(pp) if v >> (pp - 1 - i) & 1)) for v in range(2 ** pp)),
            f"picture{L}:", f'    BINARY "../build/gfx/pic{c}.bin"', f"sprites{L}:", "    defw " + ", ".join(f"spr{L}_{i}" for i in range(5))]
    for i in range(5): asm += [f"spr{L}_{i}:", f'    BINARY "../build/gfx/spr{c}_{i}.bin"']
    for name, f in (("labels", S.labels), ("upper", lambda s: S.grid_texts(s, 0, "UPPER SIDE", 4)), ("lower", lambda s: S.grid_texts(s, 1, "LOWER SIDE", 4)),
                    ("single", lambda s: (S.grid_texts(s, 0, "SINGLE SIDE", 4), S.legend(s))),
                    ("rows0", lambda s: S.grid_rows(s, 0, range(4, 8))), ("rows1", lambda s: S.grid_rows(s, 1, range(4, 8))), ("heads", S.list_heads)):
        asm += [f"{name}{L}:"] + texts(c, f)
    print(f"{c} colours: picture {len(pic)} bytes, lamps and disks {sum(map(len, parts))}")
open(os.path.join(OUT, "look.asm"), "w").write("\n".join(asm) + "\n")
