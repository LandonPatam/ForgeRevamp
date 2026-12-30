extends Node3D
signal disk_entering
## The baked Astra computer. The cabinet, its light and its shadows are one
## rendered photograph (assets/astra/cabinet.png), with its party lights and PLAY
## button as added light; the glass and the travelling floppy are live geometry in the model's own coordinates. The camera therefore never moves or turns: zooming
## only pans and scales its lens (`view`, in photograph pixels), which keeps
## every live part registered with the photograph.
const CABINET := preload("res://assets/astra/cabinet.png")
const MODEL := preload("res://assets/astra/controls.glb")
## Photograph coordinates: half the pixels of the 5120x2880 file.
const FRAME := Vector2(2560, 1440)
## The render's lens is shifted: its axis meets the photograph here.
const PRINCIPAL := Vector2(1280, 579.2)
const UNIT := 0.00028698979 # tangent per photograph pixel
const CAMERA_POSE := Transform3D(Basis.IDENTITY, Vector3(0, 2.014, 14.95))
## The computer's silhouette, down to the lower edge of its front panel.
const DEVICE := Rect2(635, 79, 1291, 961)
## The PLAY button in its surround.
const PLAY_KEY := Rect2(1628.5, 949, 210.5, 57.5)
const PLAY_PRESS_SECONDS := 0.09
## Knobs, in the model's order. The third has no function yet.
enum {BRIGHT_DIAL, DECK_DIAL}
const DIAL_NAMES := ["PowerDial", "SelectDial", "ActionDial"]
const DIAL_RADIUS := 0.205
const DIAL_FINISHES := {
	"Bakelite": Color("221820"), "Bead blasted aluminium": Color("99828c"),
	"Dial faces": Color("423643"), "Porcelain enamel": Color("ffdfb8")}
const DECK_STEP := 0.77
const DIMMED := 0.56
## The photographed floppy drive; Z is the feed direction and PLATE_Z the back
## of its throat, past which the disk is out of sight.
const PLATE_Z := 0.18
const DRIVE_CENTER := Vector3(0.49, 0.364, PLATE_Z)
const SLOT_WIDTH := 1.327
const DISK_SIZE := 1.27
## A paused game's disk rests with this much of it out of the slot.
const PARKED_OUT := 0.72
## It tips down as it comes out, or the camera would see only its edge.
const PARKED_TIP := 0.17
const DRIVE_ROTATION := Quaternion(-0.5, -0.5, -0.5, 0.5)
var camera: Camera3D
var view := Rect2(Vector2.ZERO, FRAME)
var home_view := Rect2(Vector2.ZERO, FRAME)
var screen: MeshInstance3D
var screen_material: ShaderMaterial
var cabinet_material: ShaderMaterial
## How many of the four party lights are lit; fractions dim the last one.
var lamps_lit := 1.0
var lamp_levels := PackedFloat32Array([0, 0, 0, 0])
var disk: Node3D
var disk_face: MeshInstance3D
var disk_body: MeshInstance3D
var animation: Tween
var channel_animation: Tween
var working := false
## The paused game's disk rests in the drive.
var parked := false
## Lit as a resting disk rather than one passing into the drive.
var resting := false
var drive_log_active := false
var drive_format_active := false
var drive_activity := 0.0
var drive_pulses := 0
var launch_generation := 0
var dials: Array[MeshInstance3D] = []
var dial_turns: Array[Tween] = [null, null, null]
var dial_hovers: Array[Tween] = [null, null, null]
var deck_angle := 0.0
var brightness := 1.0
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

func _build_cabinet() -> void:
	cabinet_material = _shader("AstraCabinet.gdshader")
	cabinet_material.set_shader_parameter("cabinet", CABINET)
	cabinet_material.set_shader_parameter("ready_glow", 0.0)
	for layer in ["lamp1", "lamp2", "lamp3", "lamp4", "play"]: cabinet_material.set_shader_parameter(layer, load("res://assets/astra/%s.png" % layer))
	cabinet_material.set_shader_parameter("lamps", lamp_levels)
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
	screen = rig.get_node("MenuSurface")
	screen_material = _shader("AstraGlass.gdshader")
	screen_material.set_shader_parameter("cabinet", CABINET)
	for parameter in ["clean_view", "projection_blend"]: screen_material.set_shader_parameter(parameter, 0.0)
	for parameter in ["channel_progress", "reveal_progress"]: screen_material.set_shader_parameter(parameter, -1.0)
	screen_material.set_shader_parameter("brightness", brightness)
	screen.material_override = screen_material
	for dial_name in DIAL_NAMES:
		var dial := rig.get_node(dial_name) as MeshInstance3D
		dials.append(dial)
		# The photograph shows its own knobs until their controls are decided; the
		# live ones still carry the turns and hit areas.
		dial.hide()
		for index in dial.mesh.get_surface_count():
			var material := _shader("AstraDial.gdshader")
			material.set_shader_parameter("tint", DIAL_FINISHES.get(dial.mesh.surface_get_material(index).resource_name, Color("392d34")))
			dial.set_surface_override_material(index, material)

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
	var width := minf(620.0, 620.0 * aspect)
	var extent := Vector2(width, width / aspect)
	return Rect2(Vector2(1114, 507.4) - extent * 0.5, extent)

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

