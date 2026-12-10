class_name TerrainSystem
extends Node3D
## Deformable rally terrain (port of TerrainSystem in src/terrain.js). The grid is a static mesh whose
## vertex shader displaces by a live height texture, so carving a rut only costs a texture update, and
## tyre marks accumulate on the GPU in a viewport that is never cleared.

const RUT_DEPTH := 0.27
const BERM_HEIGHT := 0.11
const MARK_WET := Color(0.0194, 0.0075, 0.0031)   # linear RGB, as the web version's mark colours
const MARK_DRY := Color(0.0545, 0.0212, 0.0070)
const MARK_SKID := Color(0.0097, 0.0048, 0.0021)

var size := Config.TERRAIN_SIZE
var res := Config.TERRAIN_RES
var half_size := 0.0
var cell_size := 0.0

var base_heights := PackedFloat32Array()
var rut_offsets := PackedFloat32Array()
var mud_weight := PackedFloat32Array()
var grass_weight := PackedFloat32Array()
var water_level := Config.water_level

var _height_data := PackedFloat32Array()
var _surface_data := PackedByteArray()
var _height_image: Image
var _surface_image: Image
var height_tex: ImageTexture   # live height field, shared with water and spray
var surface_tex: ImageTexture
var _material: ShaderMaterial
var _dirty := false
var _clear_frames := 0

var marks_view: SubViewport
var _marks: MarkLayer



## Tyre tread quads in mark-texture pixels (u = world x, v = world z).
class MarkLayer extends Node2D:
	var _points := PackedVector2Array()
	var _colors := PackedColorArray()
	var pixels := 2048

	func push_rect(cu: float, cv: float, ox: float, oy: float, hw: float, hh: float, rot_cos: float, rot_sin: float, color: Color) -> void:
		for i in 4:
			var cx := hw if (i == 1 or i == 2) else -hw
			var cy := hh if i >= 2 else -hh
			var x := ox + cx
			var y := oy + cy
			_points.append(Vector2(cu + x * rot_cos - y * rot_sin, cv + x * rot_sin + y * rot_cos) * pixels)
			_colors.append(color)

	func flush() -> void:
		if _points.is_empty():
			return
		queue_redraw()

	func clear() -> void:
		_points.clear()
		_colors.clear()

	func _draw() -> void:
		# One quad at a time: the list is a batch of separate rectangles
		var quads := _points.size() / 4
		for q in quads:
			draw_polygon(_points.slice(q * 4, q * 4 + 4), _colors.slice(q * 4, q * 4 + 4))
		_points.clear()
		_colors.clear()


func _ready() -> void:
	half_size = size * 0.5
	cell_size = size / (res - 1)
	var count := res * res
	var planes := FileAccess.get_file_as_bytes("res://assets/data/terrain_base.bin").to_float32_array()
	base_heights = planes.slice(0, count)
	mud_weight = planes.slice(count, count * 2)
	grass_weight = planes.slice(count * 2, count * 3)
	rut_offsets.resize(count)
	_height_data = base_heights.duplicate()

	_surface_data.resize(count * 4)
	for i in count:
		_surface_data[i * 4] = int(round(mud_weight[i] * 255.0))
		_surface_data[i * 4 + 1] = int(round(grass_weight[i] * 255.0))
		_surface_data[i * 4 + 2] = int(round(planes[count * 3 + i] * 255.0))

	_height_image = Image.create_from_data(res, res, false, Image.FORMAT_RF, _height_data.to_byte_array())
	_surface_image = Image.create_from_data(res, res, false, Image.FORMAT_RGBA8, _surface_data)
	height_tex = ImageTexture.create_from_image(_height_image)
	surface_tex = ImageTexture.create_from_image(_surface_image)

	_build_marks_layer()
	_build_mesh()
	Config.water_level_changed.connect(func(value: float) -> void: water_level = value)


func _build_marks_layer() -> void:
	marks_view = SubViewport.new()
	marks_view.name = "TyreMarks"
	marks_view.size = Vector2i(Config.TRACK_TEX_RES, Config.TRACK_TEX_RES)
	marks_view.disable_3d = true
	marks_view.transparent_bg = true
	marks_view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(marks_view)
	_marks = MarkLayer.new()
	_marks.pixels = Config.TRACK_TEX_RES
	marks_view.add_child(_marks)
	_clear_marks()


