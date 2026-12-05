// World: grading (scripts/core/grading.gd). Boxes, slabs, the registry and
// the slab case stay state dictionaries; money, the binder and stats are the
// world's. The slab order cache and the box/slab helpers that touch only those
// dictionaries are the GDScript ones, called back.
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

double buy_chance(double tag, double mv, double lenience); // world_rules.cpp
const char *feeling(double tag, double mv);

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

static const int64_t SLOTS_AT[14] = { 20, 40, 60, 100, 150, 250, 400, 600, 1000, 1500, 2500, 4000, 6000, 10000 };
static const int64_t BOX_MAX = 20;
static const int64_t DAY_MS = 600000;
static const double GRADES[6][2] = { { 10, 0.06 }, { 9, 0.28 }, { 8, 0.34 }, { 7, 0.20 }, { 6, 0.08 }, { 5, 0.04 } };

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

static void bump(Dictionary d, const char *key) {
	d[KS(key)] = int64_t(d.get(KS(key), 0)) + 1;
}

static double svc_fee(const String &svc) {
	return svc == "standard" ? 15.0 : svc == "express" ? 40.0 : 6.0;
}

static double svc_days(const String &svc) {
	return svc == "standard" ? 4.0 : svc == "express" ? 1.0 : 8.0;
}

double World::grading_fee(const String &svc) {
	double f = svc_fee(svc);
	f *= 1.0 - 0.05 * num(get(upgrades, KS("gradingFee")));
	return js_round(f * 100.0) / 100.0;
}

int64_t World::slots_free() {
	int64_t lvl = int64_t(num(upgrades.get(KS("gradingSlots"), 0)));
	lvl = lvl < 0 ? 0 : (lvl > 13 ? 13 : lvl);
	if (out_n < 0) {
		const Array boxes = Dictionary(S[KS("grading")])[KS("boxes")];
		out_n = 0;
		for (int64_t i = 0; i < boxes.size(); i++) {
			const Dictionary b = boxes[i];
			if (!truthy(b[KS("back")])) {
				out_n += Array(b[KS("items")]).size();
			}
		}
	}
	return SLOTS_AT[lvl] - out_n > 0 ? SLOTS_AT[lvl] - out_n : 0;
}

double World::day_now(int64_t now) {
	const int64_t g = now - int64_t(closedMs);
	const int64_t dn = int64_t(std::floor(double(g) / double(DAY_MS)));
	if (double(dn) != dayn) {
		return dayn;
	}
	int64_t m = g % DAY_MS;
	if (m < 0) {
		m += DAY_MS;
	}
	return dayn + 1.0 - double(DAY_MS - m) / double(DAY_MS);
}

double World::sent_now() {
	if (!(lastTick > 0)) {
		return dayn;
	}
	return day_now(int64_t(lastTick));
}

int64_t World::case_free() {
	const int64_t cap = 6 + 3 * int64_t(up_slabCase);
	const int64_t n = Array(S[KS("slabCase")]).size();
	return cap - n > 0 ? cap - n : 0;
}

double World::slab_value(int s, int c, int g) {
	static const double MULT[6] = { 0.6, 0.8, 1.0, 1.4, 2.5, 6.0 }; // 5..10
	const int k = g < 5 ? 5 : (g > 10 ? 10 : g);
	return mv(s, c) * MULT[k - 5];
}

int64_t World::slab_count(const String &sid, const String &cid, int g) {
	const Variant a = get(Dictionary(S[KS("slabs")]), sid);
	if (a.get_type() != Variant::DICTIONARY) {
		return 0;
	}
	const Variant b = get(Dictionary(a), cid);
	if (b.get_type() != Variant::DICTIONARY) {
		return 0;
	}
	return int64_t(num(get(Dictionary(b), String::num_int64(g))));
}

int64_t World::reg_grade(int s, int c) {
	const Variant m = get(Dictionary(S[KS("registry")]), sets[s].gid);
	return m.get_type() == Variant::DICTIONARY ? int64_t(num(get(Dictionary(m), sets[s].cards[c].gid))) : 0;
}

Dictionary World::out_cards() {
	return g_grading->call(KS("out_cards"), S);
}

// ---------- Boxes coming back (Grading.tick) ----------

