@tool
extends Control

const StageSkin = preload("res://scripts/ui/stage_skin.gd")
const Frame = preload("res://scripts/ui/scan/scan_frame.gd")

@export var downward := StageSkin.BLUE
@export var upward := Color("#57ffcb")
@export_range(1.0, 6.0, 0.5) var thickness := 3.0
@export_range(0, 6) var trails := 6

var frame: Frame
var _skin := StageSkin.new(self)


func _draw() -> void:
	if frame == null or frame.session == null:
		return
	var timeline: ScanTimeline = frame.session.timeline
	var down := timeline.is_downward(timeline.pass_index_for_time(frame.time))
	var y := timeline.line_y(frame.time, frame.top, frame.bottom)
	_skin.draw_scan(frame.rect, y, down, downward if down else upward, thickness, trails)
	for n: Dictionary in frame.active_locks:
		if n.is_empty():
			continue
		var center := Vector2(frame.note_x_for(n), y)
		_skin.draw_gem(center, frame.radius, frame.gold, frame.highlight, 1.0, 1.0, 0.0)
		_skin.draw_lock_progress(center, frame.radius, frame.lock_progress(n))
