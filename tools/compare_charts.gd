extends SceneTree

# Developer chart comparison tool. Supports two modes:
#   1) compare two chart files:
#        --a=res://chart_a.json --b=res://chart_b.json
#   2) generate two charts for one track:
#        --track=res://... --difficulty-a=low --difficulty-b=extra \
#        --seed-a=101 --seed-b=202
#
# Reports timing/type/lane overlap, source-anchor retention (difficulty
# continuity), density, ergonomics and optional JSON output.

const Analyzer = preload("res://scripts/audio/audio_analyzer.gd")
const Intelligence = preload("res://scripts/audio/music_intelligence.gd")
const Generator = preload("res://scripts/gameplay/beatmap_generator.gd")
const Loader = preload("res://scripts/gameplay/chart_loader.gd")


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var options := {
		"a": "",
		"b": "",
		"track": "",
		"difficulty_a": "low",
		"difficulty_b": "extra",
		"seed_a": 101,
		"seed_b": 202,
		"speed_a": "mid",
		"speed_b": "mid",
		"output": "",
	}
	for raw_arg: Variant in OS.get_cmdline_user_args():
		var arg := String(raw_arg)
		if not arg.begins_with("--") or not arg.contains("="):
			continue
		var key := arg.trim_prefix("--").split("=")[0].replace("-", "_")
		var value := arg.split("=", true, 1)[1]
		if options.has(key):
			options[key] = value
	var chart_a: Dictionary
	var chart_b: Dictionary
	if not String(options["a"]).is_empty() and not String(options["b"]).is_empty():
		chart_a = _load_chart(String(options["a"]))
		chart_b = _load_chart(String(options["b"]))
	else:
		var track_path := String(options["track"])
		if track_path.is_empty():
			push_error("Provide --a/--b chart files or --track=<audio path>.")
			quit(1)
			return
		var analysis := Analyzer.analyze_file(track_path)
		if not bool(analysis.get("ok", false)):
			push_error(String(analysis.get("error", "analysis failed")))
			quit(1)
			return
		var prepared := Intelligence.prepare(analysis)
		var gen_a := Generator.generate(prepared, track_path, {
			"title": track_path.get_file().get_basename().replace("_", " ").capitalize(),
			"difficulty": String(options["difficulty_a"]),
			"speed": String(options["speed_a"]),
			"seed": int(options["seed_a"]),
		})
		var gen_b := Generator.generate(prepared, track_path, {
			"title": track_path.get_file().get_basename().replace("_", " ").capitalize(),
			"difficulty": String(options["difficulty_b"]),
			"speed": String(options["speed_b"]),
			"seed": int(options["seed_b"]),
		})
		if not bool(gen_a.get("ok", false)) or not bool(gen_b.get("ok", false)):
			push_error("Chart generation failed for comparison.")
			quit(1)
			return
		chart_a = gen_a["chart"]
		chart_b = gen_b["chart"]
	if chart_a.is_empty() or chart_b.is_empty():
		quit(1)
		return
	var report := _compare(chart_a, chart_b)
	print("A: %s | %s | seed %d | notes %d | NPS %.2f" % [
		String(chart_a.get("chart_id", "")),
		String(chart_a["generation"].get("difficulty", "")).to_upper(),
		int(chart_a["generation"].get("seed", 0)),
		int(chart_a["stats"]["note_count"]),
		float(chart_a["stats"]["note_count"]) / maxf(float(chart_a["duration_sec"]), 1.0),
	])
	print("B: %s | %s | seed %d | notes %d | NPS %.2f" % [
		String(chart_b.get("chart_id", "")),
		String(chart_b["generation"].get("difficulty", "")).to_upper(),
		int(chart_b["generation"].get("seed", 0)),
		int(chart_b["stats"]["note_count"]),
		float(chart_b["stats"]["note_count"]) / maxf(float(chart_b["duration_sec"]), 1.0),
	])
	print("OVERLAP: timing %.1f%% | exact lane %.1f%% | same type %.1f%% | anchor retention %.1f%%" % [
		100.0 * float(report["timing_overlap_ratio"]),
		100.0 * float(report["lane_match_ratio"]),
		100.0 * float(report["type_match_ratio"]),
		100.0 * float(report["anchor_retention_ratio"]),
	])
	print("ERGONOMICS A: min %.0fms | p95 %.0fms | same-lane repeats %d | fast-run %.0fms | holds/min %.1f | chords/min %.1f" % [
		float(report["a"]["min_interval_ms"]),
		float(report["a"]["p95_interval_ms"]),
		int(report["a"]["same_lane_repeats"]),
		float(report["a"]["longest_fast_run_ms"]),
		float(report["a"]["holds_per_minute"]),
		float(report["a"]["chords_per_minute"]),
	])
	print("ERGONOMICS B: min %.0fms | p95 %.0fms | same-lane repeats %d | fast-run %.0fms | holds/min %.1f | chords/min %.1f" % [
		float(report["b"]["min_interval_ms"]),
		float(report["b"]["p95_interval_ms"]),
		int(report["b"]["same_lane_repeats"]),
		float(report["b"]["longest_fast_run_ms"]),
		float(report["b"]["holds_per_minute"]),
		float(report["b"]["chords_per_minute"]),
	])
	if not String(options["output"]).is_empty():
		var file := FileAccess.open(String(options["output"]), FileAccess.WRITE)
		if file != null:
			file.store_string(JSON.stringify(report, "  "))
			file.close()
			print("REPORT SAVED: %s" % String(options["output"]))
	quit(0)


