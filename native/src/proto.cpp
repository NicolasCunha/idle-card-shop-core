// Prototype (desktop 3.10.0 work, not shipped): how fast is the catch-up when
// the hot rules run on C++ data instead of Godot dictionaries? Loads a save
// into plain structs, runs staff routines (Buy, Open, Grade on the hand,
// Bulk), Price jobs, salaries and card customers for `seconds`, and reports
// the time and what happened. Simplified rules, for measuring only.
#include "proto.h"
#include "market.h"
#include "sim.h"

#include <godot_cpp/classes/time.hpp>
#include <godot_cpp/variant/array.hpp>

#include <algorithm>
#include <cmath>
#include <string>
#include <unordered_map>
#include <vector>

namespace ics_proto {

using ics_sim::num;
using ics_sim::S;
using namespace godot;

struct Card {
	std::string id, reprint;
	double value = 0;
	int rank = 0;
	int day = -1;
	double mv = 0;
};

struct Slot {
	int n = 0;
	int fixed = -1; // rarity index
	std::vector<int> keys;
	std::vector<double> w;
	double total = 0;
};

struct Set {
	std::string id;
	std::vector<Card> cards;
	std::vector<std::vector<int>> by_rarity; // rarity index -> card indexes
	std::vector<int> rank_of_rarity;
	std::vector<Slot> slots;
	double wholesale = 4;
	double left = 0, printed = 1;
	double stock = 0, wh = 0;
	std::vector<double> binder; // copies per card
	std::vector<char> seen;
};

struct Item {
	int s, c;
	double p;
};

struct Step {
	int what; // 0 buy 1 open 2 grade 3 bulk 4 price 5 other
	int pick; // -1 same, -2 any, -3 least, >=0 set
	int rep;
	double keep, val, gv;
	int op, mx;
	double fee;
};

struct Emp {
	int routine = -1;
	int task = -1; // jobs: 0 buy 1 open 2 price
	int lvl[3] = { 1, 1, 1 };
	double progress = 0;
	int pc = 0, rep = 0, cur = -1;
	bool acted = false;
	double cap = 0, nap = 0, napLeft = 0;
	std::vector<std::pair<int, int>> hand, out;
	int hand_k = 0, out_k = 0; // 1 packs 2 cards
	std::vector<int> hand_p, out_p;
	double salary = 0;
};

struct World {
	std::vector<Set> sets;
	std::vector<Item> showcase;
	std::vector<Emp> staff;
	std::vector<std::vector<Step>> routines;
	double money = 0, reserve = 20, bulk_below = 0.25, keep = 1;
	int showcase_cap = 40;
	double store_cap = 0, wh_cap = 0;
	uint32_t a = 7;
	int64_t day = 0;
	// stats
	int64_t bought = 0, opened = 0, sold = 0, customers = 0, bulk = 0, graded = 0, priced = 0;
	double cust_timer = 0, interval = 0.64;
	std::vector<int> spares_q; // flat (set<<16 | card), priciest first
	size_t spares_i = 0;
	int64_t spares_day = -1;
	std::unordered_map<int64_t, int> out_cards;

	double r() {
		a += 0x6d2b79f5u;
		uint32_t t = a;
		t = (uint32_t)((uint64_t)(t ^ (t >> 15)) * (t | 1));
		t ^= t + (uint32_t)((uint64_t)(t ^ (t >> 7)) * (t | 61));
		return double(t ^ (t >> 14)) / 4294967296.0;
	}

	double mv(int s, int c) {
		Card &k = sets[s].cards[c];
		if (k.day != day) {
			k.day = int(day);
			k.mv = k.value * ics_market::card_multiplier(sets[s].id, k.id, k.reprint, day);
		}
		return k.mv;
	}

	double booster_price(Set &st) {
		double sc = std::floor(1.0 / std::fmax(0.02, st.left / st.printed) * 10000.0 + 0.5) / 10000.0;
		return st.wholesale * std::pow(sc, 0.25);
	}

