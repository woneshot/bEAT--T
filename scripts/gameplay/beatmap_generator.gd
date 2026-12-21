class_name BeatmapGenerator
extends RefCounted

const TapTiming = preload("res://scripts/gameplay/tap_timing.gd")
const Settings = preload("res://scripts/gameplay/game_settings.gd")
const Loader = preload("res://scripts/gameplay/chart_loader.gd")
const Intelligence = preload("res://scripts/audio/music_intelligence.gd")

const LEVEL_QUIET := 0
const LEVEL_GROOVE := 1
const LEVEL_PEAK := 2
const ENGINE_NAME := "musical_intelligence_chart_v2"
const GENERATOR_VERSION := 2
const PerformanceArranger = preload("res://scripts/gameplay/performance_arranger.gd")
const HoldPhrasing = preload("res://scripts/gameplay/hold_phrasing.gd")
const PhraseFigures = preload("res://scripts/gameplay/phrase_figures.gd")
const GRAMMAR_VERSION := 22
const Critic = preload("res://scripts/gameplay/chart_critic.gd")
const Repair = preload("res://scripts/gameplay/local_repair.gd")
const COMPOSITION_BEATS := {"low": 4.0, "high": 4.0, "extra": 2.0}
const Layout = preload("res://scripts/gameplay/scan_layout.gd")
const Rating = preload("res://scripts/gameplay/chart_rating.gd")
const Strain = preload("res://scripts/gameplay/strain_profile.gd")
const HandRuns = preload("res://scripts/gameplay/hand_runs.gd")
const HandPlanner = preload("res://scripts/gameplay/hand_planner.gd")
const Arrangement = preload("res://scripts/audio/arrangement.gd")
const PerformanceMemory = preload("res://scripts/gameplay/performance_memory.gd")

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
	var prepared := Intelligence.prepare(analysis)
	analysis = prepared
	var raw_events: Array = analysis.get("events", [])
	if raw_events.is_empty() and not analysis.has("flux_curve"):
		return _failure("No musical onsets were detected in this track.")

	var options := Settings.PATTERN_OPTIONS.duplicate(true)
	for key: Variant in overrides.keys():
		if options.has(key) and key != "seed":
			options[key] = overrides[key]
	var difficulty := Settings.normalize_difficulty(String(options["difficulty"]))
	var speed := Settings.normalize_speed(difficulty, String(options["speed"]))
	var diff: Dictionary = Settings.DIFFICULTY_CONFIG[difficulty]
	# Compose on a musical clock and project the same notes onto every scan.
	var beats_per_pass := float(COMPOSITION_BEATS[difficulty])
	if not overrides.has("transfer_segment_screen_ratio"):
		# One musical beat per transfer, independent of the displayed pass.
		options.transfer_segment_screen_ratio = 1.0 / beats_per_pass
	var roll_input_mode := String(options.get("roll_input_mode", Settings.ROLL_INPUT_MODE))
	if roll_input_mode not in Settings.ROLL_INPUT_MODES:
		roll_input_mode = Settings.ROLL_INPUT_MODE
	options["difficulty"] = difficulty
	options["speed"] = speed
	options.custom_fingers = overrides.has("min_same_lane_interval_ms") or overrides.has("max_consecutive_same_lane")
	if difficulty in ["high", "extra"]:
		# Allocate the original rhythm first. Relax spacing only for authored doubles.
		options["double_interval_ms"] = overrides.get("min_same_lane_interval_ms", 145.0 if difficulty == "extra" else 170.0)
		options["hand_phrases"] = int(overrides.get("max_consecutive_same_lane", 2)) >= 2
	analysis = analysis.duplicate()
	analysis.diagnostics = bool(overrides.get("diagnostics", false))
	analysis.repair_enabled = not overrides.get("disable_repair", false)
	analysis.run_candidates = HandRuns.calls(raw_events, options)
	options["beats_per_pass"] = beats_per_pass
	options["roll_input_mode"] = roll_input_mode

	var duration_sec := float(analysis.get("duration_sec", 0.0))
	var bpm := maxf(float(analysis.get("bpm", 120.0)), 1.0)
	var beat_zero_sec := float(analysis.get("beat_zero_sec", 0.0))
	var beat_period := 60.0 / bpm
	var timing: Dictionary = analysis.get("tempo_map", {})
	var intelligence: Dictionary = analysis.get("intelligence", {})
	var musical_structure: Dictionary = analysis.get("musical_structure", {})
	var section_plan: Dictionary = analysis.get("section_plan", {})
	var skeleton: Array = analysis.get("musical_skeleton", [])
	var timing_mode := String(timing.get("overall_mode", "grid"))
	var variable_tempo := bool(timing.get("variable_tempo", false))
	var arrangement_grid := maxi(1, int(timing.get("grid_divisions", 4)))
	var grid_divisions := arrangement_grid
	if overrides.has("grid_divisions"):
		grid_divisions = maxi(1, int(options["grid_divisions"]))
	var grid_step := beat_period / float(grid_divisions)
	var slots_per_bar := maxi(1, int(round(MUSICAL_BAR_BEATS * float(grid_divisions))))
	var passes: Array[Dictionary]
	if variable_tempo:
		passes = _build_adaptive_passes(analysis, duration_sec, beats_per_pass)
	else:
		passes = Loader.build_passes(duration_sec, bpm, beat_zero_sec, beats_per_pass)
	if passes.is_empty():
		return _failure("Could not construct scan passes for this track.")
	var fastest := _build_adaptive_passes(analysis, duration_sec, 1.0) if variable_tempo else Loader.build_passes(duration_sec, bpm, beat_zero_sec, 1.0)
	var turns := PackedFloat64Array()
	for segment in fastest:
		turns.append(segment.end_sec)
	analysis.fast_turns = turns
	var seed_profile := _composition_profile()
	var drumless := _is_drumless(analysis)
	if timing_mode in ["onset_anchored", "soft"] or bool(timing.get("ambient_like", false)) or drumless:
		var mapping_override := timing_mode
		if drumless and timing_mode == "grid":
			mapping_override = "grid"
		return _generate_onset_chart(
			analysis,
			audio_path,
			overrides,
			options,
			diff,
			difficulty,
			speed,
			beats_per_pass,
			passes,
			seed_profile,
			mapping_override
		)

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

	# --- Musical bars on the local metric grid (independent of scan speed) -----
	var bar_sec := MUSICAL_BAR_BEATS * beat_period
	var bars: Array = []
	var prepared_bars: Array = musical_structure.get("bars", [])
	var bar_index := 0
	for prepared_bar_v: Variant in prepared_bars:
		var prepared_bar: Dictionary = prepared_bar_v
		var bar_start := float(prepared_bar.get("start_sec", 0.0))
		var bar_end := float(prepared_bar.get("end_sec", duration_sec))
		if bar_start >= duration_sec - 0.01 or bar_end <= bar_start + 0.01:
			continue
		var raw_slot_times: Variant = prepared_bar.get("slots", PackedFloat32Array())
		var slot_times: PackedFloat32Array = raw_slot_times
		var slot_count := mini(slots_per_bar, slot_times.size())
		if slot_count <= 0:
			continue
		var bar_energy := _average_energy(energy_curve, frame_rate, time_offset, bar_start, bar_end)
		var slots: Array = []
		for k in slot_count:
			slots.append(_make_slot(
				k,
				float(slot_times[k]),
				grid_divisions,
				flux_curve,
				band_curves,
				frame_rate,
				time_offset
			))
		bars.append({
			"bar_index": bar_index,
			"prepared_bar_index": int(prepared_bar.get("bar_index", bar_index)),
			"start_sec": bar_start,
			"end_sec": bar_end,
			"bpm": float(prepared_bar.get("bpm", bpm)),
			"beat_period": float(prepared_bar.get("beat_period", beat_period)),
			"timing_mode": String(prepared_bar.get("timing_mode", timing_mode)),
			"energy": bar_energy,
			"slots": slots,
			"level": LEVEL_QUIET,
			"norm_energy": 0.0,
			"phrase_index": bar_index / PHRASE_BARS,
			"phrase_pos": bar_index % PHRASE_BARS,
			"phrase_level": LEVEL_QUIET,
			"phrase_focus": "groove",
			"section_id": int(prepared_bar.get("section_id", 0)),
			"semantic_phrase_id": int(prepared_bar.get("phrase_id", 0)),
			"motif_id": int(prepared_bar.get("motif_id", -1)),
			"semantic_focus": "PULSE",
		})
		bar_index += 1
	if bars.is_empty():
		return _failure("No usable musical bars were constructed for this track.")
	_attach_skeleton_to_bars(bars, skeleton, section_plan, timing_mode)
	_sync_musical_bars(bars, prepared_bars, prepared)
	_augment_slot_selection(bars, seed_profile, int(options["seed"]), difficulty)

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
	var intro_min_sec := Settings.INTRO_SECONDS
	var intro_simple_until_sec := minf(0.45 if hot_intro else 0.75, beat_period)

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
	var phrase_semantic_focus_counts := {}
	var phrase_playable: Array = []
	var phrase_quiet_ordinal: Array[int] = []
	var quiet_phrase_counter := 0
	for phrase_index in phrase_count:
		var first_bar := phrase_index * PHRASE_BARS
		var last_bar := mini(first_bar + PHRASE_BARS, bars.size())
		var counts := [0, 0, 0]
		var playable_positions: Array[int] = []
		var semantic_counts: Dictionary = {}
		for bi in range(first_bar, last_bar):
			var phrase_bar: Dictionary = bars[bi]
			counts[int(phrase_bar["level"])] += 1
			var semantic_key := String(phrase_bar.get("semantic_focus", "PULSE"))
			semantic_counts[semantic_key] = int(semantic_counts.get(semantic_key, 0)) + 1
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
		var semantic_focus := _dominant_string_key(semantic_counts, "PULSE")
		if focus == "chords" and (int(options["max_chord_size"]) < 2 or intensity < 0.55):
			focus = "groove"
		if focus == "roll" and int(diff["roll_max"]) < ROLL_MIN_LENGTH:
			focus = "groove"
		if focus == "roll" and semantic_focus in ["AMBIENT", "PAD", "HARMONY"]:
			focus = "groove"
		if focus == "transfer" and semantic_focus in ["AMBIENT", "PAD"]:
			focus = "independent"
		phrase_focus_counts[focus] = int(phrase_focus_counts.get(focus, 0)) + 1
		phrase_semantic_focus_counts[semantic_focus] = int(phrase_semantic_focus_counts.get(semantic_focus, 0)) + 1
		for bi in range(first_bar, last_bar):
			var bar: Dictionary = bars[bi]
			bar["phrase_focus"] = focus
			bar["phrase_level"] = phrase_level
			bar["phrase_semantic_focus"] = semantic_focus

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
	var hold_tap_cap := 2 if difficulty == "low" else 3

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
	var motif_slot_memory: Dictionary = {}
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
		var bar_anchor_count := 0
		for slot_probe_v: Variant in slots:
			if bool((slot_probe_v as Dictionary).get("has_event", false)):
				bar_anchor_count += 1
		var bar_has_anchor := bar_anchor_count >= 4
		var bar_motif_id := int(bar.get("motif_id", -1))
		var memory_for_motif: Dictionary = motif_slot_memory.get(bar_motif_id, {})
		for k in slots.size():
			var memory_slot: Dictionary = slots[k]
			memory_slot["motif_memory_bonus"] = 0.11 if memory_for_motif.has(k) else 0.0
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
			var chord_level_ok := level >= LEVEL_GROOVE
			if chord_cap > 0 and chord_level_ok and max_chord_size >= 2 and intensity >= 0.55:
				var chord_slots := _choose_chord_slots(slots, chord_threshold, chord_cap, seed_profile)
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
					if (
						bool(seed_profile.get("user_seed", false))
						and screen_count == 0
						and pass_slots >= 8
					):
						var profile_index := int(seed_profile["index"])
						if profile_index == 0:
							# Melodic Arc sustains the melodic line for an extra beat.
							default_slots = mini(pass_slots, default_slots + grid_divisions)
							desired_slots = default_slots
						elif profile_index == 2:
							# Ensemble Weave extends phrase-ending sustains further.
							default_slots = mini(pass_slots, default_slots + grid_divisions * 2)
							desired_slots = default_slots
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
					var candidate_run := _find_roll_run(
						slots, passes, candidate_step, roll_max_len, roll_threshold, seed_profile,
						roll_input_mode == "hold_both", float(options.hold_min_screen_ratio)
					)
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
			if bar_has_anchor and not bool(slot.get("has_event", false)):
				continue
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
			var pa := _slot_sort_priority(slots[a] as Dictionary)
			var pb := _slot_sort_priority(slots[b] as Dictionary)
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
				if bar_has_anchor and not bool(slot.get("has_event", false)):
					continue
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
		if bar_motif_id >= 0 and not motif_slot_memory.has(bar_motif_id):
			var remembered_slots: Dictionary = {}
			for k_v: Variant in keys:
				var remembered_group: Dictionary = chosen[k_v]
				remembered_slots[int(k_v)] = "%s:%s" % [
					String(remembered_group["type"]),
					String(remembered_group.get("pattern", "")),
				]
			motif_slot_memory[bar_motif_id] = remembered_slots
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

	# --- Two-key musical grammar, motif memory and ergonomic lane choice -------
	for group_v: Variant in groups:
		var group: Dictionary = group_v
		var bar_i := clampi(int(group.get("bar_index", 0)), 0, bars.size() - 1)
		var bar: Dictionary = bars[bar_i]
		var slots: Array = bar["slots"]
		var slot: Dictionary = {}
		if not slots.is_empty():
			slot = slots[clampi(int(group.get("slot_k", 0)), 0, slots.size() - 1)]
		var semantic_focus := String(bar.get("phrase_semantic_focus", bar.get("semantic_focus", "PULSE")))
		var fallback_role := _default_role_for_focus(semantic_focus)
		if not slot.is_empty() and bool(slot.get("has_event", false)):
			group["role"] = String(slot.get("role", fallback_role))
			group["pitch"] = float(slot.get("pitch", -1.0))
			group["register"] = String(slot.get("register", "unknown"))
			group["focus"] = String(slot.get("focus", semantic_focus))
			group["skeleton_tier"] = int(slot.get("skeleton_tier", 9))
			group["mapping_reason"] = String(slot.get("mapping_reason", "musical_event"))
			group["timing_mode"] = String(slot.get("timing_mode", "grid"))
			group["quantization_error_sec"] = float(slot.get("quantization_error_sec", 0.0))
			group["source_event_index"] = int(slot.get("event_id", -1))
			group["sustain_score"] = clampf(float(slot.get("duration_sec", 0.0)) / 1.5, 0.0, 1.0)
			var slot_motif := int(slot.get("motif_id", -1))
			group["motif_id"] = slot_motif if slot_motif >= 0 else int(bar.get("motif_id", -1))
			if String(slot.get("timing_mode", "grid")) == "soft":
				group["time"] = float(slot.get("anchored_time", group["time"]))
		else:
			group["role"] = fallback_role
			group["pitch"] = -1.0
			group["register"] = "unknown"
			group["focus"] = semantic_focus
			group["skeleton_tier"] = 4
			group["mapping_reason"] = "pattern_support"
			group["timing_mode"] = String(bar.get("timing_mode", "grid"))
			group["quantization_error_sec"] = 0.0
			group["source_event_index"] = -1
			group["sustain_score"] = 0.0
			group["motif_id"] = int(bar.get("motif_id", -1))
		group["anchored"] = false
		group["floor"] = 0
		group["phrase_id"] = int(bar.get("semantic_phrase_id", 0))
	_shape_holds(groups, passes, options)
	var layers := Arrangement.weave(groups, skeleton, options, beat_period, duration_sec,
			grid_step if not variable_tempo else 0.0, beat_zero_sec)
	Arrangement.opening(groups, skeleton, options, duration_sec)
	var arrangement := PerformanceArranger.apply(groups, analysis, skeleton, options, beat_period)
	if arrangement.is_empty():
		arrangement = _arrange_sections(groups, musical_structure.get("sections", []), skeleton, options, beat_period)
	var notes: Array = _assign_lanes_musical(
		groups,
		options,
		seed_profile,
		int(options["seed"]),
		beat_period,
		true
	)

	if notes.is_empty():
		return _failure("No playable musical events.")
	notes.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var at := float(a["time_sec"])
		var bt := float(b["time_sec"])
		if is_equal_approx(at, bt):
			return int(a["lane"]) < int(b["lane"])
		return at < bt
	)
	var rhythm := _perform(notes, analysis, passes, options, beat_period, duration_sec, arrangement)
	var memory: Dictionary = rhythm.memory
	rhythm.erase("memory")
	passes = _display_passes(analysis, passes, options, overrides)
	beats_per_pass = options.beats_per_pass
	var transfers := _lock_crossings(notes, passes)
	var dual_hold_count := PerformanceMemory.dual_count(notes)
	for note_index in notes.size():
		notes[note_index]["id"] = "n%04d" % (note_index + 1)

	var roll_note_count := 0
	var roll_run_count := 0
	var current_roll_length := 0
	var max_roll_run_length := 0
	var previous_roll_time := -100.0
	hold_count = notes.filter(func(n: Dictionary) -> bool: return n.type == "hold").size()
	chord_count = _count_chords_in_notes(notes)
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
			"independent":
				independent_hold_count += 1
		if String(note.get("pattern", "")) != "roll":
			current_roll_length = 0
			previous_roll_time = -100.0

	var max_generated_chord := 2 if chord_count > 0 else 1
	var density_class := "calm" if intensity < 0.45 else ("standard" if intensity < 0.90 else "dense")
	var chart_focus := _focus_label(phrase_semantic_focus_counts)
	var chart_hash := _chart_hash(notes)
	var source_key := String(analysis.get("source_sha256", ""))
	if source_key.is_empty():
		source_key = audio_path
	var analysis_version := int(analysis.get("analysis_version", 1))
	var chart_id := _chart_id(
		source_key,
		analysis_version,
		difficulty,
		int(options["seed"]),
		speed,
		chart_focus,
		chart_hash
	)
	var generation_metadata := {
		"engine": ENGINE_NAME,
		"generator_version": GENERATOR_VERSION,
		"grammar_version": GRAMMAR_VERSION,
		"timing_version": TapTiming.VERSION,
		"analysis_timing_version": int(analysis.get("timing_version", 0)),
		"interpretation_version": int(intelligence.get("version", 0)),
		"analysis_version": analysis_version,
		"source_sha256": String(analysis.get("source_sha256", "")),
		"analyzer_backend": String(analysis.get("analyzer_backend", "native_gdscript")),
		"advanced_provider": String(analysis.get("advanced_provider", "")),
		"seed": int(options["seed"]),
		"seed_profile": String(seed_profile["name"]),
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
		"phrase_semantic_focus_counts": phrase_semantic_focus_counts,
		"chart_focus": chart_focus,
		"section_counts": {"quiet": section_counts[0], "groove": section_counts[1], "peak": section_counts[2]},
		"section_plan": section_plan.get("sections", []),
		"arrangement": arrangement,
		"groove_style": analysis.get("groove", {}).get("style", "free"),
		"groove_returns": analysis.get("groove", {}).get("returns", 0),
		"rhythm": rhythm,
		"performance_memory": memory,
		"layers": layers,
		"source_event_count": raw_events.size(),
		"selected_event_count": grid_onsets,
		"chord_count": chord_count,
		"hold_count": hold_count,
		"roll_note_count": roll_note_count,
		"roll_run_count": roll_run_count,
		"dual_hold_count": dual_hold_count,
		"transfer_pair_count": transfers,
		"max_roll_run_length": max_roll_run_length,
		"roll_input_mode": roll_input_mode,
		"roll_step_ms": float(roll_step_slots) * grid_step * 1000.0,
		"transfer_section_counts": transfer_section_counts.duplicate(true),
		"transfer_edge_count": transfer_edge_count,
		"independent_hold_count": independent_hold_count,
		"max_chord_size": max_generated_chord,
		"bpm_estimate": bpm,
		"source_format": String(analysis.get("format", "unknown")),
		"tempo_confidence": float(analysis.get("tempo_confidence", 0.0)),
		"timing_mode": String(intelligence.get("timing_mode", timing_mode)),
		"timing_confidence": float(timing.get("confidence", 0.0)),
		"timing_segments": (timing.get("segments", []) as Array).size(),
		"variable_tempo": variable_tempo,
		"variable_tempo_supported": variable_tempo,
		"grid_divisions": grid_divisions,
		"swing_ratio": float(timing.get("swing_ratio", 0.5)),
		"skeleton_summary": intelligence.get("skeleton_summary", {}),
		"motif_count": (intelligence.get("motifs", []) as Array).size(),
		"chart_hash": chart_hash,
		"chart_id": chart_id,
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
			"variable_tempo_supported": variable_tempo,
			"timing_mode": String(intelligence.get("timing_mode", timing_mode)),
			"timing_confidence": float(timing.get("confidence", 0.0)),
			"grid_divisions": grid_divisions,
			"swing_ratio": float(timing.get("swing_ratio", 0.5)),
			"passes": passes,
		},
		"generation": generation_metadata,
		"chart_id": chart_id,
		"chart_hash": chart_hash,
		"notes": notes,
	}
	return _validate_chart(raw_chart, analysis, difficulty, beat_period, overrides)


