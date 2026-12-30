"""Bake the carousel floppy from the Astra disk model.

blender -b Astra-Disks.blend --python render-floppy.py -- OUTPUT_FOLDER

Light adds up, so three renders give every deck its own plastic and label:
base (black shell and label), plus the light a white shell and label return.
Writes floppy_base.png and floppy_light.png; the shader does base + light * color.
"""
import sys
from pathlib import Path
import bpy
import numpy as np

out = Path(sys.argv[sys.argv.index("--") + 1])
scene = bpy.context.scene
SIZE, FRAME = 1024, 1.06  # pixels; model units across the square picture
root = bpy.data.objects["Disk Petrol"]
printing = ("ASTRA", "TIDELANDS", "2HD", "Barcode", "01")
label = None
for thing in scene.objects:
    if thing.type in ("LIGHT", "CAMERA") or thing == root: continue
    if thing.name in ("Studio floor", "Studio wall"): thing.visible_camera = False
    elif thing.parent != root or thing.type == "FONT" or thing.name.startswith(printing): thing.hide_render = True
    elif thing.name.startswith("DeckArtwork"): label = thing
    elif thing.parent == root and thing.name.startswith(("Registration", "Track marking", "Paper")): print("part", thing.name, thing.dimensions[:], thing.location[:])
print("label", label.name, tuple(label.dimensions), tuple(label.location))

camera = bpy.data.objects.new("Face", bpy.data.cameras.new("Face"))
scene.collection.objects.link(camera)
camera.data.type, camera.data.ortho_scale = "ORTHO", FRAME
camera.location = root.location + type(root.location)((0, -3, 0))
camera.rotation_euler = (1.5707963, 0, 0)
scene.camera = camera

def surface(material):
    shader = next(n for n in material.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
    socket = shader.inputs["Base Color"]
    for link in list(socket.links): material.node_tree.links.remove(link)
    return socket

shell = surface(bpy.data.objects["Front shell"].active_material)
art = surface(label.active_material)
render = scene.render
render.resolution_x = render.resolution_y = SIZE
render.resolution_percentage = 100
render.film_transparent = True
render.use_compositing = False
render.image_settings.media_type = "IMAGE"
render.image_settings.file_format = "OPEN_EXR"
render.image_settings.color_mode = "RGBA"
render.image_settings.color_depth = "32"
scene.cycles.samples = 384
scene.cycles.use_denoising = True
scene.cycles.device = "GPU"
preferences = bpy.context.preferences.addons["cycles"].preferences
for kind in ("OPTIX", "CUDA", "METAL"):
    try: preferences.compute_device_type = kind
    except TypeError: continue
    preferences.get_devices()
    for device in preferences.devices: device.use = True
    break

def shot(name, shell_level, art_level):
    shell.default_value = (shell_level,) * 3 + (1,)
    art.default_value = (art_level,) * 3 + (1,)
    render.filepath = str(out / (name + ".exr"))
    bpy.ops.render.render(write_still=True)
    image = bpy.data.images.load(render.filepath)
    pixels = np.empty(SIZE * SIZE * 4, dtype=np.float32)
    image.pixels.foreach_get(pixels)
    Path(render.filepath).unlink()
    return pixels.reshape(SIZE, SIZE, 4)

base = shot("base", 0, 0)
light = (shot("shell", 0.8, 0) - base) / 0.8 + (shot("label", 0, 0.8) - base) / 0.8

def save(name, linear):
    alpha = base[..., 3:]
    color = np.clip(np.where(alpha > 0.002, linear[..., :3] / np.maximum(alpha, 0.002), 0), 0, 1)
    color = np.where(color <= 0.0031308, color * 12.92, 1.055 * color ** (1 / 2.4) - 0.055)
    image = bpy.data.images.new(name, SIZE, SIZE, alpha=True)
    image.alpha_mode = "STRAIGHT"
    image.pixels.foreach_set(np.concatenate([color, alpha], 2).astype(np.float32).ravel())
    image.filepath_raw, image.file_format = str(out / name), "PNG"
    image.save()

for name, picture in (("floppy_base.png", base), ("floppy_light.png", light)):
    print(name, "peak", float(np.percentile(picture[..., :3], 99.5)), "mean", float(picture[..., :3].mean()))
    save(name, picture)
