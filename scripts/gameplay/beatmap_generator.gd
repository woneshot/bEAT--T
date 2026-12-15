class_name BeatmapGenerator
extends RefCounted

const Settings = preload("res://scripts/gameplay/game_settings.gd")
const Loader = preload("res://scripts/gameplay/chart_loader.gd")

const LEVEL_QUIET := 0
const LEVEL_GROOVE := 1
const LEVEL_PEAK := 2

const SAMPLE_RADIUS_SEC := 0.030
const MIN_NOTE_TIME_SEC := 0.20
const END_GUARD_SEC := 0.18
const SILENCE_ENERGY := 0.012
const QUIET_MAX_GROUPS := 3
const GROOVE_MAX_GROUPS := 6
const PEAK_MAX_GROUPS := 8
const QUIET_HOLD_BEATS := 3.0
const CHORD_MIN_FULL := 0.80
const CHORD_STRONG_FULL := 1.10
const MAX_GROUPS_PER_SECOND := 3.2


static func generate(analysis: Dictionary, audio_path: String, overrides: Dictionary = {}) -> Dictionary:
	if not bool(analysis.get("ok", false)):
		return _failure("Cannot generate a beatmap from failed audio analysis.")
	var raw_events: Array = analysis.get("events", [])
	if raw_events.is_empty() and not analysis.has("flux_curve"):
		return _failure("No musical onsets were detected in this track.")

	var options := Settings.PATTERN_OPTIONS.duplicate(true)
	for key: Variant in overrides.keys():
		if options.has(key):
			options[key] = overrides[key]
	var duration_sec := float(analysis.get("duration_sec", 0.0))
	var bpm := maxf(float(analysis.get("bpm", 120.0)), 1.0)
	var beat_zero_sec := float(analysis.get("beat_zero_sec", 0.0))
	var beat_period := 60.0 / bpm
	var beats_per_pass := float(options["beats_per_pass"])
	var grid_divisions := maxi(1, int(options["grid_divisions"]))
	var grid_step := beat_period / float(grid_divisions)
	var slots_per_bar := maxi(1, int(round(beats_per_pass * float(grid_divisions))))
	var passes: Array[Dictionary] = Loader.build_passes(duration_sec, bpm, beat_zero_sec, beats_per_pass)
	if passes.is_empty():
		return _failure("Could not construct scan passes for this track.")

	var rng := RandomNumberGenerator.new()
	rng.seed = int(options["seed"])

	var frame_rate := maxf(float(analysis.get("energy_frame_rate", 1.0)), 0.001)
	var time_offset := float(analysis.get("energy_time_offset_sec", 0.0))
	var energy_curve: PackedFloat32Array = analysis.get("energy_curve", PackedFloat32Array())
	var flux_curve: PackedFloat32Array = analysis.get("flux_curve", PackedFloat32Array())
	var kick_curve: PackedFloat32Array = analysis.get("kick_curve", PackedFloat32Array())
	var mid_curve: PackedFloat32Array = analysis.get("mid_curve", PackedFloat32Array())
	var high_curve: PackedFloat32Array = analysis.get("high_curve", PackedFloat32Array())

	var intensity := _track_intensity(analysis, raw_events.size(), duration_sec)
	var energy_scale := clampf(0.45 + 0.55 * intensity, 0.0, 1.0)

	# --- Bars and 16th-note slot evidence -------------------------------------
	var bars: Array = []
	for pass_index in passes.size():
		var pass_info: Dictionary = passes[pass_index]
		if String(pass_info.get("kind", "scan")) != "scan":
			continue
		var start_sec := float(pass_info["start_sec"])
		var end_sec := float(pass_info["end_sec"])
		if end_sec - start_sec < grid_step * 0.75:
			continue
		var slot_count := mini(int(floor((end_sec - start_sec) / grid_step + 0.001)), slots_per_bar)
		var bar_energy := _average_energy(energy_curve, frame_rate, time_offset, start_sec, end_sec)
		var slots: Array = []
		for k in slot_count:
			var t := start_sec + float(k) * grid_step
			slots.append(_make_slot(k, t, grid_divisions, flux_curve, kick_curve, mid_curve, high_curve, frame_rate, time_offset))
		bars.append({
			"pass_index": pass_index,
			"start_sec": start_sec,
			"end_sec": end_sec,
			"energy": bar_energy,
			"slots": slots,
			"level": LEVEL_QUIET,
			"norm_energy": 0.0,
			"chord": false,
			"chord_slot": -1,
		})
	if bars.is_empty():
		return _failure("No usable scan bars were constructed for this track.")

	var bar_energies: Array[float] = []
	var grid_onsets := 0
	for bar_v: Variant in bars:
		var bar: Dictionary = bar_v
		bar_energies.append(float(bar["energy"]))
		for slot_v: Variant in (bar["slots"] as Array):
			if float((slot_v as Dictionary)["strength"]) >= 0.34:
				grid_onsets += 1
	var energy_reference := maxf(_percentile(bar_energies, 0.85), 0.06)
	for i in bars.size():
		var bar: Dictionary = bars[i]
		var smoothed := float(bar["energy"])
		var weight := 1.0
		if i > 0:
			smoothed += 0.6 * float((bars[i - 1] as Dictionary)["energy"])
			weight += 0.6
		if i + 1 < bars.size():
			smoothed += 0.6 * float((bars[i + 1] as Dictionary)["energy"])
			weight += 0.6
		var norm := clampf((smoothed / weight) / energy_reference, 0.0, 1.2)
		bar["norm_energy"] = norm
		var level_score := norm * energy_scale
		if level_score < 0.26:
			bar["level"] = LEVEL_QUIET
		elif level_score < 0.64:
			bar["level"] = LEVEL_GROOVE
		else:
			bar["level"] = LEVEL_PEAK

	var min_same_lane_sec := float(options["min_same_lane_interval_ms"]) / 1000.0
	var min_global_gap_sec := float(options["min_global_gap_ms"]) / 1000.0
	var max_same_run := maxi(1, int(options["max_consecutive_same_lane"]))
	var max_chord_size := clampi(int(options["max_chord_size"]), 1, GameRules.LANE_COUNT)
	var chord_cooldown_sec := float(options["chord_cooldown_beats"]) * beat_period
	var max_chord_ratio := clampf(float(options["max_chord_ratio"]), 0.0, 1.0)
	var hold_min_duration_sec := float(options["hold_min_duration_ms"]) / 1000.0
	var hold_duration_sec := float(options["hold_duration_beats"]) * beat_period
	var hold_cooldown_sec := float(options["hold_cooldown_beats"]) * beat_period
	var hold_sustain_threshold := float(options["hold_sustain_threshold"])
	var max_hold_ratio := clampf(float(options["max_hold_ratio"]), 0.0, 1.0)
	var max_burst := maxi(1, int(options["max_burst_notes"]))
	var same_lane_gap_slots := maxi(1, int(ceil(min_same_lane_sec / grid_step - 0.001)))
	var min_tap_gap_slots := maxi(1, int(ceil(min_same_lane_sec / (2.0 * grid_step) - 0.001)))
	var hold_duration_slots := maxi(1, int(round(hold_duration_sec / grid_step)))
	var quiet_hold_slots := maxi(hold_duration_slots, int(round(QUIET_HOLD_BEATS * float(grid_divisions))))
	var tempo_group_cap := maxi(2, int(round(MAX_GROUPS_PER_SECOND * beats_per_pass * beat_period)))

	# --- Chords: phrase starts and strong phrase turns in peak sections only --
	var last_chord_time := -1000.0
	for i in bars.size():
		var bar: Dictionary = bars[i]
		if int(bar["level"]) != LEVEL_PEAK or max_chord_size < 2 or intensity < 0.55:
			continue
		var slots: Array = bar["slots"]
		if slots.is_empty():
			continue
		var chord_slot := _choose_chord_slot(slots, int(i) % 4)
		if chord_slot < 0:
			continue
		var slot: Dictionary = slots[chord_slot]
		var t := float(slot["time"])
		if t - last_chord_time < chord_cooldown_sec - 0.01:
			continue
		if t < MIN_NOTE_TIME_SEC or t > duration_sec - END_GUARD_SEC:
			continue
		bar["chord"] = true
		bar["chord_slot"] = chord_slot
		last_chord_time = t

	# --- Holds and taps per bar (timing only; lanes come after) ---------------
	var groups: Array = []
	var section_counts := [0, 0, 0]
	var last_hold_time := -1000.0
	var prev_bar_globals := {}
	for i in bars.size():
		var bar: Dictionary = bars[i]
		var level := int(bar["level"])
		var slots: Array = bar["slots"]
		var bar_energy := float(bar["energy"])
		var base_global := int(i) * slots_per_bar
		section_counts[level] += 1
		if slots.is_empty() or bar_energy < SILENCE_ENERGY:
			continue
		var bar_in_phrase := int(i) % 4
		var max_groups := GROOVE_MAX_GROUPS
		if level == LEVEL_QUIET:
			max_groups = QUIET_MAX_GROUPS
		elif level == LEVEL_PEAK:
			max_groups = PEAK_MAX_GROUPS
		max_groups = mini(max_groups, tempo_group_cap)
		var chosen: Dictionary = {}
		if bool(bar["chord"]):
			var ck := int(bar["chord_slot"])
			chosen[ck] = _make_group(bar, ck, slots[ck], "chord", 0.0, i, slots_per_bar)
		# Hold candidate
		var hold_start := -1
		var hold_end := -1
		if not bool(bar["chord"]):
			var want_hold := false
			var hold_slots := hold_duration_slots
			if level == LEVEL_QUIET:
				want_hold = bar_in_phrase % 2 == 0
				hold_slots = quiet_hold_slots
			elif level == LEVEL_GROOVE:
				want_hold = bar_in_phrase == 2 or _count_strong_slots(slots, 0.34) <= 1
				hold_slots = hold_duration_slots
			else:
				want_hold = bar_in_phrase == 1
				hold_slots = hold_duration_slots
			if want_hold and hold_slots <= slots.size():
				var start_k := _choose_hold_start(slots, level)
				if start_k >= 0 and start_k + hold_slots <= slots.size():
					var t_start := float((slots[start_k] as Dictionary)["time"])
					var t_end := t_start + float(hold_slots) * grid_step
					var duration := float(hold_slots) * grid_step
					var sustain_ok := _sustain_ratio(energy_curve, frame_rate, time_offset, t_start, t_end, bar_energy) >= hold_sustain_threshold
					if (
						duration >= hold_min_duration_sec
						and t_start - last_hold_time >= hold_cooldown_sec - 0.01
						and t_start >= MIN_NOTE_TIME_SEC
						and t_end <= duration_sec - END_GUARD_SEC
						and sustain_ok
					):
						hold_start = start_k
						hold_end = start_k + hold_slots
						chosen[hold_start] = _make_group(bar, hold_start, slots[hold_start], "hold", duration, i, slots_per_bar)
						last_hold_time = t_start
		# Free-hand taps inside the hold
		var hold_tap_count := 0
		if hold_start >= 0:
			var hold_taps := _select_hold_taps(slots, hold_start, hold_end, level, same_lane_gap_slots)
			for k_v: Variant in hold_taps:
				var k := int(k_v)
				if chosen.has(k) or chosen.size() >= max_groups:
					continue
				chosen[k] = _make_group(bar, k, slots[k], "tap", 0.0, i, slots_per_bar)
				hold_tap_count += 1
		var chosen_globals := {}
		for k_v: Variant in chosen.keys():
			chosen_globals[base_global + int(k_v)] = true
		# Normal taps outside chord/hold, respecting guard slots
		var excluded := {}
		if bool(bar["chord"]):
			var ck := int(bar["chord_slot"])
			for offset in range(-same_lane_gap_slots + 1, same_lane_gap_slots):
				if offset != 0:
					excluded[ck + offset] = true
		if hold_start >= 0:
			var post_hold := hold_end + (same_lane_gap_slots if hold_tap_count > 0 else 0)
			for k in range(hold_start, post_hold):
				excluded[k] = true
		# Leave breathing room before a chord that lands on the next downbeat.
		if i + 1 < bars.size():
			var next_bar: Dictionary = bars[i + 1]
			if bool(next_bar["chord"]) and int(next_bar["chord_slot"]) == 0:
				for k in range(maxi(0, slots.size() - same_lane_gap_slots + 1), slots.size()):
					excluded[k] = true
		var candidates: Array[int] = []
		for k in slots.size():
			if chosen.has(k) or excluded.has(k):
				continue
			var slot: Dictionary = slots[k]
			var strength := float(slot["strength"])
			var on_beat := bool(slot["on_beat"])
			var on_eighth := bool(slot["on_eighth"])
			var eligible := false
			if level == LEVEL_QUIET:
				eligible = on_eighth and strength >= 0.36
			elif level == LEVEL_GROOVE:
				if on_beat:
					eligible = strength >= 0.26
				elif on_eighth:
					eligible = strength >= 0.30
				else:
					eligible = strength >= 0.55
			else:
				if on_beat:
					eligible = strength >= 0.26
				elif on_eighth:
					eligible = strength >= 0.32
				else:
					eligible = strength >= 0.52
			if eligible:
				candidates.append(k)
		candidates.sort_custom(func(a: int, b: int) -> bool:
			var pa := float((slots[a] as Dictionary)["priority"])
			var pb := float((slots[b] as Dictionary)["priority"])
			if is_equal_approx(pa, pb):
				return a < b
			return pa > pb
		)
		var selected_taps: Array[int] = []
		for k_v: Variant in candidates:
			var k := int(k_v)
			if chosen.size() >= max_groups:
				break
			var spacing_ok := true
			for other_v: Variant in selected_taps:
				if absi(k - int(other_v)) < min_tap_gap_slots:
					spacing_ok = false
					break
			if not spacing_ok:
				continue
			var g := base_global + k
			var run_len := 1
			var left := g - 1
			while chosen_globals.has(left) or prev_bar_globals.has(left):
				run_len += 1
				left -= 1
			var right := g + 1
			while chosen_globals.has(right):
				run_len += 1
				right += 1
			if run_len > max_burst:
				continue
			selected_taps.append(k)
			chosen[k] = _make_group(bar, k, slots[k], "tap", 0.0, i, slots_per_bar)
			chosen_globals[g] = true
		# Never leave a non-silent bar completely empty (intro, breakdowns, outro).
		if chosen.is_empty():
			var best_k := 0
			var best_strength := -1.0
			for k in slots.size():
				var slot: Dictionary = slots[k]
				if not bool(slot["on_eighth"]):
					continue
				var st := float(slot["strength"])
				if st > best_strength:
					best_strength = st
					best_k = k
			if best_strength < 0.14:
				if level == LEVEL_QUIET:
					best_k = 0 if i % 2 == 0 else mini(8, slots.size() - 1)
				else:
					best_k = 0
			chosen[best_k] = _make_group(bar, best_k, slots[best_k], "tap", 0.0, i, slots_per_bar)
			chosen_globals[base_global + best_k] = true
		var keys: Array = chosen.keys()
		keys.sort()
		for k_v: Variant in keys:
			groups.append(chosen[k_v])
		prev_bar_globals = chosen_globals
	groups.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return float(a["time"]) < float(b["time"])
	)

	# --- Ratio limits: demote excess chords/holds to taps ---------------------
	var chord_count := 0
	var hold_count := 0
	for group_v: Variant in groups:
		var group: Dictionary = group_v
		if String(group["type"]) == "chord":
			chord_count += 1
		elif String(group["type"]) == "hold":
			hold_count += 1
	if max_chord_size >= 2:
		while chord_count > 0 and float(chord_count) / float(maxi(groups.size(), 1)) > max_chord_ratio + 0.0001:
			for gi in range(groups.size() - 1, -1, -1):
				var group: Dictionary = groups[gi]
				if String(group["type"]) == "chord":
					group["type"] = "tap"
					chord_count -= 1
					break
	else:
		for group_v: Variant in groups:
			var group: Dictionary = group_v
			if String(group["type"]) == "chord":
				group["type"] = "tap"
		chord_count = 0
	var max_hold_groups := maxi(1, int(round(float(groups.size()) * max_hold_ratio)))
	while hold_count > max_hold_groups:
		for gi in range(groups.size() - 1, -1, -1):
			var group: Dictionary = groups[gi]
			if String(group["type"]) == "hold":
				group["type"] = "tap"
				group["duration"] = 0.0
				hold_count -= 1
				break

	# --- Lane choreography and horizontal offsets ------------------------------
	var notes: Array = []
	var last_lane_time := [-100.0, -100.0]
	var lane_busy_until := [-100.0, -100.0]
	var last_single_lane := -1
	var same_lane_streak := 0
	var preferred := 0
	var current_phrase := -1
	var phrase_x_style := 0
	var phrase_x_flip := 1.0
	for group_v: Variant in groups:
		var group: Dictionary = group_v
		var bar_index := int(group["bar_index"])
		var phrase := bar_index / 4
		if phrase != current_phrase:
			current_phrase = phrase
			preferred = rng.randi_range(0, 1)
			phrase_x_style = rng.randi_range(0, 2)
			phrase_x_flip = -1.0 if rng.randi_range(0, 1) == 0 else 1.0
		var gtype := String(group["type"])
		var t := float(group["time"])
		if gtype == "chord":
			var chord_ok := _lane_free(0, t, last_lane_time, lane_busy_until, min_same_lane_sec) and _lane_free(1, t, last_lane_time, lane_busy_until, min_same_lane_sec)
			if chord_ok:
				var next_preferred := preferred
				if last_single_lane >= 0:
					next_preferred = 1 - last_single_lane
				last_single_lane = -1
				same_lane_streak = 0
				preferred = next_preferred
				for lane in 2:
					last_lane_time[lane] = t
					notes.append(_make_note(group, lane, 0.72 if lane == 0 else 0.28, "tap"))
				continue
			gtype = "tap"
		var lanes_to_try := [preferred, 1 - preferred]
		if gtype == "hold":
			var hold_lane := -1
			for cand_v: Variant in lanes_to_try:
				var cand := int(cand_v)
				if not _lane_free(cand, t, last_lane_time, lane_busy_until, min_same_lane_sec):
					continue
				var other_busy := float(lane_busy_until[1 - cand]) > t + 0.001
				var run_len := same_lane_streak + 1 if cand == last_single_lane else 1
				if cand == last_single_lane and run_len > max_same_run and not other_busy:
					continue
				hold_lane = cand
				break
			if hold_lane < 0:
				continue
			var duration := float(group["duration"])
			last_lane_time[hold_lane] = t
			lane_busy_until[hold_lane] = t + duration
			if hold_lane == last_single_lane:
				same_lane_streak += 1
			else:
				same_lane_streak = 1
			last_single_lane = hold_lane
			preferred = 1 - hold_lane
			var x_hold := _x_offset_for(group, hold_lane, phrase_x_style, phrase_x_flip, slots_per_bar)
			notes.append(_make_note(group, hold_lane, x_hold, "hold"))
			continue
		var tap_lane := -1
		for cand_v: Variant in lanes_to_try:
			var cand := int(cand_v)
			if not _lane_free(cand, t, last_lane_time, lane_busy_until, min_same_lane_sec):
				continue
			var other_busy := float(lane_busy_until[1 - cand]) > t + 0.001
			var run_len := same_lane_streak + 1 if cand == last_single_lane else 1
			if cand == last_single_lane and run_len > max_same_run and not other_busy:
				continue
			tap_lane = cand
			break
		if tap_lane < 0:
			continue
		last_lane_time[tap_lane] = t
		if tap_lane == last_single_lane:
			same_lane_streak += 1
		else:
			same_lane_streak = 1
		last_single_lane = tap_lane
		preferred = 1 - tap_lane
		var x_tap := _x_offset_for(group, tap_lane, phrase_x_style, phrase_x_flip, slots_per_bar)
		notes.append(_make_note(group, tap_lane, x_tap, "tap"))

	notes.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var at := float(a["time_sec"])
		var bt := float(b["time_sec"])
		if is_equal_approx(at, bt):
			return int(a["lane"]) < int(b["lane"])
		return at < bt
	)
	for note_index in notes.size():
		notes[note_index]["id"] = "n%04d" % (note_index + 1)

	var max_generated_chord := 2 if chord_count > 0 else 1
	var density_class := "calm" if intensity < 0.45 else ("standard" if intensity < 0.90 else "dense")
	var generation_metadata := {
		"engine": "music_rhythm_grid_v3",
		"seed": int(options["seed"]),
		"key_count": GameRules.LANE_COUNT,
		"intensity": intensity,
		"density_class": density_class,
		"bar_count": bars.size(),
		"section_counts": {"quiet": section_counts[0], "groove": section_counts[1], "peak": section_counts[2]},
		"source_event_count": raw_events.size(),
		"selected_event_count": grid_onsets,
		"chord_count": chord_count,
		"hold_count": hold_count,
		"max_chord_size": max_generated_chord,
		"bpm_estimate": bpm,
		"source_format": String(analysis.get("format", "unknown")),
		"tempo_confidence": float(analysis.get("tempo_confidence", 0.0)),
		"variable_tempo_supported": false,
		"options": options.duplicate(true),
	}
	var raw_chart := {
		"version": Loader.SUPPORTED_VERSION,
		"format": Loader.FORMAT_NAME,
		"title": String(overrides.get("title", "Untitled Track")),
		"artist": String(overrides.get("artist", "Loaded Audio")),
		"audio": audio_path,
		"duration_sec": duration_sec,
		"scan": {
			"bpm": bpm,
			"beat_zero_sec": beat_zero_sec,
			"beats_per_pass": beats_per_pass,
			"offset_ms": 0.0,
			"variable_tempo_supported": false,
			"passes": passes,
		},
		"generation": generation_metadata,
		"notes": notes,
	}
	var validation: Dictionary = Loader.validate(raw_chart)
	if not bool(validation["ok"]):
		return _failure("Generated chart failed validation: %s" % validation["error"])
	var chart: Dictionary = validation["chart"]
	chart["generation"] = generation_metadata
	return {
		"ok": true,
		"error": "",
		"chart": chart,
		"stats": chart["stats"],
	}


