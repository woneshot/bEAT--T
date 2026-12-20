class_name GameSession
extends RefCounted

const Settings = preload("res://scripts/gameplay/game_settings.gd")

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
var roll_input_mode := Settings.ROLL_INPUT_MODE
var roll_chains: Array[Dictionary] = []
var _roll_chain_by_note_id: Dictionary = {}
# Time of the first down sample on each uninterrupted F/J press.
var _held_since: Array[float] = [-INF, -INF]
# A key can prepare one hold. Finishing a lock never arms the next one.
var _hold_consumed: Array[bool] = [false, false]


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
	var generation: Dictionary = chart.get("generation", {})
	var raw_options: Variant = generation.get("options", {})
	var generation_options: Dictionary = raw_options if typeof(raw_options) == TYPE_DICTIONARY else {}
	roll_input_mode = String(generation_options.get("roll_input_mode", Settings.ROLL_INPUT_MODE))
	if roll_input_mode not in Settings.ROLL_INPUT_MODES:
		roll_input_mode = Settings.ROLL_INPUT_MODE
	if roll_input_mode == "hold_both":
		_build_roll_chains()
	total_notes = notes.size()
	finished = total_notes == 0


func _build_roll_chains() -> void:
	roll_chains.clear()
	_roll_chain_by_note_id.clear()
	var scan: Dictionary = chart.get("scan", {})
	var bpm := maxf(float(scan.get("bpm", 120.0)), 1.0)
	var beat_sec := 60.0 / bpm
	var max_chain_gap_sec := maxf(beat_sec * 0.55, 0.20)
	var index := 0
	while index < notes.size():
		if String(notes[index].get("pattern", "")) != "roll":
			index += 1
			continue
		var note_indices: Array[int] = [index]
		var previous_time := float(notes[index]["time_sec"])
		var cursor := index + 1
		while cursor < notes.size():
			if String(notes[cursor].get("pattern", "")) != "roll":
				break
			var next_time := float(notes[cursor]["time_sec"])
			if next_time - previous_time > max_chain_gap_sec:
				break
			note_indices.append(cursor)
			previous_time = next_time
			cursor += 1
		var chain_index := roll_chains.size()
		var first_note: Dictionary = notes[note_indices[0]]
		var last_note: Dictionary = notes[note_indices[note_indices.size() - 1]]
		roll_chains.append({
			"chain_index": chain_index,
			"note_indices": note_indices,
			"start_sec": float(first_note["time_sec"]),
			"end_sec": float(last_note["time_sec"]),
			"state": "pending",
			"grade": "",
			"press_times": [-1.0, -1.0],
			"released": [false, false],
			"release_delta": 0.0,
			"tail_grade": "perfect",
			"next_index": 0,
			"resolved_at_sec": -1.0,
		})
		for note_index in note_indices:
			var note: Dictionary = notes[note_index]
			note["roll_chain_index"] = chain_index
			_roll_chain_by_note_id[String(note["id"])] = chain_index
		index = cursor


func is_note_queued_roll(note: Dictionary) -> bool:
	if roll_input_mode != "hold_both" or String(note.get("state", "")) != "pending":
		return false
	var chain_index := int(note.get("roll_chain_index", -1))
	if chain_index < 0 or chain_index >= roll_chains.size():
		return false
	var chain: Dictionary = roll_chains[chain_index]
	return String(chain["state"]) == "active"


func active_roll_chain() -> Dictionary:
	if roll_input_mode != "hold_both":
		return {}
	for chain: Dictionary in roll_chains:
		if String(chain["state"]) == "active":
			return chain
	return {}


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


func million_score() -> int:
	if total_notes == 0:
		return 0
	if perfect_count == total_notes:
		return 1000000
	return mini(999999, roundi(float(score) * 1000000.0 / max_score()))


func rank() -> String:
	return GameRules.rank_for_accuracy(accuracy())


func last_judgment() -> Dictionary:
	if recent_judgments.is_empty():
		return {}
	return recent_judgments.back()


