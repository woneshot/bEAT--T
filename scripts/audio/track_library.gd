class_name TrackLibrary
extends RefCounted

const Settings = preload("res://scripts/gameplay/game_settings.gd")

const LOCAL_DIR := "res://assets/audio/local/"
const CATALOG_PATH := "res://assets/audio/library/catalog.json"
const LIBRARY_DIR := "res://assets/audio/library/"
const LOCAL_LICENSE := "Локальная лицензированная запись"

static var local_dir := LOCAL_DIR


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
	if not DirAccess.dir_exists_absolute(local_dir):
		return paths
	var names: Array[String] = []
	for file in DirAccess.get_files_at(local_dir):
		if file.begins_with("."):
			continue
		if file.get_extension().to_lower() in ["mp3", "wav", "ogg"]:
			names.append(file)
	names.sort()
	for file in names:
		if file.to_lower() == "snake_eyes.mp3":
			paths.append(local_dir.path_join(file))
	for file in names:
		if file.to_lower() != "snake_eyes.mp3":
			paths.append(local_dir.path_join(file))
	return paths


static func build_menu_tracks() -> Array[Dictionary]:
	var tracks: Array[Dictionary] = []
	for path in local_files():
		tracks.append(local_track(path))
	return tracks


static func local_track(path: String) -> Dictionary:
	var file_name := path.get_file()
	var is_snake_eyes := file_name.to_lower() == "snake_eyes.mp3"
	var tags := _local_tags(path)
	var title := String(tags.get("title", "")).strip_edges()
	var artist := String(tags.get("artist", "")).strip_edges()
	if is_snake_eyes:
		if title.is_empty():
			title = Settings.SNAKE_EYES_TITLE
		if artist.is_empty():
			artist = Settings.SNAKE_EYES_ARTIST
	var stem := file_name.get_basename().replace("_", " ").strip_edges()
	if title.is_empty():
		var parts := stem.split(" - ", false, 1)
		title = parts[1] if parts.size() == 2 else stem
		if artist.is_empty() and parts.size() == 2:
			artist = parts[0]
	elif artist.is_empty():
		var separator := title.find(" - ")
		if separator > 1:
			artist = title.substr(0, separator).strip_edges()
			title = title.substr(separator + 3).strip_edges()
	if title.is_empty():
		title = file_name.get_basename()
	if artist.is_empty():
		artist = "Локальная запись"
	return {
		"id": "local_snake_eyes" if is_snake_eyes else "local_" + path.md5_text(),
		"path": path,
		"title": title,
		"artist": artist,
		"genre": path.get_extension().to_upper(),
		"bpm_hint": 0,
		"length_hint": "",
		"license": LOCAL_LICENSE,
		"source_url": "",
	}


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