	double store_used() {
		double n = 0;
		for (auto &s : sets) {
			n += s.stock;
		}
		return n;
	}
	double wh_used() {
		double n = 0;
		for (auto &s : sets) {
			n += s.wh;
		}
		return n;
	}

	bool buy(int s) {
		Set &st = sets[s];
		if (st.left < 1) {
			return false;
		}
		double p = booster_price(st);
		if (money - p < reserve) {
			return false;
		}
		if (store_cap - store_used() >= 1) {
			st.stock += 1;
		} else if (wh_cap - wh_used() >= 1) {
			st.wh += 1;
		} else {
			return false;
		}
		money -= p;
		st.left -= 1;
		bought++;
		return true;
	}

	bool open(int s, Emp &e) {
		Set &st = sets[s];
		if (st.stock < 1) {
			if (st.wh < 1) {
				return false;
			}
			st.wh -= 1;
			st.stock += 1;
		}
		st.stock -= 1;
		opened++;
		std::vector<int> got;
		std::vector<int> ranks;
		for (auto &sl : st.slots) {
			for (int i = 0; i < sl.n; i++) {
				int rar = sl.fixed;
				if (!sl.keys.empty()) {
					double x = r() * sl.total;
					rar = sl.keys.back();
					for (size_t j = 0; j < sl.w.size(); j++) {
						x -= sl.w[j];
						if (x <= 0) {
							rar = sl.keys[j];
							break;
						}
					}
				}
				if (rar < 0 || rar >= (int)st.by_rarity.size() || st.by_rarity[rar].empty()) {
					continue;
				}
				auto &pool = st.by_rarity[rar];
				int c = pool[size_t(std::floor(r() * pool.size()))];
				int rank = st.cards[c].rank;
				size_t at = got.size();
				while (at > 0 && ranks[at - 1] > rank) {
					at--;
				}
				got.insert(got.begin() + at, c);
				ranks.insert(ranks.begin() + at, rank);
			}
		}
		for (int c : got) {
			st.seen[c] = 1;
			st.binder[c] += 1;
			if (e.out_k == 2 && e.out.size() < 500) {
				e.out.push_back({ s, c });
			}
		}
		return true;
	}

	bool grade_hand(Emp &e, const Step &stp) {
		if (money - stp.fee < reserve) {
			return false;
		}
		int best = -1;
		double best_mv = -1;
		for (size_t i = 0; i < e.hand.size(); i++) {
			auto [s, c] = e.hand[i];
			if (sets[s].binder[c] <= stp.keep) {
				continue;
			}
			auto it = out_cards.find((int64_t(s) << 32) | c);
			if (stp.mx > 0 && it != out_cards.end() && it->second >= stp.mx) {
				continue;
			}
			double v = mv(s, c);
			if (v >= stp.val && v > best_mv) {
				best_mv = v;
				best = int(i);
			}
		}
		if (best < 0) {
			return false;
		}
		auto [s, c] = e.hand[best];
		e.hand.erase(e.hand.begin() + best);
		sets[s].binder[c] -= 1;
		money -= stp.fee;
		out_cards[(int64_t(s) << 32) | c]++;
		graded++;
		return true;
	}

	void build_spares() {
		struct Sp {
			double mv;
			int k;
		};
		std::vector<Sp> v;
		for (size_t s = 0; s < sets.size(); s++) {
			for (size_t c = 0; c < sets[s].cards.size(); c++) {
				if (sets[s].binder[c] > keep) {
					v.push_back({ mv(int(s), int(c)), int((s << 16) | c) });
				}
			}
		}
		std::stable_sort(v.begin(), v.end(), [](const Sp &x, const Sp &y) { return x.mv > y.mv; });
		spares_q.clear();
		for (auto &x : v) {
			spares_q.push_back(x.k);
		}
		spares_i = 0;
		spares_day = day;
	}

