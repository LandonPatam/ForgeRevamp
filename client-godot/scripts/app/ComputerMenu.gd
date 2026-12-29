extends Control
var ui_scale: float = preload("res://scripts/app/DisplayPreferences.gd").current()
signal commander_requested
signal editor_requested
signal home_requested
signal quit_requested
signal start_requested
signal settings_requested
signal deck_selected(index: int)
signal deck_inserted
signal zoom_started
signal resume_requested
signal end_game_requested
signal startup_pullback_started
## The shared carousel filter changed; `decks` now holds only the visible disks.
signal deck_filter_changed
const P = preload("res://scripts/ui/Palette.gd")
const World = preload("res://scripts/app/ComputerWorld.gd")
const Carousel = preload("res://scripts/app/DeckCarousel.gd")
const CabinetKey = preload("res://scripts/app/CabinetKey.gd")
const DISPLAY_SIZE := Vector2i(768, 768)
## Full light/dark room fade; a reversal mid-fade takes only the remaining share.
const LIGHTING_SECONDS := 0.35
## Deck sources shown in the shared home/editor carousel.
const DECK_FILTERS := [["all", "ALL"], ["custom", "CUSTOM"], ["precon", "PRECONS"]]
const Console = preload("res://scripts/app/DeckConsole.gd")
## The photographed room under the computer; the page behind it matches at home.
const ROOM := Color("09090e")
var images: Node
var world: Node3D
var world_view: SubViewport
var monitor_view: SubViewport
var monitor_root: PanelContainer
var monitor_body: VBoxContainer
var normal_body: VBoxContainer
var boot_body: VBoxContainer
var selected_name: Label
var selected_rules: Label
var status_label: Label
var start_button: Button
var settings_button: Button
var console: Control
var boot_content: VBoxContainer
var format_log: Control
var format_cleanup := Callable()
var format_info: Dictionary = {}
var format_generation := 0
var boot_log: Control
var boot_deck: Dictionary = {}
var boot_setup: Dictionary = {}
var boot_engine_ready := false
var inserting_session := false
var shelf: Control
var tiles: Array = []
var decks: Array = []
var all_decks: Array = []
var deck_filter := "all"
## The filter saved for the next launch; a non-persisted change never leaks into it.
var saved_deck_filter := "all"
## Typed on the home screen into the CRT's search bar; narrows the carousel by
## deck or commander name. Cleared on entering the editor, never persisted.
var search_query := ""
var search_focused := false
var filter_buttons: Dictionary = {}
var selected_id := ""
var phase := "idle"
var party_terminal: PanelContainer
var friends_terminal: PanelContainer
var home_dialog_open := false

var party_glass: CanvasGroup
var friends_glass: CanvasGroup
var cabinet_keys: Array[Button] = []

## Party first, then Friends.
func mount_terminal(panel: Control) -> void:
	var group := preload("res://scripts/app/SideGlass.gd").new()
	group.z_index = 105
	if party_glass == null: party_glass = group
	else: friends_glass = group
	add_child(group)
	group.add_child(panel)

func cabinet_key(key: String, text: String, action: Callable) -> Button:
	var button := CabinetKey.new()
	button.world = world
	button.key = key
	button.text = text
	button.engraved = text.to_upper()
	button.z_index = 45
	button.pressed.connect(func(): if phase == "idle" and editor_progress < 0.01: action.call())
	add_child(button)
	cabinet_keys.append(button)
	_position_keys()
	return button

## Window rectangle of a part of the photograph, at rest or under the moving lens.
func photo_rect(rect: Rect2, lens: Rect2) -> Rect2:
	var pixels := size / lens.size
	return Rect2((rect.position - lens.position) * pixels, rect.size * pixels)

func layout_home_terminals() -> void:
	if party_terminal == null or friends_terminal == null or friends_glass == null or shelf == null or size.y <= 0.0: return
	var home := _home_view()
	var party := photo_rect(World.PARTY_GLASS, home)
	var friends := photo_rect(World.FRIENDS_GLASS, home)
	# Content is sized by its tube, in small steps so a window drag does not rebuild it every pixel.
	var unit := maxf(0.5, snappedf(party.size.x / 274.0, 0.02))
	for panel in [party_terminal, friends_terminal]:
		panel.menu_scale = maxf(ui_scale, unit)
		panel.set_display_scale(unit)
	party_terminal.position = party.position
	party_terminal.size = party.size
	var place := friends
	if friends_terminal.friends_open or friends_terminal.friends_reveal > 0.0:
		# The open menu grows upward and inward, leaving the monitor's keys in reach.
		var top := 48.0 * ui_scale
		var bottom := friends.end.y - 2.0
		friends_terminal.size_friends_extension(bottom - top)
		var width := maxf(friends.size.x, 350.0 * ui_scale)
		var right := minf(size.x - 12.0 * ui_scale, maxf(friends.end.x, friends.get_center().x + width * 0.5))
		var height := clampf(friends_terminal.menu_height(), friends.size.y, bottom - top)
		var menu := Rect2(right - width, bottom - height, width, height)
		var reveal: float = friends_terminal.friends_reveal
		place = Rect2(friends.position.lerp(menu.position, reveal), friends.size.lerp(menu.size, reveal))
	friends_terminal.position = place.position
	friends_terminal.size = place.size
	_track_glass()

## Keeps the side pictures on their glass through every lens move.
func _track_glass() -> void:
	_track_keys()
	if friends_glass == null or friends_terminal == null: return
	var home := _home_view()
	var zoom: float = home.size.x / world.view.size.x
	var offset: Vector2 = (home.position - world.view.position) * size / world.view.size + Vector2(0, world_container.position.y)
	var alpha := world_container.modulate.a
	party_glass.place(photo_rect(World.PARTY_GLASS, home), offset, zoom, 0.0, alpha)
	friends_glass.place(photo_rect(World.FRIENDS_GLASS, home), offset, zoom, smoothstep(0.0, 0.4, friends_terminal.friends_reveal), alpha)

