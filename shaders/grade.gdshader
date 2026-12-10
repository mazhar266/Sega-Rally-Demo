shader_type canvas_item;

// Final grading pass (1:1 port of GradeShader in src/engine.js): bloom, lens droplets, sun glare and
// ghost flares, chromatic aberration, ACES, contrast / saturation / split toning, vignette, film grain.
// The scene viewport is linear HDR; this pass tone maps and writes sRGB itself.

uniform sampler2D scene_tex : filter_linear, repeat_disable;
uniform sampler2D bloom_tex : filter_linear, repeat_disable;
uniform sampler2D droplets_tex : filter_linear, repeat_enable;
uniform vec2 u_resolution = vec2(1440.0, 810.0);
uniform float u_exposure = 0.92;
uniform float u_time = 0.0;
uniform float u_speed = 0.0;
uniform float u_lens_wet = 0.0;
uniform float u_flare = 1.0;
uniform float u_saturation = 1.1;
uniform float u_contrast = 1.05;
uniform float u_split_tone = 0.7;
uniform vec3 u_tint = vec3(1.0);
uniform vec3 u_sun_screen = vec3(0.0, 0.0, 0.0); // xy: screen uv, z: on screen
uniform vec3 u_sun_color = vec3(1.0, 0.8, 0.6);

