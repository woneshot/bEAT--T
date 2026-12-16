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
const MUSICAL_BAR_BEATS := 4.0
const PHRASE_BARS := 4
const ROLL_MIN_LENGTH := 4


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
	var difficulty := Settings.normalize_difficulty(String(options["difficulty"]))
	var speed := Settings.normalize_speed(difficulty, String(options["speed"]))
	var diff: Dictionary = Settings.DIFFICULTY_CONFIG[difficulty]
	var beats_per_pass := Settings.speed_beats_per_pass(speed)
	if overrides.has("beats_per_pass"):
		beats_per_pass = float(overrides["beats_per_pass"])
	var roll_input_mode := String(options.get("roll_input_mode", Settings.ROLL_INPUT_MODE))
	if roll_input_mode not in Settings.ROLL_INPUT_MODES:
		roll_input_mode = Settings.ROLL_INPUT_MODE
	options["difficulty"] = difficulty
	options["speed"] = speed
	options["beats_per_pass"] = beats_per_pass
	options["roll_input_mode"] = roll_input_mode

	var duration_sec := float(analysis.get("duration_sec", 0.0))
	var bpm := maxf(float(analysis.get("bpm", 120.0)), 1.0)
	var beat_zero_sec := float(analysis.get("beat_zero_sec", 0.0))
	var beat_period := 60.0 / bpm
	var grid_divisions := maxi(1, int(options["grid_divisions"]))
	var grid_step := beat_period / float(grid_divisions)
	var slots_per_bar := maxi(1, int(round(MUSICAL_BAR_BEATS * float(grid_divisions))))
	var passes: Array[Dictionary] = Loader.build_passes(duration_sec, bpm, beat_zero_sec, beats_per_pass)
	if passes.is_empty():
		return _failure("Could not construct scan passes for this track.")

	var rng := RandomNumberGenerator.new()
	rng.seed = int(options["seed"])

	var frame_rate := maxf(float(analysis.get("energy_frame_rate", 1.0)), 0.001)
	var time_offset := float(analysis.get("energy_time_offset_sec", 0.0))
	var energy_curve: PackedFloat32Array = analysis.get("energy_curve", PackedFloat32Array())
	var flux_curve: PackedFloat32Array = analysis.get("flux_curve", PackedFloat32Array())
	var band_curves := {
		"kick": analysis.get("kick_curve", PackedFloat32Array()),
		"bass": analysis.get("bass_curve", PackedFloat32Array()),
		"melody": analysis.get("melody_curve", PackedFloat32Array()),
		"snare": analysis.get("snare_curve", PackedFloat32Array()),
		"air": analysis.get("air_curve", PackedFloat32Array()),
	}

	var intensity := _track_intensity(analysis, raw_events.size(), duration_sec)
	var energy_scale := clampf(0.45 + 0.55 * intensity, 0.0, 1.0)

	# --- Musical bars on the 16th grid (independent of scan-line speed) --------
	var bar_sec := MUSICAL_BAR_BEATS * beat_period
	var bars: Array = []
	var bar_cursor := beat_zero_sec
	var bar_index := 0
	while bar_cursor < duration_sec - grid_step * 0.5:
		var bar_end := minf(bar_cursor + bar_sec, duration_sec)
		var slot_count := mini(slots_per_bar, int(floor((bar_end - bar_cursor) / grid_step + 0.001)))
		if slot_count > 0:
			var bar_energy := _average_energy(energy_curve, frame_rate, time_offset, bar_cursor, bar_end)
			var slots: Array = []
			for k in slot_count:
				var t := bar_cursor + float(k) * grid_step
				slots.append(_make_slot(k, t, grid_divisions, flux_curve, band_curves, frame_rate, time_offset))
			bars.append({
				"bar_index": bar_index,
				"start_sec": bar_cursor,
				"end_sec": bar_end,
				"energy": bar_energy,
				"slots": slots,
				"level": LEVEL_QUIET,
				"norm_energy": 0.0,
				"phrase_index": bar_index / PHRASE_BARS,
				"phrase_pos": bar_index % PHRASE_BARS,
				"phrase_level": LEVEL_QUIET,
				"phrase_focus": "groove",
			})
		bar_cursor += bar_sec
		bar_index += 1
	if bars.is_empty():
		return _failure("No usable musical bars were constructed for this track.")

	# Intro guard: leave room for the player to read the field. A track that
	# starts immediately with a drop gets a shorter floor, but still begins with
	# simple single taps/holds before full pattern complexity resumes.
	var intro_strength_sum := 0.0
	var intro_slot_count := 0
	var intro_strong_count := 0
	for bar_v: Variant in bars:
		for slot_v: Variant in ((bar_v as Dictionary)["slots"] as Array):
			var intro_slot: Dictionary = slot_v
			if float(intro_slot["time"]) < 2.0:
				var slot_strength := float(intro_slot["strength"])
				intro_strength_sum += slot_strength
				intro_slot_count += 1
				if slot_strength >= 0.55:
					intro_strong_count += 1
	var intro_average := intro_strength_sum / float(maxi(intro_slot_count, 1))
	var hot_intro := intro_average >= 0.45 or intro_strong_count >= 4
	var intro_min_sec := 1.5 if hot_intro else 2.5
	var intro_simple_until_sec := intro_min_sec + 1.5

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

	# --- Phrase plan: 4-bar chunks, one pattern focus per chunk ----------------
	var phrase_count := int(ceil(float(bars.size()) / float(PHRASE_BARS)))
	var phrase_counters := {"quiet": 0, "groove": 0, "peak": 0}
	var phrase_focus_counts := {}
	var phrase_playable: Array = []
	var phrase_quiet_ordinal: Array[int] = []
	var quiet_phrase_counter := 0
	for phrase_index in phrase_count:
		var first_bar := phrase_index * PHRASE_BARS
		var last_bar := mini(first_bar + PHRASE_BARS, bars.size())
		var counts := [0, 0, 0]
		var playable_positions: Array[int] = []
		for bi in range(first_bar, last_bar):
			var phrase_bar: Dictionary = bars[bi]
			counts[int(phrase_bar["level"])] += 1
			if not (phrase_bar["slots"] as Array).is_empty() and float(phrase_bar["energy"]) >= SILENCE_ENERGY:
				playable_positions.append(int(phrase_bar["phrase_pos"]))
		phrase_playable.append(playable_positions)
		var phrase_level := LEVEL_QUIET
		var phrase_key := "quiet"
		if counts[LEVEL_PEAK] > 0 and counts[LEVEL_PEAK] >= counts[LEVEL_GROOVE] and counts[LEVEL_PEAK] >= counts[LEVEL_QUIET]:
			phrase_level = LEVEL_PEAK
			phrase_key = "peak"
		elif counts[LEVEL_GROOVE] > 0 and counts[LEVEL_GROOVE] >= counts[LEVEL_QUIET]:
			phrase_level = LEVEL_GROOVE
			phrase_key = "groove"
		var quiet_ordinal := -1
		if phrase_level == LEVEL_QUIET:
			quiet_ordinal = quiet_phrase_counter
			quiet_phrase_counter += 1
		phrase_quiet_ordinal.append(quiet_ordinal)
		var cycle: Array = ["holds"]
		if phrase_level == LEVEL_GROOVE:
			cycle = diff["groove_focus_cycle"]
		elif phrase_level == LEVEL_PEAK:
			cycle = diff["peak_focus_cycle"]
		var focus := String(cycle[int(phrase_counters[phrase_key]) % cycle.size()])
		phrase_counters[phrase_key] = int(phrase_counters[phrase_key]) + 1
		if focus == "chords" and (int(options["max_chord_size"]) < 2 or intensity < 0.55):
			focus = "groove"
		if focus == "roll" and int(diff["roll_max"]) < ROLL_MIN_LENGTH:
			focus = "groove"
		phrase_focus_counts[focus] = int(phrase_focus_counts.get(focus, 0)) + 1
		for bi in range(first_bar, last_bar):
			var bar: Dictionary = bars[bi]
			bar["phrase_focus"] = focus
			bar["phrase_level"] = phrase_level

	var min_same_lane_sec := float(options["min_same_lane_interval_ms"]) / 1000.0
	var min_global_gap_sec := float(options["min_global_gap_ms"]) / 1000.0
	var max_same_run := maxi(1, int(options["max_consecutive_same_lane"]))
	var max_chord_size := clampi(int(options["max_chord_size"]), 1, GameRules.LANE_COUNT)
	var chord_cooldown_sec := float(options["chord_cooldown_beats"]) * beat_period
	var max_chord_ratio := clampf(float(options["max_chord_ratio"]), 0.0, 1.0)
	var chord_bar_caps: Array = diff.get("chord_bar_caps", [1])
	var hold_cooldown_sec := float(options["hold_cooldown_beats"]) * beat_period
	var hold_sustain_threshold := float(options["hold_sustain_threshold"])
	var max_hold_ratio := clampf(float(options["max_hold_ratio"]), 0.0, 1.0)
	var max_burst := maxi(1, int(options["max_burst_notes"]))
	var same_lane_gap_slots := maxi(1, int(ceil(min_same_lane_sec / grid_step - 0.001)))
	var min_tap_gap_slots := maxi(1, int(ceil(min_same_lane_sec / (2.0 * grid_step) - 0.001)))
	var tempo_group_cap := maxi(2, int(round(float(diff["max_groups_per_second"]) * bar_sec)))
	var pass_duration_sec := beats_per_pass * beat_period
	var pass_slots := maxi(1, int(round(pass_duration_sec / grid_step)))
	var min_hold_screen_ratio := clampf(float(options["hold_min_screen_ratio"]), 0.05, 1.0)
	var max_hold_screen_ratio := clampf(float(options["hold_max_screen_ratio"]), min_hold_screen_ratio, 1.0)
	var hold_screen_ratio := clampf(float(options["hold_screen_ratio"]), min_hold_screen_ratio, max_hold_screen_ratio)
	var independent_hold_screen_ratio := clampf(float(options["independent_hold_screen_ratio"]), min_hold_screen_ratio, max_hold_screen_ratio)
	var long_hold_enabled := bool(options["long_hold_enabled"])
	var long_hold_max_screens := clampi(int(options["long_hold_max_screens"]), 1, 3)
	var hold_full_screen_percent := clampi(int(options["hold_full_screen_percent"]), 0, 100)
	var hold_two_screen_percent := clampi(int(options["hold_two_screen_percent"]), 0, 100)
	var hold_three_screen_percent := clampi(int(options["hold_three_screen_percent"]), 0, 100)
	var transfer_full_screen_pair_percent := clampi(int(options["transfer_full_screen_pair_percent"]), 0, 100)
	var max_transfer_segment_ratio := max_hold_screen_ratio * 0.5
	var transfer_screen_ratio := clampf(
		float(options["transfer_segment_screen_ratio"]),
		min_hold_screen_ratio,
		maxf(min_hold_screen_ratio, max_transfer_segment_ratio)
	)
	var min_hold_slots := maxi(1, int(ceil(float(pass_slots) * min_hold_screen_ratio - 0.0001)))
	var max_hold_span_slots := maxi(min_hold_slots, int(floor(float(pass_slots) * max_hold_screen_ratio + 0.0001)))
	var hold_slots := clampi(int(round(float(pass_slots) * hold_screen_ratio)), min_hold_slots, pass_slots)
	var independent_hold_slots := clampi(int(round(float(pass_slots) * independent_hold_screen_ratio)), min_hold_slots, pass_slots)
	var transfer_segment_slots := clampi(int(round(float(pass_slots) * transfer_screen_ratio)), min_hold_slots, pass_slots)
	var full_transfer_segment_slots := clampi(int(round(float(pass_slots) * 0.5)), min_hold_slots, pass_slots)
	var roll_step_slots := maxi(1, int(ceil(min_global_gap_sec / grid_step - 0.001)))
	var roll_max_len := mini(int(diff["roll_max"]), 8)
	var roll_guard_sec := maxf(float(options.get("roll_guard_sec", 0.30)), 0.0)
	var roll_guard_slots := maxi(1, int(ceil(roll_guard_sec / grid_step - 0.001)))
	var roll_chain_gap_sec := maxf(beat_period * 0.55, 0.20)
	var transfer_guard_sec := maxf(float(options.get("transfer_guard_sec", 0.60)), 0.0)
	var transfer_guard_slots := maxi(1, int(ceil(transfer_guard_sec / grid_step - 0.001)))
	var beat_threshold := float(diff["beat_threshold"])
	var eighth_threshold := float(diff["eighth_threshold"])
	var sixteenth_threshold := float(diff["sixteenth_threshold"])
	var chord_threshold := float(diff["chord_threshold"])
	var roll_threshold := float(diff["roll_threshold"])
	var hold_tap_cap := 1
	if difficulty == "mid":
		hold_tap_cap = 2
	elif difficulty == "high" or difficulty == "extra":
		hold_tap_cap = 3

	# --- Phrase-focused timing selection (seed-independent) --------------------
	var groups: Array = []
	var section_counts := [0, 0, 0]
	var last_chord_time := -1000.0
	var last_hold_time := -1000.0
	var hold_busy_until := -1000.0
	var hold_candidate_index := 0
	var transfer_candidate_index := 0
	var blocked_until := -1000.0
	var transfer_section_counts := {"quiet": 0, "groove": 0, "peak": 0}
	var transfer_edge_count := 0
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
		var phrase_pos := int(bar["phrase_pos"])
		var focus := String(bar["phrase_focus"])
		var max_groups := int(diff["groove_max_groups"])
		if level == LEVEL_QUIET:
			max_groups = int(diff["quiet_max_groups"])
		elif level == LEVEL_PEAK:
			max_groups = int(diff["peak_max_groups"])
		max_groups = mini(max_groups, tempo_group_cap)

		var chosen: Dictionary = {}
		var reserved := {}
		var hold_start := -1
		var hold_end := -1
		var hold_screen_count := 0
		var hold_taps: Array[int] = []
		var bar_has_transfer := false
		var phrase_index := int(bar["phrase_index"])
		var want_transfer := false
		var playable_positions: Array = phrase_playable[phrase_index]
		if not bool(diff.get("transfer_enabled", true)):
			want_transfer = false
		elif level == LEVEL_QUIET and int(phrase_quiet_ordinal[phrase_index]) % 2 == 0:
			if playable_positions.has(2):
				want_transfer = phrase_pos == 2
			elif playable_positions.size() >= 2:
				want_transfer = phrase_pos == int(playable_positions[playable_positions.size() - 1])
		elif focus == "transfer" and level >= LEVEL_GROOVE and not playable_positions.is_empty():
			# Put the pair on the stronger playable edge of the drop phrase;
			# alternate opener/closer only when both edges are equally strong.
			var first_pos := int(playable_positions[0])
			var last_pos := int(playable_positions[playable_positions.size() - 1])
			var edge_pos := last_pos
			if first_pos != last_pos:
				var first_bar: Dictionary = bars[phrase_index * PHRASE_BARS + first_pos]
				var last_bar: Dictionary = bars[phrase_index * PHRASE_BARS + last_pos]
				var first_peak := _bar_peak_strength(first_bar)
				var last_peak := _bar_peak_strength(last_bar)
				if first_peak > last_peak + 0.04:
					edge_pos = first_pos
				elif absf(first_peak - last_peak) <= 0.04 and phrase_index % 2 == 1:
					edge_pos = first_pos
			want_transfer = phrase_pos == edge_pos
		if want_transfer:
			transfer_candidate_index += 1
			var t0 := float((slots[0] as Dictionary)["time"])
			var chosen_transfer_slots := transfer_segment_slots
			if (
				transfer_full_screen_pair_percent > 0
				and full_transfer_segment_slots * 2 <= slots.size()
				and full_transfer_segment_slots * 2 <= pass_slots
			):
				var transfer_roll := posmod(
					transfer_candidate_index * 53 + i * 17 + level * 19 + phrase_index * 7,
					100
				)
				if transfer_roll < transfer_full_screen_pair_percent:
					var probe_d1 := _max_hold_slots(
						passes, grid_step, t0, full_transfer_segment_slots, duration_sec
					)
					if probe_d1 >= full_transfer_segment_slots and probe_d1 * 2 <= max_hold_span_slots:
						var probe_mid := t0 + float(probe_d1) * grid_step
						var probe_d2 := _max_hold_slots(
							passes, grid_step, probe_mid, full_transfer_segment_slots, duration_sec
						)
						if probe_d2 >= full_transfer_segment_slots:
							chosen_transfer_slots = full_transfer_segment_slots
			var d1 := _max_hold_slots(passes, grid_step, t0, chosen_transfer_slots, duration_sec)
			var k_mid := d1
			var d2 := 0
			if d1 > 0 and k_mid < slots.size():
				var t_mid_probe := t0 + float(d1) * grid_step
				d2 = _max_hold_slots(passes, grid_step, t_mid_probe, chosen_transfer_slots, duration_sec)
			var dur1 := float(d1) * grid_step
			var dur2 := float(d2) * grid_step
			var t_end := t0 + dur1 + dur2
			var sustain_required := minf(hold_sustain_threshold, 0.30)
			var can_place := (
				d1 > 0
				and d2 > 0
				and k_mid + d2 <= slots.size()
				and d1 >= chosen_transfer_slots
				and d2 >= chosen_transfer_slots
				and d1 >= min_hold_slots
				and d2 >= min_hold_slots
				and d1 + d2 <= max_hold_span_slots
				and t0 - last_hold_time >= hold_cooldown_sec - 0.01
				and t0 >= hold_busy_until - 0.01
				and t0 >= MIN_NOTE_TIME_SEC
				and t0 >= intro_simple_until_sec
				and t0 >= blocked_until
				and t_end <= duration_sec - END_GUARD_SEC
			)
			if can_place:
				var t_mid := t0 + dur1
				var start_anchor := float((slots[0] as Dictionary)["strength"])
				var mid_anchor := float((slots[k_mid] as Dictionary)["strength"])
				var required_anchor := 0.35 if level == LEVEL_QUIET else (0.38 if level == LEVEL_GROOVE else 0.42)
				can_place = (
					maxf(start_anchor, mid_anchor) >= required_anchor
					and _sustain_ratio(energy_curve, frame_rate, time_offset, t0, t_mid, bar_energy) >= sustain_required
					and _sustain_ratio(energy_curve, frame_rate, time_offset, t_mid, t_end, bar_energy) >= sustain_required
					and _clear_guard_before_pattern(groups, t0, transfer_guard_sec)
				)
			if can_place:
				bar_has_transfer = true
				hold_end = k_mid + d2
				chosen[0] = _make_group(bar, 0, slots[0], "hold", dur1, i, slots_per_bar, "transfer")
				chosen[k_mid] = _make_group(bar, k_mid, slots[k_mid], "hold", dur2, i, slots_per_bar, "transfer")
				last_hold_time = t_end
				hold_busy_until = maxf(hold_busy_until, t_end + 0.25)
				blocked_until = maxf(blocked_until, t_end + transfer_guard_sec)
				for rk in range(0, mini(hold_end + transfer_guard_slots + 1, slots.size())):
					reserved[rk] = true
				var level_key := "quiet" if level == LEVEL_QUIET else ("groove" if level == LEVEL_GROOVE else "peak")
				transfer_section_counts[level_key] = int(transfer_section_counts.get(level_key, 0)) + 1
				if level >= LEVEL_GROOVE and focus == "transfer":
					transfer_edge_count += 1

		# 1) Phrase focus pattern blocks
		var effective_focus := "none" if bar_has_transfer else focus
		if effective_focus == "chords":
			var chord_cap := int(chord_bar_caps[phrase_pos % chord_bar_caps.size()])
			var chord_level_ok := level == LEVEL_PEAK if difficulty == "low" else level >= LEVEL_GROOVE
			if chord_cap > 0 and chord_level_ok and max_chord_size >= 2 and intensity >= 0.55:
				var chord_slots := _choose_chord_slots(slots, chord_threshold, chord_cap)
				for chord_k_v: Variant in chord_slots:
					var chord_k := int(chord_k_v)
					var chord_time := float((slots[chord_k] as Dictionary)["time"])
					if (
						chord_time - last_chord_time >= chord_cooldown_sec - 0.01
						and chord_time >= MIN_NOTE_TIME_SEC
						and chord_time >= intro_simple_until_sec
						and chord_time >= blocked_until
						and chord_time <= duration_sec - END_GUARD_SEC
					):
						chosen[chord_k] = _make_group(bar, chord_k, slots[chord_k], "chord", 0.0, i, slots_per_bar, "")
						last_chord_time = chord_time
						for offset in range(-same_lane_gap_slots + 1, same_lane_gap_slots):
							if offset != 0:
								reserved[chord_k + offset] = true
		elif effective_focus == "holds" or effective_focus == "independent":
			if phrase_pos % 2 == 0:
				var want_hold := true
				var first_strength := float((slots[0] as Dictionary)["strength"])
				if level == LEVEL_GROOVE and effective_focus == "independent":
					if first_strength < 0.28 and _count_strong_slots(slots, 0.34) > 1:
						want_hold = false
				elif level == LEVEL_PEAK:
					if first_strength < 0.36:
						want_hold = false
				if want_hold:
					hold_candidate_index += 1
					var t0 := float((slots[0] as Dictionary)["time"])
					var default_slots := independent_hold_slots if effective_focus == "independent" else hold_slots
					var screen_count := 0
					if long_hold_enabled:
						screen_count = _roll_hold_screens(
							hold_candidate_index,
							i,
							level,
							phrase_index,
							hold_full_screen_percent,
							hold_two_screen_percent,
							hold_three_screen_percent,
							long_hold_max_screens
						)
					var desired_slots := default_slots
					var whole_screens := screen_count >= 1
					if whole_screens:
						desired_slots = pass_slots * screen_count
					var pass_index := _pass_index_for_time(passes, t0)
					var starts_at_pass := (
						pass_index >= 0
						and absf(t0 - float(passes[pass_index]["start_sec"])) <= 0.003
					)
					if whole_screens and not starts_at_pass:
						whole_screens = false
						screen_count = 0
						desired_slots = default_slots
					var d := 0
					if whole_screens:
						if t0 + float(desired_slots) * grid_step <= duration_sec - END_GUARD_SEC:
							d = desired_slots
					else:
						d = _max_hold_slots(passes, grid_step, t0, desired_slots, duration_sec)
					var t_end := t0 + float(d) * grid_step
					var span_bars := maxi(1, int(ceil(float(d) * grid_step / bar_sec)))
					var sustain_context_energy := bar_energy
					if span_bars > 1:
						var energy_sum := 0.0
						var energy_count := 0
						for energy_index in range(i, mini(i + span_bars, bars.size())):
							energy_sum += float((bars[energy_index] as Dictionary)["energy"])
							energy_count += 1
						if energy_count > 0:
							sustain_context_energy = energy_sum / float(energy_count)
					var required_sustain := hold_sustain_threshold
					if screen_count > 1:
						required_sustain = minf(hold_sustain_threshold, 0.42)
					var sustain_ok := (
						_sustain_ratio(
							energy_curve,
							frame_rate,
							time_offset,
							t0,
							t_end,
							sustain_context_energy
						) >= required_sustain
					)
					if (
						d > 0
						and d >= desired_slots
						and d >= min_hold_slots
						and d <= pass_slots * long_hold_max_screens
						and t0 - last_hold_time >= hold_cooldown_sec - 0.01
						and t0 >= hold_busy_until - 0.01
						and t0 >= MIN_NOTE_TIME_SEC
						and t0 >= intro_min_sec
						and t0 >= blocked_until
						and t_end <= duration_sec - END_GUARD_SEC
						and sustain_ok
					):
						hold_start = 0
						hold_end = d
						hold_screen_count = screen_count
						last_hold_time = t_end if screen_count > 1 else t0
						hold_busy_until = maxf(hold_busy_until, t_end + (0.35 if screen_count > 1 else 0.0))
						chosen[0] = _make_group(bar, 0, slots[0], "hold", float(d) * grid_step, i, slots_per_bar, "")
						for rk in range(0, mini(hold_end + same_lane_gap_slots, slots.size())):
							reserved[rk] = true
		elif effective_focus == "roll":
			if phrase_pos % 2 == 1 and roll_max_len >= ROLL_MIN_LENGTH:
				var roll_run: Array[int] = []
				var candidate_steps: Array[int] = [roll_step_slots]
				if roll_step_slots == 1:
					candidate_steps.append(2)
				for candidate_step in candidate_steps:
					var candidate_run := _find_roll_run(slots, passes, candidate_step, roll_max_len, roll_threshold)
					if not candidate_run.is_empty():
						roll_run = candidate_run
						break
				if not roll_run.is_empty():
					var roll_first := int(roll_run[0])
					var roll_last := int(roll_run[roll_run.size() - 1])
					var run_start := float((slots[roll_first] as Dictionary)["time"])
					var run_end := float((slots[roll_last] as Dictionary)["time"])
					var roll_conflict := (
						run_start < blocked_until
						or run_start < MIN_NOTE_TIME_SEC
						or run_start < intro_simple_until_sec
						or run_end > duration_sec - END_GUARD_SEC
					)
					if not roll_conflict:
						roll_conflict = not _clear_guard_before_pattern(groups, run_start, roll_guard_sec)
					if not roll_conflict:
						for order in roll_run.size():
							var rk := int(roll_run[order])
							var roll_group := _make_group(bar, rk, slots[rk], "tap", 0.0, i, slots_per_bar, "roll")
							roll_group["roll_order"] = order
							chosen[rk] = roll_group
						for guard_k in range(
							maxi(0, roll_first - roll_guard_slots),
							mini(slots.size(), roll_last + roll_guard_slots + 1)
						):
							reserved[guard_k] = true
						blocked_until = maxf(blocked_until, run_end + roll_guard_sec)
		# 2) Free-hand taps inside a single hold (Independent Hold pattern)
		if hold_start >= 0 and not bar_has_transfer and hold_screen_count <= 1:
			hold_taps = _select_hold_taps(slots, hold_start, hold_end, level, same_lane_gap_slots, effective_focus, beat_threshold, hold_tap_cap)
			var filtered_hold_taps: Array[int] = []
			for k_v: Variant in hold_taps:
				var k := int(k_v)
				if float((slots[k] as Dictionary)["time"]) >= intro_simple_until_sec:
					filtered_hold_taps.append(k)
			hold_taps = filtered_hold_taps
			for k_v: Variant in hold_taps:
				var k := int(k_v)
				if chosen.has(k) or chosen.size() >= max_groups:
					continue
				chosen[k] = _make_group(bar, k, slots[k], "tap", 0.0, i, slots_per_bar, "")
			if not hold_taps.is_empty():
				chosen[hold_start]["pattern"] = "independent"

		# 3) Base evidence taps outside focus blocks / guards
		var chosen_globals := {}
		for k_v: Variant in chosen.keys():
			chosen_globals[base_global + int(k_v)] = true
		var candidates: Array[int] = []
		for k in slots.size():
			if chosen.has(k) or reserved.has(k):
				continue
			if float((slots[k] as Dictionary)["time"]) < blocked_until:
				continue
			# Keep the 16th right before a chord-focused bar free so the next
			# bar's opening chord is not demoted by the same-lane guard.
			if (
				k == slots.size() - 1
				and i + 1 < bars.size()
				and String((bars[i + 1] as Dictionary)["phrase_focus"]) == "chords"
			):
				var next_pos := int((bars[i + 1] as Dictionary)["phrase_pos"])
				if int(chord_bar_caps[next_pos % chord_bar_caps.size()]) > 0:
					continue
			var slot: Dictionary = slots[k]
			var slot_time := float(slot["time"])
			if slot_time < intro_min_sec:
				continue
			var strength := float(slot["strength"])
			var on_beat := bool(slot["on_beat"])
			var on_eighth := bool(slot["on_eighth"])
			var eligible := false
			if level == LEVEL_QUIET:
				eligible = on_eighth and strength >= eighth_threshold
			elif on_beat:
				eligible = strength >= beat_threshold
			elif on_eighth:
				eligible = strength >= eighth_threshold
			else:
				eligible = strength >= sixteenth_threshold
			if slot_time < intro_simple_until_sec and not on_eighth:
				eligible = false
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
			chosen[k] = _make_group(bar, k, slots[k], "tap", 0.0, i, slots_per_bar, "")
			chosen_globals[g] = true
		# 4) Coverage fallback: never leave a non-silent bar completely empty.
		if chosen.is_empty():
			var best_k := -1
			var best_strength := -1.0
			for k in slots.size():
				var slot: Dictionary = slots[k]
				if float(slot["time"]) < blocked_until or float(slot["time"]) < intro_min_sec:
					continue
				if not bool(slot["on_eighth"]):
					continue
				var st := float(slot["strength"])
				if st > best_strength:
					best_strength = st
					best_k = k
			if best_k < 0:
				prev_bar_globals = {}
				continue
			if best_strength < 0.14:
				var preferred_k := 0
				if level == LEVEL_QUIET:
					preferred_k = 0 if i % 2 == 0 else mini(8, slots.size() - 1)
				var preferred_slot: Dictionary = slots[preferred_k]
				if (
					bool(preferred_slot["on_eighth"])
					and float(preferred_slot["time"]) >= blocked_until
					and float(preferred_slot["time"]) >= intro_min_sec
				):
					best_k = preferred_k
				else:
					for scan_k in range(slots.size() - 1, -1, -1):
						var scan_slot: Dictionary = slots[scan_k]
						if (
							bool(scan_slot["on_eighth"])
							and float(scan_slot["time"]) >= blocked_until
							and float(scan_slot["time"]) >= intro_min_sec
						):
							best_k = scan_k
							break
			chosen[best_k] = _make_group(bar, best_k, slots[best_k], "tap", 0.0, i, slots_per_bar, "")
			chosen_globals[base_global + best_k] = true
		var keys: Array = chosen.keys()
		keys.sort()
		for k_v: Variant in keys:
			groups.append(chosen[k_v])
		prev_bar_globals = chosen_globals

	groups.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return float(a["time"]) < float(b["time"])
	)

	# --- Ratio limits: demote excess chords/holds to taps ----------------------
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
					group["pattern"] = ""
					chord_count -= 1
					break
	else:
		for group_v: Variant in groups:
			var group: Dictionary = group_v
			if String(group["type"]) == "chord":
				group["type"] = "tap"
				group["pattern"] = ""
		chord_count = 0
	var max_hold_groups := maxi(1, int(round(float(groups.size()) * max_hold_ratio)))
	while hold_count > max_hold_groups:
		var demoted := false
		for gi in range(groups.size() - 1, -1, -1):
			var group: Dictionary = groups[gi]
			if String(group["type"]) == "hold" and String(group.get("pattern", "")) != "transfer":
				group["type"] = "tap"
				group["duration"] = 0.0
				group["pattern"] = ""
				hold_count -= 1
				demoted = true
				break
		if not demoted:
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
	var roll_lane_cursor := -1
	var last_roll_time := -100.0
	var transfer_target_lane := -1
	var skip_next_transfer := false
	for group_v: Variant in groups:
		var group: Dictionary = group_v
		var bar_i := int(group["bar_index"])
		var phrase := bar_i / PHRASE_BARS
		if phrase != current_phrase:
			current_phrase = phrase
			preferred = rng.randi_range(0, 1)
			phrase_x_style = rng.randi_range(0, 2)
			phrase_x_flip = -1.0 if rng.randi_range(0, 1) == 0 else 1.0
		var gtype := String(group["type"])
		var t := float(group["time"])
		if String(group.get("pattern", "")) == "roll":
			if roll_lane_cursor < 0 or t - last_roll_time > maxf(grid_step * 1.5, 0.12):
				roll_lane_cursor = preferred
				if last_single_lane == roll_lane_cursor:
					roll_lane_cursor = 1 - last_single_lane
			else:
				roll_lane_cursor = 1 - roll_lane_cursor
			last_roll_time = t
			var roll_x := 0.15 if roll_lane_cursor == 0 else 0.85
			notes.append(_make_note(group, roll_lane_cursor, roll_x, "tap"))
			last_lane_time[roll_lane_cursor] = t
			last_single_lane = roll_lane_cursor
			same_lane_streak = 1
			preferred = 1 - roll_lane_cursor
			continue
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
			var hold_pattern := String(group.get("pattern", ""))
			if hold_pattern == "transfer":
				if skip_next_transfer:
					skip_next_transfer = false
					continue
				var transfer_duration := float(group["duration"])
				if transfer_target_lane >= 0:
					var forced_lane := transfer_target_lane
					transfer_target_lane = -1
					last_lane_time[forced_lane] = t
					lane_busy_until[forced_lane] = t + transfer_duration
					last_single_lane = forced_lane
					same_lane_streak = 1
					preferred = 1 - forced_lane
					var forced_x := 0.75 if forced_lane == 0 else 0.25
					notes.append(_make_note(group, forced_lane, forced_x, "hold"))
					continue
				var first_lane := -1
				var transfer_candidates := lanes_to_try
				if last_single_lane >= 0 and int(transfer_candidates[0]) == last_single_lane:
					transfer_candidates = [1 - last_single_lane, last_single_lane]
				for cand_v: Variant in transfer_candidates:
					var cand := int(cand_v)
					var other_lane := 1 - cand
					if not _lane_free(cand, t, last_lane_time, lane_busy_until, min_same_lane_sec):
						continue
					if not _lane_free(other_lane, t + transfer_duration, last_lane_time, lane_busy_until, min_same_lane_sec):
						continue
					first_lane = cand
					break
				if first_lane < 0:
					skip_next_transfer = true
					continue
				transfer_target_lane = 1 - first_lane
				last_lane_time[first_lane] = t
				lane_busy_until[first_lane] = t + transfer_duration
				last_single_lane = first_lane
				same_lane_streak = 1
				preferred = 1 - first_lane
				var first_x := 0.75 if first_lane == 0 else 0.25
				notes.append(_make_note(group, first_lane, first_x, "hold"))
				continue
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

	var roll_note_count := 0
	var roll_run_count := 0
	var current_roll_length := 0
	var max_roll_run_length := 0
	var previous_roll_time := -100.0
	var transfer_hold_count := 0
	var independent_hold_count := 0
	for note_v: Variant in notes:
		var note: Dictionary = note_v
		match String(note.get("pattern", "")):
			"roll":
				roll_note_count += 1
				var roll_time := float(note["time_sec"])
				if current_roll_length == 0 or roll_time - previous_roll_time > roll_chain_gap_sec:
					roll_run_count += 1
					current_roll_length = 1
				else:
					current_roll_length += 1
				max_roll_run_length = maxi(max_roll_run_length, current_roll_length)
				previous_roll_time = roll_time
			"transfer":
				transfer_hold_count += 1
			"independent":
				independent_hold_count += 1
		if String(note.get("pattern", "")) != "roll":
			current_roll_length = 0
			previous_roll_time = -100.0

	var max_generated_chord := 2 if chord_count > 0 else 1
	var density_class := "calm" if intensity < 0.45 else ("standard" if intensity < 0.90 else "dense")
	var generation_metadata := {
		"engine": "music_rhythm_phrases_v7",
		"seed": int(options["seed"]),
		"key_count": GameRules.LANE_COUNT,
		"difficulty": difficulty,
		"speed": speed,
		"beats_per_pass": beats_per_pass,
		"intensity": intensity,
		"density_class": density_class,
		"bar_count": bars.size(),
		"phrase_count": phrase_count,
		"intro_min_sec": intro_min_sec,
		"intro_simple_until_sec": intro_simple_until_sec,
		"hot_intro": hot_intro,
		"analysis_bands": ["kick", "bass", "melody", "snare", "air"],
		"phrase_focus_counts": phrase_focus_counts,
		"section_counts": {"quiet": section_counts[0], "groove": section_counts[1], "peak": section_counts[2]},
		"source_event_count": raw_events.size(),
		"selected_event_count": grid_onsets,
		"chord_count": chord_count,
		"hold_count": hold_count,
		"roll_note_count": roll_note_count,
		"roll_run_count": roll_run_count,
		"max_roll_run_length": max_roll_run_length,
		"roll_input_mode": roll_input_mode,
		"roll_step_ms": float(roll_step_slots) * grid_step * 1000.0,
		"transfer_pair_count": transfer_hold_count / 2,
		"transfer_section_counts": transfer_section_counts.duplicate(true),
		"transfer_edge_count": transfer_edge_count,
		"independent_hold_count": independent_hold_count,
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
	band_curves: Dictionary,
	frame_rate: float,
	time_offset: float
) -> Dictionary:
	var full := _sample_curve(flux_curve, frame_rate, time_offset, time_sec)
	var kick := _sample_band_curve(band_curves, "kick", frame_rate, time_offset, time_sec)
	var bass := _sample_band_curve(band_curves, "bass", frame_rate, time_offset, time_sec)
	var melody := _sample_band_curve(band_curves, "melody", frame_rate, time_offset, time_sec)
	var snare := _sample_band_curve(band_curves, "snare", frame_rate, time_offset, time_sec)
	var air := _sample_band_curve(band_curves, "air", frame_rate, time_offset, time_sec)
	var mid := maxf(snare, melody)
	var high := maxf(snare, air)
	var strength := maxf(
		full,
		maxf(
			0.92 * kick,
			maxf(0.86 * bass, maxf(0.85 * melody, maxf(0.80 * snare, 0.72 * air)))
		)
	)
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
	if strong_beat and maxf(kick, bass) >= 0.5:
		priority += 0.10
	if on_eighth and not on_beat and maxf(snare, air) >= 0.5:
		priority += 0.06
	if not on_eighth and maxf(melody, snare) >= 0.6:
		priority += 0.04
	return {
		"k": k,
		"time": time_sec,
		"full": full,
		"kick": kick,
		"bass": bass,
		"melody": melody,
		"snare": snare,
		"air": air,
		"mid": mid,
		"high": high,
		"strength": strength,
		"priority": priority,
		"on_beat": on_beat,
		"on_eighth": on_eighth,
	}