func _process(_delta: float) -> void:
	# The six orange lamps: launch progress, FORMAT running down, or how much of
	# the online table is ready. Otherwise the bar is simply on.
	var fill := 1.0
	if is_instance_valid(format_log) and format_log.active: fill = 1.0 - format_log.value
	elif phase == "inserting" or (phase in ["loading", "completing_load"] and is_instance_valid(boot_log)):
		fill = boot_log.value if is_instance_valid(boot_log) and boot_log.active else 0.0
	elif phase == "idle" and party_terminal != null and party_terminal.meter_values.y > 0: fill = party_terminal.ready_fraction
	world.lamp_fill = fill

var inserted := false
var header: Control
var forge_badge: PanelContainer
var forge_star: Control
var editor_button: Button
var quit_button: Button
var monitor_hovered := false
var last_monitor_position := Vector2.ZERO
var session_disk: Control
var light_switch: Button
var menu_frame: Control
## The editor's room light. Home is photographed at night and is always dark, so
## `darkness` (what the shared controls show) blends from night to this.
var dark_mode := false
var editor_darkness := 0.0
var darkness := 1.0
var lighting_animation: Tween
var editor_surface: Control
var editor_progress := 0.0
var editor_animation: Tween
var world_container: SubViewportContainer
var room_backdrop: ColorRect
const APPEARANCE_PATH := "user://menu-appearance.cfg"

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	focus_mode = Control.FOCUS_ALL
	theme = P.make_theme()
	var font := SystemFont.new()
	font.font_names = PackedStringArray(["Consolas", "Cascadia Mono", "DejaVu Sans Mono"])
	theme.default_font = font
	room_backdrop = ColorRect.new()
	room_backdrop.color = ROOM
	room_backdrop.mouse_filter = Control.MOUSE_FILTER_IGNORE
	room_backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(room_backdrop)
	var container := SubViewportContainer.new()
	world_container = container
	container.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	container.stretch = true
	container.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(container)
	world_view = SubViewport.new()
	world_view.own_world_3d = true
	# Two samples keep Retina edges smooth without the four-sample render cost.
	world_view.msaa_3d = Viewport.MSAA_2X
	world_view.handle_input_locally = false
	container.add_child(world_view)
	world = World.new()
	world_view.add_child(world)
	world.disk_entering.connect(func():
		if phase == "inserting": _show_boot_log(inserting_session)
		elif phase == "formatting": _show_format_log())
	monitor_view = SubViewport.new()
	monitor_view.size = DISPLAY_SIZE
	monitor_view.disable_3d = true
	monitor_view.transparent_bg = true
	monitor_view.gui_embed_subwindows = true
	monitor_view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(monitor_view)
	monitor_root = PanelContainer.new()
	monitor_root.size = DISPLAY_SIZE
	monitor_root.theme = _screen_theme(font)
	monitor_root.add_theme_stylebox_override("panel", StyleBoxEmpty.new())
	monitor_view.add_child(monitor_root)
	monitor_body = VBoxContainer.new()
	monitor_body.add_theme_constant_override("separation", 13)
	monitor_root.add_child(monitor_body)
	world.set_display(monitor_view.get_texture())
	start_button = Button.new()
	start_button.name = "PlayKey"
	start_button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	start_button.tooltip_text = "Play selected deck"
	start_button.z_index = 45
	for state in ["normal", "hover", "pressed", "disabled", "focus"]:
		start_button.add_theme_stylebox_override(state, StyleBoxEmpty.new())
	start_button.button_down.connect(func(): if phase == "idle" and not start_button.disabled: world.begin_play_press())
	start_button.button_up.connect(func(): world.end_play_press())
	start_button.pressed.connect(func():
		if phase == "idle": start_requested.emit())
	start_button.mouse_entered.connect(func(): if phase == "idle": world.set_play_hover(true))
	start_button.mouse_exited.connect(func(): world.set_play_hover(false))
	add_child(start_button)
	world.view_changed.connect(_track_glass)
	header = Control.new()
	header.mouse_filter = Control.MOUSE_FILTER_IGNORE
	header.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(header)
	var frame := preload("res://scripts/app/MenuFrame.gd").new()
	menu_frame = frame
	frame.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	header.add_child(frame)
	forge_badge = PanelContainer.new()
	forge_badge.add_theme_stylebox_override("panel", P.box(Color("e4e9ea"), Color("b4c1c7"), 3, 3))
	forge_badge.mouse_filter = Control.MOUSE_FILTER_STOP
	var badge_row := HBoxContainer.new()
	badge_row.add_theme_constant_override("separation", 6)
	forge_star = Control.new()
	forge_star.custom_minimum_size = Vector2(14, 14)
	forge_star.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	forge_star.mouse_filter = Control.MOUSE_FILTER_IGNORE
	forge_star.draw.connect(func():
		# Align the vector star to the text's visible capitals, avoiding the
		# different baseline metrics of the font used for the star glyph.
		var glyph_scale := forge_star.size.y / 14.0
		var center := forge_star.size * 0.5 + Vector2(0, -2) * glyph_scale
		var points := PackedVector2Array()
		for point in [Vector2(0, -6), Vector2(1.8, -1.8), Vector2(6, 0), Vector2(1.8, 1.8), Vector2(0, 6), Vector2(-1.8, 1.8), Vector2(-6, 0), Vector2(-1.8, -1.8)]:
			points.append(center + point * glyph_scale)
		forge_star.draw_colored_polygon(points, Color.WHITE))
	badge_row.add_child(forge_star)
	var forge_name := _outside_label("FORGE", 13)
	forge_name.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	badge_row.add_child(forge_name)
	forge_badge.add_child(badge_row)
	header.add_child(forge_badge)
	editor_button = _outside_button("▧  DECK EDITOR", func():
		if editor_progress > 0.5: home_requested.emit()
		else: editor_requested.emit())
	header.add_child(editor_button)
	settings_button = _outside_button("SETTINGS", func(): settings_requested.emit())
	settings_button.tooltip_text = "Commander match settings"
	header.add_child(settings_button)
	quit_button = _outside_button("→  QUIT", func(): quit_requested.emit())
	header.add_child(quit_button)
	for option in DECK_FILTERS:
		var filter_button := _outside_button(option[1], set_deck_filter.bind(option[0]))
		filter_button.tooltip_text = {"all": "Show every deck", "custom": "Show only your saved decks", "precon": "Show Forge's official Commander precons"}[option[0]]
		filter_buttons[option[0]] = filter_button
		header.add_child(filter_button)
	light_switch = preload("res://scripts/app/LightSwitch.gd").new()
	light_switch.pressed.connect(func():
		if phase == "idle" and editor_progress > 0.5: set_dark_mode(not dark_mode))
	header.add_child(light_switch)
	set_forge_connected(false)
	shelf = Carousel.new()
	shelf.images = images
	shelf.deck_selected.connect(func(index):
		if phase == "idle": deck_selected.emit(index))
	shelf.new_deck_requested.connect(func():
		if phase == "idle" and is_instance_valid(editor_surface): editor_surface.create_from_carousel())
	add_child(shelf)
	# GUI picking follows sibling order, not z_index. Keep the physical keys
	# after the enlarged carousel so its empty upper margin cannot eat clicks.
	move_child(shelf, start_button.get_index())
	resized.connect(_layout)
	world_view.size_changed.connect(_position_keys)
	gui_input.connect(_monitor_input)
	visibility_changed.connect(_sync_visibility)
	mouse_exited.connect(_clear_monitor_hover)
	header.mouse_entered.connect(_clear_monitor_hover)
	shelf.mouse_entered.connect(_clear_monitor_hover)
	var appearance := ConfigFile.new()
	if appearance.load(APPEARANCE_PATH) == OK:
		dark_mode = bool(appearance.get_value("room", "dark_mode", false))
		var saved_filter := str(appearance.get_value("library", "filter", "all"))
		if filter_buttons.has(saved_filter):
			deck_filter = saved_filter
			saved_deck_filter = saved_filter
	set_dark_mode(dark_mode, false, false)
	_sync_visibility()
	_layout()

