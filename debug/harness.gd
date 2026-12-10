extends Node
## Test driver. Inert unless the game is launched with user arguments, e.g.
##   godot --path godot --resolution 1440x810 -- shots=C:/out at=45,245 dt=0.0166667 keys=throttle:46-245
## Saves numbered PNG screenshots, prints frame-cost stats and quits.
##   shots=<dir>          output folder; switches the driver on
##   at=<frames>          frames to capture (default 30); the run ends after the last one
##   keys=<spans>         driving input as action:frame-frame, e.g. keys=throttle:46-245,steer_left:246-305
##   presets=<frame>:<preset>[,...]  switches the time of day at those frames, like the panel's option
##   maxfps=<n>           frame cap, so that frame numbers mean real time (default 60)
##   verbose=1            poses, settings and input trace
##   ride=<from>-<to>     the tyres' loads and the ride's motion, one line per frame in the range
##   reset=<frame>        resets the terrain's deformation at that frame, as the T key does
##   resize=<frame>:<w>x<h>   resizes the window at that frame (the rebuilds it causes)
##   lag=<ms>             that much extra wait per frame (sets the adaptive quality in motion)
##   envdump=<png> / bloomdump=<prefix> / hdrdump=<file> [/ hdrfull=1]
##                        linear dumps of the environment atlas / bloom chain / stage, taken at the
##                        first capture (see the _dump_ functions)

var _dir := ""
var _at := PackedInt32Array()
var _keys := {}  # action name -> PackedInt32Array [first_frame, last_frame]
var _presets := {}  # frame -> time of day
var _active := false
var _done := false
var _frame := 0
var _max_fps := 60
var _verbose := false
var _ride_from := 0
var _ride_to := 0
var _reset_at := 0
var _last_tick := 0
var _intervals := PackedFloat32Array()
var _costs := PackedFloat32Array()
var _game_costs := PackedFloat32Array()   # the game script's own timing, when it has one
var _envdump := ""
var _bloomdump := ""
var _hdrdump := ""
var _hdrfull := false
var _resize_at := 0
var _lag_ms := 0
var _resize_to := Vector2i.ZERO


func _ready() -> void:
	for arg in OS.get_cmdline_user_args():
		var kv := arg.split("=", true, 1)
		if kv.size() != 2:
			continue
		match kv[0]:
			"shots":
				_dir = kv[1]
			"at":
				for s in kv[1].split(","):
					if s.strip_edges() != "":
						_at.append(int(s))
			"keys":
				for part in kv[1].split(","):
					var halves := part.split(":")
					if halves.size() != 2:
						continue
					var span := halves[1].split("-")
					for action in halves[0].split("+"):
						_keys[action] = PackedInt32Array([int(span[0]), int(span[1])])
			"presets":
				for part in kv[1].split(","):
					var halves := part.split(":")
					_presets[int(halves[0])] = halves[1]
			"maxfps":
				_max_fps = int(kv[1])
			"verbose":
				_verbose = kv[1] != "0"
			"envdump":
				# save the baked environment atlas (tone mapped to 8 bit) at the first capture
				_envdump = kv[1]
			"bloomdump":
				# save every step of the bloom chain at the first capture: float32 RGB raw (rows from the top)
			# and a picture of the values x 8
				_bloomdump = kv[1]
			"hdrdump":
				# block means of the stage's linear HDR colours as float32 (web: shots.mjs HDRGRID)
				_hdrdump = kv[1]
			"hdrfull":
				_hdrfull = kv[1] != "0"
			"resize":
				# <frame>:<width>x<height>: resize the window at that frame (checks the rebuilds it causes)
				var parts := kv[1].split(":")
				var size := parts[1].split("x")
				_resize_at = int(parts[0])
				_resize_to = Vector2i(int(size[0]), int(size[1]))
			"lag":
				# milliseconds of extra wait per frame, to set the game's adaptive quality in motion
				_lag_ms = int(kv[1])
			"ride":
				# <from>-<to>: print the tyres' loads and the ride's state on every frame in the range
				var span := kv[1].split("-")
				_ride_from = int(span[0])
				_ride_to = int(span[1])
			"reset":
				_reset_at = int(kv[1])
	_active = _dir != ""
	if _active and _at.is_empty():
		_at = PackedInt32Array([30])
	_at.sort()
	set_process(_active)
	if _active:
		# Cap the loop so frame numbers mean real time and the window is presented before the first capture
		Engine.max_fps = _max_fps
		print("[harness] shots -> ", _dir, " at frames ", _at)
		var win := get_window()
		# The run takes a while and nobody plays it: park it in a screen corner and stop it taking
		# the keyboard focus back from whatever the user is doing.
		DisplayServer.window_set_flag(DisplayServer.WINDOW_FLAG_NO_FOCUS, true)
		win.position = DisplayServer.screen_get_size() - win.size - Vector2i(0, 80)
		get_parent().harness_input = _held_input()
		print("[harness] screen %s dpi %d scale %.2f | window size %s pos %s" % [
			DisplayServer.screen_get_size(), DisplayServer.screen_get_dpi(), DisplayServer.screen_get_scale(),
			win.size, win.position])
		_last_tick = Time.get_ticks_usec()


