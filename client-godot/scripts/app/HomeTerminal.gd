extends PanelContainer
signal extent_changed
signal join_submitted(address: String)
signal friends_open_changed

const T = preload("res://scripts/ui/TerminalStyle.gd")
const P = preload("res://scripts/ui/Palette.gd")
const Portraits = preload("res://scripts/ui/Portraits.gd")
var heading: Label
var summary: Label
var rows: VBoxContainer
var footer: HFlowContainer
var previous: Array = []
var shell := StyleBoxFlat.new()
var meter: Control
var meter_values: Vector2i
var ready_fraction := 0.0
var meter_motion: Tween
var scan_motion: Tween
var appearance: Tween
var extent_motion: Tween
var body_extent := 0.0
var sweep := 1.0
var idle_cursor_on := true
var elapsed := 0.0
var darkness := 0.0:
	set(value):
		darkness = value
		shell.bg_color = Color("15292d").lerp(Color("0a1d21"), value)
		shell.border_color = Color("416769").lerp(Color("28565a"), value)
		queue_redraw()
var display_scale := 1.0
var join_open := false
var join_address: LineEdit
var join_button: Button
var join_clip: Control
var join_row: HBoxContainer
var join_motion: Tween
var friends_open := false
var friends_scroll: ScrollContainer
var friends_panel: Control
var friends_motion: Tween
var friends_reveal := 0.0
var roster_scroll: ScrollContainer

func _ready() -> void:
	T.panel(self, 10)
	shell.set_corner_radius_all(10)
	shell.set_corner_radius(CORNER_TOP_LEFT, 4)
	shell.set_border_width_all(1)
	shell.shadow_color = Color(0.012, 0.04, 0.045, 0.37)
	shell.shadow_size = 9
	shell.shadow_offset = Vector2(0, 5)
	for side in [SIDE_LEFT, SIDE_RIGHT]: shell.set_content_margin(side, 14)
	for side in [SIDE_TOP, SIDE_BOTTOM]: shell.set_content_margin(side, 12)
	add_theme_stylebox_override("panel", shell)
	darkness = darkness
	clip_contents = false
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 8)
	add_child(column)
	heading = label(column)
	heading.add_theme_font_size_override("font_size", 19)
	heading.add_theme_color_override("font_color", T.ACCENT)
	summary = label(column)
	summary.add_theme_color_override("font_color", T.INK)
	meter = Control.new()
	meter.mouse_filter = Control.MOUSE_FILTER_IGNORE
	meter.custom_minimum_size.y = 6
	meter.draw.connect(_draw_meter)
	meter.hide()
	column.add_child(meter)
	roster_scroll = ScrollContainer.new()
	roster_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	roster_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.add_child(roster_scroll)
	rows = VBoxContainer.new()
	rows.add_theme_constant_override("separation", 4)
	rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	roster_scroll.add_child(rows)
	footer = HFlowContainer.new()
	column.add_child(footer)
	resized.connect(_fit_indicators)
	visibility_changed.connect(_on_visibility)
	_on_visibility()

func set_display_scale(value: float) -> void:
	if is_equal_approx(value, display_scale): return
	display_scale = value
	if is_instance_valid(friends_scroll):
		set_friends_open(false, true)
		friends_scroll.queue_free()
		friends_scroll = null
		friends_panel = null
	theme.default_font_size = roundi(14 * value)
	heading.add_theme_font_size_override("font_size", roundi(19 * value))
	meter.custom_minimum_size.y = 6 * value
	for child in footer.get_children():
		child.add_theme_font_size_override("font_size", roundi(14 * value))
		child.custom_minimum_size.y = 32 * value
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
	var cursor := fmod(elapsed, 2.8) < 1.8
	if cursor != idle_cursor_on:
		idle_cursor_on = cursor
		if rows.get_child_count() == 0: queue_redraw()

