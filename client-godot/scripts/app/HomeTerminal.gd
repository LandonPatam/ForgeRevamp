extends PanelContainer
## A desk unit beside the home computer: a plastic case with CRT glass, keycaps
## and status lights. Party shows four seat bays; Friends shows who is around.
signal extent_changed
signal join_submitted(address: String)
signal friends_open_changed
signal seat_pressed(entry: Dictionary)
signal seat_menu(entry: Dictionary, portrait: Rect2)
signal friend_action(friend: String, action: String)

const T = preload("res://scripts/ui/TerminalStyle.gd")
const P = preload("res://scripts/ui/Palette.gd")
const Portraits = preload("res://scripts/ui/Portraits.gd")
const INK := Color("9af0d6")
const DIM := Color("6fa99f")
const LIT := Color("7ff0c0")
const FAINT := Color("2c5a55")
const CASE := 12.0
const PAD := Vector2(14, 12)
const GAP := 8.0
const SHADOW := 26.0
const TRACE_HEIGHT := 38.0
const FRIEND_ROW := 40.0
const NO_SEAT := {"name": "", "kind": "none", "ready": false}
const STATE_COLORS := {"Ready": LIT, "Menu": LIT, "Hosting": T.ACCENT, "Waiting": T.ACCENT, "Request": T.ACCENT, "Party invite": T.ACCENT, "Invited": T.ACCENT,
	"In a game": Color("f5bf8e"), "Editing a deck": Color("8fcaff"), "Away": Color("e1c58a"), "In a lobby": Color("9cdcd8")}