func set_dark_mode(enabled: bool, animated: bool = true, persist: bool = true) -> void:
	dark_mode = enabled
	light_switch.dark = enabled
	light_switch.tooltip_text = "Turn room lights on" if enabled else "Turn room lights off"
	if lighting_animation != null: lighting_animation.kill()
	# Restyling the card grid invalidates its theme/layout. Do it once per
	# switch, rather than rebuilding every card's theme on each tween frame.
	if is_instance_valid(editor_surface): editor_surface.set_darkness(1.0 if enabled else 0.0)
	if animated:
		var target := 1.0 if enabled else 0.0
		lighting_animation = create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		lighting_animation.tween_method(_light_editor, editor_darkness, target, maxf(0.1, LIGHTING_SECONDS * absf(target - editor_darkness)))
	else: _light_editor(1.0 if enabled else 0.0)
	if persist:
		_save_appearance()

func _save_appearance() -> void:
	var appearance := ConfigFile.new()
	appearance.set_value("room", "dark_mode", dark_mode)
	appearance.set_value("library", "filter", saved_deck_filter)
	appearance.save(APPEARANCE_PATH)

func _light_editor(value: float) -> void:
	editor_darkness = value
	_apply_darkness(lerpf(1.0, editor_darkness, editor_progress))

func _apply_darkness(value: float) -> void:
	darkness = value
	if is_instance_valid(party_terminal): party_terminal.darkness = value
	if is_instance_valid(friends_terminal): friends_terminal.darkness = value
	room_backdrop.color = ROOM.lerp(Color("d9dfe2").lerp(Color("111719"), editor_darkness), smoothstep(0.1, 0.8, editor_progress))
	light_switch.darkness = value
	menu_frame.darkness = value
	if shelf != null: shelf.darkness = value
	for button in [editor_button, settings_button, quit_button]:
		button.add_theme_color_override("font_color", Color("334d58").lerp(Color("b8cecb"), value))
		button.add_theme_color_override("font_hover_color", Color("203d48").lerp(Color("e2f2ef"), value))
		button.add_theme_color_override("font_pressed_color", Color("203d48").lerp(Color("e2f2ef"), value))
		button.add_theme_stylebox_override("normal", P.box(Color("e4e9ea").lerp(Color("3a4447"), value), Color("b4c1c7").lerp(Color("63787a"), value), 3, 6))
		button.add_theme_stylebox_override("hover", P.box(Color("f2f5f5").lerp(Color("4c5c5e"), value), Color("648b8a").lerp(Color("85aaa6"), value), 3, 6))
		button.add_theme_stylebox_override("pressed", P.box(Color("d2dfe0").lerp(Color("2d393c"), value), Color("648b8a").lerp(Color("85aaa6"), value), 3, 6))
	forge_badge.add_theme_stylebox_override("panel", P.box(Color("e4e9ea").lerp(Color("3a4447"), value), Color("b4c1c7").lerp(Color("63787a"), value), 3, 3))
	forge_badge.get_child(0).get_child(1).add_theme_color_override("font_color", Color("455f6a").lerp(Color("b8cecb"), value))
	_style_filters()

