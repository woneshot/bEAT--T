extends VBoxContainer

signal selected(folder: String)

const ARTISTS := "artists"
const PERSONAL := "personal"
const TITLES := {ARTISTS: "От артистов", PERSONAL: "Мои проекты"}

var current := ARTISTS


func _ready() -> void:
	%Artists.text = TITLES[ARTISTS]
	%Personal.text = TITLES[PERSONAL]
	%Artists.pressed.connect(select_folder.bind(ARTISTS))
	%Personal.pressed.connect(select_folder.bind(PERSONAL))


func select_folder(folder: String) -> void:
	current = folder
	%Artists.set_pressed_no_signal(folder == ARTISTS)
	%Personal.set_pressed_no_signal(folder == PERSONAL)
	selected.emit(folder)
