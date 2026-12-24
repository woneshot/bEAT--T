extends SceneTree

const Rules = preload("res://scripts/gameplay/game_rules.gd")
const Settings = preload("res://scripts/gameplay/game_settings.gd")
const Loader = preload("res://scripts/gameplay/chart_loader.gd")
const Timeline = preload("res://scripts/gameplay/scan_timeline.gd")
const SessionScript = preload("res://scripts/gameplay/game_session.gd")
const Analyzer = preload("res://scripts/audio/audio_analyzer.gd")
const Generator = preload("res://scripts/gameplay/beatmap_generator.gd")
const Pipeline = preload("res://scripts/audio/track_pipeline.gd")
const Library = preload("res://scripts/audio/track_library.gd")
const ArtistOrders = preload("res://scripts/apps/artist_orders.gd")
const Profile = preload("res://scripts/system/profile.gd")

var _passed := 0
var _failed := 0
var _fixture_charts: Dictionary = {}
var _regular_analysis: Dictionary = {}
var _real_analysis: Dictionary = {}
var _real_chart: Dictionary = {}


func _initialize() -> void:
	_test_rules()
	_test_input_map()
	_test_chart_loader()
	_test_scan_timeline()
	_test_chain_layout()
	_test_single_tap_windows()
	_test_chords()
	_test_holds()
	_test_preheld_notes()
	_test_rolls()
	_test_transfer()
	_test_boundary_and_restart()
	_test_fps_independence()
	_test_audio_formats()
	_test_track_library()
	_test_slot_bindings()
	_test_tempo_harmonic_accuracy()
	_test_generator_contrast()
	_test_generator_constraints()
	_test_generator_determinism()
	_test_generator_overrides()
	_test_real_track_pipeline()
	_test_generator_rhythm()
	_test_hand_phrases()
	_test_attack_alignment()
	_test_generator_difficulty_speed()
	_test_generator_pattern_density()
	_test_intro_guard()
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
	_check(Rules.PERFECT_WINDOW_MS == 98.0, "perfect window is 98 ms")
	_check(Rules.GOOD_WINDOW_MS == 126.0, "good window is 126 ms")
	_check(Rules.HIT_WINDOW_MS == 140.0, "hit window is 140 ms")
	_check(Rules.judge_delta(0.0) == "perfect", "zero delta is perfect")
	_check(Rules.judge_delta(-98.0) == "perfect", "perfect negative boundary")
	_check(Rules.judge_delta(98.0) == "perfect", "perfect positive boundary")
	_check(Rules.judge_delta(98.01) == "good", "just outside perfect is good")
	_check(Rules.judge_delta(-126.0) == "good", "good negative boundary")
	_check(Rules.judge_delta(126.0) == "good", "good positive boundary")
	_check(Rules.judge_delta(126.01) == "hit", "just outside good is hit")
	_check(Rules.judge_delta(-140.0) == "hit", "hit negative boundary")
	_check(Rules.judge_delta(140.0) == "hit", "hit positive boundary")
	_check(Rules.judge_delta(140.01) == "miss", "outside hit is miss")
	_check(Rules.HOLD_RELEASE_PERFECT_WINDOW_MS == 110.0, "hold release perfect window is 110 ms")
	_check(Rules.HOLD_RELEASE_GOOD_WINDOW_MS == 190.0, "hold release good window is 190 ms")
	_check(Rules.HOLD_RELEASE_HIT_WINDOW_MS == 280.0, "hold release hit window is 280 ms")
	_check(Rules.judge_hold_release_delta(-110.0) == "perfect", "hold release perfect boundary")
	_check(Rules.judge_hold_release_delta(110.01) == "good", "hold release outside perfect is good")
	_check(Rules.judge_hold_release_delta(-190.0) == "good", "hold release good boundary")
	_check(Rules.judge_hold_release_delta(190.01) == "hit", "hold release outside good is hit")
	_check(Rules.judge_hold_release_delta(-280.0) == "hit", "hold release hit boundary")
	_check(Rules.judge_hold_release_delta(280.01) == "miss", "hold release outside hit is miss")
	_check(Settings.NOTE_LEAD.extra == 0.90 and Settings.NOTE_LEAD.high == 1.05, "balls start growing in advance before the scan line arrives")
	_check(Settings.NOTE_START_SCALE > 0.0 and Settings.NOTE_START_SCALE < 1.0, "approaching balls start smaller than full size")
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
	var expected_keys := [KEY_F, KEY_J]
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
		_check(String(chart["format"]) == "2k_active_scan", "chart identifies 2-Key Active Scan")
		var first_note: Dictionary = (chart["notes"] as Array)[0]
		_check(float(first_note.get("x_offset", -1.0)) >= 0.0 and float(first_note.get("x_offset", 2.0)) <= 1.0, "prototype notes carry x_offset in range")

	var legacy := _raw_chart([{"id": "a", "time_sec": 0.5, "lane": 0, "type": "tap"}])
	legacy["version"] = 1
	var legacy_result := Loader.validate(legacy)
	_check(not bool(legacy_result["ok"]) and String(legacy_result["error"]).contains("Legacy v1"), "legacy v1 chart is rejected explicitly")

	var invalid_lane := _raw_chart([{"id": "a", "time_sec": 0.5, "lane": 2, "type": "tap"}])
	_check(not bool(Loader.validate(invalid_lane)["ok"]), "reject invalid lane")

	var bad_x_offset := _raw_chart([{"id": "a", "time_sec": 0.5, "lane": 0, "type": "tap", "x_offset": 1.2}])
	_check(not bool(Loader.validate(bad_x_offset)["ok"]), "reject x_offset outside 0..1")

	var tap_with_duration := _raw_chart([{"id": "a", "time_sec": 0.5, "lane": 0, "type": "tap", "duration_sec": 0.25}])
	_check(not bool(Loader.validate(tap_with_duration)["ok"]), "reject hold duration on tap note")

	var unsupported_type := _raw_chart([{"id": "a", "time_sec": 0.5, "lane": 0, "type": "flick"}])
	_check(not bool(Loader.validate(unsupported_type)["ok"]), "reject unsupported note type")

	var zero_hold := _raw_chart([{"id": "a", "time_sec": 0.5, "lane": 0, "type": "hold", "duration_sec": 0.0}])
	_check(not bool(Loader.validate(zero_hold)["ok"]), "reject zero-duration hold")

	var valid_hold := _raw_chart([{"id": "a", "time_sec": 0.5, "lane": 1, "type": "hold", "duration_sec": 0.8}])
	var valid_hold_result := Loader.validate(valid_hold)
	_check(bool(valid_hold_result["ok"]), "accept valid hold note")
	if bool(valid_hold_result["ok"]):
		_check(int(valid_hold_result["chart"]["stats"]["hold_count"]) == 1, "loader counts hold notes")
		_check(int(valid_hold_result["chart"]["stats"]["tap_count"]) == 0, "hold is not counted as a tap")

	var too_long_hold := _raw_chart([{"id": "a", "time_sec": 2.0, "lane": 0, "type": "hold", "duration_sec": 1.0}])
	_check(not bool(Loader.validate(too_long_hold)["ok"]), "reject hold extending past track end")

	var duplicate_lane_time := _raw_chart([
		{"id": "a", "time_sec": 0.5, "lane": 0, "type": "tap"},
		{"id": "b", "time_sec": 0.5, "lane": 0, "type": "tap"},
	])
	_check(not bool(Loader.validate(duplicate_lane_time)["ok"]), "reject duplicate same-lane timestamp")

	var unsorted := _raw_chart([
		{"id": "late", "time_sec": 1.0, "lane": 1, "type": "tap"},
		{"id": "early", "time_sec": 0.5, "lane": 0, "type": "tap"},
	])
	var sorted_result := Loader.validate(unsorted)
	_check(bool(sorted_result["ok"]), "loader accepts unsorted input")
	if bool(sorted_result["ok"]):
		var sorted_notes: Array = sorted_result["chart"]["notes"]
		_check(float(sorted_notes[0]["time_sec"]) == 0.5, "loader sorts notes by time")


func _test_chain_layout() -> void:
	var layout := preload("res://scripts/gameplay/chain_layout.gd")
	var passes := []
	var notes := []
	for i in 8:
		passes.append({"start_sec": float(i), "end_sec": float(i + 1)})
		for j in 8:
			notes.append({"type": "tap", "time_sec": i + j * 0.125, "lane": j % 2, "pass_index": i})
	var shapes := layout.plan(notes, ScanTimeline.new(passes))
	_check(shapes.values() == layout.SHAPES, "dense two-hand passes cycle all four shapes")
	_check(notes[0].chain_width != notes[2].chain_width and not notes[8].has("chain_width"), "curves move notes and leave a clear pass")
	_check(notes[2].time_sec == 0.25 and notes[2].lane == 0, "layout preserves timing and hands")
	var split := []
	for i in 6:
		split.append({"type": "tap", "time_sec": 0.52 + i * 0.16, "lane": i % 2, "pass_index": 0 if i < 3 else 1})
	var joined := layout.plan(split, ScanTimeline.new(passes))
	_check(joined.get(0) == "heart" and split[5].has("chain_width"), "two short passes share one playable figure")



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
	var lock_chart := _raw_chart([{"id": "lock", "time_sec": 1.0, "type": "hold", "pattern": "lock", "lane": 0, "duration_sec": 1.2}])
	var locked := GameSession.new(lock_chart)
	locked.press_lane(0, 1.0, [true, false])
	locked.advance(2.21, [true, false])
	_check(locked.finished and locked.perfect_count == 1, "lock finishes automatically")
	var broken := GameSession.new(lock_chart)
	broken.press_lane(0, 1.0, [true, false])
	broken.advance(2.19, [false, false])
	_check(broken.miss_count == 1, "early unlock fails")
	var note := {"id": "a", "time_sec": 1.0, "lane": 1, "type": "tap"}
	var perfect_session: RefCounted = SessionScript.new(_raw_chart([note]))
	var result: Dictionary = perfect_session.press_lane(1, 1.0)
	_check(bool(result["judged"]) and String(result["grade"]) == "perfect", "single tap perfect")
	_check(perfect_session.score == 1000 and perfect_session.combo == 1 and perfect_session.finished, "single tap completes score/combo/chart")

	var pair_session: RefCounted = SessionScript.new(_raw_chart([
		note, {"id": "b", "time_sec": 1.145, "lane": 1, "type": "tap"},
	]))
	pair_session.press_lane(1, 1.080)
	_check(pair_session.notes[0].state == "hit" and pair_session.notes[1].state == "pending", "overlapping Perfect windows prefer the first tap")
	pair_session.press_lane(1, 1.145)
	_check(pair_session.million_score() == 1000000, "tight double can score two Perfects")

	var good_session: RefCounted = SessionScript.new(_raw_chart([note]))
	good_session.press_lane(1, 1.110)
	_check(perfect_session.million_score() == 1000000 and good_session.million_score() == 700000, "million scale reserves full score for all perfect")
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
		{"id": "left", "time_sec": 1.0, "lane": 0, "type": "tap"},
		{"id": "right", "time_sec": 1.0, "lane": 1, "type": "tap"},
	]
	var full_chord: RefCounted = SessionScript.new(_raw_chart(chord_notes))
	var first: Dictionary = full_chord.press_lane(0, 1.0)
	_check(bool(first["judged"]) and full_chord.judged_notes == 1, "first chord note is judged independently")
	_check(not full_chord.finished and full_chord.perfect_count == 1, "partial chord stays pending")
	var second: Dictionary = full_chord.press_lane(1, 1.005)
	_check(bool(second["judged"]) and full_chord.perfect_count == 2 and full_chord.combo == 2, "second chord note completes chord")
	_check(full_chord.finished and full_chord.score == 2000, "full chord score and completion")

	var partial_chord: RefCounted = SessionScript.new(_raw_chart(chord_notes))
	partial_chord.press_lane(0, 1.0)
	partial_chord.advance(1.142)
	_check(partial_chord.perfect_count == 1 and partial_chord.miss_count == 1, "partial chord yields one hit and one miss")
	_check(partial_chord.combo == 0 and partial_chord.judged_notes == 2, "partial chord resets combo honestly")
	partial_chord.advance(2.0)
	_check(partial_chord.miss_count == 1, "remaining chord note is not missed twice")

	var wrong_lane: RefCounted = SessionScript.new(_raw_chart([
		{"id": "only_left", "time_sec": 1.0, "lane": 0, "type": "tap"},
	]))
	var ignored: Dictionary = wrong_lane.press_lane(1, 1.0)
	_check(not bool(ignored["judged"]) and wrong_lane.judged_notes == 0, "wrong half does not consume note")


