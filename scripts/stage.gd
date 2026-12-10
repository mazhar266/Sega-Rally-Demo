class_name Stage
extends Node3D
## Sky, sun and fog (port of the renderer, sky and time-of-day lighting in src/engine.js).
## Colours that match the sky come from SkyEval, the GDScript mirror of the sky shader.

const ENV_WIDTH := 256   # texels per blur level of the environment atlas
const ENV_LEVELS := 11   # one per PMREM mip of the web version, blurriest first
const SHADOW_RANGE := 50.0   # metres; with the atlas size it sets the shadow texel size

var environment := Environment.new()
var sun := DirectionalLight3D.new()
var sun_dir := Vector3.UP
var sun_color := Vector3.ONE   # linear, atmospheric transmittance along the sun ray
var preset := {}
var sun_enabled := true

var _env_bake: SubViewport
var env_texture: ViewportTexture   # the baked environment, bound to every world material


func _ready() -> void:
	environment.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	var sky_material := ShaderMaterial.new()
	sky_material.shader = preload("res://shaders/sky.gdshader")
	sky.sky_material = sky_material
	sky.process_mode = Sky.PROCESS_MODE_REALTIME
	sky.radiance_size = Sky.RADIANCE_SIZE_256
	environment.sky = sky
	# Sky light stands in for the PMREM environment of the web version (the energy is baked into the radiance
	# map by sky.gdshader, because the engine ignores it for sky-lit ambient); tonemapping happens in the grade
	# (world materials switch the engine's ambient off: their image-based lighting comes from env_bake)
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	environment.ambient_light_sky_contribution = 1.0
	environment.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	environment.tonemap_exposure = 1.0
	environment.tonemap_white = 1.0
	environment.fog_enabled = false
	# no engine glow: the web version's UnrealBloom is reproduced by scripts/bloom.gd
	environment.glow_enabled = false

	var world := WorldEnvironment.new()
	world.name = "WorldEnvironment"
	world.environment = environment
	add_child(world)

	sun.name = "Sun"
	sun.shadow_enabled = true   # lights cast no shadows unless switched on
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
	sun.directional_shadow_max_distance = SHADOW_RANGE
	sun.directional_shadow_fade_start = 1.0   # the web version's shadows do not fade with distance
	# The web version offsets its shadow lookups by 0.126 m toward the light and 0.035 m along the
	# surface normal, and filters over one shadow texel. Godot scales the first with blur x filter
	# radius (0.5 x 2 for Soft Medium here) and takes the second in texels (5.9 cm at 50 m, 2048 px).
	sun.shadow_bias = 0.126
	sun.shadow_normal_bias = 0.6
	sun.shadow_blur = 0.5
	add_child(sun)

	_build_environment_bake()
	apply_time_of_day()
	Config.time_of_day_changed.connect(func(_name: String) -> void: apply_time_of_day())
	Config.quality_changed.connect(func(_name: String) -> void: apply_quality())
	apply_quality()


# The web version convolved its sky dome (over a dull ground disc) into a PMREM whenever the time of
# day changed, and lit every material from it. The same environment is drawn into an atlas of blurred
# rows here (shaders/env_bake.gdshader); world_light.gdshaderinc evaluates it like three.js did.
func _build_environment_bake() -> void:
	_env_bake = SubViewport.new()
	_env_bake.name = "EnvBake"
	_env_bake.disable_3d = true
	_env_bake.use_hdr_2d = true
	_env_bake.size = Vector2i(ENV_WIDTH, ENV_LEVELS * ENV_WIDTH / 2)
	_env_bake.render_target_update_mode = SubViewport.UPDATE_DISABLED
	var rect := ColorRect.new()
	rect.name = "Atlas"
	rect.size = Vector2(_env_bake.size)
	var material := ShaderMaterial.new()
	material.shader = preload("res://shaders/env_bake.gdshader")
	rect.material = material
	_env_bake.add_child(rect)
	add_child(_env_bake)
	env_texture = _env_bake.get_texture()


func set_bake_debug(mode: int) -> void:
	(_env_bake.get_node("Atlas").material as ShaderMaterial).set_shader_parameter("u_debug", mode)


## Draws the environment with the clouds frozen at `time`, like the web version's bake.
func bake_environment(time: float) -> void:
	RenderingServer.global_shader_parameter_set("u_env_time", time)
	_env_bake.render_target_update_mode = SubViewport.UPDATE_ONCE


## Unit vector pointing at the sun for a time-of-day preset (azimuth 0 faces +Z).
static func sun_direction(p: Dictionary) -> Vector3:
	var elevation := deg_to_rad(p.elevation)
	var azimuth := deg_to_rad(p.azimuth)
	return Vector3(cos(elevation) * sin(azimuth), sin(elevation), cos(elevation) * cos(azimuth)).normalized()


## Sunlight colour = atmospheric transmittance along the sun ray (orange when low); fog, ambient and
## environment colours are read off the same sky model the dome renders with.
func apply_time_of_day() -> void:
	preset = Config.preset()
	sun_dir = sun_direction(preset)
	# The light points along -u_sun_dir; its transform is only a direction, shadows follow the camera
	sun.look_at_from_position(Vector3.ZERO, -sun_dir)

	var sun_eval: Dictionary = SkyEval.evaluate(sun_dir, sun_dir, preset)
	var t_max := maxf(maxf(sun_eval.trans.x, sun_eval.trans.y), maxf(sun_eval.trans.z, 1e-4))
	sun_color = sun_eval.trans / t_max
	sun.light_color = Color(sun_color.x, sun_color.y, sun_color.z).linear_to_srgb()
	sun.light_energy = preset.sun_intensity / PI if sun_enabled else 0.0

	var away := Vector3(-sun_dir.x, 0.03, -sun_dir.z).normalized()
	var toward := Vector3(sun_dir.x, 0.03, sun_dir.z).normalized()
	var up: Vector3 = SkyEval.evaluate(Vector3.UP, sun_dir, preset).rad
	var hemi: float = preset.hemi_intensity
	var ground_energy: float = 0.35 + 0.65 * preset.sun_intensity / 7.5

	var set := func(name: String, value: Variant) -> void:
		RenderingServer.global_shader_parameter_set(name, value)
	set.call("u_sun_dir", sun_dir)
	set.call("u_sky_params", Vector4(preset.rayleigh, preset.turbidity, preset.mie, preset.g))
	set.call("u_sun_radiance", sun_color * preset.sun_intensity)
	set.call("u_sky_ambient", up)
	set.call("u_hemi_sky", up * hemi)
	set.call("u_hemi_ground", Vector3(0.34, 0.25, 0.16) * sun_color * hemi)
	set.call("u_env_intensity", preset.env_intensity)
	set.call("u_env_ground", Vector3(0.14, 0.11, 0.06) * sun_color * ground_energy)
	set.call("u_fog_color", SkyEval.evaluate(away, sun_dir, preset).rad * 0.8)
	set.call("u_fog_color_sun", SkyEval.evaluate(toward, sun_dir, preset).rad * 0.85)
	set.call("u_fog_density", preset.fog_density)


func apply_quality() -> void:
	var q := Config.quality_preset()
	RenderingServer.directional_shadow_atlas_set_size(q.shadow, true)