static func _make_slot(
	k: int,
	time_sec: float,
	grid_divisions: int,
	flux_curve: PackedFloat32Array,
	kick_curve: PackedFloat32Array,
	mid_curve: PackedFloat32Array,
	high_curve: PackedFloat32Array,
	frame_rate: float,
	time_offset: float
) -> Dictionary:
	var full := _sample_curve(flux_curve, frame_rate, time_offset, time_sec)
	var kick := _sample_curve(kick_curve, frame_rate, time_offset, time_sec)
	var mid := _sample_curve(mid_curve, frame_rate, time_offset, time_sec)
	var high := _sample_curve(high_curve, frame_rate, time_offset, time_sec)
	var strength := maxf(full, maxf(0.9 * kick, maxf(0.85 * mid, 0.75 * high)))
	var on_beat := k % grid_divisions == 0
	var on_eighth := k % 2 == 0
	var strong_beat := k == 0 or k == grid_divisions * 2
	var prior := 0.88
	if k == 0:
		prior = 1.18
	elif on_beat:
		prior = 1.12
	elif on_eighth:
		prior = 1.0
	var priority := strength * prior
	if strong_beat and kick >= 0.5:
		priority += 0.10
	if on_eighth and not on_beat and high >= 0.5:
		priority += 0.06
	if not on_eighth and maxf(mid, high) >= 0.6:
		priority += 0.04
	return {
		"k": k,
		"time": time_sec,
		"full": full,
		"kick": kick,
		"mid": mid,
		"high": high,
		"strength": strength,
		"priority": priority,
		"on_beat": on_beat,
		"on_eighth": on_eighth,
	}


