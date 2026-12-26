"""make-text.py - makes build/gfx/text.asm from src/tcopy/messages.txt and the pages in
screen.py. The texts are packed in pairs: a byte from 128 up stands for two others, which
can be such bytes too. expand in pages.asm unpacks them."""
import os, re, sys
from collections import Counter
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import screen as S

CODES = {"source": (1, 1), "target": (2, 1), "track": (3, 2), "side": (4, 5), "drive": (5, 1), "which": (6, 6), "error": (7, 1)}  # code, letters
PAIRS = 128


def encode(name, text, most):
    parts = re.split(r"\{(\w+)\}", text)
    size = sum(CODES[p][1] if i % 2 else len(p) for i, p in enumerate(parts))
    assert size <= most, f"{name}: {size} letters, but there is room for {most}: {text}"
    assert re.fullmatch(r"[ -_]*", "".join(parts[::2])), f"{name}: only capitals: {text}"
    return [c for i, p in enumerate(parts) for c in ([CODES[p][0]] if i % 2 else p.encode("ascii"))]


def pack(texts):
    """Replaces the most common pair until there are no more codes. Returns the pairs."""
    pairs = []
    while len(pairs) < PAIRS:
        count = Counter()
        for t in texts:
            last = None
            for i, p in enumerate(zip(t, t[1:])):
                if p == last and p[0] == p[1]: last = None; continue        # (AAA has AA once)
                count[p] += 1; last = p
        best, n = max(count.items(), key=lambda x: (x[1], x[0]))
        if n < 4: break
        for t in texts:
            i = 0
            while i < len(t) - 1:
                if (t[i], t[i + 1]) == best: t[i:i + 2] = [128 + len(pairs)]
                i += 1
        pairs.append(best)
    return pairs


def unpack(t, pairs): return [x for c in t for x in (unpack(pairs[c - 128], pairs) if c > 127 else [c])]


lines = [x for x in open(os.path.join(S.ROOT, "src", "tcopy", "messages.txt")).read().split("\n") if x and x[0] != ";"]
items = []                      # (label, colour, texts)
for i in range(0, len(lines), 3):
    name, colour = lines[i].split()
    items.append((name, colour, [(lines[i + 1], encode(name, lines[i + 1], 38)), (lines[i + 2], encode(name, lines[i + 2], 76))]))
for i, (title, colour, rows) in enumerate((*S.HELP, S.INFO, S.FORMAT)):
    assert len(rows) == S.PAGE_ROWS, title
    if title == S.VER: assert len(title) <= 9, f"{title}: too long for its place on the page"
    items.append((f"page_{i}", colour, [(x, encode(title, x, n)) for x, n in [(title, 29)] + [y for a, b in rows for y in ((a, 9 if b == "" else 6), (b, 22))]]))
items.append(("format_hint", None, [(x, encode("format_hint", x, 7)) for x in S.FORMAT_HINT]))         # (just after the page: see pg_format)
items.append(("format_facts", None, [(x, encode("format_facts", x, 9)) for facts in S.FORMAT_FACTS for x in facts]))
texts = [t for _, _, ts in items for _, t in ts]
plain = [list(t) for t in texts]
pairs = pack(texts)
assert plain == [unpack(t, pairs) for t in texts]
names = [n for n, _, _ in items]
asm = ["; Made by tools/make-text.py from src/tcopy/messages.txt and tools/screen.py.", *("    PUBLIC " + n for n in names), "    PUBLIC text_pairs, pages",
       *("    EXTERN COL_" + c.upper() for c in sorted({c for _, c, _ in items if c})), "    SECTION low_data", "text_pairs:"]
asm += ["    defb " + ", ".join(str(x) for p in pairs[i:i + 8] for x in p) for i in range(0, len(pairs), 8)]
asm += ["pages:", "    defw " + ", ".join(n for n in names if n[:5] == "page_")]
HIGH = "page_0", "page_1", "page_4", "format_facts"      # above video RAM: there is no room for all of it below
for name, colour, ts in sorted(items, key=lambda x: x[0] in HIGH):
    if name == HIGH[0]: asm += ["    SECTION data"]
    asm += [f"{name}:"] + ([f"    defb COL_{colour.upper()}"] if colour else []) + [f"    defb {', '.join(map(str, t + [0]))} ; {x}" for x, t in ts]
os.makedirs(os.path.join(S.ROOT, "build", "gfx"), exist_ok=True)
open(os.path.join(S.ROOT, "build", "gfx", "text.asm"), "w").write("\n".join(asm) + "\n")
print(f"texts: {sum(len(t) + 1 for t in plain)} bytes, packed {sum(len(t) + 1 for t in texts) + 2 * len(pairs)}")
