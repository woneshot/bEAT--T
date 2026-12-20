@tool
extends Control

const StageSkin = preload("res://scripts/ui/stage_skin.gd")
const Frame = preload("res://scripts/ui/scan/scan_frame.gd")
const Rules = preload("res://scripts/gameplay/game_rules.gd")
const Settings = preload("res://scripts/gameplay/game_settings.gd")
const COLOR_GOLD := Color("#ffd166")
const COLOR_MISS := Color("#ff667d")
const COLOR_GOOD := Color("#fff0b8")
const COLOR_CYAN := Color("#75e6ff")
const COLOR_ROLL_CHARGE := Color("#ffd166")

@export_group("Direction")
@export var rising := Color("#32efac")
@export var rising_light := Color("#ccffe0")
@export var falling := Color("#23aaff")
@export var falling_light := Color("#c0edff")
@export var outline := Color("#041020")
@export_group("Approach")
@export var distant := Color("#506980")
@export var distant_light := Color("#92aabd")
@export_range(0.2, 1.0) var vivid_at := 0.68
@export_group("Hold")
@export_range(12.0, 48.0) var track_edge_width := 28.0
@export_range(6.0, 32.0) var track_body_width := 18.0
@export_range(1.0, 12.0) var track_core_width := 5.0
@export_range(12.0, 30.0) var release_radius := 19.0
@export_range(8.0, 24.0) var cursor_radius := 16.0

var frame: Frame
var _skin := StageSkin.new(self)


