extends CanvasGroup
## One side monitor's picture. Its controls stay ordinary flat controls; the
## group bends their finished image to the tube and moves it with the lens.
var bend := ShaderMaterial.new()

func _init() -> void:
	bend.shader = preload("res://scripts/app/SideGlass.gdshader")
	material = bend
	fit_margin = 24.0
	clear_margin = 24.0

## `glass` is the tube at rest, `offset`/`zoom` the lens since then.
func place(glass: Rect2, offset: Vector2, zoom: float, flat: float, alpha: float) -> void:
	position = offset
	scale = Vector2.ONE * zoom
	visible = alpha > 0.01
	bend.set_shader_parameter("glass", Vector4(glass.position.x, glass.position.y, glass.size.x, glass.size.y))
	bend.set_shader_parameter("zoom", zoom)
	bend.set_shader_parameter("curve", 1.0 - flat)
	bend.set_shader_parameter("alpha", alpha)
