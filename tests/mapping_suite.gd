extends SceneTree

const Generator = preload("res://scripts/gameplay/beatmap_generator.gd")
const Settings = preload("res://scripts/gameplay/game_settings.gd")
const Music = preload("res://scripts/audio/music_intelligence.gd")

var checks := 0
var failures := 0


func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(message)


func finish(label: String) -> void:
	print("%s: %d checks, %d failures" % [label, checks, failures])
	quit(int(failures > 0))


func hit(time: float, lane: int, duration: float = 0.0, index: int = -1) -> Dictionary:
	return {"time_sec": time, "lane": lane, "type": "hold" if duration > 0 else "tap",
		"duration_sec": duration, "source_event_index": index, "pattern": "", "accent": false,
		"x_offset": 0.5, "role": "KICK", "skeleton_tier": 1, "strength": 0.7, "bar_index": 0,
		"phrase_id": 0, "motif_id": -1, "timing_mode": "grid", "mapping_reason": "test"}


func event(time: float, role: String = "KICK", strength: float = 0.8) -> Dictionary:
	return {"time_sec": time, "onset_strength": strength, "strength": strength, "energy": strength,
		"role": role, "salience": strength, "duration_sec": 0.04, "pitch": 60.0,
		"pitch_confidence": 0.85, "beat_fraction": fposmod(time, 0.5) * 2.0, "bar_index": int(time / 2.0),
		"motif_id": -1, "confidence": 0.85, "percussive_ratio": 0.85, "kick_ratio": 0.6}
