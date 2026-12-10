class_name Hud
extends CanvasLayer
## Arcade rally telemetry HUD (port of the overlay in index.html / style.css) plus the panel that
## replaces the web version's lil-gui "RALLY SANDBOX" controls. Built in code on a 1440 x 810 design
## canvas that the project's stretch mode scales to the window.

signal camera_cycle_requested
signal reset_car_requested
signal reset_terrain_requested
signal audio_toggle_requested
signal wash_car_requested
signal quality_picked

const FONT_UI := ["Segoe UI", "Arial"]
const FONT_MONO := ["JetBrains Mono", "Cascadia Mono", "Consolas"]
const YELLOW := Color("ffcc00")

var car: RallyCar

var _root: Control
var _speed_label: Label
var _gear_label: Label
var _surface_label: Label
var _surface_pill: PanelContainer
var _mud_label: Label
var _tire_label: Label
var _tire_readout_at := 0.0
var _tach: Tachometer
var _minimap: Minimap
var _camera_button: Button
var _audio_button: Button
var _hud_button: Button
var _surface_styles := {}
var _surface_colors := {}
var _choices := {}    # title -> [OptionButton, items]
var _checks := {}     # title -> CheckButton


## Speed arc: track, gradient fill, ticks, needle and hub.
class Tachometer extends Control:
	var rpm := 14.0

	func _draw() -> void:
		# the web draws this as an SVG with a 200 x 112 view box fitted into a 272 x 116 box
		var s := minf(size.x / 200.0, 116.0 / 112.0)
		var center := Vector2((size.x - 200.0 * s) * 0.5 + 100.0 * s, 100.0 * s)
		var on_arc := func(t: float, radius: float) -> Vector2:
			var angle := -PI + t * PI
			return center + Vector2(cos(angle), sin(angle)) * radius * s
		var track := PackedVector2Array()
		for i in 65:
			track.append(on_arc.call(i / 64.0, 78.0))
		draw_polyline(track, Color(1, 1, 1, 0.1), 9.0 * s, true)
		# fill up to the reading, coloured across the arc's bounding box (not along its length):
		# a strip of triangles with a colour per vertex, a wider fainter one for the glow, round caps
		var tint := func(t: float) -> Color:
			var p := (1.0 - cos(PI * t)) * 0.5
			var color := Color("38ef7d").lerp(Color("ffdd00"), clampf(p / 0.6, 0.0, 1.0))
			if p >= 0.6:
				color = Color("ffdd00").lerp(Color("ff2e4c"), (p - 0.6) / 0.4)
			return color
		var steps := maxi(1, ceili(rpm))
		var points := PackedVector2Array()
		var colours := PackedColorArray()
		for i in steps + 1:
			var t := minf(i, steps) / 100.0
			points.append(center + Vector2(cos(-PI + t * PI), sin(-PI + t * PI)) * 78.0 * s)
			colours.append(tint.call(t))
		for glow in 2:
			var half := (4.5 + (5.0 if glow == 0 else 0.0)) * s
			var fade := 0.22 if glow == 0 else 1.0
			var strip := PackedVector2Array()
			var strip_colours := PackedColorArray()
			var triangles := PackedInt32Array()
			for i in points.size():
				var direction := (points[i] - center).normalized()
				strip.append(points[i] - direction * half)
				strip.append(points[i] + direction * half)
				strip_colours.append(Color(colours[i], colours[i].a * fade))
				strip_colours.append(Color(colours[i], colours[i].a * fade))
				if i > 0:
					var k := (i - 1) * 2
					triangles.append_array(PackedInt32Array([k, k + 1, k + 2, k + 1, k + 3, k + 2]))
			RenderingServer.canvas_item_add_triangle_array(get_canvas_item(), triangles, strip, strip_colours)
			draw_circle(points[0], half, Color(colours[0], colours[0].a * fade), true, -1.0, true)
			draw_circle(points[points.size() - 1], half, Color(colours[colours.size() - 1], colours[colours.size() - 1].a * fade), true, -1.0, true)
		for i in 11:
			var angle := PI - (i / 10.0) * PI
			var direction := Vector2(cos(angle), -sin(angle))
			draw_line(center + direction * 66.0 * s, center + direction * (74.0 if i % 2 == 0 else 70.0) * s, Color(1, 1, 1, 0.38), 1.5 * s, true)
		var needle_angle := deg_to_rad(-90.0 + rpm * 1.8)
		var tip := center + Vector2(sin(needle_angle), -cos(needle_angle)) * 64.0 * s
		draw_line(center, tip, Color(1, 1, 1, 0.3), 4.5 * s, true)
		draw_line(center, tip, Color.WHITE, 2.5 * s, true)
		draw_circle(center, 5.0 * s, YELLOW)


