extends VBoxContainer

signal studio_requested(folder: String)
signal mail_requested

const Folders = preload("res://scripts/apps/project_folders.gd")
const Project = preload("res://scripts/apps/artist_project.gd")
var _project: Project


func _ready() -> void:
	%Folders.selected.connect(_refresh)
	%Studio.pressed.connect(func(): studio_requested.emit(%Folders.current))
	%Mail.pressed.connect(mail_requested.emit)
	%Track.pressed.connect(studio_requested.emit.bind(Folders.ARTISTS))
	_refresh(%Folders.current)


func set_project(project: Project) -> void:
	_project = project
	_project.record_changed.connect(_update_list)
	_update_list()


func _update_list() -> void:
	var show_track: bool = _project != null and _project.available and %Folders.current == Folders.ARTISTS
	%Track.visible = show_track
	%Empty.visible = not show_track
	%Count.text = "Проектов в папке    %d" % int(show_track)
	if show_track:
		%Title.text = _project.track.title
		%Artist.text = _project.track.artist
		%Best.text = _project.best


func open_folder(folder: String) -> void:
	%Folders.select_folder(folder)


func _refresh(folder: String) -> void:
	_update_list()
	%Path.text = "Проекты   /   " + Folders.TITLES[folder]
	%Mail.visible = folder == Folders.ARTISTS
	%Hint.text = "От артистов пока нет проектов" if %Mail.visible else "Здесь будут ваши проекты"
