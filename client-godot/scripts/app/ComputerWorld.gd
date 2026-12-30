extends Node3D
## The baked home console. The cabinet, its light and its shadows are one rendered
## photograph (assets/astra/cabinet.png) with its party lights, PLAY and key legends
## as added light; the glass of its four screens is live geometry in the model's own
## coordinates. The camera therefore never moves or turns: zooming only pans and
## scales its lens (`view`, in photograph pixels), which keeps every live part
## registered with the photograph.
const CABINET := preload("res://assets/astra/cabinet.png")
const MODEL := preload("res://assets/astra/screens.glb")
## Photograph coordinates: half the pixels of the 5120x2880 file.
const FRAME := Vector2(2560, 1440)
const PRINCIPAL := Vector2(1280, 720)
const UNIT := 0.00028698979 # tangent per photograph pixel
const CAMERA_POSE := Transform3D(Basis.IDENTITY, Vector3(0, 0.71, 19.36))
## The whole machine's silhouette.
const DEVICE := Rect2(168, 90, 2224, 1254)
## The four tubes: the computer's own, and what surrounds it.
const SCREENS := ["Main", "Party", "Friends", "Deck"]
## The PLAY button in its surround.
const PLAY_KEY := Rect2(1544, 763, 169, 51)
const PLAY_PRESS_SECONDS := 0.09
## The other keys of the photograph, in the cabinet shader's order.
const KEYS := {
	"host": Rect2(384, 678, 147, 57), "join": Rect2(550, 678, 145, 57), "manage": Rect2(1856, 579, 327, 50),
	"all": Rect2(246, 1072, 135, 42), "custom": Rect2(246, 1123, 135, 42), "precon": Rect2(246, 1173, 135, 42),
	"previous": Rect2(2189, 1202, 64, 92), "next": Rect2(2261, 1202, 64, 92),
	"edit": Rect2(2189, 1082, 133, 65)}
## The toggle that turns the deck's colors on and off.
const THEME_SWITCH := Rect2(1527, 243, 47, 60)
const THEME_CENTER := Vector2(1280, 462) # ConsoleRings
const THEME_SPEED := 1240.0 # photograph pixels a second
var camera: Camera3D
var view := Rect2(Vector2.ZERO, FRAME)
var home_view := Rect2(Vector2.ZERO, FRAME)
## Per screen: its material, and its glass as a square grid of points by UV.
var glasses: Dictionary = {}
var screen: MeshInstance3D
var screen_material: ShaderMaterial
var cabinet_material: ShaderMaterial
## How many of the four party lights are lit; fractions dim the last one.
var lamps_lit := 1.0
## How far a table has loaded, on the heartbeat bar; below zero it just beats.
var heart_load := -1.0
var lamp_levels := PackedFloat32Array([0, 0, 0, 0])
## Per key: pressed, hovered, usable, and whether its own legend is lit.
var key_wanted: Array[Vector4] = []
var key_levels: Array[Vector4] = []
## Which deck source key carries the light: its row, gliding between them.
var source_row := 0
var source_light := 0.0
var animation: Tween
var channel_animation: Tween
var working := false
var drive_log_active := false
var drive_format_active := false
var drive_activity := 0.0
var drive_pulses := 0
var launch_generation := 0
## The instruments: the mana meter's needle with its spring, the scope's trace and
## the bar of online friends.
var needle := 0.0
var needle_speed := 0.0
var needle_wanted := 0.0
var curve_shown: Array[float] = [0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0]
var curve_wanted: Array[float] = [0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0]
var trace_clock := 0.0
var trace_rush := 0.0
var friends_online := 0
var friends_lit := 0.0
var signal_flash := 0.0
## PLAY's power surge: the screens and keys slowly give up their light (`drained`)
## and the bar gains it (`charge`), until only the chosen card and the main computer are lit.
const CHARGE_SPEED := 0.17 # of the whole, a second
const FLOW_SECONDS := 2.6
var launching := false
var drained := 0.0
var drain_speed := 0.0
var charge := 0.0
var charge_speed := 0.0
var flow := 0.0
var flow_clock := 0.0
var deck_dim := 0.0
var play_held := false
var play_hot := false
## How far the key is pushed in, and how brightly it is lit.
var play_depth := 0.0
var play_light := 0.0
var play_travel: Tween
var play_feedback_pending := false
var play_down_at := 0
var play_enabled := false
var ready_led_animation: Tween
var ready_led_level := 0.0
var theme_shown: Dictionary = {}
var theme_wanted: Dictionary = {}
var theme_spread: Tween
var switch_travel: Tween

