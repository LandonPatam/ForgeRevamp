extends Control
## The first screen: the main computer's own, filling the window, in the colors the
## console last wore. It then shrinks into that monitor (Application._finish_startup).
signal quit_requested
signal verification_started
const Segments = preload("res://scripts/app/StartupSegments.gd")
const Console = preload("res://scripts/app/DeckConsole.gd")
const INK := Console.INK
const DIM := Console.DIM
const STAGES := ["starting", "cards", "catalog", "connecting", "ready", "online", "complete"]
const VALUES := [0.0, 0.08, 0.55, 0.82, 0.90, 0.95, 1.0]
# Visual estimates ease forward while a real milestone is in progress. These
# never mark a service ready, and cannot reach 100% without complete().
const ESTIMATE_CAPS := [0.0, 0.72, 0.84, 0.90, 0.94, 0.97]
const ESTIMATE_SECONDS := [1.0, 18.0, 6.0, 5.0, 5.0, 5.0]
const SERVICES := ["FORGE RUNTIME", "CARD RULES DATABASE", "CARD / PRINTING CATALOG", "DECK LIBRARY SERVICE", "CLIENT CONNECTION", "COMMANDER DECKS"]
## The column stays inside the part that fits on the nearly square tube.
const LEFT := 286.0
const RIGHT := 994.0
var progress: Control
var quit_button: Button
var font: Font
var glow: ColorRect
var failed := false
var phase := "connecting"
var stage_index := 0
var target := 0.0
var title := "INITIALIZING FORGE"
var detail := "Preparing the game library."
var elapsed := 0.0
var layout_scale := 1.0
var layout_origin := Vector2.ZERO
var completion_generation := 0
var completion_tween: Tween
var stage_elapsed := 0.0
var stage_start_value := 0.0

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	font = preload("res://scripts/app/PixelFont.gd").font()
	glow = ColorRect.new()
	glow.show_behind_parent = true
	glow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	glow.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var material := ShaderMaterial.new()
	material.shader = preload("res://scripts/app/StartupGlow.gdshader")
	material.set_shader_parameter("sunset", preload("res://assets/astra/sunset.png"))
	var pair: Dictionary = preload("res://scripts/app/ComputerMenu.gd").last_theme()
	if not pair.is_empty():
		material.set_shader_parameter("theme_to", Vector4(pair.primary.x, pair.primary.y, pair.secondary.x, pair.secondary.y))
		material.set_shader_parameter("theme_to_on", 1.0)
	glow.material = material
	add_child(glow)
	progress = Segments.new()
	add_child(progress)
	quit_button = Button.new()
	quit_button.text = "ESC / QUIT"
	quit_button.alignment = HORIZONTAL_ALIGNMENT_RIGHT
	quit_button.add_theme_font_override("font", font)
	for state in ["normal", "hover", "pressed", "focus"]:
		quit_button.add_theme_stylebox_override(state, StyleBoxEmpty.new())
	for state in ["", "focus_"]: quit_button.add_theme_color_override("font_%scolor" % state, DIM)
	for state in ["hover_", "pressed_", "hover_pressed_"]: quit_button.add_theme_color_override("font_%scolor" % state, Console.PANEL)
	quit_button.pressed.connect(func(): quit_requested.emit())
	add_child(quit_button)
	resized.connect(_layout)
	_layout()

func _layout() -> void:
	layout_scale = minf(size.x / 1280.0, size.y / 800.0)
	layout_origin = (size - Vector2(1280, 800) * layout_scale) * 0.5
	pivot_offset = size * 0.5
	if progress == null: return
	glow.material.set_shader_parameter("aspect", size.x / maxf(size.y, 1.0))
	progress.position = _at(Vector2(LEFT, 598))
	progress.size = Vector2(572, 26) * layout_scale
	quit_button.position = _at(Vector2(RIGHT - 160, 700))
	quit_button.size = Vector2(160, 34) * layout_scale
	quit_button.add_theme_font_size_override("font_size", maxi(12, roundi(22 * layout_scale)))
	queue_redraw()

func present(heading: String, message: String, stage: String) -> void:
	if stage == "failed":
		failed = true
		phase = "failed"
		completion_generation += 1
		if completion_tween != null: completion_tween.kill()
		scale = Vector2.ONE
		modulate = Color.WHITE
		progress.hide()
		title = heading.to_upper()
		detail = message
		queue_redraw()
		return
	var next_index := STAGES.find(stage)
	if failed or phase != "connecting" or next_index < stage_index: return
	if next_index >= ESTIMATE_CAPS.size(): return # Only complete() authorizes 100%.
	if next_index != stage_index:
		stage_elapsed = 0.0
		stage_start_value = progress.value
	stage_index = maxi(0, next_index)
	target = VALUES[stage_index]
	title = heading.to_upper()
	detail = message
	queue_redraw()

