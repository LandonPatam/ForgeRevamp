extends Button
## A key of the photographed console. The world draws its press, hover and light;
## a caption other than the photographed one is lettered here in the same light.
const CAPTIONS := {"Stop hosting": "STOP"}
## Shared and kept: a font freed before the frame is drawn leaves blank blocks.
static var lettering: Font
var key := ""
var engraved := ""
var ink := Color("fbf3ff")
var world: Node3D
var shown := ""

func _init() -> void:
	focus_mode = Control.FOCUS_NONE
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	clip_text = true
	for state in ["normal", "hover", "pressed", "disabled", "focus"]: add_theme_stylebox_override(state, StyleBoxEmpty.new())
	for state in ["", "hover_", "pressed_", "focus_", "hover_pressed_", "disabled_"]: add_theme_color_override("font_%scolor" % state, Color.TRANSPARENT)

func _ready() -> void:
	button_down.connect(func(): world.set_key(key, 0, 1.0))
	button_up.connect(func(): world.set_key(key, 0, 0.0))
	mouse_entered.connect(func(): world.set_key(key, 1, 1.0); queue_redraw())
	mouse_exited.connect(func(): world.set_key(key, 1, 0.0); queue_redraw())
	resized.connect(queue_redraw)

func caption() -> String: return CAPTIONS.get(text, text.to_upper())

## `usable` is off while the key is dark: disabled, or without a function now.
func sync(usable: bool) -> void:
	world.set_key(key, 2, float(usable))
	if caption() == shown: return
	shown = caption()
	world.set_key(key, 3, float(shown == engraved))
	queue_redraw()

func _draw() -> void:
	if shown == engraved or shown.is_empty(): return
	if lettering == null:
		var base := SystemFont.new()
		base.font_names = PackedStringArray(["Bahnschrift", "DIN Alternate", "Segoe UI", "Helvetica Neue", "Noto Sans"])
		base.font_weight = 600
		var spaced := FontVariation.new()
		spaced.base_font = base
		spaced.spacing_glyph = 2
		lettering = spaced
	var font_size := maxi(8, roundi(size.y * 0.42))
	var width := lettering.get_string_size(shown, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
	var at := Vector2((size.x - width) * 0.5, size.y * 0.5 + lettering.get_ascent(font_size) * 0.36)
	draw_string_outline(lettering, at, shown, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, maxi(2, font_size / 4), Color(ink, 0.16))
	draw_string(lettering, at, shown, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, ink if not disabled else Color(ink, 0.25))
