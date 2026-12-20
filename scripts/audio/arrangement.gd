extends RefCounted

const Settings = preload("res://scripts/gameplay/game_settings.gd")
const LAYERS := {"low": 1, "mid": 2, "high": 3, "extra": 4}
const SEPARATION := {"low": 0.38, "mid": 0.235, "high": 0.17, "extra": 0.14}


# Keep original tier and confidence for independent comparison across versions.
# A local log-energy contrast is a ranking hint, not a loudness measurement.
static func score(skeleton: Array, events: Array, attacks: Array, plan: Array) -> void:
	var pos := 0
	for i in skeleton.size():
		var a: Dictionary = skeleton[i]
		var e: Dictionary = events[a.anchor_id]
		var t := float(a.time_sec)
		while pos < attacks.size() and attacks[pos][0] < t - 0.045:
			pos += 1
		var spectral := 0.0
		var j := pos
		while j < attacks.size() and attacks[j][0] <= t + 0.045:
			spectral = maxf(spectral, attacks[j][1])
			j += 1
		var local := 0.0
		var count := 0
		var masked := false
		for k in range(maxi(0, i - 4), mini(skeleton.size(), i + 5)):
			if k == i or absf(skeleton[k].time_sec - t) > 0.8:
				continue
			var near: Dictionary = events[skeleton[k].anchor_id]
			var level := float(near.get("energy", 0.0))
			local += log(1.0 + level * 12.0)
			count += 1
			if t > near.time_sec and t - near.time_sec < 0.085 and level > e.get("energy", 0.0) * 1.45:
				masked = true
		var contrast := log(1.0 + 12.0 * float(e.get("energy", 0.0))) - local / maxi(count, 1)
		var focus: String = plan[a.phrase_id].focus
		var weight := clampf(0.52 * a.salience + 0.17 * a.focus_match + 0.19 * spectral
				+ 0.12 * e.get("prominence", 0.5) + 0.09 * clampf(contrast, -1.0, 1.0)
				- (0.22 if masked else 0.0), 0.0, 1.0)
		var layer := 4
		if not masked and (a.tier == 0 or (spectral >= 0.8 and weight >= 0.59)):
			layer = 0
		elif a.focus_match >= 0.72 and weight >= 0.44:
			layer = 1
		elif a.accent or a.sustain:
			layer = 2
		elif weight >= 0.35:
			layer = 3
		a.merge({"part": focus, "layer": layer, "priority": weight, "support": spectral, "masked": masked})


# A phrase's primary voice is sticky. Ornament, detail and masked
# candidates may lose a close contest, but a core accent is never demoted.
static func bias(layer: int, weight: float, level: String) -> float:
	if layer == 0:
		return 0.08 + 0.09 * weight
	if layer == 1:
		return 0.045 + 0.045 * weight
	return -0.12 if layer > LAYERS[level] else 0.0


static func _by_time(a: Dictionary, b: Dictionary) -> bool:
	return a.time < b.time


static func _make_tap(a: Dictionary, time: float) -> Dictionary:
	return {
		"time": time, "type": "tap", "duration": 0.0, "pattern": "", "accent": a.accent,
		"strength": a.salience, "energy": a.priority, "source_event_index": a.anchor_id,
		"mapping_reason": "core_attack" if a.layer == 0 else "phrase_voice",
		"role": a.role, "pitch": a.pitch, "register": a.register, "skeleton_tier": a.tier,
		"focus": a.part, "motif_id": a.motif_id, "bar_index": a.bar_index, "phrase_id": a.phrase_id,
		"timing_mode": a.timing_mode, "quantization_error_sec": time - a.time_sec, "anchored": true, "layer": a.layer,
	}


