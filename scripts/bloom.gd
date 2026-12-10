class_name UnrealBloom
extends Node
## three.js' UnrealBloomPass (r165), reproduced for this port instead of the engine's glow: the bright
## parts of the HDR frame are blurred with Gaussians at five scales and summed; the grade pass adds
## the result to the frame.
##
## Every step renders into its own SubViewport. Godot draws nested viewports innermost first and
## siblings in scene order (RendererViewport::_sort_active_viewports), so the steps are siblings
## here, listed in the order in which they read each other, under the stage viewport of the scene:
## a step nested in the one it reads would only ever see that one's previous frame.

const RADII := [3, 5, 7, 9, 11]   # Gaussian sigma in texels of each level
const WEIGHTS := [1.0, 0.8, 0.6, 0.4, 0.2]

var enabled := true   # the harness turns it off for raw-lighting comparisons
var strength := 0.36   # TIME_PRESETS bloom of the web version
var texture: ViewportTexture   # the summed levels

var _source: Texture2D
var _steps: Array[SubViewport] = []
var _bright_material: ShaderMaterial
var _composite_material: ShaderMaterial


func _init(source: Texture2D) -> void:
	_source = source


func _ready() -> void:
	_build()


## Window size or source texture changed: the chain is cheap, so it is just rebuilt.
func rebuild(source: Texture2D) -> void:
	_source = source
	for step in _steps:
		step.queue_free()
	_steps.clear()
	_build()


func _build() -> void:
	var window: Vector2 = get_viewport().get_visible_rect().size
	# the bright pass and the first blur level are drawn at half the window resolution
	var size := Vector2i(maxi(1, roundi(window.x / 2.0)), maxi(1, roundi(window.y / 2.0)))
	_bright_material = ShaderMaterial.new()
	_bright_material.shader = preload("res://shaders/bloom_bright.gdshader")
	_bright_material.set_shader_parameter("source_tex", _source)
	var parent: SubViewport = _add_step(self, _bright_material, size)
	var mips: Array[ViewportTexture] = []
	for level in RADII.size():
		if level > 0:
			size = Vector2i(maxi(1, roundi(size.x / 2.0)), maxi(1, roundi(size.y / 2.0)))
		var blur := ShaderMaterial.new()
		blur.shader = preload("res://shaders/bloom_blur.gdshader")
		blur.set_shader_parameter("u_texel", Vector2(1.0 / size.x, 1.0 / size.y))
		blur.set_shader_parameter("u_radius", RADII[level])
		blur.set_shader_parameter("u_direction", Vector2(1.0, 0.0))
		blur.set_shader_parameter("source_tex", parent.get_texture())
		parent = _add_step(self, blur, size)
		var vertical := blur.duplicate() as ShaderMaterial
		vertical.set_shader_parameter("source_tex", parent.get_texture())
		vertical.set_shader_parameter("u_direction", Vector2(0.0, 1.0))
		parent = _add_step(self, vertical, size)
		mips.append(parent.get_texture())
	_composite_material = ShaderMaterial.new()
	_composite_material.shader = preload("res://shaders/bloom_composite.gdshader")
	for level in RADII.size():
		_composite_material.set_shader_parameter("mip_tex_%d" % (level + 1), mips[level])
	parent = _add_step(self, _composite_material, _steps[1].size)
	texture = parent.get_texture()
	apply_parameters()


## A full-frame quad drawn into a new HDR viewport that is a child node of `parent`; returns the viewport.
func _add_step(parent: Node, material: ShaderMaterial, size: Vector2i) -> SubViewport:
	var viewport := SubViewport.new()
	viewport.disable_3d = true
	viewport.use_hdr_2d = true
	viewport.size = size
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	viewport.gui_disable_input = true
	var rect := ColorRect.new()
	rect.material = material
	rect.size = Vector2(size)
	viewport.add_child(rect)
	parent.add_child(viewport)
	_steps.append(viewport)
	return viewport


func apply_parameters() -> void:
	for step in _steps:
		step.render_target_update_mode = SubViewport.UPDATE_ALWAYS if enabled else SubViewport.UPDATE_DISABLED
	_bright_material.set_shader_parameter("source_tex", _source)
	_composite_material.set_shader_parameter("u_strength", strength if enabled else 0.0)