## The scripted driving input for the frame: an action is held from the first to the last frame of its span.
func _held_input() -> Dictionary:
	var held := {}
	for action in _keys:
		var span: PackedInt32Array = _keys[action]
		held[action] = _frame >= span[0] and _frame <= span[1]
	return {
		"up": held.get("throttle", false),
		"down": held.get("brake", false),
		"left": held.get("steer_left", false),
		"right": held.get("steer_right", false),
		"handbrake": held.get("handbrake", false),
	}


func _input(event: InputEvent) -> void:
	if _verbose and event is InputEventKey and event.pressed:
		print("[harness] keyboard event ignored: ", event.as_text())


func _process(_delta: float) -> void:
	_frame += 1
	if _resize_at > 0 and _frame == _resize_at:
		DisplayServer.window_set_size(_resize_to)
		print("[harness] window resized to %s" % [_resize_to])
	if _lag_ms > 0:
		OS.delay_msec(_lag_ms)
	var now := Time.get_ticks_usec()
	if _frame > 20:
		_intervals.append((now - _last_tick) * 0.001)
		_costs.append((Performance.get_monitor(Performance.TIME_PROCESS) + Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS)) * 1000.0)
		var game := get_parent()
		if "_cost_ms" in game:
			_game_costs.append(game._cost_ms)
	_last_tick = now

	for action in _keys:
		var span: PackedInt32Array = _keys[action]
		# pressed again every frame of the span: a focus loss makes the engine release all actions
		if _frame >= span[0] and _frame <= span[1]:
			Input.action_press(action)
		elif _frame == span[1] + 1:
			Input.action_release(action)
		if _verbose and (_frame == span[0] + 1 or _frame == span[1] or _frame == span[1] + 2):
			print("[harness] frame %d: %s pressed=%s" % [_frame, action, Input.is_action_pressed(action)])
	# set after the game's update of this frame, so (like a key press) it applies from the next one
	get_parent().harness_input = _held_input()

	if _verbose and (_frame <= 3 or _frame == 10 or _frame == 30 or _frame == 44):
		# per-frame physics trace for parity debugging against the web build's `trace.mjs`
		var car: Node = get_parent().car
		var heights: Array = []
		for s in car._wheel_samples:
			heights.append(snappedf(s.height, 0.0001))
		print("[harness] trace %d pos %s vel %s yaw %s throttle %s wheels %s" % [
			_frame, [snappedf(car.pos.x, 0.0001), snappedf(car.pos.y, 0.0001), snappedf(car.pos.z, 0.0001)],
			[snappedf(car.vel.x, 0.0001), snappedf(car.vel.z, 0.0001)], snappedf(car.yaw, 0.0001),
			Input.is_action_pressed("throttle"), heights])

	if _reset_at > 0 and _frame == _reset_at:
		# the deformation is wiped under the car, as the T key does (a held key cannot reach a just-pressed test)
		get_parent()._reset_terrain()
		print("[harness] terrain reset at frame %d" % _frame)

	if _frame >= _ride_from and _frame <= _ride_to:
		# the tyres' loads and the ride's motion, one line per frame
		print("[harness] ride %d %s" % [_frame, get_parent().car.ride_debug()])

	if _frame in _at:
		await _capture()
	# a time of day switch set for a frame comes once that frame is drawn, as in the web capture script:
	# the next update is the first with the new light
	if _presets.has(_frame):
		Config.time_of_day = _presets[_frame]
		print("[harness] frame %d: time of day -> %s" % [_frame, _presets[_frame]])
	if not _done and _frame > _at[_at.size() - 1]:
		_done = true
		_print_stats()
		get_tree().quit()


