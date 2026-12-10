shader_type spatial;
render_mode cull_front, skip_vertex_transform, ambient_light_disabled;

// The inside of a shell drawn with a single-sided mesh: the car's interior is the body hull seen
// from within, so its back faces have to survive instead of its front ones.

#include "res://shaders/surface_pbr.gdshaderinc"
