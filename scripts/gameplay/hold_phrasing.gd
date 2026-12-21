extends RefCounted

const Support = preload("res://scripts/audio/layer_support.gd")

# Match a hold to a continuous line of sound. A detected long event can
# carry the gesture by itself. Otherwise inspect the smoothed RMS envelope
# for a sustained layer beneath shorter attacks, stopping at an actual decay.
static func _sound_end(a: Dictionary, n: Dictionary, target: float) -> float:
	var start := float(n.time_sec)
	var end := minf(float(a.duration_sec) - 0.10, target)
	var id := int(n.get("source_event_index", -1))
	var event_end := start
	if id >= 0 and id < a.events.size():
		var e: Dictionary = a.events[id]
		event_end = float(e.time_sec) + float(e.duration_sec)
	var curve: PackedFloat32Array = a.get("harmonic_curve", PackedFloat32Array())
	if curve.is_empty():
		return minf(end, event_end)
	var hz := float(a.energy_frame_rate)
	var zero := float(a.get("energy_time_offset_sec", 0.0))
	var lo := clampi(roundi((start - zero) * hz), 0, curve.size())
	var hi := mini(curve.size(), roundi((end - zero) * hz))
	var attack := 0.0
	for i in range(lo, mini(hi, lo + ceili(hz * 0.15))):
		attack = maxf(attack, curve[i])
	var threshold := maxf(0.036, attack * 0.42)
	var silent := 0
	var slack := maxi(1, roundi(hz * 0.08))
	for i in range(lo, hi):
		silent = silent + 1 if curve[i] < threshold else 0
		if silent >= slack:
			return minf(end, maxf(event_end, (i - silent + 1) / hz + zero))
	return end


static func _hold(n: Dictionary, duration: float, locked: bool, figure: String) -> void:
	n.type = "hold"
	n.duration_sec = duration
	n.pattern = "lock" if locked else ""
	n.figure = figure
	n.mapping_reason = figure
	n.sustain_score = maxf(float(n.get("sustain_score", 0.0)), minf(1.0, duration / 1.5))


static func _plain(n: Dictionary) -> bool:
	return n.type == "tap" and n.pattern == "" and n.get("figure", "") == ""


static func _next(notes: Array, i: int, duration: float) -> float:
	return float(notes[i].time_sec) if i < notes.size() else duration


# The next hand enters while the previous lock is still ringing. Leave room
# to release and re-press each key. No extra head can hide inside the run.
static func _relay(notes: Array, start: int, a: Dictionary, limit: float, pedal: bool) -> int:
	var stop := start + 1
	while stop < mini(start + 6, notes.size()):
		var n: Dictionary = notes[stop]
		var step := float(n.time_sec - notes[stop - 1].time_sec)
		if not _plain(n) or n.time_sec > limit or step < 0.34 or step > 0.735:
			break
		stop += 1
	while stop - start >= 4 and _next(notes, stop, a.duration_sec) - notes[stop - 1].time_sec < 0.48:
		stop -= 1
	if stop - start < 4:
		return 0
	var tail := float(notes[stop - 1].time_sec)
	var end := minf(tail + 0.68, _next(notes, stop, a.duration_sec) - 0.18)
	if _sound_end(a, notes[start], end) < tail + 0.27:
		return 0
	var lane := int(notes[start].lane)
	for i in range(start, stop):
		var n: Dictionary = notes[i]
		var j := i - start
		var until := end
		var following := _next(notes, i + 1, a.duration_sec)
		if pedal:
			n.lane = lane if j == 0 else 1 - lane
			if j > 0:
				until = minf(end - 0.04, minf(n.time_sec + 0.44, following - 0.14))
		else:
			n.lane = (lane + j) % 2
			if i + 1 < stop:
				until = minf(following + 0.30, minf(_next(notes, i + 2, a.duration_sec) - 0.16, end - 0.08))
		n.x_offset = 0.32 if n.lane == 0 else 0.68
		_hold(n, until - n.time_sec, true, "lock_pedal" if pedal else "lock_relay")
	return stop - start


