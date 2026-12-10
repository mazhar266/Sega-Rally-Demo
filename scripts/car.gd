class_name RallyCar
extends Node3D
## Rally car: arcade physics on the deformed terrain plus its model (port of RallyCar in src/car.js).
## The model itself is the web code's own geometry, exported to assets/meshes/car.glb.

const WHEEL_X := 0.84
const WHEEL_Z := 1.34
const WHEEL_RADIUS := 0.36
const WHEEL_OFFSETS := [Vector3(-WHEEL_X, 0, WHEEL_Z), Vector3(WHEEL_X, 0, WHEEL_Z), Vector3(-WHEEL_X, 0, -WHEEL_Z), Vector3(WHEEL_X, 0, -WHEEL_Z)]

# --- The ride: the body on its four pneumatic tyres (Tire.Air under every wheel) --------------------------
const MASS := 1250.0            # kg, ready to drive; 55 % of it on the front axle
const INERTIA_PITCH := 1900.0   # kg m^2
const INERTIA_ROLL := 520.0
const CG_HEIGHT := 0.33         # m above the roll axis
const GRAVITY := 9.81
const RIDE_STEP := 1.0 / 120.0  # s: the stops are stiff, so the ride takes a few substeps
const Y_WHEEL := 0.33           # m: wheel centre above the car's origin at rest (the web version's 0.36 less
                                # the tyre's static squash, so the body sits as high above the road as before)
const SUSP_STIFFNESS := [35000.0, 35000.0, 29000.0, 29000.0]   # N/m
const SUSP_DAMPING := [3200.0, 3200.0, 3000.0, 3000.0]         # N s/m on compression
const REBOUND_FACTOR := 1.9    # dampers pull this much harder when the wheel extends, as real ones do
const ANTI_ROLL := [30000.0, 30000.0, 20000.0, 20000.0]        # N per metre of travel difference, left against right
const BUMP_STOP := 0.02         # m of travel up from the rest position where the bump stop picks up: the
                                # fenders are tight, so from there the rubber takes the load, not the spring
const DROOP_LIMIT := 0.045      # m of travel down before the droop stop holds the body to the wheel
const STOP_TRAVEL := 0.008      # m over which a stop hardens to its full force
const STOP_FORCE := 12000.0     # N: four times a wheel's static load, and the most a drooping corner pulls with
const STOP_DAMPING := 6000.0    # N s/m
const FOOTPRINT := 0.24         # m of road a tyre lies on: shorter bumps are averaged out under it
const MAX_TRAVEL := BUMP_STOP + 2.0 * STOP_TRAVEL   # m: from here on the bump stop is rigid
const MAX_SQUASH := 0.1         # m: the tyre bottoms out; with MAX_TRAVEL this is all a corner can take
const MAX_LIFT_OFF := 2.0       # m/s the body may move away from the road's plane, on top of the road's own motion
const MAX_HOP := 0.45           # m the body may rise above the road's plane, whatever else happens
const MAX_LEAN := 0.5           # rad the body may lean off the road's plane, in pitch or in roll
const MAX_CLOSING := 6.0        # m/s: the relative velocity the dampers are credited with at most
const REST_LIFT := Tire.RADIUS - Tire.NOMINAL_SQUASH - Y_WHEEL   # m: the body's origin above the road at rest
const LEVER_NORM := 1.0 + WHEEL_X * WHEEL_X + WHEEL_Z * WHEEL_Z  # for moving one corner of the body
const MAX_LOAD_SHIFT := Vector2(7.0, 9.0)   # m/s^2: forward and sideways acceleration the body reacts to at most
const ENGINE_FORCE := 31.5   # Punchy AWD turbo rally acceleration
const HEADLIGHT_ANGLE := 0.45
const HEADLIGHT_PENUMBRA := 0.6
const HEADLIGHT_INTENSITY := 45.0
const MUD_LAYER := 1024
const EXHAUST_TIP := Vector3(-0.5, 0.33, -2.42)

var pos := Vector3.ZERO
var vel := Vector3.ZERO
var yaw := 0.0
var yaw_rate := 0.0
var steer_angle := 0.0
var wheel_spin_angle := 0.0
var wheel_ang_vel := 0.0
var pitch := 0.0   # the car's attitude from the ride on its tyres: it settles into the ground's plane
var roll := 0.0
var body_pitch := 0.0   # how far that attitude is off the ground's plane right now (pitch, nose down positive)
var body_roll := 0.0
var mud_level := 0.0
var surface_label := "PACKED DIRT"
var surface_class := ""
var flame_life := 0.0
var exhaust_tip := EXHAUST_TIP

var tires: Array[Tire.Air] = []                               # the air in each wheel
var tire_deflection := PackedFloat32Array([0.0, 0.0, 0.0, 0.0])   # m: how far each tyre is squashed under its load
var tire_load := PackedFloat32Array([0.0, 0.0, 0.0, 0.0])         # N: what the road gives back
var tire_pressures: Array[float] = [0.0, 0.0, 0.0, 0.0]           # gauge pressure, bar
var tire_temperatures: Array[float] = [20.0, 20.0, 20.0, 20.0]    # deg C
var tire_rolling := 1.0   # what the tyre pressure does to the rolling resistance (1 at the nominal tyre)
var tire_grip := 1.0      # the same for the lateral grip

var chassis: Node3D
var antenna: Node3D
var wheels: Array[Dictionary] = []   # steer, spin, left, local_x, local_z, front, tire, tire_mat
var mud_flaps: Array[Node3D] = []
var contact_shadow: MeshInstance3D

var _model: Node3D
var _tire_mesh: ArrayMesh
var _wheel_prev_world: Array[Vector3] = []
var _wheel_samples: Array[Dictionary] = []
var _suspension := PackedFloat32Array([0.0, 0.0, 0.0, 0.0])       # travel from the rest position, up positive
var _ground_prev := PackedFloat32Array([0.0, 0.0, 0.0, 0.0])
var _ground_now := PackedFloat32Array([0.0, 0.0, 0.0, 0.0])
var _ride_height := 0.0    # world y of the car's origin: the body on its springs (ground level at rest)
var _ride_velocity := 0.0
var _ride_pitch := 0.0
var _ride_pitch_rate := 0.0
var _ride_roll := 0.0
var _ride_roll_rate := 0.0
var _ride_air := 0.0    # m the body is above the road's plane right now
var _prev_fwd_speed := 0.0
var _reference_tire: Tire.Air   # kept at the nominal pressure: the handling factors compare against it
var _squash_ratio := 1.0        # how much further the tyres squash at rest than the nominal ones would
var _factor_clock := 0.0        # s until the factors are looked at again
var _factor_pressure := -1.0    # the pressure they were computed for
var _prev_throttle := false
var _paint: ShaderMaterial
var _trim: ShaderMaterial
var _accent: ShaderMaterial
var _rim: ShaderMaterial
var _brake_mat: ShaderMaterial
var _headlight_mat: ShaderMaterial
var _env_materials: Array[ShaderMaterial] = []   # follow the time of day's environment intensity
var _env_map_intensity := {}   # ShaderMaterial -> envMapIntensity of the web version's material
var _flames: Array[ShaderMaterial] = []
var _mud_view: SubViewport
var _mud_layer: MudLayer
var _mud_wash: ColorRect
var _mud_clear_frames := 0


