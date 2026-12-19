extends SceneTree

const Analyzer = preload("res://scripts/audio/audio_analyzer.gd")
const Music = preload("res://scripts/audio/music_intelligence.gd")
const RATE := 22050
var checks := 0
var failures := 0


func _check(value: bool, message: String) -> void:
	checks += 1
	if not value:
		failures += 1
		push_error(message)


func _click(samples: PackedFloat32Array, time: float, gain: float, frequency: float) -> void:
	var offset := roundi(time * RATE)
	for j in int(0.035 * RATE):
		var t := float(j) / RATE
		samples[offset + j] += gain * cos(TAU * frequency * t) * exp(-110.0 * t)


func _analyze(samples: PackedFloat32Array) -> Dictionary:
	return Analyzer._analyze_samples(samples, RATE, float(samples.size()) / RATE, "", "wav", RATE, -1.0)


func _initialize() -> void:
	var samples := PackedFloat32Array()
	samples.resize(RATE * 9)
	_check(_analyze(samples).events.is_empty(), "No attacks in digital silence")
	_click(samples, 3.55, 0.6, 1000)
	_check(_analyze(samples).events.size() == 1, "Do not suppress an isolated impact")
	samples.fill(0)
	var expected := []
	for i in 24:
		var t := 0.65 + i * 0.31
		var quiet := i >= 8 and i < 16
		_click(samples, t, 0.035 if quiet else 0.55, 800)
		expected.append(t)
		if i % 4 == 0:
			_click(samples, t + 0.046, 0.025 if quiet else 0.45, 800)
			expected.append(t + 0.046)
		elif i % 4 == 3:
			_click(samples, t + 0.010, 0.022 if quiet else 0.25, 5300)
	var raw := _analyze(samples)
	var prepared := Music.prepare(raw)
	_check(raw.events.size() == expected.size(), "Separate repeated hits and merge layers")
	_check(raw.events == _analyze(samples).events, "Deterministic acoustic evidence")
	for i in mini(prepared.events.size(), expected.size()):
		var e: Dictionary = prepared.events[i]
		_check(e.event_id == i and absf(e.time_sec - expected[i]) < 0.005, "Onset index and timing %d" % i)
		_check(e.onset_time == e.perceptual_time and e.sample_position == roundi(e.onset_time * RATE)
			and e.peak_time >= e.onset_time and e.attack_duration >= 0.0 and e.estimated_end_time >= e.time_sec,
			"Coherent timing metadata")
		_check(e.band_distribution.size() == 5 and e.source_detector_mask > 0
			and e.rhythmic_context.has("beat") and not e.role_confidences.is_empty()
			and not e.salience_class.is_empty(), "Explainable source and context")
		for key in ["prominence", "confidence", "salience", "percussive_score", "harmonic_score", "sustain_score"]:
			_check(is_finite(e[key]) and e[key] >= 0.0 and e[key] <= 1.0, "Finite " + key)
	var rng := RandomNumberGenerator.new()
	rng.seed = 773
	for j in samples.size():
		samples[j] = rng.randf_range(-0.01, 0.01)
	_check(_analyze(samples).events.is_empty(), "Reject a steady noise bed")
	var inverted := PackedVector2Array([Vector2(0.8, -0.8)])
	_check(Analyzer._cancelled_stereo(inverted), "Inverted stereo fallback")
	_check(not Analyzer._cancelled_stereo(PackedVector2Array([Vector2(.4, .6)])), "Preserve regular stereo")
	var bass := PackedFloat32Array()
	bass.resize(RATE * 6)
	for j in bass.size():
		bass[j] = 0.4 * sin(TAU * 83.0 * j / RATE)
	for j in 16:
		_click(bass, 1.0 + j * 0.25, 0.085, 7350)
	var features := Analyzer._extract_features(bass, RATE)
	var full := Analyzer.AttackDetector.detect(features, bass, RATE)
	var broad := Analyzer.AttackDetector.detect(features, bass, RATE, false)
	_check(full.peaks.size() == 16 and broad.peaks.size() < full.peaks.size(), "Independent high-band evidence")
	print("EVENTS: %d checks, %d failures. Hats over bass, broadband %d, multiband %d." %
		[checks, failures, broad.peaks.size(), full.peaks.size()])
	quit(int(failures > 0))
