class_name ChartLoader
extends RefCounted

const Settings = preload("res://scripts/gameplay/game_settings.gd")

const SUPPORTED_VERSION := 2
const FORMAT_NAME := "2k_active_scan"


static func load_file(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return _failure("Chart file does not exist: %s" % path)
	var source := FileAccess.get_file_as_string(path)
	var parsed: Variant = JSON.parse_string(source)
	if parsed == null:
		return _failure("Chart file is not valid JSON: %s" % path)
	var result := validate(parsed)
	if bool(result["ok"]):
		result["path"] = path
	return result


static func validate(raw: Variant) -> Dictionary:
	if typeof(raw) != TYPE_DICTIONARY:
		return _failure("Chart root must be an object.")
	var input: Dictionary = raw
	var version := int(input.get("version", 0))
	if version == 1:
		return _failure("Legacy v1 charts are not supported. Regenerate or migrate them to 2-Key Active Scan v2.")
	if version != SUPPORTED_VERSION:
		return _failure("Unsupported chart version: %s." % str(version))
	if String(input.get("format", "")) != FORMAT_NAME:
		return _failure("Chart format must be '%s'." % FORMAT_NAME)

	var audio_path := String(input.get("audio", ""))
	if audio_path.is_empty():
		return _failure("Chart audio path is missing.")
	var duration_value: Variant = _as_float(input.get("duration_sec"))
	if duration_value == null or float(duration_value) <= 0.0:
		return _failure("Chart duration_sec must be greater than zero.")
	var duration_sec := float(duration_value)

	if typeof(input.get("scan")) != TYPE_DICTIONARY:
		return _failure("Chart scan configuration is missing.")
	var raw_scan: Dictionary = input["scan"]
	var bpm_value: Variant = _as_float(raw_scan.get("bpm"))
	if bpm_value == null or float(bpm_value) <= 0.0:
		return _failure("Scan bpm must be greater than zero.")
	var beat_zero_value: Variant = _as_float(raw_scan.get("beat_zero_sec", 0.0))
	var beats_per_pass_value: Variant = _as_float(raw_scan.get("beats_per_pass", Settings.SCAN_BEATS_PER_PASS))
	var offset_value: Variant = _as_float(raw_scan.get("offset_ms", 0.0))
	if beat_zero_value == null or float(beat_zero_value) < 0.0:
		return _failure("Scan beat_zero_sec is invalid.")
	if beats_per_pass_value == null or float(beats_per_pass_value) <= 0.0:
		return _failure("Scan beats_per_pass must be greater than zero.")
	if offset_value == null:
		return _failure("Scan offset_ms is invalid.")

	var scan := {
		"bpm": float(bpm_value),
		"beat_zero_sec": float(beat_zero_value),
		"beats_per_pass": float(beats_per_pass_value),
		"offset_ms": float(offset_value),
		"variable_tempo_supported": bool(raw_scan.get("variable_tempo_supported", false)),
	}
	if raw_scan.has("timing_mode"):
		scan["timing_mode"] = String(raw_scan.get("timing_mode", "grid"))
	if raw_scan.has("timing_confidence"):
		scan["timing_confidence"] = clampf(float(raw_scan.get("timing_confidence", 0.0)), 0.0, 1.0)
	if raw_scan.has("grid_divisions"):
		scan["grid_divisions"] = clampi(int(raw_scan.get("grid_divisions", 4)), 1, 24)
	if raw_scan.has("swing_ratio"):
		scan["swing_ratio"] = clampf(float(raw_scan.get("swing_ratio", 0.5)), 0.5, 0.8)
	if raw_scan.has("passes"):
		var passes_result := _validate_passes(raw_scan.get("passes"), duration_sec)
		if not bool(passes_result["ok"]):
			return _failure(String(passes_result["error"]))
		scan["passes"] = passes_result["passes"]
	else:
		scan["passes"] = build_passes(
			duration_sec,
			float(bpm_value),
			float(beat_zero_value),
			float(beats_per_pass_value)
		)

	if typeof(input.get("notes")) != TYPE_ARRAY:
		return _failure("Chart notes must be an array.")
	var raw_notes: Array = input["notes"]
	if raw_notes.is_empty():
		return _failure("Chart must contain at least one note.")

	var notes: Array[Dictionary] = []
	var ids: Dictionary = {}
	var last_time_by_lane: Dictionary = {}
	for index in raw_notes.size():
		var raw_note: Variant = raw_notes[index]
		if typeof(raw_note) != TYPE_DICTIONARY:
			return _failure("Note %d must be an object." % index)
		var input_note: Dictionary = raw_note
		var note_id := String(input_note.get("id", ""))
		if note_id.is_empty():
			return _failure("Note %d has no id." % index)
		if ids.has(note_id):
			return _failure("Duplicate note id: %s" % note_id)
		ids[note_id] = true

		var note_type := String(input_note.get("type", ""))
		if note_type not in ["tap", "hold"]:
			return _failure("Note %s has unsupported type '%s'; supported types are tap and hold." % [note_id, note_type])
		var time_value: Variant = _as_float(input_note.get("time_sec"))
		if time_value == null or float(time_value) < 0.0 or float(time_value) > duration_sec + 0.002:
			return _failure("Note %s has invalid time_sec." % note_id)
		var time_sec := float(time_value)
		var lane_value: Variant = _as_int(input_note.get("lane"))
		if lane_value == null or not GameRules.is_valid_lane(int(lane_value)):
			return _failure("Note %s has invalid lane." % note_id)
		var lane := int(lane_value)
		var duration_note_value: Variant = _as_float(input_note.get("duration_sec", 0.0))
		if duration_note_value == null or float(duration_note_value) < 0.0:
			return _failure("Note %s has invalid duration_sec." % note_id)
		var note_duration_sec := float(duration_note_value)
		if note_type == "hold":
			if note_duration_sec <= 0.0:
				return _failure("Hold note %s must have duration_sec > 0." % note_id)
			if time_sec + note_duration_sec > duration_sec + 0.002:
				return _failure("Hold note %s extends past the end of the track." % note_id)
		elif note_duration_sec > 0.0:
			return _failure("Tap note %s cannot have a hold duration." % note_id)
		if last_time_by_lane.has(lane) and absf(time_sec - float(last_time_by_lane[lane])) < 0.0005:
			return _failure("Lane %d contains a duplicate note at %.3f seconds." % [lane, time_sec])
		last_time_by_lane[lane] = time_sec
		var x_offset := 0.5
		if input_note.has("x_offset"):
			var x_offset_value: Variant = _as_float(input_note["x_offset"])
			if x_offset_value == null or float(x_offset_value) < 0.0 or float(x_offset_value) > 1.0:
				return _failure("Note %s has invalid x_offset; expected 0..1." % note_id)
			x_offset = float(x_offset_value)
		var pattern := ""
		if input_note.has("pattern"):
			if typeof(input_note["pattern"]) != TYPE_STRING:
				return _failure("Note %s has invalid pattern metadata." % note_id)
			pattern = String(input_note["pattern"])
			if pattern not in ["", "roll", "transfer", "independent", "lock"]:
				return _failure("Note %s has unknown pattern '%s'." % [note_id, pattern])

		var clean_note := {
			"id": note_id,
			"time_sec": time_sec,
			"lane": lane,
			"type": note_type,
			"duration_sec": note_duration_sec,
			"x_offset": x_offset,
			"pattern": pattern,
		}
		for metadata_key in [
			"strength", "energy", "low_ratio", "high_ratio", "raw_flux", "source_event_index", "spectral_index",
			"sustain_score", "role_confidence", "pitch", "quantization_error_sec", "timing_correction_sec",
		]:
			if input_note.has(metadata_key):
				var metadata_value: Variant = _as_float(input_note[metadata_key])
				if metadata_value != null:
					clean_note[metadata_key] = float(metadata_value)
		for integer_key in ["pitch_class", "skeleton_tier", "layer", "run_index", "run_length", "focus_match_tier", "motif_id", "seed", "bar_index", "phrase_id", "section", "theme"]:
			if input_note.has(integer_key):
				var integer_value: Variant = _as_int(input_note[integer_key])
				if integer_value != null:
					clean_note[integer_key] = int(integer_value)
		for string_key in [
			"role", "register", "figure", "transfer_role", "focus", "seed_profile", "timing_mode", "mapping_reason", "intensity_stage",
		]:
			if input_note.has(string_key):
				clean_note[string_key] = String(input_note[string_key])
		for bool_key in ["anchored"]:
			if input_note.has(bool_key):
				clean_note[bool_key] = bool(input_note[bool_key])
		if input_note.has("accent"):
			clean_note["accent"] = bool(input_note["accent"])
		notes.append(clean_note)

	notes.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var a_time := float(a["time_sec"])
		var b_time := float(b["time_sec"])
		if is_equal_approx(a_time, b_time):
			if int(a["lane"]) == int(b["lane"]):
				return String(a["id"]) < String(b["id"])
			return int(a["lane"]) < int(b["lane"])
		return a_time < b_time
	)

	var max_group_size := 1
	var group_size := 1
	for note_index in range(1, notes.size()):
		var current_time := float(notes[note_index]["time_sec"])
		var previous_time := float(notes[note_index - 1]["time_sec"])
		if absf(current_time - previous_time) < 0.001:
			group_size += 1
			max_group_size = maxi(max_group_size, group_size)
		else:
			group_size = 1

	var generation: Dictionary = (input.get("generation", {}) as Dictionary).duplicate(true) if typeof(input.get("generation", {})) == TYPE_DICTIONARY else {}
	var chart_id := String(input.get("chart_id", generation.get("chart_id", "")))
	var chart_hash := String(input.get("chart_hash", generation.get("chart_hash", "")))
	return {
		"ok": true,
		"error": "",
		"chart": {
			"version": SUPPORTED_VERSION,
			"format": FORMAT_NAME,
			"title": String(input.get("title", "Untitled Track")),
			"artist": String(input.get("artist", "Unknown Artist")),
			"audio": audio_path,
			"duration_sec": duration_sec,
			"scan": scan,
			"generation": generation,
			"chart_id": chart_id,
			"chart_hash": chart_hash,
			"notes": notes,
			"stats": {
				"note_count": notes.size(),
				"tap_count": notes.size() - _count_holds(notes),
				"hold_count": _count_holds(notes),
				"chord_count": _count_chords(notes),
				"max_chord_size": max_group_size,
				"pass_count": (scan["passes"] as Array).size(),
			},
		},
	}


