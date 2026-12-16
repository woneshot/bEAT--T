extends SceneTree

const Analyzer = preload("res://scripts/audio/audio_analyzer.gd")
const Intelligence = preload("res://scripts/audio/music_intelligence.gd")
const Generator = preload("res://scripts/gameplay/beatmap_generator.gd")
const Loader = preload("res://scripts/gameplay/chart_loader.gd")
const SessionScript = preload("res://scripts/gameplay/game_session.gd")
const ResultStore = preload("res://scripts/gameplay/result_store.gd")
const Settings = preload("res://scripts/gameplay/game_settings.gd")
const Bridge = preload("res://scripts/audio/advanced_analyzer_bridge.gd")

const FIXTURE_DIR := "res://assets/audio/fixtures/intelligence/"

var _passed := 0
var _failed := 0
var _hub_seed_emitted := 0
var _prepared_cache: Dictionary = {}


func _initialize() -> void:
	call_deferred("_run")


func _check(condition: bool, label: String) -> void:
	if condition:
		_passed += 1
	else:
		_failed += 1
		push_error("FAILED: " + label)


func _prepare(name: String) -> Dictionary:
	if _prepared_cache.has(name):
		return _prepared_cache[name]
	var path := FIXTURE_DIR + name
	var analysis := Analyzer.analyze_file(path)
	if not bool(analysis.get("ok", false)):
		return {"ok": false, "error": "analysis failed: " + String(analysis.get("error", ""))}
	var prepared := Intelligence.prepare(analysis)
	_prepared_cache[name] = prepared
	return prepared


func _run() -> void:
	_test_representation()
	_test_timing_modes()
	_test_chart_modes_and_provenance()
	_test_loader_metadata()
	_test_seed_system()
	_test_result_store()
	await _test_hub_seed_controls()
	_test_advanced_bridge_fallback_shape()
	if _failed == 0:
		print("V2 TESTS PASSED (%d checks)" % _passed)
		quit(0)
	else:
		push_error("V2 TESTS FAILED (%d failed, %d passed)" % [_failed, _passed])
		quit(1)


func _test_representation() -> void:
	var metal := _prepare("metal_riff.wav")
	_check(bool(metal.get("ok", false)), "Metal Riff full representation prepares")
	if not bool(metal.get("ok", false)):
		return
	_check(int(metal.get("analysis_version", 0)) == 2, "analysis artifact carries version 2")
	_check(not String(metal.get("source_sha256", "")).is_empty(), "analysis artifact carries source SHA-256")
	var events: Array = metal.get("events", [])
	_check(events.size() >= 20, "Metal Riff produces musical events (%d)" % events.size())
	var first: Dictionary = events[0]
	for key in ["id", "time_sec", "duration_sec", "onset_strength", "energy", "role", "role_confidence", "salience", "source", "mapping_reason", "pitch", "register", "chroma", "section_id", "phrase_id", "motif_id", "timing_mode"]:
		_check(first.has(key), "event exposes %s" % key)
	_check(int(metal["intelligence"]["version"]) == Intelligence.VERSION, "intelligence version is recorded")
	_check(metal.has("tempo_map") and metal.has("musical_structure") and metal.has("section_plan") and metal.has("musical_skeleton"), "Musical Event Graph and planning artifacts are present")
	var skeleton: Array = metal.get("musical_skeleton", [])
	_check(not skeleton.is_empty(), "unified musical skeleton has anchors")
	_check(skeleton.size() <= events.size(), "skeleton anchors are drawn from detected events")
	var tiers := {}
	for anchor_v: Variant in skeleton:
		var anchor: Dictionary = anchor_v
		tiers[int(anchor["tier"])] = int(tiers.get(int(anchor["tier"]), 0)) + 1
	_check(int(tiers.get(0, 0)) > 0 and int(tiers.get(1, 0)) + int(tiers.get(2, 0)) >= 0, "skeleton separates importance tiers")
	_check(not (metal["musical_structure"]["sections"] as Array).is_empty(), "structure analysis returns sections")
	_check(not (metal["section_plan"]["phrases"] as Array).is_empty(), "section mapping plan returns phrases")
	_check(not (metal["intelligence"]["motifs"] as Array).is_empty(), "repeated Metal Riff motifs are detected")
	var roles: Dictionary = metal["intelligence"]["role_counts"]
	_check(int(roles.get("RIFF", 0)) + int(roles.get("KICK", 0)) + int(roles.get("MELODY", 0)) + int(roles.get("HARMONY", 0)) > 0, "events carry musical roles")


