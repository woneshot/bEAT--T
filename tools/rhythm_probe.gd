extends SceneTree

const Analyzer = preload("res://scripts/audio/audio_analyzer.gd")
const Music = preload("res://scripts/audio/music_intelligence.gd")
const Generator = preload("res://scripts/gameplay/beatmap_generator.gd")


func _initialize() -> void:
	var path := OS.get_cmdline_user_args()[0]
	var manifest: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(path))
	var result := {}
	for key: String in manifest:
		var src: String = manifest[key]
		var raw: Dictionary
		if src.ends_with(".bin"):
			raw = FileAccess.open(src, FileAccess.READ).get_var()
		else:
			raw = Analyzer.analyze_file(src)
			var file := FileAccess.open(src + ".bin", FileAccess.WRITE)
			file.store_var(raw)
			file.close()
		if not raw.get("ok", false):
			printerr(key, " ", raw.get("error", "Missing evidence"))
			quit(1)
			return
		var a := Music.prepare(raw)
		var chart := Generator.generate(a, raw.path, {"difficulty": "extra", "speed": "extra", "seed": 101})
		if not chart.get("ok", false):
			printerr(key, " ", chart.get("error"))
		var m: Dictionary = a.tempo_map
		var times := []
		var passes := []
		for bar: Dictionary in a.musical_structure.bars:
			for t in bar.beat_times:
				times.append(t)
		for item: Dictionary in chart.get("chart", {}).get("scan", {}).get("passes", []):
			passes.append(item.start_sec)
		result[key] = {"bpm": a.bpm, "zero": a.beat_zero_sec, "variable": m.variable_tempo,
			"times": times, "passes": passes, "grid": m.grid_divisions, "mode": m.overall_mode,
			"swing": m.swing_ratio, "source": m.get("source", "global"), "meter": m.get("meter_hypothesis", "unknown"),
			"ok": chart.ok, "error": chart.get("error", ""),
			"notes": chart.get("chart", {}).get("notes", []).map(func(n: Dictionary): return n.time_sec)}
	var out := FileAccess.open(path.get_base_dir().path_join("pulse.json"), FileAccess.WRITE)
	out.store_string(JSON.stringify(result, "", false, true))
	out.close()
	quit()
