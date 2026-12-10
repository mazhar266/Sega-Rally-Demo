// Analytic Rayleigh / Mie sky and the procedural cloud field (port of GLSL_SKY_MODEL and GLSL_CLOUDS
// from src/materials.js). Shared by the sky dome, the water, the environment bake and every world
// material's cloud shadows.
//
// These functions take and return plain values on purpose (no `out` parameters): a helper that passed
// transmittance out through skyRadiance() rendered black speckle in the sky pass on Godot 4.7.

global uniform vec3 u_sun_dir;
global uniform vec4 u_sky_params; // x: rayleigh, y: turbidity, z: mieCoefficient, w: mieG
global uniform float u_time;
global uniform float u_env_time; // simulation time of the last time-of-day change, when the environment was baked

const float SKY_EE = 1000.0;
const float SKY_CUTOFF = 1.6110731556870734;
const float SKY_RAYLEIGH_ZENITH = 8.4E3;
const float SKY_MIE_ZENITH = 1.25E3;
const float SKY_SUN_DISC_COS = 0.999956676946448443553574619906976478926848692873900859324;
const vec3 SKY_TOTAL_RAYLEIGH = vec3(5.804542996261093E-6, 1.3562911419845635E-5, 3.0265902468824876E-5);
const vec3 SKY_TOTAL_MIE = vec3(21.74463439139614, 22.03312045445198, 22.23461139225058);
const vec3 SKY_MIE_K = vec3(0.14257859077121615, 0.11482288081791857, 0.10024199545029435);

float skySunEnergy(float zenithCos) {
	zenithCos = clamp(zenithCos, -1.0, 1.0);
	return SKY_EE * max(0.0, 1.0 - exp(-(SKY_CUTOFF / acos(zenithCos))));
}

float skyMiePhase(float c, float g) {
	float gg = g * g;
	return (1.0 / (4.0 * PI)) * ((1.0 - gg) / pow(1.0 + gg - 2.0 * g * c, 1.5));
}

// Rayleigh and Mie path lengths through the atmosphere along dir (x, y).
vec2 skyPathLengths(vec3 dir) {
	float zenithAngle = acos(clamp(dir.y, 0.0, 1.0));
	float inverse = 1.0 / (cos(zenithAngle) + 0.15 * pow(93.885 - ((zenithAngle * 180.0) / PI), -1.253));
	return vec2(SKY_RAYLEIGH_ZENITH, SKY_MIE_ZENITH) * inverse;
}

vec3 skyRayleigh() {
	return SKY_TOTAL_RAYLEIGH * u_sky_params.x;
}

vec3 skyMie() {
	return SKY_TOTAL_MIE * SKY_MIE_K * u_sky_params.y * u_sky_params.z * 1E-3;
}

// Atmospheric extinction along dir: what is left of the sunlight after the atmosphere.
vec3 skyTransmittance(vec3 dir) {
	vec2 s = skyPathLengths(dir);
	return exp(-(skyRayleigh() * s.x + skyMie() * s.y));
}

// Clear-sky radiance (linear HDR).
vec3 skyRadiance(vec3 dir) {
	vec2 s = skyPathLengths(dir);
	vec3 betaR = skyRayleigh();
	vec3 betaM = skyMie();
	vec3 Fex = exp(-(betaR * s.x + betaM * s.y));
	float cosTheta = dot(dir, u_sun_dir);
	float rPhase = (3.0 / (16.0 * PI)) * (1.0 + pow(cosTheta * 0.5 + 0.5, 2.0));
	vec3 betaRTheta = betaR * rPhase;
	vec3 betaMTheta = betaM * skyMiePhase(cosTheta, u_sky_params.w);
	float sunE = skySunEnergy(u_sun_dir.y);
	vec3 scatter = (betaRTheta + betaMTheta) / (betaR + betaM);
	vec3 Lin = pow(sunE * scatter * (1.0 - Fex), vec3(1.5));
	float horizonMix = clamp(pow(1.0 - u_sun_dir.y, 5.0), 0.0, 1.0);
	Lin *= mix(vec3(1.0), pow(sunE * scatter * Fex, vec3(0.5)), horizonMix);
	// Soft compression toward an asymptote: keeps the forward-scatter aureole from flooding bloom
	vec3 radiance = Lin * 0.012 + vec3(0.0, 0.0003, 0.00075);
	return 3.0 * radiance / (3.0 + radiance);
}

