extends Control
signal deck_selected(index: int)
signal new_deck_requested
## A right-click on the tube; the carousel in the window shows the menu.
signal menu_requested(id: String)
signal color_changed
const CREATE_ID := "__new_deck__"
const Cartridge = preload("res://scripts/app/DeckCartridge.gd")
const Copy = preload("res://scripts/app/CarouselCopy.gd")
const Appearance = preload("res://scripts/app/DeckAppearance.gd")
const P = preload("res://scripts/ui/Palette.gd")
const COLOR_NAMES := ["Yellow", "Orange", "Coral", "Pink", "Purple", "Blue", "Teal", "Mint"]
var color_menu: PopupMenu
var color_dialog: AcceptDialog
var color_picker: ColorPicker
var card_sampler: Control
var color_deck_id := ""
var darkness := 0.0
var images: Node
var decks: Array = []
var tiles: Array = []
var copies: Array = []
var copy_cycles := -1
var hit_target := 0.0
var selected_index := 0
var cursor := 0.0
var target := 0.0
var elapsed := 0.0
var dragging := false
var moved := false
var press_position := Vector2.ZERO
var press_cursor := 0.0
var enabled := true
var minimum_disk_height := 210.0
var maximum_disk_height := 315.0
var looping := true
var show_create := false
var wheel_at := 0
var pan_at := -1000
## On the console's wide tube: a glowing picture with the chosen deck named below.
var on_glass := false
## PLAY: 1 leaves only the chosen card, where it stands, on a dark tube.
var spotlight := 0.0
## The way into the editor: the chosen card passes from the tube's row (`handed` over
## there) to the window's, whose other cards join as it arrives.
var handed := false
var arrival := 1.0

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	focus_mode = Control.FOCUS_ALL
	gui_input.connect(_carousel_input)
	resized.connect(_arrange)

func set_decks(value: Array, id: String) -> void:
	var desired: Array = value.duplicate(true)
	if show_create: desired.append({"id": CREATE_ID, "name": "New deck", "cover": {}, "create": true})
	if decks == desired and tiles.size() == desired.size():
		select_id(id)
		return
	var same_order: bool = decks.map(func(deck): return str(deck.id)) == desired.map(func(deck): return str(deck.id))
	decks = desired
	_clear_copies()
	var retained := {}
	for tile in tiles:
		retained[str(tile.deck.id)] = tile
	tiles.clear()
	for deck in decks:
		var tile: Control = retained.get(str(deck.id))
		if tile == null:
			tile = Cartridge.new()
			tile.deck = deck
			tile.images = images
			tile.size = Cartridge.COVER
			add_child(tile)
		else:
			retained.erase(str(deck.id))
			tile.update_deck(deck)
		tiles.append(tile)
	for tile in retained.values():
		remove_child(tile)
		tile.queue_free()
	selected_index = 0
	for i in range(decks.size()):
		if decks[i].id == id: selected_index = i
	# Details and cover metadata arrive asynchronously on a cold deck switch.
	# Updating those must not teleport an in-flight carousel to its destination.
	if not same_order:
		cursor = selected_index
		target = cursor
	select_id(id)
	_arrange()

func configure_editor(enabled_editor: bool) -> void:
	close_color_menu()
	if looping == not enabled_editor and show_create == enabled_editor: return
	var selected_id: String = decks[selected_index].id if not decks.is_empty() else ""
	var real_decks := decks.filter(func(deck): return not deck.get("create", false))
	looping = not enabled_editor
	show_create = enabled_editor
	set_decks(real_decks, selected_id)

func _emit_index(index: int) -> void:
	if decks[index].get("create", false):
		select_id(CREATE_ID)
		new_deck_requested.emit()
	else: deck_selected.emit(index)

func select_id(id: String) -> void:
	for i in range(decks.size()):
		if decks[i].id != id: continue
		selected_index = i
		target = cursor + _distance(i, cursor)
		for index in range(tiles.size()): tiles[index].set_selected(index == i)
		return

func _distance(index: int, origin: float) -> float:
	if decks.size() < 2: return 0.0
	if not looping or decks.size() < 4: return float(index) - origin
	return wrapf(float(index) - origin, -decks.size() * 0.5, decks.size() * 0.5)

