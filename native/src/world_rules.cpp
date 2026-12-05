// World: supply and calendar, collection bonus, buying and opening, spares,
// customers, market days, properties, unlocks and the tick (Game.tick).
#include "world.h"
#include "market.h"
#include "sim.h"

#include <godot_cpp/classes/time.hpp>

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

static std::string inum(int64_t v) {
	return std::to_string(v);
}

static double market_rand(const std::string &body) {
	return ics_market::rand_body(body);
}

void World::setup(const Dictionary &env) {
	g_game = env[KS("game")];
	g_grading = env[KS("grading")];
	g_supply = env[KS("supply")];
	g_market = env[KS("market")];
	g_routines = env[KS("routines")];
	g_log = env[KS("log")];
	accessories = env[KS("accessories")];
	rival_names = env[KS("RIVAL_NAMES")];
}

void World::prof_add(const char *k, uint64_t t0) {
	auto &e = prof[k];
	e.first += int64_t(Time::get_singleton()->get_ticks_usec() - t0);
	e.second++;
}

bool World::js_int(const String &s, int64_t &v) {
	if (s.is_valid_int() && (s == "0" || (!s.begins_with("0") && !s.begins_with("-") && !s.begins_with("+"))) && s.to_int() < 4294967295LL) {
		v = s.to_int();
		return true;
	}
	return false;
}

// Game.storage_at
double storage_at(int64_t level) {
	const double curve = 20.0 * std::pow(10000.0 / 20.0, double(level) / 20.0);
	const double v = std::fmax(20.0 + 10.0 * double(level), curve);
	if (v < 100) {
		return js_round(v);
	}
	if (v < 1000) {
		return js_round(v / 10.0) * 10.0;
	}
	return js_round(v / 50.0) * 50.0;
}

// ---------- Supply and calendar ----------

double World::release_day(int s) {
	if (firstDay.get_type() == Variant::NIL) {
		return INFINITY;
	}
	double d = num(firstDay) + sets[s].release_index * 12.0;
	const Variant rd = get(S, KS("releaseDelay"));
	if (rd.get_type() == Variant::DICTIONARY) {
		const Variant delay = Dictionary(rd).get(sets[s].gid, 0);
		if (delay.get_type() == Variant::INT || delay.get_type() == Variant::FLOAT) {
			d += double(delay);
		}
	}
	const Variant all = get(S, KS("_releaseAll"));
	if (all.get_type() != Variant::NIL) {
		return std::fmin(d, std::fmax(num(firstDay), num(all)));
	}
	return d;
}

bool World::set_unlocked(int s) {
	return truthy(day) && dayn >= release_day(s);
}

Supply &World::supply(int s) {
	Supply &m = sets[s].sup;
	if (!m.present) {
		const Dictionary md = g_supply->call(KS("supply_of"), S, sets[s].dict);
		m.present = true;
		m.dict = md;
		m.run = num(md[KS("run")]);
		m.printed = num(md[KS("printed")]);
		m.left = num(md[KS("left")]);
		m.held = num(md[KS("held")]);
		m.reprints = num(md[KS("reprints")]);
		m.age = num(md[KS("age")]);
		m.out = truthy(md[KS("out")]);
		m.hist.clear();
		const Array h = md[KS("hist")];
		for (int64_t i = 0; i < h.size(); i++) {
			m.hist.push_back(num(h[i]));
		}
	}
	return m;
}

static double scarcity_at(double left, double printed) {
	return js_round(1.0 / std::fmax(0.02, left / printed) * 10000.0) / 10000.0;
}

double World::booster_price(int s) {
	Supply &m = supply(s);
	return sets[s].wholesale * std::pow(scarcity_at(m.left, m.printed), 0.25);
}

bool World::sold_out(int s) {
	return supply(s).left < 1;
}

std::vector<int> World::released() {
	std::vector<int> out;
	for (int s = 0; s < int(sets.size()); s++) {
		if (set_unlocked(s)) {
			out.push_back(s);
		}
	}
	return out;
}

static const double RIVALS[20] = { 0.006, 0.005, 0.0045, 0.004, 0.0035, 0.003, 0.003, 0.0025, 0.0025, 0.002,
	0.002, 0.0018, 0.0015, 0.0015, 0.0012, 0.001, 0.001, 0.0008, 0.0006, 0.0005 };

