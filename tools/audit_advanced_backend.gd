extends SceneTree

# Verifies the optional Advanced Analyzer bridge and Native fallback.
# Usage:
#   $env:BEAT_ADVANCED_ANALYZER="1"; godot --headless --path . \
#       --script res://tools/audit_advanced_backend.gd

const Bridge = preload("res://scripts/audio/advanced_analyzer_bridge.gd")
const Intelligence = preload("res://scripts/audio/music_intelligence.gd")
const Generator = preload("res://scripts/gameplay/beatmap_generator.gd")
const Loader = preload("res://scripts/gameplay/chart_loader.gd")


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var track_path := "res://assets/audio/fixtures/intelligence/swing_triplets.wav"
	for raw_arg: Variant in OS.get_cmdline_user_args():
		var arg := String(raw_arg)
		if arg.begins_with("--track="):
			track_path = arg.trim_prefix("--track=")
	var result := Bridge.analyze_or_native(track_path)
	var analysis: Dictionary = result.get("analysis", {})
	print("BACKEND: %s | advanced_enabled=%s | cached=%s | fallback=%s" % [
		String(result.get("backend", "unknown")),
		str(Bridge.is_enabled()),
		str(bool(result.get("cached", false))),
		String(result.get("fallback_reason", "")),
	])
	if not bool(analysis.get("ok", false)):
		push_error(String(analysis.get("error", "analysis failed")))
		quit(1)
		return
	var prepared := Intelligence.prepare(analysis)
	var info: Dictionary = prepared["intelligence"]
	var generated := Generator.generate(prepared, track_path, {
		"title": "Advanced Backend Audit",
		"difficulty": "high",
		"speed": "mid",
		"seed": 202,
	})
	print("ANALYSIS: bpm %.2f | events %d | grid %s | mode %s | focus plan %s" % [
		float(analysis.get("bpm", 0.0)),
		(analysis.get("events", []) as Array).size(),
		String(info.get("timing_mode", "")),
		String(prepared.get("tempo_map", {}).get("grid_kind", "")),
		str(info.get("focus_plan", [])),
	])
	var validated := false
	if bool(generated.get("ok", false)):
		validated = bool(Loader.validate(generated["chart"]).get("ok", false))
		print("CHART: %s | notes %d | validation %s" % [
			String(generated["chart"].get("chart_id", "")),
			int(generated["chart"]["stats"]["note_count"]),
			str(validated),
		])
	else:
		push_error(String(generated.get("error", "generation failed")))
	quit(0 if validated else 1)
