extends VBoxContainer

signal studio_requested(folder: String)
signal project_requested(project: Project)
signal mail_requested

const Folders = preload("res://scripts/apps/project_folders.gd")
const Project = preload("res://scripts/apps/artist_project.gd")
const Row := preload("res://scenes/apps/project_row.tscn")
const Icons = preload("res://scripts/system/system_icons.gd")
var _projects: Array[Project] = []


func _ready() -> void:
	Icons.assign(%Studio, "studio", 24)
	Icons.assign(%Mail, "mail", 24)
	%Folders.selected.connect(_refresh)
	%Studio.pressed.connect(func(): studio_requested.emit(%Folders.current))
	%Mail.pressed.connect(mail_requested.emit)
	_refresh(%Folders.current)


func configure(projects: Array[Project]) -> void:
	_projects = projects
	for project in projects:
		var row := Row.instantiate()
		row.name = project.id
		%Tracks.add_child(row)
		row.pressed.connect(project_requested.emit.bind(project))
		project.record_changed.connect(_update_list)
	_update_list()


func _update_list() -> void:
	var count := 0
	for project in _projects:
		var row := %Tracks.get_node(project.id)
		row.visible = project.available and %Folders.current == Folders.ARTISTS
		if row.visible:
			count += 1
			row.get_node("%Title").text = project.track.title
			row.get_node("%Artist").text = project.track.artist
			row.get_node("%Best").text = project.best
	%Empty.visible = count == 0
	%Count.text = "Объектов: %d" % count


func open_folder(folder: String) -> void:
	%Folders.select_folder(folder)


func _refresh(folder: String) -> void:
	_update_list()
	%Path.text = "Проекты   /   " + Folders.TITLES[folder]
	%Mail.visible = folder == Folders.ARTISTS
	%Hint.text = "От артистов пока нет проектов" if %Mail.visible else "Здесь будут ваши проекты"
