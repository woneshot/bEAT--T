extends RefCounted

## The attachment refers to a bundled track. Downloading only unlocks it locally.
signal downloaded
signal record_changed

const Library = preload("res://scripts/audio/track_library.gd")
const Profile = preload("res://scripts/system/profile.gd")
const ID := "loopster"
const DIFFICULTY := "low"
const SPEED := "mid"

var track: Dictionary = {}
var available := false
var best := ""
var _profile: Profile
var results_path := ResultStore.RESULTS_PATH


func _init(profile: Profile) -> void:
	_profile = profile
	for entry in Library.load_bundled_tracks():
		if entry.id == ID:
			track = entry
			break
	available = not track.is_empty() and ID in profile.projects
	if available:
		refresh_record()


func download() -> Error:
	if available:
		return OK
	if track.is_empty() or not FileAccess.file_exists(track.path):
		return ERR_FILE_NOT_FOUND
	_profile.projects.append(ID)
	var error := _profile.save()
	if error != OK:
		_profile.projects.erase(ID)
		return error
	available = true
	refresh_record()
	downloaded.emit()
	return OK


func refresh_record() -> void:
	var progress := ResultStore.progress_for(track.path, DIFFICULTY, results_path)
	var record: Dictionary = progress.records.get(GameSettings.DEFAULT_CHART_SEED, {})
	best = "—" if record.is_empty() else "%.2f%%" % float(record.best_accuracy)
	record_changed.emit()