static func _sample_band_curve(
	band_curves: Dictionary,
	band_name: String,
	frame_rate: float,
	time_offset: float,
	time_sec: float
) -> float:
	var curve: PackedFloat32Array = band_curves.get(band_name, PackedFloat32Array())
	return _sample_curve(curve, frame_rate, time_offset, time_sec)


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


static func _choose_chord_slots(slots: Array, threshold: float, max_count: int) -> Array[int]:
	var beat_slots: Array[int] = [0, 4, 8, 12]
	var eligible: Array[int] = []
	var strengths := {}
	for k in beat_slots:
		if k >= slots.size():
			continue
		var slot: Dictionary = slots[k]
		var value := maxf(float(slot["full"]), float(slot["strength"]))
		if value >= threshold:
			eligible.append(k)
			strengths[k] = value
	var result: Array[int] = []
	if eligible.is_empty() or max_count <= 0:
		return result
	var target := mini(max_count, eligible.size())
	var eligible_map := {}
	for k in eligible:
		eligible_map[k] = true
	# Prefer a contiguous run of chord beats (e.g. beat 0 + beat 1) when the
	# music supports it, so repeats read as a deliberate chord phrase.
	var best_run: Array[int] = []
	var best_score := -1.0
	for beat_start in range(0, 4 - target + 1):
		var run_ok := true
		var score := 0.0
		var candidate: Array[int] = []
		for offset in target:
			var k := beat_slots[beat_start + offset]
			if not eligible_map.has(k):
				run_ok = false
				break
			candidate.append(k)
			score += float(strengths[k])
		if run_ok and score > best_score + 0.0001:
			best_score = score
			best_run = candidate
	if not best_run.is_empty():
		return best_run
	eligible.sort_custom(func(a: int, b: int) -> bool:
		if is_equal_approx(float(strengths[a]), float(strengths[b])):
			return a < b
		return float(strengths[a]) > float(strengths[b])
	)
	for i in target:
		result.append(eligible[i])
	result.sort()
	return result


