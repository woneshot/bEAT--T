extends VBoxContainer

signal explorer_requested(folder: String)
signal mail_requested
signal delivered(id: String)

const Folders = preload("res://scripts/apps/project_folders.gd")
const Project = preload("res://scripts/apps/artist_project.gd")

var _project: Project
var _projects: Array[Project] = []
var _pending_switch: Project
var _active := false
var _expanded_for_session := false
var _field_panel_style: StyleBox


func _ready() -> void:
	_field_panel_style = %Field.get_theme_stylebox("panel")
	%Folders.selected.connect(_folder_selected)
	%Explorer.pressed.connect(_show_in_explorer)
	%ShowFolder.pressed.connect(_center_action)
	%Send.pressed.connect(_deliver)
	%Help.toggled.connect(func(_on: bool): _refresh())
	%Play.pressed.connect(_play)
	%Player.delivery_requested.connect(_deliver)
	%Player.transport_changed.connect(_transport_changed)
	%Player.stats_changed.connect(_on_stats)
	_refresh()


func configure(projects: Array[Project]) -> void:
	_projects = projects
	for project in projects:
		var button := Button.new()
		button.name = project.id
		button.text = project.track.get("title", project.id)
		button.custom_minimum_size.y = 50
		button.toggle_mode = true
		button.pressed.connect(select_project.bind(project))
		%Projects.add_child(button)
		project.downloaded.connect(_refresh)
		if project.available or _project == null:
			_project = project
	_refresh()


func select_project(project: Project) -> void:
	if not project.available:
		return
	if %Player.paused():
		# Opening a different file must not silently discard the paused run.
		_pending_switch = project if project != _project else null
		%Player.offer_switch(project.track.title if _pending_switch else "")
		return
	%Player.leave_result()
	_project = project
	open_folder(Folders.ARTISTS)


func _transport_changed() -> void:
	if _pending_switch and not %Player.paused():
		var requested := _pending_switch
		_pending_switch = null
		if not %Player.in_session():
			select_project(requested)
			return
	_prepare_if_needed()
	_refresh()


func _deliver() -> void:
	if not _project.can_deliver():
		return
	if _project.deliver() != OK:
		if %Player.in_session():
			%Player.show_delivery_error()
		else:
			%Hint.text = "Не удалось сохранить отправку. Попробуй ещё раз."
		return
	%Player.leave_result()
	_refresh()
	delivered.emit(_project.id)


func set_active(active: bool) -> void:
	_active = active
	%Player.set_active(active)
	_prepare_if_needed()


func _has_track() -> bool:
	return _project != null and _project.available and %Folders.current == Folders.ARTISTS


func _prepare_if_needed() -> void:
	if _active and _has_track() and not %Player.busy() and not %Player.preparing_or_loaded(_project):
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


func _host_window() -> Node:
	var node: Node = get_parent()
	while node != null:
		if node.has_method("toggle_maximized"):
			for property in node.get_property_list():
				if String(property.get("name", "")) == "maximized":
					return node
		node = node.get_parent()
	return null


func _set_session_frame(playing: bool) -> void:
	var frame := _host_window()
	if playing and not _expanded_for_session:
		if frame != null and not bool(frame.get("maximized")):
			frame.call("toggle_maximized")
			_expanded_for_session = true
	elif not playing and _expanded_for_session:
		if frame != null and bool(frame.get("maximized")):
			frame.call("toggle_maximized")
		_expanded_for_session = false
	if playing:
		var compact: StyleBox
		if _field_panel_style != null:
			compact = _field_panel_style.duplicate() as StyleBox
		else:
			compact = StyleBoxEmpty.new()
		compact.content_margin_left = 0.0
		compact.content_margin_top = 0.0
		compact.content_margin_right = 0.0
		compact.content_margin_bottom = 0.0
		%Field.add_theme_stylebox_override("panel", compact)
	else:
		%Field.remove_theme_stylebox_override("panel")


func _refresh() -> void:
	var playing: bool = %Player.in_session()
	var loaded := _has_track()
	_set_session_frame(playing)
	%Toolbar.visible = not playing
	%Divider.visible = not playing
	%Center.visible = not playing
	%Player.visible = playing
	%Modules.visible = not playing
	%Library.visible = not playing
	%Rank.visible = not playing
	%Folders.visible = not playing
	%Stats.visible = playing
	%Explorer.disabled = playing
	%Help.disabled = playing
	%Projects.visible = loaded and not playing
	for item in _projects:
		var button := %Projects.get_node(item.id)
		button.visible = item.available
		button.set_pressed_no_signal(item == _project)
	%Empty.visible = not loaded and not playing
	%Details.text = "Нет обложки"
	%Info.text = "Проект не открыт"
	if loaded:
		var track := _project.track
		var length_hint := String(track.get("length_hint", "")).right(5)
		var genre := String(track.get("genre", ""))
		var meta := "%s   ·   %s" % [length_hint, genre] if not length_hint.is_empty() else genre
		%Details.text = "%s\n%s\n\n%s\n%s" % [
			track.title, track.artist, meta, String(track.get("license", ""))]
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
	%Send.visible = loaded and not %Help.button_pressed and _project.can_deliver()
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
		if _project.delivered():
			%Folder.text += "    ·    Сдано"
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