## One seat at the table: a portrait well, a ready light under it, name and state.
## An empty bay with act "add" offers a bot; act "bot" removes it, or opens its decks on a right-click.
class SeatBay extends Control:
	signal pressed
	signal menu
	var entry: Dictionary
	var state := ""
	var unit := 1.0
	var index := 0
	var clock := 0.0
	var wide := false

	var hovered := false
	var hover := 0.0

	func _ready() -> void:
		if entry.get("act", "") == "": return
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		mouse_entered.connect(func(): hovered = true)
		mouse_exited.connect(func(): hovered = false)

	func _process(delta: float) -> void:
		var next := move_toward(hover, float(hovered), delta / 0.12)
		if next == hover: return
		hover = next
		queue_redraw()

	func _gui_input(event: InputEvent) -> void:
		if entry.get("act", "") == "" or not event is InputEventMouseButton or not event.pressed: return
		if event.button_index == MOUSE_BUTTON_LEFT: pressed.emit()
		elif event.button_index == MOUSE_BUTTON_RIGHT and entry.act == "bot": menu.emit()
		else: return
		accept_event()

	func portrait_rect() -> Rect2:
		var side := well()
		return Rect2(0.0 if wide else (size.x - side) * 0.5, 0, side, side).abs()

	## A plus for an empty bay; the same strokes turned 45 degrees mean remove.
	func _cross(rect: Rect2, turned: bool, color: Color) -> void:
		var arm := rect.size.x * 0.16
		for axis in [Vector2.RIGHT, Vector2.DOWN]:
			var way: Vector2 = axis.rotated(PI / 4 if turned else 0.0) * arm
			draw_line(rect.get_center() - way, rect.get_center() + way, color, 2.0 * unit)

	func well() -> float: return 30.0 * unit if wide else minf(size.x, 62.0 * unit)

	func _draw() -> void:
		var side := well()
		var rect := Rect2(0.0 if wide else (size.x - side) * 0.5, 0, side, side).abs()
		var vacant: bool = entry.kind in ["open", "none"]
		if vacant:
			# One bay after another brightens while the table waits for people.
			var glow := maxf(0.0, 1.0 - absf(fmod(clock / 0.8, 7.0) - index - 1.0))
			var ink := FAINT.lerp(INK, glow * 0.55)
			draw_rect(rect, Color(INK, 0.03 + glow * 0.05))
			var arm := side * 0.2
			for corner in [Vector2(0, 0), Vector2(1, 0), Vector2(0, 1), Vector2(1, 1)]:
				var inward: Vector2 = Vector2.ONE - corner * 2.0
				var at: Vector2 = rect.position + corner * side + inward * unit * 0.75
				draw_line(at - Vector2(inward.x * unit * 0.75, 0), at + Vector2(inward.x * arm, 0), ink, 1.5 * unit)
				draw_line(at, at + Vector2(0, inward.y * arm), ink, 1.5 * unit)
			if entry.get("act", "") == "add":
				draw_rect(rect, Color(INK, 0.10 * hover))
				_cross(rect, false, DIM.lerp(INK, maxf(hover, glow * 0.5)))
		else:
			draw_rect(rect, Color("0d3a35"))
			var portrait := Portraits.texture(entry)
			if portrait != null: draw_texture_rect(portrait, rect, false)
			else: _text(str(entry.name).left(1).to_upper(), rect.position.y + side * 0.68, 26 if not wide else 16, INK, rect.position.x, side, HORIZONTAL_ALIGNMENT_CENTER)
			if entry.get("act", "") == "bot" and hover > 0.0:
				draw_rect(rect, Color(0.01, 0.07, 0.07, 0.68 * hover))
				_cross(rect, true, Color(INK, hover))
		if entry.kind == "none": return
		var color: Color = STATE_COLORS.get(state, DIM)
		if not vacant:
			var light := color
			if state == "Waiting": light.a = 0.7 + 0.25 * sin(clock * 3.2)
			draw_rect(Rect2(rect.position.x, rect.end.y + (1 if wide else 4) * unit, side, (2 if wide else 3) * unit), light)
		var title: String = ("Add bot" if hover > 0.5 else "Seat %d" % (index + 1)) if vacant else "You" if entry.get("you", false) else str(entry.name)
		if wide:
			var from := side + 10 * unit
			_text(state, 20 * unit, 12, color, from, size.x - from, HORIZONTAL_ALIGNMENT_RIGHT)
			var taken := T.font().get_string_size(state, HORIZONTAL_ALIGNMENT_LEFT, -1, roundi(12 * unit)).x + 8 * unit
			_text(title, 20 * unit, 14, DIM if vacant else INK, from, size.x - from - taken, HORIZONTAL_ALIGNMENT_LEFT)
			return
		_text(title, side + 22 * unit, 13, DIM if vacant else INK, 0, size.x, HORIZONTAL_ALIGNMENT_CENTER)
		_text(state, side + 37 * unit, 12, color, 0, size.x, HORIZONTAL_ALIGNMENT_CENTER)

	func _text(value: String, baseline: float, points: int, color: Color, left: float, width: float, align: HorizontalAlignment) -> void:
		var font := T.font()
		var font_size := roundi(points * unit)
		var shown := value
		while shown.length() > 1 and font.get_string_size(shown, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x > width:
			shown = shown.trim_suffix("…").left(-1) + "…" if shown.trim_suffix("…").length() > 1 else shown.left(1)
		draw_string(font, Vector2(left, baseline), shown, align, width, font_size, color)

var heading: Label
var summary: Label
var glass: MarginContainer
var glass_column: VBoxContainer
var body: VBoxContainer
var column: VBoxContainer
var trace: Control
var rows: GridContainer
var footer: HFlowContainer
var previous: Array = []
var frame := StyleBoxEmpty.new()
var chassis := ShaderMaterial.new()
var key_styles: Dictionary = {}
var facing := 1.0:
	set(value):
		facing = value
		chassis.set_shader_parameter("facing", value)
var meter: Control
var meter_values: Vector2i
var ready_fraction := 0.0
var online_friends := 0
var meter_motion: Tween
var scan_motion: Tween
var appearance: Tween
var extent_motion: Tween
var body_extent := 0.0
var target_extent := -1.0
var sweep := 1.0:
	set(value):
		sweep = value
		chassis.set_shader_parameter("sweep", value)
var elapsed := 0.0
var last_tick := 0.0
var darkness := 0.0:
	set(value):
		darkness = value
		chassis.set_shader_parameter("darkness", value)
		_paint_keys()
var display_scale := 1.0
var join_open := false
var join_address: LineEdit
var join_button: Button
var join_clip: Control
var join_row: HBoxContainer
var join_motion: Tween
var friends_open := false
var friends_scroll: ScrollContainer
var friends_frame: MarginContainer
var friends_panel: Control
var friends_motion: Tween
var friends_reveal := 0.0
## Full height of the open friends menu; the reveal only uncovers it.
var extension := 0.0
## Tallest the unit may be while its menu is closed (set by ComputerMenu).
var collapsed_limit := INF
var stage: MarginContainer
var roster_scroll: ScrollContainer

func _ready() -> void:
	theme = T.theme()
	theme.set_color("font_color", "Label", INK)
	add_theme_stylebox_override("panel", frame)
	chassis.shader = preload("res://scripts/app/HomeTerminal.gdshader")
	material = chassis
	for state in ["normal", "hover", "pressed", "disabled", "focus"]:
		var box := StyleBoxFlat.new()
		box.set_corner_radius_all(4)
		key_styles[state] = box
	column = VBoxContainer.new()
	add_child(column)
	glass = MarginContainer.new()
	glass.clip_contents = true
	glass.size_flags_vertical = Control.SIZE_EXPAND_FILL
	glass.item_rect_changed.connect(_fit_chassis)
	column.add_child(glass)
	glass_column = VBoxContainer.new()
	glass.add_child(glass_column)
	var titles := VBoxContainer.new()
	titles.add_theme_constant_override("separation", 0)
	glass_column.add_child(titles)
	heading = label(titles)
	summary = label(titles)
	summary.add_theme_color_override("font_color", DIM)
	# Lobby errors are whole sentences, so the line may wrap once.
	summary.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	summary.max_lines_visible = 2
	summary.minimum_size_changed.connect(func(): extent_changed.emit())
	body = VBoxContainer.new()
	# The roster and the friends menu share one area, so neither pushes the other.
	stage = MarginContainer.new()
	stage.size_flags_vertical = Control.SIZE_EXPAND_FILL
	glass_column.add_child(stage)
	stage.add_child(body)
	trace = Control.new()
	trace.mouse_filter = Control.MOUSE_FILTER_IGNORE
	trace.draw.connect(_draw_trace)
	trace.hide()
	body.add_child(trace)
	roster_scroll = ScrollContainer.new()
	roster_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	roster_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_child(roster_scroll)
	rows = GridContainer.new()
	rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	roster_scroll.add_child(rows)
	var chin := HBoxContainer.new()
	column.add_child(chin)
	footer = HFlowContainer.new()
	footer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	chin.resized.connect(func(): extent_changed.emit())
	chin.add_child(footer)
	meter = Control.new()
	meter.mouse_filter = Control.MOUSE_FILTER_IGNORE
	meter.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	meter.draw.connect(_draw_meter)
	chin.add_child(meter)
	_apply_metrics()
	darkness = darkness
	resized.connect(_fit_body)
	visibility_changed.connect(_on_visibility)
	_on_visibility()

func _apply_metrics() -> void:
	var unit := display_scale
	theme.default_font_size = roundi(14 * unit)
	heading.add_theme_font_size_override("font_size", roundi(19 * unit))
	for side in [SIDE_LEFT, SIDE_RIGHT, SIDE_TOP, SIDE_BOTTOM]: frame.set_content_margin(side, CASE * unit)
	for side in ["left", "right"]: glass.add_theme_constant_override("margin_" + side, roundi(PAD.x * unit))
	for side in ["top", "bottom"]: glass.add_theme_constant_override("margin_" + side, roundi(PAD.y * unit))
	column.add_theme_constant_override("separation", roundi(CASE * unit))
	for box in [glass_column, body, rows]:
		for gap in ["separation", "h_separation", "v_separation"]: box.add_theme_constant_override(gap, roundi(GAP * unit))
	footer.add_theme_constant_override("h_separation", roundi(GAP * unit))
	meter.custom_minimum_size = Vector2(46, 8) * unit
	trace.custom_minimum_size.y = TRACE_HEIGHT * unit
	chassis.set_shader_parameter("unit", unit)
	chassis.set_shader_parameter("pad", SHADOW * unit)
	for child in footer.get_children(): _size_key(child)
	_paint_keys()

func _fit_chassis() -> void:
	var rect := Rect2(column.position + glass.position, glass.size)
	chassis.set_shader_parameter("panel_size", size)
	chassis.set_shader_parameter("glass", Vector4(rect.position.x, rect.position.y, rect.size.x, rect.size.y))
	queue_redraw()

func set_display_scale(value: float) -> void:
	if is_equal_approx(value, display_scale): return
	display_scale = value
	if is_instance_valid(friends_scroll):
		set_friends_open(false, true)
		friends_frame.queue_free()
		friends_scroll = null
		friends_panel = null
	_apply_metrics()
	if is_instance_valid(join_button):
		join_button.add_theme_font_size_override("font_size", roundi(14 * value))
		join_button.custom_minimum_size.y = 32 * value
		if join_open: _set_join_extent(maxf(38 * value, join_row.get_combined_minimum_size().y))
	# Rebuild only when the device scale or roster actually changes.
	if not previous.is_empty():
		var entries: Array = previous[0]
		var friends: bool = previous[1]
		previous.clear()
		present(entries, summary.text, friends)
	queue_redraw()

func _on_visibility() -> void:
	if not is_visible_in_tree():
		set_join_open(false, true)
		set_friends_open(false, true)
		set_process(false)
		return
	set_process(true)
	if appearance != null: appearance.kill()
	modulate.a = 0.0
	appearance = create_tween().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	appearance.tween_property(self, "modulate:a", 1.0, 0.24)

func _process(delta: float) -> void:
	elapsed += delta
	# Slow idle motion only; the text and case stay untouched between changes.
	if elapsed - last_tick < 0.033: return
	last_tick = elapsed
	if trace.is_visible_in_tree(): trace.queue_redraw()
	elif body.visible:
		for bay in rows.get_children():
			if bay is SeatBay and (bay.entry.kind in ["open", "none"] or bay.state == "Waiting"):
				bay.clock = elapsed
				bay.queue_redraw()

func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size).grow(SHADOW * display_scale), Color.WHITE)

