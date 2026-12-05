// World: staff (Game._tick_employee, _tick_jobs, _do_task, _staff_price_one;
// Routines.tick, run_step, pick, check, bulk_one, the conveyor hands) and the
// routine lines of the logic log.
#include "world.h"
#include "market.h"
#include "sim.h"

#include <algorithm>
#include <cmath>

namespace ics_world {

using ics_sim::num;
static inline const StringName &KS(const char *k) {
	return ics_sim::S(k);
}
using ics_sim::SV;
using ics_sim::truthy;

static inline std::string u8(const String &s) {
	return std::string(s.utf8().get_data());
}

static inline Variant get(const Dictionary &d, const Variant &k) {
	return d.get(k, Variant());
}

static inline double js_round(double x) {
	return std::floor(x + 0.5);
}

static std::string fkey(double v) {
	char b[40];
	snprintf(b, sizeof b, "%.17g", v);
	return b;
}

// Game.SKILLS, Routines.SKILL_OF / MAKES / TAKES, by ACTIONS index:
// buy open price bulk grade slabopen slabreg slabsell slabbulk
static const double SKILL_BASE[3] = { 8.0, 10.0, 3.0 };
static const char *SKILL_KEY[3] = { "buy", "open", "price" };
static const char *SKILL_CAP[3] = { "Buy", "Open", "Price" };
static const int SKILL_OF[9] = { 0, 1, 2, 2, 2, 1, 2, 2, 2 };
static const int MAKES[9] = { 1, 2, 0, 0, 0, 3, 0, 0, 0 }; // 1 packs 2 cards 3 slabs
static const int TAKES[9] = { 0, 1, 2, 2, 2, 0, 3, 3, 3 };
static const char *STEP_NAME[9] = { "Buy", "Open", "Price", "Bulk", "Grade", "Open grade box", "Upgrade registry", "Sell slab", "Sell slab as bulk" };
static const char *PICKER_NAME[6] = { "Same set", "Any", "Least complete", "Next incomplete", "Registry incomplete", "Newest" };
static const int REP_ALL = 50;
static const int HAND_MAX = 500;
static const double NAP_MIN = 5.0, NAP_MAX = 30.0;
static const int MAX_SKILL = 10;

static int skill_ix(const String &k) {
	for (int i = 0; i < 3; i++) {
		if (k == SKILL_KEY[i]) {
			return i;
		}
	}
	return -1;
}

static double skill_duration(int sk, int lvl) {
	return SKILL_BASE[sk] * std::pow(0.78, double(lvl - 1));
}

static double tag_price(double mv, double level) {
	return std::fmax(0.01, js_round(mv * (1.0 + level) * 100.0) / 100.0);
}

static bool op_ok(const String &op, double x, double gv) {
	if (op == "none") {
		return x <= 0;
	}
	if (op == "lt") {
		return x < gv;
	}
	if (op == "le") {
		return x <= gv;
	}
	if (op == "eq") {
		return x == gv;
	}
	if (op == "ge") {
		return x >= gv;
	}
	if (op == "gt") {
		return x > gv;
	}
	return true;
}

// ---------- Small helpers ----------

void World::set_cur(Emp &e, int s) {
	if (s == e.cur_s && e.has_cur) {
		return;
	}
	e.cur_s = s;
	e.cur = s >= 0 ? Variant(sets[s].gid) : Variant();
	e.has_cur = true;
}

void World::set_sid(Emp &e, int s) {
	if (s == e.sid_s && e.has_sid && (s >= 0 || e.sid.get_type() == Variant::NIL)) {
		return;
	}
	e.sid_s = s;
	e.sid = s >= 0 ? Variant(sets[s].gid) : Variant();
	e.has_sid = true;
}

static HandItem pack_item(World &w, int s) {
	HandItem it;
	it.s = s;
	it.sid = w.sets[s].gid;
	return it;
}

void World::put_out(Emp &e, const HandItem &it) {
	if (e.has_out && int(e.out.size()) < HAND_MAX) {
		e.out.push_back(it);
	}
}

void World::out_pack(Emp &e) {
	if (!bj.on || bj.adds.empty()) {
		return;
	}
	const auto &last = bj.adds.back();
	for (int c : last.second) {
		HandItem it;
		it.s = last.first;
		it.c = c;
		it.sid = sets[last.first].gid;
		it.cid = sets[last.first].cards[c].gid;
		put_out(e, it);
	}
}

void World::end_step(Emp &e) {
	if (e.has_out) {
		e.hand = e.out;
		e.hand_k = e.out_k;
		e.has_hand = true;
		e.out.clear();
		e.has_out = false;
	}
}

double World::keep_of(const Step &st) const {
	return std::fmax(0.0, std::floor(st.has_keep ? st.keep : r_keepCopies));
}

void World::gain_xp(Emp &e, int skill) {
	if (e.lvl[skill] >= MAX_SKILL) {
		return;
	}
	e.xp[skill] += 1;
	if (e.xp[skill] >= js_round(25.0 * std::pow(double(e.lvl[skill]), 2.3))) {
		level_up(e, skill, false);
	}
}

void World::level_up(Emp &e, int skill, bool training) {
	e.lvl[skill] = std::min(MAX_SKILL, e.lvl[skill] + 1);
	e.xp[skill] = 0;
	stats.set("levelsGained", stats.get("levelsGained") + 1);
	game_log("staff", e.name + ": " + SKILL_CAP[skill] + " Lv " + String::num_int64(e.lvl[skill]) + (training ? " (trained)" : ""));
}

// ---------- Pickers ----------

const std::vector<int> &World::released_cached() {
	const double first = firstDay.get_type() == Variant::NIL ? -1e300 : num(firstDay);
	if (rel_day != dayn || rel_first != first) {
		rel = released();
		rel_day = dayn;
		rel_first = first;
	}
	return rel;
}

int World::pick_set(Emp &e, const Step &st) {
	switch (st.pk) {
		case 0:
			return e.cur_s;
		case 1:
			return -1;
		case 2: {
			int best = -1;
			double bf = 2.0;
			for (int s : released_cached()) {
				const double f = owned_frac(s);
				if (f < 1.0 - 1e-9 && f < bf) {
					bf = f;
					best = s;
				}
			}
			return best;
		}
		case 3:
			for (int s : released_cached()) {
				if (!(owned_frac(s) >= 1.0 - 1e-9)) {
					return s;
				}
			}
			return -1;
		case 4: {
			const std::vector<int> &rl = released_cached();
			const std::string key = u8(String(Variant(S.get(KS("_regVer"), 0)))) + "|" + std::to_string(rl.size());
			if (key == reg_key) {
				return reg_pick;
			}
			int found = -1;
			for (int s : rl) {
				int64_t pts, mx;
				registry_score(s, pts, mx);
				if (pts < mx) {
					found = s;
					break;
				}
			}
			reg_key = key;
			reg_pick = found;
			return found;
		}
		case 5: {
			const std::vector<int> &rl = released_cached();
			return rl.empty() ? -1 : rl.back();
		}
		case 6:
			return st.ps;
	}
	return -1;
}

int World::cheapest_booster() {
	int best = -1;
	double bp = INFINITY;
	for (int s : released_cached()) {
		if (!set_unlocked(s) || sold_out(s)) {
			continue;
		}
		const double p = booster_price(s);
		if (p < bp) {
			bp = p;
			best = s;
		}
	}
	return best;
}

bool World::check(Emp &e, Step &st) {
	const String &c = st.cond;
	if (c == "incomplete" || c == "complete" || c == "packs" || c == "nopacks") {
		int sid = pick_set(e, st);
		if (sid < 0 && st.pk == 0) {
			sid = r_buy_s;
			if (sid < 0) {
				return false;
			}
		}
		if (sid < 0) {
			return c == "complete" && (st.pk == 2 || st.pk == 3 || st.pk == 4);
		}
		set_cur(e, sid);
		if (c == "incomplete") {
			return !(owned_frac(sid) >= 1.0 - 1e-9);
		}
		if (c == "complete") {
			return owned_frac(sid) >= 1.0 - 1e-9;
		}
		if (c == "packs") {
			return stock.get(sets[sid].id) >= 1;
		}
		return stock.get(sets[sid].id) < 1;
	}
	if (c == "room") {
		return free_slots() > 0;
	}
	if (c == "money") {
		return money > num(st.val);
	}
	if (c == "slabs") {
		return !Dictionary(S[KS("slabs")]).is_empty();
	}
	if (c == "gradeRoom") {
		return slots_free() > 0;
	}
	if (c == "caseRoom") {
		return case_free() > 0;
	}
	return false;
}

// ---------- Buying, pricing, bulk ----------

bool World::task_buy(Emp &e, int only, bool fill) {
	const int cs = only >= 0 ? only : r_buy_s;
	if (cs < 0) {
		e.status = "no collection";
		return false;
	}
	if (!set_unlocked(cs)) {
		e.status = "locked";
		return false;
	}
	if (sold_out(cs)) {
		e.status = "sold out";
		return false;
	}
	const bool shop_wants = fill || stock.get(sets[cs].id) < r_stockTarget;
	if (shop_wants && storage_free() >= 1) {
		if (!buy_booster(cs, r_cashReserve)) {
			e.status = "cash reserve";
			return false;
		}
		return true;
	}
	if (!(warehouse_capacity() > 0)) {
		e.status = shop_wants ? "storage full" : "stock target";
		return false;
	}
	if (warehouse_free() < 1) {
		e.status = "warehouse full";
		return false;
	}
	if (money - booster_price(cs) < r_cashReserve - 1e-9) {
		e.status = "cash reserve";
		return false;
	}
	if (!buy_to_warehouse(cs, 1)) {
		e.status = "cash reserve";
		return false;
	}
	return true;
}

// Game._staff_price_one: 0 none, 1 full, 2 done
int World::staff_price_one(int only_set, double keep, bool keyed) {
	const double ver = binderVer;
	std::string key = only_set >= 0 ? sets[only_set].id : std::string("*");
	if (keyed) {
		key += "|" + fkey(keep);
	}
	auto it = spares_q.find(key);
	SpareQ *q = it != spares_q.end() ? &it->second : nullptr;
	while (true) {
		const bool stale = !q || num(q->day) != dayn || q->keep != keep;
		if (stale || q->i >= q->list.size()) {
			if (!stale && q->ver == ver && !q->acted) {
				return 0;
			}
			SpareQ n;
			n.day = dayn;
			n.keep = keep;
			n.ver = ver;
			for (auto &p : spares(keep, only_set, nullptr)) {
				n.list.push_back(p.first);
				n.mv.push_back(p.second);
			}
			spares_q[key] = std::move(n);
			q = &spares_q[key];
			continue;
		}
		const int s = q->list[q->i] >> 16, c = q->list[q->i] & 0xFFFF;
		if (copies(s, c) <= keep) {
			q->i++;
			continue;
		}
		const double v = q->mv[q->i];
		if (v >= r_bulkBelow && !free_slots()) {
			return 1;
		}
		q->i++;
		q->acted = true;
		if (v < r_bulkBelow) {
			sell_bulk(s, c, v);
			return 2;
		}
		list_card(s, c, 1, tag_price(v, r_priceLevel));
		return 2;
	}
}

// Routines._price_hand
bool World::price_hand(Emp &e, double keep) {
	for (size_t i = 0; i < e.hand.size(); i++) {
		const HandItem &it = e.hand[i];
		if (it.s < 0 || it.c < 0 || copies(it.s, it.c) <= keep) {
			continue;
		}
		const int s = it.s, c = it.c;
		const double v = mv(s, c);
		if (v < r_bulkBelow) {
			e.hand.erase(e.hand.begin() + i);
			sell_bulk(s, c, v);
			return true;
		}
		if (!free_slots()) {
			e.status = "showcase full";
			return false;
		}
		e.hand.erase(e.hand.begin() + i);
		list_card(s, c, 1, tag_price(v, r_priceLevel));
		return true;
	}
	e.status = "nothing to price";
	return false;
}

// Routines.bulk_one
bool World::bulk_one(int only_set, double keep, const Variant &below) {
	const double cap = below.get_type() == Variant::NIL ? r_bulkBelow : num(below);
	const std::string key = (only_set >= 0 ? sets[only_set].id : std::string("*")) + "|" + fkey(keep) + "|" + fkey(cap);
	const double ver = binderVer;
	auto f = bulk_q.find(key);
	SpareQ *q = f != bulk_q.end() ? &f->second : nullptr;
	for (int pass = 0; pass < 2; pass++) {
		if (!q || num(q->day) != dayn || (q->i >= q->list.size() && q->ver != ver)) {
			SpareQ n;
			n.day = dayn;
			n.ver = ver;
			for (auto &p : spares(keep, only_set, nullptr)) {
				if (cap > 0 && !(p.second < cap)) {
					continue;
				}
				n.list.push_back(p.first);
				n.mv.push_back(p.second);
			}
			std::reverse(n.list.begin(), n.list.end()); // cheapest first
			std::reverse(n.mv.begin(), n.mv.end());
			bulk_q[key] = std::move(n);
			q = &bulk_q[key];
		}
		while (q->i < q->list.size()) {
			const int s = q->list[q->i] >> 16, c = q->list[q->i] & 0xFFFF;
			if (copies(s, c) <= keep) {
				q->i++;
				continue;
			}
			take_from_binder(s, c, 1);
			earn(q->mv[q->i] * 0.3, "bulk");
			stats.set("bulkSold", stats.get("bulkSold") + 1);
			return true;
		}
		if (q->ver == ver) {
			break;
		}
	}
	return false;
}

// ---------- One routine step (Routines.run_step) ----------

bool World::run_step(Emp &e, Step &st) {
	const int what = st.what;
	int sid = pick_set(e, st);
	set_sid(e, sid);
	if (sid < 0 && (st.pk == 2 || st.pk == 3 || st.pk == 4)) {
		e.status = "all complete";
		return false;
	}
	if (what == 0 && st.pk == 1) {
		sid = cheapest_booster();
		if (sid < 0) {
			e.status = "sold out";
			return false;
		}
	}
	if (sid >= 0) {
		set_cur(e, sid);
	}
	if (MAKES[what] && (e.has_rep ? e.rep : 0) == 0) {
		e.out.clear();
		e.out_k = MAKES[what];
		e.has_out = true;
	}
	const bool hand = TAKES[what] && e.has_hand && e.hand_k == TAKES[what];
	switch (what) {
		case 0: { // buy
			if (task_buy(e, sid, st.rep == 0)) {
				if (sid >= 0) {
					put_out(e, pack_item(*this, sid));
				} else {
					HandItem it;
					it.s = r_buy_s;
					it.sid = String(r_buySet);
					put_out(e, it);
				}
				return true;
			}
			return false;
		}
		case 1: { // open
			if (hand) {
				while (!e.hand.empty()) {
					const HandItem it = e.hand.front();
					e.hand.erase(e.hand.begin());
					if (it.s < 0) {
						continue;
					}
					const std::string &id = sets[it.s].id;
					if (stock.get(id) < 1 && take_from_warehouse("b:" + id, 1) == 1) {
						stock.set(id, stock.get(id) + 1);
					}
					if (open_booster(it.s, nullptr)) {
						out_pack(e);
						return true;
					}
				}
				e.status = "nothing passed";
				return false;
			}
			const int cs = sid >= 0 ? sid : r_open_s;
			if (cs >= 0 && open_booster(cs, nullptr)) {
				out_pack(e);
				return true;
			}
			e.status = "no packs";
			if (sid >= 0 && take_from_warehouse("b:" + sets[sid].id, 1) == 1) {
				stock.set(sets[sid].id, stock.get(sets[sid].id) + 1);
				if (open_booster(sid, nullptr)) {
					out_pack(e);
					return true;
				}
			}
			return false;
		}
		case 2: { // price
			if (hand) {
				return price_hand(e, keep_of(st));
			}
			const int r = staff_price_one(sid, keep_of(st), true);
			if (r == 1) {
				e.status = "showcase full";
				return false;
			}
			if (r == 0) {
				e.status = "nothing to price";
				return false;
			}
			return true;
		}
		case 3: { // bulk
			if (hand) {
				const double cap = st.val.get_type() == Variant::NIL ? r_bulkBelow : num(st.val);
				const double keep = keep_of(st);
				for (size_t i = 0; i < e.hand.size(); i++) {
					const HandItem &it = e.hand[i];
					if (it.s < 0 || it.c < 0 || copies(it.s, it.c) <= keep) {
						continue;
					}
					const int s = it.s, c = it.c;
					const double v = mv(s, c);
					if (cap > 0 && v >= cap) {
						continue;
					}
					e.hand.erase(e.hand.begin() + i);
					take_from_binder(s, c, 1);
					earn(v * 0.3, "bulk");
					stats.set("bulkSold", stats.get("bulkSold") + 1);
					return true;
				}
				e.status = "nothing to sell";
				return false;
			}
			if (bulk_one(sid, keep_of(st), st.val)) {
				return true;
			}
			e.status = "nothing to sell";
			return false;
		}
		case 4: { // grade
			if (slots_free() <= 0) {
				e.status = "grading full";
				return false;
			}
			if (money - grading_fee(st.svc) < r_cashReserve) {
				e.status = "cash reserve";
				return false;
			}
			const int64_t mx = int64_t(st.mx);
			int os = -1, oc = -1;
			bool found;
			if (hand) {
				found = pick_from(e, keep_of(st), num(st.val), st.op, st.gv, mx, os, oc);
			} else {
				found = pick_card(sid, keep_of(st), num(st.val), st.op, st.gv, mx, os, oc);
			}
			if (!found) {
				e.status = "nothing to grade";
				return false;
			}
			return send_one(os, oc, st.svc);
		}
		case 5: { // slabopen
			const Variant box = g_grading->call(KS("next_unopened"), S);
			if (box.get_type() == Variant::NIL) {
				e.status = "no boxes";
				return false;
			}
			g_grading->call(KS("open_box"), S, SETS, box);
			const Array items = Dictionary(box)[KS("items")];
			for (int64_t i = 0; i < items.size(); i++) {
				const Array a = items[i];
				HandItem it;
				it.sid = a[0];
				it.cid = a[1];
				it.g = int(num(a[2]));
				auto f = set_ix.find(u8(it.sid));
				if (f != set_ix.end()) {
					it.s = f->second;
					auto c = sets[it.s].by_id.find(u8(it.cid));
					it.c = c != sets[it.s].by_id.end() ? c->second : -1;
				}
				put_out(e, it);
			}
			return true;
		}
		case 6:
		case 7:
		case 8: { // slabreg, slabsell, slabbulk
			if (what == 7 && case_free() <= 0) {
				e.status = "case full";
				return false;
			}
			const bool reg = what == 6;
			int os = -1, oc = -1, og = 0;
			bool in_case = false, found;
			if (hand) {
				found = pick_slab_from(e, st.op, st.gv, reg, os, oc, og, in_case);
			} else {
				found = pick_slab(sid, st.op, st.gv, reg, os, oc, og, in_case);
			}
			if (!found) {
				e.status = "no slabs";
				return false;
			}
			if (what == 6) {
				if (in_case && !bool(g_grading->call(KS("recall_one"), S, sets[os].gid, sets[os].cards[oc].gid, og))) {
					return false;
				}
				return register_slab(os, oc, og);
			}
			if (what == 7) {
				const double tag = tag_price(slab_value(os, oc, og), r_priceLevel);
				return int64_t(g_grading->call(KS("list_slab"), S, SETS, sets[os].gid, sets[os].cards[oc].gid, og, 1, tag)) > 0;
			}
			return bulk_slab(os, oc, og);
		}
	}
	return false;
}

// ---------- Routine tick (Routines.tick) ----------

String World::who(Emp &e, Routine &r) {
	return e.name + " [" + String(r.dict.get(KS("name"), "?")) + "]";
}

static String picker_text(World &w, Step &st, int sid) {
	String t = st.pk < 6 ? String(PICKER_NAME[st.pk]) : String(st.set);
	if (st.pk == 6 || st.pk == 7) {
		return sid < 0 ? t : w.sets[sid].gid;
	}
	if (st.pk == 0 && sid < 0) {
		return t + " -> none yet";
	}
	if (st.pk == 2 && sid >= 0) {
		std::vector<std::pair<double, int>> rows;
		for (int s : w.released_cached()) {
			rows.push_back({ w.owned_frac(s), s });
		}
		std::sort(rows.begin(), rows.end(), [&](auto &a, auto &b) {
			if (a.first != b.first) {
				return a.first < b.first;
			}
			return w.sets[a.second].gid < w.sets[b.second].gid;
		});
		String shown;
		for (size_t i = 0; i < rows.size() && i < 4; i++) {
			shown += (i ? ", " : "") + w.sets[rows[i].second].gid + " " + String::num_int64(int64_t(rows[i].first * 100.0)) + "%";
		}
		return t + " -> " + w.sets[sid].gid + " (" + shown + ")";
	}
	return t + (sid >= 0 ? " -> " + w.sets[sid].gid : (st.pk == 1 ? String(" -> all sets") : String(" -> none")));
}

String World::context(Step &st, int sid) {
	const String set = sid >= 0 ? sets[sid].gid : String("all");
	switch (st.what) {
		case 0: {
			String t = "cash " + money_text(money) + " reserve " + money_text(r_cashReserve) + " | storage " + String::num_int64(int64_t(storage_free())) +
					" free, warehouse " + String::num_int64(int64_t(warehouse_free())) + " free | target " + (st.rep == 0 ? String("fill") : String(Variant(rules[KS("stockTarget")])));
			if (sid >= 0) {
				t += " | " + sets[sid].gid + " stock " + String::num_int64(int64_t(stock.get(sets[sid].id))) + ", price " + money_text(booster_price(sid)) +
						", distributor " + String::num_int64(int64_t(supply(sid).left)) + " left";
			} else {
				t += " | shop rule set " + String(r_buySet);
			}
			return t;
		}
		case 1:
			if (sid < 0) {
				return "no set picked, shop rule set " + String(r_openSet);
			}
			return sets[sid].gid + " stock " + String::num_int64(int64_t(stock.get(sets[sid].id))) + ", warehouse " + String::num_int64(int64_t(wgoods.get("b:" + sets[sid].id))) +
					", binder " + String::num_int64(int64_t(owned_frac(sid) * 100.0)) + "%";
		case 2:
		case 3:
			return "showcase " + String::num_int64(int64_t(showcase.size())) + "/" + String::num_int64(40 + 20 * int64_t(up_showcase)) + " | keep " +
					String::num_int64(int64_t(keep_of(st))) + " | bulk below " + money_text(st.what == 2 || st.val.get_type() == Variant::NIL ? r_bulkBelow : num(st.val)) + " | set " + set;
		case 4: {
			String t = "slots " + String::num_int64(slots_free()) + " free | cash " + money_text(money) + " fee " + money_text(grading_fee(st.svc)) + " reserve " + money_text(r_cashReserve);
			const double keep = keep_of(st);
			auto sp = spares(keep, sid, nullptr);
			int64_t worth = 0, fits = 0;
			for (auto &p : sp) {
				if (p.second >= num(st.val)) {
					worth++;
					if (op_ok(st.op, double(reg_grade(p.first >> 16, p.first & 0xFFFF)), st.gv)) {
						fits++;
					}
				}
			}
			return t + " | set " + set + ": " + String::num_int64(int64_t(sp.size())) + " spares past keep " + String::num_int64(int64_t(keep)) + ", " + String::num_int64(worth) +
					" worth >= " + money_text(num(st.val)) + ", " + String::num_int64(fits) + " with registry grade " + st.op + " " + String::num_int64(int64_t(st.gv));
		}
		default:
			return "case " + String::num_int64(Array(S[KS("slabCase")]).size()) + " free " + String::num_int64(case_free());
	}
}

// Routines._log_step
void World::step_log(Emp &e, Routine &r, int pc, Step &st, bool ok, double m0, const String &note) {
	const int sid = e.sid_s;
	auto &memo = lskip[int64_t(e.id)];
	auto last = memo.find(pc);
	if (!ok && note.is_empty() && last != memo.end() && last->second.first == e.status && last->second.second == sid) {
		return;
	}
	const String id = String(get(e.dict, KS("id")));
	const String key = String(id) + " #" + String::num_int64(pc + 1) + " " + (ok ? String("ok") : e.status);
	const int lvl = !ok && !note.is_empty() ? 0 : 1;
	if (log_skip(lvl, "routine", key)) {
		if (ok || !note.is_empty()) {
			memo.erase(pc);
		} else {
			memo[pc] = { e.status, sid };
		}
		if (ok) {
			e.dict.erase(KS("_lwait"));
		}
		return;
	}
	const double dm = money - m0;
	const String head = who(e, r) + " #" + String::num_int64(pc + 1) + " " + STEP_NAME[st.what] + " " + picker_text(*this, st, sid);
	String res;
	if (ok) {
		res = "ok";
		if (std::fabs(dm) > 1e-9) {
			res += String(" ") + (dm >= 0 ? "+" : "-") + money_text(std::fabs(dm));
		}
	} else {
		res = "skip: " + e.status;
	}
	String line = String(head) + ": " + res + (note.is_empty() ? String() : " (" + note + ")");
	if (!ok || log_on(0)) {
		line += " | " + context(st, sid);
	}
	if (ok) {
		logic(1, "routine", line, key);
		memo.erase(pc);
		e.dict.erase(KS("_lwait"));
	} else if (!note.is_empty()) {
		logic(0, "routine", line, key);
		memo.erase(pc);
	} else {
		memo[pc] = { e.status, sid };
		logic(1, "routine", line, key);
	}
}

void World::tick_routine(Emp &e, Routine &r, double dt) {
	const int n = int(r.steps.size());
	if (!r.any_action) {
		e.status = "no steps";
		e.progress = 0;
		if (log_on(1)) {
			log_once(1, "routine", "wait " + String(get(e.dict, KS("id"))), "no steps", who(e, r) + ": routine has no action steps");
		}
		return;
	}
	if (pause && e.has_napLeft && e.napLeft > 0.0) {
		e.napLeft -= dt;
		e.progress += dt;
		return;
	}
	e.progress += dt;
	int guard = 0;
	while (guard < 4000) {
		guard++;
		int pc = e.has_pc ? e.pc : 0;
		pc = pc < 0 ? 0 : (pc > n ? n : pc);
		int walked = 0;
		while (walked <= 2 * n + 2) {
			walked++;
			if (pc >= n) {
				if (!(e.has_acted && e.acted)) {
					e.pc = 0;
					e.has_pc = true;
					e.has_hand = false;
					e.hand.clear();
					e.has_out = false;
					e.out.clear();
					e.status = e.has_why ? e.why : String("waiting");
					e.has_why = false;
					if (e.has_cap) {
						e.progress = std::fmin(e.progress, e.cap);
					}
					if (pause && naps) {
						double nap = (e.has_nap ? e.nap : 0.0) * 2.0;
						nap = nap < NAP_MIN ? NAP_MIN : (nap > NAP_MAX ? NAP_MAX : nap);
						e.nap = nap;
						e.has_nap = true;
						e.napLeft = nap;
						e.has_napLeft = true;
					}
					if (log_on(1) && Variant(e.status) != get(e.dict, KS("_lwait"))) {
						e.dict[KS("_lwait")] = e.status;
						logic(1, "routine", who(e, r) + ": pass with no action, waits (" + e.status + "); tries again next tick", "wait");
					}
					return;
				}
				pc = 0;
				e.acted = false;
				e.has_acted = true;
				e.has_why = false;
				e.has_hand = false;
				e.hand.clear();
				e.has_out = false;
				e.out.clear();
				if (!log_skip(0, "routine", String(get(e.dict, KS("id"))) + " top")) {
					logic(0, "routine", who(e, r) + ": end of pass, back to the top", String(get(e.dict, KS("id"))) + " top");
				}
				continue;
			}
			Step &st = r.steps[pc];
			if (st.doo == "if") {
				const bool yes = check(e, st);
				const int jp = r.jump[pc];
				const String key = String(get(e.dict, KS("id"))) + " #" + String::num_int64(pc + 1) + " if";
				if (!log_skip(0, "routine", key)) {
					logic(0, "routine", who(e, r) + " #" + String::num_int64(pc + 1) + " If " + st.cond + " " + picker_text(*this, st, e.cur_s) + ": " +
							(yes ? String("yes") : "no, jump to #" + String::num_int64((jp >= 0 ? jp : pc + 1) + 1)), key);
				}
				pc = yes ? pc + 1 : (jp >= 0 ? jp : pc + 1);
			} else if (st.doo == "else") {
				const int jp = r.jump[pc];
				pc = jp >= 0 ? jp : pc + 1;
			} else if (st.doo == "end") {
				pc++;
			} else {
				break;
			}
		}
		e.pc = pc;
		e.has_pc = true;
		if (pc >= n || r.steps[pc].what < 0) {
			e.pc = 0;
			e.status = "waiting";
			return;
		}
		Step &step = r.steps[pc];
		const int skill = SKILL_OF[step.what];
		const double dur = skill_duration(skill, e.lvl[skill]);
		e.cap = std::fmax(e.has_cap ? e.cap : 0.0, dur);
		e.has_cap = true;
		if (e.progress < dur) {
			e.status = "working";
			return;
		}
		int rep = e.has_rep ? e.rep : 0;
		const double m0 = money;
		const bool did = run_step(e, step);
		if (did) {
			e.has_nap = false;
			e.progress -= dur;
			gain_xp(e, skill);
			e.acted = true;
			e.has_acted = true;
			rep++;
			const int want = step.rep;
			bool next = (want > 0 && rep >= want) || rep >= REP_ALL;
			if (log_on(1)) {
				step_log(e, r, pc, step, true, m0, String::num_int64(rep) + "/" + (want > 0 ? String::num_int64(want) : String("all")) + (next ? ", next step" : ""));
			}
			// 3.10.0: Bulk from the binder repeats here.
			if (!next && step.what == 3 && !(e.has_hand && e.hand_k == 2)) {
				const int lvl = e.lvl[skill];
				const double keep = keep_of(step);
				const int lim = want > 0 ? std::min(want, REP_ALL) : REP_ALL;
				while (e.progress >= dur && rep < lim && e.lvl[skill] == lvl) {
					if (!bulk_one(e.sid_s, keep, step.val)) {
						break;
					}
					e.progress -= dur;
					gain_xp(e, skill);
					rep++;
				}
				next = rep >= lim;
			}
			if (next) {
				e.pc = pc + 1;
				rep = 0;
				end_step(e);
			}
			e.rep = rep;
			e.has_rep = true;
			e.status = "working";
		} else {
			if (log_on(1)) {
				step_log(e, r, pc, step, false, m0, rep ? "after " + String::num_int64(rep) + " done" : String());
			}
			if (!e.has_why) {
				e.why = e.status;
				e.has_why = true;
			}
			e.pc = pc + 1;
			e.rep = 0;
			e.has_rep = true;
			end_step(e);
		}
	}
}

// ---------- Jobs (Game._tick_jobs, _do_task) ----------

bool World::do_task(Emp &e, const String &task, int only, bool fill) {
	if (task == "buy") {
		return task_buy(e, only, fill);
	}
	if (task == "open") {
		const int cs = only >= 0 ? only : r_open_s;
		if (cs < 0 || !open_booster(cs, nullptr)) {
			e.status = "no packs";
			return false;
		}
		return true;
	}
	if (task == "price") {
		const int r = staff_price_one(only, std::fmax(0.0, std::floor(r_keepCopies)), false);
		if (r == 1) {
			e.status = "showcase full";
			return false;
		}
		if (r == 0) {
			e.status = "nothing to price";
			return false;
		}
		return true;
	}
	return false;
}

void World::tick_jobs(Emp &e, double dt) {
	struct Job {
		String task;
		int only;
		int skill;
	};
	std::vector<Job> jobs;
	Array jobs_v;
	const Variant t1 = get(e.dict, KS("task")), t2 = get(e.dict, KS("task2"));
	auto set_of = [&](const Variant &v) {
		if (v.get_type() != Variant::STRING) {
			return -1;
		}
		auto f = set_ix.find(u8(String(v)));
		return f != set_ix.end() ? f->second : -1;
	};
	if (truthy(t1)) {
		jobs.push_back({ String(t1), set_of(get(e.dict, KS("set"))), skill_ix(t1) });
		Array j;
		j.append(t1);
		j.append(get(e.dict, KS("set")));
		jobs_v.append(j);
	}
	if (truthy(t2)) {
		jobs.push_back({ String(t2), set_of(get(e.dict, KS("set2"))), skill_ix(t2) });
		Array j;
		j.append(t2);
		j.append(get(e.dict, KS("set2")));
		jobs_v.append(j);
	}
	if (jobs.empty()) {
		e.status = "idle";
		e.progress = 0;
		return;
	}
	for (Job &j : jobs) {
		if (j.skill < 0) {
			j.skill = 0;
		}
	}
	const int ji = e.has_job ? e.job : 0;
	const Job *cur = ji < int(jobs.size()) ? &jobs[ji] : &jobs[0];
	double dur = skill_duration(cur->skill, e.lvl[cur->skill]);
	e.progress += dt;
	int guard = 0;
	const String id = String(get(e.dict, KS("id")));
	while (e.progress >= dur && guard < 2000) {
		guard++;
		int done = -1;
		String why;
		for (int j = 0; j < int(jobs.size()); j++) {
			if (do_task(e, jobs[j].task, jobs[j].only, false)) {
				done = j;
				break;
			}
			if (j == 0) {
				why = e.status;
			}
		}
		if (done < 0) {
			e.status = why;
			e.progress = dur;
			if (log_on(1)) {
				log_once(1, "staff", "jobs " + id, why, e.name + ": no job can run, waits (" + why + ") | jobs " + String(Variant(jobs_v)));
			}
			return;
		}
		if (log_on(1)) {
			const String key = String(id) + " job " + String::num_int64(done);
			if (!log_skip(0, "staff", key)) {
				logic(0, "staff", e.name + ": job " + jobs[done].task + " " + String(Array(jobs_v[done])[1]) + " ok" + (done > 0 ? " (backup; primary: " + why + ")" : String()), key);
			}
			log_once(1, "staff", "jobs " + id, "ok", e.name + ": working on jobs " + String(Variant(jobs_v)));
		}
		e.progress -= dur;
		e.job = done;
		e.has_job = true;
		gain_xp(e, jobs[done].skill);
		cur = &jobs[done];
		dur = skill_duration(cur->skill, e.lvl[cur->skill]);
	}
	e.status = (e.has_job ? e.job : 0) > 0 ? "backup job" : "working";
}

// ---------- Game._tick_employee ----------

void World::tick_employee(Emp &e, double dt) {
	if (e.hiredDay.get_type() == Variant::NIL) {
		e.hiredDay = day;
	}
	double lv = double(e.lvl[0] + e.lvl[1] + e.lvl[2]);
	const double days = e.hiredDay.get_type() == Variant::NIL ? 0.0 : std::fmax(0.0, dayn - num(e.hiredDay));
	const double per_day = 2.0 * lv * (1.0 + std::fmin(0.5, 0.01 * days));
	const double due = per_day * dt / 600.0;
	if (money < due) {
		e.status = "unpaid";
		if (!e.lunpaid) {
			e.lunpaid = true;
			if (log_on(2)) {
				logic(2, "staff", e.name + ": unpaid (cash " + money_text(money) + ", due " + money_text(due) + "), waits", "unpaid");
			}
		}
		return;
	}
	if (e.lunpaid) {
		e.lunpaid = false;
		if (log_on(2)) {
			logic(2, "staff", e.name + ": paid again (" + money_text(per_day) + "/day)", "unpaid");
		}
	}
	spend(due, "salaries");
	stats.set("salariesPaid", stats.get("salariesPaid") + due);
	if (e.training) {
		e.status = "training";
		Dictionary t = e.dict[KS("training")];
		t[KS("left")] = num(t[KS("left")]) - dt;
		if (num(t[KS("left")]) <= 0) {
			const int skill = skill_ix(t[KS("skill")]);
			e.dict[KS("training")] = Variant();
			e.training = false;
			if (skill >= 0) {
				level_up(e, skill, true);
			}
		}
		return;
	}
	if (e.routine.get_type() != Variant::NIL) {
		auto f = routine_ix.find(int64_t(num(e.routine)));
		if (f != routine_ix.end() && double(int64_t(num(e.routine))) == num(e.routine)) {
			tick_routine(e, routines[f->second], dt);
			return;
		}
		e.routine = Variant();
	}
	tick_jobs(e, dt);
}

} // namespace ics_world