# Retain each audible head beneath the principal sustained line. An optional
# short sustain in the answer still needs time for a separate release.
static func _independent(notes: Array, start: int, a: Dictionary, minimum: float, short_hold: bool) -> int:
	var first: Dictionary = notes[start]
	var t := float(first.time_sec)
	if first.role not in ["BASS", "KICK", "MELODY", "RIFF", "LEAD", "HARMONY", "ENSEMBLE_ACCENT"]:
		return 0
	var stop := start + 1
	while stop < mini(start + 6, notes.size()):
		var n: Dictionary = notes[stop]
		var dt := float(n.time_sec - notes[stop - 1].time_sec)
		if not _plain(n) or dt < minimum or dt > 0.51 or n.time_sec - t > 1.85:
			break
		stop += 1
	while stop - start >= 4 and _next(notes, stop, a.duration_sec) - notes[stop - 1].time_sec < minimum:
		stop -= 1
	if stop - start < 4:
		return 0
	var last := float(notes[stop - 1].time_sec)
	var until := minf(last + 0.26, _next(notes, stop, a.duration_sec) - minimum)
	until = _sound_end(a, first, until)
	if until < last - 0.015 or until - t < 0.57:
		return 0
	_hold(first, until - t, true, "lock_lead")
	var played_hold := false
	for i in range(start + 1, stop):
		var n: Dictionary = notes[i]
		n.lane = 1 - int(first.lane)
		n.x_offset = lerpf(0.18, 0.82, float(i - start - 1) / (stop - start - 2))
		n.figure = "lock_response"
		var room := minf(_room(a, n.time_sec) - 0.016, _next(notes, i + 1, a.duration_sec) - float(n.time_sec) - minimum)
		if short_hold and not played_hold and room >= 0.235:
			var end := _sound_end(a, n, n.time_sec + minf(0.52, room))
			if end - n.time_sec >= 0.235:
				_hold(n, end - n.time_sec, false, "lock_answer_hold")
				played_hold = true
	return stop - start


static func _sustain(notes: Array, i: int, a: Dictionary, beat: float, minimum: float, simple := false) -> bool:
	var n: Dictionary = notes[i]
	if n.role not in ["MELODY", "BASS", "VOCAL", "RIFF", "HARMONY", "LEAD", "PAD", "ENSEMBLE_ACCENT"]:
		return false
	var stop := i + 1
	while not simple and stop < notes.size() and stop <= i + 2 and notes[stop].lane != n.lane and _plain(notes[stop]):
		stop += 1
	var room := minf(_room(a, n.time_sec) - 0.016, _next(notes, stop, a.duration_sec) - float(n.time_sec) - minimum)
	if room < 0.30:
		return false
	var length := minf(beat * 1.5, room)
	var event_id := int(n.get("source_event_index", -1))
	if event_id >= 0 and event_id < a.events.size():
		var natural := float(a.events[event_id].duration_sec)
		if natural >= 0.26 and natural < length:
			length = natural
	var end := _sound_end(a, n, n.time_sec + length)
	if end - n.time_sec < maxf(0.30 if simple else 0.255, beat * 0.48):
		return false
	_hold(n, end - n.time_sec, false, "sustained_voice")
	return true


# Estimate the available interval on the fastest scan once for all three
# projections. Slowing down must never add or remove a finger action.
static func _room(a: Dictionary, t: float) -> float:
	var turns: PackedFloat64Array = a.get("fast_turns", PackedFloat64Array())
	var j := turns.bsearch(t + 0.0005)
	return float(turns[j] - t) if j < turns.size() else INF


