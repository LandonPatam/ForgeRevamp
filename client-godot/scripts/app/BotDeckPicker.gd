extends Control
## Deck options for one bot, opened from its seat on the home Party unit: a line runs out from the
## seat, the panel unfolds from its end and the decks file in. Presentation only; Application saves.
signal chosen(mode: String, deck_id: String)
signal closed

const T = preload("res://scripts/ui/TerminalStyle.gd")
const P = preload("res://scripts/ui/Palette.gd")
const Portraits = preload("res://scripts/ui/Portraits.gd")
const INK := Color("9af0d6")
const DIM := Color("6fa99f")
const TABS := [["mine", "My decks"], ["precon", "Precons"], ["commander", "Commanders"]]
const SHELLS := ["2f8f83", "8a6fd1", "c2703d", "3f78b5", "b5486a", "7c8f3a", "c79b3b"]
const EDGE := 16.0

## The rows, drawn directly: the commander list is thousands of entries long.
class DeckList extends Control:
	signal picked(row: Dictionary)
	var entries: Array = []
	var empty_text := ""
	var unit := 1.0
	var row_height := 44.0
	var current := {}
	var cursor := 0
	var glide := 0.0
	var scroll := 0.0
	var target := 0.0
	var age := 0.0
	var flash := -1.0
	var dragging := false

	func _ready() -> void:
		clip_contents = true
		mouse_filter = Control.MOUSE_FILTER_STOP

	func fill(rows: Array, message: String) -> void:
		entries = rows
		empty_text = message
		age = 0.0
		cursor = 0
		for index in range(rows.size()):
			if rows[index].mode == current.get("mode", "") and rows[index].id == current.get("id", ""): cursor = index
		target = 0.0
		reveal()
		scroll = target
		glide = cursor
		queue_redraw()

	func step() -> float: return row_height * unit
	func limit() -> float: return maxf(0.0, entries.size() * step() - size.y)

	func reveal() -> void:
		target = clampf(target, (cursor + 1) * step() - size.y, cursor * step())
		target = clampf(target, 0.0, limit())

	func move(by: int) -> void:
		if entries.is_empty(): return
		cursor = clampi(cursor + by, 0, entries.size() - 1)
		reveal()

	func pick() -> void:
		if flash >= 0.0 or cursor >= entries.size() or not entries[cursor].legal: return
		flash = 0.0
		picked.emit(entries[cursor])

	func _process(delta: float) -> void:
		var before := [scroll, glide]
		scroll = lerpf(scroll, target, 1.0 - exp(-18.0 * delta))
		glide = lerpf(glide, cursor, 1.0 - exp(-24.0 * delta))
		if absf(scroll - target) < 0.3: scroll = target
		if absf(glide - cursor) < 0.01: glide = cursor
		age += delta
		if flash >= 0.0: flash += delta
		if age < 0.8 or flash >= 0.0 or before != [scroll, glide]: queue_redraw()

	func _gui_input(event: InputEvent) -> void:
		if event is InputEventMouseMotion:
			if dragging: _drag_to(event.position.y)
			else: _hover(event.position)
		elif event is InputEventMouseButton:
			if event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN] and event.pressed:
				target = clampf(target + (1 if event.button_index == MOUSE_BUTTON_WHEEL_DOWN else -1) * step() * 2.0 * maxf(event.factor, 0.2), 0.0, limit())
			elif event.button_index == MOUSE_BUTTON_LEFT:
				dragging = event.pressed and limit() > 0.0 and event.position.x > size.x - 14 * unit
				if dragging: _drag_to(event.position.y)
				elif event.pressed and _hover(event.position): pick()
		elif event is InputEventPanGesture:
			target = clampf(target + event.delta.y * step(), 0.0, limit())
		accept_event()

	func _drag_to(y: float) -> void:
		target = clampf(y / size.y, 0.0, 1.0) * limit()

	func _hover(at: Vector2) -> bool:
		var index := floori((at.y + scroll) / step())
		if index < 0 or index >= entries.size(): return false
		cursor = index
		return true

	func _draw() -> void:
		var font := T.font()
		if entries.is_empty():
			draw_string(font, Vector2(10, 26) * unit, empty_text, HORIZONTAL_ALIGNMENT_LEFT, size.x - 20 * unit, roundi(14 * unit), DIM)
			return
		var width := size.x - (12 * unit if limit() > 0.0 else 0.0)
		var bar := Rect2(0, glide * step() - scroll, width, step() - 4 * unit)
		draw_rect(bar, Color(T.ACCENT, 0.13))
		draw_rect(Rect2(bar.position, Vector2(3 * unit, bar.size.y)), T.ACCENT)
		var first := maxi(0, floori(scroll / step()))
		for index in range(first, mini(entries.size(), first + ceili(size.y / step()) + 1)):
			var row: Dictionary = entries[index]
			# Rows file in one after another, sliding off the seat's side.
			var shown := clampf((age - 0.12 - (index - first) * 0.03) / 0.2, 0.0, 1.0)
			shown = 1.0 - pow(1.0 - shown, 3.0)
			if flash >= 0.0 and index != cursor: shown *= clampf(1.0 - flash / 0.14, 0.15, 1.0)
			if shown <= 0.0: continue
			var top := index * step() - scroll
			var left := 12 * unit - (1.0 - shown) * 22 * unit
			var fade := shown * (1.0 if row.legal else 0.4)
			if flash >= 0.0 and index == cursor: draw_rect(Rect2(0, top, width, step() - 4 * unit), Color(T.ACCENT, 0.5 * maxf(0.0, 1.0 - flash / 0.2)))
			_disk(Rect2(left, top + 7 * unit, 26 * unit, 26 * unit), row, fade)
			var using: bool = row.mode == current.get("mode", "") and row.id == current.get("id", "")
			var from := left + 38 * unit
			var room := width - from - (54 * unit if using else 8 * unit)
			var two: bool = not str(row.detail).is_empty()
			_line(font, str(row.name), Vector2(from, top + (18 if two else 25) * unit), room, 15, Color(INK, fade))
			if two: _line(font, str(row.detail), Vector2(from, top + 33 * unit), room, 12, Color(DIM, fade))
			if using: draw_string(font, Vector2(width - 48 * unit, top + 25 * unit), "in use", HORIZONTAL_ALIGNMENT_RIGHT, 40 * unit, roundi(12 * unit), Color(T.ACCENT, fade))
		if limit() > 0.0:
			var grip := maxf(24 * unit, size.y * size.y / (entries.size() * step()))
			draw_rect(Rect2(size.x - 4 * unit, 0, 4 * unit, size.y), Color(T.EDGE, 0.3))
			draw_rect(Rect2(size.x - 4 * unit, scroll / limit() * (size.y - grip), 4 * unit, grip), T.EDGE)

	func _line(font: Font, value: String, at: Vector2, room: float, points: int, color: Color) -> void:
		var points_scaled := roundi(points * unit)
		var shown := value
		while shown.length() > 2 and font.get_string_size(shown, HORIZONTAL_ALIGNMENT_LEFT, -1, points_scaled).x > room:
			shown = shown.trim_suffix("…").left(-1) + "…"
		draw_string(font, at, shown, HORIZONTAL_ALIGNMENT_LEFT, -1, points_scaled, color)

	func _disk(rect: Rect2, row: Dictionary, fade: float) -> void:
		var shell := Color(SHELLS[absi(str(row.name).hash()) % SHELLS.size()])
		var u := rect.size.x / 26.0
		draw_rect(rect, Color(shell, fade))
		draw_rect(Rect2(rect.position + Vector2(7, 0) * u, Vector2(12, 8) * u), Color(Color("b9c4c4"), fade))
		draw_rect(Rect2(rect.position + Vector2(14, 1.5) * u, Vector2(3, 5) * u), Color(shell.darkened(0.5), fade))
		draw_rect(Rect2(rect.position + Vector2(4, 13) * u, Vector2(18, 13) * u), Color(Color("dfe8e2"), fade))
		if str(row.id).is_empty() and row.mode != "saved":
			draw_string(T.font(), rect.position + Vector2(4, 24) * u, "?", HORIZONTAL_ALIGNMENT_CENTER, 18 * u, roundi(12 * u), Color(shell.darkened(0.4), fade))
		else:
			for line in [16.5, 20.5]: draw_line(rect.position + Vector2(6, line) * u, rect.position + Vector2(20, line) * u, Color(shell, fade * 0.8), u)

