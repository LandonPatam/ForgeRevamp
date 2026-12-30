"""Bake the home computer with its six orange lights as separate layers.

blender -b Terminal-76.blend --python render-computer.py -- OUTPUT_FOLDER [PERCENT]

Writes linear EXRs from the scene's own camera and compositor: cabinet.exr with
the orange lights off, and lamp1..6.exr with only that light on. Then run
pack-computer.py on the folder. PERCENT renders a small, quick proof.
"""
import sys
from pathlib import Path
import bpy

out = Path(sys.argv[sys.argv.index("--") + 1])
scene = bpy.context.scene
lenses = {}
for thing in scene.objects:
    if thing.type == "MESH" and not thing.hide_render and thing.name.startswith(("Amber lens", "Diffuser")):
        lenses.setdefault(round(thing.matrix_world.translation.x, 1), []).append(thing)
lamps = [lenses[x] for x in sorted(lenses)]
# The area light in front of each lamp that lights the case.
spills = sorted((t for t in scene.objects if t.type == "LIGHT" and t.name.startswith("Lamp spill")), key=lambda t: t.matrix_world.translation.x)
assert len(spills) == 6
assert len(lamps) == 6 and all(len(parts) == 2 for parts in lamps), lenses.keys()

def emitters(material):
    for node in material.node_tree.nodes:
        if node.type == "EMISSION": yield node.inputs["Strength"]
        elif node.type == "BSDF_PRINCIPLED": yield node.inputs["Emission Strength"]

def dim(sockets):
    for socket, _ in sockets:
        for link in list(socket.links): socket.id_data.links.remove(link)
        socket.default_value = 0

lamp_sockets = []
for parts in lamps:
    sockets = []
    for part in parts:
        for slot in part.material_slots:
            slot.link = "OBJECT"
            slot.material = slot.material.copy() if slot.material else part.data.materials[slot.slot_index].copy()
            sockets += [(s, s.default_value) for s in emitters(slot.material)]
    lamp_sockets.append(sockets)

scene.cycles.device = "GPU"
preferences = bpy.context.preferences.addons["cycles"].preferences
for kind in ("OPTIX", "CUDA", "METAL"):
    try: preferences.compute_device_type = kind
    except TypeError: continue
    preferences.get_devices()
    for device in preferences.devices: device.use = True
    break
render = scene.render
args = sys.argv[sys.argv.index("--") + 2:]
if args:
    render.resolution_percentage = int(args[0])
    scene.cycles.samples = 24
render.image_settings.media_type = "IMAGE"
render.image_settings.file_format = "OPEN_EXR"
render.image_settings.color_mode = "RGB"
render.image_settings.color_depth = "16"
tree = getattr(scene, "compositing_node_group", None)
if tree:
    for node in tree.nodes: print("compositor", node.type, node.name, {s.name: getattr(s, "default_value", None) for s in node.inputs if not s.is_linked and s.name in ("Threshold", "Strength", "Size", "Type")})
print("world", scene.world and [n.type for n in scene.world.node_tree.nodes], "denoise", scene.cycles.use_denoising)

def shot(name):
    render.filepath = str(out / (name + ".exr"))
    bpy.ops.render.render(write_still=True)

for sockets in lamp_sockets: dim(sockets)
for spill in spills: spill.hide_render = True
shot("cabinet")
# Everything else dark: what is left is one light and its own glow.
if scene.world: scene.world = None
for thing in scene.objects:
    if thing.type == "LIGHT": thing.hide_render = True
amber = {slot.material for parts in lamps for part in parts for slot in part.material_slots}
for material in bpy.data.materials:
    if material.node_tree and material not in amber: dim([(s, 0) for s in emitters(material)])
for index, sockets in enumerate(lamp_sockets):
    for socket, strength in sockets: socket.default_value = strength
    spills[index].hide_render = False
    shot("lamp%d" % (index + 1))
    spills[index].hide_render = True
    for socket, strength in sockets: socket.default_value = 0
