extends "res://tests/mapping_suite.gd"

const Support = preload("res://scripts/audio/layer_support.gd")
const Holds = preload("res://scripts/gameplay/hold_phrasing.gd")
const Session = preload("res://scripts/gameplay/game_session.gd")
const Loader = preload("res://scripts/gameplay/chart_loader.gd")
const Auto = preload("res://scripts/gameplay/autoplay.gd")


func _session(notes: Array) -> GameSession:
	for i in notes.size():
		notes[i].id = str(i)
	return Session.new({"duration_sec": 9.0, "notes": notes, "scan": {"passes": Loader.build_passes(9.0, 120, 0.0, 2.0)}})


func _check_layers() -> void:
	var body := PackedFloat32Array()
	body.resize(200)
	var mix := body.duplicate()
	mix.fill(0.78)
	for i in range(10, 15):
		body[i] = 0.96
	for i in range(50, 95):
		body[i] = 0.63
	body[70] = 0.0
	var a := {"duration_sec": 2.0, "bass_body_curve": body, "energy_curve": mix,
		"energy_frame_rate": 100.0, "energy_time_offset_sec": 0.02}
	a.support = Support.build(a)
	check(a.support.bass.size() == 1 and is_equal_approx(Support.bass_end(a, 0.52), 0.97),
		"Keep a short dip inside bass, stop when only treble remains")
	check(Support.bass_end(a, 0.12) == 0.12 and Support.bass_end(a, 0.8, true) == 0.8,
		"A short kick and a late unrelated attack cannot start a bass hold")
	var hits := [hit(0.52, 0), hit(0.72, 1), hit(1.04, 0)]
	check(not Holds._bass_hold(hits, 0, a, 0.5, 0.145, true), "Simplest phrase leaves a clear release")
	check(Holds._bass_hold(hits, 0, a, 0.5, 0.145, false) and is_equal_approx(hits[0].duration_sec, 0.375),
		"Keep the answer, leave recovery before the next same-hand attack")
	var clicks := PackedFloat32Array()
	clicks.resize(100)
	for i in range(0, 100, 25):
		clicks[i] = 1.0
	check(Generator._sustain_ratio(clicks, 100, 0, 0, 1, 0.04) == 0.0,
		"Energy average alone cannot license a transfer across silence")
	check(Generator._sustain_ratio(mix, 100, 0, 0, 1, 0.78) > 0.98, "Continuous sound supports a hold")


func _initialize() -> void:
	_check_layers()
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
	# The transfer survives projection, even if one side crosses a turn.
	audio.fast_turns = PackedFloat64Array([2.0, 2.5, 3.0, 3.5, 4.0])
	for t in [2.0, 2.1, 2.32]:
		var handoff := [hit(t, 0), hit(t + 0.25, 0), hit(3.1, 0)]
		check(Holds._transfer(handoff, 0, audio, 0.145, 0.5, true), "Transfer fits two real accents")
		var passes := Loader.build_passes(9.0, 120, 0.0, 1.0)
		check(Generator._lock_crossings(handoff, passes) == 1, "Count the actual pair")
		check(handoff[0].transfer_role == "out" and handoff[1].transfer_role == "in" and handoff[1].lane == 1, "Keep handoff links")
		check(handoff[0].pattern == ("lock" if t > 2.25 else ("" if t > 2.0 else "transfer")), "Only a crossing becomes automatic")
		check(handoff[1].pattern == ("lock" if t == 2.1 else ("" if t > 2.25 else "transfer")), "Receiving hand is timed when possible")
		var run := _session(handoff)
		Auto.new(run).advance(run, 9.0, [false, false])
		check(run.perfect_count == 3, "Timed release and new attack are playable")
	var dual := [hit(2.01, 0), hit(2.49, 1)]
	check(Holds._double(dual, 0, audio, 0.5, 0.145, true) and dual.size() == 3, "Two hands sustain a single strong sound")
	check(dual[0].duration_sec == dual[1].duration_sec and dual[0].duration_sec <= 0.3351, "Both hands free before next strike")
	var bed := {"groove": {"style": "layered"}, "musical_skeleton": []}
	for i in 32:
		var n := hit(i * 0.20, i % 2)
		n.phrase_id = i / 8
		n.role = "KICK" if i % 2 else "BASS"
		bed.musical_skeleton.append(n)
	check(Holds._lock_themes(bed).is_empty(), "Density alone cannot lead with locks")
	for i in range(0, 32, 8):
		bed.musical_skeleton[i].duration_sec = 0.62
	check(Holds._lock_themes(bed).size() == 4, "Repeated ringing calls and shorter answers support locks")
	audio.erase("fast_turns")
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
