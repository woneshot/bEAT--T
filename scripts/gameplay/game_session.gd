class_name GameSession
extends RefCounted

var chart: Dictionary
var notes: Array[Dictionary] = []
var total_units := 0
var judged_units := 0
var perfect_count := 0
var good_count := 0
var miss_count := 0
var combo := 0
var max_combo := 0
var score := 0
var finished := false
var chart_end_ms := 0.0


func _init(chart_data: Dictionary) -> void:
	chart = chart_data
	var raw_notes: Array = chart.get("notes", [])
	for raw_note: Variant in raw_notes:
		var note: Dictionary = (raw_note as Dictionary).duplicate(true)
		note["state"] = "pending"
		note["grade"] = ""
		note["resolved_at_ms"] = -1.0
		var note_type := String(note["type"])
		if note_type == "space_hold" or note_type == "mouse_hold":
			note["head_grade"] = ""
			note["hold_start_ms"] = float(note["time_ms"])
			note["outside_ms"] = 0.0
			total_units += 1
			chart_end_ms = maxf(chart_end_ms, float(note["end_ms"]))
		elif note_type == "drag":
			var point_states: Array[String] = []
			var points: Array = note["points"]
			for point_index in points.size():
				point_states.append("pending")
			note["point_states"] = point_states
			note["active_point"] = 0
			total_units += points.size()
			chart_end_ms = maxf(chart_end_ms, float((points.back() as Dictionary)["time_ms"]))
		else:
			total_units += 1
			chart_end_ms = maxf(chart_end_ms, float(note["time_ms"]))
		notes.append(note)
	notes.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return int(a["time_ms"]) < int(b["time_ms"])
	)


func accuracy() -> float:
	if judged_units == 0:
		return 100.0
	var earned := perfect_count * GameRules.SCORE_PERFECT + good_count * GameRules.SCORE_GOOD
	return float(earned) / float(judged_units * GameRules.SCORE_PERFECT) * 100.0


func max_score() -> int:
	return total_units * GameRules.SCORE_PERFECT


func rank() -> String:
	return GameRules.rank_for_accuracy(accuracy())


func advance(
	song_time_ms: float,
	pointer: Vector2,
	mouse_down: bool,
	space_down: bool,
	space_just_pressed: bool,
	mouse_just_pressed: bool,
	delta_ms: float
) -> void:
	if finished:
		return

	for note in notes:
		var state := String(note["state"])
		if state == "pending":
			_advance_pending(note, song_time_ms, pointer, space_just_pressed, mouse_just_pressed)
		elif state == "holding":
			_advance_hold(note, song_time_ms, pointer, mouse_down, space_down, delta_ms)
		elif state == "holding_drag":
			_advance_drag(note, song_time_ms, pointer, mouse_down)

	finished = judged_units >= total_units


func _advance_pending(
	note: Dictionary,
	song_time_ms: float,
	pointer: Vector2,
	space_just_pressed: bool,
	mouse_just_pressed: bool
) -> void:
	var target_ms := float(note["time_ms"])
	if song_time_ms < target_ms - GameRules.GOOD_MS:
		return
	if song_time_ms > target_ms + GameRules.GOOD_MS:
		_miss_note(note, song_time_ms)
		return

	var note_type := String(note["type"])
	var cell: Vector2i = note["cell"]
	var center := GameRules.cell_center(cell)
	var accepted := false
	if note_type == "space_tap" or note_type == "space_hold":
		accepted = space_just_pressed
	else:
		accepted = mouse_just_pressed and GameRules.is_pointer_hit(center, pointer)
	if not accepted:
		return

	var grade := GameRules.judge_delta(song_time_ms - target_ms)
	if grade == "miss":
		return
	if note_type == "space_tap" or note_type == "mouse_tap":
		_record_hit(grade)
		note["state"] = "hit"
		note["grade"] = grade
		note["resolved_at_ms"] = song_time_ms
	elif note_type == "space_hold" or note_type == "mouse_hold":
		note["state"] = "holding"
		note["grade"] = grade
		note["head_grade"] = grade
		note["hold_start_ms"] = target_ms
		note["outside_ms"] = 0.0
	elif note_type == "drag":
		note["state"] = "holding_drag"
		note["grade"] = grade
		note["point_states"][0] = grade
		note["active_point"] = 1
		_record_hit(grade)


