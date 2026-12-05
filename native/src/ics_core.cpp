#include "ics_core.h"
#include "market.h"
#include "sim.h"
#include "routines.h"
#include "proto.h"
#include "world.h"

#include <godot_cpp/classes/time.hpp>

#include <godot_cpp/classes/random_number_generator.hpp>
#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/variant/packed_string_array.hpp>

#include <cmath>
#include <cstdint>
#include <vector>

using namespace godot;

void IcsCore::_bind_methods() {
	ClassDB::bind_static_method("IcsCore", D_METHOD("weight_total", "base", "price", "seen", "budget"), &IcsCore::weight_total);
	ClassDB::bind_static_method("IcsCore", D_METHOD("weight_pick", "base", "price", "seen", "budget", "r"), &IcsCore::weight_pick);
	ClassDB::bind_static_method("IcsCore", D_METHOD("market_seed", "seed"), &IcsCore::market_seed);
	ClassDB::bind_static_method("IcsCore", D_METHOD("market_multiplier", "set_id", "card_id", "reprint_of", "day"), &IcsCore::market_multiplier);
	ClassDB::bind_static_method("IcsCore", D_METHOD("hash53", "s"), &IcsCore::hash53);
	ClassDB::bind_static_method("IcsCore", D_METHOD("goods_space", "goods", "box_space"), &IcsCore::goods_space);
	ClassDB::bind_static_method("IcsCore", D_METHOD("roll_booster", "plan", "by_rarity", "rarities", "rng"), &IcsCore::roll_booster);
	ClassDB::bind_static_method("IcsCore", D_METHOD("open_booster", "state", "cset", "plan", "rng"), &IcsCore::open_booster);
	ClassDB::bind_static_method("IcsCore", D_METHOD("routine_setup", "env"), &IcsCore::routine_setup);
	ClassDB::bind_static_method("IcsCore", D_METHOD("proto_run", "state", "sets", "seconds"), &IcsCore::proto_run);
	ClassDB::bind_static_method("IcsCore", D_METHOD("routine_tick", "state", "sets", "emp", "r", "dt", "flags", "rng"), &IcsCore::routine_tick);
	ClassDB::bind_static_method("IcsCore", D_METHOD("tick_employee", "state", "sets", "emp", "dt", "flags", "rng"), &IcsCore::tick_employee);
	ClassDB::bind_static_method("IcsCore", D_METHOD("world_setup", "env"), &IcsCore::world_setup);
	ClassDB::bind_static_method("IcsCore", D_METHOD("world_tick", "state", "sets", "dt", "now", "flags", "rng"), &IcsCore::world_tick);
	ClassDB::bind_static_method("IcsCore", D_METHOD("world_catch_up", "state", "sets", "from_ms", "total", "done", "until_usec", "step", "flags", "rng"), &IcsCore::world_catch_up);
}

void IcsCore::world_setup(const Dictionary &env) {
	ics_world::world().setup(env);
}

static void world_begin(ics_world::World &w, const Dictionary &state, const Dictionary &sets, int64_t flags, Object *rng) {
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
}

Dictionary IcsCore::world_tick(const Dictionary &state, const Dictionary &sets, double dt, int64_t now, int64_t flags, Object *rng) {
	ics_world::World &w = ics_world::world();
	world_begin(w, state, sets, flags, rng);
	w.tick(dt, now);
	w.store();
	return w.result();
}

