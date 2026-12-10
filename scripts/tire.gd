class_name Tire
extends RefCounted
## The rally tyre. build_mesh() lathes the carcass with the tread block pattern cut into it (the same
## pattern tools/tire_textures.py maps onto it) and Air is the pneumatic element the car rides on: the
## gas in the chamber, the carcass around it and the road holding the load. shaders/tire.gdshader
## spins the carcass and squashes it by the deflection Air reports.

const RADIUS := 0.36            # undeformed: the height the car is set up for
const BEAD_RADIUS := 0.195      # where the carcass meets the rim
const SHOULDER_RADIUS := 0.345
const TREAD_HALF := 0.108       # half width of the tread band
const SEGMENTS := 180
const GROOVE_DEPTH := 0.0095
const V_TREAD0 := 0.335         # the tread's share of the texture's v axis
const V_TREAD1 := 0.665
const SIDE_T := [0.0, 0.08, 0.18, 0.30, 0.43, 0.56, 0.68, 0.79, 0.885, 0.95, 1.0]
const TREAD_A := [-0.85, -0.70, -0.58, -0.44, -0.30, -0.14, 0.0, 0.14, 0.30, 0.44, 0.58, 0.70, 0.85]
const NOMINAL_PRESSURE := 2.2   # bar: what the handling is set up for
const NOMINAL_SQUASH := 0.0153  # m: the average static deflection at that pressure


## Axial half width of a sidewall, bead (t = 0) to shoulder (t = 1).
static func sidewall_x(t: float) -> float:
	return 0.095 + 0.030 * pow(sin(PI * t), 0.8) + 0.013 * t * t * t


static func sidewall_r(t: float) -> float:
	return BEAD_RADIUS + (SHOULDER_RADIUS - BEAD_RADIUS) * t


## The block pattern at segment `seg` and tread coordinate a (-1 .. 1): true in a void. A centre rib,
## two block rows staggered by half a pitch, deep notches between the shoulder lugs.
static func is_void(seg: int, a: float) -> bool:
	if absf(a) < 0.14:
		return false
	if absf(a) >= 0.58 and absf(a) < 0.70:
		return true
	if absf(a) < 0.58:
		return (seg + (3 if a < 0.0 else 0)) % 6 < 2
	return (seg + (7 if a < 0.0 else 1)) % 12 < 4


## One tyre, axle along x, outboard side toward +x, centred on the origin.
static func build_mesh() -> ArrayMesh:
	# The lathe's rows: axial position, undeformed radius, texture v, and the tread coordinate
	# (2 marks a sidewall row). v follows the running chord length, as the textures do.
	var xs: Array[float] = []
	var radii: Array[float] = []
	var vs: Array[float] = []
	var tread_at: Array[float] = []
	xs.append(-0.090)   # tucked behind the rim barrel, so no gap opens between rubber and rim
	radii.append(BEAD_RADIUS - 0.008)
	vs.append(-0.004)
	tread_at.append(2.0)
	var chords: Array[float] = []
	for k in SIDE_T.size() - 1:
		chords.append(Vector2(sidewall_x(SIDE_T[k + 1]) - sidewall_x(SIDE_T[k]), sidewall_r(SIDE_T[k + 1]) - sidewall_r(SIDE_T[k])).length())
	var total := 0.0
	for chord in chords:
		total += chord
	var last := SIDE_T.size() - 1
	var run := 0.0
	for k in SIDE_T.size():
		# inner sidewall, from the bead up to the shoulder
		xs.append(-sidewall_x(SIDE_T[k]))
		radii.append(sidewall_r(SIDE_T[k]))
		vs.append(V_TREAD0 * (1.0 - run / total))
		tread_at.append(-1.0 if k == last else 2.0)
		if k < last:
			run += chords[k]
	for a in TREAD_A:
		xs.append(a * TREAD_HALF)
		radii.append(RADIUS - 0.015 * a * a)
		vs.append(V_TREAD0 + (a + 1.0) * 0.5 * (V_TREAD1 - V_TREAD0))
		tread_at.append(a)
	run = 0.0
	var count := SIDE_T.size()
	for k in count:
		# outer sidewall, from the shoulder down to the bead: the profile keeps its direction, so the
		# normals keep theirs
		var t: float = SIDE_T[count - 1 - k]
		xs.append(sidewall_x(t))
		radii.append(sidewall_r(t))
		vs.append(V_TREAD1 + run / total * (1.0 - V_TREAD1))
		tread_at.append(1.0 if k == 0 else 2.0)
		if k < count - 1:
			run += chords[count - 2 - k]
	xs.append(0.090)
	radii.append(BEAD_RADIUS - 0.008)
	vs.append(1.004)
	tread_at.append(2.0)
	var rows := xs.size()

	var positions: Array[PackedVector3Array] = []
	var normals: Array[PackedVector3Array] = []
	for i in SEGMENTS:
		var angle := TAU * i / SEGMENTS
		var ring := PackedVector3Array()
		ring.resize(rows)
		for j in rows:
			var r := radii[j] - (GROOVE_DEPTH if tread_at[j] < 1.5 and is_void(i, tread_at[j]) else 0.0)
			ring[j] = Vector3(xs[j], r * cos(angle), r * sin(angle))
		positions.append(ring)
	# Normals from the lathe itself, so the groove walls catch the light. The middle tread row faces
	# straight out and tells which way is outward; the parametrisation keeps that way over the grid.
	var middle := 0
	for j in rows:
		if tread_at[j] == 0.0:
			middle = j
	var outward := 1.0
	for i in SEGMENTS:
		var next := (i + 1) % SEGMENTS
		var prev := (i + SEGMENTS - 1) % SEGMENTS
		var ring := PackedVector3Array()
		ring.resize(rows)
		for j in rows:
			var along := positions[next][j] - positions[prev][j]
			var across := positions[i][mini(j + 1, rows - 1)] - positions[i][maxi(j - 1, 0)]
			var normal := along.cross(across)
			if i == 0 and j == middle:
				outward = -1.0 if normal.dot(positions[i][j]) < 0.0 else 1.0
			ring[j] = normal.normalized() * outward
		normals.append(ring)

	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	# Godot draws a triangle whose vertices run clockwise seen from the front, i.e. against its normal
	var a0 := positions[0][middle]
	var flip := (positions[1][middle] - a0).cross(positions[1][middle + 1] - a0).dot(normals[0][middle]) > 0.0
	for i in SEGMENTS:
		var next := (i + 1) % SEGMENTS
		for j in rows - 1:
			var corners := [Vector2i(i, j), Vector2i(next, j), Vector2i(next, j + 1), Vector2i(i, j), Vector2i(next, j + 1), Vector2i(i, j + 1)]
			if flip:
				corners = [Vector2i(i, j), Vector2i(next, j + 1), Vector2i(next, j), Vector2i(i, j), Vector2i(i, j + 1), Vector2i(next, j + 1)]
			for corner: Vector2i in corners:
				tool.set_normal(normals[corner.x][corner.y])
				tool.set_uv(Vector2(float(corner.x) / SEGMENTS, vs[corner.y]))
				tool.add_vertex(positions[corner.x][corner.y])
	tool.index()
	tool.generate_tangents()
	return tool.commit()