func _draw() -> void:
	if frame == null or frame.session == null:
		return
	var timeline: ScanTimeline = frame.session.timeline
	var hold_both_rolls: bool = frame.session != null and String(frame.session.roll_input_mode) == "hold_both"

	# Far notes are drawn first and kept muted; scale, saturation and opacity all
	# peak when the line crosses the centre so crowded fast charts stay readable.
	var visible_notes: Array[Dictionary] = []
	var notes: Array = frame.session.notes
	var appear_window := float(Settings.NOTE_LEAD[frame.difficulty]) + 0.001
	var window_start := maxf(0.0, frame.time - Rules.HIT_WINDOW_MS / 1000.0 - 0.05)
	var scan_index := _lower_bound_note_time(notes, window_start)
	while scan_index < notes.size():
		var note: Dictionary = notes[scan_index]
		scan_index += 1
		var note_time := float(note["time_sec"])
		if note_time > frame.time + appear_window:
			break
		if String(note["state"]) != "pending":
			continue
		if hold_both_rolls and String(note.get("pattern", "")) == "roll":
			continue
		visible_notes.append({
			"note": note,
			"state": "pending",
			"remaining": maxf(0.0, note_time - frame.time),
			"lane": int(note["lane"]),
		})
	for hold_note: Dictionary in frame.hold_notes:
		if String(hold_note["state"]) == "holding":
			visible_notes.append({
				"note": hold_note,
				"state": "holding",
				"remaining": 0.0,
				"lane": int(hold_note["lane"]),
			})
	if hold_both_rolls:
		_append_dual_holds(visible_notes, timeline, appear_window)
	visible_notes.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var a_hold := String(a["state"]) == "holding"
		var b_hold := String(b["state"]) == "holding"
		if a_hold != b_hold:
			return not a_hold
		if is_equal_approx(float(a["remaining"]), float(b["remaining"])):
			return int(a["lane"]) < int(b["lane"])
		return float(a["remaining"]) > float(b["remaining"])
	)
	# Connections always sit behind heads, including earlier and later passes.
	# Draw the next rail softly behind the active one, before either head.
	var locks := [{}, {}]
	for item: Dictionary in visible_notes:
		if item.note.get("pattern") == "lock":
			var previous: Dictionary = locks[item.lane]
			if not previous.is_empty():
				var ready := clampf(1.0 - previous.remaining / appear_window, 0.0, 1.0)
				_skin.draw_lock_track(frame.rect, frame.note_x_for(previous.note), ready * 0.35, false)
			locks[item.lane] = item
	for item: Dictionary in locks:
		if not item.is_empty():
			var alpha := _note_appear_alpha(clampf(1.0 - item.remaining / appear_window, 0.0, 1.0))
			_skin.draw_lock_track(frame.rect, frame.note_x_for(item.note), alpha, item.state == "holding")
	for entry in visible_notes:
		var head: Dictionary = entry.note
		if head.lane != 0 or head.type != "tap" or entry.state != "pending":
			continue
		var partner := frame.chord_partner(head)
		if not partner.is_empty() and partner.state == "pending":
			var progress := clampf(1.0 - float(entry.remaining) / appear_window, 0.0, 1.0)
			_draw_chord_link(frame.note_screen_position(head, timeline), frame.note_screen_position(partner, timeline), _note_appear_alpha(progress), progress)
	for entry_v: Variant in visible_notes:
		var entry: Dictionary = entry_v
		var note: Dictionary = entry["note"]
		var note_state := String(entry["state"])
		var note_time := float(note["time_sec"])
		var remaining := float(entry["remaining"])
		var pass_index := int(note["pass_index"])
		var line_up := not timeline.is_downward(pass_index)
		var tone: Color = rising if line_up else falling
		var tone_light: Color = rising_light if line_up else falling_light
		var note_pos := frame.note_screen_position(note, timeline)
		var is_hold := String(note["type"]) == "hold"
		var pattern := String(note.get("pattern", ""))
		if pattern == "lock":
			tone = frame.gold
			tone_light = frame.highlight
		var grow := 1.0
		if note_state == "pending":
			grow = clampf(1.0 - remaining / maxf(float(Settings.NOTE_LEAD[frame.difficulty]), 0.001), 0.0, 1.0)
		var scale := lerpf(Settings.NOTE_START_SCALE, 1.0, grow)
		var vivid := 1.0 if note_state == "holding" else _note_vividness(grow)
		var appear_alpha := 1.0 if note_state == "holding" else _note_appear_alpha(grow)
		var tone_now := _note_tone(tone, vivid, false)
		var tone_light_now := _note_tone(tone_light, vivid, true)
		var radius := frame.radius * scale
		var delta_sec := frame.time - note_time
		if is_hold:
			if pattern != "lock":
				_draw_hold_rail(note, timeline, tone, tone_light, note_state, appear_alpha, scale, vivid)
			if pattern == "transfer" or note.get("transfer_role") == "out":
				var transfer_target := frame.transfer_target(note)
				if not transfer_target.is_empty():
					var tail_pos := _hold_position_at_time(note, timeline, note_time + float(note["duration_sec"]))
					_draw_transfer_link(tail_pos, frame.note_screen_position(transfer_target, timeline), appear_alpha, vivid)
		# A held note is represented by its rail, cursor and release target; the
		# original head ball disappears once the scan line has passed it.
		if note_state == "holding":
			continue
		if pattern == "lock":
			_skin.draw_gem(note_pos, radius, tone_now, tone_light_now, appear_alpha, vivid, absf(delta_sec) * 1000.0)
			_skin.draw_armed_hold(note_pos, radius, appear_alpha)
			continue
		_draw_note_ball(
			note_pos,
			radius,
			tone_now,
			tone_light_now,
			appear_alpha,
			vivid,
			scale,
			delta_sec,
			is_hold,
			int(note["lane"]) if pattern == "roll" else -1,
			line_up
		)
		if is_hold and remaining > 0.0 and frame.down[int(note["lane"])]:
			_skin.draw_armed_hold(note_pos, radius, appear_alpha)
	# Short hit/miss rings are drawn under the scan line so the line stays unobscured.
	var recent: Array = frame.session.recent_judgments
	var drawn_effects := {}
	for judgment_index in range(recent.size() - 1, -1, -1):
		var judgment: Dictionary = recent[judgment_index]
		var resolved_at := float(judgment.get("time_sec", -1.0))
		if resolved_at < 0.0 or frame.time < resolved_at:
			continue
		if frame.time - resolved_at > 0.30:
			break
		var note_id := String(judgment.get("note_id", ""))
		if drawn_effects.has(note_id):
			continue
		var note: Dictionary = frame.note_by_id.get(note_id, {})
		if note.is_empty():
			continue
		var state := String(note["state"])
		if state != "hit" and state != "miss":
			continue
		if hold_both_rolls and String(note.get("pattern", "")) == "roll":
			continue
		drawn_effects[note_id] = true
		var age := clampf((frame.time - resolved_at) / 0.30, 0.0, 1.0)
		var note_pos := frame.note_screen_position(note, timeline)
		if String(note["type"]) == "hold":
			var effect_time := clampf(
				resolved_at,
				float(note["time_sec"]),
				float(note["time_sec"]) + float(note["duration_sec"])
			)
			note_pos = _hold_position_at_time(note, timeline, effect_time)
		var color := COLOR_MISS if state == "miss" else _grade_color(String(note["grade"]))
		if frame.motion and state != "miss":
			_skin.draw_hit(note_pos, color, age)
		var ring_radius := lerpf(frame.radius + 4.0, frame.radius + 24.0, age)
		draw_arc(note_pos, ring_radius, 0.0, TAU, 48, Color(color, (1.0 - age) * 0.9), 5.0 * (1.0 - age) + 2.0, true)

	# High-contrast scan line across both halves.