static func _validate_chart(raw_chart: Dictionary, analysis: Dictionary, difficulty: String, beat_period: float, overrides: Dictionary) -> Dictionary:
	var generation_metadata: Dictionary = raw_chart.generation
	var notes: Array = raw_chart.notes
	var duration_sec := float(raw_chart.duration_sec)
	generation_metadata.strain = Strain.measure(notes, analysis.musical_structure.sections, difficulty, beat_period, duration_sec)
	generation_metadata.composition_beats = COMPOSITION_BEATS[difficulty]
	var validation: Dictionary = Loader.validate(raw_chart)
	if not bool(validation["ok"]):
		return _failure("Generated chart failed validation: %s" % validation["error"])
	var chart: Dictionary = validation["chart"]
	var layout := Layout.new(overrides.get("scan_geometry", {}))
	generation_metadata.layout = layout.project(chart.notes, ScanTimeline.new(chart.scan.passes), difficulty,
		generation_metadata.options.roll_input_mode == "hold_both")
	generation_metadata.rating = Rating.measure(chart.notes, generation_metadata.strain, generation_metadata.layout.readability)
	chart["generation"] = generation_metadata
	var audit := Critic.inspect(chart, analysis, analysis.diagnostics)
	if not audit.ok:
		return _failure("Invalid generated chart: %s" % str(audit.error))
	generation_metadata.quality = audit
	return {
		"ok": true,
		"error": "",
		"chart": chart,
		"stats": chart["stats"],
	}


