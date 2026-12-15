class_name GameSettings
extends RefCounted

# Gameplay timing windows. All values are milliseconds around the exact note time.
const PERFECT_WINDOW_MS := 45.0
const GOOD_WINDOW_MS := 90.0
const HIT_WINDOW_MS := 140.0

const SCORE_PERFECT := 1000
const SCORE_GOOD := 700
const SCORE_HIT := 400
const SCORE_MISS := 0

# One scan pass spans this many beats. Analysis currently assumes a stable tempo;
# explicit pass boundaries in chart data leave room for future variable-tempo charts.
const SCAN_BEATS_PER_PASS := 4.0
# Cytus-style appearance: a ball starts as a small dot and grows to full size
# over this window, reaching full size exactly at the hit moment.
const NOTE_APPEAR_SECONDS := 1.5
const NOTE_START_SCALE := 0.30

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

# Pattern-generation guardrails for the standard prototype difficulty.
# Determinism depends on seed + analysis + these options.
const PATTERN_OPTIONS := {
	"seed": 20261215,
	"beats_per_pass": SCAN_BEATS_PER_PASS,
	"grid_divisions": 4,
	"min_same_lane_interval_ms": 205.0,
	"min_global_gap_ms": 84.0,
	"max_consecutive_same_lane": 1,
	"max_chord_size": 2,
	"chord_cooldown_beats": 8.0,
	"max_chord_ratio": 0.16,
	"max_burst_notes": 4,
	"hold_duration_beats": 2.0,
	"hold_min_duration_ms": 550.0,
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