## Status lights on the case: one per human seat, or a single light for Friends.
func _draw_meter() -> void:
	var unit := display_scale
	var count := maxi(1, meter_values.y)
	for index in range(count):
		var lit := clampf(ready_fraction * meter_values.y - index, 0, 1) if meter_values.y > 0 else float(online_friends > 0)
		var center := Vector2(meter.size.x - (count - index - 0.5) * 12 * unit, meter.size.y * 0.5)
		meter.draw_circle(center, 4 * unit, Color("353e41").lerp(Color("0b1011"), darkness), true, -1, true)
		if lit > 0: meter.draw_circle(center, 5.5 * unit, Color(LIT, 0.22 * lit), true, -1, true)
		meter.draw_circle(center, 2.8 * unit, Color("54605f").lerp(Color("26302f"), darkness).lerp(LIT, lit), true, -1, true)

## A signal line with one peak per friend who is online; flat when nobody is.
func _draw_trace() -> void:
	var unit := display_scale
	var width := trace.size.x
	var base := trace.size.y * 0.72
	var head := fmod(elapsed / 3.6, 1.25)
	var points := PackedVector2Array()
	var colors := PackedColorArray()
	var steps := maxi(2, int(width / (1.5 * unit)))
	for step in range(steps + 1):
		var x := float(step) / steps
		var lift := 0.0
		for friend in range(online_friends):
			var offset := (x - (friend + 0.5) / online_friends) * width / unit
			lift += exp(-offset * offset / 9.0) - 0.28 * exp(-pow(absf(offset) - 8.0, 2.0) / 12.0)
		points.append(Vector2(x * width, base - lift * trace.size.y * 0.62))
		var behind := head - x
		var glow := exp(-behind * 7.0) if behind >= 0.0 else 0.0
		colors.append(FAINT.lerp(DIM, 0.35 if online_friends > 0 else 0.0).lerp(INK, glow))
	trace.draw_polyline_colors(points, colors, 1.5 * unit, true)

