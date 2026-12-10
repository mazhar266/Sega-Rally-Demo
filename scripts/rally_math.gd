class_name RallyMath
extends Object
## Noise, random and easing helpers (port of src/math.js). The noise functions have to agree with
## the web version because the surrounding hills are still generated from them at runtime.


static func hash2(x: float, y: float) -> float:
	var n := sin(x * 127.1 + y * 311.7) * 43758.5453123
	return n - floor(n)


static func value_noise(x: float, y: float) -> float:
	var ix: float = floor(x)
	var iy: float = floor(y)
	var fx := x - ix
	var fy := y - iy
	var ux := fx * fx * (3.0 - 2.0 * fx)
	var uy := fy * fy * (3.0 - 2.0 * fy)
	var a := hash2(ix, iy)
	var b := hash2(ix + 1.0, iy)
	var c := hash2(ix, iy + 1.0)
	var d := hash2(ix + 1.0, iy + 1.0)
	return a + (b - a) * ux + (c - a) * uy + (a - b - c + d) * ux * uy


static func fbm(x: float, y: float, octaves := 4) -> float:
	var val := 0.0
	var amp := 0.5
	var freq := 1.0
	for i in octaves:
		val += amp * value_noise(x * freq, y * freq)
		freq *= 2.03
		amp *= 0.5
	return val


static func smoothstep(edge0: float, edge1: float, x: float) -> float:
	var t := clampf((x - edge0) / (edge1 - edge0), 0.0, 1.0)
	return t * t * (3.0 - 2.0 * t)


static func damp(current: float, target: float, rate: float, delta: float) -> float:
	# Frame-rate independent smoothing (exp decay), used where the web version lerped by dt * rate.
	return lerpf(current, target, 1.0 - exp(-rate * delta))


## mulberry32: tiny seeded generator, so anything placed procedurally at runtime stays reproducible.
class Seeded extends RefCounted:
	var state: int

	func _init(seed_value: int) -> void:
		state = seed_value & 0xFFFFFFFF

	func next() -> float:
		state = (state + 0x6D2B79F5) & 0xFFFFFFFF
		var t := ((state ^ (state >> 15)) * (1 | state)) & 0xFFFFFFFF
		t = (t + ((t ^ (t >> 7)) * (61 | t)) & 0xFFFFFFFF) ^ t
		return float((t ^ (t >> 14)) & 0xFFFFFFFF) / 4294967296.0