## No sliding to a selection made while this row was out of sight.
func settle() -> void:
	cursor = target
	_arrange()

func _index_at(value: float) -> int:
	return posmod(roundi(value), decks.size()) if looping and decks.size() >= 4 else clampi(roundi(value), 0, maxi(0, decks.size() - 1))

func step(direction: int) -> void:
	if not enabled or decks.size() < 2: return
	var next_index := _index_at(selected_index + direction)
	if next_index == selected_index: return
	# Keep queued arrow presses moving in their requested direction even when
	# the animation has not caught up with the selected slot yet.
	var next_target := target + direction if looping and decks.size() >= 4 else float(next_index)
	_emit_index(next_index)
	target = next_target

func _process(delta: float) -> void:
	if not is_visible_in_tree(): return
	if not enabled:
		# A launch pressed mid-turn still brings the chosen card to the middle.
		if spotlight > 0.0: cursor = lerpf(cursor, target, 1.0 - exp(-delta * 10.0))
		_arrange()
		return
	elapsed += delta
	if not dragging and Time.get_ticks_msec() - pan_at > 160:
		cursor = lerpf(cursor, target, 1.0 - exp(-delta * 10.0))
		if absf(cursor - target) < 0.0001: cursor = target
	_arrange()

func _arrange() -> void:
	var height := disk_height()
	var spacing := slot_spacing()
	_sync_copies(spacing)
	for i in range(tiles.size()): _place(tiles[i], _distance(i, cursor), height, spacing)
	for copy in copies: _place(copy, _distance(copy.deck_index, cursor) + copy.cycle * decks.size(), height, spacing)
	if on_glass: queue_redraw()

func _place(tile: Control, distance: float, height: float, spacing: float) -> void:
	var closeness := exp(-distance * distance * 2.1)
	var center := Vector2(size.x * 0.5 + distance * spacing, size.y * (0.432 if on_glass else 0.5))
	tile.position = center - tile.size * 0.5
	tile.scale = Vector2.ONE * lerpf(0.75, 1.0, closeness) * (height / tile.size.y)
	var chosen := absf(distance + cursor - target) < 0.5
	tile.z_index = 10 + int(closeness * 20)
	# Around the chosen cover the tube falls into shadow, further out more so.
	if on_glass: tile.modulate = Color.WHITE.lerp(Color(0.42, 0.62, 0.62), 1.0 - closeness).darkened(0.10 * clampf(absf(distance) - 1.0, 0.0, 4.0))
	else: tile.modulate = Color.WHITE.lerp(Color(0.80, 0.84, 0.87).lerp(Color(0.62, 0.68, 0.70), darkness), 1.0 - closeness)
	if on_glass: tile.modulate.a = float(not handed) if chosen else 1.0 - spotlight
	else: tile.modulate.a = smoothstep(0.0, 0.10, arrival) if chosen else smoothstep(0.35, 0.95, arrival)
	tile.visible = center.x > -height and center.x < size.x + height

func _draw() -> void:
	if not on_glass: return
	var font := get_theme_default_font()
	if decks.is_empty():
		draw_string(font, Vector2(0, size.y * 0.55), "NO DECKS HERE", HORIZONTAL_ALIGNMENT_CENTER, size.x, 44, Color("6fcfbd"))
		return
	var shown := _index_at(cursor)
	var title := str(decks[shown].name).to_upper()
	var room := size.x * 0.42
	while title.length() > 4 and font.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, 33).x > room: title = title.trim_suffix("…").left(-1) + "…"
	# The caption changes at the halfway point, dimmed so two names never mix.
	var settled := clampf(1.0 - absf(cursor - roundf(cursor)) * 2.2, 0.0, 1.0) * (1.0 - spotlight)
	var base := size.y * 0.9
	draw_string(font, Vector2(0, base), title, HORIZONTAL_ALIGNMENT_CENTER, size.x, 33, Color(Color("fbe3b4"), settled))
	draw_string(font, Vector2(0, base + 28), "%02d / %02d" % [shown + 1, decks.size()], HORIZONTAL_ALIGNMENT_CENTER, size.x, 22, Color(Color("ff9d7c"), settled))
	var half := font.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, 33).x * 0.5 + 40
	for way in [-1, 1]: draw_line(Vector2(size.x * 0.5 + way * half, base - 9), Vector2(size.x * 0.5 + way * size.x * 0.40, base - 9), Color(0.24, 0.72, 0.62, 0.45 * (1.0 - spotlight)), 2.0)

