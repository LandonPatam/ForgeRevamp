extends Control
const P = preload("res://scripts/ui/Palette.gd")
const Backdrop = preload("res://scripts/ui/TableBackdrop.gd")
const Api = preload("res://scripts/library/LibraryClient.gd")
const Images = preload("res://scripts/library/LibraryImages.gd")
const Tile = preload("res://scripts/library/LibraryCard.gd")
const Computer = preload("res://scripts/app/ComputerMenu.gd")
const Startup = preload("res://scripts/app/StartupScreen.gd")
const Bundled = preload("res://scripts/app/BundledService.gd")
const EditorScene = preload("res://scenes/DeckCollection.tscn")
const ScaledSurface = preload("res://scripts/app/ScaledSurface.gd")
var editor_surface: SubViewportContainer
var game_surface: SubViewportContainer
var api: Node
var images: Node
var client_owner := ""
var launch_key := ""
var session := ""
var match_pid := 0
var view := "menu"
var online := false
var busy := false
var decks: Array = []
var selected_id := ""
var selected_deck: Dictionary = {}
var requests: Dictionary = {}
var deck_request := -1
var status_pending := false
var content: Control
var status_label: Label
var start_button: Button
var confirm: Control
var save_prompt: Control
var save_button: Button
var disk_lookup := false
var last_disk_error := ""
var editor: Control
var game: Control
var status_timer: Timer
var checks: RefCounted
var quit_after_stop := false
var ending_session := false
var end_cleanup_done := false
var end_visual_done := false
var status_message := ""
var startup_file := ""
var bundled: RefCounted # the service started by an exported build; null in development
var startup_done := false
var startup_finishing := false
var open_editor_after_load := false
var startup_timer: Timer
var startup_progress: Control
var computer: Control
var pending_game_url := ""
var transition_viewport: SubViewport
var parked := false
var match_deck: Dictionary = {}
var parked_poll := 0.0
var match_keys: Dictionary = {}
var artwork_session := ""
var last_editor_setup_ms := 0.0
var match_preferences: Dictionary = {}
var bot_deck_catalog: Dictionary = {}
var match_settings: Control
var settings_viewport: SubViewport
var settings_surface: SubViewportContainer
var net: Node
var social: Node
var party_host_button: Button
var party_join_button: Button
var party_invite_button: Button
var home_friends_button: Button
var home_party_ready := false
var last_social_input := 0
## Friends to invite once this host's lobby has an address to give them.
var party_queue: Array = []
var party_invited := false
## The friend whose invitation is being joined.
var party_inviter := ""
var invite_toast: Label
var bot_picker: Control
var bot_catalog_request := -1
## This game is someone else's: its engine runs on the host, so this app starts and stops nothing.
var remote_game := false
var remote_token := ""
var remote_store = preload("res://scripts/app/RemoteSession.gd").new()
var remote_resume: Dictionary = {}
var remote_end_pending := ""
## Hosting a table with joined players: ending it ends it for them too.
var online_table := false

func _process(delta: float) -> void:
	if is_instance_valid(computer) and is_instance_valid(computer.party_terminal):
		var terminals_visible: bool = not busy and computer.phase == "idle" and view in ["menu", "commander"]
		# The monitors stay lit through launches and returns; only their menus close.
		if is_instance_valid(bot_picker) and not terminals_visible: bot_picker.close()
		if not terminals_visible:
			computer.party_terminal.set_join_open(false)
			computer.friends_terminal.set_friends_open(false)
		computer.home_dialog_open = (is_instance_valid(confirm) and confirm.visible) or is_instance_valid(bot_picker)
	if social != null and not social.me.is_empty():
		var activity := "Menu"
		if Time.get_ticks_msec() - last_social_input > 300000: activity = "Away"
		elif game != null and not parked: activity = "In a game"
		elif view == "editor": activity = "Editing a deck"
		elif net.is_hosting(): activity = "Hosting"
		elif net.is_joined(): activity = "In a lobby"
		social.set_activity(activity)
	if ending_session:
		# Reconcile a slow/lost stop acknowledgment without recreating its disk
		# or replaying Stop. The menu remains usable after the visual timeout.
		parked_poll += delta
		if end_visual_done and parked_poll > 1.0:
			parked_poll = 0.0
			if online: _poll_match()
		return
	if game == null or not parked: return
	# The hidden scene cannot receive input; its existing connection still pumps.
	game.adapter.poll(delta)
	parked_poll += delta
	if parked_poll > 1.0:
		parked_poll = 0.0
		if not busy: computer.set_session_info(_session_info())
		if online and not busy: _poll_match()

func _session_info() -> Dictionary:
	if game == null: return remote_resume.get("info", {}).duplicate(true)
	var state: Dictionary = game.snapshot
	return {"session": session, "name": match_deck.get("name", "Commander"), "turn": state.get("game", {}).get("turn", 1), "phase": state.get("game", {}).get("phase", ""), "life": state.players[0].life if not state.get("players", []).is_empty() else 40, "decision": state.get("prompt", {}).get("message", "Resume the same live game")}

func _ready() -> void:
	# Keep the existing explicit match, mock and visual-test entry points working.
	for arg in OS.get_cmdline_user_args():
		if arg in ["--smoke", "--live-check", "--mock"] or arg.begins_with("--live=") or arg.begins_with("--visual-checks=") or arg.begins_with("--capture="):
			get_tree().change_scene_to_file.call_deferred("res://scenes/Main.tscn")
			return
	if "--app-check" in OS.get_cmdline_user_args():
		for arg in OS.get_cmdline_user_args():
			if arg.begins_with("--library-fixture="): remote_store.path = arg.trim_prefix("--library-fixture=").path_join("online-session.cfg")
	_restore_remote_session()
	theme = P.popup_theme()
	theme.default_font = P.make_theme().default_font
	client_owner = Crypto.new().generate_random_bytes(16).hex_encode()
	match_preferences = preload("res://scripts/app/MatchPreferences.gd").read()
	var backdrop := Backdrop.new()
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(backdrop)
	content = Control.new()
	content.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(content)
	api = Api.new()
	images = Images.new()
	images.api = api
	var library_url_given := false
	var service_port := 7778
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--library-url="):
			api.url = arg.trim_prefix("--library-url=")
			library_url_given = true
		if arg.begins_with("--service-port="): service_port = int(arg.trim_prefix("--service-port="))
		if arg in ["--app-check", "--ui-scale-check"]: images.network_enabled = false
		if arg.begins_with("--startup-status="): startup_file = arg.trim_prefix("--startup-status=")
		if arg == "--open-decks": open_editor_after_load = true
	if not library_url_given and Bundled.available():
		bundled = Bundled.new()
		api.url = "ws://127.0.0.1:%d/ws" % service_port
		if bundled.start(service_port): startup_file = bundled.status_file
	api.connected.connect(func():
		online = true
		_request("list")
		if not launch_key.is_empty(): _poll_match()
		_update_status())
	api.disconnected.connect(func():
		online = false
		status_pending = false
		net.library_lost()
		_update_status())
	api.response.connect(_response)
	api.failed.connect(_failed)
	add_child(api)
	add_child(images)
	net = preload("res://scripts/app/OnlineSession.gd").new()
	net.api = api
	net.changed.connect(_net_changed)
	net.notice.connect(func(text): status_message = text; _update_status())
	net.match_started.connect(_begin_remote_match)
	add_child(net)
	social = preload("res://scripts/app/SocialSession.gd").new()
	if "--app-check" in OS.get_cmdline_user_args() or "--ui-scale-check" in OS.get_cmdline_user_args():
		social.path = remote_store.path + ".social-test"
	add_child(social)
	social.changed.connect(_update_home_terminals)
	social.party_pressed.connect(_party_action)
	social.invited_by.connect(_party_invitation)
	last_social_input = Time.get_ticks_msec()
	status_timer = Timer.new()
	status_timer.wait_time = 0.6
	status_timer.timeout.connect(_poll_match)
	add_child(status_timer)
	get_tree().auto_accept_quit = false
	get_window().close_requested.connect(_request_quit)
	_show_startup()
	if bundled != null and not bundled.error.is_empty(): _startup_error(bundled.error)
	startup_timer = Timer.new()
	startup_timer.wait_time = 0.25
	startup_timer.timeout.connect(_poll_startup)
	add_child(startup_timer)
	startup_timer.start()
	_poll_startup()
	for arg in OS.get_cmdline_user_args():
		if arg == "--app-check":
			checks = load("res://tests/ApplicationIntegration.gd").new()
			checks.run.call_deferred(self)
	if "--ui-scale-check" in OS.get_cmdline_user_args():
		checks = load("res://tests/UIScaleIntegration.gd").new()
		checks.run.call_deferred(self)

