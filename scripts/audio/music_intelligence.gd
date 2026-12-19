class_name MusicIntelligence
extends RefCounted

# V2 musical interpretation layer. Native audio analysis produces acoustic
# evidence (five bands, HPSS proxy, pitch/chroma, onsets); this module turns
# that evidence into the shared musical representation consumed by every
# difficulty and chart seed:
#   Musical Event Graph -> Adaptive Tempo Map -> Structure & Motifs ->
#   Adaptive Focus -> Section Mapping Plan -> Unified Musical Skeleton.
#
# Everything here is deterministic and purely local.

const VERSION := 4
const BeatTracker = preload("res://scripts/audio/beat_tracker.gd")
const ENGINE_NAME := "musical_intelligence_v2"
const GRID_DIVISIONS_STRAIGHT := 4
const GRID_DIVISIONS_TRIPLET := 3
const GRID_DIVISIONS_TRIPLET_FINE := 6
const MIN_SECTION_BARS := 3
const MAX_SECTIONS := 8
const PHRASE_BARS := 4

const ROLES := [
	"KICK", "SNARE", "HI_HAT", "CYMBAL", "DRUM", "PERCUSSION_ACCENT",
	"BASS", "MELODY", "LEAD", "VOCAL", "HARMONY", "PAD", "RIFF",
	"ENSEMBLE_ACCENT", "MUSICAL_PULSE", "DYNAMIC_TRANSITION", "UNKNOWN",
]
const FOCUS_STATES := [
	"DRUMS", "BASS", "MELODY", "LEAD", "VOCALS", "HARMONY", "RIFF",
	"ENSEMBLE", "PULSE", "AMBIENT", "HYBRID",
]
const FOCUS_ROLE_SETS := {
	"DRUMS": ["KICK", "SNARE", "HI_HAT", "CYMBAL", "DRUM", "PERCUSSION_ACCENT", "ENSEMBLE_ACCENT"],
	"BASS": ["BASS"],
	"MELODY": ["MELODY", "LEAD"],
	"LEAD": ["LEAD", "MELODY"],
	"VOCALS": ["VOCAL"],
	"HARMONY": ["HARMONY", "PAD"],
	"RIFF": ["RIFF", "BASS", "HARMONY"],
	"ENSEMBLE": ["ENSEMBLE_ACCENT"],
	"PULSE": ["MUSICAL_PULSE"],
	"AMBIENT": ["PAD", "HARMONY", "MELODY"],
	"HYBRID": ["KICK", "SNARE", "BASS", "MELODY", "LEAD", "HARMONY", "RIFF"],
}
const FOCUS_PATTERN_FAMILY := {
	"DRUMS": "groove",
	"BASS": "sustain",
	"MELODY": "melodic",
	"LEAD": "melodic",
	"VOCALS": "vocal",
	"HARMONY": "harmonic",
	"RIFF": "riff",
	"ENSEMBLE": "accent",
	"PULSE": "pulse",
	"AMBIENT": "ambient",
	"HYBRID": "hybrid",
}


static func prepare(analysis: Dictionary) -> Dictionary:
	if not bool(analysis.get("ok", false)):
		return analysis
	var existing: Variant = analysis.get("intelligence", null)
	if (
		typeof(existing) == TYPE_DICTIONARY
		and int((existing as Dictionary).get("version", 0)) == VERSION
		and (analysis.get("events", []) as Array).size() >= 0
		and (analysis as Dictionary).has("musical_skeleton")
	):
		return analysis

	var prepared := analysis.duplicate()
	var raw_events: Array = analysis.get("events", [])
	var events: Array[Dictionary] = []
	for raw_v: Variant in raw_events:
		if typeof(raw_v) == TYPE_DICTIONARY:
			events.append((raw_v as Dictionary).duplicate(true))
	var duration_sec := maxf(float(analysis.get("duration_sec", 0.0)), 0.1)
	var global_bpm := clampf(float(analysis.get("bpm", 120.0)), 40.0, 240.0)
	var beat_zero_sec := float(analysis.get("beat_zero_sec", 0.0))
	# Compare like with like. Only a waveform-refined clock is already
	# referenced to attack edges. The coarse BPM uses trailing flux frames.
	var pulse_events := events
	if not analysis.get("pulse_fit", {}).get("applied", false):
		pulse_events = []
		for event in events:
			var pulse := event.duplicate()
			pulse.time_sec = event.get("frame_time_sec", event.time_sec)
			pulse_events.append(pulse)

	# 1) Adaptive tempo map and grid choice (straight 16ths, triplet/swing grid,
	# soft snapping or onset anchoring).
	var timing := _build_tempo_map(
		analysis,
		pulse_events,
		duration_sec,
		global_bpm,
		beat_zero_sec
	)
	var model := BeatTracker.infer(events, duration_sec, global_bpm)
	BeatTracker.apply(timing, model, duration_sec)
	prepared.bpm = timing.bpm
	prepared.beat_zero_sec = timing.beat_zero_sec
	_apply_timing_to_events(events, timing)
	timing["restored_onsets"] = BeatTracker.quantize(events)

	# 2) Bar scaffold. Steady tracks preserve the exact global beat_zero grid,
	# while variable/rubato tracks use local segment periods.
	var bars := _build_bars(timing, duration_sec)
	BeatTracker.describe(timing, bars)
	_assign_events_to_bars(events, bars)

	# 3) Role classification, then structure and phrases. Classifying roles first
	# lets section fingerprints and focus planning consume musical semantics
	# rather than bandwidth alone.
	for event in events:
		_classify_event_role(event, analysis)
	var structure := _analyze_structure(analysis, events, bars, timing)
	var phrases: Array[Dictionary] = structure["phrases"]
	for event in events:
		_assign_event_structure(event, structure, phrases)

	# 4) Motif discovery over rhythm + role-layer + chroma fingerprints.
	var motifs := _detect_motifs(events, bars, structure)
	_apply_motif_roles(events, motifs)

	# 5) Section mapping plan with adaptive musical focus.
	var focus_plan := _plan_focus(events, bars, structure, phrases, timing)

	# 6) Unified skeleton shared by every difficulty and seed.
	var skeleton := _build_skeleton(events, bars, structure, phrases, focus_plan, motifs)

	# 7) Event links and repeatability annotations.
	_annotate_event_links(events, skeleton)

	var skeleton_summary := _skeleton_summary(skeleton)
	prepared["events"] = events
	prepared["tempo_map"] = timing
	prepared["musical_structure"] = structure
	prepared["section_plan"] = focus_plan
	prepared["musical_skeleton"] = skeleton
	prepared["intelligence"] = {
		"version": VERSION,
		"engine": ENGINE_NAME,
		"timing_mode": String(timing.get("overall_mode", "grid")),
		"grid_divisions": int(timing.get("grid_divisions", 4)),
		"timing_confidence": float(timing.get("confidence", 0.0)),
		"swing_ratio": float(timing.get("swing_ratio", 0.5)),
		"variable_tempo": bool(timing.get("variable_tempo", false)),
		"sections": structure["sections"],
		"phrases": phrases,
		"motifs": motifs,
		"focus_plan": focus_plan["phrases"],
		"section_plans": focus_plan["sections"],
		"skeleton_summary": skeleton_summary,
		"event_count": events.size(),
		"role_counts": _event_role_counts(events),
	}
	return prepared


# ---------------------------------------------------------------------------
# Timing intelligence
# ---------------------------------------------------------------------------

static func _build_tempo_map(
	analysis: Dictionary,
	events: Array[Dictionary],
	duration_sec: float,
	global_bpm: float,
	beat_zero_sec: float
) -> Dictionary:
	var grid_divisions := _choose_grid_divisions(events, global_bpm, beat_zero_sec)
	var global_align := _grid_alignment(events, global_bpm, beat_zero_sec, grid_divisions)
	var beat_events := _event_weights(events)
	var percussive_weight := 0.0
	var harmonic_weight := 0.0
	var total_weight := 0.0
	var sustained_weight := 0.0
	for i in beat_events.size():
		var event: Dictionary = events[i]
		var weight := float(beat_events[i])
		total_weight += weight
		var percussive := clampf(float(event.get("percussive_ratio", 0.0)), 0.0, 1.0)
		percussive_weight += weight * percussive
		harmonic_weight += weight * (1.0 - percussive)
		var duration := float(event.get("duration_sec", 0.05))
		sustained_weight += weight * clampf((duration - 0.35) / 1.2, 0.0, 1.0)
	var percussive_share := percussive_weight / maxf(total_weight, 1e-6)
	var sustained_share := sustained_weight / maxf(total_weight, 1e-6)
	var event_rate := float(events.size()) / maxf(duration_sec, 1.0)

	# Ambient / texture mode: very sparse, mostly harmonic, sustained material.
	var ambient_like := (
		event_rate < 0.75
		and percussive_share < 0.32
		and sustained_share > 0.30
	)

	var local_windows: Array[Dictionary] = []
	var variable_tempo := false
	var local_bpm_min := global_bpm
	var local_bpm_max := global_bpm
	var local_mean_confidence := 0.0
	var local_bpm_spread := 0.0
	var global_is_strong := (
		float(global_align["alignment_score"]) >= 0.92
		and float(global_align["within_40ms_ratio"]) >= 0.84
		and float(global_align["mean_error_sec"]) <= 0.028
	)
	if events.size() >= 10 and duration_sec >= 8.0 and not ambient_like and not global_is_strong:
		local_windows = _estimate_local_tempo_windows(
			events,
			duration_sec,
			global_bpm,
			beat_zero_sec,
			grid_divisions
		)
		if local_windows.size() >= 2:
			var min_bpm := INF
			var max_bpm := 0.0
			var mean_conf := 0.0
			for window in local_windows:
				min_bpm = minf(min_bpm, float(window["bpm"]))
				max_bpm = maxf(max_bpm, float(window["bpm"]))
				mean_conf += float(window["confidence"])
			mean_conf /= float(local_windows.size())
			var spread := (max_bpm - min_bpm) / maxf(global_bpm, 1.0)
			local_bpm_min = min_bpm
			local_bpm_max = max_bpm
			local_mean_confidence = mean_conf
			local_bpm_spread = spread
			var improvement := mean_conf - float(global_align["alignment_score"])
			# Only switch to local segments when the evidence for tempo change or
			# timing drift is clear. This prevents arbitrary local wobble on
			# steady recordings and keeps steady charts exactly on the global grid.
			if (
				not global_is_strong
				and mean_conf >= 0.60
				and (
					(spread >= 0.06 and improvement >= 0.0)
					or (float(global_align["mean_error_sec"]) > 0.040 and spread >= 0.04 and improvement >= 0.03)
				)
			):
				variable_tempo = true

	var raw_segments: Array[Dictionary] = []
	if variable_tempo:
		raw_segments = _merge_local_windows(local_windows, duration_sec)
	else:
		var global_confidence := clampf(
			0.45 * float(analysis.get("tempo_confidence", 0.0))
			+ 0.55 * float(global_align["alignment_score"]),
			0.0,
			1.0
		)
		var mode := "grid"
		if ambient_like:
			mode = "onset_anchored"
		elif (
			float(global_align["within_40ms_ratio"]) < 0.32
			or float(global_align["mean_error_sec"]) > 0.070
			or global_confidence < 0.30
		):
			mode = "onset_anchored"
		elif (
			float(global_align["within_40ms_ratio"]) < 0.58
			or float(global_align["mean_error_sec"]) > 0.036
			or global_confidence < 0.55
		):
			mode = "soft"
		raw_segments = [{
			"start_sec": 0.0,
			"end_sec": duration_sec,
			"bpm": global_bpm,
			"beat_zero_sec": beat_zero_sec,
			"phase_sec": fposmod(beat_zero_sec, 60.0 / global_bpm),
			"confidence": global_confidence,
			"alignment_score": float(global_align["alignment_score"]),
			"mean_error_sec": float(global_align["mean_error_sec"]),
			"within_40ms_ratio": float(global_align["within_40ms_ratio"]),
			"mode": mode,
			"grid_divisions": grid_divisions,
			"segment_index": 0,
		}]
	if variable_tempo:
		for index in raw_segments.size():
			var segment: Dictionary = raw_segments[index]
			var seg_align := _grid_alignment_in_range(
				events,
				float(segment["bpm"]),
				float(segment["beat_zero_sec"]),
				grid_divisions,
				float(segment["start_sec"]),
				float(segment["end_sec"])
			)
			var ratio := float(seg_align["within_40ms_ratio"])
			var mean_error := float(seg_align["mean_error_sec"])
			var blended_confidence := clampf(
				float(segment["confidence"]) * 0.55 + float(seg_align["alignment_score"]) * 0.45,
				0.0,
				1.0
			)
			var mode := "grid"
			if ratio < 0.40 or mean_error > 0.060 or blended_confidence < 0.45:
				mode = "onset_anchored"
			elif ratio < 0.86 or mean_error > 0.022 or blended_confidence < 0.78:
				mode = "soft"
			segment["alignment_score"] = float(seg_align["alignment_score"])
			segment["mean_error_sec"] = mean_error
			segment["within_40ms_ratio"] = ratio
			segment["mode"] = mode
			segment["grid_divisions"] = grid_divisions
			segment["confidence"] = blended_confidence
			segment["segment_index"] = index
			raw_segments[index] = segment

	var overall_confidence := 0.0
	var total_duration := 0.0
	var mode_counts := {"grid": 0.0, "soft": 0.0, "onset_anchored": 0.0}
	for segment in raw_segments:
		var seg_duration := maxf(float(segment["end_sec"]) - float(segment["start_sec"]), 0.0)
		overall_confidence += float(segment["confidence"]) * seg_duration
		total_duration += seg_duration
		var key := String(segment["mode"])
		mode_counts[key] = float(mode_counts.get(key, 0.0)) + seg_duration
	overall_confidence /= maxf(total_duration, 1e-6)
	var overall_mode := "grid"
	if ambient_like or float(mode_counts["onset_anchored"]) > total_duration * 0.45:
		overall_mode = "onset_anchored"
	elif float(mode_counts["soft"]) + float(mode_counts["onset_anchored"]) > total_duration * 0.35:
		overall_mode = "soft"
	var swing_ratio := 0.5
	if grid_divisions == GRID_DIVISIONS_TRIPLET:
		swing_ratio = 2.0 / 3.0
	var grid_kind := "straight_16"
	if grid_divisions == GRID_DIVISIONS_TRIPLET:
		grid_kind = "triplet_or_swing"
	elif grid_divisions == GRID_DIVISIONS_TRIPLET_FINE:
		grid_kind = "triplet_fine"
	return {
		"bpm": global_bpm,
		"beat_zero_sec": beat_zero_sec,
		"segments": raw_segments,
		"variable_tempo": variable_tempo,
		"grid_divisions": grid_divisions,
		"grid_kind": grid_kind,
		"swing_ratio": swing_ratio,
		"confidence": overall_confidence,
		"overall_mode": overall_mode,
		"ambient_like": ambient_like,
		"percussive_share": percussive_share,
		"sustained_share": sustained_share,
		"event_rate": event_rate,
		"global_alignment": global_align,
		"local_bpm_min": local_bpm_min,
		"local_bpm_max": local_bpm_max,
		"local_mean_confidence": local_mean_confidence,
		"local_bpm_spread": local_bpm_spread,
	}