bool World::grading_tick(int64_t now) {
	const double dn = now < 0 ? dayn : day_now(now);
	Dictionary gr = S[KS("grading")];
	Variant due = get(S, KS("_gradeDue"));
	if (due.get_type() == Variant::NIL) {
		double d = INFINITY;
		const Array boxes = gr[KS("boxes")];
		for (int64_t i = 0; i < boxes.size(); i++) {
			const Dictionary b = boxes[i];
			if (!truthy(b[KS("back")])) {
				d = std::fmin(d, num(b[KS("due")]));
			}
		}
		S[KS("_gradeDue")] = d;
		due = d;
	}
	if (dn < double(due)) {
		return false;
	}
	const Array boxes = gr[KS("boxes")];
	for (int64_t i = 0; i < boxes.size(); i++) {
		Dictionary b = boxes[i];
		if (truthy(b[KS("back")]) || dn < num(b[KS("due")])) {
			continue;
		}
		b[KS("back")] = true;
		const Array items = b[KS("items")];
		if (out_n >= 0) {
			out_n -= items.size();
		}
		int64_t best = 0;
		String what;
		for (int64_t k = 0; k < items.size(); k++) {
			const Array it = items[k];
			auto f = set_ix.find(u8(String(it[0])));
			if (f != set_ix.end() && sets[f->second].by_id.count(u8(String(it[1])))) {
				g_grading->call(KS("add_slab"), S, it[0], it[1], int64_t(num(it[2])), 1);
			}
			best = std::max(best, int64_t(num(it[2])));
			if (log_on(1)) {
				what += (k ? ", " : "") + String(it[0]) + "/" + String(it[1]) + " " + String::num_int64(int64_t(num(it[2])));
			}
		}
		const String id = String::num_int64(int64_t(num(b[KS("id")])));
		notify("grading", "Box #" + id + " is back: " + String::num_int64(items.size()) + " slabs, best " + String::num_int64(best));
		game_log("info", "Box #" + id + " back");
		logic(1, "grading", "box #" + id + " back: " + what, "back");
	}
	S.erase(KS("_gradeDue"));
	bump(S, "_gradeVer");
	return true;
}

// ---------- Collectors (Grading.tick_collectors) ----------

void World::tick_collectors(double dt) {
	Array sc = S[KS("slabCase")];
	if (sc.is_empty()) {
		if (S.has(KS("_colT"))) {
			S.erase(KS("_colT"));
		}
		return;
	}
	const double interval = 40.0 / ((1.0 + 0.2 * up_slabLights) * (1.0 + 0.03 * up_fame));
	double t = S.has(KS("_colT")) ? num(S[KS("_colT")]) : interval * 0.5;
	t -= dt;
	int guard = 0;
	while (t <= 0 && guard < 200 && sc.size()) {
		guard++;
		stats.set("collectors", stats.get("collectors") + 1);
		const double lo = std::log(10.0);
		const double hi = std::fmax(300.0, 120.0 * std::pow(1000.0 / 120.0, up_fame / 19.0));
		double budget = std::exp(lo + (std::log(hi) - lo) * r());
		std::vector<uint64_t> looked;
		Array looks;
		for (int i = 0; i < 2; i++) {
			double total = 0;
			std::vector<double> w;
			for (int64_t j = 0; j < sc.size(); j++) {
				const Dictionary it = sc[j];
				double x = 0;
				if (num(it[KS("p")]) <= budget && std::find(looked.begin(), looked.end(), dict_id(it)) == looked.end()) {
					auto f = set_ix.find(u8(String(it[KS("s")])));
					if (f != set_ix.end()) {
						auto c = sets[f->second].by_id.find(u8(String(it[KS("c")])));
						if (c != sets[f->second].by_id.end()) {
							x = std::fmax(0.01, slab_value(f->second, c->second, int(num(it[KS("g")]))));
						}
					}
				}
				w.push_back(x);
				total += x;
			}
			if (total <= 0) {
				break;
			}
			double x = r() * total;
			size_t pick = 0;
			while (pick + 1 < w.size()) {
				x -= w[pick];
				if (x > 0) {
					pick++;
				} else {
					break;
				}
			}
			const Dictionary it = sc[pick];
			looked.push_back(dict_id(it));
			const int s = set_ix[u8(String(it[KS("s")]))];
			const int c = sets[s].by_id[u8(String(it[KS("c")]))];
			const double v = slab_value(s, c, int(num(it[KS("g")])));
			const double p = num(it[KS("p")]);
			const bool bought = r() < buy_chance(p, v, 0.1);
			Dictionary look;
			look[KS("s")] = it[KS("s")];
			look[KS("c")] = it[KS("c")];
			look[KS("p")] = it[KS("p")];
			look[KS("f")] = feeling(p, v);
			look[KS("b")] = bought;
			look[KS("paid")] = 0.0;
			looks.append(look);
			if (!bought) {
				continue;
			}
			sc.remove_at(pick);
			budget -= p;
			const double paid = p * sale_multiplier(s);
			look[KS("paid")] = paid;
			earn(paid, "slabs");
			stats.set("slabsSold", stats.get("slabsSold") + 1);
			if (!quiet) {
				sales.append(paid);
			}
		}
		if (!quiet) {
			Dictionary ev;
			ev[KS("looks")] = looks;
			ev[KS("collector")] = true;
			looks_events.append(ev);
		}
		if (!log_skip(0, "grading", "collector")) {
			logic(0, "grading", "collector budget " + money_text(budget) + ": " + String(g_game->call(KS("_looks_text"), looks)), "collector");
		}
		t += interval * (0.5 + r());
	}
	S[KS("_colT")] = t;
}

