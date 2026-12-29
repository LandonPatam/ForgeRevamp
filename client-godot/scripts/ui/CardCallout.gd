extends PanelContainer
## A TETHER: the project's name for a decision box tied to its card by a leader line, instead of a
## popup. A yes/no Forge confirmation attached to the card it asks about ("Sacrifice Evolving Wilds?"):
## a small terminal box beside the card, joined to it by a leader line drawn by InteractionPanel.
## It also lists a card's modes ("choose one or more —"): number keys or clicks toggle them and
## Confirm sends every picked mode as one answer.
signal answered(action: String)
signal modes_answered(id: int, picks: Array)
## Card lists: a look/reveal acknowledges its ask; a one-card pick names the card for Forge.
signal ask_answered(id: int, value: Variant)
signal card_chosen(card_id: int)
## Targets of a permanent's effect: player rows, then Confirm / Cancel. Table clicks are Main's.
signal target_player_clicked(seat: int)
signal targets_confirmed
signal targets_cancelled
const Terminal = preload("res://scripts/ui/TerminalStyle.gd")
const ManaOption = preload("res://scripts/ui/ManaOption.gd")
const AbilityOption = preload("res://scripts/ui/AbilityOption.gd")
const BLINK_SECONDS := 0.55
var title: Label
var line: Label
var yes_button: Button
var no_button: Button
var question := ""
var cursor_on := true
var blink := 0.0
## The card itself, shown in the box when the tether hangs off a zone icon (its card isn't on the table).
var face: Control
var mode_list: VBoxContainer
var mode_buttons: Array[Button] = []
var mode_ask: Dictionary = {}
var mode_picks: Array = []
var mode_sent := false
var mode_ready := false
## Cards shown in the tether (a look or reveal, or the choices of a one-card pick).
var card_mode := false
var card_list: Array = []
var card_focus := 0
var card_pick := false
var card_ask_id := -1
var card_sent := false
var card_verb := ""
## Scry: the cards you look at, each sent to an allowed end in the chosen order.
var scry_ask: Dictionary = {}
var scry_top: Array = []      ## Per option: true = stays on top.
var scry_box: VBoxContainer
var scry_row: HBoxContainer
var scry_toggles: Array = []
var scry_orders: HBoxContainer
var scry_order: Control       ## OrderStack of the cards kept on top, first = top of library.
var scry_bottom_order: Control
var scry_sent := false
var target_mode := false
var target_rows: Array = [] ## [{seat, name}]
var target_hint: Label

func _ready() -> void:
	Terminal.panel(self, 12)
	var frame := get_theme_stylebox("panel").duplicate() as StyleBoxFlat
	frame.border_color = Terminal.ACCENT
	frame.shadow_color = Color(0, 0, 0, 0.45)
	frame.shadow_size = 8
	add_theme_stylebox_override("panel", frame)
	mouse_filter = Control.MOUSE_FILTER_STOP
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 8)
	add_child(column)
	title = _label(12, Terminal.MUTED)
	title.autowrap_mode = TextServer.AUTOWRAP_OFF
	title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	column.add_child(title)
	var face_center := CenterContainer.new()
	column.add_child(face_center)
	face = preload("res://scripts/ui/CardView.gd").new()
	face.inspection = true
	face.mouse_filter = Control.MOUSE_FILTER_IGNORE
	face.custom_minimum_size = Vector2(230, 322)
	face_center.add_child(face)
	face.hide()
	line = _label(16, Terminal.INK)
	column.add_child(line)
	scry_box = VBoxContainer.new()
	scry_box.add_theme_constant_override("separation", 8)
	scry_box.hide()
	column.add_child(scry_box)
	scry_row = HBoxContainer.new()
	scry_row.add_theme_constant_override("separation", 12)
	scry_box.add_child(scry_row)
	scry_orders = HBoxContainer.new()
	scry_orders.add_theme_constant_override("separation", 12)
	scry_box.add_child(scry_orders)
	target_hint = _label(13, Terminal.MUTED)
	target_hint.hide()
	column.add_child(target_hint)
	mode_list = VBoxContainer.new()
	mode_list.add_theme_constant_override("separation", 6)
	mode_list.hide()
	column.add_child(mode_list)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	column.add_child(row)
	yes_button = _button(func():
		if target_mode: targets_confirmed.emit()
		elif not scry_ask.is_empty(): _confirm_scry()
		elif card_mode: _confirm_cards()
		elif mode_ask.is_empty(): answered.emit("ok")
		else: _send_modes())
	Terminal.button(yes_button, true)
	row.add_child(yes_button)
	no_button = _button(func():
		if target_mode: targets_cancelled.emit()
		elif mode_ask.is_empty(): answered.emit("cancel")
		elif not mode_sent:
			mode_sent = true
			_refresh_modes()
			modes_answered.emit(int(mode_ask.id), []))
	row.add_child(no_button)
	hide()