Dictionary IcsCore::world_catch_up(const Dictionary &state, const Dictionary &sets, int64_t from_ms, int64_t total, int64_t done, int64_t until_usec, int64_t step, int64_t flags, Object *rng) {
	ics_world::World &w = ics_world::world();
	world_begin(w, state, sets, flags, rng);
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

void IcsCore::routine_setup(const Dictionary &env) {
	ics_rt::setup(env);
}

void IcsCore::routine_tick(const Dictionary &state, const Dictionary &sets, const Dictionary &emp, const Dictionary &r, double dt, int64_t flags, const Variant &rng) {
	ics_rt::tick(state, sets, emp, r, dt, flags, rng);
}

void IcsCore::tick_employee(const Dictionary &state, const Dictionary &sets, const Dictionary &emp, double dt, int64_t flags, const Variant &rng) {
	ics_rt::tick_employee(state, sets, emp, dt, flags, rng);
}

static inline double weight_at(const double *b, const double *p, const uint8_t *s, int64_t j, double budget) {
	return (b[j] >= 0.0 && p[j] <= budget && s[j] == 0) ? b[j] : 0.0;
}

// Game._customer_visit: sum of the weights, in index order.
double IcsCore::weight_total(const PackedFloat64Array &base, const PackedFloat64Array &price, const PackedByteArray &seen, double budget) {
	const int64_t n = base.size();
	const double *b = base.ptr();
	const double *p = price.ptr();
	const uint8_t *s = seen.ptr();
	double total = 0.0;
	for (int64_t j = 0; j < n; j++) {
		total += weight_at(b, p, s, j, budget);
	}
	return total;
}

// Game._customer_visit: walks the weights subtracting from r, like the
// GDScript loop (stops at n - 1).
int64_t IcsCore::weight_pick(const PackedFloat64Array &base, const PackedFloat64Array &price, const PackedByteArray &seen, double budget, double r) {
	const int64_t n = base.size();
	const double *b = base.ptr();
	const double *p = price.ptr();
	const uint8_t *s = seen.ptr();
	int64_t pick = 0;
	while (pick < n - 1) {
		r -= weight_at(b, p, s, pick, budget);
		if (r > 0) {
			pick++;
		} else {
			break;
		}
	}
	return pick;
}

// Rng.next(): Godot's RNG, or mulberry32 when seeded (tests).
struct Draw {
	Object *rng = nullptr;
	bool seeded = false;
	uint32_t a = 0;
	RandomNumberGenerator *gen = nullptr;

	explicit Draw(Object *p_rng) : rng(p_rng) {
		seeded = bool(rng->get("_seeded"));
		if (seeded) {
			a = uint32_t(int64_t(rng->get("_a")) & 0xFFFFFFFF);
		} else {
			gen = Object::cast_to<RandomNumberGenerator>(rng->get("_rng"));
		}
	}
	double next() {
		if (!seeded) {
			return gen->randf();
		}
		a = a + 0x6d2b79f5u;
		uint32_t t = a;
		t = (t ^ (t >> 15)) * (t | 1u);
		t ^= t + (t ^ (t >> 7)) * (t | 61u);
		return double(t ^ (t >> 14)) / 4294967296.0;
	}
	void done() {
		if (seeded) {
			rng->set("_a", int64_t(a));
		}
	}
};

// Game.roll_booster with its cached plan: [{n, rarity, keys, w, total}].
Array IcsCore::roll_booster(const Array &plan, const Dictionary &by_rarity, const Dictionary &rarities, Object *rng) {
	Draw d(rng);
	Array out;
	std::vector<int64_t> ranks;
	const StringName k_n("n"), k_rarity("rarity"), k_keys("keys"), k_w("w"), k_total("total"), k_rank("rank");
	for (int64_t e_i = 0; e_i < plan.size(); e_i++) {
		const Dictionary e = plan[e_i];
		const int64_t n = int64_t(e[k_n]);
		const Array keys = e[k_keys];
		const PackedFloat64Array w = e[k_w];
		const double total = double(e[k_total]);
		const String fixed = e[k_rarity];
		for (int64_t i = 0; i < n; i++) {
			String rarity = fixed;
			if (keys.size()) {
				double r = d.next() * total;
				rarity = keys[keys.size() - 1];
				for (int64_t j = 0; j < w.size(); j++) {
					r -= w[j];
					if (r <= 0) {
						rarity = keys[j];
						break;
					}
				}
			}
			const Variant pv = by_rarity.get(rarity, Variant());
			if (pv.get_type() != Variant::ARRAY) {
				continue;
			}
			const Array pool = pv;
			if (pool.is_empty()) {
				continue;
			}
			const Dictionary card = pool[int64_t(std::floor(d.next() * pool.size()))];
			const Dictionary rd = rarities[card["rarity"]];
			const int64_t rank = int64_t(rd[k_rank]);
			int64_t at = out.size();
			while (at > 0 && ranks[at - 1] > rank) {
				at--;
			}
			out.insert(at, card);
			ranks.insert(ranks.begin() + at, rank);
		}
	}
	d.done();
	return out;
}

// Game.storage_used / warehouse_used: space of a goods dictionary, in key
// order ("x:" boxes take box_space each).
double IcsCore::goods_space(const Dictionary &goods, int64_t box_space) {
	double n = 0.0;
	const Array keys = goods.keys();
	for (int64_t i = 0; i < keys.size(); i++) {
		const String g = keys[i];
		const int64_t sp = g.begins_with("x:") ? box_space : 1;
		n += double(sp) * double(goods[keys[i]]);
	}
	return n;
}

static inline std::string u8(const String &s) {
	return std::string(s.utf8().get_data());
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

// Game.open_booster without the milestone part: [result, discovered], or null
// when there is no stock. GDScript refreshes the bonus when discovered.
Variant IcsCore::open_booster(const Dictionary &state, const Dictionary &cset, const Array &plan, Object *rng) {
	const String sid = cset["id"];
	Dictionary stock = state["stock"];
	const Variant sv = stock.get(sid, Variant());
	if (!(ics_sim::num(sv) > 0)) {
		return Variant();
	}
	stock[sid] = ics_sim::add(sv, -1);
	Dictionary stats = state["stats"];
	stats["boostersOpened"] = ics_sim::add(stats["boostersOpened"], 1);
	Dictionary seen_all = state["seen"];
	Dictionary binder_all = state["binder"];
	if (!seen_all.has(sid)) {
		seen_all[sid] = Dictionary();
	}
	if (!binder_all.has(sid)) {
		binder_all[sid] = Dictionary();
	}
	Dictionary seen = seen_all[sid];
	Dictionary binder = binder_all[sid];
	Array result;
	Array ids;
	bool discovered = false;
	const Array cards = roll_booster(plan, cset["by_rarity"], cset["rarities"], rng);
	const StringName k_id("id"), k_card("card"), k_new("isNew");
	for (int64_t i = 0; i < cards.size(); i++) {
		const Dictionary card = cards[i];
		const String cid = card[k_id];
		const bool is_new = !ics_sim::truthy(seen.get(cid, false));
		if (is_new) {
			seen[cid] = true;
			discovered = true;
		}
		binder[cid] = double(binder.get(cid, 0.0)) + 1.0;
		Dictionary r;
		r[k_card] = card;
		r[k_new] = is_new;
		result.append(r);
		ids.append(cid);
	}
	ics_sim::journal_adds(state, sid, ids);
	Array out;
	out.append(result);
	out.append(discovered);
	return out;
}


Dictionary IcsCore::proto_run(const Dictionary &state, const Dictionary &sets, int64_t seconds) {
	return ics_proto::run(state, sets, seconds);
}