// ---------- Picking cards to grade ----------

bool World::binder_adds_since(double since, std::unordered_map<int, std::vector<int>> &out) {
	if (!bj.on || bj.to != binderVer || since < bj.from || since > bj.to) {
		return false;
	}
	std::unordered_map<int, std::vector<char>> seen;
	for (size_t i = size_t(since - bj.from); i < bj.adds.size(); i++) {
		const auto &e = bj.adds[i];
		if (e.first < 0) {
			continue;
		}
		std::vector<char> &sn = seen[e.first];
		if (sn.empty()) {
			sn.assign(sets[e.first].cards.size(), 0);
		}
		std::vector<int> &o = out[e.first];
		for (int c : e.second) {
			if (c >= 0 && !sn[c]) {
				sn[c] = 1;
				o.push_back(c);
			}
		}
	}
	return true;
}

static String card_key(World &w, int s, int c) {
	return w.sets[s].gid + ":" + w.sets[s].cards[c].gid;
}

// Grading.pick_card (with the grade queue journal, 3.5.2)
bool World::pick_card(int only_set, double keep, double minv, const String &op, double gv, int64_t max_out, int &os, int &oc) {
	const Dictionary out = max_out > 0 ? out_cards() : Dictionary();
	const std::string key = (only_set >= 0 ? sets[only_set].id : std::string("*")) + "|" + fkey(keep) + "|" + fkey(minv) + "|" + u8(op) + "|" + fkey(gv);
	const double bv = binderVer;
	const double rv = num(S.get(KS("_regVer"), 0));
	const double gv2 = num(S.get(KS("_gradeVer"), 0));
	auto f = grade_q.find(key);
	SpareQ *q = f != grade_q.end() ? &f->second : nullptr;
	if (!q || num(q->day) != dayn || (q->i >= q->list.size() && (q->ver != bv || q->rv != rv))) {
		std::unordered_map<int, std::vector<int>> only;
		bool use_only = false;
		if (q && num(q->day) == dayn && q->rv == rv && q->gv == gv2 && !(flags & NO_JOURNAL)) {
			use_only = binder_adds_since(q->ver, only);
		}
		SpareQ n;
		n.day = dayn;
		n.ver = bv;
		n.rv = rv;
		n.gv = gv2;
		for (auto &p : spares(keep, only_set, use_only ? &only : nullptr)) {
			if (p.second >= minv) {
				n.list.push_back(p.first);
				n.mv.push_back(p.second);
			}
		}
		grade_q[key] = std::move(n);
		q = &grade_q[key];
	}
	while (q->i < q->list.size()) {
		const int s = q->list[q->i] >> 16, c = q->list[q->i] & 0xFFFF;
		if (copies(s, c) <= keep || (max_out > 0 && int64_t(out.get(card_key(*this, s, c), 0)) >= max_out) ||
				!op_ok(op, double(reg_grade(s, c)), gv)) {
			q->i++;
			continue;
		}
		os = s;
		oc = c;
		return true;
	}
	return false;
}

