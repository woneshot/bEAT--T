extends RefCounted

# Experimental 1–15 estimate. Measure the finished performance, independent
# of the requested difficulty label, track name, audio gain or genre.
const VERSION := 1


static func measure(notes: Array, strain: Dictionary, sight: Dictionary) -> Dictionary:
	var count := maxi(1, notes.size())
	var last := [-INF, -INF]
	var rapid := 0
	var timed := 0
	var handoffs := 0
	for n: Dictionary in notes:
		var lane := int(n.lane)
		rapid += int(n.time_sec - last[lane] < 0.235)
		timed += int(n.duration_sec > 0.0 and n.get("pattern") != "lock")
		handoffs += int(n.get("transfer_role") == "out")
		last[lane] = n.time_sec
	var peak := float(strain.short_term_fatigue)
	var sustained := float(strain.long_term_fatigue)
	var hands := 0.43 * peak + 0.51 * sustained + 0.28 * float(strain.nps)
	var complex_hits: float = 1.8 * strain.independent + 1.3 * strain.chords + 1.15 * timed + 1.3 * handoffs
	var execution := 2.1 * minf(1.0, (complex_hits + 1.5 * rapid + 0.55 * strain.syncopation_candidates) / count)
	var response := clampf((1.02 - sight.readable_sec) / 0.58, 0.0, 1.0)
	var turns := clampf((sight.turn_rate - 0.55) / 2.0, 0, 1)
	var crowd := minf(1.0, (sight.jumps + sight.near_rows + 3.0 * sight.close) * 5.0 / count)
	var reading := (0.52 * response + 0.68 * turns + 0.7 * crowd) * minf(1.0, peak / 6.0)
	var score := hands + execution + reading
	return {"version": VERSION, "level": clampi(roundi(score), 1, 15), "score": snappedf(score, 0.01),
		"hands": snappedf(hands, 0.01), "coordination": snappedf(execution, 0.01),
		"reading": snappedf(reading, 0.01), "rapid": rapid, "timed_releases": timed}