func _test_holds() -> void:
	var hold_note := {"id": "hold", "time_sec": 1.0, "lane": 0, "type": "hold", "duration_sec": 0.8}
	var completed: RefCounted = SessionScript.new(_raw_chart([hold_note]))
	var down0: Array = [true, false]
	var start_result: Dictionary = completed.press_lane(0, 1.0, down0)
	_check(bool(start_result["hold_started"]) and completed.judged_notes == 0, "hold head starts holding without finalizing judgment")
	_check(String(completed.notes[0]["state"]) == "holding", "hold enters holding state")
	completed.advance(1.45, down0)
	_check(not completed.finished and completed.perfect_count == 0, "held key keeps hold active")
	completed.advance(1.8, down0)
	_check(not completed.finished and String(completed.notes[0]["state"]) == "holding", "hold waits for the release at the tail")
	completed.advance(1.8, [false, false])
	_check(completed.finished and completed.perfect_count == 1 and completed.score == 1000, "perfect release at the tail earns perfect")
	_check(completed.combo == 1 and completed.judged_notes == 1, "hold counts as one combo unit")

	var early_release: RefCounted = SessionScript.new(_raw_chart([hold_note]))
	early_release.press_lane(0, 1.0, down0)
	early_release.advance(1.15, [false, false])
	_check(early_release.finished and early_release.miss_count == 1 and early_release.score == 0, "early hold release is miss")

	var perfect_early: RefCounted = SessionScript.new(_raw_chart([hold_note]))
	perfect_early.press_lane(0, 1.0, down0)
	perfect_early.advance(1.70, [false, false])
	_check(perfect_early.finished and perfect_early.perfect_count == 1 and perfect_early.score == 1000, "release 100 ms early is still perfect")

	var late_good: RefCounted = SessionScript.new(_raw_chart([hold_note]))
	late_good.press_lane(0, 1.0, down0)
	late_good.advance(1.65, [false, false])
	_check(late_good.finished and late_good.good_count == 1 and late_good.score == 700, "release 150 ms early is good")

	var late_hit: RefCounted = SessionScript.new(_raw_chart([hold_note]))
	late_hit.press_lane(0, 1.0, down0)
	late_hit.advance(1.57, [false, false])
	_check(late_hit.finished and late_hit.hit_count == 1 and late_hit.score == 400, "release 230 ms early is hit")

	var release_after_tail: RefCounted = SessionScript.new(_raw_chart([hold_note]))
	release_after_tail.press_lane(0, 1.0, down0)
	release_after_tail.advance(1.89, down0)
	_check(not release_after_tail.finished, "holding a little past the tail is allowed within the hit window")
	release_after_tail.advance(1.89, [false, false])
	_check(release_after_tail.finished and release_after_tail.perfect_count == 1 and release_after_tail.score == 1000, "release 90 ms late is still perfect")

	var late_good_after_tail: RefCounted = SessionScript.new(_raw_chart([hold_note]))
	late_good_after_tail.press_lane(0, 1.0, down0)
	late_good_after_tail.advance(1.95, [false, false])
	_check(late_good_after_tail.finished and late_good_after_tail.good_count == 1 and late_good_after_tail.score == 700, "release 150 ms late is good")

	var held_through: RefCounted = SessionScript.new(_raw_chart([hold_note]))
	held_through.press_lane(0, 1.0, down0)
	held_through.advance(2.12, down0)
	_check(held_through.finished and held_through.good_count == 1 and held_through.score == 700, "holding past the release window caps at good")

	var weak_head: RefCounted = SessionScript.new(_raw_chart([hold_note]))
	weak_head.press_lane(0, 1.13, down0)
	weak_head.advance(1.8, down0)
	weak_head.advance(1.8, [false, false])
	_check(weak_head.finished and weak_head.hit_count == 1 and weak_head.score == 400, "hold grade is the worse of head and release")

	var head_miss: RefCounted = SessionScript.new(_raw_chart([hold_note]))
	head_miss.advance(1.141)
	_check(head_miss.finished and head_miss.miss_count == 1, "unpressed hold head becomes one miss")

	var mixed_notes := [
		{"id": "hold", "time_sec": 1.0, "lane": 1, "type": "hold", "duration_sec": 0.8},
		{"id": "tap", "time_sec": 1.3, "lane": 0, "type": "tap"},
	]
	var mixed: RefCounted = SessionScript.new(_raw_chart(mixed_notes))
	var hold_down: Array = [false, true]
	mixed.press_lane(1, 1.0, hold_down)
	mixed.advance(1.3, hold_down)
	var tap_result: Dictionary = mixed.press_lane(0, 1.3, [true, true])
	_check(bool(tap_result["judged"]) and mixed.perfect_count == 1, "tap in another lane works while hold is active")
	mixed.advance(1.8, hold_down)
	mixed.advance(1.8, [false, false])
	_check(mixed.finished and mixed.perfect_count == 2 and mixed.score == 2000, "hold completes alongside independent tap")


func _test_preheld_notes() -> void:
	var hold := {"id": "h", "type": "hold", "lane": 0, "time_sec": 1.0, "duration_sec": 0.8}
	var tap := {"id": "t", "type": "tap", "lane": 1, "time_sec": 1.0}
	var down := [true, false]
	var up := [false, false]
	for early in [0.1, 0.87, 0.99]:
		var session: RefCounted = SessionScript.new(_raw_chart([hold]))
		var press: Dictionary = session.press_lane(0, early, down)
		_check(not press.judged and session.last_judgment().is_empty(), "early press waits for crossing")
		session.advance(1.18, down)
		_check(session.notes[0].state == "holding" and session.notes[0].head_grade == "perfect",
			"held head survives a frame spanning the late window")
		_check(session.last_judgment().time_sec == 1.0 and session.judged_notes == 0,
			"preheld head is provisional at chart time")
		session.advance(1.8, up)
		_check(session.perfect_count == 1 and session.score == 1000 and session.combo == 1,
			"one release scores exactly once")

	var canceled: RefCounted = SessionScript.new(_raw_chart([hold]))
	canceled.press_lane(0, 0.93, down)
	canceled.advance(0.99, up)
	_check(canceled.notes[0].state == "pending", "letting go before crossing cancels preparation")
	canceled.advance(1.11, down)
	canceled.press_lane(0, 1.11, down)
	canceled.advance(1.8, up)
	_check(canceled.good_count == 1, "new late press retains its actual head grade")

	var unrelated: RefCounted = SessionScript.new(_raw_chart([hold, tap]))
	unrelated.advance(0.5, [false, true])
	unrelated.advance(1.16, [false, true])
	_check(unrelated.miss_count == 2, "preholding the wrong key cannot play a tap or the other hold")

	var mixed: RefCounted = SessionScript.new(_raw_chart([hold, tap]))
	mixed.advance(0.5, down)
	mixed.press_lane(1, 1.0, [true, true])
	mixed.advance(1.8, up)
	_check(mixed.perfect_count == 2, "a preheld head can coincide with a fresh opposite tap")

	var broken: RefCounted = SessionScript.new(_raw_chart([hold]))
	broken.advance(0.45, down)
	broken.advance(1.20, up)
	_check(broken.miss_count == 1, "release after crossing but before the tail still breaks the hold")

	var target := {"id": "j", "type": "hold", "lane": 1, "time_sec": 1.8, "duration_sec": 0.7}
	var transfer: RefCounted = SessionScript.new(_raw_chart([hold, target]))
	transfer.advance(0.3, down)
	transfer.advance(1.5, [true, true])
	transfer.advance(1.8, [false, true])
	_check(transfer.perfect_count == 1 and transfer.notes[1].state == "holding",
		"preheld transfer target starts when the first key releases")
	transfer.advance(2.5, up)
	_check(transfer.perfect_count == 2, "both tails must be released separately")