void World::step_day(int s, bool latest, double &bought, double &reprinted, std::vector<String> &names) {
	Supply &m = supply(s);
	const std::string &id = sets[s].id;
	m.age = double(int64_t(m.age) + 1);
	const int64_t age = int64_t(m.age);
	const std::string pre = "supply|" + id + "|" + inum(age) + "|";
	const double hype = 0.2 + 0.8 * std::exp(-double(age) / 66.0);
	if (m.held > 0 && market_rand(pre + "ret") < 0.12) {
		const double n = std::fmin(m.held, js_round(m.run * 0.008 * market_rand(pre + "retn")));
		m.held -= n;
		m.left += n;
	}
	const double floor_v = m.printed * 0.1;
	for (int i = 0; i < 20; i++) {
		if (market_rand(pre + "buy|" + inum(i)) >= 0.6) {
			continue;
		}
		const double want = js_round(m.run * RIVALS[i] * hype * (0.5 + market_rand(pre + "amt|" + inum(i))));
		const double n = std::fmax(0.0, std::fmin(want, std::floor(m.left - floor_v)));
		if (n == 0) {
			continue;
		}
		m.left -= n;
		m.held += n;
		if (n >= m.run * 0.006) {
			bought += n;
			const String nm = i < rival_names.size() ? String(rival_names[i]) : String("A rival shop");
			if (std::find(names.begin(), names.end(), nm) == names.end()) {
				names.push_back(nm);
			}
		}
	}
	auto reprint_size = [&](int64_t k) {
		return 0.32 + (0.64 - 0.32) * market_rand("supply|" + id + "|reprint|" + inum(k));
	};
	if (m.left / m.printed < 0.35 && market_rand(pre + "rep") < 0.03) {
		double f = reprint_size(int64_t(m.reprints));
		if (!latest) {
			for (int64_t k = 0; k < int64_t(m.reprints); k++) {
				f = std::fmin(f, reprint_size(k));
			}
			if (m.reprints != 0) {
				f = std::fmin(f, (m.printed - m.run) / m.reprints / m.run);
			}
		}
		const double n = js_round(m.run * f);
		m.printed += n;
		m.left += n;
		m.reprints = double(int64_t(m.reprints) + 1);
		reprinted += n;
	}
	m.hist.push_back(scarcity_at(m.left, m.printed));
	if (m.hist.size() > 30) {
		m.hist.erase(m.hist.begin(), m.hist.end() - 30);
	}
}

void World::advance_supply() {
	for (int s = 0; s < int(sets.size()); s++) {
		if (!set_unlocked(s)) {
			continue;
		}
		Supply &m = supply(s);
		Set &cs = sets[s];
		if (!m.out) {
			m.out = true;
			if (cs.release_index > 0) {
				game_log("release", cs.name + " is out");
				notify("release", cs.name + " is out", "Boosters are at the distributor. Some customers will ask for it.");
			}
		}
		const double rd = release_day(s);
		const double age = dayn - rd;
		double next = INFINITY;
		for (int o = 0; o < int(sets.size()); o++) {
			if (sets[o].release_index > cs.release_index) {
				next = std::fmin(next, release_day(o));
			}
		}
		const double left0 = m.left;
		double bought = 0, reprinted = 0;
		std::vector<String> names;
		while (m.age < age) {
			const bool latest = rd + m.age + 1 < next;
			step_day(s, latest, bought, reprinted, names);
		}
		if (!log_skip(0, "supply", "day " + cs.gid)) {
			const int64_t d = int64_t(m.left - left0);
			logic(0, "supply", cs.gid + " day " + String::num_int64(int64_t(age)) + ": distributor " + String::num_int64(int64_t(m.left)) + " left (" + (d >= 0 ? "+" : "") + String::num_int64(d) +
				": rivals -" + String::num_int64(int64_t(bought)) + ", reprint +" + String::num_int64(int64_t(reprinted)) + "), market held " + String::num_int64(int64_t(m.held)) + ", price " + money_text(booster_price(s)), "day " + cs.gid);
		}
		if (bought != 0 && bought >= 0.03 * left0) {
			String who;
			if (names.size() > 2) {
				who = names[0] + ", " + names[1] + " and " + String::num_int64(int64_t(names.size()) - 2) + " more";
			} else {
				for (size_t i = 0; i < names.size(); i++) {
					who += (i ? " and " : "") + names[i];
				}
			}
			const String cnt = g_game->call(KS("_fmt_count"), bought);
			const String pct = g_game->call(KS("_pct_change"), -bought, left0);
			notify("rival", cs.name + ": rival shops stock up", who + " bought " + cnt + " boosters. Distributor supply " + pct + ". Booster prices may rise.");
		}
		if (reprinted != 0) {
			game_log("reprint", cs.name + ": reprint hits the market");
			const String cnt = g_game->call(KS("_fmt_count"), reprinted);
			const String pct = g_game->call(KS("_pct_change"), reprinted, std::fmax(1.0, m.left - reprinted));
			notify("reprint", cs.name + ": reprint hits the market", String(cnt) + " new boosters. Distributor supply " + pct + ". Booster prices may drop.");
		}
	}
	// Game._refresh_open
	Dictionary open;
	for (int s = 0; s < int(sets.size()); s++) {
		if (sets[s].release_index > 0) {
			open[sets[s].gid] = set_unlocked(s);
		}
	}
	S[KS("_open")] = open;
}

// ---------- Collection ----------

double World::milestone_bonus(int s) {
	const Set &cs = sets[s];
	const double total = double(cs.cards.size());
	const double frac = total ? double(cs.seen_n) / total : 0.0;
	static const double AT[4] = { 0.25, 0.5, 0.75, 1.0 };
	static const double BONUS[4] = { 0.02, 0.04, 0.06, 0.10 };
	double b = 0;
	for (int i = 0; i < 4; i++) {
		if (frac >= AT[i]) {
			b = BONUS[i];
		}
	}
	return b;
}

