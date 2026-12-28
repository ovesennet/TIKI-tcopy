"""make-guide.py - makes release/Guide.pdf from README.md, down to how to build it.
Edge, without a window, makes the PDF."""
import base64, html, os, re, subprocess, sys, tempfile
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
EDGE = [os.path.join(os.environ.get(v, ""), r"Microsoft\Edge\Application\msedge.exe") for v in ("ProgramFiles(x86)", "ProgramFiles")]
END = "\n## Building it"
CSS = """@page { size: A4; margin: 17mm 18mm }
body { font: 10pt/1.4 "Segoe UI", Arial, sans-serif; color: #1c1c28; margin: 0 }
h1 { font-size: 25pt; margin: 0 0 2mm } h2 { font-size: 14.5pt; margin: 5mm 0 1.5mm; color: #0a2c8c; break-after: avoid }
p, ul, ol { margin: 0 0 2.5mm } ul, ol { padding-left: 6mm } li { margin-bottom: 1mm }
p:has(+ table) { break-after: avoid } table { break-inside: avoid; border-collapse: collapse; width: 100%; margin: 0 0 3mm } tr { break-inside: avoid }
th { text-align: left; border-bottom: .5mm solid #0a2c8c; padding: 1mm 2mm } td { border-bottom: .2mm solid #c4c4d4; padding: 1mm 2mm; vertical-align: top }
code { font: bold 8.5pt Consolas, monospace; background: #f1f1f6; border: .2mm solid #a0a0b4; border-radius: .8mm; padding: 0 1.2mm; white-space: nowrap }
img { width: 95mm; display: block; margin: 0 0 3mm }"""


def picture(m):
    data = base64.b64encode(open(os.path.join(ROOT, m[1]), "rb").read()).decode()
    return f'<img src="data:image/png;base64,{data}" alt="T-COPY">'


def line(t):
    if re.fullmatch(r"!\[\]\((.+)\)", t): return re.sub(r"!\[\]\((.+)\)", picture, t)
    t = html.escape(t, quote=False)
    t = re.sub(r"\[([^]]+)\]\([^)]+\)", r"\1", t)               # what the links go to is not with the guide
    return re.sub(r"\*\*(.+?)\*\*", r"<b>\1</b>", re.sub(r"`(.+?)`", r"<code>\1</code>", t))


def block(b):
    rows = b.split("\n")
    if rows[0].startswith("#"): n = rows[0].index(" "); return f"<h{n}>{line(b[n + 1:])}</h{n}>"
    if rows[0].startswith("|"):
        cells = [[line(c.strip()) for c in r.strip("|").split("|")] for r in rows]
        tr = lambda r, tag: "<tr>" + "".join(f"<{tag}>{c}</{tag}>" for c in r) + "</tr>"
        return "<table>" + tr(cells[0], "th") + "".join(tr(r, "td") for r in cells[2:]) + "</table>"
    for mark, tag in ((r"- ", "ul"), (r"\d+\. ", "ol")):
        if re.match(mark, b):
            return f"<{tag}>" + "".join(f"<li>{line(' '.join(x.split()))}</li>" for x in re.split(r"(?:^|\n)" + mark, b)[1:]) + f"</{tag}>"
    return f"<p>{line(' '.join(rows))}</p>"


text = open(os.path.join(ROOT, "README.md"), encoding="utf-8").read()
assert END in text, "README.md has no such part: " + END.strip()
version = open(os.path.join(ROOT, "VERSION")).read().split()[0]
body = "\n".join(block(b) for b in text[:text.index(END)].strip().split("\n\n")).replace("</h1>", f"</h1><p>Version {version}</p>", 1)
edge = next((e for e in EDGE if os.path.exists(e)), None)
if not edge: sys.exit("Edge is needed to make the PDF")
out = os.path.join(ROOT, "release", "Guide.pdf"); os.makedirs(os.path.dirname(out), exist_ok=True)
with tempfile.TemporaryDirectory(ignore_cleanup_errors=True) as d:
    page, new = os.path.join(d, "guide.html"), os.path.join(d, "guide.pdf")
    open(page, "w", encoding="utf-8").write(f'<!DOCTYPE html><html lang="en"><meta charset="utf-8"><title>T-COPY</title><style>{CSS}</style>{body}</html>')
    subprocess.run([edge, "--headless", "--disable-gpu", "--no-pdf-header-footer", f"--user-data-dir={d}\\edge", f"--print-to-pdf={new}", "file:///" + page.replace("\\", "/")], capture_output=True, timeout=90)
    if not os.path.exists(new): sys.exit("no PDF was made")
    open(out, "wb").write(open(new, "rb").read())
print(f"Guide.pdf: {os.path.getsize(out) // 1024} KB")