## The car's mud: splats accumulate in a viewport that is never cleared, washed out multiplicatively.
class MudLayer extends Node2D:
	var splat_tex: Texture2D
	var _pending := PackedVector4Array()   # x, y, radius

	func splat(x: float, y: float, radius: float) -> void:
		_pending.append(Vector4(x, y, radius, 0.0))
		queue_redraw()

	func _draw() -> void:
		for p in _pending:
			draw_texture_rect(splat_tex, Rect2(p.x - p.z, p.y - p.z, p.z * 2.0, p.z * 2.0), false)
		_pending.clear()


## three.js Euler 'XYZ' (rotation.set(x, y, roll)): roll first, then yaw, then pitch.
static func euler_xyz(x: float, y: float, z: float) -> Basis:
	return Basis(Vector3.RIGHT, x) * Basis(Vector3.UP, y) * Basis(Vector3.BACK, z)


func _ready() -> void:
	for i in 4:
		_wheel_prev_world.append(Vector3.ZERO)
		_wheel_samples.append({})
		tires.append(Tire.Air.new())
	_reference_tire = Tire.Air.new()
	_build_mud_layer()
	_build_model()
	Config.livery_changed.connect(func(_name: String) -> void: apply_livery())
	Config.time_of_day_changed.connect(func(_name: String) -> void: _refresh_env())
	Config.tire_pressure_changed.connect(func(bar: float) -> void:
		for tire in tires:
			tire.set_pressure(bar))
	apply_livery()
	reset_transform()


func _build_model() -> void:
	_model = (load("res://assets/meshes/car.glb") as PackedScene).instantiate()
	_model.name = "Model"
	add_child(_model)
	chassis = _model.find_child("chassis", true, false)
	antenna = _model.find_child("antenna", true, false)

	# One material per exported name, shared by every surface that used it
	var materials := {
		"paint": _paint_material(true, 0.35, 0.42, 0.06),
		"trim": _paint_material(false, 0.35, 0.4, 0.06),
		"accent": _paint_material(false, 0.3, 0.4, 0.0),
		"rim": ScenerySystem.surface_material("car", "rim"),
		"interior": ScenerySystem.surface_material("car", "interior", true),
	}
	for name in ["rubber", "chrome", "darkmetal", "plate", "mirrorglass", "cage", "seat", "helmet", "tire"]:
		materials[name] = ScenerySystem.surface_material("car", name)
	for name in ["carbon", "headlight", "brake"]:
		var mat := ScenerySystem.surface_material("car", name)
		# the web version sets clearcoatRoughness 0.1 on the carbon only; the lamps keep the default (0)
		mat.set_shader_parameter("u_clearcoat", 0.8 if name == "carbon" else 1.0)
		mat.set_shader_parameter("u_clearcoat_roughness", 0.1 if name == "carbon" else 0.0)
		materials[name] = mat
	var glass := ShaderMaterial.new()
	glass.shader = load("res://shaders/glass.gdshader")
	var glass_info: Dictionary = Config.materials["car"]["glass"]
	glass.set_shader_parameter("u_color", Color(glass_info.color[0], glass_info.color[1], glass_info.color[2], 1.0))
	glass.set_shader_parameter("u_metallic", glass_info.metalness)
	glass.set_shader_parameter("u_roughness", glass_info.roughness)
	glass.set_shader_parameter("u_alpha", glass_info.alpha)
	glass.render_priority = 4
	materials["glass"] = glass
	# three.js lights every material with scene.environmentIntensity times its envMapIntensity, which
	# only the paint (1.3) and the glass (1.6) raise above 1
	_env_map_intensity[materials.paint] = 1.3
	_env_map_intensity[glass] = 1.6
	# the web version never runs these through its world patch: they take the full sun under the clouds
	# (its glass is unpatched too, which glass.gdshader hard-codes)
	for name in ["plate", "mirrorglass", "headlight", "brake"]:
		var unpatched: ShaderMaterial = materials[name]
		unpatched.set_shader_parameter("u_unpatched", true)
	# nor does the web version switch shadow receiving on for the helmet and the mirror faces
	for name in ["helmet", "mirrorglass"]:
		var unshadowed: ShaderMaterial = materials[name]
		unshadowed.set_shader_parameter("u_receive_shadow", false)
	for mat: ShaderMaterial in materials.values():
		_set_env(mat)
		_env_materials.append(mat)
	_paint = materials.paint
	_trim = materials.trim
	_accent = materials.accent
	_rim = materials.rim
	_brake_mat = materials.brake
	_headlight_mat = materials.headlight
	_paint.set_shader_parameter("mud_tex", _mud_view.get_texture())
	var fallback := ScenerySystem.surface_material("car", "rubber")
	_assign_materials(_model, materials, fallback)

	for i in 4:
		var offset: Vector3 = WHEEL_OFFSETS[i]
		var steer: Node3D = _model.find_child("wheel_%d_steer" % i, true, false)
		var spin: Node3D = _model.find_child("wheel_%d_spin" % i, true, false)
		if steer == null or spin == null:
			push_error("Car: the exported model has no wheel_%d_steer / wheel_%d_spin nodes" % [i, i])
		var wheel := {
			"steer": steer,
			"spin": spin,
			"left": offset.x < 0.0,
			"local_x": offset.x,
			"local_z": offset.z,
			"front": offset.z > 0.0,
		}
		if steer != null and spin != null:
			_fit_tire(wheel, steer, spin)
		wheels.append(wheel)
		mud_flaps.append(_model.find_child("flap_%d" % i, true, false))


	# Backfire flames at the exhaust tip
	for i in 2:
		var flame := MeshInstance3D.new()
		flame.name = "Flame%d" % i
		var quad := QuadMesh.new()
		quad.size = Vector2.ONE
		flame.mesh = quad
		var mat := ShaderMaterial.new()
		mat.shader = load("res://shaders/flame.gdshader")
		mat.set_shader_parameter("flame_tex", Assets.texture("flame.png"))
		mat.render_priority = 3
		flame.material_override = mat
		flame.position = exhaust_tip + Vector3(0, 0, -0.1 - i * 0.25)
		flame.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		chassis.add_child(flame)
		_flames.append(mat)

	# Soft contact shadow that grounds the car (world placed, so it hugs the ground under the body)
	contact_shadow = MeshInstance3D.new()
	contact_shadow.name = "ContactShadow"
	contact_shadow.top_level = true
	var plane := PlaneMesh.new()
	plane.size = Vector2(2.8, 5.2)
	contact_shadow.mesh = plane
	var shadow_mat := ShaderMaterial.new()
	shadow_mat.shader = load("res://shaders/contact_shadow.gdshader")
	shadow_mat.set_shader_parameter("shadow_tex", Assets.texture("contact_shadow.png"))
	shadow_mat.render_priority = 0
	contact_shadow.material_override = shadow_mat
	contact_shadow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(contact_shadow)