func _size_key(key: Button) -> void:
	key.add_theme_font_size_override("font_size", roundi(14 * display_scale))
	key.custom_minimum_size.y = 32 * display_scale

## Keycaps share the case plastic: raised by a thick lower edge, flat when pressed.
func _paint_keys() -> void:
	if key_styles.is_empty(): return
	var unit := display_scale
	var plastic := Color("ccd2d4").lerp(Color("3c4d4d"), darkness)
	var side := Color("6f797c").lerp(Color("121a1b"), darkness)
	for state in key_styles:
		var box: StyleBoxFlat = key_styles[state]
		var down: bool = state == "pressed"
		box.bg_color = plastic.lightened(0.10) if state == "hover" else plastic.darkened(0.08) if down else plastic
		if state == "disabled": box.bg_color = Color("b7bec0").lerp(Color("273233"), darkness)
		box.border_color = side
		box.set_border_width_all(maxi(1, roundi(unit)))
		box.border_width_bottom = roundi((1 if down or state == "disabled" else 3) * unit)
		box.border_width_top = roundi((3 if down else 1) * unit)
		if state == "focus":
			box.draw_center = false
			box.border_color = Color("245f5b").lerp(INK, darkness)
			box.set_border_width_all(roundi(2 * unit))
		box.set_content_margin(SIDE_LEFT, 13 * unit)
		box.set_content_margin(SIDE_RIGHT, 13 * unit)
		box.set_content_margin(SIDE_TOP, (6 if down else 4) * unit)
		box.set_content_margin(SIDE_BOTTOM, (4 if down else 6) * unit)
	var ink := Color("263034").lerp(Color("d8efe9"), darkness)
	var quiet := Color("5f6b6f").lerp(Color("819794"), darkness)
	for key in footer.get_children():
		for state in ["", "hover_", "pressed_", "focus_", "hover_pressed_"]: key.add_theme_color_override("font_%scolor" % state, ink)
		key.add_theme_color_override("font_disabled_color", quiet)
	meter.queue_redraw()

