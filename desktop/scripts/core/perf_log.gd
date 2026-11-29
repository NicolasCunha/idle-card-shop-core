class_name PerfLog
## Timing log for finding slow spots (Nicolas, 2026-11-28). Every click, game
## action, tab rebuild, modal, tick, save and offline catch-up writes one line
## to user://perf.log with how long it took; frames slower than SLOW_FRAME_MS
## are logged with the events that ran in them. The previous run's log is kept
## as perf.log.1. Lines: "<ms since start> <kind> <ms taken> <what>".

const PATH := "user://perf.log"
static var _path := PATH
const SLOW_FRAME_MS := 50.0
const TICK_LOG_MS := 4.0 # live ticks faster than this are only counted

static var enabled := true
static var _f: FileAccess = null
static var _buf: PackedStringArray = []
static var _frame: PackedStringArray = []
static var _flush_at := 0
static var _mutex := Mutex.new()


## Opens user://<name>.log (the launcher writes boot.log, the game perf.log).
static func start(name := "perf") -> void:
	var want := "user://%s.log" % name
	if not enabled or (_f != null and _path == want):
		return
	if _f != null:
		stop()
	_path = want
	var dir := DirAccess.open("user://")
	if dir and FileAccess.file_exists(_path):
		dir.rename(_path, _path + ".1")
	_f = FileAccess.open(_path, FileAccess.WRITE)
	if _f == null:
		enabled = false
		return
	_f.store_line("# IdleCardShop perf log  %s  game %s  %s  %s" % [Time.get_datetime_string_from_system(), SaveData.GAME_VERSION,
		OS.get_name(), RenderingServer.get_video_adapter_name()])


static func path() -> String:
	return ProjectSettings.globalize_path(_path)


## Microsecond clock to pass to done().
static func now() -> int:
	return Time.get_ticks_usec()


static func done(kind: String, what: String, t0: int, extra := "") -> float:
	var ms := (Time.get_ticks_usec() - t0) / 1000.0
	if enabled:
		line(kind, ms, what + ("  " + extra if extra != "" else ""))
	return ms


static func line(kind: String, ms: float, what: String) -> void:
	if not enabled or _f == null:
		return
	var s := "%9.1f %-8s %8.2f %s" % [Time.get_ticks_msec() / 1000.0 * 1000.0, kind, ms, what]
	_mutex.lock()
	_buf.append(s)
	if ms >= 1.0 and OS.get_thread_caller_id() == OS.get_main_thread_id():
		_frame.append("%s %.1fms %s" % [kind, ms, what])
	_mutex.unlock()


## Call once per frame with the frame's length; logs slow frames and flushes.
static func frame(delta_ms: float) -> void:
	if not enabled:
		return
	_mutex.lock()
	if delta_ms >= SLOW_FRAME_MS:
		var why := " | ".join(_frame) if _frame.size() else "nothing logged (engine: layout, draw or GC)"
		_buf.append("%9.1f %-8s %8.2f %s" % [Time.get_ticks_msec() * 1.0, "SLOW", delta_ms, why])
	_frame.clear()
	var flush := Time.get_ticks_msec() >= _flush_at and _buf.size() > 0
	var lines := _buf
	if flush:
		_buf = []
	_mutex.unlock()
	if flush and _f:
		for l in lines:
			_f.store_line(l)
		_f.flush()
		_flush_at = Time.get_ticks_msec() + 1000


static func stop() -> void:
	frame(0)
	_flush_at = 0
	frame(0)
	if _f:
		_f.close()
		_f = null


## Counts controls under a node (how heavy a rebuild was).
static func count(n: Node) -> int:
	var c := 1
	for ch in n.get_children():
		c += count(ch)
	return c
