extends Node3D
signal disk_entering
signal view_changed
## The baked Astra workstation. The cabinet, the two side monitors, their light
## and their shadows are one rendered photograph (assets/astra/cabinet.png) with
## its screen glow and lamps as separate passes; the glass, dials, meter needle
## and the travelling floppy are live geometry in the model's own coordinates.
## The camera therefore never moves or turns: zooming only pans and scales its
## lens (`view`, in photograph pixels), which keeps every live part registered.
const CABINET := preload("res://assets/astra/cabinet.png")
const SPILL := preload("res://assets/astra/spill.png")
const MODEL := preload("res://assets/astra/workstation.glb")
const FRAME := Vector2(2560, 1440)
const UNIT := 0.5454545 / 2560.0 # tangent per photograph pixel: 66 mm lens, 36 mm film
const CAMERA_POSE := Transform3D(
	Vector3(1, 0, 0), Vector3(0, 0.998625, -0.052428),
	Vector3(0, 0.052428, 0.998625), Vector3(0, 2.87, 24))
## The hardware's silhouette: all three monitors, down to the base plate.
const DEVICE := Rect2(100, 220, 2360, 846)
const PARTY_GLASS := Rect2(153, 445, 413, 295)
const FRIENDS_GLASS := Rect2(1994, 445, 413, 295)
const MAIN_TINT := Color("04eddb")
const SIDE_TINT := Color("b538ff")
## Buttons rendered into the photograph, in the cabinet shader's order.
const KEYS := {
	"play": Rect2(1557, 939, 180, 67), "host": Rect2(130, 781, 135, 57), "join": Rect2(275, 781, 135, 57),
	"manage": Rect2(1965, 780, 135, 57), "invite": Rect2(2109, 780, 135, 57)}
## The dials are scenery for now: live geometry, but without a function.
const DIAL_NAMES := ["PowerDial", "SelectDial", "ActionDial"]
const DIAL_FINISHES := {
	"Bakelite": Color("221820"), "Bead blasted aluminium": Color("53464b"),
	"Dial faces": Color("211c21"), "Porcelain enamel": Color("b39987")}
const PRESS_SECONDS := 0.10
## Floppy drive on the lower front; Z is the feed direction.
const PLATE_Z := 0.243
const DRIVE_CENTER := Vector3(0.3035, 0.3475, PLATE_Z)
const SLOT_WIDTH := 1.245
const DISK_SIZE := 1.18
const DRIVE_ROTATION := Quaternion(-0.5, -0.5, -0.5, 0.5)
var camera: Camera3D
var view := Rect2(Vector2.ZERO, FRAME)
var home_view := Rect2(Vector2.ZERO, FRAME)
var screen: MeshInstance3D
var screen_material: ShaderMaterial
var cabinet_material: ShaderMaterial
var disk: Node3D
var disk_face: MeshInstance3D
var disk_body: MeshInstance3D
var animation: Tween
var channel_animation: Tween
var working := false
var drive_log_active := false
var drive_format_active := false
var drive_activity := 0.0
var drive_pulses := 0
var drive_open := false
var launch_generation := 0
var dials: Array[MeshInstance3D] = []
var needle: MeshInstance3D
var key_states := {}
var key_tweens := {}
## 0 at rest, 1 fully down.
var play_travel := 0.0
var play_held := false
var play_feedback_pending := false
var play_down_at := 0
var play_enabled := false
var ready_led_animation: Tween
var ready_led_level := 0.0
## How much of the six-lamp bar is lit, 0 to 1 from the left.
var lamp_fill := 1.0
var lamp_levels := PackedFloat32Array([0, 0, 0, 0, 0, 0])
var play_light := 0.0
var meter := 0.0

func _ready() -> void:
	var environment := WorldEnvironment.new()
	var settings := Environment.new()
	settings.background_mode = Environment.BG_COLOR
	settings.background_color = Color("09090e")
	environment.environment = settings
	add_child(environment)
	camera = Camera3D.new()
	camera.transform = CAMERA_POSE
	add_child(camera)
	camera.make_current()
	_build_cabinet()
	_build_controls()
	disk = Node3D.new()
	add_child(disk)
	disk_body = MeshInstance3D.new()
	disk_body.mesh = _floppy_body()
	disk.add_child(disk_body)
	disk_face = MeshInstance3D.new()
	var face := QuadMesh.new()
	face.size = Vector2.ONE
	disk_face.mesh = face
	disk_face.position.z = 0.022
	disk.add_child(disk_face)
	disk.hide()
	set_view(home_view)

