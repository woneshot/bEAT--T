extends "res://tests/mapping_suite.gd"

const Phrases = preload("res://scripts/audio/phrase_memory.gd")
const Memory = preload("res://scripts/gameplay/performance_memory.gd")


func _initialize() -> void:
	var events := []
	var ids := PackedInt32Array()
	for i in 8:
		var e := event(4.0 + i * 0.5, "MELODY")
		e.pitch += [0, 3, 5, 7, 8, 7, 5, 0][i]
		events.append(e)
		ids.append(i)
	var a := {"start_sec": 4.0, "end_sec": 8.0, "event_indices": ids, "repeat_of": -1}
	var b := {"start_sec": 12.0, "end_sec": 16.0, "event_indices": PackedInt32Array(range(8, 16)),
		"repeat_of": 0, "repeat_kind": "EXACT_REPEAT", "phrase_id": 1, "section_id": 1}
	var ref := Phrases.fingerprint(events, a)
	for kind in ["EXACT_REPEAT", "TRANSPOSED_REPEAT", "TIMESTRETCHED_REPEAT", "VARIATION", "RHYTHMIC_REPEAT"]:
		var changed := events.duplicate(true)
		for i in 8:
			match kind:
				"TRANSPOSED_REPEAT": changed[i].pitch += 5
				"TIMESTRETCHED_REPEAT": changed[i].time_sec *= 1.2
				"VARIATION": changed[7].salience = 0.25
				"RHYTHMIC_REPEAT": changed[i].pitch += i % 3
		var info := Phrases.compare(ref, Phrases.fingerprint(changed, a))
		check(info.repeat_kind == kind, "Phrase classification " + kind)
	check(Phrases.compare(ref, ref.slice(0, 6)).repeat_kind == "PARTIAL_REPEAT", "Partial phrase")
	var noise := ref.duplicate(true)
	for note in noise:
		note.role = "HI_HAT"
	check(Phrases.compare(ref, noise).is_empty(), "Equal length is insufficient")
	check(Phrases.boundaries([{"event_count": 0}, {"event_count": 3}, {"event_count": 4},
		{"event_count": 0}], 0, 4, 4) == PackedInt32Array([0, 1, 3, 4]), "Exclude empty lead and tail")
	for i in 8:
		var e: Dictionary = events[i].duplicate()
		e.time_sec += 8.0
		e.bar_index += 4
		events.append(e)
	var source := [hit(4, 0, 0.7, 0), hit(4.5, 1, 0, 1), hit(5, 0, 0, 2),
		hit(6.5, 0, 0, 5), hit(6.5, 1, 0, 5), hit(7, 1, 0, 6)]
	source[2].accent = true
	var target := [hit(12, 1, 0, 8), hit(13.5, 0, 0, 11), hit(15.5, 1, 0, 15)]
	var options := Settings.PATTERN_OPTIONS.duplicate()
	var analysis := {"events": events, "musical_structure": {"phrases": [a, b]}, "duration_sec": 18.0}
	var notes := source + target
	var stats := Memory.apply(notes, analysis, options, 0.5)
	check(stats.replayed == 1 and notes.size() == 2 * source.size(), "Remember internal pauses and chords")
	for i in mini(source.size(), notes.size() - source.size()):
		var copy: Dictionary = notes[i + source.size()]
		check(copy.source_event_index == source[i].source_event_index + 8 and copy.phrase_id == 1,
			"Source index belongs to the current occurrence")
		for field in ["accent", "lane", "duration_sec", "x_offset"]:
			check(copy[field] == source[i][field], "Retain " + field)
		check(copy.time_sec == source[i].time_sec + 8.0, "Timing anchored to the return")
	check(not Memory._fits([hit(11.3, 0, 1.0)], [hit(12, 0)], [], 0, options, 0.5), "Prior hold")
	check(not Memory._fits([], [hit(12, 0, 1.0)], [hit(13.05, 0)], 0, options, 0.5), "Following tap")
	b.repeat_kind = "VARIATION"
	b.prefix_events = 6
	var varied := Memory._recall(source, target, events, a, b, 18)
	check(not varied.is_empty() and varied[-1].time_sec == 15.5, "Do not overwrite a new cadence")
	var shifted := ref.duplicate(true)
	for e in shifted:
		e.time += 8.0
	shifted.remove_at(2)
	var offset := b.duplicate()
	offset.bar_count = 2
	offset.event_indices.remove_at(2)
	a.bar_count = 2
	var aligned := Phrases.align(ref, shifted, a, offset)
	check(aligned.links.size() == 7 and aligned.links[11] == 3, "Ignore one absent hit without shifting later attacks")
	var singles := [hit(4, 0, 0, 0), hit(4.5, 1, 0, 1), hit(5, 0, 0, 2)]
	var response := [hit(12, 1, 0, 8), hit(12.51, 0, 0, 9), hit(13, 1, 0, 10)]
	var echo := Memory._echo(singles, response, {8: 0, 9: 1, 10: 2})
	check(echo.size() == 3 and echo[1].lane == 1 and echo[1].time_sec == 12.51, "Keep local timing")
	check(response[1].lane == 0, "Do not mutate rejected candidates")
	finish("MOTIFS")
