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
		if String(note.get("type", "tap")) == "hold":
			note["head_grade"] = ""
			note["hold_press_time_sec"] = 0.0
			note["release_grade"] = ""
			note["release_delta_ms"] = 0.0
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


func advance(audio_time_sec: float, lane_down: Array = []) -> void:
	if finished:
		return
	var late_limit_sec := GameRules.HIT_WINDOW_MS / 1000.0
	for note in notes:
		var state := String(note["state"])
		if state == "holding":
			_advance_hold(note, audio_time_sec, lane_down)
			continue
		if state != "pending":
			continue
		var note_time := float(note["time_sec"])
		if audio_time_sec > note_time + late_limit_sec:
			_resolve_miss(note, audio_time_sec)
		elif note_time - late_limit_sec > audio_time_sec:
			break
	finished = judged_notes >= total_notes


func press_lane(lane: int, audio_time_sec: float, lane_down: Array = []) -> Dictionary:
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
	advance(audio_time_sec, lane_down)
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

	var is_hold := String(best_note["type"]) == "hold"
	best_note["delta_ms"] = best_delta_ms
	if is_hold:
		best_note["state"] = "holding"
		best_note["grade"] = grade
		best_note["head_grade"] = grade
		best_note["hold_press_time_sec"] = audio_time_sec
		best_note["resolved_at_sec"] = -1.0
		recent_judgments.append({
			"judged": true,
			"provisional": true,
			"grade": grade,
			"note_id": String(best_note["id"]),
			"lane": lane,
			"delta_ms": best_delta_ms,
			"time_sec": audio_time_sec,
		})
		if recent_judgments.size() > 32:
			recent_judgments.pop_front()
	else:
		best_note["state"] = "hit"
		best_note["grade"] = grade
		best_note["resolved_at_sec"] = audio_time_sec
		_record_hit(grade)
		recent_judgments.append({
			"judged": true,
			"grade": grade,
			"note_id": String(best_note["id"]),
			"lane": lane,
			"delta_ms": best_delta_ms,
			"time_sec": audio_time_sec,
		})
		if recent_judgments.size() > 32:
			recent_judgments.pop_front()
	var judgment := {
		"judged": true,
		"grade": grade,
		"note_id": String(best_note["id"]),
		"lane": lane,
		"delta_ms": best_delta_ms,
		"time_sec": audio_time_sec,
		"hold_started": is_hold,
	}
	finished = judged_notes >= total_notes
	return judgment


func _advance_hold(note: Dictionary, audio_time_sec: float, lane_down: Array) -> void:
	var lane := int(note["lane"])
	var is_down := lane >= 0 and lane < lane_down.size() and bool(lane_down[lane])
	var end_time := float(note["time_sec"]) + float(note["duration_sec"])
	var head_grade := String(note["head_grade"])
	var hit_window_sec := GameRules.HIT_WINDOW_MS / 1000.0
	if is_down:
		# The key is still held. Give the player the hit window after the tail to
		# release on time; holding past it completes the hold with a late release
		# ("hit": sustained through the end, but the release moment was missed).
		if audio_time_sec > end_time + hit_window_sec + 0.0005:
			_finish_hold(note, audio_time_sec, _worse_grade(head_grade, "hit"), true)
		return
	# Released: grade the release against the tail of the hold.
	var release_delta_ms := (audio_time_sec - end_time) * 1000.0
	var release_grade := GameRules.judge_delta(release_delta_ms)
	note["release_delta_ms"] = release_delta_ms
	note["release_grade"] = release_grade
	if release_grade == "miss":
		_finish_hold(note, audio_time_sec, "miss", false)
	else:
		_finish_hold(note, audio_time_sec, _worse_grade(head_grade, release_grade), true)


func _worse_grade(a: String, b: String) -> String:
	return a if _grade_rank(a) <= _grade_rank(b) else b


func _grade_rank(grade: String) -> int:
	match grade:
		"perfect":
			return 3
		"good":
			return 2
		"hit":
			return 1
		_:
			return 0


func _finish_hold(note: Dictionary, audio_time_sec: float, grade: String, is_hit: bool) -> void:
	note["resolved_at_sec"] = audio_time_sec
	note["grade"] = grade
	note["delta_ms"] = 0.0
	if is_hit:
		note["state"] = "hit"
		_record_hit(grade)
	else:
		note["state"] = "miss"
		judged_notes += 1
		miss_count += 1
		combo = 0
	recent_judgments.append({
		"judged": true,
		"grade": grade,
		"note_id": String(note["id"]),
		"lane": int(note["lane"]),
		"delta_ms": 0.0,
		"time_sec": audio_time_sec,
	})
	if recent_judgments.size() > 32:
		recent_judgments.pop_front()
	finished = judged_notes >= total_notes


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
