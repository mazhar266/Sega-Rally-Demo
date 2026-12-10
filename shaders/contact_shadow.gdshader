shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, unshaded, skip_vertex_transform;

// Soft contact shadow that grounds the car: a dark blob with a soft edge, lifted off the ground.

uniform sampler2D shadow_tex : filter_linear_mipmap, repeat_disable;
uniform float u_opacity = 0.6;

void vertex() {
	vec4 view_pos = MODELVIEW_MATRIX * vec4(VERTEX, 1.0);
	view_pos.z += 0.03;
	VERTEX = view_pos.xyz;
	NORMAL = normalize((MODELVIEW_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	ALBEDO = vec3(0.0);
	ALPHA = texture(shadow_tex, UV).a * u_opacity;
}