func _base_height() -> float:
	var titles: Control = heading.get_parent()
	return (3 * CASE + 2 * PAD.y + GAP) * display_scale + titles.get_combined_minimum_size().y \
		+ maxf(32 * display_scale, footer.get_parent().size.y) + 1

func preferred_height() -> float:
	var base := _base_height()
	var extra := join_clip.custom_minimum_size.y + GAP * display_scale if is_instance_valid(join_clip) and join_clip.visible else 0.0
	var collapsed := minf(collapsed_limit, base + body_extent * display_scale + extra)
	if friends_reveal <= 0 or friends_scroll == null: return collapsed
	return lerpf(collapsed, base + extension, friends_reveal)

func size_friends_extension(available: float) -> void:
	if friends_scroll == null: return
	var content := clampf(friends_panel.get_combined_minimum_size().y, 120 * display_scale, 330 * display_scale)
	extension = minf(content, maxf(0.0, available - _base_height()))

func open_friends(social: Node, profile: Dictionary) -> void:
	if friends_open:
		set_friends_open(false)
		return
	if not is_instance_valid(friends_panel):
		friends_scroll = ScrollContainer.new()
		friends_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		# The bar's strip is always reserved, in the glass margin: its coming and
		# going never narrows the menu, so no button wraps to another line.
		friends_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_RESERVE
		friends_frame = MarginContainer.new()
		friends_frame.add_theme_constant_override("margin_right", -ceili(friends_scroll.get_v_scroll_bar().get_combined_minimum_size().x))
		friends_frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
		friends_frame.add_child(friends_scroll)
		stage.add_child(friends_frame)
		friends_panel = preload("res://scripts/app/FriendsPanel.gd").new()
		friends_panel.docked = true
		friends_panel.ui_scale = display_scale
		friends_panel.social = social
		friends_panel.profile = profile
		friends_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		friends_panel.close_requested.connect(func(): set_friends_open(false))
		friends_scroll.add_child(friends_panel)
		friends_panel.minimum_size_changed.connect(func(): extent_changed.emit())
	friends_panel.profile = profile
	set_friends_open(true)

