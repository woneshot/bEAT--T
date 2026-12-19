extends RefCounted

# Optional local evidence. Never replace the scan tempo or its pass boundaries.
const SCRIPT := "res://tools/attack_map.py"
const CACHE := "user://attack_maps"


static func for_track(path: String, analysis: Dictionary) -> Array:
	var seconds := float(analysis.get("duration_sec", 0.0))
	if seconds < 20 or OS.get_environment("BEAT_ATTACK_MAP") == "0" or not FileAccess.file_exists(SCRIPT):
		return []
	var source := String(analysis.get("source_sha256", ""))
	if source.length() != 64 or not source.is_valid_hex_number(false):
		return []
	var folder := ProjectSettings.globalize_path(CACHE)
	if DirAccess.make_dir_recursive_absolute(folder) != OK:
		return []
	var cache := folder.path_join(source + "_" + FileAccess.get_sha256(SCRIPT).left(16) + ".json")
	if FileAccess.file_exists(cache):
		var cached := _read(cache, seconds)
		if not cached.is_empty():
			return cached
	var python := OS.get_environment("BEAT_PYTHON").strip_edges()
	if python.is_empty():
		python = "python" if OS.get_name() == "Windows" else "python3"
	var tmp := cache + ".%d.%d" % [OS.get_process_id(), Time.get_ticks_usec()]
	var args := PackedStringArray(["-B", ProjectSettings.globalize_path(SCRIPT), ProjectSettings.globalize_path(path), tmp])
	var status := OS.execute(python, args, [], true)
	var peaks := _read(tmp, seconds) if status == 0 and FileAccess.file_exists(tmp) else []
	if not peaks.is_empty() and DirAccess.rename_absolute(tmp, cache) == OK:
		return peaks
	if FileAccess.file_exists(tmp):
		DirAccess.remove_absolute(tmp)
	return peaks


static func _read(path: String, seconds: float) -> Array:
	var json := JSON.new()
	if json.parse(FileAccess.get_file_as_string(path)) != OK or not json.data is Array:
		return []
	var peaks: Array = json.data
	if peaks.size() > seconds * 20 + 2:
		return []
	var last := -1.0
	for row in peaks:
		if not row is Array or row.size() != 4:
			return []
		for value in row:
			if not value is float or not is_finite(value):
				return []
		if row[0] <= last or row[0] < 0 or row[0] > seconds + 0.1 or row[1] < 0 or row[1] > 1:
			return []
		if row[2] < 0 or row[2] > 4 or row[3] < 0 or row[3] > 5:
			return []
		last = row[0]
	return peaks