func advance(audio_time_sec: float, lane_down: Array = []) -> void:
	if finished:
		return
	if roll_input_mode == "hold_both":
		_advance_roll_chains(audio_time_sec, lane_down)
	var late_limit_sec := GameRules.HIT_WINDOW_MS / 1000.0
	for note in notes:
		var state := String(note["state"])
		if state == "holding":
			_advance_hold(note, audio_time_sec, lane_down)
			continue
		if state != "pending":
			continue
		var note_time := float(note["time_sec"])
		if note_time - late_limit_sec > audio_time_sec:
			break
		# Process the interval before sampling this frame's input. A fresh late
		# press cannot backdate a head, even when a frame spans the hit window.
		if note["type"] == "hold" and note_time <= audio_time_sec:
			var since := _held_since[int(note["lane"])]
			if is_finite(since) and since < note_time and not _hold_consumed[int(note.lane)]:
				_start_hold(note, note_time, "perfect", 0.0)
				_advance_hold(note, audio_time_sec, lane_down)
				continue
		if note.get("pattern", "") == "roll" and is_note_queued_roll(note):
			continue
		if audio_time_sec > note_time + late_limit_sec:
			_resolve_miss(note, audio_time_sec)
	for lane in GameRules.LANE_COUNT:
		if lane >= lane_down.size() or not lane_down[lane]:
			_held_since[lane] = -INF
			_hold_consumed[lane] = false
		elif not is_finite(_held_since[lane]):
			_held_since[lane] = audio_time_sec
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

	if roll_input_mode == "hold_both":
		var roll_attempt := _try_roll_press(lane, audio_time_sec, lane_down)
		if bool(roll_attempt.get("handled", false)):
			return roll_attempt

	# Mark overdue notes first so a late key press can never redeem them.
	advance(audio_time_sec, lane_down)
	_held_since[lane] = audio_time_sec
	if finished:
		return ignored_result

	var best_note: Dictionary = {}
	var best_delta_ms := INF
	var window_sec := GameRules.HIT_WINDOW_MS / 1000.0
	for note in notes:
		if String(note["state"]) != "pending" or int(note["lane"]) != lane:
			continue
		if roll_input_mode == "hold_both" and String(note.get("pattern", "")) == "roll":
			continue
		var note_time := float(note["time_sec"])
		var delta_ms := (audio_time_sec - note_time) * 1000.0
		# An early hold is armed by the key state. Never judge it before the beat.
		if note["type"] == "hold" and delta_ms < 0.0:
			continue
		if absf(delta_ms) <= GameRules.HIT_WINDOW_MS + 0.001 and absf(delta_ms) < absf(best_delta_ms):
			best_note = note
			best_delta_ms = delta_ms
			# Sorted by time. Never steal an older Perfect on a tight double.
			if absf(delta_ms) <= GameRules.PERFECT_WINDOW_MS:
				break
		if note_time - window_sec > audio_time_sec:
			break

	if best_note.is_empty():
		return ignored_result
	var grade := GameRules.judge_delta(best_delta_ms)
	if grade == "miss":
		return ignored_result

	var is_hold := String(best_note["type"]) == "hold"
	if is_hold:
		_start_hold(best_note, audio_time_sec, grade, best_delta_ms)
	else:
		best_note["delta_ms"] = best_delta_ms
		best_note["state"] = "hit"
		best_note["grade"] = grade
		best_note["resolved_at_sec"] = audio_time_sec
		_record_hit(grade)
		_append_recent_judgment({
			"judged": true,
			"grade": grade,
			"note_id": String(best_note["id"]),
			"lane": lane,
			"delta_ms": best_delta_ms,
			"time_sec": audio_time_sec,
		})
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


func _try_roll_press(lane: int, audio_time_sec: float, lane_down: Array) -> Dictionary:
	var ignored := {"handled": false, "judged": false}
	var hit_window_sec := GameRules.HIT_WINDOW_MS / 1000.0
	var best_chain: Dictionary = {}
	var best_distance := INF
	for chain: Dictionary in roll_chains:
		if String(chain["state"]) != "pending":
			continue
		var start_sec := float(chain["start_sec"])
		var delta := audio_time_sec - start_sec
		if absf(delta) > hit_window_sec + 0.0005:
			continue
		var indices: Array = chain["note_indices"]
		if indices.is_empty() or String(notes[int(indices[0])]["state"]) != "pending":
			continue
		if absf(delta) < best_distance:
			best_chain = chain
			best_distance = absf(delta)
	if best_chain.is_empty():
		return ignored

	var press_times: Array = best_chain["press_times"]
	press_times[lane] = maxf(audio_time_sec, best_chain.start_sec)
	var other_lane := 1 - lane
	var other_down := float(press_times[other_lane]) >= 0.0
	if not other_down and other_lane < lane_down.size() and bool(lane_down[other_lane]):
		press_times[other_lane] = audio_time_sec
		other_down = true
	if not other_down or audio_time_sec < float(best_chain.start_sec):
		return {
			"handled": true,
			"judged": false,
			"roll_pending": true,
			"grade": "",
			"note_id": String(notes[int((best_chain["note_indices"] as Array)[0])]["id"]),
			"lane": lane,
			"delta_ms": 0.0,
		}

	var start_sec := float(best_chain["start_sec"])
	var delta_left_ms := (float(press_times[0]) - start_sec) * 1000.0
	var delta_right_ms := (float(press_times[1]) - start_sec) * 1000.0
	var grade_left := GameRules.judge_delta(delta_left_ms)
	var grade_right := GameRules.judge_delta(delta_right_ms)
	var grade := _worse_grade(grade_left, grade_right)
	if grade == "miss":
		return ignored
	return _start_roll_chain(best_chain, lane, audio_time_sec, grade)


