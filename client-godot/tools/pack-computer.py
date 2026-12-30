"""Turn render-computer.py's EXRs into the game's layers.

    python pack-computer.py RENDER_FOLDER ASSET_FOLDER [APPROVED_CABINET_PNG]

Writes cabinet.png (party lights and PLAY off), lamp1..4.png (one light and its
own glow, cropped to one rectangle) and play.png (its own rectangle); the
rectangles printed below go in AstraCabinet.gdshader. The layers add up in linear
light. Needs OpenEXR, numpy and Pillow.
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
high, wide = cabinet.shape[:2]
total = cabinet.copy()
for group in (["lamp1", "lamp2", "lamp3", "lamp4"], ["play"]):
    layers = [load(name) for name in group]
    # The compositor lifts black by a constant; keep it in the cabinet only.
    layers = [np.maximum(layer - np.percentile(layer[::8, ::8], 1, axis=(0, 1)), 0) for layer in layers]
    # A shared crop wherever any light still changes the picture by half a step.
    seen = np.max([layer.max(2) for layer in layers], 0) * 12.92 * 255 > .5
    rows, columns = np.where(seen.mean(1) > .002)[0], np.where(seen.mean(0) > .002)[0]
    top, bottom = rows[0] // 8 * 8, min(high, rows[-1] // 8 * 8 + 8)
    left, right = columns[0] // 8 * 8, min(wide, columns[-1] // 8 * 8 + 8)
    print(group[0], "rect in photo pixels: vec4(%.1f, %.1f, %.1f, %.1f)" % tuple(v * 2560 / wide for v in (left, top, right - left, bottom - top)))
    for name, layer in zip(group, layers):
        total += layer
        save(layer[top:bottom, left:right], name + ".png")
save(cabinet, "cabinet.png")
if len(sys.argv) > 3:
    approved = np.asarray(Image.open(sys.argv[3]).convert("RGB").resize((wide, high), Image.LANCZOS), np.float32)
    off = encode(total) * 255 - approved
    print("all lit vs approved: mean difference", np.abs(off).mean((0, 1)).round(2), "signed", off.mean((0, 1)).round(2))