func _show_startup() -> void:
	view = "loading"
	startup_progress = Startup.new()
	content.add_child(startup_progress)
	startup_progress.quit_requested.connect(_request_quit)

func _poll_startup() -> void:
	if startup_done or startup_finishing: return
	if not startup_file.is_empty() and FileAccess.file_exists(startup_file):
		var status = JSON.parse_string(FileAccess.get_file_as_string(startup_file))
		if status is Dictionary:
			startup_progress.present(status.get("title", "Starting Forge"), status.get("detail", "Preparing the game library."), status.get("stage", "starting"))
			if status.get("stage", "") == "failed":
				startup_timer.stop()
				return
	if bundled != null and not online and not bundled.running():
		_startup_error("The Forge service stopped before it was ready. Its log is at " + bundled.log_path())
		return
	if online: startup_progress.present("Reading saved Commander decks", "Client connection established. Reading the deck library.", "online")

func _finish_startup() -> void:
	if startup_finishing: return
	startup_finishing = true
	startup_timer.stop()
	var verified: bool = await startup_progress.complete()
	if not verified or not online:
		startup_finishing = false
		_startup_error("The Forge connection was lost during startup. Relaunch to reconnect.")
		return
	# Build the menu behind the still-visible verification screen, then move that
	# same animated screen into the monitor without exposing an unrendered frame.
	_prepare_menu()
	content.move_child(computer, 0)
	view = "startup_transition"
	busy = true
	var cover := TextureRect.new()
	cover.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	cover.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	cover.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if DisplayServer.get_name() != "headless":
		cover.texture = ImageTexture.create_from_image(get_viewport().get_texture().get_image())
	content.add_child(cover)
	var startup_view := SubViewport.new()
	startup_view.size = Vector2i(size)
	startup_view.disable_3d = true
	startup_view.gui_disable_input = true
	startup_view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(startup_view)
	startup_progress.reparent(startup_view, false)
	startup_progress.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	startup_progress.size = size
	await get_tree().process_frame
	await get_tree().process_frame
	computer.prepare_startup_pullback(startup_view.get_texture())
	await get_tree().process_frame
	await get_tree().process_frame
	cover.hide()
	await computer.pullback_startup(startup_view.get_texture())
	startup_progress.reparent(content, false)
	startup_progress.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	startup_progress.position = Vector2.ZERO
	startup_view.queue_free()
	cover.queue_free()
	busy = false
	startup_finishing = false
	if not online or startup_progress.failed:
		computer.hide()
		view = "loading"
		_startup_error("The Forge connection was lost during startup. Relaunch to reconnect.")
		return
	startup_done = true
	startup_progress.hide()
	startup_progress.process_mode = Node.PROCESS_MODE_DISABLED
	view = "menu"
	_render_deck()
	_update_status()
	if open_editor_after_load: open_editor()

func _startup_error(message: String) -> void:
	startup_progress.present("Forge could not start", message, "failed")
	startup_timer.stop()

func _label(text: String, font_size: int = 16, color: Color = P.TEXT) -> Label:
	var label := Label.new()
	label.text = text
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	if font_size >= 20: label.add_theme_font_override("font", P.display_font())
	return label

func _button(text: String, action: Callable, primary: bool = false) -> Button:
	var button := Button.new()
	button.text = text
	P.style_menu_button(button, primary)
	button.pressed.connect(action)
	return button

func show_menu() -> void:
	if busy or (game != null and not parked) or not startup_done: return
	if view == "editor" and computer != null:
		busy = true
		editor.close_transient_ui()
		await computer.set_editor_mode(false)
		busy = false
	_prepare_menu()
	if online: _request("list")

func _prepare_menu() -> void:
	view = "menu"
	status_message = ""
	if editor != null: editor.hide()
	_ensure_computer()
	computer.present_menu()
	status_label = computer.status_label
	start_button = computer.start_button
	computer.set_decks(decks, selected_id)
	if selected_id.is_empty() and not computer.decks.is_empty(): selected_id = computer.decks[0].id
	_fill_decks()
	_update_status()

func show_commander() -> void:
	if busy or (game != null and not parked) or not startup_done: return
	view = "commander"
	status_message = ""
	if editor != null: editor.hide()
	_ensure_computer()
	computer.present_commander()
	start_button = computer.start_button
	status_label = computer.status_label
	computer.set_decks(decks, selected_id)
	_fill_decks()
	if online: _request("list")
	_update_status()

func _ensure_computer() -> void:
	if computer == null:
		computer = Computer.new()
		computer.images = images
		computer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		computer.commander_requested.connect(show_commander)
		computer.editor_requested.connect(open_editor)
		computer.home_requested.connect(show_menu)
		computer.quit_requested.connect(_request_quit)
		computer.start_requested.connect(start_game)
		computer.settings_requested.connect(open_match_settings)
		computer.resume_requested.connect(resume_game)
		computer.end_game_requested.connect(request_end_game)
		computer.deck_filter_changed.connect(_deck_filter_changed)
		computer.deck_selected.connect(func(index):
			if view == "editor":
				editor.select_deck(computer.decks[index].id)
				return
			if view == "menu": show_commander()
			_select_deck(index))
		computer.deck_inserted.connect(func():
			if not pending_game_url.is_empty(): _show_game(pending_game_url))
		content.add_child(computer)
		_build_home_terminals()
		if parked: computer.set_session_info(_session_info())
	computer.show()

func _build_home_terminals() -> void:
	var terminal := preload("res://scripts/app/HomeTerminal.gd")
	computer.party_terminal = terminal.new()
	computer.friends_terminal = terminal.new()
	for panel in [computer.party_terminal, computer.friends_terminal]:
		computer.mount_terminal(panel)
		panel.extent_changed.connect(computer.layout_home_terminals, CONNECT_DEFERRED)
	computer.party_terminal.heading.text = "PARTY"
	computer.friends_terminal.heading.text = "FRIENDS"
	party_host_button = computer.cabinet_key("host", "Host", _home_host)
	party_join_button = computer.cabinet_key("join", "Join", _home_join)
	computer.party_terminal.configure_join(preload("res://scripts/app/MatchPreferences.gd").last_server())
	computer.party_terminal.join_submitted.connect(_submit_home_join)
	computer.party_terminal.seat_pressed.connect(_seat_pressed)
	computer.party_terminal.seat_menu.connect(_open_bot_decks)
	computer.friends_terminal.friend_action.connect(_party_action)
	home_friends_button = computer.cabinet_key("manage", "Manage", _open_home_friends)
	party_invite_button = computer.cabinet_key("invite", "Invite", _copy_party_address)
	computer.friends_terminal.friends_open_changed.connect(_update_home_terminals)
	computer.layout_home_terminals()
	_update_home_terminals()

