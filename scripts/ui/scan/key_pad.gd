@tool
extends Control

const StageSkin = preload("res://scripts/ui/stage_skin.gd")
const Frame = preload("res://scripts/ui/scan/scan_frame.gd")

const Rules = preload("res://scripts/gameplay/game_rules.gd")

@export_enum("F", "J") var lane := 0
@export var accent := StageSkin.CHANNELS[0]
@export var lock_tint := StageSkin.GOLD

var frame: Frame
var _skin := StageSkin.new(self)


func _draw() -> void:
	if frame == null:
		return
	var held: bool = frame.down[lane]
	var glow := maxf(clampf((frame.flash[lane] - frame.animation) / 0.16, 0, 1), 0.72 if held else 0.0)
	var tag := ""
	if frame.next[lane] or frame.switch_lane == lane:
		glow = maxf(glow, 0.34 + 0.24 * frame.pulse)
		tag = "HOLD" if frame.roll else ("SWITCH" if frame.switch_lane == lane else "NEXT")
	var left := -1.0
	var lock: Dictionary = frame.active_locks[lane]
	if not lock.is_empty():
		tag = "LOCK"
		left = 1.0 - frame.lock_progress(lock)
	draw_set_transform(Vector2.ZERO, 0, size / Vector2(80, 52))
	_skin.draw_pad(lane, Rules.LANE_KEYS[lane], tag, glow, held, left, accent, lock_tint)
