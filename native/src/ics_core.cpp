#include "ics_core.h"
#include "market.h"
#include "world.h"

#include <godot_cpp/classes/time.hpp>
#include <godot_cpp/core/class_db.hpp>

using namespace godot;

static inline std::string u8(const String &s) {
	return std::string(s.utf8().get_data());
}

void IcsCore::_bind_methods() {
	ClassDB::bind_static_method("IcsCore", D_METHOD("market_seed", "seed"), &IcsCore::market_seed);
	ClassDB::bind_static_method("IcsCore", D_METHOD("market_multiplier", "set_id", "card_id", "reprint_of", "day"), &IcsCore::market_multiplier);
	ClassDB::bind_static_method("IcsCore", D_METHOD("hash53", "s"), &IcsCore::hash53);
	ClassDB::bind_static_method("IcsCore", D_METHOD("world_setup", "env"), &IcsCore::world_setup);
	ClassDB::bind_static_method("IcsCore", D_METHOD("world_tick", "state", "sets", "dt", "now", "flags", "rng"), &IcsCore::world_tick);
	ClassDB::bind_static_method("IcsCore", D_METHOD("world_catch_up", "state", "sets", "from_ms", "total", "done", "until_usec", "step", "flags", "rng"), &IcsCore::world_catch_up);
	ClassDB::bind_static_method("IcsCore", D_METHOD("world_step", "state", "sets", "emp", "step", "end", "flags", "rng"), &IcsCore::world_step);
	ClassDB::bind_static_method("IcsCore", D_METHOD("world_do", "state", "sets", "what", "flags", "rng"), &IcsCore::world_do);
}

void IcsCore::market_seed(const String &seed) {
	ics_market::set_seed(seed);
}

double IcsCore::market_multiplier(const String &set_id, const String &card_id, const Variant &reprint_of, int64_t day) {
	return ics_market::card_multiplier(u8(set_id), u8(card_id), reprint_of.get_type() == Variant::STRING ? u8(reprint_of) : std::string(), day);
}

int64_t IcsCore::hash53(const String &s) {
	return int64_t(ics_market::hash53(u8(s)));
}

void IcsCore::world_setup(const Dictionary &env) {
	ics_world::world().setup(env);
}

static ics_world::World &world_begin(const Dictionary &state, const Dictionary &sets, int64_t flags, Object *rng) {
	ics_world::World &w = ics_world::world();
	w.load(state, sets, rng);
	w.flags = flags;
	w.pause = flags & ics_world::World::PAUSE;
	w.naps = flags & ics_world::World::NAPS;
	w.quiet = flags & ics_world::World::QUIET;
	const bool lq = flags & ics_world::World::LOG_QUIET;
	if (lq && !w.was_quiet) {
		w.qn.clear();
	}
	w.was_quiet = lq;
	return w;
}

// Game.tick: one tick, live.
Dictionary IcsCore::world_tick(const Dictionary &state, const Dictionary &sets, double dt, int64_t now, int64_t flags, Object *rng) {
	ics_world::World &w = world_begin(state, sets, flags, rng);
	w.tick(dt, now);
	w.store();
	return w.result();
}

// Game.catch_up_slice: ticks of `step` seconds until `total` or the time is up.
Dictionary IcsCore::world_catch_up(const Dictionary &state, const Dictionary &sets, int64_t from_ms, int64_t total, int64_t done, int64_t until_usec, int64_t step, int64_t flags, Object *rng) {
	ics_world::World &w = world_begin(state, sets, flags, rng);
	Time *time = Time::get_singleton();
	while (done < total && int64_t(time->get_ticks_usec()) < until_usec) {
		const int64_t dt = step < total - done ? step : total - done;
		done += dt;
		w.tick(double(dt), from_ms + done * 1000);
	}
	w.store();
	Dictionary r = w.result();
	r["done"] = done;
	return r;
}

// One rule outside a tick: "customer" (a visit now), "supply" (to today).
Dictionary IcsCore::world_do(const Dictionary &state, const Dictionary &sets, const String &what, int64_t flags, Object *rng) {
	ics_world::World &w = world_begin(state, sets, flags, rng);
	if (what == "customer") {
		w.customer_visit();
	} else if (what == "supply") {
		w.advance_supply();
	}
	w.store();
	return w.result();
}

// One routine step for state.staff[emp] (tests): Routines.run_step, then the
// step's end (its output becomes the hand) when `end`. Result "ok": it ran.
Dictionary IcsCore::world_step(const Dictionary &state, const Dictionary &sets, int64_t emp, const Dictionary &step, bool end, int64_t flags, Object *rng) {
	ics_world::World &w = world_begin(state, sets, flags, rng);
	ics_world::Step st = w.parse_step(step);
	bool ok = false;
	if (emp >= 0 && emp < int64_t(w.staff.size()) && st.what >= 0) {
		ok = w.run_step(w.staff[emp], st);
		if (end) {
			w.end_step(w.staff[emp]);
		}
	}
	w.store();
	Dictionary r = w.result();
	r["ok"] = ok;
	return r;
}
