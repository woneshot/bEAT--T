extends "res://tests/mapping_suite.gd"

const Layout = preload("res://scripts/gameplay/scan_layout.gd")
const Board = preload("res://scenes/ui/active_scan.tscn")


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var scan = Board.instantiate()
	root.add_child(scan)
	await process_frame
	var frame = scan.frame
	check(frame.session != null and frame.session.notes.size() == scan.preview_notes.size(), "F6 shows a chart without loading music")
	check(frame.active_locks[0].time_sec < 0.5 and frame.down[1], "Lock and timed answer")
	var width := float(scan.field.size.x)
	var start := float(frame.lock_progress(frame.active_locks[0]))
	scan.preview_time = 1.05
	check(frame.lock_progress(frame.active_locks[0]) > start and not frame.down[1], "The ring continues through a turn")
	scan.preview_time = 2.01
	check(frame.active_locks[0].is_empty() and frame.next[0] and frame.next[1], "The next pair has two free lanes")
	scan.note_radius = 44
	scan.edge_padding = 23
	scan.field.size = Vector2(width * 0.75, 606)
	await process_frame
	check(frame.top == 67 and frame.bottom == 539 and frame.half == width * 0.375, "Edited geometry drives the exact scan")
	for note in frame.session.notes:
		var pos: Vector2 = frame.note_screen_position(note, frame.session.timeline)
		check(frame.rect.grow(-frame.radius).has_point(pos), "Preview respects the resized field")
	scan.preview_time = 3.38
	check(frame.down[0] and frame.down[1], "Preview two timed holds")
	scan.preview_time = 0.53
	check(frame.down[0] and not frame.down[1], "Scrub backward without stale judgments")
	var layout := Layout.new()
	var timeline := ScanTimeline.new([{"start_sec": 0.0, "end_sec": 1.0}, {"start_sec": 1.0, "end_sec": 2.0}])
	check(timeline.pass_index_for_time(0.99949) == 0 and timeline.pass_index_for_time(0.9995) == 1, "Half millisecond turn convention")
	var turn := [hit(0.95, 0), hit(1.05, 0), hit(1.05, 1)]
	var before := turn.duplicate(true)
	var projection := layout.project(turn, timeline, "extra")
	var xs: PackedFloat32Array = projection.positions
	check(turn == before and is_equal_approx(xs[1] + xs[2], 1200.0), "Move both halves without modifying the music")
	check(absf(xs[0] - xs[1]) >= 91.99, "Same y on two passes remains clear")
	var local := [hit(0.05, 0, 0.2), hit(0.6, 0)]
	var a := layout.project(local, timeline, "low")
	check(a.positions[0] == a.positions[1], "A short tail does not consume a whole column")
	local[0].pattern = "lock"
	var b := layout.project(local, timeline, "low")
	check(absf(b.positions[0] - b.positions[1]) >= 91.99, "Automatic rail reserves full height")
	check(Layout.readable_time("extra") < Layout.readable_time("mid"), "Measure the real approach ramp")
	for level: String in Settings.DIFFICULTIES:
		var visible_at := Layout.readable_time(level)
		var progress := 1.0 - visible_at / float(Settings.NOTE_LEAD[level])
		check(absf(Layout.alpha(level, progress) - 0.25) < 0.01, "Visible threshold uses the same opacity as play")
	scan.queue_free()
	await process_frame
	finish("SCAN LAYOUT")