## The exported wheel was mostly rim (47 cm of it inside a 72 cm tyre). The rim parts shrink into the
## bead of the new tyre and the rubber is Tire's mesh, a node that stays still under the steering
## knuckle: its shader turns the carcass, so the squash stays on the road.
func _fit_tire(wheel: Dictionary, steer: Node3D, spin: Node3D) -> void:
	if _tire_mesh == null:
		_tire_mesh = Tire.build_mesh()
	for child in spin.get_children():
		var part := child as MeshInstance3D
		if part == null:
			continue
		if part.name.begins_with("tire"):
			spin.remove_child(part)
			part.free()
			continue
		# the brake disc keeps more of its size than the rim's face, barrel, hub and nuts
		var vertices: int = part.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX].size() if part.mesh.get_surface_count() > 0 else 0
		part.scale = Vector3.ONE * (0.9 if vertices == 128 else 0.8)
	var tire := MeshInstance3D.new()
	tire.name = "Tire"
	tire.mesh = _tire_mesh
	var mat := ShaderMaterial.new()
	mat.shader = load("res://shaders/tire.gdshader")
	mat.set_shader_parameter("albedo_tex", Assets.texture("tire_albedo.png"))
	mat.set_shader_parameter("normal_tex", Assets.texture("tire_normal.png"))
	_set_env(mat)
	_env_materials.append(mat)
	tire.material_override = mat
	steer.add_child(tire)
	wheel["tire"] = tire
	wheel["tire_mat"] = mat


## Paint, trim and accent share one shader and differ in their numbers (src/car.js).
func _paint_material(livery: bool, metallic: float, roughness: float, clearcoat_roughness: float) -> ShaderMaterial:
	var mat := ShaderMaterial.new()
	mat.shader = load("res://shaders/car_paint.gdshader")
	mat.set_shader_parameter("u_use_livery", livery)
	mat.set_shader_parameter("u_use_vertex_color", livery)
	mat.set_shader_parameter("u_metallic", metallic)
	mat.set_shader_parameter("u_roughness", roughness)
	mat.set_shader_parameter("u_clearcoat", 1.0)
	mat.set_shader_parameter("u_clearcoat_roughness", clearcoat_roughness)
	return mat


func _set_env(mat: ShaderMaterial) -> void:
	mat.set_shader_parameter("u_env", Config.preset().env_intensity * float(_env_map_intensity.get(mat, 1.0)))


func _refresh_env() -> void:
	for mat in _env_materials:
		_set_env(mat)


## The exporter numbers a material name that a second distinct material reuses (mirrorglass_1).
static func base_name(exported: String) -> String:
	var cut := exported.rfind("_")
	return exported.substr(0, cut) if cut > 0 and exported.substr(cut + 1).is_valid_int() else exported


func _assign_materials(node: Node, materials: Dictionary, fallback: Material) -> void:
	if node is MeshInstance3D:
		var mesh_instance := node as MeshInstance3D
		var mesh := mesh_instance.mesh
		for surface in mesh.get_surface_count():
			var imported: Material = mesh.surface_get_material(surface)
			var mat: Material = materials.get(base_name(imported.resource_name) if imported else "", fallback)
			mesh_instance.set_surface_override_material(surface, mat)
	for child in node.get_children():
		_assign_materials(child, materials, fallback)


func _build_mud_layer() -> void:
	_mud_view = SubViewport.new()
	_mud_view.name = "Mud"
	_mud_view.size = Vector2i(MUD_LAYER, MUD_LAYER)
	_mud_view.disable_3d = true
	_mud_view.transparent_bg = true
	_mud_view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	_mud_layer = MudLayer.new()
	var image := Image.create(64, 64, false, Image.FORMAT_RGBA8)
	for y in 64:
		for x in 64:
			var r := Vector2(x + 0.5 - 32.0, y + 0.5 - 32.0).length() / 32.0
			# the web version's radial gradient: 0.75 in the middle, 0.35 at 60%, fading to nothing
			var alpha := 0.75 - 0.4 * (r / 0.6) if r < 0.6 else 0.35 * (1.0 - (r - 0.6) / 0.4)
			image.set_pixel(x, y, Color(1.0, 1.0, 1.0, clampf(alpha, 0.0, 0.75)))
	_mud_layer.splat_tex = ImageTexture.create_from_image(image)
	_mud_view.add_child(_mud_layer)
	_mud_wash = ColorRect.new()
	_mud_wash.size = Vector2(MUD_LAYER, MUD_LAYER)
	_mud_wash.material = CanvasItemMaterial.new()
	(_mud_wash.material as CanvasItemMaterial).blend_mode = CanvasItemMaterial.BLEND_MODE_MUL
	_mud_wash.visible = false
	_mud_view.add_child(_mud_wash)
	add_child(_mud_view)
	reset_mud()


func apply_livery() -> void:
	var data := Config.livery_data()
	_paint.set_shader_parameter("livery_tex", load(data.file))
	_trim.set_shader_parameter("u_color", Color(data.primary[0], data.primary[1], data.primary[2], 1.0))
	_accent.set_shader_parameter("u_color", Color(data.accent[0], data.accent[1], data.accent[2], 1.0))
	_rim.set_shader_parameter("u_color", Color(data.rims[0], data.rims[1], data.rims[2], 1.0))


func add_mud_splatter(amount: float) -> void:
	if amount <= 0.001:
		return
	mud_level = clampf(mud_level + amount * 0.08, 0.0, 1.0)
	var count := int(ceil(amount * 7.0))
	for i in count:
		var u: float
		var v: float
		var roll := randf()
		if roll < 0.72:
			# flanks
			var offset := 0.1 + pow(randf(), 1.6) * 0.22
			u = offset if randf() < 0.5 else 1.0 - offset
			v = 0.12 + randf() * 0.8
		elif roll < 0.9:
			# sills
			u = randf()
			v = randf() * 0.14
		else:
			# nose and tail
			u = randf()
			v = 0.86 + randf() * 0.12
		# canvas x = u, canvas y = (1 - v): the same pixel the hull's (flipped) UV addresses
		_mud_layer.splat(u * MUD_LAYER, (1.0 - v) * MUD_LAYER, 10.0 + randf() * 34.0)