static func _transfer(notes: Array, i: int, a: Dictionary, minimum: float, beat: float, exit: bool) -> bool:
	if i + 1 >= notes.size() or not _plain(notes[i + 1]):
		return false
	var first: Dictionary = notes[i]
	var second: Dictionary = notes[i + 1]
	var step := float(second.time_sec - first.time_sec)
	if step < 0.215 or step > minf(0.92, beat * 1.45):
		return false
	var gap := _next(notes, i + 2, a.duration_sec) - float(second.time_sec)
	var room := minf(_room(a, second.time_sec) - 0.018, gap - minimum)
	var crosses := step > _room(a, first.time_sec) + 0.000001
	if room < 0.205 and exit and not crosses:
		room = gap - minimum
	if room < 0.205 or (crosses and not exit):
		return false
	if not exit and not (first.accent or second.accent or first.role != second.role):
		return false
	var until := float(second.time_sec) + minf(room, maxf(0.235, step))
	if _sound_end(a, first, second.time_sec) < second.time_sec - 0.028:
		return false
	until = _sound_end(a, second, until)
	if until - second.time_sec < 0.205:
		return false
	_hold(first, step, false, "pass_across")
	_hold(second, until - second.time_sec, false, "pass_across")
	first.pattern = "transfer"
	second.pattern = "transfer"
	second.lane = 1 - int(first.lane)
	for n: Dictionary in [first, second]:
		n.x_offset = 0.80 if n.lane == 0 else 0.20
	return true


static func _double(notes: Array, i: int, a: Dictionary, beat: float, minimum: float, prominent: bool) -> bool:
	var n: Dictionary = notes[i]
	var t := float(n.time_sec)
	var pair := i + 1 < notes.size() and absf(notes[i + 1].time_sec - t) < 0.001
	if pair and not _plain(notes[i + 1]):
		return false
	if not pair and not prominent and not n.accent and n.strength < 0.73:
		return false
	var next := _next(notes, i + (2 if pair else 1), a.duration_sec)
	var room := minf(next - t - minimum, _room(a, t) - 0.014)
	if room < 0.218:
		return false
	var end := _sound_end(a, n, t + minf(room, beat * 0.92))
	if end - t < 0.218:
		return false
	_hold(n, end - t, false, "dual_accent")
	n.lane = 0
	n.x_offset = 0.58
	if not pair:
		notes.insert(i + 1, n.duplicate())
	var partner: Dictionary = notes[i + 1]
	_hold(partner, end - t, false, "dual_accent")
	partner.lane = 1
	partner.x_offset = 0.42
	return true


# A lock-led arrangement needs repeated sustained calls with distinct rhythmic
# answers. Dense staccato or an isolated long intro is insufficient.
static func _lock_themes(a: Dictionary) -> Dictionary:
	var themes := {}
	if a.get("groove", {}).get("style", "") != "layered":
		return themes
	var anchors: Array = a.get("musical_skeleton", [])
	for i in range(anchors.size() - 3):
		var n = anchors[i]
		var duration := float(n.duration_sec)
		if duration < 0.37 or n.role == anchors[i + 1].role:
			continue
		var span := float(anchors[i + 3].time_sec - n.time_sec)
		if span < 0.4 or span > 1.3 or duration < span * 0.39:
			continue
		themes[n.phrase_id] = true
	return themes


# Follow a low-band attack through the next drum hits, while preserving
# the actual solo notes on the other lane. No new attack is invented.
static func _bass_hold(notes: Array, i: int, a: Dictionary, beat: float, minimum: float, simple: bool) -> bool:
	var n: Dictionary = notes[i]
	var t := float(n.time_sec)
	var tail := Support.bass_end(a, t, true)
	if tail - t < 0.265:
		return false
	var stop := i + 1
	if not simple:
		while stop < notes.size() and stop <= i + 3 and notes[stop].lane != n.lane and _plain(notes[stop]):
			if stop + 1 < notes.size() and notes[stop + 1].time_sec - notes[stop].time_sec < 0.0015:
				break
			stop += 1
	var end := minf(tail, minf(t + minf(_room(a, t) - 0.018, beat * 1.5),
		_next(notes, stop, a.duration_sec) - minimum))
	if end - t < (0.305 if simple else 0.235):
		return false
	_hold(n, end - t, false, "sustained_bass")
	return true