func _lower_bound_note_time(notes: Array, time_sec: float) -> int:
	var low := 0
	var high := notes.size()
	while low < high:
		var middle := (low + high) >> 1
		if float((notes[middle] as Dictionary)["time_sec"]) < time_sec:
			low = middle + 1
		else:
			high = middle
	return low


# Place once per session so heads, rails, links and judgment rings stay aligned.
func _note_vividness(grow: float) -> float:
	return smoothstep(0.0, vivid_at, clampf(grow, 0.0, 1.0))


func _note_appear_alpha(grow: float) -> float:
	var clean_grow := clampf(grow, 0.0, 1.0)
	var fade_in := smoothstep(0.0, 0.08, clean_grow)
	var presence := lerpf(float(Settings.NOTE_OPACITY[frame.difficulty]), 1.0, smoothstep(0.22, 0.73, clean_grow))
	return fade_in * presence


func _note_tone(tone: Color, vivid: float, light: bool) -> Color:
	var neutral := distant_light if light else distant
	return neutral.lerp(tone, clampf(vivid, 0.0, 1.0))


func _draw_note_ball(
	position: Vector2,
	radius: float,
	tone_now: Color,
	tone_light_now: Color,
	alpha: float,
	vivid: float,
	scale: float,
	delta_sec: float,
	is_hold: bool,
	roll_mark_lane: int = -1,
	line_up: bool = false
) -> void:
	var delta_ms := absf(delta_sec) * 1000.0
	_skin.draw_gem(position, radius, tone_now, tone_light_now, alpha, vivid, delta_ms)
	if not is_hold and roll_mark_lane < 0:
		var direction := -1.0 if line_up else 1.0
		var tick := PackedVector2Array()
		for point: Vector2 in [Vector2(-12, -5), Vector2(0, 6), Vector2(12, -5)]:
			tick.append(position + point * Vector2(1, direction) * scale)
		draw_polyline(tick, Color(outline, alpha * vivid * 0.86), 5 * scale, true)
	if is_hold:
		draw_circle(position, radius * 0.29, Color(outline, alpha * vivid), false, 4.0 * scale, true)
	if roll_mark_lane >= 0:
		_draw_roll_mark(position, roll_mark_lane, radius, alpha, vivid)


func _hold_position_at_time(note: Dictionary, timeline: ScanTimeline, time_sec: float) -> Vector2:
	var start_time := float(note["time_sec"])
	var end_time := start_time + float(note["duration_sec"])
	var clamped_time := clampf(time_sec, start_time, end_time)
	var probe_time := maxf(start_time, clamped_time - 0.001)
	var pass_index := timeline.pass_index_for_time(probe_time)
	var y := timeline.y_for_time_in_pass(
		clamped_time, pass_index, frame.top, frame.bottom
	)
	return Vector2(frame.note_x_for(note), y)