	bool bulk_one() {
		for (int pass = 0; pass < 2; pass++) {
			if (spares_day != day || spares_i >= spares_q.size()) {
				build_spares();
				std::reverse(spares_q.begin(), spares_q.end());
			}
			while (spares_i < spares_q.size()) {
				int k = spares_q[spares_i];
				int s = k >> 16, c = k & 0xffff;
				if (sets[s].binder[c] <= keep) {
					spares_i++;
					continue;
				}
				if (mv(s, c) >= bulk_below) {
					spares_i++;
					continue;
				}
				sets[s].binder[c] -= 1;
				money += mv(s, c) * 0.3;
				bulk++;
				return true;
			}
		}
		return false;
	}

	bool price_one() {
		if (spares_day != day || spares_i >= spares_q.size()) {
			build_spares();
		}
		while (spares_i < spares_q.size()) {
			int k = spares_q[spares_i];
			int s = k >> 16, c = k & 0xffff;
			if (sets[s].binder[c] <= keep) {
				spares_i++;
				continue;
			}
			double v = mv(s, c);
			if (v >= bulk_below && (int)showcase.size() >= showcase_cap) {
				return false;
			}
			spares_i++;
			sets[s].binder[c] -= 1;
			if (v < bulk_below) {
				money += v * 0.3;
				bulk++;
			} else {
				showcase.push_back({ s, c, std::fmax(0.01, std::floor(v * 100 + 0.5) / 100) });
				priced++;
			}
			return true;
		}
		return false;
	}

	double dur(int skill, int lvl) {
		static const double base[3] = { 8.0, 10.0, 3.0 };
		return base[skill] * std::pow(0.78, lvl - 1);
	}

	int least_set() {
		int best = -1;
		double bf = 2;
		for (size_t s = 0; s < sets.size(); s++) {
			size_t n = 0;
			for (double x : sets[s].binder) {
				n += x > 0;
			}
			double f = sets[s].cards.empty() ? 1.0 : double(n) / sets[s].cards.size();
			if (f < 1 - 1e-9 && f < bf) {
				bf = f;
				best = int(s);
			}
		}
		return best;
	}

	bool run(Emp &e, const Step &st) {
		int sid = st.pick >= 0 ? st.pick : (st.pick == -1 ? e.cur : (st.pick == -3 ? std::max(0, least_set()) : -1));
		if (sid >= 0) {
			e.cur = sid;
		}
		if (st.what == 0) {
			if (e.rep == 0) {
				e.out_k = 1;
				e.out_p.clear();
			}
			if (sid < 0 || !buy(sid)) {
				return false;
			}
			e.out_p.push_back(sid);
			return true;
		}
		if (st.what == 1) {
			if (e.rep == 0) {
				e.out_k = 2;
				e.out.clear();
			}
			if (e.hand_k == 1) {
				while (!e.hand_p.empty()) {
					int ps = e.hand_p.front();
					e.hand_p.erase(e.hand_p.begin());
					if (open(ps, e)) {
						return true;
					}
				}
				return false;
			}
			return sid >= 0 && open(sid, e);
		}
		if (st.what == 2) {
			return e.hand_k == 2 && grade_hand(e, st);
		}
		if (st.what == 3) {
			return bulk_one();
		}
		if (st.what == 4) {
			return price_one();
		}
		return false;
	}

	void end_step(Emp &e) {
		if (e.out_k) {
			e.hand_k = e.out_k;
			e.hand.swap(e.out);
			e.hand_p.swap(e.out_p);
			e.out_k = 0;
			e.out.clear();
			e.out_p.clear();
		}
	}

