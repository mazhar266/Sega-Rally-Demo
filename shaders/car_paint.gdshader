shader_type spatial;
render_mode skip_vertex_transform, ambient_light_disabled;

// Car paint: livery texture under physical paint with a clearcoat, vertex-baked cavity darkening
// and progressive mud (port of the patched MeshPhysicalMaterial in src/car.js). Mud lives on its own
// layer so the livery stays crisp underneath.

#include "res://shaders/world_light.gdshaderinc"

uniform vec4 u_color = vec4(1.0);
uniform sampler2D livery_tex : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform sampler2D mud_tex : filter_linear, repeat_disable; // car mud layer, alpha only
uniform bool u_use_livery = false;
uniform bool u_use_vertex_color = false;
uniform float u_metallic = 0.35;
uniform float u_roughness = 0.42;
uniform float u_clearcoat = 1.0;
uniform float u_clearcoat_roughness = 0.06;
uniform float u_env = 0.7; // scene.environmentIntensity of the web version's time of day
uniform float u_mud_level = 0.0;
varying vec3 v_local_pos;
varying float g_cloud;
varying float g_clearcoat;

void vertex() {
	vec3 model_normal = NORMAL;
	v_local_pos = VERTEX;
	vec4 view_pos = MODELVIEW_MATRIX * vec4(VERTEX, 1.0);
	VERTEX = view_pos.xyz;
	NORMAL = normalize((MODELVIEW_MATRIX * vec4(model_normal, 0.0)).xyz);
	v_world_pos = (INV_VIEW_MATRIX * view_pos).xyz;
	v_world_normal = normalize(MODEL_NORMAL_MATRIX * model_normal);
}

void fragment() {
	g_geometry_roughness = geometry_roughness(NORMAL);
	vec3 albedo = u_color.rgb;
	if (u_use_livery) {
		albedo *= texture(livery_tex, UV).rgb;
	}
	if (u_use_vertex_color) {
		albedo *= COLOR.rgb;
	}
	// Only the livery hull (u_use_livery) collects mud; trim and accents share this shader without it
	float mud = 0.0;
	float mud_noise = 0.0;
	if (u_use_livery) {
		float mud_splat = texture(mud_tex, UV).a;
		float height_w = 1.0 - smoothstep(0.32, 1.3, v_local_pos.y);
		mud_noise = cloudNoise(v_local_pos.xz * 9.0 + v_local_pos.y * 5.0) * 0.6 + cloudNoise(v_local_pos.xz * 31.0) * 0.4;
		mud = clamp(mud_splat * (0.55 + 0.9 * mud_noise) * (0.35 + 0.65 * height_w) + u_mud_level * 0.22 * height_w * (0.4 + 0.6 * mud_noise), 0.0, 1.0);
	}
	vec3 mud_col = mix(vec3(0.09, 0.055, 0.03), vec3(0.3, 0.21, 0.12), mud_noise);
	ALBEDO = mix(albedo, mud_col, mud);
	ROUGHNESS = mix(u_roughness, 0.78 - 0.25 * (1.0 - mud_noise), mud);
	METALLIC = u_metallic * (1.0 - mud);
	g_clearcoat = u_clearcoat * (1.0 - mud);
	g_cloud = cloudShadowAt(v_world_pos);

	vec3 n_world = normalize((INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz);
	EMISSION += world_fill_light(n_world, v_world_pos, CAMERA_POSITION_WORLD, ALBEDO, METALLIC, ROUGHNESS, u_env, 1.0, g_clearcoat, u_clearcoat_roughness);
	FOG = world_fog(true, v_world_pos, CAMERA_POSITION_WORLD);
}

void light() {
	DirectLight r = world_direct(NORMAL, LIGHT, VIEW, ALBEDO, METALLIC, ROUGHNESS, LIGHT_COLOR * ATTENUATION * g_cloud, g_clearcoat, u_clearcoat_roughness);
	DIFFUSE_LIGHT += r.diffuse;
	SPECULAR_LIGHT += r.specular + r.clearcoat;
}