func _load_chart(path: String) -> Dictionary:
	var loaded := Loader.load_file(path)
	if not bool(loaded.get("ok", false)):
		push_error("Invalid chart %s: %s" % [path, String(loaded.get("error", ""))])
		return {}
	return loaded["chart"]


func _compare(a: Dictionary, b: Dictionary) -> Dictionary:
	var notes_a: Array = a.get("notes", [])
	var notes_b: Array = b.get("notes", [])
	var times_a: Array[float] = []
	var times_b: Array[float] = []
	for note: Dictionary in notes_a:
		times_a.append(float(note["time_sec"]))
	for note: Dictionary in notes_b:
		times_b.append(float(note["time_sec"]))
	var matched_a := {}
	var matched_b := {}
	var lane_matches := 0
	var type_matches := 0
	var matched_pairs := 0
	for i in notes_a.size():
		var na: Dictionary = notes_a[i]
		var best_j := -1
		var best_delta := 0.025
		for j in notes_b.size():
			if matched_b.has(j):
				continue
			var delta := absf(float(na["time_sec"]) - float(notes_b[j]["time_sec"]))
			if delta < best_delta - 0.0005:
				best_delta = delta
				best_j = j
			elif absf(delta - best_delta) <= 0.0005 and delta <= 0.025:
				if best_j < 0 or int(na["lane"]) == int(notes_b[j]["lane"]):
					best_delta = delta
					best_j = j
		if best_j >= 0:
			matched_a[i] = best_j
			matched_b[best_j] = i
			matched_pairs += 1
			if int(na["lane"]) == int((notes_b[best_j] as Dictionary)["lane"]):
				lane_matches += 1
			if (
				String(na["type"]) == String((notes_b[best_j] as Dictionary)["type"])
				and String(na.get("pattern", "")) == String((notes_b[best_j] as Dictionary).get("pattern", ""))
			):
				type_matches += 1
	# Anchor/event retention: group notes by source_event_index, so a chord
	# accounts for one musical anchor.
	var events_a := _source_events(notes_a)
	var events_b := _source_events(notes_b)
	var common_events := 0
	for event_id: Variant in events_a.keys():
		if events_b.has(event_id):
			common_events += 1
	var denom := float(maxi(maxi(notes_a.size(), notes_b.size()), 1))
	var anchor_denom := float(maxi(mini(events_a.size(), events_b.size()), 1))
	return {
		"a_chart_id": String(a.get("chart_id", "")),
		"b_chart_id": String(b.get("chart_id", "")),
		"matched_notes": matched_pairs,
		"timing_overlap_ratio": float(matched_pairs) / denom,
		"lane_match_ratio": float(lane_matches) / float(maxi(matched_pairs, 1)),
		"type_match_ratio": float(type_matches) / float(maxi(matched_pairs, 1)),
		"shared_source_events": common_events,
		"anchor_retention_ratio": float(common_events) / anchor_denom,
		"a": _ergonomics(a),
		"b": _ergonomics(b),
	}


func _source_events(notes: Array) -> Dictionary:
	var result := {}
	for note_v: Variant in notes:
		var note: Dictionary = note_v
		var event_id := int(note.get("source_event_index", -1))
		if event_id >= 0:
			result[event_id] = true
	return result


func _ergonomics(chart: Dictionary) -> Dictionary:
	var notes: Array = chart.get("notes", [])
	var duration := maxf(float(chart.get("duration_sec", 1.0)), 1.0)
	var group_times: Array[float] = []
	var group_lanes: Array[int] = []
	var i := 0
	while i < notes.size():
		var time_sec := float((notes[i] as Dictionary)["time_sec"])
		var lanes: Array[int] = []
		while i < notes.size() and absf(float((notes[i] as Dictionary)["time_sec"]) - time_sec) < 0.001:
			lanes.append(int((notes[i] as Dictionary)["lane"]))
			i += 1
		group_times.append(time_sec)
		group_lanes.append(lanes[0] if lanes.size() == 1 else -1)
	var intervals_ms: Array[float] = []
	for index in range(1, group_times.size()):
		intervals_ms.append((group_times[index] - group_times[index - 1]) * 1000.0)
	intervals_ms.sort()
	var p95 := 0.0
	if not intervals_ms.is_empty():
		p95 = float(intervals_ms[clampi(int(floor(float(intervals_ms.size() - 1) * 0.95)), 0, intervals_ms.size() - 1)])
	var same_lane_repeats := 0
	var last_lane := -1
	for lane in group_lanes:
		if lane >= 0 and lane == last_lane:
			same_lane_repeats += 1
		last_lane = lane
	var longest_fast_run_ms := 0.0
	var fast_start := 0
	for index in range(1, group_times.size()):
		if (group_times[index] - group_times[index - 1]) > 0.17:
			fast_start = index
		longest_fast_run_ms = maxf(longest_fast_run_ms, (group_times[index] - group_times[fast_start]) * 1000.0)
	var mini := 0.0
	if not intervals_ms.is_empty():
		mini = float(intervals_ms[0])
	var minutes := duration / 60.0
	return {
		"group_count": group_times.size(),
		"min_interval_ms": mini,
		"p95_interval_ms": p95,
		"same_lane_repeats": same_lane_repeats,
		"longest_fast_run_ms": longest_fast_run_ms,
		"holds_per_minute": float(int(chart["stats"].get("hold_count", 0))) / minutes,
		"chords_per_minute": float(int(chart["stats"].get("chord_count", 0))) / minutes,
	}