// Sun disc: shape x atmospheric transmittance, scaled to a sane HDR level (keeps bloom from flooding)
vec3 skySunDisc(vec3 dir) {
	float cosTheta = dot(dir, u_sun_dir);
	float disc = smoothstep(SKY_SUN_DISC_COS, SKY_SUN_DISC_COS + 0.00002, cosTheta);
	return skyTransmittance(dir) * disc * 70.0;
}

// Procedural cloud field shared by the sky dome and the cloud-shadow term on world materials,
// so the dappled light on the ground lines up with the clouds overhead.
const float CLOUD_HEIGHT = 1500.0;

float cloudHash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453123);
}

float cloudNoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float a = cloudHash(i);
	float b = cloudHash(i + vec2(1.0, 0.0));
	float c = cloudHash(i + vec2(0.0, 1.0));
	float d = cloudHash(i + vec2(1.0, 1.0));
	return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

float cloudFbm(vec2 p) {
	float v = 0.0;
	float a = 0.5;
	for (int i = 0; i < 4; i++) {
		v += a * cloudNoise(p);
		p = mat2(vec2(1.6, 1.2), vec2(-1.2, 1.6)) * p;
		a *= 0.5;
	}
	return v;
}

// cp = cloud-plane position in units of CLOUD_HEIGHT
float cloudDensityAt(vec2 cp, float time) {
	vec2 q = cp * 3.1 + time * vec2(0.0042, 0.0019);
	float base = cloudFbm(q);
	float billow = cloudNoise(q * 4.5 + 3.7);
	return smoothstep(0.46, 0.70, base + (billow - 0.5) * 0.14);
}

float cloudDensity(vec2 cp) {
	return cloudDensityAt(cp, u_time);
}

// How far the clouds cover the dome in `dir` (they thin out toward the horizon), at `time`.
float cloudCover(vec3 dir, float time) {
	if (dir.y <= 0.0) {
		return 0.0;
	}
	float dens = cloudDensityAt(dir.xz / (dir.y + 0.08), time);
	return smoothstep(0.0, 0.3, dens) * exp(-(CLOUD_HEIGHT / dir.y) * 0.00014);
}

// The dome as the sky shader draws it: the clear-sky model with the cloud layer composited on top.
vec3 skyDome(vec3 dir, float time) {
	vec3 col = skyRadiance(dir);
	if (dir.y > 0.0) {
		float dens = cloudDensityAt(dir.xz / (dir.y + 0.08), time);
		vec3 sunLightCol = skyTransmittance(u_sun_dir) * skySunEnergy(u_sun_dir.y) * 0.012;
		float sunDot = max(dot(dir, u_sun_dir), 0.0);
		float shade = mix(1.0, 0.40, smoothstep(0.05, 0.9, dens));
		float silver = pow(sunDot, 12.0) * pow(1.0 - dens, 2.5) * 2.2;
		vec3 cloudCol = sunLightCol * (0.12 * shade + 0.25 * silver) + col * (0.35 + 0.45 * shade);
		col = mix(col, cloudCol, cloudCover(dir, time));
	}
	return col;
}

// 1.0 under clear sky, darker under a cloud: multiplies the direct sun light reaching world position p.
float cloudShadowAt(vec3 p) {
	float sy = max(u_sun_dir.y, 0.1);
	vec2 cpos = p.xz + u_sun_dir.xz * (CLOUD_HEIGHT / sy);
	vec2 cp = cpos / (CLOUD_HEIGHT + 0.08 * length(cpos));
	return 1.0 - cloudDensity(cp) * 0.62;
}
