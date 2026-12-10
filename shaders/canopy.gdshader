shader_type spatial;
render_mode cull_disabled, shadows_disabled, ambient_light_disabled;

// Distant tree canopy blobs: Lambert lit with a lightness variation baked from the blob's normals
// (vertex colours in the web version) times the per-instance colour. Plain scene fog, as there.

global uniform vec3 u_hemi_sky;
global uniform vec3 u_hemi_ground;
global uniform vec3 u_fog_color;
global uniform float u_fog_density;

varying vec3 v_color;

vec3 hemisphere_light(vec3 normal_world) {
	return mix(u_hemi_ground, u_hemi_sky, 0.5 * normal_world.y + 0.5) / PI;
}

void vertex() {
	float lightness = 0.78 + 0.22 * smoothstep(-0.6, 0.8, NORMAL.y);
	v_color = COLOR.rgb * lightness;
}

void fragment() {
	ALBEDO = v_color;
	ROUGHNESS = 1.0;
	METALLIC = 0.0;
	EMISSION = ALBEDO * hemisphere_light(normalize((INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz));
	FOG = vec4(u_fog_color, 1.0 - exp(-u_fog_density * u_fog_density * VERTEX.z * VERTEX.z));
}

void light() {
	DIFFUSE_LIGHT += clamp(dot(NORMAL, LIGHT), 0.0, 1.0) * ATTENUATION * LIGHT_COLOR / PI;
}
