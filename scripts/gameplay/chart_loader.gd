class_name ChartLoader
extends RefCounted

const SUPPORTED_VERSION := 1


static func load_file(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return _failure("Chart file does not exist: %s" % path)
	var source := FileAccess.get_file_as_string(path)
	var parsed: Variant = JSON.parse_string(source)
	if parsed == null:
		return _failure("Chart file is not valid JSON: %s" % path)
	var chart := validate(parsed)
	if not chart["ok"]:
		return chart
	chart["path"] = path
	return chart


static func validate(raw: Variant) -> Dictionary:
	if typeof(raw) != TYPE_DICTIONARY:
		return _failure("Chart root must be an object.")
	var input: Dictionary = raw
	if int(input.get("version", 0)) != SUPPORTED_VERSION:
		return _failure("Unsupported chart version.")
	if typeof(input.get("audio")) != TYPE_STRING or String(input["audio"]).is_empty():
		return _failure("Chart audio path is missing.")
	var bpm := float(input.get("bpm", 0.0))
	if bpm <= 0.0:
		return _failure("Chart bpm must be greater than zero.")
	var approach_ms := float(input.get("approach_ms", 1100.0))
	if approach_ms <= 0.0:
		return _failure("Chart approach_ms must be greater than zero.")
	if typeof(input.get("notes")) != TYPE_ARRAY:
		return _failure("Chart notes must be an array.")

	var notes: Array[Dictionary] = []
	var ids: Dictionary = {}
	var raw_notes: Array = input["notes"]
	if raw_notes.is_empty():
		return _failure("Chart must contain at least one note.")

	for index in raw_notes.size():
		var raw_note: Variant = raw_notes[index]
		if typeof(raw_note) != TYPE_DICTIONARY:
			return _failure("Note %d must be an object." % index)
		var note: Dictionary = raw_note
		var note_id := String(note.get("id", ""))
		if note_id.is_empty():
			return _failure("Note %d has no id." % index)
		if ids.has(note_id):
			return _failure("Duplicate note id: %s" % note_id)
		ids[note_id] = true

		var note_type := String(note.get("type", ""))
		if not GameRules.NOTE_TYPES.has(note_type):
			return _failure("Note %s has unsupported type %s." % [note_id, note_type])
		var time_ms_value: Variant = _as_int(note.get("time_ms"))
		if time_ms_value == null or int(time_ms_value) < 0:
			return _failure("Note %s has invalid time_ms." % note_id)
		var time_ms := int(time_ms_value)
		var cell_value: Variant = _as_cell(note.get("cell"))
		if cell_value == null:
			return _failure("Note %s has invalid cell." % note_id)

		var clean_note := {
			"id": note_id,
			"type": note_type,
			"time_ms": time_ms,
			"cell": cell_value as Vector2i,
		}
		if note_type == "space_hold" or note_type == "mouse_hold":
			var end_value: Variant = _as_int(note.get("end_ms"))
			if end_value == null or int(end_value) <= time_ms:
				return _failure("Hold note %s must end after its start." % note_id)
			clean_note["end_ms"] = int(end_value)
		elif note_type == "drag":
			var points_result := _validate_drag_points(note_id, time_ms, note.get("points"))
			if not points_result["ok"]:
				return _failure(points_result["error"])
			clean_note["points"] = points_result["points"]
		notes.append(clean_note)

	notes.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if int(a["time_ms"]) == int(b["time_ms"]):
			return String(a["id"]) < String(b["id"])
		return int(a["time_ms"]) < int(b["time_ms"])
	)

	return {
		"ok": true,
		"chart": {
			"version": SUPPORTED_VERSION,
			"audio": String(input["audio"]),
			"bpm": bpm,
			"offset_ms": float(input.get("offset_ms", 0.0)),
			"approach_ms": approach_ms,
			"notes": notes,
		},
		"error": "",
	}


static func _validate_drag_points(note_id: String, start_ms: int, raw_points: Variant) -> Dictionary:
	if typeof(raw_points) != TYPE_ARRAY:
		return {"ok": false, "error": "Drag note %s points must be an array." % note_id}
	var input_points: Array = raw_points
	if input_points.size() < 2:
		return {"ok": false, "error": "Drag note %s needs at least two points." % note_id}

	var points: Array[Dictionary] = []
	var previous_time := -1
	var previous_cell := Vector2i(-99, -99)
	for point_index in input_points.size():
		var raw_point: Variant = input_points[point_index]
		if typeof(raw_point) != TYPE_DICTIONARY:
			return {"ok": false, "error": "Drag note %s has an invalid point." % note_id}
		var point: Dictionary = raw_point
		var time_value: Variant = _as_int(point.get("time_ms"))
		var cell_value: Variant = _as_cell(point.get("cell"))
		if time_value == null or cell_value == null:
			return {"ok": false, "error": "Drag note %s has an invalid point." % note_id}
		var point_time := int(time_value)
		var point_cell := cell_value as Vector2i
		if point_time <= previous_time:
			return {"ok": false, "error": "Drag note %s times must increase." % note_id}
		if point_index == 0 and point_time != start_ms:
			return {"ok": false, "error": "Drag note %s first point must match time_ms." % note_id}
		if point_index > 0:
			var delta := (point_cell - previous_cell).abs()
			if maxi(delta.x, delta.y) > 1 or delta == Vector2i.ZERO:
				return {"ok": false, "error": "Drag note %s cells must be adjacent." % note_id}
		points.append({"time_ms": point_time, "cell": point_cell})
		previous_time = point_time
		previous_cell = point_cell
	return {"ok": true, "points": points}


static func _as_int(value: Variant) -> Variant:
	if typeof(value) != TYPE_INT and typeof(value) != TYPE_FLOAT:
		return null
	var number := float(value)
	if is_nan(number) or is_inf(number) or number != floor(number):
		return null
	return int(number)


static func _as_cell(value: Variant) -> Variant:
	if typeof(value) != TYPE_ARRAY:
		return null
	var parts: Array = value
	if parts.size() != 2:
		return null
	var column_value: Variant = _as_int(parts[0])
	var row_value: Variant = _as_int(parts[1])
	if column_value == null or row_value == null:
		return null
	var cell := Vector2i(int(column_value), int(row_value))
	if not GameRules.is_valid_cell(cell):
		return null
	return cell


static func _failure(message: String) -> Dictionary:
	return {"ok": false, "chart": {}, "error": message}