func _test_rolls() -> void:
	var roll_notes := [
		{"id": "r1", "time_sec": 1.0, "lane": 0, "type": "tap", "pattern": "roll"},
		{"id": "r2", "time_sec": 1.125, "lane": 1, "type": "tap", "pattern": "roll"},
		{"id": "r3", "time_sec": 1.25, "lane": 0, "type": "tap", "pattern": "roll"},
		{"id": "r4", "time_sec": 1.375, "lane": 1, "type": "tap", "pattern": "roll"},
	]
	var completed: RefCounted = SessionScript.new(_raw_chart(roll_notes))
	_check(String(completed.roll_input_mode) == "hold_both", "roll defaults to two-hand hold mode")
	_check(completed.roll_chains.size() == 1, "roll series is grouped into one charge chain")
	var first_press: Dictionary = completed.press_lane(0, 1.0, [true, false])
	_check(
		bool(first_press.get("roll_pending", false)) and completed.judged_notes == 0,
		"first roll key waits for the partner key"
	)
	var started: Dictionary = completed.press_lane(1, 1.01, [true, true])
	_check(
		bool(started.get("roll_started", false)) and completed.perfect_count == 1,
		"pressing F + J together starts the roll chain"
	)
	_check(
		bool(completed.is_note_queued_roll(completed.notes[1]))
		and not bool(completed.is_note_queued_roll(completed.notes[0])),
		"actively swept roll nodes stay out of the NEXT queue"
	)
	completed.advance(1.13, [true, true])
	completed.advance(1.26, [true, true])
	completed.advance(1.39, [true, true])
	_check(not completed.finished, "dual hold waits for two releases")
	completed.advance(1.39, [true, false])
	_check(not completed.finished, "one release does not finish dual hold")
	completed.advance(1.41, [false, false])
	_check(
		completed.finished and completed.perfect_count == 4 and completed.combo == 4 and completed.score == 4000,
		"two on-time releases complete the dual hold"
	)

	var armed := GameSession.new(_raw_chart(roll_notes))
	armed.advance(0.7, [true, true])
	armed.advance(1.01, [true, true])
	_check(armed.perfect_count == 1, "both keys held before a dual head arm at crossing")
	armed.advance(1.375, [false, false])
	_check(armed.million_score() == 1000000, "preheld chord still needs timed release")
	var uneven := GameSession.new(_raw_chart(roll_notes))
	uneven.press_lane(0, 1.0, [true, false])
	uneven.press_lane(1, 1.0, [true, true])
	uneven.advance(1.375, [false, true])
	uneven.advance(1.525, [false, false])
	_check(uneven.finished and uneven.good_count == 1, "worse of both releases determines final grade")
	var late := GameSession.new(_raw_chart(roll_notes))
	late.press_lane(0, 1.0, [true, false])
	late.press_lane(1, 1.0, [true, true])
	late.advance(1.8, [true, true])
	_check(late.finished and late.good_count == 1, "dual hold cannot auto-perfect")

	var early_release: RefCounted = SessionScript.new(_raw_chart(roll_notes))
	early_release.press_lane(0, 1.0, [true, false])
	early_release.press_lane(1, 1.0, [true, true])
	early_release.advance(1.13, [true, true])
	early_release.advance(1.14, [true, false])
	_check(
		early_release.perfect_count == 2 and early_release.miss_count == 2 and early_release.finished,
		"releasing either key early misses the remaining roll nodes"
	)

	var single_key: RefCounted = SessionScript.new(_raw_chart(roll_notes))
	single_key.press_lane(0, 1.0, [true, false])
	single_key.advance(1.20, [true, false])
	_check(
		single_key.perfect_count == 0 and String(single_key.notes[0]["state"]) == "miss",
		"holding only one key cannot clear a roll chain"
	)
	var canceled_wait: RefCounted = SessionScript.new(_raw_chart(roll_notes))
	canceled_wait.press_lane(0, 1.0, [true, false])
	canceled_wait.advance(1.02, [false, false])
	canceled_wait.press_lane(1, 1.03, [false, true])
	_check(canceled_wait.judged_notes == 0, "releasing the first key cancels a half-pressed roll head")

	var legacy_chart := _raw_chart(roll_notes)
	legacy_chart["generation"] = {"options": {"roll_input_mode": "alternate"}}
	var legacy: RefCounted = SessionScript.new(legacy_chart)
	_check(String(legacy.roll_input_mode) == "alternate" and legacy.roll_chains.is_empty(), "legacy alternate roll mode stays available")
	legacy.press_lane(0, 1.0, [true, false])
	legacy.press_lane(1, 1.125, [false, true])
	legacy.press_lane(0, 1.25, [true, false])
	legacy.press_lane(1, 1.375, [false, true])
	_check(legacy.perfect_count == 4 and legacy.finished, "alternate roll mode judges individual F-J-F-J taps")


func _test_transfer() -> void:
	var transfer_notes := [
		{"id": "a", "time_sec": 1.0, "lane": 0, "type": "hold", "duration_sec": 0.8},
		{"id": "b", "time_sec": 1.8, "lane": 1, "type": "hold", "duration_sec": 0.8},
	]
	var session: RefCounted = SessionScript.new(_raw_chart(transfer_notes))
	var start: Dictionary = session.press_lane(0, 1.0, [true, false])
	_check(bool(start["hold_started"]) and String(session.notes[0]["state"]) == "holding", "transfer: first hold starts on one hand")
	session.advance(1.79, [true, false])
	var both_down: Array = [true, true]
	session.advance(1.8, both_down)
	var second: Dictionary = session.press_lane(1, 1.8, both_down)
	_check(bool(second["hold_started"]) and String(session.notes[1]["state"]) == "holding", "transfer: other hand starts the next hold at the tail")
	session.advance(1.8, [false, true])
	_check(String(session.notes[0]["state"]) == "hit" and session.perfect_count == 1, "transfer: releasing the first hand at the tail is graded perfect")
	_check(String(session.notes[1]["state"]) == "holding" and session.judged_notes == 1, "transfer: second hold keeps running")
	session.advance(2.6, [false, true])
	session.advance(2.6, [false, false])
	_check(session.finished and session.perfect_count == 2 and session.combo == 2 and session.score == 2000, "transfer: both holds complete as perfect")


func _test_boundary_and_restart() -> void:
	var boundary_note := {"id": "boundary", "time_sec": 2.0, "lane": 1, "type": "tap"}
	var session: RefCounted = SessionScript.new(_raw_chart([boundary_note]))
	var too_early: Dictionary = session.press_lane(1, 1.859)
	_check(not bool(too_early["judged"]) and session.judged_notes == 0, "boundary note is not consumed outside its window")
	var hit: Dictionary = session.press_lane(1, 2.0)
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
		{"id": "h", "time_sec": 1.5, "lane": 0, "type": "tap"},
		{"id": "m", "time_sec": 2.0, "lane": 1, "type": "tap"},
	]))
	mixed.press_lane(0, 0.5)
	mixed.press_lane(1, 1.11)
	mixed.press_lane(0, 1.63)
	mixed.advance(2.142)
	_check(mixed.perfect_count == 1 and mixed.good_count == 1 and mixed.hit_count == 1 and mixed.miss_count == 1, "mixed judgments counted")
	_check(is_equal_approx(mixed.accuracy(), 52.5), "accuracy includes perfect, good, hit and miss")
	_check(mixed.max_combo == 3, "max combo preserves best streak")


func _test_track_library() -> void:
	_check(Library.local_dir == Library.LOCAL_DIR, "track library tests start with default local_dir")
	var bundled := Library.load_bundled_tracks()
	_check(bundled.size() == 5, "bundled music library contains five tracks")
	var genres := {}
	var metadata_ok := true
	for entry_v: Variant in bundled:
		var entry: Dictionary = entry_v
		var path := String(entry.get("path", ""))
		if not FileAccess.file_exists(path):
			metadata_ok = false
		genres[String(entry.get("genre", "")).to_lower()] = true
		if String(entry.get("license", "")) != "CC BY 4.0":
			metadata_ok = false
		if not String(entry.get("source_url", "")).begins_with("https://incompetech.com/"):
			metadata_ok = false
	_check(genres.size() == 5, "bundled library covers five distinct genres")
	_check(metadata_ok, "bundled tracks exist and carry license and source metadata")
	var locals := Library.local_files()
	var menu_tracks := Library.build_menu_tracks()
	_check(menu_tracks.size() == locals.size(), "active menu includes only local tracks")
	var local_only := true
	for entry_v: Variant in menu_tracks:
		var entry: Dictionary = entry_v
		var path := String(entry.get("path", ""))
		if not path.begins_with("res://assets/audio/local/") or path.contains("/validation/"):
			local_only = false
		if String(entry.get("title", "")).is_empty() or String(entry.get("artist", "")).is_empty():
			local_only = false
		if String(entry.get("license", "")) != Library.LOCAL_LICENSE:
			local_only = false
	_check(local_only, "local menu tracks carry license metadata and never use bundled audio")
	for path in locals:
		_check(Library.index_of_path(menu_tracks, path) >= 0, "local track appears in menu")
	_check(Library.local_files() == locals, "local track order is deterministic")
	if FileAccess.file_exists(Settings.LOCAL_SNAKE_EYES_AUDIO):
		_check(
			Library.index_of_path(menu_tracks, Settings.LOCAL_SNAKE_EYES_AUDIO) == 0,
			"Snake Eyes is the preferred local track"
		)
	if not locals.is_empty():
		var first_path := String(menu_tracks[0].get("path", ""))
		_check(
			String(Library.metadata_for_path(menu_tracks, first_path).get("path", "")) == first_path,
			"track metadata resolves by resource path"
		)
	var original_dir: String = Library.local_dir
	Library.local_dir = "res://assets/audio/local/__missing_local_test__/"
	_check(
		Library.local_files().is_empty() and Library.build_menu_tracks().is_empty(),
		"missing local directory has no bundled fallback"
	)
	var empty_orders := ArtistOrders.new(Profile.new("user://test_empty_orders_%d.cfg" % OS.get_process_id()))
	_check(
		empty_orders.projects.is_empty() and empty_orders.letters().is_empty(),
		"missing local tracks create no phantom orders"
	)
	Library.local_dir = original_dir
	_check(Library.local_dir == Library.LOCAL_DIR, "track library tests restore default local_dir")


func _test_slot_bindings() -> void:
	var original_dir: String = Library.local_dir
	var token := "%d_%d" % [OS.get_process_id(), Time.get_ticks_usec()]
	var temp_dir := "user://test_order_slots_%s" % token
	var profile_path := "user://test_order_slots_%s.cfg" % token
	var source := "res://assets/audio/fixtures/beat_regular.mp3"
	DirAccess.make_dir_recursive_absolute(temp_dir)
	Library.local_dir = temp_dir
	var profile := Profile.new(profile_path)
	profile.nickname = "Тест"
	profile.volume = 0
	_check(profile.save() == OK, "slot test profile saves")
	var orders0 := ArtistOrders.new(profile)
	_check(orders0.projects.is_empty() and orders0.letters().is_empty(), "zero local files create zero orders")
	_check(profile.slot_tracks.is_empty(), "zero local files keep slot map empty")
	var a_path := temp_dir.path_join("a.mp3")
	_check(DirAccess.copy_absolute(source, a_path) == OK, "copy first slot fixture")
	var orders1 := ArtistOrders.new(profile)
	var loop_id := String(profile.slot_tracks.get("loopster", ""))
	var track_a_id := String(Library.local_track(a_path).get("id", ""))
	_check(orders1.projects.size() == 1 and orders1.projects[0].id == "loopster", "one local file creates one order")
	_check(orders1.letters().size() == 1, "one local file creates one visible letter")
	_check(
		loop_id == track_a_id and not profile.slot_tracks.has("voxel_revolution"),
		"first local file binds only loopster"
	)
	var b_path := temp_dir.path_join("b.mp3")
	_check(DirAccess.copy_absolute(source, b_path) == OK, "copy second slot fixture")
	var reloaded := Profile.new(profile_path)
	_check(reloaded.read() == OK, "first slot binding persists")
	var orders2 := ArtistOrders.new(reloaded)
	var voxel_id := String(reloaded.slot_tracks.get("voxel_revolution", ""))
	var track_b_id := String(Library.local_track(b_path).get("id", ""))
	_check(orders2.projects.size() == 2, "two local files create two order slots")
	_check(String(reloaded.slot_tracks.get("loopster", "")) == loop_id, "second file keeps loopster binding")
	_check(voxel_id == track_b_id, "second local file binds voxel_revolution")
	var c_path := temp_dir.path_join("c.mp3")
	_check(DirAccess.copy_absolute(source, c_path) == OK, "copy third slot fixture")
	var reloaded3 := Profile.new(profile_path)
	_check(reloaded3.read() == OK, "second slot binding persists")
	var orders3 := ArtistOrders.new(reloaded3)
	_check(orders3.projects.size() == 2, "third local file creates no extra order")
	_check(
		String(reloaded3.slot_tracks.get("loopster", "")) == loop_id
		and String(reloaded3.slot_tracks.get("voxel_revolution", "")) == voxel_id,
		"third local file does not rebind existing slots"
	)
	var third_used := false
	for project in orders3.projects:
		if String(project.track.get("path", "")) == c_path:
			third_used = true
	_check(not third_used, "third local file stays outside bound order slots")
	DirAccess.remove_absolute(a_path)
	var missing := Profile.new(profile_path)
	_check(missing.read() == OK, "slot map survives missing bound file")
	var orders_missing := ArtistOrders.new(missing)
	_check(
		orders_missing.projects.size() == 1 and orders_missing.projects[0].id == "voxel_revolution",
		"missing bound file hides its slot without reusing another file"
	)
	_check(
		String(missing.slot_tracks.get("loopster", "")) == loop_id
		and String(missing.slot_tracks.get("voxel_revolution", "")) == voxel_id,
		"missing bound file preserves original slot IDs"
	)
	_check(orders_missing.letters().is_empty(), "locked downstream slot creates no phantom letter")
	for path in [a_path, b_path, c_path]:
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(path)
	DirAccess.remove_absolute(temp_dir)
	if FileAccess.file_exists(profile_path):
		DirAccess.remove_absolute(profile_path)
	Library.local_dir = original_dir
	_check(Library.local_dir == Library.LOCAL_DIR, "slot binding tests restore default local_dir")


