@tool
extends RefCounted

## Read-only session indexes and the current presentation state.
## All positions are local to the editable Field node.
const Rules = preload("res://scripts/gameplay/game_rules.gd")
const Settings = preload("res://scripts/gameplay/game_settings.gd")
const Chains = preload("res://scripts/ui/chain_layout.gd")

var session
var difficulty := "mid"
var gold := Color("#ffb119")
var highlight := Color("#fff1a1")
var field_size := Vector2(1200, 700)
var radius := 38.0
var edge := 14.0
var margin := 0.20
var time := 0.0
var animation := 0.0
var down := [false, false]
var flash := [0.0, 0.0]
var motion := true
var next: Array[bool] = [false, false]
var switch_lane := -1
var pulse := 0.0
var roll := false
var active_locks := [{}, {}]
var top: float:
	get: return radius + edge
var bottom: float:
	get: return field_size.y - top
var half: float:
	get: return field_size.x * 0.5
var rect: Rect2:
	get: return Rect2(Vector2.ZERO, field_size)

var session_groups: Array[Dictionary] = []
var note_by_id: Dictionary = {}
var group_index_by_note_id: Dictionary = {}
var display_x: Dictionary = {}
var hold_notes: Array[Dictionary] = []
var chord_partner_by_id: Dictionary = {}
var transfer_target_by_id: Dictionary = {}
var _hud_group_cursor := 0


func advance(seconds: float, clock: float, keys: Array, flashes: Array, effects: bool) -> void:
	time = seconds
	animation = clock
	down = keys
	flash = flashes
	motion = effects
	var group := next_pending_group()
	next = group_lane_flags(group)
	switch_lane = int(active_transfer_hint().get("to", -1))
	pulse = 0.5 + 0.5 * sin(animation * 7.0)
	roll = group.notes.any(func(n: Dictionary): return n.get("pattern", "") == "roll")
	if session is GameSession and not session.active_roll_chain().is_empty():
		next.fill(true)
		roll = true
		switch_lane = -1
	active_locks = [{}, {}]
	for note in hold_notes:
		if note.time_sec > time + Rules.HIT_WINDOW_MS / 1000.0:
			break
		if note.state == "holding" and note.pattern == "lock":
			active_locks[note.lane] = note


func clear() -> void:
	session = null
	active_locks = [{}, {}]
	session_groups.clear()
	note_by_id.clear()
	group_index_by_note_id.clear()
	display_x.clear()
	hold_notes.clear()
	chord_partner_by_id.clear()
	transfer_target_by_id.clear()
	_hud_group_cursor = 0


func bind(source, level: String) -> void:
	clear()
	session = source
	difficulty = level
	if session == null:
		return
	Chains.plan(session.notes, session.timeline)
	var nearby: Array[Dictionary] = []
	for note_v: Variant in session.notes:
		var note: Dictionary = note_v
		var note_id := String(note["id"])
		note_by_id[note_id] = note
		if not (session.roll_input_mode == "hold_both" and note.get("pattern", "") == "roll"):
			_place_note(note, nearby)
		if String(note["type"]) == "hold":
			hold_notes.append(note)
		var note_time := float(note["time_sec"])
		if session_groups.is_empty() or absf(note_time - float(session_groups.back()["time_sec"])) >= 0.0015:
			session_groups.append({"time_sec": note_time, "notes": [note]})
		else:
			(session_groups.back()["notes"] as Array).append(note)
		group_index_by_note_id[note_id] = session_groups.size() - 1
	for group_v: Variant in session_groups:
		var group: Dictionary = group_v
		var group_notes: Array = group["notes"]
		if group_notes.size() != 2:
			continue
		var first: Dictionary = group_notes[0]
		var second: Dictionary = group_notes[1]
		if (
			String(first["type"]) == "tap"
			and String(second["type"]) == "tap"
			and int(first["lane"]) != int(second["lane"])
		):
			chord_partner_by_id[String(first["id"])] = second
			chord_partner_by_id[String(second["id"])] = first
	for note_v: Variant in hold_notes:
		var note: Dictionary = note_v
		if note.get("transfer_role") != "out" and String(note.get("pattern", "")) != "transfer":
			continue
		var end_time := float(note["time_sec"]) + float(note["duration_sec"])
		for other_v: Variant in hold_notes:
			var other: Dictionary = other_v
			if String(other["id"]) == String(note["id"]) or int(other["lane"]) == int(note["lane"]):
				continue
			if absf(float(other["time_sec"]) - end_time) < 0.0015:
				transfer_target_by_id[String(note["id"])] = other
				break


