extends Button
## A button that is part of the photographed cabinet. The world draws its press,
## hover and disabled looks; a caption other than the engraved one is lettered here.
const CAPTIONS := {"Stop hosting": "STOP", "Manage friends": "MANAGE"}
## Shared and kept: a font freed before the frame is drawn leaves blank blocks.
static var font: Font
var key := ""
var engraved := ""
var world: Node3D
var shown := ""
var usable := -1

func _init() -> void:
	focus_mode = Control.FOCUS_NONE
	resized.connect(queue_redraw)
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	clip_text = true
	for state in ["normal", "hover", "pressed", "disabled", "focus"]: add_theme_stylebox_override(state, StyleBoxEmpty.new())
	for state in ["", "hover_", "pressed_", "focus_", "hover_pressed_", "disabled_"]: add_theme_color_override("font_%scolor" % state, Color.TRANSPARENT)

func _ready() -> void:
	button_down.connect(func(): world.move_key(key, 0, 1.0, 0.05))
	button_up.connect(func(): world.move_key(key, 0, 0.0, 0.14))
	mouse_entered.connect(func(): world.move_key(key, 1, 1.0))
	mouse_exited.connect(func(): world.move_key(key, 1, 0.0))
	visibility_changed.connect(func(): if not is_visible_in_tree(): world.move_key(key, 0, 0.0); world.move_key(key, 1, 0.0))

func caption() -> String: return CAPTIONS.get(text, text.to_upper())

func _process(_delta: float) -> void:
	var now := int(not disabled and visible)
	if now != usable:
		usable = now
		world.move_key(key, 2, float(now), 0.2)
		queue_redraw()
	if caption() != shown:
		shown = caption()
		world.move_key(key, 3, 0.0 if shown == engraved else 1.0, 0.01)
		queue_redraw()

func _draw() -> void:
	if shown == engraved: return
	if font == null: font = _lettering()
	var font_size := maxi(8, roundi(size.y * 0.31))
	var width := font.get_string_size(shown, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
	draw_string(font, Vector2((size.x - width) * 0.5, size.y * 0.5 + font.get_ascent(font_size) * 0.36), shown, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, Color("8f8d92") if usable == 1 else Color("4a494d"))

## Close to the engraving in the render.
static func _lettering() -> Font:
	var base := SystemFont.new()
	base.font_names = PackedStringArray(["Gill Sans MT", "Gill Sans", "Segoe UI", "Helvetica Neue", "Noto Sans"])
	var spaced := FontVariation.new()
	spaced.base_font = base
	spaced.spacing_glyph = 1
	return spaced