static func build_passes(duration_sec: float, bpm: float, beat_zero_sec: float, beats_per_pass: float) -> Array[Dictionary]:
	var passes: Array[Dictionary] = []
	if duration_sec <= 0.0 or bpm <= 0.0 or beats_per_pass <= 0.0:
		return passes
	var pass_length := beats_per_pass * 60.0 / bpm
	# Keep pass boundaries on the musical beat grid: every beat_zero + k*pass_length
	# must be a pass boundary, even when a pass is shorter than the first downbeat.
	var phase := fposmod(beat_zero_sec, pass_length)
	if phase > 0.0005:
		passes.append({
			"start_sec": 0.0,
			"end_sec": minf(phase, duration_sec),
			"kind": "pre_roll",
		})
	var origin := phase if phase > 0.0005 else 0.0
	var index := 0
	while origin + index * pass_length < duration_sec - 0.015:
		var cursor := origin + index * pass_length
		var end_sec := minf(duration_sec, origin + (index + 1) * pass_length)
		if end_sec - cursor > 0.015:
			passes.append({
				"start_sec": cursor,
				"end_sec": end_sec,
				"kind": "scan",
			})
		index += 1
	if passes.is_empty():
		passes.append({"start_sec": 0.0, "end_sec": duration_sec, "kind": "scan"})
	# Absorb a sub-frame tail. Dropping it can leave 10–15 ms uncovered.
	passes[-1].end_sec = duration_sec
	return passes