static func _count_strong_slots(slots: Array, threshold: float) -> int:
	var count := 0
	for slot_v: Variant in slots:
		if float((slot_v as Dictionary)["strength"]) >= threshold:
			count += 1
	return count


static func _bar_peak_strength(bar: Dictionary) -> float:
	var peak := 0.0
	for slot_v: Variant in (bar["slots"] as Array):
		peak = maxf(peak, float((slot_v as Dictionary)["strength"]))
	return peak


static func _pass_index_for_time(passes: Array[Dictionary], time_sec: float) -> int:
	if passes.is_empty():
		return -1
	for index in range(passes.size() - 1):
		if time_sec < float(passes[index]["end_sec"]) - 0.0005:
			return index
	return passes.size() - 1


static func _max_hold_slots(
	passes: Array[Dictionary],
	grid_step: float,
	start_time: float,
	desired_slots: int,
	duration_sec: float
) -> int:
	var pass_index := _pass_index_for_time(passes, start_time)
	if pass_index < 0:
		return 0
	var limit_time := minf(float(passes[pass_index]["end_sec"]), duration_sec - 0.01)
	var fit := int(floor((limit_time - start_time) / grid_step + 0.0005))
	return clampi(mini(desired_slots, fit), 0, desired_slots)


static func _roll_hold_screens(
	candidate_index: int,
	bar_index: int,
	level: int,
	phrase_index: int,
	full_percent: int,
	two_percent: int,
	three_percent: int,
	max_screens: int
) -> int:
	if max_screens <= 0:
		return 0
	var three_end := clampi(three_percent, 0, 100) if max_screens >= 3 else 0
	var two_end := three_end + (clampi(two_percent, 0, 100) if max_screens >= 2 else 0)
	var full_end := two_end + clampi(full_percent, 0, 100)
	var roll := posmod(
		candidate_index * 47 + bar_index * 17 + level * 11 + phrase_index * 7,
		100
	)
	if roll < three_end:
		return 3
	if roll < two_end:
		return 2
	if roll < full_end:
		return 1
	return 0


