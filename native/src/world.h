#ifndef ICS_WORLD_H
#define ICS_WORLD_H

// The simulation on C++ data (desktop 3.10.0, docs/sdd/native-core.md).
// World::load reads the save's state Dictionary into the structs below,
// World::tick runs Game.tick on them, World::store writes them back into the
// same dictionaries (same objects, same key order). The hot data (money,
// stats, ledger, binder, seen, stock, goods, showcase, supply, staff) lives
// in structs; the rarely touched parts (grading boxes, slabs, registry, slab
// case, shelf, properties lists, log, inbox) stay Godot containers and the
// rules work on them in place.

#include <godot_cpp/classes/random_number_generator.hpp>
#include <godot_cpp/core/object.hpp>
#include <godot_cpp/variant/array.hpp>
#include <godot_cpp/variant/dictionary.hpp>
#include <godot_cpp/variant/string.hpp>
#include <godot_cpp/variant/string_name.hpp>
#include <godot_cpp/variant/variant.hpp>

#include <cstdint>
#include <string>
#include <unordered_map>
#include <vector>

namespace ics_world {

using namespace godot;

// Identity of a Dictionary (two copies of one dictionary share it).
inline uint64_t dict_id(const Dictionary &d) {
	return *reinterpret_cast<const uint64_t *>(const_cast<Dictionary &>(d)._native_ptr());
}

// An ordered string -> number map (a Dictionary of numbers): keys keep their
// insertion order, erased keys leave a hole until store.
struct NumMap {
	std::vector<std::string> keys;
	std::vector<double> vals;
	std::vector<char> live;
	std::unordered_map<std::string, int> ix;
	bool dirty = false;