static func _choose_grid_divisions(
	events: Array[Dictionary],
	bpm: float,
	beat_zero_sec: float
) -> int:
	if events.size() < 6:
		return GRID_DIVISIONS_STRAIGHT
	var straight := _grid_alignment(events, bpm, beat_zero_sec, GRID_DIVISIONS_STRAIGHT)
	var triplet := _grid_alignment(events, bpm, beat_zero_sec, GRID_DIVISIONS_TRIPLET)
	var fine := _grid_alignment(events, bpm, beat_zero_sec, GRID_DIVISIONS_TRIPLET_FINE)
	var beat_period := 60.0 / maxf(bpm, 1.0)
	var triplet_mass := 0.0
	var total_mass := 0.0
	for event in events:
		var weight := _event_emphasis(event)
		var phase := fposmod(
			(float(event.get("time_sec", 0.0)) - beat_zero_sec) / beat_period,
			1.0
		)
		total_mass += weight
		# A pure ternary subdivision has attacks at 1/3 and 2/3 of the beat,
		# clearly away from the straight 16th positions (0, 1/4, 1/2, 3/4).
		if absf(phase - 1.0 / 3.0) <= 0.075 or absf(phase - 2.0 / 3.0) <= 0.075:
			triplet_mass += weight
	var ternary_share := triplet_mass / maxf(total_mass, 1e-6)
	var error_straight := float(straight["mean_error_sec"])
	var error_triplet := float(triplet["mean_error_sec"])
	var error_fine := float(fine["mean_error_sec"])
	# Prefer the musically coarsest grid. A denser grid always lowers residuals,
	# so it must also explain a meaningful ternary share of the attacks.
	if ternary_share < 0.10 or error_triplet > error_straight * 0.90:
		return GRID_DIVISIONS_STRAIGHT
	if error_fine < error_triplet * 0.62 and error_triplet > 0.018 and ternary_share >= 0.28:
		return GRID_DIVISIONS_TRIPLET_FINE
	if error_triplet < error_straight * 0.82 and error_straight >= 0.004:
		return GRID_DIVISIONS_TRIPLET
	return GRID_DIVISIONS_STRAIGHT


static func _grid_alignment(
	events: Array[Dictionary],
	bpm: float,
	beat_zero_sec: float,
	slots_per_beat: int
) -> Dictionary:
	return _grid_alignment_in_range(events, bpm, beat_zero_sec, slots_per_beat, 0.0, INF)


static func _grid_alignment_in_range(
	events: Array[Dictionary],
	bpm: float,
	beat_zero_sec: float,
	slots_per_beat: int,
	start_sec: float,
	end_sec: float
) -> Dictionary:
	if events.is_empty() or bpm <= 0.0 or slots_per_beat <= 0:
		return {
			"mean_error_sec": 1.0,
			"within_40ms_ratio": 0.0,
			"alignment_score": 0.0,
			"weight": 0.0,
		}
	var step_sec := 60.0 / bpm / float(slots_per_beat)
	var weight_sum := 0.0
	var error_sum := 0.0
	var within_40 := 0.0
	var within_70 := 0.0
	for event in events:
		var time_sec := float(event.get("time_sec", 0.0))
		if time_sec < start_sec or time_sec > end_sec:
			continue
		var weight := _event_emphasis(event)
		var position := (time_sec - beat_zero_sec) / step_sec
		var error := absf(position - round(position)) * step_sec
		error_sum += error * weight
		weight_sum += weight
		if error <= 0.040:
			within_40 += weight
		if error <= 0.070:
			within_70 += weight
	if weight_sum <= 1e-6:
		return {
			"mean_error_sec": 1.0,
			"within_40ms_ratio": 0.0,
			"alignment_score": 0.0,
			"weight": 0.0,
		}
	var mean_error := error_sum / weight_sum
	var ratio40 := within_40 / weight_sum
	var ratio70 := within_70 / weight_sum
	var alignment_score := clampf(
		ratio40 * 0.62 + ratio70 * 0.18 + clampf(1.0 - mean_error / 0.085, 0.0, 1.0) * 0.20,
		0.0,
		1.0
	)
	return {
		"mean_error_sec": mean_error,
		"within_40ms_ratio": ratio40,
		"within_70ms_ratio": ratio70,
		"alignment_score": alignment_score,
		"weight": weight_sum,
	}


static func _event_weights(events: Array[Dictionary]) -> Array[float]:
	var weights: Array[float] = []
	for event in events:
		weights.append(_event_emphasis(event))
	return weights


static func _event_emphasis(event: Dictionary) -> float:
	var onset := clampf(float(event.get("onset_strength", event.get("strength", 0.0))), 0.0, 1.5)
	var energy := clampf(float(event.get("energy", 0.0)), 0.0, 1.5)
	return clampf(0.25 + onset * 0.55 + energy * 0.30, 0.1, 1.2)


static func _estimate_local_tempo_windows(
	events: Array[Dictionary],
	duration_sec: float,
	global_bpm: float,
	beat_zero_sec: float,
	slots_per_beat: int
) -> Array[Dictionary]:
	var beat_period := 60.0 / global_bpm
	# Keep local windows short enough to follow real accelerando/ritardando
	# curves, but long enough (>= 4 s) to contain several beats.
	var window_sec := clampf(duration_sec / 8.0, 4.0, 16.0)
	if duration_sec <= 8.0:
		window_sec = maxf(2.5, duration_sec * 0.75)
	var hop_sec := window_sec * 0.75
	# Use a beat/8th-note grid for local tempo estimation. A dense 16th grid
	# covers almost every attack within ±40 ms and aliases moderate tempo
	# changes; two slots per beat resolves the actual pulse unambiguously.
	var local_slots := GRID_DIVISIONS_TRIPLET if slots_per_beat == GRID_DIVISIONS_TRIPLET else 2
	var windows: Array[Dictionary] = []
	var start_sec := 0.0
	while start_sec < duration_sec - 1.0:
		var end_sec := minf(duration_sec, start_sec + window_sec)
		if end_sec - start_sec < 2.5:
			break
		var local_events: Array[Dictionary] = []
		for event in events:
			var t := float(event.get("time_sec", 0.0))
			if t >= start_sec - 0.05 and t <= end_sec + 0.05:
				local_events.append(event)
		if local_events.size() < 4:
			windows.append({
				"start_sec": start_sec,
				"end_sec": end_sec,
				"bpm": global_bpm,
				"phase_sec": fposmod(beat_zero_sec, beat_period),
				"beat_zero_sec": beat_zero_sec,
				"confidence": 0.0,
			})
			start_sec += hop_sec
			continue
		var estimate := _best_local_tempo(
			local_events,
			global_bpm,
			beat_zero_sec,
			local_slots,
			start_sec,
			end_sec
		)
		windows.append({
			"start_sec": start_sec,
			"end_sec": end_sec,
			"bpm": float(estimate["bpm"]),
			"phase_sec": float(estimate["phase_sec"]),
			"beat_zero_sec": float(estimate["beat_zero_sec"]),
			"confidence": float(estimate["confidence"]),
		})
		start_sec += hop_sec

	# Median-smooth adjacent BPM estimates to suppress single-window octave or
	# transient jumps while keeping genuine accelerando/ritardando curves.
	if windows.size() >= 3:
		var smoothed: Array[Dictionary] = []
		for index in windows.size():
			var window: Dictionary = windows[index]
			var values: Array[float] = [float(window["bpm"])]
			if index > 0:
				values.append(float((windows[index - 1] as Dictionary)["bpm"]))
			if index + 1 < windows.size():
				values.append(float((windows[index + 1] as Dictionary)["bpm"]))
			values.sort()
			var median_index := values.size() / 2
			var smoothed_bpm := float(values[median_index])
			if values.size() % 2 == 0:
				smoothed_bpm = 0.5 * (float(values[median_index - 1]) + float(values[median_index]))
			var copy := window.duplicate(true)
			copy["bpm"] = smoothed_bpm
			smoothed.append(copy)
		windows = smoothed
	return windows


static func _best_local_tempo(
	events: Array[Dictionary],
	global_bpm: float,
	global_beat_zero_sec: float,
	slots_per_beat: int,
	start_sec: float,
	end_sec: float
) -> Dictionary:
	var global_local_align := _grid_alignment_in_range(
		events,
		global_bpm,
		global_beat_zero_sec,
		slots_per_beat,
		start_sec - 0.1,
		end_sec + 0.1
	)
	var from_bpm := maxf(60.0, global_bpm * 0.55)
	var to_bpm := minf(185.0, global_bpm * 1.28)
	if float(global_local_align["alignment_score"]) >= 0.88:
		from_bpm = maxf(45.0, global_bpm * 0.72)
		to_bpm = minf(210.0, global_bpm * 1.32)
	var best_bpm := global_bpm
	var best_phase := fposmod(global_beat_zero_sec, 60.0 / global_bpm)
	var best_score := -INF
	var trial := from_bpm
	while trial <= to_bpm + 0.0001:
		var phase_result := _beat_phase_for_bpm(events, trial)
		var beat_zero := float(phase_result["phase_sec"])
		var align := _grid_alignment_in_range(
			events,
			trial,
			beat_zero,
			slots_per_beat,
			start_sec - 0.1,
			end_sec + 0.1
		)
		# Mild prior keeps local estimates in the same metrical family as the
		# global estimate unless the attacks clearly support a tempo change.
		var deviation := absf(trial - global_bpm) / maxf(global_bpm, 1.0)
		var prior := 1.0 - 0.18 * clampf(deviation, 0.0, 1.0)
		var ioi_score := _ioi_period_score(events, trial)
		var score := (
			float(align["alignment_score"]) * 0.42
			+ ioi_score * 0.48
			+ float(phase_result["coherence"]) * 0.10
		) * prior
		if score > best_score:
			best_score = score
			best_bpm = trial
			best_phase = float(phase_result["phase_sec"])
		trial += 0.5

	var refined := best_bpm
	var refined_score := best_score
	trial = maxf(from_bpm, best_bpm - 0.6)
	var refined_to := minf(to_bpm, best_bpm + 0.6)
	while trial <= refined_to + 0.0001:
		var phase_result := _beat_phase_for_bpm(events, trial)
		var beat_zero := float(phase_result["phase_sec"])
		var align := _grid_alignment_in_range(
			events,
			trial,
			beat_zero,
			slots_per_beat,
			start_sec - 0.1,
			end_sec + 0.1
		)
		var deviation := absf(trial - global_bpm) / maxf(global_bpm, 1.0)
		var prior := 1.0 - 0.18 * clampf(deviation, 0.0, 1.0)
		var ioi_score := _ioi_period_score(events, trial)
		var score := (
			float(align["alignment_score"]) * 0.42
			+ ioi_score * 0.48
			+ float(phase_result["coherence"]) * 0.10
		) * prior
		if score > refined_score:
			refined_score = score
			refined = trial
		trial += 0.05
	var final_phase := _beat_phase_for_bpm(events, refined)
	var final_align := _grid_alignment_in_range(
		events,
		refined,
		float(final_phase["phase_sec"]),
		slots_per_beat,
		start_sec - 0.1,
		end_sec + 0.1
	)
	var final_ioi := _ioi_period_score(events, refined)
	return {
		"bpm": refined,
		"phase_sec": float(final_phase["phase_sec"]),
		"beat_zero_sec": float(final_phase["phase_sec"]),
		"confidence": clampf(
			float(final_align["alignment_score"]) * 0.62 + final_ioi * 0.38,
			0.0,
			1.0
		),
	}


