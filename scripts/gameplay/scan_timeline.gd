@tool
class_name ScanTimeline
extends RefCounted

var passes: Array[Dictionary] = []


func _init(chart_or_passes: Variant) -> void:
	if typeof(chart_or_passes) == TYPE_DICTIONARY:
		var chart: Dictionary = chart_or_passes
		var scan: Dictionary = chart.get("scan", {})
		var raw_passes: Array = scan.get("passes", [])
		for raw_pass: Variant in raw_passes:
			passes.append((raw_pass as Dictionary).duplicate(true))
	elif typeof(chart_or_passes) == TYPE_ARRAY:
		for raw_pass: Variant in chart_or_passes:
			passes.append((raw_pass as Dictionary).duplicate(true))


func pass_count() -> int:
	return passes.size()


func pass_index_for_time(time_sec: float) -> int:
	if passes.is_empty():
		return 0
	if time_sec <= float(passes[0]["start_sec"]):
		return 0
	var low := 0
	var high := passes.size() - 1
	while low < high:
		var index := (low + high) >> 1
		if time_sec < float(passes[index].end_sec) - 0.0005:
			high = index
		else:
			low = index + 1
	return low


func pass_index_for_note(note: Dictionary) -> int:
	return pass_index_for_time(float(note["time_sec"]))


func progress_for_time(time_sec: float, pass_index: int = -1) -> float:
	if passes.is_empty():
		return 0.0
	var index := pass_index if pass_index >= 0 else pass_index_for_time(time_sec)
	index = clampi(index, 0, passes.size() - 1)
	var entry: Dictionary = passes[index]
	var start_sec := float(entry["start_sec"])
	var end_sec := float(entry["end_sec"])
	if end_sec <= start_sec:
		return 0.0
	return clampf((time_sec - start_sec) / (end_sec - start_sec), 0.0, 1.0)


func is_downward(pass_index: int) -> bool:
	return pass_index % 2 == 0


func line_y(time_sec: float, top_y: float, bottom_y: float) -> float:
	if passes.is_empty():
		return top_y
	var index := pass_index_for_time(time_sec)
	return y_for_time_in_pass(time_sec, index, top_y, bottom_y)


func note_y(note: Dictionary, top_y: float, bottom_y: float) -> float:
	if passes.is_empty():
		return top_y
	var index := pass_index_for_note(note)
	return y_for_time_in_pass(float(note["time_sec"]), index, top_y, bottom_y)


func y_for_time_in_pass(time_sec: float, pass_index: int, top_y: float, bottom_y: float) -> float:
	if passes.is_empty():
		return top_y
	var index := clampi(pass_index, 0, passes.size() - 1)
	var progress := progress_for_time(time_sec, index)
	if is_downward(index):
		return lerpf(top_y, bottom_y, progress)
	return lerpf(bottom_y, top_y, progress)


func pass_bounds(pass_index: int) -> Vector2:
	if passes.is_empty():
		return Vector2.ZERO
	var index := clampi(pass_index, 0, passes.size() - 1)
	return Vector2(float(passes[index]["start_sec"]), float(passes[index]["end_sec"]))
