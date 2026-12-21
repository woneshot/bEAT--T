@tool
extends RefCounted

# Spatial projection only. All coordinates are local to the scene's Field.
const Chains = preload("res://scripts/gameplay/chain_layout.gd")
const Settings = preload("res://scripts/gameplay/game_settings.gd")
const EPS := 0.0015
const RIM := 8.0

var size := Vector2(1200, 700)
var radius := 38.0
var edge := 14.0
var margin := 0.20
var half: float
var top: float
var bottom: float
var gap: float


func geometry() -> Dictionary:
	return {"width": size.x, "height": size.y, "radius": radius, "edge": edge, "margin": margin}


func _init(geometry: Dictionary = {}) -> void:
	size = Vector2(geometry.get("width", size.x), geometry.get("height", size.y))
	radius = geometry.get("radius", radius)
	edge = geometry.get("edge", edge)
	margin = geometry.get("margin", margin)
	half = size.x * 0.5
	top = radius + edge
	bottom = size.y - top
	gap = 2.0 * (radius + RIM)


func _preferred(note: Dictionary) -> float:
	if note.has("chain_width"):
		return half * maxf(0.09, note.chain_width)
	var offset := float(note.get("x_offset", 0.5))
	var width := 1.0 - offset if note.lane == 0 else offset
	return half * (margin + (1.0 - 2.0 * margin) * clampf(width, 0, 1))


# The admissible region is a line minus blocked intervals. The nearest
# feasible point is the requested x or an endpoint of a blocked interval.
func free_x(wanted: float, obstacles: Array[Vector2], extra := 0.0) -> float:
	var lo := gap * 0.5 + extra
	var hi := half - lo
	wanted = clampf(wanted, lo, hi)
	var choices := PackedFloat64Array([wanted])
	for point in obstacles:
		if point.y >= gap:
			continue
		var reach := sqrt(gap * gap - point.y * point.y)
		choices.append(clampf(point.x + reach, lo, hi))
		choices.append(clampf(point.x - reach, lo, hi))
	var best := wanted
	var best_score := INF
	for x in choices:
		var distance := absf(x - wanted)
		if distance > best_score:
			continue
		var clearance := _clearance(x, obstacles)
		var cost := distance + maxf(0.0, gap - clearance - 0.0001) * half
		if cost < best_score:
			best = x
			best_score = cost
		if cost == 0.0:
			break
	return best


func _clearance(x: float, obstacles: Array[Vector2]) -> float:
	var shortest := gap * gap
	for point in obstacles:
		shortest = minf(shortest, Vector2(x, 0).distance_squared_to(point))
	return sqrt(shortest)


func _span(note: Dictionary, timeline: ScanTimeline, index: int, y: float) -> Vector2:
	if note.get("pattern", "") == "lock":
		return Vector2(top, bottom)
	if note.type == "tap":
		return Vector2(y, y)
	var tail := timeline.y_for_time_in_pass(note.time_sec + note.duration_sec, index, top, bottom)
	return Vector2(minf(y, tail), maxf(y, tail))


func _projection(notes: Array, timeline: ScanTimeline) -> Array:
	var visual := []
	for note: Dictionary in notes:
		visual.append({"time_sec": note.time_sec, "pass_index": timeline.pass_index_for_note(note),
			"lane": note.lane, "type": note.type, "pattern": note.get("pattern", ""),
			"figure": note.get("figure", ""), "x_offset": note.get("x_offset", 0.5)})
	Chains.plan(visual, timeline)
	return visual