static func _ioi_period_score(events: Array[Dictionary], bpm: float) -> float:
	if events.size() < 3 or bpm <= 0.0:
		return 0.0
	var period := 60.0 / bpm
	var total_weight := 0.0
	var score := 0.0
	for i in events.size():
		var first: Dictionary = events[i]
		var first_time := float(first.get("time_sec", 0.0))
		var first_weight := _event_emphasis(first)
		for offset in range(1, mini(4, events.size() - i)):
			var second: Dictionary = events[i + offset]
			var delta := float(second.get("time_sec", 0.0)) - first_time
			if delta <= 0.05 or delta > period * 4.5:
				continue
			var weight := first_weight * _event_emphasis(second) / (1.0 + 0.35 * float(offset - 1))
			total_weight += weight
			# Allow onsets on half-beats to lock the beat period without forcing
			# every note to be a beat.
			var ratio := delta / period
			var multiple := maxf(0.5, round(ratio * 2.0) / 2.0)
			var error := absf(delta - multiple * period) / (period * 0.12)
			var closeness := clampf(1.0 - error, 0.0, 1.0)
			score += weight * closeness / (0.72 + 0.16 * multiple)
	return clampf(score / maxf(total_weight, 1e-6), 0.0, 1.0)


static func _beat_phase_for_bpm(events: Array[Dictionary], bpm: float) -> Dictionary:
	var period := 60.0 / bpm
	var sum_cos := 0.0
	var sum_sin := 0.0
	for event in events:
		var weight := _event_emphasis(event)
		var angle := TAU * fposmod(float(event.get("time_sec", 0.0)), period) / period
		sum_cos += weight * cos(angle)
		sum_sin += weight * sin(angle)
	var magnitude := sqrt(sum_cos * sum_cos + sum_sin * sum_sin)
	var coherence := magnitude / maxf(_sum_event_weights(events), 1e-6)
	var angle_mean := atan2(sum_sin, sum_cos)
	var phase_sec := fposmod(angle_mean / TAU * period, period)
	return {
		"phase_sec": phase_sec,
		"coherence": clampf(coherence, 0.0, 1.0),
	}


static func _sum_event_weights(events: Array[Dictionary]) -> float:
	var total := 0.0
	for event in events:
		total += _event_emphasis(event)
	return total


static func _merge_local_windows(
	windows: Array[Dictionary],
	duration_sec: float
) -> Array[Dictionary]:
	var segments: Array[Dictionary] = []
	if windows.is_empty():
		return segments
	var centers: Array[float] = []
	for window in windows:
		centers.append((float(window["start_sec"]) + float(window["end_sec"])) * 0.5)
	var boundary_start := 0.0
	for index in windows.size():
		var window: Dictionary = windows[index]
		var boundary_end := duration_sec
		if index + 1 < windows.size():
			boundary_end = (centers[index] + centers[index + 1]) * 0.5
		if boundary_end - boundary_start < 0.8:
			continue
		var bpm := float(window["bpm"])
		var period := 60.0 / bpm
		var phase := fposmod(float(window["phase_sec"]), period)
		var beat_zero := float(window["start_sec"]) + fposmod(phase - float(window["start_sec"]), period)
		segments.append({
			"start_sec": boundary_start,
			"end_sec": boundary_end,
			"bpm": bpm,
			"beat_zero_sec": beat_zero,
			"phase_sec": phase,
			"confidence": float(window["confidence"]),
		})
		boundary_start = boundary_end
	if segments.is_empty():
		var first := windows[0]
		segments.append({
			"start_sec": 0.0,
			"end_sec": duration_sec,
			"bpm": float(first["bpm"]),
			"beat_zero_sec": float(first["beat_zero_sec"]),
			"phase_sec": float(first["phase_sec"]),
			"confidence": float(first["confidence"]),
		})
	else:
		(segments[segments.size() - 1] as Dictionary)["end_sec"] = duration_sec
	return segments


static func _segment_for_time(timing: Dictionary, time_sec: float) -> Dictionary:
	var segments: Array = timing.get("segments", [])
	var lo := 0
	var hi := segments.size() - 1
	while lo < hi:
		var mid := (lo + hi) / 2
		if time_sec < float(segments[mid].end_sec) - 0.0001:
			hi = mid
		else:
			lo = mid + 1
	return segments[lo] if not segments.is_empty() else {}


static func _apply_timing_to_events(events: Array[Dictionary], timing: Dictionary) -> void:
	var default_divisions := int(timing.get("grid_divisions", 4))
	for event in events:
		var time_sec := float(event.get("time_sec", 0.0))
		var segment := _segment_for_time(timing, time_sec)
		if segment.is_empty():
			event["timing_mode"] = "onset_anchored"
			event["grid_position_sec"] = time_sec
			event["quantization_error_sec"] = 0.0
			event["metric_position"] = -1.0
			event["beat_position"] = 0.0
			event["segment_index"] = 0
			continue
		var divisions := int(segment.get("grid_divisions", default_divisions))
		var bpm := float(segment.get("bpm", timing.get("bpm", 120.0)))
		var beat_zero := float(segment.get("beat_zero_sec", timing.get("beat_zero_sec", 0.0)))
		var beat_period := 60.0 / maxf(bpm, 1.0)
		var step_sec := beat_period / float(divisions)
		var slot_float := (time_sec - beat_zero) / step_sec
		var nearest_slot: float = round(slot_float)
		var snapped_time: float = beat_zero + nearest_slot * step_sec
		if divisions == 3 and posmod(int(nearest_slot), 3) == 2:
			snapped_time += (float(timing.swing_ratio) - 2.0 / 3.0) * beat_period
		var error := absf(time_sec - snapped_time)
		var mode := String(segment.get("mode", "grid"))
		# Soft quantization only moves an attack when the grid point is a clear
		# improvement; medium-confidence attacks keep their onset anchor instead
		# of being displaced to a noticeably worse musical time.
		var snap_tolerance := 0.028
		if mode == "soft":
			snap_tolerance = 0.020
		elif mode == "onset_anchored":
			snap_tolerance = 0.0
		var use_snapped := error <= snap_tolerance and mode != "onset_anchored"
		event["timing_mode"] = mode
		event["segment_index"] = int(segment.get("segment_index", 0))
		event["grid_position_sec"] = snapped_time if use_snapped else time_sec
		event["quantization_error_sec"] = error if use_snapped else 0.0
		event["metric_position"] = nearest_slot
		var beat_float := fposmod((time_sec - beat_zero) / beat_period, 4.0)
		if timing.has("pulse_times"):
			beat_float = fposmod(beat_float + int(segment.segment_index) - int(timing.first_downbeat), 4.0)
		event["beat_position"] = beat_float
		event["beat_fraction"] = fposmod(beat_float, 1.0)


static func _build_bars(timing: Dictionary, duration_sec: float) -> Array[Dictionary]:
	if timing.has("pulse_times"):
		return BeatTracker.bars(timing, duration_sec)
	var bars: Array[Dictionary] = []
	var segments: Array = timing.get("segments", [])
	var grid_divisions := int(timing.get("grid_divisions", 4))
	var variable := bool(timing.get("variable_tempo", false))
	if not variable and not segments.is_empty():
		var segment: Dictionary = segments[0]
		var bpm := float(segment.get("bpm", 120.0))
		var beat_period := 60.0 / maxf(bpm, 1.0)
		var bar_sec := beat_period * 4.0
		var cursor := maxf(float(segment.get("beat_zero_sec", 0.0)), 0.0)
		var skipped_lead := 0
		while cursor < duration_sec - 0.02 and bars.size() < 4096:
			var bar_start := cursor
			var raw_end := minf(bar_start + bar_sec, duration_sec)
			var slots := _build_slot_times(
				bar_start,
				raw_end,
				bpm,
				grid_divisions,
				4.0
			)
			if slots.is_empty() and skipped_lead < 8:
				# If beat_zero lies at the tail of the track, fall back to zero
				# rather than producing an empty bar scaffold.
				if bars.is_empty():
					cursor = 0.0
					skipped_lead += 1
					continue
				break
			bars.append({
				"bar_index": bars.size(),
				"start_sec": bar_start,
				"end_sec": raw_end,
				"bpm": bpm,
				"beat_period": beat_period,
				"grid_divisions": grid_divisions,
				"segment_index": int(segment.get("segment_index", 0)),
				"timing_mode": String(segment.get("mode", "grid")),
				"slots": slots,
				"beat_times": _build_beat_times(bar_start, raw_end, beat_period),
			})
			cursor = float(segment.beat_zero_sec) + bars.size() * bar_sec
	else:
		var segment_index := 0
		for segment_v: Variant in segments:
			var segment: Dictionary = segment_v
			var bpm := clampf(float(segment.get("bpm", 120.0)), 30.0, 240.0)
			var beat_period := 60.0 / bpm
			var seg_start := float(segment.get("start_sec", 0.0))
			var seg_end := minf(float(segment.get("end_sec", duration_sec)), duration_sec)
			var phase := fposmod(float(segment.get("phase_sec", 0.0)), beat_period)
			var first_beat := seg_start + fposmod(phase - seg_start, beat_period)
			if first_beat > seg_end - beat_period * 0.4:
				first_beat -= beat_period
				if first_beat < 0.0:
					first_beat = seg_start
			var beat_cursor := first_beat
			var guard := 0
			while beat_cursor < seg_end - 0.02 and guard < 4096:
				guard += 1
				var bar_start := beat_cursor
				var nominal_end := minf(bar_start + beat_period * 4.0, seg_end)
				var slots := _build_slot_times(bar_start, nominal_end, bpm, grid_divisions, 4.0)
				if slots.size() >= 2:
					var existing_index := bars.size()
					bars.append({
						"bar_index": existing_index,
						"start_sec": bar_start,
						"end_sec": nominal_end,
						"bpm": bpm,
						"beat_period": beat_period,
						"grid_divisions": grid_divisions,
						"segment_index": segment_index,
						"timing_mode": String(segment.get("mode", "soft")),
						"slots": slots,
						"beat_times": _build_beat_times(bar_start, nominal_end, beat_period),
					})
				beat_cursor += beat_period * 4.0
			segment_index += 1
	# Ensure bar boundaries are contiguous for structure/pass consumers while
	# retaining the exact slot timestamps on each bar.
	bars.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return float(a["start_sec"]) < float(b["start_sec"])
	)
	for index in bars.size():
		var bar: Dictionary = bars[index]
		bar["bar_index"] = index
		var next_start := duration_sec
		if index + 1 < bars.size():
			next_start = float((bars[index + 1] as Dictionary)["start_sec"])
		bar["end_sec"] = maxf(float(bar["start_sec"]) + 0.05, minf(next_start, duration_sec))
	return bars


static func _build_slot_times(
	bar_start: float,
	bar_end: float,
	bpm: float,
	grid_divisions: int,
	beats: float
) -> PackedFloat32Array:
	var slots := PackedFloat32Array()
	var step_sec := 60.0 / maxf(bpm, 1.0) / float(maxi(grid_divisions, 1))
	var slot_count := int(round(beats * float(grid_divisions)))
	for k in slot_count:
		var t := bar_start + float(k) * step_sec
		if t <= bar_end + step_sec * 0.2:
			slots.append(t)
	return slots


static func _build_beat_times(bar_start: float, bar_end: float, beat_period: float) -> PackedFloat32Array:
	var beats := PackedFloat32Array()
	var cursor := bar_start
	while cursor <= bar_end + 0.002 and beats.size() < 8:
		beats.append(cursor)
		cursor += beat_period
	return beats


static func _assign_events_to_bars(events: Array[Dictionary], bars: Array[Dictionary]) -> void:
	if bars.is_empty():
		for event in events:
			event["bar_index"] = 0
		return
	var cursor := 0
	for event in events:
		var t := float(event.get("time_sec", 0.0))
		while (
			cursor + 1 < bars.size()
			and t >= float((bars[cursor + 1] as Dictionary)["start_sec"]) - 0.0005
		):
			cursor += 1
		event["bar_index"] = cursor
		event["bar_position"] = clampf(
			fposmod(
				t - float((bars[cursor] as Dictionary)["start_sec"]),
				maxf(float((bars[cursor] as Dictionary)["end_sec"]) - float((bars[cursor] as Dictionary)["start_sec"]), 0.001)
			) / maxf(float((bars[cursor] as Dictionary)["end_sec"]) - float((bars[cursor] as Dictionary)["start_sec"]), 0.001),
			0.0,
			1.0
		)


# ---------------------------------------------------------------------------
# Role classification
# ---------------------------------------------------------------------------

