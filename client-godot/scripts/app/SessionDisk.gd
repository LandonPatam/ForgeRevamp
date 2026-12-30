extends "res://scripts/app/DeckConsole.gd"
## The game set aside, on the computer's own screen: what is waiting, Resume and
## End Game. The console behind it keeps only its search bar. The session's
## floppy rests partway out of the drive (ComputerWorld.park_disk).
signal resume_requested
signal end_requested
const RESUME_RECT := Rect2(64, 392, 640, 104)
const END_RECT := Rect2(64, 516, 640, 60)
## The session floppy's plastic.
const SHELL := Color("587e89")
var info: Dictionary = {}
var resume_button: Button
var end_button: Button
## Paints the session floppy's blank face for the 3D disk; never shown itself.
var disk: Control

func _ready() -> void:
	super()
	disk = preload("res://scripts/app/DeckCartridge.gd").new()
	disk.deck = {"id": "session", "cover": {}}
	disk.hide()
	add_child(disk)
	disk.shell_color = SHELL
	disk.face_material.set_shader_parameter("shell_color", SHELL)
	resume_button = _key(RESUME_RECT, 42, DARK, DIM, INK)
	resume_button.pressed.connect(func(): resume_requested.emit())
	end_button = _key(END_RECT, 26, DIM, Color(PANEL, 0.75), Color(EDGE, 0.55))
	end_button.pressed.connect(func(): end_requested.emit())
	resized.connect(_fit_keys)
	update_info(info)
	_fit_keys()

func _key(rect: Rect2, font_size: int, ink: Color, fill: Color, hot: Color) -> Button:
	var button := Button.new()
	button.set_meta("design", rect)
	button.focus_mode = Control.FOCUS_NONE
	button.add_theme_font_size_override("font_size", font_size)
	for state in ["normal", "hover", "pressed", "disabled"]:
		var box := StyleBoxFlat.new()
		box.bg_color = hot if state == "hover" else fill.darkened(0.2) if state == "pressed" else fill
		box.border_color = EDGE
		box.set_border_width_all(2)
		button.add_theme_stylebox_override(state, box)
		button.add_theme_color_override("font_color" if state == "normal" else "font_%s_color" % state, INK if state == "hover" and hot != INK else ink)
	add_child(button)
	return button

func _fit_keys() -> void:
	for button in [resume_button, end_button]:
		var rect: Rect2 = button.get_meta("design")
		button.position = rect.position * size / DESIGN_SIZE
		button.size = rect.size * size / DESIGN_SIZE

func set_locked(value: bool) -> void:
	resume_button.disabled = value
	end_button.disabled = value

func update_info(value: Dictionary) -> void:
	info = value.duplicate(true)
	if resume_button == null: return
	var reconnect: bool = info.get("reconnect", false)
	resume_button.text = "REJOIN GAME" if reconnect else "RESUME GAME"
	end_button.text = "FORGET SESSION" if reconnect else "END GAME"
	resume_button.tooltip_text = str(info.get("decision", "Resume the same live game"))
	queue_redraw()

func _draw() -> void:
	text_bounds.clear()
	draw_set_transform(Vector2.ZERO, 0, size / DESIGN_SIZE)
	for x in [66, 88]: draw_rect(Rect2(x, 80, 13, 42), INK)
	_text("ONLINE GAME" if info.get("reconnect", false) else "GAME PAUSED", Vector2(120, 119), 50, INK, 584)
	draw_line(Vector2(64, 146), Vector2(704, 146), EDGE, 2)
	_text(str(info.get("name", "Commander")).to_upper(), Vector2(64, 200), 38)
	var stats_row := [["TURN", str(int(info.get("turn", 1))), 64, 120], ["PHASE", str(info.get("phase", "")).to_upper(), 210, 310], ["YOUR LIFE", str(int(info.get("life", 40))), 548, 156]]
	for cell in stats_row:
		_text(cell[0], Vector2(cell[2], 252), 24, DIM, cell[3])
		_text(cell[1] if not cell[1].is_empty() else "-", Vector2(cell[2], 298), 40, INK, cell[3])
	draw_line(Vector2(64, 324), Vector2(704, 324), EDGE, 2)
	_text("THE HOST MUST STILL BE RUNNING" if info.get("reconnect", false) else "YOUR TABLE IS WAITING AS YOU LEFT IT", Vector2(64, 364), 26, DIM)
	draw_set_transform(Vector2.ZERO)