## Round stage map: the track is drawn once into a texture, the car marker every refresh.
class Minimap extends Control:
	const SIZE := 160
	var car: RallyCar
	var _base: ImageTexture
	var _time := -1.0

	func _ready() -> void:
		custom_minimum_size = Vector2(SIZE, SIZE)
		var image := Image.create(SIZE, SIZE, false, Image.FORMAT_RGBA8)
		for y in SIZE:
			for x in SIZE:
				var wx := (x / float(SIZE) - 0.5) * Config.TERRAIN_SIZE
				var wz := (y / float(SIZE) - 0.5) * Config.TERRAIN_SIZE
				if Vector2(wx, wz).length() > Config.TERRAIN_SIZE / 2.0 - 2.0:
					continue
				var d := TerrainSystem.track_distance(wx, wz)
				if d > 8.0:
					image.set_pixel(x, y, Color(52 / 255.0, 96 / 255.0, 40 / 255.0, 0.38))
				elif d < 4.5:
					image.set_pixel(x, y, Color(150 / 255.0, 112 / 255.0, 70 / 255.0))
				else:
					image.set_pixel(x, y, Color(120 / 255.0, 95 / 255.0, 60 / 255.0, 170 / 255.0))
		_base = ImageTexture.create_from_image(image)

	func _draw() -> void:
		var to_map := func(world: Vector2) -> Vector2:
			return Vector2(SIZE, SIZE) * 0.5 + world / Config.TERRAIN_SIZE * SIZE
		draw_circle(Vector2(SIZE, SIZE) * 0.5, SIZE / 2.0 - 2.0, Color(12 / 255.0, 16 / 255.0, 22 / 255.0, 0.82))
		draw_texture_rect(_base, Rect2(0, 0, SIZE, SIZE), false)
		for basin in Config.level.basins:
			draw_circle(to_map.call(Vector2(basin[0], basin[1])), basin[2] / Config.TERRAIN_SIZE * SIZE, Color(70 / 255.0, 150 / 255.0, 210 / 255.0, 0.8))
		var line: Dictionary = Config.level.startLine
		var normal: Dictionary = Config.level.startNormal
		var start := Vector2(line.x + line.tx * 2.0, line.z + line.tz * 2.0)
		var across := Vector2(normal.x, normal.z) * 5.5
		draw_line(to_map.call(start - across), to_map.call(start + across), Color(0.949, 0.949, 0.949), 2.0, true)
		draw_arc(Vector2(SIZE, SIZE) * 0.5, SIZE / 2.0 - 2.0, 0.0, TAU, 64, Color(1, 1, 1, 0.22), 1.0, true)
		if car == null:
			return
		# the canvas has y down like the web canvas, so the heading rotates the same way
		var marker := Transform2D(PI - car.yaw, to_map.call(Vector2(car.pos.x, car.pos.z)))
		var arrow := PackedVector2Array([Vector2(0, -7), Vector2(5, 6), Vector2(0, 3), Vector2(-5, 6)])
		draw_colored_polygon(marker * arrow, YELLOW)
		arrow.append(Vector2(0, -7))
		draw_polyline(marker * arrow, Color(0.067, 0.067, 0.067), 1.2, true)

	func refresh(elapsed: float) -> void:
		if car != null and elapsed - _time > 0.08:
			_time = elapsed
			queue_redraw()


## One centred row of controls that share a text baseline (a flex row with align-items: baseline);
## every child carries its distance from its top edge to that baseline as the meta "above_baseline".
class BaselineRow extends Container:
	var baseline := 0.0   # pixels below the row's top edge
	var gaps: Array = []  # space before every child but the first

	func _notification(what: int) -> void:
		if what != NOTIFICATION_SORT_CHILDREN:
			return
		var widths: Array = []
		var total := 0.0
		for i in get_child_count():
			widths.append((get_child(i) as Control).get_combined_minimum_size().x)
			total += widths[i]
			if i > 0:
				total += gaps[i - 1]
		var x := (size.x - total) * 0.5
		for i in get_child_count():
			var child := get_child(i) as Control
			if i > 0:
				x += gaps[i - 1]
			child.position = Vector2(x, baseline - float(child.get_meta("above_baseline")))
			child.size = Vector2(widths[i], child.get_combined_minimum_size().y)
			x += widths[i]


# --- Building blocks --------------------------------------------------------------------------------

static func font(names: Array, weight := 400, italic := false, spacing := 0.0) -> Font:
	var result := SystemFont.new()
	result.font_names = PackedStringArray(names)
	result.font_weight = weight
	result.font_italic = italic
	if spacing == 0.0:
		return result
	# the letter-spacing of the web style sheets (whole pixels are all a font variation can add)
	var tracked := FontVariation.new()
	tracked.base_font = result
	tracked.spacing_glyph = roundi(spacing)
	return tracked


static func label(text: String, font_size: int, color: Color, mono := false, weight := 600, italic := false, spacing := 0.0) -> Label:
	var result := Label.new()
	result.text = text
	result.add_theme_font_override("font", font(FONT_MONO if mono else FONT_UI, weight, italic, spacing))
	result.add_theme_font_size_override("font_size", font_size)
	result.add_theme_color_override("font_color", color)
	result.focus_mode = Control.FOCUS_NONE
	result.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return result


static func box(background: Color, radius: float, border := Color(0, 0, 0, 0), border_width := 0, shadow := 0.0) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = background
	style.set_corner_radius_all(radius)
	style.border_color = border
	style.set_border_width_all(border_width)
	if shadow > 0.0:
		style.shadow_color = Color(0, 0, 0, 0.45)
		style.shadow_size = int(shadow)
		style.shadow_offset = Vector2(0, shadow * 0.35)
	return style


