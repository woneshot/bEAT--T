extends "res://tests/mapping_suite.gd"

const Arrangement = preload("res://scripts/audio/arrangement.gd")


func _initialize() -> void:
	var anchors := []
	var events := []
	for i in 5:
		var t: float = [4.01, 4.07, 5.0, 5.5, 6.0][i]
		var e := event(t)
		e.energy = 0.1 if i == 1 else 0.8
		events.append(e)
		anchors.append({"time_sec": t, "grid_time_sec": snappedf(t, 0.125), "anchor_id": i,
			"role": e.role, "pitch": 60, "register": "mid", "tier": 1, "salience": 0.8,
			"focus_match": 1.0 if i < 3 else 0.25, "motif_id": -1, "bar_index": 2, "phrase_id": 0,
			"accent": i == 3, "sustain": false, "timing_mode": "grid"})
	Arrangement.score(anchors, events, [[4.0, 0.94], [4.07, 0.97]], [{"focus": "DRUMS"}])
	check(anchors[0].layer == 0, "Spectral support promotes a shared accent")
	check(anchors[1].masked and anchors[1].layer > 0, "A masked follow-up is not a core accent")
	check(anchors[2].layer == 1 and anchors[3].layer == 2, "Differentiate lead from response")
	check(Arrangement.bias(3, 0.8, "low") < Arrangement.bias(3, 0.8, "high"), "Ornaments follow level")
	var options := Settings.PATTERN_OPTIONS.duplicate()
	options.difficulty = "extra"
	var base := [{"time": 3.5, "duration": 0.0}, {"time": 4.5, "duration": 0.0}]
	var groups := base.duplicate(true)
	Arrangement.weave(groups, anchors.slice(0, 2), options, 0.5, 7.0, 0.125)
	check(groups.size() == 3 and groups[1].time == 4.0, "Restore the supported beat on a reliable grid")
	check(groups[1].source_event_index == 0 and groups[1].role == "KICK", "Explain the new tap")
	groups = base.duplicate(true)
	groups[0].duration = 0.6
	check(Arrangement.weave(groups, anchors.slice(0, 2), options, 0.5, 7.0).recovered == 0, "Protect held keys")
	groups = base.duplicate(true)
	groups[1].pattern = "transfer"
	check(Arrangement.weave(groups, anchors.slice(0, 2), options, 0.5, 7.0).recovered == 0, "Protect transfers")
	groups = base.duplicate(true)
	anchors[0].timing_mode = "onset_anchored"
	Arrangement.weave(groups, anchors.slice(0, 2), options, 0.5, 7.0)
	check(groups.size() == 3 and groups[1].time == 4.01, "Preserve off-grid phrasing")
	check(Arrangement.weave(groups, [], options, 0.5, 7.0).recovered == 0, "Do not fill silence")
	finish("ARRANGEMENT")