func _style_filters() -> void:
	var value := darkness
	for key in filter_buttons:
		var button: Button = filter_buttons[key]
		var active: bool = key == deck_filter
		var edge := Color("8a6ccf").lerp(Color("bd9bf2"), value) if active else Color("b4c1c7").lerp(Color("63787a"), value)
		var fill := Color("eceff6").lerp(Color("34364a"), value) if active else Color("e4e9ea").lerp(Color("3a4447"), value)
		button.add_theme_color_override("font_color", Color("4b3a78").lerp(Color("d8c8f7"), value) if active else Color("334d58").lerp(Color("b8cecb"), value))
		button.add_theme_color_override("font_hover_color", Color("203d48").lerp(Color("e2f2ef"), value))
		button.add_theme_color_override("font_pressed_color", Color("203d48").lerp(Color("e2f2ef"), value))
		button.add_theme_stylebox_override("normal", P.box(fill, edge, 3, 6))
		button.add_theme_stylebox_override("hover", P.box(Color("f2f5f5").lerp(Color("4c5c5e"), value), edge if active else Color("648b8a").lerp(Color("85aaa6"), value), 3, 6))
		button.add_theme_stylebox_override("pressed", P.box(Color("d2dfe0").lerp(Color("2d393c"), value), edge, 3, 6))

## Shows all decks, only saved (custom) decks, or only Forge's bundled precons.
func set_deck_filter(value: String, persist: bool = true) -> void:
	if value == deck_filter or not filter_buttons.has(value): return
	deck_filter = value
	_style_filters()
	if persist:
		saved_deck_filter = value
		_save_appearance()
	set_decks(all_decks, selected_id)
	deck_filter_changed.emit()

func deck_visible(deck: Dictionary) -> bool:
	if deck_filter != "all" and str(deck.get("source", "custom")) != deck_filter: return false
	if search_query.strip_edges().is_empty(): return true
	var haystack := (str(deck.get("name", "")) + " " + str(deck.get("cover", {}).get("name", ""))).to_lower()
	for word in search_query.to_lower().split(" ", false):
		if not haystack.contains(word): return false
	return true

func set_search_query(value: String) -> void:
	if value == search_query: return
	search_query = value
	set_decks(all_decks, selected_id)
	deck_filter_changed.emit()

func set_search_focused(value: bool) -> void:
	search_focused = value
	_update_search_display()

func _update_search_display() -> void:
	if is_instance_valid(console): console.set_search(search_query, search_focused, decks.size())

## Home-screen typing goes to the search bar. Handled before GUI focus so a
## space or letter never presses a header button that kept focus after a click.
func _input(event: InputEvent) -> void:
	if home_dialog_open: return
	if event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
		if is_instance_valid(friends_terminal) and friends_terminal.friends_open and not party_terminal.join_address.has_focus():
			friends_terminal.set_friends_open(false)
			get_viewport().set_input_as_handled()
			return
		if is_instance_valid(party_terminal) and party_terminal.join_open:
			party_terminal.set_join_open(false)
			get_viewport().set_input_as_handled()
			return
	if not event is InputEventKey or not event.pressed or phase != "idle" or editor_progress > 0.01 or not is_visible_in_tree(): return
	if not is_instance_valid(console) or not console.is_visible_in_tree(): return
	var focus := get_viewport().gui_get_focus_owner()
	if focus is LineEdit or focus is TextEdit: return
	var key := event as InputEventKey
	if key.keycode == KEY_ESCAPE and (search_focused or not search_query.is_empty()):
		search_focused = false
		set_search_query("")
		_update_search_display()
	elif key.keycode == KEY_BACKSPACE and not search_query.is_empty():
		search_focused = true
		set_search_query("" if key.ctrl_pressed else search_query.left(-1))
		_update_search_display()
	elif key.keycode in [KEY_ENTER, KEY_KP_ENTER] and search_focused:
		set_search_focused(false) # commit; the next Enter presses Play
	elif key.unicode >= 32 and not key.ctrl_pressed and not key.alt_pressed and not key.meta_pressed:
		if search_query.length() >= 40: return
		search_focused = true
		set_search_query(search_query + char(key.unicode))
		_update_search_display()
	else: return
	get_viewport().set_input_as_handled()

func _screen_theme(font: Font) -> Theme:
	var result := Theme.new()
	var terminal_font := font.duplicate() as SystemFont
	terminal_font.font_weight = 600
	result.default_font = terminal_font
	result.default_font_size = 32
	result.set_color("font_color", "Label", Console.INK)
	result.set_color("font_shadow_color", "Label", Color(0.0, 0.35, 0.30, 0.35))
	result.set_constant("shadow_offset_x", "Label", 1)
	result.set_constant("shadow_offset_y", "Label", 1)
	for state in ["normal", "hover", "pressed", "disabled", "focus"]:
		for kind in ["Button", "OptionButton"]:
			result.set_stylebox(state, kind, P.box(Color.TRANSPARENT if state != "hover" else Color(Console.PANEL, 0.6), Color.TRANSPARENT, 0, 8))
			result.set_color("font_color" if state == "normal" else "font_" + state + "_color", kind, Console.INK if state != "disabled" else Console.EDGE)
	result.set_stylebox("separator", "HSeparator", P.box(Console.EDGE, Color.TRANSPARENT, 0, 0))
	return result

func _outside_label(text: String, font_size: int) -> Label:
	var label := Label.new()
	label.text = text
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", Color("455f6a"))
	return label

func _outside_button(text: String, action: Callable) -> Button:
	var button := Button.new()
	button.text = text
	button.custom_minimum_size.y = 26
	button.add_theme_font_size_override("font_size", 13)
	button.add_theme_color_override("font_color", Color("334d58"))
	button.add_theme_stylebox_override("normal", P.box(Color("e4e9ea"), Color("b4c1c7"), 3, 6))
	button.add_theme_stylebox_override("hover", P.box(Color("f2f5f5"), Color("648b8a"), 3, 6))
	button.pressed.connect(func():
		if phase == "idle": action.call())
	return button

func set_forge_connected(connected: bool) -> void:
	forge_star.modulate = Color("458aa8") if connected else Color("9aa7aa")
	forge_badge.tooltip_text = "Forge connected and running" if connected else "Forge disconnected — waiting for connection"