static func _classify_event_role(event: Dictionary, analysis: Dictionary) -> void:
	var kick_ratio := clampf(float(event.get("kick_ratio", 0.0)), 0.0, 1.0)
	var bass_ratio := clampf(float(event.get("bass_ratio", 0.0)), 0.0, 1.0)
	var melody_ratio := clampf(float(event.get("melody_ratio", 0.0)), 0.0, 1.0)
	var snare_ratio := clampf(float(event.get("snare_ratio", 0.0)), 0.0, 1.0)
	var air_ratio := clampf(float(event.get("air_ratio", 0.0)), 0.0, 1.0)
	var kick_strength := clampf(float(event.get("kick_strength", 0.0)), 0.0, 1.5)
	var bass_strength := clampf(float(event.get("bass_strength", 0.0)), 0.0, 1.5)
	var melody_strength := clampf(float(event.get("melody_strength", 0.0)), 0.0, 1.5)
	var snare_strength := clampf(float(event.get("snare_strength", 0.0)), 0.0, 1.5)
	var air_strength := clampf(float(event.get("air_strength", 0.0)), 0.0, 1.5)
	var onset := clampf(float(event.get("onset_strength", event.get("strength", 0.0))), 0.0, 1.0)
	var energy := clampf(float(event.get("energy", 0.0)), 0.0, 1.0)
	var percussive := clampf(float(event.get("percussive_ratio", 0.0)), 0.0, 1.0)
	var harmonic := 1.0 - percussive
	var dominant_band := String(event.get("dominant_band", ""))
	var sound_type := String(event.get("sound_type", ""))
	var duration_sec := clampf(float(event.get("duration_sec", 0.05)), 0.02, 2.5)
	var duration_norm := clampf((duration_sec - 0.08) / 1.10, 0.0, 1.0)
	var pitch := float(event.get("pitch", -1.0))
	var pitch_confidence := clampf(float(event.get("pitch_confidence", 0.0)), 0.0, 1.0)
	var register := String(event.get("register", "unknown"))
	var centroid := float(event.get("spectral_centroid", 0.0))
	var centroid_high := clampf((centroid - 1200.0) / 6200.0, 0.0, 1.0)
	var centroid_low := 1.0 - centroid_high
	var flatness := clampf(float(event.get("spectral_flatness", 0.0)), 0.0, 1.0)
	var contrast := clampf(float(event.get("spectral_contrast", 0.0)), 0.0, 1.0)
	var bandwidth := clampf(float(event.get("spectral_bandwidth", 0.0)) / 4500.0, 0.0, 1.0)
	var chroma: Variant = event.get("chroma", PackedFloat32Array())
	var chroma_active := 0
	if typeof(chroma) == TYPE_PACKED_FLOAT32_ARRAY:
		for value: float in (chroma as PackedFloat32Array):
			if value >= 0.25:
				chroma_active += 1

	var kick_presence := clampf(kick_strength * 0.62 + kick_ratio * 2.1 * 0.38, 0.0, 1.0)
	var bass_presence := clampf(bass_strength * 0.58 + bass_ratio * 2.2 * 0.42, 0.0, 1.0)
	var melody_presence := clampf(melody_strength * 0.58 + melody_ratio * 2.2 * 0.42, 0.0, 1.0)
	var snare_presence := clampf(snare_strength * 0.58 + snare_ratio * 2.2 * 0.42, 0.0, 1.0)
	var air_presence := clampf(air_strength * 0.58 + air_ratio * 2.2 * 0.42, 0.0, 1.0)
	var pitch_mid_high := pitch_confidence if (register in ["mid", "mid_high", "high"]) else 0.0
	var pitch_low := pitch_confidence if (pitch >= 36.0 and pitch < 55.0) else 0.0
	var pitch_lead := pitch_confidence if (pitch >= 67.0) else 0.0
	var beat_alignment := 0.0
	if float(event.get("beat_fraction", 0.25)) < 0.14 or float(event.get("beat_fraction", 0.25)) > 0.86:
		beat_alignment = 1.0
	var strong_band_count := (event.get("strong_bands", []) as Array).size()
	var multi_band := clampf(float(maxi(strong_band_count - 1, 0)) / 3.0, 0.0, 1.0)
	var max_band_ratio := maxf(kick_ratio, maxf(bass_ratio, maxf(melody_ratio, maxf(snare_ratio, air_ratio))))
	var ensemble_balance := clampf((0.55 - max_band_ratio) / 0.20, 0.0, 1.0)
	var sustained_gate := clampf((duration_sec - 0.22) / 0.65, 0.08, 1.0)
	var drum_competition := maxf(kick_presence, maxf(snare_presence, air_presence))

	var scores: Dictionary = {
		"KICK": (
			0.50 * kick_presence * (0.48 + 0.52 * percussive)
			+ 0.20 * centroid_low * (0.35 + 0.65 * percussive)
			+ 0.12 * (1.0 - duration_norm)
			+ 0.10 * kick_presence
		),
		"SNARE": (
			0.56 * snare_presence * (0.42 + 0.58 * percussive)
			+ 0.20 * flatness
			+ 0.18 * percussive
			+ 0.10 * centroid_high
		),
		"HI_HAT": (
			0.58 * air_presence * (0.42 + 0.58 * percussive)
			+ 0.22 * centroid_high
			+ 0.12 * (1.0 - duration_norm)
			+ 0.08 * flatness
		),
		"CYMBAL": (
			0.48 * air_presence * (0.50 + 0.50 * harmonic)
			+ 0.26 * duration_norm
			+ 0.18 * centroid_high
			+ 0.08 * contrast
		),
		"DRUM": (
			0.40 * maxf(kick_presence, maxf(snare_presence, air_presence)) * percussive
			+ 0.24 * percussive
			+ 0.10 * bandwidth
		),
		"PERCUSSION_ACCENT": (
			0.32 * onset * (0.35 + 0.65 * percussive)
			+ 0.20 * energy
			+ 0.16 * maxf(snare_presence, air_presence)
			+ 0.10 * bandwidth
			+ 0.06 * multi_band
		),
		"BASS": (
			0.46 * bass_presence * (0.48 + 0.52 * harmonic)
			+ 0.23 * pitch_low
			+ 0.17 * duration_norm
			+ 0.14 * bass_presence
		),
		"MELODY": (
			0.46 * melody_presence * (0.46 + 0.54 * harmonic)
			+ 0.27 * pitch_mid_high
			+ 0.15 * onset
			+ 0.12 * (1.0 - kick_presence * 0.35)
		),
		"LEAD": (
			0.34 * melody_presence * (0.48 + 0.52 * harmonic)
			+ 0.29 * pitch_lead
			+ 0.18 * onset
			+ 0.15 * energy
		),
		# Native filterbank evidence cannot reliably distinguish a singing voice
		# from a lead instrument. Keep VOCAL in the probability distribution but
		# require strong formant/pitch evidence before it becomes the hard label.
		"VOCAL": (
			0.24 * melody_presence * harmonic
			+ 0.17 * pitch_mid_high
			+ 0.15 * duration_norm
			+ 0.10 * (1.0 - centroid_high * 0.5)
			+ 0.08 * snare_presence
		),
		"HARMONY": (
			(
				0.42 * harmonic * (bass_presence + melody_presence) * 0.5
				+ 0.25 * duration_norm
				+ 0.17 * contrast
				+ 0.16 * clampf(float(chroma_active) / 4.0, 0.0, 1.0)
			) * (0.35 + 0.65 * sustained_gate) * (1.0 - 0.25 * drum_competition)
		),
		"PAD": (
			(
				0.50 * harmonic * duration_norm
				+ 0.23 * (1.0 - percussive)
				+ 0.15 * clampf(float(chroma_active) / 5.0, 0.0, 1.0)
				+ 0.12 * melody_presence
			) * sustained_gate * (1.0 - 0.30 * drum_competition)
		),
		"RIFF": (
			0.24 * harmonic * bass_presence
			+ 0.20 * pitch_low
			+ 0.16 * onset
			+ 0.12 * contrast
			+ 0.12 * melody_presence
		),
		"ENSEMBLE_ACCENT": (
			0.14 * energy
			+ 0.12 * onset
			+ 0.18 * multi_band
			+ 0.16 * ensemble_balance
			+ 0.08 * beat_alignment
			+ 0.12 * percussive
			+ (0.08 if strong_band_count >= 4 else 0.0)
		),
		"MUSICAL_PULSE": (
			0.12
			+ 0.12 * onset
			+ 0.12 * beat_alignment
			+ 0.08 * energy
		),
		"DYNAMIC_TRANSITION": 0.18 * onset + 0.16 * energy + 0.10 * contrast,
		"UNKNOWN": 0.14,
	}
	# Channel dominance matters: a 45% kick-band share in a melody-dominated
	# onset is leakage, not evidence that the whole attack is a kick drum.
	if dominant_band in ["kick", "bass"] or sound_type == "kick":
		scores["KICK"] = float(scores["KICK"]) * 1.04
	else:
		scores["KICK"] = float(scores["KICK"]) * 0.58
	if dominant_band == "melody":
		scores["MELODY"] = float(scores["MELODY"]) * 1.18
		scores["LEAD"] = float(scores["LEAD"]) * 1.08
	elif dominant_band in ["kick", "bass"]:
		scores["MELODY"] = float(scores["MELODY"]) * 0.78
	if dominant_band == "bass" or sound_type == "bass" or bass_ratio >= 0.24:
		scores["BASS"] = float(scores["BASS"]) * 1.10
	if dominant_band == "air" or sound_type == "hat":
		scores["HI_HAT"] = float(scores["HI_HAT"]) * 1.12
		scores["CYMBAL"] = float(scores["CYMBAL"]) * 1.08
	elif dominant_band not in ["snare", "air"]:
		scores["HI_HAT"] = float(scores["HI_HAT"]) * 0.72
	if dominant_band == "snare" or sound_type == "snare":
		scores["SNARE"] = float(scores["SNARE"]) * 1.12
	elif dominant_band not in ["snare", "air", "melody"]:
		scores["SNARE"] = float(scores["SNARE"]) * 0.78
	if pitch_confidence >= 0.20 and harmonic >= 0.35:
		if register in ["mid", "mid_high", "high"] and pitch >= 55.0:
			scores["MELODY"] = float(scores["MELODY"]) * 1.18
			scores["LEAD"] = float(scores["LEAD"]) * 1.12
		elif pitch >= 36.0 and pitch < 55.0:
			scores["BASS"] = float(scores["BASS"]) * 1.22
	# Guard the kick/bass boundary against sustained low melodic instruments.
	if sound_type != "kick" and harmonic > 0.48 and pitch_confidence > 0.15 and pitch >= 44.0:
		scores["KICK"] = float(scores["KICK"]) * 0.55
	if dominant_band == "melody" and pitch >= 46.0:
		scores["KICK"] = float(scores["KICK"]) * 0.78
	var role_order: Array[String] = []
	for role: String in ROLES:
		role_order.append(role)
	role_order.sort_custom(func(a: String, b: String) -> bool:
		var sa := float(scores[a])
		var sb := float(scores[b])
		if is_equal_approx(sa, sb):
			return ROLES.find(a) < ROLES.find(b)
		return sa > sb
	)
	var best_role := role_order[0]
	var best_score := float(scores[best_role])
	var second_score := float(scores[role_order[1]])

	# Fallback roles should only win when no concrete musical source explains the
	# event. This prevents high-energy accents from erasing kick/melody identity.
	if best_role in ["MUSICAL_PULSE", "ENSEMBLE_ACCENT", "DYNAMIC_TRANSITION"] and second_score >= best_score - 0.04:
		for candidate_role: String in role_order:
			if candidate_role in ["MUSICAL_PULSE", "ENSEMBLE_ACCENT", "DYNAMIC_TRANSITION", "UNKNOWN"]:
				continue
			best_role = candidate_role
			best_score = float(scores[candidate_role])
			break

	# Avoid confident vocal / cymbal claims without strong evidence: keep them
	# as low-confidence alternatives in role_scores instead of hard labels.
	if best_role == "VOCAL" and (pitch_confidence < 0.55 or contrast < 0.35):
		best_role = "MELODY"
		best_score = float(scores["MELODY"])
		second_score = maxf(second_score, float(scores["VOCAL"]))
	elif best_role == "CYMBAL" and duration_sec < 0.35:
		best_role = "HI_HAT"
		best_score = float(scores["HI_HAT"])
		second_score = maxf(second_score, float(scores["CYMBAL"]))
	elif best_role == "LEAD" and pitch_lead < 0.18 and melody_presence < 0.42:
		best_role = "MELODY"
		best_score = float(scores["MELODY"])
		second_score = maxf(second_score, float(scores["LEAD"]))

	# Kick vs bass misclassification guard: a long harmonic low event is bass,
	# while a short percussive low thump is kick.
	if best_role == "KICK" and harmonic > 0.55 and duration_sec > 0.32 and bass_presence > 0.32:
		best_role = "BASS"
		best_score = float(scores["BASS"])
		second_score = maxf(second_score, float(scores["KICK"]))
	elif best_role == "BASS" and percussive > 0.68 and duration_sec < 0.24 and kick_presence > 0.42:
		best_role = "KICK"
		best_score = float(scores["KICK"])
		second_score = maxf(second_score, float(scores["BASS"]))

	var confidence := clampf(
		0.28 + 0.42 * best_score + 0.30 * (best_score - second_score) / maxf(best_score, 1e-4),
		0.15,
		0.97
	)
	if best_score < 0.22:
		best_role = "UNKNOWN"
		confidence = clampf(best_score / 0.22 * 0.45, 0.10, 0.45)

	# Beat-aligned harmonic medium events in low-percussion tracks act as pulse.
	event["beat_aligned"] = beat_alignment > 0.8

	var salience := clampf(
		0.30 * onset
		+ 0.22 * energy
		+ 0.16 * maxf(kick_presence, maxf(snare_presence, maxf(melody_presence, bass_presence)))
		+ 0.12 * best_score
		+ 0.10 * confidence
		+ 0.10 * (1.0 if beat_alignment > 0.8 else 0.0),
		0.0,
		1.0
	)
	if best_role == "ENSEMBLE_ACCENT" or best_role == "PERCUSSION_ACCENT":
		salience = minf(1.0, salience + 0.08)
	if best_role == "UNKNOWN":
		salience *= 0.55
	if event.has("source_detector_mask"):
		# Confidence belongs to onset evidence, not to the role classifier.
		var evidence := float(event.confidence)
		salience = clampf(salience * (0.78 + 0.22 * evidence) + 0.08 * float(event.prominence) * evidence, 0.0, 1.0)
		event["rhythmic_context"] = {"beat": event.beat_position, "mode": event.timing_mode, "segment": event.segment_index}
	event["role"] = best_role
	event["role_confidence"] = confidence
	event["role_scores"] = _compact_role_scores(scores)
	event["role_confidences"] = event.role_scores
	event["salience"] = salience
	event["source"] = _source_for_role(best_role, event)
	event["mapping_reason"] = _mapping_reason_for_role(best_role, event)
	event["timing_mode"] = String(event.get("timing_mode", "grid"))
	event["repeatability"] = 0.0


