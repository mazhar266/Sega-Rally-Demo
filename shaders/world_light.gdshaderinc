// Lighting shared by everything under the sky: aerial fog, hemisphere fill, cloud shadows, the sun
// and the headlight cone, on the lighting model of the web version's patched three.js r165 materials
// (lights_physical_pars_fragment.glsl.js of the three.js source).
//
// Engine facts this builds on (reproduced by debug/p_*.gdshader): inside a custom light() the engine
// multiplies DIFFUSE_LIGHT by ALBEDO * ( 1.0 - METALLIC ) and takes SPECULAR_LIGHT as is; helper
// functions cannot read built-ins, so every shader hands this file the world-space vectors it needs.
// World materials switch the engine's own ambient light off (render_mode ambient_light_disabled):
// their image-based lighting is three.js' maths on the environment atlas that env_bake.gdshader makes.

#include "res://shaders/sky_model.gdshaderinc"

global uniform vec3 u_sun_radiance;
global uniform vec3 u_sky_ambient;
global uniform vec3 u_hemi_sky;
global uniform vec3 u_hemi_ground;
global uniform vec3 u_fog_color;
global uniform vec3 u_fog_color_sun;
global uniform float u_fog_density;
global uniform float u_ibl; // scales the image-based lighting; 0 in the harness's hemisphere-only view
global uniform vec3 u_headlight_pos;
global uniform vec3 u_headlight_dir;
global uniform vec4 u_headlight; // x: on, y: cone cosine, z: penumbra cosine, w: intensity

// The web version's environment map (a PMREM of its sky dome over a dull ground disc): one row per
// blur level, blurriest first. Bound to every world material by scripts/rally.gd.
uniform sampler2D env_atlas : filter_linear, repeat_enable;
const float ENV_ROWS = 11.0;
const float ENV_ROW_HEIGHT = 128.0;

// Every world material fills these in vertex().
varying vec3 v_world_pos;
varying vec3 v_world_normal;
varying float g_geometry_roughness; // every lit shader sets this in fragment(), see geometry_roughness()

// three.js anti-aliases its specular highlights (lights_physical_fragment): both roughnesses grow by
// the normal's change per screen pixel. Call it with the interpolated NORMAL before any normal map
// replaces it.
float geometry_roughness(vec3 view_normal) {
	vec3 dxy = max(abs(dFdx(view_normal)), abs(dFdy(view_normal)));
	return max(max(dxy.x, dxy.y), dxy.z);
}

// three.js keeps roughness at or above 0.0525 (the base mip of its environment map) and adds the above.
float widened_roughness(float roughness) {
	return clamp(max(roughness, 0.0525) + g_geometry_roughness, 0.0, 1.0);
}

const vec3 HEADLIGHT_COLOR = vec3(1.0, 0.913, 0.672); // '#fff5d6' in linear space

struct DirectLight {
	vec3 diffuse; // without albedo and metalness: the engine applies those to DIFFUSE_LIGHT
	vec3 specular;
	vec3 clearcoat;
};

// three.js BRDF_GGX: GGX distribution with the roughness squared as its alpha, Schlick's Fresnel in
// Epic's exponential form, correlated Smith visibility. v and l point away from the surface.
vec3 brdf_ggx(vec3 l, vec3 v, vec3 n, vec3 f0, float f90, float roughness) {
	float alpha = roughness * roughness;
	float a2 = alpha * alpha;
	vec3 h = normalize(l + v);
	float dot_nl = clamp(dot(n, l), 0.0, 1.0);
	float dot_nv = clamp(dot(n, v), 0.0, 1.0);
	float dot_nh = clamp(dot(n, h), 0.0, 1.0);
	float dot_vh = clamp(dot(v, h), 0.0, 1.0);
	float fresnel = exp2((-5.55473 * dot_vh - 6.98316) * dot_vh);
	vec3 f = f0 * (1.0 - fresnel) + vec3(f90 * fresnel);
	float gv = dot_nl * sqrt(a2 + (1.0 - a2) * dot_nv * dot_nv);
	float gl = dot_nv * sqrt(a2 + (1.0 - a2) * dot_nl * dot_nl);
	float vis = 0.5 / max(gv + gl, 1e-5);
	float denom = dot_nh * dot_nh * (a2 - 1.0) + 1.0;
	float d = a2 / (PI * denom * denom);
	return f * (vis * d);
}