func lock_progress(note: Dictionary) -> float:
	return clampf((time - float(note.time_sec)) / maxf(0.001, note.duration_sec), 0.0, 1.0)


func _place_note(note: Dictionary, nearby: Array[Dictionary]) -> void:
	var t := float(note["time_sec"])
	var lane := int(note["lane"])
	var y: float = session.timeline.note_y(note, top, bottom)
	var obstacles: Array[Vector2] = []
	for i in range(nearby.size() - 1, -1, -1):
		var old := nearby[i]
		if t > float(old["end"]) + float(Settings.NOTE_LEAD[difficulty]) + Rules.HIT_WINDOW_MS / 1000.0:
			nearby.remove_at(i)
		elif int(old["lane"]) == lane:
			var dy := 0.0 if bool(old["hold"]) or note.type == "hold" else absf(y - float(old["y"]))
			obstacles.append(Vector2(float(old["x"]), dy))
	var left := rect.position.x + lane * half
	var x := clear_note_x(note_x_for(note), left, obstacles)
	display_x[String(note["id"])] = x
	nearby.append({"lane": lane, "x": x, "y": y, "hold": note["type"] == "hold",
		"end": t + float(note.get("duration_sec", 0.0))})


func clear_note_x(preferred: float, left: float, obstacles: Array[Vector2]) -> float:
	var gap := 2.0 * (radius + 8.0)
	var best := preferred
	var best_clearance := -1.0
	# Try the nearest free position first. Saturated rows use the widest gap.
	for step in range(0, int(half / 4.0) + 1):
		for sign_x: float in [-1.0, 1.0]:
			var x := preferred + sign_x * step * 4.0
			if x < left + gap * 0.5 or x > left + half - gap * 0.5:
				continue
			var clearance := gap * gap
			for obstacle in obstacles:
				clearance = minf(clearance, obstacle.distance_squared_to(Vector2(x, 0.0)))
			if clearance >= gap * gap:
				return x
			if clearance > best_clearance:
				best = x
				best_clearance = clearance
	return best


func note_x_for(note: Dictionary) -> float:
	var id := String(note.get("id", ""))
	if display_x.has(id):
		return float(display_x[id])
	var lane := clampi(int(note.get("lane", 0)), 0, Rules.LANE_COUNT - 1)
	if note.has("chain_width"):
		return rect.get_center().x + (-1 if lane == 0 else 1) * half * maxf(0.09, float(note.chain_width))
	var half_left := rect.position.x + float(lane) * half
	var offset := clampf(float(note.get("x_offset", 0.5)), 0.0, 1.0)
	var span := 1.0 - 2.0 * margin
	return half_left + half * (margin + span * offset)


func note_screen_position(note: Dictionary, timeline: ScanTimeline) -> Vector2:
	var x := note_x_for(note)
	var y := timeline.note_y(note, top, bottom)
	return Vector2(x, y)


func chord_partner(note: Dictionary) -> Dictionary:
	var partner: Dictionary = chord_partner_by_id.get(String(note.get("id", "")), {})
	if partner.is_empty():
		return {}
	var partner_state := String(partner["state"])
	if partner_state != "pending" and partner_state != "holding":
		return {}
	return partner


func transfer_target(note: Dictionary) -> Dictionary:
	if String(note["type"]) != "hold":
		return {}
	var target: Dictionary = transfer_target_by_id.get(String(note.get("id", "")), {})
	if target.is_empty():
		return {}
	var target_state := String(target["state"])
	if target_state != "pending" and target_state != "holding":
		return {}
	return target


func active_transfer_hint() -> Dictionary:
	if session == null:
		return {}
	for note: Dictionary in hold_notes:
		if (
			String(note["state"]) == "holding"
			and (String(note.get("pattern", "")) == "transfer" or note.get("transfer_role") == "out")
		):
			var target := transfer_target(note)
			if not target.is_empty() and String(target["state"]) == "pending":
				return {
					"from": int(note["lane"]),
					"to": int(target["lane"]),
					"time_sec": float(target["time_sec"]),
					"group_index": int(group_index_by_note_id.get(String(target["id"]), -1)),
				}
	return {}


func _is_note_queued_roll(note: Dictionary) -> bool:
	if session == null or String(note.get("pattern", "")) != "roll":
		return false
	return bool(session.is_note_queued_roll(note))


