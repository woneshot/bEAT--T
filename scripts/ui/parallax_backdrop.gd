extends CanvasLayer

## Editor-visible layered backdrop. Every decorative element lives in
## scenes/ui/parallax_backdrop.tscn and its reusable component scenes; this
## script only drives parallax offsets and lightweight node animation.

@export var enabled := true
@export_range(0.0, 2.0, 0.05) var parallax_strength := 1.0
@export_range(0.0, 2.0, 0.05) var menu_drift_strength := 0.65
@export_range(0.0, 60.0, 1.0) var menu_animation_fps := 20.0
@export_range(0.5, 20.0, 0.5) var driver_smoothing := 5.0
@export var far_shift := 10.0
@export var mid_shift := 24.0
@export var near_shift := 44.0
@export var sparkle_shift := 52.0

@onready var _far_layer: Parallax2D = $FarLayer
@onready var _mid_layer: Parallax2D = $MidLayer
@onready var _near_layer: Parallax2D = $NearLayer
@onready var _equalizer_layer: Control = $EqualizerLayer
@onready var _sparkle_layer: Parallax2D = $SparkleLayer
@onready var _speed_lines: Node2D = $FarLayer/SpeedLines
@onready var _card_left: Node2D = $MidLayer/CardLeft
@onready var _card_right: Node2D = $MidLayer/CardRight

var _time := 0.0
var _driver := Vector2.ZERO
var _external_driver := Vector2.ZERO
var _has_external_driver := false
var _menu_accum := 0.0
var _decorative_layers: Array[CanvasItem] = []
var _speed_lines_base_x := 0.0
var _card_left_base_pos := Vector2.ZERO
var _card_left_base_rot := 0.0
var _card_right_base_pos := Vector2.ZERO
var _card_right_base_rot := 0.0
var _heart_nodes: Array[CanvasItem] = []
var _heart_base_positions: Array[Vector2] = []
var _heart_base_scales: Array[Vector2] = []
var _heart_phases: Array[float] = []
var _heart_base_alpha: Array[float] = []
var _sparkle_nodes: Array[CanvasItem] = []
var _sparkle_base_scales: Array[Vector2] = []
var _sparkle_phases: Array[float] = []
var _sparkle_base_alpha: Array[float] = []
var _equalizer_bars: Array[Control] = []
var _equalizer_meta: Array[Dictionary] = []


func _ready() -> void:
	_decorative_layers = [
		_far_layer,
		_mid_layer,
		_near_layer,
		_equalizer_layer,
		_sparkle_layer,
	]
	_speed_lines_base_x = _speed_lines.position.x
	_card_left_base_pos = _card_left.position
	_card_left_base_rot = _card_left.rotation
	_card_right_base_pos = _card_right.position
	_card_right_base_rot = _card_right.rotation
	_collect_heart_nodes()
	_collect_sparkles()
	_collect_equalizer_bars()
	set_backdrop_enabled(enabled)


func set_external_driver(driver: Vector2) -> void:
	_external_driver = driver
	_has_external_driver = true


func clear_external_driver() -> void:
	_has_external_driver = false
	_menu_accum = 0.0


func get_driver() -> Vector2:
	return _driver


func toggle_backdrop() -> bool:
	set_backdrop_enabled(not enabled)
	return enabled


func set_backdrop_enabled(value: bool) -> void:
	enabled = value
	for layer in _decorative_layers:
		if is_instance_valid(layer):
			layer.visible = enabled
	set_process(enabled)
	if enabled:
		_menu_accum = 0.0


func _process(delta: float) -> void:
	if not enabled:
		return
	var step := delta
	if not _has_external_driver and menu_animation_fps > 0.0:
		_menu_accum += delta
		var interval := 1.0 / menu_animation_fps
		if _menu_accum < interval:
			return
		step = _menu_accum
		_menu_accum = 0.0
	_time += step
	var target: Vector2
	if _has_external_driver:
		target = _external_driver
	else:
		target = Vector2(
			sin(_time * 0.23),
			cos(_time * 0.19)
		) * menu_drift_strength
	target *= parallax_strength
	var blend := 1.0 - exp(-step * driver_smoothing)
	_driver = _driver.lerp(target, blend)
	_far_layer.scroll_offset = _driver * far_shift
	_mid_layer.scroll_offset = _driver * mid_shift
	_near_layer.scroll_offset = _driver * near_shift
	_sparkle_layer.scroll_offset = _driver * sparkle_shift
	_animate_speed_lines()
	_animate_cards()
	_animate_hearts()
	_animate_sparkles()
	_animate_equalizers()


