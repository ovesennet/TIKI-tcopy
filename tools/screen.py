"""screen.py - the design of T-COPY's screen, and a model of what the program shows.

It is measured in video RAM bytes (128 a line, each two pixels) and lines. The TIKI shows 16
colours, but T-COPY has only four: the rest of each pixel's bits hold data from the disk while
it is copied with one drive. make-gfx.py takes the pictures and the places of the texts from
here, make-picture.py draws the README's, and the tests compare the program's screen with
draw(), pixel for pixel.
"""
import functools, os
from PIL import Image, ImageDraw

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
VERSION = open(os.path.join(ROOT, "VERSION")).read().split()[0]
ROM = os.getenv("TIKI_ROM", os.path.join(ROOT, "roms", "tiki100", "tikirom-2.03w.u10"))

# RRRGGGBB, by the pixel's two low bits
COLOURS = dict(black=0x00, grey=0xDB, green=0x5C, red=0xE8)
SHADES = dict(d1=4, d2=8)               # sixteenths of the pixels that are grey, the others are black: only in the pictures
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
RIGHT = 120.5           # where everything ends: one pixel past 120, with the grid's last line


class Screen:
    pp, w = 2, 256                                           # pixels in a byte, and across

    def __init__(self, draws=True):                          # draws=False: texts are only logged
        self.draws = draws
        self.im = Image.new("RGB", (self.w, 256))
        self.px = self.im.load()
        self.log = []                                        # the texts: (y, byte, pixel in it, colour, text)

    def dot(self, x, y, name):                               # x in the layout, LEFT bytes into the screen
        x += LEFT * self.pp
        if not (0 <= x < self.w and 0 <= y < 256):
            return
        if name in SHADES: name = "grey" if BAYER[y & 3][x & 3] < SHADES[name] else "black"
        self.px[x, y] = rgb(COLOURS[name])

    def rect(self, bx, y, bw, h, name):                      # x and width in bytes
        for j in range(y, y + h):
            for i in range(round(bx * self.pp), round((bx + bw) * self.pp)):
                self.dot(i, j, name)

    def box(self, bx, y, bw, h):
        self.rect(bx, y, bw, 1, "grey"); self.rect(bx, y + h - 1, bw, 1, "grey")
        self.rect(bx, y, .5, h, "grey"); self.rect(bx + bw - .5, y, .5, h, "grey")

    def text(self, bx, y, s, name):
        x = int(bx * self.pp + .5)
        self.log.append((y, x // self.pp, x % self.pp, name, s))
        if not self.draws: return
        for ch in s:
            for j, row in enumerate(font()[ch]):
                for i in range(6):
                    if row >> (6 - i) & 1: self.dot(x + i, y + j, name)
            x += 6

    def width(self, s):
        return len(s) * 6 / self.pp

    def centre(self, bx, bw, y, s, name):
        self.text(bx + (bw - self.width(s)) / 2, y, s, name)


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


def logo(s, bx, y, w, h):
    """The letters, solid, with a shadow below and to the right."""
    m = letters(w - 2, h - 2).point(lambda v: 255 if v > 110 else 0)
    for off, name in ((2, "d2"), (1, "black"), (0, "grey")):
        for j in range(m.height):
            for i in range(m.width):
                if m.getpixel((i, j)): s.dot(round(bx * s.pp) + i + off, y + j + off, name)


def rivets(s, bx, y, bw, h):
    n = round(bw / 5)
    for i in range(n):
        for j in range(h // 8):
            if i in (0, n - 1) or j in (0, h // 8 - 1):
                x, yy = bx + i * (bw - 4.5) / (n - 1), y + j * 8
                s.rect(x + .5, yy + 1, 3, 5, "grey"); s.rect(x + 1, yy + 2, 2, 3, "d2")


def bulb(s, bx, y, on, v=False):
    """A lamp, 5 bytes x 13 lines: green when it is lit. v: with a V on it. Six dots wide, since the
    lamp has an even width, which the font's five cannot be in the middle of."""
    rows = ((1, 3), (.5, 4), (0, 5), (0, 5), (0, 5), (0, 5), (.5, 4), (1, 3), (1, 3))
    for j, (o, w) in enumerate(rows):
        if on or j == 0: s.rect(bx + o, y + j, w, 1, "green" if on else "grey")
        else: s.rect(bx + o, y + j, .5, 1, "grey"); s.rect(bx + o + w - .5, y + j, .5, 1, "grey")
    for j in (10, 12): s.rect(bx + 1, y + j, 3, 1, "grey")
    if on and not v: s.rect(bx + 1, y + 1, .5, 3, "grey")
    for j, row in enumerate(("#    #", "#    #", " #  # ", " #  # ", "  ##  ", "  ##  ") if v else ()):
        for i, dot in enumerate(row):
            if dot == "#": s.rect(bx + 1 + i / 2, y + 1 + j, .5, 1, "black")


DISK_X, DISK_Y, DISK_W, DISK_H = 1, 126, 13, 32        # from the drive's first byte; about square on a real screen


def disk(s, bx, y, name, active=True):
    """A 5.25 inch disk: label, hub, index hole, head slot, and the notch on the right. The label is
    grey when the disk is in use, else there is only its edge."""
    w = DISK_W * s.pp
    def look(u, v, x):                                  # u, v = 0-32 across and down, x = pixel
        if u > 30 and 6 <= v < 10: return "black"                               # write protect notch
        if v >= 31 and (11 < u < 12.6 or 19.4 < u < 21): return "black"         # the two small ones
        if 2 < u < 24 and 2 <= v < 12:
            if active: return "green" if v < 4 else "grey"
            return "grey" if v in (2, 11) or x in (2, 18) else "black"
        d = ((u - 16) ** 2 + (v - 17.5) ** 2) ** .5
        if d < 3.2: return "black"
        if d < 5.3: return "grey" if active else "d2"
        if ((u - 23.5) ** 2 + (v - 17.5) ** 2) ** .5 < 1.1: return "black"
        if abs(u - 16) < 2.2 and 24 <= v < 31 - (abs(u - 16) > 1.2): return "black"
        if v < 1 or v >= 31 or x in (0, w - 1): return "grey"
        return "d1" if active else "black"
    for j in range(DISK_H):
        for i in range(w): s.dot(round(bx * s.pp) + i, y + j, look((i + .5) * 32 / w, j + .0, i))
    if name: s.text(bx + 2.5, y + 4, name, "black" if active else "grey")


CELL = 4                                        # bytes
GRID_X = (36, 80)                               # first cell of the upper and lower side
GRID_Y = 116
CELL_TEXT = 1                                   # the digit in a cell: in the middle, between the lines
FIELDS = ((2, 25, "MODE", 1), (29, 14, "START", 0), (45, 10, "END", 0), (57, 16, "SIDE", 1), (75, 20, "VERIFY", 1), (97, 21, "TARGET", 1))
MODES = ("COPY", "USED", "FORMAT", "CHECK")
COPY_SIZES, FORMAT_SIZES = ("SAME", "200", "400", "800"), ("90", "200", "400", "800")


def grid_texts(s, side, title, rows):
    x, off = GRID_X[side], CELL_TEXT
    s.centre(x, 10 * CELL + .5, 98, title, "grey")
    for i in range(10): s.text(x + i * CELL + off, 107, str(i), "grey")
    grid_rows(s, side, range(rows))


def grid_rows(s, side, rows):
    for r in rows: s.text(GRID_X[side] - 3, GRID_Y + r * 10 + 2, str(r), "grey")


BUTTONS = ("GO", "STOP", "REPEAT", "FORMAT", "INFO", "HELP")


def buttons(s):
    """The buttons: first byte, width and text, from edge to edge. As wide as their texts need."""
    x, out = 0, []
    for name in BUTTONS:
        w = len(name) * 6 - 1 + 2 * (8 if name == "GO" else 5)      # pixels
        out.append((x / s.pp, w / s.pp, name)); x += w + 5
    assert x - 5 == RIGHT * s.pp
    return out


def legend(s):
    for i, (ch, what, col) in enumerate((("0", "OK", "green"), ("R", "READ", "green"), ("W", "WRITE", "grey"), ("V", "VERIFY", "grey"), ("1-8", "ERROR", "red"), ("-", "EMPTY", "grey"))):
        s.text(85, 116 + i * 11, ch, col); s.text(96, 116 + i * 11, what, "grey")


ERRORS = ("LOST SECTOR", "UNFORMATTED", "NO DATA", "BAD HEADER", "ODD HEADER", "BAD DATA", "DRIVE FAULT", "DIFFERENT")


def list_heads(s):
    for x, name in ((33, "TRACK"), (60, "DISK"), (81, "ERROR")): s.text(x, 98, name, "grey")


def error_list(s, rows):
    """In the grids' place. rows: up to eight of (track, side, on the target, number)."""
    list_heads(s)
    for i, (t, side, on_target, n) in enumerate(rows):
        for x, text, col in ((33, "%02d" % t, "grey"), (42, ("UPPER", "LOWER")[side], "grey"), (60, ("SOURCE", "TARGET")[on_target], "grey"),
                             (81, str(n), "red"), (87, ERRORS[n - 1], "red")): s.text(x, 109 + i * 11, text, col)


# The pages of help and disk info: a heading, and rows of a word and what it means.
PAGE_ROWS, PAGE_TEXT = 9, 21                    # bytes from the word to its text
HELP = (
    ("KEYS", "green", (("ARROWS", "CHOOSE AND CHANGE"), ("SPACE", "NEXT MODE"), ("S  T", "SOURCE, TARGET DRIVE"), ("V", "VERIFY ON OR OFF"), ("G  R", "GO, DO IT AGAIN"),
                      ("F", "FORMAT A DISK"), ("BRYT", "STOP"), ("L", "LIST OF THE ERRORS"), ("I  Q", "DISK INFO, QUIT"))),
    ("MODES", "grey", (("COPY", "THE WHOLE DISK"), ("USED", "ONLY WHAT HAS FILES"), ("FORMAT", "MAKES IT EMPTY"), ("CHECK", "READS, WRITES NOTHING"), ("TARGET", "SAME = EXACT COPY"),
                        ("", "OR A BIGGER DISK"), ("DRIVES", "S AND T ON THE SAME:"), ("", "YOU CHANGE THE DISKS"), ("", "WHEN IT ASKS"))),
    ("IN THE GRID", "grey", (("0", "GOOD"), ("1-8", "NUMBER OF THE ERROR"), ("R", "READING OR IN MEMORY"), ("W", "WRITING"), ("V", "VERIFYING"), ("-", "NO FILES THERE"),
                              ("LAMPS", "ABOVE = SOURCE DRIVE"), ("", "BELOW = TARGET DRIVE"), ("", "V = WITH VERIFY"))),
    ("ERRORS", "red", (("1", "SECTORS ARE MISSING"), ("2", "NOT FORMATTED"), ("3", "SECTOR WITHOUT DATA"), ("4", "BAD HEADER CHECKSUM"), ("5", "HEADER DOES NOT FIT"),
                       ("6", "BAD DATA CHECKSUM"), ("7", "DRIVE OR CONTROLLER"), ("8", "COPY IS NOT THE SAME"), ("", ""))),
)
VER = "VER " + VERSION if len(VERSION) < 6 else "V" + VERSION          # (up to 9 letters: then comes A:)
INFO = (VER, "grey", (("DRIVE", ""), ("DISK", ""), ("SIDES", ""), ("TRACKS", ""), ("FILES", ""), ("IN USE", ""), ("FREE", ""), ("STARTS", ""), ("WRITE", "")))
INFO_X = (63, 92)                               # A: and B:
FORMAT = ("FORMAT A DISK", "grey", (("DRIVE", ""), ("SIZE", ""), ("VERIFY", ""), ("", ""), ("SIDES", ""), ("TRACKS", ""), ("SECTORS", ""), ("DENSITY", ""), ("FREE", "")))
FORMAT_FACTS = (("1", "40", "18 X 128", "SINGLE", "82 KB"), ("1", "40", "10 X 512", "DOUBLE", "188 KB"), ("2", "40", "10 X 512", "DOUBLE", "386 KB"), ("2", "80", "10 X 512", "DOUBLE", "786 KB"))


def page(s, x, what):
    title, col, rows = what
    s.text(x, 98, title, "grey")
    for i, (word, text) in enumerate(rows): s.text(x, 109 + i * 10, word, col); s.text(x + PAGE_TEXT, 109 + i * 10, text, "grey")


def help_page(s, n):
    """In the grids' place."""
    page(s, 33, HELP[n])


def info_page(s, columns):
    """columns: for each drive its nine values."""
    page(s, 33, INFO)
    for x, name, values in zip(INFO_X, ("A:", "B:"), columns):
        for i, v in enumerate((name, *values)): s.text(x, 109 + i * 10 - 10 - (i == 0), v, "grey")


FORMAT_HINT = ("ARROW", "KEYS TO", "CHANGE")


def format_page(s, row, drive, size, verify):
    """row: the chosen one of the three that can be changed."""
    page(s, 33, FORMAT)
    for i, v in enumerate(("AB"[drive] + ":", FORMAT_SIZES[size] + " KB", ("OFF", "ON")[verify])): s.text(INFO_X[0], 109 + i * 10, v, "green")
    for i, v in enumerate(FORMAT_FACTS[size]): s.text(INFO_X[0], 149 + i * 10, v, "grey")
    s.rect(33, 117 + row * 10, 50, 1, "green")
    s.rect(95, 109, .5, 29, "grey")
    for i, v in enumerate(FORMAT_HINT): s.text(98, 109 + i * 10, v, "grey")


def grid(s, side, rows, cells):
    """cells: 80 characters, a blank for a track that is not done; busy ones in lower case, R = in memory, - = nothing to copy."""
    thin, x = .5, GRID_X[side]
    for r in range(rows + 1): s.rect(x, GRID_Y + r * 10, 10 * CELL + thin, 1, "grey")
    for i in range(11): s.rect(x + i * CELL, GRID_Y, thin, rows * 10 + 1, "grey")
    for t, ch in enumerate(cells[:rows * 10]):
        if ch == " ": continue
        cx, cy = x + t % 10 * CELL, GRID_Y + t // 10 * 10
        if ch.islower(): s.rect(cx + thin, cy + 1, CELL - thin, 9, "grey")
        s.text(cx + CELL_TEXT, cy + 2, ch.upper(), "black" if ch.islower() else "green" if ch in "0R" else "grey" if ch == "-" else "red")


def picture(s):
    """What never changes, without the texts."""
    logo(s, 35, 5, 50 * s.pp, 38)
    rivets(s, 0, 0, 29, 48); rivets(s, 91, 0, RIGHT - 91, 48)
    s.box(0, 49, RIGHT, 31)
    for bx, _, _, led in FIELDS:
        if led: s.rect(bx, 54, 1.5, 4, "green")
    for x, w, _ in buttons(s): s.box(x, 82, w, 13)
    s.rect(0, 107, 32, 1, "grey"); s.rect(0, 174, 32, 1, "grey")
    s.box(0, 218, RIGHT, 20)


def labels(s):
    """The texts that never change. A green letter in a word is the key."""
    s.centre(4.75, 19.5, 14, "ARCTIC", "grey"); s.centre(4.75, 19.5, 25, "RETRO", "grey")
    w = RIGHT - 91
    s.centre(91, w, 14, "TIKI", "grey"); s.centre(91, w, 25, "100", "grey")
    for bx, _, name, led in FIELDS: s.text(bx + (2.5 if led else 0), 52, name, "grey")
    for x, w, text in buttons(s):
        s.centre(x, w, 85, text, "grey")
        if text != "STOP": s.text(x + (w - s.width(text)) / 2, 85, text[0], "green")            # (its key is BRYT)
    for name, y in (("SOURCE", 98), ("TARGET", 177)):
        s.centre(0, 32, y, name, "grey")
        s.text((32 - s.width(name)) / 2, y, name[0], "green")
    s.text(48, 206, "TIME", "grey")


START = dict(mode=0, start=0, end=39, sides=2, verify=1, copy_size=0, format_size=2, src=0, dst=1, field=0,
             cells=(" " * 80, " " * 80), disk="DISK NOT READ", time="00:00", errors=0, status="", status_col="grey", errors_at=None, help=None, info=None, format=None)


def draw(**state):
    """The whole screen for a state of the program."""
    v = dict(START, **state)
    s = Screen()
    picture(s); labels(s)
    values = (MODES[v["mode"]], "%02d" % v["start"], "%02d" % v["end"], "BOTH" if v["sides"] == 2 else "ONE",
              "ON" if v["verify"] else "OFF", FORMAT_SIZES[v["format_size"]] if v["mode"] == 2 else COPY_SIZES[v["copy_size"]])
    for (bx, w, _, _), val in zip(FIELDS, values): s.text(bx, 65, val, "green")
    bx, w = FIELDS[v["field"]][:2]; s.rect(bx, 75, w, 1, "green")            # the chosen field is underlined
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
    s.text(1, 206, v["disk"], "grey")
    s.text(48 + s.width("TIME "), 206, v["time"], "grey")
    s.text(90, 206, "ERRORS %d" % v["errors"], "red" if v["errors"] else "grey")
    s.text(3, 224, v["status"], v["status_col"])
    return s
