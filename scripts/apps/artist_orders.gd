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
	var by_id := {}
	for track in local_tracks:
		var track_id := String(track.get("id", ""))
		if not track_id.is_empty():
			by_id[track_id] = track
	if _bind_slots(local_tracks):
		_profile.save()
	for template in ORDERS:
		var slot_id := String(template["id"])
		var bound_id := String(_profile.slot_tracks.get(slot_id, ""))
		if bound_id.is_empty() or not by_id.has(bound_id):
			continue
		var track: Dictionary = by_id[bound_id]
		var order: Dictionary = template.duplicate(true)
		order["track"] = track
		order["track_id"] = bound_id
		_orders.append(order)
		projects.append(Project.new(profile, slot_id, track, String(template["requires"])))


func _bind_slots(local_tracks: Array[Dictionary]) -> bool:
	if local_tracks.is_empty():
		return false
	var used := {}
	for bound_v: Variant in _profile.slot_tracks.values():
		var bound_id := String(bound_v)
		if not bound_id.is_empty():
			used[bound_id] = true
	var changed := false
	for template in ORDERS:
		var slot_id := String(template["id"])
		if not String(_profile.slot_tracks.get(slot_id, "")).is_empty():
			continue
		for track in local_tracks:
			var track_id := String(track.get("id", ""))
			if track_id.is_empty() or used.has(track_id):
				continue
			_profile.slot_tracks[slot_id] = track_id
			used[track_id] = true
			changed = true
			break
	return changed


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
