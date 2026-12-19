extends SceneTree

# Measure the PCM crossing at the output of AudioStreamPlayer, before device latency.
const Main = preload("res://scenes/main/main.tscn")
const Analyzer = preload("res://scripts/audio/audio_analyzer.gd")
var game
var capture := AudioEffectCapture.new()


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var manifest := OS.get_cmdline_user_args()[0]
	var files: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(manifest))
	var report := {}
	game = Main.instantiate()
	root.add_child(game)
	await process_frame
	await process_frame
	game.set_process(false)
	game._offset_ms = 0.0
	game._hub.record_video.button_pressed = false
	capture.buffer_length = 3.0
	AudioServer.add_bus()
	var bus := AudioServer.bus_count - 1
	AudioServer.set_bus_name(bus, "Audit")
	AudioServer.add_bus_effect(bus, capture)
	AudioServer.set_bus_mute(bus, true)
	game._audio.bus = "Audit"
	for label: String in files:
		print("Playback ", label)
		var path: String = files[label]
		var result: Dictionary = game._calculate_worker(path, {"difficulty": "extra", "speed": "extra", "seed": 101})
		if not result.ok or not game._select_custom_track_file(path) or not game._ensure_audio_stream():
			quit(1)
			return
		game._chart = result.chart
		var row := {"rate": AudioServer.get_mix_rate(), "driver": AudioServer.get_driver_name(),
			"latency": AudioServer.get_output_latency(), "decoded": _crossings(path), "windows": []}
		# Same play(from_position) call as training. Restart through the full-song path.
		for start: float in [0.0, 91.35, 180.1, 0.0]:
			if start == 0.0:
				game._start_game()
			else:
				game._prepare_play(game._chart, start)
			capture.clear_buffer()
			game._begin_playback()
			var sample := await _window(start, 1.42 if start == 0 else 0.86)
			row.windows.append(sample)
			if row.windows.size() == 1:
				game._pause_game()
				var frozen: float = game._sync_song_clock()
				await create_timer(0.16).timeout
				row.pause_delta = game._sync_song_clock() - frozen
				capture.clear_buffer()
				game._resume_game()
				row.resume = await _window(frozen, 0.85)
			game._audio.stop()
			await create_timer(0.07).timeout
		report[label] = row
		game._go_to_menu()
	var out := FileAccess.open(manifest.get_base_dir().path_join("playback.json"), FileAccess.WRITE)
	out.store_string(JSON.stringify(report, "", true, true))
	out.close()
	game.queue_free()
	await process_frame
	AudioServer.remove_bus(bus)
	quit()


func _window(start: float, length: float) -> Dictionary:
	# The effect also records silence while the next analysis is running.
	var discarded_before := capture.get_discarded_frames()
	var deadline := Time.get_ticks_msec() + 5000
	var last := start
	var backwards := 0
	while last < start + length and Time.get_ticks_msec() < deadline:
		await process_frame
		var current: float = game._sync_song_clock()
		backwards += int(current < last)
		last = current
	AudioServer.lock()
	var position: float = game._audio.get_playback_position()
	var block := capture.get_buffer(capture.get_frames_available())
	AudioServer.unlock()
	var times := []
	var rate := AudioServer.get_mix_rate()
	for i in block.size():
		var t := position - (block.size() - i) / rate
		if absf(block[i].x) > 0.2 and (times.is_empty() or t - times.back() > 0.1):
			times.append(t)
	return {"start": start, "end": last, "backwards": backwards, "crossings": times,
		"position": position, "discarded": capture.get_discarded_frames() - discarded_before}


func _crossings(path: String) -> Array:
	var samples: PackedFloat32Array
	var rate: float
	if path.ends_with(".wav"):
		var bytes := FileAccess.get_file_as_bytes(path)
		var wav := Analyzer._parse_wav(bytes)
		var stride := ceili(wav.sample_rate / Analyzer.TARGET_ANALYSIS_RATE)
		samples = Analyzer._decode_mono(wav, bytes, stride).samples
		rate = float(wav.sample_rate) / stride
	else:
		var decoded := Analyzer._decode_godot_stream(path, path.get_extension(), -1.0)
		samples = decoded.samples
		rate = decoded.analysis_rate
	var times := []
	var i := 0
	while i < samples.size():
		if absf(samples[i]) > 0.2:
			times.append(i / rate)
			i += int(rate * 0.1)
		else:
			i += 1
	return times