var bot: Dictionary
var decks: Array = []
var catalog: Dictionary = {}
var catalog_error := ""
var unit := 1.0
## The seat's portrait and the Party unit, in this control's coordinates.
var seat: Rect2
var unit_rect: Rect2
var mask: Control
var panel: PanelContainer
var search: LineEdit
var list: DeckList
var tab_buttons: Array = []
var tab := "mine"
var open_rect: Rect2
var reach := 0.0
var unfold := 0.0
var motion: Tween
var closing := false

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	mask = Control.new()
	mask.clip_contents = true
	add_child(mask)
	panel = PanelContainer.new()
	panel.theme = T.theme()
	T.panel(panel, roundi(14 * unit))
	mask.add_child(panel)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", roundi(10 * unit))
	panel.add_child(column)
	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", roundi(10 * unit))
	column.add_child(header)
	var icon := TextureRect.new()
	icon.texture = Portraits.texture(bot)
	icon.custom_minimum_size = Vector2.ONE * 36 * unit
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	header.add_child(icon)
	var title := Label.new()
	title.text = "%s's deck" % bot.get("name", "Bot")
	title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.add_theme_color_override("font_color", INK)
	title.add_theme_font_size_override("font_size", roundi(18 * unit))
	header.add_child(title)
	var tabs := HBoxContainer.new()
	tabs.add_theme_constant_override("separation", roundi(6 * unit))
	column.add_child(tabs)
	for entry in TABS:
		var node := Button.new()
		node.text = entry[1]
		node.focus_mode = Control.FOCUS_NONE
		node.clip_text = true
		node.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		node.pressed.connect(show_tab.bind(entry[0]))
		tabs.add_child(node)
		tab_buttons.append(node)
	search = LineEdit.new()
	search.placeholder_text = "Search"
	search.max_length = 60
	search.custom_minimum_size.y = 34 * unit
	search.add_theme_font_size_override("font_size", roundi(14 * unit))
	search.add_theme_color_override("font_color", INK)
	search.add_theme_color_override("font_placeholder_color", DIM)
	search.add_theme_stylebox_override("normal", P.box(Color("071519"), T.EDGE, 4, 8))
	search.add_theme_stylebox_override("focus", P.box(Color("0b2325"), INK, 4, 8))
	search.text_changed.connect(func(_text): _fill())
	column.add_child(search)
	list = DeckList.new()
	list.unit = unit
	list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	list.current = {"mode": bot.get("mode", "saved"), "id": bot.get("deckId", "")}
	list.picked.connect(_picked)
	column.add_child(list)
	_place()
	tab = {"precon": "precon", "randomPrecon": "precon", "commander": "commander", "generated": "commander"}.get(bot.get("mode", ""), "mine")
	await get_tree().process_frame # The list needs its laid-out height to scroll to the deck in use.
	if closing: return
	show_tab(tab)
	search.grab_focus()
	motion = create_tween()
	motion.tween_method(_set_reach, 0.0, 1.0, 0.12).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	motion.tween_method(_set_unfold, 0.0, 1.0, 0.24).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)

