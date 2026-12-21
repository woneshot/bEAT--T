extends "res://tests/mapping_suite.gd"

const Strain = preload("res://scripts/gameplay/strain_profile.gd")
const Analyzer = preload("res://scripts/audio/audio_analyzer.gd")


func _initialize() -> void:
	var singles := []
	var jacks := []
	for i in 16:
		singles.append(hit(3.0 + i * 0.125, i % 2))
		jacks.append(hit(3.0 + i * 0.125, (i >> 2) % 2))
	var a := Strain.measure(singles, [], "extra", 0.5, 6.0)
	var b := Strain.measure(jacks, [], "extra", 0.5, 6.0)
	check(b.strain_F > a.strain_F and b.short_term_fatigue > a.short_term_fatigue, "Finger recovery is nonlinear")
	check(b.windows.size() == 6 and b.windows[1].nps == 8.0 and b.windows[0].F == 8.0, "Sliding windows")
	check(b.min_hand_ms == 125 and b.impossible == 0, "A difficult input can still be valid")
	var reading := {"readable_sec": 0.70, "turn_rate": 1.25, "jumps": 0, "near_rows": 0, "close": 0}
	var ordinary := Generator.Rating.measure(singles, a, reading)
	var burst := Generator.Rating.measure(jacks, b, reading)
	check(burst.score > ordinary.score and burst.level <= 15, "Equal head counts may have different physical effort")
	var easier := Strain.measure(singles, [], "low", 0.5, 6)
	check(Generator.Rating.measure(singles, easier, reading) == ordinary, "Rating is independent of preset")
	var stagger := Strain.measure([hit(4, 0, 1), hit(4.25, 1), hit(5.1, 0)], [], "high", 0.5, 6.0)
	check(stagger.independent == 1 and stagger.release_strain > 0, "Independence and release costs")
	check(Strain.measure([hit(4, 0, 1), hit(4.2, 0)], [], "high", 0.5, 6).impossible == 1, "Occupied key")
	var path := "res://assets/audio/fixtures/beat_dense.wav"
	var source := Music.prepare(Analyzer.analyze_file(path))
	for level: String in Settings.DIFFICULTIES:
		for chart_seed: int in Settings.CHART_SEEDS:
			var reference := []
			var previous_count := 0
			for speed: String in Settings.allowed_speeds(level):
				var result := Generator.generate(source, path, {"difficulty": level, "seed": chart_seed, "speed": speed})
				check(result.ok, "Level and speed supported")
				if not result.ok:
					continue
				var chart: Dictionary = result.chart
				if reference.is_empty():
					reference = chart.notes
				var same: bool = reference.size() == chart.notes.size()
				var bounded := true
				for i in mini(reference.size(), chart.notes.size()):
					var n: Dictionary = chart.notes[i]
					var r: Dictionary = reference[i]
					same = same and n.time_sec == r.time_sec and n.duration_sec == r.duration_sec and n.lane == r.lane and n.type == r.type
					if n.type == "hold" and n.pattern != "lock":
						var pass_id := Generator._pass_index_for_time(chart.scan.passes, n.time_sec)
						bounded = bounded and n.time_sec + n.duration_sec <= chart.scan.passes[pass_id].end_sec + 0.000001
				check(same, "%s changes only projection at %s" % [level, speed])
				check(bounded, "Only automatic locks cross a turn")
				check(chart.stats.pass_count > previous_count, "Progressively shorter scans")
				previous_count = chart.stats.pass_count
				check(chart.generation.rating.level >= 1 and chart.generation.rating.level <= 15, "Provisional level available on every speed")
				check(chart.generation.layout.positions.size() == chart.notes.size(), "One placement per note")
				check(chart.generation.strain.impossible == 0, "No occupied key")
	finish("DIFFICULTY")