double World::registry_score(int s, int64_t &pts, int64_t &mx) {
	const Variant rv = get(Dictionary(S[KS("registry")]), sets[s].gid);
	pts = 0;
	if (rv.get_type() == Variant::DICTIONARY) {
		const Dictionary reg = rv;
		const Array ks = reg.keys();
		for (int64_t i = 0; i < ks.size(); i++) {
			if (sets[s].by_id.count(u8(String(ks[i])))) {
				pts += int64_t(num(reg[ks[i]]));
			}
		}
	}
	mx = 10 * int64_t(sets[s].cards.size());
	return mx ? double(pts) / double(mx) : 0.0;
}

double World::registry_bonus(int s) {
	const Dictionary reg = S[KS("registry")];
	if (reg.is_empty() || !reg.has(sets[s].gid)) {
		return 0.0;
	}
	int64_t pts, mx;
	const double frac = registry_score(s, pts, mx);
	static const double AT[4] = { 0.25, 0.5, 0.75, 0.9 };
	static const double BONUS[4] = { 0.02, 0.04, 0.06, 0.10 };
	int tier = -1;
	for (int i = 0; i < 4; i++) {
		if (frac >= AT[i] - 1e-9) {
			tier = i;
		}
	}
	return tier >= 0 ? BONUS[tier] : 0.0;
}

void World::refresh_bonus(int s) {
	sets[s].bonus = milestone_bonus(s) + registry_bonus(s);
	sets[s].bonus_set = true;
}

void World::milestone(int s) {
	const double before = sets[s].bonus_set ? sets[s].bonus : 0.0;
	refresh_bonus(s);
	if (sets[s].bonus > before) {
		const double total = double(sets[s].cards.size());
		const double frac = total ? double(sets[s].seen_n) / total : 0.0;
		game_log("milestone", sets[s].name + ": " + String::num_int64(int64_t(js_round(frac * 100.0))) + "% discovered");
	}
}

double World::owned_frac(int s) {
	const double total = double(sets[s].cards.size());
	if (!total) {
		return 1.0;
	}
	return sets[s].has_binder ? double(sets[s].binder_n) / total : 0.0;
}

// ---------- Buying and opening ----------

bool World::buy_booster(int s, double reserve) {
	const double sf = storage_free();
	const int room = sf >= 1 ? 1 : (warehouse_free() >= 1 ? 2 : 0);
	if (!(set_unlocked(s) && !sold_out(s) && room != 0 && money - booster_price(s) >= reserve - 1e-9)) {
		return false;
	}
	spend(booster_price(s), "boosters");
	supply(s).left -= 1;
	if (room == 2) {
		const std::string g = "b:" + sets[s].id;
		wgoods.set(g, wgoods.get(g) + 1.0);
	} else {
		stock.set(sets[s].id, stock.get(sets[s].id) + 1.0);
	}
	stats.set("boostersBought", stats.get("boostersBought") + 1);
	return true;
}

bool World::buy_to_warehouse(int s, double n) {
	const double room = std::floor(warehouse_free() / 1.0);
	const double want = std::fmin(n, room);
	int64_t k = 0;
	if (!set_unlocked(s)) {
		return false;
	}
	while (double(k) < want) {
		const double lot = std::fmin(std::fmin(want - double(k), 100.0), std::floor(supply(s).left / 1.0));
		if (lot <= 0) {
			break;
		}
		const double unit = booster_price(s);
		const double afford = std::fmin(lot, std::floor((money + 1e-9) / unit));
		if (afford <= 0) {
			break;
		}
		spend(unit * afford, "boosters");
		supply(s).left -= afford;
		k += int64_t(afford);
		if (afford < lot) {
			break;
		}
	}
	stats.set("boostersBought", stats.get("boostersBought") + double(k));
	if (k) {
		const std::string g = "b:" + sets[s].id;
		wgoods.set(g, wgoods.get(g) + double(k));
	}
	return k > 0;
}

bool World::open_booster(int s, std::vector<int> *ids_out) {
	Set &cs = sets[s];
	if (!(stock.get(cs.id) > 0)) {
		return false;
	}
	stock.set(cs.id, stock.get(cs.id) - 1);
	stats.set("boostersOpened", stats.get("boostersOpened") + 1);
	if (!cs.has_seen) {
		cs.has_seen = true;
		seen_order.push_back(s);
	}
	if (!cs.has_binder) {
		cs.has_binder = true;
		binder_order.push_back(s);
	}
	// Game.roll_booster: reveal order, most common first (stable).
	std::vector<int> got;
	std::vector<int> ranks;
	for (const Slot &sl : cs.slots) {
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
			if (rar < 0 || rar >= int(cs.by_rarity.size()) || cs.by_rarity[rar].empty()) {
				continue;
			}
			const std::vector<int> &pool = cs.by_rarity[rar];
			const int c = pool[size_t(std::floor(r() * double(pool.size())))];
			const int rank = cs.cards[c].rank;
			size_t at = got.size();
			while (at > 0 && ranks[at - 1] > rank) {
				at--;
			}
			got.insert(got.begin() + at, c);
			ranks.insert(ranks.begin() + at, rank);
		}
	}
	bool discovered = false;
	for (int c : got) {
		if (!cs.seen[c]) {
			cs.seen[c] = 1;
			cs.sdirty = true;
			cs.seen_n++;
			cs.sorder.push_back(c);
			discovered = true;
		}
		add_to_binder(s, c, 1.0);
	}
	journal_adds(s, got);
	if (ids_out) {
		*ids_out = got;
	}
	if (discovered) {
		milestone(s);
	}
	return true;
}

