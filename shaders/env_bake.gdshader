shader_type canvas_item;
render_mode unshaded;

// Bakes the web version's environment map: the sky dome with its clouds, frozen at the moment of the
// last time-of-day change, over a dull ground disc. Each of the 11 rows holds the dome blurred with a
// Gaussian of PMREMGenerator's sigma for that mip (blurriest at the top), so world_light.gdshaderinc
// can do what three.js did with its PMREM. The sun disc is left out: it is smaller than a texel and
// env_radiance() adds it analytically. Drawn once per time of day by scripts/stage.gd.

#include "res://shaders/sky_model.gdshaderinc"

global uniform vec3 u_env_ground;

uniform float u_width = 256.0; // texels per row
uniform float u_row_height = 128.0;
uniform int u_debug = 0; // 3: the blur sigma of each row (troubleshooting)

// The PMREM source scene seen from its centre: the ground disc (radius 45 m, 1.5 m down) below
// 1.9 degrees, the sky dome everywhere else.
vec3 env_source(vec3 dir) {
	if (dir.y < -0.0333) {
		return u_env_ground;
	}
	return skyDome(dir, u_env_time);
}

// Gaussian blur of the environment over a tangent disc of 2.6 sigma around dir: 12 rings of 20 taps.
// Small sigmas use the inner rings only (the rest lies outside the disc and weighs nothing).
vec3 env_blur(vec3 dir, float sigma) {
	if (sigma < 0.002) {
		return env_source(dir);
	}
	vec3 up = vec3(0.0, 1.0, 0.0);
	vec3 side = vec3(1.0, 0.0, 0.0);
	if (abs(dir.y) < 0.9) {
		side = up;
	}
	vec3 tangent = normalize(cross(dir, side));
	vec3 bitangent = cross(dir, tangent);
	float radius = 2.6 * sigma;
	float dr = radius / 12.0;
	float dphi = 2.0 * PI / 20.0;
	vec3 acc = vec3(0.0);
	float wsum = 0.0;
	for (int i = 0; i < 12; i++) {
		float rho = (float(i) + 0.5) * dr;
		float weight = exp(-(rho * rho) / (2.0 * sigma * sigma)) * rho * dr * dphi;
		for (int j = 0; j < 20; j++) {
			float phi = (float(j) + 0.5 * float(i % 2)) * dphi;
			vec3 offset = tangent * (rho * cos(phi)) + bitangent * (rho * sin(phi));
			acc += weight * env_source(normalize(dir + offset));
			wsum += weight;
		}
	}
	return acc / wsum;
}

// Blur sigma (radians) of each row: PMREMGenerator's per-mip sigmas.
float row_sigma(int row) {
	if (row <= 0) {
		return 0.582;
	}
	if (row == 1) {
		return 0.526;
	}
	if (row == 2) {
		return 0.446;
	}
	if (row == 3) {
		return 0.35;
	}
	if (row == 4) {
		return 0.215;
	}
	if (row == 5) {
		return 0.125;
	}
	if (row == 6) {
		return 0.0625;
	}
	if (row == 7) {
		return 0.03125;
	}
	if (row == 8) {
		return 0.015625;
	}
	if (row == 9) {
		return 0.0078125;
	}
	return 0.0;
}

void fragment() {
	ivec2 px = ivec2(FRAGCOORD.xy);
	int row = int(float(px.y) / u_row_height);
	int line = px.y - row * int(u_row_height);
	// texel centres run pole to pole in u_row_height - 1 steps, as world_light's env_sample() expects
	float polar = (float(line) / (u_row_height - 1.0)) * PI;
	float azimuth = (((float(px.x) + 0.5) / u_width) - 0.5) * 2.0 * PI;
	vec3 dir = vec3(sin(polar) * cos(azimuth), cos(polar), sin(polar) * sin(azimuth));
	float sigma = row_sigma(row);
	vec3 col = env_blur(dir, sigma);
	if (u_debug == 3) {
		col = vec3(sigma);
	}
	COLOR = vec4(col, 1.0);
}
