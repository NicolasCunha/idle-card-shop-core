class_name Tutorial
## Tutorial engine (desktop 2.4.0). Steps come from data/tutorial-desktop.json;
## every mechanic change bumps its revision (.claude/rules/tutorial.md).
##
## A step is one of:
## - info: "next": true. Shows until the player presses Next.
## - action: "done": <condition>. Shows until the condition holds.
## Fields: id, text, optional title, target (a tag name from U.tag, "tab:<tab>"
## for a tab button, or empty for no spotlight), tab (the tab the step lives
## on; the player is sent there first), when (show condition), core (part of
## the guided intro: one customer, $100 bonus once all core steps are done),
## tour (the tab a tour step belongs to), rev (revision that added it; older
## players only see steps newer than the revision they finished) and
## upgradeOnly (shown only to players who finished an older revision).
##
## Steps complete in order: only the step on screen can finish, so a
## condition met in the background never skips a message the player has not
## read. Conditions are listed in check(); "unlocked:<tab>" and
## "visited:<tab>" work for every tab.

static var data: Dictionary = {"revision": 0, "steps": []}


static func set_data(d) -> void:
	if d is Dictionary and d.get("steps") is Array:
		data = d


static func _grew(s: Dictionary, k: String) -> bool:
	var base = s.tutorial.get("base")
	var b: float = float(base.get(k, 0)) if base is Dictionary and base.get(k) != null else 0.0
	return float(s.stats.get(k, 0)) > b


static func _any_open(s: Dictionary) -> bool:
	var o = s.get("_open", {})
	for k in o:
		if o[k]:
			return true
	return false


static func check(cond, s: Dictionary) -> bool:
	if cond == null or cond == "":
		return true
	var c := str(cond)
	if c.begins_with("unlocked:"):
		return bool(s.unlocked.get(c.substr(9), false))
	if c.begins_with("visited:"):
		return bool(s.flags.visited.get(c.substr(8), false))
	match c:
		"boostersBought", "boostersOpened", "cardsPriced", "cardsListed", "cardsSold", "customers":
			return _grew(s, c)
		"shopOpen": return Game.is_open(s)
		"hasStaff": return s.staff.size() > 0
		"staffHasTask": return s.staff.any(func(e): return JS.truthy(e.get("task")))
		"twoStaff": return s.staff.size() >= 2
		"hasBackupJob": return s.staff.any(func(e): return JS.truthy(e.get("task2")))
		"hasRoutine": return s.get("routines", []).size() > 0
		"staffOnRoutine": return s.staff.any(func(e): return e.get("routine") != null)
		"listedGood": return s.shelf.size() > 0 or _grew(s, "sealedSold")
		"tradedBooster": return _grew(s, "boostersSold") or _grew(s, "boostersBoughtMarket")
		"coreDone": return core_done(s)
		"nextSetOpen": return _any_open(s)
		"twoGames": return int(s.get("_games", 1)) >= 2 # set by the UI (3.1.0)
		"boughtNextSet":
			var o = s.get("_open", {})
			for id in o:
				if o[id] and (float(s.stock.get(id, 0)) > 0 or s.seen.get(id, {}).size() > 0):
					return true
			return false
	push_warning("Tutorial: unknown condition \"%s\"" % c)
	return false


static func is_info(step: Dictionary) -> bool:
	return bool(step.get("next", false))


static func _done_set(s: Dictionary) -> Dictionary:
	var done := {}
	for id in s.tutorial.done:
		done[id] = true
	return done


static func core_done(s: Dictionary) -> bool:
	if s.tutorial.get("skipped", false):
		return true
	var done := _done_set(s)
	for st in data.steps:
		if st.get("core", false) and not done.has(st.id):
			return false
	return true


## The guided intro: the core steps are not all done yet.
static func guided(s: Dictionary) -> bool:
	return bool(s.get("setupDone", false)) and not core_done(s)


## Players who finished an older revision see only the newer steps, plus the
## tours of tabs they have not unlocked yet. Runs once per loaded state.
static func upgrade(s: Dictionary) -> void:
	var t: Dictionary = s.tutorial
	var rev := int(JS.num(t.get("rev")))
	if s.get("_tutUp", false) or rev <= 0 or rev >= int(data.revision):
		return
	s["_tutUp"] = true
	var done := _done_set(s)
	for st in data.steps:
		if done.has(st.id) or int(st.get("rev", 0)) > rev:
			continue
		var tour = st.get("tour")
		if tour and not s.unlocked.get(tour, false):
			continue
		t.done.append(st.id)


## Marks finished steps and returns the step to show now, or null.
static func current_step(s: Dictionary):
	if not s.get("setupDone", false):
		return null
	upgrade(s)
	var t: Dictionary = s.tutorial
	var fresh := int(JS.num(t.get("rev"))) <= 0
	var done := _done_set(s)
	var shown = null
	for step in data.steps:
		if done.has(step.id):
			continue
		if step.get("upgradeOnly", false) and fresh:
			done[step.id] = true
			t.done.append(step.id)
			continue
		if not check(step.get("when"), s):
			continue
		if not is_info(step) and check(step.get("done"), s):
			done[step.id] = true
			t.done.append(step.id)
			continue
		shown = step
		break
	if core_done(s):
		Game.tutorial_bonus(s)
	if data.steps.all(func(st): return done.has(st.id)):
		t.rev = data.revision
	return shown


## Next on an info step.
static func ack(s: Dictionary, id: String) -> void:
	if not id in s.tutorial.done:
		s.tutorial.done.append(id)
		LogicLog.i("tutorial", "step %s done" % id)


## Skip marks every current step done; steps added in later revisions still show.
## True when the bonus was paid now.
static func skip(s: Dictionary) -> bool:
	s.tutorial.done = data.steps.map(func(st): return st.id)
	s.tutorial.rev = data.revision
	s.tutorial.skipped = true
	return Game.tutorial_bonus(s)


static func restart(s: Dictionary) -> void:
	s.tutorial.done = []
	s.tutorial.rev = 0
	s.tutorial.skipped = false
	s.tutorial.base = s.stats.duplicate(true)
	s.flags.visited = {}
	s.erase("_tutUp")