## The layer is never cleared, so marks stay as long as the stage: reset it by clearing for one frame.
func _clear_marks() -> void:
	_marks.clear()
	marks_view.render_target_clear_mode = SubViewport.CLEAR_MODE_ALWAYS
	_clear_frames = 2


func _build_mesh() -> void:
	var count := res * res
	var positions := PackedVector3Array()
	var uvs := PackedVector2Array()
	positions.resize(count)
	uvs.resize(count)
	for iz in res:
		for ix in res:
			var i := iz * res + ix
			positions[i] = Vector3(-half_size + ix * cell_size, 0.0, -half_size + iz * cell_size)
			uvs[i] = Vector2((ix + 0.5) / res, (iz + 0.5) / res)
	var indices := PackedInt32Array()
	indices.resize((res - 1) * (res - 1) * 6)
	var k := 0
	for iz in res - 1:
		for ix in res - 1:
			var a := iz * res + ix
			var b := a + 1
			var c := a + res
			var d := c + 1
			indices[k] = a
			indices[k + 1] = b
			indices[k + 2] = c
			indices[k + 3] = b
			indices[k + 4] = d
			indices[k + 5] = c
			k += 6
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = positions
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)

	_material = ShaderMaterial.new()
	_material.shader = preload("res://shaders/terrain.gdshader")
	_material.set_shader_parameter("height_tex", height_tex)
	_material.set_shader_parameter("surface_tex", surface_tex)
	_material.set_shader_parameter("track_tex", marks_view.get_texture())
	_material.set_shader_parameter("u_half", half_size)
	_material.set_shader_parameter("u_cell", cell_size)
	_material.set_shader_parameter("u_res", res)
	_material.set_shader_parameter("u_env", Config.preset().env_intensity)
	var textures := "res://assets/textures/"
	_material.set_shader_parameter("detail_albedo", load(textures + "ground_albedo.png"))
	_material.set_shader_parameter("detail_normal", load(textures + "ground_normal.png"))
	_material.set_shader_parameter("grass_albedo", load(textures + "grass_albedo.png"))
	_material.set_shader_parameter("grass_normal", load(textures + "grass_normal.png"))
	Config.time_of_day_changed.connect(func(_name: String) -> void: _material.set_shader_parameter("u_env", Config.preset().env_intensity))
	Config.water_level_changed.connect(func(value: float) -> void: _material.set_shader_parameter("u_water_level", value))

	var mesh_instance := MeshInstance3D.new()
	mesh_instance.name = "Terrain"
	mesh_instance.mesh = mesh
	mesh_instance.material_override = _material
	mesh_instance.custom_aabb = AABB(Vector3(-half_size, -3.0, -half_size), Vector3(size, 12.0, size))
	add_child(mesh_instance)


func _process(_delta: float) -> void:
	if _clear_frames > 0:
		_clear_frames -= 1
		if _clear_frames == 0:
			marks_view.render_target_clear_mode = SubViewport.CLEAR_MODE_NEVER


# --- Height and surface queries -------------------------------------------------------------------

# Defines the winding Sega Rally figure-S / loop track + the muddy shortcut through the middle
static func track_distance(x: float, z: float) -> float:
	var angle := atan2(z, x)
	var loop_r := 37.0 + 9.0 * sin(angle * 2.0 + 0.4) + 5.0 * cos(angle * 3.0 - 0.8)
	var dist_loop := absf(sqrt(x * x + z * z) - loop_r)
	var d_shortcut := absf(z - 0.35 * x + 6.0 * sin(x * 0.08))
	var in_arena := RallyMath.smoothstep(46.0, 36.0, sqrt(x * x + z * z))
	return minf(dist_loop, lerpf(99.0, d_shortcut, in_arena))


