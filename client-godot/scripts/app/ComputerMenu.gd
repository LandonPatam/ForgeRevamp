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
const ArtPalette = preload("res://scripts/app/ArtPalette.gd")
const World = preload("res://scripts/app/ComputerWorld.gd")
const Carousel = preload("res://scripts/app/DeckCarousel.gd")
const CabinetKey = preload("res://scripts/app/CabinetKey.gd")
const DECK_SIZE := Vector2i(2400, 488)
const DISPLAY_SIZE := Vector2i(768, 768)
## Full light/dark room fade; a reversal mid-fade takes only the remaining share.
const LIGHTING_SECONDS := 0.35
## Deck sources shown in the shared home/editor carousel.
const DECK_FILTERS := [["all", "ALL"], ["custom", "CUSTOM"], ["precon", "PRECONS"]]
const Console = preload("res://scripts/app/DeckConsole.gd")
## The photographed room under the computer; the page behind it matches at home.
const ROOM := Color("020203")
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
## The editor's carousel in the window, and the home one on the wide tube.
var shelf: Control
var deck_screen: Control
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
var party_terminal: Control
var friends_terminal: Control
var home_dialog_open := false
## Live pictures by screen name (World.SCREENS).
var screens: Dictionary = {}
var hovered_screen := ""
var held_screen := ""
var last_positions: Dictionary = {}
var cabinet_keys: Dictionary = {}
## Keys without a function just now stay dark and do not answer.
var dormant_keys: Dictionary = {}
## The side screen the lens has come closer to, and how far.
var near_screen := "Friends"
var nearness := 0.0
var near_motion: Tween

func _add_screen(title: String, extent: Vector2i) -> SubViewport:
	var picture := SubViewport.new()
	picture.size = extent
	picture.disable_3d = true
	picture.transparent_bg = true
	picture.gui_embed_subwindows = true
	picture.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(picture)
	screens[title] = picture
	if title == "Main": world.set_display(picture.get_texture())
	else: world.set_screen(title, picture.get_texture())
	return picture

func mount_terminal(panel: Control, title: String) -> void:
	_add_screen(title, panel.SCREEN).add_child(panel)
	panel.attention_changed.connect(func(): _approach(title if panel.menu_open() else ""))

## A menu on a side screen needs reading room: the lens comes closer until it closes.
func _approach(title: String) -> void:
	var target := 0.0
	if not title.is_empty():
		target = 1.0
		if title != near_screen:
			(friends_terminal if title == "Party" else party_terminal).close_menus()
			if nearness < 0.01: near_screen = title
	elif party_terminal.menu_open() or friends_terminal.menu_open(): return
	if near_motion != null: near_motion.kill()
	near_motion = create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)
	if target > 0.0 and title != near_screen:
		near_motion.tween_method(_set_nearness, nearness, 0.0, 0.22)
		near_motion.tween_callback(func(): near_screen = title)
		near_motion.tween_method(_set_nearness, 0.0, 1.0, 0.42)
	else: near_motion.tween_method(_set_nearness, nearness, target, 0.45 if target > 0.0 else 0.36)

func _set_nearness(value: float) -> void:
	nearness = value
	_layout()

func close_home_menus() -> void:
	if not is_instance_valid(party_terminal): return
	party_terminal.close_menus()
	friends_terminal.close_menus()

## A key of the photographed console, with this caption for now.
func cabinet_key(key: String, text: String, action: Callable, engraved := text) -> Button:
	var button := CabinetKey.new()
	button.name = key.capitalize() + "Key"
	button.world = world
	button.key = key
	button.text = text
	button.engraved = engraved.to_upper()
	button.z_index = 45
	button.pressed.connect(func(): if phase == "idle" and editor_progress < 0.01: action.call())
	add_child(button)
	cabinet_keys[key] = button
	_place_keys.call_deferred()
	return button

func set_key_dormant(key: String, dormant: bool) -> void:
	if dormant == dormant_keys.has(key): return
	if dormant: dormant_keys[key] = true
	else: dormant_keys.erase(key)
	_place_keys()

## A part of a side screen's picture (its pixels), in this control's coordinates.
func on_window(title: String, part: Rect2) -> Rect2:
	var extent := Vector2(screens[title].size)
	return world.screen_rect(title, Rect2(part.position / extent, part.size / extent))
