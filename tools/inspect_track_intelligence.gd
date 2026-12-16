extends SceneTree

# Developer diagnostic: inspect the V2 interpretation of one track.
# Usage:
#   godot --headless --path . --script res://tools/inspect_track_intelligence.gd -- \
#       --track=res://assets/audio/real_test/voxel_revolution.mp3

const Analyzer = preload("res://scripts/audio/audio_analyzer.gd")
const Intelligence = preload("res://scripts/audio/music_intelligence.gd")


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var track_path := "res://assets/audio/fixtures/intelligence/variable_tempo_study.wav"
	var details := false
	for raw_arg: Variant in OS.get_cmdline_user_args():
		var arg := String(raw_arg)
		if arg.begins_with("--track="):
			track_path = arg.trim_prefix("--track=")
		elif arg == "--details":
			details = true
	var analysis := Analyzer.analyze_file(track_path)
	if not bool(analysis.get("ok", false)):
		push_error(String(analysis.get("error", "analysis failed")))
		quit(1)
		return
	var prepared := Intelligence.prepare(analysis)
	var info: Dictionary = prepared["intelligence"]
	var timing: Dictionary = prepared["tempo_map"]
	print("TRACK: %s" % track_path)
	print("BEAT ZERO: %.4f" % float(analysis.get("beat_zero_sec", 0.0)))
	print("BPM %.2f -> grid %s (%d) mode %s conf %.3f variable=%s" % [
		float(timing["bpm"]),
		String(timing["grid_kind"]),
		int(timing["grid_divisions"]),
		String(timing["overall_mode"]),
		float(timing["confidence"]),
		str(timing["variable_tempo"]),
	])
	print("GLOBAL ALIGN: ", timing["global_alignment"])
	print("LOCAL TEMPO: min %.2f max %.2f spread %.3f conf %.2f" % [
		float(timing.get("local_bpm_min", 0.0)),
		float(timing.get("local_bpm_max", 0.0)),
		float(timing.get("local_bpm_spread", 0.0)),
		float(timing.get("local_mean_confidence", 0.0)),
	])
	var local_windows: Array[Dictionary] = []
	if details:
		local_windows = Intelligence._estimate_local_tempo_windows(
			prepared["events"],
			float(prepared["duration_sec"]),
			float(timing["bpm"]),
			float(prepared["beat_zero_sec"]),
			int(timing["grid_divisions"])
		)
	for local_v: Variant in local_windows:
		var local: Dictionary = local_v
		print("  LOCAL WINDOW %.1f-%.1fs bpm %.2f conf %.2f" % [
			float(local["start_sec"]),
			float(local["end_sec"]),
			float(local["bpm"]),
			float(local["confidence"]),
		])
	if details and not local_windows.is_empty():
		var first_local_events: Array[Dictionary] = []
		var local_start := float((local_windows[0] as Dictionary)["start_sec"])
		var local_end := float((local_windows[0] as Dictionary)["end_sec"])
		for event_v: Variant in prepared["events"]:
			var event: Dictionary = event_v
			var t := float(event["time_sec"])
			if t >= local_start - 0.05 and t <= local_end + 0.05:
				first_local_events.append(event)
		for probe_bpm in [98.0, 105.0, 110.0, 115.0, 120.0, 125.0, 128.0, 134.0]:
			var probe_phase := Intelligence._beat_phase_for_bpm(first_local_events, probe_bpm)
			var probe_align := Intelligence._grid_alignment_in_range(
				first_local_events,
				probe_bpm,
				float(probe_phase["phase_sec"]),
				(3 if int(timing["grid_divisions"]) == 3 else 2),
				local_start - 0.1,
				local_end + 0.1
			)
			print("    PROBE %.0f: align %.3f ioi %.3f coh %.3f" % [
				probe_bpm,
				float(probe_align["alignment_score"]),
				Intelligence._ioi_period_score(first_local_events, probe_bpm),
				float(probe_phase["coherence"]),
			])
		print("    DIRECT BEST: ", Intelligence._best_local_tempo(
			first_local_events,
			float(timing["bpm"]),
			float(prepared["beat_zero_sec"]),
			(3 if int(timing["grid_divisions"]) == 3 else 2),
			local_start,
			local_end
		))
	if details:
		for divisions in [3, 4, 6]:
			print("  GRID %d: %s" % [
				divisions,
				str(Intelligence._grid_alignment(
					prepared["events"],
					float(timing["bpm"]),
					float(timing["beat_zero_sec"]),
					divisions
				)),
			])
	print("ROLES: ", info["role_counts"])
	print("SECTIONS:")
	for section: Dictionary in info["sections"]:
		print("  %s [%d..%d] %.1f-%.1fs %s energy %.2f density %.2f perc %.2f focus %s" % [
			String(section["label"]),
			int(section["start_bar"]),
			int(section["end_bar"]),
			float(section["start_sec"]),
			float(section["end_sec"]),
			String(section["function"]),
			float(section["energy"]),
			float(section["density"]),
			float(section["percussive_share"]),
			String(section["dominant_focus"]),
		])
	print("FOCUS PLAN:")
	for plan: Dictionary in info["focus_plan"]:
		print("  phrase %02d sec %d -> %s / %s conf %.2f scores %s" % [
			int(plan["phrase_id"]),
			int(plan["section_id"]),
			String(plan["focus"]),
			String(plan["secondary_focus"]),
			float(plan["confidence"]),
			str(plan["scores"]),
		])
	print("SEGMENTS (%d):" % (timing["segments"] as Array).size())
	for segment_v: Variant in timing["segments"]:
		var segment: Dictionary = segment_v
		print("  %.2f-%.2fs bpm %.2f conf %.2f mode %s err %.1fms ratio %.2f" % [
			float(segment["start_sec"]),
			float(segment["end_sec"]),
			float(segment["bpm"]),
			float(segment["confidence"]),
			String(segment["mode"]),
			float(segment.get("mean_error_sec", 0.0)) * 1000.0,
			float(segment.get("within_40ms_ratio", 0.0)),
		])
	print("EVENT SAMPLE:")
	var shown := 0
	for event_v: Variant in prepared["events"]:
		var event: Dictionary = event_v
		if shown >= 12:
			break
		print("  %.2fs role %s conf %.2f sal %.2f band %s ratios k%.2f b%.2f m%.2f s%.2f a%.2f pitch %.0f reg %s perc %.2f" % [
			float(event["time_sec"]),
			String(event["role"]),
			float(event["role_confidence"]),
			float(event["salience"]),
			String(event.get("dominant_band", "")),
			float(event.get("kick_ratio", 0.0)),
			float(event.get("bass_ratio", 0.0)),
			float(event.get("melody_ratio", 0.0)),
			float(event.get("snare_ratio", 0.0)),
			float(event.get("air_ratio", 0.0)),
			float(event.get("pitch", -1.0)),
			String(event.get("register", "")),
			float(event.get("percussive_ratio", 0.0)),
		])
		shown += 1
	quit(0)