## World position of a window point at this distance in front of the camera.
func _window_position(point: Vector2, depth: float) -> Vector3:
	var photo := view.position + point * view.size / _viewport_size() - PRINCIPAL
	return CAMERA_POSE * Vector3(photo.x * UNIT * depth, -photo.y * UNIT * depth, -depth)

## The curved glass, fitted to the model's MenuSurface UVs.
func screen_point(uv: Vector2) -> Vector3:
	var q := uv * 2.0 - Vector2.ONE
	return Vector3(
		-0.682 + 1.449 * q.x - 0.074 * q.x * q.y * q.y,
		2.309 - 1.404 * q.y + 0.0465 * q.x * q.x * q.y,
		0.6326 - 0.1992 * q.y * q.y - 0.2242 * q.x * q.x)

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

# --- Knobs ------------------------------------------------------------------

func dial_rect(index: int) -> Rect2:
	var center := dials[index].position + Vector3(0, 0, 0.1)
	var bounds := Rect2(window_point(center), Vector2.ZERO)
	for offset in [Vector3.LEFT, Vector3.RIGHT, Vector3.UP, Vector3.DOWN]:
		bounds = bounds.expand(window_point(center + offset * DIAL_RADIUS))
	return bounds

func set_dial_hover(index: int, hot: bool) -> void:
	var level := 1.0 if hot else 0.0
	if dial_hovers[index] != null: dial_hovers[index].kill()
	dial_hovers[index] = create_tween()
	dial_hovers[index].tween_method(_set_dial_glow.bind(index), _dial_glow(index), level, 0.10)

func _dial_glow(index: int) -> float:
	var value: Variant = (dials[index].get_surface_override_material(0) as ShaderMaterial).get_shader_parameter("hover")
	return float(value) if value != null else 0.0

func _set_dial_glow(value: float, index: int) -> void:
	for surface in dials[index].mesh.get_surface_count():
		(dials[index].get_surface_override_material(surface) as ShaderMaterial).set_shader_parameter("hover", value)

func turn_dial(index: int, angle: float, seconds := 0.19) -> void:
	if dial_turns[index] != null: dial_turns[index].kill()
	dial_turns[index] = create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	dial_turns[index].tween_property(dials[index], "rotation:z", angle, seconds)

func step_deck_dial(direction: int) -> void:
	deck_angle -= DECK_STEP * direction
	turn_dial(DECK_DIAL, deck_angle)

func set_brightness(value: float, animated := true) -> void:
	brightness = value
	screen_material.set_shader_parameter("brightness", value)
	var angle := 1.55 if value < 0.8 else 0.0
	if animated: turn_dial(BRIGHT_DIAL, angle)
	else: dials[BRIGHT_DIAL].rotation.z = angle

# --- PLAY -------------------------------------------------------------------

func play_rect() -> Rect2:
	return Rect2((PLAY_KEY.position - view.position) * _viewport_size() / view.size, PLAY_KEY.size * _viewport_size() / view.size)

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

# --- Floppy -----------------------------------------------------------------

func set_disk_face(texture: Texture2D, color: Color) -> void:
	resting = false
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
	animation.tween_property(disk, "position", DRIVE_CENTER + Vector3(0, 0, DISK_SIZE * 0.5 + 0.60), 0.70)
	animation.tween_property(disk, "quaternion", DRIVE_ROTATION, 0.70)
	animation.chain().tween_property(disk, "position", DRIVE_CENTER + Vector3(0, 0, DISK_SIZE * 0.5 + 0.03), 0.30).set_trans(Tween.TRANS_SINE)
	animation.chain().tween_callback(func(): disk_entering.emit())
	animation.chain().tween_property(disk, "position:z", PLATE_Z - DISK_SIZE * 0.5 - 0.02, 0.95).set_trans(Tween.TRANS_SINE)
	var running := animation
	while running.is_running(): await get_tree().process_frame
	if generation != launch_generation: return false
	disk.hide()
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
	working = false

