class_name GameSession
extends RefCounted

var chart: Dictionary
var timeline: ScanTimeline
var notes: Array[Dictionary] = []
var total_notes := 0
var judged_notes := 0
var perfect_count := 0
var good_count := 0
var hit_count := 0
var miss_count := 0
var combo := 0
var max_combo := 0
var score := 0
var finished := false
var recent_judgments: Array[Dictionary] = []
var chart_end_sec := 0.0


func _init(chart_data: Dictionary) -> void:
	chart = chart_data
	timeline = ScanTimeline.new(chart)
	var raw_notes: Array = chart.get("notes", [])
	for raw_note: Variant in raw_notes:
		var note: Dictionary = (raw_note as Dictionary).duplicate(true)
		note["state"] = "pending"
		note["grade"] = ""
		note["resolved_at_sec"] = -1.0
		note["delta_ms"] = 0.0
		note["pass_index"] = timeline.pass_index_for_note(note)
		notes.append(note)
		chart_end_sec = maxf(chart_end_sec, float(note["time_sec"]))
	notes.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var a_time := float(a["time_sec"])
		var b_time := float(b["time_sec"])
		if is_equal_approx(a_time, b_time):
			return int(a["lane"]) < int(b["lane"])
		return a_time < b_time
	)
	total_notes = notes.size()
	finished = total_notes == 0


func accuracy() -> float:
	if judged_notes == 0:
		return 100.0
	var earned := (
		perfect_count * GameRules.SCORE_PERFECT
		+ good_count * GameRules.SCORE_GOOD
		+ hit_count * GameRules.SCORE_HIT
	)
	return float(earned) / float(judged_notes * GameRules.SCORE_PERFECT) * 100.0


func max_score() -> int:
	return total_notes * GameRules.SCORE_PERFECT


func rank() -> String:
	return GameRules.rank_for_accuracy(accuracy())


func last_judgment() -> Dictionary:
	if recent_judgments.is_empty():
		return {}
	return recent_judgments.back()


func advance(audio_time_sec: float) -> void:
	if finished:
		return
	var late_limit_sec := GameRules.HIT_WINDOW_MS / 1000.0
	for note in notes:
		if String(note["state"]) != "pending":
			continue
		var note_time := float(note["time_sec"])
		if audio_time_sec > note_time + late_limit_sec:
			_resolve_miss(note, audio_time_sec)
		elif note_time - late_limit_sec > audio_time_sec:
			break
	finished = judged_notes >= total_notes


func press_lane(lane: int, audio_time_sec: float) -> Dictionary:
	var ignored_result := {
		"judged": false,
		"grade": "",
		"note_id": "",
		"lane": lane,
		"delta_ms": 0.0,
	}
	if finished or not GameRules.is_valid_lane(lane):
		return ignored_result

	# Mark overdue notes first so a late key press can never redeem them.
	advance(audio_time_sec)
	if finished:
		return ignored_result

	var best_note: Dictionary = {}
	var best_delta_ms := INF
	var window_sec := GameRules.HIT_WINDOW_MS / 1000.0
	for note in notes:
		if String(note["state"]) != "pending" or int(note["lane"]) != lane:
			continue
		var note_time := float(note["time_sec"])
		var delta_ms := (audio_time_sec - note_time) * 1000.0
		if absf(delta_ms) <= GameRules.HIT_WINDOW_MS + 0.001 and absf(delta_ms) < absf(best_delta_ms):
			best_note = note
			best_delta_ms = delta_ms
		if note_time - window_sec > audio_time_sec:
			break

	if best_note.is_empty():
		return ignored_result
	var grade := GameRules.judge_delta(best_delta_ms)
	if grade == "miss":
		return ignored_result

	best_note["state"] = "hit"
	best_note["grade"] = grade
	best_note["resolved_at_sec"] = audio_time_sec
	best_note["delta_ms"] = best_delta_ms
	_record_hit(grade)
	var judgment := {
		"judged": true,
		"grade": grade,
		"note_id": String(best_note["id"]),
		"lane": lane,
		"delta_ms": best_delta_ms,
		"time_sec": audio_time_sec,
	}
	recent_judgments.append(judgment)
	if recent_judgments.size() > 32:
		recent_judgments.pop_front()
	finished = judged_notes >= total_notes
	return judgment


func _resolve_miss(note: Dictionary, audio_time_sec: float) -> void:
	note["state"] = "miss"
	note["grade"] = "miss"
	note["resolved_at_sec"] = audio_time_sec
	note["delta_ms"] = 0.0
	judged_notes += 1
	miss_count += 1
	combo = 0
	recent_judgments.append({
		"judged": true,
		"grade": "miss",
		"note_id": String(note["id"]),
		"lane": int(note["lane"]),
		"delta_ms": 0.0,
		"time_sec": audio_time_sec,
	})
	if recent_judgments.size() > 32:
		recent_judgments.pop_front()


func _record_hit(grade: String) -> void:
	judged_notes += 1
	match grade:
		"perfect":
			perfect_count += 1
		"good":
			good_count += 1
		"hit":
			hit_count += 1
	score += GameRules.score_for_grade(grade)
	combo += 1
	max_combo = maxi(max_combo, combo)
