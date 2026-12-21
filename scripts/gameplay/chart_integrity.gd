extends RefCounted

# Verify the actual input stream after all edits. Keep these checks independent
# of the arranger and its costs. Loader also accepts authored, non-generated maps.
const EPS := 0.0005


static func _finite(v: Variant) -> bool:
	return (v is float or v is int) and is_finite(float(v))


static func _invalid(reason: String, index := -1, t := 0.0) -> Dictionary:
	return {"severity": "error", "reason": reason, "index": index, "time_sec": t}


static func check(chart: Dictionary) -> Dictionary:
	var end = chart.get("duration_sec")
	if not _finite(end) or end <= 0 or not chart.get("scan") is Dictionary:
		return _invalid("invalid_duration_or_scan")
	var passes = chart.scan.get("passes")
	if not passes is Array or passes.is_empty():
		return _invalid("missing_passes")
	var until := 0.0
	for p in passes:
		if not p is Dictionary or not _finite(p.get("start_sec")) or not _finite(p.get("end_sec")):
			return _invalid("invalid_pass", -1, until)
		if p.start_sec < 0.0 or absf(p.start_sec - until) > 0.002 or p.end_sec <= p.start_sec:
			return _invalid("broken_pass", -1, until)
		until = p.end_sec
	if absf(until - end) > 0.01:
		return _invalid("scan_coverage", -1, until)
	var notes = chart.get("notes")
	if not notes is Array or notes.is_empty():
		return _invalid("missing_notes")
	var ids := {}
	var previous := -INF
	var releases := [-INF, -INF]
	var heads := [-INF, -INF]
	var turn := 0
	for i in notes.size():
		var n = notes[i]
		if not n is Dictionary or not _finite(n.get("time_sec")) or not _finite(n.get("duration_sec")):
			return _invalid("invalid_time", i)
		var t := float(n.time_sec)
		if not n.get("id") is String or n.id.is_empty() or ids.has(n.id):
			return _invalid("invalid_id", i, t)
		ids[n.id] = true
		if not n.get("lane") is int or n.lane not in [0, 1]:
			return _invalid("invalid_hand", i, t)
		var lane := int(n.lane)
		var tail := float(n.duration_sec)
		if t < 0.0 or tail < 0.0 or t + tail > end + 0.002 or t < previous - EPS:
			return _invalid("out_of_bounds_or_unsorted", i, t)
		if n.get("type") not in ["tap", "hold"] or (n.type == "hold") != (tail > 0.0):
			return _invalid("invalid_type", i, t)
		var pattern = n.get("pattern", "")
		if pattern not in ["", "roll", "transfer", "independent", "lock"] or (pattern == "lock" and tail == 0.0):
			return _invalid("invalid_pattern", i, t)
		if t - heads[lane] < EPS:
			return _invalid("duplicate_command", i, t)
		if t - releases[lane] < EPS:
			return _invalid("occupied_hand", i, t)
		while turn + 1 < passes.size() and t >= passes[turn].end_sec - EPS:
			turn += 1
		if tail > 0.0 and pattern != "lock" and t + tail > passes[turn].end_sec + 0.000001:
			return _invalid("release_beyond_turn", i, t)
		heads[lane] = t
		releases[lane] = t + tail
		previous = t
	return {}