var inserted := false
var header: Control
var editor_button: Button
var quit_button: Button
## The paused game on the monitor.
var session_disk: Control
## Seated players, bots included: one party light each.
var party_count := 1
var light_switch: Button
## The console wears the chosen deck's colors (ArtPalette) while its switch is up.
var theme_switch: Button
var deck_colors := true
var palettes: Dictionary = {}
var floor_below: ColorRect
## The editor below the cards, while its deck is still loading.
var editor_fade := 1.0:
	set(value):
		editor_fade = value
		if is_instance_valid(editor_surface): editor_surface.modulate.a = smoothstep(0.3, 0.85, editor_progress) * value
## The colors the console wears, kept for the next startup screen.
var worn_theme: Dictionary = {}
var theme_candidate := ""
var theme_rest := 0.0
var knob_tag: Label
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
	# The dark floor goes on below the photograph, so no edge shows as it scrolls away.
	floor_below = ColorRect.new()
	floor_below.color = Color("030102")
	floor_below.mouse_filter = Control.MOUSE_FILTER_IGNORE
	floor_below.hide()
	container.add_child(floor_below)
	world_view = SubViewport.new()
	world_view.own_world_3d = true
	# Two samples keep Retina edges smooth without the four-sample render cost.
	world_view.msaa_3d = Viewport.MSAA_2X
	world_view.handle_input_locally = false
	container.add_child(world_view)
	world = World.new()
	world_view.add_child(world)
	monitor_view = _add_screen("Main", DISPLAY_SIZE)
	monitor_root = PanelContainer.new()
	monitor_root.size = DISPLAY_SIZE
	monitor_root.theme = _screen_theme()
	monitor_root.add_theme_stylebox_override("panel", StyleBoxEmpty.new())
	monitor_view.add_child(monitor_root)
	monitor_body = VBoxContainer.new()
	monitor_body.add_theme_constant_override("separation", 13)
	monitor_root.add_child(monitor_body)
	start_button = Button.new()
	start_button.name = "PlayButton"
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
	theme_switch = Button.new()
	theme_switch.name = "DeckColorsSwitch"
	theme_switch.accessibility_name = "Deck colors"
	theme_switch.focus_mode = Control.FOCUS_NONE
	theme_switch.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	theme_switch.z_index = 45
	for state in ["normal", "hover", "pressed", "disabled", "focus"]: theme_switch.add_theme_stylebox_override(state, StyleBoxEmpty.new())
	theme_switch.pressed.connect(func():
		if phase != "idle": return
		set_deck_colors(not deck_colors)
		_name_theme_switch()
		_save_appearance())
	theme_switch.mouse_entered.connect(_name_theme_switch)
	theme_switch.mouse_exited.connect(func(): knob_tag.hide())
	add_child(theme_switch)
	for option in DECK_FILTERS: cabinet_key(option[0], option[1], set_deck_filter.bind(option[0]))
	cabinet_key("previous", "", func(): step_deck(-1)).tooltip_text = "Previous deck"
	cabinet_key("next", "", func(): step_deck(1)).tooltip_text = "Next deck"
	cabinet_key("edit", "EDIT", func(): editor_requested.emit()).tooltip_text = "Open the deck editor"
	knob_tag = Label.new()
	knob_tag.mouse_filter = Control.MOUSE_FILTER_IGNORE
	knob_tag.z_index = 46
	knob_tag.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	knob_tag.add_theme_stylebox_override("normal", P.box(Color("1c070c"), Color("c9803f"), 3, 6))
	knob_tag.add_theme_color_override("font_color", Color("fff0cf"))
	knob_tag.hide()
	add_child(knob_tag)
	header = Control.new()
	header.mouse_filter = Control.MOUSE_FILTER_IGNORE
	header.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(header)
	var frame := preload("res://scripts/app/MenuFrame.gd").new()
	menu_frame = frame
	frame.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	header.add_child(frame)
	editor_button = _outside_button("MAIN MENU", func(): home_requested.emit())
	header.add_child(editor_button)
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
	shelf = Carousel.new()
	shelf.images = images
	shelf.minimum_disk_height = 140
	shelf.configure_editor(true)
	shelf.deck_selected.connect(func(index):
		if phase == "idle": deck_selected.emit(index))
	shelf.new_deck_requested.connect(func():
		if phase == "idle" and is_instance_valid(editor_surface): editor_surface.create_from_carousel())
	add_child(shelf)
	deck_screen = Carousel.new()
	deck_screen.on_glass = true
	deck_screen.images = images
	deck_screen.theme = theme.duplicate()
	deck_screen.theme.default_font = preload("res://scripts/app/PixelFont.gd").font()
	deck_screen.size = DECK_SIZE
	deck_screen.deck_selected.connect(func(index):
		if phase == "idle": deck_selected.emit(index))
	deck_screen.menu_requested.connect(func(id): shelf.open_color_menu(id))
	shelf.color_changed.connect(deck_screen.refresh_colors)
	_add_screen("Deck", DECK_SIZE).add_child(deck_screen)
	# GUI picking follows sibling order, not z_index. Keep the physical keys
	# after the enlarged carousel so its empty upper margin cannot eat clicks.
	move_child(shelf, start_button.get_index())
	resized.connect(_layout)
	world_view.size_changed.connect(_position_play_button)
	gui_input.connect(_monitor_input)
	visibility_changed.connect(_sync_visibility)
	mouse_exited.connect(_clear_monitor_hover)
	header.mouse_entered.connect(_clear_monitor_hover)
	shelf.mouse_entered.connect(_clear_monitor_hover)
	var appearance := ConfigFile.new()
	if appearance.load(APPEARANCE_PATH) == OK:
		dark_mode = bool(appearance.get_value("room", "dark_mode", false))
		set_deck_colors(bool(appearance.get_value("room", "deck_colors", true)), false)
		worn_theme = last_theme()
		world.set_theme(worn_theme, false)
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

