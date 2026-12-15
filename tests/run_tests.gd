extends SceneTree

const Rules = preload("res://scripts/gameplay/game_rules.gd")
const Loader = preload("res://scripts/gameplay/chart_loader.gd")
const SessionScript = preload("res://scripts/gameplay/game_session.gd")

var _passed := 0
var _failed := 0


func _initialize() -> void:
	_test_rules()
	_test_chart_loader()
	_test_taps_and_misses()
	_test_holds()
	_test_drags()
	_test_scoring()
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
	_check(Rules.PLAYFIELD_RECT == Rect2(240.0, 135.0, 1440.0, 810.0), "central 75% playfield rect")
	_check(Rules.cell_center(Vector2i(0, 0)) == Vector2(285.0, 180.0), "first cell center")
	_check(Rules.cell_center(Vector2i(15, 8)) == Vector2(1635.0, 900.0), "last cell center")
	_check(Rules.judge_delta(0.0) == "perfect", "zero delta is perfect")
	_check(Rules.judge_delta(-45.0) == "perfect", "perfect negative boundary")
	_check(Rules.judge_delta(45.0) == "perfect", "perfect positive boundary")
	_check(Rules.judge_delta(45.1) == "good", "just outside perfect is good")
	_check(Rules.judge_delta(-90.0) == "good", "good negative boundary")
	_check(Rules.judge_delta(90.0) == "good", "good positive boundary")
	_check(Rules.judge_delta(-90.1) == "miss", "outside good is miss")
	_check(Rules.rank_for_accuracy(98.0) == "S+", "S+ rank boundary")
	_check(Rules.rank_for_accuracy(95.0) == "S", "S rank boundary")
	_check(Rules.rank_for_accuracy(90.0) == "A", "A rank boundary")
	_check(Rules.rank_for_accuracy(80.0) == "B", "B rank boundary")
	_check(Rules.rank_for_accuracy(69.99) == "D", "D rank")


func _test_chart_loader() -> void:
	var result: Dictionary = Loader.load_file("res://assets/charts/prototype.json")
	_check(bool(result["ok"]), "prototype chart loads: %s" % result["error"])
	if result["ok"]:
		var chart: Dictionary = result["chart"]
		_check((chart["notes"] as Array).size() >= 20, "prototype chart has content")
		_check(String(chart["audio"]).ends_with("click_120bpm.wav"), "prototype audio path")

	var invalid_cell := _raw_chart([{"id": "a", "type": "space_tap", "time_ms": 1000, "cell": [16, 0]}])
	_check(not bool(Loader.validate(invalid_cell)["ok"]), "reject out-of-bounds cell")

	var invalid_hold := _raw_chart([{"id": "a", "type": "mouse_hold", "time_ms": 1000, "end_ms": 1000, "cell": [4, 4]}])
	_check(not bool(Loader.validate(invalid_hold)["ok"]), "reject zero-length hold")

	var invalid_drag := _raw_chart([{
		"id": "a",
		"type": "drag",
		"time_ms": 1000,
		"cell": [1, 1],
		"points": [
			{"time_ms": 1000, "cell": [1, 1]},
			{"time_ms": 1200, "cell": [4, 4]},
		],
	}])
	_check(not bool(Loader.validate(invalid_drag)["ok"]), "reject non-adjacent drag")


func _test_taps_and_misses() -> void:
	var space_session: RefCounted = SessionScript.new(_raw_chart([
		{"id": "space", "type": "space_tap", "time_ms": 1000, "cell": [4, 4]},
	]))
	space_session.advance(1000.0, Vector2.ZERO, false, true, true, false, 16.0)
	_check(space_session.score == 1000, "space tap perfect")
	_check(space_session.combo == 1 and space_session.finished, "space tap completes chart")

	var mouse_session: RefCounted = SessionScript.new(_raw_chart([
		{"id": "mouse", "type": "mouse_tap", "time_ms": 1000, "cell": [4, 4]},
	]))
	mouse_session.advance(1060.0, Rules.cell_center(Vector2i(4, 4)), true, false, false, true, 16.0)
	_check(mouse_session.score == 500 and mouse_session.good_count == 1, "mouse tap good judgment")

	var far_session: RefCounted = SessionScript.new(_raw_chart([
		{"id": "mouse", "type": "mouse_tap", "time_ms": 1000, "cell": [4, 4]},
	]))
	far_session.advance(1000.0, Vector2.ZERO, true, false, false, true, 16.0)
	_check(not far_session.finished and far_session.score == 0, "off-target click is ignored")
	far_session.advance(1091.0, Vector2.ZERO, false, false, false, false, 16.0)
	_check(far_session.miss_count == 1 and far_session.finished, "late note becomes miss")