func _collect_heart_nodes() -> void:
	var hearts := $MidLayer/Hearts
	for index in hearts.get_child_count():
		var node := hearts.get_child(index) as CanvasItem
		if node == null:
			continue
		_heart_nodes.append(node)
		_heart_base_positions.append(node.position)
		_heart_base_scales.append(node.scale)
		_heart_phases.append(float(node.get_meta("phase", float(index) * 1.17)))
		_heart_base_alpha.append(node.modulate.a)


func _collect_sparkles() -> void:
	for index in _sparkle_layer.get_child_count():
		var node := _sparkle_layer.get_child(index) as CanvasItem
		if node == null:
			continue
		_sparkle_nodes.append(node)
		_sparkle_base_scales.append(node.scale)
		_sparkle_phases.append(float(node.get_meta("phase", float(index) * 0.73)))
		_sparkle_base_alpha.append(node.modulate.a)


func _collect_equalizer_bars() -> void:
	for side in 2:
		var group := $EqualizerLayer/EqualizerLeft if side == 0 else $EqualizerLayer/EqualizerRight
		for index in group.get_child_count():
			var bar := group.get_child(index) as Control
			if bar == null:
				continue
			_equalizer_bars.append(bar)
			_equalizer_meta.append({
				"side": side,
				"index": index,
				"width": bar.size.x,
				"bottom": bar.position.y + bar.size.y,
				"base_alpha": bar.modulate.a,
			})


func _animate_speed_lines() -> void:
	_speed_lines.position.x = _speed_lines_base_x + fmod(_time * 14.0, 120.0)


func _animate_cards() -> void:
	_card_left.position = _card_left_base_pos + Vector2(0.0, sin(_time * 1.35) * 5.0)
	_card_left.rotation = _card_left_base_rot + sin(_time * 0.82) * 0.025
	_card_right.position = _card_right_base_pos + Vector2(0.0, cos(_time * 1.18) * 5.5)
	_card_right.rotation = _card_right_base_rot - sin(_time * 0.74 + 0.7) * 0.025


func _animate_hearts() -> void:
	for index in _heart_nodes.size():
		var phase := _heart_phases[index]
		var pulse := 0.92 + 0.08 * sin(_time * 2.0 + phase)
		var bob := Vector2(0.0, sin(_time * 1.8 + phase) * 4.0)
		_heart_nodes[index].position = _heart_base_positions[index] + bob
		_heart_nodes[index].scale = _heart_base_scales[index] * pulse
		_heart_nodes[index].modulate.a = _heart_base_alpha[index] * (
			0.72 + 0.28 * (0.5 + 0.5 * sin(_time * 1.6 + phase))
		)


func _animate_sparkles() -> void:
	for index in _sparkle_nodes.size():
		var phase := _sparkle_phases[index]
		var twinkle := 0.55 + 0.45 * (0.5 + 0.5 * sin(_time * 2.8 + phase))
		_sparkle_nodes[index].scale = _sparkle_base_scales[index] * (0.78 + 0.22 * twinkle)
		_sparkle_nodes[index].modulate.a = _sparkle_base_alpha[index] * twinkle


func _animate_equalizers() -> void:
	for index in _equalizer_bars.size():
		var meta: Dictionary = _equalizer_meta[index]
		var bar_index := int(meta["index"])
		var side := int(meta["side"])
		var wave := 0.5 + 0.5 * sin(
			_time * (1.9 + 0.17 * float(bar_index))
			+ float(bar_index) * 0.82
			+ float(side) * 1.4
		)
		var bar_height := 64.0 + 168.0 * wave
		var bar := _equalizer_bars[index]
		bar.position.y = float(meta["bottom"]) - bar_height
		bar.size = Vector2(float(meta["width"]), bar_height)
		bar.modulate.a = float(meta["base_alpha"]) * (0.48 + 0.40 * wave)