static func _generate_onset_chart(
	analysis: Dictionary,
	audio_path: String,
	overrides: Dictionary,
	options: Dictionary,
	diff: Dictionary,
	difficulty: String,
	speed: String,
	beats_per_pass: float,
	passes: Array[Dictionary],
	seed_profile: Dictionary,
	mode_override: String = ""
) -> Dictionary:
	var duration_sec := maxf(float(analysis.get("duration_sec", 0.0)), 0.1)
	var bpm := maxf(float(analysis.get("bpm", 120.0)), 1.0)
	var beat_zero_sec := float(analysis.get("beat_zero_sec", 0.0))
	var beat_period := 60.0 / bpm
	var timing: Dictionary = analysis.get("tempo_map", {})
	var intelligence: Dictionary = analysis.get("intelligence", {})
	var section_plan: Dictionary = analysis.get("section_plan", {})
	var raw_events: Array = analysis.get("events", [])
	var skeleton: Array = analysis.get("musical_skeleton", [])
	var musical_structure: Dictionary = analysis.get("musical_structure", {})
	# In a drumless phrase, a low opening attack can be the first pitched
	# note. Follow the identified part without mutating shared analysis.
	if _is_drumless(analysis):
		skeleton = skeleton.duplicate()
		for i in skeleton.size():
			var a: Dictionary = skeleton[i]
			if a.get("part") in ["MELODY", "HARMONY", "LEAD"] and a.role in ["KICK", "SNARE", "HI_HAT", "CYMBAL"]:
				skeleton[i] = a.merged({"role": a.part, "mapping_reason": "pitched_attack"}, true)
	var mapping_mode := mode_override
	if mapping_mode.is_empty():
		mapping_mode = String(timing.get("overall_mode", "onset_anchored"))
	if mapping_mode not in ["onset_anchored", "soft", "grid"]:
		mapping_mode = "onset_anchored"
	var sections_by_id: Dictionary = {}
	var section_energy_factor: Dictionary = {}
	for section_v: Variant in musical_structure.get("sections", []):
		var section: Dictionary = section_v
		var section_id := int(section.get("id", 0))
		sections_by_id[section_id] = section
		var relative_energy := clampf(float(section.get("relative_energy", 1.0)), 0.0, 1.8)
		section_energy_factor[section_id] = clampf(0.62 + 0.28 * relative_energy, 0.66, 1.08)
	var focus_by_phrase: Dictionary = {}
	for plan_v: Variant in section_plan.get("phrases", []):
		var plan: Dictionary = plan_v
		focus_by_phrase[int(plan.get("phrase_id", 0))] = plan
	var focus_counts: Dictionary = {}
	for plan_v: Variant in section_plan.get("phrases", []):
		var plan: Dictionary = plan_v
		var focus_key := String(plan.get("focus", "PULSE"))
		focus_counts[focus_key] = int(focus_counts.get(focus_key, 0)) + 1
	var chart_focus := _focus_label(focus_counts)

	var candidates: Array[Dictionary] = []
	var candidate_bars: Dictionary = {}
	for anchor_v: Variant in skeleton:
		var anchor: Dictionary = anchor_v
		var event_id := int(anchor.get("event_id", -1))
		var event: Dictionary = {}
		if event_id >= 0 and event_id < raw_events.size():
			event = raw_events[event_id]
		var role := String(anchor.get("role", event.get("role", "UNKNOWN")))
		var time_sec := float(anchor.get("grid_time_sec", anchor.get("time_sec", 0.0)))
		if time_sec < Settings.INTRO_SECONDS or time_sec > duration_sec - END_GUARD_SEC:
			continue
		var salience := float(anchor.get("salience", 0.0))
		if role == "UNKNOWN" and salience < 0.28:
			continue
		var phrase_id := int(anchor.get("phrase_id", 0))
		var plan: Dictionary = focus_by_phrase.get(phrase_id, {})
		var focus := String(plan.get("focus", "PULSE"))
		var focus_fit := float(anchor.get("focus_match", 0.0))
		var role_bias := float((seed_profile["role_bias"] as Dictionary).get(role, 0.0))
		var importance := (
			Arrangement.bias(anchor.get("layer", 2), anchor.get("priority", 0.0), difficulty)
			+ salience * 0.62
			+ focus_fit * 0.24
			+ role_bias * 0.36
			+ (0.05 if bool(anchor.get("accent", false)) else 0.0)
		)
		if int(seed_profile["motif_transform"]) == 1:
			importance += float(_stable_hash(int(options["seed"]), event_id * 31 + 7) % 101) * 0.00055
		else:
			importance += float(_stable_hash(int(options["seed"]), event_id * 17 + 3) % 101) * 0.00035
		candidates.append({
			"anchor": anchor,
			"event": event,
			"event_id": event_id,
			"time_sec": time_sec,
			"salience": salience,
			"role": role,
			"focus": focus,
			"focus_fit": focus_fit,
			"importance": importance,
			"duration_sec": float(anchor.get("duration_sec", event.get("duration_sec", 0.0))),
			"sustain": bool(anchor.get("sustain", false)),
			"pitch": float(anchor.get("pitch", event.get("pitch", -1.0))),
			"register": String(anchor.get("register", event.get("register", "unknown"))),
			"motif_id": int(anchor.get("motif_id", -1)),
			"tier": int(anchor.get("tier", 4)),
			"accent": bool(anchor.get("accent", false)),
			"mapping_reason": String(anchor.get("mapping_reason", "musical_event")),
			"timing_mode": String(anchor.get("timing_mode", "onset_anchored")),
			"quantization_error_sec": float(anchor.get("quantization_error_sec", 0.0)),
			"section_id": int(anchor.get("section_id", 0)),
			"bar_index": int(anchor.get("bar_index", -1)),
			"phrase_id": phrase_id,
			"source_event_index": event_id,
			"synthetic": false,
		})
		candidate_bars[int(anchor.get("bar_index", -1))] = true
	# Sparse/quiet bars with measurable sustained energy but no strong onset can
	# receive one harmonic anchor. This preserves meaningful breakdown holds
	# while keeping true silence empty.
	var energy_curve: PackedFloat32Array = analysis.get("energy_curve", PackedFloat32Array())
	var frame_rate := maxf(float(analysis.get("energy_frame_rate", 1.0)), 0.001)
	var time_offset := float(analysis.get("energy_time_offset_sec", 0.0))
	for prepared_bar_v: Variant in musical_structure.get("bars", []):
		if mapping_mode != "soft":
			break
		var prepared_bar: Dictionary = prepared_bar_v
		var prepared_bar_index := int(prepared_bar.get("bar_index", -1))
		if candidate_bars.has(prepared_bar_index):
			continue
		var bar_start := float(prepared_bar.get("start_sec", 0.0))
		var bar_end := float(prepared_bar.get("end_sec", duration_sec))
		var bar_energy := _average_energy(energy_curve, frame_rate, time_offset, bar_start, bar_end)
		if bar_energy < SILENCE_ENERGY:
			continue
		var section_id := int(prepared_bar.get("section_id", 0))
		var section: Dictionary = sections_by_id.get(section_id, {})
		var function := String(section.get("function", "groove"))
		if function not in ["intro", "outro", "quiet", "breakdown", "ambient", "transition"] and float(section.get("relative_energy", 1.0)) > 0.85:
			continue
		var phrase_id := int(prepared_bar.get("phrase_id", 0))
		var plan: Dictionary = focus_by_phrase.get(phrase_id, {})
		var focus := String(plan.get("focus", "AMBIENT"))
		var time_sec := maxf(bar_start, 0.35)
		if time_sec > duration_sec - END_GUARD_SEC:
			continue
		var salience := clampf(0.32 + bar_energy * 0.62, 0.24, 0.68)
		var role := "MUSICAL_PULSE"
		var role_bias := float((seed_profile["role_bias"] as Dictionary).get(role, 0.0))
		var importance := salience * 0.62 + 0.22 * 0.24 + role_bias * 0.22
		candidates.append({
			"anchor": {},
			"event": {},
			"event_id": -1 - prepared_bar_index,
			"time_sec": time_sec,
			"salience": salience,
			"role": role,
			"focus": focus,
			"focus_fit": 0.45,
			"importance": importance,
			"duration_sec": clampf((bar_end - bar_start) * 0.65, 0.5, 2.8),
			"sustain": true,
			"pitch": -1.0,
			"register": "unknown",
			"motif_id": int(prepared_bar.get("motif_id", -1)),
			"tier": 2 if salience >= 0.43 else 3,
			"accent": false,
			"mapping_reason": "harmonic_transition",
			"timing_mode": mapping_mode,
			"quantization_error_sec": 0.0,
			"section_id": section_id,
			"bar_index": prepared_bar_index,
			"phrase_id": phrase_id,
			"source_event_index": -1,
			"synthetic": true,
		})
	if candidates.is_empty():
		return _failure("No musical anchors were available for onset-anchored mapping.")

	var fraction_by_difficulty := {"low": 0.61, "high": 0.84, "extra": 1.0}
	var difficulty_fraction := float(fraction_by_difficulty.get(difficulty, 0.64))
	var density_scale := 0.92
	if chart_focus in ["AMBIENT", "HARMONY", "PAD"]:
		density_scale = 0.62
	elif chart_focus in ["BASS", "PULSE"]:
		density_scale = 0.78
	var density_cap := maxi(1, int(ceil(duration_sec * float(diff["max_groups_per_second"]) * density_scale)))
	# Select inside each section so quiet/breakdown passages keep musical
	# representation instead of being crowded out by a global loudness ranking.
	var by_section: Dictionary = {}
	for candidate in candidates:
		var sid := int(candidate["section_id"])
		if not by_section.has(sid):
			by_section[sid] = []
		(by_section[sid] as Array).append(candidate)
	var selected: Array[Dictionary] = []
	for sid_v: Variant in by_section.keys():
		var sid := int(sid_v)
		var bucket: Array = by_section[sid_v]
		bucket.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
			var ia := float(a["importance"])
			var ib := float(b["importance"])
			if is_equal_approx(ia, ib):
				if is_equal_approx(float(a["time_sec"]), float(b["time_sec"])):
					return int(a["event_id"]) < int(b["event_id"])
				return float(a["time_sec"]) < float(b["time_sec"])
			return ia > ib
		)
		var factor := float(section_energy_factor.get(sid, 1.0))
		var keep := maxi(1, int(ceil(float(bucket.size()) * difficulty_fraction * factor)))
		for index in mini(keep, bucket.size()):
			selected.append(bucket[index])
	if selected.size() > density_cap:
		selected.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
			return float(a["importance"]) < float(b["importance"])
		)
		var section_counts: Dictionary = {}
		for candidate in selected:
			var sid := int(candidate["section_id"])
			section_counts[sid] = int(section_counts.get(sid, 0)) + 1
		var kept: Array[Dictionary] = []
		var removed := 0
		for index in selected.size():
			var candidate: Dictionary = selected[index]
			var sid := int(candidate["section_id"])
			if selected.size() - removed > density_cap and int(section_counts[sid]) > 1:
				section_counts[sid] = int(section_counts[sid]) - 1
				removed += 1
				continue
			kept.append(candidate)
		selected = kept
	selected.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if is_equal_approx(float(a["time_sec"]), float(b["time_sec"])):
			return int(a["event_id"]) < int(b["event_id"])
		return float(a["time_sec"]) < float(b["time_sec"])
	)

	var min_global_gap_ms := float(options["min_global_gap_ms"])
	var spacing_floor := min_global_gap_ms / 1000.0
	if difficulty == "low":
		spacing_floor = maxf(spacing_floor, maxf(0.21, beat_period * 0.25))
	var groups: Array[Dictionary] = []
	var last_group_time := -100.0
	for candidate in selected:
		var time_sec := float(candidate["time_sec"])
		if time_sec - last_group_time < spacing_floor - 0.001:
			continue
		var role := String(candidate["role"])
		var anchor: Dictionary = candidate["anchor"]
		var event: Dictionary = candidate["event"]
		var event_duration := float(candidate["duration_sec"])
		var can_hold := (
			bool(candidate["sustain"])
			and event_duration >= maxf(0.50, beat_period * 0.55)
			and role not in ["KICK", "SNARE", "HI_HAT", "CYMBAL", "ENSEMBLE_ACCENT", "PERCUSSION_ACCENT"]
			and time_sec + 0.30 <= duration_sec - END_GUARD_SEC
		)
		var group_type := "hold" if can_hold else "tap"
		var hold_duration := 0.0
		if group_type == "hold":
			var hold_multiplier := 1.0
			match int(seed_profile["index"]):
				1:
					hold_multiplier = 0.82
				2:
					hold_multiplier = 1.15
			hold_duration = clampf(
				event_duration * 0.88 * hold_multiplier,
				0.34,
				minf(3.2, duration_sec - time_sec - END_GUARD_SEC)
			)
			if hold_duration < 0.30:
				group_type = "tap"
				hold_duration = 0.0
		var strong_band_count := (event.get("strong_bands", []) as Array).size()
		groups.append({
			"time": time_sec,
			"type": group_type,
			"duration": hold_duration,
			"strength": float(candidate["salience"]),
			"energy": float(event.get("energy", candidate["salience"])),
			"accent": bool(candidate["accent"]) or strong_band_count >= 4,
			"pattern": "",
			"role": role,
			"pitch": float(candidate["pitch"]),
			"register": String(candidate["register"]),
			"motif_id": int(candidate["motif_id"]),
			"slot_in_phrase": int(round(time_sec * 4.0)),
			"skeleton_tier": int(candidate["tier"]),
			"focus": String(candidate["focus"]),
			"mapping_reason": String(candidate["mapping_reason"]),
			"timing_mode": String(candidate["timing_mode"]),
			"quantization_error_sec": float(candidate["quantization_error_sec"]),
			"source_event_index": int(candidate["source_event_index"]),
			"bar_index": int(candidate.get("bar_index", -1)),
			"phrase_id": int(candidate.get("phrase_id", 0)),
			"sustain_score": float(clampf(event_duration / 1.5, 0.0, 1.0)),
			"anchored": mapping_mode == "onset_anchored",
			"importance": float(candidate["importance"]),
		})
		last_group_time = time_sec
	if groups.is_empty():
		return _failure("Onset-anchored mapping produced no playable musical groups.")

	# Rolls: mark fast repeated attacks on dense difficulties, bounded by the
	# difficulty budget and never placed over holds or accents.
	var roll_max_len := mini(int(diff["roll_max"]), 8)
	if roll_max_len >= ROLL_MIN_LENGTH:
		var roll_gap := minf(0.16, maxf(0.105, beat_period * 0.34))
		var roll_guard_sec := maxf(float(options.get("roll_guard_sec", 0.30)), 0.15)
		var candidate_runs: Array[Array] = []
		var current_run: Array[int] = []
		for index in groups.size():
			var group: Dictionary = groups[index]
			var role := String(group["role"])
			var eligible := (
				String(group["type"]) == "tap"
				and String(group["pattern"]).is_empty()
				and String(group["focus"]) != "AMBIENT"
				and role in ["KICK", "SNARE", "DRUM", "PERCUSSION_ACCENT", "RIFF", "MELODY", "ENSEMBLE_ACCENT"]
			)
			if not eligible:
				if not current_run.is_empty():
					candidate_runs.append(current_run.duplicate())
					current_run.clear()
				continue
			if not current_run.is_empty():
				var previous_time := float((groups[current_run[current_run.size() - 1]] as Dictionary)["time"])
				if float(group["time"]) - previous_time > roll_gap + 0.001:
					candidate_runs.append(current_run.duplicate())
					current_run.clear()
			current_run.append(index)
		if not current_run.is_empty():
			candidate_runs.append(current_run)
		var marked_spans: Array[Vector2] = []
		for run_v: Variant in candidate_runs:
			var run: Array = run_v
			if run.size() < ROLL_MIN_LENGTH:
				continue
			var chunk_start := 0
			while chunk_start + ROLL_MIN_LENGTH <= run.size():
				var chunk_len := mini(roll_max_len, run.size() - chunk_start)
				var chunk: Array[int] = []
				for offset in chunk_len:
					chunk.append(int(run[chunk_start + offset]))
				var run_start_time := float((groups[chunk[0]] as Dictionary)["time"])
				var run_end_time := float((groups[chunk[chunk.size() - 1]] as Dictionary)["time"])
				var guard_clear := _pass_index_for_time(passes, run_start_time) == _pass_index_for_time(passes, run_end_time)
				if guard_clear:
					for other_index in groups.size():
						if chunk.has(other_index):
							continue
						var other: Dictionary = groups[other_index]
						var other_start := float(other["time"])
						var other_end := other_start
						if String(other["type"]) == "hold":
							other_end += float(other["duration"])
						if (
							other_end > run_start_time - roll_guard_sec + 0.003
							and other_start < run_end_time + roll_guard_sec - 0.003
						):
							guard_clear = false
							break
				if guard_clear:
					for prior_span in marked_spans:
						if (
							run_start_time < prior_span.y + roll_guard_sec
							and run_end_time > prior_span.x - roll_guard_sec
						):
							guard_clear = false
							break
				if guard_clear:
					for run_i in chunk:
						(groups[run_i] as Dictionary)["pattern"] = "roll"
					marked_spans.append(Vector2(run_start_time, run_end_time))
				chunk_start += chunk_len

	# Chord accents: significant simultaneous-layer accents only, with cooldown
	# and a strict ratio cap.
	var max_chord_size := clampi(int(options["max_chord_size"]), 1, 2)
	if max_chord_size >= 2:
		var chord_budget := int(floor(float(groups.size()) * clampf(float(options["max_chord_ratio"]), 0.0, 0.4)))
		if difficulty == "low":
			chord_budget = mini(chord_budget, maxi(1, groups.size() / 10))
		var chord_candidates: Array[int] = []
		for index in groups.size():
			var group: Dictionary = groups[index]
			var role := String(group["role"])
			var eligible := (
				String(group["type"]) == "tap"
				and String(group["pattern"]).is_empty()
				and String(group["focus"]) not in ["AMBIENT", "PAD"]
				and (
					role in ["ENSEMBLE_ACCENT", "PERCUSSION_ACCENT"]
					or (bool(group["accent"]) and float(group["strength"]) >= 0.72)
				)
			)
			if eligible:
				chord_candidates.append(index)
		chord_candidates.sort_custom(func(a: int, b: int) -> bool:
			var sa := float((groups[a] as Dictionary)["strength"])
			var sb := float((groups[b] as Dictionary)["strength"])
			if is_equal_approx(sa, sb):
				return a < b
			return sa > sb
		)
		var chord_times: Array[float] = []
		var cooldown := maxf(beat_period * 0.75, 0.35)
		for index_v: Variant in chord_candidates:
			if chord_times.size() >= chord_budget:
				break
			var index := int(index_v)
			var time_sec := float((groups[index] as Dictionary)["time"])
			var too_close := false
			for selected_time in chord_times:
				if absf(time_sec - selected_time) < cooldown:
					too_close = true
					break
			if too_close:
				continue
			(groups[index] as Dictionary)["type"] = "chord"
			chord_times.append(time_sec)

	groups.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return float(a["time"]) < float(b["time"])
	)
	_shape_holds(groups, passes, options)
	var layers := Arrangement.weave(groups, skeleton, options, beat_period, duration_sec)
	Arrangement.opening(groups, skeleton, options, duration_sec)
	var arrangement := PerformanceArranger.apply(groups, analysis, skeleton, options, beat_period)
	if arrangement.is_empty():
		arrangement = _arrange_sections(groups, musical_structure.get("sections", []), skeleton, options, beat_period)
	var notes := _assign_lanes_musical(groups, options, seed_profile, int(options["seed"]), beat_period, true)
	if notes.is_empty():
		return _failure("Onset-anchored note assignment produced no playable notes.")
	notes.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var at := float(a["time_sec"])
		var bt := float(b["time_sec"])
		if is_equal_approx(at, bt):
			return int(a["lane"]) < int(b["lane"])
		return at < bt
	)
	var rhythm := _perform(notes, analysis, passes, options, beat_period, duration_sec, arrangement)
	var memory: Dictionary = rhythm.memory
	rhythm.erase("memory")
	passes = _display_passes(analysis, passes, options, overrides)
	beats_per_pass = options.beats_per_pass
	var transfers := _lock_crossings(notes, passes)
	var dual_hold_count := PerformanceMemory.dual_count(notes)
	for note_index in notes.size():
		notes[note_index]["id"] = "n%04d" % (note_index + 1)

	var type_counts := {"tap": 0, "hold": 0, "chord": 0, "roll": 0}
	for note_v: Variant in notes:
		var note: Dictionary = note_v
		if String(note["type"]) == "hold":
			type_counts["hold"] = int(type_counts["hold"]) + 1
		if String(note.get("pattern", "")) == "roll":
			type_counts["roll"] = int(type_counts["roll"]) + 1
	var chord_count := _count_chords_in_notes(notes)
	var hold_count := int(type_counts["hold"])
	var roll_count := int(type_counts["roll"])
	var roll_run_count := 0
	var max_roll_run_length := 0
	var current_roll_run := 0
	var previous_roll_time := -100.0
	var roll_chain_gap := maxf(beat_period * 0.55, 0.20)
	for note_v: Variant in notes:
		var note: Dictionary = note_v
		if String(note.get("pattern", "")) != "roll":
			current_roll_run = 0
			previous_roll_time = -100.0
			continue
		var roll_time := float(note["time_sec"])
		if current_roll_run == 0 or roll_time - previous_roll_time > roll_chain_gap:
			roll_run_count += 1
			current_roll_run = 1
		else:
			current_roll_run += 1
		max_roll_run_length = maxi(max_roll_run_length, current_roll_run)
		previous_roll_time = roll_time
	var chart_hash := _chart_hash(notes)
	var source_key := String(analysis.get("source_sha256", ""))
	if source_key.is_empty():
		source_key = audio_path
	var analysis_version := int(analysis.get("analysis_version", 1))
	var chart_id := _chart_id(
		source_key,
		analysis_version,
		difficulty,
		int(options["seed"]),
		speed,
		chart_focus,
		chart_hash
	)
	var generation_metadata := {
		"engine": ENGINE_NAME,
		"generator_version": GENERATOR_VERSION,
		"grammar_version": GRAMMAR_VERSION,
		"timing_version": TapTiming.VERSION,
		"analysis_timing_version": int(analysis.get("timing_version", 0)),
		"interpretation_version": int(intelligence.get("version", 0)),
		"analysis_version": analysis_version,
		"source_sha256": String(analysis.get("source_sha256", "")),
		"analyzer_backend": String(analysis.get("analyzer_backend", "native_gdscript")),
		"advanced_provider": String(analysis.get("advanced_provider", "")),
		"seed": int(options["seed"]),
		"seed_profile": String(seed_profile["name"]),
		"key_count": GameRules.LANE_COUNT,
		"difficulty": difficulty,
		"speed": speed,
		"beats_per_pass": beats_per_pass,
		"intensity": clampf(float(timing.get("confidence", 0.0)) * 0.5 + 0.25, 0.0, 1.0),
		"density_class": "sparse" if notes.size() < maxi(12, int(duration_sec * 0.8)) else "standard",
		"bar_count": (musical_structure.get("bars", []) as Array).size(),
		"phrase_count": (section_plan.get("phrases", []) as Array).size(),
		"phrase_focus_counts": focus_counts,
		"chart_focus": chart_focus,
		"timing_mode": mapping_mode,
		"timing_confidence": float(timing.get("confidence", 0.0)),
		"variable_tempo": bool(timing.get("variable_tempo", false)),
		"variable_tempo_supported": bool(timing.get("variable_tempo", false)),
		"timing_segments": (timing.get("segments", []) as Array).size(),
		"section_plan": section_plan.get("sections", []),
		"arrangement": arrangement,
		"groove_style": analysis.get("groove", {}).get("style", "free"),
		"groove_returns": analysis.get("groove", {}).get("returns", 0),
		"rhythm": rhythm,
		"performance_memory": memory,
		"layers": layers,
		"skeleton_summary": intelligence.get("skeleton_summary", {}),
		"analysis_bands": ["kick", "bass", "melody", "snare", "air"],
		"source_event_count": raw_events.size(),
		"selected_anchor_count": groups.size(),
		"chord_count": chord_count,
		"hold_count": hold_count,
		"roll_note_count": roll_count,
		"roll_run_count": roll_run_count,
		"dual_hold_count": dual_hold_count,
		"transfer_pair_count": transfers,
		"max_roll_run_length": max_roll_run_length,
		"max_chord_size": 2 if chord_count > 0 else 1,
		"bpm_estimate": bpm,
		"source_format": String(analysis.get("format", "unknown")),
		"tempo_confidence": float(analysis.get("tempo_confidence", 0.0)),
		"chart_hash": chart_hash,
		"chart_id": chart_id,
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
			"variable_tempo_supported": bool(timing.get("variable_tempo", false)),
			"timing_mode": mapping_mode,
			"timing_confidence": float(timing.get("confidence", 0.0)),
			"grid_divisions": int(timing.get("grid_divisions", 4)),
			"swing_ratio": float(timing.get("swing_ratio", 0.5)),
			"passes": passes,
		},
		"generation": generation_metadata,
		"chart_id": chart_id,
		"chart_hash": chart_hash,
		"notes": notes,
	}
	return _validate_chart(raw_chart, analysis, difficulty, beat_period, overrides)