# Analytic height of the arena at any (x, z), as exported into terrain_base.bin; still needed for
# the hill ring that continues the arena outward.
static func analytic_height(x: float, z: float) -> float:
	var d_track := track_distance(x, z)
	var r := sqrt(x * x + z * z)
	var track_mask := 1.0 - RallyMath.smoothstep(4.5, 11.5, d_track)
	var macro_hills := (RallyMath.fbm(x * 0.025 + 3.1, z * 0.025 + 7.4, 4) - 0.5) * 3.6
	var medium_bumps := (RallyMath.fbm(x * 0.09 + 11.0, z * 0.09 + 2.0, 3) - 0.5) * 0.48
	var micro_wash := (RallyMath.fbm(x * 0.28, z * 0.28, 2) - 0.5) * 0.12
	var rim_bank := RallyMath.smoothstep(49.0, 68.0, r) * 6.8
	var h := macro_hills * (1.0 - track_mask * 0.65) + medium_bumps + micro_wash + rim_bank
	# Basins: East splash crossing, West bog, small puddle on the North straight
	var b1 := sqrt((x - 29.0) * (x - 29.0) + (z + 14.0) * (z + 14.0))
	var b2 := sqrt((x + 20.0) * (x + 20.0) + (z - 12.0) * (z - 12.0))
	var b3 := sqrt((x - 2.0) * (x - 2.0) + (z + 35.0) * (z + 35.0))
	h -= (1.0 - RallyMath.smoothstep(5.5, 14.5, b1)) * 0.95
	h -= (1.0 - RallyMath.smoothstep(6.0, 15.5, b2)) * 0.88
	h -= (1.0 - RallyMath.smoothstep(3.5, 9.5, b3)) * 0.72
	h += (1.0 - track_mask) * 0.35
	return h


# Jungle hills that seal the arena edge, then take over from the grid beyond it
static func hill_height_at(x: float, z: float) -> float:
	var r := sqrt(x * x + z * z)
	var edge_blend := RallyMath.smoothstep(Config.TERRAIN_SIZE * 0.5 - 2.0, Config.TERRAIN_SIZE * 0.5 + 18.0, r)
	var ridge := RallyMath.fbm(x * 0.015 + 1.7, z * 0.015 + 9.2, 3) * 30.0 + 4.0 + sin(atan2(z, x) * 5.0) * 3.0
	return lerpf(analytic_height(x, z), ridge, edge_blend)


func _outside(x: float, z: float) -> bool:
	return x < -half_size or x > half_size or z < -half_size or z > half_size


# Live height anywhere (bilinear on the deformed grid, the hill ring beyond the arena)
func height_at(x: float, z: float) -> float:
	if _outside(x, z):
		return hill_height_at(x, z)
	var u := clampf((x + half_size) / size, 0.0, 1.0) * (res - 1)
	var v := clampf((z + half_size) / size, 0.0, 1.0) * (res - 1)
	var ix := mini(int(u), res - 2)
	var iz := mini(int(v), res - 2)
	var fx := u - ix
	var fz := v - iz
	var i00 := iz * res + ix
	return lerpf(
		lerpf(_height_data[i00], _height_data[i00 + 1], fx),
		lerpf(_height_data[i00 + res], _height_data[i00 + res + 1], fx), fz)


# Bilinear height + surface sampling at any world (x, z): { height, mud, grass, water_depth }
func sample_at(x: float, z: float) -> Dictionary:
	var u := clampf((x + half_size) / size, 0.0, 1.0) * (res - 1)
	var v := clampf((z + half_size) / size, 0.0, 1.0) * (res - 1)
	var ix := mini(int(u), res - 2)
	var iz := mini(int(v), res - 2)
	var fx := u - ix
	var fz := v - iz
	var i00 := iz * res + ix
	var height := lerpf(
		lerpf(_height_data[i00], _height_data[i00 + 1], fx),
		lerpf(_height_data[i00 + res], _height_data[i00 + res + 1], fx), fz)
	if _outside(x, z):
		height = hill_height_at(x, z)
	return {
		"height": height,
		"mud": lerpf(lerpf(mud_weight[i00], mud_weight[i00 + 1], fx), lerpf(mud_weight[i00 + res], mud_weight[i00 + res + 1], fx), fz),
		"grass": lerpf(lerpf(grass_weight[i00], grass_weight[i00 + 1], fx), lerpf(grass_weight[i00 + res], grass_weight[i00 + res + 1], fx), fz),
		"water_depth": maxf(0.0, water_level - height)
	}


# --- Deformation and tyre marks -------------------------------------------------------------------

