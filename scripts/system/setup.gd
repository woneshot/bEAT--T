extends ColorRect

signal levels_changed(brightness: int, volume: int)
signal submitted(nickname: String, brightness: int, volume: int)

var _brightness: int
var _volume: int


func _ready() -> void:
	%Nickname.text_submitted.connect(_submit)
	%Nickname.text_changed.connect(func(_text: String): %Error.text = "")
	%Continue.pressed.connect(_submit)
	%Levels.changed.connect(_on_levels_changed)
	%Nickname.grab_focus()


func configure(brightness: int, volume: int) -> void:
	%Levels.configure(brightness, volume)
	_on_levels_changed(brightness, volume)


func _on_levels_changed(brightness: int, volume: int) -> void:
	_brightness = brightness
	_volume = volume
	levels_changed.emit(brightness, volume)


func _submit(_text := "") -> void:
	var nickname: String = %Nickname.text.strip_edges()
	if nickname.is_empty():
		show_error("Введите имя пользователя.")
		%Nickname.grab_focus()
		return
	submitted.emit(nickname, _brightness, _volume)


func show_error(message: String) -> void:
	%Error.text = message
