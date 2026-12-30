extends Control
## Shared by the home terminal and the settings surface.
signal close_requested
const T = preload("res://scripts/ui/TerminalStyle.gd")
const Portraits = preload("res://scripts/ui/Portraits.gd")
var social: Node
var profile: Dictionary
var title: Label
var note: Label
var form: VBoxContainer
var contacts: VBoxContainer
var roster: VBoxContainer
var host: LineEdit
var username: LineEdit
var password: LineEdit
var code: LineEdit
var remember: CheckBox
var submit: Button
var switch_mode: Button
var forget: Button
var target: LineEdit
var self_icon: TextureRect
var registering := false
var docked := false
const GLASS_INK := Color("efd0ff")
var ui_scale := 1.0

func _button(parent: Control, text: String, callback: Callable, primary := false) -> Button:
	var button := Button.new()
	button.text = text
	T.button(button, primary)
	if docked:
		button.custom_minimum_size.y = 32 * ui_scale
		button.add_theme_font_size_override("font_size", roundi(13 * ui_scale))
		_tint(button, primary)
	button.pressed.connect(callback)
	parent.add_child(button)
	return button

## On the console's violet screen the terminal's teal gives way to its own ink.
func _tint(button: Button, primary: bool) -> void:
	button.icon = null
	button.add_theme_font_override("font", preload("res://scripts/app/PixelFont.gd").font())
	for state in ["normal", "hover", "pressed", "disabled", "focus"]:
		var strength: float = {"normal": 0.24 if primary else 0.10, "hover": 0.36, "pressed": 0.48, "disabled": 0.04, "focus": 0.0}[state]
		var box := preload("res://scripts/ui/Palette.gd").box(Color(GLASS_INK, strength), Color(GLASS_INK, 0.3 if state == "disabled" else 0.9), 0, 10)
		button.add_theme_stylebox_override(state, box)
		button.add_theme_color_override("font_color" if state == "normal" else "font_%s_color" % state, Color(GLASS_INK, 0.4 if state == "disabled" else 1.0))

func _label(parent: Control, text: String, font_size := 16) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", roundi(font_size * ui_scale))
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(label)
	return label

func _edit(parent: Control, hint: String, limit: int) -> LineEdit:
	var edit := LineEdit.new()
	edit.placeholder_text = hint
	edit.max_length = limit
	edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	edit.custom_minimum_size.y = (34 if docked else 42) * ui_scale
	edit.add_theme_font_size_override("font_size", roundi((14 if docked else 17) * ui_scale))
	edit.add_theme_color_override("font_color", T.INK)
	if docked:
		edit.add_theme_color_override("font_color", GLASS_INK)
		edit.add_theme_color_override("caret_color", GLASS_INK)
		edit.add_theme_color_override("font_placeholder_color", Color("b98cf0"))
		var palette := preload("res://scripts/ui/Palette.gd")
		edit.add_theme_stylebox_override("normal", palette.box(Color(0.07, 0.02, 0.14, 0.75), Color("b98cf0"), 0, 8))
		edit.add_theme_stylebox_override("focus", palette.box(Color(0.10, 0.03, 0.20, 0.85), GLASS_INK, 0, 8))
	parent.add_child(edit)
	return edit

func _icon(row: Control) -> TextureRect:
	var icon := TextureRect.new()
	icon.custom_minimum_size = Vector2.ONE * (28 if docked else 46) * ui_scale
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	# Rows are taller than the portrait: stay square instead of filling the height.
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(icon)
	return icon

func _ready() -> void:
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 8)
	if docked:
		column.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
		column.minimum_size_changed.connect(func(): custom_minimum_size.y = column.get_combined_minimum_size().y)
		add_child(column)
	else:
		_build_modal(column)
	form = VBoxContainer.new()
	form.add_theme_constant_override("separation", 8)
	column.add_child(form)
	if not docked: _label(form, "PRIVATE SERVER   /   Tailscale hostname")
	host = _edit(form, "Tailscale hostname" if docked else "macmini.your-network.ts.net", 180)
	host.text = social.server
	username = _edit(form, "Username", 24)
	password = _edit(form, "Password" if docked else "Password  ·  12 or more characters", 128)
	password.secret = true
	password.text_submitted.connect(func(_text): _submit())
	code = _edit(form, "One-time registration code" if docked else "Single-use registration code", 80)
	code.secret = true
	code.hide()
	code.text_submitted.connect(func(_text): _submit())
	remember = CheckBox.new()
	remember.text = "Remember me" if docked else "Remember me on this device for 30 days after last use"
	remember.button_pressed = true
	if docked:
		for state in ["normal", "hover", "pressed", "hover_pressed"]: remember.add_theme_stylebox_override(state, StyleBoxEmpty.new())
	form.add_child(remember)
	var buttons: Container = HFlowContainer.new() if docked else HBoxContainer.new()
	form.add_child(buttons)
	submit = _button(buttons, "Sign in", _submit, true)
	switch_mode = _button(buttons, "Create account", _toggle)
	forget = _button(buttons, "Forget login", social.logout)
	contacts = VBoxContainer.new()
	column.add_child(contacts)
	var account: Container = HFlowContainer.new() if docked else HBoxContainer.new()
	contacts.add_child(account)
	self_icon = _icon(account)
	_button(account, "Use game avatar" if docked else "Use my game avatar",
		func(): social.send("avatar", "", int(profile.get("avatar", 0))))
	if not docked:
		var space := Control.new()
		space.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		account.add_child(space)
	_button(account, "Sign out", social.logout)
	var add := HBoxContainer.new()
	contacts.add_child(add)
	target = _edit(add, "Friend’s username", 24)
	target.text_submitted.connect(func(_text): _add())
	_button(add, "Add" if docked else "Add friend", _add, true)
	roster = VBoxContainer.new()
	roster.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if docked:
		contacts.add_child(roster)
	else:
		var scroll := ScrollContainer.new()
		scroll.custom_minimum_size.y = 240
		scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		contacts.add_child(scroll)
		scroll.add_child(roster)
	note = _label(column, "", 14)
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	note.add_theme_color_override("font_color", T.ACCENT)
	social.changed.connect(_refresh)
	_refresh()

