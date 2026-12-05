"""Generates the extension icons (run: python3 scripts/make_icons.py). Requires Pillow."""
from PIL import Image, ImageDraw
import os

OUT = os.path.join(os.path.dirname(__file__), "..", "SafariCastExtension", "Resources")

def cast_icon(size, fg, bg=None):
    s = size * 4  # supersample
    img = Image.new("RGBA", (s, s), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    if bg:
        d.rounded_rectangle([0, 0, s - 1, s - 1], radius=s // 5, fill=bg)
    m = s * 0.18
    w = s * 0.07
    # screen outline (top + right side), cast-icon style
    d.line([(m, s * 0.30), (m, s * 0.24), (s - m, s * 0.24), (s - m, s * 0.76), (s * 0.58, s * 0.76)], fill=fg, width=int(w), joint="curve")
    # waves from bottom-left corner
    cx, cy = m, s - m * 1.05
    for r in (s * 0.38, s * 0.24):
        d.arc([cx - r, cy - r, cx + r, cy + r], 270, 360, fill=fg, width=int(w))
    r = s * 0.08
    d.pieslice([cx - r, cy - r, cx + r, cy + r], 270, 360, fill=fg)
    return img.resize((size, size), Image.LANCZOS)

for n in (48, 96, 128, 256, 512):
    cast_icon(n, (255, 255, 255, 255), (26, 115, 232, 255)).save(os.path.join(OUT, f"icon-{n}.png"))
for n in (16, 19, 32, 38):
    cast_icon(n, (0, 0, 0, 255)).save(os.path.join(OUT, f"toolbar-{n}.png"))
print("ok")
