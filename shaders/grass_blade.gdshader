shader_type spatial;
render_mode skip_vertex_transform, cull_disabled, ambient_light_disabled;

// The grass sward: tufts of tapered blades, placed on the GPU. Every MultiMesh instance is one cell of
// its ring's grid and carries nothing but an identity transform; the vertex shader hashes the cell's
// world index and the blade's number in the tuft into all the blade is (whether it exists, where it
// stands, how tall, which way it leans), so the grass is fixed in the world however the rings move.
// The rings follow the car in whole cells (scripts/grass_field.gd), which keeps every index. What
// grows where comes from the terrain's own maps, read per blade: grass weight yes; mud, standing
// water, carved ruts and tyre marks no (the grass weight is what keeps it off the track). Lit as
// foliage.gdshader lights its leaves.

#include "res://shaders/world_light.gdshaderinc"

global uniform vec3 u_car_pos;      // set per frame by scripts/scenery.gd
global uniform float u_car_speed;   // 0 to 1: how fast the car is moving

uniform sampler2D height_tex : filter_linear, repeat_disable;    // the terrain's live height field
uniform sampler2D surface_tex : filter_linear, repeat_disable;   // R mud, G grass, B track, A rut compression
uniform sampler2D track_tex : filter_linear, repeat_disable;     // the terrain's tyre mark layer (alpha)
uniform sampler2D obstacle_tex : filter_linear, repeat_disable;   // white, with a soft hole under every obstacle
uniform float u_half = 68.0;         // half the arena's size, as the terrain's
uniform float u_cell = 0.135;        // m, the tuft cell the ring's node snaps to
uniform float u_inner = -3.0;        // m from the car: the ring has faded in by three metres past this
uniform float u_outer = 14.0;        // m from the car: and fades out over the last three metres before it
uniform float u_density = 1.0;       // share of the blades the quality preset keeps
uniform float u_width = 0.018;       // m
uniform float u_height = 0.24;       // m
uniform float u_water_level = -0.26;
uniform float u_env = 0.7;
uniform vec3 u_car_forward = vec3(0.0, 0.0, 1.0);
uniform vec3 u_car_right = vec3(1.0, 0.0, 0.0);
uniform vec3 u_root_color = vec3(0.028, 0.075, 0.014);
uniform vec3 u_tip_color = vec3(0.12, 0.27, 0.055);
uniform int u_debug = 0;             // 1 unlit colour, 2 the share of blades the ground allows here

varying float g_cloud;
varying float v_t;            // 0 at the root, 1 at the tip
varying float v_tint;         // the blade's own shade
varying float v_allowance;    // how much grass the ground allows where the blade stands
varying vec3 v_root;          // where the blade stands, for the patches of the field
varying vec3 v_translucency;  // made in fragment(), used in light(): light() has no camera position

const vec2 WIND = vec2(0.8729, 0.4880);   // the gusts' direction, unit length

uint hash_u(uint x) {
	x ^= x >> uint(16);
	x *= 0x7feb352du;
	x ^= x >> uint(15);
	x *= 0x846ca68bu;
	x ^= x >> uint(16);
	return x;
}

// A number from 0 to 1 that belongs to one blade: its cell, its number in the tuft and `slot`.
float blade_random(ivec2 cell, uint blade, uint slot) {
	uint h = hash_u(uint(cell.x) * 0x9e3779b1u) ^ hash_u(uint(cell.y) * 0x85ebca6bu + 0x7f4a7c15u);
	return float(hash_u(h ^ (blade * 0xc2b2ae35u + slot * 0x27d4eb2fu))) * (1.0 / 4294967296.0);
}

