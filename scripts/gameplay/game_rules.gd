class_name GameRules
extends RefCounted

const Settings = preload("res://scripts/gameplay/game_settings.gd")

const LANE_COUNT := 4
const LANES := [0, 1, 2, 3]
const LANE_KEYS := ["D", "F", "J", "K"]
const LANE_ACTIONS := ["scan_lane_0", "scan_lane_1", "scan_lane_2", "scan_lane_3"]

const PERFECT_WINDOW_MS := Settings.PERFECT_WINDOW_MS
const GOOD_WINDOW_MS := Settings.GOOD_WINDOW_MS
const HIT_WINDOW_MS := Settings.HIT_WINDOW_MS

const SCORE_PERFECT := Settings.SCORE_PERFECT
const SCORE_GOOD := Settings.SCORE_GOOD
const SCORE_HIT := Settings.SCORE_HIT
const SCORE_MISS := Settings.SCORE_MISS


static func is_valid_lane(lane: int) -> bool:
	return lane >= 0 and lane < LANE_COUNT


static func approach_progress(note_time_sec: float, song_time_sec: float, approach_seconds: float) -> float:
	if approach_seconds <= 0.0:
		return 1.0
	return clampf(1.0 - (note_time_sec - song_time_sec) / approach_seconds, 0.0, 1.0)


static func judge_delta(delta_ms: float) -> String:
	var absolute_delta := absf(delta_ms)
	if absolute_delta <= PERFECT_WINDOW_MS:
		return "perfect"
	if absolute_delta <= GOOD_WINDOW_MS:
		return "good"
	if absolute_delta <= HIT_WINDOW_MS:
		return "hit"
	return "miss"


static func score_for_grade(grade: String) -> int:
	match grade:
		"perfect":
			return SCORE_PERFECT
		"good":
			return SCORE_GOOD
		"hit":
			return SCORE_HIT
		_:
			return SCORE_MISS


static func rank_for_accuracy(accuracy: float) -> String:
	if accuracy >= 98.0:
		return "S+"
	if accuracy >= 95.0:
		return "S"
	if accuracy >= 90.0:
		return "A"
	if accuracy >= 80.0:
		return "B"
	if accuracy >= 70.0:
		return "C"
	return "D"