float hash12(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

// smoothstep without the "edge0 < edge1" requirement (the glare ghosts use reversed edges)
float sstep(float edge0, float edge1, float x) {
	float t = clamp((x - edge0) / (edge1 - edge0), 0.0, 1.0);
	return t * t * (3.0 - 2.0 * t);
}

const mat3 ACES_INPUT_MAT = mat3(vec3(0.59719, 0.07600, 0.02840), vec3(0.35458, 0.90834, 0.13383), vec3(0.04823, 0.01566, 0.83777));
const mat3 ACES_OUTPUT_MAT = mat3(vec3(1.60475, -0.10208, -0.00327), vec3(-0.53108, 1.10813, -0.07276), vec3(-0.07367, -0.00605, 1.07602));

vec3 aces_film(vec3 color) {
	color *= 1.0 / 0.6;
	color = ACES_INPUT_MAT * color;
	vec3 a = color * (color + 0.0245786) - 0.000090537;
	vec3 b = color * (0.983729 * color + 0.4329510) + 0.238081;
	color = a / b;
	color = ACES_OUTPUT_MAT * color;
	return clamp(color, vec3(0.0), vec3(1.0));
}

vec3 to_srgb(vec3 c) {
	return mix(1.055 * pow(max(c, vec3(0.0)), vec3(1.0 / 2.4)) - 0.055, 12.92 * c, step(c, vec3(0.0031308)));
}

void fragment() {
	vec2 uv = UV;
	float aspect = u_resolution.x / max(u_resolution.y, 1.0);
	vec2 centered = uv - 0.5;

	// Splash droplets crawling over the lens: each bead refracts the image like a tiny lens
	float drop_mask = 0.0;
	if (u_lens_wet > 0.001) {
		vec2 base = uv * vec2(aspect, 1.0);
		// the droplet map is a top-down canvas texture that three.js flipped on upload (v -> 1 - v)
		vec3 big = texture(droplets_tex, vec2(base.x * 2.2, -(base.y * 2.2 - u_time * 0.045))).xyz;
		vec3 mid = texture(droplets_tex, vec2(base.x * 4.6 + 0.37, -(base.y * 4.6 - u_time * 0.085))).xyz;
		vec3 fine = texture(droplets_tex, vec2(base.x * 9.5 + 0.71, -(base.y * 9.5 - u_time * 0.16))).xyz;
		vec2 distort = ((big.xy * 2.0 - 1.0) * big.z * 0.012 + (mid.xy * 2.0 - 1.0) * mid.z * 0.006 + (fine.xy * 2.0 - 1.0) * fine.z * 0.003) * u_lens_wet;
		uv = clamp(uv + distort, 0.001, 0.999);
		drop_mask = clamp(big.z + mid.z * 0.8 + fine.z * 0.5, 0.0, 1.5) * u_lens_wet * 0.6;
	}

	// Radial chromatic aberration, stronger with speed
	float r2 = dot(centered * vec2(aspect, 1.0), centered * vec2(aspect, 1.0));
	vec2 ca = centered * r2 * 0.0016 * (1.0 + u_speed * 0.8);
	vec3 color;
	// the bloom (scripts/bloom.gd) was added to the frame before this pass in the web version's composer
	color.r = texture(scene_tex, uv + ca).r + texture(bloom_tex, uv + ca).r;
	color.g = texture(scene_tex, uv).g + texture(bloom_tex, uv).g;
	color.b = texture(scene_tex, uv - ca).b + texture(bloom_tex, uv - ca).b;

	// Screen-space sun glare: the sun disc is the only thing brighter than ~10 in the HDR buffer (with
	// the bloom added, as in the web version's composer), so sampling luminance at its screen position
	// gives a depth-independent visibility test (and the flare fades naturally when clouds or geometry
	// cover the sun)
	if (u_sun_screen.z > 0.5 && u_flare > 0.001) {
		vec2 sun_uv = u_sun_screen.xy;
		float vis = 0.0;
		for (int i = -1; i <= 1; i++) {
			for (int j = -1; j <= 1; j++) {
				vec2 probe = sun_uv + vec2(float(i), float(j)) * 0.004;
				vec3 s = texture(scene_tex, probe).rgb + texture(bloom_tex, probe).rgb;
				vis += step(9.0, dot(s, vec3(0.2126, 0.7152, 0.0722)));
			}
		}
		vis /= 9.0;
		if (vis > 0.0) {
			vec2 dv = uv - sun_uv;
			dv.x *= aspect;
			float dist = length(dv);
			vec3 sun_col = u_sun_color * (u_flare * vis);
			float glow = exp(-dist * 4.5) * 0.1 + 0.002 / (dist * dist + 0.01);
			float streak = exp(-abs(dv.y) * 110.0) * exp(-abs(dv.x) * 2.4) * 0.16;
			color += sun_col * (glow + streak);
			// Ghosts mirrored through the lens centre
			vec2 axis = (vec2(0.5) - sun_uv) * vec2(aspect, 1.0);
			color += vec3(0.55, 0.75, 1.0) * sstep(0.075, 0.0, length(dv + axis * 0.45)) * 0.04 * u_flare * vis;
			color += vec3(1.0, 0.75, 0.5) * sstep(0.05, 0.0, length(dv - axis * 0.7)) * 0.035 * u_flare * vis;
			color += vec3(0.7, 1.0, 0.8) * sstep(0.11, 0.0, length(dv - axis * 1.35)) * 0.025 * u_flare * vis;
		}
	}

	color = aces_film(color * u_exposure);

	// Grade: contrast around mid grey, saturation, split toning, white balance
	color = max((color - 0.18) * u_contrast + 0.18, vec3(0.0));
	float lum = dot(color, vec3(0.2126, 0.7152, 0.0722));
	color = mix(vec3(lum), color, u_saturation);
	vec3 shadow_tint = vec3(0.94, 1.0, 1.07);
	vec3 highlight_tint = vec3(1.05, 1.0, 0.93);
	color *= mix(vec3(1.0), mix(shadow_tint, highlight_tint, smoothstep(0.08, 0.55, lum)), u_split_tone);
	color *= u_tint;
	color += drop_mask * 0.04;

	// Vignette tightens with speed
	float vnorm = length(vec2(aspect * 0.36, 0.5));
	float vd = length(centered * vec2(aspect * 0.72, 1.0)) / max(vnorm, 1e-3);
	color *= 1.0 - (0.34 + u_speed * 0.22) * smoothstep(0.45, 1.08, vd);

	// Luminance-modulated film grain + dither
	float g = hash12(uv * u_resolution + vec2(fract(u_time * 7.0) * 37.0, fract(u_time * 3.0) * 91.0)) - 0.5;
	color += g * 0.018 * (1.0 - 0.7 * lum);
	color = to_srgb(clamp(color, vec3(0.0), vec3(1.0)));
	color += (hash12(uv * u_resolution + 17.3) - 0.5) / 255.0;
	COLOR = vec4(color, 1.0);
}
