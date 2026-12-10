extends Node3D
## SEGA RALLY // Mud & Terrain: world assembly, input and the main loop (port of src/main.js).
## The 3D stage renders into an HDR SubViewport; the grading pass on top tone maps it and the HUD
## sits above that.

@onready var _stage_view: SubViewport = $SubViewport
@onready var _stage: Stage = $SubViewport/Stage
@onready var _camera: CameraRig = $SubViewport/Cam

var terrain: TerrainSystem
var water: WaterSystem
var scenery: ScenerySystem
var particles: ParticleEngine
var car: RallyCar
var rally_audio: RallyAudio
var hud: Hud

var _grade: ShaderMaterial
var _bloom: UnrealBloom
var _bloom_enabled := true   # the harness turns it off for raw-lighting comparisons
var _sim_time := 0.0
var _lens_wet := 0.0
var _frame_times := PackedFloat32Array()
var _last_quality_check := 2.0
var _last_step_down := -100.0
var _quality_locked := false
var _fixed_dt := 0.0
var _cost_ms := 0.0   # script time of the last frame, read by debug/harness.gd
var harness_input := {}   # driving input set by debug/harness.gd; empty means "read the keyboard"


func _ready() -> void:
	_grade = ($Post/Grade as ColorRect).material as ShaderMaterial
	_grade.set_shader_parameter("scene_tex", _stage_view.get_texture())
	_grade.set_shader_parameter("droplets_tex", Assets.texture("lens_droplets.png"))
	# the web version's bloom is its own chain of blurred frame copies; the engine's glow looks different
	_bloom = UnrealBloom.new(_stage_view.get_texture())
	add_child(_bloom)
	_grade.set_shader_parameter("bloom_tex", _bloom.texture)

	# The world lives inside the 3D SubViewport, in a world of its own: sharing the root viewport's
	# world made the root draw the scene a second time from a default camera, and the sun's shadow map
	# was fitted to that camera instead of the game's.
	_stage_view.own_world_3d = true
	terrain = TerrainSystem.new()
	_stage.add_child(terrain)
	water = WaterSystem.new(terrain)
	_stage.add_child(water)
	scenery = ScenerySystem.new(terrain)
	_stage.add_child(scenery)
	particles = ParticleEngine.new(terrain)
	_stage.add_child(particles)
	car = RallyCar.new(terrain)
	_stage.add_child(car)
	rally_audio = RallyAudio.new()
	add_child(rally_audio)
	hud = Hud.new()
	hud.car = car
	add_child(hud)
	hud.camera_cycle_requested.connect(cycle_camera)
	hud.reset_car_requested.connect(func() -> void: car.reset_transform())
	hud.reset_terrain_requested.connect(_reset_terrain)
	hud.wash_car_requested.connect(func() -> void: car.reset_mud())
	hud.audio_toggle_requested.connect(toggle_audio)
	hud.quality_picked.connect(func() -> void: _quality_locked = true)

	_camera.car = car
	_camera.terrain = terrain
	_camera.snap()

	Config.time_of_day_changed.connect(func(_name: String) -> void: _apply_grade_preset())
	Config.quality_changed.connect(func(_name: String) -> void: _apply_quality())
	_apply_grade_preset()
	_apply_quality()
	_resize()
	get_tree().root.size_changed.connect(_resize)
	_apply_args()
	_bind_environment()
	# The web version bakes its environment map when the time of day is set: at boot with the clouds
	# of its first frame, later with those of the moment the preset changed.
	_stage.bake_environment(0.0)
	Config.time_of_day_changed.connect(func(_name: String) -> void: _stage.bake_environment(_sim_time))


## Hand every world material the baked environment (the env_atlas uniform of world_light.gdshaderinc).
func _bind_environment() -> void:
	var texture: Texture2D = _stage.env_texture
	var stack: Array[Node] = [self]
	while not stack.is_empty():
		var node: Node = stack.pop_back()
		stack.append_array(node.get_children())
		if node is GeometryInstance3D:
			var geo := node as GeometryInstance3D
			var materials: Array[Material] = [geo.material_override]
			if geo is MeshInstance3D:
				var mesh_instance := geo as MeshInstance3D
				if mesh_instance.mesh != null:
					for surface in mesh_instance.mesh.get_surface_count():
						materials.append(mesh_instance.get_surface_override_material(surface))
			for material in materials:
				if material is ShaderMaterial:
					(material as ShaderMaterial).set_shader_parameter("env_atlas", texture)