func _update_home_terminals() -> void:
	if not is_instance_valid(party_host_button): return
	var seats := _home_seats()
	var humans := seats.filter(func(seat): return seat.kind in ["host", "player"] and not seat.get("solo", false))
	var ready := humans.filter(func(seat): return seat.ready).size()
	var all_ready := not humans.is_empty() and ready == humans.size()
	if all_ready and not home_party_ready and computer.party_terminal.is_visible_in_tree():
		computer.world.pulse_ready_led()
	home_party_ready = all_ready
	var party_message := "Solo  ·  %d bot%s" % [match_preferences.bots.size(), "" if match_preferences.bots.size() == 1 else "s"]
	if match_preferences.bots.is_empty(): party_message = "Add a bot, or host for friends"
	if net.is_hosting() or net.is_joined():
		party_message = "%d/%d ready" % [ready, humans.size()]
		if net.is_hosting():
			var address: String = net.share_address()
			party_message += "  ·  " + ("Finding address…" if address.is_empty() else address)
			if not address.is_empty() and net.shares_lan_only(): party_message += " (your network only)"
	elif net.role == "connecting": party_message = "Connecting…"
	if not net.error.is_empty(): party_message = net.error
	computer.party_terminal.present(seats, party_message)
	party_host_button.visible = net.is_idle() or net.is_hosting()
	party_host_button.text = "Stop hosting" if net.is_hosting() else "Host"
	party_join_button.text = "Leave" if not net.is_idle() else "Join"
	party_join_button.visible = not net.is_hosting()
	party_host_button.disabled = not online or is_instance_valid(game) or parked
	party_join_button.disabled = party_host_button.disabled
	party_invite_button.disabled = not net.is_hosting() or net.share_address().is_empty()
	party_invite_button.tooltip_text = "Host a party first" if party_invite_button.disabled else "Copy your party's address for a friend"
	computer.party_terminal.set_join_available(not party_join_button.disabled and net.is_idle())
	var friends: Array = social.people.filter(func(person): return person.kind != "blocked")
	var actions := _party_actions(friends, seats)
	social.set_party_actions(actions)
	friends = friends.map(func(person):
		var entry: Dictionary = person.duplicate()
		entry.action = actions.get(person.name, "") if person.kind == "friend" else ""
		return entry)
	# An invitation waits at the top of the list.
	friends = friends.filter(func(person): return person.action == "join") + friends.filter(func(person): return person.action != "join")
	var count := friends.filter(func(person): return person.kind == "friend" and person.activity != "Offline").size()
	var friend_message: String = social.status if social.me.is_empty() else "%d online  ·  %s" % [count, social.me.name]
	if friend_message == "Offline": friend_message = "Sign in to see friends"
	if not social.me.is_empty() and friends.is_empty(): friend_message = "No friends added"
	elif not social.me.is_empty() and social.status != "Connected": friend_message = social.status
	computer.friends_terminal.present(friends, friend_message, true)
	home_friends_button.text = "Close" if computer.friends_terminal.friends_open else ("Sign in" if social.me.is_empty() else "Manage friends")

## The Party unit's four seats. With no lobby they are the solo table: you, your bots, free seats.
func _home_seats() -> Array:
	var seats: Array = net.party(match_preferences.human, match_preferences.bots)
	if net.is_idle():
		var human: Dictionary = match_preferences.human
		seats = [{"name": str(human.get("name", "You")), "kind": "host", "ready": false, "you": true, "solo": true, "avatar": human.get("avatar", 0), "portrait": human.get("portrait", "")}]
		for bot in match_preferences.bots: seats.append({"name": str(bot.get("name", "Bot")), "kind": "bot", "ready": true, "you": false, "avatar": bot.get("avatar", 0), "portrait": bot.get("portrait", "")})
		while seats.size() < 4: seats.append({"name": "OPEN SEAT", "kind": "open", "ready": false, "you": false})
	if not _may_edit_bots(): return seats
	var index := 0
	for seat in seats:
		if seat.kind == "open": seat.act = "add"
		elif seat.kind == "bot":
			seat.act = "bot"
			seat.bot = index
			seat.deck = _bot_deck_name(match_preferences.bots[index])
			index += 1
	return seats

func _may_edit_bots() -> bool:
	return online and game == null and not parked and (net.is_idle() or net.is_hosting())

func _bot_deck_name(bot: Dictionary) -> String:
	var mode: String = bot.get("mode", "saved")
	var id: String = bot.get("deckId", "")
	match mode:
		"generated": return "Random commander"
		"randomSaved": return "Random deck of yours"
		"randomPrecon": return "Random precon"
		"saved":
			if id.is_empty(): return "Same deck as you"
	for deck in decks if mode == "saved" else bot_deck_catalog.get(mode, []):
		if deck.id == id: return str(deck.name)
	return "Precon" if mode == "precon" else ("Generated deck" if mode == "commander" else "Missing deck")

func _seat_pressed(entry: Dictionary) -> void:
	if busy or not _may_edit_bots() or is_instance_valid(bot_picker): return
	var bots: Array = match_preferences.bots
	if entry.get("act", "") == "add":
		if _table_size() >= 4: return
		var number := 1
		while bots.any(func(bot): return bot.name == "Bot %d" % number): number += 1
		bots.append(preload("res://scripts/app/MatchPreferences.gd").bot(number))
	elif entry.get("act", "") == "bot":
		var index := int(entry.bot)
		# A second click can arrive before the list redraws.
		if index >= bots.size() or bots[index].name != entry.name: return
		bots.remove_at(index)
	else: return
	_bots_changed()

func _bots_changed() -> void:
	if preload("res://scripts/app/MatchPreferences.gd").save(match_preferences) != OK:
		status_message = "Could not save your table. This change lasts until you quit."
	net.configure(match_preferences)
	_update_status()
	_update_home_terminals()

func _open_bot_decks(entry: Dictionary, portrait: Rect2) -> void:
	if busy or not _may_edit_bots() or is_instance_valid(bot_picker) or (is_instance_valid(confirm) and confirm.visible): return
	var index := int(entry.get("bot", -1))
	if index < 0 or index >= match_preferences.bots.size(): return
	var bot: Dictionary = match_preferences.bots[index]
	bot_picker = preload("res://scripts/app/BotDeckPicker.gd").new()
	bot_picker.bot = bot
	bot_picker.decks = decks
	bot_picker.catalog = bot_deck_catalog
	bot_picker.unit = computer.ui_scale
	var origin: Vector2 = computer.global_position
	bot_picker.seat = Rect2(portrait.position - origin, portrait.size)
	bot_picker.unit_rect = Rect2(computer.party_terminal.global_position - origin, computer.party_terminal.size)
	bot_picker.z_index = 120
	bot_picker.size = computer.size
	bot_picker.chosen.connect(func(mode, id):
		if bot not in match_preferences.bots or not _may_edit_bots(): return
		bot.mode = mode
		bot.deckId = id
		_bots_changed())
	computer.add_child(bot_picker)
	if bot_deck_catalog.is_empty() and bot_catalog_request < 0: bot_catalog_request = _request("bot.decks")

func _party_actions(friends: Array, seats: Array) -> Dictionary:
	var actions := {}
	var free: bool = online and game == null and not parked
	var open: bool = net.is_idle() or (net.is_hosting() and seats.any(func(seat): return seat.kind == "open"))
	for person in friends:
		if person.kind != "friend": continue
		if person.has("party") and not net.is_joined(): actions[person.name] = "join"
		elif person.name in party_queue: actions[person.name] = "inviting"
		elif person.get("invited", false): actions[person.name] = "invited"
		elif free and open and person.activity not in ["Offline", "In a lobby", "In a game"]: actions[person.name] = "invite"
	return actions

func _party_action(friend: String, action: String) -> void:
	if action == "decline":
		social.send("decline", friend)
		return
	if busy or game != null or not online: return
	if action == "invite":
		if parked or net.is_joined() or net.role == "connecting" or friend in party_queue: return
		if _table_size() >= 4:
			net.error = "Your table is full. Remove a bot in Settings to make room."
			_update_home_terminals()
			return
		party_queue.append(friend)
		# Inviting from an empty table opens it first.
		if net.is_idle(): net.host(match_preferences)
		_sync_party()
		_update_home_terminals()
	elif action == "join":
		var offer: Dictionary = social.friend(friend).get("party", {})
		if offer.is_empty(): return
		if parked or not net.is_idle():
			net.error = "End your parked game before joining a party." if parked else "Leave your current party before joining another."
			_update_home_terminals()
			return
		var route: Array = net.invite_route(str(offer.address), str(offer.get("lan", "")), IP.get_local_addresses())
		_submit_home_join(route[0], route[1], false)
		if not net.is_idle(): party_inviter = friend