## Beside the Party unit where there is room, always fully on screen.
func _place() -> void:
	var margin := EDGE * unit
	var extent := Vector2(minf(400 * unit, size.x - 2 * margin), minf(470 * unit, size.y - 2 * margin))
	var at := Vector2(unit_rect.end.x + 22 * unit, seat.get_center().y - extent.y * 0.4)
	at = at.clamp(Vector2.ONE * margin, size - extent - Vector2.ONE * margin)
	open_rect = Rect2(at, extent)
	panel.size = extent
	_set_unfold(unfold)

func _set_reach(value: float) -> void:
	reach = value
	queue_redraw()

## The panel opens as a bright line at the seat's height, then uncovers up and down.
func _set_unfold(value: float) -> void:
	unfold = value
	var middle := clampf(seat.get_center().y, open_rect.position.y, open_rect.end.y)
	var top := lerpf(middle, open_rect.position.y, value)
	mask.position = Vector2(open_rect.position.x, top)
	mask.size = Vector2(open_rect.size.x * minf(1.0, value * 4.0), lerpf(middle, open_rect.end.y, value) - top)
	panel.position = open_rect.position - mask.position
	panel.size = open_rect.size
	queue_redraw()

func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color(0.0, 0.02, 0.025, 0.35 * maxf(unfold, reach * 0.4)))
	if reach <= 0.0: return
	draw_rect(seat.grow(2 * unit), Color(T.ACCENT, reach), false, 2 * unit)
	var from := Vector2(seat.end.x + 2 * unit, seat.get_center().y)
	# Out below the portraits' row, so the branch never crosses another seat.
	var under := seat.position.y - 7 * unit
	var path := PackedVector2Array([Vector2(seat.get_center().x, seat.position.y - 2 * unit), Vector2(seat.get_center().x, under), Vector2(open_rect.position.x, under)])
	if open_rect.position.x < from.x: return
	var total := path[0].distance_to(path[1]) + path[1].distance_to(path[2])
	var left := total * reach
	for index in range(2):
		var span := path[index].distance_to(path[index + 1])
		draw_line(path[index], path[index].move_toward(path[index + 1], minf(left, span)), T.ACCENT, 2 * unit)
		left -= span
		if left <= 0.0: break

