shader_type spatial;
render_mode ambient_light_disabled;

// Deformable rally terrain (port of the patched MeshStandardMaterial in src/terrain.js). The height
// field is displaced in the vertex shader from a texture, so carving a rut only costs a texture update.

#include "res://shaders/world_light.gdshaderinc"

uniform sampler2D height_tex : filter_nearest, repeat_disable;
uniform sampler2D surface_tex : filter_linear, repeat_disable;   // R: mud, G: grass, B: track mask, A: rut compression
uniform sampler2D track_tex : filter_linear, repeat_disable;     // persistent tyre mark layer
uniform sampler2D detail_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D detail_normal : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D grass_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D grass_normal : filter_linear_mipmap_anisotropic, repeat_enable;
uniform float u_half = 68.0;
uniform float u_cell = 0.474;
uniform float u_water_level = -0.26;
uniform float u_env = 0.7;
uniform int u_res = 288;
uniform int u_debug = 0; // diagnostics: 1 base colour, 2 surface map, 3 world normal, 6 sun specular, 7 sun diffuse, 8 roughness, 9 view-space normal, 10 view vector,
// 11 height, 12 wetness, 13 grass, 14 mud, 15 rut compression, 16 tyre mark alpha, 17 wet band

// Interpolated inside fragment() for the light pass
varying float g_cloud;
varying float g_wet;

mat2 rot2(float a) {
	float c = cos(a);
	float s = sin(a);
	return mat2(vec2(c, -s), vec2(s, c));
}

// Canvas textures are top-down while three.js flipped them on upload: v -> 1 - v (wrapping keeps -v)
vec2 flip_y(vec2 uv) {
	return vec2(uv.x, -uv.y);
}

void vertex() {
	ivec2 t = ivec2(UV * float(u_res));
	ivec2 max_t = ivec2(u_res - 1);
	float h = texelFetch(height_tex, t, 0).r;
	float h_l = texelFetch(height_tex, clamp(t + ivec2(-1, 0), ivec2(0), max_t), 0).r;
	float h_r = texelFetch(height_tex, clamp(t + ivec2(1, 0), ivec2(0), max_t), 0).r;
	float h_d = texelFetch(height_tex, clamp(t + ivec2(0, -1), ivec2(0), max_t), 0).r;
	float h_u = texelFetch(height_tex, clamp(t + ivec2(0, 1), ivec2(0), max_t), 0).r;
	VERTEX.y += h;
	// Central differences, the same stencil the web version used for its vertex normals
	vec3 n = normalize(vec3(h_l - h_r, 2.0 * u_cell, h_d - h_u));
	NORMAL = n;
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_world_normal = normalize(MODEL_NORMAL_MATRIX * n);
}

