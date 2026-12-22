extends VBoxContainer

signal studio_requested(folder: String)
signal mail_requested

const Folders = preload("res://scripts/apps/project_folders.gd")


func _ready() -> void:
	%Folders.selected.connect(_refresh)
	%Studio.pressed.connect(func(): studio_requested.emit(%Folders.current))
	%Mail.pressed.connect(mail_requested.emit)
	_refresh(%Folders.current)


func open_folder(folder: String) -> void:
	%Folders.select_folder(folder)


func _refresh(folder: String) -> void:
	%Path.text = "Проекты   /   " + Folders.TITLES[folder]
	%Mail.visible = folder == Folders.ARTISTS
	%Hint.text = "От артистов пока нет проектов" if %Mail.visible else "Здесь будут ваши проекты"