func _capture() -> void:
	# read the pose before waiting for the draw: the simulation keeps running meanwhile
	var game := get_parent()
	if _verbose and _frame == _at[0]:
		var sun: DirectionalLight3D = game._stage.sun
		print("[harness] sun: enabled %s, energy %.3f, shadow %s (bias %.4f, normal bias %.2f, range %.0f, mode %d, opacity %.2f), atlas %d" % [
			sun.visible, sun.light_energy, sun.shadow_enabled, sun.shadow_bias, sun.shadow_normal_bias,
			sun.directional_shadow_max_distance, sun.directional_shadow_mode, sun.shadow_opacity,
			RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TEXTURE_MEM_USED)])
		print("[harness] sun basis z %s, transforms3d %s, shadows %s" % [sun.global_transform.basis.z, sun.global_transform, RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)])
		var shadow_props := ["shadow_blur", "light_angular_distance", "shadow_filter_mode", "directional_shadow_fade_start", "directional_shadow_transition", "directional_shadow_blend_splits", "light_cull_mask", "shadow_opacity"]
		var shadow_values := []
		for prop in shadow_props:
			shadow_values.append("%s=%s" % [prop, sun.get(prop)])
		print("[harness] shadow atlas (preset) %d px, %s" % [Config.quality_preset().shadow, " ".join(shadow_values)])
		print("[harness] grade: sun screen %s, flare %s, sun colour %s, speed %s" % [game._grade.get_shader_parameter("u_sun_screen"), game._grade.get_shader_parameter("u_flare"), game._grade.get_shader_parameter("u_sun_color"), game._grade.get_shader_parameter("u_speed")])
		print("[harness] camera %s -> %s, fov %.2f" % [game._camera.global_position, -game._camera.global_transform.basis.z, game._camera.fov])
		var stack: Array[Node] = [game]
		var casters := 0
		var total := 0
		while not stack.is_empty():
			var node: Node = stack.pop_back()
			stack.append_array(node.get_children())
			if node is VisualInstance3D:
				total += 1
				var geo := node as GeometryInstance3D
				var casts := geo != null and geo.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				if casts:
					casters += 1
				if geo != null and casts and node.name.begins_with("gantry"):
					print("[harness] caster %s (%s) layers %d, aabb %s, override %s" % [node.name, node.get_class(), geo.layers, (node as VisualInstance3D).get_aabb(), (node as MeshInstance3D).get_surface_override_material(0) != null])
		print("[harness] shadow casters: %d of %d visual instances" % [casters, total])
		for node in game._stage.get_children():
			var extra := ""
			if node is GeometryInstance3D:
				var geo := node as GeometryInstance3D
				extra = " cast=%d layers=%d aabb=%s" % [geo.cast_shadow, geo.layers, (node as VisualInstance3D).get_aabb()]
			print("[harness] stage child %s (%s)%s" % [node.name, node.get_class(), extra])
	if _envdump != "":
		_dump_environment(game)
		_envdump = ""
	var pose: Dictionary = state_of(game.car) if "car" in game else {}
	await RenderingServer.frame_post_draw
	var path := "%s/f%05d.png" % [_dir, _frame]
	var err := get_viewport().get_texture().get_image().save_png(path)
	print("[harness] frame %d -> %s (%s)" % [_frame, path, error_string(err)])
	print("[harness] car %s" % [pose])
	if _verbose:
		print("[harness] quality %s, bloom %s, msaa %d" % [Config.quality, game._bloom.enabled, game._stage_view.msaa_3d])
	if _bloomdump != "":
		_dump_bloom(game)
		_bloomdump = ""
	if _hdrdump != "":
		_dump_hdr(game)
		_hdrdump = ""


