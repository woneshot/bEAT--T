extends VBoxContainer

signal message_read(id: String)
signal project_requested(project: RefCounted)

const HOME := "start.local"
const Mail = preload("res://scripts/apps/mail.gd")
const Icons = preload("res://scripts/system/system_icons.gd")

var _history: Array[String] = []
var _index := -1


func _ready() -> void:
	Icons.assign(%Inbox, "mail", 24)
	%Back.pressed.connect(_step.bind(-1))
	%Forward.pressed.connect(_step.bind(1))
	%Home.pressed.connect(navigate.bind(HOME))
	%Refresh.pressed.connect(refresh)
	%Address.text_submitted.connect(navigate)
	%Go.pressed.connect(func(): navigate(%Address.text))
	%Inbox.pressed.connect(open_mail)
	%Mail.page_requested.connect(navigate)
	%Mail.message_read.connect(_on_message_read)
	%Mail.project_requested.connect(project_requested.emit)
	navigate(HOME)


func configure(orders: RefCounted, nickname: String, read_ids: PackedStringArray) -> void:
	%Mail.configure(orders, nickname, read_ids)
	_update_link()


func open_reply(project_id: String) -> void:
	%Mail.refresh()
	navigate(Mail.INBOX + "/reply_" + project_id)
	_update_link()


func _on_message_read(id: String) -> void:
	_update_link()
	message_read.emit(id)


func _update_link() -> void:
	%Inbox.text = "Почта (%d)" % %Mail.unread_count if %Mail.unread else "Почта"
	%Inbox.tooltip_text = (
		"mail.local — новых писем: %d" % %Mail.unread_count if %Mail.unread else "Открыть mail.local"
	)


func mail_title() -> String:
	return "Почта (%d)" % %Mail.unread_count if %Mail.unread else "Почта"


func open_mail() -> void:
	navigate(Mail.INBOX)


func refresh() -> void:
	if _index < 0:
		return
	var page := _history[_index]
	if page == Mail.INBOX or page == Mail.SENT or page.begins_with(Mail.INBOX + "/"):
		%Mail.refresh()
		_update_link()
	_render()


# Only in-game addresses are resolved. History also covers missing pages.
func navigate(address: String) -> void:
	var page := address.strip_edges().to_lower().trim_suffix("/")
	if page.is_empty():
		page = HOME
	if _index < 0 or _history[_index] != page:
		_history.resize(_index + 1)
		_history.append(page)
		_index += 1
	_render()


func _step(direction: int) -> void:
	_index = clampi(_index + direction, 0, _history.size() - 1)
	_render()


func _render() -> void:
	var page := _history[_index]
	%Address.text = page
	%Back.disabled = _index == 0
	%Forward.disabled = _index == _history.size() - 1
	%Start.visible = page == HOME
	%Mail.visible = %Mail.show_page(page)
	%Missing.visible = not %Start.visible and not %Mail.visible
	if page == HOME:
		%Status.text = "Готово"
	elif %Mail.visible:
		%Status.text = "Открыто: " + page
	else:
		%Status.text = "Не удалось открыть " + page
