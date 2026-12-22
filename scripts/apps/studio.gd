extends VBoxContainer

signal explorer_requested(folder: String)

const Folders = preload("res://scripts/apps/project_folders.gd")


func _ready() -> void:
	%Folders.selected.connect(_refresh)
	%Explorer.pressed.connect(_show_in_explorer)
	%ShowFolder.pressed.connect(_show_in_explorer)
	%Help.toggled.connect(_toggle_help)
	_refresh(%Folders.current)


func open_folder(folder: String) -> void:
	%Help.button_pressed = false
	%Folders.select_folder(folder)


func _show_in_explorer() -> void:
	explorer_requested.emit(%Folders.current)


func _toggle_help(enabled: bool) -> void:
	%Instructions.visible = enabled
	%Hint.visible = not enabled
	%ShowFolder.visible = not enabled
	_refresh(%Folders.current)


func _refresh(folder: String) -> void:
	%Folder.text = "2-Key Active Scan" if %Help.button_pressed else Folders.TITLES[folder]