## A panel whose content keeps `margin`; `bottom_margin` replaces the lower one when given.
static func panel(style: StyleBoxFlat, margin: Vector2, bottom_margin := -1.0) -> PanelContainer:
	var result := PanelContainer.new()
	var padded := style.duplicate() as StyleBoxFlat
	padded.content_margin_left = margin.x
	padded.content_margin_right = margin.x
	padded.content_margin_top = margin.y
	padded.content_margin_bottom = margin.y if bottom_margin < 0.0 else bottom_margin
	result.add_theme_stylebox_override("panel", padded)
	result.focus_mode = Control.FOCUS_NONE
	return result


static func button(text: String, pill := true) -> Button:
	var result := Button.new()
	result.text = text
	result.focus_mode = Control.FOCUS_NONE
	result.add_theme_font_override("font", font(FONT_UI, 600, false, 0.6))
	result.add_theme_font_size_override("font_size", 11)
	var style := box(Color(14 / 255.0, 18 / 255.0, 24 / 255.0, 0.9), 99.0 if pill else 5.0, Color(1, 1, 1, 0.18), 1)
	style.content_margin_left = 12
	style.content_margin_right = 12
	style.content_margin_top = 6
	style.content_margin_bottom = 6
	result.add_theme_stylebox_override("normal", style)
	result.add_theme_stylebox_override("disabled", style)
	var hover := style.duplicate() as StyleBoxFlat
	hover.bg_color = Color(1.0, 0.8, 0.0, 0.22)
	hover.border_color = Color(1.0, 0.8, 0.0, 0.65)
	result.add_theme_stylebox_override("hover", hover)
	result.add_theme_stylebox_override("pressed", hover)
	result.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	result.add_theme_color_override("font_color", Color(1, 1, 1, 0.88))
	result.add_theme_color_override("font_hover_color", Color.WHITE)
	result.add_theme_color_override("font_pressed_color", Color.WHITE)
	return result


func _ready() -> void:
	layer = 2
	_root = Control.new()
	_root.name = "HudRoot"
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_root)
	_build_badge()
	_build_quick_actions()
	_build_controls()
	_build_telemetry()
	_build_sandbox()
	Config.camera_mode_changed.connect(func(_mode: String) -> void: _sync_controls())
	Config.headlights_changed.connect(func(_on: bool) -> void: _sync_controls())
	Config.lens_effects_changed.connect(func(_on: bool) -> void: _sync_controls())
	Config.livery_changed.connect(func(_name: String) -> void: _sync_controls())
	Config.time_of_day_changed.connect(func(_name: String) -> void: _sync_controls())
	Config.quality_changed.connect(func(_name: String) -> void: _sync_controls())
	Config.mud_softness_changed.connect(func(_v: float) -> void: _sync_controls())
	Config.water_level_changed.connect(func(_v: float) -> void: _sync_controls())
	Config.particle_intensity_changed.connect(func(_v: float) -> void: _sync_controls())
	_sync_controls()


func _build_badge() -> void:
	# Top-left Sega Rally badge
	var badge := panel(box(Color(14 / 255.0, 18 / 255.0, 26 / 255.0, 0.92), 8.0, Color(1, 1, 1, 0.16), 1, 28.0), Vector2(16, 10))
	badge.name = "Badge"
	badge.position = Vector2(24, 20)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	var strip := ColorRect.new()
	strip.color = YELLOW
	strip.custom_minimum_size = Vector2(4, 0)
	row.add_child(strip)
	var logo := label("SEGA RALLY SIM", 18, Color("ffd500"), false, 900, true, 1.5)
	var subtitle := label("Deformable Mud & Terrain Sandbox".to_upper(), 11, Color(1, 1, 1, 0.72), false, 600, false, 1.0)
	for item in [logo, subtitle]:
		item.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		row.add_child(item)
	badge.add_child(row)
	_root.add_child(badge)


func _build_quick_actions() -> void:
	var row := HBoxContainer.new()
	row.name = "QuickActions"
	row.set_anchors_preset(Control.PRESET_CENTER_TOP)
	row.offset_left = -330
	row.offset_right = 330
	row.offset_top = 20
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 8)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_camera_button = button("")
	_camera_button.tooltip_text = "C"
	_camera_button.pressed.connect(func() -> void: camera_cycle_requested.emit())
	var reset_car := button("Reset Car (R)")
	reset_car.tooltip_text = "R"
	reset_car.pressed.connect(func() -> void: reset_car_requested.emit())
	var reset_mud := button("Reset Terrain (T)")
	reset_mud.tooltip_text = "T"
	reset_mud.pressed.connect(func() -> void: reset_terrain_requested.emit())
	_audio_button = button("")
	_audio_button.tooltip_text = "M"
	_audio_button.pressed.connect(func() -> void: audio_toggle_requested.emit())
	_hud_button = button("")
	_hud_button.tooltip_text = "H"
	_hud_button.pressed.connect(toggle_hud)
	for item in [_camera_button, reset_car, reset_mud, _audio_button, _hud_button]:
		row.add_child(item)
	_root.add_child(row)