static func last_theme() -> Dictionary:
	var appearance := ConfigFile.new()
	if appearance.load(APPEARANCE_PATH) != OK or not bool(appearance.get_value("room", "deck_colors", true)): return {}
	var pair: Variant = appearance.get_value("room", "theme", {})
	return pair if pair is Dictionary and pair.get("primary") is Vector2 and pair.get("secondary") is Vector2 else {}

func _save_appearance() -> void:
	var appearance := ConfigFile.new()
	appearance.set_value("room", "dark_mode", dark_mode)
	appearance.set_value("room", "deck_colors", deck_colors)
	appearance.set_value("room", "theme", worn_theme)
	appearance.set_value("library", "filter", saved_deck_filter)
	appearance.save(APPEARANCE_PATH)

func _light_editor(value: float) -> void:
	editor_darkness = value
	_apply_darkness(lerpf(1.0, editor_darkness, editor_progress))

func _apply_darkness(value: float) -> void:
	darkness = value
	room_backdrop.color = ROOM.lerp(Color("d9dfe2").lerp(Color("111719"), editor_darkness), smoothstep(0.1, 0.8, editor_progress))
	light_switch.darkness = value
	menu_frame.darkness = value
	# The outline belongs to the editor; at home the console stands free.
	menu_frame.modulate.a = smoothstep(0.5, 1.0, editor_progress)
	if shelf != null: shelf.darkness = value
	# At home the header is dark enamel with the keys' ivory lettering.
	var home := 1.0 - smoothstep(0.0, 0.7, editor_progress)
	for button in [editor_button, quit_button]:
		button.add_theme_color_override("font_color", Color("334d58").lerp(Color("b8cecb"), value).lerp(Color("d8bc98"), home))
		for state in ["hover", "pressed"]: button.add_theme_color_override("font_%s_color" % state, Color("203d48").lerp(Color("e2f2ef"), value).lerp(Color("ffe6bd"), home))
		button.add_theme_stylebox_override("normal", P.box(Color("e4e9ea").lerp(Color("3a4447"), value).lerp(Color("17110f"), home), Color("b4c1c7").lerp(Color("63787a"), value).lerp(Color("4a3b33"), home), 3, 6))
		button.add_theme_stylebox_override("hover", P.box(Color("f2f5f5").lerp(Color("4c5c5e"), value).lerp(Color("2a1f1a"), home), Color("648b8a").lerp(Color("85aaa6"), value).lerp(Color("a9825c"), home), 3, 6))
		button.add_theme_stylebox_override("pressed", P.box(Color("d2dfe0").lerp(Color("2d393c"), value).lerp(Color("0f0a09"), home), Color("648b8a").lerp(Color("85aaa6"), value).lerp(Color("a9825c"), home), 3, 6))
	_style_filters()