func _test_audio_formats() -> void:
	var wav_path := "res://assets/audio/fixtures/beat_regular.wav"
	var mp3_path := "res://assets/audio/fixtures/beat_regular.mp3"
	var ogg_path := "res://assets/audio/fixtures/beat_regular.ogg"
	var calm_path := "res://assets/audio/fixtures/calm_sparse.wav"
	var dense_path := "res://assets/audio/fixtures/beat_dense.wav"
	var mp3_bytes := FileAccess.get_file_as_bytes(mp3_path)
	_check(Analyzer.detect_format("wrong_extension.wav", mp3_bytes) == "mp3", "MP3 is detected by bytes, not filename")
	_check(Analyzer.detect_format("anything.bin", FileAccess.get_file_as_bytes(wav_path)) == "wav", "WAV is detected by header")
	_check(Analyzer.detect_format("anything.bin", FileAccess.get_file_as_bytes(ogg_path)) == "ogg", "OGG is detected by header")

	var calm := Analyzer.analyze_file(calm_path)
	var regular := Analyzer.analyze_file(wav_path)
	var regular_mp3 := Analyzer.analyze_file(mp3_path)
	var regular_ogg := Analyzer.analyze_file(ogg_path)
	var dense := Analyzer.analyze_file(dense_path)
	_regular_analysis = regular
	_check(bool(calm["ok"]) and float(calm["bpm"]) >= 75.0 and float(calm["bpm"]) <= 85.0, "calm fixture analyzes near 80 BPM")
	_check(bool(regular["ok"]) and float(regular["bpm"]) >= 114.0 and float(regular["bpm"]) <= 126.0, "regular WAV analyzes near 120 BPM")
	_check(bool(regular_mp3["ok"]) and String(regular_mp3["format"]) == "mp3", "MP3 decodes inside Godot")
	_check(bool(regular_ogg["ok"]) and String(regular_ogg["format"]) == "ogg", "OGG decodes inside Godot")
	_check((calm["events"] as Array).size() < (regular["events"] as Array).size(), "calm audio has fewer events than regular")
	_check((regular["events"] as Array).size() < (dense["events"] as Array).size(), "dense audio has more events than regular")
	_check(bool(dense["ok"]) and float(dense["bpm"]) >= 160.0 and float(dense["bpm"]) <= 180.0, "dense fixture analyzes near 170 BPM")
	_check(
		regular.has("flux_curve")
		and (regular["flux_curve"] as PackedFloat32Array).size() == (regular["energy_curve"] as PackedFloat32Array).size()
		and (regular["kick_curve"] as PackedFloat32Array).size() == (regular["flux_curve"] as PackedFloat32Array).size(),
		"analysis returns onset curves on the feature frames"
	)
	var expected_bands := ["kick", "bass", "melody", "snare", "air"]
	_check(regular.get("bands", []) == expected_bands, "analysis exposes five ordered frequency bands")
	var five_curves_ok := true
	for analysis_v: Variant in [calm, regular, dense]:
		var analysis: Dictionary = analysis_v
		var frame_count := (analysis["flux_curve"] as PackedFloat32Array).size()
		for band_name: String in expected_bands:
			if not analysis.has(band_name + "_curve"):
				five_curves_ok = false
			elif (analysis[band_name + "_curve"] as PackedFloat32Array).size() != frame_count:
				five_curves_ok = false
	_check(five_curves_ok, "kick/bass/melody/snare/air curves align to the common feature frames")
	_check(_curve_has_signal(calm["melody_curve"]), "calm plucked fixture activates the melody band")
	_check(_curve_has_signal(regular["bass_curve"]), "regular fixture activates the bass band")
	_check(
		_curve_has_signal(dense["snare_curve"]) and _curve_has_signal(dense["air_curve"]),
		"dense fixture activates both snare and air bands"
	)
	var calm_types := _event_sound_types(calm)
	var regular_types := _event_sound_types(regular)
	var dense_types := _event_sound_types(dense)
	_check(int(calm_types.get("melody", 0)) >= 8, "calm plucks are classified mainly as melody")
	_check(int(regular_types.get("kick", 0)) > 0 and int(regular_types.get("snare", 0)) > 0, "regular fixture distinguishes kick and snare")
	_check(
		int(dense_types.get("kick", 0)) > 0
		and int(dense_types.get("snare", 0)) > 0
		and int(dense_types.get("hat", 0)) > 0,
		"dense fixture distinguishes kick, snare and hat events"
	)
	var event_metadata_ok := true
	for event_v: Variant in regular.get("events", []):
		var event: Dictionary = event_v
		for required_key: String in [
			"kick_ratio", "bass_ratio", "melody_ratio", "snare_ratio", "air_ratio",
			"kick_strength", "bass_strength", "melody_strength", "snare_strength", "air_strength",
			"dominant_band", "sound_type", "strong_bands",
		]:
			if not event.has(required_key):
				event_metadata_ok = false
		if String(event.get("dominant_band", "")) not in expected_bands:
			event_metadata_ok = false
		if (event.get("strong_bands", []) as Array).is_empty():
			event_metadata_ok = false
	_check(event_metadata_ok, "events carry per-band ratios, strengths, dominant band and sound type")
	if bool(regular["ok"]) and bool(regular_mp3["ok"]):
		_check(absf(float(regular_mp3["bpm"]) - float(regular["bpm"])) < 1.0, "MP3 and WAV agree on tempo")
		_check(absf(float(regular_mp3["beat_zero_sec"]) - float(regular["beat_zero_sec"])) < 0.06, "MP3 and WAV agree on beat phase")
		_check(
			absf((regular_mp3["events"] as Array).size() - (regular["events"] as Array).size()) <= 3,
			"MP3 and WAV detect equivalent onset counts"
		)
	if bool(regular_ogg["ok"]):
		_check(absf(float(regular_ogg["bpm"]) - float(regular["bpm"])) < 1.0, "OGG and WAV agree on tempo")
		_check(not bool(calm.get("variable_tempo_supported", true)), "analysis explicitly does not claim variable-tempo support")


func _test_tempo_harmonic_accuracy() -> void:
	var by_id := {}
	for entry: Dictionary in Library.load_bundled_tracks():
		by_id[String(entry["id"])] = String(entry["path"])
	if by_id.has("voxel_revolution"):
		var voxel := Analyzer.analyze_file(String(by_id["voxel_revolution"]))
		_check(
			bool(voxel["ok"]) and absf(float(voxel["bpm"]) - 122.0) < 0.8,
			"tempo prior resolves Voxel Revolution half-time ambiguity near 122 BPM (%.2f)" % float(voxel.get("bpm", 0.0))
		)
	if by_id.has("loopster"):
		var loopster := Analyzer.analyze_file(String(by_id["loopster"]))
		_check(
			bool(loopster["ok"]) and absf(float(loopster["bpm"]) - 108.0) < 0.8,
			"high-band periodicity resolves Loopster 4:3 alias near 108 BPM (%.2f)" % float(loopster.get("bpm", 0.0))
		)


func _test_generator_contrast() -> void:
	var fixture_files := {
		"calm": ["calm_sparse.wav", "calm_sparse.wav"],
		"regular": ["beat_regular.wav", "beat_regular.wav"],
		"dense": ["beat_dense.wav", "beat_dense.wav"],
	}
	for key: String in fixture_files.keys():
		var filename: String = fixture_files[key][0]
		var path := "res://assets/audio/fixtures/" + filename
		var analysis: Dictionary = _regular_analysis if key == "regular" else Analyzer.analyze_file(path)
		var generated := Generator.generate(analysis, path, {"title": key})
		_check(bool(generated["ok"]), "%s fixture generates a chart: %s" % [key, generated["error"]])
		if not bool(generated["ok"]):
			continue
		var chart: Dictionary = generated["chart"]
		_fixture_charts[key] = chart
		_check(bool(Loader.validate(chart)["ok"]), "%s generated chart passes loader validation" % key)
		var x_offsets_ok := true
		for note: Dictionary in chart["notes"]:
			var x_offset := float(note.get("x_offset", -1.0))
			if x_offset < 0.0 or x_offset > 1.0:
				x_offsets_ok = false
		_check(x_offsets_ok, "%s notes keep x_offset inside their half" % key)
	var calm_count_ok := true
	if _fixture_charts.has("calm"):
		var calm_count := int(_fixture_charts["calm"]["stats"]["note_count"])
		calm_count_ok = calm_count >= 8 and calm_count <= 12
	_check(calm_count_ok, "calm chart keeps sparse event count")
	if _fixture_charts.has("calm") and _fixture_charts.has("regular") and _fixture_charts.has("dense"):
		var calm_chart: Dictionary = _fixture_charts["calm"]
		var regular_chart: Dictionary = _fixture_charts["regular"]
		var dense_chart: Dictionary = _fixture_charts["dense"]
		var calm_notes := int(calm_chart["stats"]["note_count"])
		var regular_notes := int(regular_chart["stats"]["note_count"])
		var dense_notes := int(dense_chart["stats"]["note_count"])
		_check(calm_notes < regular_notes and regular_notes < dense_notes, "generated density rises from calm to regular to dense")
		_check(String(calm_chart["generation"]["density_class"]) == "calm", "calm chart classified as calm")
		_check(String(regular_chart["generation"]["density_class"]) == "standard", "regular chart classified as standard")
		_check(String(dense_chart["generation"]["density_class"]) == "dense", "dense chart classified as dense")
		var calm_chords := int(calm_chart["stats"]["chord_count"])
		var regular_chords := int(regular_chart["stats"]["chord_count"])
		var dense_chords := int(dense_chart["stats"]["chord_count"])
		_check(calm_chords == 0 and regular_chords > 0 and dense_chords > regular_chords, "musical energy changes chord usage")
		_check(int(calm_chart["stats"]["hold_count"]) >= 1, "sustained calm phrase produces a hold note")
		_check(_lane_histogram(calm_chart).min() > 0 and _lane_histogram(dense_chart).min() > 0, "patterns use both hands and all lanes")
		_check(_pattern_signature(calm_chart) != _pattern_signature(regular_chart), "calm and regular pattern characters differ")
		_check(_pattern_signature(regular_chart) != _pattern_signature(dense_chart), "regular and dense pattern characters differ")