func _advance_hold(
	note: Dictionary,
	song_time_ms: float,
	pointer: Vector2,
	mouse_down: bool,
	space_down: bool,
	delta_ms: float
) -> void:
	var end_ms := float(note["end_ms"])
	var completion_start := end_ms - GameRules.GOOD_MS
	var note_type := String(note["type"])
	var held := false

	if note_type == "space_hold":
		held = space_down
	else:
		var center := GameRules.cell_center(note["cell"] as Vector2i)
		if GameRules.is_pointer_hit(center, pointer):
			note["outside_ms"] = 0.0
		else:
			note["outside_ms"] = float(note["outside_ms"]) + delta_ms
		held = mouse_down and float(note["outside_ms"]) <= GameRules.HOLD_GRACE_MS

	if held and song_time_ms >= completion_start:
		var grade := String(note["head_grade"])
		_record_hit(grade)
		note["state"] = "hit"
		note["grade"] = grade
		note["resolved_at_ms"] = song_time_ms
		return

	if not held and song_time_ms < completion_start:
		var start_ms := float(note["hold_start_ms"])
		var duration := maxf(end_ms - start_ms, 1.0)
		var held_fraction := clampf((song_time_ms - start_ms) / duration, 0.0, 1.0)
		if held_fraction >= 0.5:
			_record_hit("good")
			note["state"] = "hit"
			note["grade"] = "good"
		else:
			_record_miss(1)
			note["state"] = "miss"
			note["grade"] = "miss"
		note["resolved_at_ms"] = song_time_ms


func _advance_drag(note: Dictionary, song_time_ms: float, pointer: Vector2, mouse_down: bool) -> void:
	var points: Array = note["points"]
	var active_point := int(note["active_point"])
	if active_point >= points.size():
		note["state"] = "hit"
		return

	if not mouse_down:
		var remaining := points.size() - active_point
		_record_miss(remaining)
		note["state"] = "miss"
		note["grade"] = "miss"
		note["resolved_at_ms"] = song_time_ms
		return

	var point: Dictionary = points[active_point]
	var target_ms := float(point["time_ms"])
	if song_time_ms < target_ms - GameRules.GOOD_MS:
		return
	var center := GameRules.cell_center(point["cell"] as Vector2i)
	if GameRules.is_pointer_hit(center, pointer):
		var grade := GameRules.judge_delta(song_time_ms - target_ms)
		if grade != "miss":
			note["point_states"][active_point] = grade
			note["active_point"] = active_point + 1
			_record_hit(grade)
			if active_point + 1 >= points.size():
				note["state"] = "hit"
				note["grade"] = grade
				note["resolved_at_ms"] = song_time_ms
			return

	if song_time_ms > target_ms + GameRules.GOOD_MS:
		var remaining := points.size() - active_point
		_record_miss(remaining)
		note["state"] = "miss"
		note["grade"] = "miss"
		note["resolved_at_ms"] = song_time_ms


func _miss_note(note: Dictionary, song_time_ms: float) -> void:
	var units := 1
	if String(note["type"]) == "drag":
		units = (note["points"] as Array).size()
	_record_miss(units)
	note["state"] = "miss"
	note["grade"] = "miss"
	note["resolved_at_ms"] = song_time_ms


func _record_hit(grade: String) -> void:
	judged_units += 1
	if grade == "perfect":
		perfect_count += 1
	elif grade == "good":
		good_count += 1
	score += GameRules.score_for_grade(grade)
	combo += 1
	max_combo = maxi(max_combo, combo)


func _record_miss(count: int) -> void:
	judged_units += count
	miss_count += count
	combo = 0