func _style_filters() -> void:
	world.source_row = DECK_FILTERS.map(func(option): return option[0]).find(deck_filter)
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
	if is_instance_valid(console):
		console.set_search(search_query, search_focused, decks.size())
		console.set_place(decks.map(func(deck): return deck.id).find(selected_id), decks.size())

## Home-screen typing goes to the search bar. Handled before GUI focus so a
## space or letter never presses a header button that kept focus after a click.
func _input(event: InputEvent) -> void:
	if home_dialog_open: return
	if not event is InputEventKey or not is_visible_in_tree(): return
	# A menu open on a side screen has the keyboard.
	for panel in [party_terminal, friends_terminal]:
		if not is_instance_valid(panel) or not panel.menu_open(): continue
		if event.pressed and event.keycode == KEY_ESCAPE: panel.close_menus()
		else: panel.get_viewport().push_input(event, true)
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

func _screen_theme() -> Theme:
	var result := Theme.new()
	result.default_font = preload("res://scripts/app/PixelFont.gd").font()
	result.default_font_size = 32
	result.set_color("font_color", "Label", Console.INK)
	result.set_color("font_shadow_color", "Label", Color.TRANSPARENT)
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
	normal_body.visibility_changed.connect(_sync_session)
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
	_sync_session()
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
	deck_screen.set_decks(decks, active_id)
	tiles = deck_screen.tiles
	_update_search_display()
	_layout()

func select_id(id: String) -> void:
	selected_id = id
	shelf.select_id(id)
	deck_screen.select_id(id)
	_update_search_display()

func set_decks_enabled(value: bool) -> void:
	shelf.enabled = value
	deck_screen.enabled = value

func _layout() -> void:
	if shelf == null: return
	# Size the surrounding controls for the actual viewport, including Retina
	# windows, while leaving the physical computer and CRT projection alone.
	var large := ui_scale - 1.0
	var margin := lerpf(34.0, 48.0, large)
	var top := 13.0 * ui_scale - 64.0 * ui_scale * nearness
	var compact := size.x < lerpf(900.0, lerpf(1600.0, 1800.0, editor_progress), large)
	for button in [editor_button, quit_button] + filter_buttons.values():
		button.add_theme_font_size_override("font_size", roundi(13 * ui_scale))
	editor_button.size = Vector2(148, 26) * ui_scale
	editor_button.position = Vector2((size.x - editor_button.size.x) * 0.5, top)
	# At home the deck unit's EDIT key opens the editor; this only leads back.
	editor_button.modulate.a = smoothstep(0.5, 1.0, editor_progress)
	editor_button.visible = editor_progress > 0.5
	quit_button.size = Vector2(90, 26) * ui_scale
	quit_button.position = Vector2(size.x - quit_button.size.x - margin, top)
	light_switch.size = Vector2(104, 34) * ui_scale
	light_switch.position = Vector2(quit_button.position.x - light_switch.size.x - 16 * ui_scale, top - 4 * ui_scale)
	light_switch.modulate.a = smoothstep(0.5, 1.0, editor_progress)
	light_switch.visible = editor_progress > 0.5
	light_switch.queue_redraw()
	var filter_x := margin
	for option in DECK_FILTERS:
		var filter_button: Button = filter_buttons[option[0]]
		filter_button.size = Vector2(52 if option[0] == "all" else 82, 26) * ui_scale
		filter_button.position = Vector2(filter_x, top + (36 * ui_scale if compact else 0.0))
		# At home these are the console's own keys.
		filter_button.modulate.a = smoothstep(0.5, 1.0, editor_progress)
		filter_button.visible = editor_progress > 0.5
		filter_x += filter_button.size.x + 4 * ui_scale
	menu_frame.align_header(([editor_button, quit_button, light_switch] + filter_buttons.values()).filter(func(control): return control.visible), editor_button.get_rect().get_center().y)
	var editor_height := clampf(size.y * lerpf(0.36, 0.30, clampf(large, 0.0, 1.0)), 200, 400 * ui_scale)
	var travel := size.y * 0.72 * editor_progress
	world_container.position.y = -travel
	floor_below.visible = travel > 0.0
	floor_below.position = Vector2(0, size.y)
	floor_below.size = size
	world_container.modulate.a = 1.0 - smoothstep(0.15, 0.75, editor_progress)
	if size.y > 0.0: world.set_home_view(_home_view())
	var room_light := lerpf(1.0, editor_darkness, editor_progress)
	if editor_progress > 0.0 or not is_equal_approx(room_light, darkness): _apply_darkness(room_light)
	shelf.visible = editor_progress > 0.01
	shelf.maximum_disk_height = 320 * ui_scale
	shelf.size = Vector2(size.x, editor_height)
	_carry_card(travel)
	if is_instance_valid(editor_surface):
		editor_surface.set_workspace_top(70 + editor_height + 6)
		editor_surface.modulate.a = smoothstep(0.3, 0.85, editor_progress) * editor_fade
	_position_play_button.call_deferred()

