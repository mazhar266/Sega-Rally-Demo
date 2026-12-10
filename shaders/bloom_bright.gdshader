shader_type canvas_item;

// Bright pass of the bloom (three.js LuminosityHighPassShader): the frame's colours scaled by how
// far their luminosity is above the threshold.

uniform sampler2D source_tex : filter_linear, repeat_disable;
uniform float u_threshold = 2.2;
uniform float u_smooth_width = 0.01;

void fragment() {
	vec4 texel = texture(source_tex, UV);
	float luma = dot(texel.rgb, vec3(0.299, 0.587, 0.114));
	COLOR = vec4(texel.rgb * smoothstep(u_threshold, u_threshold + u_smooth_width, luma), 1.0);
}