static func _compact_role_scores(scores: Dictionary) -> Dictionary:
	var ordered: Array[Dictionary] = []
	for role: String in ROLES:
		ordered.append({"role": role, "score": float(scores.get(role, 0.0))})
	ordered.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return float(a["score"]) > float(b["score"])
	)
	var compact := {}
	for index in mini(4, ordered.size()):
		compact[String(ordered[index]["role"])] = snappedf(float(ordered[index]["score"]), 0.001)
	return compact


static func _source_for_role(role: String, event: Dictionary) -> String:
	match role:
		"KICK":
			return "filterbank_kick"
		"SNARE":
			return "broadband_snare"
		"HI_HAT", "CYMBAL":
			return "high_band_cymbal"
		"DRUM", "PERCUSSION_ACCENT":
			return "percussive_transient"
		"BASS":
			return "harmonic_bass"
		"MELODY", "LEAD":
			return "harmonic_lead"
		"VOCAL":
			return "formant_estimate"
		"HARMONY", "PAD":
			return "harmonic_sustain"
		"RIFF":
			return "repeated_harmonic_riff"
		"ENSEMBLE_ACCENT":
			return "ensemble_accent"
		"MUSICAL_PULSE":
			return "metric_pulse"
		"DYNAMIC_TRANSITION":
			return "dynamic_change"
		_:
			return "uncertain_" + String(event.get("dominant_band", "mixed"))


static func _mapping_reason_for_role(role: String, event: Dictionary) -> String:
	match role:
		"KICK":
			return "kick_onset"
		"SNARE":
			return "snare_accent"
		"HI_HAT", "CYMBAL":
			return "cymbal_accent"
		"DRUM", "PERCUSSION_ACCENT":
			return "percussion_accent"
		"BASS":
			return "bass_sustain" if float(event.get("duration_sec", 0.1)) > 0.35 else "bass_onset"
		"MELODY", "LEAD":
			return "melodic_phrase_accent"
		"VOCAL":
			return "vocal_accent"
		"HARMONY", "PAD":
			return "harmonic_transition"
		"RIFF":
			return "riff_accent"
		"ENSEMBLE_ACCENT":
			return "ensemble_accent"
		"MUSICAL_PULSE":
			return "rhythmic_pulse"
		"DYNAMIC_TRANSITION":
			return "phrase_boundary"
		_:
			return "uncertain_event"


# ---------------------------------------------------------------------------
# Structure analysis
# ---------------------------------------------------------------------------

static func _analyze_structure(
	analysis: Dictionary,
	events: Array[Dictionary],
	bars: Array[Dictionary],
	timing: Dictionary
) -> Dictionary:
	var bar_features: Array[Dictionary] = []
	for bar_index in bars.size():
		var bar: Dictionary = bars[bar_index]
		bar_features.append(_bar_feature(events, bar, bar_index))
	var descriptors: Array[PackedFloat32Array] = []
	for feature in bar_features:
		descriptors.append(_bar_descriptor(feature))
	var ssm := _self_similarity(descriptors)
	var novelty := _novelty_curve(ssm)
	var boundaries := _section_boundaries(novelty, bars.size())
	var sections: Array[Dictionary] = []
	var previous_energy := 0.0
	var global_energy := 0.0
	var global_density := 0.0
	for feature in bar_features:
		global_energy += float(feature["energy"])
		global_density += float(feature["density"])
	global_energy /= float(maxi(bar_features.size(), 1))
	global_density /= float(maxi(bar_features.size(), 1))
	for section_index in boundaries.size() - 1:
		var first_bar := int(boundaries[section_index])
		var last_bar := int(boundaries[section_index + 1])
		var section := _build_section(
			section_index,
			first_bar,
			last_bar,
			bar_features,
			bars,
			descriptors,
			novelty,
			global_energy,
			global_density,
			timing
		)
		section["repeat_of"] = -1
		# Recurrence via mean-descriptor similarity.
		for earlier_index in sections.size():
			var earlier: Dictionary = sections[earlier_index]
			if int(earlier["end_bar"]) - int(earlier["start_bar"]) < 1:
				continue
			var sim := _mean_descriptor_similarity(
				descriptors,
				int(earlier["start_bar"]),
				int(earlier["end_bar"]),
				first_bar,
				last_bar
			)
			if sim >= 0.86:
				section["repeat_of"] = earlier_index
				section["repeat_similarity"] = sim
				break
		sections.append(section)
		previous_energy = float(section["energy"])

	# Assign functional roles without forcing a pop-song template.
	for index in sections.size():
		var section: Dictionary = sections[index]
		var mean_energy := float(section["energy"])
		var mean_density := float(section["density"])
		var percussive_share := float(section["percussive_share"])
		var harmonic_share := 1.0 - percussive_share
		var function := "groove"
		if mean_energy <= global_energy * 0.72 and mean_density <= global_density * 0.78:
			if harmonic_share > 0.55 and mean_density < 2.2:
				function = "ambient" if index == 0 else "breakdown"
			else:
				function = "quiet"
		elif mean_energy >= global_energy * 1.18 and percussive_share >= 0.38:
			function = "peak"
		elif index == 0:
			function = "intro" if mean_energy < global_energy * 0.82 else "groove"
		elif index == sections.size() - 1 and mean_energy < previous_energy * 0.78:
			function = "outro"
		else:
			function = "groove"
		if index > 0 and float(section.get("novelty", 0.0)) > 0.22:
			function = "transition" if function == "groove" else function
		section["function"] = function
		# Repeated descriptors share a cluster label; unique material gets the
		# next free letter. This is useful in debug tools without pretending
		# that every track is verse-chorus.
		var repeat_of := int(section["repeat_of"])
		if repeat_of >= 0:
			section["label"] = String((sections[repeat_of] as Dictionary).get("label", "A"))
		else:
			var letter := ""
			var used := {}
			for earlier: Dictionary in sections:
				if int(earlier["repeat_of"]) < 0 and earlier.has("label"):
					used[String(earlier["label"])] = true
			for candidate_code in range(65, 91):
				var candidate_letter := String.chr(candidate_code)
				if not used.has(candidate_letter):
					letter = candidate_letter
					break
			section["label"] = letter if not letter.is_empty() else "A"

	for event in events:
		var t := float(event.get("time_sec", 0.0))
		var section_id := _section_for_bar_index(sections, int(event.get("bar_index", 0)))
		event["section_id"] = section_id
		if section_id >= 0:
			event["section_label"] = String((sections[section_id] as Dictionary)["label"])
			event["section_function"] = String((sections[section_id] as Dictionary)["function"])
		else:
			event["section_label"] = "A"
			event["section_function"] = "groove"

	# Phrase scaffold: split each section into <= PHRASE_BARS chunks, preferring
	# musically even boundaries.
	var phrases: Array[Dictionary] = []
	for section in sections:
		var start_bar := int(section["start_bar"])
		var end_bar := int(section["end_bar"])
		var length := maxi(end_bar - start_bar, 1)
		var chunk_count := maxi(1, int(ceil(float(length) / float(PHRASE_BARS))))
		for chunk_index in chunk_count:
			var phrase_start_bar := start_bar + int(round(float(length) * float(chunk_index) / float(chunk_count)))
			var phrase_end_bar := start_bar + int(round(float(length) * float(chunk_index + 1) / float(chunk_count)))
			if phrase_end_bar <= phrase_start_bar:
				continue
			var start_sec := float((bars[phrase_start_bar] as Dictionary)["start_sec"])
			var end_sec := float((bars[mini(phrase_end_bar - 1, bars.size() - 1)] as Dictionary)["end_sec"])
			phrases.append({
				"phrase_id": phrases.size(),
				"section_id": int(section["id"]),
				"start_bar": phrase_start_bar,
				"end_bar": phrase_end_bar,
				"start_sec": start_sec,
				"end_sec": end_sec,
				"bar_count": phrase_end_bar - phrase_start_bar,
				"function": String(section["function"]),
				"label": String(section["label"]),
			})
	for phrase in phrases:
		var pid := int(phrase["phrase_id"])
		for bar_index in range(int(phrase["start_bar"]), int(phrase["end_bar"])):
			if bar_index < bars.size():
				(bars[bar_index] as Dictionary)["phrase_id"] = pid
				(bars[bar_index] as Dictionary)["section_id"] = int(phrase["section_id"])
				(bars[bar_index] as Dictionary)["phrase_pos"] = bar_index - int(phrase["start_bar"])
		phrase["repeat_of"] = _find_repeated_phrase(phrase, phrases)
	return {
		"bars": bars,
		"bar_features": bar_features,
		"sections": sections,
		"phrases": phrases,
		"ssm": ssm,
		"novelty": novelty,
		"boundaries": boundaries,
	}


static func _bar_feature(
	events: Array[Dictionary],
	bar: Dictionary,
	bar_index: int
) -> Dictionary:
	var start_sec := float(bar["start_sec"])
	var end_sec := float(bar["end_sec"])
	var duration := maxf(end_sec - start_sec, 0.05)
	var total_weight := 0.0
	var energy_sum := 0.0
	var percussive_sum := 0.0
	var sustained_sum := 0.0
	var pitch_sum := 0.0
	var pitch_weight := 0.0
	var chroma := PackedFloat32Array()
	chroma.resize(12)
	var role_counts: Dictionary = {}
	var event_count := 0
	for event in events:
		if int(event.get("bar_index", -1)) != bar_index:
			continue
		event_count += 1
		var weight := clampf(float(event.get("salience", event.get("onset_strength", 0.2))), 0.05, 1.0)
		total_weight += weight
		energy_sum += weight * float(event.get("energy", 0.0))
		percussive_sum += weight * float(event.get("percussive_ratio", 0.0))
		sustained_sum += weight * clampf((float(event.get("duration_sec", 0.1)) - 0.30) / 1.2, 0.0, 1.0)
		var role := String(event.get("role", "UNKNOWN"))
		role_counts[role] = int(role_counts.get(role, 0)) + 1
		var pitch := float(event.get("pitch", -1.0))
		if pitch >= 0.0 and float(event.get("pitch_confidence", 0.0)) > 0.12:
			pitch_sum += pitch * weight
			pitch_weight += weight
		var event_chroma: Variant = event.get("chroma", PackedFloat32Array())
		if typeof(event_chroma) == TYPE_PACKED_FLOAT32_ARRAY:
			var chroma_values: PackedFloat32Array = event_chroma
			for bin_index in mini(12, chroma_values.size()):
				chroma[bin_index] += chroma_values[bin_index] * weight
	var chroma_sum := 0.0
	for bin_index in 12:
		chroma_sum += chroma[bin_index]
	if chroma_sum > 1e-6:
		for bin_index in 12:
			chroma[bin_index] /= chroma_sum
	return {
		"bar_index": bar_index,
		"start_sec": start_sec,
		"end_sec": end_sec,
		"duration_sec": duration,
		"event_count": event_count,
		"density": float(event_count) / maxf(duration, 0.25),
		"energy": energy_sum / maxf(total_weight, 1e-6),
		"percussive_share": percussive_sum / maxf(total_weight, 1e-6),
		"harmonic_share": 1.0 - percussive_sum / maxf(total_weight, 1e-6),
		"sustained_share": sustained_sum / maxf(total_weight, 1e-6),
		"pitch_mean": pitch_sum / maxf(pitch_weight, 1e-6) if pitch_weight > 0.0 else 0.0,
		"pitch_coverage": clampf(pitch_weight / maxf(total_weight, 1e-6), 0.0, 1.0),
		"chroma": chroma,
		"role_counts": role_counts,
		"total_weight": total_weight,
	}


