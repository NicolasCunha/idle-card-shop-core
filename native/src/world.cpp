// World: load, store, random numbers, economy, logs (see world.h).
#include "world.h"
#include "market.h"
#include "sim.h"

#include <godot_cpp/variant/packed_string_array.hpp>

#include <algorithm>
#include <cmath>

namespace ics_world {

using ics_sim::num;
using ics_sim::S;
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
	const String kind = get(h, S("k"));
	k = kind == "packs" ? 1 : kind == "cards" ? 2 : kind == "slabs" ? 3 : 0;
	const Array arr = get(h, S("items"));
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
	h[S("k")] = k == 1 ? SV("packs") : k == 2 ? SV("cards") : SV("slabs");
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
	h[S("items")] = arr;
	return h;
}

void World::load(const Dictionary &state, const Dictionary &sets_dict, Object *rng_obj) {
	const uint64_t sid = uint64_t(state.id()), tid = uint64_t(sets_dict.id());
	const bool same_sets = loaded && tid == sets_id;
	if (!loaded || sid != state_id || tid != sets_id) {
		// Another save or other collections: caches start over.
		spares_q.clear();
		bulk_q.clear();
		grade_q.clear();
		grade_q_rv.clear();
		grade_q_gv.clear();
		bj = Journal();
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
			st.gid = cs[S("id")];
			st.id = u8(st.gid);
			st.name = cs.get(S("name"), st.gid);
			st.release_index = num(cs.get(S("release_index"), 0));
			const Dictionary rar = cs[S("rarities")];
			const Array rkeys = rar.keys();
			std::unordered_map<std::string, int> rix;
			std::vector<int> rank;
			for (int64_t k = 0; k < rkeys.size(); k++) {
				rix[u8(String(rkeys[k]))] = int(k);
				rank.push_back(int(num(Dictionary(rar[rkeys[k]])[S("rank")])));
			}
			const Array cards = cs[S("cards")];
			st.by_rarity.resize(rkeys.size());
			// by_rarity pools in the collection's own order (cset.by_rarity).
			const Dictionary br = cs[S("by_rarity")];
			for (int64_t c = 0; c < cards.size(); c++) {
				const Dictionary cd = cards[c];
				Card k;
				k.dict = cd;
				k.gid = cd[S("id")];
				k.id = u8(k.gid);
				k.value = num(cd[S("value")]);
				const Variant ro = get(cd, S("reprint_of"));
				if (ro.get_type() == Variant::STRING) {
					k.reprint = u8(String(ro));
				}
				auto ri = rix.find(u8(String(cd[S("rarity")])));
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
					auto f = st.by_id.find(u8(String(Dictionary(pool[j])[S("id")])));
					if (f != st.by_id.end()) {
						st.by_rarity[ri->second].push_back(f->second);
					}
				}
			}
			const Dictionary booster = cs[S("booster")];
			st.wholesale = num(booster[S("wholesale_price")]);
			const Array slots = booster[S("slots")];
			for (int64_t k = 0; k < slots.size(); k++) {
				const Dictionary sl = slots[k];
				Slot s;
				s.n = int(num(sl[S("count")]));
				const Variant ws = get(sl, S("weights"));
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
					auto ri = rix.find(u8(String(sl.get(S("rarity"), ""))));
					s.fixed = ri != rix.end() ? ri->second : -1;
				}
				st.slots.push_back(s);
			}
			set_ix[st.id] = int(sets.size());
			sets.push_back(std::move(st));
		}
	}
	for (Set &st : sets) {
		for (Card &k : st.cards) {
			// Game.market_value's per-card cache (prepare() clears it).
			const Variant md = get(k.dict, S("_mvDay"));
			if (md.get_type() == Variant::NIL) {
				k.mv_day = INT64_MIN;
			}
		}
	}
	// Scalars
	money = num(state[S("money")]);
	day = state[S("day")];
	dayn = num(day);
	firstDay = get(state, S("firstDay"));
	lastTick = num(state[S("lastTick")]);
	closedMs = num(get(state, S("closedMs")));
	customerTimer = num(state[S("customerTimer")]);
	stats.load(state[S("stats")]);
	upgrades = state[S("upgrades")];
	rules = state[S("rules")];
	unlocked = state[S("unlocked")];
	up_storage = num(get(upgrades, S("storage")));
	up_showcase = num(get(upgrades, S("showcase")));
	up_marketing = num(get(upgrades, S("marketing")));
	up_reputation = num(get(upgrades, S("reputation")));
	up_fame = num(get(upgrades, S("fame")));
	up_slabCase = num(get(upgrades, S("slabCase")));
	up_slabLights = num(get(upgrades, S("slabLights")));
	r_stockTarget = num(rules[S("stockTarget")]);
	r_cashReserve = num(rules[S("cashReserve")]);
	r_bulkBelow = num(rules[S("bulkBelow")]);
	r_keepCopies = num(rules[S("keepCopies")]);
	r_priceLevel = num(get(rules, S("priceLevel")));
	r_buySet = get(rules, S("buySet"));
	r_openSet = get(rules, S("openSet"));
	stock_cap = -1;
	has_binderVer = state.has(S("_binderVer"));
	binderVer = num(get(state, S("_binderVer")));
	has_ownVer = state.has(S("_ownVer"));
	ownVer = num(get(state, S("_ownVer")));
	// Ledger
	ledger.clear();
	const Array L = state[S("ledger")];
	for (int64_t i = 0; i < L.size(); i++) {
		const Dictionary e = L[i];
		LedgerDay ld;
		ld.dict = e;
		ld.day = e[S("day")];
		ld.in.load(e[S("in")]);
		ld.out.load(e[S("out")]);
		ledger.push_back(ld);
	}
	ledger_dirty = false;
	stock.load(state[S("stock")]);
	goods.load(state[S("goods")]);
	wgoods.load(Dictionary(state[S("properties")])[S("goods")]);
	// Binder, seen, supply, bonus
	const Dictionary binder = state[S("binder")];
	const Dictionary seen = state[S("seen")];
	const Dictionary market = state[S("market")];
	const Variant bonus_v = get(state, S("_bonus"));
	const Dictionary bonus = bonus_v.get_type() == Variant::DICTIONARY ? Dictionary(bonus_v) : Dictionary();
	for (Set &st : sets) {
		const size_t n = st.cards.size();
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
		const Variant mv = get(market, st.gid);
		Supply &m = st.sup;
		m.present = mv.get_type() == Variant::DICTIONARY;
		if (m.present) {
			const Dictionary md = mv;
			m.dict = md;
			m.run = num(md[S("run")]);
			m.printed = num(md[S("printed")]);
			m.left = num(md[S("left")]);
			m.held = num(md[S("held")]);
			m.reprints = num(md[S("reprints")]);
			m.age = num(md[S("age")]);
			m.out = truthy(md[S("out")]);
			m.hist.clear();
			const Array h = md[S("hist")];
			for (int64_t i = 0; i < h.size(); i++) {
				m.hist.push_back(num(h[i]));
			}
		}
		st.bonus_set = bonus.has(st.gid);
		st.bonus = num(get(bonus, st.gid));
	}
	// Showcase
	showcase.clear();
	const Array sc = state[S("showcase")];
	for (int64_t i = 0; i < sc.size(); i++) {
		const Dictionary it = sc[i];
		Item x;
		x.dict = it;
		x.p = num(it[S("p")]);
		auto f = set_ix.find(u8(String(it[S("s")])));
		if (f != set_ix.end()) {
			x.s = f->second;
			auto c = sets[x.s].by_id.find(u8(String(it[S("c")])));
			x.c = c != sets[x.s].by_id.end() ? c->second : -1;
		}
		showcase.push_back(x);
	}
	showcase_dirty = false;
	// Routines
	routines.clear();
	routine_ix.clear();
	const Array rs = state[S("routines")];
	for (int64_t i = 0; i < rs.size(); i++) {
		const Dictionary rd = rs[i];
		Routine r;
		r.dict = rd;
		r.id = num(rd[S("id")]);
		const Array sts = rd[S("steps")];
		for (int64_t k = 0; k < sts.size(); k++) {
			Step st;
			st.dict = sts[k];
			st.doo = st.dict[S("do")];
			st.what = ACTION_INDEX(st.doo);
			st.set = st.dict.get(S("set"), SV("@same"));
			st.rep = int(num(st.dict.get(S("rep"), 1)));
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
	const Array sf = state[S("staff")];
	for (int64_t i = 0; i < sf.size(); i++) {
		Emp e;
		e.dict = sf[i];
		const Dictionary &d = e.dict;
		const Dictionary sk = d[S("skills")];
		for (int k = 0; k < 3; k++) {
			e.skills[k] = sk[SV(SKILL_NAMES[k])];
			e.lvl[k] = int(num(e.skills[k][S("lvl")]));
			e.xp[k] = num(e.skills[k][S("xp")]);
		}
		e.progress = num(d[S("progress")]);
		e.status = d.get(S("status"), "");
		e.hiredDay = get(d, S("hiredDay"));
		e.routine = get(d, S("routine"));
		e.training = get(d, S("training")).get_type() != Variant::NIL;
		e.has_pc = d.has(S("_pc"));
		e.pc = int(num(get(d, S("_pc"))));
		e.has_rep = d.has(S("_rep"));
		e.rep = int(num(get(d, S("_rep"))));
		e.has_acted = d.has(S("_acted"));
		e.acted = truthy(get(d, S("_acted")));
		e.has_why = d.has(S("_why"));
		e.why = d.get(S("_why"), "");
		e.has_cap = d.has(S("_cap"));
		e.cap = num(get(d, S("_cap")));
		e.has_cur = d.has(S("_cur"));
		e.cur = get(d, S("_cur"));
		e.has_sid = d.has(S("_sid"));
		e.sid = get(d, S("_sid"));
		e.has_nap = d.has(S("_nap"));
		e.nap = num(get(d, S("_nap")));
		e.has_napLeft = d.has(S("_napLeft"));
		e.napLeft = num(get(d, S("_napLeft")));
		e.has_job = d.has(S("_job"));
		e.job = int(num(get(d, S("_job"))));
		e.lunpaid = truthy(get(d, S("_lunpaid")));
		load_hand(*this, get(d, S("_hand")), e.hand_k, e.hand, e.has_hand);
		load_hand(*this, get(d, S("_out")), e.out_k, e.out, e.has_out);
		staff.push_back(e);
	}
	// Binder journal (_bj)
	const Variant jv = get(state, S("_bj"));
	if (jv.get_type() == Variant::DICTIONARY) {
		const Dictionary j = jv;
		bj.on = true;
		bj.from = num(j[S("from")]);
		bj.to = num(j[S("to")]);
		bj.adds.clear();
		const Array adds = j[S("adds")];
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
	achT = num(get(state, S("_achT")));
	lines.clear();
	looks_events = Array();
	sales = Array();
	check_achievements = false;
	loaded = true;
}

// ---------- Store ----------

void World::store() {
	Dictionary &st = S;
	st[S("money")] = money;
	st[S("day")] = day;
	st[S("firstDay")] = firstDay;
	st[S("lastTick")] = int64_t(lastTick);
	st[S("closedMs")] = int64_t(closedMs);
	st[S("customerTimer")] = customerTimer;
	stats.store(st[S("stats")]);
	if (has_binderVer) {
		st[S("_binderVer")] = int64_t(binderVer);
	}
	if (has_ownVer) {
		st[S("_ownVer")] = int64_t(ownVer);
	}
	st[S("_achT")] = achT;
	// Ledger: same dictionaries for the days that stay.
	Array L = st[S("ledger")];
	L.clear();
	for (LedgerDay &ld : ledger) {
		if (ld.dict.is_empty()) {
			ld.dict = Dictionary();
			ld.dict[S("day")] = ld.day;
			ld.dict[S("in")] = Dictionary();
			ld.dict[S("out")] = Dictionary();
		}
		if (ld.in.dirty) {
			ld.in.store(ld.dict[S("in")]);
		}
		if (ld.out.dirty) {
			ld.out.store(ld.dict[S("out")]);
		}
		L.append(ld.dict);
	}
	stock.store(st[S("stock")]);
	goods.store(st[S("goods")]);
	wgoods.store(Dictionary(st[S("properties")])[S("goods")]);
	Dictionary binder = st[S("binder")];
	Dictionary seen = st[S("seen")];
	Dictionary market = st[S("market")];
	Variant bonus_v = get(st, S("_bonus"));
	if (bonus_v.get_type() != Variant::DICTIONARY) {
		bonus_v = Dictionary();
		st[S("_bonus")] = bonus_v;
	}
	Dictionary bonus = bonus_v;
	// Set keys of binder/seen keep their order: rebuild only the inner dicts.
	for (Set &s : sets) {
		if (s.has_binder) {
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
		}
		if (s.has_seen) {
			Variant sv = get(seen, s.gid);
			if (sv.get_type() != Variant::DICTIONARY) {
				sv = Dictionary();
				seen[s.gid] = sv;
			}
			Dictionary d = sv;
			if (d.size() != int64_t(s.sorder.size())) {
				d.clear();
				for (int c : s.sorder) {
					d[s.cards[c].gid] = true;
				}
			}
		}
		Supply &m = s.sup;
		if (m.present) {
			Dictionary md = m.dict;
			md[S("run")] = m.run;
			md[S("printed")] = m.printed;
			md[S("left")] = m.left;
			md[S("held")] = m.held;
			md[S("reprints")] = m.reprints;
			md[S("age")] = m.age;
			md[S("out")] = m.out;
			Array h;
			for (double x : m.hist) {
				h.append(x);
			}
			md[S("hist")] = h;
		}
		if (s.bonus_set) {
			bonus[s.gid] = s.bonus;
		}
	}
	// Showcase
	Array sc = st[S("showcase")];
	sc.clear();
	for (Item &it : showcase) {
		if (it.dict.is_empty()) {
			it.dict = Dictionary();
			it.dict[S("s")] = sets[it.s].gid;
			it.dict[S("c")] = sets[it.s].cards[it.c].gid;
			it.dict[S("p")] = it.p;
		}
		sc.append(it.dict);
	}
	// Staff
	for (Emp &e : staff) {
		Dictionary d = e.dict;
		for (int k = 0; k < 3; k++) {
			e.skills[k][S("lvl")] = e.lvl[k];
			e.skills[k][S("xp")] = e.xp[k];
		}
		d[S("progress")] = e.progress;
		d[S("status")] = e.status;
		d[S("hiredDay")] = e.hiredDay;
		d[S("routine")] = e.routine;
#define RT(flag, key, val) \
	if (flag) {            \
		d[S(key)] = val;   \
	} else {               \
		d.erase(S(key));   \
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
		j[S("from")] = int64_t(bj.from);
		j[S("to")] = int64_t(bj.to);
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
		j[S("adds")] = adds;
		st[S("_bj")] = j;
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
	const Array ws = Dictionary(S[S("properties")])[S("warehouses")];
	double n = 0;
	for (int64_t i = 0; i < ws.size(); i++) {
		n += double(int64_t(num(Dictionary(ws[i])[S("level")])));
	}
	return 100000.0 * n;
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
	// flags: 4 INFO on, 8 DEBUG on, 32 WARN on (native/src/routines.h)
	if (level == 0) {
		return flags & 8;
	}
	if (level == 1) {
		return flags & 4;
	}
	return flags & 32;
}

void World::logic(int level, const char *cat, const String &text, const String &key) {
	if (!log_on(level)) {
		return;
	}
	LogLine l;
	l.level = level;
	l.cat = cat;
	l.key = key;
	l.text = text;
	l.kind = 0;
	lines.push_back(l);
}

void World::game_log(const char *kind, const String &text) {
	LogLine l;
	l.level = 1;
	l.cat = kind;
	l.key = kind;
	l.text = text;
	l.kind = 1;
	lines.push_back(l);
	// state.log entry now (push_front, LOG_SIZE 40)
	Array log = S[S("log")];
	Dictionary e;
	e[S("t")] = int64_t(lastTick);
	e[S("kind")] = kind;
	e[S("text")] = text;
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
	lines.push_back(l);
	Dictionary n;
	n[S("id")] = S[S("nextId")];
	n[S("day")] = day;
	n[S("kind")] = kind;
	n[S("text")] = text;
	S[S("nextId")] = num(S[S("nextId")]) + 1;
	if (!detail.is_empty()) {
		n[S("detail")] = detail;
	}
	Array inbox = S[S("inbox")];
	inbox.push_front(n);
	if (inbox.size() > 60) {
		inbox.resize(60);
	}
}

} // namespace ics_world
