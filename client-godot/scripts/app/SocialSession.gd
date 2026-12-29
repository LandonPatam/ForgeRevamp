extends Node
## Optional social connection, independent of the library and live match sockets.
signal changed
## A party button on a friend's row: "invite", "join" or "decline". Application owns the lobby.
signal party_pressed(friend: String, action: String)
## A friend's invitation just arrived.
signal invited_by(friend: String)
var server := ""
var me: Dictionary = {}
var people: Array = []
## Friend name -> the party button their row offers, set by Application from the lobby's state.
var party_actions: Dictionary = {}
var status := "Offline"
var activity := "Menu"
var connecting := false
var token := ""
var path := "user://social.cfg"
var local_test := false
var socket: WebSocketPeer
var pending: Dictionary = {}
var retry_at := 0
var deadline := 0
var heartbeat := 0
var logging_out := false

func _ready() -> void:
	var config := ConfigFile.new()
	if config.load(path) == OK:
		server = str(config.get_value("social", "server", ""))
		token = str(config.get_value("social", "session", ""))
		if not token.is_empty() and _valid_server(server): _resume()

func _valid_server(host: String) -> bool:
	if local_test and host.begins_with("127.0.0.1:"): return true
	var pattern := RegEx.new()
	pattern.compile("^[a-z0-9-]+[.][a-z0-9-]+[.]ts[.]net$")
	return pattern.search(host) != null

func _store() -> void:
	var config := ConfigFile.new()
	config.set_value("social", "server", server)
	if not token.is_empty(): config.set_value("social", "session", token)
	var tmp := path + ".tmp"
	var saved := config.save(tmp)
	if saved == OK and OS.get_name() != "Windows":
		saved = FileAccess.set_unix_permissions(tmp, 384) # owner read/write
	if saved != OK or DirAccess.rename_absolute(ProjectSettings.globalize_path(tmp), ProjectSettings.globalize_path(path)) != OK:
		if FileAccess.file_exists(tmp): DirAccess.remove_absolute(ProjectSettings.globalize_path(tmp))
		status = "Could not update remembered login on this device."

func sign_in(host: String, name_value: String, password: String, code: String, register: bool, remember: bool, avatar: int) -> void:
	if socket != null: return
	host = host.strip_edges().to_lower().trim_prefix("https://").trim_suffix("/")
	if not _valid_server(host):
		status = "Enter the Mac Mini's full Tailscale hostname."
		changed.emit()
		return
	server = host
	token = ""
	_open({"op":"register" if register else "login", "name":name_value.strip_edges(), "password":password,
		"invite":code.strip_edges(), "remember":remember, "avatar":avatar})

func _resume() -> void:
	_open({"op":"resume", "token":token})

func _open(request: Dictionary) -> void:
	retry_at = 0
	pending = request
	connecting = true
	status = "Connecting…"
	socket = WebSocketPeer.new()
	socket.inbound_buffer_size = 512 * 1024
	deadline = Time.get_ticks_msec() + 18000
	var prefix := "ws://" if local_test and server.begins_with("127.0.0.1:") else "wss://"
	if socket.connect_to_url(prefix + server + "/ws") != OK: _lost()
	else: changed.emit()

func send(op: String, target := "", avatar := 0) -> void:
	if me.is_empty() or socket == null or socket.get_ready_state() != WebSocketPeer.STATE_OPEN: return
	status = "Connected"
	socket.send_text(JSON.stringify({"op":op, "target":target, "avatar":avatar}))

## Offers a seat at this host's lobby. Only that friend receives the address.
func invite(target: String, address: String, lan: String) -> void:
	if me.is_empty() or socket == null or socket.get_ready_state() != WebSocketPeer.STATE_OPEN: return
	status = "Connected"
	socket.send_text(JSON.stringify({"op":"invite", "target":target, "address":address, "lan":lan}))

func set_party_actions(value: Dictionary) -> void:
	if value == party_actions: return
	party_actions = value
	changed.emit()

func friend(name_value: String) -> Dictionary:
	for person in people:
		if person.name == name_value and person.kind == "friend": return person
	return {}

func logout() -> void:
	token = ""
	retry_at = 0
	_store()
	if FileAccess.file_exists(path): DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	if not me.is_empty() and socket != null:
		send("logout")
		logging_out = true
		deadline = Time.get_ticks_msec() + 3000
	else: _lost("Signed out")

func _lost(reason := "Server offline") -> void:
	if socket != null: socket.close()
	socket = null
	pending.clear()
	me = {}
	people = []
	connecting = false
	status = "Signed out locally" if logging_out and reason != "Signed out" else reason
	logging_out = false
	if not token.is_empty(): retry_at = Time.get_ticks_msec() + 15000
	changed.emit()

func _process(_delta: float) -> void:
	var now := Time.get_ticks_msec()
	if socket == null:
		if retry_at > 0 and now >= retry_at: _resume()
		return
	socket.poll()
	if socket.get_ready_state() == WebSocketPeer.STATE_OPEN and not pending.is_empty():
		socket.send_text(JSON.stringify(pending))
		pending.clear()
	while socket != null and socket.get_available_packet_count() > 0:
		var packet = JSON.parse_string(socket.get_packet().get_string_from_utf8())
		if packet is Dictionary: _message(packet)
	if socket == null: return
	if socket.get_ready_state() == WebSocketPeer.STATE_CLOSED or ((connecting or logging_out) and now > deadline):
		_lost()
		return
	if not me.is_empty() and now >= heartbeat and not logging_out:
		socket.send_text(JSON.stringify({"op":"presence", "activity":activity}))
		heartbeat = now + 20000

func set_activity(value: String) -> void:
	if activity != value:
		activity = value
		heartbeat = 0

func _message(packet: Dictionary) -> void:
	match packet.get("type"):
		"authenticated":
			if not str(packet.get("token", "")).is_empty(): token = packet.token
			status = "Connected"
			_store()
		"state":
			var known := people.filter(func(person): return person.has("party")).map(func(person): return person.name)
			me = packet.me
			people = packet.people
			connecting = false
			changed.emit()
			for person in people:
				if person.has("party") and person.name not in known: invited_by.emit(person.name)
		"expired", "signed_out":
			token = ""
			_store()
			_lost("Signed out" if packet.type == "signed_out" else "Session expired. Sign in again.")
		"error":
			status = str(packet.message)
			if status == "Unknown request.": status = "The friends server needs an update before it can send invites."
			if connecting: _lost(status)
			else: changed.emit()

func _exit_tree() -> void:
	if socket != null: socket.close()