	void tick_routine(Emp &e, double dt) {
		auto &steps = routines[e.routine];
		if (steps.empty()) {
			e.progress = 0;
			return;
		}
		if (e.napLeft > 0) {
			e.napLeft -= dt;
			e.progress += dt;
			return;
		}
		e.progress += dt;
		const int n = int(steps.size());
		for (int guard = 0; guard < 4000; guard++) {
			int pc = std::clamp(e.pc, 0, n);
			if (pc >= n) {
				if (!e.acted) {
					e.pc = 0;
					e.hand_k = 0;
					e.out_k = 0;
					e.progress = std::fmin(e.progress, e.cap);
					e.nap = std::clamp(e.nap * 2, 5.0, 30.0);
					e.napLeft = e.nap;
					return;
				}
				pc = 0;
				e.acted = false;
				e.hand_k = 0;
				e.out_k = 0;
			}
			e.pc = pc;
			const Step &st = steps[pc];
			int skill = st.what == 0 ? 0 : (st.what == 1 ? 1 : 2);
			double d = dur(skill, e.lvl[skill]);
			e.cap = std::fmax(e.cap, d);
			if (e.progress < d) {
				return;
			}
			if (run(e, st)) {
				e.nap = 0;
				e.progress -= d;
				e.acted = true;
				e.rep++;
				if ((st.rep > 0 && e.rep >= st.rep) || e.rep >= 50) {
					e.pc = pc + 1;
					e.rep = 0;
					end_step(e);
				}
			} else {
				e.pc = pc + 1;
				e.rep = 0;
				end_step(e);
			}
		}
	}

	void tick_jobs(Emp &e, double dt) {
		if (e.task < 0) {
			return;
		}
		double d = dur(e.task, e.lvl[e.task]);
		e.progress += dt;
		while (e.progress >= d) {
			bool ok = e.task == 2 ? price_one() : false;
			if (!ok) {
				e.progress = d;
				return;
			}
			e.progress -= d;
		}
	}

	void visit() {
		customers++;
		if (showcase.empty()) {
			return;
		}
		double budget = 2.0 * std::pow(240.0 / 2.0, r());
		std::vector<char> seen(showcase.size(), 0);
		for (int i = 0; i < 3 && !showcase.empty(); i++) {
			double total = 0;
			for (size_t j = 0; j < showcase.size(); j++) {
				if (!seen[j] && showcase[j].p <= budget) {
					total += std::sqrt(mv(showcase[j].s, showcase[j].c));
				}
			}
			if (total <= 0) {
				break;
			}
			double x = r() * total;
			size_t pick = 0;
			for (; pick < showcase.size() - 1; pick++) {
				double w = (!seen[pick] && showcase[pick].p <= budget) ? std::sqrt(mv(showcase[pick].s, showcase[pick].c)) : 0;
				x -= w;
				if (x <= 0) {
					break;
				}
			}
			seen[pick] = 1;
			double v = mv(showcase[pick].s, showcase[pick].c);
			double ratio = showcase[pick].p / v;
			bool b = r() < (ratio <= 1.0 ? 0.9 : 0.5);
			if (!b) {
				continue;
			}
			money += showcase[pick].p;
			budget -= showcase[pick].p;
			showcase.erase(showcase.begin() + pick);
			seen.erase(seen.begin() + pick);
			sold++;
		}
	}

