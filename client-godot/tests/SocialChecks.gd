extends SceneTree

const Session = preload("res://scripts/app/SocialSession.gd")
const Terminal = preload("res://scripts/app/HomeTerminal.gd")
var failed := false

func _initialize() -> void:
	run.call_deferred()

func wait_for(predicate: Callable, label: String) -> void:
	var deadline := Time.get_ticks_msec() + 6000
	while not predicate.call():
		if Time.get_ticks_msec() > deadline:
			push_error("Timed out: " + label)
			failed = true
			quit(1)
			return
		await process_frame

func make_session(path: String) -> Node:
	var node := Session.new()
	node.local_test = true
	node.path = path
	root.add_child(node)
	return node

func run() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() != 3:
		quit(2)
		return
	var suffix := Crypto.new().generate_random_bytes(5).hex_encode()
	var path := "user://social-test-" + suffix
	var a := make_session(path)
	var b := make_session(path + "-b")
	var terminal := Terminal.new()
	terminal.size = Vector2(320, 450)
	root.add_child(terminal)
	terminal.extent_changed.connect(func(): terminal.size_friends_extension(450))
	terminal.open_friends(a, {"avatar": 0})
	var panel = terminal.friends_panel
	panel._toggle()
	panel.host.text = "127.0.0.1:" + args[0]
	panel.username.text = "A" + suffix
	panel.password.text = "temporary-pass-" + suffix
	panel.code.text = args[1]
	panel.submit.pressed.emit()
	await wait_for(func(): return not a.me.is_empty(), "registration")
	if failed: return
	assert(panel.password.text.is_empty() and panel.contacts.visible)
	assert(not FileAccess.get_file_as_string(path).contains("temporary-pass-"))
	b.sign_in(panel.host.text, "B" + suffix, "temporary-pass-" + suffix, args[2], true, false, 2)
	await wait_for(func(): return not b.me.is_empty(), "second account")
	if failed: return
	panel.target.text = b.me.name
	panel._add()
	await wait_for(func(): return b.people.size() == 1, "friend request")
	if failed: return
	b.send("accept", a.me.name)
	b.set_activity("In a game")
	await wait_for(func(): return a.people.size() == 1 and a.people[0].get("activity") == "In a game", "presence")
	if failed: return
	assert(panel.roster.get_child_count() == 1 and panel.docked)
	terminal.set_friends_open(false)
	await wait_for(func(): return not terminal.friends_scroll.visible, "collapse retains the signed-in session")
	if failed: return
	assert(not a.me.is_empty())
	terminal.open_friends(a, {"avatar": 0})
	assert(panel == terminal.friends_panel and panel.contacts.visible)
	assert(not FileAccess.get_file_as_string(b.path).contains("session="))
	terminal.queue_free()
	a.socket.close()
	a.queue_free()
	await process_frame
	var restored := make_session(path)
	await wait_for(func(): return restored.me.get("name") == "A" + suffix, "remembered login")
	if failed: return
	restored.logout()
	await wait_for(func(): return restored.me.is_empty(), "logout")
	if failed: return
	assert(not FileAccess.get_file_as_string(path).contains("session="))
	b.logout()
	await wait_for(func(): return b.me.is_empty(), "second logout")
	for file in [path, path + "-b"]:
		if FileAccess.file_exists(file): DirAccess.remove_absolute(ProjectSettings.globalize_path(file))
	print("PASS: Godot registration, presence, remembered login and logout")
	quit(0)
