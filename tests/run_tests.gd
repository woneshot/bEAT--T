extends SceneTree

const Rules = preload("res://scripts/gameplay/game_rules.gd")
const Settings = preload("res://scripts/gameplay/game_settings.gd")
const Loader = preload("res://scripts/gameplay/chart_loader.gd")
const Timeline = preload("res://scripts/gameplay/scan_timeline.gd")
const SessionScript = preload("res://scripts/gameplay/game_session.gd")

var _passed := 0
var _failed := 0


func _initialize() -> void:
	_test_rules()
	_test_input_map()
	_test_chart_loader()
	_test_scan_timeline()
	_test_single_tap_windows()
	_test_chords()
	_test_boundary_and_restart()
	_test_fps_independence()
	if _failed == 0:
		print("ALL TESTS PASSED (%d checks)" % _passed)
		quit(0)
	else:
		push_error("TESTS FAILED (%d failed, %d passed)" % [_failed, _passed])
		quit(1)


func _check(condition: bool, label: String) -> void:
	if condition:
		_passed += 1
	else:
		_failed += 1
		push_error("FAILED: " + label)


func _test_rules() -> void:
	_check(Rules.PERFECT_WINDOW_MS == 45.0, "perfect window is 45 ms")
	_check(Rules.GOOD_WINDOW_MS == 90.0, "good window is 90 ms")
	_check(Rules.HIT_WINDOW_MS == 140.0, "hit window is 140 ms")
	_check(Rules.judge_delta(0.0) == "perfect", "zero delta is perfect")
	_check(Rules.judge_delta(-45.0) == "perfect", "perfect negative boundary")
	_check(Rules.judge_delta(45.0) == "perfect", "perfect positive boundary")
	_check(Rules.judge_delta(45.01) == "good", "just outside perfect is good")
	_check(Rules.judge_delta(-90.0) == "good", "good negative boundary")
	_check(Rules.judge_delta(90.0) == "good", "good positive boundary")
	_check(Rules.judge_delta(90.01) == "hit", "just outside good is hit")
	_check(Rules.judge_delta(-140.0) == "hit", "hit negative boundary")
	_check(Rules.judge_delta(140.0) == "hit", "hit positive boundary")
	_check(Rules.judge_delta(140.01) == "miss", "outside hit is miss")
	_check(Rules.score_for_grade("perfect") == 1000, "perfect score")
	_check(Rules.score_for_grade("good") == 700, "good score")
	_check(Rules.score_for_grade("hit") == 400, "hit score")
	_check(Rules.score_for_grade("miss") == 0, "miss score")
	_check(Rules.rank_for_accuracy(98.0) == "S+", "S+ rank boundary")
	_check(Rules.rank_for_accuracy(95.0) == "S", "S rank boundary")
	_check(Rules.rank_for_accuracy(90.0) == "A", "A rank boundary")
	_check(Rules.rank_for_accuracy(80.0) == "B", "B rank boundary")
	_check(Rules.rank_for_accuracy(69.99) == "D", "D rank")


func _test_input_map() -> void:
	var expected_keys := [KEY_D, KEY_F, KEY_J, KEY_K]
	var seen_keys: Dictionary = {}
	for lane in Rules.LANE_COUNT:
		var action: String = Rules.LANE_ACTIONS[lane]
		_check(InputMap.has_action(action), "InputMap has action %s" % action)
		if not InputMap.has_action(action):
			continue
		var events := InputMap.action_get_events(action)
		_check(events.size() >= 1, "%s has a key binding" % action)
		if events.is_empty():
			continue
		var binding := events[0] as InputEventKey
		_check(binding != null, "%s uses InputEventKey" % action)
		if binding == null:
			continue
		_check(binding.physical_keycode == expected_keys[lane], "%s uses physical key %s" % [action, Rules.LANE_KEYS[lane]])
		_check(not seen_keys.has(binding.physical_keycode), "%s physical key is unique" % action)
		seen_keys[binding.physical_keycode] = true
		var synthetic := InputEventKey.new()
		synthetic.physical_keycode = expected_keys[lane]
		synthetic.pressed = true
		_check(synthetic.is_action_pressed(action), "%s action matches its physical key event" % action)


