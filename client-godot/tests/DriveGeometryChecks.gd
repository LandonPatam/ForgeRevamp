extends SceneTree
## Local procedural fixture: the home console with sample content on every screen,
## no engine or installed deck data.
const Computer = preload("res://scripts/app/ComputerMenu.gd")
const Terminal = preload("res://scripts/app/HomeTerminal.gd")
class FixtureImages extends Node:
	signal available(key: String)
	var made := {}
	func request_texture(data: Dictionary) -> Texture2D:
		var key := str(data.get("key", ""))
		if key.is_empty(): return null
		if not made.has(key):
			var picture := Image.create(244, 340, false, Image.FORMAT_RGB8)
			var hue := float(key.to_int()) * 0.13
			for y in 340:
				for x in 244: picture.set_pixel(x, y, Color.from_hsv(fmod(hue + y / 1400.0, 1.0), 0.55, 0.25 + 0.6 * absf(sin(x * 0.03 + y * 0.02))))
			made[key] = ImageTexture.create_from_image(picture)
		return made[key]
var computer: Control

func _until(condition: Callable) -> void:
	var limit := Time.get_ticks_msec() + 6000
	while not condition.call() and Time.get_ticks_msec() < limit: await process_frame
	assert(condition.call(), "Console fixture reached its expected stage")

func _initialize() -> void:
	_run.call_deferred()

func _frames() -> void:
	await process_frame
	await process_frame
	await RenderingServer.frame_post_draw

func _capture(name: String) -> void:
	await _frames()
	root.get_texture().get_image().save_png("res://artifacts/" + name + ".png")

func _run() -> void:
	computer = Computer.new()
	var images := FixtureImages.new()
	root.add_child(images)
	computer.images = images
	computer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.add_child(computer)
	computer.party_terminal = Terminal.new()
	computer.friends_terminal = Terminal.new()
	computer.friends_terminal.setup(true)
	computer.mount_terminal(computer.party_terminal, "Party")
	computer.mount_terminal(computer.friends_terminal, "Friends")
	computer.cabinet_key("host", "Host", func(): pass)
	computer.cabinet_key("join", "Join", func(): computer.party_terminal.set_join_open(not computer.party_terminal.join_open))
	computer.cabinet_key("manage", "Manage friends", func(): pass)
	computer.party_terminal.configure_join("100.64.0.1")
	computer.party_terminal.present([
		{"name": "Kleen", "kind": "host", "ready": true, "you": true, "avatar": 3, "portrait": ""},
		{"name": "Bot 1", "kind": "bot", "ready": true, "act": "bot", "avatar": 8, "portrait": ""},
		{"name": "Maya", "kind": "player", "ready": false, "avatar": 12, "portrait": ""},
		{"name": "OPEN SEAT", "kind": "open", "ready": false, "act": "add"}], "2/3 ready  ·  100.64.0.7:7779")
	computer.friends_terminal.present([
		{"name": "Maya", "kind": "friend", "activity": "In a lobby", "action": ""},
		{"name": "Rune", "kind": "friend", "activity": "Menu", "action": "invite"},
		{"name": "Test Mac", "kind": "friend", "activity": "Offline", "action": ""}], "2 online  ·  Kleen", true)
	computer.party_count = 3
	computer.world.set_play_enabled(true)
	var decks: Array = []
	for index in 9: decks.append({"id": "deck%d" % index, "name": ["Tidelands", "Sunstone", "Orbit", "Wildwood", "Dusk", "Aurora", "Nightfall", "Cinder", "Ember Peak"][index], "source": "custom", "cover": {"key": str(index + 1), "name": "Card"}})
	computer.present_menu()
	computer.set_decks(decks, "deck0")
	computer.console.present({"name": "Tidelands", "legal": true, "sections": {"Commander": [{"name": "Atraxa, Praetors' Voice", "typeLine": "Legendary Creature", "manaValue": 4, "colorIdentity": 23}], "Main": [{"name": "A", "quantity": 24, "typeLine": "Creature", "manaValue": 3}, {"name": "B", "quantity": 11, "typeLine": "Instant", "manaValue": 2}, {"name": "L", "quantity": 37, "typeLine": "Land"}]}}, 3, false, "Tidelands")
	computer.console.set_status("READY", true)
	for dimensions in [Vector2i(1280, 800), Vector2i(1920, 800), Vector2i(1600, 1000)]:
		root.size = dimensions
		await create_timer(0.6).timeout
		assert(Rect2(Vector2.ZERO, computer.size).encloses(computer.computer_rect()), "The whole console fits the window")
		for title in computer.screens:
			var at: Vector2 = computer.world.window_point(computer.world.screen_point(Vector2(0.3, 0.7), title))
			assert(computer.world.screen_uv(at, title).distance_to(Vector2(0.3, 0.7)) < 0.002, "Pointing follows every curved tube")
		await _capture("drive-after-%dx%d" % [dimensions.x, dimensions.y])
	# Live glass must sit where the photograph shows it (photograph pixels).
	for expected in [["Main", Vector2(1153.5, 422.5)], ["Party", Vector2(532.5, 481.5)], ["Friends", Vector2(2027.5, 381)], ["Deck", Vector2(1280, 1118)]]:
		assert(computer.world.photo_point(computer.world.screen_point(Vector2(0.5, 0.5), expected[0])).distance_to(expected[1]) < 14.0, "Live glass stays registered with the photograph: " + str(computer.world.photo_point(computer.world.screen_point(Vector2(0.5, 0.5), expected[0]))))
	if not "--quick" in OS.get_cmdline_user_args(): await _behavior(decks[0])
	print("PASS: drive geometry captures")
	quit()

func _behavior(deck: Dictionary) -> void:
	# The lens comes closer for a menu, and rests again after it.
	computer.party_terminal.set_join_open(true)
	await _until(func(): return computer.nearness == 1.0)
	await create_timer(0.2).timeout
	await _capture("drive-join")
	computer.party_terminal.set_join_open(false)
	await _until(func(): return computer.nearness == 0.0)
	# PLAY reads the deck straight in; no floppy is involved.
	computer.begin_launch(deck, {"human": {"name": "You"}, "bots": []})
	await _until(func(): return is_instance_valid(computer.boot_log) and computer.boot_log.active)
	await create_timer(0.9).timeout
	assert(computer.phase == "loading" and computer.inserted and computer.world.drive_log_active, "PLAY goes straight to loading")
	await _capture("drive-loading")
	computer.reset_launch()
	computer.set_session_info({"name": "Tidelands", "turn": 7, "phase": "Main 1", "life": 32})
	await create_timer(0.3).timeout
	assert(computer.session_disk.is_visible_in_tree(), "A paused game shows on the monitor")
	await _capture("drive-paused")
	print("PASS: registration, pointing, closer view, launch and pause")
