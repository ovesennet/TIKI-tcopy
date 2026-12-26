"""screen.py - the design of T-COPY's screen, and a model of what the program shows.

Both screen modes share one layout, measured in video RAM bytes (128 a line) and
lines: a byte is 2 pixels in 16 colours and 4 pixels in 4 colours. make-gfx.py takes
the pictures and the places of the texts from here, make-picture.py draws the README's,
and the tests compare the program's screen with draw(), pixel for pixel.
"""
import functools, os
from PIL import Image, ImageDraw, ImageFilter

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
VERSION = open(os.path.join(ROOT, "VERSION")).read().split()[0]
ROM = os.getenv("TIKI_ROM", os.path.join(ROOT, "roms", "tiki100", "tikirom-2.03w.u10"))

# RRRGGGBB
P16 = dict(black=0x00, g1=0x49, g2=0x6D, g3=0x92, g4=0xB6, g5=0xDB, white=0xFF, green=0x30, lime=0x5C,
           blue=0x0F, red=0xE4, orange=0xF0, yellow=0xF8, brown=0x64, key=0x5C, button_key=0xFF)
# The two last look like lime and white, and are only for the letters that are keys: in the dark palette those stand out.
DARK = dict(black=0x00, g1=0x20, g2=0x40, g3=0x40, g4=0x60, g5=0x80, white=0xA0, green=0x40, lime=0x80,
            blue=0x60, red=0xC0, orange=0x60, yellow=0x80, brown=0x00, key=0xE9, button_key=0xE9)
P4 = dict(black=0x00, grey=0xDB, green=0x38, red=0xE8)
MAP4 = dict(black="black", grey="grey", g1="d1", g2="d2", g3="d2", g4="d3", g5="grey", white="grey", green="green", lime="green",
            blue="grey", red="red", orange="red", yellow="red", brown="d1", key="green", button_key="green")
rgb = lambda b: tuple(round(v * 255 / m) for v, m in ((b >> 5, 7), (b >> 2 & 7, 7), (b & 3, 3)))
BAYER = [[0, 8, 2, 10], [12, 4, 14, 6], [3, 11, 1, 9], [15, 7, 13, 5]]


@functools.cache
def font():
    """The TIKI's letters, as T-COPY draws them. The ROM is read only when a text is drawn."""
    rom, at, out = open(ROM, "rb").read(), 0x1A19, {}
    for ch in range(32, 128):
        _, n = rom[at], rom[at + 1]
        out[chr(ch)] = [r >> 1 & 0x7C for r in (list(rom[at + 2:at + 2 + n]) + [0] * 8)[:8]]
        at += 2 + n
    # Our own 0: the ROM's is only four dots wide, which cannot be in the middle of a cell.
    out["0"] = [int(r, 2) << 2 for r in ("01110", "10001", "10001", "10001", "10001", "10001", "01110", "00000")]
    return out


LEFT = 4                # bytes: the layout is 120 of 128 wide, and this puts it in the middle
RIGHT = {16: 120.5, 4: 120.25}  # where everything ends: one pixel past 120, with the grid's last line