# Preserve the first clear attack even when a stronger neighbour wins the
# bar budget. Suppress speculative pulses before the first sound.
static func opening(groups: Array, skeleton: Array, options: Dictionary, duration: float) -> void:
	if skeleton.is_empty() or not skeleton[0].has("layer"):
		return
	var head := {}
	for a: Dictionary in skeleton:
		if a.time_sec < 0.0 or a.time_sec > duration - 0.18 or a.time_sec > skeleton[0].time_sec + 0.35:
			break
		if a.masked or a.confidence < 0.45 or a.salience < 0.45 or a.role == "UNKNOWN":
			continue
		head = a
		break
	if head.is_empty():
		return
	var t := float(head.time_sec)
	var gap := maxf(options.min_global_gap_ms * 0.001, SEPARATION[options.difficulty])
	while not groups.is_empty():
		var g: Dictionary = groups[0]
		if g.time >= t + gap - 0.001:
			break
		if g.get("pattern", "") in ["transfer", "roll"]:
			return
		if absf(g.time - t) <= 0.045 and g.get("source_event_index", -1) == head.event_id:
			return
		if g.time < t - 0.045 and g.get("source_event_index", -1) >= 0:
			return
		groups.pop_front()
	var tap := _make_tap(head, t)
	tap.source_event_index = head.event_id
	tap.mapping_reason = "first_attack"
	groups.push_front(tap)


# Recover a missing musical cue only inside a playable gap. Pauses without
# a trustworthy native attack are left alone, including quiet phrase tails.
static func weave(groups: Array, skeleton: Array, options: Dictionary, beat: float, duration: float,
		grid_step: float = 0.0, origin: float = 0.0) -> Dictionary:
	var level: String = options.difficulty
	var result := {"recovered": 0, "restored_voice": 0, "layers": [0, 0, 0, 0, 0]}
	if groups.is_empty() or skeleton.is_empty() or not skeleton[0].has("layer"):
		return result
	var by_id := {}
	for a: Dictionary in skeleton:
		by_id[a.anchor_id] = a
	for g: Dictionary in groups:
		var source: Dictionary = by_id.get(g.get("source_event_index", -1), {})
		g.layer = source.get("layer", 3)
		result.layers[g.layer] += 1
	var limit := ceili((duration - Settings.INTRO_SECONDS) * Settings.DIFFICULTY_CONFIG[level].max_groups_per_second)
	var budget := mini(limit - groups.size(), ceili(groups.size() * 0.10))
	if budget <= 0:
		return result
	var gap := maxf(options.min_global_gap_ms * 0.001, SEPARATION[level])
	var guard := maxf(options.roll_guard_sec, options.transfer_guard_sec)
	var previous := Settings.INTRO_SECONDS - gap
	var i := 0
	var additions := []
	var per_bar := {}
	var best := {}
	for a: Dictionary in skeleton:
		if a.layer > LAYERS[level] or a.masked or a.role == "UNKNOWN":
			continue
		var core: bool = a.layer == 0 and a.support >= 0.80
		var lead: bool = a.layer <= 1 and a.focus_match >= 0.80 and a.priority >= 0.63
		if not core and not lead:
			continue
		var t := float(a.time_sec)
		if grid_step > 0.0:
			t = origin + snappedf(t - origin, grid_step)
		if absf(t - a.time_sec) > 0.045:
			continue
		if t < Settings.INTRO_SECONDS or t > duration - 0.18:
			continue
		while i < groups.size() and groups[i].time <= t:
			var g: Dictionary = groups[i]
			var extra := guard if g.get("pattern", "") in ["roll", "transfer", "lock"] else gap
			previous = maxf(previous, g.time + g.duration + extra - gap)
			i += 1
		var next := duration
		if i < groups.size():
			next = groups[i].time
			if groups[i].get("pattern", "") in ["roll", "transfer", "lock"]:
				next -= guard - gap
		if minf(t - previous, next - t) < gap or (not core and next - previous < beat * 1.5):
			continue
		var priority := float(a.priority) + (0.24 if core else 0.0)
		if not best.has(i) or priority > best[i].priority:
			best[i] = {"anchor": a, "time": t, "priority": priority}
	var ranked := best.values()
	ranked.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.priority > b.priority)
	for entry: Dictionary in ranked:
		var a: Dictionary = entry.anchor
		if per_bar.get(a.bar_index, 0) >= (2 if level in ["high", "extra"] else 1):
			continue
		per_bar[a.bar_index] = int(per_bar.get(a.bar_index, 0)) + 1
		additions.append(_make_tap(a, entry.time))
		result.layers[a.layer] += 1
		result.recovered += 1
		result.restored_voice += int(a.layer == 1)
		if additions.size() >= budget:
			break
	if not additions.is_empty():
		groups.append_array(additions)
		groups.sort_custom(_by_time)
	return result