func next_pending_group() -> Dictionary:
	var empty := {"time_sec": -1.0, "notes": [], "group_index": -1}
	if session == null:
		return empty
	while _hud_group_cursor < session_groups.size():
		var group: Dictionary = session_groups[_hud_group_cursor]
		var pending: Array[Dictionary] = []
		for note_v: Variant in group["notes"]:
			var note: Dictionary = note_v
			if String(note["state"]) == "pending" and not _is_note_queued_roll(note):
				pending.append(note)
		if not pending.is_empty():
			return {
				"time_sec": float(group["time_sec"]),
				"notes": pending,
				"group_index": _hud_group_cursor,
			}
		_hud_group_cursor += 1
	return empty


func group_lane_flags(group: Dictionary) -> Array[bool]:
	var flags: Array[bool] = []
	for lane in Rules.LANE_COUNT:
		flags.append(false)
	var notes: Array = group.get("notes", [])
	for note: Variant in notes:
		var note_dict: Dictionary = note
		if String(note_dict.get("pattern", "")) == "roll":
			flags[0] = true
			flags[1] = true
			continue
		var lane := clampi(int(note_dict["lane"]), 0, Rules.LANE_COUNT - 1)
		flags[lane] = true
	return flags


func format_group_keys(group: Dictionary) -> String:
	var notes: Array = group.get("notes", [])
	if notes.size() == 2 and notes[0].type == "hold" and notes[1].type == "hold":
		return "DOUBLE LOCK" if notes[0].pattern == "lock" and notes[1].pattern == "lock" else "DOUBLE HOLD"
	var hold_suffix := ""
	for note_v: Variant in notes:
		var note: Dictionary = note_v
		if String(note.get("pattern", "")) == "roll":
			return "DOUBLE HOLD"
		if String(note.get("type", "")) == "hold":
			if note.get("pattern", "") == "lock":
				hold_suffix = " LOCK"
	var flags := group_lane_flags(group)
	var keys: Array[String] = []
	for lane in Rules.LANE_COUNT:
		if flags[lane]:
			keys.append(String(Rules.LANE_KEYS[lane]))
	return " + ".join(keys) + hold_suffix


func note_span_screens(note: Dictionary) -> int:
	if session == null or session.timeline == null:
		return 1
	var timeline: ScanTimeline = session.timeline
	var start_time := float(note.get("time_sec", 0.0))
	var end_time := start_time + float(note.get("duration_sec", 0.0))
	var start_pass := int(note.get("pass_index", timeline.pass_index_for_time(start_time)))
	var end_pass := timeline.pass_index_for_time(maxf(start_time, end_time - 0.001))
	return maxi(1, end_pass - start_pass + 1)


func upcoming_group_labels(
	after_group_index: int,
	limit: int,
	skip_roll_chain_index: int = -1
) -> Array[String]:
	var labels: Array[String] = []
	if session == null or limit <= 0 or after_group_index < 0:
		return labels
	var group_index := after_group_index + 1
	while group_index < session_groups.size() and labels.size() < limit:
		var group: Dictionary = session_groups[group_index]
		var pending: Array[Dictionary] = []
		var roll_note: Dictionary = {}
		for note_v: Variant in group["notes"]:
			var note: Dictionary = note_v
			if String(note["state"]) != "pending" or _is_note_queued_roll(note):
				continue
			if (
				skip_roll_chain_index >= 0
				and String(note.get("pattern", "")) == "roll"
				and int(note.get("roll_chain_index", -1)) == skip_roll_chain_index
			):
				continue
			pending.append(note)
			if roll_note.is_empty() and String(note.get("pattern", "")) == "roll":
				roll_note = note
		if pending.is_empty():
			group_index += 1
			continue
		if not roll_note.is_empty():
			var chain_index := int(roll_note.get("roll_chain_index", -1))
			if chain_index >= 0 and chain_index < session.roll_chains.size():
				var chain: Dictionary = session.roll_chains[chain_index]
				if String(chain["state"]) == "pending":
					labels.append("DOUBLE HOLD")
					var chain_end := float(chain["end_sec"])
					group_index += 1
					while (
						group_index < session_groups.size()
						and float(session_groups[group_index]["time_sec"]) <= chain_end + 0.0015
					):
						group_index += 1
					continue
		labels.append(format_group_keys({"notes": pending}))
		group_index += 1
	return labels