int64_t World::list_card(int s, int c, double n, double price) {
	if (!(price > 0)) {
		return 0;
	}
	const int64_t k = take_from_binder(s, c, std::fmin(n, double(free_slots())));
	const double p = js_round(price * 100.0) / 100.0;
	for (int64_t i = 0; i < k; i++) {
		Item it;
		it.s = s;
		it.c = c;
		it.p = p;
		showcase.push_back(it);
		showcase_dirty = true;
	}
	stats.set("cardsPriced", stats.get("cardsPriced") + double(k));
	stats.set("cardsListed", stats.get("cardsListed") + double(k));
	return k;
}

void World::sell_bulk(int s, int c, double v) {
	take_from_binder(s, c, 1);
	earn(v * 0.3, "bulk");
	stats.set("bulkSold", stats.get("bulkSold") + 1);
}

// Game.spares: [(set << 16 | card, mv)], priciest first, ties in JS key order.
std::vector<std::pair<int, double>> World::spares(double keep, int only_set, const std::unordered_map<int, std::vector<int>> *only) {
	struct Row {
		int k;
		double mv;
	};
	std::vector<Row> out;
	for (int s : binder_order) {
		Set &cs = sets[s];
		if ((only_set >= 0 && s != only_set) || (only && !only->count(s))) {
			continue;
		}
		std::vector<std::pair<int64_t, int>> ints;
		std::vector<int> rest;
		auto add = [&](int c) {
			if (c < 0 || !cs.in_binder[c] || !(cs.binder[c] > keep)) {
				return;
			}
			if (cs.cards[c].jsint >= 0) {
				ints.push_back({ cs.cards[c].jsint, c });
			} else {
				rest.push_back(c);
			}
		};
		if (only) {
			// only[sid]: the cards in the order they first came in the journal
			for (int c : only->at(s)) {
				add(c);
			}
		} else {
			for (int c : cs.border) {
				add(c);
			}
		}
		std::stable_sort(ints.begin(), ints.end(), [](const std::pair<int64_t, int> &x, const std::pair<int64_t, int> &y) { return x.first < y.first; });
		for (auto &p : ints) {
			out.push_back({ (s << 16) | p.second, mv(s, p.second) });
		}
		for (int c : rest) {
			out.push_back({ (s << 16) | c, mv(s, c) });
		}
	}
	std::vector<int> idx(out.size());
	for (size_t i = 0; i < idx.size(); i++) {
		idx[i] = int(i);
	}
	std::sort(idx.begin(), idx.end(), [&](int x, int y) {
		const double ax = -out[x].mv, ay = -out[y].mv;
		if (ax != ay) {
			return ax < ay;
		}
		return x < y;
	});
	std::vector<std::pair<int, double>> res;
	res.reserve(out.size());
	for (int i : idx) {
		res.push_back({ out[i].k, out[i].mv });
	}
	return res;
}

// ---------- Customers ----------

double World::campaign_customers() {
	if (!has_campaign || !(campaign_left > 0)) {
		return 0.0;
	}
	if (campaign_kind == "flyers") {
		return 0.25;
	}
	if (campaign_kind == "radio") {
		return 0.5;
	}
	if (campaign_kind == "tv") {
		return 1.0;
	}
	return 0.0;
}

double World::campaign_budget() {
	if (!has_campaign || !(campaign_left > 0)) {
		return 0.0;
	}
	if (campaign_kind == "radio") {
		return 0.1;
	}
	if (campaign_kind == "tv") {
		return 0.25;
	}
	return 0.0;
}

double World::customer_interval() {
	return 6.0 / ((1.0 + 0.25 * up_marketing) * (1.0 + 0.03 * up_fame) * (1.0 + campaign_customers()));
}

double World::budget_cap() {
	return 120.0 * (1.0 + up_fame / 19.0);
}

double World::customer_budget() {
	const double fame = up_fame;
	const double cap = budget_cap();
	const double boost = 1.0 + campaign_budget();
	if (fame > 0) {
		const double share = 0.10 + (0.35 - 0.10) * (fame - 1.0) / (19.0 - 1.0);
		if (r() < share) {
			const double rich = 120.0 * std::pow(1000.0 / 120.0, fame / 19.0);
			return boost * cap * std::pow(rich / cap, r());
		}
	}
	return boost * 2.0 * std::pow(cap / 2.0, r());
}

double buy_chance(double tag, double mv, double lenience) {
	static const double C[9][2] = { { 0.8, 1.0 }, { 0.9, 0.95 }, { 1.0, 0.9 }, { 1.1, 0.75 }, { 1.2, 0.6 }, { 1.3, 0.45 }, { 1.4, 0.15 }, { 1.5, 0.05 }, { 1.6, 0.01 } };
	const double r = (mv > 0 ? tag / mv : INFINITY) - lenience;
	if (r <= C[0][0]) {
		return 1.0;
	}
	for (int i = 1; i < 9; i++) {
		if (r <= C[i][0] + 1e-9) {
			const double x0 = C[i - 1][0], y0 = C[i - 1][1], x1 = C[i][0], y1 = C[i][1];
			return y0 + (y1 - y0) * std::fmin(1.0, (r - x0) / (x1 - x0));
		}
	}
	return 0.0;
}