void fragment() {
	vec2 wp_t = v_world_pos.xz;
	vec2 t_uv = clamp((wp_t + u_half) / (2.0 * u_half), 0.0015, 0.9985);
	vec4 surf = texture(surface_tex, t_uv);
	vec4 tire = texture(track_tex, t_uv);
	float mud_amt = surf.r;
	float grass_amt = surf.g;
	float track_mask = surf.b;
	float rut_comp = surf.a;

	// Anti-tiling: two scales + rotation, blended by macro noise and per-texel height
	float macro = cloudNoise(wp_t * 0.045) * 0.65 + cloudNoise(wp_t * 0.11 + 7.3) * 0.35;
	vec2 uv_a = wp_t * 0.62;
	vec2 uv_b = rot2(0.6) * wp_t * 0.21 + 0.37;
	vec4 det_a = texture(detail_albedo, flip_y(uv_a));
	vec4 det_b = texture(detail_albedo, flip_y(uv_b));
	vec4 s_a = texture(detail_normal, flip_y(uv_a));
	vec4 s_b = texture(detail_normal, flip_y(uv_b));
	float blend = smoothstep(0.25, 0.75, macro + (s_a.a - s_b.a) * 0.9);
	vec3 detail_alb = mix(det_a.rgb, det_b.rgb, blend) * 1.5;
	vec2 detail_n = mix(s_a.xyz * 2.0 - 1.0, s_b.xyz * 2.0 - 1.0, blend).xy;
	float detail_ao = mix(det_a.a, det_b.a, blend);

	vec2 g_uv = wp_t * 0.33 + macro * 0.15;
	vec3 grass_alb = texture(grass_albedo, flip_y(g_uv)).rgb * 2.4;
	vec2 grass_n = texture(grass_normal, flip_y(g_uv)).xy * 2.0 - 1.0;

	vec3 w_n = normalize(v_world_normal);
	float mud_w = smoothstep(0.2, 0.8, mud_amt);
	float grass_w = smoothstep(0.25, 0.75, grass_amt) * (1.0 - tire.a * 0.9);
	float slope = 1.0 - w_n.y;
	float rock_w = smoothstep(0.3, 0.52, slope) * (1.0 - track_mask * 0.6);

	vec3 dry_dirt = vec3(0.3, 0.185, 0.105);
	vec3 packed_track = vec3(0.215, 0.14, 0.085);
	vec3 wet_mud = vec3(0.08, 0.048, 0.028);
	vec3 grass_base = vec3(0.085, 0.18, 0.04);
	vec3 rock_col = vec3(0.26, 0.235, 0.21);

	vec3 base = mix(dry_dirt, packed_track, track_mask);
	base = mix(base, wet_mud, mud_w);
	base = mix(base, grass_base * grass_alb, grass_w);
	base = mix(base, rock_col * detail_alb, rock_w);
	base *= mix(detail_alb, vec3(1.0), grass_w * 0.8);
	base *= 0.8 + 0.4 * cloudNoise(wp_t * 0.07 + 3.1);

	float wet_band = 1.0 - smoothstep(u_water_level + 0.02, u_water_level + 0.3, v_world_pos.y);
	base = mix(base, base * vec3(0.42, 0.36, 0.32), wet_band * 0.85);
	base = mix(base, wet_mud * 0.95, smoothstep(0.35, 0.9, mud_w) * 0.4);

	float track_darken = clamp(tire.a * 0.72 + rut_comp * 0.5, 0.0, 0.85);
	vec3 tire_col = mix(wet_mud * 1.4, vec3(0.2, 0.13, 0.08), tire.r * 1.6);
	base = mix(base, tire_col, track_darken);

	g_wet = clamp(mud_w * 0.5 + wet_band * 0.9 + rut_comp * 0.35 + track_darken * 0.45, 0.0, 1.0);
	float ao = (1.0 - rut_comp * 0.3) * mix(0.7 + 0.45 * detail_ao, 1.0, grass_w);

	// Wet dirt and mud stay satin, never mirror-like (only standing water reflects the sky cleanly)
	float roughness = mix(0.94, 0.36, g_wet);
	roughness = mix(roughness, 0.82, smoothstep(0.25, 0.75, surf.g));

	// Detail normals on a world-space frame (x -> world x, y -> world z)
	float rock_wn = smoothstep(0.3, 0.52, slope);
	float grass_wn = smoothstep(0.25, 0.75, surf.g) * (1.0 - tire.a * 0.9);
	float n_str = mix(1.1, 0.3, g_wet) * mix(1.0, 0.35, grass_wn) + rock_wn * 1.3;
	vec2 dn = mix(detail_n * n_str, grass_n * 0.8, grass_wn);
	vec3 t_x = normalize(vec3(1.0, 0.0, 0.0) - w_n * w_n.x);
	vec3 t_z = cross(t_x, w_n);
	vec3 w_np = normalize(w_n + t_x * dn.x + t_z * dn.y);
	// from the vertex normal: the web version measures it before its detail normals
	g_geometry_roughness = geometry_roughness(NORMAL);
	NORMAL = normalize((VIEW_MATRIX * vec4(w_np, 0.0)).xyz);

	ALBEDO = base;
	ROUGHNESS = clamp(roughness, 0.05, 1.0);
	METALLIC = 0.0;
	if (u_debug > 0) {
		// unlit inspection views (the light() function adds nothing while this is on)
		vec3 view = base * ao;
		if (u_debug == 2) {
			view = vec3(mud_amt, grass_amt, track_mask) + vec3(rut_comp) * 0.25 + vec3(tire.a) * 0.5;
		}
		if (u_debug == 3) {
			view = vec3(w_n.y, w_np.x, w_np.z) * 0.5 + 0.5;
		}
		if (u_debug == 8) {
			view = vec3(roughness);
		}
		if (u_debug == 9) {
			view = NORMAL * 0.5 + 0.5;
		}
		if (u_debug == 10) {
			view = VIEW * 0.5 + 0.5;
		}
		if (u_debug == 18) {
			view = vec3(0.3);   // calibration greys for the grade inversion
		}
		if (u_debug == 19) {
			view = vec3(0.5);
		}
		if (u_debug == 20) {
			view = vec3(SCREEN_UV.x * 3.0);   // grey ramp 0..3 across the screen (tone curve calibration)
		}
		if (u_debug >= 11) {
			// 11 height, 12 wetness, 13 grass amount, 14 mud amount, 15 rut compression, 16 tyre mark alpha, 17 wet band
			if (u_debug == 11) {
				view = vec3(v_world_pos.y * 0.5 + 0.5);
			}
			if (u_debug == 12) {
				view = vec3(g_wet);
			}
			if (u_debug == 13) {
				view = vec3(surf.g);
			}
			if (u_debug == 14) {
				view = vec3(mud_w);
			}
			if (u_debug == 15) {
				view = vec3(rut_comp);
			}
			if (u_debug == 16) {
				view = vec3(tire.a);
			}
			if (u_debug == 17) {
				view = vec3(1.0 - smoothstep(u_water_level + 0.02, u_water_level + 0.3, v_world_pos.y));
			}
		}
		// the sun views keep their albedo: the engine scales DIFFUSE_LIGHT by it (F0 needs it too)
		bool sun_view = (u_debug == 6 || u_debug == 7);
		ALBEDO = base * ao * (sun_view ? 1.0 : 0.0);
		EMISSION = view * (sun_view ? 0.0 : 1.0);
		g_cloud = cloudShadowAt(v_world_pos);
		FOG = vec4(0.0, 0.0, 0.0, 0.0);
	} else {
		g_cloud = cloudShadowAt(v_world_pos);
		// the material's AO (gAO) scales the indirect light only, as the web version's patch does
		EMISSION += world_fill_light(w_np, v_world_pos, CAMERA_POSITION_WORLD, ALBEDO, METALLIC, ROUGHNESS, u_env, ao, 0.0, 0.0);
		FOG = world_fog(true, v_world_pos, CAMERA_POSITION_WORLD);
	}
}

void light() {
	if (u_debug == 0) {
		DirectLight r = world_direct(NORMAL, LIGHT, VIEW, ALBEDO, METALLIC, ROUGHNESS, LIGHT_COLOR * ATTENUATION * g_cloud, 0.0, 0.0);
		DIFFUSE_LIGHT += r.diffuse;
		SPECULAR_LIGHT += r.specular;
	} else if (u_debug == 26) {
		// 26 what the light function receives: LIGHT_COLOR x ATTENUATION x cloud factor
		SPECULAR_LIGHT = LIGHT_COLOR * ATTENUATION * g_cloud;
	} else if (u_debug == 6 || u_debug == 7) {
		// 6: sun specular (SPECULAR_LIGHT is taken as is), 7: sun diffuse, scaled by the albedo like always
		DirectLight r = world_direct(NORMAL, LIGHT, VIEW, ALBEDO, METALLIC, ROUGHNESS, LIGHT_COLOR * ATTENUATION * g_cloud, 0.0, 0.0);
		if (u_debug == 6) {
			SPECULAR_LIGHT = r.specular;
		} else {
			DIFFUSE_LIGHT = r.diffuse;
		}
	}
}
