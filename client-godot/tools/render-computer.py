"""Bake the home console with blank, glowing screens and separate light layers.

blender -b Terminal-76-Inset.blend --python render-computer.py -- OUTPUT_FOLDER [PERCENT] [SHOT ...]

Writes linear EXRs from the scene's own camera and compositor: cabinet.exr with the
seat lights, heartbeat bar, PLAY and the HOST/JOIN/MANAGE keys dark and unlettered, then
one file per light that changes (`layers` below) with only that light on; and screens.glb,
the four tubes' glass. The main tube shows assets/astra/sunset.png. wide.exr is the same
scene seen twice as wide, for ultrawide windows. The mana meter has no needle and the
little scope no trace: the game draws both. A bar of eight lights stands where the
model had three small knobs, and an EDIT key where the deck unit had its browse knob.
Then run pack-computer.py on the folder. PERCENT renders a quick proof.
"""
import sys
from pathlib import Path
import bpy
import numpy as np

args = sys.argv[sys.argv.index("--") + 1:]
out = Path(args[0])
scene = bpy.context.scene
scene.frame_set(1)
# The model's own animation would undo the switching below.
for block in [m.node_tree for m in bpy.data.materials if m.node_tree] + list(bpy.data.materials) + list(bpy.data.lights) + list(bpy.data.objects):
    if block.animation_data: block.animation_data_clear()
things = scene.objects

def emitters(material):
    for node in material.node_tree.nodes:
        if node.type == "EMISSION": yield node.inputs["Strength"]
        elif node.type == "BSDF_PRINCIPLED": yield node.inputs["Emission Strength"]

# --- What the game draws itself, and the light bar. ---
for name in ["Floating pointer"] + ["Phosphor return.%03d" % i for i in range(29, 58)] + ["Cue.%03d" % i for i in range(5, 10)] + ["Signal field.002", "Signal field.003"]: things[name].hide_render = True
things["VU.001"].data = things["VU.001"].data.copy()
things["VU.001"].data.body = "MANA"

# The EDIT key and the bar of friends lights, unless the model already has them.
sys.path.insert(0, str(Path(__file__).resolve().parent))
import importlib
importlib.import_module("console-parts").add(scene)
lens = things["Signal bar / lens 8"].data.materials[0]
for i in range(1, 8): things["Signal bar / lens %d" % i].data.materials[0] = lens

# --- The racks go on to the ends of an ultrawide window: each new one is a copy from
# the other side of the room, so no two neighbors match. ---
racks = {}
for thing in things:
    spot = thing.matrix_world.translation
    if spot.y > 2.4 and 3.2 < abs(spot.x) < 9.6 and thing.name.split(".")[0] in ("Blade", "Louver", "Pull", "Rack", "Rack wash", "Side rail", "Signal", "Vent recess"):
        racks.setdefault((1 if spot.x > 0 else -1) * min((1, 2, 3), key=lambda i: abs(abs(spot.x) - 2.29 - 2.05 * i)), []).append(thing)
print("RACKS", {place: len(parts) for place, parts in racks.items()})
for side in (-1, 1):
    for place in range(4, 9):
        source = -side * (2 if place % 2 == 0 else 3)
        shift = side * (2.29 + 2.05 * place) - (-side * (2.29 + 2.05 * abs(source)))
        for part in racks[source]:
            copy = part.copy()
            copy.parent = None
            copy.matrix_world = part.matrix_world.copy()
            copy.matrix_world.translation.x += shift
            scene.collection.objects.link(copy)

