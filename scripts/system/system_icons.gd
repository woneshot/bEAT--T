extends RefCounted

const STRIP = preload("res://assets/stage/beatdesk_icons.png")
const MAIL = preload("res://assets/system/mail.svg")
const INDEX := {"computer": 0, "explorer": 1, "browser": 2, "studio": 3, "settings": 6}


static func texture(id: String) -> Texture2D:
	if id == "mail":
		return MAIL
	var icon := AtlasTexture.new()
	icon.atlas = STRIP
	icon.region = Rect2(INDEX[id] * 96, 0, 96, 96)
	icon.filter_clip = true
	return icon


static func assign(button: Button, id: String, width: int) -> void:
	button.add_theme_constant_override("icon_max_width", width)
	button.icon = texture(id)