## Keeps invitations in step with the lobby: sent once it has an address, withdrawn when it closes.
func _sync_party() -> void:
	if net.is_hosting() and game == null:
		var address: String = net.share_address()
		if not address.is_empty():
			for friend in party_queue: social.invite(friend, address, net.lan_address())
			party_invited = party_invited or not party_queue.is_empty()
			party_queue.clear()
	elif party_invited:
		party_invited = false
		social.send("uninvite")
	if net.is_joined() and not party_inviter.is_empty():
		social.send("decline", party_inviter) # Used: the seat is taken.
		party_inviter = ""
	elif net.is_idle(): party_inviter = ""

func _party_invitation(friend: String) -> void:
	if not get_window().has_focus(): DisplayServer.window_request_attention()
	if view != "editor" or game != null: return
	# The Friends unit is hidden behind the editor, so say it there.
	if is_instance_valid(invite_toast): invite_toast.queue_free()
	invite_toast = Label.new()
	invite_toast.text = "%s invited you to their party. Join from Friends on the home screen." % friend
	invite_toast.theme = preload("res://scripts/ui/TerminalStyle.gd").theme()
	invite_toast.add_theme_stylebox_override("normal", preload("res://scripts/ui/Palette.gd").box(Color("071519"), preload("res://scripts/ui/TerminalStyle.gd").ACCENT, 4, 12))
	invite_toast.mouse_filter = Control.MOUSE_FILTER_IGNORE
	invite_toast.z_index = 200
	add_child(invite_toast)
	invite_toast.reset_size()
	invite_toast.position = Vector2((get_viewport().get_visible_rect().size.x - invite_toast.size.x) / 2, 18)
	var fade := invite_toast.create_tween()
	fade.tween_interval(7.0)
	fade.tween_property(invite_toast, "modulate:a", 0.0, 0.4)
	fade.tween_callback(invite_toast.queue_free)

func _copy_party_address() -> void:
	if not net.is_hosting() or net.share_address().is_empty(): return
	DisplayServer.clipboard_set(net.share_address())
	party_invite_button.text = "Copied"
	await get_tree().create_timer(1.4).timeout
	if is_instance_valid(party_invite_button): party_invite_button.text = "Invite"

func _home_host() -> void:
	if busy or parked or game != null or not online: return
	if net.is_hosting(): net.stop_hosting()
	elif net.is_idle(): net.host(match_preferences)

func _home_join() -> void:
	if busy or parked or game != null or not online: return
	if not net.is_idle():
		net.leave()
		return
	var terminal = computer.party_terminal
	terminal.set_join_open(not terminal.join_open)

func _submit_home_join(endpoint: String, fallback := "", typed := true) -> void:
	if busy or parked or game != null or not online or not net.is_idle(): return
	if not selected_deck.get("legal", false):
		net.error = "Select a legal Commander deck before joining."
		_update_status()
		return
	if endpoint.is_empty():
		net.error = "Enter the host’s address."
		_update_home_terminals()
		return
	net.join(endpoint, match_preferences.human, selected_id, fallback)
	if typed and not net.is_idle():
		preload("res://scripts/app/MatchPreferences.gd").save_last_server(endpoint)

func _open_home_friends() -> void:
	if busy or (is_instance_valid(confirm) and confirm.visible): return
	computer.friends_terminal.open_friends(social, match_preferences.human)

func _fill_decks() -> void:
	if computer != null and view in ["menu", "commander"]: computer.set_decks(decks, selected_id)
	if view not in ["menu", "commander"]: return
	# Indexes refer to the carousel's visible (filtered) disks.
	var visible: Array = computer.decks
	if not visible.is_empty():
		var selected := 0
		for index in range(visible.size()):
			if visible[index].id == selected_id: selected = index
		_select_deck(selected)
	else:
		selected_deck.clear()
		_render_deck()

func _deck_filter_changed() -> void:
	if view in ["menu", "commander"]: _fill_decks()
	elif view == "editor" and editor != null and not computer.decks.is_empty():
		var current: String = editor.draft.get("id", "")
		if not computer.decks.any(func(deck): return deck.id == current): editor.select_deck(computer.decks[0].id)

func _select_deck(index: int) -> void:
	if busy or index < 0 or index >= computer.decks.size(): return
	selected_id = computer.decks[index].id
	computer.select_id(selected_id)
	if (net.is_joined() or net.is_hosting()) and computer.decks[index].get("legal", true): net.set_deck(selected_id)
	selected_deck.clear()
	deck_request = _request("open", {"id": selected_id})
	_render_deck()
	_update_status()

func _render_deck() -> void:
	if view not in ["menu", "commander"] or computer == null or not is_instance_valid(computer.console): return
	if busy and (ending_session or not launch_key.is_empty() or computer.phase == "play_press"):
		return
	computer.render_selection(selected_deck, _table_size())

func _input(event: InputEvent) -> void:
	if event is InputEventKey or event is InputEventMouse: last_social_input = Time.get_ticks_msec()
	if not event is InputEventMouseButton or not event.pressed: return
	if event.button_index not in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT, MOUSE_BUTTON_MIDDLE]: return
	if editor_surface == null or not editor_surface.is_visible_in_tree(): return
	var menu: PopupMenu = editor.context_menu
	if menu == null or not menu.visible: return
	# Embedded menus can keep focus on outside clicks. Hit-test in the
	# editor's logical coordinates before the outer GUI routes the press.
	var point: Vector2 = editor_surface.make_input_local(event).position
	point *= Vector2(editor_surface.viewport.size_2d_override) / editor_surface.size
	if Rect2(Vector2(menu.position), Vector2(menu.size)).has_point(point): return
	get_viewport().set_input_as_handled()
	menu.hide()

func open_editor() -> void:
	if busy or (game != null and not parked) or not startup_done: return
	view = "editor"
	busy = true
	# Move the existing room on the very first click frame. Cold editor setup
	# and card loading happen after the movement, never before it.
	if editor != null: editor.show()
	await computer.set_editor_mode(true)
	var setup_start := Time.get_ticks_usec()
	if editor == null:
		editor = EditorScene.instantiate()
		editor.app_host = self
		editor.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		editor_surface = ScaledSurface.new()
		editor_surface.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		computer.add_child(editor_surface)
		editor_surface.attach(editor)
		editor.visibility_changed.connect(func():
			if is_instance_valid(editor_surface): editor_surface.visible = editor.visible)
		var sync_editor_popup := func():
			if is_instance_valid(editor_surface):
				var popup_open: bool = editor.popup_open()
				editor_surface.full_input = popup_open
				# Embedded popup menus also need the whole outer surface to own
				# input, including where it overlaps the carousel/header.
				editor_surface.z_index = 80 if popup_open else 0
		editor.overlay.visibility_changed.connect(sync_editor_popup)
		editor.context_menu.visibility_changed.connect(sync_editor_popup)
		editor.popups_changed.connect(sync_editor_popup)
		computer.editor_surface = editor
	else:
		if editor.online: editor._request("list")
	if editor.dirty: editor._render_decks()
	elif not editor.draft.is_empty() and editor.draft.get("id", "") != selected_id: editor.select_deck(selected_id)
	computer._layout()
	last_editor_setup_ms = (Time.get_ticks_usec()-setup_start)/1000.0
	busy = false

func sync_editor_library(value: Array, active_id: String) -> void:
	if view != "editor": return
	decks = value.duplicate(true)
	if not active_id.is_empty() and active_id != computer.shelf.CREATE_ID: selected_id = active_id
	computer.set_decks(decks, active_id if not active_id.is_empty() else selected_id)