func _test_chart_loader() -> void:
	var result: Dictionary = Loader.load_file("res://assets/charts/prototype.json")
	_check(bool(result["ok"]), "v2 prototype chart loads: %s" % result["error"])
	if bool(result["ok"]):
		var chart: Dictionary = result["chart"]
		var stats: Dictionary = chart["stats"]
		_check(int(stats["note_count"]) == 25, "easy prototype chart has 25 notes")
		_check(int(stats["chord_count"]) == 5, "easy prototype chart has 5 chords")
		_check(int(stats["max_chord_size"]) == 2, "prototype chord size is two")
		_check(int(stats["pass_count"]) == 4, "prototype chart has 4 slow scan passes")
		_check(String(chart["format"]) == "4k_active_scan", "chart identifies 4K Active Scan")

	var legacy := _raw_chart([{"id": "a", "time_sec": 0.5, "lane": 0, "type": "tap"}])
	legacy["version"] = 1
	var legacy_result := Loader.validate(legacy)
	_check(not bool(legacy_result["ok"]) and String(legacy_result["error"]).contains("Legacy v1"), "legacy v1 chart is rejected explicitly")

	var invalid_lane := _raw_chart([{"id": "a", "time_sec": 0.5, "lane": 4, "type": "tap"}])
	_check(not bool(Loader.validate(invalid_lane)["ok"]), "reject invalid lane")

	var reserved_hold := _raw_chart([{"id": "a", "time_sec": 0.5, "lane": 0, "type": "tap", "duration_sec": 0.25}])
	_check(not bool(Loader.validate(reserved_hold)["ok"]), "reject active hold duration in tap-only iteration")

	var unsupported_type := _raw_chart([{"id": "a", "time_sec": 0.5, "lane": 0, "type": "hold"}])
	_check(not bool(Loader.validate(unsupported_type)["ok"]), "reject unsupported note type")

	var duplicate_lane_time := _raw_chart([
		{"id": "a", "time_sec": 0.5, "lane": 0, "type": "tap"},
		{"id": "b", "time_sec": 0.5, "lane": 0, "type": "tap"},
	])
	_check(not bool(Loader.validate(duplicate_lane_time)["ok"]), "reject duplicate same-lane timestamp")

	var unsorted := _raw_chart([
		{"id": "late", "time_sec": 1.0, "lane": 2, "type": "tap"},
		{"id": "early", "time_sec": 0.5, "lane": 1, "type": "tap"},
	])
	var sorted_result := Loader.validate(unsorted)
	_check(bool(sorted_result["ok"]), "loader accepts unsorted input")
	if bool(sorted_result["ok"]):
		var sorted_notes: Array = sorted_result["chart"]["notes"]
		_check(float(sorted_notes[0]["time_sec"]) == 0.5, "loader sorts notes by time")


func _test_scan_timeline() -> void:
	var loaded: Dictionary = Loader.load_file("res://assets/charts/prototype.json")
	var chart: Dictionary = loaded["chart"]
	var timeline: RefCounted = Timeline.new(chart)
	_check(timeline.pass_index_for_time(0.0) == 0, "time zero belongs to first pass")
	_check(timeline.pass_index_for_time(3.999) == 0, "before boundary belongs to previous pass")
	_check(timeline.pass_index_for_time(4.0) == 1, "exact boundary belongs to next pass")
	_check(timeline.pass_index_for_time(7.999) == 1, "inside second pass belongs to second pass")
	_check(timeline.pass_index_for_time(8.0) == 2, "second boundary belongs to third pass")
	_check(timeline.is_downward(0) and not timeline.is_downward(1), "passes alternate down and up")
	_check(is_equal_approx(timeline.line_y(0.0, 100.0, 900.0), 100.0), "first pass starts at top")
	_check(is_equal_approx(timeline.line_y(2.0, 100.0, 900.0), 500.0), "even pass midpoint is center")
	_check(is_equal_approx(timeline.line_y(4.0, 100.0, 900.0), 900.0), "boundary line is continuous at bottom")
	_check(is_equal_approx(timeline.line_y(5.0, 100.0, 900.0), 700.0), "odd pass travels upward")
	_check(is_equal_approx(timeline.line_y(8.0, 100.0, 900.0), 100.0), "boundary line is continuous at top")
	var boundary_note := {"time_sec": 4.0, "lane": 1}
	_check(timeline.pass_index_for_note(boundary_note) == 1, "boundary note is assigned to next pass")
	_check(is_equal_approx(timeline.note_y(boundary_note, 100.0, 900.0), 900.0), "boundary note uses same line function")