func project(notes: Array, timeline: ScanTimeline, level: String, dual_roll := false) -> Dictionary:
	var lead := float(Settings.NOTE_LEAD[level])
	var visual := _projection(notes, timeline)
	var positions := PackedFloat32Array()
	positions.resize(notes.size())
	var report := {"max_visible": 0, "max_half": 0, "jumps": 0, "close": 0, "overlaps": 0,
		"turns": 0, "near_rows": 0, "pairs": 0, "asymmetric": 0, "min_gap": gap,
		"preview_sec": lead, "readable_sec": readable_time(level), "turn_rate": 0.0}
	if not timeline.passes.is_empty():
		report.turn_rate = timeline.pass_count() / maxf(0.1, timeline.passes.back().end_sec)
	var active: Array[Dictionary] = []
	var last := [{}, {}]
	var i := 0
	while i < notes.size():
		var t := float(notes[i].time_sec)
		var pair: bool = i + 1 < notes.size() and absf(notes[i + 1].time_sec - t) < EPS and notes[i].lane != notes[i + 1].lane
		var stop := i + (2 if pair else 1)
		var index := int(visual[i].pass_index)
		var y := timeline.y_for_time_in_pass(t, index, top, bottom)
		var bounds := timeline.pass_bounds(index)
		var span := _span(notes[i], timeline, index, y)
		var width := _preferred(visual[i])
		if pair:
			report.pairs += 1
			var other := _span(notes[i + 1], timeline, index, y)
			span = Vector2(minf(span.x, other.x), maxf(span.y, other.y))
			width = 0.5 * (width + _preferred(visual[i + 1]))
		report.turns += int(minf(t - bounds.x, bounds.y - t) <= 0.08)
		var counts := [0, 0]
		var obstacles: Array[Vector2] = []
		var near_row := false
		var lane := int(notes[i].lane)
		for j in range(active.size() - 1, -1, -1):
			var old := active[j]
			if old.until < t - lead:
				active.remove_at(j)
				continue
			counts[old.lane] += 1
			if not pair and lane != old.lane:
				near_row = near_row or (absf(old.y - y) < radius * 0.45 and old.index != index and not old.pair)
				continue
			var dy := maxf(0, maxf(old.span.x - span.y, span.x - old.span.y))
			if dy < gap:
				var point := Vector2(old.width, dy)
				obstacles.append(point)
		report.near_rows += int(near_row)
		# A horizontal jump during a short string may be softened without
		# changing the call, the input side or its time.
		if not pair and not last[lane].is_empty() and t - last[lane].t < 0.255:
			var previous := float(last[lane].width)
			width = clampf(width, previous - half * 0.42, previous + half * 0.42)
		var extra := 5.0 if notes[i].get("pattern", "") == "lock" else 0.0
		var shared := free_x(width, obstacles, extra)
		var split := pair and _clearance(shared, obstacles) < gap - 0.001
		for k in range(i, stop):
			var n: Dictionary = notes[k]
			var h := int(n.lane)
			var x := shared
			if split:
				var individual: Array[Vector2] = []
				for old in active:
					if old.lane == h:
						individual.append(Vector2(old.width, maxf(0, maxf(old.span.x - span.y, span.x - old.span.y))))
				x = free_x(width, individual, extra)
			if dual_roll and n.get("pattern") == "roll":
				x = half * 0.5
			positions[k] = half - x if h == 0 else half + x
			var own := _span(n, timeline, index, y)
			if not last[h].is_empty() and t - last[h].t < 0.255 and absf(x - last[h].width) > half * 0.45:
				report.jumps += 1
			for old in active:
				if old.lane != h:
					continue
				var dy := maxf(0.0, maxf(old.span.x - own.y, own.x - old.span.y))
				var clearance := Vector2(x - old.width, dy).length()
				report.min_gap = minf(report.min_gap, clearance)
				report.close += int(clearance < gap - 0.01)
				report.overlaps += int(clearance < radius * 2.0 - 0.01)
			var tail := float(n.duration_sec)
			var window := Settings.HIT_WINDOW_MS if tail == 0.0 else Settings.HOLD_RELEASE_HIT_WINDOW_MS
			var entry := {"lane": h, "t": t, "y": y, "index": index, "pair": pair, "span": own,
				"width": x, "until": t + tail + window / 1000.0}
			active.append(entry)
			last[h] = entry
			counts[h] += 1
		if pair:
			report.asymmetric += int(absf(positions[i] + positions[i + 1] - size.x) > 0.01)
		report.max_visible = maxi(report.max_visible, active.size())
		report.max_half = maxi(report.max_half, maxi(counts[0], counts[1]))
		i = stop
	return {"geometry": geometry(), "positions": positions, "readability": report}


static func alpha(level: String, grow: float) -> float:
	var fade := smoothstep(0.0, 0.08, grow)
	return fade * lerpf(float(Settings.NOTE_OPACITY[level]), 1.0, smoothstep(0.22, 0.73, grow))


# Estimate at 25% opacity using the same ramp as the renderer.
static func readable_time(level: String) -> float:
	var lo := 0.0
	var hi := 1.0
	for i in 10:
		var mid := (lo + hi) * 0.5
		if alpha(level, mid) < 0.25:
			lo = mid
		else:
			hi = mid
	return float(Settings.NOTE_LEAD[level]) * (1.0 - hi)
