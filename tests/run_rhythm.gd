extends SceneTree

const Tracker = preload("res://scripts/audio/beat_tracker.gd")
const Loader = preload("res://scripts/gameplay/chart_loader.gd")
const Music = preload("res://scripts/audio/music_intelligence.gd")
const Analyzer = preload("res://scripts/audio/audio_analyzer.gd")
const Generator = preload("res://scripts/gameplay/beatmap_generator.gd")

var checks := 0
var failures := 0


func _check(ok: bool, msg: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(msg)


func _initialize() -> void:
	for length in [0.5, 1.0, 2.0, 4.0]:
		for tail in [0.0, 0.0001, 0.0101, 0.0149, 0.0151]:
			var end: float = 0.123 + 40 * length + tail
			var passes := Loader.build_passes(end, 120, 0.123, 2 * length)
			_check(Loader._validate_passes(passes, end).ok and passes[-1].end_sec == end,
				"Complete scan including sub-frame tail")
	var events: Array[Dictionary] = []
	for i in 40:
		var t := 0.547 + i * 0.30
		events.append({"time_sec": t, "kick_ratio": 0.5, "kick_strength": 0.8,
			"confidence": 0.95, "energy": 0.6})
	_check(Tracker.infer(events, 13.0, 100).is_empty(), "An unaccented stream cannot force double tempo")
	for i in events.size():
		if i % 4 == 2:
			events[i].kick_strength = 1.9
		var t := float(events[i].time_sec)
		events[i].grid_position_sec = t + (0.014 if i % 2 else -0.014)
		events[i].timing_mode = "soft"
		events[i].quantization_error_sec = 0.014
	var model := Tracker.infer(events, 13, 100)
	_check(not model.is_empty() and model.downbeat == 2 and model.hypotheses.size() >= 2,
		"Independent accents and a pickup justify an octave correction")
	Tracker.quantize(events)
	for i in range(1, events.size()):
		_check(absf(events[i].grid_position_sec - events[i-1].grid_position_sec - 0.30) < 0.0001,
			"Quantization preserves pulse intervals")
	events[0].grid_position_sec = 0.56
	events[1].time_sec = 0.578
	events[1].grid_position_sec = 0.56
	Tracker.quantize(events)
	_check(events[0].grid_position_sec < events[1].grid_position_sec, "Two distinct attacks do not collapse")
	var path := "res://assets/audio/fixtures/intelligence/variable_tempo_study.wav"
	var a := Music.prepare(Analyzer.analyze_file(path))
	_check(a.tempo_map.variable_tempo and a.tempo_map.beats.size() >= 30, "Local beat scaffold")
	var c := Generator.generate(a, path, {"difficulty": "extra", "speed": "extra", "seed": 101})
	_check(c.ok, "Generate on local beat scaffold")
	if c.ok:
		for beat in a.tempo_map.beats:
			var closest := INF
			for pass_item in c.chart.scan.passes:
				closest = minf(closest, absf(beat.exact_time - pass_item.start_sec))
			_check(beat.local_period > 0 and closest < 0.001, "Scanner follows changing beat positions")
	print("RHYTHM: %d checks, %d failures" % [checks, failures])
	quit(int(failures > 0))
