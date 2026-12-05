class_name LogicLog
## Logic log (Nicolas, 2026-12-02): why the game did what it did. Every system
## writes its decisions here (routines most of all), to user://logic.log.
## docs/sdd/logic-log.md
##
## Lines: "<game time> d<day> <LEVEL> <category> | <text>". Game time is the
## simulated clock, so offline catch-up lines carry the time they happened.
##
## Cheap by design: callers test `LogicLog.on(level)` before building a line.
## Lines are buffered and written once a second (flush() from the main loop).
## During offline catch-up (Game.quiet) each line key writes at most
## QUIET_LINES lines; the rest are counted and summed up at the end, and
## routine steps are tallied per employee and step (Routines).
## The file rolls to logic.log.1 .. .3 at start and past MAX_BYTES.

enum { DEBUG, INFO, WARN, OFF }
const NAMES := ["DEBUG", "INFO", "WARN", "OFF"]
const PREF_NAMES := ["debug", "info", "warn", "off"]
const PATH := "user://logic.log"
const KEEP := 3
const MAX_BYTES := 8 * 1024 * 1024
const QUIET_LINES := 20
const FLUSH_MS := 1000

static var level := INFO
## Game clock for the line prefix (Game.tick sets it).
static var game_ms := 0
static var day := 0
static var quiet := false

static var _f: FileAccess = null
static var _path := PATH
static var _buf: PackedStringArray = []
static var _flush_at := 0
static var _mutex := Mutex.new()
static var _quiet_n := {} # key -> lines written / counted while quiet
static var _last := {} # key -> last value (once())


static func start(path := PATH) -> void:
	if _f != null:
		stop()
	_path = path
	_roll()
	_f = FileAccess.open(_path, FileAccess.WRITE)
	if _f == null:
		return
	_f.store_line("# IdleCardShop logic log  %s  game %s  %s  level %s" % [Time.get_datetime_string_from_system(),
		SaveData.GAME_VERSION, OS.get_name(), NAMES[level]])


static func stop() -> void:
	flush(true)
	if _f:
		_f.close()
		_f = null


static func path() -> String:
	return ProjectSettings.globalize_path(_path)


static func folder() -> String:
	return path().get_base_dir()


## "debug", "info", "warn" or "off" (device preference, not the save).
static func set_level_name(n) -> void:
	var i := PREF_NAMES.find(str(n))
	level = i if i >= 0 else INFO


static func level_name() -> String:
	return PREF_NAMES[level]


static func on(lvl: int) -> bool:
	return lvl >= level and level != OFF


static func clock(ms: int, d) -> void:
	game_ms = ms
	day = int(JS.num(d))


static func d(cat: String, text: String, key := "") -> void:
	write(DEBUG, cat, text, key)


static func i(cat: String, text: String, key := "") -> void:
	write(INFO, cat, text, key)


static func w(cat: String, text: String, key := "") -> void:
	write(WARN, cat, text, key)


## One line. While quiet, a key (default: the category) writes QUIET_LINES
## lines, then is only counted (summary()).
static func write(lvl: int, cat: String, text: String, key := "") -> void:
	if not on(lvl):
		return
	if quiet and lvl < WARN:
		var k := cat + " " + key if key != "" else cat
		_mutex.lock()
		var n: int = _quiet_n.get(k, 0) + 1
		_quiet_n[k] = n
		_mutex.unlock()
		if n > QUIET_LINES:
			return
	var t := Time.get_datetime_string_from_unix_time(int(game_ms / 1000), true)
	_append("%s d%d %-5s %-8s| %s" % [t, day, NAMES[lvl], cat, text])


## A line from the native tick at its own game time; it already kept the
## quiet budget (counts come in add_counts).
static func line_at(lvl: int, cat: String, text: String, ms: int, d: int) -> void:
	if not on(lvl):
		return
	game_ms = ms
	day = d
	var t := Time.get_datetime_string_from_unix_time(int(ms / 1000), true)
	_append("%s d%d %-5s %-8s| %s" % [t, d, NAMES[lvl], cat, text])


## Line counts of the native tick while quiet ({key: n}).
static func add_counts(d: Dictionary) -> void:
	if d.is_empty():
		return
	_mutex.lock()
	for k in d:
		_quiet_n[k] = int(_quiet_n.get(k, 0)) + int(d[k])
	_mutex.unlock()