func _label(font_size: int, color: Color) -> Label:
	var label := Label.new()
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_font_override("font", Terminal.font())
	label.add_theme_color_override("font_color", color)
	label.custom_minimum_size.x = 250
	return label

func _button(callback: Callable) -> Button:
	var button := Button.new()
	Terminal.button(button)
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.focus_mode = Control.FOCUS_NONE
	button.pressed.connect(callback)
	return button

## `card_name` labels the box; labels come from Forge's own Yes/No (or custom) button text.
func present(card_name: String, message: String, ok_label: String, cancel_label: String, ok_enabled: bool, cancel_enabled: bool, card: Dictionary = {}) -> void:
	leave_targets()
	_leave_scry()
	_leave_card_mode()
	face.visible = not card.is_empty()
	if face.visible: face.update_card(card)
	# With the card shown large, its name above it would only repeat it.
	title.visible = not face.visible
	mode_ask = {}
	mode_list.hide()
	# A previous mana/ability tether hides Yes (its rows answer on click); a yes/no needs it back.
	yes_button.visible = true
	line.custom_minimum_size.x = 250
	title.text = "[ %s ]" % card_name.to_upper()
	question = "> " + RegEx.create_from_string(" \\(\\d+\\)").sub(message, "", true).strip_edges().to_lower()
	_show_line()
	yes_button.text = "[Y] " + ok_label
	no_button.text = "[N] " + cancel_label
	yes_button.disabled = not ok_enabled
	no_button.disabled = not cancel_enabled
	no_button.visible = cancel_enabled or not cancel_label.is_empty()

func _show_line() -> void:
	line.text = question + ("_" if cursor_on else " ")

func _process(delta: float) -> void:
	if not visible: return
	blink += delta
	if blink >= BLINK_SECONDS:
		blink = 0.0
		cursor_on = not cursor_on
		_show_line()

## A card's modes as toggles. Picks stay local until Confirm; a new ask id starts fresh.
## Cards in the tether, largest first: one card alone, or a list whose highlighted row is shown large.
## `pick` is a one-card choice (confirm names it); otherwise it is a look/reveal to acknowledge.
func present_cards(message: String, cards: Array, pick: bool, ready: bool, ask_id: int = -1, verb: String = "") -> void:
	leave_targets()
	_leave_scry()
	var ids: Array = cards.map(func(card): return int(card.get("id", -1)))
	if not card_mode or ids != card_list.map(func(card): return int(card.get("id", -1))) or ask_id != card_ask_id:
		card_focus = 0
		card_sent = false
		for child in mode_list.get_children(): child.queue_free()
		mode_buttons.clear()
		if cards.size() > 1:
			for i in range(cards.size()):
				var row := _button(_focus_card.bind(i))
				row.icon = null
				row.custom_minimum_size.x = 300
				mode_list.add_child(row)
				mode_buttons.append(row)
	mode_ask = {}
	card_mode = true
	card_list = cards
	card_pick = pick
	card_ask_id = ask_id
	card_verb = verb
	mode_ready = ready
	title.hide()
	face.show()
	mode_list.visible = cards.size() > 1
	line.custom_minimum_size.x = 300
	question = "> " + message.strip_edges().to_lower()
	_show_line()
	no_button.visible = false
	yes_button.visible = true
	_refresh_cards()

