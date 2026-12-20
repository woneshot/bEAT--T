extends "res://tests/mapping_suite.gd"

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
	scan.queue_free()
	await process_frame
	finish("SCAN LAYOUT")
