extends VBoxContainer

signal page_requested(address: String)
signal message_read(id: String)

const INBOX := "mail.local"
const SENT := "mail.local/sent"
const HELLO := "hello"
const LETTER := INBOX + "/" + HELLO

var unread := true


func _ready() -> void:
	%Inbox.pressed.connect(page_requested.emit.bind(INBOX))
	%Sent.pressed.connect(page_requested.emit.bind(SENT))
	%Letter.pressed.connect(page_requested.emit.bind(LETTER))
	%Return.pressed.connect(page_requested.emit.bind(INBOX))
	configure("Музыкант", PackedStringArray())


func configure(nickname: String, read_ids: PackedStringArray) -> void:
	%User.text = nickname
	unread = not read_ids.has(HELLO)
	# Temporary correspondence for the mail blockout.
	%Body.text = "Привет, %s!\n\n" % nickname + (
		"Это Саша. Нашёл твой адрес на бумажке в чехле от диска. Надеюсь, ящик ещё живой.\n\n"
		+ "Я тут дописал один трек. Скоро пришлю."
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
		message_read.emit(HELLO)
	return true


func _refresh() -> void:
	%Inbox.text = "Входящие (1)" if unread else "Входящие"
	%Letter.text = ("●   " if unread else "") + "Саша        На связи?"
