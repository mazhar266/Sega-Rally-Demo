shader_type spatial;
render_mode ambient_light_disabled;

// Jungle hill ring and the far mountain ring (port of the vertex-coloured MeshStandardMaterial
// the web version built for both). Colour comes from the mesh's vertex colours.

#include "res://shaders/world_light.gdshaderinc"

uniform float u_env = 0.7;

varying float g_cloud;

void vertex() {
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_world_normal = normalize(MODEL_NORMAL_MATRIX * NORMAL);
}

void fragment() {
	g_geometry_roughness = geometry_roughness(NORMAL);
	ALBEDO = COLOR.rgb;
	ROUGHNESS = 1.0;
	METALLIC = 0.0;
	g_cloud = cloudShadowAt(v_world_pos);

	vec3 n_world = normalize((INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz);
	EMISSION += world_fill_light(n_world, v_world_pos, CAMERA_POSITION_WORLD, ALBEDO, METALLIC, ROUGHNESS, u_env, 1.0, 0.0, 0.0);
	FOG = world_fog(true, v_world_pos, CAMERA_POSITION_WORLD);
}

void light() {
	DirectLight r = world_direct(NORMAL, LIGHT, VIEW, ALBEDO, METALLIC, ROUGHNESS, LIGHT_COLOR * ATTENUATION * g_cloud, 0.0, 0.0);
	DIFFUSE_LIGHT += r.diffuse;
	SPECULAR_LIGHT += r.specular + r.clearcoat;
}