func _shader(path: String) -> ShaderMaterial:
	var material := ShaderMaterial.new()
	material.shader = load("res://scripts/app/" + path)
	return material

## Both surfaces that show the photograph carry the same screen light.
func _light(material: ShaderMaterial) -> void:
	material.set_shader_parameter("cabinet", CABINET)
	material.set_shader_parameter("spill", SPILL)
	set_glow(1.0)

func set_glow(main_level: float) -> void:
	for material in [cabinet_material, screen_material]:
		if material != null: material.set_shader_parameter("levels", Vector3(main_level, 1.0, 1.0))

func _build_cabinet() -> void:
	cabinet_material = _shader("AstraCabinet.gdshader")
	for lamp in range(1, 7): cabinet_material.set_shader_parameter("lamp%d" % lamp, load("res://assets/astra/lamp%d.png" % lamp))
	cabinet_material.set_shader_parameter("play", preload("res://assets/astra/play.png"))
	for key in KEYS: key_states[key] = Vector4(0, 0, 1, 0)
	_light(cabinet_material)
	_update_keys()
	var plane := QuadMesh.new()
	plane.size = Vector2.ONE * 400.0
	var backdrop := MeshInstance3D.new()
	backdrop.mesh = plane
	backdrop.material_override = cabinet_material
	backdrop.transform = CAMERA_POSE * Transform3D(Basis.IDENTITY, Vector3(0, 0, -60))
	add_child(backdrop)

func _build_controls() -> void:
	var rig := MODEL.instantiate()
	add_child(rig)
	screen = rig.get_node("MainDisplay")
	screen_material = _shader("AstraGlass.gdshader")
	_light(screen_material)
	for parameter in ["clean_view", "projection_blend"]: screen_material.set_shader_parameter(parameter, 0.0)
	for parameter in ["channel_progress", "reveal_progress"]: screen_material.set_shader_parameter(parameter, -1.0)
	screen.material_override = screen_material
	# Party and Friends are ordinary controls laid over their glass.
	for side in ["PartyDisplay", "FriendsDisplay"]: rig.get_node(side).hide()
	needle = rig.get_node("MeterNeedle")
	var ink := _shader("AstraDial.gdshader")
	ink.set_shader_parameter("tint", Color("102427"))
	needle.material_override = ink
	for dial_name in DIAL_NAMES:
		var dial := rig.get_node(dial_name) as MeshInstance3D
		dials.append(dial)
		for index in dial.mesh.get_surface_count():
			var material := _shader("AstraDial.gdshader")
			material.set_shader_parameter("tint", DIAL_FINISHES.get(dial.mesh.surface_get_material(index).resource_name, Color("392d34")))
			dial.set_surface_override_material(index, material)

# --- Lens -------------------------------------------------------------------

## Shows this part of the photograph (its pixels) across the whole viewport.
func set_view(rect: Rect2) -> void:
	view = rect
	var near := 0.05
	var center := rect.get_center() - FRAME * 0.5
	camera.set_frustum(rect.size.y * UNIT * near, Vector2(center.x, -center.y) * UNIT * near, near, 200.0)
	view_changed.emit()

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
	return Rect2(Vector2(1144, 585) - extent * 0.5, extent)

func _move_view(tween: Tween, target: Callable, duration: float) -> void:
	var from := view
	tween.tween_method(func(value: float):
		var to: Rect2 = target.call()
		set_view(Rect2(from.position.lerp(to.position, value), from.size.lerp(to.size, value))), 0.0, 1.0, duration)

func photo_point(world_point: Vector3) -> Vector2:
	var local := CAMERA_POSE.affine_inverse() * world_point
	return FRAME * 0.5 + Vector2(local.x, -local.y) / (-local.z * UNIT)

func window_point(world_point: Vector3) -> Vector2:
	return (photo_point(world_point) - view.position) * _viewport_size() / view.size

func _viewport_size() -> Vector2:
	return get_viewport().get_visible_rect().size

## World position of a window point at this distance in front of the camera.
func _window_position(point: Vector2, depth: float) -> Vector3:
	var photo := view.position + point * view.size / _viewport_size() - FRAME * 0.5
	return CAMERA_POSE * Vector3(photo.x * UNIT * depth, -photo.y * UNIT * depth, -depth)

