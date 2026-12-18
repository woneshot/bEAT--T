class_name GameSettings
extends RefCounted

# Gameplay timing windows. All values are milliseconds around the exact note time.
const PERFECT_WINDOW_MS := 98.0
const GOOD_WINDOW_MS := 126.0
const HIT_WINDOW_MS := 140.0
# Hold release is more forgiving than a fresh tap: the player must also
# anticipate the tail of a sustained note. Keeping this separate preserves the
# head/tap precision while making Perfect release achievable.
const HOLD_RELEASE_PERFECT_WINDOW_MS := 110.0
const HOLD_RELEASE_GOOD_WINDOW_MS := 190.0
const HOLD_RELEASE_HIT_WINDOW_MS := 280.0

const SCORE_PERFECT := 1000
const SCORE_GOOD := 700
const SCORE_HIT := 400
const SCORE_MISS := 0

# One scan pass spans this many beats. Analysis currently assumes a stable tempo;
# explicit pass boundaries in chart data leave room for future variable-tempo charts.
const SCAN_BEATS_PER_PASS := 4.0
# Cytus-style appearance: a ball starts as a small dot and grows to full size
# over this window, reaching full size exactly at the hit moment.
const NOTE_LEAD := {"low": 1.50, "mid": 1.25, "high": 1.05, "extra": 0.90}
const NOTE_OPACITY := {"low": 0.15, "mid": 0.10, "high": 0.07, "extra": 0.05}
const INTRO_SECONDS := 3.0
const NOTE_START_SCALE := 0.30
const START_COUNTDOWN_SECONDS := 3.0
# Rolls are two-hand hold chains. "hold_both" is the active rule; "alternate"
# restores the legacy tap-by-tap F-J-F-J behaviour for easy comparison.
const ROLL_INPUT_MODE := "hold_both"
const ROLL_INPUT_MODES := ["hold_both", "alternate"]
# Layered anime/Y2K backdrop template. Disable with PARALLAX_ENABLED=false or
# toggle at runtime with F2; the plain gradient backdrop remains available.
const PARALLAX_ENABLED := true
const PARALLAX_STRENGTH := 1.0
const PARALLAX_MENU_FPS := 20.0

# Calibration sign: positive offset delays the scan line and notes relative to
# the audible audio output. AudioServer's output latency is subtracted separately.
const DEFAULT_AUDIO_OFFSET_MS := 0.0
const AUDIO_OFFSET_STEP_MS := 5.0
const AUDIO_OFFSET_LIMIT_MS := 300.0

const LOCAL_SNAKE_EYES_AUDIO := "res://assets/audio/local/snake_eyes.mp3"
const DEFAULT_FALLBACK_AUDIO := "res://assets/audio/real_test/monkeys_spinning_monkeys.mp3"
const SNAKE_EYES_TITLE := "Feint - Snake Eyes (feat. CoMa)"
const SNAKE_EYES_ARTIST := "Feint / CoMa"
const SETTINGS_PATH := "user://beat_settings.cfg"

# Difficulty and scan-line speed for generated charts.
const DIFFICULTIES := ["low", "mid", "high", "extra"]
const SPEEDS := ["slow", "mid", "fast", "extra"]
const DIFFICULTY_LABELS := {"low": "LOW", "mid": "MID", "high": "HIGH", "extra": "EXTRA"}
const SPEED_LABELS := {"slow": "SLOW", "mid": "MID", "fast": "FAST", "extra": "EXTRA"}
const CHART_SEEDS := [101, 202, 303]
const DEFAULT_CHART_SEED := 101
const CHART_SEED_LABELS := {101: "SEED 01", 202: "SEED 02", 303: "SEED 03"}
# One scan pass spans this many beats; fewer beats = faster scan line.
const SPEED_BEATS_PER_PASS := {"slow": 8.0, "mid": 4.0, "fast": 2.0, "extra": 1.0}
const DIFFICULTY_ALLOWED_SPEEDS := {
	"low": ["slow", "mid"],
	"mid": ["slow", "mid", "fast"],
	"high": ["slow", "mid", "fast", "extra"],
	"extra": ["slow", "mid", "fast", "extra"],
}