// What a clearcoat lets through to the layer under it: three.js ends its physical materials with
// outgoingLight * (1.0 - clearcoat * Fcc), Fcc being the coat interface's Fresnel (f0 0.04, f90 1).
float coat_shielding(vec3 n, vec3 v, float clearcoat) {
	float dot_nv = clamp(dot(n, v), 0.0, 1.0);
	float fresnel = exp2((-5.55473 * dot_nv - 6.98316) * dot_nv);
	return 1.0 - clamp(clearcoat, 0.0, 1.0) * (0.04 * (1.0 - fresnel) + fresnel);
}

// RE_Direct_Physical for a punctual light of the given radiance (sun, headlight): Lambert diffuse plus
// the GGX specular of the base layer and, under a clearcoat, the coat's own near-mirror lobe.
DirectLight world_direct(vec3 n, vec3 l, vec3 v, vec3 albedo, float metallic, float roughness, vec3 radiance, float clearcoat, float clearcoat_roughness) {
	DirectLight r;
	float dot_nl = clamp(dot(n, l), 0.0, 1.0);
	vec3 irradiance = dot_nl * radiance;
	float rough = widened_roughness(roughness);
	float coat_rough = widened_roughness(clearcoat_roughness);
	r.diffuse = irradiance / PI;
	r.specular = irradiance * brdf_ggx(l, v, n, mix(vec3(0.04), albedo, metallic), 1.0, rough);
	r.clearcoat = vec3(0.0);
	if (clearcoat > 0.0) {
		r.clearcoat = irradiance * brdf_ggx(l, v, n, vec3(0.04), 1.0, coat_rough) * clearcoat;
		// the base layer is seen through the coat
		float shield = coat_shielding(n, v, clearcoat);
		r.diffuse *= shield;
		r.specular *= shield;
	}
	return r;
}

// --- Environment -----------------------------------------------------------------------------------

// three.js roughnessToMip, in atlas rows: material roughness -> blur level (0 = blurriest, 10 = sharp).
float env_level(float roughness) {
	if (roughness >= 0.8) {
		return (1.0 - roughness) * 5.0;
	}
	if (roughness >= 0.4) {
		return (0.8 - roughness) * 7.5 + 1.0;
	}
	if (roughness >= 0.305) {
		return (0.4 - roughness) / 0.095 + 4.0;
	}
	if (roughness >= 0.21) {
		return (0.305 - roughness) / 0.095 + 5.0;
	}
	return 2.0 - 2.0 * log2(1.16 * roughness);
}

// Blur sigma (radians) baked into each row: PMREMGenerator's per-mip sigmas.
float env_blur(int row) {
	if (row <= 0) {
		return 0.582;
	}
	if (row == 1) {
		return 0.526;
	}
	if (row == 2) {
		return 0.446;
	}
	if (row == 3) {
		return 0.35;
	}
	if (row == 4) {
		return 0.215;
	}
	if (row == 5) {
		return 0.125;
	}
	if (row == 6) {
		return 0.0625;
	}
	if (row == 7) {
		return 0.03125;
	}
	if (row == 8) {
		return 0.015625;
	}
	if (row == 9) {
		return 0.0078125;
	}
	return 0.0;
}

vec3 env_sample(vec3 dir, float row) {
	float u = atan(dir.z, dir.x) / (2.0 * PI) + 0.5;
	// texel centres span the row: pole to pole in ENV_ROW_HEIGHT - 1 steps
	float v = (row + (clamp(acos(clamp(dir.y, -1.0, 1.0)) / PI * (ENV_ROW_HEIGHT - 1.0), 0.0, ENV_ROW_HEIGHT - 1.0) + 0.5) / ENV_ROW_HEIGHT) / ENV_ROWS;
	return texture(env_atlas, vec2(u, v)).rgb;
}