func _screen_label(text: String, font_size: int) -> Label:
	var label := Label.new()
	label.text = text
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.add_theme_font_size_override("font_size", font_size)
	return label

func _clear_screen() -> void:
	boot_log = null
	for child in monitor_body.get_children():
		monitor_body.remove_child(child)
		child.queue_free()
	normal_body = VBoxContainer.new()
	normal_body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	monitor_body.add_child(normal_body)
	boot_body = VBoxContainer.new()
	boot_body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	monitor_body.add_child(boot_body)
	var safe := MarginContainer.new()
	safe.size_flags_vertical = Control.SIZE_EXPAND_FILL
	for side in ["left", "right"]: safe.add_theme_constant_override("margin_" + side, 64)
	for side in ["top", "bottom"]: safe.add_theme_constant_override("margin_" + side, 48)
	boot_body.add_child(safe)
	boot_content = VBoxContainer.new()
	boot_content.add_theme_constant_override("separation", 18)
	safe.add_child(boot_content)
	var brand := _screen_label("ForgeCheck / SYSTEM ACTIVITY", 30)
	brand.autowrap_mode = TextServer.AUTOWRAP_OFF
	boot_content.add_child(brand)
	boot_body.hide()
	# Retain service status for diagnostics, without a second footer on the CRT.
	status_label = Label.new()
	monitor_body.add_child(status_label)
	status_label.hide()

func present_menu() -> void:
	present_commander()

func present_commander() -> void:
	reset_launch()
	_clear_screen()
	console = preload("res://scripts/app/DeckConsole.gd").new()
	normal_body.add_child(console)
	_update_search_display()

func render_selection(info: Dictionary, player_count: int = 3) -> void:
	if phase == "formatting": return
	if phase != "idle": reset_launch()
	var selected: Array = decks.filter(func(deck): return deck.id == selected_id)
	console.present(info, player_count, decks.is_empty(), str(selected[0].name) if not selected.is_empty() else "")

func set_console_status(message: String, connected: bool, lobby: String = "", party: Array = [], lobby_ready := false) -> void:
	if is_instance_valid(console):
		console.set_status(message, connected, lobby)
		console.set_party(party, lobby_ready)

func _show_boot_log(resuming: bool = false) -> void:
	normal_body.hide()
	boot_body.show()
	boot_content.get_parent().hide()
	if not is_instance_valid(boot_log):
		boot_log = preload("res://scripts/app/MatchBootLog.gd").new()
		boot_body.add_child(boot_log)
		boot_log.activity.connect(world.pulse_drive)
	world.drive_log_active = true
	boot_log.begin(boot_deck, boot_setup, resuming)
	if boot_engine_ready: boot_log.engine_ready()

func set_boot_engine_ready() -> void:
	boot_engine_ready = true
	if is_instance_valid(boot_log) and boot_log.active: boot_log.engine_ready()

func set_decks(value: Array, active_id: String) -> void:
	all_decks = value.duplicate(true)
	decks = all_decks.filter(deck_visible)
	selected_id = active_id
	shelf.set_decks(decks, active_id)
	tiles = shelf.tiles
	_update_search_display()
	_layout()

func select_id(id: String) -> void:
	selected_id = id
	shelf.select_id(id)