## Between home and editor the window's row starts exactly over the tube's chosen card
## and rises to the top while it grows, so one card makes the whole trip.
func _carry_card(travel: float) -> void:
	shelf.arrival = editor_progress
	deck_screen.handed = editor_progress > 0.10
	shelf.scale = Vector2.ONE
	shelf.position = Vector2(0, 70)
	if editor_progress >= 1.0 or size.y <= 0.0: return
	var tall: float = deck_screen.disk_height()
	var card: Vector2 = Vector2(tall * Carousel.Cartridge.COVER.aspect(), tall) / deck_screen.size
	var start: Rect2 = world.screen_rect("Deck", Rect2(Vector2(0.5, 0.432) - card * 0.5, card))
	start.position.y -= travel
	var along := smoothstep(0.0, 1.0, editor_progress)
	var grown: float = lerpf(start.size.y / shelf.disk_height(), 1.0, along)
	shelf.scale = Vector2.ONE * grown
	shelf.position = start.get_center().lerp(Vector2(size.x * 0.5, 70 + shelf.size.y * 0.5), along) - shelf.size * 0.5 * grown

## Where the photographed console stands at home: under the header, filling the window.
func computer_rect() -> Rect2:
	var top := 50.0 * ui_scale
	var room := Vector2(size.x - 40.0, size.y - top - 14.0)
	var width := minf(room.x, room.y * World.DEVICE.size.aspect())
	var fitted := Vector2(width, width / World.DEVICE.size.aspect())
	return Rect2(Vector2((size.x - fitted.x) * 0.5, top + (room.y - fitted.y) * 0.5), fitted)

func _home_view() -> Rect2:
	var computer := computer_rect()
	var pixels := World.DEVICE.size.x / computer.size.x
	var whole := Rect2(World.DEVICE.position - computer.position * pixels, size * pixels)
	if nearness <= 0.0: return whole
	# The side monitor with its keys, as large as the window's shape allows.
	var unit := Rect2(334, 330, 398, 410) if near_screen == "Party" else Rect2(1828, 232, 398, 402)
	var scale_up := maxf(unit.size.x / (size.x * 0.86), unit.size.y / (size.y * 0.90))
	var near := Rect2(unit.get_center() - size * scale_up * 0.5, size * scale_up)
	return Rect2(whole.position.lerp(near.position, nearness), whole.size.lerp(near.size, nearness))

## The photograph cannot carry new lettering, so the knob names itself on hover.
func _name_knob(knob: Button, title: String) -> void:
	knob_tag.visible = phase == "idle"
	if not knob_tag.visible: return
	knob_tag.text = title
	knob_tag.add_theme_font_size_override("font_size", roundi(12 * ui_scale))
	knob_tag.reset_size()
	knob_tag.position = Vector2(knob.position.x + (knob.size.x - knob_tag.size.x) * 0.5, knob.position.y - knob_tag.size.y - 4 * ui_scale)

