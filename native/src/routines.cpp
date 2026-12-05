#include "routines.h"
#include "market.h"
#include "sim.h"
#include "ics_core.h"

#include <godot_cpp/classes/time.hpp>
#include <godot_cpp/variant/array.hpp>
#include <godot_cpp/variant/string.hpp>
#include <godot_cpp/variant/string_name.hpp>

#include <cmath>
#include <unordered_map>

// Line-by-line port of Routines.tick / run_step and the Game, Supply and
// Grading rules they use (scripts/core/*.gd). Keep the two in step: the test
// "native core: same save as GDScript" runs both and compares the saves.
namespace ics_rt {

using ics_sim::add;
using ics_sim::num;
using ics_sim::truthy;
using ics_sim::S;
using ics_sim::SV;

// ---------- Setup ----------

static Object *g_game = nullptr; // Game (game.gd)
static Object *g_routines = nullptr; // Routines
static Object *g_grading = nullptr; // Grading
static Object *g_supply = nullptr; // Supply

static double SPEED_PER_LEVEL = 0.78;
static int64_t MAX_SKILL = 10;
static double BULK_RATE = 0.3;
static int64_t BOX_SPACE = 10;
static double WAREHOUSE_SPACE = 100000;
static int64_t REP_ALL = 50;
static double NAP_MIN = 5.0, NAP_MAX = 30.0;
static int64_t HAND_MAX = 500;
static double FEE_CUT = 0.05;
static double DISTRIBUTOR_EXPONENT = 0.25;
static double MIN_LEFT_FRAC = 0.02;
static double RELEASE_EVERY_DAYS = 12;
static int64_t BASE_SHOWCASE = 40;
static int64_t BOX_MAX = 20;
static double TIME_CUT = 0.05;
static int64_t DAY_MS = 600000;
static double SALARY_PER_LEVEL = 2.0, TENURE_BONUS = 0.01, TENURE_MAX = 0.5, DAY_SECONDS = 600;
// Godot containers can't be globals (they would be built before the engine
// is ready when the library loads), so they live in one struct made by setup.
struct Tables {
	Dictionary SKILLS; // skill -> {base}
	Dictionary SERVICES; // svc -> {fee, days}
	Array SLOTS_AT;
	Dictionary ACTIONS; // do -> true
	Dictionary SKILL_OF;
	Dictionary MAKES;
	Dictionary TAKES;
	Array GRADES; // [[grade, chance], ...]
	Array SKILL_KEYS;
	Variant rng; // Game.rng of the running tick
};
static Tables *T = nullptr;
#define SKILLS (T->SKILLS)
#define SERVICES (T->SERVICES)
#define SLOTS_AT (T->SLOTS_AT)
#define ACTIONS (T->ACTIONS)
#define SKILL_OF (T->SKILL_OF)
#define MAKES (T->MAKES)
#define TAKES (T->TAKES)
static std::unordered_map<int64_t, double> storage_at_cache;

void setup(const Dictionary &env) {
	if (!T) {
		T = new Tables(); // kept until the process ends
	}
	g_game = env[S("game")];
	g_routines = env[S("routines")];
	g_grading = env[S("grading")];
	g_supply = env[S("supply")];
	SPEED_PER_LEVEL = env[S("SPEED_PER_LEVEL")];
	MAX_SKILL = env[S("MAX_SKILL")];
	BULK_RATE = env[S("BULK_RATE")];
	BOX_SPACE = env[S("BOX_SPACE")];
	WAREHOUSE_SPACE = env[S("WAREHOUSE_SPACE")];
	REP_ALL = env[S("REP_ALL")];
	NAP_MIN = env[S("NAP_MIN")];
	NAP_MAX = env[S("NAP_MAX")];
	HAND_MAX = env[S("HAND_MAX")];
	FEE_CUT = env[S("FEE_CUT")];
	DISTRIBUTOR_EXPONENT = env[S("DISTRIBUTOR_EXPONENT")];
	MIN_LEFT_FRAC = env[S("MIN_LEFT_FRAC")];
	RELEASE_EVERY_DAYS = env[S("RELEASE_EVERY_DAYS")];
	SKILLS = env[S("SKILLS")];
	SERVICES = env[S("SERVICES")];
	SLOTS_AT = env[S("SLOTS_AT")];
	SKILL_OF = env[S("SKILL_OF")];
	MAKES = env[S("MAKES")];
	TAKES = env[S("TAKES")];
	ACTIONS = Dictionary();
	const Array acts = env[S("ACTIONS")];
	for (int64_t i = 0; i < acts.size(); i++) {
		ACTIONS[acts[i]] = true;
	}
	BOX_MAX = env[S("BOX_MAX")];
	BASE_SHOWCASE = env[S("BASE_SHOWCASE")];
	TIME_CUT = env[S("TIME_CUT")];
	DAY_MS = env[S("DAY_MS")];
	SALARY_PER_LEVEL = env[S("SALARY_PER_LEVEL")];
	TENURE_BONUS = env[S("TENURE_BONUS")];
	TENURE_MAX = env[S("TENURE_MAX")];
	DAY_SECONDS = env[S("DAY_SECONDS")];
	T->GRADES = env[S("GRADES")];
	T->SKILL_KEYS = env[S("SKILL_KEYS")];
	storage_at_cache.clear();
}

// Game.rng, held only during a tick: a reference kept past exit leaks the
// script. Nested holds put back the outer one.
struct RngHold {
	Variant prev;
	RngHold(const Variant &v) {
		prev = T->rng;
		T->rng = v;
	}
	~RngHold() { T->rng = prev; }
};

// ---------- Small helpers ----------

static inline Variant get(const Dictionary &d, const Variant &k) {
	return d.get(k, Variant());
}

static inline bool is_dict(const Variant &v) {
	return v.get_type() == Variant::DICTIONARY;
}

static inline bool is_str(const Variant &v) {
	return v.get_type() == Variant::STRING;
}

static inline double js_round(double x) {
	return std::floor(x + 0.5);
}

static uint64_t now_us() {
	return Time::get_singleton()->get_ticks_usec();
}

static void prof(int64_t flags, const String &k, uint64_t t0) {
	if (flags & PROF) {
		g_game->call(S("_prof"), k, int64_t(now_us() - t0));
	}
}

// ---------- Game rules ----------

// Game.market_value (card._mvDay / _mv cache, as GDScript keeps it).
static double market_value(const Dictionary &state, const Dictionary &cset, Dictionary card) {
	const Variant day = state[S("day")];
	const Variant md = get(card, S("_mvDay"));
	if (md.get_type() != Variant::NIL && md == day) {
		return card[S("_mv")];
	}
	const Variant ro = get(card, S("reprint_of"));
	const double v = double(card[S("value")]) * ics_market::card_multiplier(
		String(cset[S("id")]).utf8().get_data(), String(card[S("id")]).utf8().get_data(),
		is_str(ro) ? std::string(String(ro).utf8().get_data()) : std::string(), int64_t(num(day)));
	card[S("_mvDay")] = day;
	card[S("_mv")] = v;
	return v;
}

static double copies(const Dictionary &state, const String &sid, const String &cid) {
	const Variant b = get(Dictionary(state[S("binder")]), sid);
	return is_dict(b) ? num(get(Dictionary(b), cid)) : 0.0;
}

static double skill_duration(const String &skill, int64_t lvl) {
	return double(Dictionary(SKILLS[skill])[S("base")]) * std::pow(SPEED_PER_LEVEL, double(lvl - 1));
}

static void gain_xp(Dictionary state, Dictionary emp, const String &skill) {
	Dictionary sk = Dictionary(emp[S("skills")])[skill];
	if (num(sk[S("lvl")]) >= double(MAX_SKILL)) {
		return;
	}
	sk[S("xp")] = add(sk[S("xp")], 1);
	const int64_t lvl = int64_t(num(sk[S("lvl")]));
	if (num(sk[S("xp")]) >= js_round(25.0 * std::pow(double(lvl), 2.3))) {
		g_game->call(S("_level_up"), state, emp, skill, "practice");
	}
}

static double stock_capacity(const Dictionary &state) {
	const int64_t lvl = int64_t(num(Dictionary(state[S("upgrades")])[S("storage")]));
	auto it = storage_at_cache.find(lvl);
	if (it != storage_at_cache.end()) {
		return it->second;
	}
	const double v = g_game->call(S("storage_at"), lvl);
	storage_at_cache[lvl] = v;
	return v;
}

static inline int64_t good_space(const String &g) {
	return g.begins_with("x:") ? BOX_SPACE : 1;
}

static double goods_space(const Dictionary &goods) {
	double n = 0.0;
	const Array keys = goods.keys();
	for (int64_t i = 0; i < keys.size(); i++) {
		const String g = keys[i];
		n += double(good_space(g)) * num(goods[g]);
	}
	return n;
}

static double storage_free(const Dictionary &state) {
	double n = 0.0;
	const Array vals = Dictionary(state[S("stock")]).values();
	for (int64_t i = 0; i < vals.size(); i++) {
		n += num(vals[i]);
	}
	n += goods_space(state[S("goods")]);
	return std::fmax(0.0, stock_capacity(state) - n);
}

static int64_t warehouse_capacity(const Dictionary &state) {
	const Array ws = Dictionary(state[S("properties")])[S("warehouses")];
	int64_t n = 0;
	for (int64_t i = 0; i < ws.size(); i++) {
		n += int64_t(num(Dictionary(ws[i])[S("level")]));
	}
	return int64_t(WAREHOUSE_SPACE) * n;
}

static double warehouse_free(const Dictionary &state) {
	return std::fmax(0.0, double(warehouse_capacity(state)) - goods_space(Dictionary(state[S("properties")])[S("goods")]));
}

static int64_t take_from_warehouse(Dictionary state, const String &g, double n) {
	Dictionary goods = Dictionary(state[S("properties")])[S("goods")];
	const int64_t k = int64_t(std::fmin(std::floor(n), num(get(goods, g))));
	if (k <= 0) {
		return 0;
	}
	goods[g] = add(goods[g], -double(k));
	if (!truthy(goods[g])) {
		goods.erase(g);
	}
	return k;
}

// ---------- Supply ----------

static double release_day(const Dictionary &state, const Dictionary &cset) {
	const Variant first = get(state, S("firstDay"));
	if (first.get_type() == Variant::NIL) {
		return INFINITY;
	}
	double day = num(first) + num(cset.get(S("release_index"), 0)) * RELEASE_EVERY_DAYS;
	const Variant rd = get(state, S("releaseDelay"));
	if (is_dict(rd)) {
		const Variant delay = Dictionary(rd).get(cset.get(S("id"), ""), 0);
		if (delay.get_type() == Variant::INT || delay.get_type() == Variant::FLOAT) {
			day += double(delay);
		}
	}
	const Variant all = get(state, S("_releaseAll"));
	if (all.get_type() != Variant::NIL) {
		return std::fmin(day, std::fmax(num(first), num(all)));
	}
	return day;
}

static bool set_unlocked(const Dictionary &state, const Dictionary &cset) {
	const Variant day = state[S("day")];
	return truthy(day) && num(day) >= release_day(state, cset);
}

static Dictionary supply_of(Dictionary state, const Dictionary &cset) {
	const Variant m = get(Dictionary(state[S("market")]), cset[S("id")]);
	if (is_dict(m)) {
		return m;
	}
	return g_supply->call(S("supply_of"), state, cset);
}

static double booster_price(Dictionary state, const Dictionary &cset) {
	const Dictionary m = supply_of(state, cset);
	const double s = js_round(1.0 / std::fmax(MIN_LEFT_FRAC, num(m[S("left")]) / num(m[S("printed")])) * 10000.0) / 10000.0;
	return double(Dictionary(cset[S("booster")])[S("wholesale_price")]) * std::pow(s, DISTRIBUTOR_EXPONENT);
}

static bool sold_out(Dictionary state, const Dictionary &cset) {
	return num(supply_of(state, cset)[S("left")]) < 1;
}

// Game.room_for(state, 1)
static int room_for(const Dictionary &state) {
	if (storage_free(state) >= 1) {
		return 1; // shop
	}
	if (warehouse_free(state) >= 1) {
		return 2; // warehouse
	}
	return 0;
}

static bool buy_booster(Dictionary state, const Dictionary &cset, double reserve) {
	if (!(set_unlocked(state, cset) && !sold_out(state, cset) && room_for(state) != 0 &&
				num(state[S("money")]) - booster_price(state, cset) >= reserve - 1e-9)) {
		return false;
	}
	ics_sim::spend(state, booster_price(state, cset), SV("boosters"));
	Dictionary m = supply_of(state, cset);
	m[S("left")] = add(m[S("left")], -1);
	const String id = cset[S("id")];
	if (room_for(state) == 2) {
		Dictionary goods = Dictionary(state[S("properties")])[S("goods")];
		const String g = "b:" + id;
		goods[g] = num(get(goods, g)) + 1.0;
	} else {
		Dictionary stock = state[S("stock")];
		stock[id] = num(get(stock, id)) + 1.0;
	}
	Dictionary stats = state[S("stats")];
	stats[S("boostersBought")] = add(stats[S("boostersBought")], 1);
	return true;
}

// Game.buy_to_warehouse for a booster ("b:<set>"), n = 1.
static bool buy_booster_to_warehouse(Dictionary state, const Dictionary &cset, double n) {
	const double room = std::floor(warehouse_free(state) / 1.0);
	const double want = std::fmin(n, room);
	int64_t k = 0;
	if (!set_unlocked(state, cset)) {
		return false;
	}
	while (double(k) < want) {
		const double lot = std::fmin(std::fmin(want - double(k), 100.0), std::floor(num(supply_of(state, cset)[S("left")]) / 1.0));
		if (lot <= 0) {
			break;
		}
		const double unit = booster_price(state, cset);
		const double afford = std::fmin(lot, std::floor((num(state[S("money")]) + 1e-9) / unit));
		if (afford <= 0) {
			break;
		}
		ics_sim::spend(state, unit * afford, SV("boosters"));
		Dictionary m = supply_of(state, cset);
		m[S("left")] = num(m[S("left")]) - afford * 1.0;
		k += int64_t(afford);
		if (afford < lot) {
			break;
		}
	}
	Dictionary stats = state[S("stats")];
	stats[S("boostersBought")] = add(stats[S("boostersBought")], double(k));
	if (k) {
		Dictionary goods = Dictionary(state[S("properties")])[S("goods")];
		const String g = "b:" + String(cset[S("id")]);
		goods[g] = num(get(goods, g)) + double(k);
	}
	return k > 0;
}

// Game._do_task(["buy", only], fill)
static bool task_buy(Dictionary state, const Dictionary &sets, Dictionary emp, const Variant &only, bool fill) {
	Variant cv = only.get_type() != Variant::NIL ? get(sets, only) : Variant();
	const Dictionary rules = state[S("rules")];
	if (cv.get_type() == Variant::NIL) {
		cv = get(sets, rules[S("buySet")]);
	}
	if (cv.get_type() == Variant::NIL) {
		emp[S("status")] = SV("no collection");
		return false;
	}
	const Dictionary cset = cv;
	if (!set_unlocked(state, cset)) {
		emp[S("status")] = SV("locked");
		return false;
	}
	if (sold_out(state, cset)) {
		emp[S("status")] = SV("sold out");
		return false;
	}
	const bool shop_wants = fill || num(get(Dictionary(state[S("stock")]), cset[S("id")])) < num(rules[S("stockTarget")]);
	if (shop_wants && storage_free(state) >= 1) {
		if (!buy_booster(state, cset, num(rules[S("cashReserve")]))) {
			emp[S("status")] = SV("cash reserve");
			return false;
		}
		return true;
	}
	if (!warehouse_capacity(state)) {
		emp[S("status")] = shop_wants ? "storage full" : "stock target";
		return false;
	}
	if (warehouse_free(state) < 1) {
		emp[S("status")] = SV("warehouse full");
		return false;
	}
	if (num(state[S("money")]) - booster_price(state, cset) < num(rules[S("cashReserve")]) - 1e-9) {
		emp[S("status")] = SV("cash reserve");
		return false;
	}
	if (!buy_booster_to_warehouse(state, cset, 1)) {
		emp[S("status")] = SV("cash reserve");
		return false;
	}
	return true;
}

// ---------- Grading ----------

static double grading_fee(const String &svc, const Dictionary &state) {
	const Variant s = get(SERVICES, svc);
	double f = double(Dictionary(is_dict(s) ? s : SERVICES[S("economy")])[S("fee")]);
	f *= 1.0 - FEE_CUT * num(get(Dictionary(state[S("upgrades")]), "gradingFee"));
	return js_round(f * 100.0) / 100.0;
}

static int64_t slots_free(const Dictionary &state) {
	int64_t lvl = int64_t(num(Dictionary(state[S("upgrades")]).get(S("gradingSlots"), 0)));
	const int64_t n = SLOTS_AT.size();
	lvl = lvl < 0 ? 0 : (lvl > n - 1 ? n - 1 : lvl);
	const int64_t slots = SLOTS_AT[lvl];
	const Array boxes = Dictionary(state[S("grading")])[S("boxes")];
	int64_t out = 0;
	for (int64_t i = 0; i < boxes.size(); i++) {
		const Dictionary b = boxes[i];
		if (!truthy(b[S("back")])) {
			out += Array(b[S("items")]).size();
		}
	}
	return slots - out > 0 ? slots - out : 0;
}

static int64_t reg_grade(const Dictionary &state, const Variant &sid, const Variant &cid) {
	const Variant m = get(Dictionary(state[S("registry")]), sid);
	return is_dict(m) ? int64_t(num(get(Dictionary(m), cid))) : 0;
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

// Grading.pick_from: the priciest card on the hand that passes; taken off it.
static Variant pick_from(Dictionary state, const Dictionary &sets, Array hand, double keep, double minv, const String &op, double gv, int64_t max_out) {
	Dictionary out;
	if (max_out > 0) {
		out = g_grading->call(S("out_cards"), state);
	}
	Variant best;
	double best_mv = -1.0;
	int64_t best_i = -1;
	for (int64_t i = 0; i < hand.size(); i++) {
		const Array it = hand[i];
		const Variant cv = get(sets, it[0]);
		if (!is_dict(cv)) {
			continue;
		}
		const Dictionary cset = cv;
		const Variant card_v = get(Dictionary(cset[S("by_id")]), it[1]);
		if (!is_dict(card_v)) {
			continue;
		}
		const String sid = it[0], cid = it[1];
		if (copies(state, sid, cid) <= keep ||
				(max_out > 0 && int64_t(out.get(sid + String(":") + cid, 0)) >= max_out) ||
				!op_ok(op, double(reg_grade(state, sid, cid)), gv)) {
			continue;
		}
		const double mv = market_value(state, cset, card_v);
		if (mv >= minv && mv > best_mv) {
			best_mv = mv;
			Array b;
			b.append(cset);
			b.append(card_v);
			best = b;
			best_i = i;
		}
	}
	if (best_i >= 0) {
		hand.remove_at(best_i);
	}
	return best;
}


// ---------- Grading: sending (Grading.send_one) ----------

static int64_t g_flags = 0; // flags of the running tick

static double grading_days(const String &svc, const Dictionary &state) {
	const Variant s = get(SERVICES, svc);
	double d = num(Dictionary(is_dict(s) ? s : SERVICES[S("economy")])[S("days")]);
	return d * (1.0 - TIME_CUT * num(get(Dictionary(state[S("upgrades")]), S("gradingSpeed"))));
}

// Grading.sent_now / day_now
static double sent_now(const Dictionary &state) {
	const Variant t = get(state, S("lastTick"));
	const double day = num(state[S("day")]);
	if (t.get_type() == Variant::NIL || num(t) <= 0) {
		return day;
	}
	const int64_t g = int64_t(num(t)) - int64_t(num(get(state, S("closedMs"))));
	const int64_t dn = int64_t(std::floor(double(g) / double(DAY_MS)));
	if (dn != int64_t(day)) {
		return day;
	}
	return day + 1.0 - double(DAY_MS - (g % DAY_MS)) / double(DAY_MS);
}

static void bump(Dictionary state, const StringName &key) {
	state[key] = int64_t(state.get(key, 0)) + 1;
}

// Grading.roll
static int64_t grade_roll(int64_t box, int64_t slot, const String &sid, const String &cid) {
	const String body = "grade|" + String::num_int64(box) + "|" + String::num_int64(slot) + "|" + sid + "|" + cid;
	const double r = ics_market::rand_body(std::string(body.utf8().get_data()));
	double acc = 0.0;
	const Array &G = T->GRADES;
	for (int64_t i = 0; i < G.size(); i++) {
		const Array g = G[i];
		acc += double(g[1]);
		if (r < acc) {
			return g[0];
		}
	}
	return Array(G[G.size() - 1])[0];
}

static Dictionary new_box(Dictionary state, const String &svc) {
	Dictionary gr = state[S("grading")];
	const int64_t id = int64_t(num(gr.get(S("nextBox"), 1)));
	gr[S("nextBox")] = id + 1;
	const double sent = sent_now(state);
	Dictionary box;
	box[S("id")] = id;
	box[S("svc")] = svc;
	box[S("sent")] = sent;
	box[S("due")] = sent + grading_days(svc, state);
	box[S("back")] = false;
	box[S("seen")] = false;
	box[S("items")] = Array();
	Array(gr[S("boxes")]).append(box);
	state.erase(S("_gradeDue"));
	return box;
}

// Grading._put
static bool put_card(Dictionary state, Dictionary box, const Dictionary &cset, const Dictionary &card) {
	const String sid = cset[S("id")], cid = card[S("id")];
	const String svc = box[S("svc")];
	if (copies(state, sid, cid) < 1 || num(state[S("money")]) < grading_fee(svc, state)) {
		return false;
	}
	ics_sim::take_from_binder(state, sid, cid, 1);
	bump(state, S("_binderVer"));
	ics_sim::spend(state, grading_fee(svc, state), SV("grading"));
	Array items = box[S("items")];
	const int64_t slot = items.size();
	Array it;
	it.append(sid);
	it.append(cid);
	it.append(grade_roll(int64_t(num(box[S("id")])), slot, sid, cid));
	items.append(it);
	Dictionary stats = state[S("stats")];
	stats[S("cardsGraded")] = num(get(stats, S("cardsGraded"))) + 1.0;
	if (g_flags & LOG_INFO) {
		g_grading->call(S("_log_send"), state, box, cset, card);
	}
	const Variant memo = get(state, S("_outMemo"));
	const bool live = is_dict(memo) && int64_t(Dictionary(memo)[S("v")]) == int64_t(state.get(S("_gradeVer"), 0));
	bump(state, S("_gradeVer"));
	if (live) {
		Dictionary mm = memo;
		Dictionary m = mm[S("m")];
		const String k = sid + String(":") + cid;
		m[k] = int64_t(m.get(k, 0)) + 1;
		mm[S("v")] = int64_t(state[S("_gradeVer")]);
	}
	return true;
}

static bool send_one(Dictionary state, const Dictionary &cset, const Dictionary &card, const String &svc) {
	if (slots_free(state) <= 0 || num(state[S("money")]) < grading_fee(svc, state)) {
		return false;
	}
	Array boxes = Dictionary(state[S("grading")])[S("boxes")];
	Variant bv;
	const double now = sent_now(state);
	for (int64_t i = 0; i < boxes.size(); i++) {
		const Dictionary b = boxes[i];
		if (!truthy(b[S("back")]) && b[S("svc")] == Variant(svc) && Array(b[S("items")]).size() < BOX_MAX &&
				now - num(b[S("sent")]) <= 0.1 * (num(b[S("due")]) - num(b[S("sent")]))) {
			bv = b;
		}
	}
	Dictionary box = bv.get_type() == Variant::NIL ? new_box(state, svc) : Dictionary(bv);
	if (!put_card(state, box, cset, card)) {
		if (Array(box[S("items")]).is_empty()) {
			boxes.erase(box);
		}
		return false;
	}
	return true;
}


// ---------- Price (Game._staff_price_one, Routines._price_hand) ----------

static int64_t free_slots(const Dictionary &state) {
	const int64_t cap = BASE_SHOWCASE + 20 * int64_t(num(Dictionary(state[S("upgrades")])[S("showcase")]));
	const int64_t n = Array(state[S("showcase")]).size();
	return cap - n > 0 ? cap - n : 0;
}

static double tag_price(double mv, double level) {
	return std::fmax(0.01, js_round(mv * (1.0 + level) * 100.0) / 100.0);
}

// Game.list_card
static int64_t list_card(Dictionary state, const Dictionary &cset, const Dictionary &card, double n, double price) {
	if (!(price > 0)) {
		return 0;
	}
	const String sid = cset[S("id")], cid = card[S("id")];
	const int64_t k = ics_sim::take_from_binder(state, sid, cid, std::fmin(n, double(free_slots(state))));
	const double p = js_round(price * 100.0) / 100.0;
	Array sc = state[S("showcase")];
	for (int64_t i = 0; i < k; i++) {
		Dictionary it;
		it[S("s")] = sid;
		it[S("c")] = cid;
		it[S("p")] = p;
		sc.append(it);
	}
	Dictionary stats = state[S("stats")];
	stats[S("cardsPriced")] = add(stats[S("cardsPriced")], double(k));
	stats[S("cardsListed")] = add(stats[S("cardsListed")], double(k));
	return k;
}

static void sell_bulk(Dictionary state, const Dictionary &cset, const Dictionary &card, double mv) {
	ics_sim::take_from_binder(state, cset[S("id")], card[S("id")], 1);
	ics_sim::earn(state, mv * BULK_RATE, SV("bulk"));
	Dictionary stats = state[S("stats")];
	stats[S("bulkSold")] = add(stats[S("bulkSold")], 1);
}

// Game._staff_price_one with a keep (routine steps): 0 none, 1 full, 2 done
static int staff_price_one(Dictionary state, const Dictionary &sets, const Variant &only_set, double keep, bool keyed) {
	const Variant ver = state.get(S("_binderVer"), 0);
	if (!state.has(S("_spares"))) {
		state[S("_spares")] = Dictionary();
	}
	Dictionary cache = state[S("_spares")];
	String key = only_set.get_type() != Variant::NIL ? String(only_set) : String("*");
	if (keyed) {
		key += "|" + String(Variant(keep));
	}
	Variant qv = get(cache, key);
	const Dictionary rules = state[S("rules")];
	const double below = num(rules[S("bulkBelow")]);
	const Variant day = state[S("day")];
	while (true) {
		bool stale = !is_dict(qv);
		if (!stale) {
			const Dictionary q = qv;
			stale = q[S("day")] != day || num(q[S("keep")]) != keep;
		}
		if (stale || int64_t(Dictionary(qv)[S("i")]) >= Array(Dictionary(qv)[S("list")]).size()) {
			if (!stale) {
				const Dictionary q = qv;
				if (q[S("ver")] == ver && !truthy(q.get(S("acted"), false))) {
					return 0;
				}
			}
			Dictionary q;
			q[S("day")] = day;
			q[S("keep")] = keep;
			q[S("ver")] = ver;
			q[S("i")] = 0;
			q[S("list")] = g_game->call(S("spares"), state, sets, keep, only_set);
			cache[key] = q;
			qv = q;
			continue;
		}
		Dictionary q = qv;
		const Array list = q[S("list")];
		const int64_t i = q[S("i")];
		const Dictionary sp = list[i];
		const Dictionary cset = sp[S("set")];
		const Dictionary card = sp[S("card")];
		if (copies(state, cset[S("id")], card[S("id")]) <= keep) {
			q[S("i")] = i + 1;
			continue;
		}
		const double mv = sp[S("mv")];
		if (mv >= below && !free_slots(state)) {
			return 1;
		}
		q[S("i")] = i + 1;
		q[S("acted")] = true;
		if (mv < below) {
			sell_bulk(state, cset, card, mv);
			return 2;
		}
		list_card(state, cset, card, 1, tag_price(mv, num(get(rules, S("priceLevel")))));
		return 2;
	}
}

// Routines._price_hand
static bool price_hand(Dictionary state, const Dictionary &sets, Dictionary emp, Array hand, double keep) {
	const Dictionary rules = state[S("rules")];
	for (int64_t i = 0; i < hand.size(); i++) {
		const Array it = hand[i];
		const Variant cv = get(sets, it[0]);
		if (!is_dict(cv)) {
			continue;
		}
		const Dictionary cset = cv;
		const Variant card = get(Dictionary(cset[S("by_id")]), it[1]);
		if (!is_dict(card) || copies(state, cset[S("id")], Dictionary(card)[S("id")]) <= keep) {
			continue;
		}
		const double mv = market_value(state, cset, card);
		if (mv < num(rules[S("bulkBelow")])) {
			hand.remove_at(i);
			sell_bulk(state, cset, card, mv);
			return true;
		}
		if (!free_slots(state)) {
			emp[S("status")] = SV("showcase full");
			return false;
		}
		hand.remove_at(i);
		list_card(state, cset, card, 1, tag_price(mv, num(get(rules, S("priceLevel")))));
		return true;
	}
	emp[S("status")] = SV("nothing to price");
	return false;
}

// ---------- Routines ----------

static double owned_frac(const Dictionary &state, const Dictionary &cset) {
	const int64_t total = Array(cset[S("cards")]).size();
	if (!total) {
		return 1.0;
	}
	const Variant b = get(Dictionary(state[S("binder")]), cset[S("id")]);
	return is_dict(b) ? double(Dictionary(b).size()) / double(total) : 0.0;
}

static Variant pick(Dictionary state, const Dictionary &sets, Dictionary emp, const Variant &picker) {
	if (is_str(picker)) {
		const String p = picker;
		if (p == "@same") {
			const Variant c = get(emp, S("_cur"));
			return is_str(c) && sets.has(c) ? c : Variant();
		}
		if (p == "@any") {
			return Variant();
		}
		if (p == "@least") {
			const Array rel = g_routines->call(S("_released"), state, sets);
			Variant best;
			double bf = 2.0;
			for (int64_t i = 0; i < rel.size(); i++) {
				const Dictionary s = rel[i];
				const double f = owned_frac(state, s);
				if (f < 1.0 - 1e-9 && f < bf) {
					bf = f;
					best = s[S("id")];
				}
			}
			return best;
		}
		if (p == "@next") {
			const Array rel = g_routines->call(S("_released"), state, sets);
			for (int64_t i = 0; i < rel.size(); i++) {
				const Dictionary s = rel[i];
				if (!(owned_frac(state, s) >= 1.0 - 1e-9)) {
					return s[S("id")];
				}
			}
			return Variant();
		}
		if (p == "@reg") {
			return g_routines->call(S("pick"), state, sets, emp, picker);
		}
		if (p == "@newest") {
			const Array rel = g_routines->call(S("_released"), state, sets);
			return rel.size() ? Dictionary(rel[rel.size() - 1])[S("id")] : Variant();
		}
		return sets.has(picker) ? picker : Variant();
	}
	return Variant();
}

static Variant hand_of(const Dictionary &emp, const Variant &kind) {
	const Variant h = get(emp, S("_hand"));
	if (!is_str(kind) || String(kind) == "" || !is_dict(h) || Dictionary(h)[S("k")] != kind) {
		return Variant();
	}
	return Dictionary(h)[S("items")];
}

static void put_out(Dictionary emp, const Variant &item) {
	const Variant o = get(emp, S("_out"));
	if (is_dict(o)) {
		Array items = Dictionary(o)[S("items")];
		if (items.size() < HAND_MAX) {
			items.append(item);
		}
	}
}

static void out_pack(const Dictionary &state, Dictionary emp) {
	const Variant j = get(state, S("_bj"));
	if (!is_dict(j)) {
		return;
	}
	const Array adds = Dictionary(j)[S("adds")];
	if (adds.is_empty()) {
		return;
	}
	const Array e = adds[adds.size() - 1];
	const Array ids = e[1];
	for (int64_t i = 0; i < ids.size(); i++) {
		Array it;
		it.append(e[0]);
		it.append(ids[i]);
		put_out(emp, it);
	}
}

static void end_step(Dictionary emp) {
	if (emp.has(S("_out"))) {
		emp[S("_hand")] = emp[S("_out")];
		emp.erase(S("_out"));
	}
}

static double keep_of(const Dictionary &state, const Dictionary &st) {
	const Variant k = get(st, S("keep"));
	return std::fmax(0.0, std::floor(k.get_type() != Variant::NIL ? num(k) : num(Dictionary(state[S("rules")])[S("keepCopies")])));
}

// Game.open_booster: the native one, then the milestone check in GDScript
// when a card was new.
static bool open_one(Dictionary state, const Dictionary &sets, const Dictionary &cset) {
	Variant plan = get(cset, S("_roll"));
	if (plan.get_type() != Variant::ARRAY) {
		plan = g_game->call(S("_roll_plan"), cset);
	}
	const Variant r = godot::IcsCore::open_booster(state, cset, plan, T->rng);
	if (r.get_type() == Variant::NIL) {
		return false;
	}
	if (bool(Array(r)[1])) {
		g_game->call(S("_milestone"), state, sets, cset);
	}
	return true;
}

// Routines.bulk_one
static bool bulk_one(Dictionary state, const Dictionary &sets, const Variant &only_set, double keep, const Variant &below) {
	const double cap = below.get_type() == Variant::NIL ? num(Dictionary(state[S("rules")])[S("bulkBelow")]) : num(below);
	if (!state.has(S("_bulkQ"))) {
		state[S("_bulkQ")] = Dictionary();
	}
	Dictionary bq = state[S("_bulkQ")];
	const String key = String(only_set.get_type() != Variant::NIL ? only_set : Variant("*")) + "|" + String(Variant(keep)) + "|" + String(Variant(cap));
	const Variant ver = state.get(S("_binderVer"), 0);
	Variant qv = get(bq, key);
	const Variant day = state[S("day")];
	for (int pass_i = 0; pass_i < 2; pass_i++) {
		bool rebuild = !is_dict(qv);
		if (!rebuild) {
			const Dictionary q = qv;
			rebuild = q[S("day")] != day || (int64_t(q[S("i")]) >= Array(q[S("list")]).size() && q[S("ver")] != ver);
		}
		if (rebuild) {
			Array list = g_game->call(S("spares"), state, sets, keep, only_set);
			if (cap > 0) {
				Array f;
				for (int64_t i = 0; i < list.size(); i++) {
					if (double(Dictionary(list[i])[S("mv")]) < cap) {
						f.append(list[i]);
					}
				}
				list = f;
			}
			list.reverse();
			Dictionary q;
			q[S("day")] = day;
			q[S("ver")] = ver;
			q[S("i")] = 0;
			q[S("list")] = list;
			bq[key] = q;
			qv = q;
		}
		Dictionary q = qv;
		const Array list = q[S("list")];
		int64_t i = q[S("i")];
		while (i < list.size()) {
			const Dictionary sp = list[i];
			const Dictionary cset = sp[S("set")];
			const Dictionary card = sp[S("card")];
			if (copies(state, cset[S("id")], card[S("id")]) <= keep) {
				i++;
				q[S("i")] = i;
				continue;
			}
			ics_sim::take_from_binder(state, cset[S("id")], card[S("id")], 1);
			ics_sim::earn(state, double(sp[S("mv")]) * BULK_RATE, SV("bulk"));
			Dictionary stats = state[S("stats")];
			stats[S("bulkSold")] = add(stats[S("bulkSold")], 1);
			return true;
		}
		if (q[S("ver")] == ver) {
			break;
		}
	}
	return false;
}

// Routines.run_step. Steps not ported here run the GDScript one.
static bool run_step(Dictionary state, const Dictionary &sets, Dictionary emp, const Dictionary &st) {
	const String what = st[S("do")];
	if (!(what == "buy" || what == "open" || what == "bulk" || what == "grade" || what == "price")) {
		return g_routines->call(S("run_step"), state, sets, emp, st);
	}
	const Variant picker = st.get(S("set"), "@same");
	Variant sid = pick(state, sets, emp, picker);
	emp[S("_sid")] = sid;
	if (sid.get_type() == Variant::NIL && is_str(picker)) {
		const String p = picker;
		if (p == "@least" || p == "@next" || p == "@reg") {
			emp[S("status")] = SV("all complete");
			return false;
		}
	}
	if (what == "buy" && is_str(picker) && String(picker) == "@any") {
		sid = g_routines->call(S("cheapest_booster"), state, sets);
		if (sid.get_type() == Variant::NIL) {
			emp[S("status")] = SV("sold out");
			return false;
		}
	}
	if (sid.get_type() != Variant::NIL) {
		emp[S("_cur")] = sid;
	}
	if (MAKES.has(what) && int64_t(emp.get(S("_rep"), 0)) == 0) {
		Dictionary o;
		o[S("k")] = MAKES[what];
		o[S("items")] = Array();
		emp[S("_out")] = o;
	}
	const Variant hv = hand_of(emp, TAKES.get(what, ""));
	Dictionary stock = state[S("stock")];
	if (what == "buy") {
		if (task_buy(state, sets, emp, sid, int64_t(num(st.get(S("rep"), 1))) == 0)) {
			put_out(emp, sid.get_type() != Variant::NIL ? sid : Dictionary(state[S("rules")])[S("buySet")]);
			return true;
		}
		return false;
	}
	if (what == "open") {
		if (hv.get_type() != Variant::NIL) {
			Array hand = hv;
			while (hand.size()) {
				const Variant ps = hand.pop_front();
				if (!sets.has(ps)) {
					continue;
				}
				if (num(get(stock, ps)) < 1 && take_from_warehouse(state, "b:" + String(ps), 1) == 1) {
					stock[ps] = num(get(stock, ps)) + 1.0;
				}
				if (open_one(state, sets, sets[ps])) {
					out_pack(state, emp);
					return true;
				}
			}
			emp[S("status")] = SV("nothing passed");
			return false;
		}
		// Game._do_task(["open", sid])
		Variant cv = sid.get_type() != Variant::NIL ? get(sets, sid) : Variant();
		if (cv.get_type() == Variant::NIL) {
			cv = get(sets, Dictionary(state[S("rules")])[S("openSet")]);
		}
		if (cv.get_type() != Variant::NIL && open_one(state, sets, cv)) {
			out_pack(state, emp);
			return true;
		}
		emp[S("status")] = SV("no packs");
		if (sid.get_type() != Variant::NIL && sets.has(sid) && take_from_warehouse(state, "b:" + String(sid), 1) == 1) {
			stock[sid] = num(get(stock, sid)) + 1.0;
			if (open_one(state, sets, sets[sid])) {
				out_pack(state, emp);
				return true;
			}
		}
		return false;
	}
	if (what == "price") {
		if (hv.get_type() != Variant::NIL) {
			return price_hand(state, sets, emp, hv, keep_of(state, st));
		}
		const int r = staff_price_one(state, sets, sid, keep_of(state, st), true);
		if (r == 1) {
			emp[S("status")] = SV("showcase full");
			return false;
		}
		if (r == 0) {
			emp[S("status")] = SV("nothing to price");
			return false;
		}
		return true;
	}
	if (what == "bulk") {
		if (hv.get_type() != Variant::NIL) {
			Array hand = hv;
			const Dictionary rules = state[S("rules")];
			const double cap = get(st, S("val")).get_type() == Variant::NIL ? num(rules[S("bulkBelow")]) : num(st[S("val")]);
			const double keep = keep_of(state, st);
			for (int64_t i = 0; i < hand.size(); i++) {
				const Array it = hand[i];
				const Variant cv = get(sets, it[0]);
				if (!is_dict(cv)) {
					continue;
				}
				const Dictionary cset = cv;
				const Variant card = get(Dictionary(cset[S("by_id")]), it[1]);
				if (!is_dict(card) || copies(state, cset[S("id")], Dictionary(card)[S("id")]) <= keep) {
					continue;
				}
				const double mv = market_value(state, cset, card);
				if (cap > 0 && mv >= cap) {
					continue;
				}
				hand.remove_at(i);
				ics_sim::take_from_binder(state, cset[S("id")], Dictionary(card)[S("id")], 1);
				ics_sim::earn(state, mv * BULK_RATE, SV("bulk"));
				Dictionary stats = state[S("stats")];
				stats[S("bulkSold")] = add(stats[S("bulkSold")], 1);
				return true;
			}
			emp[S("status")] = SV("nothing to sell");
			return false;
		}
		if (bulk_one(state, sets, sid, keep_of(state, st), get(st, S("val")))) {
			return true;
		}
		emp[S("status")] = SV("nothing to sell");
		return false;
	}
	// grade
	const String svc = st.get(S("svc"), "economy");
	if (slots_free(state) <= 0) {
		emp[S("status")] = SV("grading full");
		return false;
	}
	if (num(state[S("money")]) - grading_fee(svc, state) < num(Dictionary(state[S("rules")])[S("cashReserve")])) {
		emp[S("status")] = SV("cash reserve");
		return false;
	}
	const int64_t mx = int64_t(num(st.get(S("max"), 2)));
	const String op = String(st.get(S("op"), "any"));
	Variant c;
	if (hv.get_type() != Variant::NIL) {
		c = pick_from(state, sets, hv, keep_of(state, st), num(get(st, S("val"))), op, num(get(st, S("gv"))), mx);
	} else {
		c = g_grading->call(S("pick_card"), state, sets, sid, keep_of(state, st), num(get(st, S("val"))), op, num(get(st, S("gv"))), mx);
	}
	if (c.get_type() == Variant::NIL) {
		emp[S("status")] = SV("nothing to grade");
		return false;
	}
	const Array ca = c;
	return send_one(state, ca[0], ca[1], svc);
}

static void set_nap(Dictionary emp) {
	double nap = num(emp.get(S("_nap"), 0.0)) * 2.0;
	nap = nap < NAP_MIN ? NAP_MIN : (nap > NAP_MAX ? NAP_MAX : nap);
	emp[S("_nap")] = nap;
	emp[S("_napLeft")] = nap;
}

// Routines.tick
void tick(Dictionary state, const Dictionary &sets, Dictionary emp, const Dictionary &r, double dt, int64_t flags, const Variant &rng) {
	g_flags = flags;
	RngHold hold(rng);
	const Array steps = r[S("steps")];
	const int64_t n = steps.size();
	bool any = false;
	for (int64_t i = 0; i < n && !any; i++) {
		any = ACTIONS.has(Dictionary(steps[i])[S("do")]);
	}
	if (!any) {
		emp[S("status")] = SV("no steps");
		emp[S("progress")] = 0;
		if (flags & LOG_INFO) {
			g_routines->call(S("_nlog"), 0, state, sets, emp, r, 0, Variant(), Variant());
		}
		return;
	}
	if ((flags & PAUSE) && num(emp.get(S("_napLeft"), 0.0)) > 0.0) {
		emp[S("_napLeft")] = num(emp[S("_napLeft")]) - dt;
		emp[S("progress")] = num(emp[S("progress")]) + dt;
		return;
	}
	const Dictionary j = r.has(S("_j")) ? Dictionary(r[S("_j")]) : Dictionary(g_routines->call(S("jumps"), r));
	const Array jump = j[S("jump")];
	emp[S("progress")] = num(emp[S("progress")]) + dt;
	int64_t guard = 0;
	while (guard < 4000) {
		guard++;
		int64_t pc = int64_t(num(emp.get(S("_pc"), 0)));
		pc = pc < 0 ? 0 : (pc > n ? n : pc);
		int64_t walked = 0;
		while (walked <= 2 * n + 2) {
			walked++;
			if (pc >= n) {
				if (!truthy(emp.get(S("_acted"), false))) {
					emp[S("_pc")] = 0;
					emp.erase(S("_hand"));
					emp.erase(S("_out"));
					emp[S("status")] = emp.get(S("_why"), "waiting");
					emp.erase(S("_why"));
					const double p = num(emp[S("progress")]);
					emp[S("progress")] = std::fmin(p, num(emp.get(S("_cap"), p)));
					if ((flags & PAUSE) && (flags & NAPS)) {
						set_nap(emp);
					}
					if (flags & LOG_INFO) {
						g_routines->call(S("_nlog"), 1, state, sets, emp, r, 0, Variant(), Variant());
					}
					return;
				}
				pc = 0;
				emp[S("_acted")] = false;
				emp.erase(S("_why"));
				emp.erase(S("_hand"));
				emp.erase(S("_out"));
				if (flags & LOG_DEBUG) {
					g_routines->call(S("_nlog"), 2, state, sets, emp, r, 0, Variant(), Variant());
				}
				continue;
			}
			const Dictionary st = steps[pc];
			const String what = st[S("do")];
			if (what == "if") {
				const bool yes = g_routines->call(S("check"), state, sets, emp, st);
				const int64_t jp = jump[pc];
				if (flags & LOG_DEBUG) {
					g_routines->call(S("_nlog"), 3, state, sets, emp, r, pc, st, yes);
				}
				pc = yes ? pc + 1 : (jp >= 0 ? jp : pc + 1);
			} else if (what == "else") {
				const int64_t jp = jump[pc];
				pc = jp >= 0 ? jp : pc + 1;
			} else if (what == "end") {
				pc++;
			} else {
				break;
			}
		}
		emp[S("_pc")] = pc;
		if (pc >= n || !ACTIONS.has(Dictionary(steps[pc])[S("do")])) {
			emp[S("_pc")] = 0;
			emp[S("status")] = SV("waiting");
			return;
		}
		const Dictionary step = steps[pc];
		const String what = step[S("do")];
		const String skill = SKILL_OF[what];
		Dictionary sk = Dictionary(emp[S("skills")])[skill];
		const double dur = skill_duration(skill, int64_t(num(sk[S("lvl")])));
		emp[S("_cap")] = std::fmax(num(emp.get(S("_cap"), 0.0)), dur);
		if (num(emp[S("progress")]) < dur) {
			emp[S("status")] = SV("working");
			return;
		}
		int64_t rep = int64_t(num(emp.get(S("_rep"), 0)));
		const double m0 = num(state[S("money")]);
		const uint64_t tp = (flags & PROF) ? now_us() : 0;
		const bool did = run_step(state, sets, emp, step);
		if (flags & PROF) {
			prof(flags, "step:" + what + (did ? " ok" : " skip"), tp);
		}
		if (did) {
			emp.erase(S("_nap"));
			emp[S("progress")] = num(emp[S("progress")]) - dur;
			gain_xp(state, emp, skill);
			emp[S("_acted")] = true;
			rep++;
			const int64_t want = int64_t(num(step.get(S("rep"), 1)));
			bool next = (want > 0 && rep >= want) || rep >= REP_ALL;
			if (flags & LOG_INFO) {
				Array note;
				note.append(rep);
				note.append(want);
				note.append(next);
				g_routines->call(S("_nlog"), 4, state, sets, emp, r, pc, step, m0, note);
			}
			// 3.10.0: Bulk from the binder repeats here (see routines.gd).
			if (!next && what == "bulk" && hand_of(emp, "cards").get_type() == Variant::NIL) {
				const int64_t lvl = int64_t(num(sk[S("lvl")]));
				const double keep = keep_of(state, step);
				const Variant sid = get(emp, S("_sid"));
				const int64_t lim = want > 0 ? (want < REP_ALL ? want : REP_ALL) : REP_ALL;
				while (num(emp[S("progress")]) >= dur && rep < lim && int64_t(num(sk[S("lvl")])) == lvl) {
					if (!bulk_one(state, sets, sid, keep, get(step, S("val")))) {
						break;
					}
					emp[S("progress")] = num(emp[S("progress")]) - dur;
					gain_xp(state, emp, skill);
					rep++;
				}
				next = rep >= lim;
			}
			if (next) {
				emp[S("_pc")] = pc + 1;
				rep = 0;
				end_step(emp);
			}
			emp[S("_rep")] = rep;
			emp[S("status")] = SV("working");
		} else {
			if (flags & LOG_INFO) {
				g_routines->call(S("_nlog"), 5, state, sets, emp, r, pc, step, m0, rep);
			}
			if (!emp.has(S("_why"))) {
				emp[S("_why")] = emp[S("status")];
			}
			emp[S("_pc")] = pc + 1;
			emp[S("_rep")] = 0;
			end_step(emp);
		}
	}
}


// Game._do_task (jobs)
static bool do_task(Dictionary state, const Dictionary &sets, Dictionary emp, const Array &job) {
	const String task = job[0];
	const Variant only = job[1];
	if (task == "buy") {
		return task_buy(state, sets, emp, only, false);
	}
	if (task == "open") {
		Variant cv = only.get_type() != Variant::NIL ? get(sets, only) : Variant();
		if (cv.get_type() == Variant::NIL) {
			cv = get(sets, Dictionary(state[S("rules")])[S("openSet")]);
		}
		if (cv.get_type() == Variant::NIL || !open_one(state, sets, cv)) {
			emp[S("status")] = SV("no packs");
			return false;
		}
		return true;
	}
	if (task == "price") {
		const double keep = std::fmax(0.0, std::floor(num(Dictionary(state[S("rules")])[S("keepCopies")])));
		const Variant os = only.get_type() != Variant::NIL && sets.has(only) ? only : Variant();
		const int r = staff_price_one(state, sets, os, keep, false);
		if (r == 1) {
			emp[S("status")] = SV("showcase full");
			return false;
		}
		if (r == 0) {
			emp[S("status")] = SV("nothing to price");
			return false;
		}
		return true;
	}
	return false;
}

// Game._tick_jobs
static void tick_jobs(Dictionary state, const Dictionary &sets, Dictionary emp, double dt, int64_t flags) {
	Array jobs;
	const Variant t1 = get(emp, S("task")), t2 = get(emp, S("task2"));
	if (truthy(t1)) {
		Array j;
		j.append(t1);
		j.append(get(emp, S("set")));
		jobs.append(j);
	}
	if (truthy(t2)) {
		Array j;
		j.append(t2);
		j.append(get(emp, S("set2")));
		jobs.append(j);
	}
	if (jobs.is_empty()) {
		emp[S("status")] = SV("idle");
		emp[S("progress")] = 0;
		return;
	}
	const Dictionary skills = emp[S("skills")];
	const int64_t ji = int64_t(num(emp.get(S("_job"), 0)));
	Array cur = ji < jobs.size() ? Array(jobs[ji]) : Array(jobs[0]);
	double dur = skill_duration(cur[0], int64_t(num(Dictionary(skills[cur[0]])[S("lvl")])));
	emp[S("progress")] = num(emp[S("progress")]) + dt;
	int64_t guard = 0;
	while (num(emp[S("progress")]) >= dur && guard < 2000) {
		guard++;
		int64_t done = -1;
		Variant why = SV("");
		for (int64_t j = 0; j < jobs.size(); j++) {
			if (do_task(state, sets, emp, jobs[j])) {
				done = j;
				break;
			}
			if (j == 0) {
				why = emp[S("status")];
			}
		}
		if (done < 0) {
			emp[S("status")] = why;
			emp[S("progress")] = dur;
			if (flags & LOG_INFO) {
				g_game->call(S("_jobs_log"), 0, emp, jobs, -1, why);
			}
			return;
		}
		if (flags & LOG_INFO) {
			g_game->call(S("_jobs_log"), 1, emp, jobs, done, why);
		}
		emp[S("progress")] = num(emp[S("progress")]) - dur;
		emp[S("_job")] = done;
		gain_xp(state, emp, Array(jobs[done])[0]);
		cur = jobs[done];
		dur = skill_duration(cur[0], int64_t(num(Dictionary(skills[cur[0]])[S("lvl")])));
	}
	emp[S("status")] = int64_t(num(emp.get(S("_job"), 0))) > 0 ? SV("backup job") : SV("working");
}

// Routines.find
static Variant find_routine(const Dictionary &state, const Variant &id) {
	if (id.get_type() == Variant::NIL) {
		return Variant();
	}
	const Array rs = state.get(S("routines"), Array());
	const double want = num(id);
	for (int64_t i = 0; i < rs.size(); i++) {
		const Dictionary r = rs[i];
		if (num(r[S("id")]) == want) {
			return r;
		}
	}
	return Variant();
}

// Game._tick_employee; jobs (no routine) run the GDScript Game._tick_jobs.
void tick_employee(Dictionary state, const Dictionary &sets, Dictionary emp, double dt, int64_t flags, const Variant &rng) {
	RngHold hold(rng);
	g_flags = flags;
	if (get(emp, S("hiredDay")).get_type() == Variant::NIL) {
		emp[S("hiredDay")] = state[S("day")];
	}
	// Game.salary_per_day
	double lv = 0.0;
	const Dictionary skills = emp[S("skills")];
	for (int64_t i = 0; i < T->SKILL_KEYS.size(); i++) {
		lv += num(Dictionary(skills[T->SKILL_KEYS[i]])[S("lvl")]);
	}
	const Variant hired = emp[S("hiredDay")];
	const double days = hired.get_type() == Variant::NIL ? 0.0 : std::fmax(0.0, num(state[S("day")]) - num(hired));
	const double per_day = SALARY_PER_LEVEL * lv * (1.0 + std::fmin(TENURE_MAX, TENURE_BONUS * days));
	const double due = per_day * dt / DAY_SECONDS;
	if (num(state[S("money")]) < due) {
		emp[S("status")] = SV("unpaid");
		if (!truthy(emp.get(S("_lunpaid"), false))) {
			emp[S("_lunpaid")] = true;
			if (flags & LOG_WARN) {
				g_game->call(S("_staff_log"), 0, state, emp, due);
			}
		}
		return;
	}
	if (truthy(emp.get(S("_lunpaid"), false))) {
		emp.erase(S("_lunpaid"));
		if (flags & LOG_WARN) {
			g_game->call(S("_staff_log"), 1, state, emp, due);
		}
	}
	ics_sim::spend(state, due, SV("salaries"));
	Dictionary stats = state[S("stats")];
	stats[S("salariesPaid")] = num(stats[S("salariesPaid")]) + due;
	const Variant tr = get(emp, S("training"));
	if (tr.get_type() != Variant::NIL) {
		emp[S("status")] = SV("training");
		Dictionary t = tr;
		t[S("left")] = num(t[S("left")]) - dt;
		if (num(t[S("left")]) <= 0) {
			const String skill = t[S("skill")];
			emp[S("training")] = Variant();
			g_game->call(S("_level_up"), state, emp, skill, "training");
		}
		return;
	}
	const Variant rid = get(emp, S("routine"));
	if (rid.get_type() != Variant::NIL) {
		const Variant r = find_routine(state, rid);
		if (r.get_type() != Variant::NIL) {
			tick(state, sets, emp, r, dt, flags, rng);
			return;
		}
		emp[S("routine")] = Variant();
	}
	g_flags = flags;
	tick_jobs(state, sets, emp, dt, flags);
}

} // namespace ics_rt