static func _sample_curve(curve: PackedFloat32Array, frame_rate: float, time_offset: float, time_sec: float) -> float:
	if curve.is_empty():
		return 0.0
	var f0 := int(floor((time_sec - SAMPLE_RADIUS_SEC - time_offset) * frame_rate))
	var f1 := int(ceil((time_sec + SAMPLE_RADIUS_SEC - time_offset) * frame_rate))
	var best := 0.0
	for f in range(maxi(0, f0), mini(curve.size() - 1, f1) + 1):
		best = maxf(best, curve[f])
	return best


static func _average_energy(curve: PackedFloat32Array, frame_rate: float, time_offset: float, t0: float, t1: float) -> float:
	if curve.is_empty() or t1 <= t0:
		return 0.0
	var f0 := clampi(int(floor((t0 - time_offset) * frame_rate)), 0, curve.size() - 1)
	var f1 := clampi(int(ceil((t1 - time_offset) * frame_rate)), f0, curve.size() - 1)
	var total := 0.0
	for f in range(f0, f1 + 1):
		total += curve[f]
	return total / float(f1 - f0 + 1)


static func _sustain_ratio(
	curve: PackedFloat32Array,
	frame_rate: float,
	time_offset: float,
	t0: float,
	t1: float,
	bar_energy: float
) -> float:
	if bar_energy <= 1e-5:
		return 0.0
	return _average_energy(curve, frame_rate, time_offset, t0, t1) / bar_energy