func open_match_settings() -> void:
	if busy or not startup_done or view not in ["menu", "commander"]: return
	busy = true
	view = "settings_transition"
	computer.phase = "settings_press"
	computer.shelf.enabled = false
	settings_surface = ScaledSurface.new()
	settings_surface.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	content.add_child(settings_surface)
	settings_surface.hide()
	settings_surface.sync_size()
	settings_viewport = settings_surface.viewport
	settings_surface.render_when_hidden = true
	settings_viewport.gui_disable_input = true
	match_settings = preload("res://scripts/app/MatchSettings.gd").new()
	match_settings.value = match_preferences.duplicate(true)
	match_settings.api = api
	match_settings.deck_catalog = bot_deck_catalog
	match_settings.decks = decks.duplicate(true)
	match_settings.selected_deck = selected_id
	match_settings.net = net
	match_settings.social = social
	match_settings.game_running = game != null or parked
	match_settings.saved.connect(func(value):
		if preload("res://scripts/app/MatchPreferences.gd").save(value) != OK:
			match_settings.error_label.text = "Could not save match settings. Try again."
			return
		match_preferences = value.duplicate(true)
		if preload("res://scripts/app/DisplayPreferences.gd").save(match_settings.display_scale_choice) != OK:
			match_settings.error_label.text = "Could not save the display setting. Try again."
			return
		net.configure(match_preferences)
		await close_match_settings()
		_apply_display_scale())
	match_settings.canceled.connect(func():
		net.configure(match_preferences)
		close_match_settings())
	settings_surface.attach(match_settings)
	computer.zoom_into_settings(settings_viewport.get_texture())
	await computer.world.animation.finished
	settings_surface.show()
	settings_surface.render_when_hidden = false
	settings_viewport.gui_disable_input = false
	computer.hide()
	view = "settings"
	busy = false

func close_match_settings() -> void:
	if busy or view != "settings": return
	busy = true
	view = "settings_transition"
	for child in match_settings.get_children():
		if child is Window: child.hide()
	settings_surface.hide()
	settings_surface.render_when_hidden = true
	settings_viewport.gui_disable_input = true
	await get_tree().process_frame
	await get_tree().process_frame
	computer.world.prepare_zoom_out(settings_viewport.get_texture(), size)
	computer.show()
	await computer.zoom_out_of_settings(settings_viewport.get_texture())
	computer.reset_launch()
	if is_instance_valid(computer.session_disk): computer.session_disk.modulate.a = 1.0
	settings_surface.queue_free()
	settings_surface = null
	settings_viewport = null
	match_settings = null
	busy = false
	show_menu()

func _apply_display_scale() -> void:
	var scale_value := preload("res://scripts/app/DisplayPreferences.gd").current()
	for surface in [editor_surface, game_surface]:
		if is_instance_valid(surface): surface.ui_scale = scale_value
	if is_instance_valid(computer):
		computer.ui_scale = scale_value
		computer._layout()

func _table_size() -> int:
	if net.is_joined(): return net.roster.size()
	return 1 + match_preferences.bots.size() + net.players().size()

func _net_changed() -> void:
	if status_message == net.REJOIN_NOTICE and not net.rejoining(): status_message = ""
	if net.is_idle(): party_queue.clear() # Hosting failed or stopped.
	_sync_party()
	_update_status()
	_render_deck()
	if net.all_ready(): _launch_ready_online_match.call_deferred()

func _launch_ready_online_match() -> void:
	# The selected-disk ("commander") view is still home: PLAY readies from it, so it must launch too.
	if not net.all_ready() or busy or game != null or parked or view not in ["menu", "commander"]: return
	if not selected_deck.get("legal", false): return
	if match_preferences.bots.is_empty() and net.players().is_empty(): return
	if disk_lookup or (is_instance_valid(confirm) and confirm.visible): return
	if match_preferences.bots.is_empty():
		disk_lookup = true
		_request("match.disk")
	else: _launch_game(false)

func _choose_disk(result: Dictionary) -> void:
	disk_lookup = false
	if not net.all_ready() or busy or game != null or view not in ["menu", "commander"]: return
	if not result.has("saved"):
		_launch_game(false)
		return
	confirm = preload("res://scripts/app/GameConfirm.gd").new()
	confirm.title = "Resume turn %d?" % int(result.turn)
	confirm.save_info = result.duplicate(true)
	confirm.save_info.players = 1 + net.players().size()
	confirm.save_info.decision = "Resume saved game"
	confirm.allow_escape = false
	confirm.dialog_text = "Resume with the original decks. New game uses today's selections. Future autosaves can replace older recovery points. Your manual save stays separate."
	confirm.ok_button_text = "Resume game"
	confirm.cancel_button_text = "New game"
	var choose := func(stamp: String):
		confirm.hide()
		confirm.queue_free()
		if net.all_ready() and not busy and game == null: _launch_game(false, stamp)
	confirm.confirmed.connect(func(): choose.call(str(confirm.save_info.get("id", result.saved))))
	confirm.canceled.connect(choose.bind(""))
	_show_confirmation()

## Everyone is ready. Bring this app back to the computer, then run the normal disk insertion.
func _begin_remote_match(url: String, token: String) -> void:
	if parked or game != null: return
	var joining: Array = decks.filter(func(deck): return deck.id == net.deck_id)
	match_deck = joining[0].duplicate(true) if not joining.is_empty() else selected_deck.duplicate(true)
	remote_game = true
	remote_token = token
	remote_resume = {"url": url, "token": token, "session_id": "", "deck": {"id": match_deck.get("id", ""), "name": match_deck.get("name", "Commander")}, "info": _remote_disk_info({})}
	_save_remote_session()
	while busy: await get_tree().process_frame
	if view == "settings": close_match_settings()
	elif view == "editor": show_menu()
	await get_tree().process_frame
	while busy: await get_tree().process_frame
	var seated: Array = decks.filter(func(deck): return deck.id == net.deck_id)
	if not seated.is_empty() and selected_id != net.deck_id:
		selected_id = net.deck_id
		computer.select_id(selected_id)
	remote_game = true
	remote_token = token
	busy = true
	computer.shelf.enabled = false
	match_deck = selected_deck.duplicate(true) if selected_deck.get("id", "") == net.deck_id else (seated[0].duplicate(true) if not seated.is_empty() else selected_deck.duplicate(true))
	status_message = ""
	launch_key = Crypto.new().generate_random_bytes(16).hex_encode()
	artwork_session = ""
	images.warm_deck(match_deck)
	computer.phase = "idle"
	computer.begin_launch(match_deck, {"human": match_preferences.human, "bots": _last_roster_others()})
	computer.set_boot_engine_ready()
	pending_game_url = url
	if computer.inserted: _show_game(url)
	_update_status()

## OnlineSession has already left the lobby when a match starts; it keeps the final roster for the boot log.
func _last_roster_others() -> Array:
	return net.last_roster.filter(func(entry): return int(entry.get("id", -1)) != net.last_you or entry.get("kind", "") != "player")

func start_game() -> void:
	if busy or game != null or parked or not online or not selected_deck.get("legal", false): return
	if is_instance_valid(confirm) and confirm.visible: return
	if net.is_joined() or net.is_hosting():
		if net.is_ready() or net.deck_request >= 0: return
		busy = true
		computer.phase = "play_press"
		await computer.world.click_play()
		computer.phase = "idle"
		busy = false
		net.set_ready(true)
		_update_status()
		return
	_launch_game()

func _launch_game(press_key := true, resume_disk := "") -> void:
	if match_preferences.bots.is_empty():
		if net.is_hosting() and net.players().is_empty():
			status_message = "Add a bot or wait for a player to join."
			_update_status()
			return
		if not net.is_hosting(): match_preferences.bots.append(preload("res://scripts/app/MatchPreferences.gd").bot(1))
	online_table = net.is_hosting() and not net.players().is_empty()
	party_queue.clear()
	if party_invited:
		party_invited = false
		social.send("uninvite")
	busy = true
	computer.phase = "play_press"
	computer.shelf.enabled = false
	if press_key: await computer.world.click_play()
	match_deck = selected_deck.duplicate(true)
	status_message = ""
	launch_key = Crypto.new().generate_random_bytes(16).hex_encode()
	artwork_session = ""
	images.warm_deck(match_deck)
	_render_deck()
	computer.phase = "idle" # The completed PLAY rebound can now hand off to insertion.
	computer.begin_launch(match_deck, match_preferences)
	_request("match.start", {"id": selected_id, "launchKey": launch_key, "setup": match_preferences, "resumeDisk": resume_disk})
	_update_status()

