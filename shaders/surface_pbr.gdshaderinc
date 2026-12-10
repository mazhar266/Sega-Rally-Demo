// Generic opaque PBR surface (three.js MeshStandard / Physical look): rally furniture, palm trunks,
// coconuts, rocks, mud clods, and the car's trim, rims, carbon, lamps and tyres. Everything that
// needs alpha testing, transparency or two-sided leaves has its own shader. The render modes live in
// the thin wrappers that include this file (pbr.gdshader, pbr_backface.gdshader).

#include "res://shaders/world_light.gdshaderinc"

uniform vec4 u_color = vec4(1.0);
uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_tex : filter_linear_mipmap_anisotropic, repeat_enable;
uniform bool u_use_map = false;
uniform bool u_use_normal = false;
uniform bool u_use_vertex_color = false;
uniform float u_normal_scale = 1.0;
uniform float u_metallic = 0.0;
uniform float u_roughness = 0.5;
uniform vec3 u_emission = vec3(0.0);
uniform float u_env = 0.7; // scene.environmentIntensity of the web version's time of day
uniform float u_clearcoat = 0.0;
uniform float u_clearcoat_roughness = 0.06;
uniform float u_depth_bias = 0.0; // metres toward the camera, for decals laid on the ground
uniform bool u_unpatched = false; // the web version left this material unpatched: full sun under the clouds, three.js' own fog
uniform bool u_receive_shadow = true; // false for meshes the web version never switched shadow receiving on

varying float g_cloud;

void vertex() {
	vec3 model_normal = NORMAL;
	vec4 view_pos = MODELVIEW_MATRIX * vec4(VERTEX, 1.0);
	view_pos.z += u_depth_bias;
	VERTEX = view_pos.xyz;
	NORMAL = normalize((MODELVIEW_MATRIX * vec4(model_normal, 0.0)).xyz);
	TANGENT = normalize((MODELVIEW_MATRIX * vec4(TANGENT, 0.0)).xyz);
	BINORMAL = normalize((MODELVIEW_MATRIX * vec4(BINORMAL, 0.0)).xyz);
	v_world_pos = (INV_VIEW_MATRIX * view_pos).xyz;
	v_world_normal = normalize(MODEL_NORMAL_MATRIX * model_normal);
}

void fragment() {
	vec3 albedo = u_color.rgb;
	if (u_use_map) {
		albedo *= texture(albedo_tex, UV).rgb;
	}
	if (u_use_vertex_color) {
		albedo *= COLOR.rgb;
	}
	ALBEDO = albedo;
	METALLIC = u_metallic;
	ROUGHNESS = u_roughness;
	g_geometry_roughness = geometry_roughness(NORMAL);
	if (u_use_normal) {
		// three.js perturbNormalArb over the tangent frame; the engine's NORMAL_MAP would only be applied
		// after this function, too late for the fill light below
		vec3 map_n = texture(normal_tex, UV).xyz * 2.0 - 1.0;
		map_n.xy *= u_normal_scale;
		NORMAL = normalize(TANGENT * map_n.x + BINORMAL * map_n.y + NORMAL * map_n.z);
	}
	// the back of a shell (pbr_backface.gdshader) is lit from inside, as three.js does for BackSide
	if (!FRONT_FACING) {
		NORMAL = -NORMAL;
	}
	g_cloud = mix(1.0, cloudShadowAt(v_world_pos), float(!u_unpatched));

	vec3 n_world = normalize((INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz);
	// three.js scales the emissive with the rest of the base layer: outgoingLight * (1 - clearcoat * Fcc)
	EMISSION = u_emission * coat_shielding(n_world, normalize(CAMERA_POSITION_WORLD - v_world_pos), u_clearcoat);
	EMISSION += world_fill_light(n_world, v_world_pos, CAMERA_POSITION_WORLD, ALBEDO, METALLIC, ROUGHNESS, u_env, 1.0, u_clearcoat, u_clearcoat_roughness);
	if (u_unpatched) {
		FOG = engine_fog(-VERTEX.z);
	} else {
		FOG = world_fog(true, v_world_pos, CAMERA_POSITION_WORLD);
	}
}

void light() {
	// a directional light's attenuation is its shadow (ATTENUATION), which such meshes ignore
	DirectLight r = world_direct(NORMAL, LIGHT, VIEW, ALBEDO, METALLIC, ROUGHNESS, LIGHT_COLOR * mix(1.0, ATTENUATION, float(u_receive_shadow)) * g_cloud, u_clearcoat, u_clearcoat_roughness);
	DIFFUSE_LIGHT += r.diffuse;
	SPECULAR_LIGHT += r.specular + r.clearcoat;
}
