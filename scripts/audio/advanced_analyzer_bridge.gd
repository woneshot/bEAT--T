class_name AdvancedAnalyzerBridge
extends RefCounted

# Optional local offline analyzer bridge. Native GDScript analysis remains the
# mandatory default; setting BEAT_ADVANCED_ANALYZER=1 (or passing
# --advanced-analyzer) enables the Python/NumPy/SciPy sidecar when available.
# Any failure or missing dependency returns a structured fallback result so the
# player can still generate and play every chart.

const AttackMap = preload("res://scripts/audio/attack_map.gd")
const Analyzer = preload("res://scripts/audio/audio_analyzer.gd")

const SCRIPT_PATH := "res://tools/advanced_audio_analyzer.py"
const CACHE_DIR := "user://advanced_analysis_cache"
const BRIDGE_VERSION := 1
const PROVIDER_NAME := "advanced_python_scipy"
const CURVE_KEYS := [
	"energy_curve", "flux_curve", "kick_curve", "bass_curve", "bass_body_curve", "melody_curve",
	"snare_curve", "air_curve", "mid_curve", "high_curve", "harmonic_curve",
	"percussive_curve", "spectral_centroid_curve", "spectral_bandwidth_curve",
	"spectral_flatness_curve", "spectral_contrast_curve",
]


static func is_enabled() -> bool:
	var env := OS.get_environment("BEAT_ADVANCED_ANALYZER").strip_edges().to_lower()
	if env in ["1", "true", "yes", "on"]:
		return true
	if OS.get_cmdline_user_args().has("--advanced-analyzer"):
		return true
	if ProjectSettings.has_setting("beat/advanced_analyzer_enabled"):
		return bool(ProjectSettings.get_setting("beat/advanced_analyzer_enabled"))
	return false


static func is_script_present() -> bool:
	return FileAccess.file_exists(SCRIPT_PATH)


static func analyze_file(path: String, max_duration_sec: float = -1.0) -> Dictionary:
	if not is_enabled():
		return {"ok": false, "error": "Advanced analyzer is disabled.", "fallback": true}
	if not is_script_present():
		return {"ok": false, "error": "Advanced analyzer script is missing.", "fallback": true}
	if not FileAccess.file_exists(path):
		return {"ok": false, "error": "Audio file does not exist: %s" % path, "fallback": true}
	var source_hash := FileAccess.get_sha256(path)
	var script_hash := FileAccess.get_sha256(SCRIPT_PATH).substr(0, 12)
	var cache_dir_abs := ProjectSettings.globalize_path(CACHE_DIR)
	DirAccess.make_dir_recursive_absolute(cache_dir_abs)
	var cache_path := "%s/%s_b%d_a%d_%s.json" % [
		CACHE_DIR,
		source_hash,
		BRIDGE_VERSION,
		Analyzer.ANALYSIS_VERSION,
		script_hash,
	]
	if FileAccess.file_exists(cache_path):
		var cached := _load_and_normalize(cache_path, path, source_hash)
		if bool(cached.get("ok", false)):
			var cached_analysis: Dictionary = cached["analysis"]
			cached_analysis["advanced_cached"] = true
			return {"ok": true, "analysis": cached_analysis, "cached": true}

	var input_abs := ProjectSettings.globalize_path(path) if path.begins_with("res://") else path
	var script_abs := ProjectSettings.globalize_path(SCRIPT_PATH)
	var temp_path := "%s/tmp_%s_%d.json" % [
		CACHE_DIR,
		source_hash.substr(0, 10),
		Time.get_ticks_usec(),
	]
	var temp_abs := ProjectSettings.globalize_path(temp_path)
	var python_cmd := OS.get_environment("BEAT_PYTHON").strip_edges()
	if python_cmd.is_empty():
		python_cmd = "python" if OS.get_name() == "Windows" else "python3"
	var args: PackedStringArray = PackedStringArray([
		_quote_arg(script_abs),
		"--input", _quote_arg(input_abs),
		"--output", _quote_arg(temp_abs),
	])
	if max_duration_sec > 0.0:
		args.append("--max-duration")
		args.append(str(max_duration_sec))
	var output: Array = []
	var exit_code := OS.execute(python_cmd, args, output, true)
	if exit_code != 0:
		_remove_if_exists(temp_path)
		var process_text := "\n".join(output)
		return {
			"ok": false,
			"error": "Advanced analyzer exited with code %d%s" % [
				exit_code,
				(": " + process_text.strip_edges()) if not process_text.is_empty() else "",
			],
			"fallback": true,
		}
	if not FileAccess.file_exists(temp_path):
		return {"ok": false, "error": "Advanced analyzer produced no output.", "fallback": true}
	var normalized := _load_and_normalize(temp_path, path, source_hash)
	_remove_if_exists(temp_path)
	if not bool(normalized.get("ok", false)):
		return {"ok": false, "error": String(normalized.get("error", "Invalid advanced artifact.")), "fallback": true}
	var analysis: Dictionary = normalized["analysis"]
	analysis["advanced_cached"] = false
	_write_cache(cache_path, analysis)
	return {"ok": true, "analysis": analysis, "cached": false}


static func analyze_for_chart(path: String) -> Dictionary:
	var result := analyze_or_native(path)
	if result.ok:
		result.analysis["attacks"] = AttackMap.for_track(path, result.analysis)
	return result


