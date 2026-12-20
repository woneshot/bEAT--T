extends RefCounted

# A figure only changes the fingering of audible groups. The scan never
# provides a metronome and no pair needs a third key.
const HOT := ["peak", "final"]
const SHAPES := ["mirror_in", "mirror_out", "diamond", "hourglass", "columns"]
const MINIMUM := {"extra": 0.100, "high": 0.132, "mid": 0.205}


static func _groups(notes: Array, a: Dictionary) -> Array:
	var groups := []
	var busy := -INF
	var groove: Dictionary = a.groove
	var step := float(groove.get("step", 0))
	var phase := float(groove.get("phase", 0))
	var i := 0
	while i < notes.size():
		var n: Dictionary = notes[i]
		var t := float(n.time_sec)
		var entry := {"time": t, "heads": [], "clear": true, "before": t - busy,
			"strong": false, "weight": 0.0, "tick": -1, "primary": false, "theme": 0}
		var id := int(n.get("source_event_index", -1))
		var ref: Dictionary = a.musical_skeleton[id] if id >= 0 and id < a.musical_skeleton.size() else {}
		var weight := float(ref.get("support", n.get("strength", 0.0)))
		entry.weight = maxf(weight, float(n.get("strength", 0.0)))
		entry.strong = entry.weight >= 0.67 or n.accent or n.get("skeleton_tier", 3) == 0
		entry.audible = id >= 0 or n.get("spectral_index", -1) >= 0 or n.has("attack")
		entry.role = n.role
		entry.theme = int(ref.get("groove_theme", n.get("theme", 0)))
		entry.stage = n.get("intensity_stage", "groove")
		entry.shared = ref.get("shared_drum", false)
		if step > 0.0 and groove.get("confidence", 0) >= 0.42:
			var tick := roundi((t - phase) / step)
			if absf(t - phase - tick * step) <= minf(0.040, step * 0.34):
				entry.tick = tick
				entry.primary = posmod(tick, 4) == groove.bass_phase
		while i < notes.size() and notes[i].time_sec - t < 0.001:
			var head: Dictionary = notes[i]
			if head.type != "tap" or head.pattern != "" or head.get("figure", "") != "":
				entry.clear = false
			busy = maxf(busy, t + float(head.duration_sec))
			entry.heads.append(head)
			i += 1
		groups.append(entry)
	return groups


static func _mark(n: Dictionary, figure: String, j: int, count: int, x: float) -> void:
	n.figure = figure
	n.run_index = j
	n.run_length = count
	n.x_offset = snappedf(clampf(x, 0.105, 0.895), 0.001)


static func _pair(g: Dictionary, name: String, j: int, count: int) -> void:
	var f := float(j) / maxi(1, count - 1)
	var x := 0.5
	match name:
		"mirror_in": x = lerpf(0.14, 0.86, f)
		"mirror_out": x = lerpf(0.86, 0.14, f)
		"diamond": x = 0.14 + absf(2.0 * f - 1.0) * 0.72
		"hourglass": x = 0.86 - absf(2.0 * f - 1.0) * 0.72
		"call_response": x = 0.25 if j % 2 == 0 else 0.66
		"backbeat": x = 0.30 if j % 2 == 0 else 0.70
		"drums": x = 0.36
		"run_accent": x = 0.72
	if g.heads.size() == 1:
		g.heads.append(g.heads[0].duplicate())
	for lane in 2:
		var n: Dictionary = g.heads[lane]
		n.lane = lane
		n.accent = true
		n.mapping_reason = "paired_accent"
		_mark(n, name, j, count, x if lane == 0 else 1.0 - x)


static func _space(groups: Array, end: int, gap: float) -> bool:
	return end == groups.size() or groups[end].before >= gap - 0.0005


# Consecutive, equally spaced accents can be played as both hands together
# or as a single-hand staircase landing on a pair.
static func _staircase(groups: Array, start: int, level: String, style: String, order: int) -> int:
	var gap := float(MINIMUM[level])
	var first: Dictionary = groups[start]
	if not first.strong or first.before < gap or start + 2 >= groups.size():
		return 0
	var step := float(groups[start + 1].time) - float(first.time)
	if step < gap - 0.0005 or step > 0.39:
		return 0
	var max_size := 6 if level == "extra" else 5
	var best := 0
	var weight := 0.0
	var strong := 0
	for j in mini(max_size, groups.size() - start):
		var g: Dictionary = groups[start + j]
		if not g.clear or not g.audible or g.stage == "rest":
			break
		if j > 0 and (g.before < gap - 0.0005 or absf(g.before - step) > maxf(0.024, step * 0.19)):
			break
		strong += int(g.strong)
		weight += float(g.weight)
		if j >= 2 and strong * 2 >= j + 1 and weight >= (j + 1) * 0.52 and _space(groups, start + j + 1, gap):
			best = j + 1
	if best == 0:
		return 0
	var single := best >= 4 and step <= 0.235 and ((order % 3 == 1) or (style == "runs" and order % 2 == 1))
	var lane := int(first.heads[0].lane)
	var shape := String(SHAPES[posmod(order + int(first.theme), SHAPES.size())])
	if single:
		for j in best - 1:
			if groups[start + j].heads.size() > 1:
				single = false
				break
	for j in best:
		var g: Dictionary = groups[start + j]
		if single and j < best - 1:
			var n: Dictionary = g.heads[0]
			n.lane = lane
			_mark(n, "run_accent", j, best, lerpf(0.14, 0.86, float(j) / (best - 1)))
		else:
			_pair(g, "run_accent" if single else shape, j, best)
	return best