func _focus_card(index: int) -> void:
	if not card_mode or index < 0 or index >= card_list.size(): return
	card_focus = index
	_refresh_cards()

func _refresh_cards() -> void:
	if card_list.is_empty(): return
	var card: Dictionary = card_list[card_focus]
	face.update_card(card)
	for i in range(mode_buttons.size()):
		mode_buttons[i].text = "%d  %s" % [i + 1, str(card_list[i].get("name", "Card")).to_upper()]
		Terminal.button(mode_buttons[i], i == card_focus)
		mode_buttons[i].icon = null
		mode_buttons[i].disabled = card_sent or not mode_ready
	yes_button.text = ("[Y] %s %s" % [card_verb if not card_verb.is_empty() else "Choose", str(card.get("name", "card"))]) if card_pick else "[Y] OK"
	yes_button.disabled = card_sent or not mode_ready

func _confirm_cards() -> void:
	if card_sent or not mode_ready or card_list.is_empty(): return
	card_sent = true
	_refresh_cards()
	if card_pick: card_chosen.emit(int(card_list[card_focus].get("id", -1)))
	else: ask_answered.emit(card_ask_id, true)

## The highlighted choice of a one-card pick (its table card gets a branch), or {}.
func focused_pick() -> Dictionary:
	return card_list[card_focus] if card_mode and card_pick and card_focus < card_list.size() else {}

## Scry / "top or bottom" moves: every looked-at card face up with its own Top/Bottom toggle.
func present_scry(ask: Dictionary, ready: bool) -> void:
	leave_targets()
	_leave_card_mode()
	face.hide()
	mode_list.hide()
	title.show()
	var options: Array = ask.get("options", [])
	if int(ask.get("id", -1)) != int(scry_ask.get("id", -2)):
		scry_sent = false
		scry_top = options.map(func(_option): return bool(ask.get("canTop", true)))
		for child in scry_row.get_children(): child.queue_free()
		scry_toggles.clear()
		var card_size := Vector2(150, 210) if options.size() <= 3 else Vector2(110, 154)
		for i in range(options.size()):
			var slot := VBoxContainer.new()
			slot.add_theme_constant_override("separation", 6)
			scry_row.add_child(slot)
			var view := preload("res://scripts/ui/CardView.gd").new()
			view.inspection = true
			view.mouse_filter = Control.MOUSE_FILTER_IGNORE
			view.custom_minimum_size = card_size
			slot.add_child(view)
			view.update_card(options[i].card)
			var toggle := _button(_flip_scry.bind(i))
			toggle.icon = null
			slot.add_child(toggle)
			scry_toggles.append(toggle)
		for order_column in scry_orders.get_children():
			scry_orders.remove_child(order_column)
			order_column.queue_free()
		scry_order = _add_scry_order("TOP OF LIBRARY · first = top")
		scry_bottom_order = _add_scry_order("BOTTOM OF LIBRARY · last = bottom")
	scry_ask = ask
	mode_ask = {}
	mode_ready = ready
	var count := options.size()
	title.text = "[ %s ]" % str(ask.get("sourceCard", {}).get("name", "SCRY")).to_upper()
	question = "> " + ("look at the top card: keep it on top or put it on the bottom" if count == 1 else "look at the top %d cards: keep each on top or put it on the bottom" % count)
	if not ask.get("canTop", true): question = "> Put the revealed cards on the bottom of the library."
	elif not ask.get("canBottom", true): question = "> Put the revealed cards on top of the library."
	_show_line()
	line.custom_minimum_size.x = maxf(300, count * 162)
	scry_box.show()
	yes_button.visible = true
	no_button.visible = false
	_refresh_scry()

