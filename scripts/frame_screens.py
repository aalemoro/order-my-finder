#!/usr/bin/env python3
"""Rounds the corners of the screens drawn by `OrderMyFinderApp --screenshots` and adds a hairline
border, so they sit well on a light or a dark page. Nothing else is added to the picture.

Usage:  python3 scripts/frame_screens.py build/screens docs      # needs `pip install pillow`
"""
import os
import sys

from PIL import Image, ImageDraw

source, target = sys.argv[1], sys.argv[2]
os.makedirs(target, exist_ok=True)
RADIUS, SCALE = 24, 4

for name in sorted(os.listdir(source)):
    if not name.endswith(".png"):
        continue
    image = Image.open(os.path.join(source, name)).convert("RGBA")
    width, height = image.size
    # Draw the mask and the border large and shrink them, for smooth corners.
    mask = Image.new("L", (width * SCALE, height * SCALE), 0)
    ImageDraw.Draw(mask).rounded_rectangle(
        [0, 0, width * SCALE - 1, height * SCALE - 1], radius=RADIUS * SCALE, fill=255)
    image.putalpha(mask.resize((width, height), Image.LANCZOS))
    border = Image.new("RGBA", (width * SCALE, height * SCALE), (0, 0, 0, 0))
    ImageDraw.Draw(border).rounded_rectangle(
        [SCALE, SCALE, width * SCALE - SCALE - 1, height * SCALE - SCALE - 1],
        radius=RADIUS * SCALE, outline=(128, 128, 128, 110), width=2 * SCALE)
    image = Image.alpha_composite(image, border.resize((width, height), Image.LANCZOS))
    image.save(os.path.join(target, name))
    print("framed", name)