func _test_generator_constraints() -> void:
	for key: String in ["calm", "regular", "dense"]:
		if _fixture_charts.has(key):
			_check_pattern_constraints(_fixture_charts[key], key + " chart", Settings.PATTERN_OPTIONS)


func _test_generator_determinism() -> void:
	var path := "res://assets/audio/fixtures/beat_regular.wav"
	_check(not _regular_analysis.is_empty(), "regular analysis available for determinism test")
	if _regular_analysis.is_empty():
		return
	var first := Generator.generate(_regular_analysis, path, {"title": "regular"})
	var second := Generator.generate(_regular_analysis, path, {"title": "regular"})
	_check(bool(first["ok"]) and bool(second["ok"]), "repeat generations succeed")
	if bool(first["ok"]) and bool(second["ok"]):
		_check(JSON.stringify(first["chart"]["notes"]) == JSON.stringify(second["chart"]["notes"]), "identical input, options and seed reproduce identical notes")
		var base_seed := int(Settings.PATTERN_OPTIONS["seed"])
		var alternate := Generator.generate(_regular_analysis, path, {"title": "regular", "seed": base_seed + 1})
		_check(bool(alternate["ok"]), "alternate seed generation succeeds")
		if bool(alternate["ok"]):
			_check(JSON.stringify(alternate["chart"]["notes"]) == JSON.stringify(first["chart"]["notes"]), "legacy seed cannot change lane phrasing")
			_check(int(alternate["chart"]["stats"]["note_count"]) == int(first["chart"]["stats"]["note_count"]), "seed changes phrasing without changing musical density")


func _test_generator_overrides() -> void:
	if _regular_analysis.is_empty():
		return
	var path := "res://assets/audio/fixtures/beat_regular.wav"
	var single_only := Generator.generate(_regular_analysis, path, {"title": "regular", "max_chord_size": 1})
	_check(bool(single_only["ok"]) and int(single_only["chart"]["stats"]["chord_count"]) == 0, "max_chord_size override removes chords")
	var sparse_fingers := Generator.generate(_regular_analysis, path, {"title": "regular", "min_same_lane_interval_ms": 500.0})
	_check(bool(sparse_fingers["ok"]), "custom same-lane threshold generates a chart")
	if bool(sparse_fingers["ok"]):
		var overrides := Settings.PATTERN_OPTIONS.duplicate(true)
		overrides["min_same_lane_interval_ms"] = 500.0
		_check_pattern_constraints(sparse_fingers["chart"], "custom-threshold chart", overrides)


func _test_real_track_pipeline() -> void:
	var path := "res://assets/audio/real_test/monkeys_spinning_monkeys.mp3"
	_real_analysis = Analyzer.analyze_file(path)
	_check(bool(_real_analysis["ok"]) and String(_real_analysis["format"]) == "mp3", "real MP3 decodes and analyzes")
	if not bool(_real_analysis["ok"]):
		return
	_check(float(_real_analysis["duration_sec"]) > 120.0 and float(_real_analysis["duration_sec"]) < 130.0, "real MP3 duration is detected")
	_check(float(_real_analysis["bpm"]) > 125.0 and float(_real_analysis["bpm"]) < 160.0, "real MP3 tempo estimate is plausible")
	_check((_real_analysis["events"] as Array).size() > 200, "real music produces many onset candidates")
	_check(float(_real_analysis["track_level"]) > 0.3, "real track energy level is measured")
	var processed := Pipeline.process_file(path, {"title": "Monkeys Spinning Monkeys", "artist": "Kevin MacLeod"})
	_check(bool(processed["ok"]) and processed["stream"] != null, "real MP3 pipeline returns playable stream and chart: %s" % processed["error"])
	if not bool(processed["ok"]):
		return
	_real_chart = processed["chart"]
	var notes_count := int(_real_chart["stats"]["note_count"])
	_check(bool(Loader.validate(_real_chart)["ok"]), "real-track generated chart passes validation")
	_check(notes_count > 100 and notes_count < 600, "real-track chart density is in a playable range")
	_check(int(_real_chart["stats"]["chord_count"]) > 0, "real musical accents create chords")
	_check(int(_real_chart["stats"]["hold_count"]) > 0, "sustained musical passages create hold notes")
	_check(String(_real_chart["generation"]["density_class"]) == "standard", "real track classifies as standard density")
	_check_pattern_constraints(_real_chart, "real-track chart", Settings.PATTERN_OPTIONS)
	var histogram := _lane_histogram(_real_chart)
	_check(histogram.min() > notes_count / 3 and histogram.max() < notes_count * 2 / 3, "real-track halves are balanced")


func _test_generator_rhythm() -> void:
	var charts := {}
	for key: String in _fixture_charts.keys():
		charts[key] = _fixture_charts[key]
	if not _real_chart.is_empty():
		charts["real"] = _real_chart
	_check(not charts.is_empty(), "rhythm checks have generated charts")
	var max_burst := int(Settings.PATTERN_OPTIONS["max_burst_notes"])
	for key: String in charts.keys():
		var chart: Dictionary = charts[key]
		var notes: Array = chart["notes"]
		var scan: Dictionary = chart["scan"]
		var beat := 60.0 / float(scan["bpm"])
		var step := beat / 4.0
		var beat_zero := float(scan["beat_zero_sec"])
		var on_grid := true
		var chord_beats_ok := true
		var hold_beats_ok := true
		var time_counts := {}
		var intervals: Array = []
		var times: Array[float] = []
		for note: Dictionary in notes:
			var t := float(note["time_sec"])
			var pos := (t - beat_zero) / step
			if absf(pos - round(pos)) > 0.02:
				on_grid = false
			var slot := int(round(pos))
			if String(note["type"]) == "hold":
				if posmod(slot, 4) != 0:
					hold_beats_ok = false
				var beats := float(note["duration_sec"]) / beat
				if beats < 0.79:
					hold_beats_ok = false
			var snapped_time := snappedf(t, 0.0001)
			time_counts[snapped_time] = int(time_counts.get(snapped_time, 0)) + 1
			intervals.append([t, t + float(note["duration_sec"])])
			if String(note.get("pattern", "")) != "roll":
				times.append(t)
		for snapped_time: Variant in time_counts.keys():
			if int(time_counts[snapped_time]) > 1:
				var chord_slot := int(round((float(snapped_time) - beat_zero) / step))
				if posmod(chord_slot, 4) != 0:
					chord_beats_ok = false
		_check(on_grid, key + ": all notes sit on the 16th-note grid")
		_check(chord_beats_ok, key + ": chords land on beats")
		_check(hold_beats_ok, key + ": holds start on beats and cover at least 20% of a four-beat scan")
		intervals.sort_custom(func(a: Array, b: Array) -> bool:
			return float(a[0]) < float(b[0])
		)
		var max_gap := 0.0
		var covered_until := 0.0
		for iv: Array in intervals:
			var start := float(iv[0])
			if start - covered_until > max_gap:
				max_gap = start - covered_until
			covered_until = maxf(covered_until, float(iv[1]))
		_check(max_gap <= 4.5, key + ": no silent gap over 4.5 s (%.2f s)" % max_gap)
		times.sort()
		var max_run := 1
		var run := 1
		for i in range(1, times.size()):
			if times[i] - times[i - 1] <= step * 1.2:
				run += 1
			else:
				run = 1
			max_run = maxi(max_run, run)
		_check(max_run <= max_burst, key + ": 16th-note runs respect max_burst_notes (%d)" % max_run)


func _test_hand_phrases() -> void:
	var groups := [{"time": 4.0, "type": "chord"}, {"time": 14.0, "type": "hold", "duration": 1.5, "pattern": "lock"}]
	var sections := [{"start_sec": 0.0, "end_sec": 5.0, "function": "quiet"},
		{"start_sec": 5.0, "end_sec": 10.0, "function": "groove"},
		{"start_sec": 10.0, "end_sec": 20.0, "function": "peak"}]
	var anchors := [{"time_sec": 14.5, "role": "KICK", "accent": true, "salience": 0.9, "event_id": 1}]
	var plan := Generator._arrange_sections(groups, sections, anchors,
		{"hand_phrases": true, "difficulty": "extra", "min_same_lane_interval_ms": 205}, 0.5)
	_check(groups[0].type == "tap" and plan[1].kind == "build" and plan[2].kind == "final", "sections build to a peak after a rest")
	_check(groups.size() == 3 and groups[2].time == 14.5, "empty lock gets a real answering accent")
	var taps: Array = []
	for i in 32:
		taps.append({
			"time_sec": 4.0 + i * 0.16, "type": "tap", "lane": i % 2,
			"phrase_id": i >> 3, "motif_id": 0, "accent": i % 4 == 0,
		})
	var options := {"difficulty": "extra", "seed": 101, "double_interval_ms": 145.0}
	var first := taps.duplicate(true)
	var second := taps.duplicate(true)
	Generator._shape_hand_phrases(first, options, 0.5)
	Generator._shape_hand_phrases(second, options, 0.5)
	_check(first == second and first != taps, "fast phrases are deterministic and break alternation")
	var doubles := [0, 0]
	for i in range(1, first.size()):
		if first[i].lane == first[i - 1].lane:
			doubles[first[i].lane] += 1
			_check(i < 2 or first[i - 2].lane != first[i].lane, "phrases avoid triples")
	_check(doubles[0] == doubles[1] and doubles[0] > 0, "both hands get doubles")
	options.double_interval_ms = 170.0
	var sparse := taps.duplicate(true)
	Generator._shape_hand_phrases(sparse, options, 0.5)
	_check(sparse == taps, "double spacing protects tight alternating runs")


