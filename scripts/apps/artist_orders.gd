extends RefCounted

## Mail and project availability are projections of the same saved order IDs.
const Project = preload("res://scripts/apps/artist_project.gd")
const Library = preload("res://scripts/audio/track_library.gd")
const Profile = preload("res://scripts/system/profile.gd")
const ORDERS := [
	{
		"id": "loopster", "sender": "Саша", "requires": "",
		"subject": "Loopster — проект на сведение",
		"request": "Привет, %s!\n\nДержи Loopster. Вчера весь вечер крутил бас, теперь уже не понимаю, как он сидит с бочкой. Возьмёшься за сведение? Проект прикрепил.",
		"sent": "Саш, держи Loopster. Хвост у бочки стал короче. Как тебе бас?",
		"reply": "О, в машине теперь слышно бас! А вчера я слушал, как дребезжит дверь. Лови ещё один проект.",
	},
	{
		"id": "voxel_revolution", "sender": "Саша", "requires": "loopster",
		"subject": "Voxel Revolution — ещё один микс",
		"request": "%s, вот та самая вещь.\n\nНа припеве синты съедают ударные. Хочется, чтобы барабаны пробивались, но сама стена звука осталась. Попробуешь?",
		"sent": "Лови Voxel Revolution. В припеве теперь есть место для малого. Синты по-прежнему во всю ширину.",
		"reply": "Третий раз подряд отматываю на припев. Вот теперь качает! И шум в конце на месте. Спасибо!",
	},
]

var projects: Array[Project] = []
var _profile: Profile


func _init(profile: Profile) -> void:
	_profile = profile
	var catalog := {}
	for track in Library.load_bundled_tracks():
		catalog[track.id] = track
	for order in ORDERS:
		projects.append(Project.new(profile, order.id, catalog.get(order.id, {}), order.requires))


func letters() -> Dictionary:
	var mail := {}
	for i in projects.size():
		var project := projects[i]
		if not project.unlocked():
			continue
		var order: Dictionary = ORDERS[i]
		var id := project.id
		mail["order_" + id] = {
			"sender": order.sender, "subject": order.subject,
			"body": order.request % _profile.nickname, "project": project,
		}
		if not project.delivered():
			continue
		var title := "Re: " + String(order.subject).get_slice(" — ", 0)
		mail["sent_" + id] = {
			"sender": order.sender, "subject": title, "body": order.sent, "sent": true,
		}
		var reply := {
			"sender": order.sender, "subject": title,
			"quoted": "Вы\n" + order.sent,
			"body": "%s\n%s" % [order.sender, order.reply],
		}
		for next in ORDERS:
			if next.requires == id:
				reply["next"] = "order_" + next.id
				break
		mail["reply_" + id] = reply
	return mail
