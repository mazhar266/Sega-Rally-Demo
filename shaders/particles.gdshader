shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, unshaded, shadows_disabled, skip_vertex_transform;

// Dust, mud mist, tyre smoke and water spray (port of PARTICLE_VERT / PARTICLE_FRAG in
// src/particles.js): world-sized camera-facing sprites shaded as soft spheres, clipped against the
// live terrain height. One MultiMesh instance per particle.

#include "res://shaders/world_light.gdshaderinc"

uniform sampler2D sprite_tex : filter_linear, repeat_disable;
uniform sampler2D height_tex : filter_linear, repeat_disable;
uniform float u_half = 68.0;
uniform vec3 u_cam_right = vec3(1.0, 0.0, 0.0);
uniform vec3 u_cam_up = vec3(0.0, 1.0, 0.0);
uniform vec3 u_cam_fwd = vec3(0.0, 0.0, -1.0);

varying vec3 v_center;
varying vec3 v_right;
varying vec3 v_up;
varying vec3 v_tint;
varying float v_alpha;
varying float v_rot;

void vertex() {
	float size = INSTANCE_CUSTOM.x;
	v_alpha = INSTANCE_CUSTOM.y;
	v_rot = INSTANCE_CUSTOM.z;
	v_tint = COLOR.rgb;
	vec3 center = MODEL_MATRIX[3].xyz;
	v_center = center;
	v_right = u_cam_right * size * 0.5;
	v_up = u_cam_up * size * 0.5;
	vec4 view_center = VIEW_MATRIX * vec4(center, 1.0);
	VERTEX = view_center.xyz + vec3(VERTEX.x * size, VERTEX.y * size, 0.0);
	NORMAL = vec3(0.0, 0.0, 1.0);
	POSITION = PROJECTION_MATRIX * vec4(VERTEX, 1.0);
}

void fragment() {
	vec2 pc = UV - 0.5;
	float c = cos(v_rot);
	float s = sin(v_rot);
	vec2 uv = vec2(c * pc.x - s * pc.y, s * pc.x + c * pc.y) + 0.5;
	float a = texture(sprite_tex, uv).a * v_alpha;
	if (a < 0.01) {
		discard;
	}
	vec3 wp = v_center + v_right * (pc.x * 2.0) - v_up * (pc.y * 2.0);
	float th = texture(height_tex, (wp.xz + u_half) / (2.0 * u_half)).r;
	a *= smoothstep(0.0, 0.1, wp.y - th);
	if (a < 0.01) {
		discard;
	}
	// Soft sphere: x right, y up, z toward the camera
	float r2 = dot(pc, pc) * 4.0;
	vec3 n = normalize(vec3(pc.x * 2.0, -pc.y * 2.0, sqrt(max(1.0 - r2, 0.0)) * 1.3));
	vec3 n_world = normalize(u_cam_right * n.x + u_cam_up * n.y - u_cam_fwd * n.z);
	float ndl = max(dot(n_world, u_sun_dir), 0.0);
	vec3 view_dir = normalize(v_center - CAMERA_POSITION_WORLD);
	float scatter = pow(max(dot(view_dir, u_sun_dir), 0.0), 3.0);
	vec3 light = u_sky_ambient * 0.9 + u_sun_radiance * 0.22 * (0.25 + 0.55 * ndl + 0.6 * scatter);
	ALBEDO = v_tint * light;
	ALPHA = a;
	FOG = world_fog(false, v_center, CAMERA_POSITION_WORLD);
}
