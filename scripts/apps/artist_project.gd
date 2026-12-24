extends RefCounted

## The attachment refers to a local licensed track. Downloading only unlocks it locally.
signal downloaded
signal record_changed

const Profile = preload("res://scripts/system/profile.gd")
const DIFFICULTY := "low"
const SPEED := "mid"

var id: String
var track: Dictionary
var available := false
var best := "—"
var cleared := false
var _requires: String
var _profile: Profile
var results_path := ResultStore.RESULTS_PATH


func _init(profile: Profile, key: String, metadata: Dictionary, requires: String) -> void:
	_profile = profile
	id = key
	track = metadata
	_requires = requires
	available = unlocked() and not track.is_empty() and id in profile.projects
	if available:
		refresh_record()


func unlocked() -> bool:
	return _requires.is_empty() or _requires in _profile.delivered


func delivered() -> bool:
	return id in _profile.delivered


func can_deliver() -> bool:
	return available and cleared and not delivered()


func deliver() -> Error:
	if not can_deliver():
		return ERR_UNAVAILABLE
	_profile.delivered.append(id)
	var error := _profile.save()
	if error != OK:
		_profile.delivered.erase(id)
	return error


func download() -> Error:
	if not unlocked():
		return ERR_UNAVAILABLE
	if available:
		return OK
	if track.is_empty() or not FileAccess.file_exists(track.path):
		return ERR_FILE_NOT_FOUND
	_profile.projects.append(id)
	var error := _profile.save()
	if error != OK:
		_profile.projects.erase(id)
		return error
	available = true
	refresh_record()
	downloaded.emit()
	return OK


func refresh_record() -> void:
	var progress := ResultStore.progress_for(track.path, DIFFICULTY, results_path)
	var record: Dictionary = progress.records.get(GameSettings.DEFAULT_CHART_SEED, {})
	cleared = record.get("cleared", false)
	best = "—" if record.is_empty() else "%.2f%%" % float(record.best_accuracy)
	record_changed.emit()