## The curved glass, fitted to the model's MainDisplay UVs.
func screen_point(uv: Vector2) -> Vector3:
	var q := uv * 2.0 - Vector2.ONE
	return Vector3(
		-0.682 + 1.4494 * q.x - 0.0746 * q.x * q.y * q.y,
		2.309 - 1.4044 * q.y + 0.0472 * q.x * q.x * q.y,
		0.6371 - 0.2127 * q.y * q.y - 0.2375 * q.x * q.x + 0.0395 * q.x * q.x * q.y * q.y)

func screen_uv(point: Vector2) -> Vector2:
	var uv := Vector2(0.5, 0.5)
	for iteration in range(8):
		var here := window_point(screen_point(uv))
		var across := (window_point(screen_point(uv + Vector2(0.01, 0))) - here) * 100.0
		var down := (window_point(screen_point(uv + Vector2(0, 0.01))) - here) * 100.0
		var area := across.cross(down)
		if absf(area) < 0.0001: return Vector2(-1, -1)
		var miss := point - here
		uv += Vector2(miss.cross(down), across.cross(miss)) / area
		uv = uv.clamp(Vector2(-0.5, -0.5), Vector2(1.5, 1.5))
	return uv if Rect2(0, 0, 1, 1).has_point(uv) else Vector2(-1, -1)

# --- Keys and lamps -----------------------------------------------------------

func _update_keys() -> void:
	var packed := PackedVector4Array()
	for key in KEYS: packed.append(key_states[key])
	cabinet_material.set_shader_parameter("keys", packed)

func _set_key(value: float, key: String, part: int) -> void:
	key_states[key][part] = value
	if key == "play" and part == 0: play_travel = value
	_update_keys()

## Parts: 0 press, 1 hover, 2 enabled, 3 blank engraving.
func move_key(key: String, part: int, value: float, seconds := 0.10) -> void:
	var id := [key, part]
	if key_tweens.get(id) != null: key_tweens[id].kill()
	key_tweens[id] = create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	key_tweens[id].tween_method(_set_key.bind(key, part), key_states[key][part], value, seconds)

func set_play_hover(hot: bool) -> void:
	if not hot and play_held: end_play_press(true)
	move_key("play", 1, 1.0 if hot and play_enabled else 0.0)

func set_play_enabled(value: bool) -> void:
	play_enabled = value
	if not value: set_play_hover(false)

func begin_play_press() -> void:
	if play_held: return
	play_held = true
	play_feedback_pending = true
	play_down_at = Time.get_ticks_msec()
	_update_play_lamp()
	move_key("play", 0, 1.0, PRESS_SECONDS)

func end_play_press(canceled: bool = false) -> void:
	if not play_held: return
	play_held = false
	if canceled: play_feedback_pending = false
	# A quick tap still finishes the press before the key springs back; a long
	# hold returns at once.
	var remaining := 0.0 if canceled else maxf(0.0, PRESS_SECONDS - (Time.get_ticks_msec() - play_down_at) / 1000.0)
	var id := ["play", 0]
	if key_tweens.get(id) != null: key_tweens[id].kill()
	var release := create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	if remaining > 0.0: release.tween_method(_set_key.bind("play", 0), play_travel, 1.0, remaining)
	release.tween_method(_set_key.bind("play", 0), 1.0 if remaining > 0.0 else play_travel, 0.0, 0.18)
	release.tween_callback(_update_play_lamp)
	key_tweens[id] = release

func click_play() -> void:
	if not play_feedback_pending: begin_play_press()
	play_feedback_pending = false
	end_play_press()
	await wait_for_play_feedback()

func wait_for_play_feedback() -> void:
	# Release replaces the press with a new tween. Follow whichever is current.
	while key_tweens.get(["play", 0]) != null and key_tweens[["play", 0]].is_running(): await get_tree().process_frame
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
	_update_play_lamp()

func _update_play_lamp() -> void:
	cabinet_material.set_shader_parameter("ready_glow", 1.0 if play_held else ready_led_level)

# --- Floppy -----------------------------------------------------------------

func set_disk_face(texture: Texture2D, color: Color) -> void:
	for part in [disk_face, disk_body]:
		var material := _shader("AstraDisk.gdshader")
		var is_body: bool = part == disk_body
		material.set_shader_parameter("is_body", is_body)
		material.set_shader_parameter("has_texture", not is_body and texture != null)
		material.set_shader_parameter("face_color", color if is_body else Color("45636d"))
		material.set_shader_parameter("plate_z", PLATE_Z)
		if not is_body and texture != null: material.set_shader_parameter("face_texture", texture)
		part.material_override = material

