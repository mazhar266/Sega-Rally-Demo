class_name ScenerySystem
extends Node3D
## Tropical rally stage (port of ScenerySystem in src/scenery.js). The palms, bushes, rocks and canopy
## were placed by the web code itself and exported as instance rows; this turns them into MultiMeshes,
## gives everything its material and spawns the rally furniture. The grass is the port's own sward
## (grass_field.gd), grown around the car instead of scattered once over the stage.

var obstacles_x := PackedFloat32Array()
var obstacles_z := PackedFloat32Array()
var obstacles_radius := PackedFloat32Array()

var _canopy_chunks: Array[MultiMesh] = []
var _grass: GrassField
var _materials_by_env: Array[ShaderMaterial] = []   # everything that scales with the time of day
var _car_speed := 0.0
var _terrain: TerrainSystem


func _init(terrain: TerrainSystem) -> void:
	_terrain = terrain


func _ready() -> void:
	for obstacle in Config.level.obstacles:
		obstacles_x.append(obstacle[0])
		obstacles_z.append(obstacle[1])
		obstacles_radius.append(obstacle[2])
	_build_horizon()
	_build_instances()
	_build_props()
	_grass = GrassField.new(_terrain)
	_grass.set_obstacles(obstacles_x, obstacles_z, obstacles_radius)
	add_child(_grass)
	apply_budget()
	Config.time_of_day_changed.connect(func(_name: String) -> void: _refresh_env())
	Config.quality_changed.connect(func(_name: String) -> void: apply_budget())


# --- Materials -------------------------------------------------------------------------------------

## Shader material for one exported glTF material, by the names in assets/data/materials.json.
## `backface` is for shells drawn from the inside (the car's interior).
static func surface_material(file: String, mat_name: String, backface := false) -> ShaderMaterial:
	var info: Dictionary = Config.materials[file][mat_name]
	var mat := ShaderMaterial.new()
	mat.shader = load("res://shaders/pbr_backface.gdshader" if backface else "res://shaders/pbr.gdshader")
	mat.set_shader_parameter("u_color", Color(info.color[0], info.color[1], info.color[2], info.alpha))
	mat.set_shader_parameter("u_metallic", info.metalness)
	mat.set_shader_parameter("u_roughness", info.roughness)
	mat.set_shader_parameter("u_use_map", info.map != null)
	if info.map != null:
		mat.set_shader_parameter("albedo_tex", Assets.texture(info.map))
	mat.set_shader_parameter("u_use_normal", info.normalMap != null)
	if info.normalMap != null:
		mat.set_shader_parameter("normal_tex", Assets.texture(info.normalMap))
		mat.set_shader_parameter("u_normal_scale", info.normalScale[0])
	mat.set_shader_parameter("u_use_vertex_color", info.vertexColors)
	mat.set_shader_parameter("u_emission", Vector3(info.emissive[0], info.emissive[1], info.emissive[2]) * info.emissiveIntensity)
	mat.set_shader_parameter("u_env", Config.preset().env_intensity)
	return mat


## Alpha-tested leaves (palm fronds, bushes), lit from both sides with backlighting.
static func foliage_material(file: String, mat_name: String, alpha_test: float, roughness: float, sway: float) -> ShaderMaterial:
	var info: Dictionary = Config.materials[file][mat_name]
	var mat := ShaderMaterial.new()
	mat.shader = load("res://shaders/foliage.gdshader")
	mat.set_shader_parameter("albedo_tex", Assets.texture(info.map))
	mat.set_shader_parameter("u_alpha_test", alpha_test)
	mat.set_shader_parameter("u_roughness", roughness)
	mat.set_shader_parameter("u_sway", sway)
	mat.set_shader_parameter("u_env", Config.preset().env_intensity)
	return mat


func _track_env(mat: ShaderMaterial) -> ShaderMaterial:
	_materials_by_env.append(mat)
	return mat


func _refresh_env() -> void:
	for mat in _materials_by_env:
		mat.set_shader_parameter("u_env", Config.preset().env_intensity)


# --- Horizon ---------------------------------------------------------------------------------------

func _build_horizon() -> void:
	# Jungle hills that seal the arena edge seamlessly, then a far mountain ring fading into the haze
	for ring in ["hills", "mountains"]:
		var mat := ShaderMaterial.new()
		mat.shader = load("res://shaders/horizon.gdshader")
		mat.set_shader_parameter("u_env", Config.preset().env_intensity)
		_track_env(mat)
		var mesh_instance := MeshInstance3D.new()
		mesh_instance.name = ring.capitalize()
		mesh_instance.mesh = Assets.mesh(ring)
		mesh_instance.material_override = mat
		mesh_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mesh_instance)


