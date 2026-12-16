extends SceneTree

# Audits the V2 musical interpretation layer on the bundled real tracks and
# synthetic intelligence corpus. Prints per-track timing, structure, focus,
# raises and skeleton summary; optionally writes a JSON artifact.
#
# Usage:
#   godot --headless --path . --script res://tools/audit_intelligence.gd -- \
#       --output=res://docs/benchmarks/intelligence_audit.json

const Analyzer = preload("res://scripts/audio/audio_analyzer.gd")
const Intelligence = preload("res://scripts/audio/music_intelligence.gd")
const Library = preload("res://scripts/audio/track_library.gd")
const Settings = preload("res://scripts/gameplay/game_settings.gd")

const SYNTHETIC_DIR := "res://assets/audio/fixtures/intelligence/"


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var output_path := ""
	for raw_arg: Variant in OS.get_cmdline_user_args():
		var arg := String(raw_arg)
		if arg.begins_with("--output="):
			output_path = arg.trim_prefix("--output=")
	var entries := _collect_entries()
	var reports: Array[Dictionary] = []
	var total_analysis_ms := 0.0
	var total_prepare_ms := 0.0
	for entry in entries:
		var path := String(entry["path"])
		if not FileAccess.file_exists(path):
			continue
		var start_usec := Time.get_ticks_usec()
		var analysis := Analyzer.analyze_file(path)
		var analysis_ms := float(Time.get_ticks_usec() - start_usec) / 1000.0
		if not bool(analysis.get("ok", false)):
			continue
		start_usec = Time.get_ticks_usec()
		var prepared := Intelligence.prepare(analysis)
		var prepare_ms := float(Time.get_ticks_usec() - start_usec) / 1000.0
		total_analysis_ms += analysis_ms
		total_prepare_ms += prepare_ms
		var info: Dictionary = prepared["intelligence"]
		var timing: Dictionary = prepared["tempo_map"]
		var skeleton: Array = prepared["musical_skeleton"]
		var sections: Array = prepared["musical_structure"]["sections"]
		var focus_counts: Dictionary = {}
		for plan: Dictionary in info["focus_plan"]:
			var key := String(plan["focus"])
			focus_counts[key] = int(focus_counts.get(key, 0)) + 1
		var role_counts: Dictionary = info["role_counts"]
		var tier_counts: Dictionary = info["skeleton_summary"]["tiers"]
		var report := {
			"id": String(entry["id"]),
			"title": String(entry["title"]),
			"duration_sec": float(prepared["duration_sec"]),
			"bpm": float(timing["bpm"]),
			"variable_tempo": bool(timing["variable_tempo"]),
			"grid_kind": String(timing["grid_kind"]),
			"grid_divisions": int(timing["grid_divisions"]),
			"timing_mode": String(info["timing_mode"]),
			"timing_confidence": float(info["timing_confidence"]),
			"segments": (timing["segments"] as Array).size(),
			"event_count": (prepared["events"] as Array).size(),
			"role_counts": role_counts,
			"sections": sections.size(),
			"section_functions": _section_functions(sections),
			"focus_counts": focus_counts,
			"skeleton_tiers": tier_counts,
			"motifs": (info["motifs"] as Array).size(),
			"analysis_ms": analysis_ms,
			"prepare_ms": prepare_ms,
		}
		reports.append(report)
		print(
			"%-32s | %-10s %-16s conf %.2f | seg %d | ev %4d | sec %d | focus %-18s | motifs %2d | prep %.1f ms" % [
				String(entry["title"]).substr(0, 32),
				String(timing["grid_kind"]),
				String(info["timing_mode"]),
				float(info["timing_confidence"]),
				(timing["segments"] as Array).size(),
				(prepared["events"] as Array).size(),
				sections.size(),
				_focus_summary(focus_counts),
				(info["motifs"] as Array).size(),
				prepare_ms,
			]
		)
		if skeleton.is_empty():
			push_warning("No skeleton anchors for %s" % path)
	if not output_path.is_empty():
		var payload := {
			"tool": "audit_intelligence",
			"version": 1,
			"engine_version": Intelligence.VERSION,
			"track_count": reports.size(),
			"total_analysis_ms": total_analysis_ms,
			"total_prepare_ms": total_prepare_ms,
			"tracks": reports,
		}
		var file := FileAccess.open(output_path, FileAccess.WRITE)
		if file != null:
			file.store_string(JSON.stringify(payload, "\t"))
			file.close()
			print("AUDIT SAVED: %s" % output_path)
	quit(0)


func _collect_entries() -> Array[Dictionary]:
	var entries: Array[Dictionary] = []
	for entry: Dictionary in Library.load_bundled_tracks():
		entries.append(entry.duplicate(true))
	if FileAccess.file_exists(Settings.LOCAL_SNAKE_EYES_AUDIO):
		entries.append({
			"id": "local_snake_eyes",
			"path": Settings.LOCAL_SNAKE_EYES_AUDIO,
			"title": Settings.SNAKE_EYES_TITLE,
			"artist": Settings.SNAKE_EYES_ARTIST,
			"genre": "Drum & Bass",
		})
	var dir := DirAccess.open(SYNTHETIC_DIR)
	if dir != null:
		var names: Array[String] = []
		for file_name in dir.get_files():
			if file_name.get_extension().to_lower() == "wav":
				names.append(file_name)
		names.sort()
		for file_name in names:
			entries.append({
				"id": "synthetic_" + file_name.get_basename(),
				"path": SYNTHETIC_DIR + file_name,
				"title": "SYNTH " + file_name.get_basename().replace("_", " ").to_upper(),
				"artist": "bEAT-!T synthetic corpus",
				"genre": "Synthetic",
			})
	return entries


func _section_functions(sections: Array) -> Dictionary:
	var counts := {}
	for section_v: Variant in sections:
		var key := String((section_v as Dictionary).get("function", "unknown"))
		counts[key] = int(counts.get(key, 0)) + 1
	return counts


func _focus_summary(counts: Dictionary) -> String:
	var keys: Array = counts.keys()
	keys.sort_custom(func(a: Variant, b: Variant) -> bool:
		return int(counts[a]) > int(counts[b])
	)
	var parts: Array[String] = []
	for index in mini(3, keys.size()):
		parts.append("%s:%d" % [String(keys[index]), int(counts[keys[index]])])
	return ", ".join(parts)