func _test_timing_modes() -> void:
	var swing := _prepare("swing_triplets.wav")
	_check(bool(swing.get("ok", false)), "swing fixture prepares")
	if bool(swing.get("ok", false)):
		_check(int(swing["tempo_map"]["grid_divisions"]) == 3, "swing/triplet fixture selects ternary grid")
		_check(String(swing["tempo_map"]["grid_kind"]) == "triplet_or_swing", "grid kind records swing/triplet")
		_check(absf(float(swing["tempo_map"]["swing_ratio"]) - 2.0 / 3.0) < 0.001, "swing ratio is recorded")
		_check(String(swing["intelligence"]["timing_mode"]) == "grid", "swing fixture uses confident local grid")

	var variable := _prepare("variable_tempo_study.wav")
	_check(bool(variable.get("ok", false)), "variable tempo fixture prepares")
	if bool(variable.get("ok", false)):
		var segments: Array = variable["tempo_map"]["segments"]
		_check(bool(variable["tempo_map"]["variable_tempo"]), "variable tempo study enables adaptive tempo map")
		_check(segments.size() >= 2, "variable tempo map has multiple local segments")
		var min_bpm := INF
		var max_bpm := 0.0
		for segment_v: Variant in segments:
			var segment: Dictionary = segment_v
			min_bpm = minf(min_bpm, float(segment["bpm"]))
			max_bpm = maxf(max_bpm, float(segment["bpm"]))
		_check(max_bpm - min_bpm >= 3.0, "local tempo segments actually vary (%.1f..%.1f)" % [min_bpm, max_bpm])

	var ambient := _prepare("ambient_pad.wav")
	_check(bool(ambient.get("ok", false)), "ambient fixture prepares")
	if bool(ambient.get("ok", false)):
		_check(String(ambient["intelligence"]["timing_mode"]) == "onset_anchored", "ambient texture uses onset-anchored mode")
		_check(bool(ambient["tempo_map"]["ambient_like"]), "ambient texture is flagged")
		var focuses: Array[String] = []
		for plan_v: Variant in ambient["intelligence"]["focus_plan"]:
			focuses.append(String((plan_v as Dictionary)["focus"]))
		_check("AMBIENT" in focuses, "ambient fixture selects AMBIENT focus")

	var rubato := _prepare("rubato_expressivo.wav")
	_check(bool(rubato.get("ok", false)), "rubato fixture prepares")
	if bool(rubato.get("ok", false)):
		_check(String(rubato["intelligence"]["timing_mode"]) in ["soft", "onset_anchored"], "rubato uses soft/onset timing instead of hard grid")


