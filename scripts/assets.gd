class_name Assets
extends Object
## Helpers for the files the exporter wrote: glTF meshes, instance rows, textures.

const TEXTURES := "res://assets/textures/"
const MESHES := "res://assets/meshes/"


static func texture(name: String) -> Texture2D:
	return load(TEXTURES + name)


## The single mesh inside an exported glTF file.
static func mesh(file: String) -> Mesh:
	var packed: PackedScene = load(MESHES + file + ".glb")
	var root := packed.instantiate()
	var found := _first_mesh(root)
	root.queue_free()
	return found


static func _first_mesh(node: Node) -> Mesh:
	if node is MeshInstance3D:
		return (node as MeshInstance3D).mesh
	for child in node.get_children():
		var found := _first_mesh(child)
		if found:
			return found
	return null


## Instance rows of a set (16 float32 each: X axis, Y axis, Z axis, origin, linear RGB, padding),
## converted to what MultiMesh.buffer expects: three rows of basis + origin, then RGBA colour.
static func instance_buffer(name: String, count: int, colored: bool) -> PackedFloat32Array:
	var rows := FileAccess.get_file_as_bytes("res://assets/instances/%s.bin" % name).to_float32_array()
	var stride := 16 if colored else 12
	var out := PackedFloat32Array()
	out.resize(count * stride)
	for i in count:
		var s := i * 16
		var d := i * stride
		out[d] = rows[s]
		out[d + 1] = rows[s + 3]
		out[d + 2] = rows[s + 6]
		out[d + 3] = rows[s + 9]
		out[d + 4] = rows[s + 1]
		out[d + 5] = rows[s + 4]
		out[d + 6] = rows[s + 7]
		out[d + 7] = rows[s + 10]
		out[d + 8] = rows[s + 2]
		out[d + 9] = rows[s + 5]
		out[d + 10] = rows[s + 8]
		out[d + 11] = rows[s + 11]
		if colored:
			out[d + 12] = rows[s + 12]
			out[d + 13] = rows[s + 13]
			out[d + 14] = rows[s + 14]
			out[d + 15] = 1.0
	return out