func _draw() -> void:
	var inset := 9.0 * display_scale
	var gleam := Color(0.44, 0.8, 0.74, 0.11 - darkness * 0.03)
	var clear := Color(gleam, 0)
	var top := 3.0
	var bottom := top + 39.0 * display_scale
	draw_primitive(PackedVector2Array([Vector2(inset, top), Vector2(size.x - inset, top),
		Vector2(size.x - inset, bottom), Vector2(inset, bottom)]),
		PackedColorArray([gleam, gleam, clear, clear]), PackedVector2Array())
	var line_start := Vector2(inset, 1)
	var line_end := Vector2(size.x - inset, 1)
	draw_line(line_start, line_end, Color(0.32, 0.8, 0.72, 0.34))
	if sweep < 1.0:
		var x := lerpf(line_start.x, line_end.x, sweep)
		draw_line(Vector2(maxf(inset, x - 38 * display_scale), 1), Vector2(x, 1),
			Color(0.5, 1.0, 0.88, sin(sweep * PI) * 0.8), 2, true)
	if is_instance_valid(rows) and rows.get_child_count() == 0 and idle_cursor_on:
		draw_rect(Rect2(Vector2(size.x - inset - 9, size.y - inset - 6), Vector2(8, 2) * display_scale),
			Color(0.44, 0.86, 0.8, 0.62))

func _draw_meter() -> void:
	var gap := 3.0 * display_scale
	var width := maxf(1.0, (meter.size.x - gap * (meter_values.y - 1)) / maxi(1, meter_values.y))
	for index in range(meter_values.y):
		var segment := Rect2(Vector2(index * (width + gap), 0), Vector2(width, meter.size.y))
		meter.draw_rect(segment, Color("284447"))
		segment.size.x *= clampf(ready_fraction * meter_values.y - index, 0, 1)
		meter.draw_rect(segment, Color("77dbbb"))

func preferred_height() -> float:
	if friends_reveal > 0 and friends_scroll != null:
		return (132.0 + body_extent * (1.0 - friends_reveal)) * display_scale + friends_scroll.custom_minimum_size.y
	var extra := join_clip.custom_minimum_size.y + 8.0 if is_instance_valid(join_clip) and join_clip.visible else 0.0
	return (132.0 + body_extent) * display_scale + extra

func size_friends_extension(available: float) -> void:
	if friends_scroll == null: return
	var base := (132.0 + body_extent * (1.0 - friends_reveal)) * display_scale
	friends_scroll.custom_minimum_size.y = minf(maxf(0.0, available - base), 330 * display_scale * friends_reveal)

func open_friends(social: Node, profile: Dictionary) -> void:
	if friends_open:
		set_friends_open(false)
		return
	if not is_instance_valid(friends_panel):
		friends_scroll = ScrollContainer.new()
		friends_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		friends_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
		footer.get_parent().add_child(friends_scroll)
		friends_panel = preload("res://scripts/app/FriendsPanel.gd").new()
		friends_panel.docked = true
		friends_panel.ui_scale = display_scale
		friends_panel.social = social
		friends_panel.profile = profile
		friends_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		friends_panel.close_requested.connect(func(): set_friends_open(false))
		friends_scroll.add_child(friends_panel)
	friends_panel.profile = profile
	set_friends_open(true)

func set_friends_open(value: bool, immediate := false) -> void:
	if friends_scroll == null or (friends_open == value and not immediate): return
	if not value and not friends_scroll.visible: return
	if friends_motion != null: friends_motion.kill()
	friends_open = value
	friends_open_changed.emit()
	if value:
		friends_scroll.show()
		roster_scroll.hide()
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
	friends_motion = create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	friends_motion.tween_method(_update_friends_reveal, friends_reveal, 1.0 if value else 0.0, 0.28 if value else 0.20)
	if value:
		friends_motion.tween_callback(func():
			if friends_panel.form.visible and not friends_panel.submit.disabled:
				(friends_panel.host if friends_panel.host.text.is_empty() else friends_panel.username).grab_focus())
	else: friends_motion.tween_callback(_finish_friends_close)

func _update_friends_reveal(value: float) -> void:
	friends_reveal = value
	friends_scroll.modulate.a = smoothstep(0.0, 0.75, value)
	extent_changed.emit()

func _finish_friends_close() -> void:
	friends_scroll.hide()
	roster_scroll.show()
	extent_changed.emit()