func _test_single_tap_windows() -> void:
	var note := {"id": "a", "time_sec": 1.0, "lane": 1, "type": "tap"}
	var perfect_session: RefCounted = SessionScript.new(_raw_chart([note]))
	var result: Dictionary = perfect_session.press_lane(1, 1.0)
	_check(bool(result["judged"]) and String(result["grade"]) == "perfect", "single tap perfect")
	_check(perfect_session.score == 1000 and perfect_session.combo == 1 and perfect_session.finished, "single tap completes score/combo/chart")

	var good_session: RefCounted = SessionScript.new(_raw_chart([note]))
	good_session.press_lane(1, 1.046)
	_check(good_session.good_count == 1 and good_session.score == 700, "late good judgment")

	var hit_session: RefCounted = SessionScript.new(_raw_chart([note]))
	hit_session.press_lane(1, 0.87)
	_check(hit_session.hit_count == 1 and hit_session.score == 400, "early hit judgment")

	var early_ignored: RefCounted = SessionScript.new(_raw_chart([note]))
	var early_result: Dictionary = early_ignored.press_lane(1, 0.859)
	_check(not bool(early_result["judged"]) and early_ignored.judged_notes == 0, "press outside window is ignored")
	_check(not early_ignored.finished, "early ignored press does not consume note")
	early_ignored.press_lane(1, 1.0)
	_check(early_ignored.perfect_count == 1 and early_ignored.finished, "note can still be judged after ignored press")

	var duplicate_session: RefCounted = SessionScript.new(_raw_chart([note]))
	duplicate_session.press_lane(1, 1.0)
	var duplicate_result: Dictionary = duplicate_session.press_lane(1, 1.002)
	_check(not bool(duplicate_result["judged"]) and duplicate_session.judged_notes == 1, "same note cannot be judged twice")

	var miss_session: RefCounted = SessionScript.new(_raw_chart([note]))
	miss_session.advance(1.141)
	miss_session.advance(1.5)
	miss_session.advance(2.0)
	_check(miss_session.miss_count == 1 and miss_session.judged_notes == 1, "miss is recorded exactly once")
	_check(miss_session.finished and miss_session.accuracy() == 0.0, "single miss finishes chart with zero accuracy")


func _test_chords() -> void:
	var chord_notes := [
		{"id": "left", "time_sec": 1.0, "lane": 1, "type": "tap"},
		{"id": "right", "time_sec": 1.0, "lane": 2, "type": "tap"},
	]
	var full_chord: RefCounted = SessionScript.new(_raw_chart(chord_notes))
	var first: Dictionary = full_chord.press_lane(1, 1.0)
	_check(bool(first["judged"]) and full_chord.judged_notes == 1, "first chord note is judged independently")
	_check(not full_chord.finished and full_chord.perfect_count == 1, "partial chord stays pending")
	var second: Dictionary = full_chord.press_lane(2, 1.005)
	_check(bool(second["judged"]) and full_chord.perfect_count == 2 and full_chord.combo == 2, "second chord note completes chord")
	_check(full_chord.finished and full_chord.score == 2000, "full chord score and completion")

	var partial_chord: RefCounted = SessionScript.new(_raw_chart(chord_notes))
	partial_chord.press_lane(1, 1.0)
	partial_chord.advance(1.142)
	_check(partial_chord.perfect_count == 1 and partial_chord.miss_count == 1, "partial chord yields one hit and one miss")
	_check(partial_chord.combo == 0 and partial_chord.judged_notes == 2, "partial chord resets combo honestly")
	partial_chord.advance(2.0)
	_check(partial_chord.miss_count == 1, "remaining chord note is not missed twice")

	var wrong_lane: RefCounted = SessionScript.new(_raw_chart(chord_notes))
	var ignored: Dictionary = wrong_lane.press_lane(0, 1.0)
	_check(not bool(ignored["judged"]) and wrong_lane.judged_notes == 0, "wrong lane does not consume chord")


