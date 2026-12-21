extends SceneTree

# Developer-only. Write intermediate data outside res://, never ingest audio into Git.
const Bridge = preload("res://scripts/audio/advanced_analyzer_bridge.gd")
const Intelligence = preload("res://scripts/audio/music_intelligence.gd")
const Generator = preload("res://scripts/gameplay/beatmap_generator.gd")
const Settings = preload("res://scripts/gameplay/game_settings.gd")
const Autoplay = preload("res://scripts/gameplay/autoplay.gd")


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() != 1:
		printerr("Expected path to audit manifest")
		quit(2)
		return
	var manifest: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(args[0]))
	for id: String in manifest:
		var path: String = manifest[id]
		print("Measuring ", id)
		var data := _measure(path, id.begins_with("pulse_"), args[0].get_base_dir().path_join(id + ".bin"))
		var output := FileAccess.open(args[0].get_base_dir().path_join(id + ".json"), FileAccess.WRITE)
		if output == null or data.is_empty():
			quit(1)
			return
		output.store_string(JSON.stringify(data, "", false, true))
		output.close()
	quit()


func _measure(path: String, inject: bool, snapshot: String) -> Dictionary:
	var start := Time.get_ticks_usec()
	# Grammar 7 in Git predates the optional attack map in the working copy.
	var bridge: Script = Bridge
	var method := "analyze_for_chart" if bridge.has_method("analyze_for_chart") else "analyze_or_native"
	var replay := path.ends_with(".bin")
	var result: Dictionary
	if replay:
		var handle := FileAccess.open(path, FileAccess.READ)
		if handle == null:
			return {}
		var analysis: Dictionary = handle.get_var(false)
		path = analysis.path
		result = {"ok": analysis.ok, "analysis": analysis, "backend": analysis.analyzer_backend}
	else:
		result = bridge.call(method, path)
	if not result.ok:
		printerr(result.error)
		return {}
	var analyzed := Time.get_ticks_usec()
	var a := Intelligence.prepare(result.analysis)
	var prepared := Time.get_ticks_usec()
	# Optional developer-only snapshots let us compare downstream stages on
	# identical detector evidence. They never enter the game's cache.
	if OS.get_environment("BEAT_AUDIT_SNAPSHOT") == "1":
		var handle := FileAccess.open(snapshot, FileAccess.WRITE)
		if handle == null:
			return {}
		handle.store_var(result.analysis)
		handle.close()
	var data := {
		"snapshot_replay": replay,
		"engine": Engine.get_version_info().string, "grammar": Generator.GRAMMAR_VERSION,
		"backend": result.backend, "sha256": a.source_sha256, "duration": a.duration_sec,
		"mix_rate": AudioServer.get_mix_rate(), "bpm": a.bpm, "zero": a.beat_zero_sec,
		"analysis_rate": a.analysis_rate, "timing_version": a.get("timing_version", 0),
		"pulse_fit": a.get("pulse_fit", {}),
		"detection": a.get("detection", {}),
		"confidence": a.tempo_confidence, "mode": a.intelligence.timing_mode,
		"analysis_ms": (analyzed - start) / 1000.0, "prepare_ms": (prepared - analyzed) / 1000.0,
		"events": [], "attacks": a.get("attacks", []), "anchors": [], "charts": {},
	}
	data["tempo_source"] = a.tempo_map.get("source", "native")
	data["restored_onsets"] = a.tempo_map.get("restored_onsets", 0)
	data["variable"] = a.tempo_map.variable_tempo
	for event: Dictionary in a.events:
		data.events.append(event.time_sec)
	if inject:
		# Deliberately change just one estimate before MusicIntelligence.prepare.
		data.injected = {}
		for condition: String in ["reference", "phase", "tempo"]:
			var altered: Dictionary = result.analysis.duplicate()
			altered.bpm = 127.47 if condition == "tempo" else 127.37
			altered.beat_zero_sec = 1.274 if condition == "phase" else 1.237
			var sample := Generator.generate(altered, path, {"difficulty": "extra", "speed": "extra", "seed": 101})
			if not sample.ok:
				printerr(sample.error)
				return {}
			var passes := []
			for segment: Dictionary in sample.chart.scan.passes:
				passes.append(segment.start_sec)
			data.injected[condition] = {"passes": passes, "notes": _notes(sample.chart), "mode": sample.chart.scan.timing_mode}
	for anchor: Dictionary in a.musical_skeleton:
		if anchor.tier == 0 and anchor.time_sec >= Settings.INTRO_SECONDS and anchor.time_sec <= a.duration_sec - Generator.END_GUARD_SEC:
			data.anchors.append(anchor.time_sec)
	var without := a.duplicate()
	# Isolate timing corrections. Removing all peaks would also remove played accents.
	without.timing_attacks = []
	for difficulty: String in Settings.DIFFICULTIES:
		for seed_value: int in Settings.CHART_SEEDS:
			for speed: String in Settings.allowed_speeds(difficulty):
				var key := "%s/%s/%d" % [difficulty, speed, seed_value]
				var options := {"seed": seed_value, "difficulty": difficulty, "speed": speed}
				var before := Time.get_ticks_usec()
				var generated := Generator.generate(a, path, options)
				var elapsed := (Time.get_ticks_usec() - before) / 1000.0
				if not generated.ok:
					data.charts[key] = {"error": generated.error}
					continue
				var chart: Dictionary = generated.chart
				var pass_id := 0
				for note: Dictionary in chart.notes:
					if note.type != "hold" or note.pattern == "lock":
						continue
					while pass_id + 1 < chart.scan.passes.size() and note.time_sec >= chart.scan.passes[pass_id].end_sec - 0.0005:
						pass_id += 1
					if note.time_sec + note.duration_sec > chart.scan.passes[pass_id].end_sec + 0.000001:
						printerr("Timed release crosses scan turn at ", note.time_sec)
						return {}
				var repeat := Generator.generate(a, path, options)
				var row := {
					"ms": elapsed, "hash": chart.chart_hash, "id": chart.chart_id,
					"repeat": repeat.ok and repeat.chart.chart_id == chart.chart_id and repeat.chart.notes == chart.notes,
					"notes": _notes(chart), "rhythm": chart.generation.get("rhythm", {}),
					"memory": chart.generation.get("performance_memory", {}),
					"layers": chart.generation.get("layers", {}),
					"transfers": chart.generation.transfer_pair_count,
					"rating": chart.generation.rating,
					"quality": chart.generation.quality,
					"readability": chart.generation.layout.readability,
					"strain": chart.generation.strain.short_term_fatigue,
					"impossible": chart.generation.strain.impossible,
					"figures": chart.notes.map(func(n: Dictionary): return n.get("figure", "")),
				}
				if difficulty in ["high", "extra"] and speed in ["fast", "extra"] and not data.attacks.is_empty():
					# Compare the same pre-repair heads. Record every insertion explicitly
					# so an unrelated dropped or extra group still fails the timing audit.
					row.restored = []
					for index in chart.notes.size():
						if String(chart.notes[index].get("mapping_reason", "")).begins_with("restored_"):
							row.restored.append(index)
					var control := Generator.generate(without, path, options.merged({"disable_repair": true}))
					if not control.ok:
						printerr(control.error)
						return {}
					row.control = _notes(control.chart)
				if key == "extra/extra/101":
					row["passes"] = chart.scan.passes.map(func(p: Dictionary): return p.start_sec)
					row["structure"] = chart.notes.map(func(n: Dictionary):
						return [n.get("phrase_id", -1), n.get("skeleton_tier", 9),
							n.get("mapping_reason", ""), n.x_offset, n.get("accent", false)])
					var session := GameSession.new(chart)
					var keys: Array[bool] = [false, false]
					Autoplay.new(session).advance(session, a.duration_sec + 1.0, keys)
					row.autoplay = session.million_score()
				data.charts[key] = row
	return data


func _notes(chart: Dictionary) -> Array:
	var rows := []
	for note: Dictionary in chart.notes:
		rows.append([note.time_sec, note.lane, note.duration_sec, note.pattern,
			int(note.get("source_event_index", -1)), note.get("motif_id", -1),
			note.get("bar_index", -1), note.get("timing_mode", ""), note.get("role", "")])
	return rows