func _test_attack_alignment() -> void:
	var passes: Array[Dictionary] = [{"start_sec": 0.0, "end_sec": 5.0}, {"start_sec": 5.0, "end_sec": 10.0}]
	var options := Settings.PATTERN_OPTIONS.duplicate()
	options.merge({"difficulty": "extra", "hand_phrases": true, "double_interval_ms": 145.0}, true)
	var taps := []
	for t in [3.01, 3.5, 3.65, 4.2, 4.2, 4.99, 5.6, 6.2]:
		taps.append({"time_sec": t, "type": "tap", "pattern": "", "lane": 0,
			"duration_sec": 0.0, "accent": false, "phrase_id": 0, "motif_id": 0})
	taps[4].lane = 1
	var peaks := [[2.99, 1, 0, 4], [3.53, 1, 1, 4], [4.22, 1, 0, 2], [5.01, 1, 4, 4],
		[5.58, 0.2, 4, 1], [6.22, 0.95, 1, 4]]
	var stats := Generator._refine_rhythm(taps, peaks, passes, options, 0.5, 10.0)
	_check(stats.aligned == 2 and taps[7].time_sec == 6.22, "only clear supported taps shift")
	_check(taps[0].time_sec == 2.99 and taps[5].time_sec == 4.99, "early attacks align while scan boundaries remain protected")
	_check(taps[1].time_sec == 3.5 and taps[3].time_sec == taps[4].time_sec, "attacks preserve spacing and chords")
	var voices := []
	for i in 6:
		var band := 0 if i in [0, 2, 3] else 4
		voices.append({"time_sec": 3.0 + i * 0.16, "attack": [0, 1, band, 4]})
	_check(Generator._voice_figure(voices, 0, 6, 0.145) == "010011", "repeated bass hits stay on one hand")
	_check(Generator._voice_figure(voices, 0, 6, 0.17) == "", "tight hits cannot force a double")
	var hold := {"time_sec": 4.0, "type": "hold", "lane": 0, "duration_sec": 0.5, "pattern": ""}
	var pair := [hold.duplicate()]
	var peak := [[4.0, 1, 0, 5]]
	Generator._refine_rhythm(pair, peak, passes, options, 0.5, 10.0)
	_check(pair.size() == 2 and pair[0].duration_sec == pair[1].duration_sec, "isolated strong sustain creates ordinary paired holds")
	for i in pair.size():
		pair[i].id = str(i)
	var session := SessionScript.new(_raw_chart(pair))
	session.advance(3.95, [true, true])
	session.advance(4.0, [true, true])
	session.advance(4.1, [true, false])
	session.advance(4.5, [false, false])
	_check(session.perfect_count == 1 and session.miss_count == 1, "the hands are scored independently")
	var occupied := [hold.duplicate(), taps[4].duplicate()]
	Generator._refine_rhythm(occupied, peak, passes, options, 0.5, 10.0)
	_check(occupied.size() == 2 and occupied[1].type == "tap", "never occupy the answering hand")
	var native := [hold.duplicate()]
	Generator._refine_rhythm(native, [], passes, options, 0.5, 10.0)
	_check(native == [hold], "missing sidecar leaves the original hold intact")


func _test_generator_difficulty_speed() -> void:
	for level: String in Settings.DIFFICULTIES:
		_check(Settings.allowed_speeds(level) == ["mid", "fast", "extra"], "%s has three speeds" % level)
		_check(Settings.normalize_speed(level, "slow") == "mid", "migrate obsolete Slow to Mid")
		for speed: String in Settings.SPEEDS:
			_check(Settings.normalize_speed(level, speed) == speed, "%s keeps %s" % [level, speed])
	_check(Settings.DIFFICULTIES == ["low", "high", "extra"], "three difficulty choices")
	_check(Settings.normalize_difficulty("mid") == "low", "former Mid now selects Low")
	_check(bool(Settings.DIFFICULTY_CONFIG["low"]["transfer_enabled"]), "merged Low retains handoffs")
	_check(bool(Settings.DIFFICULTY_CONFIG["high"]["transfer_enabled"]), "high difficulty enables structural transfers")
	_check(is_equal_approx(Settings.speed_beats_per_pass("slow"), 4.0), "legacy Slow uses Mid timing")
	_check(is_equal_approx(Settings.speed_beats_per_pass("mid"), 4.0), "mid scan pass spans 4 beats")
	_check(is_equal_approx(Settings.speed_beats_per_pass("fast"), 2.0), "fast scan pass spans 2 beats")
	_check(is_equal_approx(Settings.speed_beats_per_pass("extra"), 1.0), "extra scan pass spans 1 beat")

	var dense_path := "res://assets/audio/fixtures/beat_dense.wav"
	var dense_analysis: Dictionary = Analyzer.analyze_file(dense_path)
	_check(bool(dense_analysis["ok"]), "dense fixture analysis available for difficulty checks")
	if not bool(dense_analysis["ok"]):
		return
	var charts := {}
	for diff: String in Settings.DIFFICULTIES:
		var result := Generator.generate(dense_analysis, dense_path, {"title": "dense", "difficulty": diff, "speed": "mid"})
		_check(bool(result["ok"]), "dense %s difficulty generates a chart: %s" % [diff, result["error"]])
		if not bool(result["ok"]):
			continue
		var chart: Dictionary = result["chart"]
		charts[diff] = chart
		var options := Settings.PATTERN_OPTIONS.duplicate(true)
		options["difficulty"] = diff
		options["speed"] = "mid"
		_check_pattern_constraints(chart, "dense %s difficulty" % diff, options)
		var beat := 60.0 / float(chart["scan"]["bpm"])
		var step := beat / 4.0
		var beat_zero := float(chart["scan"]["beat_zero_sec"])
		var time_counts := {}
		for note: Dictionary in chart["notes"]:
			var key := snappedf(float(note["time_sec"]), 0.0001)
			time_counts[key] = int(time_counts.get(key, 0)) + 1
		var chords_on_beats := true
		for key: Variant in time_counts.keys():
			if int(time_counts[key]) > 1:
				var slot := int(round((float(key) - beat_zero) / step))
				if posmod(slot, 4) != 0:
					chords_on_beats = false
		_check(chords_on_beats, "dense %s difficulty keeps chords on beats" % diff)
	if charts.has("low") and charts.has("high"):
		var low_chart: Dictionary = charts["low"]
		var high_chart: Dictionary = charts["high"]
		_check(int(low_chart["stats"]["note_count"]) < int(high_chart["stats"]["note_count"]), "low difficulty is sparser than high")
		_check(int(low_chart["generation"].get("dual_hold_count", 0)) > 0, "merged Low introduces paired holds")
		var legacy := Generator.generate(dense_analysis, dense_path, {"title": "dense", "difficulty": "mid", "speed": "mid"})
		_check(legacy.ok and legacy.chart.chart_id == low_chart.chart_id, "Legacy Mid resolves to the same play and score identity")
		_check(int(high_chart["generation"].get("transfer_pair_count", 0)) > 0, "high difficulty introduces transfer holds")
		_check(int(high_chart["generation"].get("independent_hold_count", 0)) > 0, "high difficulty includes independent holds")
		var high_generation: Dictionary = high_chart["generation"]
		var transfer_sections: Dictionary = high_generation.get("transfer_section_counts", {})
		var section_total := (
			int(transfer_sections.get("quiet", 0))
			+ int(transfer_sections.get("groove", 0))
			+ int(transfer_sections.get("peak", 0))
		)
		_check(section_total == int(high_generation.get("transfer_pair_count", 0)), "transfer section counts match the transfer pair total")
		_check(int(high_generation.get("transfer_edge_count", 0)) > 0, "high difficulty anchors transfers to drop phrase edges")
		var transfer_notes: Array = []
		for note: Dictionary in high_chart["notes"]:
			if String(note.get("pattern", "")) == "transfer":
				transfer_notes.append(note)
		var pairs := 0
		for a: Dictionary in transfer_notes:
			for b: Dictionary in transfer_notes:
				if int(a["lane"]) == int(b["lane"]):
					continue
				if absf(float(b["time_sec"]) - (float(a["time_sec"]) + float(a["duration_sec"]))) < 0.002:
					pairs += 1
					break
		_check(pairs > 0 and pairs * 2 == transfer_notes.size(), "transfer holds pair tail-to-head across lanes")
		var transfer_compact := true
		for note: Dictionary in transfer_notes:
			var fraction := _hold_pass_fraction(high_chart, note)
			if fraction < 0.23 or fraction > 0.51:
				transfer_compact = false
		_check(transfer_compact, "transfer segments stay within compact field bounds")

	var pass_counts: Array[int] = []
	var has_quarter_hold := false
	for speed: String in Settings.SPEEDS:
		var result := Generator.generate(dense_analysis, dense_path, {"title": "dense", "difficulty": "high", "speed": speed})
		_check(bool(result["ok"]), "dense high/%s generates: %s" % [speed, result["error"]])
		if not bool(result["ok"]):
			continue
		var chart: Dictionary = result["chart"]
		_check(
			is_equal_approx(float(chart["scan"]["beats_per_pass"]), Settings.speed_beats_per_pass(speed)),
			"speed %s sets beats_per_pass" % speed
		)
		_check(int(chart["stats"]["hold_count"]) > 0, "speed %s keeps holds playable" % speed)
		var min_fraction := 1.0
		var max_fraction := 0.0
		for note_v: Variant in chart["notes"]:
			var note: Dictionary = note_v
			if String(note["type"]) != "hold":
				continue
			var fraction := _hold_pass_fraction(chart, note)
			min_fraction = minf(min_fraction, fraction)
			max_fraction = maxf(max_fraction, fraction)
			if absf(fraction - 0.25) <= 0.03:
				has_quarter_hold = true
		_check(
			min_fraction >= 0.19 and max_fraction <= float(Settings.PATTERN_OPTIONS["long_hold_max_screens"]) + 0.05,
			"speed %s keeps holds within short/full/long bounds (%.2f..%.2f screens)" % [
				speed, min_fraction, max_fraction
			]
		)
		pass_counts.append(int(chart["stats"]["pass_count"]))
		var options := Settings.PATTERN_OPTIONS.duplicate(true)
		options["difficulty"] = "high"
		options["speed"] = speed
		_check_pattern_constraints(chart, "dense high/%s" % speed, options)
	_check(
		pass_counts.size() == 3
		and pass_counts[0] < pass_counts[1]
		and pass_counts[1] < pass_counts[2],
		"faster scan speeds create more passes"
	)
	_check(has_quarter_hold, "generator places quarter-field hold segments")

	var force_full := Generator.generate(dense_analysis, dense_path, {
		"title": "dense",
		"difficulty": "high",
		"speed": "mid",
		"hold_full_screen_percent": 100,
		"hold_two_screen_percent": 0,
		"hold_three_screen_percent": 0,
	})
	_check(bool(force_full["ok"]), "full-screen hold override generates a chart")
	if bool(force_full["ok"]):
		var full_chart: Dictionary = force_full["chart"]
		var has_full := false
		for note_v: Variant in full_chart["notes"]:
			var note: Dictionary = note_v
			if String(note["type"]) == "hold" and absf(_hold_pass_fraction(full_chart, note) - 1.0) <= 0.03:
				has_full = true
		_check(has_full, "full-screen holds can fill one complete scan pass")
		var full_options := Settings.PATTERN_OPTIONS.duplicate(true)
		full_options["difficulty"] = "high"
		full_options["speed"] = "mid"
		full_options["hold_full_screen_percent"] = 100
		full_options["hold_two_screen_percent"] = 0
		full_options["hold_three_screen_percent"] = 0
		_check_pattern_constraints(full_chart, "forced full-screen hold chart", full_options)

	var force_three := Generator.generate(dense_analysis, dense_path, {
		"title": "dense",
		"difficulty": "high",
		"speed": "mid",
		"hold_full_screen_percent": 0,
		"hold_two_screen_percent": 0,
		"hold_three_screen_percent": 100,
	})
	_check(bool(force_three["ok"]), "long-hold override generates a chart")
	if bool(force_three["ok"]):
		var long_chart: Dictionary = force_three["chart"]
		var has_three := false
		for note_v: Variant in long_chart["notes"]:
			var note: Dictionary = note_v
			if String(note["type"]) == "hold" and _hold_pass_fraction(long_chart, note) >= 2.95:
				has_three = true
		_check(has_three, "rare long holds can span three scan screens")
		var long_options := Settings.PATTERN_OPTIONS.duplicate(true)
		long_options["difficulty"] = "high"
		long_options["speed"] = "mid"
		long_options["hold_full_screen_percent"] = 0
		long_options["hold_two_screen_percent"] = 0
		long_options["hold_three_screen_percent"] = 100
		_check_pattern_constraints(long_chart, "forced three-screen hold chart", long_options)

	var force_transfer := Generator.generate(dense_analysis, dense_path, {
		"title": "dense",
		"difficulty": "high",
		"speed": "mid",
		"transfer_full_screen_pair_percent": 100,
	})
	_check(bool(force_transfer["ok"]), "full-pass transfer override generates a chart")
	if bool(force_transfer["ok"]):
		var transfer_chart: Dictionary = force_transfer["chart"]
		var full_transfer_ok := true
		var full_transfer_count := 0
		for note_v: Variant in transfer_chart["notes"]:
			var note: Dictionary = note_v
			if String(note.get("pattern", "")) != "transfer":
				continue
			full_transfer_count += 1
			if absf(_hold_pass_fraction(transfer_chart, note) - 0.5) > 0.03:
				full_transfer_ok = false
		_check(
			full_transfer_count >= 2 and full_transfer_ok,
			"transfer can fill one complete screen as two half-screen holds"
		)
		var transfer_options := Settings.PATTERN_OPTIONS.duplicate(true)
		transfer_options["difficulty"] = "high"
		transfer_options["speed"] = "mid"
		transfer_options["transfer_full_screen_pair_percent"] = 100
		_check_pattern_constraints(transfer_chart, "forced full-screen transfer chart", transfer_options)