func _ready() -> void:
	var environment := WorldEnvironment.new()
	var settings := Environment.new()
	settings.background_mode = Environment.BG_COLOR
	settings.background_color = Color("030102")
	environment.environment = settings
	add_child(environment)
	camera = Camera3D.new()
	camera.transform = CAMERA_POSE
	add_child(camera)
	camera.make_current()
	_build_cabinet()
	_build_screens()
	set_view(home_view)

func _shader(path: String) -> ShaderMaterial:
	var material := ShaderMaterial.new()
	material.shader = load("res://scripts/app/" + path)
	return material

func _build_cabinet() -> void:
	cabinet_material = _shader("AstraCabinet.gdshader")
	cabinet_material.set_shader_parameter("cabinet", CABINET)
	cabinet_material.set_shader_parameter("ready_glow", 0.0)
	for layer in ["room", "signal", "lamp1", "lamp2", "lamp3", "lamp4", "heart", "play", "keys_party", "keys_friends", "legends_party", "legends_friends"]: cabinet_material.set_shader_parameter(layer, load("res://assets/astra/%s.png" % layer))
	cabinet_material.set_shader_parameter("lamps", lamp_levels)
	var rects: Array[Vector4] = []
	for rect in KEYS.values():
		rects.append(Vector4(rect.position.x, rect.position.y, rect.size.x, rect.size.y))
		key_wanted.append(Vector4(0, 0, 1, 1))
		key_levels.append(Vector4(0, 0, 0, 1))
	cabinet_material.set_shader_parameter("key_rects", rects)
	var plane := QuadMesh.new()
	plane.size = Vector2.ONE * 400.0
	var backdrop := MeshInstance3D.new()
	backdrop.mesh = plane
	backdrop.material_override = cabinet_material
	backdrop.transform = CAMERA_POSE * Transform3D(Basis.IDENTITY, Vector3(0, 0, -60))
	add_child(backdrop)

func _build_screens() -> void:
	var rig := MODEL.instantiate()
	add_child(rig)
	for title in SCREENS:
		var node := rig.get_node(title + "Screen") as MeshInstance3D
		var material := _shader("AstraGlass.gdshader" if title == "Main" else "ConsoleGlass.gdshader")
		material.set_shader_parameter("cabinet", CABINET)
		if title == "Main": material.set_shader_parameter("sunset", load("res://assets/astra/sunset.png"))
		else:
			# Fainter behind the cards.
			material.set_shader_parameter("ring_strength", 0.38 if title == "Deck" else 0.5)
			material.set_shader_parameter("haze", float(title == "Deck"))
			material.set_shader_parameter("lettering", float(title != "Deck"))
		node.material_override = material
		# The glass is modelled as an even grid, so its points double as a lookup.
		var arrays := node.mesh.surface_get_arrays(0)
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var uvs: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
		var side := roundi(sqrt(vertices.size()))
		var points := PackedVector3Array()
		points.resize(side * side)
		for index in vertices.size():
			points[roundi(uvs[index].y * (side - 1)) * side + roundi(uvs[index].x * (side - 1))] = node.transform * vertices[index]
		glasses[title] = {"material": material, "points": points, "side": side}
	var tubes: Array[Vector4] = []
	for title in ["Party", "Friends", "Deck"]:
		var area := Rect2(photo_point(glasses[title].points[0]), Vector2.ZERO)
		for point in glasses[title].points: area = area.expand(photo_point(point))
		tubes.append(Vector4(area.position.x, area.position.y, area.size.x, area.size.y))
	cabinet_material.set_shader_parameter("tube_rects", tubes)
	_show_surge(0.0)
	screen = rig.get_node("MainScreen")
	screen_material = glasses.Main.material
	var tube := Rect2(photo_point(glasses.Main.points[0]), Vector2.ZERO)
	for point in glasses.Main.points: tube = tube.expand(photo_point(point))
	screen_material.set_shader_parameter("glass_aspect", tube.size.aspect())
	for parameter in ["clean_view", "projection_blend"]: screen_material.set_shader_parameter(parameter, 0.0)
	for parameter in ["channel_progress", "reveal_progress"]: screen_material.set_shader_parameter(parameter, -1.0)