func _request(operation: String, arguments: Dictionary = {}) -> int:
	var args := arguments.duplicate(true)
	if operation.begins_with("match."): args.owner = client_owner
	var id: int = api.request(operation, args)
	requests[id] = operation
	if operation.begins_with("match."): match_keys[id] = launch_key
	return id

func _response(id: int, operation: String, result: Dictionary) -> void:
	var owned := requests.has(id)
	var expected: String = match_keys.get(id, launch_key)
	requests.erase(id)
	match_keys.erase(id)
	if operation.begins_with("match.") and not owned: return
	if operation.begins_with("match.") and expected != launch_key: return
	match operation:
		"match.disk": _choose_disk(result)
		"bot.decks":
			if id != bot_catalog_request: return
			bot_catalog_request = -1
			# Settings shares this dictionary.
			for source in ["precon", "commander"]: bot_deck_catalog[source] = result.get(source, [])
			if is_instance_valid(bot_picker): bot_picker.set_catalog(bot_deck_catalog)
			_update_home_terminals()
		"list":
			decks = result.decks
			if not startup_done:
				_finish_startup()
			else: _fill_decks()
		"open":
			if id != deck_request or result.get("id", "") != selected_id: return
			selected_deck = result
			_render_deck()
		"match.start", "match.status", "match.artworkSeen":
			status_pending = false
			_match_state(result)
		"match.stop":
			status_pending = false
			status_timer.stop()
			_clear_ended_match()
			end_cleanup_done = true
			if quit_after_stop: get_tree().quit()
			elif not ending_session or end_visual_done:
				ending_session = false
				busy = false
				show_menu()
	_update_status()

func _failed(id: int, message: String) -> void:
	if not requests.has(id): return
	var operation: String = requests[id]
	var expected: String = match_keys.get(id, launch_key)
	requests.erase(id)
	match_keys.erase(id)
	if operation.begins_with("match.") and expected != launch_key: return
	if operation == "match.artworkSeen": return
	if operation == "bot.decks":
		bot_catalog_request = -1
		if is_instance_valid(bot_picker): bot_picker.set_catalog({}, "Could not load Forge's decks. Close this and try again.")
		return
	if operation == "match.disk":
		disk_lookup = false
		net.set_ready(false)
	if operation == "match.status": status_pending = false
	if operation == "match.start" and online:
		# A timeout may have happened after Forge started. Query instead of replaying Start.
		status_timer.start()
		_poll_match()
	elif operation == "match.stop":
		quit_after_stop = false
		if ending_session:
			push_warning("FORMAT A: stop acknowledgment failed: " + message)
			# Keep ownership until status confirms the engine is gone. Never
			# replay the destructive request or revive a consumed session disk.
		else:
			busy = false
			if game != null: game.process_mode = Node.PROCESS_MODE_INHERIT
	else: busy = false
	_update_status()
	status_message = message
	if not startup_done: _startup_error(message)
	_update_status()
	if game != null: game._notify(message)

func _match_state(state: Dictionary) -> void:
	var kind: String = state.get("state", "none")
	if ending_session:
		if kind in ["failed", "none", "stopped"]:
			_clear_ended_match()
			end_cleanup_done = true
			if end_visual_done:
				ending_session = false
				busy = false
				show_menu()
		return
	if state.has("session"): session = state.session
	if state.has("pid"): match_pid = int(state.pid)
	if state.has("artwork") and artwork_session != session:
		artwork_session = session
		images.warm_deck(state.artwork)
		_request("match.artworkSeen", {"session": session})
	if kind == "starting":
		busy = true
		status_timer.start()
	elif kind == "ready":
		status_timer.stop()
		computer.set_boot_engine_ready()
		if game == null:
			busy = true
			pending_game_url = state.url
			if computer.inserted: _show_game(state.url)
	elif kind in ["failed", "none", "stopped"]:
		if game == null:
			computer.reset_launch()
		busy = false
		status_timer.stop()
		launch_key = ""
		status_message = state.get("error", status_message if not status_message.is_empty() else "No game is running. You can start a new Commander game.")
		if parked and not busy and game != null:
			content.remove_child(game)
			game.queue_free()
			game = null
			parked = false
			computer.set_session_info({})
		_render_deck()

func _poll_match() -> void:
	if not online or status_pending or remote_game: return
	status_pending = true
	_request("match.status")

func _show_game(url: String, resuming := false) -> void:
	if game != null: return
	game = load("res://scenes/Main.tscn").instantiate()
	game.app_host = self
	game.live = true
	game.adapter = load("res://scripts/bridge/LiveAdapter.gd").new()
	game.adapter.url = url
	if remote_game:
		game.adapter.seat_token = remote_token
		game.adapter.expected_session = remote_resume.get("session_id", "")
		game.adapter.state_changed.connect(_remember_remote_snapshot)
		game.adapter.session_ended.connect(_remote_session_ended)
	await _reveal_game(resuming)

func _table_can_reveal(snapshot: Dictionary, resuming: bool) -> bool:
	if snapshot.get("players", []).size() < 2 or not snapshot.get("connectionReady", false): return false
	if snapshot.get("tableReady", false): return true
	# At an online table the first choice can be another person's, and they may take a while.
	# Forge's "Waiting for..." message proves the game has begun, so show the table meanwhile.
	if (remote_game or online_table) and not str(snapshot.get("prompt", {}).get("message", "")).is_empty(): return true
	# Forge prepares and shuffles all libraries before its first player/hand
	# choice. An initial locked/empty snapshot only proves the socket exists.
	return resuming or not snapshot.get("asks", []).is_empty() or snapshot.get("prompt", {}).get("inputKind", "") not in ["", "InputLockUI"]

func _reveal_game(resuming: bool) -> void:
	view = "transition"
	if editor != null: editor.hide()
	computer.show()
	game.set_transition_preview(true)
	if not is_instance_valid(game_surface):
		game_surface = ScaledSurface.new()
		game_surface.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		content.add_child(game_surface)
	game_surface.hide()
	game_surface.sync_size()
	transition_viewport = game_surface.viewport
	game_surface.render_when_hidden = true
	transition_viewport.gui_disable_input = true
	if game.get_parent() == null:
		game_surface.attach(game)
		game.library_return_button = game._terminal_button("Main menu", request_return_to_menu)
		game.rail.add_child(game.library_return_button)
		game.rail.move_child(game.library_return_button, 0)
		var end_button: Button = game._terminal_button("End game", request_end_game)
		game.rail.add_child(end_button)
		game.rail.move_child(end_button, 1)
		save_button = game._terminal_button("Save & pause", _ask_to_save, "Experimental • Save during a quiet main phase.")
		save_button.hide()
		game.rail.add_child(save_button)
		game.rail.move_child(save_button, 1)
		game.adapter.state_changed.connect(_disk_state)
		last_disk_error = ""
	game.process_mode = Node.PROCESS_MODE_INHERIT
	game.show()
	await get_tree().process_frame
	await get_tree().process_frame
	if resuming: await computer.insert_session_disk()
	# Wait for the existing adapter's first real table snapshot before revealing it.
	# Startup player choices belong on the table; don't wait for them to resolve.
	var ready_deadline := Time.get_ticks_msec() + 180000
	while is_instance_valid(game) and not _table_can_reveal(game.snapshot, resuming):
		if not remote_end_pending.is_empty():
			busy = false
			return
		if game.snapshot.get("players", []).size() >= 2: computer.boot_log.players_ready(game.snapshot.players)
		await get_tree().create_timer(0.05).timeout
		if Time.get_ticks_msec() > ready_deadline:
			computer.boot_log.fail("TABLE CONNECTION TIMED OUT")
			busy = false
			return
	if not is_instance_valid(game): return
	computer.boot_log.engine_ready()
	computer.boot_log.players_ready(game.snapshot.players)
	if not resuming and game.snapshot.get("prompt", {}).get("inputKind", "") in ["", "InputLockUI"] and not game.snapshot.get("asks", []).is_empty():
		# Forge can pause during zone preparation to warn about an AI deck.
		# Reveal that required response; don't claim the shuffle has finished.
		computer.boot_log.rows[5] = "AWAITING PLAYER INPUT"
	computer.zoom_started.connect(game.begin_transition_zoom, CONNECT_ONE_SHOT)
	await computer.zoom_into_game(transition_viewport.get_texture())
	game_surface.show()
	game_surface.render_when_hidden = false
	transition_viewport.gui_disable_input = false
	game._layout_board.call_deferred()
	computer.hide()
	if resuming: computer.set_session_info({})
	transition_viewport = null
	pending_game_url = ""
	var reveal_blocker := Control.new()
	reveal_blocker.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	reveal_blocker.mouse_filter = Control.MOUSE_FILTER_STOP
	reveal_blocker.z_index = 500
	content.add_child(reveal_blocker)
	await game.fade_in_game_ui()
	reveal_blocker.queue_free()
	view = "game"
	busy = false

