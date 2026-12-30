extends Control
## A repeated carousel slot: paints its source's cover, sharing its artwork.
var source: Control
var deck_index := 0
var cycle := 0

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	size = source.size
	pivot_offset = size * 0.5
	visibility_changed.connect(_ensure_source_face)
	source.repainted.connect(queue_redraw)
	_ensure_source_face.call_deferred()

func _ensure_source_face() -> void:
	if visible and is_instance_valid(source): source.ensure_face()

func _draw() -> void:
	if is_instance_valid(source): source.paint(self)