static func _choose_chord_slot(slots: Array, bar_in_phrase: int) -> int:
	if bar_in_phrase != 0 and bar_in_phrase != 2:
		return -1
	var threshold := CHORD_MIN_FULL if bar_in_phrase == 0 else CHORD_STRONG_FULL
	var best_k := -1
	var best_value := -1.0
	for k_v: Variant in [0, 4, 8, 12]:
		var k := int(k_v)
		if k >= slots.size():
			continue
		var slot: Dictionary = slots[k]
		var value := maxf(float(slot["full"]), float(slot["strength"]))
		if value < threshold:
			continue
		if value > best_value + 0.0001:
			best_value = value
			best_k = k
	return best_k


static func _count_strong_slots(slots: Array, threshold: float) -> int:
	var count := 0
	for slot_v: Variant in slots:
		if float((slot_v as Dictionary)["strength"]) >= threshold:
			count += 1
	return count


static func _choose_hold_start(slots: Array, level: int) -> int:
	if slots.is_empty():
		return -1
	var first: Dictionary = slots[0]
	if level == LEVEL_QUIET:
		return 0
	if level == LEVEL_GROOVE:
		if float(first["strength"]) >= 0.34:
			return 0
		if _count_strong_slots(slots, 0.34) <= 1:
			return 0
		return -1
	if float(first["strength"]) >= 0.45:
		return 0
	return -1


