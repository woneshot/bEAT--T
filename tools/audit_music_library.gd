extends SceneTree

# Developer audit: godot --headless --path . --script res://tools/audit_music_library.gd
# Prints analyzer and generator metrics for every bundled library track.

const Library = preload("res://scripts/audio/track_library.gd")
const Analyzer = preload("res://scripts/audio/audio_analyzer.gd")
const Intelligence = preload("res://scripts/audio/music_intelligence.gd")
const Generator = preload("res://scripts/gameplay/beatmap_generator.gd")


func _initialize() -> void:
	var tracks := Library.load_bundled_tracks()
	var filter := ""
	for raw_arg: Variant in OS.get_cmdline_user_args():
		if String(raw_arg).begins_with("--track="):
			filter = String(raw_arg).trim_prefix("--track=").to_lower()
	for entry: Dictionary in tracks:
		if not filter.is_empty() and not String(entry["id"]).to_lower().contains(filter) and not String(entry["title"]).to_lower().contains(filter):
			continue
		var path := String(entry["path"])
		var analysis := Analyzer.analyze_file(path)
		if not bool(analysis["ok"]):
			print("%s | ANALYSIS FAILED: %s" % [entry["title"], analysis["error"]])
			continue
		var prepared := Intelligence.prepare(analysis)
		print(
			"\n%s | %s | %.2f BPM | %.1fs | %.2f confidence | offset %.3f | events %d" % [
				entry["title"],
				entry["genre"],
				float(analysis["bpm"]),
				float(analysis["duration_sec"]),
				float(analysis["tempo_confidence"]),
				float(analysis["beat_zero_sec"]),
				(analysis["events"] as Array).size(),
			]
		)
		for difficulty in ["low", "high", "extra"]:
			for speed in ["mid", "fast", "extra"]:
				var result := Generator.generate(
					prepared,
					path,
					{
						"title": entry["title"],
						"artist": entry["artist"],
						"difficulty": difficulty,
						"speed": speed,
					}
				)
				if not bool(result["ok"]):
					print("  %s/%s FAILED: %s" % [difficulty, speed, result["error"]])
					continue
				var chart: Dictionary = result["chart"]
				var stats: Dictionary = chart["stats"]
				var generation: Dictionary = chart["generation"]
				var generation_options: Dictionary = generation.get("options", {})
				var roll_error := _roll_layout_error(chart, float(generation_options.get("roll_guard_sec", 0.30)))
				var transfer_error := _transfer_layout_error(chart, float(generation_options.get("transfer_guard_sec", 0.60)))
				var section_counts: Dictionary = generation.get("transfer_section_counts", {})
				var layout_error := roll_error if not roll_error.is_empty() else transfer_error
				print(
					"  %-5s %-5s | notes %3d | chords %2d | holds %2d | rolls %2d (%2d runs, max %2d) | transfers %d [Q%d/G%d/P%d] | indep %2d%s" % [
						difficulty,
						speed,
						int(stats["note_count"]),
						int(stats["chord_count"]),
						int(stats["hold_count"]),
						int(generation.get("roll_note_count", 0)),
						int(generation.get("roll_run_count", 0)),
						int(generation.get("max_roll_run_length", 0)),
						int(generation.get("transfer_pair_count", 0)),
						int(section_counts.get("quiet", 0)),
						int(section_counts.get("groove", 0)),
						int(section_counts.get("peak", 0)),
						int(generation.get("independent_hold_count", 0)),
						" | INVALID: " + layout_error if not layout_error.is_empty() else "",
					]
				)
	quit(0)


func _roll_layout_error(chart: Dictionary, guard_sec: float) -> String:
	var notes: Array = chart["notes"]
	var passes: Array = chart["scan"]["passes"]
	var bpm := float(chart["scan"]["bpm"])
	var max_gap := maxf(0.55 * 60.0 / bpm, 0.20)
	var index := 0
	while index < notes.size():
		var note: Dictionary = notes[index]
		if String(note.get("pattern", "")) != "roll":
			index += 1
			continue
		var run_start_index := index
		var previous_time := float(note["time_sec"])
		index += 1
		while index < notes.size():
			var next_note: Dictionary = notes[index]
			if String(next_note.get("pattern", "")) != "roll":
				break
			var next_time := float(next_note["time_sec"])
			if next_time - previous_time > max_gap:
				break
			previous_time = next_time
			index += 1
		var first_note: Dictionary = notes[run_start_index]
		var last_note: Dictionary = notes[index - 1]
		var run_start := float(first_note["time_sec"])
		var run_end := float(last_note["time_sec"])
		if _pass_index_for_time(passes, run_start) != _pass_index_for_time(passes, run_end):
			return "roll crosses scan pass"
		for r in range(run_start_index, index):
			var roll_note: Dictionary = notes[r]
			if r > run_start_index:
				var previous_roll: Dictionary = notes[r - 1]
				if int(roll_note["lane"]) == int(previous_roll["lane"]):
					return "roll does not weave lanes"
		for other_v: Variant in notes:
			var other: Dictionary = other_v
			var other_start := float(other["time_sec"])
			if String(other.get("pattern", "")) == "roll" and other_start >= run_start - 0.001 and other_start <= run_end + 0.001:
				continue
			var other_end := other_start + float(other.get("duration_sec", 0.0))
			if other_end > run_start - guard_sec + 0.003 and other_start < run_end + guard_sec - 0.003:
				return "roll guard overlaps another note"
	return ""


func _pass_index_for_time(passes: Array, time_sec: float) -> int:
	for index in range(passes.size() - 1):
		if time_sec < float(passes[index]["end_sec"]) - 0.0005:
			return index
	if not passes.is_empty():
		return passes.size() - 1
	return -1


func _transfer_layout_error(chart: Dictionary, guard_sec: float) -> String:
	var notes: Array = chart["notes"]
	for note_v: Variant in notes:
		var note: Dictionary = note_v
		if String(note.get("pattern", "")) != "transfer" or String(note.get("type", "")) != "hold":
			continue
		var note_start := float(note["time_sec"])
		var note_end := note_start + float(note["duration_sec"])
		var has_predecessor := false
		var target: Dictionary = {}
		for other_v: Variant in notes:
			var other: Dictionary = other_v
			if String(other.get("pattern", "")) != "transfer" or String(other.get("type", "")) != "hold":
				continue
			var other_start := float(other["time_sec"])
			var other_end := other_start + float(other["duration_sec"])
			if absf(other_end - note_start) < 0.002 and int(other["lane"]) != int(note["lane"]):
				has_predecessor = true
			if absf(other_start - note_end) < 0.002 and int(other["lane"]) != int(note["lane"]):
				target = other
		if has_predecessor:
			continue
		if target.is_empty():
			return "transfer pair is unpaired"
		var pair_end := note_end + float(target["duration_sec"])
		for other_v: Variant in notes:
			var other: Dictionary = other_v
			if String(other["id"]) == String(note["id"]) or String(other["id"]) == String(target["id"]):
				continue
			var other_start := float(other["time_sec"])
			var other_end := other_start + float(other.get("duration_sec", 0.0))
			if other_end > note_start - guard_sec + 0.003 and other_start < pair_end + guard_sec - 0.003:
				return "transfer guard overlaps another note"
	return ""