## Holds the disk with this much of it out of the slot.
func _hold_in_drive(out: float) -> void:
	var tip := Quaternion(Vector3.RIGHT, PARKED_TIP * clampf(out / PARKED_OUT, 0.0, 1.0))
	disk.position = Vector3(DRIVE_CENTER.x, DRIVE_CENTER.y, PLATE_Z) + tip * Vector3(0, 0, out - DISK_SIZE * 0.5)
	disk.quaternion = tip * DRIVE_ROTATION
	disk.scale = Vector3.ONE * DISK_SIZE

func _place_in_drive(out: float) -> void:
	resting = true
	_hold_in_drive(out)
	disk.show()
	_fade_disk(1.0)

func _fade_disk(value: float) -> void:
	for part in [disk_face, disk_body]: part.material_override.set_shader_parameter("fade", value)

func park_disk(face: Texture2D, color: Color) -> void:
	if parked: return
	parked = true
	set_disk_face(face, color)
	_place_in_drive(PARKED_OUT)

func remove_parked() -> void:
	if parked: disk.hide()
	parked = false

func fade_parked() -> void:
	if not parked: return
	parked = false
	var fade := create_tween()
	fade.tween_method(_fade_disk, 1.0, 0.0, 0.18)
	fade.tween_callback(func():
		disk.hide()
		_fade_disk(1.0))

## The paused disk slides partway out while the monitor loses the table's signal.
func eject_parked(face: Texture2D, color: Color, signal_texture: Texture2D) -> void:
	working = true
	set_disk_face(face, color)
	_place_in_drive(-0.02)
	change_channel(signal_texture, 0.28)
	animation = create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	animation.tween_method(_hold_in_drive, -0.02, PARKED_OUT, 0.98)
	await animation.finished
	parked = true
	working = false

func insert_parked(face: Texture2D, color: Color) -> void:
	launch_generation += 1
	park_disk(face, color)
	parked = false
	working = true
	disk_entering.emit()
	animation = create_tween().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	animation.tween_method(_hold_in_drive, PARKED_OUT, -0.02, 0.75)
	var running := animation
	while running.is_running(): await get_tree().process_frame
	if not parked: disk.hide()

## Window bounds of the disk's exposed part, with room to click it.
func parked_rect() -> Rect2:
	var bounds := Rect2(window_point(Vector3(DRIVE_CENTER.x, DRIVE_CENTER.y, PLATE_Z)), Vector2.ZERO)
	for x in [-0.5, 0.5]:
		for out in [0.0, PARKED_OUT]: bounds = bounds.expand(window_point(Vector3(DRIVE_CENTER.x + x * DISK_SIZE, DRIVE_CENTER.y, PLATE_Z) + Quaternion(Vector3.RIGHT, PARKED_TIP) * Vector3(0, 0, out)))
	return bounds.grow_individual(0, 6, 0, 6)

func pulse_drive() -> void:
	drive_activity = 0.20
	drive_pulses += 1

func _process(delta: float) -> void:
	if disk.visible:
		var near := 0.2 if resting else 1.0 - smoothstep(0.6, 5.0, disk.position.distance_to(DRIVE_CENTER))
		for part in [disk_face, disk_body]: part.material_override.set_shader_parameter("approach", near)
	var changed := false
	for index in 4:
		var wanted := clampf(lamps_lit - index, 0, 1)
		if is_equal_approx(lamp_levels[index], wanted): continue
		lamp_levels[index] = move_toward(lamp_levels[index], wanted, delta * 5.0)
		changed = true
	if changed: cabinet_material.set_shader_parameter("lamps", lamp_levels)
	# PLAY glows while it can be pressed, and flares with online ready changes.
	var glow := (1.3 if play_hot else 1.0) if play_enabled or play_held else 0.12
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
	disk.hide()
	parked = false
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

func _floppy_body() -> ArrayMesh:
	# Closed thin shell with the same clipped upper-left corner as the face.
	var outline := PackedVector2Array([
		Vector2(-0.494, 0.397), Vector2(-0.420, 0.472), Vector2(0.494, 0.472),
		Vector2(0.494, -0.472), Vector2(-0.494, -0.472)])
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