# --- Lens -------------------------------------------------------------------

## Shows this part of the photograph (its pixels) across the whole viewport.
func set_view(rect: Rect2) -> void:
	view = rect
	var near := 0.05
	var center := rect.get_center() - PRINCIPAL
	camera.set_frustum(rect.size.y * UNIT * near, Vector2(center.x, -center.y) * UNIT * near, near, 200.0)

## The resting composition for the current window. A move in progress keeps its
## own lens and finishes on the new one.
func set_home_view(rect: Rect2) -> void:
	var resting := at_home()
	home_view = rect
	if resting: set_view(rect)

func at_home() -> bool:
	return view.position.is_equal_approx(home_view.position) and view.size.is_equal_approx(home_view.size)

## A window-shaped piece of the photograph lying entirely on the glass.
func glass_view(viewport_size: Vector2) -> Rect2:
	var aspect := viewport_size.x / viewport_size.y
	var width := minf(470.0, 470.0 * aspect)
	var extent := Vector2(width, width / aspect)
	return Rect2(Vector2(1153.5, 422.5) - extent * 0.5, extent)

func _move_view(tween: Tween, target: Callable, duration: float) -> void:
	var from := view
	tween.tween_method(func(value: float):
		var to: Rect2 = target.call()
		set_view(Rect2(from.position.lerp(to.position, value), from.size.lerp(to.size, value))), 0.0, 1.0, duration)

func photo_point(world_point: Vector3) -> Vector2:
	var local := CAMERA_POSE.affine_inverse() * world_point
	return PRINCIPAL + Vector2(local.x, -local.y) / (-local.z * UNIT)

func window_point(world_point: Vector3) -> Vector2:
	return (photo_point(world_point) - view.position) * _viewport_size() / view.size

func _viewport_size() -> Vector2:
	return get_viewport().get_visible_rect().size

## A point on one screen's curved glass.
func screen_point(uv: Vector2, title := "Main") -> Vector3:
	var side: int = glasses[title].side
	var points: PackedVector3Array = glasses[title].points
	var at := uv * (side - 1)
	# Past the edge the outermost cell carries on, so a drag can leave the glass.
	var cell := Vector2i(clampi(floori(at.x), 0, side - 2), clampi(floori(at.y), 0, side - 2))
	var part := at - Vector2(cell)
	var first := cell.y * side + cell.x
	return points[first].lerp(points[first + 1], part.x).lerp(points[first + side].lerp(points[first + side + 1], part.x), part.y)

## Where on this screen a window point lies; (-1, -1) off its glass unless `loose`.
func screen_uv(point: Vector2, title := "Main", loose := false) -> Vector2:
	var uv := Vector2(0.5, 0.5)
	for iteration in range(8):
		var here := window_point(screen_point(uv, title))
		var across := (window_point(screen_point(uv + Vector2(0.01, 0), title)) - here) * 100.0
		var down := (window_point(screen_point(uv + Vector2(0, 0.01), title)) - here) * 100.0
		var area := across.cross(down)
		if absf(area) < 0.0001: return Vector2(-1, -1)
		var miss := point - here
		uv += Vector2(miss.cross(down), across.cross(miss)) / area
		uv = uv.clamp(Vector2(-0.5, -0.5), Vector2(1.5, 1.5))
	return uv if loose or Rect2(0, 0, 1, 1).has_point(uv) else Vector2(-1, -1)

