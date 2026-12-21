@tool
extends Node2D

## Standalone F6 and inspector preview. The song clock takes over when bound.
const Frame = preload("res://scripts/ui/scan/scan_frame.gd")
const Loader = preload("res://scripts/gameplay/chart_loader.gd")

@export_group("Preview")
@export_range(0.0, 4.0, 0.005, "suffix:s") var preview_time := 0.76:
	set(value):
		preview_time = value
		_refresh_preview()
## Local seconds, F=0 or J=1, length, horizontal position in the lane.
@export var preview_notes: Array[Vector4]:
	set(value):
		preview_notes = value
		_refresh_preview()
@export_tool_button("Refresh preview") var refresh_preview = _refresh_preview
@export_group("Geometry")
@export_range(20, 58, 1, "suffix:px") var note_radius := 38.0:
	set(value):
		note_radius = value
		_refresh_preview()
@export_range(0, 52, 1, "suffix:px") var edge_padding := 14.0:
	set(value):
		edge_padding = value
		_refresh_preview()
@export_range(0.08, 0.30, 0.01) var lane_margin := 0.20:
	set(value):
		lane_margin = value
		_refresh_preview()
@export_group("Lock")
@export var lock_color := Color("#ffb119"):
	set(value):
		lock_color = value
		_refresh_preview()
@export var lock_light := Color("#fff1a1"):
	set(value):
		lock_light = value
		_refresh_preview()

@onready var field: Control = $Field
@onready var _layers := [$Field/Channels, $Field/Notes, $Field/ScanLine, $KeyF, $KeyJ]

var frame := Frame.new()
var _live := false


func _ready() -> void:
	for layer in _layers:
		layer.frame = frame
	field.resized.connect(_refresh_preview)
	if Engine.is_editor_hint() or get_parent() == get_tree().root:
		_refresh_preview()
	else:
		$Field/PreviewGlass.hide()


func _configure() -> void:
	frame.field_size = field.size
	frame.radius = note_radius
	frame.edge = edge_padding
	frame.margin = lane_margin
	frame.gold = lock_color
	frame.highlight = lock_light


func geometry() -> Dictionary:
	return {"width": field.size.x, "height": field.size.y, "radius": note_radius,
		"edge": edge_padding, "margin": lane_margin}


func bind(session: GameSession, difficulty: String) -> void:
	_live = true
	$Field/PreviewGlass.hide()
	_configure()
	frame.bind(session, difficulty)
	$Readouts.bind(session.chart)


func present(seconds: float, clock: float, keys: Array, flashes: Array, effects: bool) -> void:
	frame.advance(seconds, clock, keys, flashes, effects)
	if _live:
		$Readouts.present(frame)
	for layer in _layers:
		layer.queue_redraw()


func _refresh_preview() -> void:
	if not is_node_ready() or _live:
		return
	_configure()
	var timeline := ScanTimeline.new(Loader.build_passes(6.0, 120.0, 0.0, 2.0))
	var notes: Array[Dictionary] = []
	var pressed := [false, false]
	for slot in preview_notes:
		var t := maxf(0.0, slot.x)
		var lane := clampi(roundi(slot.y), 0, 1)
		var length := maxf(0.0, slot.z)
		var index := timeline.pass_index_for_time(t)
		var state := "pending"
		if t <= preview_time:
			state = "holding" if t + length > preview_time else "hit"
			if state == "holding":
				pressed[lane] = true
		notes.append({"id": str(notes.size()), "time_sec": t, "lane": lane, "duration_sec": length,
			"type": "hold" if length > 0 else "tap", "state": state, "pass_index": index,
			"pattern": "lock" if t + length > timeline.pass_bounds(index).y else "", "x_offset": slot.w})
	notes.sort_custom(func(a: Dictionary, b: Dictionary): return a.time_sec < b.time_sec)
	frame.bind({"timeline": timeline, "notes": notes, "roll_input_mode": "", "recent_judgments": []}, "low")
	present(preview_time, preview_time, pressed, [0.0, 0.0], true)