## The air in one tyre, the carcass that holds it and the road under it.
class Air extends RefCounted:
	const P_ATM := 101325.0       # Pa
	const T_AMBIENT := 293.15     # K
	const GAMMA := 1.4            # air's adiabatic index: it compresses faster than it cools
	const VOLUME_SQUASH := 2.6    # 1/m: chamber volume lost per metre of deflection, relative to the free volume
	const AREA_LINEAR := 0.45     # m: footprint the pressure acts on, A = A1 * d + A2 * d^2
	const AREA_QUADRATIC := 26.0
	const CARCASS_STIFFNESS := 9000.0       # N/m, plus a share that grows with the pressure
	const CARCASS_PRESSURE_SHARE := 0.02    # N/m per Pa
	const BOTTOM_OUT := 0.13      # m of deflection at which the rim reaches the road
	const TRAVEL := 0.15          # m: no deflection beyond this is solved for
	const HEAT_CAPACITY := 6000.0 # J/K
	const ROLLING_HYSTERESIS := 0.012      # share of the rolling work that stays in the rubber
	const SLIDE_SHARE := 0.30              # the tyre's part of the friction work while sliding

	var fill := 0.0               # the amount of air, as the absolute pressure it has at T_AMBIENT when unloaded
	var temperature := T_AMBIENT  # K

	func _init() -> void:
		set_pressure(Tire.NOMINAL_PRESSURE)

	## `bar` is what a gauge shows on the resting tyre at ambient temperature.
	func set_pressure(bar: float) -> void:
		fill = (maxf(bar, 0.0) * 1.0e5 + P_ATM) * pow(volume_ratio(Tire.NOMINAL_SQUASH), GAMMA)

	func volume_ratio(deflection: float) -> float:
		return maxf(1.0 - VOLUME_SQUASH * deflection, 0.6)

	## Absolute pressure now: the set amount of air, warmer and squeezed into the smaller chamber.
	func working_pressure(deflection: float) -> float:
		return fill * (temperature / T_AMBIENT) * pow(1.0 / volume_ratio(deflection), GAMMA)

	func gauge(deflection: float) -> float:
		return maxf(working_pressure(deflection) - P_ATM, 0.0)

	func gauge_bar(deflection: float) -> float:
		return gauge(deflection) / 1.0e5

	func celsius() -> float:
		return temperature - 273.15

	## Vertical force at a deflection: the air over the footprint, the carcass, and the rim on the road.
	func force(deflection: float) -> float:
		if deflection <= 0.0:
			return 0.0
		var p := gauge(deflection)
		var f := p * (AREA_LINEAR * deflection + AREA_QUADRATIC * deflection * deflection) + (CARCASS_STIFFNESS + CARCASS_PRESSURE_SHARE * p) * deflection
		if deflection > BOTTOM_OUT:
			f += 1.2e6 * (deflection - BOTTOM_OUT)
		return f

	## The deflection that carries `load`, by bisection on force().
	func deflection_for(load: float) -> float:
		var lo := 0.0
		var hi := TRAVEL
		for i in 24:
			var mid := 0.5 * (lo + hi)
			if force(mid) < load:
				lo = mid
			else:
				hi = mid
		return 0.5 * (lo + hi)

	## Vertical stiffness around a deflection (N/m).
	func stiffness(deflection: float) -> float:
		return (force(deflection + 0.001) - force(maxf(deflection - 0.001, 0.0))) / (0.001 + minf(deflection, 0.001))

	## Rolling and sliding warm the rubber; the airflow and the warmer surroundings cool it.
	func exchange_heat(dt: float, load: float, speed: float, slip_speed: float) -> void:
		var rolling := load * speed * ROLLING_HYSTERESIS
		var sliding := load * 0.7 * slip_speed * SLIDE_SHARE
		var above := temperature - T_AMBIENT
		var cooling := (9.0 + 1.6 * speed) * above + 0.25 * above * maxf(above, 0.0)
		temperature = clampf(temperature + (rolling + sliding - cooling) / HEAT_CAPACITY * dt, T_AMBIENT, 473.15)