static func _validate_passes(raw_passes: Variant, duration_sec: float) -> Dictionary:
	if typeof(raw_passes) != TYPE_ARRAY:
		return {"ok": false, "error": "Scan passes must be an array."}
	var input_passes: Array = raw_passes
	if input_passes.is_empty():
		return {"ok": false, "error": "Scan passes cannot be empty."}
	var passes: Array[Dictionary] = []
	var previous_end := 0.0
	for index in input_passes.size():
		if typeof(input_passes[index]) != TYPE_DICTIONARY:
			return {"ok": false, "error": "Pass %d must be an object." % index}
		var raw_pass: Dictionary = input_passes[index]
		var start_value: Variant = _as_float(raw_pass.get("start_sec"))
		var end_value: Variant = _as_float(raw_pass.get("end_sec"))
		if start_value == null or end_value == null:
			return {"ok": false, "error": "Pass %d has invalid boundaries." % index}
		var start_sec := float(start_value)
		var end_sec := float(end_value)
		if start_sec < 0.0 or end_sec <= start_sec:
			return {"ok": false, "error": "Pass %d must have end_sec > start_sec." % index}
		if absf(start_sec - previous_end) > 0.002:
			return {"ok": false, "error": "Pass %d is not contiguous." % index}
		passes.append({
			"start_sec": start_sec,
			"end_sec": end_sec,
			"kind": String(raw_pass.get("kind", "scan")),
		})
		previous_end = end_sec
	if absf(previous_end - duration_sec) > 0.01:
		return {"ok": false, "error": "Scan passes must cover the full track duration."}
	return {"ok": true, "passes": passes}


static func _count_chords(notes: Array[Dictionary]) -> int:
	var chords := 0
	var index := 0
	while index < notes.size():
		var group_time := float(notes[index]["time_sec"])
		var group_end := index + 1
		while group_end < notes.size() and absf(float(notes[group_end]["time_sec"]) - group_time) < 0.001:
			group_end += 1
		if group_end - index > 1:
			chords += 1
		index = group_end
	return chords


static func _count_holds(notes: Array[Dictionary]) -> int:
	var count := 0
	for note in notes:
		if String(note["type"]) == "hold":
			count += 1
	return count


static func _as_float(value: Variant) -> Variant:
	if typeof(value) != TYPE_INT and typeof(value) != TYPE_FLOAT:
		return null
	var number := float(value)
	if is_nan(number) or is_inf(number):
		return null
	return number


static func _as_int(value: Variant) -> Variant:
	var number: Variant = _as_float(value)
	if number == null or float(number) != floor(float(number)):
		return null
	return int(number)


static func _failure(message: String) -> Dictionary:
	return {"ok": false, "chart": {}, "error": message}