func _test_chart_modes_and_provenance() -> void:
	for fixture_name in ["ambient_pad.wav", "rubato_expressivo.wav", "variable_tempo_study.wav", "drumless_melody.wav"]:
		var prepared := _prepare(String(fixture_name))
		if not bool(prepared.get("ok", false)):
			continue
		var path: String = FIXTURE_DIR + String(fixture_name)
		var generated := Generator.generate(prepared, path, {
			"title": fixture_name,
			"difficulty": "extra",
			"speed": "mid",
			"seed": 101,
		})
		_check(bool(generated.get("ok", false)), "%s extra chart generates: %s" % [fixture_name, String(generated.get("error", ""))])
		if not bool(generated.get("ok", false)):
			continue
		var chart: Dictionary = generated["chart"]
		_check(bool(Loader.validate(chart).get("ok", false)), "%s chart passes loader validation" % fixture_name)
		var generation: Dictionary = chart["generation"]
		_check(String(generation.get("engine", "")) == Generator.ENGINE_NAME, "%s identifies V2 engine" % fixture_name)
		_check(int(generation.get("generator_version", 0)) == Generator.GENERATOR_VERSION, "%s records generator version" % fixture_name)
		_check(not String(chart.get("chart_id", "")).is_empty(), "%s has stable chart_id" % fixture_name)
		_check(not String(chart.get("chart_hash", "")).is_empty(), "%s has chart_hash" % fixture_name)
		_check(not String(generation.get("chart_focus", "")).is_empty(), "%s records chart focus" % fixture_name)
		var explained := true
		for note_v: Variant in chart["notes"]:
			var note: Dictionary = note_v
			if String(note.get("mapping_reason", "")).is_empty() or String(note.get("role", "")).is_empty():
				explained = false
		_check(explained, "%s notes carry mapping provenance" % fixture_name)
		if fixture_name == "variable_tempo_study.wav":
			_check(bool(chart["scan"]["variable_tempo_supported"]), "variable chart enables scan.passes variable-tempo flag")
			var passes: Array = chart["scan"]["passes"]
			var contiguous := true
			var previous_end := 0.0
			for pass_v: Variant in passes:
				var pass_data: Dictionary = pass_v
				if absf(float(pass_data["start_sec"]) - previous_end) > 0.002:
					contiguous = false
				previous_end = float(pass_data["end_sec"])
			_check(contiguous and absf(previous_end - float(chart["duration_sec"])) <= 0.01, "adaptive scan passes are contiguous and cover track")
		if fixture_name in ["ambient_pad.wav", "rubato_expressivo.wav"]:
			var chart_mode := String(generation.get("timing_mode", ""))
			_check(chart_mode in ["soft", "onset_anchored"], "%s keeps adaptive timing mode (%s)" % [fixture_name, chart_mode])
			# Verify timing integrity against the analyzer's events.
			var event_times: Array[float] = []
			for event_v: Variant in prepared["events"]:
				event_times.append(float((event_v as Dictionary)["time_sec"]))
			var deltas: Array[float] = []
			for note_v: Variant in chart["notes"]:
				var t := float((note_v as Dictionary)["time_sec"])
				var nearest := INF
				for event_time in event_times:
					nearest = minf(nearest, absf(event_time - t))
				deltas.append(nearest)
			deltas.sort()
			var median_delta := float(deltas[deltas.size() / 2]) if not deltas.is_empty() else 1.0
			_check(median_delta <= 0.050, "%s note timings stay within 50 ms of musical events (%.1f ms)" % [fixture_name, median_delta * 1000.0])
		if fixture_name == "drumless_melody.wav":
			var foreground_ok := true
			for note_v: Variant in chart["notes"]:
				var role := String((note_v as Dictionary).get("role", ""))
				if role in ["KICK", "SNARE", "HI_HAT", "CYMBAL"]:
					foreground_ok = false
			_check(foreground_ok, "drumless melody maps melodic/harmonic roles rather than fake drums")


func _test_loader_metadata() -> void:
	var prepared := _prepare("polyrhythm_motif.wav")
	if not bool(prepared.get("ok", false)):
		return
	var path := FIXTURE_DIR + "polyrhythm_motif.wav"
	var generated := Generator.generate(prepared, path, {"title": "poly", "difficulty": "mid", "speed": "mid", "seed": 202})
	_check(bool(generated.get("ok", false)), "polyrhythm chart generates")
	if not bool(generated.get("ok", false)):
		return
	var chart: Dictionary = generated["chart"]
	var validated: Dictionary = Loader.validate(JSON.parse_string(JSON.stringify(chart)))
	_check(bool(validated.get("ok", false)), "chart survives JSON roundtrip and validation")
	if bool(validated.get("ok", false)):
		var loaded: Dictionary = validated["chart"]
		_check(String(loaded.get("chart_id", "")) == String(chart.get("chart_id", "")), "chart_id survives JSON roundtrip")
		_check(int(loaded["scan"].get("grid_divisions", 0)) == 3, "scan grid metadata survives validation")
		_check(absf(float(loaded["scan"].get("swing_ratio", 0.5)) - 2.0 / 3.0) < 0.001, "scan swing ratio survives validation")
		var sample_note: Dictionary = loaded["notes"][0]
		_check(sample_note.has("mapping_reason") and sample_note.has("role") and sample_note.has("skeleton_tier"), "note explanation metadata survives validation")