static func _perform(notes: Array, analysis: Dictionary, passes: Array[Dictionary], options: Dictionary,
		beat_period: float, duration_sec: float, arrangement: Array) -> Dictionary:
	var rhythm := _refine_rhythm(notes, analysis.get("timing_attacks", analysis.get("attacks", [])), passes, options, beat_period, duration_sec)
	_sanitize_roll_patterns(
		notes,
		passes,
		beat_period,
		maxf(float(options.get("roll_guard_sec", 0.30)), 0.15)
	)
	_finish_holds(notes, beat_period, options)
	var simple: bool = options.difficulty == "low"
	if simple:
		rhythm.holds = HoldPhrasing.apply(notes, analysis, options, beat_period, arrangement)
	rhythm.memory = PerformanceMemory.apply(notes, analysis, options, beat_period)
	rhythm.hand_runs = HandRuns.apply(notes, options, beat_period, analysis)
	rhythm.figures = PhraseFigures.apply(notes, analysis, options, beat_period)
	if not simple:
		rhythm.holds = HoldPhrasing.apply(notes, analysis, options, beat_period, arrangement)
	if analysis.repair_enabled:
		rhythm.repair = Repair.apply(notes, analysis, options, beat_period, analysis.diagnostics)
	return rhythm


static func _display_passes(analysis: Dictionary, original: Array[Dictionary], options: Dictionary,
		overrides: Dictionary) -> Array[Dictionary]:
	var beats := float(overrides.get("beats_per_pass", Settings.speed_beats_per_pass(options.speed)))
	if is_equal_approx(beats, options.beats_per_pass):
		return original
	options.beats_per_pass = beats
	if beats <= 0.0:
		return []
	if analysis.tempo_map.get("variable_tempo", false):
		return _build_adaptive_passes(analysis, analysis.duration_sec, beats)
	return Loader.build_passes(analysis.duration_sec, analysis.bpm, analysis.beat_zero_sec, beats)


# Only a lock can turn the corner. Run on the actual display passes after
# all edits, including conversions of rolls and replay of phrase templates.
static func _lock_crossings(notes: Array, passes: Array) -> int:
	var pairs := 0
	var index := 0
	var prior: Dictionary = {}
	for note: Dictionary in notes:
		if note.type != "hold" or passes.is_empty():
			continue
		while index + 1 < passes.size() and note.time_sec >= passes[index].end_sec - 0.0005:
			index += 1
		var transfer: bool = note.pattern == "transfer"
		if note.time_sec + note.duration_sec > passes[index].end_sec + 0.000001:
			note.pattern = "lock"
		if transfer:
			if not prior.is_empty() and absf(prior.time_sec + prior.duration_sec - note.time_sec) < 0.002:
				prior.transfer_role = "out"
				note.transfer_role = "in"
				pairs += 1
				# If one side needs auto-end, keep the other side timed.
				if prior.pattern == "lock" or note.pattern == "lock":
					if prior.pattern == "transfer":
						prior.pattern = ""
					if note.pattern == "transfer":
						note.pattern = ""
				prior = {}
			else:
				prior = note
	return pairs


