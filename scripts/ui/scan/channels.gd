@tool
extends Control

const StageSkin = preload("res://scripts/ui/stage_skin.gd")
const Frame = preload("res://scripts/ui/scan/scan_frame.gd")

@export var left_tint := StageSkin.CHANNELS[0]
@export var right_tint := StageSkin.CHANNELS[1]
@export_range(0.0, 0.4) var idle_alpha := 0.105
@export_range(0, 64) var divider_glow := 34
@export var divider := Color(1.0, 0.88, 0.95, 0.16)

var frame: Frame


func _draw() -> void:
	if frame == null:
		return
	var inset := 4.0
	var mid := size.x * 0.5
	var colors := [left_tint, right_tint]
	for lane in 2:
		var held := 0.05 if frame.down[lane] else 0.0
		var flash := clampf((frame.flash[lane] - frame.animation) / 0.16, 0, 1)
		var cue := 0.035 * frame.pulse if frame.next[lane] else 0.0
		var alpha := idle_alpha + 0.055 * flash + held + cue
		var rect := Rect2(inset if lane == 0 else mid, inset, mid - inset, size.y - 2 * inset)
		_draw_soft_half(rect, colors[lane], alpha, lane == 0)
		if held > 0:
			draw_rect(Rect2(lane * mid + 7, 7, mid - 14, size.y - 14), Color(colors[lane], held))
	if divider_glow > 0:
		_draw_center_glow(Vector2(mid, inset), Vector2(mid, size.y - inset), divider_glow)
	draw_line(Vector2(mid, 15), Vector2(mid, size.y - 15), divider, 2.0, true)


func _draw_soft_half(rect: Rect2, color: Color, outer_alpha: float, outer_on_left: bool) -> void:
	var outer := Color(color, outer_alpha)
	var center := Color(color, outer_alpha * 0.16)
	var points := PackedVector2Array([
		rect.position,
		Vector2(rect.end.x, rect.position.y),
		rect.end,
		Vector2(rect.position.x, rect.end.y),
	])
	if outer_on_left:
		draw_polygon(points, PackedColorArray([outer, center, center, outer]))
	else:
		draw_polygon(points, PackedColorArray([center, outer, outer, center]))


func _draw_center_glow(top: Vector2, bottom: Vector2, half_width: float) -> void:
	var glow := Color(1.0, 0.9, 0.97, 0.06)
	var clear := Color(1.0, 0.9, 0.97, 0.0)
	draw_polygon(
		PackedVector2Array([
			Vector2(top.x - half_width, top.y),
			top,
			bottom,
			Vector2(bottom.x - half_width, bottom.y),
		]),
		PackedColorArray([clear, glow, glow, clear])
	)
	draw_polygon(
		PackedVector2Array([
			top,
			Vector2(top.x + half_width, top.y),
			Vector2(bottom.x + half_width, bottom.y),
			bottom,
		]),
		PackedColorArray([glow, clear, clear, glow])
	)