// Grading.pick_from: the priciest card on the hand that passes; taken off it.
bool World::pick_from(Emp &e, double keep, double minv, const String &op, double gv, int64_t max_out, int &os, int &oc) {
	const Dictionary out = max_out > 0 ? out_cards() : Dictionary();
	double best_mv = -1.0;
	int best_i = -1;
	for (size_t i = 0; i < e.hand.size(); i++) {
		const HandItem &it = e.hand[i];
		if (it.s < 0 || it.c < 0 || copies(it.s, it.c) <= keep ||
				(max_out > 0 && int64_t(out.get(card_key(*this, it.s, it.c), 0)) >= max_out) ||
				!op_ok(op, double(reg_grade(it.s, it.c)), gv)) {
			continue;
		}
		const double v = mv(it.s, it.c);
		if (v >= minv && v > best_mv) {
			best_mv = v;
			best_i = int(i);
		}
	}
	if (best_i < 0) {
		return false;
	}
	os = e.hand[best_i].s;
	oc = e.hand[best_i].c;
	e.hand.erase(e.hand.begin() + best_i);
	return true;
}

// ---------- Sending (Grading.send_one) ----------

static int64_t grade_roll(int64_t box, int64_t slot, const String &sid, const String &cid) {
	const String body = "grade|" + String::num_int64(box) + "|" + String::num_int64(slot) + "|" + sid + "|" + cid;
	const double r = ics_market::rand_body(std::string(body.utf8().get_data()));
	double acc = 0.0;
	for (int i = 0; i < 6; i++) {
		acc += GRADES[i][1];
		if (r < acc) {
			return int64_t(GRADES[i][0]);
		}
	}
	return int64_t(GRADES[5][0]);
}

bool World::send_one(int s, int c, const String &svc) {
	if (slots_free() <= 0 || money < grading_fee(svc)) {
		return false;
	}
	Dictionary gr = S[KS("grading")];
	Array boxes = gr[KS("boxes")];
	const double now = sent_now();
	Variant bv;
	for (int64_t i = 0; i < boxes.size(); i++) {
		const Dictionary b = boxes[i];
		if (!truthy(b[KS("back")]) && String(b[KS("svc")]) == svc && Array(b[KS("items")]).size() < BOX_MAX &&
				now - num(b[KS("sent")]) <= 0.1 * (num(b[KS("due")]) - num(b[KS("sent")]))) {
			bv = b;
		}
	}
	Dictionary box;
	if (bv.get_type() == Variant::NIL) {
		// Grading._new_box
		const int64_t id = int64_t(num(gr.get(KS("nextBox"), 1)));
		gr[KS("nextBox")] = id + 1;
		const double days = svc_days(svc) * (1.0 - 0.05 * num(get(upgrades, KS("gradingSpeed"))));
		box[KS("id")] = id;
		box[KS("svc")] = svc;
		box[KS("sent")] = now;
		box[KS("due")] = now + days;
		box[KS("back")] = false;
		box[KS("seen")] = false;
		box[KS("items")] = Array();
		boxes.append(box);
		S.erase(KS("_gradeDue"));
	} else {
		box = bv;
	}
	// Grading._put
	if (copies(s, c) < 1 || money < grading_fee(svc)) {
		if (Array(box[KS("items")]).is_empty()) {
			boxes.erase(box);
		}
		return false;
	}
	take_from_binder(s, c, 1);
	binderVer += 1;
	has_binderVer = true;
	const double fee = grading_fee(svc);
	spend(fee, "grading");
	Array items = box[KS("items")];
	const int64_t slot = items.size();
	const String &sid = sets[s].gid, &cid = sets[s].cards[c].gid;
	Array it;
	it.append(sid);
	it.append(cid);
	it.append(grade_roll(int64_t(num(box[KS("id")])), slot, sid, cid));
	items.append(it);
	if (out_n >= 0) {
		out_n++;
	}
	stats.set("cardsGraded", stats.get("cardsGraded") + 1);
	if (!log_skip(1, "grading", "send")) {
		logic(1, "grading", String(sid) + "/" + cid + " into box #" + String::num_int64(int64_t(num(box[KS("id")]))) + " (" + svc + ", " + money_text(fee) + ", back day " +
				String::num(num(box[KS("due")]), 2).pad_decimals(2) + "); cash " + money_text(money), "send");
	}
	const Variant memo = get(S, KS("_outMemo"));
	const bool live = memo.get_type() == Variant::DICTIONARY && int64_t(Dictionary(memo)[KS("v")]) == int64_t(S.get(KS("_gradeVer"), 0));
	bump(S, "_gradeVer");
	if (live) {
		Dictionary mm = memo;
		Dictionary m = mm[KS("m")];
		const String k = String(sid) + ":" + cid;
		m[k] = int64_t(m.get(k, 0)) + 1;
		mm[KS("v")] = int64_t(S[KS("_gradeVer")]);
	}
	return true;
}

