shader_type canvas_item;

// One direction of a bloom level's blur: a Gaussian with a sigma of `u_radius` texels, cut off at
// that radius and normalised (three.js UnrealBloomPass getSeperableBlurMaterial).

uniform sampler2D source_tex : filter_linear, repeat_disable;
uniform vec2 u_texel = vec2(0.004, 0.004); // 1 / size of this level's target
uniform vec2 u_direction = vec2(1.0, 0.0);
uniform int u_radius = 3;

void fragment() {
	float inv_radius = 1.0 / float(u_radius);
	float weight_sum = 0.39894 * inv_radius;
	vec3 sum = texture(source_tex, UV).rgb * weight_sum;
	for (int i = 1; i < 11; i++) {
		if (i >= u_radius) {
			break;
		}
		float x = float(i);
		float weight = 0.39894 * exp(-0.5 * x * x / float(u_radius * u_radius)) * inv_radius;
		vec2 offset = u_direction * u_texel * x;
		sum += (texture(source_tex, UV + offset).rgb + texture(source_tex, UV - offset).rgb) * weight;
		weight_sum += 2.0 * weight;
	}
	COLOR = vec4(sum / weight_sum, 1.0);
}