## The window bounds of a part of one screen's picture (in UV).
func screen_rect(title: String, part := Rect2(0, 0, 1, 1)) -> Rect2:
	var bounds := Rect2(window_point(screen_point(part.position, title)), Vector2.ZERO)
	for corner in [Vector2(1, 0), Vector2(0, 1), Vector2(1, 1), Vector2(0.5, 0), Vector2(0.5, 1), Vector2(0, 0.5), Vector2(1, 0.5)]:
		bounds = bounds.expand(window_point(screen_point(part.position + part.size * corner, title)))
	return bounds

func photo_rect(rect: Rect2) -> Rect2:
	return Rect2((rect.position - view.position) * _viewport_size() / view.size, rect.size * _viewport_size() / view.size)

# --- Keys -------------------------------------------------------------------

func key_rect(key: String) -> Rect2: return photo_rect(KEYS[key])

## `part`: 0 pressed, 1 hovered, 2 usable, 3 its own legend is lit.
func set_key(key: String, part: int, value: float) -> void:
	key_wanted[KEYS.keys().find(key)][part] = value

# --- Instruments --------------------------------------------------------------

## The chosen deck: its average mana value (the scale runs from 1 to 5) and its curve.
func show_deck(average: float, curve: Array) -> void:
	needle_wanted = clampf((average - 1.0) / 4.0, 0.0, 1.0) if average > 0.0 else 0.0
	var most := 0.0
	for count in curve: most += float(count) * float(count)
	most = sqrt(most)
	for index in 8: curve_wanted[index] = 1.3 * float(curve[index]) / most if most > 0.0 and index < curve.size() else 0.0

func show_friends(count: int) -> void:
	if count > friends_online: signal_flash = 1.0
	friends_online = count

func _move_instruments(delta: float) -> void:
	var step := minf(delta, 0.05)
	# A real needle overshoots a little, then settles.
	needle_speed += ((needle_wanted - needle) * 90.0 - needle_speed * 9.0) * step
	needle = clampf(needle + needle_speed * step, -0.04, 1.04)
	for index in 8: curve_shown[index] = lerpf(curve_shown[index], curve_wanted[index], 1.0 - exp(-delta * 5.0))
	trace_rush = move_toward(trace_rush, 1.0 if heart_load >= 0.0 else 0.0, delta * 2.0)
	trace_clock = fmod(trace_clock + delta * (0.75 + 3.0 * trace_rush), TAU * 100.0)
	friends_lit = move_toward(friends_lit, float(mini(friends_online, 8)), delta * 4.0)
	signal_flash = move_toward(signal_flash, 0.0, delta / 1.1)
	for value in [["needle", needle], ["curve", curve_shown], ["trace_clock", trace_clock], ["trace_rush", trace_rush], ["friends_lit", friends_lit], ["signal_flash", signal_flash]]: cabinet_material.set_shader_parameter(value[0], value[1])

# --- The deck's colors --------------------------------------------------------

## An ArtPalette pair, or empty for the photograph's own colors. A pair that comes
## while another is still spreading waits its turn; only the latest does.
func set_theme(pair: Dictionary, animated := true) -> void:
	theme_wanted = pair
	if theme_spread != null and theme_spread.is_running() and animated: return
	if theme_wanted == theme_shown: return
	if theme_spread != null: theme_spread.kill()
	_theme_parameter("theme_from", _theme_vector(theme_shown))
	_theme_parameter("theme_from_on", float(not theme_shown.is_empty()))
	theme_shown = theme_wanted
	_theme_parameter("theme_to", _theme_vector(theme_shown))
	_theme_parameter("theme_to_on", float(not theme_shown.is_empty()))
	if not animated:
		_theme_parameter("theme_front", 4000.0)
		return
	# Far enough to cross the whole window, however wide.
	var reach := 100.0
	for corner in [view.position, view.end, Vector2(view.position.x, view.end.y), Vector2(view.end.x, view.position.y)]: reach = maxf(reach, corner.distance_to(THEME_CENTER) + 100.0)
	theme_spread = create_tween()
	theme_spread.tween_method(func(value: float): _theme_parameter("theme_front", value), 0.0, reach, clampf(reach / THEME_SPEED, 0.9, 1.7)).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	theme_spread.finished.connect(func(): _theme_parameter("theme_front", 4000.0); set_theme.call_deferred(theme_wanted))