## The ruts fill in at once, the road under the car with them: the body is set back on its tyres.
func _reset_terrain() -> void:
	terrain.reset_deformation()
	car.reseat()


func cycle_camera() -> void:
	var index := (Config.CAMERA_MODES.find(Config.camera_mode) + 1) % Config.CAMERA_MODES.size()
	Config.camera_mode = Config.CAMERA_MODES[index]


func toggle_audio() -> void:
	Config.audio_enabled = not Config.audio_enabled
	rally_audio.toggle(Config.audio_enabled)
	hud._sync_controls()


func _apply_grade_preset() -> void:
	var p := Config.preset()
	_grade.set_shader_parameter("u_exposure", p.exposure)
	_grade.set_shader_parameter("u_saturation", p.saturation)
	_grade.set_shader_parameter("u_contrast", p.contrast)
	_grade.set_shader_parameter("u_split_tone", p.split_tone)
	_grade.set_shader_parameter("u_tint", Vector3(p.tint[0], p.tint[1], p.tint[2]))
	_grade.set_shader_parameter("u_sun_color", _stage.sun_color * 2.2)
	_bloom.strength = p.bloom
	_bloom.apply_parameters()


func _apply_quality() -> void:
	var q := Config.quality_preset()
	_stage_view.msaa_3d = q.msaa
	_bloom.enabled = q.bloom and _bloom_enabled
	_bloom.apply_parameters()


func _resize() -> void:
	var size := DisplayServer.window_get_size()
	_stage_view.size = size
	_grade.set_shader_parameter("u_resolution", Vector2(size))
	_bloom.rebuild(_stage_view.get_texture())
	_grade.set_shader_parameter("bloom_tex", _bloom.texture)


## Test-harness switches (after "--" on the command line): time=Dawn quality=Ultra livery=...
## cam=x,y,z,look_x,look_y,look_z[,fov] pins a free camera, hud=0 hides the interface, lens=0 and
## glow=0 switch the lens effects / bloom off, dt=0.0166667 fixes the simulation step,
## hudopen=<titles> opens those folders of the sandbox panel, tire=<bar> sets the tyre pressure,
## spawn=x,z,yaw starts the car somewhere else and camera=<mode> picks a camera.
func _apply_args() -> void:
	for arg in OS.get_cmdline_user_args():
		var kv := arg.split("=", true, 1)
		if kv.size() != 2:
			continue
		match kv[0]:
			"time":
				Config.time_of_day = kv[1]
			"quality":
				_quality_locked = true
				Config.quality = kv[1]
			"livery":
				Config.livery = kv[1]
			"tire":
				# cold tyre pressure in bar
				Config.tire_pressure = float(kv[1])
			"camera":
				Config.camera_mode = kv[1]
			"spawn":
				# x,z,yaw in metres and radians: stand the car elsewhere (a reset goes back there too)
				var at := kv[1].split_floats(",")
				Config.level.spawn = {"x": at[0], "z": at[1], "yaw": at[2]}
				car.reset_transform()
				_camera.snap()
			"hud":
				hud.set_shown(kv[1] != "0")
			"hudopen":
				# folders of the sandbox panel to open, by title
				for title in kv[1].split(","):
					hud.set_folder_open(title.strip_edges(), true)
			"lens":
				Config.lens_effects = kv[1] != "0"
			"glow":
				_bloom_enabled = kv[1] != "0"
				_apply_quality()
			"dt":
				_fixed_dt = float(kv[1])
			"debug":
				_apply_debug(kv[1])
			"lights":
				Config.headlights = kv[1] != "0"
			"bias":
				# shadow bias,shadow normal bias (calibration runs)
				var b := kv[1].split_floats(",")
				_stage.sun.shadow_bias = b[0]
				_stage.sun.shadow_normal_bias = b[1]
			"fdebug":
				# leaf shader inspection views (see foliage.gdshader)
				for material in scenery._materials_by_env:
					if (material as ShaderMaterial).shader.resource_path.ends_with("foliage.gdshader"):
						(material as ShaderMaterial).set_shader_parameter("u_debug", int(kv[1]))
			"srange":
				_stage.sun.directional_shadow_max_distance = float(kv[1])
			"sfade":
				_stage.sun.directional_shadow_fade_start = float(kv[1])
			"sfilter":
				# 0 hard .. 5 ultra soft shadow filtering, whatever the project says
				RenderingServer.directional_soft_shadow_filter_set_quality(int(kv[1]))
			"sblur":
				_stage.sun.shadow_blur = float(kv[1])
			"bakedebug":
				_stage.set_bake_debug(int(kv[1]))
			"msaa":
				# 0, 2, 4 or 8 samples, whatever the quality preset says
				_stage_view.msaa_3d = [Viewport.MSAA_DISABLED, Viewport.MSAA_2X, Viewport.MSAA_4X, Viewport.MSAA_8X][int(kv[1]) / 2]
			"shadowview":
				# draw the directional shadow atlas instead of the scene (0 off, 1 atlas, 2 as cascade overlay)
				_stage_view.debug_draw = [SubViewport.DEBUG_DRAW_DISABLED, SubViewport.DEBUG_DRAW_DIRECTIONAL_SHADOW_ATLAS, SubViewport.DEBUG_DRAW_PSSM_SPLITS][int(kv[1])]
			"cam":
				var v := kv[1].split_floats(",")
				if v.size() >= 6:
					_camera.free_mode = true
					_camera.position = Vector3(v[0], v[1], v[2])
					_camera.free_look = Vector3(v[3], v[4], v[5])
					_camera.free_fov = v[6] if v.size() > 6 else 40.0