static func _select_hold_taps(
	slots: Array,
	hold_start: int,
	hold_end: int,
	level: int,
	same_lane_gap_slots: int,
	focus: String,
	threshold: float,
	cap: int
) -> Array[int]:
	var result: Array[int] = []
	var min_k := hold_start + 2
	var max_k := hold_end - same_lane_gap_slots
	if max_k < min_k:
		return result
	if focus == "holds":
		for offset_v: Variant in [4, 8]:
			var k := hold_start + int(offset_v)
			if k >= min_k and k <= max_k and k < slots.size() and not result.has(k):
				result.append(k)
		return result
	var use_threshold := minf(threshold, 0.30)
	var candidates: Array[int] = []
	for k in range(min_k, max_k + 1):
		if k >= slots.size():
			break
		if float((slots[k] as Dictionary)["strength"]) >= use_threshold:
			candidates.append(k)
	candidates.sort_custom(func(a: int, b: int) -> bool:
		var pa := float((slots[a] as Dictionary)["priority"])
		var pb := float((slots[b] as Dictionary)["priority"])
		if is_equal_approx(pa, pb):
			return a < b
		return pa > pb
	)
	for k_v: Variant in candidates:
		if result.size() >= cap:
			break
		var k := int(k_v)
		var ok := true
		for other_v: Variant in result:
			if absi(k - int(other_v)) < same_lane_gap_slots:
				ok = false
				break
		if ok:
			result.append(k)
	if result.is_empty():
		if 4 >= min_k and 4 <= max_k and 4 < slots.size():
			result.append(4)
		elif min_k <= max_k and min_k < slots.size():
			result.append(min_k)
	result.sort()
	return result


