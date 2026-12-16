class_name TrackLibrary
extends RefCounted

const Settings = preload("res://scripts/gameplay/game_settings.gd")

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


static func build_menu_tracks() -> Array[Dictionary]:
	var tracks := load_bundled_tracks()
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
