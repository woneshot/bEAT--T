extends RefCounted

## Independent from rhythm settings, chart identities and personal records.
const DEFAULT_PATH := "user://x_pression.cfg"

var nickname := ""
var brightness := 100
var volume := 80
var shortcuts: Dictionary[String, Vector2i] = {}
var read_messages := PackedStringArray()
var projects := PackedStringArray()
var delivered := PackedStringArray()
var slot_tracks: Dictionary[String, String] = {}
var _path: String


func _init(path: String = DEFAULT_PATH) -> void:
	_path = path


func read() -> Error:
	if not FileAccess.file_exists(_path):
		return OK
	var config := ConfigFile.new()
	var error := config.load(_path)
	if error != OK:
		return error
	if typeof(config.get_value("user", "name", "")) != TYPE_STRING:
		return ERR_FILE_CORRUPT
	nickname = String(config.get_value("user", "name", "")).strip_edges()
	if nickname.is_empty():
		return ERR_FILE_CORRUPT
	brightness = _read_level(config, "brightness", 40, brightness)
	volume = _read_level(config, "volume", 0, volume)
	var read_ids: Variant = config.get_value("mail", "read", PackedStringArray())
	if read_ids is PackedStringArray:
		read_messages = read_ids
	var ids: Variant = config.get_value("library", "projects", PackedStringArray())
	if ids is PackedStringArray:
		projects = ids
	var slots: Variant = config.get_value("library", "slot_tracks", {})
	if slots is Dictionary:
		for slot_v: Variant in slots:
			var slot_id := String(slot_v)
			var track_id := String(slots[slot_v])
			if not slot_id.is_empty() and not track_id.is_empty():
				slot_tracks[slot_id] = track_id
	var sent: Variant = config.get_value("mail", "delivered", PackedStringArray())
	if sent is PackedStringArray:
		delivered = sent
	if config.has_section("shortcuts"):
		for id in config.get_section_keys("shortcuts"):
			var cell: Variant = config.get_value("shortcuts", id)
			if cell is Vector2i:
				shortcuts[id] = cell
	return OK


func _read_level(config: ConfigFile, key: String, minimum: int, fallback: int) -> int:
	var value: Variant = config.get_value("settings", key, fallback)
	return clampi(value, minimum, 100) if value is int else fallback


func save() -> Error:
	if nickname.strip_edges().is_empty():
		return ERR_INVALID_DATA
	var config := ConfigFile.new()
	config.set_value("user", "name", nickname)
	config.set_value("settings", "brightness", brightness)
	config.set_value("settings", "volume", volume)
	config.set_value("mail", "read", read_messages)
	config.set_value("mail", "delivered", delivered)
	config.set_value("library", "projects", projects)
	config.set_value("library", "slot_tracks", slot_tracks)
	for id in shortcuts:
		config.set_value("shortcuts", id, shortcuts[id])
	var temporary := _path + ".tmp"
	var error := config.save(temporary)
	if error != OK:
		return error
	return DirAccess.rename_absolute(temporary, _path)
