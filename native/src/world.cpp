// World: load, store, random numbers, economy, logs (see world.h).
#include "world.h"
#include "market.h"
#include "sim.h"

#include <godot_cpp/variant/packed_string_array.hpp>

#include <algorithm>
#include <cmath>

namespace ics_world {

using ics_sim::num;
static inline const StringName &KS(const char *k) {
	return ics_sim::S(k);
}
using ics_sim::SV;
using ics_sim::truthy;

World &world() {
	static World *w = new World(); // lives until the process ends
	return *w;
}

static inline std::string u8(const String &s) {
	return std::string(s.utf8().get_data());
}

static inline Variant get(const Dictionary &d, const Variant &k) {
	return d.get(k, Variant());
}

// ---------- NumMap ----------

void NumMap::clear() {
	keys.clear();
	vals.clear();
	live.clear();
	ix.clear();
	dirty = false;
}

bool NumMap::has(const std::string &k) const {
	auto it = ix.find(k);
	return it != ix.end() && live[it->second];
}

double NumMap::get(const std::string &k) const {
	auto it = ix.find(k);
	return it != ix.end() && live[it->second] ? vals[it->second] : 0.0;
}

void NumMap::set(const std::string &k, double v) {
	dirty = true;
	auto it = ix.find(k);
	if (it != ix.end() && live[it->second]) {
		vals[it->second] = v;
		return;
	}
	ix[k] = int(keys.size());
	keys.push_back(k);
	vals.push_back(v);
	live.push_back(1);
}

void NumMap::erase(const std::string &k) {
	auto it = ix.find(k);
	if (it != ix.end() && live[it->second]) {
		live[it->second] = 0;
		ix.erase(it);
		dirty = true;
	}
}

void NumMap::load(const Dictionary &d) {
	clear();
	const Array ks = d.keys();
	for (int64_t i = 0; i < ks.size(); i++) {
		set(u8(String(ks[i])), num(d[ks[i]]));
	}
	dirty = false;
}

void NumMap::store(Dictionary d) {
	d.clear();
	for (size_t i = 0; i < keys.size(); i++) {
		if (live[i]) {
			d[String::utf8(keys[i].c_str())] = vals[i];
		}
	}
	dirty = false;
}

// ---------- Random numbers ----------

double World::r() {
	if (!seeded) {
		return gen->randf();
	}
	a = a + 0x6d2b79f5u;
	uint32_t t = a;
	t = (t ^ (t >> 15)) * (t | 1u);
	t ^= t + (t ^ (t >> 7)) * (t | 61u);
	return double(t ^ (t >> 14)) / 4294967296.0;
}

// ---------- Load ----------

static int ACTION_INDEX(const String &d) {
	static const char *A[] = { "buy", "open", "price", "bulk", "grade", "slabopen", "slabreg", "slabsell", "slabbulk" };
	for (int i = 0; i < 9; i++) {
		if (d == A[i]) {
			return i;
		}
	}
	return -1;
}

static const char *SKILL_NAMES[3] = { "buy", "open", "price" };

static void load_hand(World &w, const Variant &hv, int &k, std::vector<HandItem> &items, bool &has) {
	items.clear();
	k = 0;
	has = hv.get_type() == Variant::DICTIONARY;
	if (!has) {
		return;
	}
	const Dictionary h = hv;
	const String kind = get(h, KS("k"));
	k = kind == "packs" ? 1 : kind == "cards" ? 2 : kind == "slabs" ? 3 : 0;
	const Array arr = get(h, KS("items"));
	for (int64_t i = 0; i < arr.size(); i++) {
		HandItem it;
		if (k == 1) {
			it.sid = arr[i];
			auto f = w.set_ix.find(u8(it.sid));
			it.s = f != w.set_ix.end() ? f->second : -1;
		} else {
			const Array a = arr[i];
			it.sid = a[0];
			it.cid = a[1];
			if (k == 3) {
				it.g = int(num(a[2]));
			}
			auto f = w.set_ix.find(u8(it.sid));
			if (f != w.set_ix.end()) {
				it.s = f->second;
				auto c = w.sets[it.s].by_id.find(u8(it.cid));
				it.c = c != w.sets[it.s].by_id.end() ? c->second : -1;
			}
		}
		items.push_back(it);
	}
}

static Variant store_hand(World &w, int k, const std::vector<HandItem> &items) {
	Dictionary h;
	h[KS("k")] = k == 1 ? SV("packs") : k == 2 ? SV("cards") : SV("slabs");
	Array arr;
	for (const HandItem &it : items) {
		if (k == 1) {
			arr.append(it.sid);
		} else {
			Array a;
			a.append(it.sid);
			a.append(it.cid);
			if (k == 3) {
				a.append(it.g);
			}
			arr.append(a);
		}
	}
	h[KS("items")] = arr;
	return h;
}

Step World::parse_step(const Dictionary &d) {
	Step st;
	st.dict = d;
	st.doo = st.dict[KS("do")];
	st.what = ACTION_INDEX(st.doo);
	st.set = st.dict.get(KS("set"), SV("@same"));
	st.rep = int(num(st.dict.get(KS("rep"), 1)));
	st.pk = 7;
	if (st.set.get_type() == Variant::STRING) {
		const String p = st.set;
		static const char *PK[6] = { "@same", "@any", "@least", "@next", "@reg", "@newest" };
		for (int q = 0; q < 6; q++) {
			if (p == PK[q]) {
				st.pk = q;
			}
		}
		if (st.pk == 7) {
			auto f = set_ix.find(u8(p));
			if (f != set_ix.end()) {
				st.pk = 6;
				st.ps = f->second;
			}
		}
	}
	const Variant kv = get(st.dict, KS("keep"));
	st.has_keep = kv.get_type() != Variant::NIL;
	st.keep = num(kv);
	st.val = get(st.dict, KS("val"));
	st.svc = st.dict.get(KS("svc"), "economy");
	st.op = String(st.dict.get(KS("op"), "any"));
	st.cond = String(st.dict.get(KS("cond"), ""));
	st.gv = num(get(st.dict, KS("gv")));
	st.mx = num(st.dict.get(KS("max"), 2));
	return st;
}

void World::load(const Dictionary &state, const Dictionary &sets_dict, Object *rng_obj) {
	const uint64_t sid = uint64_t(dict_id(state)), tid = uint64_t(dict_id(sets_dict));
	const bool same_sets = loaded && tid == sets_id;
	const String seed = String(state.get(KS("seed"), ""));
	if (!loaded || sid != state_id || tid != sets_id || seed != state_seed) {
		state_seed = seed;
		// Another save or other collections: caches start over.
		spares_q.clear();
		bulk_q.clear();
		grade_q.clear();
		bj = Journal();
		reg_key.clear();
		rel_day = -1;
		lskip.clear();
		for (Set &st : sets) {
			for (Card &k : st.cards) {
				k.mv_day = INT64_MIN; // another save: another market seed
			}
		}
	}
	state_id = sid;
	sets_id = tid;
	S = state;
	SETS = sets_dict;
	rng = rng_obj;
	seeded = bool(rng->get("_seeded"));
	if (seeded) {
		a = uint32_t(int64_t(rng->get("_a")) & 0xFFFFFFFF);
	} else {
		gen = Object::cast_to<RandomNumberGenerator>(rng->get("_rng"));
	}
	// Collections (static data: built once per sets dictionary).
	if (!same_sets) {
		sets.clear();
		set_ix.clear();
		const Array keys = sets_dict.keys();
		for (int64_t i = 0; i < keys.size(); i++) {
			const Dictionary cs = sets_dict[keys[i]];
			Set st;
			st.dict = cs;
			st.gid = cs[KS("id")];
			st.id = u8(st.gid);
			st.name = cs.get(KS("name"), st.gid);
			st.release_index = num(cs.get(KS("release_index"), 0));
			const Dictionary rar = cs[KS("rarities")];
			const Array rkeys = rar.keys();
			std::unordered_map<std::string, int> rix;
			std::vector<int> rank;
			for (int64_t k = 0; k < rkeys.size(); k++) {
				rix[u8(String(rkeys[k]))] = int(k);
				rank.push_back(int(num(Dictionary(rar[rkeys[k]])[KS("rank")])));
			}
			const Array cards = cs[KS("cards")];
			st.by_rarity.resize(rkeys.size());
			// by_rarity pools in the collection's own order (cset.by_rarity).
			const Dictionary br = cs[KS("by_rarity")];
			for (int64_t c = 0; c < cards.size(); c++) {
				const Dictionary cd = cards[c];
				Card k;
				k.dict = cd;
				k.gid = cd[KS("id")];
				k.id = u8(k.gid);
				k.value = num(cd[KS("value")]);
				if (!js_int(k.gid, k.jsint)) {
					k.jsint = -1;
				}
				const Variant ro = get(cd, KS("reprint_of"));
				if (ro.get_type() == Variant::STRING) {
					k.reprint = u8(String(ro));
				}
				auto ri = rix.find(u8(String(cd[KS("rarity")])));
				k.rarity = ri != rix.end() ? ri->second : 0;
				k.rank = rank.empty() ? 0 : rank[k.rarity];
				st.by_id[k.id] = int(c);
				st.cards.push_back(k);
			}
			const Array bk = br.keys();
			for (int64_t q = 0; q < bk.size(); q++) {
				auto ri = rix.find(u8(String(bk[q])));
				if (ri == rix.end()) {
					continue;
				}
				const Array pool = br[bk[q]];
				for (int64_t j = 0; j < pool.size(); j++) {
					auto f = st.by_id.find(u8(String(Dictionary(pool[j])[KS("id")])));
					if (f != st.by_id.end()) {
						st.by_rarity[ri->second].push_back(f->second);
					}
				}
			}
			const Dictionary booster = cs[KS("booster")];
			st.wholesale = num(booster[KS("wholesale_price")]);
			const Array slots = booster[KS("slots")];
			for (int64_t k = 0; k < slots.size(); k++) {
				const Dictionary sl = slots[k];
				Slot s;
				s.n = int(num(sl[KS("count")]));
				const Variant ws = get(sl, KS("weights"));
				if (ws.get_type() == Variant::DICTIONARY) {
					// JS key order, like JS.keys(slot.weights)
					const Dictionary wd = ws;
					Array wk = wd.keys();
					std::vector<std::pair<int64_t, int>> ints;
					std::vector<int> rest;
					for (int64_t q = 0; q < wk.size(); q++) {
						const String ks = wk[q];
						if (ks.is_valid_int() && (ks == "0" || (!ks.begins_with("0") && !ks.begins_with("-") && !ks.begins_with("+"))) && ks.to_int() < 4294967295LL) {
							ints.push_back({ ks.to_int(), int(q) });
						} else {
							rest.push_back(int(q));
						}
					}
					std::stable_sort(ints.begin(), ints.end());
					std::vector<int> order;
					for (auto &p : ints) {
						order.push_back(p.second);
					}
					order.insert(order.end(), rest.begin(), rest.end());
					for (int q : order) {
						auto ri = rix.find(u8(String(wk[q])));
						s.keys.push_back(ri != rix.end() ? ri->second : -1);
						s.w.push_back(num(wd[wk[q]]));
						s.total += num(wd[wk[q]]);
					}
				} else {
					auto ri = rix.find(u8(String(sl.get(KS("rarity"), ""))));
					s.fixed = ri != rix.end() ? ri->second : -1;
				}
				st.slots.push_back(s);
			}
			set_ix[st.id] = int(sets.size());
			sets.push_back(std::move(st));
		}
	}
	// Scalars
	money = num(state[KS("money")]);
	day = state[KS("day")];
	dayn = num(day);
	firstDay = get(state, KS("firstDay"));
	lastTick = num(state[KS("lastTick")]);
	closedMs = num(get(state, KS("closedMs")));
	customerTimer = num(state[KS("customerTimer")]);
	stats.load(state[KS("stats")]);
	upgrades = state[KS("upgrades")];
	rules = state[KS("rules")];
	unlocked = state[KS("unlocked")];
	up_storage = num(get(upgrades, KS("storage")));
	up_showcase = num(get(upgrades, KS("showcase")));
	up_marketing = num(get(upgrades, KS("marketing")));
	up_reputation = num(get(upgrades, KS("reputation")));
	up_fame = num(get(upgrades, KS("fame")));
	up_slabCase = num(get(upgrades, KS("slabCase")));
	up_slabLights = num(get(upgrades, KS("slabLights")));
	r_stockTarget = num(rules[KS("stockTarget")]);
	r_cashReserve = num(rules[KS("cashReserve")]);
	r_bulkBelow = num(rules[KS("bulkBelow")]);
	r_keepCopies = num(rules[KS("keepCopies")]);
	r_priceLevel = num(get(rules, KS("priceLevel")));
	r_buySet = get(rules, KS("buySet"));
	r_openSet = get(rules, KS("openSet"));
	auto set_of = [&](const Variant &v) {
		if (v.get_type() != Variant::STRING && v.get_type() != Variant::STRING_NAME) {
			return -1;
		}
		auto f = set_ix.find(u8(String(v)));
		return f != set_ix.end() ? f->second : -1;
	};
	r_buy_s = set_of(r_buySet);
	r_open_s = set_of(r_openSet);
	{
		const Variant cv = get(state, KS("campaign"));
		has_campaign = cv.get_type() == Variant::DICTIONARY;
		campaign = has_campaign ? Dictionary(cv) : Dictionary();
		campaign_kind = has_campaign ? String(campaign.get(KS("kind"), "")) : String();
		campaign_left = has_campaign ? num(get(campaign, KS("left"))) : 0.0;
	}
	guided = truthy(get(state, KS("_guided")));
	guided_hold = truthy(get(state, KS("_guidedHold")));
	has_feedbackVer = state.has(KS("_feedbackVer"));
	feedbackVer = num(get(state, KS("_feedbackVer")));
	has_shipT = state.has(KS("_shipT"));
	shipT = num(get(state, KS("_shipT")));
	has_fees = state.has(KS("_feesUnpaid"));
	fees_unpaid = truthy(get(state, KS("_feesUnpaid")));
	stock_cap = -1;
	out_n = -1;
	{
		const Array ws = Dictionary(state[KS("properties")])[KS("warehouses")];
		double lv = 0;
		for (int64_t i = 0; i < ws.size(); i++) {
			lv += double(int64_t(num(Dictionary(ws[i])[KS("level")])));
		}
		wh_cap = 100000.0 * lv;
	}
	has_binderVer = state.has(KS("_binderVer"));
	binderVer = num(get(state, KS("_binderVer")));
	has_ownVer = state.has(KS("_ownVer"));
	ownVer = num(get(state, KS("_ownVer")));
	// Ledger
	ledger.clear();
	const Array L = state[KS("ledger")];
	for (int64_t i = 0; i < L.size(); i++) {
		const Dictionary e = L[i];
		LedgerDay ld;
		ld.dict = e;
		ld.day = e[KS("day")];
		ld.in.load(e[KS("in")]);
		ld.out.load(e[KS("out")]);
		ledger.push_back(ld);
	}
	ledger_dirty = false;
	stock.load(state[KS("stock")]);
	goods.load(state[KS("goods")]);
	wgoods.load(Dictionary(state[KS("properties")])[KS("goods")]);
	// Binder, seen, supply, bonus
	const Dictionary binder = state[KS("binder")];
	const Dictionary seen = state[KS("seen")];
	const Dictionary market = state[KS("market")];
	const Variant bonus_v = get(state, KS("_bonus"));
	const Dictionary bonus = bonus_v.get_type() == Variant::DICTIONARY ? Dictionary(bonus_v) : Dictionary();
	binder_order.clear();
	seen_order.clear();
	{
		const Array bk = binder.keys();
		for (int64_t i = 0; i < bk.size(); i++) {
			auto f = set_ix.find(u8(String(bk[i])));
			if (f != set_ix.end()) {
				binder_order.push_back(f->second);
			}
		}
		const Array sk = seen.keys();
		for (int64_t i = 0; i < sk.size(); i++) {
			auto f = set_ix.find(u8(String(sk[i])));
			if (f != set_ix.end()) {
				seen_order.push_back(f->second);
			}
		}
	}
	for (Set &st : sets) {
		const size_t n = st.cards.size();
		st.bdirty = false;
		st.sdirty = false;
		st.binder.assign(n, 0.0);
		st.in_binder.assign(n, 0);
		st.border.clear();
		st.binder_n = 0;
		const Variant bv = get(binder, st.gid);
		st.has_binder = bv.get_type() == Variant::DICTIONARY;
		if (st.has_binder) {
			const Dictionary b = bv;
			const Array ks = b.keys();
			for (int64_t i = 0; i < ks.size(); i++) {
				auto f = st.by_id.find(u8(String(ks[i])));
				if (f == st.by_id.end()) {
					continue; // sanitize drops unknown cards
				}
				st.binder[f->second] = num(b[ks[i]]);
				st.in_binder[f->second] = 1;
				st.border.push_back(f->second);
				st.binder_n++;
			}
		}
		st.seen.assign(n, 0);
		st.sorder.clear();
		st.seen_n = 0;
		const Variant sv = get(seen, st.gid);
		st.has_seen = sv.get_type() == Variant::DICTIONARY;
		if (st.has_seen) {
			const Dictionary sd = sv;
			const Array ks = sd.keys();
			for (int64_t i = 0; i < ks.size(); i++) {
				auto f = st.by_id.find(u8(String(ks[i])));
				if (f == st.by_id.end()) {
					continue;
				}
				if (truthy(sd[ks[i]])) {
					st.seen[f->second] = 1;
					st.seen_n++;
				}
				st.sorder.push_back(f->second);
			}
		}
		st.seen_base = st.sorder.size();
		const Variant mv = get(market, st.gid);
		Supply &m = st.sup;
		m.present = mv.get_type() == Variant::DICTIONARY;
		if (m.present) {
			const Dictionary md = mv;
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
		st.bonus_set = bonus.has(st.gid);
		st.bonus = num(get(bonus, st.gid));
	}
	// Showcase
	showcase.clear();
	const Array sc = state[KS("showcase")];
	for (int64_t i = 0; i < sc.size(); i++) {
		const Dictionary it = sc[i];
		Item x;
		x.dict = it;
		x.p = num(it[KS("p")]);
		auto f = set_ix.find(u8(String(it[KS("s")])));
		if (f != set_ix.end()) {
			x.s = f->second;
			auto c = sets[x.s].by_id.find(u8(String(it[KS("c")])));
			x.c = c != sets[x.s].by_id.end() ? c->second : -1;
		}
		showcase.push_back(x);
	}
	showcase_dirty = false;
	// Routines
	routines.clear();
	routine_ix.clear();
	const Array rs = state[KS("routines")];
	for (int64_t i = 0; i < rs.size(); i++) {
		const Dictionary rd = rs[i];
		Routine r;
		r.dict = rd;
		r.id = num(rd[KS("id")]);
		const Array sts = rd[KS("steps")];
		for (int64_t k = 0; k < sts.size(); k++) {
			Step st = parse_step(sts[k]);
			r.any_action = r.any_action || st.what >= 0;
			r.steps.push_back(st);
		}
		// Routines.jumps
		const int n = int(r.steps.size());
		r.jump.assign(n, -1);
		std::vector<std::pair<int, int>> open;
		for (int k = 0; k < n; k++) {
			const String &d = r.steps[k].doo;
			if (d == "if") {
				open.push_back({ k, -1 });
			} else if (d == "else") {
				if (open.empty() || open.back().second >= 0) {
					continue;
				}
				open.back().second = k;
				r.jump[open.back().first] = k + 1;
			} else if (d == "end") {
				if (open.empty()) {
					continue;
				}
				auto o = open.back();
				open.pop_back();
				if (o.second >= 0) {
					r.jump[o.second] = k + 1;
				} else {
					r.jump[o.first] = k + 1;
				}
			}
		}
		for (auto &o : open) {
			if (o.second >= 0) {
				r.jump[o.second] = n;
			} else {
				r.jump[o.first] = n;
			}
		}
		routine_ix[int64_t(r.id)] = int(routines.size());
		routines.push_back(r);
	}
	// Staff
	staff.clear();
	const Array sf = state[KS("staff")];
	for (int64_t i = 0; i < sf.size(); i++) {
		Emp e;
		e.dict = sf[i];
		const Dictionary &d = e.dict;
		const Dictionary sk = d[KS("skills")];
		for (int k = 0; k < 3; k++) {
			e.skills[k] = sk[SV(SKILL_NAMES[k])];
			e.lvl[k] = int(num(e.skills[k][KS("lvl")]));
			e.xp[k] = num(e.skills[k][KS("xp")]);
		}
		e.progress = num(d[KS("progress")]);
		e.status = d.get(KS("status"), "");
		e.id = num(get(d, KS("id")));
		e.name = d.get(KS("name"), "?");
		e.hiredDay = get(d, KS("hiredDay"));
		e.routine = get(d, KS("routine"));
		e.training = get(d, KS("training")).get_type() != Variant::NIL;
		e.has_pc = d.has(KS("_pc"));
		e.pc = int(num(get(d, KS("_pc"))));
		e.has_rep = d.has(KS("_rep"));
		e.rep = int(num(get(d, KS("_rep"))));
		e.has_acted = d.has(KS("_acted"));
		e.acted = truthy(get(d, KS("_acted")));
		e.has_why = d.has(KS("_why"));
		e.why = d.get(KS("_why"), "");
		e.has_cap = d.has(KS("_cap"));
		e.cap = num(get(d, KS("_cap")));
		e.has_cur = d.has(KS("_cur"));
		e.cur = get(d, KS("_cur"));
		e.has_sid = d.has(KS("_sid"));
		e.sid = get(d, KS("_sid"));
		e.cur_s = set_of(e.cur);
		e.sid_s = set_of(e.sid);
		e.has_nap = d.has(KS("_nap"));
		e.nap = num(get(d, KS("_nap")));
		e.has_napLeft = d.has(KS("_napLeft"));
		e.napLeft = num(get(d, KS("_napLeft")));
		e.has_job = d.has(KS("_job"));
		e.job = int(num(get(d, KS("_job"))));
		e.lunpaid = truthy(get(d, KS("_lunpaid")));
		load_hand(*this, get(d, KS("_hand")), e.hand_k, e.hand, e.has_hand);
		load_hand(*this, get(d, KS("_out")), e.out_k, e.out, e.has_out);
		staff.push_back(e);
	}
	// Binder journal (_bj)
	const Variant jv = get(state, KS("_bj"));
	if (jv.get_type() == Variant::DICTIONARY) {
		const Dictionary j = jv;
		bj.on = true;
		bj.from = num(j[KS("from")]);
		bj.to = num(j[KS("to")]);
		bj.adds.clear();
		const Array adds = j[KS("adds")];
		for (int64_t i = 0; i < adds.size(); i++) {
			const Array e = adds[i];
			auto f = set_ix.find(u8(String(e[0])));
			std::vector<int> ids;
			const Array ia = e[1];
			if (f != set_ix.end()) {
				for (int64_t k = 0; k < ia.size(); k++) {
					auto c = sets[f->second].by_id.find(u8(String(ia[k])));
					ids.push_back(c != sets[f->second].by_id.end() ? c->second : -1);
				}
			}
			bj.adds.push_back({ f != set_ix.end() ? f->second : -1, ids });
		}
	} else {
		bj = Journal();
	}
	achT = num(get(state, KS("_achT")));
	lines.clear();
	looks_events = Array();
	sales = Array();
	check_achievements = false;
	loaded = true;
}

// ---------- Store ----------

void World::store() {
	Dictionary &st = S;
	st[KS("money")] = money;
	st[KS("day")] = day;
	st[KS("firstDay")] = firstDay;
	st[KS("lastTick")] = int64_t(lastTick);
	st[KS("closedMs")] = int64_t(closedMs);
	st[KS("customerTimer")] = customerTimer;
	if (stats.dirty) {
		stats.store(st[KS("stats")]);
	}
	if (has_feedbackVer) {
		st[KS("_feedbackVer")] = int64_t(feedbackVer);
	}
	if (has_shipT) {
		st[KS("_shipT")] = shipT;
	}
	if (has_fees) {
		st[KS("_feesUnpaid")] = fees_unpaid;
	}
	if (guided_hold) {
		st[KS("_guidedHold")] = true;
	}
	if (has_binderVer) {
		st[KS("_binderVer")] = int64_t(binderVer);
	}
	if (has_ownVer) {
		st[KS("_ownVer")] = int64_t(ownVer);
	}
	st[KS("_achT")] = achT;
	// Ledger: same dictionaries for the days that stay.
	Array L = st[KS("ledger")];
	L.clear();
	for (LedgerDay &ld : ledger) {
		if (ld.dict.is_empty()) {
			ld.dict = Dictionary();
			ld.dict[KS("day")] = ld.day;
			ld.dict[KS("in")] = Dictionary();
			ld.dict[KS("out")] = Dictionary();
		}
		if (ld.in.dirty) {
			ld.in.store(ld.dict[KS("in")]);
		}
		if (ld.out.dirty) {
			ld.out.store(ld.dict[KS("out")]);
		}
		L.append(ld.dict);
	}
	if (stock.dirty) {
		stock.store(st[KS("stock")]);
	}
	if (goods.dirty) {
		goods.store(st[KS("goods")]);
	}
	if (wgoods.dirty) {
		wgoods.store(Dictionary(st[KS("properties")])[KS("goods")]);
	}
	Dictionary binder = st[KS("binder")];
	Dictionary seen = st[KS("seen")];
	Dictionary market = st[KS("market")];
	Variant bonus_v = get(st, KS("_bonus"));
	if (bonus_v.get_type() != Variant::DICTIONARY) {
		bonus_v = Dictionary();
		st[KS("_bonus")] = bonus_v;
	}
	Dictionary bonus = bonus_v;
	// Set keys of binder/seen keep their order (new ones in the order they
	// came); only the inner dicts that changed are rebuilt.
	for (int si : binder_order) {
		Set &s = sets[si];
		if (!s.bdirty) {
			continue;
		}
		Variant bv = get(binder, s.gid);
		if (bv.get_type() != Variant::DICTIONARY) {
			bv = Dictionary();
			binder[s.gid] = bv;
		}
		Dictionary b = bv;
		b.clear();
		std::vector<int> keep;
		for (int c : s.border) {
			if (c >= 0 && s.in_binder[c]) {
				b[s.cards[c].gid] = s.binder[c];
				keep.push_back(c);
			}
		}
		s.border.swap(keep);
		s.bdirty = false;
	}
	for (int si : seen_order) {
		Set &s = sets[si];
		if (!s.sdirty) {
			continue;
		}
		Variant sv = get(seen, s.gid);
		if (sv.get_type() != Variant::DICTIONARY) {
			sv = Dictionary();
			seen[s.gid] = sv;
		}
		Dictionary d = sv;
		for (size_t i = s.seen_base; i < s.sorder.size(); i++) {
			d[s.cards[s.sorder[i]].gid] = true;
		}
		s.seen_base = s.sorder.size();
		s.sdirty = false;
	}
	for (Set &s : sets) {
		Supply &m = s.sup;
		if (m.present) {
			Dictionary md = m.dict;
			md[KS("run")] = m.run;
			md[KS("printed")] = m.printed;
			md[KS("left")] = m.left;
			md[KS("held")] = m.held;
			md[KS("reprints")] = m.reprints;
			md[KS("age")] = m.age;
			md[KS("out")] = m.out;
			Array h;
			for (double x : m.hist) {
				h.append(x);
			}
			md[KS("hist")] = h;
		}
		if (s.bonus_set) {
			bonus[s.gid] = s.bonus;
		}
	}
	// Showcase
	Array sc = st[KS("showcase")];
	if (showcase_dirty) {
		sc.clear();
	}
	for (Item &it : showcase) {
		if (!showcase_dirty) {
			break;
		}
		if (it.dict.is_empty()) {
			it.dict = Dictionary();
			it.dict[KS("s")] = sets[it.s].gid;
			it.dict[KS("c")] = sets[it.s].cards[it.c].gid;
			it.dict[KS("p")] = it.p;
		}
		sc.append(it.dict);
	}
	showcase_dirty = false;
	// Staff
	for (Emp &e : staff) {
		Dictionary d = e.dict;
		for (int k = 0; k < 3; k++) {
			e.skills[k][KS("lvl")] = e.lvl[k];
			e.skills[k][KS("xp")] = e.xp[k];
		}
		d[KS("progress")] = e.progress;
		d[KS("status")] = e.status;
		d[KS("hiredDay")] = e.hiredDay;
		d[KS("routine")] = e.routine;
#define RT(flag, key, val) \
	if (flag) {            \
		d[KS(key)] = val;   \
	} else {               \
		d.erase(KS(key));   \
	}
		RT(e.has_pc, "_pc", e.pc);
		RT(e.has_rep, "_rep", e.rep);
		RT(e.has_acted, "_acted", e.acted);
		RT(e.has_why, "_why", e.why);
		RT(e.has_cap, "_cap", e.cap);
		RT(e.has_cur, "_cur", e.cur);
		RT(e.has_sid, "_sid", e.sid);
		RT(e.has_nap, "_nap", e.nap);
		RT(e.has_napLeft, "_napLeft", e.napLeft);
		RT(e.has_job, "_job", e.job);
		RT(e.lunpaid, "_lunpaid", true);
		RT(e.has_hand, "_hand", store_hand(*this, e.hand_k, e.hand));
		RT(e.has_out, "_out", store_hand(*this, e.out_k, e.out));
#undef RT
	}
	// Binder journal
	if (bj.on) {
		Dictionary j;
		j[KS("from")] = int64_t(bj.from);
		j[KS("to")] = int64_t(bj.to);
		Array adds;
		for (auto &e : bj.adds) {
			Array x;
			x.append(e.first >= 0 ? Variant(sets[e.first].gid) : Variant(""));
			Array ids;
			for (int c : e.second) {
				ids.append(e.first >= 0 && c >= 0 ? Variant(sets[e.first].cards[c].gid) : Variant(""));
			}
			x.append(ids);
			adds.append(x);
		}
		j[KS("adds")] = adds;
		st[KS("_bj")] = j;
	}
	if (seeded) {
		rng->set("_a", int64_t(a));
	}
}

// ---------- Economy ----------

void World::book(bool in, const char *cat, double v) {
	if (v == 0.0) {
		return;
	}
	if (ledger.empty() || !(ledger.back().day == day)) {
		LedgerDay ld;
		ld.day = day;
		ledger.push_back(ld);
		if (ledger.size() > 72) {
			ledger.erase(ledger.begin(), ledger.end() - 72);
		}
	}
	NumMap &m = in ? ledger.back().in : ledger.back().out;
	m.set(cat, m.get(cat) + v);
}

void World::earn(double v, const char *cat) {
	money += v;
	stats.set("earned", stats.get("earned") + v);
	book(true, cat, v);
}

void World::spend(double v, const char *cat) {
	money -= v;
	stats.set("spent", stats.get("spent") + v);
	book(false, cat, v);
}

double World::mv(int s, int c) {
	Card &k = sets[s].cards[c];
	const int64_t d = int64_t(dayn);
	if (k.mv_day != d) {
		k.mv_day = d;
		k.mv = k.value * ics_market::card_multiplier(sets[s].id, k.id, k.reprint, d);
	}
	return k.mv;
}

double World::copies(int s, int c) const {
	return sets[s].has_binder && sets[s].in_binder[c] ? sets[s].binder[c] : 0.0;
}

int64_t World::take_from_binder(int s, int c, double n) {
	Set &st = sets[s];
	const double have = copies(s, c);
	const int64_t k = int64_t(std::fmax(0.0, std::fmin(have, std::floor(n))));
	if (!k) {
		return 0;
	}
	st.binder[c] = have - double(k);
	st.bdirty = true;
	if (st.binder[c] == 0.0) {
		st.in_binder[c] = 0;
		st.binder_n--;
		for (int &x : st.border) {
			if (x == c) {
				x = -1;
				break;
			}
		}
		ownVer += 1;
		has_ownVer = true;
	}
	return k;
}

void World::add_to_binder(int s, int c, double n) {
	Set &st = sets[s];
	if (!st.has_binder) {
		st.has_binder = true;
		// binder[set] = {} appended at the end of state.binder: store adds it.
	}
	if (!st.in_binder[c]) {
		st.in_binder[c] = 1;
		st.binder[c] = 0.0;
		st.border.push_back(c);
		st.binder_n++;
	}
	st.binder[c] += n;
	st.bdirty = true;
}

void World::journal_adds(int s, const std::vector<int> &ids) {
	const double v0 = binderVer;
	binderVer = v0 + 1;
	has_binderVer = true;
	if (!bj.on || bj.to != v0 || bj.adds.size() >= 512) {
		bj.on = true;
		bj.from = v0;
		bj.to = v0;
		bj.adds.clear();
	}
	bj.adds.push_back({ s, ids });
	bj.to = v0 + 1;
}

double World::storage_used() {
	double n = 0;
	for (size_t i = 0; i < stock.keys.size(); i++) {
		if (stock.live[i]) {
			n += stock.vals[i];
		}
	}
	for (size_t i = 0; i < goods.keys.size(); i++) {
		if (goods.live[i]) {
			n += (goods.keys[i].rfind("x:", 0) == 0 ? 10.0 : 1.0) * goods.vals[i];
		}
	}
	return n;
}

double World::storage_free() {
	if (stock_cap < 0) {
		extern double storage_at(int64_t level);
		stock_cap = storage_at(int64_t(up_storage));
	}
	return std::fmax(0.0, stock_cap - storage_used());
}

double World::warehouse_capacity() {
	return wh_cap;
}

double World::warehouse_used() {
	double n = 0;
	for (size_t i = 0; i < wgoods.keys.size(); i++) {
		if (wgoods.live[i]) {
			n += (wgoods.keys[i].rfind("x:", 0) == 0 ? 10.0 : 1.0) * wgoods.vals[i];
		}
	}
	return n;
}

double World::warehouse_free() {
	return std::fmax(0.0, warehouse_capacity() - warehouse_used());
}

int64_t World::take_from_warehouse(const std::string &g, double n) {
	const int64_t k = int64_t(std::fmin(std::floor(n), wgoods.get(g)));
	if (k <= 0) {
		return 0;
	}
	wgoods.set(g, wgoods.get(g) - double(k));
	if (wgoods.get(g) == 0.0) {
		wgoods.erase(g);
	}
	return k;
}

int64_t World::free_slots() {
	const int64_t cap = 40 + 20 * int64_t(up_showcase);
	const int64_t n = int64_t(showcase.size());
	return cap - n > 0 ? cap - n : 0;
}

double World::reputation_bonus() {
	return 1.0 + 0.06 * up_reputation;
}

double World::sale_multiplier(int s) {
	return reputation_bonus() * (1.0 + (sets[s].bonus_set ? sets[s].bonus : 0.0));
}

// ---------- Logs ----------

bool World::log_on(int level) const {
	// flags: 4 INFO on, 8 DEBUG on, 32 WARN on
	if (level == 0) {
		return flags & LOG_DEBUG;
	}
	if (level == 1) {
		return flags & LOG_INFO;
	}
	return flags & LOG_WARN;
}

// LogicLog.skip: off, or while quiet past QUIET_LINES for this key (counted).
bool World::log_skip(int level, const char *cat, const String &key) {
	if (!log_on(level)) {
		return true;
	}
	if (!(flags & LOG_QUIET) || level >= 2) {
		return false;
	}
	const std::string k = key.is_empty() ? std::string(cat) : std::string(cat) + " " + u8(key);
	int &n = qn[k];
	if (n >= 20) {
		n++;
		qdelta[k]++;
		return true;
	}
	return false;
}

void World::logic(int level, const char *cat, const String &text, const String &key) {
	if (!log_on(level)) {
		return;
	}
	if ((flags & LOG_QUIET) && level < 2) {
		const std::string k = key.is_empty() ? std::string(cat) : std::string(cat) + " " + u8(key);
		int &n = qn[k];
		n++;
		qdelta[k]++;
		if (n > 20) {
			return;
		}
	}
	LogLine l;
	l.level = level;
	l.cat = cat;
	l.key = key;
	l.text = text;
	l.kind = 0;
	l.t = log_t;
	l.d = log_d;
	lines.push_back(l);
}

void World::log_once(int level, const char *cat, const String &key, const String &value, const String &text) {
	if (!log_on(level)) {
		return;
	}
	const std::string k = u8(key);
	auto f = once_last.find(k);
	if (f != once_last.end() && f->second == value) {
		return;
	}
	once_last[k] = value;
	LogLine l;
	l.level = level;
	l.cat = cat;
	l.key = key;
	l.text = text;
	l.kind = 3;
	l.value = value;
	l.t = log_t;
	l.d = log_d;
	lines.push_back(l);
}

// LogicLog.money
String World::money_text(double v) {
	if (std::fabs(v) >= 1e6) {
		return g_log->call(KS("money"), v);
	}
	return "$" + String::num(v, 2).pad_decimals(2);
}

void World::game_log(const char *kind, const String &text) {
	LogLine l;
	l.level = 1;
	l.cat = kind;
	l.key = kind;
	l.text = text;
	l.kind = 1;
	l.t = log_t;
	l.d = log_d;
	lines.push_back(l);
	// state.log entry now (push_front, LOG_SIZE 40)
	Array log = S[KS("log")];
	Dictionary e;
	e[KS("t")] = int64_t(lastTick);
	e[KS("kind")] = kind;
	e[KS("text")] = text;
	log.push_front(e);
	if (log.size() > 40) {
		log.resize(40);
	}
}

void World::notify(const char *kind, const String &text, const String &detail) {
	LogLine l;
	l.level = 1;
	l.cat = kind;
	l.text = text;
	l.kind = 2;
	l.t = log_t;
	l.d = log_d;
	lines.push_back(l);
	Dictionary n;
	n[KS("id")] = S[KS("nextId")];
	n[KS("day")] = day;
	n[KS("kind")] = kind;
	n[KS("text")] = text;
	S[KS("nextId")] = num(S[KS("nextId")]) + 1;
	if (!detail.is_empty()) {
		n[KS("detail")] = detail;
	}
	Array inbox = S[KS("inbox")];
	inbox.push_front(n);
	if (inbox.size() > 60) {
		inbox.resize(60);
	}
}

} // namespace ics_world

namespace ics_world {

Dictionary World::result() {
	Dictionary r;
	Array ls;
	for (const LogLine &l : lines) {
		Array a;
		a.append(l.kind);
		a.append(l.level);
		a.append(l.cat);
		a.append(l.key);
		a.append(l.text);
		a.append(l.value);
		a.append(l.t);
		a.append(l.d);
		ls.append(a);
	}
	lines.clear();
	r[KS("lines")] = ls;
	r[KS("events")] = looks_events;
	r[KS("sales")] = sales;
	looks_events = Array();
	sales = Array();
	r[KS("ach")] = check_achievements;
	check_achievements = false;
	Dictionary q;
	for (auto &e : qdelta) {
		q[String::utf8(e.first.c_str())] = e.second;
	}
	qdelta.clear();
	r[KS("qdelta")] = q;
	Dictionary pr;
	for (auto &e : prof) {
		Array a;
		a.append(e.second.first);
		a.append(e.second.second);
		pr[String::utf8(e.first.c_str())] = a;
	}
	prof.clear();
	r[KS("prof")] = pr;
	// Drop the references to the state so a closed save can be freed.
	S = Dictionary();
	SETS = Dictionary();
	upgrades = Dictionary();
	rules = Dictionary();
	unlocked = Dictionary();
	campaign = Dictionary();
	for (Emp &e : staff) {
		e.dict = Dictionary();
		for (int k = 0; k < 3; k++) {
			e.skills[k] = Dictionary();
		}
	}
	staff.clear();
	ledger.clear();
	showcase.clear();
	routines.clear();
	for (Set &s : sets) {
		s.sup.dict = Dictionary();
	}
	rng = nullptr;
	gen = nullptr;
	return r;
}

} // namespace ics_world
