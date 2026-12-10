extends SceneTree
## Diagnostic: opens every exported GLB with the runtime glTF reader and prints the result.
##   godot --headless --path <project> -s res://debug/gltf_check.gd

var _materials := {}


func _init() -> void:
	var dir := DirAccess.open("res://assets/meshes")
	var failed := 0
	for file in dir.get_files():
		if not file.ends_with(".glb"):
			continue
		var doc := GLTFDocument.new()
		var state := GLTFState.new()
		var err := doc.append_from_file("res://assets/meshes/" + file, state)
		if err != OK:
			failed += 1
		print("%-20s %s" % [file, error_string(err)])
	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	if doc.append_from_file("res://assets/meshes/car.glb", state) == OK:
		_count(doc.generate_scene(state))
		print("car scene: distinct material names (%d): %s" % [_materials.size(), _materials.keys()])
	quit(failed)


func _count(node: Node) -> void:
	if node is MeshInstance3D:
		var mesh: Mesh = (node as MeshInstance3D).mesh
		for i in mesh.get_surface_count():
			var mat: Material = mesh.surface_get_material(i)
			_materials[mat.resource_name if mat else "<none>"] = true
	for child in node.get_children():
		_count(child)