// ---------- Slabs ----------

bool World::register_slab(int s, int c, int g) {
	const String &sid = sets[s].gid, &cid = sets[s].cards[c].gid;
	const int64_t old = reg_grade(s, c);
	if (!(slab_count(sid, cid, g) > 0 && g > old)) {
		return false;
	}
	g_grading->call(KS("take_slab"), S, sid, cid, g, 1);
	if (old > 0) {
		g_grading->call(KS("add_slab"), S, sid, cid, old, 1);
	}
	Dictionary reg = S[KS("registry")];
	if (!reg.has(sid)) {
		reg[sid] = Dictionary();
	}
	Dictionary rr = reg[sid];
	rr[cid] = g;
	stats.set("slabsRegistered", stats.get("slabsRegistered") + 1);
	logic(1, "grading", "registry " + String(sid) + "/" + cid + ": grade " + String::num_int64(g) + " (was " + String::num_int64(old) + ")", "registry");
	bump(S, "_regVer");
	refresh_bonus(s);
	return true;
}

bool World::bulk_slab(int s, int c, int g) {
	if (int64_t(g_grading->call(KS("take_slab"), S, sets[s].gid, sets[s].cards[c].gid, g, 1)) < 1) {
		return false;
	}
	earn(slab_value(s, c, g) * 0.3, "slabs");
	stats.set("slabsSold", stats.get("slabsSold") + 1);
	bump(S, "_slabVer");
	return true;
}

// Grading.pick_slab_from
bool World::pick_slab_from(Emp &e, const String &op, double gv, bool for_registry, int &os, int &oc, int &og, bool &in_case) {
	int best_i = -1;
	double best_mv = 0;
	bool best_case = false;
	const Array sc = S[KS("slabCase")];
	for (size_t i = 0; i < e.hand.size(); i++) {
		const HandItem &it = e.hand[i];
		if (it.s < 0 || it.c < 0) {
			continue;
		}
		const int g = it.g;
		if (!op_ok(op, g, gv) || (for_registry && g <= reg_grade(it.s, it.c))) {
			continue;
		}
		const bool owned = slab_count(it.sid, it.cid, g) > 0;
		bool cased = false;
		if (!owned && for_registry) {
			for (int64_t k = 0; k < sc.size(); k++) {
				const Dictionary x = sc[k];
				if (String(x[KS("s")]) == it.sid && String(x[KS("c")]) == it.cid && int(num(x[KS("g")])) == g) {
					cased = true;
					break;
				}
			}
		}
		if (!owned && !cased) {
			continue;
		}
		const double v = slab_value(it.s, it.c, g);
		if (best_i < 0 || v > best_mv) {
			best_i = int(i);
			best_mv = v;
			best_case = !owned;
		}
	}
	if (best_i < 0) {
		return false;
	}
	os = e.hand[best_i].s;
	oc = e.hand[best_i].c;
	og = e.hand[best_i].g;
	in_case = best_case;
	e.hand.erase(e.hand.begin() + best_i);
	return true;
}

// Grading.pick_slab (GDScript: it keeps the slab order cache).
bool World::pick_slab(int only_set, const String &op, double gv, bool for_registry, int &os, int &oc, int &og, bool &in_case) {
	const Variant p = g_grading->call(KS("pick_slab"), S, SETS, only_set >= 0 ? Variant(sets[only_set].gid) : Variant(), op, gv, for_registry);
	if (p.get_type() != Variant::ARRAY) {
		return false;
	}
	const Array a = p;
	auto f = set_ix.find(u8(String(Dictionary(a[0])[KS("id")])));
	if (f == set_ix.end()) {
		return false;
	}
	auto c = sets[f->second].by_id.find(u8(String(Dictionary(a[1])[KS("id")])));
	if (c == sets[f->second].by_id.end()) {
		return false;
	}
	os = f->second;
	oc = c->second;
	og = int(num(a[2]));
	in_case = bool(a[3]);
	return true;
}

} // namespace ics_world
