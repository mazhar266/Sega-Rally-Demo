class_name CameraRig
extends Camera3D
## Dynamic camera (port of the rig in src/main.js): Chase, Hood and Cinematic, plus a Free mode the
## test harness can drive. The rig owns its transform; the car is read, never moved.

var car: Node3D
var terrain: TerrainSystem
var free_mode := false
var free_look := Vector3.FORWARD
var free_fov := 40.0

var _cam_pos := Vector3.ZERO
var _cam_look := Vector3.ZERO
var _fov := 58.0


func _ready() -> void:
	near = 0.3
	far = 1400.0
	fov = _fov


## Ground height anywhere: the deformed arena grid inside the arena, the jungle hills beyond it.
func ground_height_at(x: float, z: float) -> float:
	return maxf(terrain.height_at(x, z), TerrainSystem.hill_height_at(x, z))


func yaw_vectors() -> Array[Vector3]:
	var yaw: float = car.get("yaw")
	return [Vector3(sin(yaw), 0.0, cos(yaw)), Vector3(cos(yaw), 0.0, -sin(yaw))]


## The car as the camera follows it: on the road. The ride keeps the body within a small hop of the
## road on its own (car.gd, MAX_HOP); this is the net under that, so the camera never trails a body
## thrown into the sky.
func _on_the_ground(car_pos: Vector3) -> Vector3:
	car_pos.y = minf(car_pos.y, ground_height_at(car_pos.x, car_pos.z) + 3.0)
	return car_pos


## Start with the chase camera already in place behind the car (no visible transition on load).
func snap() -> void:
	var v := yaw_vectors()
	var car_pos: Vector3 = _on_the_ground(car.position)
	_cam_pos = car_pos - v[0] * 7.2 + Vector3(0, 2.55, 0)
	_cam_look = car_pos + v[0] * 4.4 + Vector3(0, 0.95, 0)
	position = _cam_pos
	look_at(_cam_look, Vector3.UP)


func update_rig(dt: float, stats: Dictionary, elapsed: float) -> void:
	if free_mode:
		look_at(free_look, Vector3.UP)
		fov = lerpf(fov, free_fov, clampf(dt * 10.0, 0.0, 1.0))
		return
	var v := yaw_vectors()
	var car_fwd := v[0]
	var car_right := v[1]
	var car_pos := _on_the_ground(car.position)
	var speed: float = stats.total_speed
	var speed_factor := clampf(speed / 30.0, 0.0, 1.0)
	var desired_pos: Vector3
	var desired_look: Vector3
	var target_fov := 58.0

	match Config.camera_mode:
		"Hood":
			desired_pos = car_pos + car_fwd * 0.75 + Vector3(0, 1.46, 0)
			desired_look = car_pos + car_fwd * 16.0 + Vector3(0, 1.15, 0)
			_cam_pos = _cam_pos.lerp(desired_pos, clampf(dt * 24.0, 0.0, 1.0))
			_cam_look = _cam_look.lerp(desired_look, clampf(dt * 24.0, 0.0, 1.0))
			target_fov = 72.0 + clampf(speed * 0.35, 0.0, 10.0)
		"Cinematic":
			var orbit := elapsed * 0.28
			desired_pos = car_pos + Vector3(cos(orbit) * 7.8, 2.7, sin(orbit) * 7.8)
			desired_pos.y = maxf(desired_pos.y, ground_height_at(desired_pos.x, desired_pos.z) + 1.2)
			desired_look = car_pos + Vector3(0, 0.85, 0)
			_cam_pos = _cam_pos.lerp(desired_pos, clampf(dt * 5.5, 0.0, 1.0))
			_cam_look = _cam_look.lerp(desired_look, clampf(dt * 9.0, 0.0, 1.0))
			target_fov = 54.0
		_:
			# Classic Sega Rally chase camera: velocity-biased follow, drift offset, terrain clearance, speed shake
			var velocity: Vector3 = car.get("vel")
			var follow_dir := car_fwd
			if speed > 2.5:
				follow_dir = car_fwd.lerp(velocity.normalized(), 0.35).normalized()
			var yaw_rate: float = car.get("yaw_rate")
			desired_pos = car_pos \
				- follow_dir * 7.2 \
				+ car_right * clampf(stats.slip_ratio * 0.35 * -signf(yaw_rate), -0.8, 0.8) \
				+ Vector3(0, 2.55, 0)
			desired_pos.y = maxf(desired_pos.y, ground_height_at(desired_pos.x, desired_pos.z) + 1.0)
			desired_look = car_pos + car_fwd * 4.4 + Vector3(0, 0.95, 0)
			_cam_pos = _cam_pos.lerp(desired_pos, clampf(dt * 9.5, 0.0, 1.0))
			_cam_look = _cam_look.lerp(desired_look, clampf(dt * 12.0, 0.0, 1.0))
			target_fov = 58.0 + clampf(speed * 0.42, 0.0, 12.0)
			_cam_pos.y += sin(elapsed * 37.0) * 0.012 * speed_factor * (0.5 + stats.avg_mud)
	# Never let the smoothed camera sink below the ground (arena grid or the surrounding hills)
	_cam_pos.y = maxf(_cam_pos.y, ground_height_at(_cam_pos.x, _cam_pos.z) + 0.45)
	_fov = lerpf(_fov, target_fov, clampf(dt * 6.0, 0.0, 1.0))
	fov = _fov
	position = _cam_pos
	look_at(_cam_look, Vector3.UP)


## Where the sun lands on screen: uv with its origin at the top, and whether it is in front of the
## camera at all. The lens flare reaches past the frame, so the test allows the web version's margin.
func sun_screen(sun_dir: Vector3) -> Vector3:
	var world := position + sun_dir * 1000.0
	var behind := is_position_behind(world)
	var uv := Vector2.ZERO
	if not behind:
		# unproject_position counts from the top-left corner, like the canvas uv of the grade pass
		uv = unproject_position(world) / get_viewport().get_visible_rect().size
	var ndc := uv * 2.0 - Vector2.ONE
	var on_screen := not behind and sun_dir.y > -0.01 and absf(ndc.x) < 1.15 and absf(ndc.y) < 1.15
	return Vector3(uv.x, uv.y, 1.0 if on_screen else 0.0)
