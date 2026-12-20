extends SceneTree

const Pulse = preload("res://scripts/audio/pulse_clock.gd")
const Timing = preload("res://scripts/gameplay/tap_timing.gd")
const Generator = preload("res://scripts/gameplay/beatmap_generator.gd")
const Analyzer = preload("res://scripts/audio/audio_analyzer.gd")
const Settings = preload("res://scripts/gameplay/game_settings.gd")

var checked := 0
var failures := 0


func _initialize() -> void:
	_test_clock()
	_test_patterns()
	_test_isolated()
	_test_files()
	print("TIMING: %d checks, %d failures" % [checked, failures])
	quit(int(failures > 0))


func _check(ok: bool, message: String) -> void:
	checked += 1
	if not ok:
		failures += 1
		push_error(message)


func _test_clock() -> void:
	# Sample positions are known independently of the analyzer and its hop.
	var rate := 22050.0
	var samples := PackedFloat32Array()
	var events := []
	var period := 60.0 / 137.53
	var origin := 1.317
	samples.resize(ceili((origin + 96 * period) * rate))
	for i in range(-1, 96):
		if i in [2, 23, 46]:
			continue
		var t := origin + (-0.5 if i < 0 else float(i)) * period
		samples[roundi(t * rate)] = 0.75
		events.append({"time_sec": t + 0.006 + (i % 3) * 0.001})
	for perturbation in [[0.0, 0.0], [0.0, 0.024], [0.04, 0.0]]:
		var tempo := {"bpm": 137.53 + perturbation[0], "beat_zero_sec": origin + perturbation[1]}
		var info := Pulse.refine(tempo, events, samples, rate)
		_check(info.applied and info.anchors == 93, "Ignore pickup and missing beats")
		_check(absf(tempo.beat_zero_sec - origin) < 1.0 / rate, "Keep intentional silence and fit phase")
		_check(absf((60 / tempo.bpm - period) * 95) < 1.0 / rate, "Fit period independently of phase")
	var original := {"bpm": 137.53, "beat_zero_sec": origin}
	for subset in [events.slice(0, 10), events.slice(15, 55), events.slice(40)]:
		var uncertain := original.duplicate()
		_check(not Pulse.refine(uncertain, subset, samples, rate).applied and uncertain == original,
			"Do not extrapolate a partial pulse across the track")
	for i in range(50, 80):
		var pos := roundi((origin + i * period) * rate)
		samples[pos] = 0.0
		samples[pos + 220] = 0.75
	var changing := original.duplicate()
	_check(not Pulse.refine(changing, events, samples, rate).applied and changing == original,
		"Reject a local phase change")
	samples.fill(0.0)
	_check(not Pulse.refine(changing, events, samples, rate).applied, "Silence supplies no anchors")


func _taps(times: Array) -> Array:
	var notes := []
	for i in times.size():
		notes.append({"time_sec": times[i], "lane": i % 2, "duration_sec": 0.0, "pattern": "",
			"type": "tap", "phrase_id": 0, "motif_id": 0, "accent": false, "quantization_error_sec": 0.009})
	return notes


func _run(notes: Array, peaks: Array) -> Dictionary:
	var passes: Array[Dictionary] = [{"start_sec": 0.0, "end_sec": 5.0}, {"start_sec": 5.0, "end_sec": 12.0}]
	var settings := Settings.PATTERN_OPTIONS.duplicate()
	settings.merge({"difficulty": "extra", "double_interval_ms": 145.0, "hand_phrases": true}, true)
	return Generator._refine_rhythm(notes, peaks, passes, settings, 0.5, 12.0)


func _test_patterns() -> void:
	for intervals in [[0.25], [0.5 / 3], [1.0 / 3, 1.0 / 6], [0.375, 0.125], [0.12]]:
		var times := [4.0]
		var peaks := []
		for i in 12:
			var t := float(times[-1])
			peaks.append([t + (0.018 if i % 2 else -0.012), 1.0, 2, 1])
			times.append(t + float(intervals[i % intervals.size()]))
		var notes := _taps(times)
		var evidence := peaks.duplicate(true)
		var stats := _run(notes, peaks)
		_check(stats.matches == 12 and stats.aligned == 0, "Evidence cannot distort " + str(intervals))
		_check(peaks == evidence, "Do not modify shared attack evidence")
		for i in notes.size():
			_check(notes[i].time_sec == times[i] and not notes[i].has("attack"), "Preserve original intervals")
	var chord := _taps([3.75, 4.0, 4.25, 4.25, 4.5, 4.75])
	var stats := _run(chord, [[4.02, 1, 2, 1], [4.23, 1, 2, 1], [4.51, 1, 2, 1]])
	_check(stats.aligned == 0 and chord[2].time_sec == chord[3].time_sec, "A chord does not split a run")
	_check(Timing.protected_groups(PackedFloat64Array([4.0, 4.13, 4.37, 4.7])).count(1) == 0,
		"Do not impose grid timing on free intervals")


func _test_isolated() -> void:
	var notes := _taps([3.01, 3.5, 4.99, 6.2, 7.2, 11.81])
	var stats := _run(notes, [[2.99, 1, 2, 1], [3.51, 0.2, 2, 1], [5.01, 1, 2, 1],
		[6.22, 1, 2, 1], [11.83, 1, 2, 1]])
	_check(stats.aligned == 2 and notes[3].time_sec == 6.22, "Isolated tap can still follow a strong attack")
	_check(notes[3].quantization_error_sec == 0.009 and is_equal_approx(notes[3].timing_correction_sec, 0.02),
		"Keep original error and signed movement")
	_check(notes[0].time_sec == 2.99 and notes[2].time_sec == 4.99 and notes[5].time_sec == 11.81,
		"Respect pass and end guards without losing early attacks")
	var hold := _taps([3.1, 3.82, 4.18])
	hold[0].type = "hold"
	hold[0].duration_sec = 0.92
	_check(_run(hold, [[4.15, 1, 2, 1]]).aligned == 0, "Respect non-adjacent release on the same hand")
	var close := _taps([4.0, 4.1, 4.25])
	_check(_run(close, [[4.03, 1, 2, 1]]).aligned == 0, "Protect global spacing")


func _test_files() -> void:
	for suffix in ["wav", "ogg", "mp3"]:
		var analysis := Analyzer.analyze_file("res://assets/audio/fixtures/beat_regular." + suffix)
		_check(analysis.ok and absf(analysis.bpm - 120.0) < 0.001, "Regular fixture tempo " + suffix)
		if suffix != "wav":
			_check(analysis.analysis_rate == 44100.0, "Canonical stream rate " + suffix)
	for name in ["swing_triplets", "rubato_expressivo", "variable_tempo_study"]:
		var analysis := Analyzer.analyze_file("res://assets/audio/fixtures/intelligence/" + name + ".wav")
		_check(analysis.ok and not analysis.pulse_fit.applied, "Preserve nonuniform fixture " + name)
