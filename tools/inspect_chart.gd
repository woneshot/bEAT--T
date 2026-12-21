extends SceneTree

# Developer diagnostic for a single generated V2 chart.
# Prints timing/focus metadata, note provenance and basic alignment metrics;
# optionally exports the validated chart JSON and a diagnostic report.
#
# Usage:
#   godot --headless --path . --script res://tools/inspect_chart.gd -- \
#       --track=res://assets/audio/fixtures/intelligence/ambient_pad.wav \
#       --difficulty=extra --speed=fast --notes=8 --report=user://report.json

const Bridge = preload("res://scripts/audio/advanced_analyzer_bridge.gd")
const Settings = preload("res://scripts/gameplay/game_settings.gd")
const Intelligence = preload("res://scripts/audio/music_intelligence.gd")
const Generator = preload("res://scripts/gameplay/beatmap_generator.gd")
const Loader = preload("res://scripts/gameplay/chart_loader.gd")


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var track_path := "res://assets/audio/fixtures/intelligence/ambient_pad.wav"
	var difficulty := "low"
	var speed := "mid"
	var note_limit := 12
	var output_path := ""
	var report_path := ""
	for raw_arg: Variant in OS.get_cmdline_user_args():
		var arg := String(raw_arg)
		if arg.begins_with("--track="):
			track_path = arg.trim_prefix("--track=")
		elif arg.begins_with("--difficulty="):
			difficulty = arg.trim_prefix("--difficulty=")
		elif arg.begins_with("--speed="):
			speed = arg.trim_prefix("--speed=")
		elif arg.begins_with("--notes="):
			note_limit = maxi(0, int(arg.trim_prefix("--notes=")))
		elif arg.begins_with("--output="):
			output_path = arg.trim_prefix("--output=")
		elif arg.begins_with("--report="):
			report_path = arg.trim_prefix("--report=")
	difficulty = Settings.normalize_difficulty(difficulty)
	speed = Settings.normalize_speed(difficulty, speed)
	var result := Bridge.analyze_for_chart(track_path)
	var analysis: Dictionary = result.get("analysis", {})
	if not bool(analysis.get("ok", false)):
		push_error(String(analysis.get("error", "analysis failed")))
		quit(1)
		return
	var prepared := Intelligence.prepare(analysis)
	var generated := Generator.generate(prepared, track_path, {
		"title": track_path.get_file().get_basename().replace("_", " ").capitalize(),
		"artist": "Diagnostic",
		"difficulty": difficulty,
		"speed": speed,
		"diagnostics": not report_path.is_empty(),
	})
	if not bool(generated.get("ok", false)):
		push_error(String(generated.get("error", "generation failed")))
		quit(1)
		return
	var chart: Dictionary = generated["chart"]
	var validation := Loader.validate(chart)
	var info: Dictionary = prepared["intelligence"]
	var generation: Dictionary = chart["generation"]
	var scan: Dictionary = chart["scan"]
	print("TRACK: %s" % track_path)
	print("CHART: %s | %s | %s | %s" % [
		String(chart.get("chart_id", "")),
		difficulty.to_upper(),
		speed.to_upper(),
		String(generation.get("chart_focus", "AUTO")),
	])
	print("TIMING: %s conf %.3f variable=%s grid %d swing %.3f | passes %d" % [
		String(generation.get("timing_mode", "grid")),
		float(generation.get("timing_confidence", 0.0)),
		str(bool(generation.get("variable_tempo", false))),
		int(scan.get("grid_divisions", 4)),
		float(scan.get("swing_ratio", 0.5)),
		(chart["scan"]["passes"] as Array).size(),
	])
	print("STATS: notes %d | holds %d | chords %d | rolls %d | validation=%s" % [
		int(chart["stats"]["note_count"]),
		int(chart["stats"]["hold_count"]),
		int(chart["stats"]["chord_count"]),
		int(generation.get("roll_note_count", 0)),
		str(bool(validation["ok"])),
	])
	var tone_counts: Dictionary = {}
	var reason_counts: Dictionary = {}
	for note_v: Variant in chart["notes"]:
		var note: Dictionary = note_v
		var role := String(note.get("role", "UNKNOWN"))
		tone_counts[role] = int(tone_counts.get(role, 0)) + 1
		var reason := String(note.get("mapping_reason", "musical_event"))
		reason_counts[reason] = int(reason_counts.get(reason, 0)) + 1
	print("MAPPED ROLES: ", tone_counts)
	print("MAPPING REASONS: ", reason_counts)
	if note_limit > 0:
		print("NOTES:")
		for index in mini(note_limit, (chart["notes"] as Array).size()):
			var note: Dictionary = chart["notes"][index]
			print("  %.3fs lane %d %-4s dur %.2f pat %-10s role %-16s tier %d focus %-8s reason %s" % [
				float(note["time_sec"]),
				int(note["lane"]),
				String(note["type"]),
				float(note.get("duration_sec", 0.0)),
				String(note.get("pattern", "")),
				String(note.get("role", "UNKNOWN")),
				int(note.get("skeleton_tier", 9)),
				String(note.get("focus", "PULSE")),
				String(note.get("mapping_reason", "")),
			])
	if not output_path.is_empty():
		var file := FileAccess.open(output_path, FileAccess.WRITE)
		if file != null:
			file.store_string(JSON.stringify(chart, "  "))
			file.close()
	if not report_path.is_empty():
		var report := {
			"track": track_path,
			"chart_id": String(chart.get("chart_id", "")),
			"chart_hash": String(chart.get("chart_hash", "")),
			"difficulty": difficulty,
			"speed": speed,
			"stats": chart["stats"],
			"generation": generation,
			"mapped_roles": tone_counts,
			"mapping_reasons": reason_counts,
			"intelligence": info,
			"validation": validation["ok"],
		}
		var report_file := FileAccess.open(report_path, FileAccess.WRITE)
		if report_file != null:
			report_file.store_string(JSON.stringify(report, "  "))
			report_file.close()
	quit(0)
