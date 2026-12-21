extends "res://tests/mapping_suite.gd"

const Critic = preload("res://scripts/gameplay/chart_critic.gd")
const Repair = preload("res://scripts/gameplay/local_repair.gd")
const Loader = preload("res://scripts/gameplay/chart_loader.gd")


func _chart(notes: Array) -> Dictionary:
	for i in notes.size():
		notes[i].id = str(i)
	return {"notes": notes, "duration_sec": 5.0, "scan": {"passes": Loader.build_passes(5.0, 120.0, 0.0, 2.0)},
		"generation": {"difficulty": "extra", "strain": {"impossible": 0}}}


func _check_issue(c: Dictionary, reason: String) -> void:
	var result := Critic.inspect(c, {}, true)
	check(not result.ok and result.error.reason == reason, "Expected hard error " + reason)


func _integrity() -> void:
	for value in [NAN, INF, -INF, "2"]:
		var c := _chart([hit(0.5, 0)])
		c.notes[0].time_sec = value
		_check_issue(c, "invalid_time")
		c.notes[0].time_sec = 0.5
		c.notes[0].duration_sec = value
		_check_issue(c, "invalid_time")
	for n in [hit(-0.1, 0), hit(0.4, 1, -0.1), hit(4.5, 0, 0.6)]:
		_check_issue(_chart([n]), "out_of_bounds_or_unsorted")
	_check_issue(_chart([hit(0.2, 2)]), "invalid_hand")
	_check_issue(_chart([hit(0.2, 0), hit(0.2, 1), hit(0.2, 0)]), "duplicate_command")
	_check_issue(_chart([hit(0.1, 0, 0.6), hit(0.3, 1), hit(0.5, 0)]), "occupied_hand")
	_check_issue(_chart([hit(0.1, 0, 0.6), hit(0.7, 0)]), "occupied_hand")
	var c := _chart([hit(0.6, 0, 1.35), hit(0.7, 1)])
	_check_issue(c, "release_beyond_turn")
	c.notes[0].pattern = "lock"
	check(Critic.inspect(c, {}).ok, "A lock can pass the turn while the other hand plays")
	c.scan.passes[1].start_sec += 0.03
	_check_issue(c, "broken_pass")
	c = _chart([hit(0.3, 0), hit(0.6, 1)])
	c.notes[1].id = "0"
	_check_issue(c, "invalid_id")


func _example() -> Dictionary:
	var key := event(1.5)
	key.merge({"tier": 0, "phrase_id": 0, "event_id": 0, "on_pulse": true, "accent": true})
	return {"duration_sec": 5.0, "bpm": 120.0, "events": [key], "musical_skeleton": [key],
		"attacks": [[1.493, 0.95, 0, 3]], "performance_plan": [{"start": 0.0, "end": 5.0,
		"active": true, "transition": false, "kind": "peak", "focus": "drums"}]}


func _repair() -> void:
	var original := [hit(0.5, 0), hit(1.0, 1), hit(2.0, 1), hit(2.5, 0)]
	var notes := original.duplicate(true)
	var options := Settings.PATTERN_OPTIONS.duplicate()
	options.difficulty = "extra"
	var a := _example()
	var result := Repair.apply(notes, a, options, 0.5, true)
	check(result.restored == 1 and result.pulse == 1 and result.tried == 2, "Compare the original with both hands")
	check(notes.size() == 5 and notes[2].lane == 0 and notes[2].time_sec == 1.5, "Restore the detected attack at source time")
	check(notes.slice(0, 2) + notes.slice(3) == original, "Do not rewrite the context")
	var replay := original.duplicate(true)
	check(Repair.apply(replay, a, options, 0.5, true) == result and replay == notes, "Deterministic bounded pass")
	check(Repair.apply(notes, a, options, 0.5).restored == 0, "A covered attack is not repeated")
	for mode in ["low", "no_attack", "masked", "unsteady", "custom", "occupied", "roll"]:
		var input := original.duplicate(true)
		var config := options.duplicate()
		var audio := _example()
		match mode:
			"low": config.difficulty = "low"
			"no_attack": audio.attacks = []
			"masked": audio.musical_skeleton[0].masked = true
			"unsteady": audio.tempo_map = {"variable_tempo": true}
			"custom": config.custom_fingers = true
			"occupied":
				input[0] = hit(0.5, 0, 1.25)
				input[1] = hit(1.0, 1, 0.75)
			"roll": input[1].pattern = "roll"
		var before := input.duplicate(true)
		check(Repair.apply(input, audio, config, 0.5).restored == 0 and input == before, "Preserve " + mode)


func _diagnostics() -> void:
	var a := _example()
	var chart := _chart([hit(1.5, 0, 0.0, 0), hit(1.5, 1, 0.0, 0), hit(2.1, 0)])
	var small := Critic.inspect(chart, a)
	var full := Critic.inspect(chart, a, true)
	check(full.ok and full.info == small.info and full.counts == small.counts, "Trace is observational")
	check(not small.has("notes") and not small.has("warnings"), "No per-note history in normal play")
	check(full.info.groups == 2 and full.info.supported == 1 and full.info.chords == 1, "A chord has one audible onset")
	check(full.notes.size() == 3 and full.notes[0].source_sec == 1.5, "Trace reaches the source")
	check(full.counts.weak_attack_support == 1 and full.warnings[0].affected_notes == [2], "Warn with concrete note indices")
	for key in ["time_sec", "severity", "reason", "features", "confidence", "possible_repair"]:
		check(full.warnings[0].has(key), "Trace field " + key)
	chart = _chart([hit(0.5, 0), hit(2.5, 1)])
	var gap := Critic.inspect(chart, a, true)
	check(gap.info.accents.isolated_misses == 1 and gap.omitted[0].event == 0, "Report skipped musical evidence")


func _initialize() -> void:
	_integrity()
	_repair()
	_diagnostics()
	finish("CRITIC")
