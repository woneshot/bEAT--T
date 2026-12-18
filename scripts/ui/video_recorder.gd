extends RefCounted

## Captures only the game viewport. The original song is muxed locally, without
## touching a microphone or desktop audio. A bounded queue protects gameplay.
const DIRECTORY := "user://Recordings"
const FPS := 30
var path := ""
var status := ""
var capturing := false
var _worker := Thread.new()
var _mutex := Mutex.new()
var _signal := Semaphore.new()
var _queue := []
var _next_frame := 0
var _origin := 0.0
var _speed := 1.0


static func open_folder() -> void:
	var folder := ProjectSettings.globalize_path(DIRECTORY)
	if DirAccess.make_dir_recursive_absolute(folder) == OK:
		OS.shell_open(folder)


func start(song: String, title: String, origin: float, speed: float) -> void:
	var folder := ProjectSettings.globalize_path(DIRECTORY)
	if DirAccess.make_dir_recursive_absolute(folder) != OK:
		status = "CANNOT CREATE RECORDINGS FOLDER"
		return
	var stamp := Time.get_datetime_string_from_system().replace(":", "-")
	var name := "%s-%d %s.mp4" % [stamp, Time.get_ticks_msec(), title.validate_filename().left(64)]
	path = folder.path_join(name)
	_origin = origin
	_speed = speed
	var args := PackedStringArray([
		"-hide_banner", "-nostdin", "-loglevel", "error", "-n",
		"-f", "rawvideo", "-pixel_format", "rgba", "-video_size", "1280x720",
		"-framerate", str(FPS), "-i", "pipe:0",
		"-ss", str(origin), "-i", ProjectSettings.globalize_path(song),
		"-map", "0:v:0", "-map", "1:a:0", "-c:v", "libx264", "-preset", "veryfast",
		"-crf", "18", "-pix_fmt", "yuv420p", "-threads", "4",
		"-af", "aresample=48000,asetrate=%d,aresample=48000,apad" % roundi(48000 * speed),
		"-c:a", "aac", "-b:a", "192k", "-shortest", "-movflags", "+faststart", path
	])
	if _worker.start(_encode.bind(args)) == OK:
		capturing = true
		status = "REC"
	else:
		status = "RECORDER UNAVAILABLE"


func capture(viewport: Viewport, song_time: float, result: bool) -> void:
	if not capturing:
		return
	var frame := maxi(0, floori((song_time - _origin) * FPS / _speed))
	if frame < _next_frame and not result:
		return
	_mutex.lock()
	var full := _queue.size() >= 3
	_mutex.unlock()
	if full and not result:
		return
	var image := viewport.get_texture().get_image()
	if image == null or image.is_empty():
		return
	# Duplicate frames at the encoder when render FPS drops below 30.
	var copies := maxi(1, frame - _next_frame + 1) + (FPS * 2 if result else 0)
	_next_frame = frame + 1
	_mutex.lock()
	_queue.append([image, copies])
	_mutex.unlock()
	_signal.post()
	if result:
		stop()


func stop() -> void:
	if capturing:
		capturing = false
		status = "SAVING VIDEO"
		_mutex.lock()
		_queue.append([])
		_mutex.unlock()
		_signal.post()


func poll(wait := false) -> void:
	if _worker.is_started() and (wait or not _worker.is_alive()):
		capturing = false
		status = _worker.wait_to_finish()
		_queue.clear()


func _encode(args: PackedStringArray) -> String:
	var pipe := OS.execute_with_pipe("ffmpeg", args)
	if pipe.is_empty():
		return "VIDEO FAILED  /  CHECK FFMPEG"
	var stream: FileAccess = pipe.stdio
	var failed := false
	while not failed:
		_signal.wait()
		_mutex.lock()
		var item: Array = _queue.pop_front()
		_mutex.unlock()
		if item.is_empty():
			break
		var image: Image = item[0]
		image.convert(Image.FORMAT_RGBA8)
		if image.get_size() != Vector2i(1280, 720):
			image.resize(1280, 720, Image.INTERPOLATE_BILINEAR)
		var pixels := image.get_data()
		for i in int(item[1]):
			if not stream.store_buffer(pixels):
				failed = true
				break
	stream.close()
	while OS.is_process_running(pipe.pid):
		OS.delay_msec(20)
	if failed or OS.get_process_exit_code(pipe.pid) != 0 or not FileAccess.file_exists(path):
		return "VIDEO FAILED  /  CHECK FFMPEG AND AUDIO"
	return "VIDEO SAVED"
