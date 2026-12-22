extends VBoxContainer

signal page_requested(address: String)
signal message_read(id: String)
signal project_requested

const INBOX := "mail.local"
const SENT := "mail.local/sent"
const Project = preload("res://scripts/apps/artist_project.gd")
const ORDER := "order_" + Project.ID
const LETTER := INBOX + "/" + ORDER

var _project: Project
var unread := true


func _ready() -> void:
	%Inbox.pressed.connect(page_requested.emit.bind(INBOX))
	%Sent.pressed.connect(page_requested.emit.bind(SENT))
	%Letter.pressed.connect(page_requested.emit.bind(LETTER))
	%Return.pressed.connect(page_requested.emit.bind(INBOX))
	%Attachment.pressed.connect(_on_attachment)
	configure("Музыкант", PackedStringArray())


func set_project(project: Project) -> void:
	_project = project
	_project.downloaded.connect(_update_attachment)
	_update_attachment()


func _update_attachment() -> void:
	%Attachment.disabled = _project.track.is_empty()
	if %Attachment.disabled:
		%Attachment.text = "Файл недоступен"
		return
	%File.text = "%s   ·   %s" % [_project.track.title, _project.track.length_hint.right(5)]
	%Attachment.text = "Открыть в DAW" if _project.available else "Скачать"


func _on_attachment() -> void:
	if _project.available:
		project_requested.emit()
	elif _project.download() != OK:
		%File.text = "Ошибка сохранения"


func configure(nickname: String, read_ids: PackedStringArray) -> void:
	%User.text = nickname
	unread = not read_ids.has(ORDER)
	%Body.text = "Привет, %s!\n\n" % nickname + (
		"Держи Loopster. Вчера весь вечер крутил бас, теперь уже не понимаю, как он сидит с бочкой. "
		+ "Возьмёшься за сведение? Проект прикрепил."
	)
	_refresh()


func show_page(address: String) -> bool:
	if address not in [INBOX, SENT, LETTER]:
		return false
	%Inbox.set_pressed_no_signal(address != SENT)
	%Sent.set_pressed_no_signal(address == SENT)
	%Messages.visible = address == INBOX
	%Empty.visible = address == SENT
	%Reader.visible = address == LETTER
	if address == LETTER and unread:
		unread = false
		_refresh()
		message_read.emit(ORDER)
	return true


func _refresh() -> void:
	%Inbox.text = "Входящие (1)" if unread else "Входящие"
	%Letter.text = ("●   " if unread else "") + "Саша        Loopster — проект на сведение"