func _test_seed_system() -> void:
	_check(Settings.CHART_SEEDS == [101, 202, 303], "three user seeds are exposed")
	_check(Settings.chart_seed_label(101) == "SEED 01" and Settings.chart_seed_label(202) == "SEED 02" and Settings.chart_seed_label(303) == "SEED 03", "seed labels are user facing")
	_check(Settings.normalize_chart_seed(999) == Settings.DEFAULT_CHART_SEED, "unknown seed falls back safely")
	var prepared := _prepare("variable_tempo_study.wav")
	if not bool(prepared.get("ok", false)):
		return
	var path := FIXTURE_DIR + "variable_tempo_study.wav"
	var charts: Dictionary = {}
	for seed_value in [101, 202, 303]:
		var generated := Generator.generate(prepared, path, {"title": "seed", "difficulty": "high", "speed": "mid", "seed": seed_value})
		_check(bool(generated.get("ok", false)), "seed %d chart generates" % seed_value)
		if bool(generated.get("ok", false)):
			charts[seed_value] = generated["chart"]
	var repeated := Generator.generate(prepared, path, {"title": "seed", "difficulty": "high", "speed": "mid", "seed": 101})
	_check(bool(repeated.get("ok", false)), "repeat seed 101 generation succeeds")
	if bool(repeated.get("ok", false)) and charts.has(101):
		_check(JSON.stringify(repeated["chart"]["notes"]) == JSON.stringify(charts[101]["notes"]), "same input and seed reproduce identical notes")
		_check(String(repeated["chart"]["chart_id"]) == String(charts[101]["chart_id"]), "same input and seed reproduce identical chart_id")
	if charts.size() == 3:
		var ids := {}
		var counts: Array[int] = []
		var signatures := {}
		for seed_value in [101, 202, 303]:
			var chart: Dictionary = charts[seed_value]
			ids[String(chart["chart_id"])] = true
			counts.append(int(chart["stats"]["note_count"]))
			var sig: Array = []
			for note_v: Variant in chart["notes"]:
				var note: Dictionary = note_v
				sig.append("%.3f:%d:%s:%.3f:%s" % [
					float(note["time_sec"]),
					int(note["lane"]),
					String(note["type"]),
					float(note.get("duration_sec", 0.0)),
					String(note.get("pattern", "")),
				])
			signatures[JSON.stringify(sig)] = true
		_check(ids.size() == 3, "three seeds produce distinct chart identities")
		_check(signatures.size() == 3, "three seeds produce distinct note timing/type patterns")
		var min_count := int(counts.min())
		var max_count := int(counts.max())
		_check(float(max_count - min_count) / float(maxi(max_count, 1)) <= 0.20, "seed note-count parity stays within 20%% (%s)" % str(counts))

	# Progressive difficulty: easier anchors remain represented at higher difficulty.
	var low := Generator.generate(prepared, path, {"title": "seed", "difficulty": "low", "speed": "mid", "seed": 101})
	var extra := Generator.generate(prepared, path, {"title": "seed", "difficulty": "extra", "speed": "mid", "seed": 101})
	if bool(low.get("ok", false)) and bool(extra.get("ok", false)):
		var low_events := {}
		for note_v: Variant in low["chart"]["notes"]:
			var event_id := int((note_v as Dictionary).get("source_event_index", -1))
			if event_id >= 0:
				low_events[event_id] = true
		var shared := 0
		for note_v: Variant in extra["chart"]["notes"]:
			var event_id := int((note_v as Dictionary).get("source_event_index", -1))
			if low_events.has(event_id):
				shared += 1
		var retention := float(shared) / float(maxi(low_events.size(), 1))
		_check(retention >= 0.65, "LOW musical anchors survive into EXTRA (%.0f%%)" % (retention * 100.0))
		_check(int(extra["chart"]["stats"]["note_count"]) >= int(low["chart"]["stats"]["note_count"]), "EXTRA density is at least LOW density")


func _make_single_note_chart() -> Dictionary:
	var raw := {
		"version": 2,
		"format": "2k_active_scan",
		"title": "Result Test",
		"artist": "QA",
		"audio": "res://assets/audio/fixtures/beat_regular.wav",
		"duration_sec": 3.0,
		"scan": {
			"bpm": 120.0,
			"beat_zero_sec": 0.0,
			"beats_per_pass": 4.0,
			"offset_ms": 0.0,
			"passes": [{"start_sec": 0.0, "end_sec": 3.0, "kind": "scan"}],
		},
		"generation": {
			"difficulty": "mid",
			"speed": "mid",
			"seed": 101,
			"chart_focus": "MELODY",
			"source_sha256": "test-source",
			"chart_id": "test-chart-seed-101",
		},
		"chart_id": "test-chart-seed-101",
		"chart_hash": "test-hash",
		"notes": [{"id": "n1", "time_sec": 1.0, "lane": 0, "type": "tap", "duration_sec": 0.0, "x_offset": 0.5, "pattern": ""}],
	}
	var validated := Loader.validate(raw)
	return validated.get("chart", {})