func wash_mud(amount: float) -> void:
	if mud_level <= 0.0:
		return
	mud_level = maxf(0.0, mud_level - amount)
	var fade := clampf(amount * 0.6, 0.0, 0.5)
	_mud_wash.color = Color(1.0 - fade, 1.0 - fade, 1.0 - fade, 1.0 - fade)
	_mud_wash.visible = true
	if mud_level < 0.05:
		reset_mud()


func reset_mud() -> void:
	mud_level = 0.0
	_mud_wash.visible = false
	_mud_view.render_target_clear_mode = SubViewport.CLEAR_MODE_ALWAYS
	_mud_clear_frames = 2


func reset_transform() -> void:
	var spawn: Dictionary = Config.level.spawn
	pos = Vector3(spawn.x, 0.0, spawn.z)
	vel = Vector3.ZERO
	yaw = spawn.yaw
	yaw_rate = 0.0
	steer_angle = 0.0
	wheel_ang_vel = 0.0
	pitch = 0.0
	roll = 0.0
	body_pitch = 0.0
	body_roll = 0.0
	_prev_fwd_speed = 0.0
	pos.y = terrain.height_at(pos.x, pos.z)
	_ride_reset()
	for i in 4:
		var local := Vector3(wheels[i].local_x, 0.0, wheels[i].local_z).rotated(Vector3.UP, yaw)
		_wheel_prev_world[i] = local + pos


var terrain: TerrainSystem


func _init(terrain_ref: TerrainSystem) -> void:
	terrain = terrain_ref


## Stand the body back on its tyres where it stands, at rest: for when the road under it changed at
## once (the terrain's deformation was reset).
func reseat() -> void:
	_ride_reset()


## The load a wheel carries when the car stands level.
static func _static_load(index: int) -> float:
	return MASS * GRAVITY * (0.55 if index < 2 else 0.45) * 0.5


## Put the body on its tyres: every wheel on the ground with its static squash and the body level in
## the ground's plane, all at rest.
func _ride_reset() -> void:
	for i in 4:
		var local := Vector3(wheels[i].local_x, 0.0, wheels[i].local_z).rotated(Vector3.UP, yaw)
		var ground: float = terrain.height_at(pos.x + local.x, pos.z + local.z)
		_ground_prev[i] = ground
		_ground_now[i] = ground
		tire_deflection[i] = tires[i].deflection_for(_static_load(i))
		tire_load[i] = _static_load(i)
		_suspension[i] = 0.0
	var front := (_ground_now[0] + _ground_now[1]) * 0.5
	var rear := (_ground_now[2] + _ground_now[3]) * 0.5
	var left := (_ground_now[0] + _ground_now[2]) * 0.5
	var right := (_ground_now[1] + _ground_now[3]) * 0.5
	# a negative rotation about x is nose up; a positive one about z raises the car's local +x side
	_ride_pitch = atan2(rear - front, 2.68)
	_ride_roll = atan2(right - left, 1.84)
	_ride_height = 0.0
	for i in 4:
		_ride_height += _ground_now[i] + Tire.RADIUS - tire_deflection[i] - Y_WHEEL
		_ride_height -= wheels[i].local_x * _ride_roll - wheels[i].local_z * _ride_pitch
	_ride_height *= 0.25
	_ride_velocity = 0.0
	_ride_pitch_rate = 0.0
	_ride_roll_rate = 0.0
	pitch = _ride_pitch
	roll = _ride_roll
	body_pitch = 0.0
	body_roll = 0.0
	pos.y = _ride_height
	transform = Transform3D(Basis(Vector3.UP, yaw) * euler_xyz(pitch, 0.0, roll), pos)


## The ride over one frame. The ground under the wheels was sampled at the frame's start; between the
## substeps it moves linearly from last frame's heights to these.
func _ride_integrate(dt: float, a_long: float, a_lat: float) -> void:
	for i in 4:
		if absf(_ground_now[i] - _ground_prev[i]) > 0.3:
			# the road under the car changed at once (the terrain was reset, the car was moved): no
			# spring should answer that, the body just stands on the new road
			_ride_reset()
			return
	var steps := maxi(1, ceili(dt / RIDE_STEP))
	var h := dt / steps
	var ground_rate := PackedFloat32Array([0.0, 0.0, 0.0, 0.0])
	for i in 4:
		ground_rate[i] = (_ground_now[i] - _ground_prev[i]) / dt
	for k in steps:
		_ride_step(h, float(k + 1) / steps, ground_rate, a_long, a_lat)
	if not is_finite(_ride_height + _ride_pitch + _ride_roll):
		_ride_reset()


