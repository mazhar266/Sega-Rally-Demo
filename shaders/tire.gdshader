shader_type spatial;
render_mode skip_vertex_transform, ambient_light_disabled;

// Rally tyre (scripts/tire.gd builds the mesh). The node itself does not turn: the carcass spins in
// the vertex stage, so the squash stays where the road is. Tire.Air reports how far the tread is
// pressed in; here the band that would sink into the road is laid flat on it and the air pushes the
// sidewalls out beside the patch. Rubber on the lighting model of surface_pbr.gdshaderinc.

#include "res://shaders/world_light.gdshaderinc"

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;   // rgb albedo, a roughness
uniform sampler2D normal_tex : filter_linear_mipmap_anisotropic, repeat_enable;
uniform float u_spin = 0.0;                     // rotation of the carcass about the axle (x), radians
uniform float u_deflect = 0.0;                  // tread pressed in at the contact patch, metres
uniform float u_bulge = 0.0;                    // sidewall bulge beside the patch, metres
uniform vec3 u_ground_dir = vec3(0.0, -1.0, 0.0); // wheel-local, from the axle toward the road
uniform float u_mud = 0.0;                      // mud dried on the rubber, 0..1
uniform float u_env = 0.7;                      // scene.environmentIntensity of the web version's time of day
uniform float u_radius = 0.36;
uniform float u_bead_radius = 0.195;

varying vec3 v_carcass;   // position on the spinning, undeformed tyre: mud sticks to the rubber
varying float g_cloud;

void vertex() {
	float c = cos(u_spin);
	float s = sin(u_spin);
	mat3 spin = mat3(vec3(1.0, 0.0, 0.0), vec3(0.0, c, s), vec3(0.0, -s, c));
	vec3 p = spin * VERTEX;
	vec3 n = spin * NORMAL;
	vec3 tangent = spin * TANGENT;
	vec3 binormal = spin * BINORMAL;
	v_carcass = p;

	vec3 g = u_ground_dir;
	// 0 at the bead, 1 on the tread band
	float carcass = smoothstep(u_bead_radius, u_bead_radius + 0.06, length(p.yz));
	// Everything that would sink into the road is laid back onto it. The flattened zone is as long as
	// the chord a circle of this radius loses to the deflection, which is the real footprint's length.
	float pen = max(dot(p, g) - (u_radius - u_deflect), 0.0);
	p -= g * pen;
	// The belt cannot stretch: what the flat spot takes in circumference goes into the sidewalls.
	float toward = max(dot(p, g) / u_radius, 0.0);
	float flank = pow(toward, 7.0) * u_bulge * clamp(abs(p.x) / 0.095, 0.0, 1.0);
	p.x += sign(p.x) * flank * (5.0 * carcass * (1.0 - carcass) + 0.35 * carcass);
	// the flat tread faces the road; the original normal comes back toward the edge of the patch
	n = normalize(mix(n, g, clamp(pen / max(u_deflect, 0.0005), 0.0, 1.0) * (0.35 + 0.65 * carcass)));

	VERTEX = (MODELVIEW_MATRIX * vec4(p, 1.0)).xyz;
	NORMAL = normalize((MODELVIEW_MATRIX * vec4(n, 0.0)).xyz);
	TANGENT = normalize((MODELVIEW_MATRIX * vec4(tangent, 0.0)).xyz);
	BINORMAL = normalize((MODELVIEW_MATRIX * vec4(binormal, 0.0)).xyz);
	v_world_pos = (INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_world_normal = normalize((MODELVIEW_MATRIX * vec4(n, 0.0)).xyz);
}

void fragment() {
	vec4 texel = texture(albedo_tex, UV);
	// Mud dries on the rubber in blotches, thickest on the tread band
	float tread = smoothstep(u_bead_radius + 0.03, u_radius - 0.03, length(v_carcass.yz));
	float blotch = cloudNoise(v_carcass.yz * 14.0 + v_carcass.x * 9.0) * 0.6 + cloudNoise(v_carcass.yz * 41.0) * 0.4;
	float mud = clamp(u_mud * (0.35 + 0.65 * tread) * (0.4 + blotch * 1.1), 0.0, 1.0);
	vec3 mud_col = mix(vec3(0.09, 0.055, 0.03), vec3(0.3, 0.21, 0.12), blotch);
	ALBEDO = mix(texel.rgb, mud_col, mud);
	ROUGHNESS = mix(texel.a, 0.78 - 0.25 * (1.0 - blotch), mud);
	METALLIC = 0.0;
	g_geometry_roughness = geometry_roughness(NORMAL);
	// three.js perturbNormalArb over the tangent frame (as surface_pbr does); mud fills the sipes
	vec3 map_n = texture(normal_tex, UV).xyz * 2.0 - 1.0;
	map_n.xy *= mix(1.0, 0.25, mud);
	NORMAL = normalize(TANGENT * map_n.x + BINORMAL * map_n.y + NORMAL * map_n.z);
	g_cloud = cloudShadowAt(v_world_pos);

	vec3 n_world = normalize((INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz);
	EMISSION = world_fill_light(n_world, v_world_pos, CAMERA_POSITION_WORLD, ALBEDO, METALLIC, ROUGHNESS, u_env, 1.0, 0.0, 0.0);
	FOG = world_fog(true, v_world_pos, CAMERA_POSITION_WORLD);
}

void light() {
	DirectLight r = world_direct(NORMAL, LIGHT, VIEW, ALBEDO, METALLIC, ROUGHNESS, LIGHT_COLOR * ATTENUATION * g_cloud, 0.0, 0.0);
	DIFFUSE_LIGHT += r.diffuse;
	SPECULAR_LIGHT += r.specular;
}
