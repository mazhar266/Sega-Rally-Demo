class_name ParticleEngine
extends Node3D
## Dust / mud mist, water spray and tumbling mud clods (port of ParticleEngine in
## src/particles.js). Sprites are simulated on the CPU into MultiMesh buffers.

const CLOD_MAX := 360
const STRIDE := 11    # life, max life, vx, vy, vz, base size, rotation, spin, x, y, z
const ROW := 20       # floats per MultiMesh instance: 3 rows of 4, RGBA colour, RGBA custom

## One pool of camera-facing sprites (smoke or spray).
class SpritePool extends RefCounted:
	var count: int
	var next := 0
	var data := PackedFloat32Array()     # STRIDE floats per particle
	var buffer := PackedFloat32Array()   # ROW floats per instance, uploaded every frame
	var multimesh := MultiMesh.new()
	var material := ShaderMaterial.new()

	func _init(max_count: int, texture: Texture2D, priority: int) -> void:
		count = max_count
		data.resize(max_count * STRIDE)
		buffer.resize(max_count * ROW)
		for i in max_count:
			buffer[i * ROW + 15] = 1.0
		multimesh.transform_format = MultiMesh.TRANSFORM_3D
		multimesh.use_colors = true
		multimesh.use_custom_data = true
		var quad := QuadMesh.new()
		quad.size = Vector2.ONE
		multimesh.mesh = quad
		multimesh.instance_count = max_count
		multimesh.buffer = buffer
		material.shader = load("res://shaders/particles.gdshader")
		material.set_shader_parameter("sprite_tex", texture)
		material.render_priority = priority

	## Start a particle at the next slot of the ring.
	func spawn(max_life: float, x: float, y: float, z: float, vx: float, vy: float, vz: float, size: float, color: Color) -> void:
		var i := next
		next = (next + 1) % count
		var d := i * STRIDE
		data[d] = 0.001
		data[d + 1] = max_life
		data[d + 2] = vx
		data[d + 3] = vy
		data[d + 4] = vz
		data[d + 5] = size
		data[d + 6] = randf() * TAU
		data[d + 7] = (randf() - 0.5) * 1.4
		data[d + 8] = x
		data[d + 9] = y
		data[d + 10] = z
		var b := i * ROW
		buffer[b + 12] = color.r
		buffer[b + 13] = color.g
		buffer[b + 14] = color.b

	func step(dt: float, gravity: float, buoyancy: float, drag: float, alpha_peak: float, grow: float, spin_factor := 1.0) -> void:
		var k := exp(-drag * dt)
		for i in count:
			var d := i * STRIDE
			var life := data[d]
			if life <= 0.0:
				continue
			life += dt
			var max_life := data[d + 1]
			var b := i * ROW
			if life >= max_life:
				data[d] = 0.0
				buffer[b + 16] = 0.0
				buffer[b + 17] = 0.0
				continue
			data[d] = life
			var t := life / max_life
			var vx := data[d + 2] * k
			var vz := data[d + 4] * k
			var vy := data[d + 3] * k + (buoyancy - gravity) * dt
			data[d + 2] = vx
			data[d + 3] = vy
			data[d + 4] = vz
			var x := data[d + 8] + vx * dt
			var y := data[d + 9] + vy * dt
			var z := data[d + 10] + vz * dt
			data[d + 8] = x
			data[d + 9] = y
			data[d + 10] = z
			var rot := data[d + 6] + data[d + 7] * dt
			data[d + 6] = rot
			buffer[b + 3] = x
			buffer[b + 7] = y
			buffer[b + 11] = z
			buffer[b + 16] = data[d + 5] * (0.7 + t * grow)
			buffer[b + 17] = sin(minf(t * 3.0, 1.0) * PI * 0.5) * pow(1.0 - t, 1.3) * alpha_peak
			buffer[b + 18] = rot
		multimesh.buffer = buffer


var smoke := SpritePool.new(700, Assets.texture("smoke.png"), 2)
var water := SpritePool.new(650, Assets.texture("splash.png"), 3)

var _clod_life := PackedFloat32Array()
var _clod_max_life := PackedFloat32Array()
var _clod_pos := PackedVector3Array()
var _clod_vel := PackedVector3Array()
var _clod_rot := PackedVector2Array()   # x and z rotation
var _clod_scale := PackedFloat32Array()
var _clod_next := 0
var _clods := MultiMesh.new()
var _terrain: TerrainSystem


func _init(terrain: TerrainSystem) -> void:
	_terrain = terrain


