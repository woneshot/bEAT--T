extends "res://tests/mapping_suite.gd"

const Plan = preload("res://scripts/audio/performance_plan.gd")
const Arranger = preload("res://scripts/gameplay/performance_arranger.gd")


func _initialize() -> void:
	var parts := []
	# Three returns, separated by a sparse verse and a fast but quieter fill.
	for verse in 3:
		for j in 5:
			var power := [0.23, 0.57, 1.0, 0.95, 0.90][j] as float
			var rate := [1.25, 7.0, 5.0, 4.0, 5.25][j] as float
			var t := float(verse * 20 + j * 4)
			parts.append({"start": t, "end": t + 4, "span": 4, "energy": power, "bass": power,
				"returning": verse > 0, "rate": rate, "attacks": rate * 0.7})
	Plan._assign(parts)
	for verse in 3:
		var offset := verse * 5
		check(parts[offset].tier == "B", "Base level")
		check(parts[offset + 1].tier == "A", "Fast buildup below chorus")
		for j in range(2, 5):
			check(parts[offset + j].tier == ("SSS" if verse == 2 else "S"), "Sustained chorus across repeated phrases")
		check(parts[offset + 4].transition == (verse < 2), "Detect real exit")
	var anchors := []
	for i in 32:
		var t := i * 0.5
		for a: Dictionary in [event(t), event(t + (0.09 if i < 16 else 0.25), "VOCAL")]:
			a.masked = false
			a.tier = 2
			a.priority = 0.55
			a.support = 0.65
			anchors.append(a)
	var pulse := Plan._pulse(anchors, 0.5)
	Plan._voices(parts, anchors, pulse)
	check(parts[0].focus == "drums" and parts[1].focus == "drums", "Stay with drums for four bars of loose vocal")
	check(parts[2].focus == "mixed" and parts[3].focus == "mixed", "Reintroduce a voice aligned to drums")
	check(Arranger._rank(anchors[0], "drums") > Arranger._rank(anchors[1], "drums"), "Bass drum beats loose voice")
	check(Arranger._rank(anchors[33], "mixed") > Arranger._rank(anchors[1], "mixed"), "Tight vocal beats loose voice")
	var groups := [{"type": "hold", "duration": 3.0, "time": 9.0, "pattern": "lock", "source_event_index": 0},
		{"type": "tap", "duration": 0.0, "time": 10.0, "pattern": "roll"},
		{"type": "hold", "duration": 2.0, "time": 19.0, "pattern": "lock"}]
	Arranger._prune_sustains(groups, parts, [event(9.0)], 0.5, Settings.PATTERN_OPTIONS)
	check(groups[0].type == "tap" and groups[1].pattern == "", "A brief onset cannot swallow the drop")
	check(groups[2].type == "hold", "Preserve the transition to a quiet part")
	var a := [{"time_sec": 5.0, "bar_index": 2, "phrase_id": 1}]
	var peaks := [[4.75, 0.9, 0, 3], [4.97, 1.0, 2, 3], [4.75, 0.9, 1, 1]]
	check(Arranger._attack(peaks, 0, parts[2], a, 0).time == 4.75, "Recover an independent attack")
	check(Arranger._attack(peaks, 1, parts[2], a, 0).is_empty(), "No duplicate of a nearby event")
	check(Arranger._attack(peaks, 2, parts[2], a, 0).is_empty(), "Reject one-band noise")
	finish("DYNAMICS")
