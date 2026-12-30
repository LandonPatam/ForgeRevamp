extends Control
## What one of the console's side screens shows: Party's four seats, or Friends.
## The monitor, its glow and its keys belong to the photograph (ComputerWorld);
## this is the picture on its glass, laid out for SCREEN pixels.
signal join_submitted(address: String)
signal friends_open_changed
## A menu here needs the lens to come closer, or no longer does.
signal attention_changed
signal seat_pressed(entry: Dictionary)
signal seat_menu(entry: Dictionary, portrait: Rect2)
signal friend_action(friend: String, action: String)

const T = preload("res://scripts/ui/TerminalStyle.gd")
const Pixel = preload("res://scripts/app/PixelFont.gd")
const Portraits = preload("res://scripts/ui/Portraits.gd")
const SCREEN := Vector2i(800, 576)
const SIDE := 62.0
const TOP := 148.0
const BASE := 536.0
const NO_SEAT := {"name": "", "kind": "none", "ready": false}
const ALERT := Color("ffd45a")

## One seat: a portrait well, name and state. An empty one with act "add" offers a
## bot; act "bot" removes it, or opens its decks on a right-click. Your own seat
## opens the settings.
class SeatBay extends Control:
	signal pressed
	signal menu
	var entry: Dictionary
	var state := ""
	var index := 0
	var clock := 0.0
	var ink: Color
	var dim: Color
	var hovered := false
	var hover := 0.0

	func _acts() -> bool: return entry.get("you", false) or entry.get("act", "") != ""

	func _ready() -> void:
		if not _acts(): return
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		mouse_entered.connect(func(): hovered = true)
		mouse_exited.connect(func(): hovered = false)

	func _process(delta: float) -> void:
		var next := move_toward(hover, float(hovered), delta / 0.12)
		if next == hover: return
		hover = next
		queue_redraw()

	func _gui_input(event: InputEvent) -> void:
		if not _acts() or not event is InputEventMouseButton: return
		# The settings zoom away from this screen, so they wait for the button to
		# come up: a release lost on the way would leave the screen holding the mouse.
		if event.pressed == entry.get("you", false): return
		if entry.get("you", false) and not Rect2(Vector2.ZERO, size).has_point(event.position): return
		if event.button_index == MOUSE_BUTTON_LEFT: pressed.emit()
		elif event.button_index == MOUSE_BUTTON_RIGHT and entry.get("act", "") == "bot": menu.emit()
		else: return
		accept_event()

	func portrait_rect() -> Rect2:
		var side := minf(size.x, 142.0)
		return Rect2((size.x - side) * 0.5, 0, side, side)

	## A plus for an empty seat; the same strokes turned 45 degrees mean remove.
	func _cross(rect: Rect2, turned: bool, color: Color) -> void:
		for axis in [Vector2.RIGHT, Vector2.DOWN]:
			var way: Vector2 = axis.rotated(PI / 4 if turned else 0.0) * rect.size.x * 0.17
			draw_line(rect.get_center() - way, rect.get_center() + way, color, 6.0)

	func _draw() -> void:
		var rect := portrait_rect()
		var vacant: bool = entry.kind in ["open", "none"]
		# One empty seat after another brightens while the table waits for people.
		var glow := maxf(0.0, 1.0 - absf(fmod(clock / 0.8, 7.0) - index - 1.0)) if vacant else 0.0
		var edge := dim.lerp(ink, maxf(glow * 0.6, hover))
		if vacant:
			if entry.get("act", "") == "add":
				draw_rect(rect, Color(ink, 0.10 * hover))
				_cross(rect, false, edge)
		else:
			var inner := rect.grow(-9)
			var portrait := Portraits.texture(entry)
			if portrait != null: draw_texture_rect(portrait, inner, false)
			else: _text(str(entry.name).left(1).to_upper(), rect.position.y + 98, 76, ink)
			if entry.get("act", "") == "bot" and hover > 0.0:
				draw_rect(inner, Color(0.07, 0.02, 0.14, 0.78 * hover))
				_cross(rect, true, Color(ink, hover))
		for corner in [Vector2(0, 0), Vector2(1, 0), Vector2(0, 1), Vector2(1, 1)]:
			var inward: Vector2 = Vector2.ONE - corner * 2.0
			var at: Vector2 = rect.position + corner * rect.size
			draw_line(at - Vector2(inward.x * 1.5, 0), at + Vector2(inward.x * 28, 0), edge, 3.0)
			draw_line(at, at + Vector2(0, inward.y * 28), edge, 3.0)
		if entry.kind == "none": return
		var title: String = ("ADD BOT" if hover > 0.5 else "OPEN") if vacant else ("SETTINGS" if hover > 0.5 else "YOU") if entry.get("you", false) else str(entry.name).to_upper()
		_text(title, 188, 33, edge if vacant else ink)
		if vacant or state.is_empty(): return
		var light := ink if state == "Ready" else dim
		if state == "Waiting": light.a = 0.7 + 0.3 * sin(clock * 3.2)
		_text(state.to_upper(), 228, 33, light)

	func _text(value: String, baseline: float, font_size: int, color: Color) -> void:
		var font := Pixel.font()
		var shown := value
		while shown.length() > 1 and font.get_string_size(shown, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x > size.x:
			shown = shown.trim_suffix("…").left(-1) + "…" if shown.trim_suffix("…").length() > 1 else shown.left(1)
		draw_string(font, Vector2(0, baseline), shown, HORIZONTAL_ALIGNMENT_CENTER, size.x, font_size, color)

var title := "PARTY"
var ink := Color("efd0ff")
var dim := Color("b98cf0")
var count := ""
var summary: Label
var body: Control
var rows: Container
var roster_scroll: ScrollContainer
var previous: Array = []
var online_friends := 0
var elapsed := 0.0
var last_tick := 0.0
var join_open := false
var join_address: LineEdit
var join_button: Button
var join_clip: VBoxContainer
var friends_open := false
var friends_scroll: ScrollContainer
var friends_panel: Control
var menu_motion: Tween
## 0 shows the roster, 1 the open menu (joining, or managing friends).
var menu_reveal := 0.0

func setup(friends: bool) -> void:
	if not friends: return
	title = "FRIENDS"

func _ready() -> void:
	size = SCREEN
	theme = T.theme()
	theme.default_font = Pixel.font()
	theme.default_font_size = 33
	theme.set_color("font_color", "Label", ink)
	body = Control.new()
	body.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_span(body, TOP + 20, BASE)
	add_child(body)
	roster_scroll = ScrollContainer.new()
	roster_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	roster_scroll.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	body.add_child(roster_scroll)
	rows = VBoxContainer.new() if title == "FRIENDS" else HBoxContainer.new()
	rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rows.add_theme_constant_override("separation", 0 if title == "FRIENDS" else 14)
	roster_scroll.add_child(rows)
	summary = Label.new()
	summary.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	summary.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	summary.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	summary.max_lines_visible = 3
	summary.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	summary.add_theme_font_size_override("font_size", 33)
	summary.add_theme_constant_override("line_spacing", 0)
	summary.add_theme_color_override("font_color", dim)
	_span(summary, 414, BASE)
	add_child(summary)

func _span(control: Control, from: float, to: float) -> void:
	control.position = Vector2(SIDE, from)
	control.size = Vector2(SCREEN.x - SIDE * 2, to - from)

func _draw() -> void:
	var font := Pixel.font()
	var right := SCREEN.x - SIDE
	draw_string(font, Vector2(SIDE - 4, 112), title, HORIZONTAL_ALIGNMENT_LEFT, -1, 77, ink)
	draw_string(font, Vector2(right - 340, 110), count, HORIZONTAL_ALIGNMENT_RIGHT, 340, 44, dim)
	draw_line(Vector2(SIDE, 138), Vector2(right, 138), Color(dim, 0.8), 3.0)

func _process(delta: float) -> void:
	elapsed += delta
	# Slow idle motion only; nothing is repainted between changes otherwise.
	if elapsed - last_tick < 0.05: return
	last_tick = elapsed
	if not body.visible: return
	for bay in rows.get_children():
		if bay is SeatBay and (bay.entry.kind in ["open", "none"] or bay.state == "Waiting"):
			bay.clock = elapsed
			bay.queue_redraw()

func menu_open() -> bool: return join_open or friends_open

func close_menus() -> void:
	set_join_open(false)
	set_friends_open(false)

# --- The roster and an open menu share the glass; one leaves before the other comes.

func _show_menu(open: bool, menu: Control) -> void:
	if menu_motion != null: menu_motion.kill()
	if open:
		menu.show()
		menu.process_mode = Node.PROCESS_MODE_INHERIT
	else:
		var focus := get_viewport().gui_get_focus_owner()
		if is_instance_valid(focus) and menu.is_ancestor_of(focus): focus.release_focus()
	attention_changed.emit()
	menu_motion = create_tween().set_trans(Tween.TRANS_SINE)
	menu_motion.tween_method(_reveal_menu.bind(menu), menu_reveal, float(open), 0.34 if open else 0.26)
	if not open: menu_motion.tween_callback(func():
		menu.hide()
		menu.process_mode = Node.PROCESS_MODE_DISABLED)

func _reveal_menu(value: float, menu: Control) -> void:
	menu_reveal = value
	body.modulate.a = 1.0 - smoothstep(0.0, 0.45, value)
	body.visible = value < 0.45
	menu.modulate.a = smoothstep(0.5, 1.0, value)
	summary.visible = not (friends_open or (friends_scroll != null and menu == friends_scroll and value > 0.4))

func open_friends(social: Node, profile: Dictionary) -> void:
	if friends_open:
		set_friends_open(false)
		return
	if friends_panel == null:
		friends_scroll = ScrollContainer.new()
		friends_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		# The bar's strip is always reserved, so no button wraps when it comes and goes.
		friends_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_RESERVE
		_span(friends_scroll, TOP + 12, BASE + 6)
		friends_scroll.modulate.a = 0.0
		add_child(friends_scroll)
		friends_panel = preload("res://scripts/app/FriendsPanel.gd").new()
		friends_panel.docked = true
		friends_panel.ui_scale = 1.7
		friends_panel.social = social
		friends_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		friends_panel.close_requested.connect(func(): set_friends_open(false))
		friends_scroll.add_child(friends_panel)
	friends_panel.profile = profile
	set_friends_open(true)

func set_friends_open(value: bool) -> void:
	if friends_scroll == null or friends_open == value: return
	friends_open = value
	friends_open_changed.emit()
	if value: friends_scroll.scroll_vertical = 0
	else:
		friends_panel.password.clear()
		friends_panel.code.clear()
	_show_menu(value, friends_scroll)
	if value and friends_panel.form.visible and not friends_panel.submit.disabled:
		(friends_panel.host if friends_panel.host.text.is_empty() else friends_panel.username).grab_focus()

func configure_join(address: String) -> void:
	join_clip = VBoxContainer.new()
	join_clip.add_theme_constant_override("separation", 16)
	_span(join_clip, 188, 420)
	join_clip.modulate.a = 0.0
	join_clip.hide()
	add_child(join_clip)
	var prompt := Label.new()
	prompt.text = "HOST ADDRESS"
	prompt.add_theme_color_override("font_color", dim)
	join_clip.add_child(prompt)
	join_address = LineEdit.new()
	join_address.custom_minimum_size.y = 68
	join_address.placeholder_text = "100.64.0.1"
	join_address.max_length = 255
	join_address.text = address
	for color in [["font_color", ink], ["caret_color", ink], ["font_placeholder_color", Color(dim, 0.5)], ["selection_color", Color(dim, 0.4)]]: join_address.add_theme_color_override(color[0], color[1])
	for state in ["normal", "focus"]: join_address.add_theme_stylebox_override(state, _box(Color(0.07, 0.02, 0.14, 0.75), ink if state == "focus" else dim))
	join_address.text_submitted.connect(func(_value): _submit_join())
	join_clip.add_child(join_address)
	join_button = _button(join_clip, "CONNECT", _submit_join, 64)

func _submit_join() -> void:
	if join_open: join_submitted.emit(join_address.text.strip_edges())

func set_join_available(value: bool) -> void:
	if not value: set_join_open(false)
	if join_button != null: join_button.disabled = not value

func set_join_open(value: bool) -> void:
	if join_clip == null or join_open == value: return
	join_open = value
	_show_menu(value, join_clip)
	if value:
		join_address.grab_focus()
		join_address.select_all()

# --- Contents ---

func _box(fill: Color, edge: Color) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = fill
	box.border_color = edge
	box.set_border_width_all(3)
	box.content_margin_left = 16
	box.content_margin_right = 16
	return box

func _button(parent: Control, text: String, action: Callable, height: float) -> Button:
	var node := Button.new()
	node.text = text
	node.focus_mode = Control.FOCUS_NONE
	node.custom_minimum_size.y = height
	node.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	node.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	for state in ["normal", "hover", "pressed", "disabled"]:
		node.add_theme_stylebox_override(state, _box(Color(ink, 0.30 if state == "hover" else 0.45 if state == "pressed" else 0.12), Color(ink, 0.35 if state == "disabled" else 0.9)))
		node.add_theme_color_override("font_color" if state == "normal" else "font_%s_color" % state, Color(ink, 0.4 if state == "disabled" else 1.0))
	parent.add_child(node)
	node.pressed.connect(action)
	return node

func _state(entry: Dictionary, friends: bool) -> String:
	if friends:
		if entry.get("action", "") == "join": return "Party invite"
		if entry.get("action", "") == "invited": return "Invited"
		if entry.kind == "friend": return str(entry.get("activity", ""))
		return {"incoming": "Request", "sent": "Sent", "blocked": "Blocked"}.get(entry.kind, "")
	if entry.get("solo", false): return ""
	return {"open": "Open", "bot": "Bot", "none": ""}.get(entry.kind, "Ready" if entry.ready else "Waiting")

func _friend_row(entry: Dictionary) -> Control:
	var state := _state(entry, true)
	var here: bool = entry.kind == "friend" and state != "Offline"
	var row := HBoxContainer.new()
	row.custom_minimum_size.y = 74
	row.add_theme_constant_override("separation", 16)
	row.draw.connect(func():
		row.draw_line(Vector2(0, row.size.y - 1), Vector2(row.size.x, row.size.y - 1), Color(dim, 0.35), 2.0))
	var dot := Control.new()
	dot.custom_minimum_size.x = 26
	dot.draw.connect(func():
		var at := Vector2(13, dot.size.y * 0.5)
		if here: dot.draw_circle(at, 9, ink, true, -1, true)
		else: dot.draw_circle(at, 8, dim, false, 3, true))
	row.add_child(dot)
	var name_label := Label.new()
	name_label.name = "Name"
	name_label.text = str(entry.name).to_upper()
	name_label.tooltip_text = str(entry.name)
	name_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_label.add_theme_font_size_override("font_size", 44)
	name_label.add_theme_color_override("font_color", ink if here else dim)
	row.add_child(name_label)
	var activity := Label.new()
	activity.name = "Activity"
	activity.text = state.to_upper()
	activity.add_theme_font_size_override("font_size", 33)
	activity.add_theme_color_override("font_color", ALERT if state in ["Request", "Party invite", "Invited"] else dim)
	row.add_child(activity)
	match entry.get("action", ""):
		"invite": _row_button(row, entry, "INVITE", "invite", "Invite %s to your party" % entry.name)
		"inviting": _row_button(row, entry, "WAIT…", "", "Waiting for your lobby's address").disabled = true
		"join":
			_row_button(row, entry, "JOIN", "join", "Join %s's party" % entry.name)
			_row_button(row, entry, "×", "decline", "Decline")
	return row

func _row_button(row: Control, entry: Dictionary, text: String, action: String, hint: String) -> Button:
	# Deferred: the press rebuilds this row.
	var node := _button(row, text, func(): friend_action.emit.call_deferred(str(entry.name), action), 54)
	node.add_theme_font_size_override("font_size", 33)
	node.tooltip_text = hint
	return node

func _seat_bay(entry: Dictionary, index: int) -> Control:
	var bay := SeatBay.new()
	bay.entry = entry
	bay.index = index
	bay.state = _state(entry, false)
	bay.clock = elapsed
	bay.ink = ink
	bay.dim = dim
	bay.custom_minimum_size.y = 240
	bay.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if entry.kind != "none": bay.tooltip_text = str(entry.name) + (" (you)" if entry.get("you", false) else "")
	if entry.get("you", false): bay.tooltip_text = "%s (you)\nClick for your name, picture and settings" % entry.name
	elif entry.get("act", "") == "add": bay.tooltip_text = "Add a bot"
	elif entry.get("act", "") == "bot": bay.tooltip_text = "%s\n%s\nClick to remove  ·  Right-click for decks" % [entry.name, entry.get("deck", "")]
	# Deferred: the press rebuilds this row of bays.
	bay.pressed.connect(func(): seat_pressed.emit.call_deferred(entry))
	bay.menu.connect(func():
		var well: Rect2 = bay.portrait_rect()
		seat_menu.emit.call_deferred(entry, Rect2(bay.global_position + well.position, well.size)))
	return bay

func present(entries: Array, message: String, friends := false) -> void:
	# The Friends count sits in the heading; its line is for everything else.
	summary.text = "" if friends and message.contains(" online") else message.to_upper()
	if friends: _span(summary, TOP + 20 if entries.is_empty() else 450.0, BASE)
	if previous == [entries, friends]: return
	var old: Array = previous[0] if not previous.is_empty() else []
	previous = [entries.duplicate(true), friends]
	online_friends = entries.filter(func(entry): return friends and entry.kind == "friend" and entry.get("activity", "Offline") != "Offline").size()
	count = "%d ONLINE" % online_friends if friends else "%d / 4" % entries.filter(func(entry): return entry.kind not in ["open", "none"]).size()
	queue_redraw()
	for child in rows.get_children():
		rows.remove_child(child)
		child.queue_free()
	# An empty table still shows its four seats.
	var shown: Array = entries if friends or not entries.is_empty() else [NO_SEAT, NO_SEAT, NO_SEAT, NO_SEAT]
	for index in range(shown.size()):
		var entry: Dictionary = shown[index]
		var row := _friend_row(entry) if friends else _seat_bay(entry, index)
		rows.add_child(row)
		if entry.kind != "none" and not old.has(entry):
			row.modulate.a = 0.30
			row.create_tween().set_trans(Tween.TRANS_SINE).tween_property(row, "modulate:a", 1.0, 0.27)