func _theme_vector(pair: Dictionary) -> Vector4:
	return Vector4.ZERO if pair.is_empty() else Vector4(pair.primary.x, pair.primary.y, pair.secondary.x, pair.secondary.y)

func _theme_parameter(parameter: String, value: Variant) -> void:
	cabinet_material.set_shader_parameter(parameter, value)
	for title in glasses: glasses[title].material.set_shader_parameter(parameter, value)

func set_theme_switch(on: bool, animated := true) -> void:
	if switch_travel != null: switch_travel.kill()
	if not animated:
		cabinet_material.set_shader_parameter("switch_down", 0.0 if on else 1.0)
		return
	switch_travel = create_tween()
	switch_travel.tween_method(func(value: float): cabinet_material.set_shader_parameter("switch_down", value), 1.0 if on else 0.0, 0.0 if on else 1.0, 0.08)

# --- Power surge --------------------------------------------------------------

## PLAY charges the bar until the table shows; anything else lets the light back.
func set_surge(on: bool) -> void:
	launching = on
	if not on: return
	drained = 0.0
	drain_speed = 0.0
	charge = 0.0
	charge_speed = 0.0
	flow = 0.0
	flow_clock = 0.0

func _move_surge(delta: float) -> void:
	if launching:
		# The log is put away once full, while the table appears: stay charged.
		var loaded := heart_load if heart_load >= 0.0 else 1.0
		# Steady however the load jumps; once it is full the rest takes half a second,
		# so the bar is never behind the table.
		# It runs a little ahead of the load, but only a full load fills it.
		var goal := minf(loaded + 0.16, 0.95) if loaded < 1.0 else 1.0
		var hurry := 2.0 if loaded >= 1.0 else 0.0
		charge_speed = lerpf(charge_speed, clampf((goal - charge) * 1.8, 0.0, maxf(CHARGE_SPEED, hurry * (1.0 - charge))), 1.0 - exp(-delta * 5.0))
		drain_speed = lerpf(drain_speed, clampf((minf(loaded + 0.2, 1.0) - drained) * 1.8, 0.0, CHARGE_SPEED), 1.0 - exp(-delta * 5.0))
		charge = minf(charge + charge_speed * delta, goal)
		if loaded >= 1.0: charge = move_toward(charge, 1.0, delta * 0.3)
		drained = minf(drained + drain_speed * delta, 1.0)
		flow_clock = fmod(flow_clock + delta / FLOW_SECONDS, 1.0)
	elif drained > 0.0: drained = move_toward(drained, 0.0, delta / 1.1)
	flow = move_toward(flow, 1.0 if launching and charge < 1.0 else 0.0, delta * 2.0)
	_show_surge(drained)

func _show_surge(level: float) -> void:
	deck_dim = smoothstep(0.0, 0.75, level)
	glasses.Deck.material.set_shader_parameter("glow_dim", deck_dim)
	for title in ["Party", "Friends"]: glasses[title].material.set_shader_parameter("picture_dim", level * 0.86)
	cabinet_material.set_shader_parameter("drained", level)
	cabinet_material.set_shader_parameter("surge_run", flow_clock)
	cabinet_material.set_shader_parameter("surge_flow", flow)

# --- PLAY -------------------------------------------------------------------

func play_rect() -> Rect2: return photo_rect(PLAY_KEY)

func set_play_enabled(value: bool) -> void:
	play_enabled = value
	if not value: set_play_hover(false)

func set_play_hover(hot: bool) -> void:
	if not hot and play_held: end_play_press(true)
	play_hot = hot and play_enabled

func _set_play_depth(value: float) -> void:
	play_depth = value
	cabinet_material.set_shader_parameter("play_depth", value)

func begin_play_press() -> void:
	if play_held: return
	play_held = true
	play_feedback_pending = true
	play_down_at = Time.get_ticks_msec()
	if play_travel != null: play_travel.kill()
	play_travel = create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	play_travel.tween_method(_set_play_depth, play_depth, 1.0, PLAY_PRESS_SECONDS)

