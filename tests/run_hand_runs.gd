extends "res://tests/mapping_suite.gd"

const Runs = preload("res://scripts/gameplay/hand_runs.gd")
const Session = preload("res://scripts/gameplay/game_session.gd")
const Loader = preload("res://scripts/gameplay/chart_loader.gd")


func _sequence(size: int, interval: float) -> Array:
	var notes := []
	for i in size * 2:
		var n := hit(4.0 + interval * i, i % 2, 0.0, i)
		n.id = str(i)
		n.role = "KICK" if i < size else "SNARE"
		n.accent = i % size == 0
		notes.append(n)
	return notes


func _initialize() -> void:
	var options := Settings.PATTERN_OPTIONS.duplicate()
	options.merge({"difficulty": "extra", "hand_phrases": true, "min_same_lane_interval_ms": 145}, true)
	for size in [3, 4, 5]:
		for ms in [100, 125, 150]:
			var notes := _sequence(size, ms * 0.001)
			var result := Runs.apply(notes, options, ms * 0.004)
			check(result.longest == size, "Recognize %d+%d at %d ms" % [size, size, ms])
			var chart := {"duration_sec": 7.0, "notes": notes, "scan": {"passes": Loader.build_passes(7, 120, 0, 4)}}
			var session := Session.new(chart)
			var state := [false, false]
			for i in notes.size():
				var n: Dictionary = notes[i]
				check(n.lane == int(i >= size) and n.type == "tap" and n.pattern == "", "Individual taps per hand")
				check(i % size == 0 or n.x_offset > notes[i - 1].x_offset, "Diagonal within each half")
				check(is_equal_approx(n.time_sec, 4.0 + ms * 0.001 * i), "Retain musical timing")
				state[n.lane] = true
				var judgment := session.press_lane(n.lane, n.time_sec + (0.013 if i % 2 else -0.013), state)
				check(judgment.grade == "perfect" and judgment.note_id == n.id, "Hit each head once")
				state[n.lane] = false
				session.advance(n.time_sec + 0.04, state)
			check(session.perfect_count == notes.size() and session.million_score() == 1000000, "Full score")
			var held := Session.new(chart)
			held.press_lane(0, 4.0, [true, false])
			held.advance(7.0, [true, false])
			check(held.perfect_count == 1 and held.miss_count == notes.size() - 1, "A held key cannot play a run")
	var close := _sequence(4, 0.09)
	check(Runs.apply(close, options, 0.36).figures == 0, "Below fast profile minimum")
	var interrupted := _sequence(4, 0.12)
	interrupted[3].type = "hold"
	interrupted[3].duration_sec = 0.5
	check(Runs.apply(interrupted, options, 0.48).figures == 0, "Cannot rewrite a hold")
	options.difficulty = "mid"
	check(Runs.apply(_sequence(4, 0.15), options, 0.60).figures == 0, "No fast jacks in Mid")
	options.difficulty = "high"
	check(Runs.apply(_sequence(4, 0.12), options, 0.48).figures == 0, "Slower High limit")
	check(Runs.apply(_sequence(4, 0.15), options, 0.60).longest == 4, "Four attacks in High")
	finish("HAND RUNS")
