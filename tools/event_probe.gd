extends SceneTree

const Analyzer = preload("res://scripts/audio/audio_analyzer.gd")


func _initialize() -> void:
	var path := OS.get_cmdline_user_args()[0]
	var manifest: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(path))
	var result := {}
	for key: String in manifest:
		var before := Time.get_ticks_usec()
		var analysis := Analyzer.analyze_file(manifest[key])
		if not analysis.has("ok"):
			quit(1)
			return
		var times := []
		var edges := []
		var confidence := []
		for event: Dictionary in analysis.get("events", []):
			times.append(event.time_sec)
			edges.append(event.get("onset_time", event.time_sec))
			confidence.append(event.get("confidence", null))
		result[key] = {
			"ok": analysis.ok, "error": analysis.get("error", ""),
			"ms": (Time.get_ticks_usec() - before) / 1000.0,
			"times": times, "edges": edges, "confidence": confidence,
			"stats": analysis.get("detection", {}),
		}
	var output := FileAccess.open(path.get_base_dir().path_join("detected.json"), FileAccess.WRITE)
	output.store_string(JSON.stringify(result, "", false, true))
	output.close()
	quit()