func end_play_press(canceled: bool = false) -> void:
	if not play_held: return
	play_held = false
	if canceled: play_feedback_pending = false
	# A quick tap still bottoms out before the key springs back; a long hold
	# returns at once.
	var remaining := 0.0 if canceled else maxf(0.0, PLAY_PRESS_SECONDS - (Time.get_ticks_msec() - play_down_at) / 1000.0)
	if play_travel != null: play_travel.kill()
	play_travel = create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	if remaining > 0.0: play_travel.tween_method(_set_play_depth, play_depth, 1.0, remaining)
	play_travel.tween_method(_set_play_depth, 1.0 if remaining > 0.0 else play_depth, 0.0, 0.24)

func click_play() -> void:
	if not play_feedback_pending: begin_play_press()
	play_feedback_pending = false
	end_play_press()
	await wait_for_play_feedback()

func wait_for_play_feedback() -> void:
	# Release replaces the press with a new tween. Follow whichever is current.
	while play_travel != null and play_travel.is_running(): await get_tree().process_frame
	# Present the returned key before camera movement or synchronous setup work.
	if DisplayServer.get_name() == "headless": await get_tree().process_frame
	else: await RenderingServer.frame_post_draw

func pulse_ready_led() -> void:
	if ready_led_animation != null: ready_led_animation.kill()
	ready_led_animation = create_tween().set_trans(Tween.TRANS_SINE)
	ready_led_animation.tween_method(_set_ready_led_level, ready_led_level, 1.0, 0.12)
	ready_led_animation.tween_method(_set_ready_led_level, 1.0, 0.0, 0.48)

func _set_ready_led_level(value: float) -> void:
	ready_led_level = value
	cabinet_material.set_shader_parameter("ready_glow", value)

# --- Lights -----------------------------------------------------------------

func pulse_drive() -> void:
	drive_activity = 0.20
	drive_pulses += 1

func _process(delta: float) -> void:
	_move_instruments(delta)
	_move_surge(delta)
	var changed := false
	for index in 4:
		var wanted := clampf(lamps_lit - index, 0, 1)
		if is_equal_approx(lamp_levels[index], wanted): continue
		lamp_levels[index] = move_toward(lamp_levels[index], wanted, delta * 5.0)
		changed = true
	cabinet_material.set_shader_parameter("heart_load", charge if launching else heart_load)
	if changed: cabinet_material.set_shader_parameter("lamps", lamp_levels)
	for index in key_levels.size():
		for part in 4: key_levels[index][part] = move_toward(key_levels[index][part], key_wanted[index][part], delta * (14.0 if part == 0 else 8.0))
	cabinet_material.set_shader_parameter("key_states", key_levels)
	source_light = lerpf(source_light, source_row, 1.0 - exp(-delta * 16.0))
	cabinet_material.set_shader_parameter("source_light", source_light)
	# PLAY glows while it can be pressed, and flares with online ready changes.
	var glow := (1.3 if play_hot else 1.0) if play_enabled or play_held else 0.12
	if launching: glow = lerpf(1.0, 0.12, drained)
	play_light = move_toward(play_light, glow, delta * 5.0)
	cabinet_material.set_shader_parameter("play_light", play_light * (1.0 - 0.3 * play_depth) + 0.5 * ready_led_level)
	drive_activity = maxf(0, drive_activity - delta)
	var lit := drive_activity > 0 and sin(drive_activity * 140) > -0.25 if drive_log_active else working and sin(Time.get_ticks_msec() * 0.014) > 0
	# The lamp is photographed lit: activity flickers it, FORMAT turns it amber.
	cabinet_material.set_shader_parameter("drive_format", 1.0 if drive_format_active else 0.0)
	cabinet_material.set_shader_parameter("drive_lamp", 1.0 if lit or not (working or drive_log_active) else 0.12)

# --- Screen and transitions ---------------------------------------------------

func set_display(texture: Texture2D) -> void:
	screen_material.set_shader_parameter("display_texture", texture)

func set_screen(title: String, texture: Texture2D) -> void:
	glasses[title].material.set_shader_parameter("display_texture", texture)