func _build_modal(column: VBoxContainer) -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var shade := ColorRect.new()
	shade.color = Color(0.005, 0.03, 0.035, 0.94)
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(shade)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(center)
	var panel := PanelContainer.new()
	T.panel(panel, 22)
	panel.custom_minimum_size.x = 660
	center.add_child(panel)
	column.add_theme_constant_override("separation", 10)
	panel.add_child(column)
	var header := HBoxContainer.new()
	column.add_child(header)
	title = _label(header, "FRIENDS.EXE", 22)
	_button(header, "Back", close)
	column.add_child(HSeparator.new())

func close() -> void:
	password.clear()
	code.clear()
	if docked:
		close_requested.emit()
		return
	hide()
	queue_free()

func _toggle() -> void:
	registering = not registering
	code.visible = registering
	submit.text = "Register" if registering else "Sign in"
	switch_mode.text = "Already registered" if registering else "Create account"

func _submit() -> void:
	if submit.disabled: return
	social.sign_in(host.text, username.text, password.text, code.text, registering, remember.button_pressed, int(profile.get("avatar", 0)))
	password.clear()
	code.clear()

func _add() -> void:
	social.send("add", target.text.strip_edges())
	target.clear()

func _row(person: Dictionary) -> void:
	var group: Container = VBoxContainer.new() if docked else roster
	if docked: roster.add_child(group)
	var row := HBoxContainer.new()
	group.add_child(row)
	_icon(row).texture = Portraits.texture(person)
	var lines := VBoxContainer.new()
	lines.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(lines)
	var title_label := _label(lines, person.name)
	title_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	title_label.tooltip_text = person.name
	var actions: Container = HFlowContainer.new() if docked else row
	if docked: group.add_child(actions)
	var detail := str(person.get("activity", ""))
	if detail == "Offline":
		var minutes := maxi(0, int((Time.get_unix_time_from_system() - int(person.last_seen)) / 60))
		detail += "  ·  %d min ago" % minutes if minutes < 60 else "  ·  %d h ago" % int(minutes / 60)
	match person.kind:
		"friend":
			if docked: _party_buttons(actions, person)
			_button(actions, "Remove", social.send.bind("remove", person.name))
		"incoming":
			detail = "Friend request"
			_button(actions, "Accept", social.send.bind("accept", person.name), true)
			_button(actions, "Decline", social.send.bind("remove", person.name))
		"sent":
			detail = "Request sent"
			_button(actions, "Cancel", social.send.bind("remove", person.name))
		"blocked":
			detail = "Blocked"
			_button(actions, "Unblock", social.send.bind("unblock", person.name))
	if person.has("party"): detail = "Invited you to their party"
	if person.kind in ["friend", "incoming"]: _button(actions, "Block", social.send.bind("block", person.name))
	var live: bool = person.kind == "friend" and person.activity != "Offline"
	_label(lines, detail, 14).add_theme_color_override("font_color", Color("7ee9a8") if live else Color("b98cf0") if docked else T.MUTED)

## Home only: settings has its own lobby controls and may hold unsaved table changes.
func _party_buttons(actions: Control, person: Dictionary) -> void:
	var action := str(social.party_actions.get(person.name, ""))
	match action:
		"join":
			_button(actions, "Join party", _party.bind(person.name, "join"), true)
			_button(actions, "Decline", _party.bind(person.name, "decline"))
		"invite": _button(actions, "Invite", _party.bind(person.name, "invite"), true)
		"invited", "inviting": _button(actions, action.capitalize(), func(): pass).disabled = true

func _party(friend: String, action: String) -> void:
	# The press rebuilds this list; let the button finish first.
	social.party_pressed.emit.call_deferred(friend, action)

func _refresh() -> void:
	note.text = social.status
	form.visible = social.me.is_empty()
	contacts.visible = not form.visible
	forget.visible = not social.token.is_empty()
	submit.disabled = social.connecting or forget.visible
	switch_mode.disabled = submit.disabled
	if title != null: title.text = "FRIENDS.EXE"
	for child in roster.get_children():
		roster.remove_child(child)
		child.queue_free()
	if form.visible: return
	self_icon.texture = Portraits.texture(social.me)
	if title != null: title.text += "   /   " + str(social.me.name)
	if social.people.is_empty():
		# Unwrapped, this sentence would widen the whole docked form past its glass.
		var hint := _label(roster, "Add a friend above to see when they are online.", 14 if docked else 16)
		hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	for person in social.people: _row(person)

func _unhandled_key_input(event: InputEvent) -> void:
	if docked or not is_visible_in_tree(): return
	if event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
		get_viewport().set_input_as_handled()
		close()