## True when a line for `key` would not be written: its level is off, or
## while quiet the key is past its budget (then it is counted here). Lets hot
## code skip building the text (3.9.2: routine steps formatted every line
## during catch-up only to have it counted).
static func skip(lvl: int, cat: String, key := "") -> bool:
	if not on(lvl):
		return true
	if not quiet or lvl >= WARN:
		return false
	var k := cat + " " + key if key != "" else cat
	_mutex.lock()
	var n: int = _quiet_n.get(k, 0)
	var over := n >= QUIET_LINES
	if over:
		_quiet_n[k] = n + 1
	_mutex.unlock()
	return over


## Writes `text` only when `value` changed for `key` (status changes).
static func once(lvl: int, cat: String, key: String, value, text: String) -> void:
	if not on(lvl):
		return
	_mutex.lock()
	var same: bool = _last.has(key) and _last[key] == value
	_last[key] = value
	_mutex.unlock()
	if not same:
		write(lvl, cat, text, key)


## Sets what once() remembers for `key` without writing.
static func mark(key: String, value) -> void:
	_mutex.lock()
	_last[key] = value
	_mutex.unlock()


## True when once() last saw `value` for `key`.
static func was(key: String, value) -> bool:
	_mutex.lock()
	var r: bool = _last.has(key) and _last[key] == value
	_mutex.unlock()
	return r


static func raw(text: String) -> void:
	if level != OFF:
		_append(text)


static func _append(s: String) -> void:
	_mutex.lock()
	_buf.append(s)
	if _f == null and _buf.size() > 20000: # no file (tests, tools): keep the tail
		_buf = _buf.slice(10000)
	_mutex.unlock()


## Catch-up starts: lines past QUIET_LINES per key are only counted.
static func begin_quiet() -> void:
	_mutex.lock()
	quiet = true
	_quiet_n = {}
	_mutex.unlock()


## Catch-up ends: one line per key that went over its line budget.
static func end_quiet(what: String) -> void:
	_mutex.lock()
	quiet = false
	var counts := _quiet_n
	_quiet_n = {}
	_mutex.unlock()
	var over := []
	for k in counts:
		if counts[k] > QUIET_LINES:
			over.append([counts[k], k])
	if over.is_empty():
		return
	over.sort()
	over.reverse()
	write(INFO, "offline", "%s: lines not written (counted only):" % what)
	for o in over:
		raw("    %-40s %d more" % [o[1], o[0] - QUIET_LINES])


## Writes the buffer (at most once a second unless forced) and rolls the file.
static func flush(force := false) -> void:
	if _f == null:
		return
	var now := Time.get_ticks_msec()
	if not force and now < _flush_at:
		return
	_flush_at = now + FLUSH_MS
	_mutex.lock()
	var lines := _buf
	_buf = []
	_mutex.unlock()
	if lines.is_empty():
		return
	for l in lines:
		_f.store_line(l)
	_f.flush()
	if _f.get_length() > MAX_BYTES:
		_f.close()
		_roll()
		_f = FileAccess.open(_path, FileAccess.WRITE)
		if _f:
			_f.store_line("# continued  %s" % Time.get_datetime_string_from_system())


## logic.log -> .1 -> .2 -> .3 (the oldest is dropped).
static func _roll() -> void:
	var dir := DirAccess.open(_path.get_base_dir())
	if dir == null:
		return
	var base := _path.get_file()
	for k in range(KEEP, 0, -1):
		var from := base if k == 1 else "%s.%d" % [base, k - 1]
		var to := "%s.%d" % [base, k]
		if dir.file_exists(from):
			if dir.file_exists(to):
				dir.remove(to)
			dir.rename(from, to)


## Lines still in the buffer (tests).
static func pending() -> PackedStringArray:
	_mutex.lock()
	var out := _buf.duplicate()
	_mutex.unlock()
	return out


static func clear() -> void:
	_mutex.lock()
	_buf = []
	_quiet_n = {}
	_last = {}
	_mutex.unlock()


## Forgets status values (once()), e.g. when another save loads.
static func forget() -> void:
	_mutex.lock()
	_last = {}
	_mutex.unlock()


static func money(v) -> String:
	var n := JS.num(v)
	return Fmt.money(n) if absf(n) >= 1e6 else "$%.2f" % n
