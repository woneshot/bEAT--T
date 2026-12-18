extends RefCounted

## Replay actual key transitions against the song clock, even across slow frames.
var _events: Array[Dictionary] = []
var _next := 0


func _init(session: GameSession) -> void:
	for note: Dictionary in session.notes:
		if session.roll_input_mode == "hold_both" and note.get("pattern", "") == "roll":
			continue
		var start := float(note.time_sec)
		var length := float(note.duration_sec) if note.type == "hold" else 0.055
		_add_key(note.lane, start, start + length)
	for chain: Dictionary in session.roll_chains:
		for lane in 2:
			_add_key(lane, chain.start_sec, chain.end_sec + 0.03)
	_events.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if a.time == b.time:
			return not a.down and b.down
		return a.time < b.time)


func _add_key(lane: int, start: float, finish: float) -> void:
	_events.append({"time": start, "lane": lane, "down": true})
	_events.append({"time": finish, "lane": lane, "down": false})


func advance(session: GameSession, now: float, keys: Array[bool]) -> int:
	var pressed := 0
	while _next < _events.size() and _events[_next].time <= now:
		var event := _events[_next]
		_next += 1
		var lane := int(event.lane)
		session.advance(event.time, keys)
		keys[lane] = event.down
		session.advance(event.time, keys)
		if event.down:
			session.press_lane(lane, event.time, keys)
			pressed |= 1 << lane
	session.advance(now, keys)
	return pressed