func _flip_scry(index: int) -> void:
	if scry_sent or index >= scry_top.size(): return
	if not bool(scry_ask.get("canBottom", true)) and scry_top[index]: return
	if not bool(scry_ask.get("canTop", true)) and not scry_top[index]: return
	scry_top[index] = not scry_top[index]
	_refresh_scry()

func _refresh_scry() -> void:
	var options: Array = scry_ask.get("options", [])
	var can_split: bool = scry_ask.get("canTop", true) and scry_ask.get("canBottom", true)
	for i in range(scry_toggles.size()):
		scry_toggles[i].text = "▲ TOP" if scry_top[i] else "▼ BOTTOM"
		Terminal.button(scry_toggles[i], scry_top[i])
		scry_toggles[i].icon = null
		scry_toggles[i].disabled = scry_sent or not mode_ready or not can_split
	var on_top := _refresh_scry_order(scry_order, true, options)
	_refresh_scry_order(scry_bottom_order, false, options)
	var bottom := options.size() - on_top
	yes_button.text = "[Y] Confirm  ·  %d on top, %d to the bottom" % [on_top, bottom]
	yes_button.disabled = scry_sent or not mode_ready

func _add_scry_order(caption: String) -> Control:
	var column := VBoxContainer.new()
	scry_orders.add_child(column)
	var caption_label := _label(12, Terminal.MUTED)
	caption_label.text = caption
	column.add_child(caption_label)
	var order_list := preload("res://scripts/ui/OrderStack.gd").new()
	column.add_child(order_list)
	return order_list

func _refresh_scry_order(order_list: Control, to_top: bool, options: Array) -> int:
	var previous := _scry_indices(order_list)
	var kept: Array = previous.filter(func(i): return scry_top[i] == to_top)
	for i in range(options.size()):
		if scry_top[i] == to_top and not kept.has(i): kept.append(i)
	order_list.get_parent().visible = kept.size() > 1
	order_list.locked = scry_sent or not mode_ready
	if kept != previous:
		var rows: Array = kept.map(func(i): return {"label": "", "card": options[i].card})
		var initial: Array[int] = []
		for n in range(rows.size()): initial.append(n)
		order_list.set_meta("rows", kept)
		if kept.size() > 1: order_list.setup(rows, initial, 320.0)
		else: order_list.order = initial
	return kept.size()

func _scry_indices(order_list: Control) -> Array:
	if not order_list.has_meta("rows"): return []
	var rows: Array = order_list.get_meta("rows")
	return order_list.order.map(func(n): return rows[n])

func _confirm_scry() -> void:
	if scry_sent or not mode_ready or scry_ask.is_empty(): return
	scry_sent = true
	var top := _scry_indices(scry_order)
	var bottom := _scry_indices(scry_bottom_order)
	_refresh_scry()
	ask_answered.emit(int(scry_ask.id), {"top": top, "bottom": bottom})

