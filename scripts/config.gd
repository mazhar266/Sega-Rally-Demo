extends Node
## Live parameters, presets and the exported level data (port of src/config.js plus the settings the
## lil-gui "RALLY SANDBOX" panel exposed). Systems react to changes through the signals.

signal time_of_day_changed(name: String)
signal livery_changed(name: String)
signal quality_changed(name: String)
signal lens_effects_changed(enabled: bool)
signal headlights_changed(enabled: bool)
signal mud_softness_changed(value: float)
signal tire_pressure_changed(value: float)
signal water_level_changed(value: float)
signal particle_intensity_changed(value: float)
signal camera_mode_changed(mode: String)

const TERRAIN_SIZE := 136.0     # Playable deformable rally arena (metres)
const TERRAIN_RES := 288        # 288x288 grid (~0.47 m vertex spacing -> crisp wheel ruts)
const TRACK_TEX_RES := 2048     # Tyre tread and mud smear texture resolution

## Lighting / atmosphere moods. Angles in degrees; azimuth 0 faces +Z.
const TIME_PRESETS := {
	"Golden Hour": { "elevation": 14.0, "azimuth": 62.0, "turbidity": 5.0, "rayleigh": 2.3, "mie": 0.0062, "g": 0.83, "sun_intensity": 8.5, "exposure": 0.62, "fog_density": 0.0017, "hemi_intensity": 0.4, "bloom": 0.36, "env_intensity": 0.7, "saturation": 1.14, "contrast": 1.08, "split_tone": 0.7, "tint": [1.0, 0.99, 0.95] },
	"Midday": { "elevation": 62.0, "azimuth": 128.0, "turbidity": 2.4, "rayleigh": 1.1, "mie": 0.0035, "g": 0.78, "sun_intensity": 9.0, "exposure": 0.42, "fog_density": 0.0009, "hemi_intensity": 0.28, "bloom": 0.2, "env_intensity": 0.5, "saturation": 1.06, "contrast": 1.04, "split_tone": 0.25, "tint": [1.0, 1.0, 1.0] },
	"Dawn": { "elevation": 5.5, "azimuth": 78.0, "turbidity": 6.5, "rayleigh": 3.2, "mie": 0.0085, "g": 0.86, "sun_intensity": 5.5, "exposure": 0.6, "fog_density": 0.0024, "hemi_intensity": 0.38, "bloom": 0.44, "env_intensity": 0.6, "saturation": 1.1, "contrast": 1.05, "split_tone": 0.8, "tint": [1.0, 0.97, 1.0] },
	"Dusk": { "elevation": 2.2, "azimuth": 246.0, "turbidity": 7.5, "rayleigh": 3.8, "mie": 0.0098, "g": 0.88, "sun_intensity": 3.6, "exposure": 0.82, "fog_density": 0.0028, "hemi_intensity": 0.46, "bloom": 0.5, "env_intensity": 0.65, "saturation": 1.08, "contrast": 1.05, "split_tone": 0.9, "tint": [1.0, 0.96, 1.02] }
}

## grass / canopy are fractions of the instances exported for the stage.
const QUALITY := {
	"Ultra": { "msaa": Viewport.MSAA_4X, "shadow": 4096, "bloom": true, "grass": 1.0, "canopy": 1.0, "detail": 1 },
	"High": { "msaa": Viewport.MSAA_2X, "shadow": 2048, "bloom": true, "grass": 0.75, "canopy": 0.75, "detail": 1 },
	"Balanced": { "msaa": Viewport.MSAA_DISABLED, "shadow": 1024, "bloom": true, "grass": 0.5, "canopy": 0.5, "detail": 0 },
	"Performance": { "msaa": Viewport.MSAA_DISABLED, "shadow": 1024, "bloom": false, "grass": 0.28, "canopy": 0.32, "detail": 0 }
}

const CAMERA_MODES: Array[String] = ["Chase", "Hood", "Cinematic"]
const FLARE_STRENGTH := { "Golden Hour": 1.0, "Midday": 0.55, "Dawn": 1.0, "Dusk": 1.1 }

## Exported by tools/exporter: spawn point, obstacles, instance sets, prop transforms, liveries.
var level: Dictionary = {}
## Material parameters per mesh, exported alongside the glTF files.
var materials: Dictionary = {}
var liveries: Array[String] = []

var livery := "Yellow WRC (PIAA)":
	set(value):
		if value == livery:
			return
		livery = value
		livery_changed.emit(value)

var time_of_day := "Golden Hour":
	set(value):
		if value == time_of_day:
			return
		time_of_day = value
		time_of_day_changed.emit(value)

var quality := detect_quality():
	set(value):
		if value == quality:
			return
		quality = value
		quality_changed.emit(value)

var mud_softness := 1.0:
	set(value):
		mud_softness = value
		mud_softness_changed.emit(value)

## Cold pressure of the tyres in bar: what a gauge reads on the resting car at ambient temperature.
var tire_pressure := Tire.NOMINAL_PRESSURE:
	set(value):
		tire_pressure = value
		tire_pressure_changed.emit(value)

var water_level := -0.26:
	set(value):
		water_level = value
		water_level_changed.emit(value)

var particle_intensity := 1.0:
	set(value):
		particle_intensity = value
		particle_intensity_changed.emit(value)

var camera_mode := "Chase":
	set(value):
		if value == camera_mode:
			return
		camera_mode = value
		camera_mode_changed.emit(value)

var headlights := true:
	set(value):
		headlights = value
		headlights_changed.emit(value)

var lens_effects := true:
	set(value):
		lens_effects = value
		lens_effects_changed.emit(value)

## Audio only starts on request, like the browser version (no autoplay).
var audio_enabled := false


func _init() -> void:
	level = _load_json("res://assets/data/level.json")
	materials = _load_json("res://assets/data/materials.json")
	for name in level.liveries:
		liveries.append(name)
	if not level.liveries.has(livery):
		livery = liveries[0]


func _load_json(path: String) -> Dictionary:
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(path))
	if parsed is Dictionary:
		return parsed
	push_error("Config: could not read %s" % path)
	return {}


func preset() -> Dictionary:
	return TIME_PRESETS[time_of_day] if TIME_PRESETS.has(time_of_day) else TIME_PRESETS["Golden Hour"]


func quality_preset() -> Dictionary:
	return QUALITY[quality] if QUALITY.has(quality) else QUALITY["High"]


func livery_data() -> Dictionary:
	return level.liveries[livery]


## Same rule as the web version: weak machines and high-DPI screens start a step down.
static func detect_quality() -> String:
	var cores := OS.get_processor_count()
	var dpi := 1.0
	if DisplayServer.get_name() != "headless":
		dpi = DisplayServer.screen_get_scale()
	if cores <= 4:
		return "Performance"
	if dpi >= 2.0 or cores <= 6:
		return "Balanced"
	return "High"