func _test_holds() -> void:
	var hold_session: RefCounted = SessionScript.new(_raw_chart([
		{"id": "hold", "type": "space_hold", "time_ms": 1000, "end_ms": 2000, "cell": [4, 4]},
	]))
	hold_session.advance(1000.0, Vector2.ZERO, false, true, true, false, 10.0)
	for time_ms in range(1010, 1920, 10):
		hold_session.advance(float(time_ms), Vector2.ZERO, false, true, false, false, 10.0)
	_check(hold_session.finished and hold_session.perfect_count == 1, "space hold completes")

	var early_session: RefCounted = SessionScript.new(_raw_chart([
		{"id": "hold", "type": "space_hold", "time_ms": 1000, "end_ms": 2000, "cell": [4, 4]},
	]))
	early_session.advance(1000.0, Vector2.ZERO, false, true, true, false, 10.0)
	early_session.advance(1400.0, Vector2.ZERO, false, false, false, false, 400.0)
	_check(early_session.miss_count == 1 and early_session.finished, "very early hold release is miss")

	var mouse_hold: RefCounted = SessionScript.new(_raw_chart([
		{"id": "hold", "type": "mouse_hold", "time_ms": 1000, "end_ms": 2000, "cell": [4, 4]},
	]))
	var center := Rules.cell_center(Vector2i(4, 4))
	mouse_hold.advance(1000.0, center, true, false, false, true, 10.0)
	for time_ms in range(1010, 1920, 10):
		mouse_hold.advance(float(time_ms), center, true, false, false, false, 10.0)
	_check(mouse_hold.finished and mouse_hold.perfect_count == 1, "mouse hold completes")

	var partial_hold: RefCounted = SessionScript.new(_raw_chart([
		{"id": "hold", "type": "space_hold", "time_ms": 1000, "end_ms": 2000, "cell": [4, 4]},
	]))
	partial_hold.advance(1000.0, Vector2.ZERO, false, true, true, false, 10.0)
	partial_hold.advance(1550.0, Vector2.ZERO, false, false, false, false, 550.0)
	_check(partial_hold.good_count == 1 and partial_hold.combo == 1, "release after half gives good")


func _test_drags() -> void:
	var drag_note := {
		"id": "drag",
		"type": "drag",
		"time_ms": 1000,
		"cell": [4, 4],
		"points": [
			{"time_ms": 1000, "cell": [4, 4]},
			{"time_ms": 1250, "cell": [5, 4]},
			{"time_ms": 1500, "cell": [5, 5]},
		],
	}
	var drag_session: RefCounted = SessionScript.new(_raw_chart([drag_note]))
	drag_session.advance(1000.0, Rules.cell_center(Vector2i(4, 4)), true, false, false, true, 10.0)
	drag_session.advance(1250.0, Rules.cell_center(Vector2i(5, 4)), true, false, false, false, 250.0)
	drag_session.advance(1500.0, Rules.cell_center(Vector2i(5, 5)), true, false, false, false, 250.0)
	_check(drag_session.finished and drag_session.perfect_count == 3, "drag chain completes as three units")
	_check(drag_session.score == 3000, "drag nodes each contribute score")

	var broken_drag: RefCounted = SessionScript.new(_raw_chart([drag_note]))
	broken_drag.advance(1000.0, Rules.cell_center(Vector2i(4, 4)), true, false, false, true, 10.0)
	broken_drag.advance(1100.0, Rules.cell_center(Vector2i(4, 4)), false, false, false, false, 100.0)
	_check(broken_drag.finished and broken_drag.miss_count == 2 and broken_drag.combo == 0, "drag release misses remainder")


func _test_scoring() -> void:
	var session: RefCounted = SessionScript.new(_raw_chart([
		{"id": "a", "type": "space_tap", "time_ms": 1000, "cell": [4, 4]},
		{"id": "b", "type": "space_tap", "time_ms": 1500, "cell": [5, 4]},
		{"id": "c", "type": "space_tap", "time_ms": 2000, "cell": [6, 4]},
		{"id": "d", "type": "space_tap", "time_ms": 2500, "cell": [7, 4]},
	]))
	session.advance(1000.0, Vector2.ZERO, false, true, true, false, 16.0)
	session.advance(1500.0, Vector2.ZERO, false, true, true, false, 16.0)
	session.advance(2060.0, Vector2.ZERO, false, true, true, false, 16.0)
	session.advance(2500.0, Vector2.ZERO, false, true, true, false, 16.0)
	_check(session.perfect_count == 3 and session.good_count == 1, "mixed judgments counted")
	_check(session.score == 3500, "mixed score")
	_check(session.combo == 4 and session.max_combo == 4, "combo counts good and perfect")
	_check(is_equal_approx(session.accuracy(), 87.5), "normalized accuracy")
	_check(session.rank() == "B", "rank from accuracy")


func _raw_chart(notes: Array) -> Dictionary:
	var normalized_notes: Array = []
	for raw_note: Dictionary in notes:
		var note: Dictionary = raw_note.duplicate(true)
		note["cell"] = Vector2i(int(note["cell"][0]), int(note["cell"][1]))
		if String(note["type"]) == "drag":
			for point: Dictionary in note["points"]:
				point["cell"] = Vector2i(int(point["cell"][0]), int(point["cell"][1]))
		normalized_notes.append(note)
	return {
		"version": 1,
		"audio": "res://assets/audio/placeholder/click_120bpm.wav",
		"bpm": 120,
		"offset_ms": 0,
		"approach_ms": 1100,
		"notes": normalized_notes,
	}