# Keep the pulse readable. Easy voices get one action at a time and
# prepared cadences. Introduce handoffs only in quieter phrases.
static func _simple(notes: Array, a: Dictionary, opts: Dictionary, beat: float, plan: Array, stats: Dictionary) -> void:
	var recovery := maxf(float(opts.min_same_lane_interval_ms) * 0.001, 0.25)
	var next_color := 0.0
	var next_pair := 0.0
	var next_pass := 0.0
	var free := -INF
	var section := 0
	var i := 0
	while i < notes.size():
		var n: Dictionary = notes[i]
		var t := float(n.time_sec)
		while section + 1 < plan.size() and t >= plan[section].end:
			section += 1
		var part: Dictionary = plan[section]
		var ready := t >= free + recovery - 0.0005
		free = maxf(free, t + n.duration_sec)
		if not ready or t < next_color or not _plain(n):
			i += 1
			continue
		var gap := _next(notes, i + 1, a.duration_sec) - t
		var pause: bool = part.kind == "rest" or (part.transition and part.end - t < beat * 2.5)
		var strong: bool = n.accent or n.strength >= 0.80 or n.skeleton_tier == 0
		var on_beat := absf(t - a.beat_zero_sec - snappedf(t - a.beat_zero_sec, beat)) < 0.04
		var pair := gap < 0.001
		if t >= next_pass and (pause or not part.active) and gap >= 0.36 and _transfer(notes, i, a, recovery, beat, false):
			stats.transfers += 1
			free = notes[i + 1].time_sec + notes[i + 1].duration_sec
			next_color = free + beat * 6.0
			next_pass = free + beat * 30.0
			i += 2
			continue
		if opts.max_chord_size >= 2 and t >= next_pair and on_beat and (pair or strong):
			var room := _next(notes, i + (2 if pair else 1), a.duration_sec) - t - recovery
			if minf(room, _room(a, t) - 0.014) >= 0.31 and _double(notes, i, a, beat, recovery, pause):
				stats.dual += 1
				free = t + n.duration_sec
				next_color = free + beat * 4.0
				next_pair = free + beat * 18.0
				i += 2
				continue
			if not pair and gap >= recovery and part.active and part.kind in ["peak", "final"]:
				n.lane = 0
				n.x_offset = 0.38
				n.figure = "pulse_pair"
				var other := n.duplicate()
				other.lane = 1
				other.x_offset = 0.62
				notes.insert(i + 1, other)
				stats.pulse_pairs += 1
				next_pair = t + beat * 14.0
				next_color = t + beat * 2.0
				i += 2
				continue
		if not pair and gap >= recovery + 0.3 and (strong or pause or n.role in ["MELODY", "BASS", "RIFF", "LEAD", "VOCAL"]):
			var changed := _bass_hold(notes, i, a, beat, recovery, true)
			if changed:
				stats.bass += 1
			elif _sustain(notes, i, a, beat, recovery, true):
				changed = true
				stats.voices += 1
			if changed:
				free = t + n.duration_sec
				next_color = free + beat * 6.0
		i += 1