	void clear();
	bool has(const std::string &k) const;
	double get(const std::string &k) const; // 0 when missing
	void set(const std::string &k, double v);
	void erase(const std::string &k);
	void load(const Dictionary &d);
	void store(Dictionary d); // clears d and writes the live keys in order
};

struct Card {
	std::string id;
	int64_t jsint = -1; // the id as a JS integer key, or -1 (JS.order)
	String gid;
	std::string reprint;
	double value = 0;
	int rarity = 0;
	int rank = 0;
	int64_t mv_day = INT64_MIN;
	double mv = 0;
	Dictionary dict; // the card Dictionary (picks return it to GDScript)
};

struct Slot {
	int n = 0;
	int fixed = -1;
	std::vector<int> keys;
	std::vector<double> w;
	double total = 0;
};

struct Supply {
	bool present = false;
	double run = 0, printed = 0, left = 0, held = 0, reprints = 0, age = 0;
	std::vector<double> hist;
	bool out = false;
	Dictionary dict; // state.market[set]
};

struct Set {
	std::string id;
	String gid;
	String name;
	double release_index = 0;
	double wholesale = 0;
	std::vector<Card> cards;
	std::unordered_map<std::string, int> by_id;
	std::vector<std::vector<int>> by_rarity;
	std::vector<Slot> slots;
	Dictionary dict;
	// state
	bool has_binder = false;
	std::vector<double> binder;
	std::vector<char> in_binder;
	std::vector<int> border; // binder key order (card indexes, -1 = erased)
	int binder_n = 0; // cards in the binder
	bool has_seen = false;
	std::vector<char> seen;
	std::vector<int> sorder;
	int seen_n = 0;
	size_t seen_base = 0; // sorder entries already in state.seen at load
	Supply sup;
	bool bdirty = false, sdirty = false; // binder / seen changed since load
	double bonus = 0; // state._bonus[set]
	bool bonus_set = false;
	int64_t rel_day_cache = INT64_MIN;
};

struct Item { // showcase entry
	int s = -1, c = -1;
	double p = 0;
	Dictionary dict; // the entry, reused on store
};

struct HandItem {
	int s = -1, c = -1, g = 0;
	String sid, cid; // when s or c is unknown
};

struct Emp {
	Dictionary dict;
	int lvl[3] = { 1, 1, 1 };
	double xp[3] = { 0, 0, 0 };
	Dictionary skills[3];
	double progress = 0;
	String status;
	double id = 0;
	String name;
	Variant hiredDay;
	Variant routine;
	bool training = false;
	// runtime
	bool has_pc = false, has_rep = false, has_acted = false, has_why = false, has_cap = false, has_cur = false;
	bool has_nap = false, has_napLeft = false, has_job = false, has_sid = false;
	int pc = 0, rep = 0, job = 0;
	bool acted = false;
	String why;
	double cap = 0, nap = 0, napLeft = 0;
	Variant cur, sid;
	int cur_s = -1, sid_s = -1; // set indexes of _cur / _sid (-1: null or unknown)
	bool lunpaid = false;
	int hand_k = 0, out_k = 0; // 0 none, 1 packs, 2 cards, 3 slabs
	std::vector<HandItem> hand, out;
	bool has_hand = false, has_out = false;
};

struct Step {
	Dictionary dict;
	int what = -1; // index in ACTIONS or -1 if/else/end
	String doo;
	Variant set;
	int pk = 7; // picker: 0 @same 1 @any 2 @least 3 @next 4 @reg 5 @newest 6 a set 7 none
	int ps = -1; // the set of pk 6
	int rep = 1;
	bool has_keep = false; // keep set and not null
	double keep = 0;
	Variant val; // null or a number
	String svc, op, cond;
	double gv = 0, mx = 2;
};

struct Routine {
	double id = 0;
	Dictionary dict;
	std::vector<Step> steps;
	std::vector<int> jump;
	bool any_action = false;
};

struct LedgerDay {
	Variant day;
	NumMap in, out;
	Dictionary dict;
};

struct LogLine {
	int level = 1;
	String cat, key, text;
	int kind = 0; // 0 logic log, 1 game log (_log), 2 notice, 3 LogicLog.once (value)
	String value;
	int64_t t = 0; // game clock of the line
	int64_t d = 0; // market day number shown in the line
};

class World {
public:
	// Identity of what is loaded.
	uint64_t state_id = 0, sets_id = 0;
	String state_seed;
	bool loaded = false;

	Dictionary S; // the state
	Dictionary SETS;
	std::vector<Set> sets;
	std::unordered_map<std::string, int> set_ix;

	// Scripts the rules call back for rare things (set by setup()).
	Object *g_game = nullptr, *g_grading = nullptr, *g_supply = nullptr, *g_market = nullptr;
	Dictionary accessories; // Game._accessories
	Array rival_names;

	std::vector<int> binder_order, seen_order; // set keys of state.binder / state.seen
	double wh_cap = 0;
	int64_t out_n = -1; // cards out for grading (-1: count on first use)
	String campaign_kind;
	double campaign_left = 0;
	bool has_campaign = false;
	bool guided = false, guided_hold = false;
	Dictionary campaign; // state.campaign while has_campaign
	double feedbackVer = 0;
	bool has_feedbackVer = false;
	double shipT = 0;
	bool has_shipT = false;
	bool fees_unpaid = false, has_fees = false;
	int r_buy_s = -1, r_open_s = -1;
	Object *g_routines = nullptr, *g_log = nullptr;

	void setup(const Dictionary &env);
	bool js_int(const String &s, int64_t &v);

	// Scalars
	double money = 0;
	Variant day; // state.day (number)
	double dayn = 0;
	Variant firstDay;
	double lastTick = 0, closedMs = 0, customerTimer = 0;
	NumMap stats;
	std::vector<LedgerDay> ledger;
	bool ledger_dirty = false;
	NumMap stock, goods, wgoods;
	std::vector<Item> showcase;
	bool showcase_dirty = false;
	std::vector<Emp> staff;
	std::vector<Routine> routines;
	std::unordered_map<int64_t, int> routine_ix;
	double binderVer = 0, ownVer = 0;
	bool has_binderVer = false, has_ownVer = false;

