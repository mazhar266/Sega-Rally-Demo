class_name GrassField
extends Node3D
## The grass around the car: three concentric rings of blade tufts that follow it, dense and fine up
## close and sparser and coarser further out, each fading into the next. The rings are MultiMeshes of
## cells with identity transforms and no per-frame work on the CPU: shaders/grass_blade.gdshader
## derives every blade from its cell's world index, so the grass stands still in the world while the
## rings move under it. The rings only move in whole cells, which is what keeps those indices.

const BLADES := 8   # per cell: with the cell's area, this is the density
## inner / outer: metres from the car where a ring has faded in / has faded out by
const RINGS := [
	{"inner": 0.0, "outer": 14.0, "cell": 0.135, "segments": 3, "width": 0.016, "height": 0.23},
	{"inner": 12.0, "outer": 29.0, "cell": 0.25, "segments": 2, "width": 0.032, "height": 0.26},
	{"inner": 27.0, "outer": 50.0, "cell": 0.46, "segments": 2, "width": 0.075, "height": 0.3},
]
const FADE := 3.0   # m: width of the band a ring fades in or out over
const MASK := 256   # texels over the arena: where the obstacles keep the grass down

var _terrain: TerrainSystem
var _obstacle_tex: ImageTexture
var _nodes: Array[MultiMeshInstance3D] = []
var _materials: Array[ShaderMaterial] = []


func _init(terrain: TerrainSystem) -> void:
	_terrain = terrain


func _ready() -> void:
	for i in RINGS.size():
		var ring: Dictionary = RINGS[i]
		var node := MultiMeshInstance3D.new()
		node.name = "Grass" + ["Near", "Mid", "Far"][i]
		node.multimesh = _multi_mesh(ring)
		node.material_override = _material(ring)
		node.custom_aabb = AABB(Vector3(-ring.outer, -40.0, -ring.outer), Vector3(ring.outer * 2.0, 120.0, ring.outer * 2.0))
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(node)
		_nodes.append(node)
	Config.time_of_day_changed.connect(func(_name: String) -> void: _refresh_env())
	Config.water_level_changed.connect(func(value: float) -> void: set_water_level(value))
	apply_budget()


## Nothing grows out of the rocks, the palm trunks and the rally furniture: one texture with a soft
## hole per obstacle, in the terrain maps' coordinates. Call it before the node enters the tree.
func set_obstacles(xs: PackedFloat32Array, zs: PackedFloat32Array, radii: PackedFloat32Array) -> void:
	var half: float = _terrain.half_size
	var image := Image.create(MASK, MASK, false, Image.FORMAT_R8)
	image.fill(Color.WHITE)
	for i in xs.size():
		var bare := radii[i] * 0.75
		var reach := bare + 0.3
		var x0 := maxi(int(floor((xs[i] - reach + half) / (2.0 * half) * MASK)), 0)
		var x1 := mini(int(ceil((xs[i] + reach + half) / (2.0 * half) * MASK)), MASK - 1)
		var y0 := maxi(int(floor((zs[i] - reach + half) / (2.0 * half) * MASK)), 0)
		var y1 := mini(int(ceil((zs[i] + reach + half) / (2.0 * half) * MASK)), MASK - 1)
		for y in range(y0, y1 + 1):
			for x in range(x0, x1 + 1):
				var dist := Vector2((x + 0.5) / MASK * 2.0 * half - half - xs[i], (y + 0.5) / MASK * 2.0 * half - half - zs[i]).length()
				var shade := clampf((dist - bare) / (reach - bare), 0.0, 1.0)
				image.set_pixel(x, y, Color(minf(image.get_pixel(x, y).r, shade), 0.0, 0.0))
	_obstacle_tex = ImageTexture.create_from_image(image)