# Keep the same accented phase on each return. Between two primary strokes
# the actual recording decides whether there are one, two or more answers.
static func _refrain(groups: Array, start: int, level: String, style: String, step: float) -> int:
	var first: Dictionary = groups[start]
	var gap := float(MINIMUM[level])
	if not first.primary or first.before < gap or not first.audible or not (first.strong or first.shared):
		return 0
	var anchors := [start]
	var end := start + 1
	var max_anchors := 5 if level == "extra" and first.stage in HOT else 3
	while end < mini(groups.size(), start + 15) and anchors.size() < max_anchors:
		var g: Dictionary = groups[end]
		if not g.clear or g.stage == "rest" or g.before < gap - 0.0005 or g.before > 5.0 * step:
			break
		var last: Dictionary = groups[anchors.back()]
		if g.time - last.time > 8.5 * step:
			break
		if g.primary and g.audible and g.tick - last.tick >= 4 and (g.strong or g.shared):
			anchors.append(end)
		elif g.heads.size() == 2:
			break
		end += 1
	while anchors.size() >= 2 and not _space(groups, anchors.back() + 1, gap):
		anchors.pop_back()
	if anchors.size() < 2 or anchors.back() - start < 2:
		return 0
	var size := int(anchors.back()) - start + 1
	var j := 0
	for i in range(start, start + size):
		var g: Dictionary = groups[i]
		if i == anchors[j]:
			_pair(g, style, j, anchors.size())
			j += 1
		else:
			var n: Dictionary = g.heads[0]
			var offset := i - int(anchors[j - 1])
			n.lane = (offset + (1 if style == "call_response" else 0)) % 2
			var x := 0.74 if offset % 2 == 1 else 0.26
			_mark(n, style, i - start, size, x if n.lane == 0 else 1.0 - x)
	return size


static func apply(notes: Array, a: Dictionary, opts: Dictionary, beat: float) -> Dictionary:
	var result := {"pairs": 0, "longest": 0, "refrains": 0, "stairs": 0}
	var groove: Dictionary = a.get("groove", {})
	if groove.is_empty() or opts.custom_fingers or opts.max_chord_size < 2 or not opts.get("hand_phrases", false):
		return result
	var style := String(groove.style)
	var groups := _groups(notes, a)
	var level := String(opts.difficulty)
	var advanced := level == "extra"
	var fixed := style in ["call_response", "backbeat", "drums", "syncopation"]
	var free := 0.0
	var next_stair := 0.0
	var next_hook := 0.0
	var budget := floori(groups.size() * minf(float(opts.max_chord_ratio), 0.19 if advanced else 0.145))
	var i := 0
	for g: Dictionary in groups:
		if g.heads.size() > 1:
			budget -= 1
	while i < groups.size() and budget >= 3:
		var g: Dictionary = groups[i]
		var t := float(g.time)
		if t < free or not g.clear or g.stage == "rest" or t < beat:
			i += 1
			continue
		var length := 0
		var chorus: bool = g.stage in HOT
		if fixed and t >= next_hook and (chorus or g.shared or g.primary):
			length = _refrain(groups, i, level, style, groove.step)
			if length > 0:
				result.refrains += 1
				next_hook = t + maxf(beat * 3, groove.step * (20.0 if chorus else 36.0))
		if length == 0 and t >= next_stair and (chorus or (advanced and g.stage != "build")):
			length = _staircase(groups, i, level, style, result.stairs)
			if length > 0:
				next_stair = t + beat * (12.0 if advanced else 18.0)
				result.stairs += 1
				result.longest = maxi(result.longest, length)
		if length == 0:
			i += 1
			continue
		var count := 0
		for j in range(i, i + length):
			count += int(groups[j].heads.size() == 2)
		budget -= count
		i += length
		free = groups[i - 1].time + (2.0 if chorus else 3.0) * beat
	var played := []
	for g: Dictionary in groups:
		played.append_array(g.heads)
	result.pairs = played.size() - notes.size()
	notes.assign(played)
	return result