func _name_theme_switch() -> void: _name_knob(theme_switch, "DECK COLORS " + ("ON" if deck_colors else "OFF"))

func set_deck_colors(on: bool, animated := true) -> void:
	deck_colors = on
	world.set_theme_switch(on, animated)
	theme_candidate = ""
	if not on: world.set_theme({}, animated)

## Waits until the carousel rests on a deck, so browsing does not flash through them.
func _follow_deck_colors(delta: float) -> void:
	if not deck_colors or phase != "idle" or editor_progress > 0.01: return
	var index: int = deck_screen.selected_index
	if index >= deck_screen.tiles.size() or absf(deck_screen.cursor - deck_screen.target) > 0.05 or deck_screen.dragging: return
	var tile: Control = deck_screen.tiles[index]
	var id := "%s/%s" % [tile.deck.get("id", ""), tile.deck.get("cover", {}).get("key", "")]
	if id != theme_candidate:
		theme_candidate = id
		theme_rest = 0.0
	if theme_rest < 0.0: return
	theme_rest += delta
	# Artwork still loading gets a moment before the console's own colors return.
	if theme_rest < (0.18 if tile.artwork != null else 2.5): return
	if tile.artwork != null:
		if not palettes.has(id): palettes[id] = ArtPalette.of(tile.artwork.get_image())
		theme_rest = -1.0
	world.set_theme(palettes.get(id, {}))
	if worn_theme == palettes.get(id, {}): return
	worn_theme = palettes.get(id, {})
	_save_appearance()

func step_deck(direction: int) -> void:
	var shown: Control = shelf if editor_progress > 0.5 else deck_screen
	if shown.enabled and decks.size() > 1: shown.step(direction)

func _hide_knobs() -> void:
	knob_tag.hide()
	for button in [start_button, theme_switch] + cabinet_keys.values(): button.hide()

func _position_play_button() -> void:
	if start_button == null or phase != "idle": return
	_place_keys()

func _place_keys() -> void:
	var shown := phase == "idle" and editor_progress < 0.01
	for placed in [[start_button, world.PLAY_KEY], [theme_switch, world.THEME_SWITCH]]:
		var bounds: Rect2 = world.photo_rect(placed[1])
		placed[0].visible = shown
		placed[0].position = bounds.position
		placed[0].size = bounds.size
	for key in cabinet_keys:
		var button: Button = cabinet_keys[key]
		var bounds: Rect2 = world.key_rect(key)
		button.visible = shown and not dormant_keys.has(key)
		button.position = bounds.position
		button.size = bounds.size

func zoom_into_settings(texture: Texture2D) -> void:
	phase = "settings_transition"
	set_decks_enabled(false)
	_hide_knobs()
	_clear_monitor_hover()
	normal_body.show()
	boot_body.hide()
	var fade := create_tween().set_parallel(true)
	fade.tween_property(header, "modulate:a", 0.0, 0.2)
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
	var chosen := selected_id
	if enabled: shelf.select_id(chosen)
	elif shelf.decks.is_empty() or shelf.decks[shelf.selected_index].get("create", false): shelf.select_id(chosen)
	deck_screen.select_id(chosen)
	for row in [deck_screen, shelf]: row.settle()
	set_decks_enabled(false)
	for control in [knob_tag, start_button, theme_switch]: control.hide()
	for key in cabinet_keys: cabinet_keys[key].visible = not dormant_keys.has(key)
	if editor_animation != null: editor_animation.kill()
	editor_animation = create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)
	editor_animation.tween_method(func(value):
		editor_progress = value
		_layout(), editor_progress, 1.0 if enabled else 0.0, 0.80)
	await editor_animation.finished
	deck_screen.enabled = true
	shelf.enabled = not (enabled and is_instance_valid(editor_surface) and editor_surface.busy)
	phase = "idle"
	_position_play_button()