# --- Instanced vegetation --------------------------------------------------------------------------

func _multi_mesh(set: Dictionary, name: String, material: Material, shadows: bool) -> MultiMeshInstance3D:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = set.colors
	mm.mesh = Assets.mesh(set.mesh.get_file().get_basename())
	mm.instance_count = set.count
	mm.buffer = Assets.instance_buffer(name, set.count, set.colors)
	var node := MultiMeshInstance3D.new()
	node.name = name
	node.multimesh = mm
	node.material_override = material
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadows else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(node)
	return node


func _build_instances() -> void:
	for name in Config.level.instances:
		var set: Dictionary = Config.level.instances[name]
		var material: ShaderMaterial
		var shadows := false
		if name.begins_with("grass_"):
			continue   # the stage's blade cards: the sward in grass_field.gd grows here instead
		if name.begins_with("canopy_"):
			material = ShaderMaterial.new()
			material.shader = load("res://shaders/canopy.gdshader")
			_canopy_chunks.append(_multi_mesh(set, name, material, false).multimesh)
			continue
		match name:
			"palm_trunk":
				material = surface_material("palm_trunk", "trunk")
				shadows = true
			"palm_frond":
				material = foliage_material("palm_frond", "frond", 0.45, 0.72, 1.0)
			"palm_coconut":
				material = surface_material("palm_coconut", "coconut")
			"bush":
				material = foliage_material("bush", "bush", 0.5, 0.85, 0.0)
			"rock":
				material = surface_material("rock", "rock")
				shadows = true
		_multi_mesh(set, name, _track_env(material), shadows)


## grass is the share of blades that stand, canopy a fraction of the instances built for the stage
func apply_budget() -> void:
	var q := Config.quality_preset()
	_grass.apply_budget(q.grass)
	for chunk in _canopy_chunks:
		chunk.visible_instance_count = int(floor(chunk.instance_count * q.canopy))


# --- Rally furniture -------------------------------------------------------------------------------

func _build_props() -> void:
	var props: Dictionary = Config.level.props
	_add_prop("gantry", props.gantry)
	# The checkered line lies on the ground: nudge it toward the camera like the web version's polygon offset
	_add_prop("start_line", props.startLine, 0.03)
	_add_prop("barriers", props.barriers)
	for i in props.signs.size():
		_add_prop("sign_%d" % i, props.signs[i])
	for i in props.billboards.size():
		_add_prop("billboard_%d" % i, props.billboards[i])


func _add_prop(file: String, node: Dictionary, depth_bias := 0.0) -> void:
	var t: Array = node.t
	var q: Array = node.q
	var s: Array = node.s
	var basis := Basis(Quaternion(q[0], q[1], q[2], q[3])) * Basis.from_scale(Vector3(s[0], s[1], s[2]))
	var instance: Node3D = (load("res://assets/meshes/%s.glb" % file) as PackedScene).instantiate()
	instance.name = file
	instance.transform = Transform3D(basis, Vector3(t[0], t[1], t[2]))
	_rematerialize(instance, file, depth_bias)
	add_child(instance)


## Swap the imported glTF materials for the port's shaders, matched by material name.
func _rematerialize(node: Node, file: String, depth_bias := 0.0) -> void:
	if node is MeshInstance3D:
		var mesh_instance := node as MeshInstance3D
		var mesh := mesh_instance.mesh
		for surface in mesh.get_surface_count():
			var imported: Material = mesh.surface_get_material(surface)
			if imported == null:
				continue
			var mat := surface_material(file, imported.resource_name)
			# banners (gantry, billboards) are plain three.js materials in the web version: no world patch
			if imported.resource_name.begins_with("banner"):
				mat.set_shader_parameter("u_unpatched", true)
			if depth_bias > 0.0:
				mat.set_shader_parameter("u_depth_bias", depth_bias)
			mesh_instance.set_surface_override_material(surface, mat)
	for child in node.get_children():
		_rematerialize(child, file, depth_bias)


# --- Per frame -------------------------------------------------------------------------------------

func update(car_pos: Vector3, car_vel: Vector3, car_basis: Basis) -> void:
	RenderingServer.global_shader_parameter_set("u_car_pos", car_pos)
	_car_speed = lerpf(_car_speed, clampf(car_vel.length() / 10.0, 0.0, 1.0), 0.1)
	RenderingServer.global_shader_parameter_set("u_car_speed", _car_speed)
	_grass.update(car_pos, car_basis)