func _start_roll_chain(chain: Dictionary, lane: int, audio_time_sec: float, grade: String) -> Dictionary:
	chain["state"] = "active"
	chain["grade"] = grade
	chain["resolved_at_sec"] = audio_time_sec
	var indices: Array = chain["note_indices"]
	var head: Dictionary = notes[int(indices[0])]
	var delta_ms := (audio_time_sec - float(head["time_sec"])) * 1000.0
	head["state"] = "hit"
	head["grade"] = grade
	head["delta_ms"] = delta_ms
	head["resolved_at_sec"] = audio_time_sec
	_record_hit(grade)
	_append_recent_judgment({
		"judged": true,
		"grade": grade,
		"note_id": String(head["id"]),
		"lane": int(head["lane"]),
		"delta_ms": delta_ms,
		"time_sec": audio_time_sec,
		"roll_started": true,
	})
	chain["next_index"] = 1
	if int(chain["next_index"]) >= indices.size():
		chain["state"] = "done"
	finished = judged_notes >= total_notes
	return {
		"handled": true,
		"judged": true,
		"grade": grade,
		"note_id": String(head["id"]),
		"lane": lane,
		"delta_ms": delta_ms,
		"time_sec": audio_time_sec,
		"roll_started": true,
	}


func _advance_roll_chains(audio_time_sec: float, lane_down: Array) -> void:
	for chain: Dictionary in roll_chains:
		if String(chain["state"]) == "pending":
			var pending_presses: Array = chain["press_times"]
			for lane in 2:
				if float(pending_presses[lane]) >= 0.0:
					var still_down := lane < lane_down.size() and bool(lane_down[lane])
					if not still_down:
						pending_presses[lane] = -1.0
			# Match solo holds: both keys already down at the crossing arm the head.
			if audio_time_sec >= chain.start_sec and lane_down.size() >= 2 and lane_down[0] and lane_down[1]:
				if is_finite(_held_since[0]) and is_finite(_held_since[1]) and maxf(_held_since[0], _held_since[1]) < chain.start_sec:
					_start_roll_chain(chain, 1, chain.start_sec, "perfect")
			if chain.state != "active":
				continue
		if String(chain["state"]) != "active":
			continue
		var release_delta := (audio_time_sec - float(chain.end_sec)) * 1000.0
		var expired := release_delta > GameRules.HOLD_RELEASE_HIT_WINDOW_MS + 0.001
		for lane in 2:
			if chain.released[lane]:
				continue
			var held := lane < lane_down.size() and bool(lane_down[lane])
			if held and not expired:
				continue
			# As on a solo hold, holding through the entire window caps the tail at Good.
			var grade := "good" if held else GameRules.judge_hold_release_delta(release_delta)
			if grade == "miss" or audio_time_sec < lerpf(chain.start_sec, chain.end_sec, 0.5):
				_fail_roll_chain(chain, audio_time_sec)
				break
			chain.released[lane] = true
			if absf(release_delta) > absf(float(chain.release_delta)):
				chain.release_delta = release_delta
			chain.tail_grade = _worse_grade(chain.tail_grade, grade)
		if chain.state == "failed":
			continue
		var released_both: bool = chain.released[0] and chain.released[1]
		var indices: Array = chain["note_indices"]
		var next_index := int(chain["next_index"])
		while next_index < indices.size():
			var note: Dictionary = notes[int(indices[next_index])]
			var tail := next_index == indices.size() - 1
			if not released_both and (tail or audio_time_sec + 0.0005 < float(note["time_sec"])):
				break
			var grade := _worse_grade(chain.grade, chain.tail_grade) if tail else String(chain.grade)
			note["state"] = "hit"
			note["grade"] = grade
			note["delta_ms"] = float(chain.release_delta) if tail else 0.0
			note["resolved_at_sec"] = audio_time_sec
			_record_hit(grade)
			_append_recent_judgment({
				"judged": true,
				"grade": grade,
				"note_id": String(note["id"]),
				"lane": int(note["lane"]),
				"delta_ms": note.delta_ms,
				"time_sec": audio_time_sec,
				"roll_chain": true,
			})
			next_index += 1
		chain["next_index"] = next_index
		if next_index >= indices.size():
			chain["state"] = "done"
			chain["resolved_at_sec"] = audio_time_sec


