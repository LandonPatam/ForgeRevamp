extends RefCounted
## The console screens' 5x7 pixel lettering; whole pixels at sizes 22, 33, 44, 55...
static var face: Font

static func font() -> Font:
	if face == null:
		var system := SystemFont.new()
		system.font_names = PackedStringArray(["Consolas", "Cascadia Mono", "DejaVu Sans Mono"])
		var lettering := FontVariation.new()
		lettering.base_font = load("res://assets/fonts/terminal.ttf")
		lettering.fallbacks = [system]
		face = lettering
	return face