static func _select_hold_taps(slots: Array, hold_start: int, hold_end: int, level: int, same_lane_gap_slots: int) -> Array[int]:
	var result: Array[int] = []
	var min_k := hold_start + 2
	var max_k := hold_end - same_lane_gap_slots
	if max_k < min_k:
		return result
	if level == LEVEL_QUIET:
		for offset_v: Variant in [4, 8]:
			var k := hold_start + int(offset_v)
			if k >= min_k and k <= max_k and k < slots.size() and not result.has(k):
				result.append(k)
		return result
	var threshold := 0.30 if level == LEVEL_GROOVE else 0.34
	var candidates: Array[int] = []
	for k in range(min_k, max_k + 1):
		if k >= slots.size():
			break
		if float((slots[k] as Dictionary)["strength"]) >= threshold:
			candidates.append(k)
	candidates.sort_custom(func(a: int, b: int) -> bool:
		var pa := float((slots[a] as Dictionary)["priority"])
		var pb := float((slots[b] as Dictionary)["priority"])
		if is_equal_approx(pa, pb):
			return a < b
		return pa > pb
	)
	for k_v: Variant in candidates:
		if result.size() >= 3:
			break
		var k := int(k_v)
		var ok := true
		for other_v: Variant in result:
			if absi(k - int(other_v)) < same_lane_gap_slots:
				ok = false
				break
		if ok:
			result.append(k)
	result.sort()
	return result