static func _shape_holds(notes: Array, passes: Array, options: Dictionary) -> void:
	for note: Dictionary in notes:
		if note.type != "hold" or note.get("pattern", "") == "transfer":
			continue
		var t := float(note.time)
		var pass_id := _pass_index_for_time(passes, t)
		var segment: Dictionary = passes[pass_id]
		var span := float(segment.end_sec) - float(segment.start_sec)
		var available := float(segment.end_sec) - t
		var duration := float(note.duration)
		if duration > available + 0.001:
			note.pattern = "lock"
			continue
		if int(options.hold_full_screen_percent) == 100:
			continue
		var limit := minf(duration, minf(available - 0.035, span * 0.95))
		var minimum := maxf(0.16, span * float(options.hold_min_screen_ratio))
		if limit < minimum:
			if duration > available - 0.035:
				note.pattern = "lock"
			else:
				note.type = "tap"
				note.pattern = ""
				note.duration = 0.0
			continue
		# Shorter tails on weak sustains, longer arcs on sustained accents.
		var weight := clampf(float(note.get("sustain_score", 0.6)) * 0.65 + float(note.get("strength", 0.6)) * 0.35, 0.0, 1.0)
		note.duration = lerpf(minimum, limit, weight)
		if note.get("pattern", "") == "independent" and limit >= span * 0.5 - 0.001:
			# Two beats stay readable at the slowest scan without moving the head.
			note.duration = maxf(note.duration, span * 0.5)


# Follow the analyzer's own section boundaries. A repeated section reuses its
# opening hand motif, with a different answer in its second half.
static func _arrange_sections(groups: Array, sections: Array, skeleton: Array, options: Dictionary, beat: float) -> Array:
	var plan := []
	if sections.is_empty() or not options.get("hand_phrases", false):
		return plan
	var last_peak := -1
	for i in sections.size():
		var part: Dictionary = sections[i]
		var kind := String(part.get("function", "groove"))
		if kind in ["ambient", "quiet", "breakdown", "intro", "outro"]:
			kind = "rest"
		elif kind == "peak" or (float(part.get("relative_energy", 1)) > 1.06 and float(part.get("relative_density", 1)) > 1.04):
			kind = "peak"
			last_peak = i
		elif kind == "transition":
			kind = "build"
		else:
			kind = "groove"
		var repeat := int(part.get("repeat_of", -1))
		plan.append({"start": part.start_sec, "end": part.end_sec, "kind": kind,
			"theme": repeat if repeat >= 0 else i, "returning": repeat >= 0})
	if last_peak > 0:
		plan[last_peak].kind = "final"
	for i in range(1, plan.size()):
		if plan[i].kind in ["peak", "final"] and plan[i - 1].kind == "groove":
			plan[i - 1].kind = "build"
	var answers: Array[Dictionary] = []
	var index := 0
	var anchor_index := 0
	for group: Dictionary in groups:
		var t := float(group.time)
		while index + 1 < plan.size() and t >= float(plan[index].end):
			index += 1
		var section: Dictionary = plan[index]
		var phase := (t - float(section.start)) / maxf(0.01, float(section.end) - float(section.start))
		group.section = index
		group.intensity_stage = section.kind
		group.theme = int(section.theme) + floori((t - float(section.start)) / (beat * 4.0))
		if section.returning and phase > 0.5:
			group.theme += 1
		if section.kind == "build" and phase < 0.5:
			group.intensity_stage = "groove"
		if section.kind == "rest":
			if group.type == "chord":
				group.type = "tap"
			continue
		if group.get("pattern", "") != "lock" or float(group.duration) < 0.80:
			continue
		# Recover real accents inside an otherwise empty long lock. Leave
		# both boundaries clear; the normal lane allocator enforces occupancy.
		var gap := maxf(0.26, float(options.min_same_lane_interval_ms) / 1000.0)
		var finish := t + float(group.duration)
		var next := t + gap
		var budget := 2 if options.difficulty == "extra" else 1
		while anchor_index < skeleton.size():
			var anchor: Dictionary = skeleton[anchor_index]
			var at := float(anchor.get("grid_time_sec", anchor.time_sec))
			if at >= finish - gap:
				break
			anchor_index += 1
			if at < next or not anchor.get("accent", false):
				continue
			var clear := true
			for other: Dictionary in groups:
				if other != group and float(other.time) >= t and float(other.time) <= finish:
					clear = false
					break
			if not clear:
				break
			var response := group.duplicate()
			response.merge({"time": at, "type": "tap", "pattern": "", "duration": 0.0,
				"role": anchor.role, "strength": anchor.salience, "source_event_index": anchor.event_id,
				"mapping_reason": "lock_response", "accent": true, "pitch": anchor.get("pitch", -1.0)}, true)
			answers.append(response)
			next = at + gap
			budget -= 1
			if budget == 0:
				break
	if not answers.is_empty():
		groups.append_array(answers)
		groups.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.time < b.time)
	return plan


static func _assign_lanes_musical(
	groups: Array,
	options: Dictionary,
	seed_profile: Dictionary,
	seed_value: int,
	beat_period: float,
	allow_rolls: bool
) -> Array:
	var notes: Array = []
	var min_same_lane_sec := float(options["min_same_lane_interval_ms"]) / 1000.0
	var max_same_run := maxi(1, int(options["max_consecutive_same_lane"]))
	var max_chord_size := clampi(int(options["max_chord_size"]), 1, 2)
	var last_lane_time: Array[float] = [-100.0, -100.0]
	var lane_busy_until: Array[float] = [-100.0, -100.0]
	var note_counts: Array[int] = [0, 0]
	var last_single_lane := -1
	var same_lane_streak := 0
	var last_pitch := -1.0
	var motif_lane_memory: Dictionary = {}
	var roll_lane_cursor := -1
	var last_roll_time := -100.0
	var last_chord_time := -1000.0
	var transfer_target_lane := -1
	var skip_next_transfer := false
	var chord_cooldown_sec := float(options["chord_cooldown_beats"]) * beat_period
	var motif_transform := int(seed_profile["motif_transform"])
	for group_index in groups.size():
		var group: Dictionary = groups[group_index]
		var time_sec := float(group["time"])
		var role := String(group.get("role", "UNKNOWN"))
		var pattern := String(group.get("pattern", ""))
		if time_sec < Settings.INTRO_SECONDS:
			if pattern == "transfer":
				skip_next_transfer = not skip_next_transfer
			continue
		var motif_id := int(group.get("motif_id", -1))
		var motif_key := ""
		if motif_id >= 0:
			var motif_slot := int(group.get("slot_k", int(round(time_sec * 4.0))))
			motif_key = "%d:%d:%s" % [
				motif_id,
				motif_slot,
				_role_lane_bucket(role),
			]

		if String(group["type"]) == "hold" and String(group.get("pattern", "")) == "transfer":
			if skip_next_transfer:
				skip_next_transfer = false
				continue
			var transfer_duration := float(group["duration"])
			if transfer_target_lane >= 0:
				var forced_lane := transfer_target_lane
				transfer_target_lane = -1
				if not _lane_free(forced_lane, time_sec, last_lane_time, lane_busy_until, min_same_lane_sec):
					continue
				notes.append(_make_explained_note(
					group, forced_lane, 0.75 if forced_lane == 0 else 0.25, "hold", seed_value, seed_profile
				))
				last_lane_time[forced_lane] = time_sec
				lane_busy_until[forced_lane] = time_sec + transfer_duration
				note_counts[forced_lane] += 1
				last_single_lane = forced_lane
				same_lane_streak = 1
				continue
			var affinity := _lane_affinity(group, last_pitch, last_single_lane, seed_profile)
			var first_lane := -1
			var first_score := -INF
			var valid_first: Array[int] = []
			for lane in 2:
				var other_lane := 1 - lane
				if (
					_lane_free(lane, time_sec, last_lane_time, lane_busy_until, min_same_lane_sec)
					and _lane_free(other_lane, time_sec + transfer_duration, last_lane_time, lane_busy_until, min_same_lane_sec)
				):
					valid_first.append(lane)
			if valid_first.is_empty():
				skip_next_transfer = true
				continue
			for lane in valid_first:
				var score := _lane_choice_score(
					lane, affinity, last_single_lane, note_counts, motif_key,
					motif_lane_memory, seed_profile, seed_value, group_index,
					same_lane_streak, max_same_run, valid_first
				)
				if score > first_score:
					first_score = score
					first_lane = lane
			if first_lane < 0:
				skip_next_transfer = true
				continue
			transfer_target_lane = 1 - first_lane
			notes.append(_make_explained_note(
				group, first_lane, 0.75 if first_lane == 0 else 0.25, "hold", seed_value, seed_profile
			))
			last_lane_time[first_lane] = time_sec
			lane_busy_until[first_lane] = time_sec + transfer_duration
			note_counts[first_lane] += 1
			last_single_lane = first_lane
			same_lane_streak = 1
			continue

		if allow_rolls and pattern == "roll":
			var roll_break := (
				roll_lane_cursor < 0
				or time_sec - last_roll_time > maxf(0.20, beat_period * 0.45)
			)
			var first_choice := roll_lane_cursor
			if roll_break:
				var affinity := _lane_affinity(group, last_pitch, last_single_lane, seed_profile)
				first_choice = 1 if affinity >= 0.0 else 0
				if last_single_lane >= 0 and first_choice == last_single_lane:
					first_choice = 1 - first_choice
			else:
				first_choice = 1 - roll_lane_cursor
			var roll_lane := -1
			for offset in 2:
				var probe := posmod(first_choice + offset, 2)
				if _lane_free(probe, time_sec, last_lane_time, lane_busy_until, min_same_lane_sec):
					roll_lane = probe
					break
			if roll_lane < 0:
				continue
			var roll_x := 0.15 if roll_lane == 0 else 0.85
			notes.append(_make_explained_note(
				group, roll_lane, roll_x, "tap", seed_value, seed_profile
			))
			last_lane_time[roll_lane] = time_sec
			note_counts[roll_lane] += 1
			last_single_lane = roll_lane
			same_lane_streak = 1
			roll_lane_cursor = roll_lane
			last_roll_time = time_sec
			continue

		if String(group["type"]) == "chord" and max_chord_size >= 2:
			var both_free := (
				_lane_free(0, time_sec, last_lane_time, lane_busy_until, min_same_lane_sec)
				and _lane_free(1, time_sec, last_lane_time, lane_busy_until, min_same_lane_sec)
				and time_sec - last_chord_time >= chord_cooldown_sec - 0.01
			)
			if both_free:
				notes.append(_make_explained_note(group, 0, 0.72, "tap", seed_value, seed_profile))
				notes.append(_make_explained_note(group, 1, 0.28, "tap", seed_value, seed_profile))
				last_lane_time[0] = time_sec
				last_lane_time[1] = time_sec
				note_counts[0] += 1
				note_counts[1] += 1
				last_single_lane = -1
				same_lane_streak = 0
				last_chord_time = time_sec
				if float(group.get("pitch", -1.0)) >= 0.0:
					last_pitch = float(group["pitch"])
				continue
			group["type"] = "tap"

		var valid_lanes: Array[int] = []
		for lane in 2:
			if _lane_free(lane, time_sec, last_lane_time, lane_busy_until, min_same_lane_sec):
				valid_lanes.append(lane)
		if valid_lanes.is_empty():
			continue
		var affinity := _lane_affinity(group, last_pitch, last_single_lane, seed_profile)
		var best_lane := -1
		var best_score := -INF
		for lane in valid_lanes:
			var score := _lane_choice_score(
				lane, affinity, last_single_lane, note_counts, motif_key,
				motif_lane_memory, seed_profile, seed_value, group_index,
				same_lane_streak, max_same_run, valid_lanes
			)
			if last_single_lane == lane and same_lane_streak + 1 > max_same_run:
				var other_lane := 1 - lane
				var other_busy := float(lane_busy_until[other_lane]) > time_sec + 0.001
				if not other_busy:
					score = -INF
			if score > best_score:
				best_score = score
				best_lane = lane
		if best_lane < 0:
			continue
		var note_type := "hold" if String(group["type"]) == "hold" else "tap"
		var x_offset := _x_offset_for_musical_group(group, best_lane)
		notes.append(_make_explained_note(
			group, best_lane, x_offset, note_type, seed_value, seed_profile
		))
		if not motif_key.is_empty() and not motif_lane_memory.has(motif_key):
			motif_lane_memory[motif_key] = best_lane
		last_lane_time[best_lane] = time_sec
		note_counts[best_lane] += 1
		if note_type == "hold":
			lane_busy_until[best_lane] = time_sec + float(group["duration"])
		if best_lane == last_single_lane:
			same_lane_streak += 1
		else:
			same_lane_streak = 1
		last_single_lane = best_lane
		var pitch := float(group.get("pitch", -1.0))
		if pitch >= 0.0:
			last_pitch = pitch
	return notes