	void tick(double dt, int64_t ms0, int64_t t) {
		day = (ms0 + t * 1000) / 600000;
		cust_timer -= dt;
		while (cust_timer <= 0) {
			visit();
			cust_timer += interval * (0.5 + r());
		}
		for (auto &e : staff) {
			double due = e.salary * dt / 600.0;
			if (money < due) {
				continue;
			}
			money -= due;
			if (e.routine >= 0) {
				tick_routine(e, dt);
			} else {
				tick_jobs(e, dt);
			}
		}
	}
};

godot::Dictionary run(const godot::Dictionary &state, const godot::Dictionary &sets, int64_t seconds) {
	using namespace godot;
	uint64_t t0 = Time::get_singleton()->get_ticks_usec();
	World w;
	std::unordered_map<std::string, int> set_ix;
	const Array keys = sets.keys();
	const Dictionary binder = state[S("binder")];
	const Dictionary stock = state[S("stock")];
	const Dictionary wgoods = Dictionary(state[S("properties")])[S("goods")];
	const Dictionary market = state[S("market")];
	for (int64_t i = 0; i < keys.size(); i++) {
		const Dictionary cs = sets[keys[i]];
		Set st;
		st.id = String(cs[S("id")]).utf8().get_data();
		const Dictionary rar = cs[S("rarities")];
		const Array rkeys = rar.keys();
		std::unordered_map<std::string, int> rix;
		for (int64_t k = 0; k < rkeys.size(); k++) {
			rix[String(rkeys[k]).utf8().get_data()] = int(k);
			st.rank_of_rarity.push_back(int(num(Dictionary(rar[rkeys[k]])[S("rank")])));
		}
		st.by_rarity.resize(rkeys.size());
		const Array cards = cs[S("cards")];
		std::unordered_map<std::string, int> cix;
		const Variant bv = binder.get(cs[S("id")], Variant());
		const Dictionary b = bv.get_type() == Variant::DICTIONARY ? Dictionary(bv) : Dictionary();
		for (int64_t c = 0; c < cards.size(); c++) {
			const Dictionary cd = cards[c];
			Card k;
			k.id = String(cd[S("id")]).utf8().get_data();
			k.value = num(cd[S("value")]);
			const Variant ro = cd.get(S("reprint_of"), Variant());
			if (ro.get_type() == Variant::STRING) {
				k.reprint = String(ro).utf8().get_data();
			}
			int ri = rix[String(cd[S("rarity")]).utf8().get_data()];
			k.rank = st.rank_of_rarity[ri];
			st.by_rarity[ri].push_back(int(c));
			st.cards.push_back(k);
			st.binder.push_back(num(b.get(cd[S("id")], 0)));
			st.seen.push_back(0);
		}
		const Array slots = Dictionary(cs[S("booster")])[S("slots")];
		for (int64_t k = 0; k < slots.size(); k++) {
			const Dictionary sl = slots[k];
			Slot s;
			s.n = int(num(sl[S("count")]));
			const Variant ws = sl.get(S("weights"), Variant());
			if (ws.get_type() == Variant::DICTIONARY) {
				const Dictionary wd = ws;
				const Array wk = wd.keys();
				for (int64_t q = 0; q < wk.size(); q++) {
					s.keys.push_back(rix[String(wk[q]).utf8().get_data()]);
					s.w.push_back(num(wd[wk[q]]));
					s.total += num(wd[wk[q]]);
				}
			} else {
				s.fixed = rix[String(sl[S("rarity")]).utf8().get_data()];
			}
			st.slots.push_back(s);
		}
		st.wholesale = num(Dictionary(cs[S("booster")])[S("wholesale_price")]);
		const Variant m = market.get(cs[S("id")], Variant());
		if (m.get_type() == Variant::DICTIONARY) {
			st.left = num(Dictionary(m)[S("left")]);
			st.printed = num(Dictionary(m)[S("printed")]);
		}
		st.stock = num(stock.get(cs[S("id")], 0));
		st.wh = num(wgoods.get("b:" + String(cs[S("id")]), 0));
		set_ix[st.id] = int(w.sets.size());
		w.sets.push_back(std::move(st));
	}
	const Dictionary rules = state[S("rules")];
	w.money = num(state[S("money")]);
	w.reserve = num(rules[S("cashReserve")]);
	w.bulk_below = num(rules[S("bulkBelow")]);
	w.keep = num(rules[S("keepCopies")]);
	w.showcase_cap = 40 + 20 * int(num(Dictionary(state[S("upgrades")])[S("showcase")]));
	w.store_cap = 10000;
	{
		double lv = 0, other = 0;
		const Array ws = Dictionary(state[S("properties")])[S("warehouses")];
		for (int64_t i = 0; i < ws.size(); i++) {
			lv += num(Dictionary(ws[i])[S("level")]);
		}
		const Array gk = wgoods.keys();
		for (int64_t i = 0; i < gk.size(); i++) {
			String g = gk[i];
			if (!g.begins_with("b:")) {
				other += (g.begins_with("x:") ? 10.0 : 1.0) * num(wgoods[gk[i]]);
			}
		}
		w.wh_cap = 100000.0 * lv - other;
	}
	const Array sc = state[S("showcase")];
	for (int64_t i = 0; i < sc.size(); i++) {
		const Dictionary it = sc[i];
		auto s = set_ix.find(String(it[S("s")]).utf8().get_data());
		if (s == set_ix.end()) {
			continue;
		}
		int si = s->second;
		int ci = -1;
		std::string cid = String(it[S("c")]).utf8().get_data();
		for (size_t c = 0; c < w.sets[si].cards.size(); c++) {
			if (w.sets[si].cards[c].id == cid) {
				ci = int(c);
				break;
			}
		}
		if (ci >= 0) {
			w.showcase.push_back({ si, ci, num(it[S("p")]) });
		}
	}
	const Array routines = state[S("routines")];
	std::unordered_map<int64_t, int> rix;
	for (int64_t i = 0; i < routines.size(); i++) {
		const Dictionary r = routines[i];
		rix[int64_t(num(r[S("id")]))] = int(w.routines.size());
		std::vector<Step> steps;
		const Array sts = r[S("steps")];
		for (int64_t k = 0; k < sts.size(); k++) {
			const Dictionary st = sts[k];
			const String d = st[S("do")];
			Step p{};
			p.what = d == "buy" ? 0 : d == "open" ? 1 : d == "grade" ? 2 : d == "bulk" ? 3 : d == "price" ? 4 : 5;
			if (p.what == 5) {
				continue;
			}
			const String pk = st.get(S("set"), "@same");
			p.pick = pk == "@same" ? -1 : pk == "@any" ? -2 : (pk == "@least" || pk == "@reg") ? -3 : (set_ix.count(pk.utf8().get_data()) ? set_ix[pk.utf8().get_data()] : -2);
			p.rep = int(num(st.get(S("rep"), 1)));
			p.keep = st.get(S("keep"), Variant()).get_type() == Variant::NIL ? w.keep : num(st[S("keep")]);
			p.val = num(st.get(S("val"), 0));
			p.mx = int(num(st.get(S("max"), 2)));
			p.fee = 40;
			steps.push_back(p);
		}
		w.routines.push_back(steps);
	}
	const Array staff = state[S("staff")];
	for (int64_t i = 0; i < staff.size(); i++) {
		const Dictionary e = staff[i];
		Emp x;
		const Variant rid = e.get(S("routine"), Variant());
		if (rid.get_type() != Variant::NIL && rix.count(int64_t(num(rid)))) {
			x.routine = rix[int64_t(num(rid))];
		} else {
			const Variant t = e.get(S("task"), Variant());
			if (t.get_type() == Variant::STRING) {
				String ts = t;
				x.task = ts == "buy" ? 0 : ts == "open" ? 1 : 2;
			}
		}
		const Dictionary sk = e[S("skills")];
		x.lvl[0] = int(num(Dictionary(sk[S("buy")])[S("lvl")]));
		x.lvl[1] = int(num(Dictionary(sk[S("open")])[S("lvl")]));
		x.lvl[2] = int(num(Dictionary(sk[S("price")])[S("lvl")]));
		x.salary = 2.0 * (x.lvl[0] + x.lvl[1] + x.lvl[2]) * 1.5;
		w.staff.push_back(x);
	}
	uint64_t t1 = Time::get_singleton()->get_ticks_usec();
	const int64_t ms0 = int64_t(num(state[S("lastTick")])) - int64_t(num(state.get(S("closedMs"), 0)));
	for (int64_t t = 5; t <= seconds; t += 5) {
		w.tick(5.0, ms0, t);
	}
	uint64_t t2 = Time::get_singleton()->get_ticks_usec();
	Dictionary out;
	out["load_ms"] = double(t1 - t0) / 1000.0;
	out["run_ms"] = double(t2 - t1) / 1000.0;
	out["bought"] = w.bought;
	out["opened"] = w.opened;
	out["sold"] = w.sold;
	out["customers"] = w.customers;
	out["bulk"] = w.bulk;
	out["graded"] = w.graded;
	out["priced"] = w.priced;
	return out;
}

} // namespace ics_proto
