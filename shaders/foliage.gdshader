shader_type spatial;
render_mode cull_disabled, ambient_light_disabled;

// Thin leaf planes: palm fronds and bushes. Alpha-tested and lit from both sides (the engine turns
// the normal around on back faces of cull_disabled materials, as three.js does for DoubleSide), with
// the sun wrapping around the blades and shining through them (WORLD_FRAG_TRANSLUCENCY in
// src/materials.js). The web's leaves neither cast nor receive shadows.

#include "res://shaders/world_light.gdshaderinc"

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform float u_alpha_test = 0.5;
uniform float u_roughness = 0.85;
uniform float u_env = 0.7;
uniform float u_sway = 0.0; // fronds only: wind driven from the palm's position
uniform int u_debug = 0; // diagnostics: 1 leaf mask, 2 front-facing / n.sun / n.view, 3 sun light, 4 fill light

varying float g_cloud;
varying vec3 v_translucency;

void vertex() {
	if (u_sway > 0.0) {
		float sway_t = clamp(VERTEX.z, 0.0, 1.0);
		vec3 origin = MODEL_MATRIX[3].xyz;
		float phase = origin.x * 0.35 + origin.z * 0.27;
		float sway = sin(u_time * 1.3 + phase) * 0.06 + sin(u_time * 2.7 + phase * 1.7) * 0.02;
		VERTEX.y += sway * sway_t * sway_t * 1.6;
		VERTEX.x += cos(u_time * 1.1 + phase) * 0.03 * sway_t * sway_t;
	}
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_world_normal = normalize(MODEL_NORMAL_MATRIX * NORMAL);
}

void fragment() {
	vec4 texel = texture(albedo_tex, UV);
	ALBEDO = texel.rgb;
	ALPHA = texel.a;
	ALPHA_SCISSOR_THRESHOLD = u_alpha_test;
	ROUGHNESS = u_roughness;
	METALLIC = 0.0;
	g_geometry_roughness = geometry_roughness(NORMAL);
	g_cloud = cloudShadowAt(v_world_pos);

	vec3 n_world = normalize((INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz);
	vec3 fill = world_fill_light(n_world, v_world_pos, CAMERA_POSITION_WORLD, ALBEDO, METALLIC, ROUGHNESS, u_env, 1.0, 0.0, 0.0);
	// light() has no camera position, so the sun-through-leaves term is made here and added there
	v_translucency = foliage_translucency(n_world, v_world_pos, CAMERA_POSITION_WORLD);

	if (u_debug == 0) {
		EMISSION += fill;
		FOG = world_fog(true, v_world_pos, CAMERA_POSITION_WORLD);
	} else {
		// unlit inspection views, as the browser build's FOLIAGE captures (tools/shots.mjs). FOG has to be
		// written here as well: a branch that leaves it alone renders black
		vec3 shown = vec3(1.0, 0.0, 0.0);
		if (u_debug == 2) {
			shown = vec3(float(FRONT_FACING), max(dot(n_world, u_sun_dir), 0.0), max(dot(NORMAL, normalize(-VERTEX)), 0.0));
		} else if (u_debug == 3) {
			vec3 sun_view = normalize((VIEW_MATRIX * vec4(u_sun_dir, 0.0)).xyz);
			DirectLight sun = world_direct(NORMAL, sun_view, normalize(-VERTEX), ALBEDO, METALLIC, ROUGHNESS, u_sun_radiance * g_cloud, 0.0, 0.0);
			shown = ALBEDO * (sun.diffuse + v_translucency);
		} else if (u_debug == 4) {
			shown = fill;
		}
		ALBEDO = vec3(0.0);
		EMISSION += shown;
		FOG = vec4(0.0);
	}
}

void light() {
	if (u_debug == 0) {
		DirectLight r = world_direct(NORMAL, LIGHT, VIEW, ALBEDO, METALLIC, ROUGHNESS, LIGHT_COLOR * g_cloud, 0.0, 0.0);
		DIFFUSE_LIGHT += r.diffuse + v_translucency;
		SPECULAR_LIGHT += r.specular + r.clearcoat;
	}
}
