"""make-gfx.py - makes build/gfx/*.bin and look.asm from the design in screen.py: the picture
and the lamps and disks (packed), the palette, the colours and all texts that never change,
with their places."""
import os, subprocess, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import screen as S

OUT = os.path.join(S.ROOT, "build", "gfx")
Z88DK = os.getenv("Z88DK_BIN", r"C:\z88dk\bin")
NAMES = list(S.COLOURS); assert len(NAMES) == 4


def vram(s, bx=0, y=0, bw=128, h=256):
    """A part of the layout as it is in video RAM: the leftmost pixel in the low bits."""
    bx += S.LEFT
    look = {S.rgb(v): i for i, v in enumerate(S.COLOURS.values())}
    return bytes(sum(look[s.px[x * s.pp + i, j]] << i * 4 for i in range(s.pp)) for j in range(y, y + h) for x in range(bx, bx + bw))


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


def texts(draw):
    """Asm lines for the texts a function draws: line, byte, pixel, colour, text."""
    s = S.Screen(draws=False); draw(s)
    return [f'    defb {y}, {b}, {p}, COL_{col.upper()}, "{t}", 0' for y, b, p, col, t in s.log] + ["    defb 255"]


def place(name, draw):
    """Equates for the byte and the pixel where a text goes."""
    s = S.Screen(draws=False); draw(s); _, b, p, *_ = s.log[-1]
    return [f"{name} equ {b}", f"{name}_DOT equ {p}"]


os.makedirs(OUT, exist_ok=True)
s = S.Screen(); S.picture(s); pic = pack(vram(s, -S.LEFT), "picture")
parts = []
for on, v in ((0, 0), (1, 0), (1, 1)): s = S.Screen(); S.bulb(s, 0, 0, on, v); parts.append(vram(s, 0, 0, 5, 13))
for on in (0, 1):                   # on their own line: the shades go by the screen's lines
    s = S.Screen(); S.disk(s, 0, S.DISK_Y, None, on); parts.append(vram(s, 0, S.DISK_Y, S.DISK_W, S.DISK_H))
parts = [pack(p, f"sprite{i}") for i, p in enumerate(parts)]
places = place("AT_CELL", lambda s: s.text(S.CELL_TEXT, 0, "0", "grey")) + place("AT_NAME", lambda s: S.disk(s, 0, 0, "A:")) + place("AT_TIME", lambda s: s.text(48 + s.width("TIME "), 0, "0", "grey"))
lists = (("labels", S.labels), ("upper", lambda s: S.grid_texts(s, 0, "UPPER SIDE", 4)), ("lower", lambda s: S.grid_texts(s, 1, "LOWER SIDE", 4)),
         ("single", lambda s: (S.grid_texts(s, 0, "SINGLE SIDE", 4), S.legend(s))),
         ("rows0", lambda s: S.grid_rows(s, 0, range(4, 8))), ("rows1", lambda s: S.grid_rows(s, 1, range(4, 8))), ("heads", S.list_heads))
# A colour is a byte in video RAM with two pixels of it. COL_LINE has only the first one.
colours = [(f"COL_{n.upper()}", i * 0x11) for i, n in enumerate(NAMES)] + [("COL_LINE", NAMES.index("grey"))]
asm = ["; Made by tools/make-gfx.py from tools/screen.py.", "    PUBLIC palette4, picture, sprites, " + ", ".join(n for n, _ in lists),
       "    PUBLIC " + ", ".join(n for n, _ in colours), "    PUBLIC " + ", ".join(p.split()[0] for p in places)]
asm += [f"{n} equ {v}" for n, v in colours] + places
asm += ["    SECTION data", "palette4:", "    defb " + ", ".join(map(str, S.COLOURS.values())), "picture:", '    BINARY "../build/gfx/picture.bin"',
        "sprites:", "    defw " + ", ".join(f"sprite{i}" for i in range(5))]
for i in range(5): asm += [f"sprite{i}:", f'    BINARY "../build/gfx/sprite{i}.bin"']
for name, f in lists: asm += [f"{name}:"] + texts(f)
print(f"picture {len(pic)} bytes, lamps and disks {sum(map(len, parts))}")
open(os.path.join(OUT, "look.asm"), "w").write("\n".join(asm) + "\n")
