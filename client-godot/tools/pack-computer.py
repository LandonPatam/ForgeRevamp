"""Turn render-computer.py's EXRs into the game's layers.

    python pack-computer.py RENDER_FOLDER ASSET_FOLDER [APPROVED_CABINET_PNG]

Writes cabinet.png (orange lights off) and lamp1..6.png (one light and its own
glow, all cropped to one rectangle, printed below for AstraCabinet.gdshader). The
layers add up in linear light. Needs OpenEXR, numpy and Pillow.
"""
import sys
from pathlib import Path
import numpy as np
import OpenEXR
from PIL import Image

source, target = Path(sys.argv[1]), Path(sys.argv[2])

def load(name):
    with OpenEXR.File(str(source / (name + ".exr"))) as exr:
        channels = exr.channels()
        return np.asarray(channels["RGB"].pixels if "RGB" in channels else channels["RGBA"].pixels, np.float32)[..., :3]

def encode(linear):
    x = np.clip(linear, 0, 1)
    return np.where(x <= .0031308, x * 12.92, 1.055 * x ** (1 / 2.4) - .055)

def save(linear, name):
    Image.fromarray((encode(linear) * 255 + .5).astype("uint8")).save(target / name, optimize=True)

cabinet = load("cabinet")
lamps = [load("lamp%d" % (i + 1)) for i in range(6)]
# The compositor lifts black by a constant; keep it in the cabinet only.
lamps = [np.maximum(lamp - np.percentile(lamp[::8, ::8], 1, axis=(0, 1)), 0) for lamp in lamps]
# A shared crop wherever any light still changes the picture by half a step.
seen = np.max([lamp.max(2) for lamp in lamps], 0) * 12.92 * 255 > .5
rows, columns = np.where(seen.mean(1) > .002)[0], np.where(seen.mean(0) > .002)[0]
top, bottom = rows[0] // 8 * 8, min(len(seen), rows[-1] // 8 * 8 + 8)
left, right = columns[0] // 8 * 8, min(seen.shape[1], columns[-1] // 8 * 8 + 8)
print("lamp_rect in photo pixels: vec4(%.1f, %.1f, %.1f, %.1f)" % tuple(v * 2560 / seen.shape[1] for v in (left, top, right - left, bottom - top)))
for i, lamp in enumerate(lamps): print("lamp", i + 1, "peak", lamp.max((0, 1)).round(3), "mean", lamp.mean((0, 1)))
if len(sys.argv) > 3:
    approved = np.asarray(Image.open(sys.argv[3]).convert("RGB").resize(seen.shape[::-1], Image.LANCZOS), np.float32)
    total = encode(cabinet + sum(lamps)) * 255
    print("all lit vs approved: mean difference", np.abs(total - approved).mean((0, 1)).round(2), "signed", (total - approved).mean((0, 1)).round(2))
save(cabinet, "cabinet.png")
for i, lamp in enumerate(lamps): save(lamp[top:bottom, left:right], "lamp%d.png" % (i + 1))