// Prefiltered environment radiance for a surface of `roughness` (three.js getIBLRadiance): the
// reflection is bent toward the normal and two blur levels are mixed. The sun disc is smaller than a
// texel of the atlas, so it is added analytically, blurred with the level's sigma.
vec3 env_radiance(vec3 refl, vec3 n, float roughness) {
	vec3 dir = normalize(mix(refl, n, roughness * roughness));
	float level = clamp(env_level(roughness), 0.0, ENV_ROWS - 1.0);
	float lo = floor(level);
	float hi = min(lo + 1.0, ENV_ROWS - 1.0);
	float blend = level - lo;
	vec3 col = mix(env_sample(dir, lo), env_sample(dir, hi), blend);
	float sigma = mix(env_blur(int(lo)), env_blur(int(hi)), blend);
	// disc of 0.54 degrees radius and radiance 70 x transmittance: its flux spread by a Gaussian
	float se = sqrt(sigma * sigma + 0.0000441);
	float theta2 = max(2.0 * (1.0 - clamp(dot(dir, u_sun_dir), -1.0, 1.0)), 0.0);
	return col + skyTransmittance(u_sun_dir) * (0.01946 / (2.0 * PI * se * se)) * exp(-theta2 / (2.0 * se * se));
}

// three.js DFGApprox: pre-integrated Fresnel x visibility of a GGX lobe (x: f0 term, y: f90 term).
vec2 dfg_approx(float dot_nv, float roughness) {
	vec4 r = roughness * vec4(-1.0, -0.0275, -0.572, 0.022) + vec4(1.0, 0.0425, 1.04, -0.04);
	float a004 = min(r.x * r.x, exp2(-9.28 * dot_nv)) * r.x + r.y;
	return vec2(-1.04, 1.04) * a004 + r.zw;
}

// three.js RE_IndirectSpecular_Physical: environment BRDF with Fdez-Agüera's multiscattering, whose
// specular share is taken out of the diffuse, plus the clearcoat's reflection. `env` is the web
// scene's environmentIntensity. Returns light to add to the pixel as it is.
vec3 ibl_light(vec3 n, vec3 v, vec3 albedo, float metallic, float roughness, float env, float clearcoat, float clearcoat_roughness) {
	float dot_nv = clamp(dot(n, v), 0.0, 1.0);
	float rough = widened_roughness(roughness);
	vec2 fab = dfg_approx(dot_nv, rough);
	vec3 f0 = mix(vec3(0.04), albedo, metallic);
	vec3 fss_ess = f0 * fab.x + vec3(fab.y);
	float ems = 1.0 - (fab.x + fab.y);
	vec3 favg = f0 + (1.0 - f0) * 0.047619; // 1 / 21
	vec3 fms = fss_ess * favg / (1.0 - ems * favg);
	vec3 single_scatter = fss_ess;
	vec3 multi_scatter = fms * ems;
	vec3 total_scattering = single_scatter + multi_scatter;
	vec3 refl = reflect(-v, n);
	vec3 radiance = env_radiance(refl, n, rough) * env;
	// getIBLIrradiance is PI x the blurriest level; every use of it below is cosine weighted (x 1 / PI)
	vec3 cw_irradiance = env_sample(n, 0.0) * env;
	vec3 light = radiance * single_scatter + multi_scatter * cw_irradiance;
	light += albedo * (1.0 - metallic) * (1.0 - max(max(total_scattering.r, total_scattering.g), total_scattering.b)) * cw_irradiance;
	if (clearcoat > 0.0) {
		// the base layer is seen through the coat
		light *= coat_shielding(n, v, clearcoat);
		float coat_rough = widened_roughness(clearcoat_roughness);
		vec2 cc_fab = dfg_approx(dot_nv, coat_rough);
		light += env_radiance(refl, n, coat_rough) * env * (vec3(0.04) * cc_fab.x + vec3(cc_fab.y)) * clearcoat;
	}
	return light;
}

// --- Fill light ------------------------------------------------------------------------------------

// Hemisphere fill light (three.js HemisphereLight): irradiance to multiply with albedo / PI.
vec3 hemisphere_irradiance(vec3 normal_world) {
	return mix(u_hemi_ground, u_hemi_sky, 0.5 * normal_world.y + 0.5);
}