func _layout() -> void:
	if shelf == null: return
	# Size the surrounding controls for the actual viewport, including Retina
	# windows, while leaving the physical computer and CRT projection alone.
	var large := ui_scale - 1.0
	var margin := lerpf(34.0, 48.0, large)
	var top := 13.0 * ui_scale
	var compact := size.x < lerpf(900.0, lerpf(1600.0, 1800.0, editor_progress), large)
	forge_badge.position = Vector2(margin, top)
	forge_badge.size = Vector2(88, 26) * ui_scale
	var badge_row: HBoxContainer = forge_badge.get_child(0)
	badge_row.add_theme_constant_override("separation", roundi(6 * ui_scale))
	forge_star.custom_minimum_size = Vector2(14, 14) * ui_scale
	forge_star.queue_redraw()
	badge_row.get_child(1).add_theme_font_size_override("font_size", roundi(13 * ui_scale))
	for button in [editor_button, settings_button, quit_button] + filter_buttons.values():
		button.add_theme_font_size_override("font_size", roundi(13 * ui_scale))
	editor_button.size = Vector2(148, 26) * ui_scale
	editor_button.position = Vector2((size.x - editor_button.size.x) * 0.5, top)
	settings_button.size = Vector2(98, 26) * ui_scale
	settings_button.position = Vector2(editor_button.position.x + editor_button.size.x + 8 * ui_scale, top)
	settings_button.modulate.a = 1.0 - smoothstep(0.0, 0.5, editor_progress)
	settings_button.visible = editor_progress < 0.5
	quit_button.size = Vector2(90, 26) * ui_scale
	quit_button.position = Vector2(size.x - quit_button.size.x - margin, top)
	light_switch.size = Vector2(104, 34) * ui_scale
	light_switch.position = Vector2(quit_button.position.x - light_switch.size.x - 16 * ui_scale, top - 4 * ui_scale)
	light_switch.modulate.a = smoothstep(0.5, 1.0, editor_progress)
	light_switch.visible = editor_progress > 0.5
	light_switch.queue_redraw()
	var filter_x := margin if compact else forge_badge.position.x + forge_badge.size.x + 12 * ui_scale
	for option in DECK_FILTERS:
		var filter_button: Button = filter_buttons[option[0]]
		filter_button.size = Vector2(52 if option[0] == "all" else 82, 26) * ui_scale
		filter_button.position = Vector2(filter_x, top + (36 * ui_scale if compact else 0.0))
		filter_x += filter_button.size.x + 4 * ui_scale
	menu_frame.align_header([forge_badge, editor_button, settings_button, quit_button, light_switch].filter(func(control): return control.visible) + filter_buttons.values(), editor_button.get_rect().get_center().y)
	var editor_height := clampf(size.y * 0.26, 176, 232 * ui_scale)
	var home_height := clampf(size.y * lerpf(0.38, 0.42, large), lerpf(290, 340, large), lerpf(390, 820, large))
	var height := lerpf(home_height, editor_height, editor_progress)
	var home_top := size.y-height-10
	var travel := (home_top-70)*editor_progress
	shelf.night_visibility = 1.0 - smoothstep(0.2, 0.85, editor_progress)
	# Clear the closer-framed case and its contact shadow above the editor.
	world_container.position.y = -travel-200*ui_scale*editor_progress
	world_container.modulate.a = 1.0 - smoothstep(0.15, 0.75, editor_progress)
	if size.y > 0.0: world.set_home_view(_home_view())
	var room_light := lerpf(1.0, editor_darkness, editor_progress)
	if editor_progress > 0.0 or not is_equal_approx(room_light, darkness): _apply_darkness(room_light)
	shelf.position = Vector2(0, home_top-travel)
	shelf.minimum_disk_height = lerpf(lerpf(210, 250, large), 140, editor_progress)
	shelf.maximum_disk_height = lerpf(lerpf(315, 680, large), 196 * ui_scale, editor_progress)
	shelf.selection_lift = lerpf(lerpf(0.20, 0.04, large), 0.0, editor_progress)
	shelf.editor_presentation = editor_progress
	shelf.size = Vector2(size.x, height)
	if is_instance_valid(editor_surface):
		editor_surface.set_workspace_top(shelf.position.y+shelf.size.y+6)
		editor_surface.modulate.a = smoothstep(0.3, 0.85, editor_progress)
	if is_instance_valid(session_disk):
		# It stands on the desk under the Friends monitor, clear of the carousel.
		var ground := photo_rect(Rect2(1965, 880, 470, 1), _home_view())
		var room := home_top + home_height * 0.52 - ground.position.y
		var disk_size := clampf(minf(room, ground.size.x * 0.56), 96.0, 235.0 * ui_scale)
		var disk_width := maxf(ground.size.x, disk_size + 130.0)
		session_disk.position = Vector2(minf(ground.position.x, size.x - 34.0 - disk_width), ground.position.y - travel)
		session_disk.size = Vector2(disk_width, disk_size)
		session_disk.modulate.a = 0.0 if phase == "formatting" else 1.0-editor_progress
	layout_home_terminals()
	_position_keys.call_deferred()

## Where the photographed hardware stands at home: under the header, as wide as
## the window allows, with its base just behind the raised floppy.
func computer_rect() -> Rect2:
	var large := ui_scale - 1.0
	var home_height := clampf(size.y * lerpf(0.38, 0.42, large), lerpf(290, 340, large), lerpf(390, 820, large))
	var top := 50.0 * ui_scale
	var height := maxf(120.0, size.y * 1.02 - home_height - top)
	var width := minf(height * World.DEVICE.size.aspect(), size.x - 40.0)
	height = width / World.DEVICE.size.aspect()
	return Rect2((size.x - width) * 0.5, top, width, height)

func _home_view() -> Rect2:
	var computer := computer_rect()
	var pixels := World.DEVICE.size.x / computer.size.x
	return Rect2(World.DEVICE.position - computer.position * pixels, size * pixels)

func step_deck(direction: int) -> void:
	if not shelf.enabled or decks.size() < 2: return
	shelf.step(direction)

func _hide_keys() -> void: start_button.hide()

func _position_keys() -> void:
	if start_button == null or phase != "idle" or size.y <= 0.0: return
	var home := _home_view()
	var play := photo_rect(World.KEYS.play, home)
	start_button.visible = editor_progress < 0.01
	start_button.position = play.position
	start_button.size = play.size
	_track_keys()

## Key captions travel with the photograph, like the side pictures.
func _track_keys() -> void:
	if size.y <= 0.0: return
	for button in cabinet_keys:
		var rect := photo_rect(World.KEYS[button.key], world.view)
		button.position = rect.position + Vector2(0, world_container.position.y)
		button.size = rect.size
		button.modulate.a = world_container.modulate.a
		button.mouse_filter = Control.MOUSE_FILTER_STOP if editor_progress < 0.01 else Control.MOUSE_FILTER_IGNORE

func zoom_into_settings(texture: Texture2D) -> void:
	phase = "settings_transition"
	shelf.enabled = false
	_hide_keys()
	_clear_monitor_hover()
	normal_body.show()
	boot_body.hide()
	var fade := create_tween().set_parallel(true)
	fade.tween_property(header, "modulate:a", 0.0, 0.2)
	fade.tween_property(shelf, "modulate:a", 0.0, 0.2)
	if is_instance_valid(session_disk): fade.tween_property(session_disk, "modulate:a", 0.0, 0.2)
	await world.zoom_into(monitor_view.get_texture(), size, texture)
	phase = "settings"

func zoom_out_of_settings(texture: Texture2D) -> void:
	phase = "settings_exit"
	# Start pulling back immediately; retune to the console during the move.
	normal_body.show()
	boot_body.hide()
	await world.zoom_out(texture, size, 0.95, monitor_view.get_texture())

func set_editor_mode(enabled: bool) -> void:
	if enabled and (not search_query.is_empty() or search_focused):
		# The search bar lives on the home monitor; the editor shows every deck again.
		search_query = ""
		search_focused = false
		set_decks(all_decks, selected_id)
	phase = "editor_transition"
	shelf.enabled = false
	shelf.begin_editor_transition(enabled)
	_hide_keys()
	if editor_animation != null: editor_animation.kill()
	editor_animation = create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)
	editor_animation.tween_method(func(value):
		editor_progress = value
		shelf.set_editor_transition_progress(value if enabled else 1.0 - value)
		_layout(), editor_progress, 1.0 if enabled else 0.0, 0.65)
	await editor_animation.finished
	shelf.finish_editor_transition()
	editor_button.text = "MAIN MENU" if enabled else "DECK EDITOR"
	shelf.enabled = not (enabled and is_instance_valid(editor_surface) and editor_surface.busy)
	phase = "idle"
	_position_keys()