## Diagnostic views for comparing against the browser build term by term.
##   debug=sunonly / iblonly / hemionly  keep one light source (direct sun, sky image light, hemisphere fill)
##   debug=noshadow / sunoff / nofog     switch the sun's shadows, the whole sun or the fog off
##   debug=terrain_only                  hide everything but the terrain
##   debug=pbr / ambient / albedo        swap every surface for the game's white PBR shader, a plain engine-lit
##                                         white one, or an unlit vertex-colour view
##   debug=terrain_1..20                 the terrain shader's unlit inspection views (see terrain.gdshader)
## Flags combine with "+"; the last one picks the view.
func _apply_debug(spec: String) -> void:
	var flags := spec.split("+")
	for mode in flags:
		_apply_debug_flags(mode)
	_apply_debug_view(flags[flags.size() - 1])


func _apply_debug_flags(mode: String) -> void:
	if mode == "noshadow":
		_stage.sun.shadow_enabled = false
	if mode == "terrain_only":
		for system: Node3D in [water, scenery, particles, car]:
			system.visible = false
	if mode == "sunonly" or mode == "hemionly":
		RenderingServer.global_shader_parameter_set("u_ibl", 0.0)
	if mode == "sunonly" or mode == "iblonly":
		for name in ["u_hemi_sky", "u_hemi_ground"]:
			RenderingServer.global_shader_parameter_set(name, Vector3.ZERO)
	if mode == "iblonly" or mode == "hemionly" or mode == "sunoff":
		_stage.sun_enabled = false
		_stage.apply_time_of_day()
	if mode == "nofog":
		RenderingServer.global_shader_parameter_set("u_fog_density", 0.0)


func _apply_debug_view(mode: String) -> void:
	if mode.begins_with("terrain_"):
		terrain._material.set_shader_parameter("u_debug", int(mode.trim_prefix("terrain_")))
		return
	if not mode in ["pbr", "ambient", "albedo"]:
		return
	var debug_material := ShaderMaterial.new()
	if mode == "pbr":
		debug_material.shader = load("res://shaders/pbr.gdshader")
	else:
		var debug_shader := Shader.new()
		if mode == "ambient":
			debug_shader.code = "shader_type spatial;\nrender_mode cull_disabled;\nvoid fragment() {\n\tALBEDO = vec3(1.0);\n\tROUGHNESS = 1.0;\n\tMETALLIC = 0.0;\n}\n"
		else:
			debug_shader.code = "shader_type spatial;\nrender_mode unshaded;\nvoid fragment() {\n\tALBEDO = COLOR.rgb * vec3(1.0, 0.5, 0.25);\n}\n"
		debug_material.shader = debug_shader
	var stack: Array[Node] = [self]
	while not stack.is_empty():
		var node: Node = stack.pop_back()
		stack.append_array(node.get_children())
		if node is GeometryInstance3D:
			(node as GeometryInstance3D).material_override = debug_material


