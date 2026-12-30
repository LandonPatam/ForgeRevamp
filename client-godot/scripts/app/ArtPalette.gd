extends RefCounted
## The two colors a card's picture is remembered by: its most striking hue, and the
## strongest one clearly apart from it. Near-blacks, grays and dull browns, which
## cover most of any painting, barely count, unless they are all there is: then the
## console turns that gray or brown.
const ART := Rect2(0.08, 0.115, 0.84, 0.43) # the picture on a printed card
const BINS := 36
const APART := 50.0 / 360.0
const NEAR := 19.0 / 360.0

## {primary, secondary} as Vector2(hue, strength), strength 0 being gray; empty
## without a picture.
static func of(card: Image) -> Dictionary:
	if card == null or card.is_empty(): return {}
	var extent := Vector2(card.get_size())
	var art := card.get_region(Rect2i(Rect2(ART.position * extent, ART.size * extent)))
	if art.is_compressed(): art.decompress()
	art.convert(Image.FORMAT_RGB8)
	while art.get_width() > 128: art.shrink_x2()
	art.resize(48, 34, Image.INTERPOLATE_BILINEAR)
	var vivid := _pick(art, true)
	return vivid if not vivid.is_empty() else _pick(art, false)

static func _pick(art: Image, vivid: bool) -> Dictionary:
	var weights := PackedFloat32Array()
	weights.resize(BINS)
	var depths := weights.duplicate()
	var total := 0.0
	var gray := 0.0
	var light := 0.0
	for y in art.get_height():
		for x in art.get_width():
			var color := art.get_pixel(x, y)
			var weight := smoothstep(0.10, 0.55, color.s * color.v) if vivid else color.s * color.v
			gray += color.v * (1.0 - color.s)
			light += color.v
			if weight <= 0.0: continue
			var bin := int(color.h * BINS) % BINS
			weights[bin] += weight
			depths[bin] += weight * color.s
			total += weight
	if vivid and total < art.get_width() * art.get_height() * 0.02: return {}
	if light <= 0.0 or total <= 0.0: return {"primary": Vector2.ZERO, "secondary": Vector2.ZERO}
	var smooth := weights.duplicate()
	for bin in BINS: smooth[bin] = weights[bin] + 0.6 * (weights[posmod(bin - 1, BINS)] + weights[(bin + 1) % BINS])
	var first := _strongest(smooth, -1, 0.0)
	# Always a color that is really there: a clearly different one if it covers
	# enough, else a near neighbor (Sauron's red beside his gold), else the same.
	var second := _strongest(smooth, first, APART)
	if smooth[second] < smooth[first] * 0.12: second = _strongest(smooth, first, NEAR)
	if smooth[second] < smooth[first] * 0.12: second = first
	var primary := _around(weights, depths, first)
	var secondary := _around(weights, depths, second)
	if vivid: return {"primary": Vector2(primary.x, lerpf(0.62, 1.0, primary.y)), "secondary": Vector2(secondary.x, lerpf(0.62, 1.0, secondary.y))}
	# As colorful as the whole picture is; the other screens a step grayer.
	var strength := clampf(1.5 * (1.0 - gray / light), 0.0, 0.6)
	return {"primary": Vector2(primary.x, strength), "secondary": Vector2(secondary.x, strength * 0.6)}

static func _strongest(smooth: PackedFloat32Array, apart_from: int, apart: float) -> int:
	var best := -1
	for bin in BINS:
		if apart_from >= 0 and absf(wrapf(float(bin - apart_from) / BINS, -0.5, 0.5)) < apart: continue
		if best < 0 or smooth[bin] > smooth[best]: best = bin
	return best

static func _around(weights: PackedFloat32Array, depths: PackedFloat32Array, bin: int) -> Vector2:
	var weight := 0.0
	var shift := 0.0
	var depth := 0.0
	for offset in [-1, 0, 1]:
		var at := posmod(bin + offset, BINS)
		weight += weights[at]
		shift += weights[at] * offset
		depth += depths[at]
	return Vector2(fposmod((bin + 0.5 + shift / maxf(weight, 0.001)) / BINS, 1.0), depth / maxf(weight, 0.001))
