extends Node
## Loads every script and shader and reports the ones that fail to compile. A scene rather than a
## --script run so that the project autoloads exist while the scripts compile.
##   godot --headless --path godot res://debug/check.tscn

func _ready() -> void:
	var failed := 0
	var checked := 0
	for folder in ["res://scripts", "res://debug"]:
		for file in DirAccess.get_files_at(folder):
			if not file.ends_with(".gd"):
				continue
			checked += 1
			var script: GDScript = load(folder + "/" + file)
			if script == null or not script.can_instantiate():
				failed += 1
				printerr("[check] FAIL ", folder, "/", file)
	for file in DirAccess.get_files_at("res://shaders"):
		if not file.ends_with(".gdshader"):
			continue
		checked += 1
		var shader: Shader = load("res://shaders/" + file)
		if shader == null or not shader.get_rid().is_valid():
			failed += 1
			printerr("[check] FAIL shaders/", file)
	if OS.get_cmdline_user_args().has("dump"):
		_dump_materials()
	print("[check] %d files, %d failed" % [checked, failed])
	get_tree().quit(1 if failed > 0 else 0)


## Lists every mesh surface of the imported GLBs with the name of its imported material.
func _dump_materials() -> void:
	for file in DirAccess.get_files_at(Assets.MESHES):
		if not file.ends_with(".glb"):
			continue
		var root: Node = (load(Assets.MESHES + file) as PackedScene).instantiate()
		_dump_node(file.get_basename(), root, "")
		root.free()


func _dump_node(file: String, node: Node, path: String) -> void:
	if node is MeshInstance3D:
		var mesh: Mesh = (node as MeshInstance3D).mesh
		for surface in mesh.get_surface_count():
			var material: Material = mesh.surface_get_material(surface)
			var info := "<none>"
			if material is BaseMaterial3D:
				var base := material as BaseMaterial3D
				info = "%s name='%s' albedo=%s tex=%s vertex_color=%s transparency=%d cull=%d" % [
					base.get_class(), base.resource_name, base.albedo_color, base.albedo_texture != null,
					base.vertex_color_use_as_albedo, base.transparency, base.cull_mode]
			print("[dump] %s %s%s surface %d: %s" % [file, path, node.name, surface, info])
	for child in node.get_children():
		_dump_node(file, child, path + node.name + "/")
