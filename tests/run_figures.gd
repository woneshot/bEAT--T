extends "res://tests/mapping_suite.gd"

const Memory = preload("res://scripts/audio/groove_memory.gd")
const Figures = preload("res://scripts/gameplay/phrase_figures.gd")
const Session = preload("res://scripts/gameplay/game_session.gd")
const Auto = preload("res://scripts/gameplay/autoplay.gd")
const Loader = preload("res://scripts/gameplay/chart_loader.gd")


func _groups(count: int, gap: float) -> Array:
	var notes := []
	for j in count:
		var n := hit(2.0 + j * gap, j % 2, 0.0, j)
		n.intensity_stage = "peak"
		notes.append(n)
	return Figures._groups(notes, {"groove": {"step": gap, "phase": 2.0, "confidence": 0.9, "bass_phase": 0}, "musical_skeleton": []})


func _initialize() -> void:
	var blocks := [{"low": 0x11111111, "drum": 0x44444444, "lead": 0x22222222},
		{"low": 0x11111111, "drum": 0x44444444, "lead": 0x88888888},
		{"low": 0x22222222, "drum": 0x88888888, "lead": 0x22222222}]
	check(Memory._recall(blocks) == 1 and blocks[1].theme == 0, "A changed vocal does not erase repeated drums")
	check(blocks[1].lead_shared == 0 and blocks[2].theme == 2, "Avoid false vocal recurrence")
	for length in [5, 6]:
		for gap in [0.125, 0.25]:
			var groups := _groups(length, gap)
			check(Figures._staircase(groups, 0, "extra", "layered", 0) == length, "A clear run of five or six pairs")
			var notes := []
			for g: Dictionary in groups:
				var pair: Array = g.heads
				check(pair.size() == 2 and pair[0].lane != pair[1].lane, "Two different keys")
				check(is_equal_approx(pair[0].x_offset + pair[1].x_offset, 1.0), "Mirrored accent pair")
				for n: Dictionary in pair:
					n.id = str(notes.size())
					notes.append(n)
			var session := Session.new({"duration_sec": 6.0, "notes": notes, "scan": {"passes": Loader.build_passes(6.0, 120, 0, 1)}})
			var keys: Array[bool] = [false, false]
			Auto.new(session).advance(session, 6.0, keys)
			check(session.perfect_count == length * 2, "A fresh press for every pair")
	var short := _groups(6, 0.080)
	check(Figures._staircase(short, 0, "extra", "layered", 0) == 0, "Reject repeated pairs below hand limit")
	var run := _groups(5, 0.16)
	check(Figures._staircase(run, 0, "extra", "runs", 1) == 5, "Staircase into a pair")
	check(run[0].heads[0].lane == run[3].heads[0].lane and run[4].heads.size() == 2, "One-hand run resolves together")
	var refrain := _groups(13, 0.16)
	for j in refrain.size():
		refrain[j].primary = j % 3 == 0
		refrain[j].tick = floori(j / 3.0) * 4
	check(Figures._refrain(refrain, 0, "extra", "backbeat", 0.12) == 13, "Repeated three-stroke refrain")
	for i in 13:
		check(refrain[i].heads.size() == (2 if i % 3 == 0 else 1), "Pair, then two singles on the recorded attacks")
	finish("FIGURES")
