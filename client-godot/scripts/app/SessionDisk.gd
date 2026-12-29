extends Control
signal resume_requested
signal end_requested
const Cartridge = preload("res://scripts/app/DeckCartridge.gd")
const P = preload("res://scripts/ui/Palette.gd")
var images: Node
var info: Dictionary = {}
var disk: Control
var resume_button: Button
var end_button: Button
var printed: Label
var details: Label
var state_lines: Array[Label] = []
const STATE_Y := [260.0, 294.0, 328.0, 394.0]

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	resume_button = Button.new()
	resume_button.text = ""
	resume_button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	for state in ["normal", "hover", "pressed", "focus", "disabled"]:
		resume_button.add_theme_stylebox_override(state, StyleBoxEmpty.new())
	resume_button.pressed.connect(func(): resume_requested.emit())
	add_child(resume_button)
	disk = Cartridge.new()
	disk.images = images
	disk.deck = {"id": "session", "name": "Resume game", "cover": {}}
	resume_button.add_child(disk)
	disk.shell_color = Color("587e89")
	disk.face_material.set_shader_parameter("shell_color", disk.shell_color)
	printed = Label.new()
	printed.position = Vector2(215, 75)
	printed.size = Vector2(246, 368)
	printed.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	printed.add_theme_font_size_override("font_size", 25)
	printed.add_theme_color_override("font_color", Color("203a40"))
	printed.mouse_filter = Control.MOUSE_FILTER_IGNORE
	disk.face_view.add_child(printed)
	printed.max_lines_visible = 5
	for y in STATE_Y:
		var line := Label.new()
		line.position = Vector2(215, y)
		line.size = Vector2(246, 64)
		line.clip_text = true
		line.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		line.add_theme_font_size_override("font_size", 25)
		line.add_theme_color_override("font_color", Color("203a40"))
		line.mouse_filter = Control.MOUSE_FILTER_IGNORE
		disk.face_view.add_child(line)
		state_lines.append(line)
	details = Label.new()
	details.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	details.max_lines_visible = 3
	details.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	details.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	details.add_theme_font_size_override("font_size", 16)
	details.add_theme_color_override("font_color", Color("b9a6cf"))
	details.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(details)
	end_button = Button.new()
	end_button.text = "End Game"
	P.style_menu_button(end_button)
	end_button.pressed.connect(func(): end_requested.emit())
	add_child(end_button)
	resized.connect(_layout)
	update_info(info)
	_layout()

func update_info(value: Dictionary) -> void:
	info = value.duplicate(true)
	if printed == null: return
	var name_value: String = info.get("name", "Commander")
	var reconnect: bool = info.get("reconnect", false)
	printed.text = "%s\n------------\n%s" % ["ONLINE SESSION" if reconnect else "LIVE SESSION", name_value.left(36)]
	end_button.text = "Forget session" if reconnect else "End Game"
	var values := ["TURN %d" % int(info.get("turn", 1)), str(info.get("phase", "")), "LIFE %d" % int(info.get("life", 40)), "CLICK TO REJOIN" if reconnect else "CLICK TO RESUME"]
	if info.has("saved"):
		printed.text = "%s\n------------\nCOMMANDER" % ("AUTOSAVE" if info.get("automatic", false) else "SAVE DISK")
		values[1] = "%d PLAYERS" % int(info.players)
		values[2] = Time.get_date_string_from_unix_time(int(float(info.saved) / 1000.0))
	for index in range(state_lines.size()): state_lines[index].text = values[index]
	details.text = "RESUME GAME\nTurn %d\n%s" % [int(info.get("turn", 1)), str(info.get("phase", ""))]
	if reconnect: details.text = "REJOIN ONLINE GAME\n" + name_value
	resume_button.tooltip_text = str(info.get("decision", "Resume the same live game"))
	disk.face_view.render_target_update_mode = SubViewport.UPDATE_ONCE
	disk.queue_redraw()

## The floppy on the left, what it holds and End Game beside it.
func _layout() -> void:
	if disk == null: return
	var side := size.y
	resume_button.size = Vector2(side, side)
	disk.size = Vector2(side, side)
	var unit := side / 150.0
	var left := side + 14 * unit
	var width := maxf(60.0, size.x - left)
	var font_size := roundi(clampf(15 * unit, 11.0, width / 8.0))
	details.add_theme_font_size_override("font_size", font_size)
	end_button.add_theme_font_size_override("font_size", font_size)
	details.position = Vector2(left, 6 * unit)
	details.size = Vector2(width, 88 * unit)
	end_button.position = Vector2(left, 104 * unit)
	end_button.size = Vector2(minf(width, 150 * unit), 34 * unit)