## One tuft per grid cell of the ring's annulus; the instance origins are the cells' corners.
func _multi_mesh(ring: Dictionary) -> MultiMesh:
	var cell: float = ring.cell
	var reach := int(ceil(ring.outer / cell)) + 1
	var buffer := PackedFloat32Array()
	var stride := 12   # per instance: three rows of basis and origin
	buffer.resize((reach * 2 + 1) * (reach * 2 + 1) * stride)
	var count := 0
	for j in range(-reach, reach + 1):
		for i in range(-reach, reach + 1):
			var from_centre := Vector2(i + 0.5, j + 0.5).length() * cell
			if from_centre < ring.inner - cell * 1.5 or from_centre > ring.outer + cell * 0.71:
				continue
			var at := count * stride
			buffer[at] = 1.0
			buffer[at + 3] = i * cell
			buffer[at + 5] = 1.0
			buffer[at + 10] = 1.0
			buffer[at + 11] = j * cell
			count += 1
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = _tuft_mesh(ring.segments)
	mm.instance_count = count
	mm.buffer = buffer.slice(0, count * stride)
	return mm


## The blades of one tuft, each a tapered strip: x is the side (-1, 1; 0 at the point), y runs 0 to 1
## up the blade, z is the blade's number in the tuft.
static func _tuft_mesh(segments: int) -> ArrayMesh:
	var positions := PackedVector3Array()
	var indices := PackedInt32Array()
	for blade in BLADES:
		var first := positions.size()
		for row in segments:
			var t := float(row) / float(segments)
			positions.append(Vector3(-1.0, t, float(blade)))
			positions.append(Vector3(1.0, t, float(blade)))
		positions.append(Vector3(0.0, 1.0, float(blade)))
		for row in segments - 1:
			var a := first + row * 2
			indices.append_array(PackedInt32Array([a, a + 1, a + 3, a, a + 3, a + 2]))
		var last := first + (segments - 1) * 2
		indices.append_array(PackedInt32Array([last, last + 1, last + 2]))
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = positions
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


func _material(ring: Dictionary) -> ShaderMaterial:
	var mat := ShaderMaterial.new()
	mat.shader = load("res://shaders/grass_blade.gdshader")
	mat.set_shader_parameter("height_tex", _terrain.height_tex)
	mat.set_shader_parameter("surface_tex", _terrain.surface_tex)
	mat.set_shader_parameter("track_tex", _terrain.marks_view.get_texture())
	mat.set_shader_parameter("u_half", _terrain.half_size)
	mat.set_shader_parameter("obstacle_tex", _obstacle_tex)
	mat.set_shader_parameter("u_cell", ring.cell)
	mat.set_shader_parameter("u_inner", ring.inner - FADE)
	mat.set_shader_parameter("u_outer", ring.outer)
	mat.set_shader_parameter("u_width", ring.width)
	mat.set_shader_parameter("u_height", ring.height)
	mat.set_shader_parameter("u_water_level", Config.water_level)
	mat.set_shader_parameter("u_env", Config.preset().env_intensity)
	_materials.append(mat)
	return mat


func _refresh_env() -> void:
	for mat in _materials:
		mat.set_shader_parameter("u_env", Config.preset().env_intensity)


func set_water_level(level: float) -> void:
	for mat in _materials:
		mat.set_shader_parameter("u_water_level", level)


## `grass` is the quality preset's share of the blades. The far ring only carries its weight when
## enough of its blades stand.
func apply_budget(grass := -1.0) -> void:
	if grass < 0.0:
		grass = Config.quality_preset().grass
	for i in RINGS.size():
		_materials[i].set_shader_parameter("u_density", grass)
		_nodes[i].visible = i < 2 or grass >= 0.5


## The rings follow the car, each snapped to its own cells; the car's heading tells the blades where
## its footprint is.
func update(car_pos: Vector3, car_basis: Basis) -> void:
	for i in RINGS.size():
		var cell: float = RINGS[i].cell
		_nodes[i].position = Vector3(floorf(car_pos.x / cell) * cell, 0.0, floorf(car_pos.z / cell) * cell)
	for mat in _materials:
		mat.set_shader_parameter("u_car_forward", car_basis.z)
		mat.set_shader_parameter("u_car_right", car_basis.x)