# Per-difficulty generator tuning: density caps, onset thresholds and the
# phrase focus cycles (4-bar phrases, cyclic and deterministic).
const DIFFICULTY_CONFIG := {
	"low": {
		"max_groups_per_second": 1.6,
		"quiet_max_groups": 3,
		"groove_max_groups": 4,
		"peak_max_groups": 5,
		"beat_threshold": 0.34,
		"eighth_threshold": 0.42,
		"sixteenth_threshold": 9.0,
		"chord_threshold": 0.62,
		"roll_max": 0,
		"roll_threshold": 9.0,
		"chord_bar_caps": [1, 0, 1, 0],
		"transfer_enabled": false,
		"groove_focus_cycle": ["groove", "independent"],
		"peak_focus_cycle": ["groove", "chords"],
	},
	"mid": {
		"max_groups_per_second": 3.2,
		"quiet_max_groups": 3,
		"groove_max_groups": 6,
		"peak_max_groups": 8,
		"beat_threshold": 0.26,
		"eighth_threshold": 0.32,
		"sixteenth_threshold": 0.52,
		"chord_threshold": 0.55,
		"roll_max": 4,
		"roll_threshold": 0.30,
		"chord_bar_caps": [2, 0, 2, 0],
		"transfer_enabled": true,
		"groove_focus_cycle": ["groove", "independent"],
		"peak_focus_cycle": ["chords", "roll", "chords", "independent", "transfer"],
	},
	"high": {
		"max_groups_per_second": 3.9,
		"quiet_max_groups": 3,
		"groove_max_groups": 7,
		"peak_max_groups": 9,
		"beat_threshold": 0.24,
		"eighth_threshold": 0.28,
		"sixteenth_threshold": 0.42,
		"chord_threshold": 0.50,
		"roll_max": 6,
		"roll_threshold": 0.26,
		"chord_bar_caps": [2, 2, 2, 2],
		"transfer_enabled": true,
		"groove_focus_cycle": ["groove", "independent", "roll"],
		"peak_focus_cycle": ["chords", "independent", "transfer", "roll", "chords"],
	},
	"extra": {
		"max_groups_per_second": 4.6,
		"quiet_max_groups": 3,
		"groove_max_groups": 8,
		"peak_max_groups": 10,
		"beat_threshold": 0.22,
		"eighth_threshold": 0.26,
		"sixteenth_threshold": 0.34,
		"chord_threshold": 0.45,
		"roll_max": 8,
		"roll_threshold": 0.22,
		"chord_bar_caps": [4, 0, 2, 2],
		"transfer_enabled": true,
		"groove_focus_cycle": ["independent", "groove", "roll"],
		"peak_focus_cycle": ["chords", "roll", "transfer", "roll", "independent", "chords"],
	},
}

# Pattern-generation guardrails for the standard prototype difficulty.
# Determinism depends on seed + analysis + these options.
const PATTERN_OPTIONS := {
	"seed": 20261215,
	"difficulty": "mid",
	"speed": "mid",
	"beats_per_pass": SCAN_BEATS_PER_PASS,
	"grid_divisions": 4,
	"min_same_lane_interval_ms": 205.0,
	"min_global_gap_ms": 84.0,
	"max_consecutive_same_lane": 1,
	"max_chord_size": 2,
	"chord_cooldown_beats": 1.0,
	"max_chord_ratio": 0.24,
	"max_burst_notes": 4,
	"roll_input_mode": ROLL_INPUT_MODE,
	"roll_guard_sec": 0.30,
	"transfer_guard_sec": 0.60,
	# Hold/transfer spans are fractions of one scan pass (= field height).
	# 0.25 is a quarter-screen segment, 1.0 is one full screen, and rare
	# multi-pass holds can span 2-3 screens.
	"hold_min_screen_ratio": 0.20,
	"hold_max_screen_ratio": 1.0,
	"long_hold_enabled": true,
	"long_hold_max_screens": 3,
	"hold_full_screen_percent": 18,
	"hold_two_screen_percent": 5,
	"hold_three_screen_percent": 11,
	"transfer_full_screen_pair_percent": 25,
	"hold_screen_ratio": 0.25,
	"independent_hold_screen_ratio": 0.50,
	"transfer_segment_screen_ratio": 0.25,
	"hold_cooldown_beats": 8.0,
	"max_hold_ratio": 0.16,
	"hold_sustain_threshold": 0.62,
}


