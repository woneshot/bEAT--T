extends VBoxContainer

signal explorer_requested(folder: String)
signal mail_requested

const Folders = preload("res://scripts/apps/project_folders.gd")
const Project = preload("res://scripts/apps/artist_project.gd")

var _project: Project
var _active := false


func _ready() -> void:
	%Folders.selected.connect(_folder_selected)
	%Explorer.pressed.connect(_show_in_explorer)
	%ShowFolder.pressed.connect(_center_action)
	%Project.pressed.connect(open_folder.bind(Folders.ARTISTS))
	%Help.toggled.connect(func(_on: bool): _refresh())
	%Play.pressed.connect(_play)
	%Player.transport_changed.connect(_refresh)
	%Player.stats_changed.connect(_on_stats)
	_refresh()


func set_project(project: Project) -> void:
	_project = project
	project.downloaded.connect(_refresh)
	_refresh()


func set_active(active: bool) -> void:
	_active = active
	%Player.set_active(active)
	_prepare_if_needed()


func _has_track() -> bool:
	return _project != null and _project.available and %Folders.current == Folders.ARTISTS


func _prepare_if_needed() -> void:
	if _active and _has_track() and not %Player.ready_to_play() and not %Player.failed():
		%Player.prepare(_project)


func open_folder(folder: String) -> void:
	if not %Player.in_session():
		%Help.button_pressed = false
		%Folders.select_folder(folder)


func _folder_selected(_folder: String) -> void:
	%Help.button_pressed = false
	_prepare_if_needed()
	_refresh()


func _show_in_explorer() -> void:
	explorer_requested.emit(%Folders.current)


func _center_action() -> void:
	if _has_track():
		_play()
	elif %Folders.current == Folders.ARTISTS:
		mail_requested.emit()
	else:
		_show_in_explorer()


func _play() -> void:
	if %Player.failed():
		%Player.prepare(_project)
		return
	%Help.button_pressed = false
	%Player.play()


func _refresh() -> void:
	var playing: bool = %Player.in_session()
	var loaded := _has_track()
	%Center.visible = not playing
	%Player.visible = playing
	%Modules.visible = not playing
	%Folders.visible = not playing
	%Stats.visible = playing
	%Explorer.disabled = playing
	%Help.disabled = playing
	%Project.visible = loaded and not playing
	%Empty.visible = not loaded and not playing
	%Details.text = "Нет обложки"
	%Info.text = "Проект не открыт"
	if loaded:
		var track := _project.track
		%Project.text = track.title
		%Details.text = "%s\n%s\n\n%s   ·   %s\n%s" % [
			track.title, track.artist, track.length_hint.right(5), track.genre, track.license]
		%Info.text = "Сложность %s    Скорость %s" % [Project.DIFFICULTY.to_upper(), Project.SPEED.to_upper()]
	%Play.text = "▶   Играть"
	%Play.disabled = not loaded or not %Player.ready_to_play()
	%Play.tooltip_text = "Запустить проект" if loaded else "Сначала откройте проект"
	if playing:
		%Play.text = "Пауза" if %Player.running() else ("Продолжить" if %Player.paused() else "Повтор")
		%Play.tooltip_text = "Esc   Пауза" if %Player.running() else ""
		return
	%Timer.text = "00:00"
	%Value.text = "—"
	%Level.value = 0
	%Instructions.visible = %Help.button_pressed
	%Hint.visible = not %Help.button_pressed
	%ShowFolder.visible = not %Help.button_pressed
	%Folder.text = Folders.TITLES[%Folders.current]
	%Hint.text = "В папке пока нет проектов"
	%ShowFolder.text = "Открыть папку"
	if not loaded and %Folders.current == Folders.ARTISTS:
		%Hint.text = "Скачай проект из письма от артиста."
		%ShowFolder.text = "Проверить почту"
	if loaded:
		%Folder.text = _project.track.title
		%Hint.text = (
			"F — слева      J — справа\nНажми, когда линия пересечёт ноту.\n"
			+ "Длинную ноту держи до конца.\n\nЛичный рекорд    " + _project.best
		)
		%ShowFolder.text = "▶   Играть"
		if %Player.busy():
			%Hint.text = "Подготовка карты…"
			%ShowFolder.hide()
		elif %Player.failed():
			%Hint.text = "Не удалось подготовить трек."
			%ShowFolder.text = "Повторить"
	if %Help.button_pressed:
		%Folder.text = "2-Key Active Scan"


func _on_stats(seconds: int, score: int, accuracy: float, combo: int, rank: String) -> void:
	%Timer.text = "%02d:%02d" % [seconds / 60, seconds % 60]
	%Stats.text = "%d\nочков\n\n%.2f%%\nточность\n\n%d\nкомбо" % [score, accuracy, combo]
	%Value.text = rank
	%Level.value = accuracy if rank != "—" else 0