func _build_controls() -> void:
	# Bottom-left controls hint: one row of key caps and what they do
	var controls := panel(box(Color(12 / 255.0, 16 / 255.0, 20 / 255.0, 0.9), 10.0, Color(1, 1, 1, 0.12), 1, 26.0), Vector2(16, 12))
	controls.name = "Controls"
	controls.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	controls.offset_left = 24
	controls.offset_top = -22
	controls.offset_bottom = -22
	controls.grow_vertical = Control.GROW_DIRECTION_BEGIN
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 16)
	var cap_style := box(Color(1, 1, 1, 0.14), 4.0, Color(1, 1, 1, 0.28), 1)
	cap_style.border_width_bottom = 2
	var hints := [
		[["W", "A", "S", "D"], "Drive & Steer"],
		[["Space"], "Handbrake Drift"],
		[["C"], "Camera"],
		[["R"], "Reset Car"],
		[["T"], "Smooth Mud"],
		[["H"], "Hide HUD"]
	]
	for hint in hints:
		var item := HBoxContainer.new()
		item.add_theme_constant_override("separation", 3)
		item.mouse_filter = Control.MOUSE_FILTER_IGNORE
		for key in hint[0]:
			var cap := panel(cap_style, Vector2(6, 2), 3.0)
			cap.mouse_filter = Control.MOUSE_FILTER_IGNORE
			cap.add_child(label(key, 11, Color("ffdd57"), true, 700))
			item.add_child(cap)
		var text := label(hint[1], 12, Color(1, 1, 1, 0.85), false, 500)
		text.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		item.add_child(text)
		row.add_child(item)
	controls.add_child(row)
	_root.add_child(controls)


func _build_telemetry() -> void:
	# Round stage map, stacked above the tachometer
	_minimap = Minimap.new()
	_minimap.name = "Minimap"
	_minimap.car = car
	_minimap.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	_minimap.offset_left = -184
	_minimap.offset_top = -396
	_minimap.offset_right = -24
	_minimap.offset_bottom = -236
	_minimap.focus_mode = Control.FOCUS_NONE
	_root.add_child(_minimap)

	# Bottom-right speedometer & surface telemetry: 272 px of content between 18 px side margins
	var tach := panel(box(Color(12 / 255.0, 16 / 255.0, 22 / 255.0, 0.94), 14.0, Color(1, 1, 1, 0.14), 1, 32.0), Vector2(18, 12), 14.0)
	tach.name = "Tachometer"
	tach.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	tach.offset_left = -334
	tach.offset_top = -22
	tach.offset_right = -24
	tach.offset_bottom = -22
	tach.grow_vertical = Control.GROW_DIRECTION_BEGIN
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 8)
	tach.add_child(column)

	_tach = Tachometer.new()
	_tach.custom_minimum_size = Vector2(272, 120)   # the 116 px dial box, the readout hanging 4 px below it
	_tach.clip_contents = false
	_tach.focus_mode = Control.FOCUS_NONE
	column.add_child(_tach)
	# readout over the bottom of the arc: speed, unit and gear centred on one text baseline
	var readout := BaselineRow.new()
	readout.baseline = 110.0
	readout.gaps = [8.0, 10.0]
	readout.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_speed_label = label("0", 44, Color.WHITE, true, 800, true, -1.0)
	var unit := label("KM/H", 11, Color(1, 1, 1, 0.55), false, 700, false, 1.0)
	var gear := panel(box(Color(1.0, 0.8, 0.0, 0.18), 6.0, Color(1.0, 0.8, 0.0, 0.55), 1), Vector2(10, 3))
	_gear_label = label("N", 20, Color("ffd53d"), true, 800)
	_gear_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	gear.add_child(_gear_label)
	_speed_label.set_meta("above_baseline", _speed_label.get_theme_font("font").get_ascent(44))
	unit.set_meta("above_baseline", unit.get_theme_font("font").get_ascent(11))
	gear.set_meta("above_baseline", _gear_label.get_theme_font("font").get_ascent(20) + 4.0)
	for item in [_speed_label, unit, gear]:
		readout.add_child(item)
	_tach.add_child(readout)
	readout.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	readout.offset_top = -120
	readout.offset_bottom = 0

	var row := HBoxContainer.new()
	_surface_label = label("PACKED DIRT", 10, Color("f3c48f"), false, 700, false, 0.9)
	_surface_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_surface_styles[""] = _pill_style(Color(145 / 255.0, 92 / 255.0, 48 / 255.0, 0.35), Color(212 / 255.0, 148 / 255.0, 86 / 255.0, 0.5))
	_surface_styles["mud"] = _pill_style(Color(102 / 255.0, 58 / 255.0, 22 / 255.0, 0.55), Color("c77d3e"))
	_surface_styles["water"] = _pill_style(Color(22 / 255.0, 148 / 255.0, 205 / 255.0, 0.45), Color("4fd1ff"))
	_surface_styles["grass"] = _pill_style(Color(54 / 255.0, 138 / 255.0, 42 / 255.0, 0.45), Color("7ee35a"))
	_surface_colors = {"": Color("f3c48f"), "mud": Color("ffcca0"), "water": Color("c2f0ff"), "grass": Color("d0ffc0")}
	_surface_pill = PanelContainer.new()
	_surface_pill.name = "Surface"
	_surface_pill.focus_mode = Control.FOCUS_NONE
	_surface_pill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_surface_pill.add_theme_stylebox_override("panel", _surface_styles[""])
	_surface_pill.add_child(_surface_label)
	_mud_label = label("MUD: 0%", 11, Color(1, 1, 1, 0.65), true, 700, false, 0.8)
	_mud_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_mud_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_mud_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.add_child(_surface_pill)
	row.add_child(_mud_label)
	column.add_child(row)
	_root.add_child(tach)