// Rally spotlights, with the three.js SpotLight maths: soft cone (smoothstep over the penumbra),
// decay 1.3, 48 m range. Returns radiance arriving at world_pos, or zero when the lights are off.
vec3 headlight_radiance(vec3 world_pos) {
	if (u_headlight.x < 0.5) {
		return vec3(0.0);
	}
	vec3 to_light = u_headlight_pos - world_pos;
	float dist = length(to_light);
	float cos_dir = dot(-to_light / max(dist, 1e-3), u_headlight_dir);
	float cone = smoothstep(u_headlight.y, u_headlight.z, cos_dir);
	float falloff = 1.0 / max(pow(dist, 1.3), 0.01);
	falloff *= pow(clamp(1.0 - pow(dist / 48.0, 4.0), 0.0, 1.0), 2.0);
	return HEADLIGHT_COLOR * (u_headlight.w * cone * falloff);
}

// Everything a world material receives except the sun: hemisphere fill, image-based lighting and the
// headlight cone. Call it in fragment() once ALBEDO, METALLIC, ROUGHNESS and the normal are final and
// add the result to EMISSION. `ao` scales the indirect light only (the terrain carries its own).
vec3 world_fill_light(vec3 n, vec3 world_pos, vec3 cam_pos, vec3 albedo, float metallic, float roughness, float env, float ao, float clearcoat, float clearcoat_roughness) {
	vec3 v = normalize(cam_pos - world_pos);
	vec3 light = (albedo * (1.0 - metallic) * hemisphere_irradiance(n) / PI * coat_shielding(n, v, clearcoat) + ibl_light(n, v, albedo, metallic, roughness, env, clearcoat, clearcoat_roughness) * u_ibl) * ao;
	vec3 hl = headlight_radiance(world_pos);
	if (dot(hl, hl) > 0.0) {
		DirectLight h = world_direct(n, normalize(u_headlight_pos - world_pos), v, albedo, metallic, roughness, hl, clearcoat, clearcoat_roughness);
		light += albedo * (1.0 - metallic) * h.diffuse + h.specular + h.clearcoat;
	}
	return light;
}

// Aerial perspective toward / away from the sun: (colour, amount). World materials pass true to
// let the fog thin out above the ground; water and spray use the plain distance term.
vec4 world_fog(bool height_thinning, vec3 world_pos, vec3 cam_pos) {
	float dist = length(world_pos - cam_pos);
	float f = 1.0 - exp(-u_fog_density * u_fog_density * dist * dist);
	if (height_thinning) {
		f *= exp(-max(world_pos.y, 0.0) * 0.011);
	}
	vec3 vdir = (world_pos - cam_pos) / max(dist, 1e-3);
	float sun_amt = pow(max(dot(vdir, u_sun_dir), 0.0), 5.0);
	return vec4(mix(u_fog_color, u_fog_color_sun, sun_amt), clamp(f, 0.0, 1.0));
}

// Sunlight wrapping around thin leaf planes (so bushes never go black) + backlit translucency.
// Returns what to add to DIFFUSE_LIGHT; the engine multiplies it by the leaf albedo.
vec3 foliage_translucency(vec3 normal_world, vec3 world_pos, vec3 cam_pos) {
	float ndl = dot(normal_world, u_sun_dir);
	float wrap = pow(clamp(ndl * 0.5 + 0.5, 0.0, 1.0), 1.5) * (1.0 - max(ndl, 0.0));
	vec3 view_dir = normalize(cam_pos - world_pos);
	float toward_sun = max(dot(view_dir, -u_sun_dir), 0.0);
	// Sunlight shining through thin leaves: warm yellow-green glow when shooting into the sun
	return u_sun_radiance * (wrap * 0.3 + vec3(1.0, 1.15, 0.55) * pow(toward_sun, 2.2) * 0.55);
}

// three.js' own FogExp2, the only fog of the materials the web version never patched (car glass, lamps and
// plate, banners): the plain fog colour, by distance along the view axis.
vec4 engine_fog(float view_depth) {
	return vec4(u_fog_color, 1.0 - exp(-u_fog_density * u_fog_density * view_depth * view_depth));
}