static func _refine_rhythm(notes: Array, attacks: Array, passes: Array[Dictionary], options: Dictionary, beat: float, duration: float) -> Dictionary:
	var stats := {"matches": 0, "aligned": 0, "phrases": 0, "pairs": 0}
	if not options.get("hand_phrases", false):
		return stats
	options.max_consecutive_same_lane = 2
	options.min_same_lane_interval_ms = options.double_interval_ms
	stats.matches = TapTiming.match_peaks(notes, attacks, beat)
	if stats.matches > 0 and options.roll_input_mode == "hold_both" and int(options.max_chord_size) >= 2:
		stats.pairs = _pair_accents(notes, options, beat)
	stats.phrases = _shape_hand_phrases(notes, options, beat)
	stats.hands = HandPlanner.optimize(notes, options, beat)
	if stats.matches > 0:
		stats.merge(TapTiming.align(notes, passes, options, duration - END_GUARD_SEC), true)
	return stats


# A sustained hit spanning several bands can use both hands. Reuse the
# original duration and reserve recovery time before the next free-hand tap.
static func _pair_accents(notes: Array, options: Dictionary, beat: float) -> int:
	var gap := maxf(0.17, float(options.double_interval_ms) / 1000.0)
	var spacing := beat * float(options.chord_cooldown_beats)
	var cooldown := 0.0
	var busy := -100.0
	var last_chord := -100.0
	var pairs := 0
	var result := []
	for i in notes.size():
		var head: Dictionary = notes[i]
		var t := float(head.time_sec)
		var finish := t + float(head.duration_sec)
		var clear := t - busy >= gap and t >= cooldown and t - last_chord >= spacing
		busy = maxf(busy, finish)
		if i > 0 and absf(t - float(notes[i - 1].time_sec)) < 0.001:
			last_chord = t
		if head.pattern == "roll":
			cooldown = t + 8.0 * beat
		if not clear or head.type != "hold" or head.pattern != "" or not head.has("attack") \
				or head.get("intensity_stage", "") == "rest" or float(head.duration_sec) < 0.19 \
				or float(head.attack[1]) < 0.87 or int(head.attack[3]) < 4:
			result.append(head)
			continue
		for j in range(i + 1, notes.size()):
			var next: Dictionary = notes[j]
			if float(next.time_sec) - t > maxf(spacing, float(head.duration_sec) + gap):
				break
			if float(next.time_sec) - finish < gap or next.pattern in ["transfer", "roll"] \
					or (j + 1 < notes.size() and absf(float(notes[j + 1].time_sec) - float(next.time_sec)) < 0.001):
				clear = false
				break
		if not clear:
			result.append(head)
			continue
		for lane in 2:
			var hold := head.duplicate()
			hold.lane = lane
			hold.x_offset = 0.5
			result.append(hold)
		cooldown = finish + beat * (16.0 if options.difficulty == "extra" else 24.0)
		pairs += 1
	notes.assign(result)
	return pairs


# Relative to the opening hand. Every figure preserves both endpoints and
# the number of attacks per hand, so adjoining alternating runs still fit.
const HAND_FIGURES := ["0011", "001011", "011001", "01101001", "00110011"]


# The same instrument should stay on one hand within a phrase. Both
# orientations are legal. Missing or ambiguous evidence keeps the seed motif.
const SYNCOPATIONS := ["010011", "01011001", "00110101", "01100101", "01001101", "01010011", "00101011", "00101101"]


static func _voice_figure(notes: Array, start: int, size: int, minimum: float) -> String:
	var best := ""
	var best_score := 0.0
	for figure: String in HAND_FIGURES + SYNCOPATIONS:
		var length := figure.length()
		if length > size:
			continue
		var balance := 0.0
		var weight := 0.0
		var bass := 0
		var upper := 0
		var fits := true
		for j in length:
			var note: Dictionary = notes[start + j]
			if j > 0 and figure[j] == figure[j - 1] and float(note.time_sec) - float(notes[start + j - 1].time_sec) < minimum:
				fits = false
				break
			if not note.has("attack"):
				continue
			var low := int(note.attack[2]) < 2
			bass += int(low)
			upper += int(not low)
			var confidence := float(note.attack[1])
			weight += confidence
			balance += confidence if low == (figure[j] == "0") else -confidence
		if not fits or mini(bass, upper) < 2 or (bass + upper) * 3 < length * 2:
			continue
		var score := absf(balance) - (weight - absf(balance)) * 0.5
		if score > best_score and absf(balance) >= weight * 0.6:
			best_score = score
			best = figure
	return best


static func _shape_hand_phrases(notes: Array, options: Dictionary, beat_period: float) -> int:
	var voiced := 0
	var minimum := float(options.double_interval_ms) / 1000.0
	var intense: bool = options.difficulty == "extra"
	var free_after := Settings.INTRO_SECONDS
	var next_start := 0
	for i in notes.size():
		var head: Dictionary = notes[i]
		var start := float(head.time_sec)
		var stage := String(head.get("intensity_stage", "groove"))
		if head.type == "hold":
			free_after = maxf(free_after, start + float(head.duration_sec) + minimum)
		if i < next_start or start < free_after or stage == "rest":
			continue
		if i > 0 and (start - float(notes[i - 1].time_sec) < 0.002 or head.lane == notes[i - 1].lane):
			continue
		var size := 0
		while size < 8 and i + size < notes.size():
			var k := i + size
			var note: Dictionary = notes[k]
			if note.get("section", -1) != head.get("section", -1) or note.type != "tap" or note.get("pattern", "") != "":
				break
			if k + 1 < notes.size() and float(notes[k + 1].time_sec) - float(note.time_sec) < 0.002:
				break
			if size > 0 and (note.lane == notes[k - 1].lane or float(note.time_sec) - float(notes[k - 1].time_sec) > beat_period * 0.85):
				break
			size += 1
		if size < 4:
			continue
		var choice := int(head.get("theme", int(head.phrase_id) + int(head.motif_id))) + int(options.seed)
		if head.accent:
			choice += 1
		var count := HAND_FIGURES.size() if intense else 3
		if stage == "groove":
			count = mini(count, 3)
		elif stage == "final" and intense:
			choice = 3 + posmod(choice, 2)
		var voice := _voice_figure(notes, i, mini(size, 8 if intense else 6), minimum)
		for attempt in range(0 if voice.is_empty() else -1, count):
			var figure: String = voice if attempt == -1 else HAND_FIGURES[posmod(choice + attempt, count)]
			var length := figure.length()
			if length > size:
				continue
			var end := i + length
			if end < notes.size() and notes[end].lane == notes[end - 1].lane:
				continue
			var fits := true
			for j in range(1, length):
				if figure[j] == figure[j - 1] and float(notes[i + j].time_sec) - float(notes[i + j - 1].time_sec) < minimum:
					fits = false
					break
			if not fits:
				continue
			var first := int(head.lane)
			for j in length:
				var tap: Dictionary = notes[i + j]
				tap.lane = first ^ int(figure[j])
				var spread := 0.22 if j > 0 and figure[j] == figure[j - 1] else 0.68
				tap.x_offset = spread if tap.lane == 0 else 1.0 - spread
			# Leave a pickup between answers to switch the leading hand.
			var pickup := 1 if intense else 3
			if stage == "groove":
				pickup += 2
			elif stage in ["peak", "final"]:
				pickup = 0 if intense else 1
			next_start = end + pickup
			voiced += int(attempt == -1)
			break
	return voiced


static func _role_lane_bucket(role: String) -> String:
	if role in ["KICK", "BASS", "RIFF"]:
		return "low"
	if role in ["SNARE", "HI_HAT", "CYMBAL", "DRUM", "PERCUSSION_ACCENT"]:
		return "perc"
	if role in ["MELODY", "LEAD", "VOCAL"]:
		return "lead"
	if role in ["HARMONY", "PAD"]:
		return "harm"
	return "other"


static func _lane_affinity(
	group: Dictionary,
	last_pitch: float,
	last_single_lane: int,
	seed_profile: Dictionary
) -> float:
	var role := String(group.get("role", "UNKNOWN"))
	var pitch := float(group.get("pitch", -1.0))
	var register := String(group.get("register", "unknown"))
	var affinity := 0.0
	match role:
		"MELODY", "LEAD", "VOCAL":
			if pitch >= 0.0:
				affinity += clampf((pitch - 60.0) / 24.0, -1.0, 1.0) * 0.62
			if register == "high":
				affinity += 0.28
			elif register == "mid_high":
				affinity += 0.16
			elif register == "low":
				affinity -= 0.28
			if last_pitch >= 0.0 and pitch >= 0.0:
				affinity += clampf((pitch - last_pitch) / 7.0, -1.0, 1.0) * 0.22
		"KICK", "BASS":
			affinity -= 0.34
		"SNARE", "HI_HAT", "CYMBAL":
			affinity += 0.30
		"HARMONY", "PAD":
			affinity += 0.06
		"RIFF":
			affinity -= 0.16
		"ENSEMBLE_ACCENT", "PERCUSSION_ACCENT":
			affinity += 0.22 if last_single_lane == 0 else -0.22
		_:
			affinity = 0.0
	if int(seed_profile["motif_transform"]) == 1:
		affinity *= 0.65
	elif int(seed_profile["motif_transform"]) == 2:
		affinity *= 0.85
	return clampf(affinity, -1.0, 1.0)


static func _lane_choice_score(
	lane: int,
	affinity: float,
	last_single_lane: int,
	note_counts: Array,
	motif_key: String,
	motif_lane_memory: Dictionary,
	seed_profile: Dictionary,
	seed_value: int,
	group_index: int,
	same_lane_streak: int,
	max_same_run: int,
	valid_lanes: Array
) -> float:
	var score := 0.0
	score += affinity if lane == 1 else -affinity
	if last_single_lane >= 0:
		score += 0.30 if lane != last_single_lane else -0.08
	if not motif_key.is_empty() and motif_lane_memory.has(motif_key):
		score += 0.62 if int(motif_lane_memory[motif_key]) == lane else -0.30
	score += float(int(note_counts[1 - lane]) - int(note_counts[lane])) * 0.035
	score += float(seed_profile["lane_bias"]) * (1.0 if lane == 1 else -1.0)
	var motif_transform := int(seed_profile["motif_transform"])
	if motif_transform == 1:
		score += 0.10 if lane != last_single_lane else -0.06
	elif motif_transform == 2 and not motif_key.is_empty():
		score += 0.08
	score += float(_stable_hash(seed_value + group_index * 131, lane + 7) % 101) * 0.00035
	if last_single_lane == lane and same_lane_streak + 1 > max_same_run and valid_lanes.size() > 1:
		score = -INF
	return score


static func _x_offset_for_musical_group(group: Dictionary, lane: int) -> float:
	if String(group.get("type", "")) == "chord":
		return 0.72 if lane == 0 else 0.28
	var role := String(group.get("role", "UNKNOWN"))
	var pitch := float(group.get("pitch", -1.0))
	if role in ["MELODY", "LEAD", "VOCAL"] and pitch >= 0.0:
		var normalized := clampf((pitch - 36.0) / 48.0, 0.0, 1.0)
		return clampf(0.24 + 0.52 * normalized, 0.18, 0.82)
	if role in ["KICK", "BASS", "RIFF"]:
		return 0.62 if lane == 0 else 0.38
	if role in ["SNARE", "HI_HAT", "CYMBAL", "DRUM", "PERCUSSION_ACCENT"]:
		return 0.38 if lane == 0 else 0.62
	return 0.5


static func _make_explained_note(
	group: Dictionary,
	lane: int,
	x_offset: float,
	type: String,
	seed_value: int,
	seed_profile: Dictionary
) -> Dictionary:
	var duration := float(group.get("duration", 0.0)) if type == "hold" else 0.0
	return {
		"spectral_index": int(group.get("spectral_index", -1)),
		"layer": int(group.get("layer", 3)),
		"section": int(group.get("section", -1)),
		"intensity_stage": String(group.get("intensity_stage", "groove")),
		"theme": int(group.get("theme", int(group.get("phrase_id", 0)) + int(group.get("motif_id", 0)))),
		"time_sec": float(group["time"]),
		"lane": lane,
		"type": type,
		"duration_sec": duration,
		"x_offset": snappedf(x_offset, 0.001),
		"pattern": String(group.get("pattern", "")),
		"accent": bool(group.get("accent", false)),
		"strength": float(group.get("strength", 0.0)),
		"energy": float(group.get("energy", 0.0)),
		"sustain_score": float(group.get("sustain_score", 0.0)),
		"source_event_index": int(group.get("source_event_index", -1)),
		"mapping_reason": String(group.get("mapping_reason", "musical_event")),
		"role": String(group.get("role", "UNKNOWN")),
		"pitch": float(group.get("pitch", -1.0)),
		"register": String(group.get("register", "unknown")),
		"skeleton_tier": int(group.get("skeleton_tier", 9)),
		"focus": String(group.get("focus", "PULSE")),
		"motif_id": int(group.get("motif_id", -1)),
		"bar_index": int(group.get("bar_index", -1)),
		"phrase_id": int(group.get("phrase_id", -1)),
		"seed": seed_value,
		"seed_profile": String(seed_profile["name"]),
		"timing_mode": String(group.get("timing_mode", "grid")),
		"quantization_error_sec": float(group.get("quantization_error_sec", 0.0)),
		"anchored": bool(group.get("anchored", false)),
	}