## The effect's text, a row per targetable player, and what is picked so far (lines are drawn by
## InteractionPanel from this box to each pick). `staged` holds {kind, id, name}.
func present_targets(source_name: String, effect_text: String, players: Array, staged: Array, low: int, high: int, ready: bool, can_cancel: bool, declinable: bool = false) -> void:
	_leave_scry()
	_leave_card_mode()
	face.hide()
	title.show()
	title.text = "[ %s ]" % source_name.to_upper()
	question = "> " + effect_text.strip_edges().to_lower()
	_show_line()
	line.custom_minimum_size.x = 340
	var seats: Array = players.map(func(player): return int(player.seat))
	if not target_mode or seats != target_rows.map(func(player): return int(player.seat)):
		for child in mode_list.get_children(): child.queue_free()
		mode_buttons.clear()
		for player in players:
			var row := _button(func(): target_player_clicked.emit(int(player.seat)))
			row.icon = null
			row.custom_minimum_size.x = 300
			mode_list.add_child(row)
			mode_buttons.append(row)
	target_mode = true
	target_rows = players
	mode_ask = {}
	mode_list.visible = not players.is_empty()
	for i in range(mode_buttons.size()):
		var chosen: bool = staged.any(func(ref): return ref.kind == "player" and int(ref.id) == int(players[i].seat))
		mode_buttons[i].text = ("◆ " if chosen else "◇ ") + str(players[i].name).to_upper()
		Terminal.button(mode_buttons[i], chosen)
		mode_buttons[i].icon = null
		mode_buttons[i].disabled = not ready
	var names: Array = staged.map(func(ref): return str(ref.get("name", "target")))
	target_hint.visible = true
	target_hint.text = ("→ " + ", ".join(names)) if not names.is_empty() else ("click a target on the table" if players.is_empty() else "pick a player above or on the table")
	var count := staged.size()
	yes_button.visible = true
	yes_button.text = "[Y] No target" if count == 0 and low == 0 else ("[Y] Confirm target" if high == 1 else "[Y] Confirm %d target%s" % [count, "" if count == 1 else "s"])
	yes_button.disabled = not ready or count < low or count > high or (count == 0 and low > 0)
	# A "you may" trigger can be turned down before picking anything.
	no_button.text = "[N] Don't use" if declinable else "[N] Cancel"
	no_button.visible = can_cancel or declinable
	no_button.disabled = not ready

func leave_targets() -> void:
	if not target_mode: return
	target_mode = false
	target_rows = []
	target_hint.hide()
	for child in mode_list.get_children(): child.queue_free()
	mode_buttons.clear()

func _leave_scry() -> void:
	if scry_ask.is_empty(): return
	scry_ask = {}
	scry_box.hide()

func _leave_card_mode() -> void:
	if not card_mode: return
	card_mode = false
	card_list = []
	for child in mode_list.get_children(): child.queue_free()
	mode_buttons.clear()
	mode_list.hide()
	title.show()

func present_modes(card_name: String, ask: Dictionary, ready: bool) -> void:
	leave_targets()
	_leave_scry()
	_leave_card_mode()
	face.hide()
	title.show()
	if int(ask.get("id", -1)) != int(mode_ask.get("id", -2)):
		mode_picks = []
		mode_sent = false
		for child in mode_list.get_children(): child.queue_free()
		mode_buttons.clear()
		var options: Array = ask.get("options", [])
		if _mana_tiles(ask):
			# Plain "add one color" choices: a row of mana symbols, one click each.
			var tiles := HBoxContainer.new()
			tiles.alignment = BoxContainer.ALIGNMENT_CENTER
			tiles.add_theme_constant_override("separation", 12)
			mode_list.add_child(tiles)
			for i in range(options.size()):
				var tile := ManaOption.new()
				tile.choice_tile = true
				tile.colors = ManaOption.colors_for(str(options[i].get("label", "")))
				tile.focus_mode = Control.FOCUS_NONE
				tile.tooltip_text = "%d  ·  %s" % [i + 1, str(options[i].get("label", ""))]
				tile.pressed.connect(_toggle_mode.bind(i))
				tiles.add_child(tile)
				tile.custom_minimum_size = Vector2(76, 76)
				mode_buttons.append(tile)
		for i in range(options.size() if mode_buttons.is_empty() else 0):
			if ask.get("abilityChoice", false):
				# Abilities read like the card: the effect, then its cost, mana symbols drawn as icons
				# (Shivan Gorge: "deals 1 damage to each opponent", Cost {2}{R}{T}).
				var ability := AbilityOption.new()
				ability.description = str(options[i].get("label", ""))
				ability.focus_mode = Control.FOCUS_NONE
				ability.custom_minimum_size.x = 400
				ability.tooltip_text = "%d  ·  %s" % [i + 1, ability.description]
				ability.pressed.connect(_toggle_mode.bind(i))
				mode_list.add_child(ability)
				mode_buttons.append(ability)
				continue
			var button := _button(_toggle_mode.bind(i))
			button.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			button.custom_minimum_size.x = 400
			button.set_meta("text", preload("res://scripts/ui/OrderStack.gd").ability_text(options[i]))
			mode_list.add_child(button)
			mode_buttons.append(button)
	mode_ask = ask
	mode_list.show()
	line.custom_minimum_size.x = 250 if mode_buttons.any(func(button): return button is ManaOption) else 400
	title.text = "[ %s ]" % card_name.to_upper()
	var low := int(ask.get("min", 1))
	var high := int(ask.get("max", 1))
	question = "> choose " + ("one" if high == 1 else ("one or more" if low <= 1 and high >= mode_buttons.size() else ("%d" % high if low == high else "%d to %d" % [low, high]))) + (" mode" if high == 1 else " modes")
	if low == 0 and ask.get("modeChoice", false): question = "> choose up to %d modes" % high
	if _instant(): question = "> choose mana to add" if ask.get("manaChoice", false) else "> choose ability"
	_show_line()
	# Abilities and mana act on click, like Forge's own menu; [N] backs out when Forge allows it.
	yes_button.visible = not _instant()
	no_button.text = "[N] Choose none" if ask.get("modeChoice", false) else "[N] Cancel"
	no_button.visible = low == 0
	mode_ready = ready
	_refresh_modes()

