extends RefCounted

class DiskTable extends Control:
	var snapshot: Dictionary = {}
	var sent := ""
	func _intent(action: String) -> void:
		sent = action

## Online lobby ready screen: who is ready, who we wait for, from the host's and a joiner's view.
func run(ui: Control, directory: String = "") -> void:
	var net = preload("res://scripts/app/OnlineSession.gd").new()
	net.role = "hosting"
	net.host_status = {"hostReady": true, "players": [{"id": 2, "name": "Kleen", "ready": false}, {"id": 3, "name": "Mags", "ready": true}]}
	var party: Array = net.party({"name": "Landon"}, [{"name": "AI 1"}])
	assert(party.map(func(seat): return seat.kind) == ["host", "bot", "player", "player"], "Host sees itself, its bots and joined players")
	assert(party[0].you and party[0].ready and party[1].ready and not party[2].ready, "Bots never need confirmation")
	net.host_status = {"lan": "192.168.1.20", "public": "", "findingPublic": true}
	assert(net.share_address().is_empty(), "The LAN address is never offered while the public one is being looked up")
	net.host_status = {"lan": "192.168.1.20", "public": "203.0.113.7", "findingPublic": false}
	assert(net.share_address() == "203.0.113.7" and not net.shares_lan_only(), "Friends get the public address")
	net.host_status = {"lan": "192.168.1.20", "public": "", "findingPublic": false}
	assert(net.share_address() == "192.168.1.20" and net.shares_lan_only(), "A failed lookup falls back to the LAN address, marked as such")
	net.role = "joined"
	net.you = 2
	net.open_seats = 1
	net.roster = [{"kind": "host", "name": "Landon", "ready": true}, {"kind": "player", "id": 2, "name": "Kleen", "ready": true}, {"kind": "player", "id": 3, "name": "Mags", "ready": false}]
	var joined: Array = net.party()
	assert(joined.size() == 4 and joined[1].you and not joined[0].you and joined[3].kind == "open", "A joiner sees the host, marks itself and lists open seats")
	net.free()

	var backdrop := ColorRect.new()
	backdrop.color = Color.BLACK
	backdrop.z_index = 140
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	ui.add_child(backdrop)
	var console: Control = preload("res://scripts/app/DeckConsole.gd").new()
	backdrop.add_child(console)
	console.position = Vector2(40, 40)
	console.size = Vector2(1024, 744)
	console.present({"name": "Green machine", "legal": true, "sections": {"Commander": [{"name": "Omnath, Locus of Mana"}]}}, 4, false)
	console.set_status("", true, "[READY] WAITING FOR PLAYERS")
	console.set_party(party, true)
	assert(console.lobby_ready and console.is_processing(), "Pressing PLAY in a lobby switches the CRT to the ready screen")
	if not directory.is_empty():
		await ui._save_frame(directory.path_join("ready-screen-waiting.png"))
		var all_ready := party.map(func(seat): return seat.merged({"ready": true}, true))
		console.set_party(all_ready, true)
		await ui._save_frame(directory.path_join("ready-screen-all.png"))
	console.set_party(party, false)
	assert(not console.lobby_ready, "Not ready keeps the normal disk dashboard")
	backdrop.queue_free()
	var app = load("res://scripts/app/Application.gd").new()
	var dialog := preload("res://scripts/app/GameConfirm.gd").new()
	dialog.save_info = {"turn":12, "players":3, "saved":"1798400000000"}
	dialog.save_info.choices = [
		{"id":"1798400000000", "automatic":false, "turn":12, "saved":"1798400000000", "player":"One"},
		{"id":"auto-1798300000000", "automatic":true, "turn":9, "saved":"1798300000000", "player":"Two"}]
	ui.add_child(dialog)
	dialog.popup_centered()
	await ui.get_tree().process_frame
	var floppy = dialog.message.get_parent().get_child(0)
	assert("SAVE DISK" in floppy.printed.text and not floppy.end_button.visible)
	assert(floppy.state_lines[1].text == "3 PLAYERS")
	var picker: OptionButton = dialog.find_child("RecoveryPoints", true, false)
	picker.item_selected.emit(1)
	assert(dialog.save_info.id == "auto-1798300000000" and dialog.heading.text == "Resume turn 9?")
	assert("AUTOSAVE" in floppy.printed.text and floppy.state_lines[0].text == "TURN 9")
	picker.item_selected.emit(0)
	assert(dialog.save_info.id == "1798400000000" and "SAVE DISK" in floppy.printed.text)
	dialog.queue_free()
	var table := DiskTable.new()
	ui.add_child(table)
	app.game = table
	app.save_button = Button.new()
	table.add_child(app.save_button)
	table.snapshot = {"diskStatus":"waiting", "diskReady":1, "diskSeats":3, "diskMeReady":false,
		"game":{"turn":12}, "connectionReady":true}
	app._disk_state(table.snapshot)
	assert(app.save_prompt.visible and "1 / 3" in app.save_prompt.message.text and not app.save_prompt.allow_escape)
	app.save_prompt.ok.pressed.emit()
	assert(table.sent == "diskReady")
	table.snapshot.diskMeReady = true
	app._disk_state(table.snapshot)
	assert(app.save_prompt.ok.disabled)
	table.snapshot.diskStatus = "verifying"
	app._disk_state(table.snapshot)
	assert(not app.save_prompt.cancel.visible and app.save_prompt.ok.disabled)
	table.snapshot.diskStatus = "saved"
	app._disk_state(table.snapshot)
	app.save_prompt.cancel.pressed.emit()
	assert(table.sent == "diskCancel")
	app._disk_state({"canSaveDisk":true, "connectionReady":true})
	assert(app.save_prompt == null and app.save_button.visible and not app.save_button.disabled)
	table.queue_free()
	# Opened while the table is still behind the CRT, its fade must not become its resting opacity.
	ui.set_transition_preview(true)
	var early: Control = preload("res://scripts/app/GameConfirm.gd").new()
	ui.add_child(early)
	early.popup_centered()
	for index in range(3):
		await ui.get_tree().process_frame
		ui._sync_transition_preview()
	await ui.get_tree().create_timer(0.3).timeout
	ui.set_transition_preview(false)
	assert(is_equal_approx(early.modulate.a, 1.0), "A prompt opened during the reveal ends fully solid, not at %.2f" % early.modulate.a)
	early.queue_free()
	app.free()
	var settings := preload("res://scripts/app/MatchSettings.gd").new()
	settings.value = preload("res://scripts/app/MatchPreferences.gd").defaults()
	settings.size = Vector2(1280, 720)
	ui.add_child(settings)
	await ui.get_tree().process_frame
	var frequency: OptionButton = settings.find_child("AutosaveFrequency", true, false)
	var history: OptionButton = settings.find_child("AutosaveHistory", true, false)
	assert(frequency.selected == 1 and history.selected == 1)
	assert(history.get_global_rect().end.x <= settings.get_global_rect().end.x)
	frequency.item_selected.emit(0)
	assert(history.disabled and settings.value.autosave == "off")
	frequency.item_selected.emit(2)
	history.item_selected.emit(2)
	assert(not history.disabled and settings.value.autosave == "rotation" and settings.value.autosaveKeep == 5)
	settings.queue_free()
	print("PASS: autosave defaults, frequency, history and manual disk selection")
	print("PASS: Save Disk ready gate, verification lock and continue playing")
	await ui.get_tree().process_frame
	print("PASS: online ready screen lists ready seats, waiting players and open seats for host and joiner")