func _monitor_input(event: InputEvent) -> void:
	if phase != "idle" or editor_progress > 0.01 or not event is InputEventMouse: return
	var uv: Vector2 = world.screen_uv(event.position)
	if uv.x < 0 or uv.y < 0 or uv.x > 1 or uv.y > 1:
		if monitor_hovered: monitor_view.notify_mouse_exited()
		monitor_hovered = false
		return
	if not monitor_hovered: monitor_view.notify_mouse_entered()
	monitor_hovered = true
	var forwarded: InputEvent = event.duplicate()
	forwarded.position = uv * Vector2(DISPLAY_SIZE)
	forwarded.global_position = forwarded.position
	if forwarded is InputEventMouseMotion: forwarded.relative = forwarded.position - last_monitor_position
	if forwarded is InputEventMouseButton and forwarded.pressed and forwarded.button_index == MOUSE_BUTTON_LEFT and is_instance_valid(console) and console.is_visible_in_tree():
		var local: Vector2 = console.get_global_transform().affine_inverse() * forwarded.position
		set_search_focused(console.SEARCH_RECT.has_point(local * console.DESIGN_SIZE / console.size))
	last_monitor_position = forwarded.position
	monitor_view.push_input(forwarded, true)
	accept_event()

func begin_launch(deck: Dictionary, setup: Dictionary) -> void:
	if phase != "idle": return
	boot_deck = deck.duplicate(true)
	boot_setup = setup.duplicate(true)
	boot_engine_ready = false
	inserting_session = false
	phase = "pressing"
	shelf.enabled = false
	_clear_monitor_hover()
	inserted = false
	normal_body.show()
	boot_body.hide()
	await world.wait_for_play_feedback()
	if phase != "pressing": return
	phase = "inserting"
	var tile: Control = null
	for i in range(tiles.size()):
		if decks[i].id == selected_id: tile = tiles[i]; break
	var rect := Rect2(size.x * 0.5 - 40, size.y - 160, 80, 112)
	var texture: Texture2D
	var tilt := 0.0
	var color := Color("c9a34e")
	if tile != null:
		rect = tile.cover_rect()
		rect.position -= global_position
		tile.ensure_face()
		texture = tile.cover.texture
		tilt = tile.rotation
		color = tile.shell_color
		tile.hide_cover(true)
	if not await world.insert_deck(texture, rect, tilt, color): return
	if phase != "inserting": return
	phase = "loading"
	inserted = true
	var fade := create_tween()
	fade.tween_property(shelf, "modulate:a", 0.0, 0.25)
	deck_inserted.emit()

func zoom_into_game(texture: Texture2D) -> void:
	phase = "completing_load"
	shelf.enabled = false
	if is_instance_valid(boot_log):
		boot_log.table_ready()
		if not await boot_log.wait_for_finish() or phase != "completing_load": return
		boot_log.stop()
	world.drive_log_active = false
	world.drive_activity = 0
	world.working = false
	phase = "materializing"
	await world.materialize_board(texture)
	phase = "zooming"
	zoom_started.emit()
	var fade := create_tween().set_parallel(true)
	fade.tween_property(header, "modulate:a", 0.0, 0.2)
	fade.tween_property(shelf, "modulate:a", 0.0, 0.2)
	if is_instance_valid(session_disk): fade.tween_property(session_disk, "modulate:a", 0.0, 0.2)
	await world.zoom_into(texture, size)
	phase = "playing"

func reset_launch() -> void:
	if phase == "formatting": finish_session_format()
	if is_instance_valid(boot_log): boot_log.stop()
	phase = "idle"
	shelf.enabled = true
	inserted = false
	world.reset_view()
	world.set_display(monitor_view.get_texture())
	header.modulate.a = 1.0
	shelf.modulate.a = 1.0
	for tile in tiles: tile.hide_cover(false)
	if normal_body != null: normal_body.show()
	if boot_body != null: boot_body.hide()

func prepare_startup_pullback(texture: Texture2D) -> void:
	phase = "startup_pullback"
	shelf.enabled = false
	start_button.disabled = true
	world.set_play_enabled(false)
	header.modulate.a = 0.0
	shelf.modulate.a = 0.0
	world.prepare_zoom_out(texture, size)

func pullback_startup(texture: Texture2D) -> void:
	startup_pullback_started.emit()
	var reveal := create_tween().set_parallel(true)
	reveal.tween_property(header, "modulate:a", 1.0, 0.5).set_delay(0.9)
	reveal.tween_property(shelf, "modulate:a", 1.0, 0.55).set_delay(1.0)
	await world.zoom_out(texture, size, 1.65)
	phase = "startup_console"
	await world.change_channel(monitor_view.get_texture())
	phase = "idle"
	shelf.enabled = true