## Block means (4 x 4 px) of the stage's linear HDR colours as float32, rows from the top.
func _dump_hdr(game: Node) -> void:
	var image: Image = game._stage_view.get_texture().get_image()
	image.convert(Image.FORMAT_RGBF)
	var bw := image.get_width() / 4
	var bh := image.get_height() / 4
	var data := PackedByteArray()
	data.resize(bw * bh * 3 * 4)
	var offset := 0
	for by in bh:
		for bx in bw:
			var sums := Vector3.ZERO
			for dy in 4:
				for dx in 4:
					var pixel := image.get_pixel(bx * 4 + dx, by * 4 + dy)
					sums += Vector3(pixel.r, pixel.g, pixel.b)
				for c in 3:
					data.encode_float(offset + c * 4, sums[c] / 16.0)
			offset += 12
	var file := FileAccess.open(_hdrdump, FileAccess.WRITE)
	file.store_buffer(data)
	# hdrfull=1: the whole frame as float32 next to it
	if _hdrfull:
		var full := PackedByteArray()
		full.resize(image.get_width() * image.get_height() * 3 * 4)
		var at := 0
		for y in image.get_height():
			for x in image.get_width():
				var pixel := image.get_pixel(x, y)
				full.encode_float(at, pixel.r)
				full.encode_float(at + 4, pixel.g)
				full.encode_float(at + 8, pixel.b)
				at += 12
		var whole := FileAccess.open(_hdrdump + ".full.raw", FileAccess.WRITE)
		whole.store_buffer(full)
		print("[harness] hdr full frame -> %s.full.raw" % _hdrdump)
	print("[harness] hdr grid %dx%d -> %s" % [bw, bh, _hdrdump])


## The bloom chain is HDR; this writes every step's values x 8 as 8 bit images and their means.
func _dump_bloom(game: Node) -> void:
	var steps: Array = game._bloom._steps
	print("[harness] bloom: %d steps, enabled %s, strength %.3f" % [steps.size(), game._bloom.enabled, game._bloom.strength])
	for i in steps.size():
		var viewport: SubViewport = steps[i]
		var image: Image = viewport.get_texture().get_image()
		image.convert(Image.FORMAT_RGBF)
		var worst := 0.0
		var sum := 0.0
		var raw := PackedFloat32Array()
		raw.resize(image.get_width() * image.get_height() * 3)
		for y in image.get_height():
			for x in image.get_width():
				var c := image.get_pixel(x, y)
				worst = maxf(worst, maxf(c.r, maxf(c.g, c.b)))
				sum += (c.r + c.g + c.b) / 3.0
				var j := (y * image.get_width() + x) * 3
				raw[j] = c.r
				raw[j + 1] = c.g
				raw[j + 2] = c.b
				image.set_pixel(x, y, Color(clampf(c.r * 8.0, 0.0, 1.0), clampf(c.g * 8.0, 0.0, 1.0), clampf(c.b * 8.0, 0.0, 1.0)))
		var file := FileAccess.open("%s_%02d.raw" % [_bloomdump, i], FileAccess.WRITE)
		file.store_buffer(raw.to_byte_array())
		file.close()
		image.convert(Image.FORMAT_RGB8)
		image.resize(maxi(128, image.get_width()), maxi(72, image.get_height()), Image.INTERPOLATE_NEAREST)
		print("[harness] bloom step %d %dx%d: mean %.4f max %.3f -> %s" % [i, viewport.size.x, viewport.size.y, sum / (viewport.size.x * viewport.size.y), worst, image.save_png("%s_%02d.png" % [_bloomdump, i])])


