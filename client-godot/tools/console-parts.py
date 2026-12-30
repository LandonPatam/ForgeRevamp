"""Two parts the game's console adds to the model: an EDIT key in place of the deck
unit's browse knob, and a bar of eight lights in place of Friends' three small knobs.

blender -b MODEL.blend --python console-parts.py -- OUTPUT.blend   saves them into a file
render-computer.py calls add() itself; a model that already has them is left alone.
The replaced parts stay in the file, in the collection "Replaced / knobs", unused.
"""
import sys
import bpy
from mathutils import Matrix

def at_photo(x, y, depth):
    """The point at this depth that the photograph shows at (x, y) of 2560x1440."""
    reach = (depth + 19.36) * 0.00028698979
    return ((x - 1280) * reach, depth, 0.71 - (y - 720) * reach)

def slab(home, name, left, top, right, bottom, front, back, skin, round_by):
    a, b = at_photo(left, bottom, front), at_photo(right, top, front)
    half = ((b[0] - a[0]) / 2, (back - front) / 2, (b[2] - a[2]) / 2)
    mesh = bpy.data.meshes.new(name)
    corners = [(x * half[0], y * half[1], z * half[2]) for x in (-1, 1) for y in (-1, 1) for z in (-1, 1)]
    mesh.from_pydata(corners, [], [(0, 1, 3, 2), (4, 6, 7, 5), (0, 4, 5, 1), (2, 3, 7, 6), (0, 2, 6, 4), (1, 5, 7, 3)])
    mesh.materials.append(skin)
    thing = bpy.data.objects.new(name, mesh)
    thing.location = ((a[0] + b[0]) / 2, (front + back) / 2, (a[2] + b[2]) / 2)
    edge = thing.modifiers.new("Edge", "BEVEL")
    edge.width, edge.segments = round_by, 4
    home.objects.link(thing)

def collection(name, beside):
    """A new collection in every scene that shows this part."""
    made = bpy.data.collections.new(name)
    for scene in bpy.data.scenes:
        if beside in scene.objects: scene.collection.children.link(made)
    return made

def retire(parts):
    store = bpy.data.collections.get("Replaced / knobs") or bpy.data.collections.new("Replaced / knobs")
    store.use_fake_user = True
    for part in parts:
        for place in list(part.users_collection): place.objects.unlink(part)
        store.objects.link(part)

def signal_bar(scene):
    things, skins = scene.objects, bpy.data.materials
    old = [things["%s.%03d" % (name, i)] for name in ("Comms cap", "Comms control", "Comms indicator", "Comms rim", "Comms seat") for i in (3, 4, 5)]
    old += [things["Lathed edge.%03d" % i] for i in (6, 7, 8)] + [thing for thing in things if thing.name.startswith("Level division")]
    home = collection("Friends / signal bar", "Comms cap.003")
    retire(old)
    slab(home, "Signal bar / surround", 2050, 759, 2194, 784, -0.305, -0.24, skins["Black nickel / socket"], 0.012)
    slab(home, "Signal bar / well", 2054, 763, 2190, 780, -0.309, -0.25, skins["Recess"], 0.006)
    lit, dark = skins["Seat 1 / violet"].copy(), skins["Seat 2 / violet"].copy()
    lit.name, dark.name = "Signal bar / lit", "Signal bar / dark"
    # Two friends online, as a sample.
    for i in range(8): slab(home, "Signal bar / lens %d" % (i + 1), 2057.5 + i * 16.375, 766.5, 2071.5 + i * 16.375, 776.5, -0.325, -0.26, lit if i < 2 else dark, 0.008)

def edit_key(scene):
    """The ALL key's own parts, a little larger."""
    things = scene.objects
    # The knob is in a group the scene shows as a copy, so it is not in `things`.
    group = things["Right / browsing module.001"].instance_collection
    retire([part for part in group.objects if part.name.split(".")[0] in ("Scale", "BROWSE") or part.name.startswith("BROWSE / ") or part.name in ("Pointer.010", "BrowseDial.001")] + [things["Lathed edge.009"]])
    home = collection("Switches / Edit", "Right / browsing module.001")
    source = things["Cap / ALL"].matrix_world.translation.copy()
    there, back = Matrix.Translation((5.334, source.y, -1.452)), Matrix.Translation(-source)
    place, letters = there @ Matrix.Diagonal((1.05, 1, 1.7, 1)) @ back, there @ Matrix.Diagonal((1.55, 1, 1.55, 1)) @ back
    for old, new in {"Cap / ALL": "cap", "Inner diffuser / Cap / ALL": "diffuser", "Glass spill / Cap / ALL": "spill", "Inset / nickel surround.004": "surround", "Switch / grommet": "grommet", "Switch / slot": "slot", "ALL.002": "lettering"}.items():
        part = things[old].copy()
        part.data = things[old].data.copy()
        part.parent = None
        part.name = part.data.name = "EDIT / " + new
        stands = things[old].matrix_world
        if part.type == "FONT": part.data.body = "EDIT"
        if part.type == "LIGHT":
            part.data.energy *= 1.5
            part.matrix_world = Matrix.Translation(place @ stands.translation) @ stands.to_euler().to_matrix().to_4x4()
        else: part.matrix_world = (letters if part.type == "FONT" else place) @ stands
        home.objects.link(part)

def add(scene):
    if "Signal bar / lens 1" not in scene.objects: signal_bar(scene)
    if "EDIT / cap" not in scene.objects: edit_key(scene)

if __name__ == "__main__":
    bpy.context.view_layer.update()
    add(bpy.context.scene)
    bpy.ops.wm.save_as_mainfile(filepath=sys.argv[sys.argv.index("--") + 1], compress=True)
