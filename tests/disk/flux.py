"""flux.py - disks as MAME's flux images (.mfi), for what sector images cannot hold:
unformatted tracks, bad checksums, missing data, and tracks two steps apart.

A track is a list of sectors: dict(t, s, n, z, data[, hcrc, dcrc, nodata]); z = size
code. A disk is {(cylinder, side): (fm, sectors)}; a track not in it is unformatted, and
one that is ("damaged", from, to), in parts of a turn, cannot be written there."""
import struct, zlib

TURN = 200_000_000      # ns at 300 rpm
FORMATS = {90: (1, 40, 18, 0, True), 200: (1, 40, 10, 2, False),
           400: (2, 40, 10, 2, False), 800: (2, 80, 10, 2, False)}      # sides, tracks, sectors, z, fm
ORDER = {False: [1, 6, 2, 7, 3, 8, 4, 9, 5, 10],
         True: [1, 10, 6, 15, 11, 2, 16, 7, 3, 12, 8, 17, 13, 4, 18, 9, 5, 14]}

def crc(data, c=0xFFFF):
    for b in data:
        c ^= b << 8
        for _ in range(8): c = (c << 1 ^ 0x1021) & 0xFFFF if c & 0x8000 else c << 1
    return c

class Bits:
    def __init__(self, fm): self.fm, self.cells, self.last = fm, [], 0
    def raw(self, word):
        self.cells += [word >> i & 1 for i in range(15, -1, -1)]; self.last = word & 1
    def put(self, *data):
        for b in data:
            for i in range(7, -1, -1):
                d = b >> i & 1
                self.cells += [1 if self.fm else int(not d and not self.last), d]; self.last = d
    def fmmark(self, clock, b):
        for i in range(7, -1, -1): self.cells += [clock >> i & 1, b >> i & 1]