static func _pill_style(background: Color, border: Color) -> StyleBoxFlat:
	var style := box(background, 99.0, border, 1)
	style.content_margin_left = 9
	style.content_margin_right = 9
	style.content_margin_top = 3
	style.content_margin_bottom = 3
	return style


# --- Sandbox panel --------------------------------------------------------------------------------

const GUI_WIDTH := 245.0       # lil-gui's default width
const ROW_HEIGHT := 20.0       # its rows...
const TITLE_HEIGHT := 25.0     # ...its title bars
const NAME_WIDTH := 96.0       # the caption's share of a row, its right padding included (lil-gui
                              # gives it 45 %; this font is wider than the web build's, so a little less)
const WIDGET := Color(38 / 255.0, 46 / 255.0, 62 / 255.0, 0.85)
const HOVER := Color(58 / 255.0, 70 / 255.0, 96 / 255.0, 0.95)
const TITLE_BACKGROUND := Color(22 / 255.0, 27 / 255.0, 36 / 255.0, 0.9)
const TEXT := Color("e4e8f0")


## The web version's "RALLY SANDBOX" panel, laid out like its lil-gui: a 245 px column with a
## title bar and 20 px rows 4 px apart, captions in the left 45 % and the widgets in the rest.
func _build_sandbox() -> void:
	var sandbox := panel(box(Color(12 / 255.0, 16 / 255.0, 22 / 255.0, 0.94), 10.0, Color(1, 1, 1, 0.14), 1), Vector2.ZERO)
	sandbox.name = "Sandbox"
	sandbox.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	sandbox.offset_left = -GUI_WIDTH - 15.0
	sandbox.offset_right = -15.0
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 0)
	sandbox.add_child(column)
	var title_style := box(TITLE_BACKGROUND, 10.0)
	title_style.corner_radius_bottom_left = 0
	title_style.corner_radius_bottom_right = 0
	var title := panel(title_style, Vector2(4, 0))
	title.custom_minimum_size = Vector2(0, TITLE_HEIGHT)
	title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var caption := label("\u25be RALLY SANDBOX", 11, TEXT, true, 600)
	caption.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	title.add_child(caption)
	column.add_child(title)

	var stage := _section(column, "Stage", false)
	_choice(stage, "Time of Day", Config.TIME_PRESETS.keys(), Config.time_of_day, func(name: String) -> void: Config.time_of_day = name)
	_choice(stage, "Quality", Config.QUALITY.keys(), Config.quality, func(name: String) -> void:
		quality_picked.emit()
		Config.quality = name)
	_check(stage, "Lens Effects", Config.lens_effects, func(value: bool) -> void: Config.lens_effects = value)

	var garage := _section(column, "Car", true)
	_choice(garage, "Car Livery", Config.liveries, Config.livery, func(name: String) -> void: Config.livery = name)
	_check(garage, "Rally Lights", Config.headlights, func(value: bool) -> void: Config.headlights = value)
	_slider(garage, "Tire Pressure", 0.0, 3.2, 0.1, Config.tire_pressure, func(value: float) -> void: Config.tire_pressure = value)
	var tires := _row(garage, "")
	_tire_label = label("", 10, Color("ffdd57"), true, 400)
	_tire_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tires.add_child(_tire_label)
	_action(garage, "Wash Mud Off Car", func() -> void: wash_car_requested.emit())
	_action(garage, "Reset Car (R)", func() -> void: reset_car_requested.emit())

	var simulation := _section(column, "Simulation", false)
	_slider(simulation, "Mud Softness", 0.2, 2.0, 0.05, Config.mud_softness, func(value: float) -> void: Config.mud_softness = value)
	_slider(simulation, "Water Level", -0.75, 0.15, 0.02, Config.water_level, func(value: float) -> void: Config.water_level = value)
	_slider(simulation, "Spray & Smoke", 0.2, 1.8, 0.05, Config.particle_intensity, func(value: float) -> void: Config.particle_intensity = value)
	_action(simulation, "Smooth Terrain (T)", func() -> void: reset_terrain_requested.emit())

	# Camera sits at the top level, as it did in the web panel
	_choice(column, "Camera", Config.CAMERA_MODES, Config.camera_mode, func(mode: String) -> void: Config.camera_mode = mode, true)
	_root.add_child(sandbox)


