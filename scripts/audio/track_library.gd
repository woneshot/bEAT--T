class_name TrackLibrary
extends RefCounted

const Settings = preload("res://scripts/gameplay/game_settings.gd")

const LOCAL_DIR := "res://assets/audio/local/"
const CATALOG_PATH := "res://assets/audio/library/catalog.json"
const LIBRARY_DIR := "res://assets/audio/library/"


static func load_bundled_tracks() -> Array[Dictionary]:
	var tracks: Array[Dictionary] = []
	if not FileAccess.file_exists(CATALOG_PATH):
		return tracks
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(CATALOG_PATH))
	if typeof(parsed) != TYPE_ARRAY:
		return tracks
	for raw_entry: Variant in parsed:
		if typeof(raw_entry) != TYPE_DICTIONARY:
			continue
		var entry: Dictionary = raw_entry
		var file_name := String(entry.get("file", ""))
		if file_name.is_empty():
			continue
		var title := String(entry.get("title", file_name.get_basename()))
		var path := LIBRARY_DIR + file_name
		if not FileAccess.file_exists(path):
			continue
		tracks.append({
			"id": String(entry.get("id", file_name.get_basename())),
			"path": path,
			"title": title,
			"artist": String(entry.get("artist", "Unknown Artist")),
			"genre": String(entry.get("genre", "Unknown")),
			"bpm_hint": int(entry.get("bpm_hint", 0)),
			"length_hint": String(entry.get("length_hint", "")),
			"license": String(entry.get("license", "")),
			"source_url": String(entry.get("source_url", "")),
		})
	return tracks


static func local_files() -> PackedStringArray:
	var paths := PackedStringArray()
	if DirAccess.dir_exists_absolute(LOCAL_DIR):
		for file in DirAccess.get_files_at(LOCAL_DIR):
			if file.get_extension().to_lower() in ["mp3", "wav", "ogg"]:
				paths.append(LOCAL_DIR + file)
	return paths


static func build_menu_tracks() -> Array[Dictionary]:
	var tracks: Array[Dictionary] = []
	for path in local_files():
		if path == Settings.LOCAL_SNAKE_EYES_AUDIO:
			continue
		var stem := path.get_file().get_basename().replace("_", " ").strip_edges()
		var tags := _local_tags(path)
		var parts := stem.split(" - ", false, 1)
		tracks.append({
			"id": "local_" + path.md5_text(), "path": path,
			"title": tags.get("title", parts[-1] if not parts.is_empty() else stem),
			"artist": tags.get("artist", parts[0] if parts.size() == 2 else "Local"),
			"genre": path.get_extension().to_upper(), "bpm_hint": 0,
			"length_hint": "", "license": "", "source_url": "",
		})
	tracks.append_array(load_bundled_tracks())
	if FileAccess.file_exists(Settings.LOCAL_SNAKE_EYES_AUDIO):
		tracks.push_front({
			"id": "local_snake_eyes",
			"path": Settings.LOCAL_SNAKE_EYES_AUDIO,
			"title": Settings.SNAKE_EYES_TITLE,
			"artist": Settings.SNAKE_EYES_ARTIST,
			"genre": "Drum & Bass",
			"bpm_hint": 0,
			"length_hint": "",
			"license": "Local licensed copy",
			"source_url": "",
		})
	return tracks


static func index_of_path(tracks: Array[Dictionary], path: String) -> int:
	for index in tracks.size():
		if String(tracks[index].get("path", "")) == path:
			return index
	return -1


static func metadata_for_path(tracks: Array[Dictionary], path: String) -> Dictionary:
	var index := index_of_path(tracks, path)
	if index < 0:
		return {}
	return tracks[index]


static func _local_tags(path: String) -> Dictionary:
	if path.get_extension().to_lower() != "mp3":
		var stream := TrackPipeline.load_audio_stream(path)
		return stream.call("get_tags") if stream != null and stream.has_method("get_tags") else {}
	# Read only text frames in ID3v2.3/4, skipping embedded images.
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null or file.get_length() < 10 or file.get_buffer(3).get_string_from_ascii() != "ID3":
		return {}
	var version := file.get_8()
	if version not in [3, 4]:
		return {}
	file.seek(6)
	var limit := mini(file.get_length(), 10 + _tag_size(file, 7))
	var tags := {}
	while file.get_position() + 10 <= limit:
		var frame := file.get_buffer(4).get_string_from_ascii()
		var size := _tag_size(file, 7 if version == 4 else 8)
		file.get_16()
		var end := file.get_position() + size
		if size <= 0 or end > limit:
			break
		if frame in ["TIT2", "TPE1"] and size < 4096:
			var encoding := file.get_8()
			var raw := file.get_buffer(size - 1)
			var value := ""
			match encoding:
				0: value = raw.get_string_from_ascii()
				1: value = raw.get_string_from_utf16()
				3: value = raw.get_string_from_utf8()
			if not value.strip_edges().is_empty():
				tags["title" if frame == "TIT2" else "artist"] = value.strip_edges()
		file.seek(end)
	return tags


static func _tag_size(file: FileAccess, bits: int) -> int:
	var size := 0
	for i in 4:
		size = (size << bits) | file.get_8()
	return size
