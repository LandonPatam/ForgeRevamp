extends RefCounted

func run(app: Control, driver: RefCounted, baseline: bool) -> void:
	var menu: Control = app.computer
	menu.set_decks_enabled(false)
	var prefix := "night-before" if baseline else "night-after"
	for dimensions in [Vector2i(1600, 1000), Vector2i(1280, 800), Vector2i(1920, 800)]:
		app.get_window().size = dimensions
		await app.get_tree().create_timer(0.3).timeout
		await driver.capture("%s-%dx%d" % [prefix, dimensions.x, dimensions.y])
	if not baseline:
		for cycle in range(4):
			menu.set_dark_mode(cycle % 2 == 0, true, false)
			await app.get_tree().create_timer(0.09).timeout
			assert(is_equal_approx(menu.darkness, 1.0), "The editor's room light never brightens the photographed home")
		print("HOME FRAME TIMING ms: ", await _timing(app))
	print("PASS: night lighting captures")
	app.get_tree().quit()

func _timing(app: Control) -> Dictionary:
	var samples: Array[float] = []
	var previous := Time.get_ticks_usec()
	for frame in range(120):
		await RenderingServer.frame_post_draw
		var now := Time.get_ticks_usec()
		if frame > 8: samples.append((now - previous) / 1000.0)
		previous = now
	samples.sort()
	return {"median": samples[samples.size() / 2], "p95": samples[int(samples.size() * 0.95)]}