## One substep. The wheels stand on the road (the planar model keeps them there) and the rubber under
## each yields exactly as far as the load above it asks: suspension spring and tyre are two springs in
## series under one force. The four corners carry the body's heave, pitch and roll, and the planar
## model's accelerations lean on it through the centre of mass. What the springs cannot hold is held
## anyway, by _ride_settle().
func _ride_step(h: float, s: float, ground_rate: PackedFloat32Array, a_long: float, a_lat: float) -> void:
	var spring: Array[float] = [0.0, 0.0, 0.0, 0.0]
	for i in 4:
		var x: float = wheels[i].local_x
		var z: float = wheels[i].local_z
		var body_y := _ride_height + x * _ride_roll - z * _ride_pitch
		var body_vy := _ride_velocity + x * _ride_roll_rate - z * _ride_pitch_rate
		var ground := lerpf(_ground_prev[i], _ground_now[i], s)
		# how fast the road comes up to meet the body; a bank taken at speed is not the dampers' to absorb
		var closing := clampf(ground_rate[i] - body_vy, -MAX_CLOSING, MAX_CLOSING)
		var reach := ground + Tire.RADIUS - body_y - Y_WHEEL   # travel plus squash: all the corner has to give
		var damping: float = SUSP_DAMPING[i] * (REBOUND_FACTOR if closing < 0.0 else 1.0)
		# start from the last answer and follow the slope until the rubber's force equals the spring's
		var squash: float = tire_deflection[i]
		var c := 0.0
		var f := 0.0
		for _round in 8:
			c = reach - squash
			f = SUSP_STIFFNESS[i] * c + _static_load(i) + damping * closing
			f += ANTI_ROLL[i] * (c - _suspension[i ^ 1])   # the other wheel of the axle, as it stood last substep
			var wall := 0.0   # how far into a stop the corner is, in STOP_TRAVEL; negative on the droop stop
			if c > BUMP_STOP:
				wall = (c - BUMP_STOP) / STOP_TRAVEL
			elif c < -DROOP_LIMIT:
				wall = (c + DROOP_LIMIT) / STOP_TRAVEL
			var slope: float = SUSP_STIFFNESS[i] + ANTI_ROLL[i]
			if wall != 0.0:
				# stops give softly and harden as they compress; the droop stop pulls the body along
				f += STOP_FORCE * wall * absf(wall) + STOP_DAMPING * closing
				slope += 2.0 * STOP_FORCE * absf(wall) / STOP_TRAVEL
			if c > MAX_TRAVEL:
				# the bump stop is rigid from here: the wheel climbs no further into the arch and the
				# rubber takes the rest of the reach, as far as it bottoms out
				c = MAX_TRAVEL
				squash = clampf(reach - c, 0.0, MAX_SQUASH)
				f = maxf(tires[i].force(squash) + (damping + STOP_DAMPING) * closing, 0.0)
				break
			if f <= 0.0:
				# the road fell away from under this wheel faster than the body followed: nothing presses
				# on the tyre, and the corner pulls no harder than a rebound stop could. The further the
				# body is off the road, the less it pulls: what was thrown up comes down at near free fall
				f = maxf(f, -STOP_FORCE * (1.0 - 0.85 * clampf(_ride_air / 0.25, 0.0, 1.0)))
				squash = 0.0
				break
			var residual: float = tires[i].force(squash) - f
			if absf(residual) < 0.5:
				break
			squash = clampf(squash - residual / (tires[i].stiffness(squash) + slope), 0.0, MAX_SQUASH)
		# the wheel hangs or climbs no further than its stops let it
		_suspension[i] = clampf(c, -DROOP_LIMIT - STOP_TRAVEL * 1.5, MAX_TRAVEL)
		tire_deflection[i] = squash
		tire_load[i] = maxf(f, 0.0)
		spring[i] = f
	var total := 0.0
	var pitch_moment := 0.0
	var roll_moment := 0.0
	for i in 4:
		total += spring[i]
		pitch_moment -= spring[i] * wheels[i].local_z
		roll_moment += spring[i] * wheels[i].local_x
	_ride_velocity += (total / MASS - GRAVITY) * h
	_ride_pitch_rate += (pitch_moment - MASS * a_long * CG_HEIGHT) / INERTIA_PITCH * h
	_ride_roll_rate += (roll_moment + MASS * a_lat * CG_HEIGHT) / INERTIA_ROLL * h
	_ride_height += _ride_velocity * h
	_ride_pitch += _ride_pitch_rate * h
	_ride_roll += _ride_roll_rate * h
	_ride_settle(ground_rate, s)


## The road's last word, after every substep. Springs alone cannot keep a body on a bank taken at
## speed, nor catch one coming down from a hop: the forces it would take would only throw it higher.
## So the body is put where the road lets it be: no corner pushed past its stops and its rubber, the
## body never more than a small hop above the road's plane and never leaning further off that plane
## than its travel allows, and the speed that took it out is taken off it.
func _ride_settle(ground_rate: PackedFloat32Array, s: float) -> void:
	var ground := PackedFloat32Array([0.0, 0.0, 0.0, 0.0])
	for i in 4:
		ground[i] = lerpf(_ground_prev[i], _ground_now[i], s)
	for _pass in 3:
		for i in 4:
			var x: float = wheels[i].local_x
			var z: float = wheels[i].local_z
			var floor_y := ground[i] + Tire.RADIUS - MAX_SQUASH - MAX_TRAVEL - Y_WHEEL
			var lift := floor_y - (_ride_height + x * _ride_roll - z * _ride_pitch)
			if lift > 0.0:
				# raise this corner by lifting the body, the smallest move that does it
				_ride_height += lift / LEVER_NORM
				_ride_roll += lift * x / LEVER_NORM
				_ride_pitch -= lift * z / LEVER_NORM
				_suspension[i] = MAX_TRAVEL
				tire_deflection[i] = MAX_SQUASH
			elif lift > -0.004:
				# on the floor: the corner may leave it, not go further in
				var into := ground_rate[i] - (_ride_velocity + x * _ride_roll_rate - z * _ride_pitch_rate)
				if into > 0.0:
					_ride_velocity += into / LEVER_NORM
					_ride_roll_rate += into * x / LEVER_NORM
					_ride_pitch_rate -= into * z / LEVER_NORM
	var road := (ground[0] + ground[1] + ground[2] + ground[3]) * 0.25
	var road_rate := (ground_rate[0] + ground_rate[1] + ground_rate[2] + ground_rate[3]) * 0.25
	_ride_air = _ride_height - road - REST_LIFT
	if _ride_air > MAX_HOP:
		# thrown off the road: it comes down from here
		_ride_height = road + REST_LIFT + MAX_HOP
		_ride_velocity = minf(_ride_velocity, road_rate)
		_ride_air = MAX_HOP
	# the body may hop, not fly: it leaves the road's plane no faster than a small hop, however fast the
	# road dropped away under it (a bank that ends at a wall), and it does not dive either
	_ride_velocity = clampf(_ride_velocity, road_rate - 7.0, road_rate + MAX_LIFT_OFF)
	_ride_pitch_rate = clampf(_ride_pitch_rate, -8.0, 8.0)
	_ride_roll_rate = clampf(_ride_roll_rate, -8.0, 8.0)
	# the lean is measured against the plane through the wheels (a negative pitch is nose up, a
	# positive roll raises the car's local +x side)
	var road_pitch := atan2(ground[2] + ground[3] - ground[0] - ground[1], 2.0 * 2.68)
	var road_roll := atan2(ground[1] + ground[3] - ground[0] - ground[2], 2.0 * 1.84)
	if absf(_ride_pitch - road_pitch) > MAX_LEAN:
		_ride_pitch = road_pitch + clampf(_ride_pitch - road_pitch, -MAX_LEAN, MAX_LEAN)
		_ride_pitch_rate = clampf(_ride_pitch_rate, -0.5, 0.5)
	if absf(_ride_roll - road_roll) > MAX_LEAN:
		_ride_roll = road_roll + clampf(_ride_roll - road_roll, -MAX_LEAN, MAX_LEAN)
		_ride_roll_rate = clampf(_ride_roll_rate, -0.5, 0.5)