func request_return_to_menu() -> void:
	if busy or game == null or (is_instance_valid(confirm) and confirm.visible): return
	confirm = preload("res://scripts/app/GameConfirm.gd").new()
	confirm.title = "Return to main menu?"
	confirm.dialog_text = "Your Commander game will stay running. Use its session disk to resume when you are ready."
	confirm.ok_button_text = "Main menu"
	confirm.cancel_button_text = "Keep playing"
	confirm.confirmed.connect(func(): confirm.hide(); confirm.queue_free(); request_leave_game())
	confirm.canceled.connect(func(): confirm.hide(); confirm.queue_free())
	_show_confirmation()

func request_leave_game() -> void:
	if busy or game == null: return
	busy = true
	parked = true
	images.clear_match_focus()
	parked_poll = 0.0
	view = "transition"
	game.process_mode = Node.PROCESS_MODE_DISABLED
	var frame: Texture2D = GradientTexture2D.new()
	if DisplayServer.get_name() != "headless":
		# The confirmation is hidden, but the viewport still contains the previous
		# rendered frame until drawing completes. Capture the uncovered table.
		await RenderingServer.frame_post_draw
		var pixels := get_viewport().get_texture().get_image()
		if pixels != null and not pixels.is_empty(): frame = ImageTexture.create_from_image(pixels)
	game.hide()
	game_surface.hide()
	if match_deck.has("id"):
		selected_id = match_deck.id
		computer.select_id(selected_id)
	await computer.return_to_carousel(frame, _session_info())
	busy = false
	show_menu()

func resume_game() -> void:
	if busy or ending_session or not parked or (game == null and remote_resume.is_empty()): return
	busy = true
	parked = false
	if game == null: await _show_game(remote_resume.url, true)
	else: await _reveal_game(true)

func _ask_to_save() -> void:
	if busy or ending_session or not is_instance_valid(game) or remote_game: return
	if is_instance_valid(confirm) and confirm.visible: return
	confirm = preload("res://scripts/app/GameConfirm.gd").new()
	confirm.title = "Save & pause the table?"
	confirm.dialog_text = "Experimental • Save in a main phase with an empty stack. A second engine will check the save before replacing this group's previous disk. Some card effects may still be lost. Keep the game open during verification."
	confirm.ok_button_text = "Save & pause"
	confirm.confirmed.connect(func():
		confirm.hide()
		confirm.queue_free()
		if is_instance_valid(game): game._intent("diskSave"))
	confirm.canceled.connect(func(): confirm.hide(); confirm.queue_free())
	_show_confirmation()

func _disk_state(state: Dictionary) -> void:
	if not is_instance_valid(game) or ending_session: return
	var status := str(state.get("diskStatus", ""))
	save_button.visible = status.is_empty() and state.get("canSaveDisk", false)
	save_button.disabled = not state.get("connectionReady", false)
	var last_auto := int(state.get("autosavedTurn", 0))
	save_button.tooltip_text = "Experimental • Save during a quiet main phase."
	if last_auto > 0: save_button.tooltip_text += "\nLast verified autosave this session • Turn %d" % last_auto
	if state.get("autosaveFailed", false): save_button.tooltip_text += "\nLatest autosave failed. Earlier saves are unchanged."
	var error := str(state.get("diskError", ""))
	if not error.is_empty() and last_disk_error != error: game._notify(error)
	last_disk_error = error
	if status.is_empty():
		if is_instance_valid(save_prompt):
			save_prompt.queue_free()
			save_prompt = null
		return
	if not is_instance_valid(save_prompt):
		save_prompt = preload("res://scripts/app/GameConfirm.gd").new()
		save_prompt.allow_escape = false
		game.add_child(save_prompt)
		save_prompt.confirmed.connect(_disk_primary)
		save_prompt.canceled.connect(_disk_continue)
		save_prompt.popup_centered()
	var ready: bool = state.get("connectionReady", false)
	save_prompt.ok.disabled = not ready
	save_prompt.cancel.visible = false
	save_prompt.show_cancel = false
	match status:
		"waiting":
			save_prompt.cancel.text = "Leave table"
			save_prompt.cancel.visible = true
			save_prompt.show_cancel = true
			save_prompt.heading.text = "Resume turn %d" % int(state.game.turn)
			save_prompt.message.text = "Your original decks are loaded. Play resumes when everyone is connected and ready.\n\n%d / %d players ready" % [state.diskReady, state.diskSeats]
			save_prompt.ok.text = "Waiting for everyone" if state.diskMeReady else "Ready to resume"
			save_prompt.ok.disabled = not ready or state.diskMeReady
		"verifying":
			save_prompt.heading.text = "Checking Save Disk"
			save_prompt.message.text = "The host is loading a copy in a fresh engine. The table is paused. Keep the game open."
			save_prompt.ok.text = "Verifying…"
			save_prompt.ok.disabled = true
		"saved":
			save_prompt.cancel.text = "Keep playing"
			save_prompt.heading.text = "Save Disk written"
			save_prompt.message.text = "The host saved this table. To resume, join the same host address on the same devices, then everyone presses PLAY."
			save_prompt.ok.text = "Waiting for host" if remote_game else "Exit to menu"
			save_prompt.ok.disabled = remote_game or not ready
			save_prompt.show_cancel = not remote_game
			save_prompt.cancel.visible = not remote_game
			save_prompt.cancel.disabled = not ready

func _disk_primary() -> void:
	if busy or ending_session or not is_instance_valid(game) or save_prompt.ok.disabled: return
	match game.snapshot.get("diskStatus", ""):
		"waiting": game._intent("diskReady")
		"saved":
			if not remote_game: _end_confirmed_session()

func _disk_continue() -> void:
	if busy or ending_session or not is_instance_valid(game): return
	if game.snapshot.get("diskStatus") == "waiting":
		_end_confirmed_session()
	elif not remote_game and game.snapshot.get("diskStatus") == "saved":
		game._intent("diskCancel")

func request_end_game() -> void:
	if busy or ending_session or (game == null and remote_resume.is_empty()): return
	if is_instance_valid(confirm) and confirm.visible: return
	confirm = preload("res://scripts/app/GameConfirm.gd").new()
	confirm.title = "Leave online game?" if remote_game else "End Commander game?"
	confirm.dialog_text = "You will concede and the others will play on without you." if remote_game else ("This ends the game for everyone at your table." if online_table else "End this game and remove its session disk?")
	confirm.ok_button_text = "Leave game" if remote_game else "End game"
	if game == null:
		confirm.title = "Forget online session?"
		confirm.dialog_text = "This removes your saved seat from this computer. The host may keep waiting until the disconnected seat times out."
		confirm.ok_button_text = "Forget session"
	confirm.cancel_button_text = "Keep playing"
	confirm.confirmed.connect(func():
		confirm.hide()
		confirm.queue_free()
		if game == null: _forget_remote_session()
		else: _end_confirmed_session())
	confirm.canceled.connect(func(): confirm.hide(); confirm.queue_free())
	_show_confirmation()

## A won game continues straight into the end-of-game wipe, without the confirmation.
func end_after_victory() -> void:
	if busy or ending_session or game == null: return
	_end_confirmed_session()

