extends SceneTree

# Developer audit: godot --headless --path . --script res://tools/audit_music_library.gd
# Prints analyzer and generator metrics for every bundled library track.

const Library = preload("res://scripts/audio/track_library.gd")
const Analyzer = preload("res://scripts/audio/audio_analyzer.gd")
const Generator = preload("res://scripts/gameplay/beatmap_generator.gd")


func _initialize() -> void:
	var tracks := Library.load_bundled_tracks()
	for entry: Dictionary in tracks:
		var path := String(entry["path"])
		var analysis := Analyzer.analyze_file(path)
		if not bool(analysis["ok"]):
			print("%s | ANALYSIS FAILED: %s" % [entry["title"], analysis["error"]])
			continue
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
		for difficulty in ["mid", "high", "extra"]:
			for speed in ["mid", "fast", "extra"]:
				var result := Generator.generate(
					analysis,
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
				print(
					"  %-5s %-5s | notes %3d | chords %2d | holds %2d | rolls %2d | transfers %d | indep %2d" % [
						difficulty,
						speed,
						int(stats["note_count"]),
						int(stats["chord_count"]),
						int(stats["hold_count"]),
						int(generation.get("roll_note_count", 0)),
						int(generation.get("transfer_pair_count", 0)),
						int(generation.get("independent_hold_count", 0)),
					]
				)
	quit(0)