func set_friends_open(value: bool, immediate := false) -> void:
	if friends_scroll == null or (friends_open == value and not immediate): return
	if not value and not friends_scroll.visible: return
	if friends_motion != null: friends_motion.kill()
	friends_open = value
	# The key swaps its caption for Close; its cap must not change size under it.
	if value:
		for key in footer.get_children(): key.custom_minimum_size.x = key.size.x
	friends_open_changed.emit()
	if value:
		friends_scroll.show()
		friends_scroll.scroll_vertical = 0
		friends_panel.process_mode = Node.PROCESS_MODE_INHERIT
	else:
		var focus := get_viewport().gui_get_focus_owner()
		if is_instance_valid(focus) and friends_panel.is_ancestor_of(focus): focus.release_focus()
		friends_panel.password.clear()
		friends_panel.code.clear()
		friends_panel.process_mode = Node.PROCESS_MODE_DISABLED
	if immediate:
		_update_friends_reveal(1.0 if value else 0.0)
		if not value: _finish_friends_close()
		return
	_update_friends_reveal(friends_reveal)
	friends_motion = create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)
	# Two frames let a new menu wrap its text and settle before it is uncovered.
	if value: friends_motion.tween_interval(0.035)
	friends_motion.tween_method(_update_friends_reveal, friends_reveal, 1.0 if value else 0.0, 0.30 if value else 0.24)
	if value:
		friends_motion.tween_callback(func():
			if friends_panel.form.visible and not friends_panel.submit.disabled:
				(friends_panel.host if friends_panel.host.text.is_empty() else friends_panel.username).grab_focus())
	else: friends_motion.tween_callback(_finish_friends_close)

func _update_friends_reveal(value: float) -> void:
	friends_reveal = value
	# One fades out before the other fades in, so their text never overlaps.
	body.modulate.a = 1.0 - smoothstep(0.0, 0.4, value)
	body.visible = value < 0.4
	friends_scroll.modulate.a = smoothstep(0.4, 0.9, value)
	friends_scroll.get_v_scroll_bar().modulate.a = smoothstep(0.97, 1.0, value)
	extent_changed.emit()

func _finish_friends_close() -> void:
	friends_scroll.hide()
	for key in footer.get_children(): key.custom_minimum_size.x = 0
	extent_changed.emit()

func _set_body_extent(value: float) -> void:
	body_extent = value
	extent_changed.emit()

## Seat bays share the glass width; a narrow or strongly scaled unit lists them.
func _fit_body() -> void:
	_fit_chassis()
	if previous.is_empty(): return
	var unit := display_scale
	var inner := size.x - 2 * (CASE + PAD.x) * unit
	var count := rows.get_child_count()
	var extent := 0.0
	if previous[1]:
		rows.columns = 1
		extent = TRACE_HEIGHT + (GAP + minf(count, 4.5) * (FRIEND_ROW + GAP) - GAP if count > 0 else 0.0)
	else:
		var idle: bool = previous[0].is_empty()
		var wide := not idle and inner / unit < 230
		rows.columns = 1 if wide else 4
		var well := minf((inner / unit - 3 * GAP) / 4, 62)
		var height := 34.0 if wide else well + (2 if idle else 42)
		for bay in rows.get_children():
			bay.unit = unit
			bay.wide = wide
			bay.custom_minimum_size.y = height * unit
			bay.queue_redraw()
		extent = height if not wide else count * (height + GAP) - GAP
	if is_equal_approx(extent, target_extent): return
	target_extent = extent
	if extent_motion != null: extent_motion.kill()
	if is_visible_in_tree():
		extent_motion = create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		# No scroll bar flashing past while the glass is still growing.
		roster_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_NEVER
		extent_motion.tween_method(_set_body_extent, body_extent, extent, 0.26)
		extent_motion.tween_interval(0.05)
		extent_motion.tween_callback(func(): roster_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO)
	else:
		roster_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
		_set_body_extent(extent)

func _update_meter(entries: Array, friends: bool) -> void:
	var seats := entries.filter(func(entry): return not friends and entry.kind in ["host", "player"] and not entry.get("solo", false))
	var next := Vector2i(seats.filter(func(entry): return entry.ready).size(), seats.size())
	if next == meter_values: return
	meter_values = next
	if meter_motion != null: meter_motion.kill()
	meter_motion = create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	meter_motion.tween_method(func(value: float): ready_fraction = value; meter.queue_redraw(),
		ready_fraction, float(next.x) / maxi(1, next.y), 0.30)