static func _bar_descriptor(feature: Dictionary) -> PackedFloat32Array:
	var descriptor := PackedFloat32Array()
	descriptor.resize(20)
	descriptor[0] = clampf(float(feature["energy"]), 0.0, 1.0)
	descriptor[1] = clampf(float(feature["density"]) / 5.0, 0.0, 1.0)
	descriptor[2] = clampf(float(feature["percussive_share"]), 0.0, 1.0)
	descriptor[3] = clampf(float(feature["harmonic_share"]), 0.0, 1.0)
	descriptor[4] = clampf(float(feature["sustained_share"]), 0.0, 1.0)
	descriptor[5] = clampf(float(feature["pitch_mean"]) / 96.0, 0.0, 1.0)
	descriptor[6] = clampf(float(feature["pitch_coverage"]), 0.0, 1.0)
	var chroma: PackedFloat32Array = feature["chroma"]
	for bin_index in 12:
		descriptor[7 + bin_index] = chroma[bin_index] * 2.0
	descriptor[19] = 1.0 if int(feature["event_count"]) > 0 else 0.0
	return descriptor


static func _self_similarity(descriptors: Array[PackedFloat32Array]) -> Array[PackedFloat32Array]:
	var count := descriptors.size()
	var ssm: Array[PackedFloat32Array] = []
	for i in count:
		var row := PackedFloat32Array()
		row.resize(count)
		for j in count:
			row[j] = _descriptor_cosine(descriptors[i], descriptors[j])
		ssm.append(row)
	return ssm


static func _descriptor_cosine(a: PackedFloat32Array, b: PackedFloat32Array) -> float:
	var dot := 0.0
	var norm_a := 0.0
	var norm_b := 0.0
	for i in mini(a.size(), b.size()):
		dot += a[i] * b[i]
		norm_a += a[i] * a[i]
		norm_b += b[i] * b[i]
	if norm_a <= 1e-9 or norm_b <= 1e-9:
		return 0.0
	return clampf(dot / sqrt(norm_a * norm_b), -1.0, 1.0)


static func _novelty_curve(ssm: Array[PackedFloat32Array]) -> PackedFloat32Array:
	var count := ssm.size()
	var novelty := PackedFloat32Array()
	novelty.resize(count)
	if count < 4:
		return novelty
	const HALF := 2
	for i in count:
		var left_start := maxi(0, i - HALF)
		var right_end := mini(count, i + HALF)
		if i == 0 or i == count:
			novelty[i] = 0.0
			continue
		var left_self := 0.0
		var left_count := 0
		for a in range(left_start, i):
			for b in range(left_start, i):
				left_self += ssm[a][b]
				left_count += 1
		var right_self := 0.0
		var right_count := 0
		for a in range(i, right_end):
			for b in range(i, right_end):
				right_self += ssm[a][b]
				right_count += 1
		var cross := 0.0
		var cross_count := 0
		for a in range(left_start, i):
			for b in range(i, right_end):
				cross += ssm[a][b]
				cross_count += 1
		if left_count == 0 or right_count == 0 or cross_count == 0:
			continue
		var self_mean := 0.5 * (left_self / float(left_count) + right_self / float(right_count))
		novelty[i] = clampf(self_mean - cross / float(cross_count), 0.0, 1.0)
	return novelty


static func _section_boundaries(novelty: PackedFloat32Array, bar_count: int) -> Array[int]:
	var boundaries: Array[int] = [0, bar_count]
	if bar_count <= MIN_SECTION_BARS * 2:
		return boundaries
	var mean := 0.0
	for value in novelty:
		mean += value
	mean /= float(maxi(novelty.size(), 1))
	var variance := 0.0
	for value in novelty:
		var diff := value - mean
		variance += diff * diff
	var threshold := mean + sqrt(variance / float(maxi(novelty.size(), 1))) * 0.55
	var candidates: Array[int] = []
	for i in range(1, bar_count):
		if novelty[i] >= threshold and novelty[i] > novelty[i - 1] and novelty[i] >= novelty[mini(i + 1, bar_count - 1)]:
			candidates.append(i)
	candidates.sort_custom(func(a: int, b: int) -> bool:
		if is_equal_approx(novelty[a], novelty[b]):
			return a < b
		return novelty[a] > novelty[b]
	)
	var min_len := MIN_SECTION_BARS
	if bar_count >= 32:
		min_len = 4
	elif bar_count >= 24:
		min_len = 3
	else:
		min_len = maxi(2, bar_count / 4)
	for candidate in candidates:
		if boundaries.size() >= MAX_SECTIONS + 1:
			break
		var too_close := false
		for existing in boundaries:
			if absi(candidate - existing) < min_len:
				too_close = true
				break
		if not too_close and candidate > 0 and candidate < bar_count:
			boundaries.append(candidate)
	boundaries.sort()
	# Merge any resulting sliver section back into its neighbor.
	var cleaned: Array[int] = [0]
	for i in range(1, boundaries.size()):
		var candidate := boundaries[i]
		if candidate - cleaned[cleaned.size() - 1] >= min_len or i == boundaries.size() - 1:
			cleaned.append(candidate)
	if cleaned[cleaned.size() - 1] != bar_count:
		cleaned[cleaned.size() - 1] = bar_count
	return cleaned


static func _build_section(
	section_index: int,
	first_bar: int,
	last_bar: int,
	bar_features: Array[Dictionary],
	bars: Array[Dictionary],
	descriptors: Array[PackedFloat32Array],
	novelty: PackedFloat32Array,
	global_energy: float,
	global_density: float,
	timing: Dictionary
) -> Dictionary:
	var energy_sum := 0.0
	var density_sum := 0.0
	var percussive_sum := 0.0
	var sustained_sum := 0.0
	var role_counts: Dictionary = {}
	var count := maxi(last_bar - first_bar, 1)
	for bar_index in range(first_bar, last_bar):
		var feature: Dictionary = bar_features[bar_index]
		energy_sum += float(feature["energy"])
		density_sum += float(feature["density"])
		percussive_sum += float(feature["percussive_share"])
		sustained_sum += float(feature["sustained_share"])
		var counts: Dictionary = feature["role_counts"]
		for role_v: Variant in counts.keys():
			role_counts[role_v] = int(role_counts.get(role_v, 0)) + int(counts[role_v])
	var mean_energy := energy_sum / float(count)
	var mean_density := density_sum / float(count)
	var percussive_share := percussive_sum / float(count)
	var start_sec := float((bars[first_bar] as Dictionary)["start_sec"])
	var end_sec := float((bars[last_bar - 1] as Dictionary)["end_sec"])
	var segment := _segment_for_time(timing, (start_sec + end_sec) * 0.5)
	return {
		"id": section_index,
		"start_bar": first_bar,
		"end_bar": last_bar,
		"bar_count": last_bar - first_bar,
		"start_sec": start_sec,
		"end_sec": end_sec,
		"energy": mean_energy,
		"density": mean_density,
		"relative_energy": mean_energy / maxf(global_energy, 1e-5),
		"relative_density": mean_density / maxf(global_density, 1e-5),
		"percussive_share": percussive_share,
		"sustained_share": sustained_sum / float(count),
		"role_counts": role_counts,
		"novelty": novelty[first_bar] if first_bar < novelty.size() else 0.0,
		"timing_confidence": float(segment.get("confidence", timing.get("confidence", 0.0))),
		"timing_mode": String(segment.get("mode", timing.get("overall_mode", "grid"))),
		"label": "A",
		"function": "groove",
		"dominant_focus": "",
	}


static func _mean_descriptor_similarity(
	descriptors: Array[PackedFloat32Array],
	a_start: int,
	a_end: int,
	b_start: int,
	b_end: int
) -> float:
	var mean_a := _mean_descriptor(descriptors, a_start, a_end)
	var mean_b := _mean_descriptor(descriptors, b_start, b_end)
	return _descriptor_cosine(mean_a, mean_b)


static func _mean_descriptor(
	descriptors: Array[PackedFloat32Array],
	start_bar: int,
	end_bar: int
) -> PackedFloat32Array:
	var mean := PackedFloat32Array()
	mean.resize(20)
	var count := 0
	for index in range(start_bar, mini(end_bar, descriptors.size())):
		var descriptor := descriptors[index]
		for dim in mini(20, descriptor.size()):
			mean[dim] += descriptor[dim]
		count += 1
	if count > 0:
		for dim in 20:
			mean[dim] /= float(count)
	return mean


static func _section_for_bar_index(sections: Array[Dictionary], bar_index: int) -> int:
	for section in sections:
		if bar_index >= int(section["start_bar"]) and bar_index < int(section["end_bar"]):
			return int(section["id"])
	return 0 if not sections.is_empty() else -1


static func _assign_event_structure(
	event: Dictionary,
	structure: Dictionary,
	phrases: Array[Dictionary]
) -> void:
	var bar_index := int(event.get("bar_index", 0))
	var section_id := int(event.get("section_id", 0))
	var phrase_id := 0
	for phrase in phrases:
		if bar_index >= int(phrase["start_bar"]) and bar_index < int(phrase["end_bar"]):
			phrase_id = int(phrase["phrase_id"])
			break
	event["section_id"] = section_id
	event["phrase_id"] = phrase_id


static func _find_repeated_phrase(phrase: Dictionary, phrases: Array[Dictionary]) -> int:
	var current_id := int(phrase["phrase_id"])
	for index in range(current_id):
		var other: Dictionary = phrases[index]
		if int(other["section_id"]) == int(phrase["section_id"]):
			continue
		if int(other["bar_count"]) == int(phrase["bar_count"]):
			return int(other["phrase_id"])
	return -1


# ---------------------------------------------------------------------------
# Motif discovery
# ---------------------------------------------------------------------------

static func _detect_motifs(
	events: Array[Dictionary],
	bars: Array[Dictionary],
	structure: Dictionary
) -> Array[Dictionary]:
	var bar_signatures: Array[Dictionary] = []
	for bar_index in bars.size():
		bar_signatures.append(_bar_motif_signature(events, bar_index, bars[bar_index]))
	var motifs: Array[Dictionary] = []
	var bar_motif: Array[int] = []
	bar_motif.resize(bars.size())
	bar_motif.fill(-1)
	for bar_index in bars.size():
		var signature: Dictionary = bar_signatures[bar_index]
		if (signature["tokens"] as Array).size() < 2:
			continue
		var best_motif := -1
		var best_similarity := 0.0
		for motif in motifs:
			var representative_index := int((motif["bars"] as Array)[0])
			# Require at least two bars of separation so immediate one-off
			# variations are not collapsed into the same motif.
			if bar_index - representative_index < 1:
				continue
			var similarity := _motif_similarity(
				signature,
				bar_signatures[representative_index]
			)
			if similarity > best_similarity and similarity >= 0.72:
				best_similarity = similarity
				best_motif = int(motif["id"])
		if best_motif < 0:
			motifs.append({
				"id": motifs.size(),
				"bars": [bar_index],
				"signature": signature["tokens"],
				"chroma": signature["chroma"],
				"similarity": 0.0,
				"repeat_count": 1,
				"variation": 0,
			})
			bar_motif[bar_index] = motifs.size() - 1
		else:
			var motif: Dictionary = motifs[best_motif]
			(motif["bars"] as Array).append(bar_index)
			motif["repeat_count"] = (motif["bars"] as Array).size()
			motif["similarity"] = maxf(float(motif["similarity"]), best_similarity)
			motif["variation"] = int(motif["variation"]) + 1
			bar_motif[bar_index] = best_motif
	# Only return motifs that actually repeat. Unrepeated bars retain motif_id=-1.
	var repeating: Array[Dictionary] = []
	var remap: Dictionary = {}
	for motif in motifs:
		var bars_list: Array = motif["bars"]
		if bars_list.size() < 2:
			# Still keep the singleton id reserved for repeatability checks? No:
			# motif memory must only claim real repetition.
			continue
		var new_id := repeating.size()
		remap[int(motif["id"])] = new_id
		var copy := motif.duplicate(true)
		copy["id"] = new_id
		copy["repeat_count"] = bars_list.size()
		repeating.append(copy)
	for event in events:
		var bar_index := int(event.get("bar_index", 0))
		var old := bar_motif[bar_index] if bar_index < bar_motif.size() else -1
		event["motif_id"] = int(remap.get(old, -1))
		if int(event["motif_id"]) >= 0:
			var motif: Dictionary = repeating[int(event["motif_id"])]
			event["repeatability"] = clampf(
				float(int(motif["repeat_count"]) - 1) / 4.0,
				0.0,
				1.0
			)
		else:
			event["repeatability"] = 0.0
	for bar_index in bars.size():
		var old := bar_motif[bar_index] if bar_index < bar_motif.size() else -1
		(bars[bar_index] as Dictionary)["motif_id"] = int(remap.get(old, -1))
	return repeating