func _test_generator_pattern_density() -> void:
	_check(Generator.ROLL_MIN_LENGTH >= 4, "rolls require at least four fast alternating notes")
	_check(
		float(Settings.PATTERN_OPTIONS["chord_cooldown_beats"]) <= 2.0,
		"chord cooldown allows chords on consecutive beats"
	)
	if not _fixture_charts.has("dense"):
		return
	var dense_chart: Dictionary = _fixture_charts["dense"]
	_check(int(dense_chart["stats"]["chord_count"]) >= 4, "dense chart uses chord accents more often")
	var pairs := 0
	for i in range(1, dense_chart.notes.size()):
		var left: Dictionary = dense_chart.notes[i - 1]
		var right: Dictionary = dense_chart.notes[i]
		if left.type == "hold" and right.type == "hold" and left.time_sec == right.time_sec:
			_check(left.lane != right.lane and left.duration_sec == right.duration_sec, "both hands share hold boundaries")
			pairs += 1
	_check(pairs > 0 and pairs == dense_chart.generation.dual_hold_count, "paired holds are ordinary holds")
	_check(_roll_run_lengths(dense_chart).is_empty(), "no hidden taps in a double hold")
	var path := "res://assets/audio/fixtures/beat_dense.wav"
	var alternate: Dictionary = Generator.generate(Analyzer.analyze_file(path), path, {"roll_input_mode": "alternate"}).chart
	var roll_lengths := _roll_run_lengths(alternate)
	_check(not roll_lengths.is_empty(), "dense MID chart contains a roll run")
	var rolls_long_enough := true
	for length in roll_lengths:
		if length < Generator.ROLL_MIN_LENGTH:
			rolls_long_enough = false
	_check(rolls_long_enough, "every roll run has at least four notes (%s)" % str(roll_lengths))
	_check(_roll_runs_alternate_lanes(alternate), "roll runs strictly alternate F and J")
	var chord_run := _max_chord_run(dense_chart)
	_check(chord_run >= 2, "dense chart has consecutive beat chords (%d in a row)" % chord_run)


func _test_intro_guard() -> void:
	var charts := {}
	for key: String in ["calm", "regular", "dense"]:
		if _fixture_charts.has(key):
			charts[key] = _fixture_charts[key]
	if not _real_chart.is_empty():
		charts["real"] = _real_chart
	_check(not charts.is_empty(), "intro guard checks have generated charts")
	for key: String in charts.keys():
		var chart: Dictionary = charts[key]
		var generation: Dictionary = chart.get("generation", {})
		var intro_min := float(generation.get("intro_min_sec", -1.0))
		var simple_until := float(generation.get("intro_simple_until_sec", -1.0))
		_check(
			intro_min == 0.0 and simple_until > intro_min,
			key + ": generation records an intro guard and simple window"
		)
		var no_early_notes := true
		var early_notes_simple := true
		var notes: Array = chart["notes"]
		var index := 0
		while index < notes.size():
			var group_time := float(notes[index]["time_sec"])
			var group_end := index + 1
			while (
				group_end < notes.size()
				and absf(float(notes[group_end]["time_sec"]) - group_time) < 0.001
			):
				group_end += 1
			if group_time < intro_min - 0.001:
				no_early_notes = false
			if group_time < simple_until - 0.001:
				if group_end - index > 1:
					early_notes_simple = false
				var first_note: Dictionary = notes[index]
				var note_type := String(first_note.get("type", "tap"))
				if note_type not in ["tap", "hold"]:
					early_notes_simple = false
				if not String(first_note.get("pattern", "")).is_empty():
					early_notes_simple = false
			index = group_end
		_check(no_early_notes, key + ": no notes appear before intro_min_sec (%.2f)" % intro_min)
		_check(early_notes_simple, key + ": intro notes are simple single balls or holds")
	for sample: String in ["calm", "regular", "dense"]:
		if not charts.has(sample):
			continue
		var first: Dictionary = charts[sample].notes[0]
		var expected := float({"calm": 0.41, "regular": 0.25, "dense": 0.20}[sample])
		_check(absf(first.time_sec - expected) < 0.05, sample + ": first audible attack is playable")


func _check_pattern_constraints(chart: Dictionary, label: String, options: Dictionary) -> void:
	var notes: Array = chart["notes"]
	var bpm := float(chart["scan"]["bpm"])
	var limits: Dictionary = chart.generation.options
	var min_same_lane_sec := float(limits.min_same_lane_interval_ms) / 1000.0
	var min_global_gap_sec := float(options["min_global_gap_ms"]) / 1000.0
	var max_chord_size := int(options["max_chord_size"])
	var chord_cooldown_sec := float(options["chord_cooldown_beats"]) * 60.0 / bpm
	var last_lane_time: Array[float] = [-100.0, -100.0, -100.0, -100.0]
	var lane_busy_until: Array[float] = [-100.0, -100.0, -100.0, -100.0]
	var ids: Dictionary = {}
	var ordered := true
	var unique_ids := true
	var lanes_valid := true
	var no_same_lane_overlap := true
	var same_lane_spacing_ok := true
	var chord_size_ok := true
	var chord_cooldown_ok := true
	var single_repeat_ok := true
	var global_gap_ok := true
	var hold_busy_ok := true
	var hold_data_ok := true
	var hold_span_ok := true
	var hold_pairs_valid := true
	var group_is_roll := false
	var actual_hold_count := 0
	var previous_time := -100.0
	var previous_single_lane := -1
	var streak := 0
	var last_chord_time := -100.0
	var chord_count := 0
	var group_count := 0
	var index := 0
	while index < notes.size():
		var group_time := float(notes[index]["time_sec"])
		var group_lanes: Array[int] = []
		var group_has_hold := false
		group_is_roll = false
		group_count += 1
		if group_count > 1 and group_time - previous_time < min_global_gap_sec - 0.003:
			global_gap_ok = false
		while index < notes.size() and absf(float(notes[index]["time_sec"]) - group_time) < 0.001:
			var note: Dictionary = notes[index]
			var lane := int(note["lane"])
			var is_roll := String(note.get("pattern", "")) == "roll"
			if is_roll:
				group_is_roll = true
			if lanes_valid and not Rules.is_valid_lane(lane):
				lanes_valid = false
			if ids.has(String(note["id"])):
				unique_ids = false
			ids[String(note["id"])] = true
			if group_lanes.has(lane):
				no_same_lane_overlap = false
			group_lanes.append(lane)
			if group_time - lane_busy_until[lane] < min_same_lane_sec - 0.003:
				hold_busy_ok = false
			var delta := group_time - last_lane_time[lane]
			if delta <= 0.0005:
				no_same_lane_overlap = false
			elif not is_roll and delta < min_same_lane_sec - 0.003:
				same_lane_spacing_ok = false
			last_lane_time[lane] = group_time
			if String(note.get("type", "tap")) == "hold":
				var duration := float(note.get("duration_sec", 0.0))
				group_has_hold = true
				actual_hold_count += 1
				if duration <= 0.0:
					hold_data_ok = false
				else:
					var end_time := group_time + duration
					var fraction := _hold_pass_fraction(chart, note)
					var min_ratio := float(options.get("hold_min_screen_ratio", 0.25))
					var max_screens := int(options.get("long_hold_max_screens", 3))
					var pass_index := _pass_index_for_chart_time(chart, group_time)
					var passes: Array = chart["scan"]["passes"]
					if fraction < min_ratio - 0.02:
						hold_span_ok = false
					if pass_index < 0 or pass_index >= passes.size():
						hold_span_ok = false
					else:
						var pass_start := float(passes[pass_index]["start_sec"])
						var pass_end := float(passes[pass_index]["end_sec"])
						if end_time > pass_end + 0.003:
							var end_pass := _pass_index_for_chart_time(chart, end_time - 0.001)
							if absf(group_time - pass_start) > 0.003:
								hold_span_ok = false
							if end_pass <= pass_index or end_pass >= passes.size():
								hold_span_ok = false
							else:
								var span_screens := end_pass - pass_index + 1
								if span_screens > max_screens:
									hold_span_ok = false
								if end_time > float(passes[end_pass]["end_sec"]) + 0.003:
									hold_span_ok = false
						elif fraction > 1.02:
							hold_span_ok = false
					if end_time > float(chart["duration_sec"]) + 0.003:
						hold_span_ok = false
					lane_busy_until[lane] = end_time
			if index > 0 and float(note["time_sec"]) < float(notes[index - 1]["time_sec"]):
				ordered = false
			index += 1
		if group_lanes.size() > max_chord_size:
			chord_size_ok = false
		if group_has_hold and group_lanes.size() > 1:
			var a: Dictionary = notes[index - 2]
			var b: Dictionary = notes[index - 1]
			if a.type != "hold" or b.type != "hold" or not is_equal_approx(a.duration_sec, b.duration_sec):
				hold_pairs_valid = false
		if group_is_roll:
			previous_single_lane = -1
		elif group_lanes.size() == 1:
			streak = streak + 1 if previous_single_lane == group_lanes[0] else 1
			if streak > int(limits.max_consecutive_same_lane):
				var other_lane := 1 - group_lanes[0]
				var other_busy := (
					other_lane >= 0
					and other_lane < lane_busy_until.size()
					and lane_busy_until[other_lane] > group_time + 0.001
				)
				if not other_busy:
					single_repeat_ok = false
			previous_single_lane = group_lanes[0]
		else:
			chord_count += 1
			if group_count > 1 and group_time - last_chord_time < chord_cooldown_sec - 0.015:
				chord_cooldown_ok = false
			last_chord_time = group_time
			previous_single_lane = -1
		previous_time = group_time
	_check(not notes.is_empty() and notes[0].time_sec >= 0.0, label + ": chart starts inside audio")
	_check(ordered, label + ": notes are ordered")
	_check(unique_ids, label + ": note ids are unique")
	_check(lanes_valid, label + ": lanes are in range")
	_check(no_same_lane_overlap, label + ": no same-lane duplicate or overlap")
	_check(same_lane_spacing_ok, label + ": same-lane interval respects configured minimum")
	_check(chord_size_ok, label + ": chord size respects maximum")
	_check(chord_cooldown_ok, label + ": chords respect cooldown")
	_check(single_repeat_ok, label + ": single-lane runs respect configured limit")
	_check(global_gap_ok, label + ": global event gap respects minimum")
	_check(hold_busy_ok, label + ": other notes stay clear of an active hold rail")
	_check(hold_data_ok, label + ": hold durations are positive")
	_check(hold_span_ok, label + ": holds fit compact, full-screen or 2-3-screen spans")
	_check(hold_pairs_valid, label + ": paired holds have identical start and release times")
	_check(_roll_runs_fit_single_pass(chart), label + ": roll charges stay inside one scan pass")
	_check(
		_roll_runs_have_clear_guard(chart, float(options.get("roll_guard_sec", 0.36))),
		label + ": roll chains keep a clear entry/exit guard"
	)
	_check(
		_transfers_have_clear_guard(chart, float(options.get("transfer_guard_sec", 0.60))),
		label + ": transfer pairs keep a clear switch guard"
	)
	_check(int(chart["stats"].get("hold_count", 0)) == actual_hold_count, label + ": hold count statistic matches notes")
	_check(
		chord_count == 0 or float(chord_count) / float(maxi(group_count, 1)) <= float(options["max_chord_ratio"]) + 0.0001,
		label + ": chord ratio respects configured limit"
	)


