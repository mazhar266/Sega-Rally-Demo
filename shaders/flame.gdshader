shader_type spatial;
render_mode blend_add, unshaded, depth_draw_never, cull_disabled, skip_vertex_transform;

// Turbo backfire: a camera-facing additive flame sprite at the exhaust tip.

uniform sampler2D flame_tex : filter_linear, repeat_disable;
uniform vec3 u_tint = vec3(5.0, 2.2, 0.5);
uniform float u_size = 0.3;
uniform float u_alpha = 0.0;

void vertex() {
	vec4 view_center = VIEW_MATRIX * vec4(MODEL_MATRIX[3].xyz, 1.0);
	VERTEX = view_center.xyz + vec3(VERTEX.xy * u_size, 0.0);
	NORMAL = vec3(0.0, 0.0, 1.0);
	POSITION = PROJECTION_MATRIX * vec4(VERTEX, 1.0);
}

void fragment() {
	vec4 texel = texture(flame_tex, UV);
	ALBEDO = u_tint * texel.rgb;
	ALPHA = texel.a * u_alpha;
}
