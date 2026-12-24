extends RefCounted

# One encoder per Solo attempt. Only the main thread touches the viewport.
# Keep one pending image so a slow encoder cannot accumulate a run in memory.
const FPS := 30
const SIZE := Vector2i(1280, 720)
const CLOSE_TIMEOUT_MS := 5000

var _base: String
var _started_ms: int
var _process := {}
var _worker := Thread.new()
var _lock := Mutex.new()
var _pending: Image
var _slot := -1
var _stop_at := -1
var _captured := 0

func begin(base: String, started_ms: int) -> bool:
	_base = base
	_started_ms = started_ms
	if FileAccess.file_exists(base + ".mp4") or FileAccess.file_exists(base + ".partial.mp4"):
		return false
	var ffmpeg := OS.get_environment("FFMPEG")
	if ffmpeg.is_empty():
		ffmpeg = "ffmpeg.exe" if OS.get_name() == "Windows" else "ffmpeg"
	# No desktop or audio devices. Keep stderr quiet so its pipe cannot fill.
	_process = OS.execute_with_pipe(ffmpeg, PackedStringArray([
		"-hide_banner", "-loglevel", "quiet", "-nostdin", "-n",
		"-f", "rawvideo", "-pixel_format", "rgba", "-video_size", "%dx%d" % [SIZE.x, SIZE.y],
		"-framerate", str(FPS), "-i", "pipe:0", "-an", "-c:v", "libx264",
		"-preset", "veryfast", "-threads", "3", "-crf", "21", "-pix_fmt", "yuv420p", "-bf", "0",
		"-g", str(FPS * 2), "-movflags", "+frag_keyframe+empty_moov+default_base_moof",
		ProjectSettings.globalize_path(base + ".partial.mp4")
	]))
	if _process.is_empty():
		return false
	if _worker.start(_encode) != OK:
		_process.stdio.close()
		_process.stderr.close()
		return false
	return true

func running() -> bool:
	return _worker.is_alive()

func capture(view: Viewport, ms: int) -> void:
	var slot := floori(ms * FPS / 1000.0)
	if slot <= _slot or not running():
		return
	# Skip the GPU readback when the encoder is already behind.
	_lock.lock()
	var busy := _pending != null
	_lock.unlock()
	if busy:
		return
	var image := view.get_texture().get_image()
	if not image or image.is_empty():
		return
	_lock.lock()
	_pending = image
	_slot = slot
	_lock.unlock()
	_captured += 1

# Preserve the whole HUD, including on ultrawide screens or after a resize.
static func _pixels(image: Image) -> PackedByteArray:
	if image.has_mipmaps():
		image.clear_mipmaps()
	var factor := minf(float(SIZE.x) / image.get_width(), float(SIZE.y) / image.get_height())
	var fitted := Vector2i(maxi(1, roundi(image.get_width() * factor)), maxi(1, roundi(image.get_height() * factor)))
	if image.get_size() != fitted:
		image.resize(fitted.x, fitted.y, Image.INTERPOLATE_BILINEAR)
	if image.get_format() != Image.FORMAT_RGBA8:
		image.convert(Image.FORMAT_RGBA8)
	if fitted == SIZE:
		return image.get_data()
	var canvas := Image.create_empty(SIZE.x, SIZE.y, false, Image.FORMAT_RGBA8)
	canvas.fill(Color.BLACK)
	canvas.blit_rect(image, Rect2i(Vector2i.ZERO, fitted), Vector2i(Vector2(SIZE - fitted) * .5))
	return canvas.get_data()

func _encode() -> int:
	var pipe: FileAccess = _process.stdio
	var written := 0
	var previous := PackedByteArray()
	while true:
		_lock.lock()
		var image := _pending
		_pending = null
		var slot := _slot
		var stop_at := _stop_at
		_lock.unlock()
		if image:
			var pixels := _pixels(image)
			if pixels.size() != SIZE.x * SIZE.y * 4:
				return -1
			if previous.is_empty():
				previous = pixels
			# Hold the last image over missed slots instead of speeding up the video.
			while written < slot:
				if not pipe.store_buffer(previous):
					return -1
				written += 1
			previous = pixels
		# While minimized or paused there may be no rendered frames. Leave two
		# slots for a frame still being read back from the GPU.
		var elapsed := Time.get_ticks_msec() - _started_ms
		var until := stop_at if stop_at >= 0 else floori(elapsed * FPS / 1000.0) - 2
		if image:
			until = maxi(until, slot + 1)
		while written < until and not previous.is_empty():
			if not pipe.store_buffer(previous):
				return -1
			written += 1
		if stop_at >= 0:
			return written
		if not image:
			OS.delay_msec(4)
	return -1

func finish(ms: int) -> Dictionary:
	_lock.lock()
	_stop_at = maxi(_slot + 1, ceili(ms * FPS / 1000.0))
	_lock.unlock()
	var deadline := Time.get_ticks_msec() + CLOSE_TIMEOUT_MS
	var pid: int = _process.pid
	while running() and Time.get_ticks_msec() < deadline:
		OS.delay_msec(5)
	if running() and OS.is_process_running(pid):
		OS.kill(pid)
	var frames: int = _worker.wait_to_finish()
	# EOF lets FFmpeg write the final fragment before we publish the MP4.
	_process.stdio.close()
	while OS.is_process_running(pid) and Time.get_ticks_msec() < deadline:
		OS.delay_msec(5)
	if OS.is_process_running(pid):
		OS.kill(pid)
	_process.stderr.close()
	var saved := frames > 0 and frames >= _stop_at and OS.get_process_exit_code(pid) == 0
	if saved:
		saved = DirAccess.rename_absolute(_base + ".partial.mp4", _base + ".mp4") == OK
	return {"saved": saved, "fps": FPS, "frames": frames, "captured": _captured}
