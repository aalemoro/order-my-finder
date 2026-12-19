#!/usr/bin/env python3
"""Order My Finder app icon: a pixel-art folder holding a sorted list, one accent pixel.

Same construction as the Rota icon (16x16 grid of rounded cells on a white squircle),
so the apps read as one family. Writes logo.svg, then renders it with headless
Chromium and builds logo.png and the macOS iconset.

Usage:  python3 design/gen_icon.py            # needs `pip install playwright pillow`
"""
import math
import os
import shutil

HERE = os.path.dirname(os.path.abspath(__file__))

INK = "#141416"
ACCENT = "#FF9500"

# 16x16 grid: '#' = a pixel of the folder, 'o' = the accent pixel.
# Three bars of decreasing length inside the folder: a list, in order.
GRID = [
    "................",
    "................",
    "..#####.........",
    ".#######........",
    ".##############.",
    ".##############.",
    ".##..........##.",
    ".##.o#######.##.",
    ".##..........##.",
    ".##.######...##.",
    ".##..........##.",
    ".##.####.....##.",
    ".##..........##.",
    ".##############.",
    "..############..",
    "................",
]
COLS = 16


def squircle(cx, cy, a, n=4.8, steps=360):
    pts = []
    for i in range(steps):
        t = 2 * math.pi * i / steps
        c, s = math.cos(t), math.sin(t)
        pts.append((cx + a * math.copysign(abs(c) ** (2 / n), c),
                    cy + a * math.copysign(abs(s) ** (2 / n), s)))
    return "M %.2f %.2f " % pts[0] + " ".join("L %.2f %.2f" % p for p in pts[1:]) + " Z"


def blocks():
    box, rows = 712.0, len(GRID)
    cell = box / COLS
    gap, r = cell * 0.10, cell * 0.16
    x0, y0 = 512 - box / 2, 512 - rows * cell / 2
    out = []
    for ri, row in enumerate(GRID):
        for ci, ch in enumerate(row):
            if ch == ".":
                continue
            fill = ACCENT if ch == "o" else INK
            out.append(
                f'<rect x="{x0 + ci * cell + gap / 2:.1f}" y="{y0 + ri * cell + gap / 2:.1f}" '
                f'width="{cell - gap:.1f}" height="{cell - gap:.1f}" rx="{r:.1f}" fill="{fill}"/>')
    return "\n".join(out)


SQ = squircle(512, 512, 412)
SVG = f'''<svg width="1024" height="1024" viewBox="0 0 1024 1024" xmlns="http://www.w3.org/2000/svg">
  <defs>
    <linearGradient id="w" x1="0" y1="0" x2="0" y2="1">
      <stop offset="0" stop-color="#FFFFFF"/><stop offset="1" stop-color="#EDEDF0"/>
    </linearGradient>
  </defs>
  <path d="{SQ}" fill="url(#w)"/>
{blocks()}
  <path d="{SQ}" fill="none" stroke="#000000" stroke-opacity="0.10" stroke-width="4"/>
</svg>
'''

svg_path = os.path.join(HERE, "logo.svg")
with open(svg_path, "w") as handle:
    handle.write(SVG)
print("wrote", svg_path)

from playwright.sync_api import sync_playwright
from PIL import Image

png1024 = os.path.join(HERE, "logo_1024.png")
with sync_playwright() as p:
    browser = p.chromium.launch()
    page = browser.new_page(viewport={"width": 1024, "height": 1024})
    page.goto("file://" + svg_path)
    page.screenshot(path=png1024, omit_background=True)
    browser.close()

img = Image.open(png1024).convert("RGBA")
iconset = os.path.join(HERE, "AppIcon.iconset")
shutil.rmtree(iconset, ignore_errors=True)
os.makedirs(iconset)
for name, size in {
    "icon_16x16.png": 16, "icon_16x16@2x.png": 32, "icon_32x32.png": 32,
    "icon_32x32@2x.png": 64, "icon_128x128.png": 128, "icon_128x128@2x.png": 256,
    "icon_256x256.png": 256, "icon_256x256@2x.png": 512, "icon_512x512.png": 512,
    "icon_512x512@2x.png": 1024,
}.items():
    (img if size == 1024 else img.resize((size, size), Image.LANCZOS)).save(
        os.path.join(iconset, name))
img.resize((512, 512), Image.LANCZOS).save(os.path.join(HERE, "logo.png"))
os.remove(png1024)
print("iconset + logo.png done")