static func _count_chords_in_notes(notes: Array) -> int:
	var count := 0
	var index := 0
	while index < notes.size():
		var time_sec := float((notes[index] as Dictionary)["time_sec"])
		var end := index + 1
		while end < notes.size() and absf(float((notes[end] as Dictionary)["time_sec"]) - time_sec) < 0.001:
			end += 1
		if end - index > 1:
			count += 1
		index = end
	return count


# The composer reserves a fast run as one interval. In two-hand mode its
# endpoints define two normal holds, scored independently, without hidden ticks.
static func _finish_holds(notes: Array, beat: float, options: Dictionary) -> int:
	if options.roll_input_mode != "hold_both":
		return 0
	var result := []
	var i := 0
	var count := 0
	while i < notes.size():
		var first: Dictionary = notes[i]
		i += 1
		if first.get("pattern", "") != "roll":
			result.append(first)
			continue
		var finish := float(first.time_sec)
		while i < notes.size() and notes[i].pattern == "roll" and float(notes[i].time_sec) - finish <= maxf(beat * 0.55, 0.20):
			finish = float(notes[i].time_sec)
			i += 1
		for lane in clampi(int(options.max_chord_size), 1, 2):
			var hold := first.duplicate()
			hold.merge({"lane": lane, "time_sec": first.time_sec, "duration_sec": finish - float(first.time_sec),
				"type": "hold", "pattern": "", "x_offset": 0.5}, true)
			result.append(hold)
		if int(options.max_chord_size) >= 2:
			count += 1
	notes.assign(result)
	return count


static func _sanitize_roll_patterns(
	notes: Array,
	passes: Array[Dictionary],
	beat_period: float,
	guard_sec: float
) -> void:
	var max_gap := maxf(beat_period * 0.55, 0.20)
	var index := 0
	while index < notes.size():
		var note: Dictionary = notes[index]
		if String(note.get("pattern", "")) != "roll":
			index += 1
			continue
		var start := index
		var previous_time := float(note["time_sec"])
		index += 1
		while index < notes.size():
			var next_note: Dictionary = notes[index]
			if String(next_note.get("pattern", "")) != "roll":
				break
			var next_time := float(next_note["time_sec"])
			if next_time - previous_time > max_gap:
				break
			previous_time = next_time
			index += 1
		var chain_len := index - start
		var valid := chain_len >= ROLL_MIN_LENGTH
		var first_time := float((notes[start] as Dictionary)["time_sec"])
		var last_time := float((notes[index - 1] as Dictionary)["time_sec"])
		if valid and _pass_index_for_time(passes, first_time) != _pass_index_for_time(passes, last_time):
			valid = false
		if valid:
			for offset in range(1, chain_len):
				if int((notes[start + offset] as Dictionary)["lane"]) == int((notes[start + offset - 1] as Dictionary)["lane"]):
					valid = false
					break
		if valid:
			for other_index in notes.size():
				if other_index >= start and other_index < index:
					continue
				var other: Dictionary = notes[other_index]
				if String(other.get("pattern", "")) == "roll":
					continue
				var other_start := float(other["time_sec"])
				var other_end := other_start + float(other.get("duration_sec", 0.0))
				if other_end > first_time - guard_sec + 0.003 and other_start < last_time + guard_sec - 0.003:
					valid = false
					break
		if not valid:
			for offset in range(start, index):
				(notes[offset] as Dictionary)["pattern"] = ""


static func _chart_hash(notes: Array) -> String:
	var payload: Array = []
	for note_v: Variant in notes:
		var note: Dictionary = note_v
		payload.append([
			int(round(float(note["time_sec"]) * 10000.0)),
			int(note["lane"]),
			String(note["type"]),
			int(round(float(note.get("duration_sec", 0.0)) * 10000.0)),
			String(note.get("pattern", "")),
		])
	return JSON.stringify(payload).sha256_text()


static func _chart_id(
	source_key: String,
	analysis_version: int,
	difficulty: String,
	seed_value: int,
	speed: String,
	chart_focus: String,
	chart_hash: String
) -> String:
	var canonical := "%s|analysis:%d|generator:%d|grammar:%d|%s|seed:%d|%s|focus:%s|hash:%s" % [
		source_key,
		analysis_version,
		GENERATOR_VERSION,
		GRAMMAR_VERSION,
		difficulty,
		seed_value,
		speed,
		chart_focus,
		chart_hash,
	]
	return canonical.sha256_text().substr(0, 24)


static func _focus_label(focus_counts: Dictionary) -> String:
	var ordered: Array[Dictionary] = []
	for key_v: Variant in focus_counts.keys():
		ordered.append({"name": String(key_v), "count": int(focus_counts[key_v])})
	ordered.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if int(a["count"]) == int(b["count"]):
			return String(a["name"]) < String(b["name"])
		return int(a["count"]) > int(b["count"])
	)
	if ordered.is_empty():
		return "AUTO"
	var first := String(ordered[0]["name"])
	if ordered.size() >= 2 and float(ordered[1]["count"]) >= float(ordered[0]["count"]) * 0.40:
		return "%s + %s" % [first, String(ordered[1]["name"])]
	return first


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
		"beat_index": int(k / grid_divisions),
		"metric_phase": k % grid_divisions,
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
	# Average energy alone cannot distinguish a short click from a sustained line.
	var lo := maxi(0, floori((t0 - time_offset) * frame_rate))
	var hi := mini(curve.size(), ceili((t1 - time_offset) * frame_rate))
	var sounding := 0
	var total := 0.0
	var floor_level := maxf(0.022, bar_energy * 0.28)
	for i in range(lo, hi):
		sounding += int(curve[i] >= floor_level)
		total += curve[i]
	if hi <= lo or sounding < (hi - lo) * 0.58:
		return 0.0
	return total / (hi - lo) / bar_energy


static func _choose_chord_slots(
	slots: Array,
	threshold: float,
	max_count: int,
	seed_profile: Dictionary = {}
) -> Array[int]:
	var beat_slots: Array[int] = [0, 4, 8, 12]
	var eligible: Array[int] = []
	var strengths := {}
	var bar_anchor_count := 0
	for slot_v: Variant in slots:
		if bool((slot_v as Dictionary).get("has_event", false)):
			bar_anchor_count += 1
	var bar_has_anchor := bar_anchor_count >= 4
	for k in beat_slots:
		if k >= slots.size():
			continue
		var slot: Dictionary = slots[k]
		var value := maxf(float(slot["full"]), float(slot["strength"]))
		if value >= threshold and (not bar_has_anchor or bool(slot.get("has_event", false))):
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
	# music supports it, so repeats read as a deliberate chord phrase. Seeds
	# choose among near-equal musical runs, keeping the same chord count.
	var runs: Array[Dictionary] = []
	var profile_index := int(seed_profile.get("index", 0))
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
			score += float(strengths[k]) * 0.55 + _slot_sort_priority(slots[k] as Dictionary) * 0.45
		if target == 1:
			var preferred_best := [0, 2, 1, 3] as Array
			var preferred_off := [1, 3, 0, 2] as Array
			var preferred_wide := [0, 3, 2, 1] as Array
			var order := preferred_best
			if profile_index == 1:
				order = preferred_off
			elif profile_index == 2:
				order = preferred_wide
			score += 0.075 - 0.018 * float(order.find(beat_start))
		else:
			for offset in target:
				if (beat_start + offset) % 2 == profile_index % 2:
					score += 0.025
		if run_ok:
			runs.append({"run": candidate, "score": score})
	if not runs.is_empty():
		runs.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
			if is_equal_approx(float(a["score"]), float(b["score"])):
				return int((a["run"] as Array)[0]) < int((b["run"] as Array)[0])
			return float(a["score"]) > float(b["score"])
		)
		var best_score := float((runs[0] as Dictionary)["score"])
		var tied: Array[Dictionary] = []
		for run_entry in runs:
			if float(run_entry["score"]) >= best_score - 0.20:
				tied.append(run_entry)
		var offset := int(seed_profile.get("chord_offset", 0))
		var chosen_run: Array = (tied[offset % tied.size()] as Dictionary)["run"]
		var best_run: Array[int] = []
		for k_v: Variant in chosen_run:
			best_run.append(int(k_v))
		return best_run
	eligible.sort_custom(func(a: int, b: int) -> bool:
		var pa := float(strengths[a]) * 0.55 + _slot_sort_priority(slots[a] as Dictionary) * 0.45
		var pb := float(strengths[b]) * 0.55 + _slot_sort_priority(slots[b] as Dictionary) * 0.45
		if is_equal_approx(pa, pb):
			return a < b
		return pa > pb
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
		var pa := _slot_sort_priority(slots[a] as Dictionary)
		var pb := _slot_sort_priority(slots[b] as Dictionary)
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
	threshold: float,
	seed_profile: Dictionary,
	paired: bool,
	min_ratio: float
) -> Array[int]:
	var best_run: Array[int] = []
	var valid_runs: Array[Dictionary] = []
	var n_slots := slots.size()
	if max_len < ROLL_MIN_LENGTH:
		return best_run
	var bar_anchor_count := 0
	for slot_v: Variant in slots:
		if bool((slot_v as Dictionary).get("has_event", false)):
			bar_anchor_count += 1
	var bar_has_anchor := bar_anchor_count >= 4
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
				if bar_has_anchor and not bool(slot.get("has_event", false)):
					weak_count += 2
				run.append(k)
				total_strength += strength
				total_priority += _slot_sort_priority(slot)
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
			if paired:
				var segment: Dictionary = passes[_pass_index_for_time(passes, first_time)]
				if last_time - first_time < (float(segment.end_sec) - float(segment.start_sec)) * min_ratio - 0.001:
					continue
			if not bool((slots[run[0]] as Dictionary)["on_beat" if paired else "on_eighth"]):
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
			valid_runs.append({"run": run, "score": score})
	if valid_runs.is_empty():
		return best_run
	valid_runs.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var la := (a["run"] as Array).size()
		var lb := (b["run"] as Array).size()
		if la != lb:
			return la > lb
		if is_equal_approx(float(a["score"]), float(b["score"])):
			return int((a["run"] as Array)[0]) < int((b["run"] as Array)[0])
		return float(a["score"]) > float(b["score"])
	)
	var best_length := (valid_runs[0]["run"] as Array).size()
	var best_score := float((valid_runs[0] as Dictionary)["score"])
	var tied: Array[Dictionary] = []
	for run_entry in valid_runs:
		if (run_entry["run"] as Array).size() == best_length and float(run_entry["score"]) >= best_score - 0.16:
			tied.append(run_entry)
	var choice_index := int(seed_profile.get("motif_transform", 0)) % tied.size()
	for k_v: Variant in ((tied[choice_index] as Dictionary)["run"] as Array):
		best_run.append(int(k_v))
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


static func _stable_hash(a: int, b: int) -> int:
	var x := (a & 0x7fffffff) ^ ((b * 0x9e3779b1) & 0x7fffffff)
	x = ((x ^ (x >> 16)) * 0x45d9f3b) & 0x7fffffff
	x = ((x ^ (x >> 16)) * 0x45d9f3b) & 0x7fffffff
	return (x ^ (x >> 16)) & 0x7fffffff


static func _composition_profile() -> Dictionary:
	return {
		"index": 0,
		"name": "melodic_arc",
		"user_seed": false,
		"role_bias": {
			"MELODY": 0.22,
			"LEAD": 0.22,
			"BASS": 0.12,
			"HARMONY": 0.12,
			"PAD": 0.10,
			"RIFF": 0.08,
			"KICK": 0.01,
			"SNARE": 0.01,
			"HI_HAT": -0.02,
			"CYMBAL": -0.02,
			"DRUM": 0.02,
			"PERCUSSION_ACCENT": 0.04,
			"ENSEMBLE_ACCENT": 0.06,
			"VOCAL": 0.06,
			"MUSICAL_PULSE": 0.0,
			"UNKNOWN": -0.10,
		},
		"chord_offset": 2,
		"hold_scale": 1.0,
		"motif_transform": 0,
		"lane_bias": 0.0,
	}