## What the air in the tyres does to the handling model, once a frame. A soft tyre squashes further,
## rolls heavier and bites better into soft ground; overheated rubber lets go. Each factor sets the
## tyres against the nominal ones at the same temperature, so with the nominal pressure the car drives
## exactly as the web version's does.
func _update_tires(dt: float, speed: float, avg_mud: float, avg_grass: float, slip_speed: Array[float]) -> void:
	var hot := 0.0
	for i in 4:
		tires[i].exchange_heat(dt, tire_load[i], speed, slip_speed[i])
		tire_pressures[i] = tires[i].gauge_bar(tire_deflection[i])
		tire_temperatures[i] = tires[i].celsius()
		hot = maxf(hot, smoothstep(105.0, 140.0, tire_temperatures[i]))
	_factor_clock -= dt
	if _factor_clock <= 0.0 or Config.tire_pressure != _factor_pressure:
		_factor_clock = 0.25
		_factor_pressure = Config.tire_pressure
		var actual := 0.0
		var nominal := 0.0
		for i in 4:
			actual += tires[i].deflection_for(_static_load(i))
			_reference_tire.temperature = tires[i].temperature
			nominal += _reference_tire.deflection_for(_static_load(i))
		_squash_ratio = actual / nominal
	tire_rolling = clampf(1.0 + 0.9 * (_squash_ratio - 1.0), 0.8, 3.0)
	var soft := clampf(avg_mud + avg_grass * 0.7, 0.0, 1.0)
	tire_grip = clampf(1.0 + 0.30 * soft * (1.0 - 1.0 / _squash_ratio) - 0.10 * (1.0 - soft) * absf(_squash_ratio - 1.0) - 0.15 * hot, 0.6, 1.2)


## The tyres and the ride, for the test harness (debug/harness.gd, ride=).
func ride_debug() -> Dictionary:
	var corners := []
	for i in 4:
		corners.append([int(tire_load[i]), snappedf(tire_deflection[i] * 1000.0, 0.1), snappedf(_suspension[i] * 1000.0, 0.1)])
	return {
		"corners": corners,
		"speed": snappedf(vel.length(), 0.01),
		"height": snappedf(_ride_height, 0.001),
		"air": snappedf(_ride_height - (_ground_now[0] + _ground_now[1] + _ground_now[2] + _ground_now[3]) * 0.25, 0.001),
		"vy": snappedf(_ride_velocity, 0.01),
		"pitch": snappedf(_ride_pitch, 0.001),
		"pitch_rate": snappedf(_ride_pitch_rate, 0.01),
		"roll": snappedf(_ride_roll, 0.001),
		"roll_rate": snappedf(_ride_roll_rate, 0.01),
		"rolling": snappedf(tire_rolling, 0.001),
		"grip": snappedf(tire_grip, 0.001),
	}


