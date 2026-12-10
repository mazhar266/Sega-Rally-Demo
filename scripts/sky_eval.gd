class_name SkyEval
extends Object
## GDScript mirror of the analytic sky shader (skyEvalJS in src/engine.js). Picks the sun, fog and
## ambient colours that match what the sky dome actually shows for a time-of-day preset.

const RAYLEIGH := [5.804542996261093e-6, 1.3562911419845635e-5, 3.0265902468824876e-5]
const MIE := [21.74463439139614, 22.033120454451984, 22.23461139225058]
const MIE_K := [0.14257859077121615, 0.11482288081791857, 0.10024199545029435]


static func sun_energy(zenith_cos: float) -> float:
	zenith_cos = clampf(zenith_cos, -1.0, 1.0)
	return 1000.0 * maxf(0.0, 1.0 - exp(-(1.6110731556870734 / acos(zenith_cos))))


## Returns { "rad": Vector3, "trans": Vector3 }: clear-sky radiance (compressed) and the atmospheric
## transmittance along `dir` for the scattering parameters of preset `p`.
static func evaluate(dir: Vector3, sun: Vector3, p: Dictionary) -> Dictionary:
	var zenith_angle := acos(maxf(0.0, dir.y))
	var inverse := 1.0 / (cos(zenith_angle) + 0.15 * pow(93.885 - rad_to_deg(zenith_angle), -1.253))
	var s_r := 8.4e3 * inverse
	var s_m := 1.25e3 * inverse
	var cos_theta := dir.dot(sun)
	var sun_e := sun_energy(sun.y)
	var horizon_mix := clampf(pow(1.0 - sun.y, 5.0), 0.0, 1.0)
	var r_phase := (3.0 / (16.0 * PI)) * (1.0 + pow(cos_theta * 0.5 + 0.5, 2.0))
	var gg: float = p.g * p.g
	var m_phase := (1.0 / (4.0 * PI)) * ((1.0 - gg) / pow(1.0 + gg - 2.0 * p.g * cos_theta, 1.5))
	var base := [0.0, 0.0003, 0.00075]
	var rad := Vector3.ZERO
	var trans := Vector3.ZERO
	for i in 3:
		var beta_r: float = RAYLEIGH[i] * p.rayleigh
		var beta_m: float = MIE[i] * MIE_K[i] * p.turbidity * p.mie * 1e-3
		var fex := exp(-(beta_r * s_r + beta_m * s_m))
		var scatter := (beta_r * r_phase + beta_m * m_phase) / (beta_r + beta_m)
		var lin := pow(sun_e * scatter * (1.0 - fex), 1.5)
		lin *= 1.0 + (pow(sun_e * scatter * fex, 0.5) - 1.0) * horizon_mix
		var v: float = lin * 0.012 + base[i]
		rad[i] = (3.0 * v) / (3.0 + v)
		trans[i] = fex
	return { "rad": rad, "trans": trans }