## The environment atlas is HDR and 256 x 1408; this writes a 16 bit range tone mapped for looking at.
func _dump_environment(game: Node) -> void:
	var image: Image = game._stage.env_texture.get_image()
	image.convert(Image.FORMAT_RGBAF)
	var out := Image.create(image.get_width(), image.get_height(), false, Image.FORMAT_RGB8)
	var worst := 0.0
	var bad := 0
	for y in image.get_height():
		for x in image.get_width():
			var c := image.get_pixel(x, y)
			if is_nan(c.r) or is_nan(c.g) or is_nan(c.b) or is_inf(c.r) or is_inf(c.g) or is_inf(c.b):
				bad += 1
				out.set_pixel(x, y, Color(1.0, 0.0, 1.0))
				continue
			worst = maxf(worst, maxf(c.r, maxf(c.g, c.b)))
			out.set_pixel(x, y, Color(clampf(pow(c.r / 3.0, 0.45), 0.0, 1.0), clampf(pow(c.g / 3.0, 0.45), 0.0, 1.0), clampf(pow(c.b / 3.0, 0.45), 0.0, 1.0)))
	print("[harness] environment atlas %s: max %.3f, %d non-finite texels" % [out.save_png(_envdump), worst, bad])
	var samples := []
	for row in 11:
		var mid := image.get_pixel(128, row * 128 + 64)
		var low := image.get_pixel(128, row * 128 + 120)
		samples.append("%d(%.2f,%.2f,%.2f|%.2f,%.2f,%.2f)" % [row, mid.r, mid.g, mid.b, low.r, low.g, low.b])
	print("[harness] atlas rows, centre | near nadir: ", " ".join(samples))


func _print_stats() -> void:
	var n := _intervals.size()
	if n == 0:
		return
	var total := 0.0
	for v in _intervals:
		total += v
	var ints := _intervals.duplicate()
	ints.sort()
	var costs := _costs.duplicate()
	costs.sort()
	print("[harness] wall frame interval: median %.2f ms, avg %.2f ms, p95 %.2f ms (n=%d)" % [
		ints[n >> 1], total / n, ints[int(minf(n - 1, n * 0.95))], n])
	print("[harness] script cost per frame: median %.2f ms, p95 %.2f ms" % [costs[n >> 1], costs[int(minf(n - 1, n * 0.95))]])
	if not _game_costs.is_empty():
		var own := _game_costs.duplicate()
		own.sort()
		print("[harness] game script cost per frame: median %.2f ms, p95 %.2f ms (n=%d)" % [own[own.size() >> 1], own[int(minf(own.size() - 1, own.size() * 0.95))], own.size()])
	print("[harness] draw calls %d | primitives %d | objects %d" % [
		RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME),
		RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME),
		RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_OBJECTS_IN_FRAME)])


## Car pose and speed, in the shape of the web build's `shots.mjs` report for side-by-side checks.
func state_of(car: Node3D) -> Dictionary:
	return {
		"pos": [snappedf(car.position.x, 0.0001), snappedf(car.position.y, 0.0001), snappedf(car.position.z, 0.0001)],
		"yaw": snappedf(car.get("yaw"), 0.0001),
		"speed": snappedf((car.get("vel") as Vector3).length(), 0.0001),
		# the car's tilt in the ground's plane and the body's own lean, in radians
		"tilt": [snappedf(car.get("pitch"), 0.0001), snappedf(car.get("roll"), 0.0001)],
		"lean": [snappedf(car.get("body_pitch"), 0.0001), snappedf(car.get("body_roll"), 0.0001)],
	}
