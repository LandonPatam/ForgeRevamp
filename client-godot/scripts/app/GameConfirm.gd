extends Control
signal confirmed
signal canceled

## What a Save Disk holds, as a small terminal plate.
class SavePlate extends PanelContainer:
	var printed: Label

	func _init() -> void:
		preload("res://scripts/ui/TerminalStyle.gd").panel(self, 16)
		custom_minimum_size = Vector2(196, 0)
		size_flags_vertical = Control.SIZE_SHRINK_CENTER
		printed = Label.new()
		printed.add_theme_font_size_override("font_size", 17)
		add_child(printed)

	func update_info(info: Dictionary) -> void:
		printed.text = "%s\n\nTURN %d\n%d PLAYERS" % ["AUTOSAVE" if info.get("automatic", false) else "SAVE DISK", int(info.get("turn", 1)), int(info.get("players", 2))]

const P = preload("res://scripts/ui/Palette.gd")
var title := "Commander game"
var dialog_text := ""
var ok_button_text := "Continue"
var cancel_button_text := "Keep playing"
## False for announcements with a single button; Escape then acts as that button.
var show_cancel := true
var allow_escape := true
var save_info: Dictionary = {}
var shade: ColorRect
var center: CenterContainer
var heading: Label
var message: Label
var ok: Button
var cancel: Button

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	z_index = 500
	shade = ColorRect.new()
	shade.color = Color(0.015, 0.025, 0.03, 0.84)
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(shade)
	center = CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(center)
	var panel := PanelContainer.new()
	P.style_popup(panel, 28)
	panel.custom_minimum_size.x = 540
	center.add_child(panel)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 18)
	panel.add_child(column)
	var eyebrow := Label.new()
	eyebrow.text = "FORGE / COMMANDER"
	eyebrow.add_theme_color_override("font_color", Color("80cfc2"))
	column.add_child(eyebrow)
	heading = Label.new()
	heading.add_theme_font_size_override("font_size", 30)
	column.add_child(heading)
	column.add_child(HSeparator.new())
	message = Label.new()
	message.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	message.custom_minimum_size.x = 484
	message.add_theme_font_size_override("font_size", 18)
	if save_info.is_empty():
		column.add_child(message)
	else:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 20)
		column.add_child(row)
		var plate := SavePlate.new()
		row.add_child(plate)
		plate.update_info(save_info)
		var choices: Array = save_info.get("choices", [])
		if not choices.is_empty():
			var picker := OptionButton.new()
			picker.name = "RecoveryPoints"
			picker.fit_to_longest_item = false
			picker.custom_minimum_size.y = 40
			for entry in choices:
				var timestamp := Time.get_datetime_string_from_unix_time(int(float(entry.saved) / 1000.0), true)
				picker.add_item("%s  ·  Turn %d  ·  %s  ·  %s UTC" % [
					"Auto" if entry.automatic else "Manual", int(entry.turn), str(entry.player).left(14), timestamp.left(16)])
			picker.item_selected.connect(func(index):
				save_info.merge(choices[index], true)
				plate.update_info(save_info)
				heading.text = "Resume turn %d?" % int(save_info.turn))
			column.add_child(picker)
		message.custom_minimum_size.x = 268
		message.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		row.add_child(message)
	var buttons := HBoxContainer.new()
	buttons.alignment = BoxContainer.ALIGNMENT_END
	column.add_child(buttons)
	cancel = Button.new()
	P.style_popup_button(cancel)
	cancel.pressed.connect(func(): canceled.emit())
	buttons.add_child(cancel)
	ok = Button.new()
	P.style_popup_button(ok, true)
	ok.pressed.connect(func(): confirmed.emit())
	buttons.add_child(ok)
	hide()

func popup_centered() -> void:
	heading.text = title
	message.text = dialog_text
	ok.text = ok_button_text
	cancel.text = cancel_button_text
	cancel.visible = show_cancel
	show()
	# Fade the contents, not this root: the table's own reveal fades (and restores) its overlays'
	# opacity, and would keep a half-faded root as the prompt's normal look.
	var fade := create_tween().set_parallel()
	for part in [shade, center]:
		part.modulate.a = 0.0
		fade.tween_property(part, "modulate:a", 1.0, 0.15)
	(cancel if show_cancel else ok).grab_focus()

func _unhandled_key_input(event: InputEvent) -> void:
	if visible and event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
		if not allow_escape:
			get_viewport().set_input_as_handled()
			return
		if show_cancel: canceled.emit()
		else: confirmed.emit()
		get_viewport().set_input_as_handled()