static func _find_roll_run(
	slots: Array,
	passes: Array[Dictionary],
	step_slots: int,
	max_len: int,
	threshold: float
) -> Array[int]:
	var best_run: Array[int] = []
	var best_score := -1.0
	var n_slots := slots.size()
	if max_len < ROLL_MIN_LENGTH:
		return best_run
	var allowed_floor := maxf(threshold * 0.70, 0.18)
	for length in range(ROLL_MIN_LENGTH, max_len + 1):
		for start in range(0, n_slots):
			var run: Array[int] = []
			var total_strength := 0.0
			var total_priority := 0.0
			var strong_count := 0
			var weak_count := 0
			var k := start
			var fits := true
			for i in length:
				if k >= n_slots:
					fits = false
					break
				var slot: Dictionary = slots[k]
				var strength := float(slot["strength"])
				run.append(k)
				total_strength += strength
				total_priority += float(slot["priority"])
				if strength >= threshold:
					strong_count += 1
				if strength < allowed_floor:
					weak_count += 1
				k += step_slots
			if not fits:
				continue
			var first_time := float((slots[run[0]] as Dictionary)["time"])
			var last_time := float((slots[run[run.size() - 1]] as Dictionary)["time"])
			if _pass_index_for_time(passes, first_time) != _pass_index_for_time(passes, last_time):
				continue
			if not bool((slots[run[0]] as Dictionary)["on_eighth"]):
				continue
			var first_strength := float((slots[run[0]] as Dictionary)["strength"])
			var last_strength := float((slots[run[run.size() - 1]] as Dictionary)["strength"])
			var strong_ratio := float(strong_count) / float(length)
			var average_strength := total_strength / float(length)
			if (
				weak_count > 0
				or first_strength < threshold
				or last_strength < threshold * 0.90
				or strong_ratio < 0.70
				or average_strength < threshold * 0.98
			):
				continue
			var score := (total_priority + total_strength) / float(length)
			if run.size() > best_run.size() or (run.size() == best_run.size() and score > best_score):
				best_run = run
				best_score = score
	return best_run