## Where a real-size disk looks exactly like its carousel copy.
func _carousel_pose(cover: Rect2, tilt: float) -> Transform3D:
	var depth := DISK_SIZE * _viewport_size().x / (view.size.x * UNIT * maxf(1.0, cover.size.x))
	var facing := CAMERA_POSE.basis.get_rotation_quaternion() * Quaternion(Vector3.BACK, -tilt)
	return Transform3D(Basis(facing), _window_position(cover.get_center(), depth))

func insert_deck(texture: Texture2D, cover: Rect2, tilt: float = 0.0, color: Color = Color("c9a34e")) -> bool:
	launch_generation += 1
	var generation := launch_generation
	working = true
	set_disk_face(texture, color)
	var start := _carousel_pose(cover, tilt)
	disk.position = start.origin
	disk.quaternion = start.basis.get_rotation_quaternion()
	disk.scale = Vector3.ONE * DISK_SIZE
	disk.show()
	animation = create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)
	animation.set_parallel(true)
	# Finish the lift and turn clear of the cabinet, then feed straight in.
	animation.tween_property(disk, "position", DRIVE_CENTER + Vector3(0, 0, 0.95), 0.70)
	animation.tween_property(disk, "quaternion", DRIVE_ROTATION, 0.70)
	animation.chain().tween_property(disk, "position", DRIVE_CENTER + Vector3(0, 0, DISK_SIZE * 0.5 + 0.03), 0.30).set_trans(Tween.TRANS_SINE)
	animation.chain().tween_callback(func(): disk_entering.emit())
	animation.chain().tween_property(disk, "position:z", PLATE_Z - DISK_SIZE * 0.5 - 0.02, 0.95).set_trans(Tween.TRANS_SINE)
	var running := animation
	while running.is_running(): await get_tree().process_frame
	if generation != launch_generation: return false
	disk.hide()
	_sync_drive_door()
	return true

func eject_deck(cover: Rect2, tilt: float, disconnect_texture: Texture2D = null) -> void:
	working = true
	disk.position = DRIVE_CENTER - Vector3(0, 0, DISK_SIZE * 0.5 + 0.02)
	disk.quaternion = DRIVE_ROTATION
	disk.scale = Vector3.ONE * DISK_SIZE
	disk.show()
	# Lose the signal as the session disk starts clearing the drive contacts.
	# Its independent tween overlaps the physical ejection without pausing it.
	if disconnect_texture != null: change_channel(disconnect_texture, 0.28)
	var landing := _carousel_pose(cover, tilt)
	animation = create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)
	animation.tween_property(disk, "position:z", PLATE_Z + DISK_SIZE * 0.5 + 0.12, 0.65)
	animation.set_parallel(true)
	animation.chain().tween_property(disk, "position", landing.origin, 0.95)
	animation.tween_property(disk, "quaternion", landing.basis.get_rotation_quaternion(), 0.95)
	await animation.finished
	disk.hide()
	_sync_drive_door()
	working = false

func _sync_drive_door() -> void:
	# The drive counts as open just before an edge reaches it and closes once the disk is
	# fully past, for PLAY, resume and both ejections alike.
	var reach := DISK_SIZE * 0.5
	drive_open = disk != null and disk.visible and disk.position.distance_to(Vector3(DRIVE_CENTER.x, DRIVE_CENTER.y, disk.position.z)) < 0.05 and (disk.quaternion * Vector3.BACK).dot(Vector3.UP) > 0.9 and disk.position.z - reach < PLATE_Z + 0.08 and disk.position.z + reach > PLATE_Z

func pulse_drive() -> void:
	drive_activity = 0.20
	drive_pulses += 1

