extends "res://tests/mapping_suite.gd"

const Holds = preload("res://scripts/gameplay/hold_phrasing.gd")
const Session = preload("res://scripts/gameplay/game_session.gd")
const Loader = preload("res://scripts/gameplay/chart_loader.gd")
const Auto = preload("res://scripts/gameplay/autoplay.gd")


func _session(notes: Array) -> GameSession:
	for i in notes.size():
		notes[i].id = str(i)
	return Session.new({"duration_sec": 9.0, "notes": notes, "scan": {"passes": Loader.build_passes(9.0, 120, 0.0, 2.0)}})


func _initialize() -> void:
	var curve := PackedFloat32Array()
	curve.resize(900)
	curve.fill(0.6)
	var audio := {"duration_sec": 9.0, "events": [], "harmonic_curve": curve, "energy_frame_rate": 100.0}
	var opts := Settings.PATTERN_OPTIONS.duplicate()
	opts.merge({"difficulty": "extra", "double_interval_ms": 145, "custom_fingers": false, "hand_phrases": true}, true)
	for count in [4, 5, 6]:
		for pedal in [false, true]:
			var plan := [{"kind": "rest", "end": 8.0, "transition": false, "active": false, "theme": int(pedal)}]
			var notes := []
			for i in count:
				notes.append(hit(1.0 + i * 0.5, i % 2))
			var result := Holds.apply(notes, audio, opts, 0.5, plan)
			check(result["pedals" if pedal else "relays"] == 1, "Schedule one complete phrase")
			var release := [0.0, 0.0]
			for j in count:
				var n: Dictionary = notes[j]
				check(n.time_sec == 1.0 + j * 0.5 and n.pattern == "lock", "Original half-second accents")
				check(n.time_sec - release[n.lane] >= 0.139, "Time to re-press")
				if j > 0:
					check(n.time_sec < release[1 - n.lane], "The opposite lock is sounding")
				release[n.lane] = n.time_sec + n.duration_sec
			var session := _session(notes)
			var keys: Array[bool] = [false, false]
			Auto.new(session).advance(session, 9.0, keys)
			check(session.perfect_count == count and session.million_score() == 1000000, "A full chain is playable")
			session = _session(notes)
			session.advance(0.9, [true, true])
			session.advance(8.8, [true, true])
			check(session.perfect_count == 2 and session.miss_count == count - 2, "Two held keys cannot farm a chain")
	var pulse := [hit(2.0, 0), hit(2.2, 1), hit(2.6, 0), hit(2.8, 1), hit(3.0, 0)]
	var live := [{"kind": "peak", "end": 9.0, "transition": false, "active": true, "theme": 0}]
	var result := Holds.apply(pulse, audio, opts, 0.5, live)
	check(result.responses == 1 and pulse[0].pattern == "lock" and pulse[1].type == "hold", "Sustained lead and timed answer")
	check(pulse.size() == 5 and pulse[2].lane == pulse[3].lane and pulse[3].lane == pulse[4].lane, "Free hand continues its three hits")
	var dry := [hit(2.0, 0), hit(2.2, 1), hit(2.6, 0), hit(2.8, 1)]
	curve.fill(0.0)
	check(Holds.apply(dry, audio, opts, 0.5, live).responses == 0, "No single sustained line over silence")
	curve.fill(0.5)
	for i in range(300, 900):
		curve[i] = 0.0
	var last := [hit(2.0, 0)]
	var end := [{"kind": "peak", "end": 3.2, "transition": true, "active": true, "theme": 0}]
	check(Holds.apply(last, audio, opts, 0.5, end).dual == 1 and last.size() == 2, "Two locks at cadence")
	check(absf(last[0].duration_sec - 1.0) < 0.015 and last[1].duration_sec == last[0].duration_sec, "Tail stops at actual decay")
	var zero := _session([hit(0.0, 0, 0.5)])
	zero.press_lane(0, -0.08, [true, false])
	zero.advance(0.02, [true, false])
	zero.advance(0.5, [false, false])
	check(zero.perfect_count == 1, "Prepare the first hold before audio zero")
	finish("HOLD PHRASING")