static func load_audio_offset_ms() -> float:
	var config := ConfigFile.new()
	if config.load(SETTINGS_PATH) != OK:
		return DEFAULT_AUDIO_OFFSET_MS
	return clampf(
		float(config.get_value("audio", "offset_ms", DEFAULT_AUDIO_OFFSET_MS)),
		-AUDIO_OFFSET_LIMIT_MS,
		AUDIO_OFFSET_LIMIT_MS
	)


static func save_audio_offset_ms(offset_ms: float) -> void:
	var config := ConfigFile.new()
	config.load(SETTINGS_PATH)
	config.set_value(
		"audio",
		"offset_ms",
		clampf(offset_ms, -AUDIO_OFFSET_LIMIT_MS, AUDIO_OFFSET_LIMIT_MS)
	)
	config.save(SETTINGS_PATH)


static func normalize_difficulty(value: String) -> String:
	return value if value in DIFFICULTIES else "mid"


static func allowed_speeds(difficulty: String) -> Array[String]:
	var dif := normalize_difficulty(difficulty)
	var raw: Array = DIFFICULTY_ALLOWED_SPEEDS[dif]
	var result: Array[String] = []
	for speed_v: Variant in raw:
		result.append(String(speed_v))
	return result


static func is_speed_allowed(difficulty: String, speed: String) -> bool:
	return speed in allowed_speeds(difficulty)


static func normalize_speed(difficulty: String, speed: String) -> String:
	var allowed := allowed_speeds(difficulty)
	if speed in allowed:
		return speed
	var target: String = allowed[allowed.size() - 1]
	var requested_index := SPEEDS.find(speed)
	if requested_index < 0:
		return "mid" if "mid" in allowed else allowed[0]
	for candidate: String in allowed:
		if SPEEDS.find(candidate) <= requested_index:
			target = candidate
	return target


static func speed_beats_per_pass(speed: String) -> float:
	if SPEED_BEATS_PER_PASS.has(speed):
		return float(SPEED_BEATS_PER_PASS[speed])
	return SCAN_BEATS_PER_PASS


static func load_difficulty() -> String:
	var config := ConfigFile.new()
	if config.load(SETTINGS_PATH) != OK:
		return "mid"
	return normalize_difficulty(String(config.get_value("gameplay", "difficulty", "mid")))


static func load_speed(difficulty: String) -> String:
	var config := ConfigFile.new()
	if config.load(SETTINGS_PATH) != OK:
		return "mid"
	return normalize_speed(difficulty, String(config.get_value("gameplay", "speed", "mid")))


static func save_play_options(difficulty: String, speed: String) -> void:
	var dif := normalize_difficulty(difficulty)
	var spd := normalize_speed(dif, speed)
	var config := ConfigFile.new()
	config.load(SETTINGS_PATH)
	config.set_value("gameplay", "difficulty", dif)
	config.set_value("gameplay", "speed", spd)
	config.save(SETTINGS_PATH)


static func normalize_chart_seed(value: int) -> int:
	return value if value in CHART_SEEDS else DEFAULT_CHART_SEED


static func chart_seed_label(seed_value: int) -> String:
	var normalized := normalize_chart_seed(seed_value)
	return String(CHART_SEED_LABELS.get(normalized, "SEED 01"))


static func chart_seed_index(seed_value: int) -> int:
	var index := CHART_SEEDS.find(normalize_chart_seed(seed_value))
	return index if index >= 0 else 0


static func load_chart_seed() -> int:
	var config := ConfigFile.new()
	if config.load(SETTINGS_PATH) != OK:
		return DEFAULT_CHART_SEED
	return normalize_chart_seed(int(config.get_value("gameplay", "chart_seed", DEFAULT_CHART_SEED)))


static func save_chart_seed(seed_value: int) -> void:
	var config := ConfigFile.new()
	config.load(SETTINGS_PATH)
	config.set_value("gameplay", "chart_seed", normalize_chart_seed(seed_value))
	config.save(SETTINGS_PATH)