func _process(delta: float) -> void:
	_sync_drive_door()
	if disk.visible:
		var near := 1.0 - smoothstep(0.6, 5.0, disk.position.distance_to(DRIVE_CENTER))
		for part in [disk_face, disk_body]: part.material_override.set_shader_parameter("approach", near)
	drive_activity = maxf(0, drive_activity - delta)
	var lit := drive_activity > 0 and sin(drive_activity * 140) > -0.25 if drive_log_active else working and sin(Time.get_ticks_msec() * 0.014) > 0
	cabinet_material.set_shader_parameter("drive_format", 1.0 if drive_format_active else 0.0)
	cabinet_material.set_shader_parameter("drive", (1.0 if lit else 0.12) if working or drive_log_active else 0.8)
	var ease_in := 1.0 - exp(-delta * 9.0)
	for lamp in lamp_levels.size():
		lamp_levels[lamp] = lerpf(lamp_levels[lamp], clampf(lamp_fill * lamp_levels.size() - lamp, 0.0, 1.0), ease_in)
	cabinet_material.set_shader_parameter("lamps", lamp_levels)
	play_light = lerpf(play_light, 1.35 if play_held or ready_led_level > 0.0 else 1.0 if play_enabled else 0.22, ease_in)
	cabinet_material.set_shader_parameter("play_light", play_light)
	# The meter idles low and jumps with drive activity.
	var time := Time.get_ticks_msec() * 0.001
	var signal_level := 0.22 + 0.035 * sin(time * 1.3) + 0.02 * sin(time * 3.1)
	if working or drive_log_active: signal_level += 0.2 + (0.34 if lit else 0.0)
	meter = lerpf(meter, signal_level, 1.0 - exp(-delta * 7.0))
	needle.rotation.z = lerpf(0.60, -0.60, clampf(meter, 0.0, 1.0))

# --- Screen and transitions ---------------------------------------------------

func set_display(texture: Texture2D) -> void:
	screen_material.set_shader_parameter("display_texture", texture)

func _screen(parameter: String, value: float) -> void:
	screen_material.set_shader_parameter(parameter, value)

func _tween_screen(tween: Tween, parameter: String, from: float, to: float, duration: float, delay := 0.0) -> void:
	tween.tween_method(func(value): _screen(parameter, value), from, to, duration).set_delay(delay)

## The glass is curved, so the picture straightens from the tube's own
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
	for tween in [animation, channel_animation, key_tweens.get(["play", 0])]:
		if tween != null: tween.kill()
	play_held = false
	play_feedback_pending = false
	_set_key(0.0, "play", 0)
	set_play_hover(false)
	set_glow(1.0)
	_update_play_lamp()
	working = false
	drive_log_active = false
	drive_format_active = false
	drive_activity = 0.0
	disk.hide()
	_sync_drive_door()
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
	channel_animation.tween_method(func(value):
		screen_material.set_shader_parameter("channel_progress", value)
		# Losing the signal dips the light it throws on the cabinet.
		set_glow(1.0 - 0.45 * sin(value * PI)), 0.0, 1.0, 0.70)
	var running := channel_animation
	while running.is_running(): await get_tree().process_frame
	if generation != launch_generation: return
	set_display(texture)
	screen_material.set_shader_parameter("channel_progress", -1.0)

func _floppy_body() -> ArrayMesh:
	# Closed thin shell with the same clipped upper-left corner as the face.
	var outline := PackedVector2Array([
		Vector2(-0.493, 0.408), Vector2(-0.408, 0.493), Vector2(0.47, 0.493),
		Vector2(0.493, 0.47), Vector2(0.493, -0.47), Vector2(0.47, -0.493),
		Vector2(-0.47, -0.493), Vector2(-0.493, -0.47)])
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	tool.set_smooth_group(-1)
	for index in range(outline.size()):
		var next := (index + 1) % outline.size()
		var a := Vector3(outline[index].x, outline[index].y, -0.02)
		var b := Vector3(outline[next].x, outline[next].y, -0.02)
		_tri(tool, a, b, b + Vector3(0, 0, 0.04))
		_tri(tool, a, b + Vector3(0, 0, 0.04), a + Vector3(0, 0, 0.04))
	var indices := Geometry2D.triangulate_polygon(outline)
	for triangle in range(0, indices.size(), 3):
		var a := Vector3(outline[indices[triangle]].x, outline[indices[triangle]].y, -0.02)
		var b := Vector3(outline[indices[triangle + 1]].x, outline[indices[triangle + 1]].y, -0.02)
		var c := Vector3(outline[indices[triangle + 2]].x, outline[indices[triangle + 2]].y, -0.02)
		_tri(tool, a, b, c)
		_tri(tool, c + Vector3(0, 0, 0.04), b + Vector3(0, 0, 0.04), a + Vector3(0, 0, 0.04))
	tool.generate_normals()
	return tool.commit()

func _tri(tool: SurfaceTool, a: Vector3, b: Vector3, c: Vector3) -> void:
	tool.add_vertex(a)
	tool.add_vertex(b)
	tool.add_vertex(c)