class Screen:
    def __init__(self, colours, dark=False, draws=True):     # dark: only in 16 colours. draws=False: texts are only logged
        self.c, self.p16 = colours, DARK if dark else P16
        self.draws = draws
        self.pp = 2 if colours == 16 else 4                  # pixels in a byte
        self.w = 128 * self.pp
        self.im = Image.new("RGB", (self.w, 256))
        self.px = self.im.load()
        self.log = []                                        # the texts: (y, byte, pixel in it, colour, wide, text)

    def dot(self, x, y, name):                               # x in the layout, LEFT bytes into the screen
        x += LEFT * self.pp
        if not (0 <= x < self.w and 0 <= y < 256):
            return
        if self.c == 16:
            self.px[x, y] = rgb(self.p16[name])
        else:
            m = MAP4[name]
            if m[0] == "d" and m[1:].isdigit():
                m = "grey" if BAYER[y & 3][x & 3] < int(m[1]) * 4 else "black"
            self.px[x, y] = rgb(P4[m])

    def rect(self, bx, y, bw, h, name):                      # x and width in bytes
        for j in range(y, y + h):
            for i in range(round(bx * self.pp), round((bx + bw) * self.pp)):
                self.dot(i, j, name)

    def box(self, bx, y, bw, h, light="g5", dark="g3"):
        t = 1 if self.c == 16 else 2
        x0, x1 = round(bx * self.pp), round((bx + bw) * self.pp)
        for i in range(x0, x1):
            self.dot(i, y, light); self.dot(i, y + h - 1, dark)
        for j in range(y, y + h):
            for k in range(t):
                self.dot(x0 + k, j, light); self.dot(x1 - 1 - k, j, dark)

    def text(self, bx, y, s, name, wide=False):
        x = int(bx * self.pp + .5)
        self.log.append((y, x // self.pp, x % self.pp, name, bool(wide), s))
        if not self.draws: return
        sx = 2 if wide else 1
        for ch in s:
            for j, row in enumerate(font()[ch]):
                for i in range(6):
                    if row >> (6 - i) & 1:
                        for a in range(sx):
                            self.dot(x + i * sx + a, y + j, name)
            x += 6 * sx

    def width(self, s, wide=False):
        return len(s) * 6 * (2 if wide else 1) / self.pp

    def centre(self, bx, bw, y, s, name, **k):
        self.text(bx + (bw - self.width(s, k.get("wide"))) / 2, y, s, name, **k)

    def picture(self, im, bx, y, names):
        """A grey picture (L) and mask, in greys from the palette, dithered."""
        g, mask = im
        for j in range(g.height):
            for i in range(g.width):
                if mask.getpixel((i, j)) > 110:
                    v = g.getpixel((i, j)) / 255 * (len(names) - 1)
                    n = int(v); n += (v - n) > (BAYER[j & 3][i & 3] + .5) / 16
                    self.dot(round(bx * self.pp) + i, y + j, names[min(n, len(names) - 1)])


def letters(W, H):
    """T-COPY in our own heavy letters, as a mask."""
    m = Image.new("L", (1180, 220)); d = ImageDraw.Draw(m); T = 76           # T = stroke
    d.rectangle((2, 4, 204, 66), 255); d.rectangle((65, 4, 65 + T, 215), 255)
    d.rectangle((212, 88, 288, 142), 255)
    def ring(x, w, close=True):
        d.ellipse((x, 0, x + w, 219), 255); d.ellipse((x + T, 60, x + w - T, 159), 0)
        if not close: d.polygon([(x + w / 2 + 6, 110), (x + w + 2, 80), (x + w + 2, 140)], 0)
    ring(294, 218, False); ring(516, 228)
    d.rounded_rectangle((752, 4, 948, 142), 66, 255); d.rectangle((752, 4, 752 + T, 215), 255)
    d.rounded_rectangle((752 + T, 54, 884, 94), 20, 0); d.rectangle((752 + T, 54, 850, 94), 0)
    d.polygon([(938, 4), (1024, 4), (1062, 72), (1100, 4), (1179, 4), (1100, 138), (1100, 215), (1024, 215), (1024, 138)], 255)
    return m.resize((W, H), Image.LANCZOS)


def logo(w, h):
    """Bevelled steel letters, drawn large and scaled down."""
    k = 6; W, H = 256 * k, h * k
    m = letters(W, H)
    g = Image.new("L", (W, H))
    px = g.load()
    for y in range(H):
        for x in range(W):
            t = ((x + y * 1.3) / (W / 7)) % 1
            px[x, y] = int(105 + 120 * abs(2 * t - 1))
    e = 2 * k
    inner = m.filter(ImageFilter.MinFilter(2 * e + 1))
    hi = Image.new("L", (W, H), 255); lo = Image.new("L", (W, H), 45)
    up = Image.new("L", (W, H)); up.paste(inner, (-e, -e))
    edge = Image.eval(inner, lambda v: 255 - v)
    dn = Image.new("L", (W, H)); dn.paste(m, (e // 2, e // 2))
    out = Image.composite(g, hi, inner)
    shade = Image.composite(Image.new("L", (W, H), 0), edge, dn)     # lit from the upper left
    out = Image.composite(hi, Image.composite(g, lo, inner), Image.composite(shade, Image.new("L", (W, H)), m))
    return out.resize((w, h), Image.LANCZOS), m.resize((w, h), Image.LANCZOS)


def rivets(s, bx, y, bw, h):
    n = round(bw / 5)
    for i in range(n):
        for j in range(h // 8):
            if i in (0, n - 1) or j in (0, h // 8 - 1):
                x, yy = bx + i * (bw - 4.5) / (n - 1), y + j * 8
                s.rect(x, yy, 4.5, 7, "g1"); s.rect(x + 1, yy + 1, 2.5, 5, "g3"); s.rect(x + 1, yy + 1, 1.5, 3, "g5")


def bulb(s, bx, y, on, v=False):
    """A lamp, 5 bytes x 13 lines. v: with a V on it. Six dots wide, since the lamp has an
    even width, which the font's five cannot be in the middle of."""
    a, b, c = ("yellow", "orange", "white") if on else ("g3", "g2", "g4")
    if s.c == 4: a, b, c = ("red", "red", "grey") if on else ("g2", "g2", "g2")
    for j, (o, w) in enumerate(((1, 3), (.5, 4), (0, 5), (0, 5), (0, 5), (0, 5), (.5, 4), (1, 3), (1, 3))):
        s.rect(bx + o, y + j, w, 1, a if j < 6 else b)
    for j in (10, 12): s.rect(bx + 1, y + j, 3, 1, "g4")
    if not v: s.rect(bx + 1, y + 1, .5, 3, c); return
    for j, row in enumerate(("#    #", "#    #", " #  # ", " #  # ", "  ##  ", "  ##  ")):
        for i, dot in enumerate(row):
            if dot == "#": s.rect(bx + 1 + i / 2, y + 1 + j, .5, 1, "red" if s.c == 16 else "grey")


DISK_X, DISK_Y, DISK_W, DISK_H = 1, 126, 13, 32        # from the drive's first byte; about square on a real screen


def disk(s, bx, y, name, active=True):
    """A 5.25 inch disk: label, hub, index hole, head slot, and the notch on the right."""
    c16 = s.c == 16
    paper = ("g5" if active else "g3") if c16 else ("grey" if active else "black")
    ring = ("g5" if active else "g2") if c16 else ("grey" if active else "g2")
    w = DISK_W * s.pp
    def look(u, v):                                     # u, v = 0-32 across and down
        if u > 30 and 6 <= v < 10: return "black"                               # write protect notch
        if v >= 31 and (11 < u < 12.6 or 19.4 < u < 21): return "black"         # the two small ones
        if 2 < u < 24 and 2 <= v < 12: return "green" if active and v < 4 else paper
        d = ((u - 16) ** 2 + (v - 17.5) ** 2) ** .5
        if d < 3.2: return "black"
        if d < 5.3: return ring
        if ((u - 23.5) ** 2 + (v - 17.5) ** 2) ** .5 < 1.1: return "black"
        if abs(u - 16) < 2.2 and 24 <= v < 31 - (abs(u - 16) > 1.2): return "brown" if c16 and active else "black"
        if v < 1 or u < 32 / w * (1 if c16 else 2): return "g3" if c16 else "grey"
        if v >= 31 or u > 32 - 32 / w * (1 if c16 else 2): return "g2" if c16 else "grey"
        return "g1"
    for j in range(DISK_H):
        for i in range(w): s.dot(round(bx * s.pp) + i, y + j, look((i + .5) * 32 / w, j + .0))
    if name: s.text(bx + (2.5 if c16 else 2.25), y + 4, name, "black" if c16 or active else "grey", wide=not c16)


CELL = 4                                        # bytes
GRID_X = (36, 80)                               # first cell of the upper and lower side
GRID_Y = 116
CELL_TEXT = {16: 1, 4: 1.5}                     # the digit in a cell: in the middle, between the lines
LABEL = {16: "g4", 4: "grey"}
FIELDS = ((2, 25, "MODE", 1), (29, 14, "START", 0), (45, 10, "END", 0), (57, 16, "SIDE", 1), (75, 20, "VERIFY", 1), (97, 21, "TARGET", 1))
MODES = ("COPY", "USED", "FORMAT", "CHECK")
COPY_SIZES, FORMAT_SIZES = ("SAME", "200", "400", "800"), ("90", "200", "400", "800")


def grid_texts(s, side, title, rows):
    x, off = GRID_X[side], CELL_TEXT[s.c]
    s.centre(x, 10 * CELL + .5, 98, title, LABEL[s.c])
    for i in range(10): s.text(x + i * CELL + off, 107, str(i), "g5")
    grid_rows(s, side, range(rows))


def grid_rows(s, side, rows):
    for r in rows: s.text(GRID_X[side] - 3 + (0 if s.c == 16 else 1), GRID_Y + r * 10 + 2, str(r), "g5")


BUTTONS = (("G", "GO", "yellow"), ("BRYT", "STOP", "yellow"), ("R", "REPEAT", "yellow"), ("F", "FORMAT", "yellow"), ("I", "INFO", "lime"), ("H", "HELP", "lime"))


def buttons(s):
    """The buttons: first byte, width and text, from edge to edge. As wide as their texts need."""
    x, out = 0, []
    for key, name, _ in BUTTONS:
        text = name if s.c == 16 else key + " = " + name
        w = len(text) * 6 - 1 + 2 * (12 if s.c == 4 else 8 if name == "GO" else 5)      # pixels
        out.append((x / s.pp, w / s.pp, text)); x += w + 5
    assert x - 5 == RIGHT[s.c] * s.pp
    return out


def legend(s):
    for i, (ch, what, col) in enumerate((("0", "OK", "lime"), ("R", "READ", "lime"), ("W", "WRITE", "yellow"), ("V", "VERIFY", "yellow"), ("1-8", "ERROR", "red"), ("-", "EMPTY", "g5"))):
        s.text(85, 116 + i * 11, ch, col); s.text(96, 116 + i * 11, what, LABEL[s.c])


ERRORS = ("LOST SECTOR", "UNFORMATTED", "NO DATA", "BAD HEADER", "ODD HEADER", "BAD DATA", "DRIVE FAULT", "DIFFERENT")


def list_heads(s):
    for x, name in ((33, "TRACK"), (60, "DISK"), (81, "ERROR")): s.text(x, 98, name, LABEL[s.c])


def error_list(s, rows):
    """In the grids' place. rows: up to eight of (track, side, on the target, number)."""
    list_heads(s)
    for i, (t, side, on_target, n) in enumerate(rows):
        for x, text, col in ((33, "%02d" % t, "g5"), (42, ("UPPER", "LOWER")[side], "g5"), (60, ("SOURCE", "TARGET")[on_target], "g5"),
                             (81, str(n), "red"), (87, ERRORS[n - 1], "red")): s.text(x, 109 + i * 11, text, col)


# The pages of help and disk info: a heading, and rows of a word and what it means.
PAGE_ROWS, PAGE_TEXT = 9, {16: 21, 4: 11}       # bytes from the word to its text
HELP = (
    ("KEYS", "lime", (("ARROWS", "CHOOSE AND CHANGE"), ("SPACE", "NEXT MODE"), ("S T V", "SOURCE, TARGET, VERIFY"), ("G  R", "GO, DO IT AGAIN"), ("F", "FORMAT A DISK"),
                      ("BRYT", "STOP"), ("L", "LIST OF THE ERRORS"), ("C  D", "COLOURS, DARK"), ("I  Q", "DISK INFO, QUIT"))),
    ("MODES", "white", (("COPY", "THE WHOLE DISK"), ("USED", "ONLY WHAT HAS FILES"), ("FORMAT", "MAKES IT EMPTY"), ("CHECK", "READS, WRITES NOTHING"), ("TARGET", "SAME = EXACT COPY"),
                        ("", "OR A BIGGER DISK"), ("DRIVES", "S AND T ON THE SAME:"), ("", "YOU CHANGE THE DISKS"), ("", "WHEN IT ASKS"))),
    ("IN THE GRID", "white", (("0", "GOOD"), ("1-8", "NUMBER OF THE ERROR"), ("R", "READING OR IN MEMORY"), ("W", "WRITING"), ("V", "VERIFYING"), ("-", "NO FILES THERE"),
                              ("LAMPS", "ABOVE = SOURCE DRIVE"), ("", "BELOW = TARGET DRIVE"), ("", "V = WITH VERIFY"))),
    ("ERRORS", "red", (("1", "SECTORS ARE MISSING"), ("2", "NOT FORMATTED"), ("3", "SECTOR WITHOUT DATA"), ("4", "BAD HEADER CHECKSUM"), ("5", "HEADER DOES NOT FIT"),
                       ("6", "BAD DATA CHECKSUM"), ("7", "DRIVE OR CONTROLLER"), ("8", "COPY IS NOT THE SAME"), ("", ""))),
)
VER = "VER " + VERSION if len(VERSION) < 6 else "V" + VERSION          # (up to 9 letters: then comes A:)
INFO = (VER, "white", (("DRIVE", ""), ("DISK", ""), ("SIDES", ""), ("TRACKS", ""), ("FILES", ""), ("IN USE", ""), ("FREE", ""), ("STARTS", ""), ("WRITE", "")))
INFO_X = (63, 92)                               # A: and B:
FORMAT = ("FORMAT A DISK", "white", (("DRIVE", ""), ("SIZE", ""), ("VERIFY", ""), ("", ""), ("SIDES", ""), ("TRACKS", ""), ("SECTORS", ""), ("DENSITY", ""), ("FREE", "")))
FORMAT_FACTS = (("1", "40", "18 X 128", "SINGLE", "82 KB"), ("1", "40", "10 X 512", "DOUBLE", "188 KB"), ("2", "40", "10 X 512", "DOUBLE", "386 KB"), ("2", "80", "10 X 512", "DOUBLE", "786 KB"))


def page(s, x, what):
    title, col, rows = what
    s.text(x, 98, title, "white")
    for i, (word, text) in enumerate(rows): s.text(x, 109 + i * 10, word, col); s.text(x + PAGE_TEXT[s.c], 109 + i * 10, text, "g5")


def help_page(s, n):
    """In the grids' place. 4 colours have room for two at a time."""
    if s.c == 16: page(s, 33, HELP[n])
    else: page(s, 33, HELP[n & 2]); page(s, 77, HELP[n | 1])


def info_page(s, columns):
    """columns: for each drive its nine values."""
    page(s, 33, INFO)
    for x, name, values in zip(INFO_X, ("A:", "B:"), columns):
        for i, v in enumerate((name, *values)): s.text(x, 109 + i * 10 - 10 - (i == 0), v, "g5")


FORMAT_HINT = ("ARROW", "KEYS TO", "CHANGE")


def format_page(s, row, drive, size, verify):
    """row: the chosen one of the three that can be changed."""
    page(s, 33, FORMAT)
    for i, v in enumerate(("AB"[drive] + ":", FORMAT_SIZES[size] + " KB", ("OFF", "ON")[verify])): s.text(INFO_X[0], 109 + i * 10, v, "lime")
    for i, v in enumerate(FORMAT_FACTS[size]): s.text(INFO_X[0], 149 + i * 10, v, "g5")
    s.rect(33, 117 + row * 10, 50, 1, "blue")
    s.rect(95, 109, .5 if s.c == 16 else .25, 29, "blue")
    for i, v in enumerate(FORMAT_HINT): s.text(98, 109 + i * 10, v, "white")


def grid(s, side, rows, cells):
    """cells: 80 characters, a blank for a track that is not done; busy ones in lower case, R = in memory, - = nothing to copy."""
    thin, off = .5 if s.c == 16 else .25, CELL_TEXT[s.c]
    line, x = "g4" if s.c == 16 else "grey", GRID_X[side]
    for r in range(rows + 1): s.rect(x, GRID_Y + r * 10, 10 * CELL + thin, 1, line)
    for i in range(11): s.rect(x + i * CELL, GRID_Y, thin, rows * 10 + 1, line)
    for t, ch in enumerate(cells[:rows * 10]):
        if ch == " ": continue
        cx, cy = x + t % 10 * CELL, GRID_Y + t // 10 * 10
        if ch.islower(): s.rect(cx + thin, cy + 1, CELL - thin, 9, "yellow")
        s.text(cx + off, cy + 2, ch.upper(), "black" if ch.islower() else "lime" if ch in "0R" else "g5" if ch == "-" else "red")


def picture(s):
    """What never changes, without the texts."""
    for j in range(0, 46):
        for i in range(s.w * 30 // 128, s.w * 90 // 128):
            if (i // (1 if s.c == 16 else 2) + j) % 2 == 0 and j % 2 == 0:
                s.dot(i, j, "g2")
    s.picture(logo(48 * s.pp, 36), 36, 5, ["g1", "g2", "g3", "g4", "g5", "white"] if s.c == 16 else ["black", "grey"])
    rivets(s, 0, 0, 29, 48); rivets(s, 91, 0, RIGHT[s.c] - 91, 48)
    s.box(0, 49, RIGHT[s.c], 31)
    for bx, _, _, led in FIELDS:
        if led: s.rect(bx, 54, 1.5, 4, "orange")
    for x, w, _ in buttons(s):
        s.rect(x, 82, w, 13, "g1" if s.c == 16 else "black"); s.box(x, 82, w, 13, *(() if s.c == 16 else ("grey", "grey")))
    s.rect(0, 107, 32, 1, "blue"); s.rect(0, 174, 32, 1, "blue")
    s.box(0, 218, RIGHT[s.c], 20)


def labels(s):
    """The texts that never change. A green letter in a word is the key."""
    lab = LABEL[s.c]
    s.centre(4.75, 19.5, 14, "ARCTIC", "g5"); s.centre(4.75, 19.5, 25, "RETRO", "g5")
    w = RIGHT[s.c] - 91
    s.centre(91, w, 14, "TIKI", "g5"); s.centre(91, w, 25, "100", "g5")
    for bx, _, name, led in FIELDS: s.text(bx + (2.5 if led else 0), 52, name, lab)
    for (x, w, text), (key, _, col) in zip(buttons(s), BUTTONS):
        s.centre(x, w, 85, text, col if s.c == 16 else "grey")
        if s.c == 4 or len(key) == 1: s.text(x + (w - s.width(text)) / 2, 85, key, "button_key")
    for name, y in (("SOURCE", 98), ("TARGET", 177)):
        s.centre(0, 32, y, name, lab)
        s.text((32 - s.width(name)) / 2, y, name[0], "key")
    s.text(48, 206, "TIME", "g5")


START = dict(mode=0, start=0, end=39, sides=2, verify=1, copy_size=0, format_size=2, src=0, dst=1, field=0, dark=0,
             cells=(" " * 80, " " * 80), disk="DISK NOT READ", time="00:00", errors=0, status="", status_col="g5", errors_at=None, help=None, info=None, format=None)


def draw(colours, **state):
    """The whole screen for a state of the program."""
    v = dict(START, **state)
    s = Screen(colours, v["dark"])
    picture(s); labels(s)
    values = (MODES[v["mode"]], "%02d" % v["start"], "%02d" % v["end"], "BOTH" if v["sides"] == 2 else "ONE",
              "ON" if v["verify"] else "OFF", FORMAT_SIZES[v["format_size"]] if v["mode"] == 2 else COPY_SIZES[v["copy_size"]])
    for (bx, w, _, _), val in zip(FIELDS, values): s.text(bx, 65, val, "lime", wide=colours == 4)
    bx, w = FIELDS[v["field"]][:2]; s.rect(bx, 75, w, 1, "blue")             # the chosen field is underlined
    uses_src, uses_dst = v["mode"] != 2, v["mode"] != 3
    for d in (0, 1):                                                         # a lamp above the source and below the target
        src, dst = uses_src and v["src"] == d, uses_dst and v["dst"] == d
        bulb(s, d * 17 + 5, 110, src)
        disk(s, d * 17 + DISK_X, DISK_Y, "AB"[d] + ":", src or dst)
        bulb(s, d * 17 + 5, 160, dst, dst and v["verify"])  # V = with verify
    rows = 8 if v["end"] > 39 else 4
    other = v["errors_at"] or v["info"] or v["help"] is not None or v["format"] is not None
    if v["errors_at"]: error_list(s, v["errors_at"])
    if v["info"]: info_page(s, v["info"])
    if v["help"] is not None: help_page(s, v["help"])
    if v["format"] is not None: format_page(s, v["format"], v["dst"], v["format_size"], v["verify"])
    for side in range(0 if other else v["sides"]):
        grid_texts(s, side, ("UPPER SIDE", "LOWER SIDE")[side] if v["sides"] == 2 else "SINGLE SIDE", rows)
        grid(s, side, rows, v["cells"][side])
    if v["sides"] == 1 and not other: legend(s)
    s.text(1, 206, v["disk"], "g5")
    s.text(48 + s.width("TIME "), 206, v["time"], "g5")
    s.text(90, 206, "ERRORS %d" % v["errors"], "red" if v["errors"] else "g5")
    s.text(3, 224, v["status"], v["status_col"])
    return s
