extends Control
## A deck's cover in the carousel: its commander's card in a thin frame of the
## deck's own color. Loop copies paint from the same source (CarouselCopy).
const Appearance = preload("res://scripts/app/DeckAppearance.gd")
## The whole card inside its frame.
const COVER := Vector2(242, 331)
const ROUND := 20.0
signal repainted
var deck: Dictionary = {}
var images: Node
var selected := false
var shell_color := Color("c9a34e")
var artwork: Texture2D
## Covers request their artwork only once they, or a copy of them, first show:
## with Forge's precons listed, most of the carousel starts off-screen.
var face_ready := false

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	shell_color = Appearance.color_for(deck)
	pivot_offset = size * 0.5
	resized.connect(func(): pivot_offset = size * 0.5; _repaint())
	if images != null:
		images.available.connect(func(key):
			var current: Dictionary = deck.get("cover", {})
			if face_ready and key == current.get("key", ""): _set_artwork(images.request_texture(current)))
	visibility_changed.connect(_ensure_visible_face)
	# The carousel places (and hides) new covers in the same frame they are added.
	_ensure_visible_face.call_deferred()

func _ensure_visible_face() -> void:
	if visible: ensure_face()

func ensure_face() -> void:
	if face_ready: return
	face_ready = true
	var data: Dictionary = deck.get("cover", {})
	if images != null and not data.is_empty(): _set_artwork(images.request_texture(data))

func update_deck(value: Dictionary) -> void:
	var previous: Dictionary = deck.get("cover", {})
	deck = value
	refresh_color()
	var current: Dictionary = deck.get("cover", {})
	if not face_ready or (current.get("key", "") == previous.get("key", "") and current.get("imageKey", "") == previous.get("imageKey", "")): return
	_set_artwork(images.request_texture(current) if images != null and not current.is_empty() else null)

func refresh_color() -> void:
	var next_color: Color = Appearance.color_for(deck)
	if shell_color == next_color: return
	shell_color = next_color
	_repaint()

func _set_artwork(texture: Texture2D) -> void:
	if artwork == texture: return
	artwork = texture
	_repaint()

func _repaint() -> void:
	queue_redraw()
	repainted.emit()

func set_selected(value: bool) -> void:
	if selected == value: return
	selected = value
	_repaint()

func _draw() -> void: paint(self)

func paint(item: Control) -> void:
	var line := shell_color.lerp(Color.WHITE, 0.25 if selected else 0.0)
	var whole := Rect2(Vector2.ZERO, item.size)
	item.draw_style_box(_plate(Color("0a1216"), ROUND), whole)
	var inner := whole.grow(-8.0)
	if deck.get("create", false):
		var arm := item.size.y * 0.16
		for way in [Vector2.RIGHT, Vector2.DOWN]: item.draw_line(whole.get_center() - way * arm, whole.get_center() + way * arm, line, 7.0)
	elif artwork != null:
		var extent := artwork.get_size()
		var shown := extent * minf(inner.size.x / extent.x, inner.size.y / extent.y)
		_draw_rounded(item, artwork, Rect2(whole.get_center() - shown * 0.5, shown), ROUND - 7.0)
	else:
		item.draw_style_box(_plate(shell_color.darkened(0.72), ROUND - 7.0), inner)
		var font := item.get_theme_default_font()
		var letter := str(deck.get("name", "")).left(1).to_upper()
		item.draw_string(font, Vector2(inner.position.x, whole.get_center().y + 34), letter, HORIZONTAL_ALIGNMENT_CENTER, inner.size.x, 96, shell_color.darkened(0.25))
	var frame := _plate(line, ROUND)
	frame.draw_center = false
	frame.border_color = line
	frame.set_border_width_all(3)
	item.draw_style_box(frame, whole)

func _plate(color: Color, radius: float) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = color
	box.set_corner_radius_all(int(radius))
	box.corner_detail = 10
	return box

func _draw_rounded(item: Control, texture: Texture2D, area: Rect2, radius: float) -> void:
	var points := PackedVector2Array()
	var uvs := PackedVector2Array()
	var inside := area.grow(-radius)
	var corners := [inside.end, Vector2(inside.position.x, inside.end.y), inside.position, Vector2(inside.end.x, inside.position.y)]
	for corner in 4:
		for step in 9:
			var point: Vector2 = corners[corner] + Vector2.from_angle((corner + step / 8.0) * PI * 0.5) * radius
			points.append(point)
			uvs.append((point - area.position) / area.size)
	item.draw_polygon(points, PackedColorArray([Color.WHITE]), uvs, texture)
