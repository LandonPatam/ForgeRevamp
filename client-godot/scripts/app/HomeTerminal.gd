extends PanelContainer
## What one of the workstation's side monitors shows. Party has four seat bays;
## Friends lists who is around. The monitor, its light and its keys belong to the
## photograph; this is only the picture on its glass (see SideGlass.gd).
signal extent_changed
signal join_submitted(address: String)
signal friends_open_changed
signal seat_pressed(entry: Dictionary)
signal seat_menu(entry: Dictionary, portrait: Rect2)
signal friend_action(friend: String, action: String)

const T = preload("res://scripts/ui/TerminalStyle.gd")
const P = preload("res://scripts/ui/Palette.gd")
const Portraits = preload("res://scripts/ui/Portraits.gd")
const INK := Color("f6e4ff")
const DIM := Color("cfa3f2")
const LIT := Color("8ff5c8")
const FAINT := Color("8a55b8")
const EDGE := Color("b538ff")
const WELL := Color("1c0730")
const GAP := 8.0
const FRIEND_ROW := 34.0
const NO_SEAT := {"name": "", "kind": "none", "ready": false}
const STATE_COLORS := {"Ready": LIT, "Menu": LIT, "Hosting": Color("ffd48a"), "Waiting": Color("ffd48a"), "Request": Color("ffd48a"), "Party invite": Color("ffd48a"), "Invited": Color("ffd48a"),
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
	var tall := 62.0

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
		return Rect2((size.x - side) * 0.5, 0, side, side).abs()

	## A plus for an empty bay; the same strokes turned 45 degrees mean remove.
	func _cross(rect: Rect2, turned: bool, color: Color) -> void:
		var arm := rect.size.x * 0.16
		for axis in [Vector2.RIGHT, Vector2.DOWN]:
			var way: Vector2 = axis.rotated(PI / 4 if turned else 0.0) * arm
			draw_line(rect.get_center() - way, rect.get_center() + way, color, 2.0 * unit)

	func well() -> float: return minf(size.x, tall * unit)

	func _draw() -> void:
		var side := well()
		var rect := Rect2((size.x - side) * 0.5, 0, side, side).abs()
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
			draw_rect(rect, WELL)
			var portrait := Portraits.texture(entry)
			if portrait != null: draw_texture_rect(portrait, rect, false)
			else: _text(str(entry.name).left(1).to_upper(), rect.position.y + side * 0.68, 26, INK, rect.position.x, side, HORIZONTAL_ALIGNMENT_CENTER)
			if entry.get("act", "") == "bot" and hover > 0.0:
				draw_rect(rect, Color(WELL, 0.74 * hover))
				_cross(rect, true, Color(INK, hover))
		if entry.kind == "none": return
		var color: Color = STATE_COLORS.get(state, DIM)
		if not vacant:
			var light := color
			if state == "Waiting": light.a = 0.7 + 0.25 * sin(clock * 3.2)
			draw_rect(Rect2(rect.position.x, rect.end.y + 4 * unit, side, 3 * unit), light)
		var title: String = ("Add bot" if hover > 0.5 else "Seat %d" % (index + 1)) if vacant else "You" if entry.get("you", false) else str(entry.name)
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
var rows: GridContainer
var previous: Array = []
var meter_values: Vector2i
var ready_fraction := 0.0
var online_friends := 0
var meter_motion: Tween
var scan_motion: Tween
var appearance: Tween
var sweep := 1.0:
	set(value):
		sweep = value
		queue_redraw()
var elapsed := 0.0
var last_tick := 0.0
var darkness := 1.0
var display_scale := 1.0
var join_open := false
var join_address: LineEdit
var join_button: Button
var join_clip: VBoxContainer
var join_reveal := 0.0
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
## The friends menu opens at the interface scale, larger than the glass's own.
var menu_scale := 1.0
var stage: MarginContainer
var roster_scroll: ScrollContainer

func _ready() -> void:
	theme = T.theme()
	theme.set_color("font_color", "Label", INK)
	add_theme_stylebox_override("panel", StyleBoxEmpty.new())
	glass = MarginContainer.new()
	glass.clip_contents = true
	add_child(glass)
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
	stage.resized.connect(_fit_body)
	roster_scroll = ScrollContainer.new()
	roster_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	roster_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_child(roster_scroll)
	rows = GridContainer.new()
	rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	roster_scroll.add_child(rows)
	_apply_metrics()
	resized.connect(queue_redraw)
	visibility_changed.connect(_on_visibility)
	_on_visibility()

## The tube curves away at its edges, so the margins follow the glass.
func _apply_metrics() -> void:
	var unit := display_scale
	theme.default_font_size = roundi(14 * unit)
	heading.add_theme_font_size_override("font_size", roundi(20 * unit))
	for side in ["left", "right"]: glass.add_theme_constant_override("margin_" + side, roundi(20 * unit))
	glass.add_theme_constant_override("margin_top", roundi(15 * unit))
	glass.add_theme_constant_override("margin_bottom", roundi(14 * unit))
	for box in [glass_column, body, rows]:
		for gap in ["separation", "h_separation", "v_separation"]: box.add_theme_constant_override(gap, roundi(GAP * unit))
	rows.add_theme_constant_override("v_separation", roundi(4 * unit))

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
	if body.visible:
		for bay in rows.get_children():
			if bay is SeatBay and (bay.entry.kind in ["open", "none"] or bay.state == "Waiting"):
				bay.clock = elapsed
				bay.queue_redraw()

func _draw() -> void:
	# The open friends menu comes forward off the glass, on its own dark ground.
	var ground := smoothstep(0.0, 0.35, friends_reveal)
	if ground > 0.0:
		var box := StyleBoxFlat.new()
		box.bg_color = Color("12041f", 0.97 * ground)
		box.border_color = Color(EDGE, 0.8 * ground)
		box.set_border_width_all(maxi(1, roundi(1.5 * display_scale)))
		box.set_corner_radius_all(roundi(10 * display_scale))
		box.shadow_color = Color(0, 0, 0, 0.5 * ground)
		box.shadow_size = roundi(14 * display_scale)
		draw_style_box(box, Rect2(Vector2.ZERO, size))
	# A change on the roster sends one bright line down the tube.
	if sweep > 0.0 and sweep < 1.0:
		var strength := sin(sweep * PI)
		for step in range(8):
			draw_rect(Rect2(size.x * 0.03, size.y * sweep - step * 3 * display_scale, size.x * 0.94, 3 * display_scale), Color(EDGE, 0.16 * strength * (1.0 - step / 8.0)))

func _base_height() -> float:
	var titles: Control = heading.get_parent()
	return (29 + GAP) * display_scale + titles.get_combined_minimum_size().y + 1

## Height of the open friends menu.
func menu_height() -> float: return _base_height() + extension

func size_friends_extension(available: float) -> void:
	if friends_scroll == null: return
	var content := clampf(friends_panel.get_combined_minimum_size().y, 120 * menu_scale, 330 * menu_scale)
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
		friends_panel.ui_scale = menu_scale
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
	_show_body()
	friends_scroll.modulate.a = smoothstep(0.4, 0.9, value)
	friends_scroll.get_v_scroll_bar().modulate.a = smoothstep(0.97, 1.0, value)
	queue_redraw()
	extent_changed.emit()

## The roster steps aside for the friends menu or the join field.
func _show_body() -> void:
	var covered := maxf(friends_reveal, join_reveal)
	body.modulate.a = 1.0 - smoothstep(0.0, 0.4, covered)
	body.visible = covered < 0.4

func _finish_friends_close() -> void:
	friends_scroll.hide()
	extent_changed.emit()

## Seat bays share the glass width, and shrink when a message needs two lines.
func _fit_body() -> void:
	if previous.is_empty(): return
	var unit := display_scale
	rows.columns = 1 if previous[1] else 4
	if previous[1]: return
	var tall := clampf(stage.size.y / unit - 41.0, 24.0, minf((stage.size.x / unit - 3 * GAP) / 4, 62.0))
	for bay in rows.get_children():
		bay.unit = unit
		bay.tall = tall
		bay.custom_minimum_size.y = (tall + 40) * unit
		bay.queue_redraw()

func _update_meter(entries: Array, friends: bool) -> void:
	var seats := entries.filter(func(entry): return not friends and entry.kind in ["host", "player"] and not entry.get("solo", false))
	var next := Vector2i(seats.filter(func(entry): return entry.ready).size(), seats.size())
	if next == meter_values: return
	meter_values = next
	if meter_motion != null: meter_motion.kill()
	meter_motion = create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	meter_motion.tween_method(func(value: float): ready_fraction = value,
		ready_fraction, float(next.x) / maxi(1, next.y), 0.30)

func label(parent: Control, value := "") -> Label:
	var node := Label.new()
	node.text = value
	node.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	node.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(node)
	return node

func _add_button(parent: Control, value: String, pressed: Callable, primary: bool) -> Button:
	var node := Button.new()
	node.text = value
	T.button(node, primary)
	for state in ["normal", "hover", "pressed", "focus"]:
		var fill := Color("4a1a78") if primary else Color("2a0e47")
		node.add_theme_stylebox_override(state, P.box(fill.lightened(0.14) if state == "hover" else fill.darkened(0.2) if state == "pressed" else fill, EDGE if primary or state != "normal" else FAINT, 4, 6))
		node.add_theme_color_override("font_color" if state == "normal" else "font_%s_color" % state, INK)
	node.custom_minimum_size.y = 32
	parent.add_child(node)
	node.pressed.connect(pressed)
	return node

func configure_join(address: String) -> void:
	join_clip = VBoxContainer.new()
	join_clip.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	stage.add_child(join_clip)
	join_clip.hide()
	label(join_clip, "Host address")
	join_row = HBoxContainer.new()
	join_clip.add_child(join_row)
	join_address = LineEdit.new()
	join_address.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	join_address.placeholder_text = "100.x.y.z"
	join_address.max_length = 255
	join_address.text = address
	join_address.add_theme_color_override("font_color", INK)
	join_address.add_theme_color_override("font_placeholder_color", FAINT)
	join_address.add_theme_color_override("caret_color", INK)
	join_address.add_theme_stylebox_override("normal", P.box(WELL, FAINT, 4, 8))
	join_address.add_theme_stylebox_override("focus", P.box(WELL, EDGE, 4, 8))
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
	if immediate:
		_set_join_reveal(1.0 if value else 0.0)
		if not value: join_clip.hide()
		return
	join_motion = create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	join_motion.tween_method(_set_join_reveal, join_reveal, 1.0 if value else 0.0, 0.24 if value else 0.19)
	if not value: join_motion.tween_callback(join_clip.hide)

func _set_join_reveal(value: float) -> void:
	join_reveal = value
	join_row.modulate.a = value
	join_clip.modulate.a = smoothstep(0.4, 1.0, value)
	_show_body()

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
	icon.custom_minimum_size = Vector2.ONE * 30 * display_scale
	icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.texture = Portraits.texture(entry)
	icon.modulate = Color.WHITE if here else Color(0.62, 0.52, 0.72)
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