const char *feeling(double tag, double mv) {
	const double r = tag / mv;
	if (r <= 0.995) {
		return "cheap";
	}
	if (r <= 1.105) {
		return "fair";
	}
	if (r <= 1.305) {
		return "pricey";
	}
	return "steep";
}

static void push_feedback(World &w, const Dictionary &fb) {
	Variant av = w.S.get(KS("_feedback"), Variant());
	if (av.get_type() != Variant::ARRAY) {
		av = Array();
		w.S[KS("_feedback")] = av;
	}
	Array a = av;
	a.append(fb);
	while (a.size() > 200) {
		a.pop_front();
	}
	w.feedbackVer = double(int64_t(w.feedbackVer) + 1);
	w.has_feedbackVer = true;
}

void World::customer_visit() {
	stats.set("customers", stats.get("customers") + 1);
	const Array shelf = S[KS("shelf")];
	if (!guided && shelf.size() && r() < 0.25) {
		sealed_visit();
		return;
	}
	if (showcase.empty()) {
		if (!quiet) {
			Dictionary ev;
			ev[KS("looks")] = Array();
			ev[KS("empty")] = true;
			looks_events.append(ev);
		}
		logic(0, "customer", "left: showcase empty", "empty");
		return;
	}
	int only = -1;
	if (!guided) {
		// Game.wanted_set: the newest released collection past the first
		int best = -1;
		for (int s = 0; s < int(sets.size()); s++) {
			if (!(sets[s].release_index > 0) || !set_unlocked(s)) {
				continue;
			}
			if (best < 0 || sets[s].release_index > sets[best].release_index) {
				best = s;
			}
		}
		if (best >= 0) {
			const double age = dayn - release_day(best);
			const double share = 0.30 * (1.0 - age / 6.0);
			if (share > 0 && r() < share) {
				only = best;
			}
		}
	}
	if (only >= 0) {
		bool any = false;
		for (const Item &it : showcase) {
			if (it.s == only) {
				any = true;
				break;
			}
		}
		if (!any) {
			Dictionary fb;
			fb[KS("s")] = sets[only].gid;
			fb[KS("miss")] = true;
			fb[KS("day")] = day;
			push_feedback(*this, fb);
			stats.set("missedCustomers", stats.get("missedCustomers") + 1);
			if (!quiet) {
				Dictionary ev;
				ev[KS("looks")] = Array();
				ev[KS("miss")] = sets[only].gid;
				looks_events.append(ev);
			}
			logic(0, "customer", "left: wanted " + sets[only].gid + ", none in the showcase", "miss");
			return;
		}
	}
	double budget = guided ? INFINITY : customer_budget();
	const bool rich = guided ? false : budget > budget_cap() * (1.0 + campaign_budget());
	const double lenience = rich ? 0.1 : 0.0;
	const int looks_max = guided ? 1 : 3;
	const size_t n0 = showcase.size();
	std::vector<double> base(n0), price(n0);
	std::vector<char> seen(n0, 0);
	for (size_t j = 0; j < n0; j++) {
		const Item &it = showcase[j];
		if (it.s < 0 || it.c < 0 || (only >= 0 && it.s != only)) {
			base[j] = -1.0;
		} else {
			const double v = mv(it.s, it.c);
			base[j] = rich ? v : std::sqrt(v);
		}
		price[j] = it.p;
	}
	Array looks;
	for (int i = 0; i < looks_max && !showcase.empty();) {
		i++;
		const size_t n = base.size();
		double total = 0;
		for (size_t j = 0; j < n; j++) {
			if (base[j] >= 0.0 && price[j] <= budget && seen[j] == 0) {
				total += base[j];
			}
		}
		if (total <= 0) {
			break;
		}
		double x = r() * total;
		size_t pick = 0;
		while (pick + 1 < n) {
			x -= (base[pick] >= 0.0 && price[pick] <= budget && seen[pick] == 0) ? base[pick] : 0.0;
			if (x > 0) {
				pick++;
			} else {
				break;
			}
		}
		Item it = showcase[pick];
		seen[pick] = 1;
		const double v = mv(it.s, it.c);
		const bool bought = r() < buy_chance(it.p, v, lenience) || guided;
		const char *f = feeling(it.p, v);
		Dictionary fb;
		fb[KS("s")] = sets[it.s].gid;
		fb[KS("c")] = sets[it.s].cards[it.c].gid;
		fb[KS("p")] = it.p;
		fb[KS("f")] = f;
		fb[KS("b")] = bought;
		fb[KS("day")] = day;
		push_feedback(*this, fb);
		Dictionary look;
		if (!quiet || log_on(0)) { // looks for the scene or the log
			look[KS("s")] = sets[it.s].gid;
			look[KS("c")] = sets[it.s].cards[it.c].gid;
			look[KS("p")] = it.p;
			look[KS("f")] = f;
			look[KS("b")] = bought;
			look[KS("paid")] = 0.0;
			looks.append(look);
		}
		if (!bought) {
			continue;
		}
		showcase.erase(showcase.begin() + pick);
		showcase_dirty = true;
		base.erase(base.begin() + pick);
		price.erase(price.begin() + pick);
		seen.erase(seen.begin() + pick);
		budget -= it.p;
		const double paid = it.p * sale_multiplier(it.s);
		if (!look.is_empty()) {
			look[KS("paid")] = paid;
		}
		earn(paid, "cards");
		stats.set("cardsSold", stats.get("cardsSold") + 1);
		if (guided) {
			guided_hold = true;
		}
		if (!quiet) {
			sales.append(paid);
		}
	}
	if (!quiet) {
		Dictionary ev;
		ev[KS("looks")] = looks;
		ev[KS("guided")] = guided;
		looks_events.append(ev);
	}
	if (!log_skip(0, "customer", "visit")) {
		logic(0, "customer", String("budget ") + (budget < INFINITY ? String::num(budget, 2) : String("any")) + (rich ? " rich" : "") + (only >= 0 ? " wants " + sets[only].gid : String()) + ": " + String(g_game->call(KS("_looks_text"), looks)), "visit");
	}
}