func _ready() -> void:
	for pool in [smoke, water]:
		var node := MultiMeshInstance3D.new()
		node.name = "Smoke" if pool == smoke else "Spray"
		node.multimesh = pool.multimesh
		node.material_override = pool.material
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		node.extra_cull_margin = 64.0
		add_child(node)
		pool.material.set_shader_parameter("height_tex", _terrain.height_tex)
		pool.material.set_shader_parameter("u_half", _terrain.half_size)

	# Tumbling mud clods
	var sphere := SphereMesh.new()
	sphere.radius = 0.04
	sphere.height = 0.08
	sphere.radial_segments = 6
	sphere.rings = 3
	_clods.transform_format = MultiMesh.TRANSFORM_3D
	_clods.mesh = sphere
	_clods.instance_count = CLOD_MAX
	_clod_life.resize(CLOD_MAX)
	_clod_max_life.resize(CLOD_MAX)
	_clod_pos.resize(CLOD_MAX)
	_clod_vel.resize(CLOD_MAX)
	_clod_rot.resize(CLOD_MAX)
	_clod_scale.resize(CLOD_MAX)
	var hidden := Transform3D(Basis.from_scale(Vector3.ZERO), Vector3(0, -100, 0))
	for i in CLOD_MAX:
		_clods.set_instance_transform(i, hidden)
		_clod_pos[i] = Vector3(0, -100, 0)
	var node := MultiMeshInstance3D.new()
	node.name = "Clods"
	node.multimesh = _clods
	var clod_mat := ShaderMaterial.new()
	clod_mat.shader = load("res://shaders/pbr.gdshader")
	clod_mat.set_shader_parameter("u_color", Color(0.0685, 0.0295, 0.0091, 1.0))   # '#4a3018'
	clod_mat.set_shader_parameter("u_roughness", 0.5)
	clod_mat.set_shader_parameter("u_metallic", 0.05)
	clod_mat.set_shader_parameter("u_env", Config.preset().env_intensity)
	node.material_override = clod_mat
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.extra_cull_margin = 32.0
	add_child(node)


## Warm ochre rally dust vs darker wet mud mist vs pale drift tyre smoke (browned by mud).
func spawn_smoke(x: float, y: float, z: float, vx: float, vy: float, vz: float, mud_factor: float, drift_smoke: bool, size_scale := 1.0) -> void:
	var r: float
	var g: float
	var b: float
	if drift_smoke:
		r = lerpf(0.78, 0.46, mud_factor)
		g = lerpf(0.76, 0.33, mud_factor)
		b = lerpf(0.73, 0.22, mud_factor)
	else:
		r = lerpf(0.72, 0.34, mud_factor)
		g = lerpf(0.54, 0.23, mud_factor)
		b = lerpf(0.36, 0.14, mud_factor)
	var v := 0.92 + randf() * 0.16
	smoke.spawn(1.1 + randf() * 1.1, x, y, z, vx, vy, vz, (1.0 + randf() * 0.9) * size_scale, Color(r * v, g * v, b * v))


func spawn_water(x: float, y: float, z: float, vx: float, vy: float, vz: float) -> void:
	var t := randf()
	water.spawn(0.48 + randf() * 0.38, x, y, z, vx, vy, vz, 0.5 + randf() * 0.8, Color(lerpf(0.75, 0.95, t), lerpf(0.7, 0.95, t), lerpf(0.6, 0.92, t)))
	# spray spins faster than smoke (rot speed was set for smoke in spawn())
	var d := ((water.next + water.count - 1) % water.count) * STRIDE
	water.data[d + 7] = (randf() - 0.5) * 3.0


func spawn_mud_clod(x: float, y: float, z: float, vx: float, vy: float, vz: float) -> void:
	var i := _clod_next
	_clod_next = (i + 1) % CLOD_MAX
	_clod_life[i] = 0.001
	_clod_max_life[i] = 0.65 + randf() * 0.45
	_clod_pos[i] = Vector3(x, y, z)
	_clod_vel[i] = Vector3(vx, vy, vz)
	_clod_rot[i] = Vector2(randf() * 6.0, randf() * 6.0)
	_clod_scale[i] = 0.55 + randf() * 0.9


func update_particles(dt: float, camera: Camera3D) -> void:
	smoke.step(dt, 0.0, 0.55, 1.5, 0.34, 2.3)
	water.step(dt, 12.5, 0.0, 0.6, 0.72, 1.8)

	# Tumbling mud clods
	var hidden := Transform3D(Basis.from_scale(Vector3.ZERO), Vector3(0, -100, 0))
	for i in CLOD_MAX:
		if _clod_life[i] <= 0.0:
			continue
		_clod_life[i] += dt
		if _clod_life[i] >= _clod_max_life[i]:
			_clod_life[i] = 0.0
			_clods.set_instance_transform(i, hidden)
			continue
		var vel := _clod_vel[i]
		vel.y -= 16.5 * dt
		var pos := _clod_pos[i] + vel * dt
		var ground := _terrain.height_at(pos.x, pos.z)
		if pos.y < ground + 0.04:
			pos.y = ground + 0.04
			vel.y *= -0.25
			vel.x *= 0.5
			vel.z *= 0.5
		_clod_vel[i] = vel
		_clod_pos[i] = pos
		_clod_rot[i] += Vector2(dt * 9.0, dt * 7.0)
		var shrink := 1.0 - RallyMath.smoothstep(0.7, 1.0, _clod_life[i] / _clod_max_life[i])
		var rot := _clod_rot[i]
		_clods.set_instance_transform(i, Transform3D(
			(RallyCar.euler_xyz(rot.x, 0.0, rot.y)).scaled(Vector3.ONE * (_clod_scale[i] * shrink)), pos))

	# Camera basis for world-sized sprites + view-space sun for the fake-sphere lighting
	var basis := camera.global_transform.basis
	for pool in [smoke, water]:
		pool.material.set_shader_parameter("u_cam_right", basis.x)
		pool.material.set_shader_parameter("u_cam_up", basis.y)
		pool.material.set_shader_parameter("u_cam_fwd", -basis.z)