func _clear_copies() -> void:
	for copy in copies:
		remove_child(copy)
		copy.queue_free()
	copies.clear()
	copy_cycles = -1

func _sync_copies(spacing: float) -> void:
	var cycles := ceili((size.x * 0.5 + disk_height()) / (spacing * decks.size())) if looping and decks.size() >= 4 else 0
	if cycles == copy_cycles: return
	_clear_copies()
	copy_cycles = cycles
	# Repeat visible slots so a deck crossing the loop seam exchanges identical
	# off-centre instances instead of teleporting its only face across the screen.
	for cycle in range(-cycles, cycles + 1):
		if cycle == 0: continue
		for i in range(tiles.size()):
			var copy := Copy.new()
			copy.source = tiles[i]
			copy.deck_index = i
			copy.cycle = cycle
			add_child(copy)
			copies.append(copy)

func disk_height() -> float:
	return size.y * 0.775 if on_glass else clampf(size.y * 0.80, minimum_disk_height, maximum_disk_height)

func slot_spacing() -> float:
	return disk_height() * Cartridge.COVER.aspect() * (1.13 if on_glass else 1.16)

func close_color_menu() -> void:
	if color_menu != null: color_menu.hide()
	if color_dialog != null: color_dialog.hide()

func _open_color_menu(index: int) -> void:
	if index < 0 or decks[index].get("create", false): return
	if on_glass: menu_requested.emit(str(decks[index].id))
	else: open_color_menu(str(decks[index].id))

func open_color_menu(id: String) -> void:
	color_deck_id = id
	if color_menu == null:
		color_menu = PopupMenu.new()
		color_menu.id_pressed.connect(_color_action)
		add_child(color_menu)
	color_menu.clear()
	color_menu.theme = P.make_theme()
	var ink := Color("304a55").lerp(Color("d5e6e3"), darkness)
	color_menu.add_theme_color_override("font_color", ink)
	color_menu.add_theme_color_override("font_hover_color", ink)
	color_menu.add_theme_color_override("font_separator_color", ink)
	color_menu.add_theme_stylebox_override("panel", P.box(Color("e4e9ea").lerp(Color("3a4447"), darkness), Color("58707a"), 8, 10))
	color_menu.add_separator("DECK COLOR")
	for i in range(Appearance.COLORS.size()):
		var swatch := Image.create(20, 20, false, Image.FORMAT_RGBA8)
		swatch.fill(Appearance.COLORS[i])
		color_menu.add_icon_item(ImageTexture.create_from_image(swatch), COLOR_NAMES[i], i)
	color_menu.add_separator()
	color_menu.add_item("Custom color…", 8)
	color_menu.add_item("Reset to default", 9)
	color_menu.add_item("Pick color from card…", 10)
	color_menu.position = Vector2i(get_viewport().get_mouse_position())
	color_menu.popup()

func _color_action(id: int) -> void:
	if id in [8, 10]:
		if color_dialog == null:
			color_dialog = AcceptDialog.new()
			color_dialog.theme = P.make_theme()
			color_dialog.ok_button_text = "Apply color"
			color_picker = ColorPicker.new()
			color_picker.edit_alpha = false
			color_picker.sliders_visible = false
			color_picker.color_modes_visible = false
			color_picker.presets_visible = false
			color_picker.sampler_visible = false
			for color in Appearance.COLORS: color_picker.add_preset(color)
			var tools := HBoxContainer.new()
			tools.add_theme_constant_override("separation", 20)
			color_dialog.add_child(tools)
			tools.add_child(color_picker)
			card_sampler = preload("res://scripts/app/CardColorSampler.gd").new()
			tools.add_child(card_sampler)
			card_sampler.color_picked.connect(func(color: Color): color_picker.color = color)
			color_dialog.confirmed.connect(func(): _apply_disk_color(color_picker.color))
			add_child(color_dialog)
		color_dialog.title = "Deck color"
		var matching: Array = decks.filter(func(deck): return deck.id == color_deck_id)
		if matching.is_empty(): return
		var descriptor: Dictionary = matching[0]
		color_picker.color = Appearance.color_for(descriptor)
		var artwork: Dictionary = descriptor.get("cover", {})
		card_sampler.set_artwork(images.request_texture(artwork) if images != null and not artwork.is_empty() else null)
		color_dialog.popup_centered()
	else:
		_apply_disk_color(Appearance.default_color(color_deck_id) if id == 9 else Appearance.COLORS[id], id == 9)