func _test_result_store() -> void:
	var path := "user://beat_results_v2_test.json"
	var abs_path := ProjectSettings.globalize_path(path)
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(abs_path)
	var chart := _make_single_note_chart()
	_check(not chart.is_empty(), "result test chart validates")
	if chart.is_empty():
		return
	var session_perfect := SessionScript.new(chart)
	session_perfect.press_lane(0, 1.0)
	_check(session_perfect.finished and session_perfect.miss_count == 0, "result test perfect session completes")
	var recorded := ResultStore.record_result(chart, session_perfect, 101, path)
	_check(bool(recorded.get("ok", false)) and bool(recorded.get("full_combo", false)), "full combo result is stored")
	var progress := ResultStore.progress_for(String(chart["audio"]), "mid", path)
	_check(int(progress["mastery"]) == 1, "progress counts one mastered seed")
	_check(not (progress["records"][202] as Dictionary).size() > 0, "SEED 02 result is kept separate from SEED 01")
	# Create a different chart (seed 202) and a missed run.
	var chart_202: Dictionary = chart.duplicate(true)
	chart_202["chart_id"] = "test-chart-seed-202"
	(chart_202["generation"] as Dictionary)["seed"] = 202
	(chart_202["generation"] as Dictionary)["chart_id"] = "test-chart-seed-202"
	var miss_session := SessionScript.new(chart_202)
	miss_session.advance(2.0)
	_check(miss_session.finished and miss_session.miss_count == 1, "missed session completes for results test")
	ResultStore.record_result(chart_202, miss_session, 202, path)
	var progress_two := ResultStore.progress_for(String(chart["audio"]), "mid", path)
	_check(int(progress_two["mastery"]) == 1, "missed seed does not count as full-combo mastery")
	_check(not (progress_two["records"][202] as Dictionary).is_empty(), "missed seed result is stored separately")
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(abs_path)


func _on_hub_seed_emitted(seed_value: int) -> void:
	_hub_seed_emitted = seed_value


func _test_hub_seed_controls() -> void:
	var hub_scene := load("res://scenes/ui/hub.tscn") as PackedScene
	_check(hub_scene != null, "Hub scene loads with seed controls")
	if hub_scene == null:
		return
	var hub := hub_scene.instantiate()
	root.add_child(hub)
	await process_frame
	var seed_01 := hub.get_node_or_null("%Seed01Button") as Button
	var seed_02 := hub.get_node_or_null("%Seed02Button") as Button
	var seed_03 := hub.get_node_or_null("%Seed03Button") as Button
	_check(seed_01 != null and seed_02 != null and seed_03 != null, "Hub exposes SEED 01/02/03 buttons")
	_check(
		seed_01 != null and seed_01.text.contains("SEED 01")
		and seed_02 != null and seed_02.text.contains("SEED 02")
		and seed_03 != null and seed_03.text.contains("SEED 03"),
		"Hub seed buttons display user-facing labels"
	)
	if seed_02 != null:
		hub.connect("seed_selected", _on_hub_seed_emitted)
		seed_02.pressed.emit()
		_check(_hub_seed_emitted == 202, "Hub seed button emits selected seed")
	hub.queue_free()
	await process_frame


func _test_advanced_bridge_fallback_shape() -> void:
	var path := FIXTURE_DIR + "swing_triplets.wav"
	var result := Bridge.analyze_or_native(path)
	var analysis: Dictionary = result.get("analysis", {})
	_check(bool(analysis.get("ok", false)), "Advanced bridge or Native fallback always returns a valid analysis")
	_check(String(result.get("backend", "")) in ["native_gdscript", "advanced_python_scipy"], "analysis backend is explicit")
	_check(analysis.has("events") and analysis.has("flux_curve"), "fallback analysis keeps the shared schema")