func _drive_input() -> Dictionary:
	# A scripted run must not see whatever is typed on the keyboard while its window is open.
	if not harness_input.is_empty():
		return harness_input
	return {
		"up": Input.is_action_pressed("throttle"),
		"down": Input.is_action_pressed("brake"),
		"left": Input.is_action_pressed("steer_left"),
		"right": Input.is_action_pressed("steer_right"),
		"handbrake": Input.is_action_pressed("handbrake"),
	}


func _handle_keys() -> void:
	if Input.is_action_just_pressed("camera"):
		cycle_camera()
	if Input.is_action_just_pressed("reset_car"):
		car.reset_transform()
	if Input.is_action_just_pressed("reset_terrain"):
		_reset_terrain()
	if Input.is_action_just_pressed("toggle_audio"):
		toggle_audio()
	if Input.is_action_just_pressed("toggle_hud"):
		hud.toggle_hud()


func _process(delta: float) -> void:
	var started := Time.get_ticks_usec()
	var dt := _fixed_dt if _fixed_dt > 0.0 else minf(delta, 0.04)
	_sim_time += dt
	var elapsed := _sim_time
	RenderingServer.global_shader_parameter_set("u_time", elapsed)
	_handle_keys()

	var stats: Dictionary = car.update_car(dt, _drive_input(), water, particles, scenery, elapsed)
	particles.update_particles(dt, _camera)
	scenery.update(car.pos, car.vel, car.transform.basis)
	terrain.flush()
	rally_audio.update_audio(stats, dt)
	if stats.backfire:
		rally_audio.pop()

	_camera.update_rig(dt, stats, elapsed)

	# Lens wetness builds while splashing through water and dries off slowly
	var speed_factor := clampf(stats.total_speed / 30.0, 0.0, 1.0)
	if stats.max_water > 0.03 and stats.total_speed > 4.0:
		_lens_wet = minf(1.0, _lens_wet + dt * 1.8)
	else:
		_lens_wet = maxf(0.0, _lens_wet - dt * 0.35)
	_grade.set_shader_parameter("u_lens_wet", _lens_wet)
	_grade.set_shader_parameter("u_time", elapsed)
	_grade.set_shader_parameter("u_speed", speed_factor)
	var flare: float = Config.FLARE_STRENGTH.get(Config.time_of_day, 1.0)
	_grade.set_shader_parameter("u_flare", flare if Config.lens_effects else 0.0)
	_grade.set_shader_parameter("u_sun_screen", _camera.sun_screen(_stage.sun_dir))

	hud.update_hud(stats, elapsed)
	_adaptive_quality(delta)
	_cost_ms = (Time.get_ticks_usec() - started) * 0.001


## Step down quickly when frames slip, and back up only after a calm stretch (as the web version did).
func _adaptive_quality(delta: float) -> void:
	_frame_times.append(delta)
	if _frame_times.size() > 120:
		_frame_times.remove_at(0)
	if _quality_locked or _sim_time - _last_quality_check <= 3.0 or _frame_times.size() < 80:
		return
	_last_quality_check = _sim_time
	var total := 0.0
	for value in _frame_times:
		total += value
	var average := total / _frame_times.size()
	var order := Config.QUALITY.keys()
	var index := order.find(Config.quality)
	if average > 0.022 and index < order.size() - 1:
		Config.quality = order[index + 1]
		_last_step_down = _sim_time
		_frame_times.clear()
	elif average < 0.013 and index > 0 and _sim_time - _last_step_down > 18.0:
		Config.quality = order[index - 1]
		_frame_times.clear()
