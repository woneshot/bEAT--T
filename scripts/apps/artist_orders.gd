extends RefCounted

## Mail and project availability are projections of the same saved order IDs.
const Project = preload("res://scripts/apps/artist_project.gd")
const Library = preload("res://scripts/audio/track_library.gd")
const Profile = preload("res://scripts/system/profile.gd")
const ORDERS := [
	{
		"id": "loopster", "sender": "Саша", "requires": "",
		"subject": "{title} — проект на сведение",
		"request": "Привет, {name}!\n\nДержи «{title}». Вчера весь вечер крутил бас, теперь уже не понимаю, как он сидит с бочкой. Возьмёшься за сведение? Проект прикрепил.",
		"sent": "Саш, держи «{title}». Хвост у бочки стал короче. Как тебе бас?",
		"reply": "О, в машине теперь слышно бас! А вчера я слушал, как дребезжит дверь. Лови ещё один проект.",
	},
	{
		"id": "voxel_revolution", "sender": "Саша", "requires": "loopster",
		"subject": "{title} — ещё один микс",
		"request": "{name}, вот та самая вещь.\n\nНа припеве синты съедают ударные. Хочется, чтобы барабаны пробивались, но сама стена звука осталась. Попробуешь?",
		"sent": "Лови «{title}». В припеве теперь есть место для малого. Синты по-прежнему во всю ширину.",
		"reply": "Третий раз подряд отматываю на припев. Вот теперь качает! И шум в конце на месте. Спасибо!",
	},
]

var projects: Array[Project] = []
var _profile: Profile
var _orders: Array[Dictionary] = []


func _init(profile: Profile) -> void:
	_profile = profile
	var local_tracks := Library.build_menu_tracks()
	for index in mini(ORDERS.size(), local_tracks.size()):
		var order: Dictionary = ORDERS[index].duplicate(true)
		order["track"] = local_tracks[index]
		_orders.append(order)
		projects.append(Project.new(profile, String(order["id"]), order["track"], String(order["requires"])))


func letters() -> Dictionary:
	var mail := {}
	for i in projects.size():
		var project := projects[i]
		if not project.unlocked():
			continue
		var order: Dictionary = _orders[i]
		var id := project.id
		var subject := _render(String(order.subject), project)
		var sent_body := _render(String(order.sent), project)
		mail["order_" + id] = {
			"sender": order.sender, "subject": subject,
			"body": _render(String(order.request), project), "project": project,
		}
		if not project.delivered():
			continue
		var title := "Re: " + subject
		mail["sent_" + id] = {
			"sender": order.sender, "subject": title, "body": sent_body, "sent": true,
		}
		var reply := {
			"sender": order.sender, "subject": title,
			"quoted": "Вы\n" + sent_body,
			"body": "%s\n%s" % [order.sender, order.reply],
		}
		for next in _orders:
			if next.requires == id:
				reply["next"] = "order_" + next.id
				break
		mail["reply_" + id] = reply
	return mail


func _render(text: String, project: Project) -> String:
	var title := String(project.track.get("title", "")).strip_edges()
	if title.is_empty():
		title = "Проект"
	return text.replace("{name}", _profile.nickname).replace("{title}", title)