## A collapsible folder: returns the column its rows go into.
func _section(column: VBoxContainer, title: String, open: bool) -> VBoxContainer:
	var header := Button.new()
	header.focus_mode = Control.FOCUS_NONE
	header.custom_minimum_size = Vector2(0, TITLE_HEIGHT)
	header.alignment = HORIZONTAL_ALIGNMENT_LEFT
	# the title background as a bar with a rule above and, while open, below, in a rounded,
	# bordered box that holds the whole folder
	var bar := box(TITLE_BACKGROUND, 9.0, WIDGET, 1)
	bar.corner_radius_bottom_left = 0
	bar.corner_radius_bottom_right = 0
	bar.border_width_left = 0
	bar.border_width_right = 0
	bar.content_margin_left = 4
	bar.content_margin_right = 4
	bar.content_margin_top = 2
	bar.content_margin_bottom = 2
	var closed_bar := bar.duplicate() as StyleBoxFlat
	closed_bar.border_width_bottom = 0
	closed_bar.content_margin_bottom = 3
	closed_bar.corner_radius_bottom_left = 9
	closed_bar.corner_radius_bottom_right = 9
	var hovered := bar.duplicate() as StyleBoxFlat
	hovered.bg_color = Color(TITLE_BACKGROUND, 0.85)
	header.set_meta("open_bar", bar)
	header.set_meta("closed_bar", closed_bar)
	header.add_theme_stylebox_override("hover", hovered)
	header.add_theme_stylebox_override("pressed", hovered)
	header.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	header.add_theme_font_override("font", font(FONT_MONO, 600))
	header.add_theme_font_size_override("font_size", 11)
	for prop in ["font_color", "font_hover_color", "font_pressed_color"]:
		header.add_theme_color_override(prop, TEXT)
	var body := VBoxContainer.new()
	body.add_theme_constant_override("separation", 0)
	_set_folder(header, body, title, open)
	header.pressed.connect(func() -> void: _set_folder(header, body, title, not body.visible))
	var frame := panel(box(Color(0, 0, 0, 0), 10.0, Color(1, 1, 1, 0.14), 1), Vector2.ZERO)
	var stack := VBoxContainer.new()
	stack.add_theme_constant_override("separation", 0)
	frame.add_child(stack)
	stack.add_child(header)
	stack.add_child(body)
	# the folder box stands 3 px in from the panel's edges
	var inset := MarginContainer.new()
	inset.add_theme_constant_override("margin_left", 3)
	inset.add_theme_constant_override("margin_right", 3)
	inset.add_child(frame)
	column.add_child(inset)
	_folders[title] = [header, body]
	return body


func _set_folder(header: Button, body: VBoxContainer, title: String, open: bool) -> void:
	body.visible = open
	header.text = ("\u25be " if open else "\u25b8 ") + title
	header.add_theme_stylebox_override("normal", header.get_meta("open_bar") if open else header.get_meta("closed_bar"))


## Opens or closes one of the panel's folders.
func set_folder_open(title: String, open: bool) -> void:
	if _folders.has(title):
		var folder: Array = _folders[title]
		_set_folder(folder[0], folder[1], title, open)


## A controller row (lil-gui): 4 px of space and of side padding around a 20 px line; the caption
## takes the left 45 % unless `title` is empty. Returns the line, for the widget.
func _row(body: VBoxContainer, title: String, after_folder := false) -> HBoxContainer:
	var frame := MarginContainer.new()
	frame.add_theme_constant_override("margin_left", 4)
	frame.add_theme_constant_override("margin_right", 4)
	frame.add_theme_constant_override("margin_top", 0 if after_folder else 4)
	frame.add_theme_constant_override("margin_bottom", 4)
	var line_style := box(Color(0, 0, 0, 0), 0.0, WIDGET, 1)
	line_style.set_border_width_all(0)
	# a controller right after a folder: a rule on top, its upper margin becomes padding
	line_style.border_width_top = 1 if after_folder else 0
	var line := panel(line_style, Vector2.ZERO)
	(line.get_theme_stylebox("panel") as StyleBoxFlat).content_margin_top = 4.0 if after_folder else 0.0
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 4)
	if title != "":
		var caption := label(title, 11, TEXT, true, 400)
		caption.custom_minimum_size = Vector2(NAME_WIDTH - 4.0, ROW_HEIGHT)
		caption.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		row.add_child(caption)
	line.add_child(row)
	frame.add_child(line)
	body.add_child(frame)
	return row


## lil-gui's widget skin for a button-like control: the widget colour, 2 px corners, its text font.
func _skin(control: Control, padding := Vector2(4, 0)) -> void:
	control.focus_mode = Control.FOCUS_NONE
	control.add_theme_font_override("font", font(FONT_MONO, 400))
	control.add_theme_font_size_override("font_size", 11)
	for prop in ["font_color", "font_hover_color", "font_pressed_color", "font_hover_pressed_color", "font_focus_color"]:
		control.add_theme_color_override(prop, TEXT)
	var make := func(background: Color) -> StyleBoxFlat:
		var style := box(background, 2.0)
		style.content_margin_left = padding.x
		style.content_margin_right = padding.x
		style.content_margin_top = padding.y
		style.content_margin_bottom = padding.y
		return style
	control.add_theme_stylebox_override("normal", make.call(WIDGET))
	control.add_theme_stylebox_override("disabled", make.call(Color(WIDGET, 0.5)))
	control.add_theme_stylebox_override("hover", make.call(HOVER))
	control.add_theme_stylebox_override("pressed", make.call(HOVER))
	control.add_theme_stylebox_override("hover_pressed", make.call(HOVER))
	control.add_theme_stylebox_override("focus", StyleBoxEmpty.new())


