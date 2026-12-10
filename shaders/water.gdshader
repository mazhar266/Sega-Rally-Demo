shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, unshaded;

// Puddles and splash crossings (port of the water ShaderMaterial in src/water.js): reflections come
// straight from the analytic sky, with wind ripples, capillary waves and interactive wheel rings.

#include "res://shaders/world_light.gdshaderinc"

uniform float u_half = 68.0;
uniform float u_water_level = -0.26;
uniform sampler2D height_tex : filter_linear, repeat_disable;
uniform sampler2D ripple_tex : filter_nearest, repeat_disable; // 16 x 1 floats: x, z, birth time, strength
uniform vec3 u_sun_irr = vec3(1.0);
uniform vec3 u_sky_up = vec3(0.6, 0.7, 0.8);

float w_hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453123);
}

float w_noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(w_hash(i), w_hash(i + vec2(1.0, 0.0)), f.x), mix(w_hash(i + vec2(0.0, 1.0)), w_hash(i + vec2(1.0, 1.0)), f.x), f.y);
}

void vertex() {
	VERTEX.y = u_water_level;
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 p = v_world_pos.xz;
	vec2 t_uv = (p + u_half) / (2.0 * u_half);
	float th = texture(height_tex, t_uv).r;
	float depth = u_water_level - th;
	if (depth < 0.0) {
		discard;
	}

	vec3 camera_pos = CAMERA_POSITION_WORLD;
	vec3 v = normalize(camera_pos - v_world_pos);

	// Surface slope: drifting wind ripples, capillary waves and interactive wheel rings
	vec2 g = vec2(0.0);
	g += (vec2(w_noise(p * 2.3 + u_time * vec2(0.21, 0.13)), w_noise(p * 2.3 + 5.0 + u_time * vec2(-0.11, 0.19))) - 0.5) * 0.05;
	g += (vec2(w_noise(p * 7.0 - u_time * vec2(0.3, 0.17)), w_noise(p * 7.0 + 9.0 + u_time * vec2(0.12, -0.25))) - 0.5) * 0.025;
	g += vec2(cos(p.x * 19.0 + p.y * 7.0 + u_time * 3.1), cos(p.y * 17.0 - p.x * 5.0 + u_time * 2.7)) * 0.006;
	float foam = 0.0;
	for (int i = 0; i < 16; i++) {
		vec4 r = texelFetch(ripple_tex, ivec2(i, 0), 0);
		float age = u_time - r.z;
		if (age > 0.0 && age < 3.2 && r.w > 0.01) {
			vec2 d = p - r.xy;
			float dist = length(d);
			float front = age * 4.4;
			float ring_env = exp(-abs(dist - front) * 1.25) * exp(-age * 1.15);
			float wave = cos((dist - front) * 14.0) * ring_env * r.w;
			vec2 dir = dist > 0.001 ? d / dist : vec2(0.0);
			g += dir * wave * 0.22;
			foam += ring_env * r.w * (1.0 - smoothstep(0.0, 0.7, age)) * 0.9;
		}
	}
	vec3 n = normalize(vec3(-g.x, 1.0, -g.y));
	float ndv = max(dot(n, v), 0.0);
	float f = 0.02 + 0.98 * pow(1.0 - ndv, 5.0);

	// Reflections come straight from the analytic sky: horizon glow, clouds' haze and the sun streak
	vec3 refl_dir = reflect(-v, n);
	refl_dir.y = max(refl_dir.y, 0.01);
	vec3 refl = skyRadiance(refl_dir);
	vec3 sun_ref = skySunDisc(refl_dir) * 0.6;

	vec3 h = normalize(u_sun_dir + v);
	float ndh = max(dot(n, h), 0.0);
	float spec = pow(ndh, 380.0) * 6.0 + pow(ndh, 40.0) * 0.08;

	float depth_f = smoothstep(0.0, 0.35, depth);
	vec3 body = mix(vec3(0.17, 0.13, 0.08), vec3(0.05, 0.04, 0.025), depth_f);
	vec3 irradiance = u_sky_up * 1.1 + u_sun_irr * max(u_sun_dir.y, 0.0);
	vec3 body_lit = body * irradiance;

	vec3 col = mix(body_lit, refl * 0.92 + sun_ref, f);
	col += u_sun_irr * spec;

	// Scum line at the shore + foam from wheel wakes
	float shore_foam = (1.0 - smoothstep(0.0, 0.035, depth)) * 0.35;
	foam = clamp(foam + shore_foam, 0.0, 1.0);
	col = mix(col, vec3(0.5, 0.46, 0.38) * irradiance * 1.3, foam);

	float alpha = smoothstep(0.0, 0.04, depth) * clamp(0.5 + depth_f * 0.3 + f * 0.3 + foam * 0.3, 0.0, 0.96);
	ALBEDO = col;
	ALPHA = clamp(alpha, 0.0, 0.96);
	FOG = world_fog(false, v_world_pos, camera_pos);
}