func return_to_carousel(texture: Texture2D, resume_info: Dictionary = {}, erasing: bool = false) -> void:
	phase = "returning"
	shelf.enabled = false
	# Resuming inserts the session disk, so the deck's carousel copy is already
	# visible. Reserve its center slot again before either return animation.
	for tile in tiles: tile.hide_cover(tile.deck.id == selected_id)
	start_button.disabled = true
	world.set_play_enabled(false)
	show()
	if not resume_info.is_empty():
		set_session_info(resume_info)
		session_disk.modulate.a = 0.0
		session_disk.disk.hide_cover(true)
	await world.zoom_out(texture, size)
	shelf.cursor = shelf.target
	shelf._arrange()
	var fade := create_tween().set_parallel(true)
	fade.tween_property(header, "modulate:a", 1.0, 0.25)
	fade.tween_property(shelf, "modulate:a", 1.0, 0.25)
	if erasing:
		# Erase plays on the CRT only: no floppy is ejected.
		for tile in tiles: tile.hide_cover(false)
		await world.change_channel(monitor_view.get_texture())
		return
	for tile in tiles:
		if tile.deck.id != selected_id: continue
		tile.ensure_face()
		world.set_disk_face(tile.cover.texture, tile.shell_color)
		await world.eject_deck(tile.cover_rect(), tile.rotation)
		tile.hide_cover(false)
		break
	if normal_body != null: normal_body.show()
	if boot_body != null: boot_body.hide()
	if not resume_info.is_empty() and is_instance_valid(session_disk):
		phase = "session_ejecting"
		world.set_disk_face(session_disk.disk.cover.texture, session_disk.disk.shell_color)
		await world.eject_deck(session_disk.disk.cover_rect(), 0.0, monitor_view.get_texture())
		session_disk.disk.hide_cover(false)
		session_disk.modulate.a = 1.0
	else:
		phase = "channel_change"
		await world.change_channel(monitor_view.get_texture())
	phase = "idle"

func _show_format_log() -> void:
	normal_body.hide()
	boot_body.show()
	boot_content.get_parent().hide()
	if is_instance_valid(boot_log): boot_log.hide()
	format_log = preload("res://scripts/app/FormatLog.gd").new()
	boot_body.add_child(format_log)
	format_log.activity.connect(world.pulse_drive)
	world.drive_log_active = true
	world.drive_format_active = true
	format_log.begin_format(format_info, format_cleanup)

func format_session_disk(stopped: Callable) -> void:
	if not is_instance_valid(session_disk): return
	format_generation += 1
	var generation := format_generation
	phase = "formatting"
	format_info = session_disk.info.duplicate(true)
	format_cleanup = stopped
	shelf.enabled = false
	for button in [start_button, settings_button, editor_button, light_switch]: button.disabled = true
	world.set_play_enabled(false)
	session_disk.resume_button.disabled = true
	session_disk.end_button.disabled = true
	# No floppy moves: the session disk fades and the wipe runs on the CRT.
	create_tween().tween_property(session_disk, "modulate:a", 0.0, 0.18)
	_show_format_log()
	if generation != format_generation: return
	if phase == "formatting" and is_instance_valid(format_log):
		# Wait in the owning menu, so freeing an interrupted log cannot strand
		# the application coroutine on a signal from a deleted object.
		while generation == format_generation and is_instance_valid(format_log) and format_log.active and (not format_log.complete or format_log.value < 1.0 or format_log.ready_age < 0.65):
			await get_tree().process_frame
	if generation != format_generation: return
	finish_session_format()

func finish_session_format() -> void:
	# Also used by reset_launch: interruption never leaves a face or amber LED.
	format_generation += 1
	if is_instance_valid(format_log):
		format_log.stop()
		format_log.queue_free()
	format_log = null
	format_info.clear()
	format_cleanup = Callable()
	world.drive_format_active = false
	world.drive_log_active = false
	world.drive_activity = 0.0
	world.working = false
	world.disk.hide()
	set_session_info({})
	if normal_body != null: normal_body.show()
	if boot_body != null: boot_body.hide()
	for button in [settings_button, editor_button, light_switch]: button.disabled = false
	shelf.enabled = true
	phase = "idle"

func set_session_info(info: Dictionary) -> void:
	if info.is_empty():
		if is_instance_valid(session_disk):
			remove_child(session_disk)
			session_disk.queue_free()
		session_disk = null
		layout_home_terminals()
		return
	if not is_instance_valid(session_disk):
		session_disk = preload("res://scripts/app/SessionDisk.gd").new()
		session_disk.images = images
		session_disk.info = info
		session_disk.z_index = 40
		session_disk.resume_requested.connect(func():
			if phase == "idle": resume_requested.emit())
		session_disk.end_requested.connect(func():
			if phase == "idle": end_game_requested.emit())
		add_child(session_disk)
	session_disk.update_info(info)
	_layout()

func insert_session_disk() -> void:
	phase = "inserting"
	inserting_session = true
	shelf.enabled = false
	var source: Control = session_disk.disk
	var rect: Rect2 = source.cover_rect()
	source.hide_cover(true)
	session_disk.modulate.a = 0.0
	normal_body.show()
	boot_body.hide()
	await world.insert_deck(source.cover.texture, rect, 0.0, source.shell_color)
	inserted = true
	phase = "loading"


func _sync_visibility() -> void:
	var active := is_visible_in_tree()
	world_view.render_target_update_mode = SubViewport.UPDATE_ALWAYS if active else SubViewport.UPDATE_DISABLED
	monitor_view.render_target_update_mode = SubViewport.UPDATE_ALWAYS if active else SubViewport.UPDATE_DISABLED
	world.set_process(active)
	if not active: _clear_monitor_hover()

func _clear_monitor_hover() -> void:
	if monitor_hovered:
		monitor_view.notify_mouse_exited()
		monitor_hovered = false

func _unhandled_key_input(event: InputEvent) -> void:
	if home_dialog_open: return
	if phase != "idle" or not is_visible_in_tree(): return
	if event is InputEventKey and event.pressed:
		if event.keycode in [KEY_ENTER, KEY_KP_ENTER] and editor_progress < 0.01 and not start_button.disabled:
			start_button.pressed.emit()
			accept_event()
			return
		if event.keycode in [KEY_LEFT, KEY_RIGHT]:
			step_deck(1 if event.keycode == KEY_RIGHT else -1)
			accept_event()
			return
	if editor_progress < 0.01 and monitor_view.gui_get_focus_owner() != null:
		monitor_view.push_input(event, true)
		accept_event()