## Every tube is bent glass: find the one under the pointer and pass the event on
## in its picture's own pixels. A drag stays with the screen it began on.
func _monitor_input(event: InputEvent) -> void:
	if phase != "idle" or editor_progress > 0.01 or not (event is InputEventMouse or event is InputEventGesture): return
	var title := held_screen
	var uv := Vector2(-1, -1)
	if not title.is_empty(): uv = world.screen_uv(event.position, title, true)
	else:
		for candidate in screens:
			uv = world.screen_uv(event.position, candidate)
			if uv.x >= 0.0:
				title = candidate
				break
	_hover_screen(title)
	if title.is_empty():
		mouse_default_cursor_shape = Control.CURSOR_ARROW
		if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT: close_home_menus()
		return
	var picture: SubViewport = screens[title]
	var forwarded: InputEvent = event.duplicate()
	forwarded.position = uv * Vector2(picture.size)
	if forwarded is InputEventMouse: forwarded.global_position = forwarded.position
	if forwarded is InputEventMouseMotion: forwarded.relative = forwarded.position - last_positions.get(title, forwarded.position)
	if forwarded is InputEventMouseButton and forwarded.button_index == MOUSE_BUTTON_LEFT:
		held_screen = title if forwarded.pressed else ""
		if forwarded.pressed and title in ["Main", "Deck"]: close_home_menus()
		if forwarded.pressed and title == "Main" and is_instance_valid(console) and console.is_visible_in_tree():
			var local: Vector2 = console.get_global_transform().affine_inverse() * forwarded.position
			set_search_focused(console.SEARCH_RECT.has_point(local * console.DESIGN_SIZE / console.size))
	last_positions[title] = forwarded.position
	picture.push_input(forwarded, true)
	var under := picture.gui_get_hovered_control()
	mouse_default_cursor_shape = under.mouse_default_cursor_shape if under != null else Control.CURSOR_ARROW
	accept_event()

func _hover_screen(title: String) -> void:
	if title == hovered_screen: return
	if not hovered_screen.is_empty(): screens[hovered_screen].notify_mouse_exited()
	hovered_screen = title
	if not title.is_empty(): screens[title].notify_mouse_entered()

func begin_launch(deck: Dictionary, setup: Dictionary) -> void:
	if phase != "idle": return
	boot_deck = deck.duplicate(true)
	boot_setup = setup.duplicate(true)
	boot_engine_ready = false
	phase = "pressing"
	set_decks_enabled(false)
	_clear_monitor_hover()
	inserted = false
	normal_body.show()
	boot_body.hide()
	await world.wait_for_play_feedback()
	if phase != "pressing": return
	phase = "loading"
	inserted = true
	world.set_surge(true)
	_show_boot_log(false)
	deck_inserted.emit()

func zoom_into_game(texture: Texture2D) -> void:
	phase = "completing_load"
	set_decks_enabled(false)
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
	await world.zoom_into(texture, size)
	phase = "playing"

func reset_launch() -> void:
	if phase == "formatting": finish_session_format()
	if is_instance_valid(boot_log): boot_log.stop()
	phase = "idle"
	set_decks_enabled(true)
	inserted = false
	world.reset_view()
	world.set_surge(false)
	world.set_display(monitor_view.get_texture())
	header.modulate.a = 1.0
	if normal_body != null: normal_body.show()
	if boot_body != null: boot_body.hide()
	_sync_session()

func prepare_startup_pullback(texture: Texture2D) -> void:
	phase = "startup_pullback"
	set_decks_enabled(false)
	start_button.disabled = true
	world.set_play_enabled(false)
	header.modulate.a = 0.0
	world.prepare_zoom_out(texture, size)

func pullback_startup(texture: Texture2D) -> void:
	startup_pullback_started.emit()
	var reveal := create_tween().set_parallel(true)
	reveal.tween_property(header, "modulate:a", 1.0, 0.5).set_delay(0.9)
	await world.zoom_out(texture, size, 1.65)
	phase = "startup_console"
	await world.change_channel(monitor_view.get_texture())
	phase = "idle"
	set_decks_enabled(true)