func _fail_roll_chain(chain: Dictionary, audio_time_sec: float) -> void:
	if String(chain["state"]) != "active":
		return
	chain["state"] = "failed"
	chain["resolved_at_sec"] = audio_time_sec
	var indices: Array = chain["note_indices"]
	for index in range(int(chain["next_index"]), indices.size()):
		var note: Dictionary = notes[int(indices[index])]
		if String(note["state"]) == "pending":
			_resolve_miss(note, audio_time_sec)


func _append_recent_judgment(judgment: Dictionary) -> void:
	recent_judgments.append(judgment)
	if recent_judgments.size() > 32:
		recent_judgments.pop_front()


func _start_hold(note: Dictionary, time_sec: float, grade: String, delta_ms: float) -> void:
	_hold_consumed[int(note.lane)] = true
	note["state"] = "holding"
	note["grade"] = grade
	note["head_grade"] = grade
	note["hold_press_time_sec"] = time_sec
	note["delta_ms"] = delta_ms
	_append_recent_judgment({
		"judged": true,
		"provisional": true,
		"grade": grade,
		"note_id": String(note["id"]),
		"lane": int(note["lane"]),
		"delta_ms": delta_ms,
		"time_sec": time_sec,
	})


func _advance_hold(note: Dictionary, audio_time_sec: float, lane_down: Array) -> void:
	var lane := int(note["lane"])
	var is_down := lane >= 0 and lane < lane_down.size() and bool(lane_down[lane])
	var end_time := float(note["time_sec"]) + float(note["duration_sec"])
	var head_grade := String(note["head_grade"])
	if note.get("pattern", "") == "lock":
		if audio_time_sec >= end_time:
			note.release_grade = "perfect"
			_finish_hold(note, end_time, head_grade, true)
		elif not is_down:
			_finish_hold(note, audio_time_sec, "miss", false)
		return
	var release_window_sec := GameRules.HOLD_RELEASE_HIT_WINDOW_MS / 1000.0
	if is_down:
		# The key is still held. Give the player the release window after the
		# tail; if they keep holding past it, cap the result at Good instead of
		# letting the release timing erase a clean head.
		if audio_time_sec > end_time + release_window_sec + 0.0005:
			_finish_hold(note, audio_time_sec, _worse_grade(head_grade, "good"), true)
		return
	# Released: grade the release against the tail of the hold.
	var release_delta_ms := (audio_time_sec - end_time) * 1000.0
	var release_grade := GameRules.judge_hold_release_delta(release_delta_ms)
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
	if is_hit:
		note["state"] = "hit"
		_record_hit(grade)
	else:
		note["state"] = "miss"
		judged_notes += 1
		miss_count += 1
		combo = 0
	_append_recent_judgment({
		"judged": true,
		"grade": grade,
		"note_id": String(note["id"]),
		"lane": int(note["lane"]),
		"delta_ms": 0.0,
		"time_sec": audio_time_sec,
	})
	finished = judged_notes >= total_notes


func _resolve_miss(note: Dictionary, audio_time_sec: float) -> void:
	note["state"] = "miss"
	note["grade"] = "miss"
	note["resolved_at_sec"] = audio_time_sec
	note["delta_ms"] = 0.0
	if roll_input_mode == "hold_both" and String(note.get("pattern", "")) == "roll":
		var chain_index := int(note.get("roll_chain_index", -1))
		if chain_index >= 0 and chain_index < roll_chains.size():
			var chain: Dictionary = roll_chains[chain_index]
			if String(chain["state"]) == "pending":
				chain["state"] = "failed"
				chain["resolved_at_sec"] = audio_time_sec
	judged_notes += 1
	miss_count += 1
	combo = 0
	_append_recent_judgment({
		"judged": true,
		"grade": "miss",
		"note_id": String(note["id"]),
		"lane": int(note["lane"]),
		"delta_ms": 0.0,
		"time_sec": audio_time_sec,
	})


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
