"""Compose render panels into strips/sheets (Pillow). usage:
python montage.py out.png cols cell_w cell_h img1 img2 ...
"""
import sys, os
from PIL import Image, ImageDraw

out = sys.argv[1]
cols = int(sys.argv[2])
cw = int(sys.argv[3])
ch = int(sys.argv[4])
paths = sys.argv[5:]
n = len(paths)
rows = (n + cols - 1) // cols
sheet = Image.new("RGB", (cols * cw, rows * ch), (16, 16, 22))
for i, p in enumerate(paths):
    im = Image.open(p).convert("RGB")
    # cover-crop to cell
    s = max(cw / im.width, ch / im.height)
    im2 = im.resize((int(im.width * s + 0.5), int(im.height * s + 0.5)), Image.LANCZOS)
    x0 = (im2.width - cw) // 2
    y0 = (im2.height - ch) // 2
    im2 = im2.crop((x0, y0, x0 + cw, y0 + ch))
    sheet.paste(im2, ((i % cols) * cw, (i // cols) * ch))
sheet.save(out, quality=92)
print("MONTAGE", out, sheet.size)