func _set_body_extent(value: float) -> void:
	body_extent = value
	extent_changed.emit()

func _fit_indicators() -> void:
	for row in rows.get_children():
		var indicator: Label = row.get_child(-1)
		var font_size := indicator.get_theme_font_size("font_size")
		var natural := indicator.get_theme_font("font").get_string_size(indicator.text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
		indicator.custom_minimum_size.x = minf(ceilf(natural), size.x * 0.43)

func _update_meter(entries: Array, friends: bool) -> void:
	var seats := entries.filter(func(entry): return not friends and entry.kind in ["host", "player"])
	var next := Vector2i(seats.filter(func(entry): return entry.ready).size(), seats.size())
	meter.visible = next.y > 0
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

func button(value: String, pressed: Callable, primary := false) -> Button:
	return _add_button(footer, value, pressed, primary)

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
	footer.get_parent().add_child(join_clip)
	join_clip.hide()
	join_row = HBoxContainer.new()
	join_row.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	join_clip.add_child(join_row)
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

func present(entries: Array, message: String, friends := false) -> void:
	summary.text = message
	summary.tooltip_text = message
	if previous == [entries, friends]: return
	var old: Array = previous[0] if not previous.is_empty() else []
	previous = [entries.duplicate(true), friends]
	_update_meter(entries, friends)
	var extent := minf(entries.size(), 5) * (30.0 if friends else 28.0) + (10.0 if meter.visible else 0.0)
	if extent_motion != null: extent_motion.kill()
	if is_visible_in_tree():
		extent_motion = create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		extent_motion.tween_method(_set_body_extent, body_extent, extent, 0.26)
	else: _set_body_extent(extent)
	for child in rows.get_children():
		rows.remove_child(child)
		child.queue_free()
	for entry in entries:
		var row := HBoxContainer.new()
		row.custom_minimum_size.y = 24 * display_scale
		rows.add_child(row)
		var pip := Panel.new()
		pip.custom_minimum_size = Vector2.ONE * 6 * display_scale
		pip.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(pip)
		if friends:
			var icon := TextureRect.new()
			icon.custom_minimum_size = Vector2(26, 26) * display_scale
			icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			icon.texture = Portraits.texture(entry)
			row.add_child(icon)
		var text := label(row, str(entry.name) + (" (you)" if entry.get("you", false) else ""))
		text.tooltip_text = text.text
		var state := str(entry.get("activity", ""))
		if friends and entry.kind != "friend":
			state = {"incoming":"Request", "sent":"Sent", "blocked":"Blocked"}.get(entry.kind, "")
		elif not friends:
			state = "Open" if entry.kind == "open" else ("Auto" if entry.kind == "bot" else ("Ready" if entry.ready else "Waiting"))
		var indicator := label(row, state)
		indicator.tooltip_text = state
		indicator.size_flags_horizontal = Control.SIZE_SHRINK_END
		indicator.add_theme_font_size_override("font_size", roundi(12 * display_scale))
		var colors := {"Ready": Color("7ee9b4"), "Menu": Color("7ee9b4"), "Hosting": T.ACCENT,
			"In a game": Color("f5bf8e"), "Editing a deck": Color("8fcaff"), "Away": Color("e1c58a"),
			"In a lobby": Color("9cdcd8"), "Request": T.ACCENT, "Open": Color("4c696a")}
		var color: Color = colors.get(state, T.MUTED)
		indicator.add_theme_color_override("font_color", color)
		pip.add_theme_stylebox_override("panel", preload("res://scripts/ui/Palette.gd").box(color, Color.TRANSPARENT, 6, 0))
		if not old.has(entry) and is_visible_in_tree():
			row.modulate.a = 0.30
			var motion := row.create_tween().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
			motion.tween_property(row, "modulate:a", 1.0, 0.27)
	if not entries.is_empty() and is_visible_in_tree():
		if scan_motion != null: scan_motion.kill()
		scan_motion = create_tween().set_trans(Tween.TRANS_SINE)
		scan_motion.tween_method(func(value: float): sweep = value; queue_redraw(), 0.0, 1.0, 0.58)
	_fit_indicators()
	queue_redraw()