func _draw_hold_rail(
	note: Dictionary,
	timeline: ScanTimeline,
	tone: Color,
	tone_light: Color,
	note_state: String,
	alpha: float,
	scale: float,
	vivid: float
) -> void:
	var start_time := float(note["time_sec"])
	var end_time := start_time + float(note["duration_sec"])
	var start_pass := int(note["pass_index"])
	var end_pass := start_pass
	if end_time > float(timeline.passes[start_pass]["end_sec"]) + 0.0005:
		end_pass = timeline.pass_index_for_time(end_time - 0.001)
	var holding := note_state == "holding"
	var current_pass := start_pass
	if holding:
		current_pass = clampi(
			timeline.pass_index_for_time(frame.time),
			start_pass,
			end_pass
		)
	var pass_start := float(timeline.passes[current_pass]["start_sec"])
	var pass_end := float(timeline.passes[current_pass]["end_sec"])
	var segment_start_time := clampf(frame.time, start_time, end_time) if holding else maxf(start_time, pass_start)
	var segment_end_time := minf(end_time, pass_end)
	var final_segment := current_pass == end_pass
	if current_pass != start_pass:
		var line_up := not timeline.is_downward(current_pass)
		tone = rising if line_up else falling
		tone_light = rising_light if line_up else falling_light
	var rail_scale := lerpf(0.78, 1.0, clampf(scale, 0.0, 1.0))
	var body_color := _note_tone(tone, vivid, false)
	var light_color := _note_tone(tone_light, vivid, true)
	var edge_width := track_edge_width * rail_scale
	var body_width := track_body_width * rail_scale
	var core_width := track_core_width * rail_scale
	var edge_alpha := (0.62 if holding else lerpf(0.48, 0.84, vivid)) * alpha
	var body_alpha := (0.42 if holding else lerpf(0.34, 0.64, vivid)) * alpha
	var core_alpha := (0.32 if holding else lerpf(0.40, 0.76, vivid)) * alpha
	var x_pos := frame.note_x_for(note)
	var field_top := frame.top
	var field_bottom := frame.bottom
	var start_pos := Vector2(
		x_pos,
		timeline.y_for_time_in_pass(segment_start_time, current_pass, field_top, field_bottom)
	)
	var end_pos := Vector2(
		x_pos,
		timeline.y_for_time_in_pass(segment_end_time, current_pass, field_top, field_bottom)
	)
	# A consistent rounded capsule reads as one continuous hold lane instead of
	# a wedge; the darker sleeve and light core keep it separate from the balls.
	_draw_hold_track_segment(
		start_pos,
		end_pos,
		edge_width,
		body_width,
		core_width,
		Color(outline, edge_alpha),
		Color(body_color, body_alpha),
		Color(light_color, core_alpha)
	)
	var distance := start_pos.distance_to(end_pos)
	if distance > 1.0:
		for side: float in [-1.0, 1.0]:
			var shift := Vector2(side * body_width * 0.55, 0)
			draw_line(start_pos + shift, end_pos + shift, Color(light_color, 0.85 * alpha), 2.5, true)
		var direction := start_pos.direction_to(end_pos)
		var offset := fposmod(frame.time * (155.0 if holding else 80.0), 45.0)
		while offset < distance:
			var p := start_pos + direction * offset
			draw_polyline(PackedVector2Array([p - Vector2(7, 0), p + direction * 6, p + Vector2(7, 0)]),
				Color(Color.WHITE, (0.94 if holding else 0.57) * alpha), 3.0, true)
			offset += 45.0
	var release_pulse := 0.0
	var release_urgency := 0.0
	var in_release_window := false
	if holding and final_segment:
		var to_end := end_time - frame.time
		release_urgency = clampf(1.0 - to_end / 0.45, 0.0, 1.0)
		var release_hit_sec := GameRules.HOLD_RELEASE_HIT_WINDOW_MS / 1000.0
		if to_end <= release_hit_sec and to_end >= -release_hit_sec:
			in_release_window = true
			release_pulse = 0.5 + 0.5 * sin(frame.animation * 20.0)
	if final_segment:
		_draw_hold_release_target(
			end_pos,
			scale,
			body_color,
			vivid,
			alpha,
			release_pulse,
			release_urgency,
			in_release_window
		)
	else:
		var remaining_screens := end_pass - current_pass + 1
		_draw_hold_continuation(
			end_pos,
			remaining_screens,
			scale,
			alpha,
			timeline.is_downward(current_pass)
		)
	if holding:
		_draw_hold_cursor(start_pos, body_color, light_color, 1.0)


func _draw_hold_continuation(
	position: Vector2,
	remaining_screens: int,
	scale: float,
	alpha: float,
	downward: bool
) -> void:
	var direction := 1.0 if downward else -1.0
	var cue_color := Color(COLOR_GOLD.lerp(Color.WHITE, 0.25), 0.92 * alpha)
	var base_y := position.y - direction * 28.0 * scale
	for index in 2:
		var tip_y := base_y + direction * (float(index) * 11.0 * scale + 8.0 * scale)
		var tip := Vector2(position.x, tip_y)
		var left := tip + Vector2(-9.0 * scale, -direction * 8.0 * scale)
		var right := tip + Vector2(9.0 * scale, -direction * 8.0 * scale)
		draw_polyline(
			PackedVector2Array([left, tip, right]),
			cue_color,
			maxf(2.4, 3.2 * scale),
			true
		)
	var label_y := position.y - 32.0 * scale if downward else position.y + 42.0 * scale
	_draw_text(
		Vector2(position.x + 22.0 * scale, label_y),
		"HOLD x%d" % remaining_screens,
		18,
		Color(COLOR_GOLD, 0.94 * alpha)
	)


