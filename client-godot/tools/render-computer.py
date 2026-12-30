"""Bake the home computer with its party lights and PLAY button as separate layers.

blender -b Terminal-76-Front.blend --python render-computer.py -- OUTPUT_FOLDER [PERCENT]

Writes linear EXRs from the scene's own camera and compositor: cabinet.exr with
the four party lights and PLAY off, then lamp1..4.exr and play.exr with only that
light on. Then run pack-computer.py on the folder. PERCENT renders a quick proof.
"""
import sys
from pathlib import Path
import bpy

args = sys.argv[sys.argv.index("--") + 1:]
out = Path(args[0])
scene = bpy.context.scene
things = scene.objects

def emitters(material):
    for node in material.node_tree.nodes:
        if node.type == "EMISSION": yield node.inputs["Strength"]
        elif node.type == "BSDF_PRINCIPLED": yield node.inputs["Emission Strength"]

def glow(name):
    """The emission controls of this object's own materials."""
    found = []
    for slot in things[name].material_slots:
        assert slot.material.users == 1, slot.material.name + " is shared"
        found += [(socket, socket.default_value) for socket in emitters(slot.material)]
    assert found, name
    return found

# One light each: (emission, full strength) and (lamp, full energy). The strip's
# smoked bed and its reflection along the base belong to all four in equal parts.
bed, rail = glow("Party strip / smoked bed"), things["Rail reflection.001"].data
layers = {}
for index in range(1, 5):
    party = "Party%02d_" % index
    layers["lamp%d" % index] = (glow(party + "Lens") + glow(party + "Core") + [(s, v / 4) for s, v in bed],
        [(things[party + "Glow"].data, things[party + "Glow"].data.energy), (rail, rail.energy / 4)])
layers["play"] = (glow("Play display") + glow("Play key edge") + glow("PLAY lettering"),
    [(things["PLAY glow"].data, things["PLAY glow"].data.energy)])

def switch(layer, on):
    for socket, strength in layers[layer][0]: socket.default_value = strength if on else 0
    for lamp, energy in layers[layer][1]: lamp.energy = energy if on else 0

scene.cycles.device = "GPU"
preferences = bpy.context.preferences.addons["cycles"].preferences
for kind in ("OPTIX", "CUDA", "METAL"):
    try: preferences.compute_device_type = kind
    except TypeError: continue
    preferences.get_devices()
    for device in preferences.devices: device.use = True
    break
render = scene.render
render.image_settings.media_type = "IMAGE"
render.image_settings.file_format = "OPEN_EXR"
render.image_settings.color_mode = "RGB"
render.image_settings.color_depth = "16"
if len(args) > 1:
    render.resolution_percentage = int(args[1])
    scene.cycles.samples = 24

def shot(name):
    render.filepath = str(out / (name + ".exr"))
    bpy.ops.render.render(write_still=True)

for layer in layers: switch(layer, False)
shot("cabinet")
# Everything else dark: what is left is one light and its own glow.
own_lamps = {lamp for _, lamps in layers.values() for lamp, _ in lamps}
own_sockets = [socket for sockets, _ in layers.values() for socket, _ in sockets]
if scene.world: scene.world = None
for thing in things:
    if thing.type == "LIGHT" and thing.data not in own_lamps: thing.hide_render = True
for material in bpy.data.materials:
    if not material.node_tree: continue
    for socket in emitters(material):
        if socket in own_sockets: continue
        for link in list(socket.links): material.node_tree.links.remove(link)
        socket.default_value = 0
for layer in layers:
    switch(layer, True)
    shot(layer)
    switch(layer, False)