func _pass_index_for_chart_time(chart: Dictionary, time_sec: float) -> int:
	var passes: Array = chart["scan"]["passes"]
	for index in range(passes.size() - 1):
		if time_sec < float(passes[index]["end_sec"]) - 0.0005:
			return index
	if not passes.is_empty():
		return passes.size() - 1
	return -1


func _hold_pass_fraction(chart: Dictionary, note: Dictionary) -> float:
	var passes: Array = chart["scan"]["passes"]
	var pass_index := _pass_index_for_chart_time(chart, float(note["time_sec"]))
	if pass_index < 0 or pass_index >= passes.size():
		return 0.0
	var pass_start := float(passes[pass_index]["start_sec"])
	var pass_end := float(passes[pass_index]["end_sec"])
	return float(note["duration_sec"]) / maxf(pass_end - pass_start, 0.001)


func _lane_histogram(chart: Dictionary) -> Array[int]:
	var histogram: Array[int] = []
	for lane in Rules.LANE_COUNT:
		histogram.append(0)
	for note: Dictionary in chart["notes"]:
		histogram[int(note["lane"])] += 1
	return histogram


func _roll_run_lengths(chart: Dictionary) -> Array[int]:
	var beat := 60.0 / float(chart["scan"]["bpm"])
	var rolls: Array[Dictionary] = []
	for note_v: Variant in chart["notes"]:
		var note: Dictionary = note_v
		if String(note.get("pattern", "")) == "roll":
			rolls.append(note)
	rolls.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return float(a["time_sec"]) < float(b["time_sec"])
	)
	var lengths: Array[int] = []
	var run := 0
	var previous := -100.0
	for note in rolls:
		var t := float(note["time_sec"])
		if run == 0 or t - previous > beat * 0.55:
			if run > 0:
				lengths.append(run)
			run = 1
		else:
			run += 1
		previous = t
	if run > 0:
		lengths.append(run)
	return lengths


func _roll_runs_alternate_lanes(chart: Dictionary) -> bool:
	var beat := 60.0 / float(chart["scan"]["bpm"])
	var rolls: Array[Dictionary] = []
	for note_v: Variant in chart["notes"]:
		var note: Dictionary = note_v
		if String(note.get("pattern", "")) == "roll":
			rolls.append(note)
	rolls.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return float(a["time_sec"]) < float(b["time_sec"])
	)
	for i in range(1, rolls.size()):
		if float(rolls[i]["time_sec"]) - float(rolls[i - 1]["time_sec"]) <= beat * 0.55:
			if int(rolls[i]["lane"]) == int(rolls[i - 1]["lane"]):
				return false
	return true


func _collect_roll_runs(chart: Dictionary) -> Array[Dictionary]:
	var beat := 60.0 / float(chart["scan"]["bpm"])
	var max_gap := maxf(beat * 0.55, 0.20)
	var runs: Array[Dictionary] = []
	var current: Array[Dictionary] = []
	var previous_time := -100.0
	for note_v: Variant in chart["notes"]:
		var note: Dictionary = note_v
		if String(note.get("pattern", "")) != "roll":
			if not current.is_empty():
				runs.append({
					"start_sec": float(current[0]["time_sec"]),
					"end_sec": float(current[current.size() - 1]["time_sec"]),
					"notes": current.duplicate(),
				})
				current.clear()
			previous_time = -100.0
			continue
		var note_time := float(note["time_sec"])
		if not current.is_empty() and note_time - previous_time > max_gap:
			runs.append({
				"start_sec": float(current[0]["time_sec"]),
				"end_sec": float(current[current.size() - 1]["time_sec"]),
				"notes": current.duplicate(),
			})
			current.clear()
		current.append(note)
		previous_time = note_time
	if not current.is_empty():
		runs.append({
			"start_sec": float(current[0]["time_sec"]),
			"end_sec": float(current[current.size() - 1]["time_sec"]),
			"notes": current.duplicate(),
		})
	return runs


func _roll_runs_fit_single_pass(chart: Dictionary) -> bool:
	for run: Dictionary in _collect_roll_runs(chart):
		var start_pass := _pass_index_for_chart_time(chart, float(run["start_sec"]))
		var end_pass := _pass_index_for_chart_time(chart, float(run["end_sec"]))
		if start_pass < 0 or start_pass != end_pass:
			return false
	return true


func _roll_runs_have_clear_guard(chart: Dictionary, guard_sec: float) -> bool:
	var notes: Array = chart["notes"]
	for run: Dictionary in _collect_roll_runs(chart):
		var run_start := float(run["start_sec"])
		var run_end := float(run["end_sec"])
		for note_v: Variant in notes:
			var note: Dictionary = note_v
			var note_start := float(note["time_sec"])
			var note_end := note_start + float(note.get("duration_sec", 0.0))
			var inside_roll := (
				String(note.get("pattern", "")) == "roll"
				and note_start >= run_start - 0.001
				and note_start <= run_end + 0.001
			)
			if inside_roll:
				continue
			if note_end > run_start - guard_sec + 0.003 and note_start < run_end + guard_sec - 0.003:
				return false
	return true


func _transfers_have_clear_guard(chart: Dictionary, guard_sec: float) -> bool:
	var notes: Array = chart["notes"]
	for note_v: Variant in notes:
		var note: Dictionary = note_v
		if String(note.get("pattern", "")) != "transfer" or String(note.get("type", "")) != "hold":
			continue
		var note_start := float(note["time_sec"])
		var note_end := note_start + float(note["duration_sec"])
		var has_predecessor := false
		var target: Dictionary = {}
		for other_v: Variant in notes:
			var other: Dictionary = other_v
			if String(other.get("pattern", "")) != "transfer" or String(other.get("type", "")) != "hold":
				continue
			var other_start := float(other["time_sec"])
			var other_end := other_start + float(other["duration_sec"])
			if absf(other_end - note_start) < 0.002 and int(other["lane"]) != int(note["lane"]):
				has_predecessor = true
			if absf(other_start - note_end) < 0.002 and int(other["lane"]) != int(note["lane"]):
				target = other
		if has_predecessor:
			continue
		if target.is_empty():
			return false
		var pair_end := note_end + float(target["duration_sec"])
		for other_v: Variant in notes:
			var other: Dictionary = other_v
			if String(other["id"]) == String(note["id"]) or String(other["id"]) == String(target["id"]):
				continue
			var other_start := float(other["time_sec"])
			var other_end := other_start + float(other.get("duration_sec", 0.0))
			if other_end > note_start - guard_sec + 0.003 and other_start < pair_end + guard_sec - 0.003:
				return false
	return true


func _max_chord_run(chart: Dictionary) -> int:
	var beat := 60.0 / float(chart["scan"]["bpm"])
	var counts := {}
	for note_v: Variant in chart["notes"]:
		var note: Dictionary = note_v
		var key := snappedf(float(note["time_sec"]), 0.0001)
		counts[key] = int(counts.get(key, 0)) + 1
	var chord_times: Array[float] = []
	for key: Variant in counts.keys():
		if int(counts[key]) > 1:
			chord_times.append(float(key))
	chord_times.sort()
	var best := 0
	var run := 0
	var previous := -100.0
	for t in chord_times:
		if run > 0 and t - previous <= beat * 1.1:
			run += 1
		else:
			run = 1
		best = maxi(best, run)
		previous = t
	return best


func _pattern_signature(chart: Dictionary) -> String:
	var parts: Array[String] = []
	for note: Dictionary in chart["notes"]:
		parts.append("%d:%d" % [int(note["lane"]), int(round(float(note["time_sec"]) * 1000.0))])
	return "|".join(parts)


func _curve_has_signal(curve: PackedFloat32Array) -> bool:
	for value in curve:
		if value > 0.05:
			return true
	return false


func _event_sound_types(analysis: Dictionary) -> Dictionary:
	var counts := {}
	for event_v: Variant in analysis.get("events", []):
		var event: Dictionary = event_v
		var sound_type := String(event.get("sound_type", "unknown"))
		counts[sound_type] = int(counts.get(sound_type, 0)) + 1
	return counts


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
		if input.has("x_offset"):
			note["x_offset"] = float(input["x_offset"])
		if input.has("pattern"):
			note["pattern"] = String(input["pattern"])
		normalized.append(note)
	return {
		"version": 2,
		"format": "2k_active_scan",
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
