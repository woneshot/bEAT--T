class_name TrackPipeline
extends RefCounted

const AdvancedAnalyzer = preload("res://scripts/audio/advanced_analyzer_bridge.gd")


static func process_file(path: String, overrides: Dictionary = {}) -> Dictionary:
	var analysis_result := AdvancedAnalyzer.analyze_for_chart(path)
	var analysis: Dictionary = analysis_result.get("analysis", {})
	if not bool(analysis["ok"]):
		return {
			"ok": false,
			"error": String(analysis["error"]),
			"analysis": analysis,
			"chart": {},
		}
	var generation_overrides := overrides.duplicate(true)
	if not generation_overrides.has("title"):
		generation_overrides["title"] = title_from_path(path)
	if not generation_overrides.has("artist"):
		generation_overrides["artist"] = "Loaded Track"
	var generated := BeatmapGenerator.generate(analysis, path, generation_overrides)
	if not bool(generated["ok"]):
		return {
			"ok": false,
			"error": String(generated["error"]),
			"analysis": analysis,
			"chart": {},
		}
	var stream := load_audio_stream(path)
	if stream == null:
		return {
			"ok": false,
			"error": "The generated chart succeeded, but Godot could not open the audio for playback.",
			"analysis": analysis,
			"chart": generated["chart"],
		}
	return {
		"ok": true,
		"error": "",
		"analysis": analysis,
		"chart": generated["chart"],
		"stream": stream,
	}


static func load_audio_stream(path: String) -> AudioStream:
	if path.begins_with("res://") and ResourceLoader.exists(path):
		return load(path) as AudioStream
	match path.get_extension().to_lower():
		"wav":
			return AudioStreamWAV.load_from_file(path) as AudioStream
		"mp3":
			return AudioStreamMP3.load_from_file(path) as AudioStream
		"ogg":
			return AudioStreamOggVorbis.load_from_file(path) as AudioStream
	return null


static func title_from_path(path: String) -> String:
	var stem := path.get_file().get_basename().replace("_", " ").replace("-", " ").strip_edges()
	if stem.is_empty():
		return "Untitled Track"
	var words := stem.split(" ", false)
	for index in words.size():
		var word := words[index]
		if not word.is_empty():
			words[index] = word.substr(0, 1).to_upper() + word.substr(1)
	return " ".join(words)