# Carve 3D wheel ruts + side mud berms and stamp tyre tread onto the mark layer
func apply_wheel_interaction(wx: float, wz: float, prev_wx: float, prev_wz: float, wheel_yaw: float, slip_amount: float, _speed: float, is_spinning: bool) -> void:
	var softness := Config.mud_softness
	var sample := sample_at(wx, wz)

	# Softness varies by terrain: deepest in mud/water, shallower in dry dirt/grass
	var surface_deform: float = (0.35 + sample.mud * 0.95 - sample.grass * 0.15) * softness
	var move_dist := sqrt((wx - prev_wx) * (wx - prev_wx) + (wz - prev_wz) * (wz - prev_wz))
	var activity := clampf(move_dist * 1.4 + (0.08 if is_spinning else 0.0) + slip_amount * 0.12, 0.0, 0.35)

	if activity > 0.002 and surface_deform > 0.02:
		var cx := ((wx + half_size) / size) * (res - 1)
		var cz := ((wz + half_size) / size) * (res - 1)
		var min_x := maxi(1, int(floor(cx)) - 2)
		var max_x := mini(res - 2, int(ceil(cx)) + 2)
		var min_z := maxi(1, int(floor(cz)) - 2)
		var max_z := mini(res - 2, int(ceil(cz)) + 2)
		for iz in range(min_z, max_z + 1):
			var vz := -half_size + iz * cell_size
			for ix in range(min_x, max_x + 1):
				var vx := -half_size + ix * cell_size
				var dist := sqrt((vx - wx) * (vx - wx) + (vz - wz) * (vz - wz))
				var idx := iz * res + ix
				if dist < 0.42:
					# Compress mud downward under the tyre contact patch
					var falloff := 1.0 - dist / 0.42
					var push: float = activity * surface_deform * falloff * 0.095
					var next_rut := maxf(-RUT_DEPTH * softness, rut_offsets[idx] - push)
					if next_rut != rut_offsets[idx]:
						rut_offsets[idx] = next_rut
						_height_data[idx] = base_heights[idx] + next_rut
						_surface_data[idx * 4 + 3] = int(round(clampf(-next_rut / 0.22, 0.0, 1.0) * 255.0))
						_dirty = true
				elif dist < 0.92:
					# Push displaced mud slightly upward into side berms
					var berm_bell := sin(((dist - 0.42) / 0.5) * PI)
					var push_up: float = activity * surface_deform * berm_bell * 0.026
					var next_rut := minf(BERM_HEIGHT * softness, rut_offsets[idx] + push_up)
					if next_rut != rut_offsets[idx]:
						rut_offsets[idx] = next_rut
						_height_data[idx] = base_heights[idx] + next_rut
						_dirty = true

	# Stamp oriented tyre tread marks and mud smears into the GPU mark layer
	if move_dist > 0.04 or is_spinning:
		var px := 1.0 / float(_marks.pixels)
		var cu := (wx + half_size) / size
		var cv := (wz + half_size) / size
		var theta := -wheel_yaw
		var rot_cos := cos(theta)
		var rot_sin := sin(theta)
		var seg_len := maxf(5.0, move_dist * (float(_marks.pixels) / size) * 1.15) * px
		var alpha := clampf(0.26 + sample.mud * 0.45 + slip_amount * 0.45, 0.2, 0.92)
		var wet: bool = sample.mud > 0.38 or sample.water_depth > 0.0
		var color := MARK_WET if wet else MARK_DRY
		color.a = alpha if wet else alpha * 0.85
		_marks.push_rect(cu, cv, -1.9 * px, 0.0, 1.2 * px, seg_len * 0.5, rot_cos, rot_sin, color)
		_marks.push_rect(cu, cv, 1.9 * px, 0.0, 1.2 * px, seg_len * 0.5, rot_cos, rot_sin, color)
		if slip_amount > 0.35 or is_spinning:
			var skid := MARK_SKID
			skid.a = clampf(slip_amount * 0.55, 0.15, 0.7)
			_marks.push_rect(cu, cv, 0.0, 0.0, 3.6 * px, seg_len * 0.55, rot_cos, rot_sin, skid)


# Once per frame: upload the carved patch and hand this frame's tread quads to the GPU
func flush() -> void:
	_marks.flush()
	if not _dirty:
		return
	_dirty = false
	_height_image = Image.create_from_data(res, res, false, Image.FORMAT_RF, _height_data.to_byte_array())
	height_tex.update(_height_image)
	_surface_image = Image.create_from_data(res, res, false, Image.FORMAT_RGBA8, _surface_data)
	surface_tex.update(_surface_image)


func reset_deformation() -> void:
	rut_offsets.fill(0.0)
	_height_data = base_heights.duplicate()
	var count := res * res
	for i in count:
		_surface_data[i * 4 + 3] = 0
	_dirty = true
	flush()
	_clear_marks()