	// Upgrades and rules (read only during a run)
	Dictionary upgrades, rules, unlocked;
	double up_storage = 0, up_showcase = 0, up_marketing = 0, up_reputation = 0, up_fame = 0, up_slabCase = 0, up_slabLights = 0;
	double r_stockTarget = 0, r_cashReserve = 0, r_bulkBelow = 0, r_keepCopies = 0, r_priceLevel = 0;
	Variant r_buySet, r_openSet;
	double stock_cap = 0;

	// Random numbers: mulberry32 when the Rng is seeded, else Godot's.
	Object *rng = nullptr;
	bool seeded = false;
	uint32_t a = 0;
	RandomNumberGenerator *gen = nullptr;
	double r();

	// Caches that live across runs (same keys as the GDScript ones).
	struct SpareQ {
		Variant day;
		double ver = 0, keep = 0, rv = 0, gv = 0;
		size_t i = 0;
		bool acted = false;
		std::vector<int> list; // set << 16 | card
		std::vector<double> mv;
	};
	std::unordered_map<std::string, SpareQ> spares_q, bulk_q, grade_q;
	// @reg pick cache (Routines.pick), released sets of the day
	std::string reg_key;
	int reg_pick = -1;
	double rel_day = -1, rel_first = -1;
	std::vector<int> rel;
	// Logic log memos that outlive a run: last skip per employee and step
	// (Routines._log_step), once() values, line counts while quiet.
	std::unordered_map<int64_t, std::unordered_map<int, std::pair<String, int>>> lskip;
	std::unordered_map<std::string, String> once_last;
	std::unordered_map<std::string, int> qn, qdelta;
	bool was_quiet = false;
	int64_t log_t = 0, log_d = 0;
	struct Journal {
		bool on = false;
		double from = 0, to = 0;
		std::vector<std::pair<int, std::vector<int>>> adds;
	} bj;

	// Output for GDScript
	std::vector<LogLine> lines;
	Array looks_events; // customer scene events (live only)
	Array sales; // sale amounts (live only)
	bool check_achievements = false;
	std::unordered_map<std::string, std::pair<int64_t, int64_t>> prof; // Game.prof parts (usec, count)
	void prof_add(const char *k, uint64_t t0);
	double achT = 0;

	enum Flag {
		PAUSE = 1, NAPS = 2, LOG_INFO = 4, LOG_DEBUG = 8, PROF = 16, LOG_WARN = 32,
		QUIET = 64, // Game.quiet (catch-up)
		NO_JOURNAL = 128, // Grading.use_journal off (tests)
		LOG_QUIET = 256, // LogicLog.quiet: QUIET_LINES per key
	};
	int64_t flags = 0;
	bool quiet = false;
	bool pause = false;
	bool naps = true;

	void load(const Dictionary &state, const Dictionary &sets_dict, Object *rng_obj);
	Step parse_step(const Dictionary &d);
	void store();
	void tick(double dt, int64_t now);
	Dictionary result(); // lines, scene events, sales, ... for GDScript

	// Economy
	void earn(double v, const char *cat);
	void spend(double v, const char *cat);
	void book(bool in, const char *cat, double v);
	double mv(int s, int c);
	double copies(int s, int c) const;
	int64_t take_from_binder(int s, int c, double n);
	void add_to_binder(int s, int c, double n);
	void journal_adds(int s, const std::vector<int> &ids);
	double storage_used();
	double storage_free();
	double warehouse_capacity();
	double warehouse_used();
	double warehouse_free();
	int64_t take_from_warehouse(const std::string &g, double n);
	int64_t free_slots();
	double sale_multiplier(int s);
	double reputation_bonus();