func label(parent: Control, value := "") -> Label:
	var node := Label.new()
	node.text = value
	node.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	node.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(node)
	return node

func button(value: String, pressed: Callable) -> Button:
	var node := Button.new()
	node.text = value
	for state in key_styles: node.add_theme_stylebox_override(state, key_styles[state])
	footer.add_child(node)
	_size_key(node)
	_paint_keys()
	node.pressed.connect(pressed)
	return node

func _add_button(parent: Control, value: String, pressed: Callable, primary: bool) -> Button:
	var node := Button.new()
	node.text = value
	T.button(node, primary)
	node.custom_minimum_size.y = 32
	parent.add_child(node)
	node.pressed.connect(pressed)
	return node

func configure_join(address: String) -> void:
	join_clip = Control.new()
	join_clip.clip_contents = true
	join_clip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	glass_column.add_child(join_clip)
	join_clip.hide()
	join_row = HBoxContainer.new()
	join_row.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	join_clip.add_child(join_row)
	# Opening before the first layout would otherwise keep the minimum width as an offset.
	join_clip.resized.connect(func(): join_row.offset_right = 0.0)
	join_address = LineEdit.new()
	join_address.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	join_address.placeholder_text = "Host address"
	join_address.max_length = 255
	join_address.text = address
	join_address.add_theme_color_override("font_color", T.INK)
	join_address.add_theme_color_override("font_placeholder_color", T.MUTED)
	join_address.add_theme_color_override("caret_color", T.INK)
	join_address.add_theme_stylebox_override("normal", P.box(Color("071519"), T.EDGE, 4, 8))
	join_address.add_theme_stylebox_override("focus", P.box(Color("0b2325"), T.INK, 4, 8))
	join_address.text_submitted.connect(func(_value): _submit_join())
	join_row.add_child(join_address)
	join_button = _add_button(join_row, "Connect", _submit_join, true)

func _submit_join() -> void:
	if join_open: join_submitted.emit(join_address.text.strip_edges())

func set_join_available(value: bool) -> void:
	if not value: set_join_open(false)
	if join_button != null: join_button.disabled = not value

func set_join_open(value: bool, immediate := false) -> void:
	if join_clip == null or (join_open == value and not immediate): return
	if not value and not join_clip.visible: return
	if join_motion != null: join_motion.kill()
	join_open = value
	if value:
		join_clip.show()
		join_row.process_mode = Node.PROCESS_MODE_INHERIT
		join_address.grab_focus()
		join_address.select_all()
	else:
		if join_address.has_focus(): join_address.release_focus()
		if join_button.has_focus(): join_button.release_focus()
		join_row.process_mode = Node.PROCESS_MODE_DISABLED
	var height := maxf(38 * display_scale, join_row.get_combined_minimum_size().y) if value else 0.0
	if immediate:
		_set_join_extent(height)
		if not value: join_clip.hide()
		return
	join_motion = create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	join_motion.tween_method(_set_join_extent, join_clip.custom_minimum_size.y, height, 0.24 if value else 0.19)
	if not value:
		join_motion.tween_callback(func():
			join_clip.hide()
			extent_changed.emit())

func _set_join_extent(value: float) -> void:
	join_clip.custom_minimum_size.y = value
	var height := maxf(38 * display_scale, join_row.get_combined_minimum_size().y)
	join_row.position.y = minf(0.0, value - height)
	join_row.modulate.a = clampf(value / height, 0, 1)
	extent_changed.emit()

func _state(entry: Dictionary, friends: bool) -> String:
	if friends:
		if entry.get("action", "") == "join": return "Party invite"
		if entry.get("action", "") == "invited": return "Invited"
		if entry.kind == "friend": return str(entry.get("activity", ""))
		return {"incoming": "Request", "sent": "Sent", "blocked": "Blocked"}.get(entry.kind, "")
	if entry.get("solo", false): return ""
	return {"open": "Open", "bot": "Bot", "none": ""}.get(entry.kind, "Ready" if entry.ready else "Waiting")

