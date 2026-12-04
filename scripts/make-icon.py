#!/usr/bin/env python3
"""Builds Resources/OneDisplay.icns from Resources/icon/icon-source.png (square, full bleed artwork).

The artwork is masked to the macOS rounded rectangle on the standard icon grid (824 px body on a
1024 px canvas) with a soft drop shadow. The two smallest sizes use a tighter crop so the monitor
stays readable. Needs Pillow and the system tool iconutil.
"""
import os, subprocess, sys, tempfile
from PIL import Image, ImageDraw, ImageFilter

root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
src = Image.open(os.path.join(root, "Resources/icon/icon-source.png")).convert("RGBA")

def master(art):
    canvas, body, radius = 1024, 824, 185
    off = (canvas - body) // 2
    art = art.resize((body, body), Image.LANCZOS)
    scale = 4
    mask = Image.new("L", (body * scale, body * scale), 0)
    ImageDraw.Draw(mask).rounded_rectangle([0, 0, body * scale - 1, body * scale - 1], radius=radius * scale, fill=255)
    mask = mask.resize((body, body), Image.LANCZOS)
    shadow = Image.new("RGBA", (canvas, canvas), (0, 0, 0, 0))
    shadow_mask = Image.new("L", (canvas, canvas), 0)
    shadow_mask.paste(mask, (off, off + 12))
    shadow.putalpha(shadow_mask.filter(ImageFilter.GaussianBlur(14)).point(lambda v: int(v * 0.38)))
    out = Image.alpha_composite(Image.new("RGBA", (canvas, canvas), (0, 0, 0, 0)), shadow)
    art.putalpha(mask)
    out.alpha_composite(art, (off, off))
    return out

full = master(src)
w = src.width
tight = master(src.crop((int(w * 0.11), int(w * 0.11), int(w * 0.89), int(w * 0.89))))

with tempfile.TemporaryDirectory() as tmp:
    iconset = os.path.join(tmp, "OneDisplay.iconset")
    os.makedirs(iconset)
    for name, px in [("16x16", 16), ("16x16@2x", 32), ("32x32", 32), ("32x32@2x", 64), ("128x128", 128),
                     ("128x128@2x", 256), ("256x256", 256), ("256x256@2x", 512), ("512x512", 512), ("512x512@2x", 1024)]:
        (tight if px <= 32 else full).resize((px, px), Image.LANCZOS).save(os.path.join(iconset, f"icon_{name}.png"))
    subprocess.run(["iconutil", "-c", "icns", iconset, "-o", os.path.join(root, "Resources/OneDisplay.icns")], check=True)
    full.save(os.path.join(root, "docs/icons/app-icon.png"))
print("Wrote Resources/OneDisplay.icns")