func _screen(parameter: String, value: float) -> void:
	screen_material.set_shader_parameter(parameter, value)

func _tween_screen(tween: Tween, parameter: String, from: float, to: float, duration: float, delay := 0.0) -> void:
	tween.tween_method(func(value): _screen(parameter, value), from, to, duration).set_delay(delay)

## The glass is seen at an angle, so the picture straightens from the tube's own
## surface to window pixels over the move, and is exact before the handoff.
func zoom_into(texture: Texture2D, viewport_size: Vector2, tune_to: Texture2D = null) -> void:
	_screen("clean_view", 0.0)
	_screen("channel_progress", -1.0)
	_screen("reveal_progress", -1.0)
	_screen("projection_blend", 0.0)
	set_display(texture)
	animation = create_tween().set_parallel(true).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT if tune_to != null else Tween.EASE_IN_OUT)
	_move_view(animation, glass_view.bind(viewport_size), 1.1)
	_tween_screen(animation, "projection_blend", 0.0, 1.0, 0.75, 0.33)
	_tween_screen(animation, "clean_view", 0.0, 1.0, 0.45, 0.63)
	# The channel runs alongside the move and finishes before the handoff.
	if tune_to != null: change_channel(tune_to, 0.16)
	await animation.finished

## Fills the window with this picture, exactly as a finished zoom leaves it.
func prepare_zoom_out(texture: Texture2D, viewport_size: Vector2) -> void:
	set_display(texture)
	_screen("clean_view", 1.0)
	_screen("projection_blend", 1.0)
	_screen("channel_progress", -1.0)
	_screen("reveal_progress", -1.0)
	set_view(glass_view(viewport_size))

func zoom_out(texture: Texture2D, viewport_size: Vector2, duration: float = 0.95, tune_to: Texture2D = null) -> void:
	prepare_zoom_out(texture, viewport_size)
	animation = create_tween().set_parallel(true).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT if tune_to != null else Tween.EASE_IN_OUT)
	_move_view(animation, func(): return home_view, duration)
	_tween_screen(animation, "projection_blend", 1.0, 0.0, duration * 0.65)
	_tween_screen(animation, "clean_view", 1.0, 0.0, duration * 0.45)
	if tune_to != null: change_channel(tune_to, 0.12)
	await animation.finished
	_screen("channel_progress", -1.0)
	set_display(tune_to if tune_to != null else texture)

func reset_view() -> void:
	launch_generation += 1
	for tween in [animation, channel_animation, play_travel]:
		if tween != null: tween.kill()
	play_held = false
	play_feedback_pending = false
	play_hot = false
	_set_play_depth(0.0)
	working = false
	drive_log_active = false
	drive_format_active = false
	drive_activity = 0.0
	set_view(home_view)
	_screen("clean_view", 0.0)
	_screen("projection_blend", 0.0)
	_screen("channel_progress", -1.0)
	_screen("reveal_progress", -1.0)

func materialize_board(texture: Texture2D) -> void:
	set_display(texture)
	_screen("clean_view", 0.0)
	_screen("channel_progress", -1.0)
	_screen("reveal_progress", 0.0)
	animation = create_tween()
	_tween_screen(animation, "reveal_progress", 0.0, 1.0, 1.1)
	animation.tween_interval(0.18)
	await animation.finished
	_screen("reveal_progress", -1.0)

func change_channel(texture: Texture2D, delay: float = 0.0) -> void:
	var generation := launch_generation
	screen_material.set_shader_parameter("channel_texture", texture)
	screen_material.set_shader_parameter("channel_progress", 0.0)
	if channel_animation != null: channel_animation.kill()
	channel_animation = create_tween()
	if delay > 0.0: channel_animation.tween_interval(delay)
	channel_animation.tween_method(func(value): screen_material.set_shader_parameter("channel_progress", value), 0.0, 1.0, 0.70)
	var running := channel_animation
	while running.is_running(): await get_tree().process_frame
	if generation != launch_generation: return
	set_display(texture)
	screen_material.set_shader_parameter("channel_progress", -1.0)