func show_tab(value: String) -> void:
	tab = value
	for index in range(TABS.size()):
		T.button(tab_buttons[index], TABS[index][0] == tab)
		tab_buttons[index].add_theme_font_size_override("font_size", roundi(13 * unit))
		tab_buttons[index].custom_minimum_size.y = 40 * unit
	search.clear()
	_fill()

func set_catalog(value: Dictionary, message := "") -> void:
	catalog = value
	catalog_error = message
	if tab != "mine": _fill()

func _fill() -> void:
	var rows: Array = []
	if tab == "mine":
		rows = [{"mode": "randomSaved", "id": "", "name": "Random", "detail": "One of your decks, picked each game", "legal": true},
			{"mode": "saved", "id": "", "name": "Same deck as you", "detail": "Copies the disk you selected", "legal": true}]
		for deck in decks:
			if deck.get("source", "custom") != "precon": rows.append(_entry(deck, "saved"))
	elif catalog.has(tab):
		rows = [{"mode": "randomPrecon", "id": "", "name": "Random", "detail": "An official precon, picked each game", "legal": true} if tab == "precon" else
			{"mode": "generated", "id": "", "name": "Random", "detail": "Any commander, with a deck built each game", "legal": true}]
		for deck in catalog.get(tab, []): rows.append(_entry(deck, tab))
	var query := search.text.strip_edges().to_lower()
	if not query.is_empty(): rows = rows.filter(func(row): return (row.name + " " + row.detail).to_lower().contains(query))
	var message := "No decks match."
	if tab != "mine" and not catalog.has(tab): message = catalog_error if not catalog_error.is_empty() else "Loading Forge's decks…"
	list.fill(rows, message)

func _entry(deck: Dictionary, mode: String) -> Dictionary:
	var commander := str(deck.get("commander", ""))
	var legal: bool = deck.get("legal", true)
	return {"mode": mode, "id": str(deck.id), "name": str(deck.name), "detail": commander if legal else "Not a legal Commander deck", "legal": legal}

func _picked(row: Dictionary) -> void:
	chosen.emit(row.mode, row.id)
	list.current = {"mode": row.mode, "id": row.id}
	close(0.18)

func close(hold := 0.0) -> void:
	if closing: return
	closing = true
	if motion != null: motion.kill()
	motion = create_tween()
	if hold > 0.0: motion.tween_interval(hold)
	motion.tween_method(_set_unfold, unfold, 0.0, 0.16).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)
	motion.tween_method(_set_reach, reach, 0.0, 0.09).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)
	motion.tween_callback(func():
		closed.emit()
		queue_free())

func _gui_input(event: InputEvent) -> void:
	# Anywhere outside the panel puts it away.
	if event is InputEventMouseButton and event.pressed and event.button_index in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT]: close()
	accept_event()

func _input(event: InputEvent) -> void:
	if closing or not event is InputEventKey or not event.pressed: return
	match event.keycode:
		KEY_ESCAPE: close()
		KEY_UP: list.move(-1)
		KEY_DOWN: list.move(1)
		KEY_PAGEUP: list.move(-8)
		KEY_PAGEDOWN: list.move(8)
		KEY_ENTER, KEY_KP_ENTER: list.pick()
		_: return
	get_viewport().set_input_as_handled()
