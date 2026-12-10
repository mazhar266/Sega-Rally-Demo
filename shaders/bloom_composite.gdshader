shader_type canvas_item;

// Sum of the bloom's five blurred levels (three.js UnrealBloomPass getCompositeMaterial): the level
// weights are blended toward 1.2 - weight with the bloom radius, so every level counts about equally.
// three.js then blends this sum over the frame with (source alpha, one) blending, and the sum's alpha
// is the bloom strength times the total level weight: the frame receives strength^2 x 3 x this sum.

uniform sampler2D mip_tex_1 : filter_linear, repeat_disable;
uniform sampler2D mip_tex_2 : filter_linear, repeat_disable;
uniform sampler2D mip_tex_3 : filter_linear, repeat_disable;
uniform sampler2D mip_tex_4 : filter_linear, repeat_disable;
uniform sampler2D mip_tex_5 : filter_linear, repeat_disable;
uniform float u_strength = 1.0;
uniform float u_radius = 0.55;

float level_weight(float factor) {
	return mix(factor, 1.2 - factor, u_radius);
}

void fragment() {
	vec3 bloom = level_weight(1.0) * texture(mip_tex_1, UV).rgb;
	bloom += level_weight(0.8) * texture(mip_tex_2, UV).rgb;
	bloom += level_weight(0.6) * texture(mip_tex_3, UV).rgb;
	bloom += level_weight(0.4) * texture(mip_tex_4, UV).rgb;
	bloom += level_weight(0.2) * texture(mip_tex_5, UV).rgb;
	float gain = u_strength * (u_strength * (level_weight(1.0) + level_weight(0.8) + level_weight(0.6) + level_weight(0.4) + level_weight(0.2)));
	COLOR = vec4(gain * bloom, 1.0);
}