static func _build_adaptive_passes(
	prepared: Dictionary,
	duration_sec: float,
	beats_per_pass: float
) -> Array[Dictionary]:
	var passes: Array[Dictionary] = []
	var structure: Dictionary = prepared.get("musical_structure", {})
	var bars: Array = structure.get("bars", [])
	var beat_times: Array[float] = []
	var exact: PackedFloat64Array = prepared.get("tempo_map", {}).get("pulse_times", PackedFloat64Array())
	if not exact.is_empty():
		# The pulse tracker supplies actual beat boundaries inside the bar.
		# Averaging those intervals would turn accelerando into a stair step.
		for t in exact:
			if t >= 0.0 and t < duration_sec - 0.015:
				beat_times.append(t)
		bars = []
	for bar_v: Variant in bars:
		var bar: Dictionary = bar_v
		var bar_start := float(bar.get("start_sec", 0.0))
		var bar_period := float(bar.get("beat_period", 0.5))
		var beat_count := 1
		if bar_period > 0.0:
			beat_count = mini(4, maxi(1, int(floor((float(bar["end_sec"]) - bar_start) / bar_period + 0.01))))
		for beat_index in beat_count:
			var t := bar_start + float(beat_index) * bar_period
			if t >= 0.0 and t < duration_sec - 0.015:
				if beat_times.is_empty() or t > beat_times[beat_times.size() - 1] + 0.03:
					beat_times.append(t)
	beat_times.sort()
	var boundaries: Array[float] = [0.0]
	var step_beats := maxi(1, int(round(beats_per_pass)))
	if not beat_times.is_empty():
		var first_beat := beat_times[0]
		if first_beat > 0.025:
			boundaries.append(first_beat)
		var cursor_beat := 0
		while cursor_beat < beat_times.size():
			var t := beat_times[cursor_beat]
			if t > boundaries[boundaries.size() - 1] + 0.03:
				boundaries.append(t)
			cursor_beat += step_beats
	if duration_sec - boundaries[boundaries.size() - 1] > 0.02:
		boundaries.append(duration_sec)
	else:
		boundaries[boundaries.size() - 1] = duration_sec
	for index in range(1, boundaries.size()):
		var start_sec := boundaries[index - 1]
		var end_sec := boundaries[index]
		if end_sec - start_sec <= 0.015:
			continue
		passes.append({
			"start_sec": start_sec,
			"end_sec": end_sec,
			"kind": "pre_roll" if index == 1 and start_sec <= 0.001 and end_sec < 1.0 and bool(prepared.get("tempo_map", {}).get("variable_tempo", false)) else "scan",
		})
	if passes.is_empty():
		passes.append({"start_sec": 0.0, "end_sec": duration_sec, "kind": "scan"})
	return passes


static func _attach_skeleton_to_bars(
	bars: Array,
	skeleton: Array,
	section_plan: Dictionary,
	timing_mode: String
) -> void:
	var phrase_focus: Dictionary = {}
	for plan_v: Variant in section_plan.get("phrases", []):
		var plan: Dictionary = plan_v
		phrase_focus[int(plan.get("phrase_id", 0))] = String(plan.get("focus", "PULSE"))
	var bar_by_prepared: Dictionary = {}
	for bar_v: Variant in bars:
		var bar: Dictionary = bar_v
		bar_by_prepared[int(bar.get("prepared_bar_index", bar["bar_index"]))] = bar
		var focus := String(phrase_focus.get(int(bar.get("semantic_phrase_id", 0)), "PULSE"))
		bar["semantic_focus"] = focus
		for slot_v: Variant in (bar["slots"] as Array):
			var slot: Dictionary = slot_v
			slot["has_event"] = false
			slot["event_id"] = -1
			slot["anchor_id"] = -1
			slot["role"] = "UNKNOWN"
			slot["role_confidence"] = 0.0
			slot["salience"] = 0.0
			slot["skeleton_tier"] = 9
			slot["focus_fit"] = 0.0
			slot["focus"] = focus
			slot["sustain"] = false
			slot["duration_sec"] = 0.0
			slot["pitch"] = -1.0
			slot["pitch_class"] = -1
			slot["register"] = "unknown"
			slot["motif_id"] = int(bar.get("motif_id", -1))
			slot["anchored_time"] = float(slot["time"])
			slot["anchor_count"] = 0
			slot["multi_anchor"] = false
			slot["mapping_reason"] = ""
			slot["timing_mode"] = timing_mode
	for anchor_v: Variant in skeleton:
		var anchor: Dictionary = anchor_v
		var prepared_bar_index := int(anchor.get("bar_index", -1))
		if not bar_by_prepared.has(prepared_bar_index):
			continue
		var bar: Dictionary = bar_by_prepared[prepared_bar_index]
		var slots: Array = bar["slots"]
		if slots.is_empty():
			continue
		var target_time := float(anchor.get("time_sec", 0.0))
		var best_index := -1
		var best_delta := INF
		for k in slots.size():
			var delta := absf(float((slots[k] as Dictionary)["time"]) - target_time)
			if delta < best_delta:
				best_delta = delta
				best_index = k
		var step := 0.125
		if slots.size() >= 2:
			step = maxf(float((slots[1] as Dictionary)["time"]) - float((slots[0] as Dictionary)["time"]), 0.001)
		var tolerance := maxf(0.055, step * 0.64)
		if best_index < 0 or best_delta > tolerance:
			continue
		var slot: Dictionary = slots[best_index]
		slot["anchor_count"] = int(slot.get("anchor_count", 0)) + 1
		if int(slot["anchor_count"]) > 1:
			slot["multi_anchor"] = true
		var anchor_salience := float(anchor.get("salience", clampf(float(anchor.get("confidence", 0.3)), 0.0, 1.0)))
		if not bool(slot["has_event"]) or anchor_salience >= float(slot["salience"]):
			slot["has_event"] = true
			slot["event_id"] = int(anchor.get("event_id", -1))
			slot["anchor_id"] = int(anchor.get("anchor_id", -1))
			slot["role"] = String(anchor.get("role", "UNKNOWN"))
			slot["role_confidence"] = float(anchor.get("confidence", 0.0))
			slot["salience"] = anchor_salience
			slot["layer"] = anchor.get("layer", 2)
			slot["part_priority"] = anchor.get("priority", 0.0)
			slot["skeleton_tier"] = int(anchor.get("tier", 4))
			slot["focus_fit"] = float(anchor.get("focus_match", 0.0))
			slot["focus"] = String(phrase_focus.get(int(anchor.get("phrase_id", 0)), String(bar.get("semantic_focus", "PULSE"))))
			slot["sustain"] = bool(anchor.get("sustain", false))
			slot["duration_sec"] = float(anchor.get("duration_sec", 0.0))
			var anchor_pitch := float(anchor.get("pitch", -1.0))
			slot["pitch"] = anchor_pitch
			slot["pitch_class"] = posmod(int(round(anchor_pitch)), 12) if anchor_pitch >= 0.0 else -1
			slot["register"] = String(anchor.get("register", "unknown"))
			slot["motif_id"] = int(anchor.get("motif_id", -1))
			slot["mapping_reason"] = String(anchor.get("mapping_reason", ""))
			var anchor_mode := String(anchor.get("timing_mode", timing_mode))
			slot["timing_mode"] = anchor_mode
			slot["quantization_error_sec"] = float(anchor.get("quantization_error_sec", 0.0))
			slot["anchored_time"] = (
				float(anchor.get("grid_time_sec", target_time))
				if anchor_mode != "grid"
				else float(slot["time"])
			)


static func _sync_musical_bars(bars: Array, prepared_bars: Array, prepared: Dictionary) -> void:
	var prepared_by_index: Dictionary = {}
	for pb_v: Variant in prepared_bars:
		var pb: Dictionary = pb_v
		prepared_by_index[int(pb.get("bar_index", 0))] = pb
	var timing_mode := String(prepared.get("intelligence", {}).get("timing_mode", "grid"))
	var variable_tempo := bool(prepared.get("tempo_map", {}).get("variable_tempo", false))
	for bar_v: Variant in bars:
		var bar: Dictionary = bar_v
		var pb: Dictionary = prepared_by_index.get(int(bar.get("prepared_bar_index", bar["bar_index"])), {})
		if not pb.is_empty():
			bar["motif_id"] = int(pb.get("motif_id", -1))
			bar["section_id"] = int(pb.get("section_id", 0))
			bar["semantic_phrase_id"] = int(pb.get("phrase_id", 0))
		bar["timing_mode"] = timing_mode if not variable_tempo else String(bar.get("timing_mode", timing_mode))


static func _augment_slot_selection(
	bars: Array,
	seed_profile: Dictionary,
	seed_value: int,
	difficulty: String
) -> void:
	var role_bias: Dictionary = seed_profile["role_bias"]
	for bar_v: Variant in bars:
		var bar: Dictionary = bar_v
		for slot_v: Variant in (bar["slots"] as Array):
			var slot: Dictionary = slot_v
			var base := float(slot.get("priority", 0.0))
			if bool(slot.get("has_event", false)):
				var salience := float(slot.get("salience", 0.0))
				var focus_fit := float(slot.get("focus_fit", 0.0))
				var role := String(slot.get("role", "UNKNOWN"))
				var bias := float(role_bias.get(role, 0.0))
				base += Arrangement.bias(slot.get("layer", 2), slot.get("part_priority", 0.0), difficulty)
				base += salience * 0.16 + focus_fit * 0.16 + bias * 0.78
				if int(slot.get("skeleton_tier", 9)) <= 1:
					base += 0.045
				var beat_index := int(slot.get("beat_index", 0))
				var metric_phase := int(slot.get("metric_phase", 0))
				match int(seed_profile["index"]):
					0:
						# Melodic Arc follows the lead line and strong beats.
						if not bool(slot.get("on_eighth", false)):
							base -= 0.11
						if beat_index == 0:
							base += 0.075
						if role in ["MELODY", "LEAD", "BASS", "HARMONY"]:
							base += 0.085
					1:
						# Groove Pulse emphasizes kick on the beat and snare/hats
						# on the offbeat, producing a different rhythmic subset.
						if role == "KICK" and metric_phase == 0:
							base += 0.14
						elif role in ["SNARE", "HI_HAT", "CYMBAL", "PERCUSSION_ACCENT"] and metric_phase != 0:
							base += 0.16
						elif role == "BASS" and bool(slot.get("on_eighth", false)):
							base += 0.075
						if not bool(slot.get("on_eighth", false)):
							base -= 0.08
					2:
						# Ensemble Weave favors phrase accents and sustained layers,
						# then lets other instruments answer between them.
						if beat_index == 0 or beat_index == 2:
							base += 0.12
						if role in ["ENSEMBLE_ACCENT", "RIFF", "HARMONY", "PAD", "PERCUSSION_ACCENT"]:
							base += 0.125
						elif role in ["MELODY", "LEAD", "BASS"]:
							base += 0.03
				base += float(_stable_hash(
					seed_value + int(slot.get("k", 0)) * 37,
					int(slot.get("event_id", 0)) + 11
				) % 101) * 0.00095
			else:
				# Curve-only candidates remain available for coverage, but musical
				# anchors always win when both are legal.
				base *= 0.64
			slot["selection_priority"] = base


static func _slot_sort_priority(slot: Dictionary) -> float:
	var base := float(slot.get("selection_priority", slot.get("priority", 0.0)))
	return base + float(slot.get("motif_memory_bonus", 0.0))


static func _dominant_string_key(counts: Dictionary, fallback: String) -> String:
	var best_key := fallback
	var best_count := -1
	var keys: Array = counts.keys()
	keys.sort()
	for key_v: Variant in keys:
		var count := int(counts[key_v])
		if count > best_count:
			best_count = count
			best_key = String(key_v)
	return best_key


static func _default_role_for_focus(focus: String) -> String:
	match focus:
		"DRUMS":
			return "KICK"
		"BASS":
			return "BASS"
		"MELODY", "LEAD", "VOCALS":
			return "MELODY"
		"HARMONY", "AMBIENT":
			return "HARMONY"
		"RIFF":
			return "RIFF"
		"ENSEMBLE", "HYBRID":
			return "ENSEMBLE_ACCENT"
		"PULSE":
			return "MUSICAL_PULSE"
	return "UNKNOWN"


static func _is_drumless(analysis: Dictionary) -> bool:
	var intelligence: Dictionary = analysis.get("intelligence", {})
	var role_counts: Dictionary = intelligence.get("role_counts", {})
	var event_count := int(intelligence.get("event_count", (analysis.get("events", []) as Array).size()))
	if event_count < 16:
		return false
	var percussive_roles := [
		"KICK", "SNARE", "HI_HAT", "CYMBAL", "DRUM", "PERCUSSION_ACCENT", "ENSEMBLE_ACCENT",
	]
	var percussive_count := 0
	for role: String in percussive_roles:
		percussive_count += int(role_counts.get(role, 0))
	return float(percussive_count) / float(event_count) <= 0.08 and float(role_counts.get("MELODY", 0)) + float(role_counts.get("HARMONY", 0)) + float(role_counts.get("PAD", 0)) + float(role_counts.get("LEAD", 0)) >= float(event_count) * 0.55


static func _percentile(values: Array[float], ratio: float) -> float:
	if values.is_empty():
		return 0.0
	var sorted: Array = values.duplicate()
	sorted.sort()
	var index := clampi(int(round(float(sorted.size() - 1) * ratio)), 0, sorted.size() - 1)
	return float(sorted[index])


static func _failure(message: String) -> Dictionary:
	return {"ok": false, "error": message, "chart": {}, "stats": {}}