func _apply_disk_color(color: Color, reset: bool = false) -> void:
	if Appearance.save_color(color_deck_id, color, reset) != OK:
		push_warning("The deck color changed, but its preference could not be saved.")
	refresh_colors()
	color_changed.emit()

func refresh_colors() -> void:
	for tile in tiles: tile.refresh_color()

func _tile_at(point: Vector2) -> int:
	var found := -1
	var top := -1
	for i in range(tiles.size()):
		var tile: Control = tiles[i]
		if not tile.visible or tile.z_index < top: continue
		if Rect2(Vector2.ZERO, tile.size).has_point(tile.get_transform().affine_inverse() * point):
			found = i
			top = tile.z_index
			hit_target = cursor + _distance(i, cursor)
	for copy in copies:
		if not copy.visible or copy.z_index < top: continue
		if Rect2(Vector2.ZERO, copy.size).has_point(copy.get_transform().affine_inverse() * point):
			found = copy.deck_index
			top = copy.z_index
			hit_target = cursor + _distance(copy.deck_index, cursor) + copy.cycle * decks.size()
	return found

func _carousel_input(event: InputEvent) -> void:
	if not enabled: return
	if event is InputEventMouseButton:
		if event.pressed and event.button_index == MOUSE_BUTTON_RIGHT:
			dragging = false
			_open_color_menu(_tile_at(event.position))
			accept_event()
		elif event.pressed and event.button_index in [MOUSE_BUTTON_WHEEL_DOWN, MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_LEFT, MOUSE_BUTTON_WHEEL_RIGHT]:
			if Time.get_ticks_msec() - wheel_at > 140:
				wheel_at = Time.get_ticks_msec()
				step(1 if event.button_index in [MOUSE_BUTTON_WHEEL_DOWN, MOUSE_BUTTON_WHEEL_RIGHT] else -1)
			accept_event()
		elif event.button_index == MOUSE_BUTTON_LEFT:
			if event.pressed:
				grab_focus()
				dragging = true
				moved = false
				press_position = event.position
				press_cursor = cursor
			else:
				if not dragging: return
				dragging = false
				var clicked_target := INF
				if moved:
					if not decks.is_empty(): _emit_index(_index_at(cursor))
				else:
					var index := _tile_at(event.position)
					if index >= 0:
						clicked_target = hit_target
						_emit_index(index)
				target = cursor + _distance(selected_index, cursor) if is_inf(clicked_target) else clicked_target
			accept_event()
	elif event is InputEventMouseMotion and dragging:
		var shift: float = event.position.x - press_position.x
		moved = moved or absf(shift) > 8
		if moved:
			cursor = press_cursor - shift / slot_spacing()
			if not looping or decks.size() < 4: cursor = clampf(cursor, 0, maxi(0, decks.size() - 1))
		accept_event()
	elif event is InputEventPanGesture:
		pan_at = Time.get_ticks_msec()
		cursor += (event.delta.x + event.delta.y) * 0.09
		if not looping or decks.size() < 4: cursor = clampf(cursor, 0, maxi(0, decks.size() - 1))
		if not decks.is_empty(): _emit_index(_index_at(cursor))
		target = cursor + _distance(selected_index, cursor)
		accept_event()
	elif event is InputEventKey and event.pressed and event.keycode in [KEY_LEFT, KEY_RIGHT]:
		step(1 if event.keycode == KEY_RIGHT else -1)
		accept_event()