def track_flux(fm, sectors):
    b = Bits(fm)
    b.put(*[0xFF] * 18 if fm else [0x4E] * 32)
    def field(mark, body, good, gap):
        b.put(*[0] * (6 if fm else 12))
        if fm: b.fmmark(0xC7, mark); c = crc([mark])
        else:
            for _ in range(3): b.raw(0x4489)
            b.put(mark); c = crc([0xA1] * 3 + [mark])
        b.put(*body); c = crc(body, c) ^ (0 if good else 0x1234)
        b.put(c >> 8, c & 255, *gap)
    for s in sectors:
        field(0xFE, [s["t"], s["s"], s["n"], s["z"]], not s.get("hcrc"), [0xFF] * 11 if fm else [0x4E] * 22)
        if s.get("nodata"): b.put(*([0xFF] * 137 if fm else [0x4E] * 530), *([0xFF] * 7 if fm else [0x4E] * 30))
        else: field(0xFB, s["data"], not s.get("dcrc"), [0xFF] * 7 if fm else [0x4E] * 30)
    cell = 4000 if fm else 2000
    total = TURN // cell
    assert len(b.cells) <= total, len(b.cells)
    while len(b.cells) < total: b.put(0xFF if fm else 0x4E)
    return [i * cell + cell // 2 for i, c in enumerate(b.cells[:total]) if c]

def make(kb, image, spacing=1, change=None):
    """The disk with the sectors of a plain image. change(t, side, sectors) may alter a
    track, or return None for an unformatted one."""
    sides, tracks, secs, z, fm = FORMATS[kb]; size, disk = 128 << z, {}
    for t in range(tracks):
        for s in range(sides):
            at = lambda n: ((t * sides + s) * secs + n - 1) * size
            track = [dict(t=t, s=s, n=n, z=z, data=image[at(n):at(n) + size]) for n in ORDER[fm]]
            if change: track = change(t, s, track)
            if track is not None: disk[t * spacing, s] = (fm, track)
    return disk

def write(path, disk, cylinders=42):
    entries, blobs, pos = [], [], 32 + cylinders * 2 * 16
    for c in range(cylinders):
        for h in (0, 1):
            if (c, h) not in disk: entries.append((0, 0, 0, 0)); continue
            at, words = 0, []
            if disk[c, h][0] == "damaged":
                a, b = (int(x * TURN) for x in disk[c, h][1:]); words = [2 << 28 | a, 3 << 28 | b - a]
            else:
                for t in track_flux(*disk[c, h]): words.append(t - at); at = t
            raw = struct.pack(f"<{len(words)}I", *words); z = zlib.compress(raw)
            entries.append((pos, len(z), len(raw), 0)); blobs.append(z); pos += len(z)
    with open(path, "wb") as f:
        f.write(b"MAMEFLOPPYIMAGE\0" + struct.pack("<IIII", cylinders, 2, 0x20353235, 0x44445344))
        for e in entries: f.write(struct.pack("<4I", *e))
        for b in blobs: f.write(b)

def write_imd(path, disk):
    """The same as an .imd, which MAME only reads. For 40-track drives: MAME stops on an
    .mfi there. Only bad data checksums and missing sectors can be in it."""
    with open(path, "wb") as f:
        f.write(b"IMD 1.18: test\x1a")
        for (c, h), (fm, track) in sorted(disk.items()):
            f.write(bytes([2 if fm else 5, c, h, len(track), track[0]["z"]] + [s["n"] for s in track]))
            for s in track: f.write(bytes([5 if s.get("dcrc") else 1]) + s["data"])

def read(path):
    """{(cylinder, side): {sector number: (t, s, z, data, good)}} with what can be decoded."""
    d = open(path, "rb").read(); cyl, heads = struct.unpack_from("<II", d, 16); res = cyl >> 30; cyl &= 0x3FFFFFFF
    out = {}
    for i in range((cyl << res) * heads):
        pos, csize, size, _ = struct.unpack_from("<4I", d, 32 + i * 16)
        c, h = divmod(i, heads)
        if c & ((1 << res) - 1): continue
        got = {}
        if size:
            at, times = 0, []
            for w in struct.unpack(f"<{size // 4}I", zlib.decompress(d[pos:pos + csize])):
                at += w & 0x0FFFFFFF
                if w >> 28 == 0: times.append(at)
            for fm in (False, True): got.update(decode(times, fm))
        out[c >> res, h] = got
    return out

def decode(times, fm):
    cell, cells, last = 4000 if fm else 2000, [], None
    for t in times + times[:len(times) // 8 or 1]:              # a bit over a turn
        if last is not None:
            gap = (t - last) % TURN
            cells += [0] * (min(round(gap / cell), 50) - 1) + [1]
        last = t
    s = "".join(map(str, cells)); got, head, at = {}, None, 0
    def data(p, n): return bytes(int(s[p + 16 * k + 1:p + 16 * k + 16:2], 2) for k in range(n))
    marks = {"".join(f"{0xC7 >> i & 1}{m >> i & 1}" for i in range(7, -1, -1)): m for m in (0xFE, 0xFB)} if fm else {format(0x4489, "016b") * 3: None}
    found = sorted((m, k) for k in marks for m in finds(s, k))
    for p, k in found:
        q = p + len(k); mark = marks[k]
        if not fm:
            if q + 16 > len(s): break
            mark = data(q, 1)[0]; q += 16
        pre = bytes([mark]) if fm else b"\xA1\xA1\xA1" + bytes([mark])
        n = 4 if mark == 0xFE else 128 << (head[3] & 3) if head else 0
        if mark not in (0xFE, 0xFB) or not n or q + 16 * (n + 2) > len(s): continue
        body = data(q, n + 2); good = crc(pre + body) == 0
        if mark == 0xFE: head = body if good else None
        else:
            if head[2] not in got: got[head[2]] = (head[0], head[1], head[3], body[:-2], good)
            head = None
    return got
def finds(s, k):
    p = s.find(k)
    while p >= 0: yield p; p = s.find(k, p + 1)