## lil-gui's "\u2195" beside an option.
static func _arrow_icon() -> ImageTexture:
	var image := Image.create(6, 7, false, Image.FORMAT_RGBA8)
	var ink := Color(0.894, 0.91, 0.941, 0.8)
	for y in 3:
		for x in range(2 - y, 4 + y):
			image.set_pixel(x, y, ink)
			image.set_pixel(x, 6 - y, ink)
	return ImageTexture.create_from_image(image)


## Its 15 px checkbox, with or without the tick.
static func _check_icon(ticked: bool) -> ImageTexture:
	var image := Image.create(15, 15, false, Image.FORMAT_RGBA8)
	for y in 15:
		for x in 15:
			var edge: bool = x == 0 or y == 0 or x == 14 or y == 14
			image.set_pixel(x, y, Color(1, 1, 1, 0.25) if edge else WIDGET)
	if ticked:
		for i in 4:
			image.set_pixel(3 + i, 7 + i, Color.WHITE)
			image.set_pixel(4 + i, 7 + i, Color.WHITE)
		for i in 6:
			image.set_pixel(7 + i, 10 - i, Color.WHITE)
			image.set_pixel(7 + i, 9 - i, Color.WHITE)
	return ImageTexture.create_from_image(image)


static func _empty_icon() -> ImageTexture:
	return ImageTexture.create_from_image(Image.create(1, 1, false, Image.FORMAT_RGBA8))


func _choice(body: VBoxContainer, title: String, items: Array, current: String, on_pick: Callable, after_folder := false) -> void:
	var row := _row(body, title, after_folder)
	var pick := OptionButton.new()
	pick.fit_to_longest_item = false
	pick.alignment = HORIZONTAL_ALIGNMENT_LEFT
	pick.icon_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	pick.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pick.custom_minimum_size = Vector2(0, ROW_HEIGHT)
	pick.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_skin(pick, Vector2(5, 0))
	(pick.get_theme_stylebox("normal") as StyleBoxFlat).content_margin_right = 9
	pick.add_theme_icon_override("arrow", _arrow_icon())
	pick.add_theme_constant_override("h_separation", 0)
	var popup: PopupMenu = pick.get_popup()
	popup.add_theme_font_override("font", font(FONT_MONO, 400))
	popup.add_theme_font_size_override("font_size", 11)
	popup.add_theme_color_override("font_color", TEXT)
	popup.add_theme_color_override("font_hover_color", Color.WHITE)
	popup.add_theme_stylebox_override("panel", box(TITLE_BACKGROUND, 4.0, Color(1, 1, 1, 0.14), 1))
	popup.add_theme_stylebox_override("hover", box(HOVER, 3.0))
	for item in items:
		pick.add_item(item)
		pick.set_item_metadata(pick.item_count - 1, item)
	pick.select(maxi(items.find(current), 0))
	pick.item_selected.connect(func(index: int) -> void: on_pick.call(pick.get_item_metadata(index)))
	row.add_child(pick)
	_choices[title] = [pick, items]


func _check(body: VBoxContainer, title: String, current: bool, on_toggle: Callable, after_folder := false) -> void:
	var row := _row(body, title, after_folder)
	var check := CheckBox.new()
	check.focus_mode = Control.FOCUS_NONE
	check.button_pressed = current
	check.custom_minimum_size = Vector2(15, 15)
	check.add_theme_icon_override("checked", _check_icon(true))
	check.add_theme_icon_override("unchecked", _check_icon(false))
	check.add_theme_icon_override("radio_checked", _check_icon(true))
	check.add_theme_icon_override("radio_unchecked", _check_icon(false))
	for state in ["normal", "hover", "pressed", "hover_pressed", "disabled", "focus"]:
		check.add_theme_stylebox_override(state, StyleBoxEmpty.new())
	check.toggled.connect(on_toggle)
	row.add_child(check)
	_checks[title] = check


## A slider across the widget area and its number to the right (27 % of the row, at least 45 px).
func _slider(body: VBoxContainer, title: String, low: float, high: float, step: float, value: float, on_change: Callable) -> void:
	var row := _row(body, title)
	var slider := HSlider.new()
	slider.min_value = low
	slider.max_value = high
	slider.step = step
	slider.value = value
	slider.focus_mode = Control.FOCUS_NONE
	slider.custom_minimum_size = Vector2(0, ROW_HEIGHT)
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	slider.size_flags_stretch_ratio = 61.8
	var track := box(WIDGET, 2.0)
	track.content_margin_top = ROW_HEIGHT * 0.5
	track.content_margin_bottom = ROW_HEIGHT * 0.5
	slider.add_theme_stylebox_override("slider", track)
	# lil-gui's slider: a filled part ending in a 2 px knob, no grabber of its own
	var fill := box(HOVER, 2.0)
	fill.content_margin_top = ROW_HEIGHT * 0.5
	fill.content_margin_bottom = ROW_HEIGHT * 0.5
	fill.border_width_right = 2
	fill.border_color = Color("ffdd57")
	slider.add_theme_stylebox_override("grabber_area", fill)
	slider.add_theme_stylebox_override("grabber_area_highlight", fill)
	for icon in ["grabber", "grabber_highlight", "grabber_disabled"]:
		slider.add_theme_icon_override(icon, _empty_icon())
	slider.value_changed.connect(func(new_value: float) -> void:
		on_change.call(new_value)
		(_slider_labels[title] as Label).text = "%.2f" % new_value)
	var number_style := box(WIDGET, 2.0)
	number_style.content_margin_left = 3
	var number := panel(number_style, Vector2.ZERO)
	number.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	number.size_flags_stretch_ratio = 63.5
	number.custom_minimum_size = Vector2(45, 0)
	var text := label("%.2f" % value, 11, Color("ffdd57"), true, 400)
	text.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	number.add_child(text)
	row.add_child(slider)
	row.add_child(number)
	_sliders[title] = slider
	_slider_labels[title] = text