func _clear_ended_match() -> void:
	if remote_game:
		remote_store.clear()
		remote_resume.clear()
	if is_instance_valid(images): images.clear_match_focus()
	# Engine acknowledgment owns cleanup, never a presentation coroutine.
	if is_instance_valid(game):
		game.get_parent().remove_child(game)
		game.queue_free()
	game = null
	if is_instance_valid(game_surface): game_surface.queue_free()
	game_surface = null
	transition_viewport = null
	parked = false
	match_deck.clear()
	session = ""
	launch_key = ""
	match_pid = 0
	remote_game = false
	remote_token = ""
	remote_end_pending = ""
	online_table = false
	if not ending_session: computer.set_session_info({})

func _remote_session_ended(message: String) -> void:
	remote_store.clear()
	remote_resume.clear()
	if not remote_game or ending_session: return
	remote_end_pending = message
	# Allow an insertion/zoom already in progress to release its scene safely.
	while busy: await get_tree().process_frame
	if not remote_game or game == null or ending_session: return
	if is_instance_valid(confirm):
		confirm.hide()
		confirm.queue_free()
	await _end_confirmed_session()
	status_message = message
	# The host's lobby reopens after its match: go back in with the same deck (press PLAY to ready).
	net.rejoin_after_match()
	_update_status()

func _end_confirmed_session() -> void:
	busy = true
	ending_session = true
	end_cleanup_done = false
	end_visual_done = false
	status_timer.stop()
	var info := _session_info()
	var from_table := not parked
	game.process_mode = Node.PROCESS_MODE_DISABLED
	var frame: Texture2D = GradientTexture2D.new()
	if from_table and DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
		var pixels := get_viewport().get_texture().get_image()
		if pixels != null and not pixels.is_empty(): frame = ImageTexture.create_from_image(pixels)
	game.hide()
	view = "transition"
	if is_instance_valid(game_surface): game_surface.hide()
	var deck_id_for_return: String = str(match_deck.get("id", selected_id))
	# Stop exactly once, concurrently with the visual. Data above is frozen.
	if remote_game:
		# The engine is the host's. Give up the seat; there is no stop to wait for.
		game.adapter.leave_table()
		_clear_ended_match()
		end_cleanup_done = true
	else: _request("match.stop", {"session": session})
	_update_status()
	if from_table:
		computer.select_id(deck_id_for_return)
		await computer.return_to_carousel(frame, info, true)
	await computer.format_session_disk(func(): return end_cleanup_done)
	# A timeout only releases the visual; a late acknowledgment still cleans up.
	end_visual_done = true
	ending_session = not end_cleanup_done
	busy = false
	parked = game != null
	view = "menu"
	show_menu()
	if not end_cleanup_done: status_message = "Engine cleanup pending. The session disk has been erased."
	_update_status()

func _update_status() -> void:
	if is_instance_valid(computer): computer.set_forge_connected(online)
	if view == "loading": return
	if start_button != null:
		start_button.disabled = busy or game != null or parked or not online or not selected_deck.get("legal", false) or ((net.is_joined() or net.is_hosting()) and (net.is_ready() or net.deck_request >= 0))
		start_button.text = ""
		start_button.tooltip_text = "Starting game" if busy else ("Play selected deck" if not start_button.disabled else "Select a valid saved Commander deck to play")
		if net.is_joined() or net.is_hosting(): start_button.tooltip_text = "Ready - waiting for the other players" if net.is_ready() else "Press PLAY to ready up"
		computer.world.set_play_enabled(not start_button.disabled)
		if ending_session and end_visual_done: start_button.tooltip_text = "Waiting for the previous engine to stop"
		elif parked: start_button.tooltip_text = "Resume or end the live game using its session disk first"
	if computer != null:
		var lobby := ""
		var party: Array = []
		if net.is_joined() or net.is_hosting():
			party = net.party(match_preferences.human, match_preferences.bots)
			var humans := party.filter(func(seat): return seat.kind in ["host", "player"])
			lobby = "[READY] WAITING FOR PLAYERS" if net.is_ready() else "[NET] PRESS PLAY TO READY  %d/%d READY" % [humans.filter(func(seat): return seat.ready).size(), humans.size()]
		computer.set_console_status(status_message, online, lobby, party, net.is_ready() and not busy)
		_update_home_terminals()
	if status_label != null:
		status_label.text = "Starting your Commander game…" if busy else (status_message if not status_message.is_empty() else ("Ready" if online else "Connecting to Forge…"))
		if ending_session and end_visual_done: status_label.text = "ENGINE CLEANUP PENDING"
		elif parked and not busy: status_label.text = "LIVE GAME SET ASIDE - SELECT SESSION DISK"
		elif (net.is_joined() or net.is_hosting()) and not busy: status_label.text = "READY - WAITING FOR ALL PLAYERS" if net.is_ready() else "ONLINE LOBBY - PRESS PLAY TO READY UP"

func _show_confirmation() -> void:
	# Confirmations can open over home, the editor, settings or a parked game.
	# Give them a modal surface of their own using this device's selected scale.
	var surface := ScaledSurface.new()
	surface.z_index = 500
	surface.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(surface)
	surface.attach(confirm)
	confirm.tree_exited.connect(func():
		if is_instance_valid(surface): surface.queue_free())
	confirm.popup_centered()

func _request_quit() -> void:
	if busy: return
	if is_instance_valid(confirm) and confirm.visible: return
	var unsaved: bool = editor != null and editor.dirty
	if game == null and not unsaved:
		get_tree().quit()
		return
	confirm = preload("res://scripts/app/GameConfirm.gd").new()
	confirm.title = "Quit Forge?"
	confirm.dialog_text = ("There are unsaved deck edits. Quit discards those changes.\n" if unsaved else "") + (("Quitting concedes your seat in this online game." if remote_game else ("Quitting ends the game for everyone at your table." if online_table else "Quitting ends your current game.")) if game != null else "")
	confirm.ok_button_text = "Quit"
	confirm.cancel_button_text = "Keep open"
	confirm.confirmed.connect(func():
		confirm.hide()
		if remote_game and game != null:
			remote_store.clear()
			game.adapter.leave_table()
			get_tree().quit()
			return
		if game != null and online:
			busy = true
			quit_after_stop = true
			_request("match.stop", {"session": session})
		else: get_tree().quit()
		confirm.queue_free())
	confirm.canceled.connect(func(): confirm.hide(); confirm.queue_free())
	_show_confirmation()

func _restore_remote_session() -> void:
	remote_resume = remote_store.read()
	if remote_resume.is_empty(): return
	remote_game = true
	remote_token = remote_resume.token
	match_deck = remote_resume.deck.duplicate(true)
	parked = true
	if is_instance_valid(computer): computer.set_session_info(_session_info())

func _remote_disk_info(state: Dictionary) -> Dictionary:
	var players: Array = state.get("players", [])
	return {"name": match_deck.get("name", "Commander"), "turn": state.get("game", {}).get("turn", 1), "phase": state.get("game", {}).get("phase", ""), "life": players[0].get("life", 40) if not players.is_empty() else 40, "reconnect": true, "decision": "Rejoin while the host is still running. Disconnected seats are held for up to five minutes."}

func _save_remote_session() -> void:
	if remote_store.save(remote_resume) != OK:
		push_warning("Could not save online session recovery data.")

func _remember_remote_snapshot(state: Dictionary) -> void:
	if not remote_game or not state.get("connectionReady", false): return
	if state.get("game", {}).get("gameOver", false):
		remote_store.clear()
		remote_resume.clear()
		return
	if remote_resume.is_empty(): return
	var next := remote_resume.duplicate(true)
	next.session_id = state.get("sessionId", "")
	next.deck = {"id": match_deck.get("id", ""), "name": match_deck.get("name", "Commander")}
	next.info = _remote_disk_info(state)
	if next != remote_resume:
		remote_resume = next
		_save_remote_session()

func _forget_remote_session() -> void:
	busy = true
	ending_session = true
	_clear_ended_match()
	end_cleanup_done = true
	await computer.format_session_disk(func(): return true)
	end_visual_done = true
	ending_session = false
	busy = false
	show_menu()