func return_to_carousel(texture: Texture2D, resume_info: Dictionary = {}, erasing: bool = false) -> void:
	phase = "returning"
	set_decks_enabled(false)
	start_button.disabled = true
	world.set_play_enabled(false)
	show()
	if not resume_info.is_empty():
		set_session_info(resume_info)
	world.set_surge(false)
	await world.zoom_out(texture, size)
	deck_screen.cursor = deck_screen.target
	var fade := create_tween().set_parallel(true)
	fade.tween_property(header, "modulate:a", 1.0, 0.25)
	if erasing:
		await world.change_channel(monitor_view.get_texture())
		return
	if normal_body != null: normal_body.show()
	if boot_body != null: boot_body.hide()
	phase = "channel_change"
	await world.change_channel(monitor_view.get_texture())
	phase = "idle"
	_sync_session()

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
	set_decks_enabled(false)
	for button in [start_button, editor_button, cabinet_keys.edit, light_switch]: button.disabled = true
	world.set_play_enabled(false)
	session_disk.set_locked(true)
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
	set_session_info({})
	if normal_body != null: normal_body.show()
	if boot_body != null: boot_body.hide()
	for button in [editor_button, cabinet_keys.edit, light_switch]: button.disabled = false
	set_decks_enabled(true)
	phase = "idle"

func set_session_info(info: Dictionary) -> void:
	if info.is_empty():
		if is_instance_valid(session_disk):
			session_disk.get_parent().remove_child(session_disk)
			session_disk.queue_free()
		session_disk = null
	elif is_instance_valid(session_disk): session_disk.update_info(info)
	else:
		session_disk = preload("res://scripts/app/SessionDisk.gd").new()
		session_disk.info = info
		session_disk.resume_requested.connect(_resume_parked)
		session_disk.end_requested.connect(func():
			if phase == "idle": end_game_requested.emit())
		monitor_root.add_child(session_disk)
	_sync_session()

func _resume_parked() -> void:
	if phase == "idle" and is_instance_valid(session_disk): resume_requested.emit()

## The paused screen shows wherever the console would.
func _sync_session() -> void:
	var held := is_instance_valid(session_disk)
	if is_instance_valid(console): console.paused = held
	if held: session_disk.visible = normal_body != null and normal_body.visible
	if phase == "idle": _position_play_button.call_deferred()

## The seat lights count the party; the heartbeat bar fills while a table loads.
func _process(delta: float) -> void:
	_follow_deck_colors(delta)
	var loading: bool = is_instance_valid(boot_log) and boot_log.active
	world.lamps_lit = float(party_count)
	deck_screen.spotlight = world.deck_dim
	if is_instance_valid(console): world.show_deck(float(console.stats.get("average", 0.0)), console.stats.get("curve", []))
	if is_instance_valid(friends_terminal): world.show_friends(friends_terminal.online_friends)
	world.heart_load = boot_log.value if loading else -1.0
	# A moving lens takes the keys' own lettering along.
	if phase == "editor_transition" or phase != "idle" and not world.at_home():
		for key in cabinet_keys:
			var bounds: Rect2 = world.key_rect(key)
			cabinet_keys[key].position = bounds.position + Vector2(0, world_container.position.y)
			cabinet_keys[key].size = bounds.size
	for key in cabinet_keys:
		cabinet_keys[key].sync(not cabinet_keys[key].disabled and not dormant_keys.has(key))
		cabinet_keys[key].self_modulate.a = (1.0 - 0.86 * world.drained) * world_container.modulate.a

## Resuming reads the waiting game back in, on the monitor.
func insert_session_disk() -> void:
	set_decks_enabled(false)
	_hide_knobs()
	inserted = true
	phase = "loading"
	_show_boot_log(true)

func _sync_visibility() -> void:
	var active := is_visible_in_tree()
	world_view.render_target_update_mode = SubViewport.UPDATE_ALWAYS if active else SubViewport.UPDATE_DISABLED
	for picture in screens.values(): picture.render_target_update_mode = SubViewport.UPDATE_ALWAYS if active else SubViewport.UPDATE_DISABLED
	world.set_process(active)
	if not active: _clear_monitor_hover()

func _clear_monitor_hover() -> void: _hover_screen("")

func _unhandled_key_input(event: InputEvent) -> void:
	if home_dialog_open: return
	if phase != "idle" or not is_visible_in_tree(): return
	if event is InputEventKey and event.pressed:
		if event.keycode in [KEY_ENTER, KEY_KP_ENTER] and editor_progress < 0.01 and is_instance_valid(session_disk):
			_resume_parked()
			accept_event()
			return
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
