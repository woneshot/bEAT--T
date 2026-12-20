extends SceneTree

const Hands = preload("res://scripts/gameplay/hand_planner.gd")
const Timing = preload("res://scripts/gameplay/tap_timing.gd")


# Replay identical pre-optimizer maps, without decoding or generating a new one.
func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.is_empty():
		quit(1)
		return
	var cases := []
	for path in args:
		var raw: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(path))
		for key: String in raw.charts:
			if not key.get_slice("/", 0) in ["high", "extra"] or not key.get_slice("/", 1) in ["fast", "extra"]:
				continue
			var ns := []
			for row: Array in raw.charts[key].notes:
				ns.append({"time_sec": row[0], "lane": int(row[1]), "duration_sec": row[2],
					"type": "hold" if row[2] > 0.0 else "tap", "pattern": row[3],
					"motif_id": row[5], "role": row[8], "phrase_id": int(row[6]) >> 2})
			var beat := 60.0 / float(raw.bpm)
			Timing.match_peaks(ns, raw.attacks, beat)
			cases.append([ns, {"double_interval_ms": 145 if key.begins_with("extra/") else 170}, beat])
	print("width,maps,windows,changed,weighted_gain,ms_per_map")
	for width in [1, 2, 4, 8, 16]:
		var us := 0
		var windows := 0
		var changed := 0
		var gain := Vector4.ZERO
		for item: Array in cases:
			var notes: Array = item[0].duplicate(true)
			var start := Time.get_ticks_usec()
			var stats := Hands.optimize(notes, item[1], item[2], width)
			us += Time.get_ticks_usec() - start
			windows += int(stats.windows)
			changed += int(stats.changed)
			var g: Dictionary = stats.gain
			gain += Vector4(g.voice, g.transition, g.effort, g.motif)
		print("%d,%d,%d,%d,%.3f,%.3f" % [width, cases.size(), windows, changed, gain.dot(Hands.WEIGHTS),
			us / (1000.0 * maxi(1, cases.size()))])
	quit()