void vertex() {
	// the instance origin is the cell's corner, a whole number of cells from the world origin
	ivec2 cell = ivec2(round(MODEL_MATRIX[3].xz / u_cell));
	uint blade = uint(VERTEX.z + 0.5);   // x is the side (-1, 1; 0 at the point), y runs 0 to 1 up the blade
	vec2 root_xz = (vec2(cell) + vec2(0.05 + 0.9 * blade_random(cell, blade, 2u), 0.05 + 0.9 * blade_random(cell, blade, 3u))) * u_cell;

	// what the ground is like under the blade. The thresholds sit inside the terrain shader's own
	// (terrain.gdshader: 0.25..0.75 and 0.2..0.8), so blades stand where the ground is green and never
	// on the brown fringe of the mud
	vec2 t_uv = clamp((root_xz + u_half) / (2.0 * u_half), 0.0015, 0.9985);
	float ground = texture(height_tex, t_uv).r;
	vec4 surface = texture(surface_tex, t_uv);
	float marks = texture(track_tex, t_uv).a;
	float grass = smoothstep(0.42, 0.78, surface.g);
	float mud = smoothstep(0.1, 0.42, surface.r);
	float worn = clamp(surface.a * 1.6 + marks * 1.3, 0.0, 1.0);
	float allow = grass * (1.0 - mud) * (1.0 - worn) * u_density;
	allow *= step(u_water_level + 0.02, ground) * texture(obstacle_tex, t_uv).r;
	float from_car = length(root_xz - u_car_pos.xz);
	allow *= smoothstep(u_inner, u_inner + 3.0, from_car) * (1.0 - smoothstep(u_outer - 3.0, u_outer, from_car));
	v_allowance = allow;
	// where the ground allows only part of a sward, the lot decides which blades stand
	float alive = step(blade_random(cell, blade, 1u), allow);

	// the blade's own numbers
	// patches of the field grow taller than others
	float standing = 0.7 + 0.6 * cloudNoise(root_xz * 0.085 + 3.3);
	float height = u_height * (0.55 + 0.9 * blade_random(cell, blade, 4u)) * standing * alive;
	float yaw = blade_random(cell, blade, 5u) * TAU;
	float lean = 0.15 + 0.5 * blade_random(cell, blade, 6u);
	float lean_yaw = blade_random(cell, blade, 7u) * TAU;
	v_tint = blade_random(cell, blade, 8u);
	float flutter_rate = 4.0 + 4.0 * blade_random(cell, blade, 9u);
	float flutter_phase = blade_random(cell, blade, 10u) * TAU;
	vec3 face = vec3(cos(yaw), 0.0, sin(yaw));
	vec3 across = vec3(-face.z, 0.0, face.x);
	vec3 lean_dir = vec3(cos(lean_yaw), 0.0, sin(lean_yaw));

	// the blade as an arc: it rises, and the further up the more it bends toward its lean
	float t = VERTEX.y;
	vec3 root = vec3(root_xz.x, ground, root_xz.y);
	vec3 offset = (vec3(0.0, 1.0 - lean * 0.35 * t, 0.0) + lean_dir * lean * t) * (height * t);

	// wind: gusts travel across the field in waves, and every blade flutters on top
	float wave = sin(u_time * 1.6 - dot(root_xz, WIND) * 0.42 + cloudNoise(root_xz * 0.05 + u_time * 0.05) * 5.0);
	float gust = 0.35 + 0.65 * smoothstep(-0.2, 0.9, wave);
	float flutter = sin(u_time * flutter_rate + flutter_phase) * 0.035;
	offset.xz += WIND * ((gust * 0.22 + flutter) * height * t * t);

	// the car: what it stands on is pressed down and splayed, what it passes bends away
	vec2 to_blade = root_xz - u_car_pos.xz;
	vec2 on_car = vec2(dot(to_blade, u_car_forward.xz), dot(to_blade, u_car_right.xz));
	vec2 outside = abs(on_car) - vec2(2.35, 1.08);
	float under = 1.0 - smoothstep(-0.12, 0.04, max(outside.x, outside.y));
	float beside = (1.0 - smoothstep(0.0, 0.7, max(outside.x, outside.y))) * (1.0 - under);
	offset.y *= 1.0 - under * 0.9;
	offset.xz += normalize(to_blade + vec2(1e-4, 0.0)) * (under * 0.05 + beside * u_car_speed * 0.22 * t * height);
	offset *= 1.0 - under * 0.45;

	vec3 world = root + offset;
	// blades never get thinner than about a pixel and a half, or they would shimmer far out
	float half_width = u_width * (0.75 + 0.5 * v_tint) * 0.5 * (1.0 - 0.75 * t);
	world += across * VERTEX.x * max(half_width, length(root_xz - CAMERA_POSITION_WORLD.xz) * 0.0014);

	VERTEX = (VIEW_MATRIX * vec4(world, 1.0)).xyz;
	NORMAL = normalize((VIEW_MATRIX * vec4(normalize(mix(face, vec3(0.0, 1.0, 0.0), 0.55)), 0.0)).xyz);
	v_t = t;
	v_root = root;
	v_world_pos = world;
	v_world_normal = face;
}

void fragment() {
	// the sward shades its own roots; the tips catch the light
	float tip = smoothstep(0.0, 1.0, v_t);
	vec3 colour = mix(u_root_color, u_tip_color, tip * 0.85 + tip * tip * 0.15);
	// lush and worn patches run across the field, and every blade has its own shade
	float patch = cloudNoise(v_root.xz * 0.045 + 7.1);
	colour = mix(colour, colour * vec3(1.3, 1.12, 0.5), smoothstep(0.5, 0.8, patch) * 0.55);
	colour *= 0.82 + 0.36 * v_tint;
	colour = mix(colour, colour * vec3(1.15, 1.0, 0.62), v_tint * v_tint * 0.7);   // some blades yellow
	ALBEDO = colour;
	ROUGHNESS = 0.78;
	METALLIC = 0.0;
	g_geometry_roughness = geometry_roughness(NORMAL);
	g_cloud = cloudShadowAt(v_world_pos);
	vec3 normal_world = normalize((INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz);
	v_translucency = foliage_translucency(normal_world, v_world_pos, CAMERA_POSITION_WORLD) * (0.35 + 0.65 * tip);
	if (u_debug == 0) {
		EMISSION = world_fill_light(normal_world, v_world_pos, CAMERA_POSITION_WORLD, ALBEDO, METALLIC, ROUGHNESS, u_env, 1.0, 0.0, 0.0);
		FOG = world_fog(true, v_world_pos, CAMERA_POSITION_WORLD);
	} else {
		ALBEDO = vec3(0.0);
		EMISSION = u_debug == 1 ? colour : vec3(v_allowance);
		FOG = vec4(0.0);
	}
}

void light() {
	if (u_debug == 0) {
		DirectLight r = world_direct(NORMAL, LIGHT, VIEW, ALBEDO, METALLIC, ROUGHNESS, LIGHT_COLOR * ATTENUATION * g_cloud, 0.0, 0.0);
		DIFFUSE_LIGHT += r.diffuse + v_translucency * ATTENUATION;
		SPECULAR_LIGHT += r.specular * 0.25;
	}
}
