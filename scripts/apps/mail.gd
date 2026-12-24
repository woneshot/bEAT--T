extends VBoxContainer

signal page_requested(address: String)
signal message_read(id: String)
signal project_requested(project: Project)

const INBOX := "mail.local"
const SENT := "mail.local/sent"
const Project = preload("res://scripts/apps/artist_project.gd")
const Orders = preload("res://scripts/apps/artist_orders.gd")

var _orders: Orders
var _letters := {}
var _project: Project
var _read := PackedStringArray()
var _folder := INBOX
var _next := ""
var unread_count := 0
var unread: bool:
	get:
		return unread_count > 0


func _ready() -> void:
	%Inbox.pressed.connect(page_requested.emit.bind(INBOX))
	%Sent.pressed.connect(page_requested.emit.bind(SENT))
	%Return.pressed.connect(func(): page_requested.emit(_folder))
	%NextOrder.pressed.connect(func(): page_requested.emit(INBOX + "/" + _next))
	%Attachment.pressed.connect(_on_attachment)


func configure(orders: Orders, nickname: String, read_ids: PackedStringArray) -> void:
	_orders = orders
	%User.text = nickname
	_read = read_ids.duplicate()
	refresh()


func refresh() -> void:
	_letters = _orders.letters()
	_update_count()


func _update_count() -> void:
	unread_count = 0
	for id in _letters:
		if not _letters[id].get("sent", false) and id not in _read:
			unread_count += 1
	%Inbox.text = "Входящие (%d)" % unread_count if unread else "Входящие"


func _update_attachment() -> void:
	%AttachmentBox.visible = _project != null
	if _project == null:
		return
	%Attachment.disabled = _project.track.is_empty()
	if %Attachment.disabled:
		%File.text = "Проект"
		%Attachment.text = "Файл недоступен"
		return
	var length_hint := String(_project.track.get("length_hint", "")).right(5)
	%File.text = (
		"%s   ·   %s" % [_project.track.title, length_hint]
		if not length_hint.is_empty()
		else String(_project.track.title)
	)
	%Attachment.text = "Открыть в DAW" if _project.available else "Скачать"


func _on_attachment() -> void:
	if _project.available:
		project_requested.emit(_project)
	elif _project.download() != OK:
		%File.text = "Ошибка сохранения"
	else:
		_update_attachment()


func show_page(address: String) -> bool:
	if address == INBOX or address == SENT:
		_show_folder(address == SENT)
		return true
	var id := address.trim_prefix(INBOX + "/")
	if not address.begins_with(INBOX + "/") or not _letters.has(id):
		return false
	var letter: Dictionary = _letters[id]
	var sent: bool = letter.get("sent", false)
	_select_folder(sent)
	%Messages.hide()
	%Empty.hide()
	%Reader.show()
	%Subject.text = letter.subject
	%From.visible = not letter.has("quoted")
	%From.text = ("Кому    " if sent else "От кого    ") + letter.sender
	%Quoted.visible = letter.has("quoted")
	%Quoted.text = letter.get("quoted", "")
	%Body.text = letter.body
	%Scroll.scroll_vertical = 0
	%Return.text = "◀  К отправленным" if sent else "◀  К входящим"
	_next = letter.get("next", "")
	%NextOrder.visible = not _next.is_empty()
	_project = letter.get("project")
	_update_attachment()
	if not sent and id not in _read:
		_read.append(id)
		_update_count()
		message_read.emit(id)
	return true


func _select_folder(sent: bool) -> void:
	_folder = SENT if sent else INBOX
	%Inbox.set_pressed_no_signal(not sent)
	%Sent.set_pressed_no_signal(sent)


func _show_folder(sent: bool) -> void:
	_select_folder(sent)
	%Reader.hide()
	%Title.text = "Отправленные" if sent else "Входящие"
	%Messages.get_node("Columns/From").text = "Кому" if sent else "От кого"
	%Empty.text = "Отправленных писем пока нет" if sent else "Входящих писем пока нет"
	for row in %List.get_children():
		%List.remove_child(row)
		row.queue_free()
	var ids := _letters.keys()
	ids.reverse()
	for id in ids:
		var letter: Dictionary = _letters[id]
		if letter.get("sent", false) != sent:
			continue
		var row := Button.new()
		row.theme_type_variation = &"ListEntry"
		row.name = id
		row.alignment = HORIZONTAL_ALIGNMENT_LEFT
		row.custom_minimum_size.y = 36
		row.tooltip_text = String(letter.subject)
		var cells := HBoxContainer.new()
		cells.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		cells.offset_left = 8
		cells.offset_right = -8
		cells.mouse_filter = Control.MOUSE_FILTER_IGNORE
		cells.add_theme_constant_override("separation", 12)
		var from := Label.new()
		from.custom_minimum_size.x = 126
		from.text = letter.sender
		from.clip_text = true
		from.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		cells.add_child(from)
		var subject := Label.new()
		subject.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		subject.text = letter.subject
		subject.clip_text = true
		subject.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		if not sent and id not in _read:
			subject.add_theme_color_override("font_color", Color("#173e08"))
		cells.add_child(subject)
		var state := Label.new()
		state.custom_minimum_size.x = 110
		state.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		state.text = "Отправлено" if sent else ("● Новое" if id not in _read else "Прочитано")
		state.add_theme_color_override(
			"font_color",
			Color("#2c7615") if not sent and id not in _read else Color("#5f7055")
		)
		cells.add_child(state)
		row.add_child(cells)
		row.pressed.connect(page_requested.emit.bind(INBOX + "/" + id))
		%List.add_child(row)
	%Empty.visible = %List.get_child_count() == 0
	%Messages.visible = not %Empty.visible
