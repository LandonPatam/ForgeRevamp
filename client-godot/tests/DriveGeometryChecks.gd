extends SceneTree
## Local procedural fixture: same home camera, no engine or installed deck data.
const Computer = preload("res://scripts/app/ComputerMenu.gd")
class FixtureImages extends Node:
	signal available(key: String)
	func request_texture(_data: Dictionary) -> Texture2D: return null
var computer: Control
var prefix := "drive-after"

func _until(condition: Callable) -> void:
	var limit := Time.get_ticks_msec() + 6000
	while not condition.call() and Time.get_ticks_msec() < limit: await process_frame
	assert(condition.call(), "Drive fixture motion reached its expected stage")

func _initialize() -> void:
	_run.call_deferred()

func _frames() -> void:
	await process_frame
	await process_frame
	await RenderingServer.frame_post_draw

func _capture(name: String) -> void:
	await _frames()
	var frame := root.get_texture().get_image()
	frame.save_png("res://artifacts/" + name + ".png")
	var center: Vector2 = computer.world.window_point(computer.world.DRIVE_CENTER)
	frame.get_region(Rect2i(Rect2(center - Vector2(130, 60), Vector2(260, 120)))).save_png("res://artifacts/" + name + "-detail.png")

func _run() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg == "--drive-before": prefix = "drive-before"
	computer = Computer.new()
	var images := FixtureImages.new()
	root.add_child(images)
	computer.images = images
	computer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.add_child(computer)
	computer.present_menu()
	computer.console.present({"name": "DRIVE ALIGNMENT", "sections": {"Commander": [], "Main": []}}, 3, false, "DRIVE ALIGNMENT")
	for dimensions in [Vector2i(1280, 800), Vector2i(1600, 1000)]:
		root.size = dimensions
		await _frames()
		await _capture("%s-%dx%d" % [prefix, dimensions.x, dimensions.y])
	if prefix == "drive-after": await _motion_checks()
	print("PASS: drive geometry captures")
	quit()

func _motion_checks() -> void:
	var world: Node3D = computer.world
	assert(world.SLOT_WIDTH - world.DISK_SIZE > 0.04 and world.SLOT_WIDTH - world.DISK_SIZE < 0.08, "The disk has small clearance in its slot")
	# Live parts must sit where the photograph shows them (photograph pixels).
	for expected in [[world.PLAY_DIAL, Vector2(1831.96, 489.825)], [world.DECK_DIAL, Vector2(1715.53, 485.95)], [world.BRIGHT_DIAL, Vector2(1804.02, 225.15)]]:
		assert(world.photo_point(world.dials[expected[0]].position + Vector3(0, 0, 0.14)).distance_to(expected[1]) < 2.0, "Knobs stay registered with the baked cabinet")
	var deck := {"id": "drive-fixture", "name": "Drive alignment", "cover": {}, "sections": {}}
	computer.set_decks([deck], "drive-fixture")
	var contact: float = world.PLATE_Z + world.DISK_SIZE * 0.5
	for dimensions in [Vector2i(1280, 800), Vector2i(1600, 1000)]:
		root.size = dimensions
		for path in ["play", "resume"]:
			computer.reset_launch()
			var name := "drive-%s-%dx%d" % [path, dimensions.x, dimensions.y]
			if path == "play":
				await _frames()
				computer.begin_launch(deck, {"human": {"name": "You"}, "bots": []})
				await _until(func(): return world.disk.visible and world.disk.position.z < contact + 0.35)
				_assert_alignment(world)
				await _capture(name + "-aligned")
				await _until(func(): return world.disk.position.z < contact - 0.02)
				_assert_alignment(world)
				await _capture(name + "-contact")
			else:
				computer.set_session_info({"name": "Drive alignment", "turn": 7, "phase": "Main 1", "life": 32})
				await _frames()
				assert(world.parked and world.disk.visible and computer.session_disk.is_visible_in_tree(), "A paused game rests its disk in the drive")
				var front: Vector2 = world.window_point(world.disk.to_global(Vector3(0.5, 0, 0)))
				var slot: Vector2 = world.window_point(world.DRIVE_CENTER)
				assert(front.y > slot.y + 6.0 and computer.slot_button.get_global_rect().has_point((front + slot) * 0.5), "The resting disk shows its face and can be clicked")
				await _capture(name + "-parked")
				computer.insert_session_disk()
				await _until(func(): return not world.parked)
			await _until(func(): return not world.disk.visible)
			computer.reset_launch()
			# The reverse trip uses the same slot, and lands on the carousel copy.
			var cover := Rect2(100, 200, 180, 180)
			world.eject_deck(cover, 0.0)
			await _until(func(): return world.disk.position.z > world.PLATE_Z)
			var landed := [Vector2.ZERO, 0.0]
			while world.disk.visible:
				landed = [world.window_point(world.disk.position), world.window_point(world.disk.to_global(Vector3(0.5, 0, 0))).distance_to(world.window_point(world.disk.to_global(Vector3(-0.5, 0, 0))))]
				await process_frame
			assert(landed[0].distance_to(cover.get_center()) < 6.0 and absf(landed[1] - cover.size.x) < 6.0, "The ejected disk lands on its carousel copy: " + str(landed))
			computer.set_session_info({})
	print("PASS: registration, early alignment, drive clearance and landing for play/resume/ejection")

func _assert_alignment(world: Node3D) -> void:
	assert((world.disk.quaternion * Vector3.LEFT).dot(Vector3.FORWARD) > 0.99999 and (world.disk.quaternion * Vector3.BACK).dot(Vector3.UP) > 0.99999, "Disk finishes turning before the straight feed")
	assert(absf(world.disk.position.x - world.DRIVE_CENTER.x) < 0.0001 and absf(world.disk.position.y - world.DRIVE_CENTER.y) < 0.0001, "Feed follows the slot's axis")
