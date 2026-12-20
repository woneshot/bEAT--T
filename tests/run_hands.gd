extends "res://tests/mapping_suite.gd"

const Hands = preload("res://scripts/gameplay/hand_planner.gd")


func _initialize() -> void:
	var options := {"double_interval_ms": 145.0}
	var music := []
	for i in 16:
		var n := hit(4.0 + i * 0.25, i % 2)
		n.role = "KICK" if (i >> 1) % 2 == 0 else "SNARE"
		music.append(n)
	var a := music.duplicate(true)
	var b := music.duplicate(true)
	var stats := Hands.optimize(a, options, 0.5)
	Hands.optimize(b, options, 0.5, 16)
	check(stats.changed == 1 and stats.doubles > 0, "Two recurring voices support doubles")
	check(a == b and stats.gain.voice > 0, "Stable optimum at widths 8 and 16")
	for i in a.size():
		check(a[i].time_sec == music[i].time_sec, "No timing edits")
		if i < 2 or i >= a.size() - 2:
			check(a[i].lane == music[i].lane, "Lock both edges")
		elif a[i].lane == a[i - 1].lane:
			check(a[i - 2].lane != a[i].lane and a[i - 1].role == a[i].role, "No jack or unrelated pair")
	for interval in [0.125, 0.16, 0.20]:
		var fast := music.duplicate(true)
		for i in fast.size():
			fast[i].time_sec = 4.0 + i * interval
		Hands.optimize(fast, {"double_interval_ms": 170.0}, 0.5)
		for i in range(1, fast.size()):
			check(fast[i].lane != fast[i - 1].lane or interval >= 0.17, "Respect level spacing")
	a = music.duplicate(true)
	a[2] = hit(4.5, 0, 1.6)
	a.insert(12, hit(7, 1))
	var locked := a.duplicate(true)
	Hands.optimize(a, options, 0.5)
	check(a == locked, "Do not change a held passage or chord")
	for n: Dictionary in music:
		n.role = "UNKNOWN"
	check(Hands.optimize(music, options, 0.5).changed == 0, "No unsupported doubles in an unvoiced stream")
	finish("HANDS")