void World::sealed_visit() {
	Array shelf = S[KS("shelf")];
	double budget = customer_budget();
	const bool rich = budget > budget_cap() * (1.0 + campaign_budget());
	const double lenience = rich ? 0.1 : 0.0;
	std::vector<uint64_t> looked;
	Array looks;
	auto good_value = [&](const String &g) -> double {
		const String kind = g.substr(0, 1);
		const String id = g.substr(2);
		if (kind == "a") {
			const Variant acc = get(accessories, id);
			if (acc.get_type() != Variant::DICTIONARY) {
				return 0.0;
			}
			const Dictionary ad = acc;
			const double rv = market_rand("acc|" + u8(String(ad[KS("id")])) + "|" + inum(int64_t(dayn)));
			return num(ad[KS("value")]) * (1.0 + 0.05 * (rv * 2.0 - 1.0));
		}
		auto f = set_ix.find(u8(id));
		if (f == set_ix.end() || (kind != "b" && kind != "x")) {
			return 0.0;
		}
		Supply &m = supply(f->second);
		const std::string key = "booster:" + sets[f->second].id;
		const double swing = std::exp(ics_market::smooth_noise(key, int64_t(dayn), 5, 0.06) + ics_market::smooth_noise(key, int64_t(dayn), 13, 0.06));
		const double v = sets[f->second].wholesale * std::pow(scarcity_at(m.left, m.printed), 0.5) * swing;
		return kind == "x" ? v * 36.0 : v;
	};
	for (int i = 0; i < 2 && shelf.size();) {
		i++;
		double total = 0;
		std::vector<double> w;
		for (int64_t j = 0; j < shelf.size(); j++) {
			const Dictionary it = shelf[j];
			double x = 0;
			if (num(it[KS("p")]) <= budget && std::find(looked.begin(), looked.end(), dict_id(it)) == looked.end()) {
				const double v = std::fmax(0.01, good_value(it[KS("g")]));
				x = rich ? v : std::sqrt(v);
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
		Dictionary it = shelf[pick];
		looked.push_back(dict_id(it));
		const double v = good_value(it[KS("g")]);
		const double p = num(it[KS("p")]);
		const bool bought = r() < buy_chance(p, v, lenience);
		Dictionary look;
		look[KS("g")] = it[KS("g")];
		look[KS("p")] = it[KS("p")];
		look[KS("f")] = feeling(p, v);
		look[KS("b")] = bought;
		look[KS("paid")] = 0.0;
		looks.append(look);
		if (!bought) {
			continue;
		}
		it[KS("n")] = num(it[KS("n")]) - 1;
		if (num(it[KS("n")]) <= 0) {
			shelf.remove_at(pick);
		}
		budget -= p;
		const double paid = p * reputation_bonus();
		look[KS("paid")] = paid;
		earn(paid, "sealed");
		stats.set("sealedSold", stats.get("sealedSold") + 1);
		if (!quiet) {
			sales.append(paid);
		}
	}
	if (!quiet) {
		Dictionary ev;
		ev[KS("looks")] = looks;
		looks_events.append(ev);
	}
	if (!log_skip(0, "customer", "sealed")) {
		logic(0, "customer", String("sealed, budget ") + String::num(budget, 2) + (rich ? " rich" : "") + ": " + String(g_game->call(KS("_looks_text"), looks)), "sealed");
	}
}

// ---------- Properties ----------

static int64_t ship_days(double space) {
	if (space <= 1000.0) {
		return 1;
	}
	if (space <= 10000.0) {
		return 2;
	}
	return 3;
}

static bool good_known(World &w, const String &g) {
	const String kind = g.substr(0, 1);
	const String id = g.substr(2);
	if (kind == "a") {
		return w.accessories.has(id);
	}
	return (kind == "b" || kind == "x") && w.set_ix.count(u8(id));
}

static void tick_properties(World &w, double dt) {
	Dictionary p = w.S[KS("properties")];
	Array ships = p[KS("ships")];
	const Array whs = p[KS("warehouses")];
	if (whs.is_empty() && ships.is_empty()) {
		return;
	}
	double levels = 0;
	for (int64_t i = 0; i < whs.size(); i++) {
		levels += double(int64_t(num(Dictionary(whs[i])[KS("level")])));
	}
	const double due = 250.0 * levels * dt / 600.0;
	const bool paid = w.money >= due;
	if (paid && due != 0.0) {
		w.spend(due, "properties");
		w.stats.set("feesPaid", w.stats.get("feesPaid") + due);
	}
	if (w.log_on(2) && (!paid || w.once_last["fees"] == "true")) {
		w.log_once(2, "property", "fees", !paid ? "true" : "false", String("warehouse fees ") + (!paid ? "unpaid" : "paid again") + " (cash " + w.money_text(w.money) +
			", " + w.money_text(250.0 * levels) + "/day): shipments " + (!paid ? "paused" : "resume"));
	}
	w.fees_unpaid = !paid;
	w.has_fees = true;
	if (ships.size()) {
		Array keep;
		for (int64_t i = 0; i < ships.size(); i++) {
			const Dictionary sh = ships[i];
			const String g = sh[KS("g")];
			const double n = num(sh[KS("n")]);
			const bool known = good_known(w, g);
			const double space = g.begins_with("x:") ? 10.0 : 1.0;
			if (num(sh[KS("arrive")]) <= w.dayn && known && w.storage_free() + 0.0 >= 0 && (w.stock_cap - w.storage_used()) >= space * n) {
				if (g.begins_with("b:")) {
					const std::string id = u8(g.substr(2));
					w.stock.set(id, w.stock.get(id) + n);
				} else {
					const std::string k = u8(g);
					w.goods.set(k, w.goods.get(k) + n);
				}
			} else if (known) {
				keep.append(sh);
			}
		}
		if (keep.size() != ships.size()) {
			p[KS("ships")] = keep;
			ships = keep;
		}
	}
	w.shipT += dt;
	w.has_shipT = true;
	if (!paid || w.shipT < 5) {
		return;
	}
	w.shipT = 0.0;
	const Dictionary targets = p[KS("targets")];
	const Array tk = targets.keys();
	// JS.keys order
	std::vector<std::pair<int64_t, int>> ints;
	std::vector<int> rest;
	for (int64_t i = 0; i < tk.size(); i++) {
		int64_t v;
		if (w.js_int(tk[i], v)) {
			ints.push_back({ v, int(i) });
		} else {
			rest.push_back(int(i));
		}
	}
	std::stable_sort(ints.begin(), ints.end(), [](auto &x, auto &y) { return x.first < y.first; });
	std::vector<int> order;
	for (auto &q : ints) {
		order.push_back(q.second);
	}
	order.insert(order.end(), rest.begin(), rest.end());
	for (int i : order) {
		const String g = tk[i];
		if (!good_known(w, g)) {
			continue;
		}
		const std::string gk = u8(g);
		const double owned = g.begins_with("b:") ? w.stock.get(u8(g.substr(2))) : w.goods.get(gk);
		double transit = 0, tspace = 0;
		for (int64_t k = 0; k < ships.size(); k++) {
			const Dictionary sh = ships[k];
			const String sg = sh[KS("g")];
			if (sg == g) {
				transit += num(sh[KS("n")]);
			}
			tspace += (sg.begins_with("x:") ? 10.0 : 1.0) * num(sh[KS("n")]);
		}
		const double need = num(targets[tk[i]]) - owned - transit;
		if (need > 0) {
			// Game.ship_to_shop
			const double space = g.begins_with("x:") ? 10.0 : 1.0;
			const double free = std::floor(std::fmax(0.0, w.storage_free() - tspace) / space);
			const int64_t k = int64_t(std::fmin(std::fmin(need, w.wgoods.get(gk)), free));
			if (k <= 0) {
				continue;
			}
			w.wgoods.set(gk, w.wgoods.get(gk) - double(k));
			if (w.wgoods.get(gk) == 0.0) {
				w.wgoods.erase(gk);
			}
			Dictionary sh;
			sh[KS("g")] = g;
			sh[KS("n")] = k;
			sh[KS("arrive")] = w.dayn + double(ship_days(double(k) * space));
			ships.append(sh);
			w.stats.set("shipments", w.stats.get("shipments") + 1);
		}
	}
}

// ---------- Unlocks ----------

static void check_unlocks(World &w) {
	Dictionary u = w.unlocked;
	auto on = [&](const char *k) { return truthy(u.get(KS(k), false)); };
	if (!on("priceList") && w.stats.get("boostersOpened") > 0) {
		u[KS("priceList")] = true;
		u[KS("binder")] = true;
	}
	if (!on("showcase") && (w.stats.get("cardsSold") > 0 || w.stats.get("cardsPriced") > 0 || w.stats.get("cardsListed") > 0)) {
		u[KS("showcase")] = true;
	}
	if (!on("finances") && w.stats.get("cardsSold") > 0) {
		u[KS("finances")] = true;
	}
	if (!on("storage") && on("market")) {
		u[KS("storage")] = true;
	}
	if (!on("marketing") && on("upgrades") && w.stats.get("earned") >= 1000) {
		u[KS("marketing")] = true;
	}
	if (!on("properties") && w.stats.get("earned") >= 25000) {
		u[KS("properties")] = true;
	}
	if (!on("grading") && w.stats.get("earned") >= 2500.0) {
		u[KS("grading")] = true;
		u[KS("slabs")] = true;
		u[KS("registry")] = true;
	}
	if (!on("upgrades") && w.money >= 40) {
		u[KS("upgrades")] = true;
	}
	if (!on("staff") && w.money >= 50) {
		u[KS("staff")] = true;
	}
	if (!on("market")) {
		const bool new_day = w.firstDay.get_type() != Variant::NIL && !(w.day == w.firstDay);
		bool pricey = false;
		if (!new_day && w.stats.get("boostersOpened") > 0) {
			for (int s : w.binder_order) {
				for (int c : w.sets[s].border) {
					if (c >= 0 && w.sets[s].in_binder[c] && w.mv(s, c) > 5) {
						pricey = true;
						break;
					}
				}
				if (pricey) {
					break;
				}
			}
			if (!pricey) {
				for (const Item &it : w.showcase) {
					if (it.p > 5) {
						pricey = true;
						break;
					}
				}
			}
		}
		if (new_day || pricey) {
			u[KS("market")] = true;
		}
	}
}

// ---------- Tick ----------

void World::tick(double dt, int64_t now) {
	const bool closed = !truthy(S.get(KS("shopOpen"), true));
	stock_cap = -1;
	if (closed) {
		closedMs = double(int64_t(closedMs) + int64_t(std::round(dt * 1000.0)));
	}
	lastTick = double(now);
	S[KS("lastTick")] = now; // GDScript rules called back read the clock
	if (closed) {
		S[KS("closedMs")] = int64_t(closedMs);
	}
	stats.set("playTime", stats.get("playTime") + dt);
	const int64_t g = now - int64_t(closedMs);
	const int64_t dnum = int64_t(std::floor(double(g) / 600000.0));
	log_t = now;
	log_d = int64_t(dayn - (firstDay.get_type() != Variant::NIL ? num(firstDay) : dayn) + 1);
	if (day.get_type() == Variant::NIL || double(dnum) != dayn) {
		const bool first = !truthy(day);
		if (!first && log_on(1)) {
			store(); // Game._log_day reads the state
			g_game->call(KS("_log_day"), S, SETS);
		}
		log_d = dnum - (firstDay.get_type() != Variant::NIL ? int64_t(num(firstDay)) : dnum) + 1;
		if (pause && !first && firstDay.get_type() != Variant::NIL && double(dnum) > dayn) {
			Variant rdv = get(S, KS("releaseDelay"));
			if (rdv.get_type() != Variant::DICTIONARY) {
				rdv = Dictionary();
				S[KS("releaseDelay")] = rdv;
			}
			Dictionary rd = rdv;
			const int64_t days = dnum - int64_t(dayn);
			for (int s = 0; s < int(sets.size()); s++) {
				if (sets[s].release_index > 0 && !set_unlocked(s)) {
					rd[sets[s].gid] = num(get(rd, sets[s].gid)) + double(days);
				}
			}
		}
		day = dnum;
		dayn = double(dnum);
		if (firstDay.get_type() == Variant::NIL) {
			firstDay = dnum;
		}
		S[KS("day")] = day;
		S[KS("firstDay")] = firstDay;
		if (!first) {
			game_log("day", "New market day: " + String(g_market->call(KS("day_label"), dnum, firstDay)));
		}
		advance_supply();
	}
	if (closed) {
		for (Emp &e : staff) {
			tick_employee(e, dt);
		}
		check_unlocks(*this);
		return;
	}
	const bool pf = flags & PROF;
	uint64_t t0 = pf ? Time::get_singleton()->get_ticks_usec() : 0;
	customerTimer -= dt;
	int guard = 0;
	while (customerTimer <= 0 && guard < 1000) {
		guard++;
		if (guided) {
			if (guided_hold) {
				customerTimer = 0.0;
				break;
			}
			if (!showcase.empty()) {
				customer_visit();
			}
			customerTimer += 8.0;
		} else {
			customer_visit();
			customerTimer += customer_interval() * (0.5 + r());
		}
	}
	if (pf) {
		prof_add("customers", t0);
		t0 = Time::get_singleton()->get_ticks_usec();
	}
	grading_tick(now);
	tick_collectors(dt);
	if (pf) {
		prof_add("grading", t0);
		t0 = Time::get_singleton()->get_ticks_usec();
	}
	for (Emp &e : staff) {
		tick_employee(e, dt);
	}
	if (pf) {
		prof_add("staff", t0);
		t0 = Time::get_singleton()->get_ticks_usec();
	}
	if (has_campaign) {
		campaign_left -= dt;
		campaign[KS("left")] = campaign_left;
		if (campaign_left <= 0) {
			has_campaign = false;
			S[KS("campaign")] = Variant();
		}
	}
	tick_properties(*this, dt);
	check_unlocks(*this);
	if (pf) {
		prof_add("properties+unlocks", t0);
	}
	achT += dt;
	if (achT >= 5) {
		achT = 0.0;
		check_achievements = true;
	}
}

} // namespace ics_world