var _sliders := {}
var _slider_labels := {}
var _folders := {}    # title -> [header button, rows]


func _action(body: VBoxContainer, title: String, on_press: Callable) -> void:
	var row := _row(body, "")
	var press := Button.new()
	press.text = title
	press.custom_minimum_size = Vector2(0, ROW_HEIGHT)
	press.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_skin(press)
	press.pressed.connect(on_press)
	row.add_child(press)


func _sync_controls() -> void:
	_camera_button.text = "Camera: %s (C)" % Config.camera_mode
	_audio_button.text = "Audio: %s (M)" % ("On" if Config.audio_enabled else "Off")
	var active := box(Color(56 / 255.0, 239 / 255.0, 125 / 255.0, 0.2), 99.0, Color(56 / 255.0, 239 / 255.0, 125 / 255.0, 0.6), 1)
	active.content_margin_left = 12
	active.content_margin_right = 12
	active.content_margin_top = 6
	active.content_margin_bottom = 6
	if Config.audio_enabled:
		_audio_button.add_theme_stylebox_override("normal", active)
		_audio_button.add_theme_color_override("font_color", Color("9effc4"))
	else:
		_audio_button.add_theme_stylebox_override("normal", _camera_button.get_theme_stylebox("normal"))
		_audio_button.add_theme_color_override("font_color", Color(1, 1, 1, 0.88))
	_hud_button.text = "Show HUD (H)" if not _root.visible else "Hide HUD (H)"
	for title in _choices:
		var pick: OptionButton = _choices[title][0]
		var items: Array = _choices[title][1]
		var current: String = Config.camera_mode if title == "Camera" else Config.livery if title == "Car Livery" else Config.time_of_day if title == "Time of Day" else Config.quality
		if title in ["Camera", "Car Livery", "Time of Day", "Quality"]:
			pick.select(maxi(items.find(current), 0))
	for title in _sliders:
		var setting: float = Config.mud_softness if title == "Mud Softness" else Config.water_level if title == "Water Level" else Config.tire_pressure if title == "Tire Pressure" else Config.particle_intensity
		_sliders[title].set_value_no_signal(setting)
		(_slider_labels[title] as Label).text = "%.2f" % _sliders[title].value
	_checks["Lens Effects"].set_pressed_no_signal(Config.lens_effects)
	_checks["Rally Lights"].set_pressed_no_signal(Config.headlights)


func toggle_hud() -> void:
	set_shown(not _root.visible)


func set_shown(shown: bool) -> void:
	_root.visible = shown
	_hud_button.text = "Show HUD (H)" if not shown else "Hide HUD (H)"


# --- Per frame -------------------------------------------------------------------------------------

func update_hud(stats: Dictionary, elapsed: float) -> void:
	_speed_label.text = str(stats.speed_kmh)
	if stats.fwd_speed < -0.5:
		_gear_label.text = "R"
	elif stats.speed_kmh < 2 and stats.throttle == 0.0:
		_gear_label.text = "N"
	else:
		_gear_label.text = str(mini(6, maxi(1, int(stats.speed_kmh / 22) + 1)))
	var gear_span := 22
	var rpm := 14.0
	if not (stats.speed_kmh < 3 and stats.throttle == 0.0):
		rpm = clampf(((stats.speed_kmh % gear_span) / float(gear_span)) * 72.0 + 24.0 + (12.0 if stats.throttle > 0.0 else 0.0), 14.0, 98.0)
	_tach.rpm = rpm
	_tach.queue_redraw()
	_surface_label.text = car.surface_label
	_surface_pill.add_theme_stylebox_override("panel", _surface_styles[car.surface_class])
	_surface_label.add_theme_color_override("font_color", _surface_colors[car.surface_class])
	_mud_label.text = "MUD: %d%%" % int(round(car.mud_level * 100))
	# the tyres' air: pressure and temperature per corner (FL with FR on one line, RL with RR on the other)
	if elapsed - _tire_readout_at > 0.15:
		_tire_readout_at = elapsed
		_tire_label.text = "FL %.1f bar %3.0f\u00b0   FR %.1f bar %3.0f\u00b0\nRL %.1f bar %3.0f\u00b0   RR %.1f bar %3.0f\u00b0" % [
			car.tire_pressures[0], car.tire_temperatures[0], car.tire_pressures[1], car.tire_temperatures[1],
			car.tire_pressures[2], car.tire_temperatures[2], car.tire_pressures[3], car.tire_temperatures[3]]
	_minimap.refresh(elapsed)