static func apply(notes: Array, a: Dictionary, opts: Dictionary, beat: float, plan: Array) -> Dictionary:
	var stats := {"relays": 0, "pedals": 0, "dual": 0, "responses": 0, "voices": 0, "transfers": 0, "pulse_pairs": 0, "bass": 0}
	if plan.is_empty() or not plan[0].has("active") or opts.custom_fingers:
		return stats
	if opts.difficulty == "low":
		_simple(notes, a, opts, beat, plan, stats)
		return stats
	if not opts.get("hand_phrases", false):
		return stats
	var extra: bool = opts.difficulty == "extra"
	var minimum := float(opts.double_interval_ms) / 1000.0
	var free := 0.0
	var next_run := 0.0
	var next_lead := 0.0
	var next_hold := 0.0
	var next_dual := 0.0
	var next_pass := 0.0
	var last_accent := -INF
	var themes := _lock_themes(a)
	var lock_focus := themes.size() >= maxi(3, ceili(a.duration_sec / 23.0))
	stats.lock_themes = themes.size()
	var spacing := maxf(beat * 2.0, 0.85)
	stats.lock_focus = lock_focus
	var section := 0
	var i := 0
	while i < notes.size():
		var n: Dictionary = notes[i]
		var t := float(n.time_sec)
		while section + 1 < plan.size() and plan[section].end <= t:
			section += 1
		var p: Dictionary = plan[section]
		var ready := t >= free + minimum - 0.0005
		free = maxf(free, t + float(n.duration_sec))
		if not ready or not _plain(n) or t < beat:
			i += 1
			continue
		var gap := _next(notes, i + 1, a.duration_sec) - t
		var cadence: bool = p.transition and t >= p.end - 3.0 * beat
		var pause: bool = not p.active or cadence
		if opts.max_chord_size >= 2 and t >= next_run and pause and t - last_accent > spacing:
			var pedal: bool = (int(p.theme) + stats.relays + stats.pedals) % 2 == 1
			var count := _relay(notes, i, a, p.end + beat, pedal)
			if count > 0:
				stats["pedals" if pedal else "relays"] += 1
				next_run = t + (22.0 if lock_focus else 76.0) * beat
				last_accent = t
				i += count
				free = maxf(t + float(n.duration_sec), notes[i - 1].time_sec + notes[i - 1].duration_sec)
				next_hold = free + beat * 2.0
				continue
		# At the exit, two hands can sustain only if no attack is displaced.
		if opts.max_chord_size >= 2 and t >= next_dual and (cadence or p.kind == "rest") and gap >= beat * 1.45:
			var end := _sound_end(a, n, t + minf(beat * 4.0, gap - minimum))
			if end - t >= maxf(0.55, beat * 1.15):
				_hold(n, end - t, true, "cadence")
				var partner := n.duplicate()
				n.lane = 0
				n.x_offset = 0.5
				partner.lane = 1
				partner.x_offset = 0.5
				notes.insert(i + 1, partner)
				stats.dual += 1
				free = end
				next_dual = end + (22.0 if lock_focus else 36.0) * beat
				last_accent = t
				i += 2
				continue
		if t >= next_hold and not pause and gap > 0.0 and _bass_hold(notes, i, a, beat, minimum, false):
			stats.bass += 1
			free = t + n.duration_sec
			next_hold = free + beat * (4.0 if extra else 6.0)
			i += 1
			continue
		if t - last_accent > spacing:
			var allow_pass: bool = pause or extra or (n.accent and p.kind in ["peak", "final"])
			var handoff: bool = pause or (extra and n.accent and t >= next_pass + 10.0 * beat)
			if allow_pass and t >= next_pass and _transfer(notes, i, a, minimum, beat, handoff):
				stats.transfers += 1
				free = notes[i + 1].time_sec + notes[i + 1].duration_sec
				next_pass = free + (11.0 if pause else 19.0) * beat
				last_accent = t
				i += 2
				continue
			if opts.max_chord_size >= 2 and t >= next_dual and _double(notes, i, a, beat, minimum, pause):
				stats.dual += 1
				free = t + n.duration_sec
				next_dual = free + (11.0 if extra else 15.0) * beat
				last_accent = t
				i += 2
				continue
		if gap < minimum:
			i += 1
			continue
		if p.active and not cadence and t >= next_lead and t >= next_hold and t - last_accent > spacing:
			var count := _independent(notes, i, a, minimum, stats.responses % 3 != 1)
			if count > 0:
				stats.responses += 1
				free = maxf(t + float(n.duration_sec), notes[i + count - 1].time_sec + notes[i + count - 1].duration_sec)
				var featured: bool = lock_focus and themes.has(n.get("phrase_id", -1))
				next_lead = free + (8.0 if featured else 34.0) * beat
				last_accent = t
				next_hold = free + 3.0 * beat
				i += count
				continue
		if t >= next_hold and _sustain(notes, i, a, beat, minimum):
			stats.voices += 1
			free = t + float(n.duration_sec)
			next_hold = free + (7.0 if p.active else 4.0) * beat
		i += 1
	return stats