static func analyze_or_native(path: String, max_duration_sec: float = -1.0) -> Dictionary:
	var fallback_reason := "Advanced analyzer disabled."
	if is_enabled():
		var advanced := analyze_file(path, max_duration_sec)
		if bool(advanced.get("ok", false)):
			return {
				"ok": true,
				"analysis": advanced["analysis"],
				"backend": PROVIDER_NAME,
				"cached": bool(advanced.get("cached", false)),
				"fallback_reason": "",
			}
		fallback_reason = String(advanced.get("error", "Advanced analyzer failed."))
	var native := Analyzer.analyze_file(path, max_duration_sec)
	if bool(native.get("ok", false)):
		native["analyzer_backend"] = "native_gdscript"
		native["advanced_fallback_reason"] = fallback_reason
	return {
		"ok": bool(native.get("ok", false)),
		"analysis": native,
		"backend": "native_gdscript",
		"cached": false,
		"fallback_reason": fallback_reason,
		"error": String(native.get("error", "")),
	}


static func clear_cache() -> void:
	var dir := DirAccess.open(CACHE_DIR)
	if dir == null:
		return
	for file_name in dir.get_files():
		if file_name.ends_with(".json"):
			dir.remove(file_name)


static func _load_and_normalize(cache_path: String, source_path: String, source_hash: String) -> Dictionary:
	var text := FileAccess.get_file_as_string(cache_path)
	var parsed: Variant = JSON.parse_string(text)
	if typeof(parsed) != TYPE_DICTIONARY:
		return {"ok": false, "error": "Advanced artifact is not valid JSON."}
	var raw: Dictionary = parsed
	if not bool(raw.get("ok", false)):
		return {"ok": false, "error": String(raw.get("error", "Advanced artifact reported failure."))}
	var events: Variant = raw.get("events", [])
	if typeof(events) != TYPE_ARRAY or (events as Array).is_empty():
		return {"ok": false, "error": "Advanced artifact has no musical events."}
	for curve_key in CURVE_KEYS:
		var curve_values: Variant = raw.get(curve_key, null)
		if typeof(curve_values) != TYPE_ARRAY or (curve_values as Array).is_empty():
			return {"ok": false, "error": "Advanced artifact is missing curve %s." % curve_key}
	var normalized: Dictionary = raw.duplicate(true)
	normalized["ok"] = true
	normalized["path"] = source_path
	normalized["source_sha256"] = source_hash
	normalized["analysis_version"] = int(raw.get("analysis_version", Analyzer.ANALYSIS_VERSION))
	normalized["advanced_version"] = int(raw.get("advanced_version", BRIDGE_VERSION))
	normalized["advanced_provider"] = String(raw.get("analyzer_backend", PROVIDER_NAME))
	normalized["advanced_bridge_version"] = BRIDGE_VERSION
	normalized["duration_sec"] = float(raw.get("duration_sec", 0.0))
	normalized["sample_rate"] = int(raw.get("sample_rate", 22050))
	normalized["analysis_rate"] = float(raw.get("analysis_rate", 22050.0))
	normalized["bpm"] = float(raw.get("bpm", 120.0))
	normalized["beat_zero_sec"] = float(raw.get("beat_zero_sec", 0.0))
	normalized["tempo_confidence"] = float(raw.get("tempo_confidence", 0.0))
	normalized["track_level"] = float(raw.get("track_level", 0.0))
	normalized["energy_frame_rate"] = float(raw.get("energy_frame_rate", 86.0))
	normalized["energy_time_offset_sec"] = float(raw.get("energy_time_offset_sec", 0.0))
	for curve_key in CURVE_KEYS:
		normalized[curve_key] = _to_float_array(raw.get(curve_key, []))
	var clean_events: Array[Dictionary] = []
	for event_index in (events as Array).size():
		var raw_event_v: Variant = (events as Array)[event_index]
		if typeof(raw_event_v) != TYPE_DICTIONARY:
			continue
		var event: Dictionary = (raw_event_v as Dictionary).duplicate(true)
		event["id"] = int(event.get("id", clean_events.size()))
		event["chroma"] = _to_float_array(event.get("chroma", []))
		if not event.has("strong_bands") or typeof(event["strong_bands"]) != TYPE_ARRAY:
			event["strong_bands"] = []
		clean_events.append(event)
	if clean_events.is_empty():
		return {"ok": false, "error": "Advanced artifact events could not be normalized."}
	normalized["events"] = clean_events
	return {"ok": true, "analysis": normalized}


static func _to_float_array(value: Variant) -> PackedFloat32Array:
	var output := PackedFloat32Array()
	if typeof(value) == TYPE_PACKED_FLOAT32_ARRAY:
		return value
	if typeof(value) == TYPE_ARRAY:
		output.resize((value as Array).size())
		for index in (value as Array).size():
			output[index] = float((value as Array)[index])
	return output


static func _write_cache(cache_path: String, analysis: Dictionary) -> void:
	var file := FileAccess.open(cache_path, FileAccess.WRITE)
	if file == null:
		return
	file.store_string(JSON.stringify(analysis))
	file.close()


static func _quote_arg(value: String) -> String:
	if value.contains(" ") or value.contains("\""):
		return "\"" + value.replace("\"", "\\\"") + "\""
	return value


static func _remove_if_exists(path: String) -> void:
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