static func _make_group(
	bar: Dictionary,
	k: int,
	slot: Dictionary,
	type: String,
	duration: float,
	bar_index: int,
	slots_per_bar: int
) -> Dictionary:
	var accent := (
		type == "chord"
		or (k == 0 and float(slot["strength"]) >= 0.7)
	)
	return {
		"time": float(slot["time"]),
		"type": type,
		"duration": duration,
		"slot_k": k,
		"bar_index": bar_index,
		"slot_in_phrase": (bar_index % 4) * slots_per_bar + k,
		"strength": float(slot["strength"]),
		"energy": float(bar["norm_energy"]),
		"accent": accent,
	}


static func _make_note(group: Dictionary, lane: int, x_offset: float, type: String) -> Dictionary:
	var duration := float(group.get("duration", 0.0)) if type == "hold" else 0.0
	return {
		"time_sec": float(group["time"]),
		"lane": lane,
		"type": type,
		"duration_sec": duration,
		"x_offset": snappedf(x_offset, 0.001),
		"accent": bool(group.get("accent", false)),
		"strength": float(group.get("strength", 0.0)),
		"energy": float(group.get("energy", 0.0)),
		"sustain_score": float(group.get("sustain", 0.0)),
	}


static func _x_offset_for(group: Dictionary, lane: int, style: int, flip: float, slots_per_bar: int) -> float:
	if String(group["type"]) == "chord":
		return 0.72 if lane == 0 else 0.28
	var pos := float(int(group["slot_in_phrase"]))
	var span := float(maxi(slots_per_bar * 4 - 1, 1))
	match style:
		0:
			var progress := pos / span
			if flip < 0.0:
				progress = 1.0 - progress
			return clampf(0.26 + 0.48 * progress, 0.18, 0.82)
		1:
			var phase := pos * 0.42 + (0.0 if flip > 0.0 else PI)
			return clampf(0.5 + 0.26 * sin(phase), 0.18, 0.82)
		_:
			var beat_pos := int(pos) / 4
			var even_zone := (beat_pos % 2) == (0 if flip > 0.0 else 1)
			return 0.34 if even_zone else 0.66