func _draw_hold_cursor(position: Vector2, body_color: Color, light_color: Color, alpha: float) -> void:
	draw_circle(position, cursor_radius + 9.0, Color(body_color, 0.18 * alpha))
	draw_circle(position, cursor_radius + 2.0, Color(outline, 0.95 * alpha))
	draw_circle(position, cursor_radius - 3.0, Color(light_color, 0.98 * alpha))
	draw_arc(
		position,
		cursor_radius + 2.0,
		0.0,
		TAU,
		36,
		Color(1.0, 0.99, 1.0, 0.88 * alpha),
		2.8,
		true
	)
	draw_circle(position, 4.5, Color(1.0, 1.0, 1.0, 0.98 * alpha))


func _draw_hold_track_segment(
	start_pos: Vector2,
	end_pos: Vector2,
	edge_width: float,
	body_width: float,
	core_width: float,
	edge_color: Color,
	body_color: Color,
	core_color: Color
) -> void:
	var delta := end_pos - start_pos
	if delta.length_squared() < 0.001:
		return
	draw_line(start_pos, end_pos, edge_color, edge_width, true)
	draw_circle(start_pos, edge_width * 0.5, edge_color)
	draw_circle(end_pos, edge_width * 0.5, edge_color)
	draw_line(start_pos, end_pos, body_color, body_width, true)
	draw_circle(start_pos, body_width * 0.5, body_color)
	draw_circle(end_pos, body_width * 0.5, body_color)
	draw_line(start_pos, end_pos, core_color, core_width, true)
	draw_circle(start_pos, core_width * 0.5, core_color)
	draw_circle(end_pos, core_width * 0.5, core_color)


func _draw_hold_release_target(
	position: Vector2,
	scale: float,
	body_color: Color,
	vivid: float,
	alpha: float,
	release_pulse: float,
	release_urgency: float = 0.0,
	in_window: bool = false
) -> void:
	var radius := release_radius * scale
	var urgency := clampf(release_urgency, 0.0, 1.0)
	var cue_color := COLOR_GOLD.lerp(Color.WHITE, 0.25 + 0.35 * urgency)
	if in_window:
		draw_circle(
			position,
			radius + (14.0 + 4.0 * release_pulse) * scale,
			Color(COLOR_GOLD, (0.10 + 0.14 * release_pulse) * alpha)
		)
	if urgency > 0.001:
		var closing_radius := lerpf(radius + 34.0 * scale, radius + 8.0 * scale, urgency)
		draw_arc(
			position,
			closing_radius,
			0.0,
			TAU,
			48,
			Color(cue_color, (0.52 + 0.42 * urgency) * alpha),
			maxf(2.2, (2.4 + 2.2 * urgency) * scale),
			true
		)
	draw_circle(position, radius + 8.0 * scale, Color(outline, lerpf(0.64, 0.94, vivid) * alpha))
	draw_circle(position, radius, Color(body_color, 0.96 * alpha))
	draw_circle(position, radius * 0.44, Color(1.0, 0.99, 1.0, lerpf(0.28, 0.70, vivid) * alpha))
	draw_arc(
		position,
		radius,
		0.0,
		TAU,
		38,
		Color(1.0, 0.99, 1.0, lerpf(0.52, 0.94, vivid) * alpha),
		maxf(1.8, 3.2 * scale),
		true
	)
	draw_arc(
		position,
		radius + 4.5 * scale,
		0.0,
		TAU,
		48,
		Color(COLOR_GOLD, (0.58 + 0.36 * release_pulse) * alpha),
		maxf(2.2, 3.4 * scale),
		true
	)
	if in_window:
		draw_arc(
			position,
			radius + 9.0 * scale,
			0.0,
			TAU,
			48,
			Color(1.0, 0.98, 0.90, (0.35 + 0.55 * release_pulse) * alpha),
			2.4 * scale,
			true
		)