func _test_boundary_and_restart() -> void:
	var boundary_note := {"id": "boundary", "time_sec": 2.0, "lane": 2, "type": "tap"}
	var session: RefCounted = SessionScript.new(_raw_chart([boundary_note]))
	var too_early: Dictionary = session.press_lane(2, 1.859)
	_check(not bool(too_early["judged"]) and session.judged_notes == 0, "boundary note is not consumed outside its window")
	var hit: Dictionary = session.press_lane(2, 2.0)
	_check(bool(hit["judged"]) and session.perfect_count == 1 and session.judged_notes == 1, "boundary note is judged exactly once")
	_check(int(session.notes[0]["pass_index"]) == 1, "boundary note uses next pass")
	var restarted: RefCounted = SessionScript.new(_raw_chart([boundary_note]))
	_check(restarted.judged_notes == 0 and restarted.score == 0 and not restarted.finished, "new session restarts cleanly")


func _test_fps_independence() -> void:
	var notes := [
		{"id": "a", "time_sec": 0.5, "lane": 0, "type": "tap"},
		{"id": "b", "time_sec": 1.0, "lane": 1, "type": "tap"},
	]
	var low_fps: RefCounted = SessionScript.new(_raw_chart(notes))
	var high_fps: RefCounted = SessionScript.new(_raw_chart(notes))
	for session: RefCounted in [low_fps, high_fps]:
		session.advance(0.5)
		session.press_lane(0, 0.5)
	var low_step := 1.0 / 30.0
	var high_step := 1.0 / 144.0
	var low_time := 0.5
	while low_time < 1.5:
		low_time += low_step
		low_fps.advance(low_time)
	var high_time := 0.5
	while high_time < 1.5:
		high_time += high_step
		high_fps.advance(high_time)
	_check(low_fps.perfect_count == 1 and low_fps.miss_count == 1, "30 FPS simulation resolves hit and miss")
	_check(high_fps.perfect_count == 1 and high_fps.miss_count == 1, "144 FPS simulation resolves hit and miss")
	_check(low_fps.score == high_fps.score and is_equal_approx(low_fps.accuracy(), high_fps.accuracy()), "judgment does not depend on FPS")

	var mixed: RefCounted = SessionScript.new(_raw_chart([
		{"id": "p", "time_sec": 0.5, "lane": 0, "type": "tap"},
		{"id": "g", "time_sec": 1.0, "lane": 1, "type": "tap"},
		{"id": "h", "time_sec": 1.5, "lane": 2, "type": "tap"},
		{"id": "m", "time_sec": 2.0, "lane": 3, "type": "tap"},
	]))
	mixed.press_lane(0, 0.5)
	mixed.press_lane(1, 1.05)
	mixed.press_lane(2, 1.63)
	mixed.advance(2.142)
	_check(mixed.perfect_count == 1 and mixed.good_count == 1 and mixed.hit_count == 1 and mixed.miss_count == 1, "mixed judgments counted")
	_check(is_equal_approx(mixed.accuracy(), 52.5), "accuracy includes perfect, good, hit and miss")
	_check(mixed.max_combo == 3, "max combo preserves best streak")


func _raw_chart(notes: Array) -> Dictionary:
	var normalized: Array[Dictionary] = []
	for index in notes.size():
		var input: Dictionary = notes[index]
		var note := {
			"id": String(input.get("id", "n%d" % index)),
			"time_sec": float(input["time_sec"]),
			"lane": int(input["lane"]),
			"type": String(input.get("type", "tap")),
			"duration_sec": float(input.get("duration_sec", 0.0)),
		}
		normalized.append(note)
	return {
		"version": 2,
		"format": "4k_active_scan",
		"title": "Test Chart",
		"artist": "Tests",
		"audio": "res://assets/audio/placeholder/click_120bpm.wav",
		"duration_sec": 2.5,
		"scan": {
			"bpm": 120.0,
			"beat_zero_sec": 0.0,
			"beats_per_pass": 4.0,
			"offset_ms": 0.0,
			"passes": [
				{"start_sec": 0.0, "end_sec": 2.0, "kind": "scan"},
				{"start_sec": 2.0, "end_sec": 2.5, "kind": "scan"},
			],
		},
		"notes": normalized,
	}