	// Supply and calendar
	double release_day(int s);
	bool set_unlocked(int s);
	Supply &supply(int s);
	double booster_price(int s);
	bool sold_out(int s);
	std::vector<int> released();
	void advance_supply();
	void step_day(int s, bool latest, double &bought, double &reprinted, std::vector<String> &names);

	// Collection
	void milestone(int s);
	void refresh_bonus(int s);
	double milestone_bonus(int s);
	double registry_bonus(int s);
	double registry_score(int s, int64_t &pts, int64_t &mx);
	double owned_frac(int s);

	// Actions
	bool buy_booster(int s, double reserve);
	bool buy_to_warehouse(int s, double n);
	bool open_booster(int s, std::vector<int> *ids_out);
	int64_t list_card(int s, int c, double n, double price);
	void sell_bulk(int s, int c, double mv);
	std::vector<std::pair<int, double>> spares(double keep, int only_set, const std::unordered_map<int, std::vector<int>> *only);

	// Customers
	void customer_visit();
	void sealed_visit();
	double customer_budget();
	double budget_cap();
	double campaign_customers();
	double campaign_budget();
	double customer_interval();

	// Staff
	int pick_set(Emp &e, const Step &st);
	const std::vector<int> &released_cached();
	void set_cur(Emp &e, int s);
	void set_sid(Emp &e, int s);
	void put_out(Emp &e, const HandItem &it);
	void out_pack(Emp &e);
	void end_step(Emp &e);
	double keep_of(const Step &st) const;
	void step_log(Emp &e, Routine &r, int pc, Step &st, bool ok, double m0, const String &note);
	String context(Step &st, int sid);
	String who(Emp &e, Routine &r);
	void tick_employee(Emp &e, double dt);
	void tick_routine(Emp &e, Routine &r, double dt);
	void tick_jobs(Emp &e, double dt);
	bool run_step(Emp &e, Step &st);
	bool do_task(Emp &e, const String &task, int only, bool fill);
	bool task_buy(Emp &e, int only, bool fill);
	int cheapest_booster();
	int staff_price_one(int only_set, double keep, bool keyed);
	bool price_hand(Emp &e, double keep);
	bool bulk_one(int only_set, double keep, const Variant &below);
	bool check(Emp &e, Step &st);
	void gain_xp(Emp &e, int skill);
	void level_up(Emp &e, int skill, bool training);

	// Grading
	bool grading_tick(int64_t now);
	void tick_collectors(double dt);
	int64_t slots_free();
	double grading_fee(const String &svc);
	int64_t reg_grade(int s, int c);
	bool pick_from(Emp &e, double keep, double minv, const String &op, double gv, int64_t max_out, int &os, int &oc);
	bool pick_card(int only_set, double keep, double minv, const String &op, double gv, int64_t max_out, int &os, int &oc);
	bool send_one(int s, int c, const String &svc);
	Dictionary out_cards();
	double sent_now();
	double day_now(int64_t now);
	int64_t case_free();
	double slab_value(int s, int c, int g);
	int64_t slab_count(const String &sid, const String &cid, int g);
	bool register_slab(int s, int c, int g);
	bool bulk_slab(int s, int c, int g);
	bool pick_slab_from(Emp &e, const String &op, double gv, bool for_registry, int &os, int &oc, int &og, bool &in_case);
	bool pick_slab(int only_set, const String &op, double gv, bool for_registry, int &os, int &oc, int &og, bool &in_case);
	bool binder_adds_since(double since, std::unordered_map<int, std::vector<int>> &out);

	// Logs
	bool log_on(int level) const;
	bool log_skip(int level, const char *cat, const String &key); // LogicLog.skip
	void logic(int level, const char *cat, const String &text, const String &key = String());
	void log_once(int level, const char *cat, const String &key, const String &value, const String &text);
	String money_text(double v);
	void game_log(const char *kind, const String &text);
	void notify(const char *kind, const String &text, const String &detail = String());
};

World &world();

} // namespace ics_world

#endif