static func _bar_motif_signature(
	events: Array[Dictionary],
	bar_index: int,
	bar: Dictionary
) -> Dictionary:
	var tokens: Array[String] = []
	var chroma := PackedFloat32Array()
	chroma.resize(12)
	var bar_events: Array[Dictionary] = []
	for event in events:
		if int(event.get("bar_index", -1)) != bar_index:
			continue
		bar_events.append(event)
	bar_events.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return float(a.get("time_sec", 0.0)) < float(b.get("time_sec", 0.0))
	)
	for event in bar_events:
		var role := String(event.get("role", "UNKNOWN"))
		var layer := _role_layer_token(role)
		var metric := float(event.get("metric_position", 0.0))
		var slots_per_bar := maxi(int(bar.get("grid_divisions", 4)) * 4, 1)
		var slot := int(round(metric)) % slots_per_bar
		if slot < 0:
			slot += slots_per_bar
		tokens.append("%d:%s" % [slot, layer])
		var event_chroma: Variant = event.get("chroma", PackedFloat32Array())
		if typeof(event_chroma) == TYPE_PACKED_FLOAT32_ARRAY:
			var values: PackedFloat32Array = event_chroma
			var weight := clampf(float(event.get("salience", 0.3)), 0.1, 1.0)
			for bin_index in mini(12, values.size()):
				chroma[bin_index] += values[bin_index] * weight
	tokens.sort()
	var chroma_sum := 0.0
	for bin_index in 12:
		chroma_sum += chroma[bin_index]
	if chroma_sum > 1e-6:
		for bin_index in 12:
			chroma[bin_index] /= chroma_sum
	return {"tokens": tokens, "chroma": chroma}


static func _role_layer_token(role: String) -> String:
	if role in ["KICK", "SNARE", "HI_HAT", "CYMBAL", "DRUM", "PERCUSSION_ACCENT", "ENSEMBLE_ACCENT"]:
		return "D"
	if role in ["BASS", "RIFF"]:
		return "B"
	if role in ["MELODY", "LEAD", "VOCAL"]:
		return "M"
	if role in ["HARMONY", "PAD"]:
		return "H"
	return "X"


static func _motif_similarity(a: Dictionary, b: Dictionary) -> float:
	var tokens_a: Array = a["tokens"]
	var tokens_b: Array = b["tokens"]
	if tokens_a.is_empty() or tokens_b.is_empty():
		return 0.0
	var set_a := {}
	for token: Variant in tokens_a:
		set_a[String(token)] = true
	var intersection := 0
	for token: Variant in tokens_b:
		if set_a.has(String(token)):
			intersection += 1
	var union := set_a.size() + tokens_b.size() - intersection
	var rhythm_similarity := float(intersection) / float(maxi(union, 1))
	var chroma_similarity := _descriptor_cosine(a["chroma"], b["chroma"])
	var chroma_available := false
	for bin_index in 12:
		if float((a["chroma"] as PackedFloat32Array)[bin_index]) > 0.02:
			chroma_available = true
			break
	if not chroma_available:
		return rhythm_similarity
	return rhythm_similarity * 0.72 + chroma_similarity * 0.28


static func _apply_motif_roles(events: Array[Dictionary], motifs: Array[Dictionary]) -> void:
	if motifs.is_empty():
		return
	for event in events:
		var motif_id := int(event.get("motif_id", -1))
		if motif_id < 0:
			continue
		var role := String(event.get("role", "UNKNOWN"))
		var pitch := float(event.get("pitch", -1.0))
		var duration := float(event.get("duration_sec", 0.0))
		var harmonic := 1.0 - clampf(float(event.get("percussive_ratio", 0.0)), 0.0, 1.0)
		# Repeated, low-mid harmonic attacks with a clear pitch are riff material.
		if (
			role in ["MELODY", "HARMONY", "BASS"]
			and harmonic >= 0.50
			and pitch >= 36.0 and pitch <= 62.0
			and duration <= 0.68
			and float(event.get("repeatability", 0.0)) >= 0.45
		):
			event["role"] = "RIFF"
			event["source"] = "repeated_harmonic_riff"
			event["mapping_reason"] = "riff_accent"
			event["role_confidence"] = clampf(float(event.get("role_confidence", 0.5)) * 0.85 + 0.15, 0.15, 0.95)


# ---------------------------------------------------------------------------
# Adaptive focus planning
# ---------------------------------------------------------------------------

static func _plan_focus(
	events: Array[Dictionary],
	bars: Array[Dictionary],
	structure: Dictionary,
	phrases: Array[Dictionary],
	timing: Dictionary
) -> Dictionary:
	if phrases.is_empty():
		return {"phrases": [], "sections": []}
	var phrase_events: Array[Array] = []
	for phrase in phrases:
		var list: Array = []
		for event in events:
			if int(event.get("phrase_id", -1)) == int(phrase["phrase_id"]):
				list.append(event)
		phrase_events.append(list)
	var observations: Array[Dictionary] = []
	# Find phrase with maximum total event weight to normalize layer activity.
	var max_phrase_weight := 1e-4
	for list in phrase_events:
		var weight_sum := 0.0
		for event_v: Variant in list:
			weight_sum += float((event_v as Dictionary).get("salience", 0.2))
		max_phrase_weight = maxf(max_phrase_weight, weight_sum / float(maxi(list.size(), 1)))
	for index in phrases.size():
		var phrase: Dictionary = phrases[index]
		observations.append(
			_focus_observations(
				phrase_events[index],
				phrase,
				int(phrase["bar_count"]),
				max_phrase_weight
			)
		)

	# Smooth observations slightly across phrase boundaries; the Viterbi pass
	# then supplies hysteresis and minimum-duration persistence.
	var smoothed: Array[Dictionary] = []
	for index in observations.size():
		var merged := {}
		for state: String in FOCUS_STATES:
			var value := float(observations[index].get(state, 0.0))
			if index > 0:
				value += 0.12 * float(observations[index - 1].get(state, 0.0))
			if index + 1 < observations.size():
				value += 0.12 * float(observations[index + 1].get(state, 0.0))
			merged[state] = value / 1.24
		smoothed.append(merged)

	var state_count := FOCUS_STATES.size()
	var phrase_count := phrases.size()
	var dp_score: Array = []
	var dp_back: Array = []
	for index in phrase_count:
		var scores := PackedFloat32Array()
		scores.resize(state_count)
		scores.fill(-INF)
		var back := PackedInt32Array()
		back.resize(state_count)
		back.fill(0)
		var current_section := int((phrases[index] as Dictionary)["section_id"])
		for state_index in state_count:
			var state_name: String = FOCUS_STATES[state_index]
			var obs := float((smoothed[index] as Dictionary)[state_name])
			if index == 0:
				scores[state_index] = obs
				back[state_index] = state_index
				continue
			var previous_section := int((phrases[index - 1] as Dictionary)["section_id"])
			var section_changed := current_section != previous_section
			var best_previous := -INF
			var best_previous_index := 0
			for prev_index in state_count:
				var transition := 0.0
				if prev_index != state_index:
					transition = -0.025 if section_changed else -0.135
				# Short-lived oscillation guard: switching away and immediately
				# back costs extra, making focus feel intentional.
				if (
					index >= 2
					and prev_index != state_index
					and int(dp_back[index - 1][prev_index]) == state_index
				):
					transition -= 0.08
				var candidate := float(dp_score[index - 1][prev_index]) + obs + transition
				if candidate > best_previous:
					best_previous = candidate
					best_previous_index = prev_index
			scores[state_index] = best_previous
			back[state_index] = best_previous_index
		dp_score.append(scores)
		dp_back.append(back)
	var chosen_indices := PackedInt32Array()
	chosen_indices.resize(phrase_count)
	var best_final_score := -INF
	var best_final_index := 0
	for state_index in state_count:
		if float(dp_score[phrase_count - 1][state_index]) > best_final_score:
			best_final_score = float(dp_score[phrase_count - 1][state_index])
			best_final_index = state_index
	chosen_indices[phrase_count - 1] = best_final_index
	for index in range(phrase_count - 1, 0, -1):
		chosen_indices[index - 1] = int(dp_back[index][chosen_indices[index]])

	var phrase_plan: Array[Dictionary] = []
	for index in phrase_count:
		var phrase: Dictionary = phrases[index]
		var state_index := int(chosen_indices[index])
		var primary: String = FOCUS_STATES[state_index]
		var obs_map: Dictionary = observations[index]
		var secondary := ""
		var second_score := -INF
		for state: String in FOCUS_STATES:
			if state == primary:
				continue
			var value := float(obs_map.get(state, 0.0))
			if value > second_score:
				second_score = value
				secondary = state
		var confidence := clampf(
			float(obs_map.get(primary, 0.0))
			- (second_score if second_score > -INF else 0.0)
			+ float(timing.get("confidence", 0.0)) * 0.20,
			0.05,
			0.98
		)
		phrase_plan.append({
			"phrase_id": int(phrase["phrase_id"]),
			"section_id": int(phrase["section_id"]),
			"focus": primary,
			"secondary_focus": secondary,
			"pattern_family": String(FOCUS_PATTERN_FAMILY.get(primary, "hybrid")),
			"confidence": confidence,
			"scores": _compact_focus_scores(obs_map),
		})
		phrase["focus"] = primary
		phrase["secondary_focus"] = secondary
		phrase["pattern_family"] = String(FOCUS_PATTERN_FAMILY.get(primary, "hybrid"))
		phrase["focus_confidence"] = confidence

	var section_plans: Array[Dictionary] = []
	for section_v: Variant in structure["sections"]:
		var section: Dictionary = section_v
		var section_id := int(section["id"])
		var counts: Dictionary = {}
		var secondary_counts: Dictionary = {}
		var confidence_sum := 0.0
		var plan_count := 0
		for plan in phrase_plan:
			if int(plan["section_id"]) != section_id:
				continue
			var focus_key := String(plan["focus"])
			counts[focus_key] = int(counts.get(focus_key, 0)) + 1
			var secondary_key := String(plan["secondary_focus"])
			secondary_counts[secondary_key] = int(secondary_counts.get(secondary_key, 0)) + 1
			confidence_sum += float(plan["confidence"])
			plan_count += 1
		var dominant := _dominant_key(counts, "PULSE")
		var secondary := _dominant_key(secondary_counts, "")
		if secondary == dominant:
			secondary = ""
		var focus_plan_section := {
			"section_id": section_id,
			"focus": dominant,
			"secondary_focus": secondary,
			"pattern_family": String(FOCUS_PATTERN_FAMILY.get(dominant, "pulse")),
			"focus_confidence": confidence_sum / float(maxi(plan_count, 1)),
			"timing_mode": String(section["timing_mode"]),
			"timing_confidence": float(section["timing_confidence"]),
			"density_cap": _density_cap_for_focus(dominant, float(section["relative_energy"])),
			"accent_roles": _accent_roles_for_focus(dominant),
			"focus_history": counts,
		}
		section_plans.append(focus_plan_section)
		section["dominant_focus"] = dominant
	return {
		"phrases": phrase_plan,
		"sections": section_plans,
	}


static func _focus_observations(
	events: Array,
	phrase: Dictionary,
	bar_count: int,
	max_phrase_weight: float
) -> Dictionary:
	var scores := {}
	for state: String in FOCUS_STATES:
		scores[state] = 0.0
	if events.is_empty():
		scores["AMBIENT"] = 0.35
		scores["PULSE"] = 0.12
		return scores
	var role_weights := {}
	var total_weight := 0.0
	var percussive_weight := 0.0
	var sustained_weight := 0.0
	var pitch_classes := {}
	var distinct_beats := {}
	var phrase_start := float(phrase.get("start_sec", 0.0))
	for event_v: Variant in events:
		var event: Dictionary = event_v
		var weight := clampf(float(event.get("salience", 0.25)), 0.03, 1.0)
		var confidence := clampf(float(event.get("role_confidence", 0.5)), 0.25, 1.0)
		var weighted := weight * (0.55 + 0.45 * confidence)
		var role := String(event.get("role", "UNKNOWN"))
		role_weights[role] = float(role_weights.get(role, 0.0)) + weighted
		total_weight += weighted
		percussive_weight += weighted * float(event.get("percussive_ratio", 0.0))
		sustained_weight += weighted * clampf((float(event.get("duration_sec", 0.1)) - 0.30) / 1.2, 0.0, 1.0)
		var pitch_class := int(event.get("pitch_class", -1))
		if pitch_class >= 0:
			pitch_classes[pitch_class] = true
		var beat_key := int(floor((float(event.get("time_sec", phrase_start)) - phrase_start) / 0.25))
		distinct_beats[beat_key] = true
	if total_weight <= 1e-6:
		scores["AMBIENT"] = 0.35
		return scores
	var activity := clampf((total_weight / float(maxi(bar_count, 1))) / maxf(max_phrase_weight, 0.05), 0.0, 1.0)
	var beat_coverage := clampf(float(distinct_beats.size()) / float(maxi(bar_count * 4, 1)), 0.0, 1.0)
	for state: String in FOCUS_STATES:
		if state == "HYBRID":
			continue
		var role_set: Array = FOCUS_ROLE_SETS[state]
		var layer_weight := 0.0
		for role_v: Variant in role_set:
			layer_weight += float(role_weights.get(String(role_v), 0.0))
		var share := layer_weight / total_weight
		var specific_weight := layer_weight / maxf(total_weight, 1e-6)
		var score := share * 0.68 + activity * specific_weight * 0.22
		if state == "DRUMS":
			score += beat_coverage * 0.08
		elif state == "PULSE":
			# PULSE is a fallback interpretation for material whose only clear
			# content is a metric pulse; concrete drum/bass/melody layers win.
			score = share * 0.70 + activity * share * 0.16 + beat_coverage * 0.02
		elif state == "LEAD":
			score *= 0.93
		elif state == "VOCALS":
			score *= 0.70
		elif state == "AMBIENT":
			var low_density := clampf(1.0 - float(events.size()) / float(maxi(bar_count * 3, 1)), 0.0, 1.0)
			var harmonic_share := 1.0 - percussive_weight / total_weight
			var sustained_share := clampf(sustained_weight / total_weight, 0.0, 1.0)
			score = harmonic_share * 0.24 + low_density * 0.30 + sustained_share * 0.16 + share * 0.10
			if events.size() <= bar_count * 2 and harmonic_share >= 0.55 and percussive_weight / total_weight <= 0.30:
				score += 0.32
		elif state == "HARMONY":
			score += clampf(float(pitch_classes.size()) / 6.0, 0.0, 1.0) * 0.05
		scores[state] = clampf(score, 0.0, 1.25)
	# HYBRID is an intentional two-layer interaction, never a sum of everything.
	var sorted_states: Array[String] = []
	var hybrid_states: Array[String] = []
	for state: String in FOCUS_STATES:
		if state != "HYBRID":
			sorted_states.append(state)
			if state in ["DRUMS", "BASS", "MELODY", "LEAD", "HARMONY", "RIFF", "ENSEMBLE"]:
				hybrid_states.append(state)
	sorted_states.sort_custom(func(a: String, b: String) -> bool:
		return float(scores[a]) > float(scores[b])
	)
	hybrid_states.sort_custom(func(a: String, b: String) -> bool:
		return float(scores[a]) > float(scores[b])
	)
	var top_a := hybrid_states[0]
	var top_b := hybrid_states[1]
	var hybrid_score := (
		float(scores[top_a]) * 0.55
		+ float(scores[top_b]) * 0.45
	) * 0.86
	if (
		absf(float(scores[top_a]) - float(scores[top_b])) < 0.18
		and float(scores[top_b]) > 0.22
	):
		hybrid_score += 0.04
	scores["HYBRID"] = clampf(hybrid_score, 0.0, 1.25)
	return scores