## Mana symbols instead of text when every option just adds one color, with no other cost or effect
## (a pain land's damage keeps the text rows, so that is never hidden).
static func _mana_tiles(ask: Dictionary) -> bool:
	if not ask.get("manaChoice", false) or int(ask.get("max", 1)) != 1: return false
	for option in ask.get("options", []):
		var details := ManaOption.choice_details(str(option.get("label", "")))
		if details.is_empty() or details.colors.size() != 1 or not str(details.cost).is_empty() or not str(details.extra).is_empty(): return false
	return true

## Ability and mana choices answer on click; card modes toggle and wait for Confirm.
func _instant() -> bool:
	return mode_ask.get("abilityChoice", false) and int(mode_ask.get("max", 1)) == 1

func _toggle_mode(index: int) -> void:
	if mode_sent or mode_ask.is_empty() or index >= mode_buttons.size(): return
	if _instant():
		if not mode_ready: return
		mode_picks = [index]
		_send_modes()
		return
	if mode_picks.has(index): mode_picks.erase(index)
	elif int(mode_ask.get("max", 1)) == 1: mode_picks = [index]
	elif mode_picks.size() < int(mode_ask.get("max", 1)): mode_picks.append(index)
	_refresh_modes()

func _picks_valid() -> bool:
	return mode_picks.size() >= maxi(1, int(mode_ask.get("min", 1))) and mode_picks.size() <= int(mode_ask.get("max", 1))

func _refresh_modes() -> void:
	var ready := mode_ready
	for i in range(mode_buttons.size()):
		var picked := mode_picks.has(i)
		if mode_buttons[i] is ManaOption or mode_buttons[i] is AbilityOption:
			mode_buttons[i].disabled = mode_sent or not ready
			continue
		mode_buttons[i].text = ("%d  %s" % [i + 1, mode_buttons[i].get_meta("text")]) if _instant() else "%d [%s] %s" % [i + 1, "x" if picked else " ", mode_buttons[i].get_meta("text")]
		Terminal.button(mode_buttons[i], picked)
		mode_buttons[i].icon = null
		mode_buttons[i].disabled = mode_sent or not ready
	var count := mode_picks.size()
	yes_button.text = "[Y] Confirm" + ("" if int(mode_ask.get("max", 1)) == 1 else " %d" % count)
	yes_button.disabled = mode_sent or not ready or not _picks_valid()
	no_button.disabled = mode_sent or not ready

func _send_modes() -> void:
	if mode_sent or not _picks_valid(): return
	mode_sent = true
	var picks: Array = mode_picks.duplicate()
	picks.sort()
	_refresh_modes()
	modes_answered.emit(int(mode_ask.id), picks)