func update_car(dt: float, input: Dictionary, water: WaterSystem, particles: ParticleEngine, scenery: ScenerySystem, time: float) -> Dictionary:
	if _mud_clear_frames > 0:
		_mud_clear_frames -= 1
		if _mud_clear_frames == 0:
			_mud_view.render_target_clear_mode = SubViewport.CLEAR_MODE_NEVER
	if _mud_wash.visible:
		_mud_wash.visible = false

	var forward := Vector3(sin(yaw), 0.0, cos(yaw))
	var right := Vector3(cos(yaw), 0.0, -sin(yaw))

	# Sample all 4 wheel contact points on the deformed terrain
	var avg_mud := 0.0
	var avg_grass := 0.0
	var max_water := 0.0
	for i in 4:
		var local_x: float = wheels[i].local_x
		var local_z: float = wheels[i].local_z
		var wx := pos.x + right.x * local_x + forward.x * local_z
		var wz := pos.z + right.z * local_x + forward.z * local_z
		var s := terrain.sample_at(wx, wz)
		s["wx"] = wx
		s["wz"] = wz
		_wheel_samples[i] = s
		# the ride lies on the whole footprint, not on one point of it: average the road over the
		# last FOOTPRINT behind the wheel (the planar model keeps sampling the exact spot, as the web's does)
		_ground_now[i] = s.height
		var back := Vector2(_wheel_prev_world[i].x - wx, _wheel_prev_world[i].z - wz)
		var reach := minf(back.length(), FOOTPRINT) / 3.0
		if reach > 0.0005:
			back = back.normalized()
			for k in [1, 2]:
				_ground_now[i] += terrain.height_at(wx + back.x * reach * k, wz + back.y * reach * k)
			_ground_now[i] /= 3.0
		avg_mud += s.mud * 0.25
		avg_grass += s.grass * 0.25
		max_water = maxf(max_water, s.water_depth)
	# the ride's road input: these heights replace last frame's, which the substeps interpolate from
	_ground_prev = _ground_now.duplicate()
	for i in 4:
		_ground_now[i] = _wheel_samples[i].height

	# HUD surface classification
	if max_water > 0.03:
		surface_label = "WATER SPLASH"
		surface_class = "water"
	elif avg_mud > 0.45:
		surface_label = "DEEP MUD"
		surface_class = "mud"
	elif avg_grass > 0.45:
		surface_label = "ROUGH GRASS"
		surface_class = "grass"
	else:
		surface_label = "PACKED DIRT"
		surface_class = ""

	# Local velocity components
	var fwd_speed := vel.dot(forward)
	var lat_speed := vel.dot(right)
	var total_speed := vel.length()

	# Steering input (speed-sensitive arcade rally steering)
	var steer_target := (1.0 if input.left else 0.0) - (1.0 if input.right else 0.0)
	var max_steer := 0.56 - clampf(absf(fwd_speed) / 65.0, 0.0, 0.22)
	steer_angle = lerpf(steer_angle, steer_target * max_steer, clampf(dt * 9.5, 0.0, 1.0))

	# Throttle & Brake
	var throttle := 1.0 if input.up else 0.0
	var brake_input := 1.0 if input.down else 0.0
	var handbrake: bool = input.handbrake

	# Terrain grip & drag modifiers, scaled by what the tyres' air does (1 at the nominal pressure)
	var mud_drag := (1.0 + avg_mud * 1.15 + clampf(max_water * 3.8, 0.0, 1.8) + avg_grass * 0.45) * tire_rolling
	var lateral_grip := lerpf(6.8, 3.1, avg_mud * 0.75 + clampf(max_water * 1.5, 0.0, 0.7)) * tire_grip

	var accel := 0.0
	if throttle > 0.0:
		accel += ENGINE_FORCE
	if brake_input > 0.0:
		accel -= 36.0 if fwd_speed > 1.2 else 16.5   # braking, or reverse gear
	if handbrake:
		accel -= signf(fwd_speed) * 14.0

	# Rolling resistance & aerodynamic drag
	var drag_force := fwd_speed * (0.48 * mud_drag + 0.016 * absf(fwd_speed))
	fwd_speed += (accel - drag_force) * dt

	# Slope gravity force along car forward/right
	var front_h: float = (_wheel_samples[0].height + _wheel_samples[1].height) * 0.5
	var rear_h: float = (_wheel_samples[2].height + _wheel_samples[3].height) * 0.5
	var left_h: float = (_wheel_samples[0].height + _wheel_samples[2].height) * 0.5
	var right_h: float = (_wheel_samples[1].height + _wheel_samples[3].height) * 0.5
	fwd_speed -= (front_h - rear_h) / 2.68 * 15.0 * dt
	lat_speed -= (right_h - left_h) / 1.84 * 11.0 * dt

	# Lateral tire grip (lower during handbrake for crisp powerslides!)
	lat_speed *= exp(-(lateral_grip * (0.34 if handbrake else 1.0)) * dt)

	# Yaw turning + powerslide oversteer torque
	var steer_direction := 1.0 if fwd_speed >= -0.2 else -1.0
	var turn_factor := clampf(absf(fwd_speed) / 5.5, 0.0, 1.15)
	var target_yaw_rate := steer_angle * 2.95 * turn_factor * steer_direction * (1.48 if handbrake else 1.0)
	yaw_rate = lerpf(yaw_rate, target_yaw_rate, clampf(dt * 8.5, 0.0, 1.0))
	yaw += yaw_rate * dt

	# Reconstruct world velocity
	var new_forward := Vector3(sin(yaw), 0.0, cos(yaw))
	var new_right := Vector3(cos(yaw), 0.0, -sin(yaw))
	vel = new_forward * fwd_speed + new_right * lat_speed
	pos.x += vel.x * dt
	pos.z += vel.z * dt

	# Arena soft boundary wall: circular, so the car can never drive under the surrounding jungle hill ring
	var bound := terrain.half_size - 4.5
	var radial := sqrt(pos.x * pos.x + pos.z * pos.z)
	if radial > bound:
		var normal := Vector2(pos.x, pos.z) / radial
		pos.x = normal.x * bound
		pos.z = normal.y * bound
		var outward := vel.x * normal.x + vel.z * normal.y
		if outward > 0.0:
			vel.x -= 1.45 * outward * normal.x
			vel.z -= 1.45 * outward * normal.y

	# Soft collision with palm trunks, rocks & rally props
	var count := scenery.obstacles_x.size()
	for i in count:
		var dx := pos.x - scenery.obstacles_x[i]
		var dz := pos.z - scenery.obstacles_z[i]
		var dist := sqrt(dx * dx + dz * dz)
		var min_dist := scenery.obstacles_radius[i] + 1.15
		if dist < min_dist and dist > 0.001:
			var nx := dx / dist
			var nz := dz / dist
			pos.x = scenery.obstacles_x[i] + nx * min_dist
			pos.z = scenery.obstacles_z[i] + nz * min_dist
			var into := vel.x * nx + vel.z * nz
			if into < 0.0:
				vel.x -= 1.45 * into * nx
				vel.z -= 1.45 * into * nz

	var center_sample := terrain.sample_at(pos.x, pos.z)
	# The body rides on its tyres: heave, pitch and roll are the air springs' answer to the road and to
	# the load this frame's acceleration shifted (a_long: forward positive, a_lat: toward local +x)
	# the planar model accelerates harder than a body on tyres could, so the body feels a car's share of it
	var a_long := clampf((fwd_speed - _prev_fwd_speed) / dt, -MAX_LOAD_SHIFT.y, MAX_LOAD_SHIFT.x)
	_prev_fwd_speed = fwd_speed
	_ride_integrate(dt, a_long, clampf(yaw_rate * fwd_speed, -MAX_LOAD_SHIFT.y, MAX_LOAD_SHIFT.y))
	pos.y = _ride_height

	# Wheel spin (wheels spin faster than car speed when flooring throttle in mud!)
	var is_spinning := throttle > 0.0 and (avg_mud > 0.35 or total_speed < 8.0 or handbrake)
	var target_wheel_vel := maxf(fwd_speed / WHEEL_RADIUS, 26.0) if throttle > 0.0 else fwd_speed / WHEEL_RADIUS
	wheel_ang_vel = lerpf(wheel_ang_vel, target_wheel_vel, clampf(dt * 8.0, 0.0, 1.0))
	wheel_spin_angle += wheel_ang_vel * dt

	# The car's attitude is the ride's. On average it lies in the plane through the contact points of
		# its wheels, so it pitches and rolls with the ground; on top of that the body dives under
	# braking, squats on throttle and leans outward in a turn as the tyres under the loaded corners
	# give way. (A negative rotation about x is nose up; a positive one about z raises the local +x side.)
	var terrain_pitch := atan2(rear_h - front_h, 2.68)
	var terrain_roll := atan2(right_h - left_h, 1.84)
	pitch = _ride_pitch
	roll = _ride_roll
	body_pitch = pitch - terrain_pitch   # how far off the ground's plane it is right now
	body_roll = roll - terrain_roll

	var basis := Basis(Vector3.UP, yaw) * euler_xyz(pitch, 0.0, roll)
	transform = Transform3D(basis, pos)
	chassis.transform = Transform3D.IDENTITY

	# Contact shadow hugs the ground under the car
	contact_shadow.transform = Transform3D(basis, Vector3(pos.x, center_sample.height + 0.025, pos.z))

	# Whip antenna sway
	antenna.rotation.x = clampf(-accel * 0.012, -0.35, 0.35)
	antenna.rotation.z = clampf(yaw_rate * 0.12, -0.35, 0.35)

	# Mud flaps stream backwards with speed
	var flap_bend := clampf(total_speed * 0.012, 0.0, 0.5)
	for flap in mud_flaps:
		flap.rotation.x = -flap_bend

	# Turbo anti-lag backfires: on throttle lift at speed, and randomly under load
	if throttle == 0.0 and _prev_throttle and total_speed > 9.0:
		flame_life = 1.0
	elif throttle > 0.0 and total_speed > 6.0 and randf() < dt * 0.35:
		flame_life = 1.0
	_prev_throttle = throttle > 0.0
	if flame_life > 0.0:
		flame_life -= dt * 7.5
		var f := maxf(0.0, flame_life)
		for i in _flames.size():
			var scale := (0.42 + f * 0.6) * (0.85 + randf() * 0.3) * (1.0 - i * 0.25)
			_flames[i].set_shader_parameter("u_size", scale * 0.8)
			_flames[i].set_shader_parameter("u_alpha", f)

	# Brake lights & headlights
	_brake_mat.set_shader_parameter("u_emission", Vector3(1.0, 0.0090, 0.0090) * (3.2 if (brake_input > 0.0 or handbrake) else 0.4))
	_headlight_mat.set_shader_parameter("u_emission", Vector3(1.0, 0.9057, 0.5393) * (2.6 if Config.headlights else 0.08))
	var chassis_basis := chassis.global_transform.basis
	RenderingServer.global_shader_parameter_set("u_headlight_pos", chassis_basis * Vector3(0, 0.75, 2.4) + pos)
	RenderingServer.global_shader_parameter_set("u_headlight_dir", (chassis_basis * Vector3(0, -0.75, 13.6)).normalized())
	RenderingServer.global_shader_parameter_set("u_headlight", Vector4(1.0 if Config.headlights else 0.0, cos(HEADLIGHT_ANGLE), cos(HEADLIGHT_ANGLE * (1.0 - HEADLIGHT_PENUMBRA)), HEADLIGHT_INTENSITY))

	# Slip metric for particles & tire marks
	var slip_ratio := clampf(absf(lat_speed) / 4.5 + (0.7 if (handbrake and total_speed > 2.0) else 0.0), 0.0, 1.5)

	# Update 4 wheels: travel, the rubber, terrain deformation, tire tracks & particles!
	var intensity := Config.particle_intensity
	var slip_speed: Array[float] = [0.0, 0.0, 0.0, 0.0]
	for i in 4:
		var wheel: Dictionary = wheels[i]
		var ws: Dictionary = _wheel_samples[i]
		(wheel.steer as Node3D).rotation.y = (PI if wheel.left else 0.0) + steer_angle * (1.0 if wheel.front else 0.0)
		var spin := (-1.0 if wheel.left else 1.0) * wheel_spin_angle
		(wheel.spin as Node3D).rotation.x = spin

		# the wheel hangs where the ride put it; the rubber turns and squashes in its shader
		(wheel.steer as Node3D).position.y = Y_WHEEL + _suspension[i]
		var squash: float = tire_deflection[i]
		var tire_mat: ShaderMaterial = wheel.tire_mat
		tire_mat.set_shader_parameter("u_spin", spin)
		tire_mat.set_shader_parameter("u_deflect", squash)
		# the lower the pressure, the more of the flattened belt goes into the sidewalls
		var pressure := maxf(tires[i].gauge_bar(squash), 0.15)
		tire_mat.set_shader_parameter("u_bulge", clampf(squash * 1.6 * sqrt(Tire.NOMINAL_PRESSURE / pressure), 0.0, 0.03))
		tire_mat.set_shader_parameter("u_mud", mud_level * 0.9)

		var wheel_yaw := yaw + (steer_angle if wheel.front else 0.0)
		terrain.apply_wheel_interaction(ws.wx, ws.wz, _wheel_prev_world[i].x, _wheel_prev_world[i].z, wheel_yaw, slip_ratio, total_speed, is_spinning)

		# how fast the rubber slides over the ground: wheelspin and locked rears heat the tyre
		var slide := absf(lat_speed)
		if throttle > 0.0 and is_spinning:
			slide += maxf(wheel_ang_vel * (WHEEL_RADIUS - squash) - fwd_speed, 0.0)
		if handbrake and not wheel.front:
			slide += absf(fwd_speed)
		slip_speed[i] = slide

		# Spawn water, mud & smoke/dust particles per wheel
		if (total_speed > 1.4 or is_spinning) and intensity > 0.01:
			if ws.water_depth > 0.015:
				# Water spray & ripples
				water.spawn_ripple(ws.wx, ws.wz, time, clampf(total_speed * 0.06, 0.25, 1.1))
				var side_spray := (-1.0 if wheel.local_x < 0.0 else 1.0) * (1.0 if wheel.front else 0.45)
				var spray_speed := 2.5 + total_speed * 0.22
				for p in int(ceil((2.0 + total_speed * 0.22) * intensity)):
					particles.spawn_water(
						ws.wx, Config.water_level + 0.06, ws.wz,
						vel.x * 0.28 + new_right.x * side_spray * spray_speed - new_forward.x * 2.5,
						2.2 + total_speed * 0.16 + randf() * 2.5,
						vel.z * 0.28 + new_right.z * side_spray * spray_speed - new_forward.z * 2.5)
				if total_speed > 6.0:
					wash_mud(dt * 0.18)
			else:
				# Mud clods when tearing through mud or spinning wheels
				if ws.mud > 0.28 or is_spinning:
					var mud_chance: float = (ws.mud * 0.7 + (0.6 if is_spinning else 0.0) + slip_ratio * 0.5) * intensity
					if randf() < mud_chance:
						var back := 3.5 + total_speed * 0.32
						particles.spawn_mud_clod(
							ws.wx, ws.height + 0.12, ws.wz,
							-new_forward.x * back + (randf() - 0.5) * 3.0,
							2.6 + randf() * 3.4,
							-new_forward.z * back + (randf() - 0.5) * 3.0)
				# Volumetric dust / mud mist / tire smoke
				var smoke_prob := clampf((total_speed * 0.055 + slip_ratio * 0.75 + (0.6 if is_spinning else 0.0)) * intensity, 0.0, 1.0)
				if randf() < smoke_prob:
					particles.spawn_smoke(
						ws.wx, ws.height + 0.22, ws.wz,
						-new_forward.x * 1.4 + (randf() - 0.5) * 1.5,
						0.8 + randf() * 1.1,
						-new_forward.z * 1.4 + (randf() - 0.5) * 1.5,
						ws.mud, handbrake or slip_ratio > 0.55, 1.0)
		_wheel_prev_world[i] = Vector3(ws.wx, ws.height, ws.wz)

	_update_tires(dt, total_speed, avg_mud, avg_grass, slip_speed)

	# Accumulate mud splatter onto car body when driving in mud
	if avg_mud > 0.3 and total_speed > 2.5:
		add_mud_splatter(dt * avg_mud * clampf(total_speed / 18.0, 0.2, 1.2) * 0.45)
	_paint.set_shader_parameter("u_mud_level", mud_level)

	# Exhaust puff from rear pipe
	if throttle > 0.0 and randf() < 0.28 * Config.particle_intensity:
		var ex_world := chassis_basis * exhaust_tip + pos
		particles.spawn_smoke(
			ex_world.x, ex_world.y + 0.05, ex_world.z,
			-new_forward.x * 2.5 + (randf() - 0.5) * 0.4,
			0.35 + randf() * 0.4,
			-new_forward.z * 2.5 + (randf() - 0.5) * 0.4,
			0.0, true, 0.55)

	return {
		"speed_kmh": int(round(total_speed * 3.6)),
		"fwd_speed": fwd_speed,
		"total_speed": total_speed,
		"avg_mud": avg_mud,
		"max_water": max_water,
		"slip_ratio": slip_ratio,
		"throttle": throttle,
		"handbrake": handbrake,
		"brake": brake_input,
		"backfire": flame_life > 0.9,
	}
