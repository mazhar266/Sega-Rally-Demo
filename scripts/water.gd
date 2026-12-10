class_name WaterSystem
extends Node3D
## Puddles and splash crossings (port of WaterSystem in src/water.js): a sheet over every cell that
## can flood, shaded by the analytic sky, with ripples spawned by the wheels.

const MAX_RIPPLES := 16
const CELLS := 40
const MAX_FLOOD_HEIGHT := 0.75

var _ripples := PackedFloat32Array()   # MAX_RIPPLES x (x, z, birth time, strength)
var _ripple_index := 0
var _last_ripple_time := 0.0
var _ripple_image: Image
var _ripple_tex: ImageTexture
var _material: ShaderMaterial
var _terrain: TerrainSystem


func _init(terrain: TerrainSystem) -> void:
	_terrain = terrain


func _ready() -> void:
	_ripples.resize(MAX_RIPPLES * 4)
	for i in MAX_RIPPLES:
		_ripples[i * 4 + 2] = -99.0
	_ripple_image = Image.create_from_data(MAX_RIPPLES, 1, false, Image.FORMAT_RGBAF, _ripples.to_byte_array())
	_ripple_tex = ImageTexture.create_from_image(_ripple_image)

	_material = ShaderMaterial.new()
	_material.shader = preload("res://shaders/water.gdshader")
	_material.set_shader_parameter("height_tex", _terrain.height_tex)
	_material.set_shader_parameter("ripple_tex", _ripple_tex)
	_material.set_shader_parameter("u_half", _terrain.half_size)
	_material.render_priority = 1

	var mesh_instance := MeshInstance3D.new()
	mesh_instance.name = "Water"
	mesh_instance.mesh = _build_sheet()
	mesh_instance.material_override = _material
	mesh_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mesh_instance.custom_aabb = AABB(Vector3(-_terrain.half_size, -1.0, -_terrain.half_size), Vector3(_terrain.size, 2.0, _terrain.size))
	add_child(mesh_instance)

	Config.water_level_changed.connect(func(_value: float) -> void: update_lighting())
	Config.time_of_day_changed.connect(func(_name: String) -> void: update_lighting())
	update_lighting()


# Only the cells that can flood: a full-arena sheet with discard disables early-z for every ground pixel.
func _build_sheet() -> ArrayMesh:
	var half := _terrain.half_size
	var cell := _terrain.size / CELLS
	var vertex_at := {}
	var positions := PackedVector3Array()
	var indices := PackedInt32Array()
	for iz in CELLS:
		for ix in CELLS:
			var min_h := INF
			for dz in 2:
				for dx in 2:
					min_h = minf(min_h, _terrain.height_at(-half + (ix + dx) * cell, -half + (iz + dz) * cell))
			if min_h > MAX_FLOOD_HEIGHT:
				continue
			var ids: Array[int] = []
			for corner in [Vector2i(ix, iz), Vector2i(ix + 1, iz), Vector2i(ix, iz + 1), Vector2i(ix + 1, iz + 1)]:
				if not vertex_at.has(corner):
					vertex_at[corner] = positions.size()
					positions.append(Vector3(-half + corner.x * cell, 0.0, -half + corner.y * cell))
				ids.append(vertex_at[corner])
			indices.append_array(PackedInt32Array([ids[0], ids[1], ids[2], ids[1], ids[3], ids[2]]))
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = positions
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


func spawn_ripple(x: float, z: float, time: float, strength: float) -> void:
	if time - _last_ripple_time < 0.055:
		return
	_last_ripple_time = time
	_ripple_image.set_pixel(_ripple_index, 0, Color(x, z, time, clampf(strength, 0.2, 1.2)))
	_ripple_tex.update(_ripple_image)
	_ripple_index = (_ripple_index + 1) % MAX_RIPPLES


func update_lighting() -> void:
	_material.set_shader_parameter("u_water_level", Config.water_level)
	var p := Config.preset()
	var sun_dir := Stage.sun_direction(p)
	var sun_eval: Dictionary = SkyEval.evaluate(sun_dir, sun_dir, p)
	var up_eval: Dictionary = SkyEval.evaluate(Vector3.UP, sun_dir, p)
	_material.set_shader_parameter("u_sun_irr", sun_eval.trans * 3.0)
	_material.set_shader_parameter("u_sky_up", up_eval.trans)
