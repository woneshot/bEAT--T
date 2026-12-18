extends RefCounted

var start := 0.0
var end := 0.0
var speed := 100
var loop := true
var active := false
var editing := false
var message := ""
var previous := ""
var saved := {}


func save_range() -> void:
	saved = {"start": start, "end": end, "speed": speed, "loop": loop}


func cancel() -> void:
	editing = false
	if not saved.is_empty():
		start = saved.start
		end = saved.end
		speed = saved.speed
		loop = saved.loop


func recent(now: float, duration: float) -> void:
	end = minf(duration, maxf(10.0, now))
	start = maxf(0, end - 10.0)
	message = ""


func adjust(seconds: float, tail: bool, duration: float) -> void:
	if tail:
		end = clampf(end + seconds, minf(start + 1.0, duration), duration)
	else:
		start = clampf(start + seconds, 0.0, maxf(0, end - 1.0))
	message = ""


func section(chart: Dictionary) -> Dictionary:
	# Preserve the original pass clock. Include complete rolls and holds only.
	var result := chart.duplicate(false)
	var notes: Array = []
	var source: Array = chart.notes
	var gap := maxf(0.20, 33.0 / maxf(1.0, float(chart.scan.get("bpm", 120))))
	var i := 0
	while i < source.size():
		var first: Dictionary = source[i]
		var j := i + 1
		if first.get("pattern", "") == "roll":
			while j < source.size() and source[j].get("pattern", "") == "roll" and float(source[j].time_sec) - float(source[j - 1].time_sec) <= gap:
				j += 1
		elif first.get("pattern", "") == "transfer" and j < source.size() and source[j].get("pattern", "") == "transfer":
			j += 1
		var last: Dictionary = source[j - 1]
		if first.time_sec >= start and float(last.time_sec) + float(last.get("duration_sec", 0)) <= end:
			for k in range(i, j):
				notes.append(source[k])
		i = j
	result.notes = notes
	return result


func report(notes: Array) -> Dictionary:
	var errors := [0, 0]
	var totals := [0, 0]
	var dots := PackedVector2Array()
	for note: Dictionary in notes:
		if note.state not in ["hit", "miss"]:
			continue
		var lane := int(note.lane)
		totals[lane] += 1
		if note.grade != "perfect":
			errors[lane] += 1
		if note.state == "hit" and note.get("pattern", "") != "roll":
			var delta := float(note.delta_ms)
			if note.type == "hold" and absf(float(note.release_delta_ms)) > absf(delta):
				delta = float(note.release_delta_ms)
			dots.append(Vector2(delta, lane))
	return {"label": "NON-PERFECT     F  %d / %d          J  %d / %d" % [errors[0], totals[0], errors[1], totals[1]], "dots": dots}