# Each hand uses the exact same head, rail, cursor and release target as a solo hold.
# The two visual notes share one chain clock and never enter the scoring list.
func _append_dual_holds(visible_notes: Array[Dictionary], timeline: ScanTimeline, lead: float) -> void:
	for chain: Dictionary in frame.session.roll_chains:
		var active: bool = chain.state == "active"
		var start := float(chain.start_sec)
		if not active and (chain.state != "pending" or start > frame.time + lead):
			continue
		var state := "holding" if active else "pending"
		for lane in 2:
			if chain.released[lane]:
				continue
			var note := {
				"lane": lane, "type": "hold", "state": state, "pattern": "",
				"time_sec": start, "duration_sec": float(chain.end_sec) - start,
				"pass_index": timeline.pass_index_for_time(start), "x_offset": 0.5,
			}
			visible_notes.append({"note": note, "state": state, "lane": lane,
				"remaining": 0.0 if active else maxf(0.0, start - frame.time)})


func _draw_chord_link(a: Vector2, b: Vector2, alpha: float, vivid: float) -> void:
	var tint := Color(StageSkin.LIGHT, alpha * lerpf(0.18, 0.8, vivid))
	draw_dashed_line(a, b, tint, 2.5, 10.0)
	var mid := (a + b) * 0.5
	draw_colored_polygon(PackedVector2Array([mid + Vector2.UP * 7, mid + Vector2.RIGHT * 7,
		mid + Vector2.DOWN * 7, mid + Vector2.LEFT * 7]), tint)


func _draw_roll_mark(pos: Vector2, lane: int, radius: float, alpha: float, vivid: float) -> void:
	var direction := 1.0 if lane == 0 else -1.0
	var mark_scale := clampf(radius / frame.radius, 0.35, 1.0)
	var unit := 8.5 * mark_scale
	var color := Color(outline, lerpf(0.35, 0.92, vivid) * alpha)
	for i in 2:
		var cx := pos.x + (-unit * 0.55 + float(i) * unit * 1.1) * direction
		var tip := Vector2(cx + unit * 0.55 * direction, pos.y)
		var top := Vector2(cx - unit * 0.55 * direction, pos.y - unit * 0.85)
		var bottom := Vector2(cx - unit * 0.55 * direction, pos.y + unit * 0.85)
		draw_polyline(PackedVector2Array([top, tip, bottom]), color, 3.4 * mark_scale, true)


func _draw_transfer_link(a: Vector2, b: Vector2, alpha: float, vivid: float) -> void:
	var delta := b - a
	var length := delta.length()
	if length < 2.0:
		return
	var unit := delta / length
	var side := Vector2(-unit.y, unit.x)
	var color := Color(1.0, 0.93, 0.70, lerpf(0.30, 0.95, vivid) * alpha)
	var line_width := lerpf(2.2, 4.2, vivid)
	var arrow_scale := lerpf(0.65, 1.0, vivid)
	var dash := 14.0
	var gap := 9.0
	var period := dash + gap
	var end_margin := 18.0 * arrow_scale
	var flow_offset := fposmod(frame.animation * 54.0, period)
	draw_line(
		a,
		b - unit * end_margin,
		Color(COLOR_GOLD, 0.10 * vivid * alpha),
		line_width + 8.0,
		true
	)
	var cursor := -flow_offset
	while cursor < length - 16.0:
		var seg_start := maxf(cursor, 0.0)
		var seg_end := minf(cursor + dash, length - end_margin)
		if seg_end > seg_start:
			draw_line(a + unit * seg_start, a + unit * seg_end, color, line_width, true)
		cursor += period
	var tip := b - unit * 4.0
	draw_colored_polygon(
		PackedVector2Array([
			tip - unit * 16.0 * arrow_scale + side * 9.0 * arrow_scale,
			tip,
			tip - unit * 16.0 * arrow_scale - side * 9.0 * arrow_scale,
		]),
		color
	)

func _grade_color(grade: String) -> Color:
	match grade:
		"perfect":
			return COLOR_CYAN
		"good":
			return COLOR_GOOD
		"hit":
			return COLOR_GOLD
		"miss":
			return COLOR_MISS
		_:
			return Color.WHITE


func _draw_text(position: Vector2, text: String, size: int, color: Color) -> void:
	draw_string(ThemeDB.fallback_font, position, text, HORIZONTAL_ALIGNMENT_LEFT, -1.0, size, color)
