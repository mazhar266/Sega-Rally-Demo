shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_back, skip_vertex_transform, ambient_light_disabled;

// Car glazing: tinted glass that takes lighting and sky reflections and blends over what is behind.
// The web version leaves this material unpatched (src/car.js): it takes the full sun under the clouds,
// never receives shadows and gets three.js' own fog.

#include "res://shaders/world_light.gdshaderinc"

uniform vec4 u_color = vec4(0.05, 0.07, 0.09, 1.0);
uniform float u_metallic = 0.1;
uniform float u_roughness = 0.05;
uniform float u_alpha = 0.55;
uniform float u_env = 0.7; // scene.environmentIntensity x envMapIntensity of the web version's time of day
uniform float u_clearcoat = 1.0;
uniform float u_clearcoat_roughness = 0.03;

void vertex() {
	vec3 model_normal = NORMAL;
	vec4 view_pos = MODELVIEW_MATRIX * vec4(VERTEX, 1.0);
	VERTEX = view_pos.xyz;
	NORMAL = normalize((MODELVIEW_MATRIX * vec4(model_normal, 0.0)).xyz);
	v_world_pos = (INV_VIEW_MATRIX * view_pos).xyz;
	v_world_normal = normalize(MODEL_NORMAL_MATRIX * model_normal);
}

void fragment() {
	g_geometry_roughness = geometry_roughness(NORMAL);
	ALBEDO = u_color.rgb;
	METALLIC = u_metallic;
	ROUGHNESS = u_roughness;
	ALPHA = u_alpha;

	// like three.js, the lit colour is blended by ALPHA afterwards: nothing here is pre-multiplied
	vec3 n_world = normalize((INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz);
	EMISSION += world_fill_light(n_world, v_world_pos, CAMERA_POSITION_WORLD, ALBEDO, METALLIC, ROUGHNESS, u_env, 1.0, u_clearcoat, u_clearcoat_roughness);
	FOG = engine_fog(-VERTEX.z);
}

void light() {
	// LIGHT_COLOR as it is: no cloud shadows, and the glass mesh does not receive the shadow (ATTENUATION)
	DirectLight r = world_direct(NORMAL, LIGHT, VIEW, ALBEDO, METALLIC, ROUGHNESS, LIGHT_COLOR, u_clearcoat, u_clearcoat_roughness);
	DIFFUSE_LIGHT += r.diffuse;
	SPECULAR_LIGHT += r.specular + r.clearcoat;
}