static func _compact_focus_scores(scores: Dictionary) -> Dictionary:
	var ordered: Array[Dictionary] = []
	for state: String in FOCUS_STATES:
		ordered.append({"state": state, "score": float(scores.get(state, 0.0))})
	ordered.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return float(a["score"]) > float(b["score"])
	)
	var compact := {}
	for index in mini(4, ordered.size()):
		compact[String(ordered[index]["state"])] = snappedf(float(ordered[index]["score"]), 0.001)
	return compact


static func _dominant_key(counts: Dictionary, fallback: String) -> String:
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


static func _density_cap_for_focus(focus: String, relative_energy: float) -> float:
	var base := 1.0
	match focus:
		"AMBIENT", "HARMONY":
			base = 0.38
		"BASS", "PULSE":
			base = 0.70
		"MELODY", "LEAD", "VOCALS":
			base = 0.86
		"DRUMS", "RIFF", "ENSEMBLE":
			base = 1.0
		"HYBRID":
			base = 0.96
	return clampf(base * (0.78 + 0.28 * clampf(relative_energy, 0.0, 1.5)), 0.25, 1.15)


static func _accent_roles_for_focus(focus: String) -> Array[String]:
	var roles: Array[String] = []
	match focus:
		"DRUMS":
			roles = ["KICK", "SNARE", "PERCUSSION_ACCENT"]
		"BASS":
			roles = ["BASS", "KICK", "HARMONY"]
		"MELODY", "LEAD":
			roles = ["MELODY", "LEAD", "HARMONY"]
		"VOCALS":
			roles = ["VOCAL", "MELODY"]
		"HARMONY", "AMBIENT":
			roles = ["PAD", "HARMONY", "MELODY"]
		"RIFF":
			roles = ["RIFF", "KICK", "SNARE"]
		"ENSEMBLE":
			roles = ["ENSEMBLE_ACCENT", "PERCUSSION_ACCENT", "KICK", "SNARE"]
		"PULSE":
			roles = ["MUSICAL_PULSE", "KICK", "SNARE"]
		_:
			roles = ["KICK", "SNARE", "MELODY", "BASS", "ENSEMBLE_ACCENT"]
	return roles


# ---------------------------------------------------------------------------
# Unified musical skeleton
# ---------------------------------------------------------------------------

static func _build_skeleton(
	events: Array[Dictionary],
	bars: Array[Dictionary],
	structure: Dictionary,
	phrases: Array[Dictionary],
	focus_plan: Dictionary,
	motifs: Array[Dictionary]
) -> Array[Dictionary]:
	var phrase_lookup := {}
	for entry in focus_plan.get("phrases", []):
		phrase_lookup[int((entry as Dictionary)["phrase_id"])] = entry
	var skeleton: Array[Dictionary] = []
	for event in events:
		var phrase_id := int(event.get("phrase_id", 0))
		var plan: Dictionary = phrase_lookup.get(phrase_id, {})
		var focus := String(plan.get("focus", "PULSE"))
		var secondary := String(plan.get("secondary_focus", ""))
		var focus_match := _focus_match_for_event(event, focus, secondary)
		var intrinsic := clampf(float(event.get("salience", 0.2)), 0.0, 1.0)
		var role_confidence := clampf(float(event.get("role_confidence", 0.5)), 0.0, 1.0)
		var repeatability := clampf(float(event.get("repeatability", 0.0)), 0.0, 1.0)
		var metric_bonus := 0.0
		var beat_fraction := float(event.get("beat_fraction", 0.5))
		if beat_fraction <= 0.12 or beat_fraction >= 0.88:
			metric_bonus = 0.10
		elif absf(beat_fraction - 0.5) <= 0.10:
			metric_bonus = 0.04
		var salience := clampf(
			intrinsic * 0.48
			+ focus_match * 0.27
			+ role_confidence * 0.11
			+ repeatability * 0.07
			+ metric_bonus,
			0.0,
			1.0
		)
		if String(event.get("role", "")) == "UNKNOWN":
			salience *= 0.62
		if String(event.get("timing_mode", "")) == "onset_anchored":
			salience += 0.03
			salience = minf(salience, 1.0)
		var tier := _tier_for_salience(salience)
		event["salience_class"] = ["ESSENTIAL", "PRIMARY", "SECONDARY", "ORNAMENT", "BACKGROUND"][tier]
		if float(event.get("confidence", 1.0)) < 0.35:
			event["salience_class"] = "UNCERTAIN"
		var anchor_id := skeleton.size()
		event["skeleton_salience"] = salience
		event["skeleton_tier"] = tier
		event["anchor_id"] = anchor_id
		event["focus_match"] = focus_match
		event["mapping_reason"] = _skeleton_mapping_reason(event, focus)
		skeleton.append({
			"anchor_id": anchor_id,
			"event_id": int(event.get("id", anchor_id)),
			"time_sec": float(event.get("time_sec", 0.0)),
			"grid_time_sec": float(event.get("grid_position_sec", event.get("time_sec", 0.0))),
			"duration_sec": float(event.get("duration_sec", 0.0)),
			"role": String(event.get("role", "UNKNOWN")),
			"focus_match": focus_match,
			"salience": salience,
			"confidence": role_confidence,
			"tier": tier,
			"section_id": int(event.get("section_id", 0)),
			"phrase_id": phrase_id,
			"motif_id": int(event.get("motif_id", -1)),
			"bar_index": int(event.get("bar_index", 0)),
			"beat_position": float(event.get("beat_position", 0.0)),
			"metric_position": float(event.get("metric_position", 0.0)),
			"timing_mode": String(event.get("timing_mode", "grid")),
			"quantization_error_sec": float(event.get("quantization_error_sec", 0.0)),
			"repeatability": repeatability,
			"accent": salience >= 0.62 or bool(event.get("beat_aligned", false)),
			"sustain": float(event.get("duration_sec", 0.0)) >= 0.36
				and (1.0 - float(event.get("percussive_ratio", 0.0))) >= 0.35,
			"mapping_reason": String(event["mapping_reason"]),
			"pitch": float(event.get("pitch", -1.0)),
			"register": String(event.get("register", "unknown")),
		})
	skeleton.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var at := float(a["time_sec"])
		var bt := float(b["time_sec"])
		if is_equal_approx(at, bt):
			return int(a["anchor_id"]) < int(b["anchor_id"])
		return at < bt
	)
	for index in skeleton.size():
		var anchor: Dictionary = skeleton[index]
		anchor["anchor_id"] = index
		var event_id := int(anchor["event_id"])
		if event_id >= 0 and event_id < events.size():
			events[event_id]["anchor_id"] = index
	# Store phrase/section summary annotations for generator planning.
	for phrase in phrases:
		var phrase_id := int(phrase["phrase_id"])
		var anchor_count := 0
		var strong_count := 0
		var motif_counts := {}
		for anchor in skeleton:
			if int(anchor["phrase_id"]) != phrase_id:
				continue
			anchor_count += 1
			if int(anchor["tier"]) <= 1:
				strong_count += 1
			var motif_id := int(anchor["motif_id"])
			if motif_id >= 0:
				motif_counts[motif_id] = int(motif_counts.get(motif_id, 0)) + 1
		phrase["anchor_count"] = anchor_count
		phrase["strong_anchor_count"] = strong_count
		phrase["motif_ids"] = motif_counts.keys()
	return skeleton


static func _focus_match_for_event(event: Dictionary, focus: String, secondary: String) -> float:
	var role := String(event.get("role", "UNKNOWN"))
	var primary_roles: Array = FOCUS_ROLE_SETS.get(focus, [])
	var secondary_roles: Array = FOCUS_ROLE_SETS.get(secondary, [])
	if focus == "HYBRID":
		# HYBRID emphasizes the two strongest layers; kick/snare remain core
		# rhythmic support while unrelated layers stay at secondary weight.
		if role in ["KICK", "SNARE"]:
			return 0.82
		if role in primary_roles:
			return 0.72
		if role in ["BASS", "MELODY", "LEAD", "RIFF"]:
			return 0.58
		return 0.26
	if role in primary_roles:
		return 1.0
	if secondary != "" and role in secondary_roles:
		return 0.66
	if focus == "DRUMS" and role in ["BASS", "ENSEMBLE_ACCENT"]:
		return 0.44
	if focus in ["MELODY", "LEAD"] and role in ["HARMONY", "BASS"]:
		return 0.45
	if focus in ["HARMONY", "AMBIENT"] and role in ["MELODY", "BASS"]:
		return 0.52
	return 0.22


static func _tier_for_salience(salience: float) -> int:
	if salience >= 0.78:
		return 0
	if salience >= 0.60:
		return 1
	if salience >= 0.43:
		return 2
	if salience >= 0.28:
		return 3
	return 4


static func _skeleton_mapping_reason(event: Dictionary, focus: String) -> String:
	var role := String(event.get("role", "UNKNOWN"))
	var reason := String(event.get("mapping_reason", "uncertain_event"))
	if focus == "AMBIENT" and role in ["PAD", "HARMONY"]:
		return "harmonic_sustain"
	if focus in ["MELODY", "LEAD"] and role in ["MELODY", "LEAD"]:
		return "melodic_phrase_accent"
	if focus == "RIFF" and role == "RIFF":
		return "motif_repeat" if int(event.get("motif_id", -1)) >= 0 else "riff_accent"
	if bool(event.get("beat_aligned", false)) and reason == "uncertain_event":
		return "rhythmic_pulse"
	return reason


static func _skeleton_summary(skeleton: Array[Dictionary]) -> Dictionary:
	var tiers := [0, 0, 0, 0, 0]
	var roles := {}
	var motif_anchor_count := 0
	for anchor in skeleton:
		var tier := clampi(int(anchor["tier"]), 0, 4)
		tiers[tier] += 1
		var role := String(anchor["role"])
		roles[role] = int(roles.get(role, 0)) + 1
		if int(anchor["motif_id"]) >= 0:
			motif_anchor_count += 1
	return {
		"anchor_count": skeleton.size(),
		"tiers": {
			"essential": tiers[0],
			"core": tiers[1],
			"support": tiers[2],
			"detail": tiers[3],
			"ornament": tiers[4],
		},
		"role_counts": roles,
		"motif_anchor_count": motif_anchor_count,
	}


static func _event_role_counts(events: Array[Dictionary]) -> Dictionary:
	var counts := {}
	for event in events:
		var role := String(event.get("role", "UNKNOWN"))
		counts[role] = int(counts.get(role, 0)) + 1
	return counts


static func _annotate_event_links(
	events: Array[Dictionary],
	skeleton: Array[Dictionary]
) -> void:
	for index in events.size():
		var event: Dictionary = events[index]
		var role := String(event.get("role", "UNKNOWN"))
		var time_sec := float(event.get("time_sec", 0.0))
		var links: Array[int] = []
		for offset: int in [-1, 1]:
			var other_index: int = index + offset
			if other_index < 0 or other_index >= events.size():
				continue
			var other: Dictionary = events[other_index]
			if absf(float(other.get("time_sec", 0.0)) - time_sec) > 0.42:
				continue
			if String(other.get("role", "UNKNOWN")) == role:
				links.append(int(other.get("id", other_index)))
		event["linked_event_ids"] = links
		# Keep the event dictionary compact for JSON caches.
		if event.has("role_scores"):
			event["role_scores"] = event["role_scores"]


static func strongest_focus_role_weights(focus: String) -> Array[String]:
	var result: Array[String] = []
	for role_v: Variant in FOCUS_ROLE_SETS.get(focus, []):
		result.append(String(role_v))
	return result