# --- The tubes: the sample screens' own glow, without their sample content. ---
def blank(surface, source, columns=0, rows=0):
    """A tiny image of the sample's background; the texture filter smooths it."""
    if not columns: return show(surface, bpy.data.images.load(source))
    image = bpy.data.images[source]
    wide, high = image.size
    pixels = np.empty(wide * high * 4, np.float32)
    image.pixels.foreach_get(pixels)
    pixels = pixels.reshape(high, wide, 4)
    small = np.ones((rows, columns, 4), np.float32)
    for y in range(rows):
        for x in range(columns):
            block = pixels[y * high // rows:(y + 1) * high // rows, x * wide // columns:(x + 1) * wide // columns, :3].reshape(-1, 3)
            order = np.argsort(block.sum(1))
            small[y, x, :3] = block[order[int(len(order) * .15):max(1, int(len(order) * .4))]].mean(0)
    glow = bpy.data.images.new("Blank / " + surface, columns, rows)
    glow.colorspace_settings.name = image.colorspace_settings.name
    glow.pixels.foreach_set(small.ravel())
    glow.update()
    show(surface, glow)

def show(surface, glow):
    material = things[surface].material_slots[0].material
    nodes, links = material.node_tree.nodes, material.node_tree.links
    texture = nodes.new("ShaderNodeTexImage")
    texture.image, texture.interpolation, texture.extension = glow, "Cubic", "EXTEND"
    uv = nodes.new("ShaderNodeUVMap")
    uv.uv_map = "UVMap"
    links.new(uv.outputs[0], texture.inputs[0])
    shader = next(node for node in nodes if node.type == "BSDF_PRINCIPLED")
    for name in ("Base Color", "Emission Color"):
        if shader.inputs[name].links: links.new(texture.outputs[0], shader.inputs[name])

SCREENS = {
    "PartyScreen": ("Mk II / PartySurface.001", "Party / revised phosphor", 8, 5),
    "FriendsScreen": ("Mk II / FriendsSurface.001", "Party / revised phosphor", 8, 5),
    "DeckScreen": ("Mk II / Wide / DeckSurface.001", "Deep sea / falloff", 16, 4),
    "MainScreen": ("Main / deck inspector", str(Path(__file__).resolve().parent.parent / "assets/astra/sunset.png"))}
for screen in SCREENS.values(): blank(*screen)

# --- The glass, for the live pictures. ---
bpy.ops.object.select_all(action="DESELECT")
copies = []
for name, (surface, *_rest) in SCREENS.items():
    copy = things[surface].copy()
    copy.data = things[surface].data.copy()
    copy.name = name
    while len(copy.data.uv_layers) > 1: copy.data.uv_layers.remove(copy.data.uv_layers[-1])
    copy.data.materials.clear()
    scene.collection.objects.link(copy)
    copy.select_set(True)
    copies.append(copy)
bpy.ops.export_scene.gltf(filepath=str(out / "screens.glb"), use_selection=True, use_active_scene=True, export_yup=True, export_animations=False, export_normals=False)
for copy in copies: bpy.data.objects.remove(copy)

# --- Lights that change: (emission, full strength), (lamp, full energy), objects seen only when lit. ---
def glow(name):
    """(emission, full strength, what drives it if the material does)"""
    found = [(socket, socket.default_value, socket.links[0].from_socket if socket.links else None) for slot in things[name].material_slots for socket in emitters(slot.material)]
    assert found, name
    return found

def lamp(name): return (things[name].data, things[name].data.energy)

def key(name):
    """An inset glass key: its cap, the milk glass inside and the light it spills."""
    return glow(name) + glow("Inner diffuser / " + name), [lamp("Glass spill / " + name)]

layers = {}
seat = glow("Seat 1 / lens")[0][1]
unlit = glow("Seat 2 / lens")[0][1]
for index in range(1, 5): layers["lamp%d" % index] = ([(socket, seat - unlit, None) for socket, *_ in glow("Seat %d / lens" % index)], [], [])
layers["signal"] = ([(socket, seat - unlit, None) for socket, *_ in glow("Signal bar / lens 1")], [], [])
peak = max(socket.default_value for index in range(1, 30) for socket, *_ in glow("Heart / %02d" % index))
layers["heart"] = ([(socket, peak, None) for index in range(1, 30) for socket, *_ in glow("Heart / %02d" % index)], [lamp("Heartbeat / cabinet spill")], [])
light, spill = key("PLAY / clear bevel")
layers["play"] = (light + glow("PLAY / diffuser") + glow("PLAY.001"), spill + [lamp("PLAY / spill")], [])
host, join = key("HOST / sculpted cap"), key("JOIN / sculpted cap")
layers["keys_party"] = (host[0] + join[0], host[1] + join[1] + [lamp(name) for name in ("Amber / keylight", "Amber key spill.001", "Key / warm bounce")], [])
layers["keys_friends"] = (*key("Rocker / black phenolic"), [])
for name, words in {"legends_party": ["HOST.003", "JOIN.003"], "legends_friends": ["MANAGE FRIENDS.002"]}.items():
    layers[name] = (glow(words[0]), [], [things[word] for word in words])

def switch(layer, on):
    for socket, strength, driver in layers[layer][0]:
        for link in list(socket.links): socket.id_data.links.remove(link)
        socket.default_value = strength if on else 0
        if on and driver: socket.id_data.links.new(driver, socket)
    for lamp, energy in layers[layer][1]: lamp.energy = energy if on else 0
    for thing in layers[layer][2]: thing.hide_render = not on

# The chosen deck source is lit live: no key is latched down and none has its light.
things["Latch indicator.001"].hide_render = True
sunk = things["Radio key / ALL"].location.y - things["Radio key / CUSTOM"].location.y
things["Radio key / CUSTOM"].location.y += sunk
for name in ("Inner diffuser / Cap / CUSTOM", "Glass spill / Cap / CUSTOM"):
    if not things[name].parent: things[name].location.y = things[name.replace("CUSTOM", "ALL")].location.y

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
    if int(args[1]) < 100: scene.cycles.samples = 16

def shot(name):
    render.filepath = str(out / (name + ".exr"))
    bpy.ops.render.render(write_still=True)

for layer in layers: switch(layer, False)
wanted = args[2:]
if not wanted or "cabinet" in wanted: shot("cabinet")
if not wanted or "wide" in wanted:
    camera = scene.camera.data
    camera.sensor_fit = "HORIZONTAL"
    camera.sensor_width *= 2
    render.resolution_x, render.resolution_y = 5120, 1800
    shot("wide")
    camera.sensor_width /= 2
    render.resolution_x, render.resolution_y = 5120, 2880
# Everything else dark: what is left is one light and its own glow.
own_lamps = {lamp for _, lamps, _ in layers.values() for lamp, _ in lamps}
own_sockets = [socket for sockets, _, _ in layers.values() for socket, *_ in sockets]
if scene.world: scene.world = None
for thing in bpy.data.objects: # also those in groups
    if thing.type == "LIGHT" and thing.data not in own_lamps: thing.hide_render = True
for material in bpy.data.materials:
    if not material.node_tree: continue
    for socket in emitters(material):
        if socket in own_sockets: continue
        for link in list(socket.links): material.node_tree.links.remove(link)
        socket.default_value = 0
for layer in layers:
    if wanted and layer not in wanted: continue
    switch(layer, True)
    shot(layer)
    switch(layer, False)