func complete() -> bool:
	completion_generation += 1
	var generation := completion_generation
	failed = false
	phase = "verifying"
	stage_index = 6
	target = 1.0
	progress.show()
	completion_tween = create_tween()
	completion_tween.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	completion_tween.tween_property(progress, "value", 1.0, maxf(0.65, (1.0 - progress.value) / 0.28))
	while completion_tween.is_running(): await get_tree().process_frame
	if generation != completion_generation: return false
	phase = "verified"
	title = "SYSTEM CHECK COMPLETE"
	detail = "All services connected. Opening Commander console."
	verification_started.emit()
	await get_tree().create_timer(0.85).timeout
	return generation == completion_generation

func _process(delta: float) -> void:
	elapsed += delta
	if progress == null: return
	if phase == "connecting" and not failed:
		stage_elapsed += delta
		var base := maxf(stage_start_value, target)
		var estimate := lerpf(base, maxf(base, ESTIMATE_CAPS[stage_index]), 1.0 - exp(-stage_elapsed / ESTIMATE_SECONDS[stage_index]))
		var goal := maxf(progress.value, estimate)
		progress.value = move_toward(progress.value, goal, delta * 0.22)
	queue_redraw()

## From the 1280x800 design to the window. Lettering is drawn at its final size, not stretched.
func _at(point: Vector2) -> Vector2: return (layout_origin + point * layout_scale).round()

func _width(text: String, font_size: int) -> float:
	return font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, maxi(8, roundi(font_size * layout_scale))).x / layout_scale

func _text(at: Vector2, text: String, font_size: int, ink: Color = INK) -> void:
	draw_string(font, _at(at), text, HORIZONTAL_ALIGNMENT_LEFT, -1, maxi(8, roundi(font_size * layout_scale)), ink)

func _right_text(at: Vector2, text: String, font_size: int, ink: Color = INK) -> void:
	_text(at - Vector2(_width(text, font_size), 0), text, font_size, ink)

func _draw() -> void:
	if font == null: return
	_text(Vector2(LEFT, 118), "FORGECHECK 1.0", 33)
	_right_text(Vector2(RIGHT, 118), "COMMANDER SYSTEM", 33, DIM)
	draw_line(_at(Vector2(LEFT, 142)), _at(Vector2(RIGHT, 142)), Console.EDGE, maxf(1.0, 3.0 * layout_scale))
	var blink := int(elapsed * 2) % 2 == 0
	# One line per service, as each one starts.
	for index in range(mini(stage_index + 1, SERVICES.size())):
		var done := index < stage_index
		var y := 210.0 + index * 62.0
		var label: String = "> " + SERVICES[index]
		_text(Vector2(LEFT, y), label, 33)
		var x := LEFT + _width(label, 33) + 10
		var room := int((RIGHT - 90 - x) / _width(".", 33))
		_text(Vector2(x, y), ".".repeat(maxi(0, room if done else mini(room, int(stage_elapsed * 14)))), 33, DIM)
		var state := "OK" if done else ("--" if failed else ("_" if blink else ""))
		_right_text(Vector2(RIGHT, y), state, 33)
	if not failed: _right_text(Vector2(RIGHT, 624), "%d%%" % floori(progress.value * 100), 44)
	var shown := ("ERROR: " if failed else "") + title.left(34)
	# A failure has the meter's room too, for its message.
	var line := 560.0 if failed else 674.0
	if failed: draw_rect(Rect2(_at(Vector2(LEFT - 10, line - 36)), Vector2(_width(shown, 33) + 20, 44) * layout_scale), INK)
	_text(Vector2(LEFT, line), shown, 33, Console.ALERT if failed else INK)
	if blink and not failed: draw_rect(Rect2(_at(Vector2(LEFT + _width(shown, 33) + 8, 648)), Vector2(18, 28) * layout_scale), INK)
	var wrap := TextServer.BREAK_MANDATORY | TextServer.BREAK_WORD_BOUND | TextServer.BREAK_ADAPTIVE
	draw_multiline_string(font, _at(Vector2(LEFT, line + 44)), detail, HORIZONTAL_ALIGNMENT_LEFT, (RIGHT - LEFT if failed else 520.0) * layout_scale, maxi(8, roundi(22 * layout_scale)), 4 if failed else 2, INK if failed else DIM, wrap)

func _unhandled_key_input(event: InputEvent) -> void:
	if is_visible_in_tree() and event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
		quit_requested.emit()
		get_viewport().set_input_as_handled()