static func _lane_free(lane: int, event_time: float, last_lane_time: Array, lane_busy_until: Array, min_same_lane_sec: float) -> bool:
	return event_time - float(last_lane_time[lane]) >= min_same_lane_sec - 0.0015 and event_time - float(lane_busy_until[lane]) >= min_same_lane_sec - 0.0015


static func _track_intensity(analysis: Dictionary, event_count: int, duration_sec: float) -> float:
	var track_level := clampf(float(analysis.get("track_level", 0.0)), 0.0, 1.0)
	var bpm := float(analysis.get("bpm", 120.0))
	var bpm_activity := clampf((bpm - 72.0) / 100.0, 0.0, 1.0)
	var event_rate := float(event_count) / maxf(duration_sec, 0.1)
	var rate_activity := clampf((event_rate - 0.6) / 2.2, 0.0, 1.0)
	return clampf(0.45 * track_level + 0.30 * bpm_activity + 0.25 * rate_activity, 0.0, 1.0)


static func _percentile(values: Array[float], ratio: float) -> float:
	if values.is_empty():
		return 0.0
	var sorted: Array = values.duplicate()
	sorted.sort()
	var index := clampi(int(round(float(sorted.size() - 1) * ratio)), 0, sorted.size() - 1)
	return float(sorted[index])


static func _failure(message: String) -> Dictionary:
	return {"ok": false, "error": message, "chart": {}, "stats": {}}