static func _clear_guard_before_pattern(groups: Array, start_sec: float, guard_sec: float) -> bool:
	var cutoff := start_sec - guard_sec
	var removable: Array[int] = []
	for gi in range(groups.size() - 1, -1, -1):
		var group: Dictionary = groups[gi]
		var group_start := float(group["time"])
		var group_end := group_start
		if String(group["type"]) == "hold":
			group_end += float(group["duration"])
		if group_end <= cutoff + 0.0005:
			break
		if group_start >= start_sec:
			continue
		if group_end > cutoff + 0.0005:
			if String(group["type"]) == "hold" or String(group.get("pattern", "")) == "roll":
				return false
			if String(group.get("pattern", "")) == "transfer":
				return false
			removable.append(gi)
	for gi in removable:
		groups.remove_at(gi)
	return true


static func _make_group(
	bar: Dictionary,
	k: int,
	slot: Dictionary,
	type: String,
	duration: float,
	bar_index: int,
	slots_per_bar: int,
	pattern: String
) -> Dictionary:
	var accent := type == "chord" or (k == 0 and float(slot["strength"]) >= 0.7)
	return {
		"time": float(slot["time"]),
		"type": type,
		"duration": duration,
		"slot_k": k,
		"bar_index": bar_index,
		"slot_in_phrase": (bar_index % PHRASE_BARS) * slots_per_bar + k,
		"strength": float(slot["strength"]),
		"energy": float(bar["norm_energy"]),
		"accent": accent,
		"pattern": pattern,
	}


static func _make_note(group: Dictionary, lane: int, x_offset: float, type: String) -> Dictionary:
	var duration := float(group.get("duration", 0.0)) if type == "hold" else 0.0
	return {
		"time_sec": float(group["time"]),
		"lane": lane,
		"type": type,
		"duration_sec": duration,
		"x_offset": snappedf(x_offset, 0.001),
		"pattern": String(group.get("pattern", "")),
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
