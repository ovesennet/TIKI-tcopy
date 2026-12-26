"""make-picture.py - draws docs/images/screen.png, the picture in README.md, from screen.py,
scaled to about the shape of a real screen."""
import os
from PIL import Image
from screen import ROOT, draw

upper, lower = "0" * 17 + "6" + "0" * 17, "0" * 34 + "w"
s = draw(16, end=79, cells=(upper.ljust(80), lower.ljust(80)), disk="800 KB", time="01:12", errors=1,
         status="A: > B:  COPYING 34 LOWER", status_col="lime")
s.im.resize((1024, 768), Image.NEAREST).save(os.path.join(ROOT, "docs", "images", "screen.png"))