func _friend_row(entry: Dictionary) -> Control:
	var row := HBoxContainer.new()
	row.custom_minimum_size.y = FRIEND_ROW * display_scale
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_theme_constant_override("separation", roundi(10 * display_scale))
	var state := _state(entry, true)
	var here: bool = entry.kind == "friend" and state != "Offline"
	var icon := TextureRect.new()
	icon.custom_minimum_size = Vector2.ONE * 36 * display_scale
	icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.texture = Portraits.texture(entry)
	icon.modulate = Color.WHITE if here else Color(0.5, 0.62, 0.6)
	row.add_child(icon)
	var text := VBoxContainer.new()
	text.name = "Text"
	text.add_theme_constant_override("separation", 0)
	text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	text.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(text)
	var title := label(text, str(entry.name))
	title.tooltip_text = title.text
	title.add_theme_color_override("font_color", INK if here else DIM)
	var activity := label(text, state)
	activity.name = "Activity"
	activity.add_theme_font_size_override("font_size", roundi(12 * display_scale))
	activity.add_theme_color_override("font_color", STATE_COLORS.get(state, DIM))
	match entry.get("action", ""):
		"invite": _row_button(row, entry, "Invite", "invite", false, "Invite %s to your party" % entry.name)
		"inviting": _row_button(row, entry, "Inviting…", "", false, "Waiting for your lobby's address").disabled = true
		"join":
			_row_button(row, entry, "Join", "join", true, "Join %s's party" % entry.name)
			_row_button(row, entry, "×", "decline", false, "Decline")
	return row

func _row_button(row: Control, entry: Dictionary, text: String, action: String, primary: bool, hint: String) -> Button:
	# Deferred: the press rebuilds this row.
	var node := _add_button(row, text, func(): friend_action.emit.call_deferred(str(entry.name), action), primary)
	node.tooltip_text = hint
	node.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	node.custom_minimum_size.y = 28 * display_scale
	node.add_theme_font_size_override("font_size", roundi(13 * display_scale))
	return node

func _seat_bay(entry: Dictionary, index: int) -> Control:
	var bay := SeatBay.new()
	bay.entry = entry
	bay.index = index
	bay.state = _state(entry, false)
	bay.clock = elapsed
	bay.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if entry.kind != "none": bay.tooltip_text = str(entry.name) + (" (you)" if entry.get("you", false) else "")
	if entry.get("act", "") == "add": bay.tooltip_text = "Add a bot"
	elif entry.get("act", "") == "bot": bay.tooltip_text = "%s\n%s\nClick to remove  ·  Right-click for decks" % [entry.name, entry.get("deck", "")]
	# Deferred: the press rebuilds this row of bays.
	bay.pressed.connect(func(): seat_pressed.emit.call_deferred(entry))
	bay.menu.connect(func():
		var well: Rect2 = bay.portrait_rect()
		seat_menu.emit.call_deferred(entry, Rect2(bay.global_position + well.position, well.size)))
	return bay

func present(entries: Array, message: String, friends := false) -> void:
	summary.text = message
	summary.tooltip_text = message
	if previous == [entries, friends]: return
	var old: Array = previous[0] if not previous.is_empty() else []
	previous = [entries.duplicate(true), friends]
	_update_meter(entries, friends)
	online_friends = entries.filter(func(entry): return friends and entry.kind == "friend" and entry.get("activity", "Offline") != "Offline").size()
	trace.visible = friends
	meter.queue_redraw()
	for child in rows.get_children():
		rows.remove_child(child)
		child.queue_free()
	# An empty table still shows its four seats.
	var shown: Array = entries if friends or not entries.is_empty() else [NO_SEAT, NO_SEAT, NO_SEAT, NO_SEAT]
	for index in range(shown.size()):
		var entry: Dictionary = shown[index]
		var row := _friend_row(entry) if friends else _seat_bay(entry, index)
		rows.add_child(row)
		if entry.kind != "none" and not old.has(entry) and is_visible_in_tree():
			row.modulate.a = 0.30
			var motion := row.create_tween().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
			motion.tween_property(row, "modulate:a", 1.0, 0.27)
	if not entries.is_empty() and is_visible_in_tree():
		if scan_motion != null: scan_motion.kill()
		scan_motion = create_tween().set_trans(Tween.TRANS_SINE)
		scan_motion.tween_property(self, "sweep", 1.0, 0.58).from(0.0)
	_fit_body()
