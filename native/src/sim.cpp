#include "sim.h"

#include <cmath>
#include <unordered_map>

namespace ics_sim {

static const int64_t LEDGER_DAYS = 72;

const StringName &S(const char *k) {
	static std::unordered_map<const char *, StringName *> *m = new std::unordered_map<const char *, StringName *>();
	auto it = m->find(k);
	if (it != m->end()) {
		return *it->second;
	}
	StringName *v = new StringName(k);
	(*m)[k] = v;
	return *v;
}

const String &SV(const char *t) {
	static std::unordered_map<const char *, String *> *m = new std::unordered_map<const char *, String *>();
	auto it = m->find(t);
	if (it != m->end()) {
		return *it->second;
	}
	String *v = new String(t);
	(*m)[t] = v;
	return *v;
}

double num(const Variant &v) {
	switch (v.get_type()) {
		case Variant::INT:
			return double(int64_t(v));
		case Variant::FLOAT: {
			double d = v;
			return std::isnan(d) ? 0.0 : d;
		}
		case Variant::BOOL:
			return bool(v) ? 1.0 : 0.0;
		default:
			return 0.0;
	}
}

bool truthy(const Variant &v) {
	switch (v.get_type()) {
		case Variant::NIL:
			return false;
		case Variant::BOOL:
			return bool(v);
		case Variant::INT:
			return int64_t(v) != 0;
		case Variant::FLOAT: {
			double d = v;
			return d != 0.0 && !std::isnan(d);
		}
		default:
			return v.booleanize();
	}
}

Variant add(const Variant &v, double d) {
	if (v.get_type() == Variant::FLOAT) {
		return double(v) + d;
	}
	int64_t i = v.get_type() == Variant::INT ? int64_t(v) : 0;
	if (d == std::floor(d)) {
		return i + int64_t(d);
	}
	return double(i) + d;
}

void add_to(Dictionary d, const Variant &key, double v) {
	d[key] = add(d.get(key, Variant()), v);
}

void bump(Dictionary state, const StringName &key) {
	state[key] = int64_t(state.get(key, 0)) + 1;
}

void book(Dictionary state, const String &side, const String &cat, double v) {
	if (v == 0.0) {
		return;
	}
	Array L = state[S("ledger")];
	Variant day = state[S("day")];
	Dictionary e;
	bool fresh = L.is_empty();
	if (!fresh) {
		e = L[L.size() - 1];
		fresh = e[S("day")] != day;
	}
	if (fresh) {
		e = Dictionary();
		e[S("day")] = day;
		e[S("in")] = Dictionary();
		e[S("out")] = Dictionary();
		L.append(e);
		if (L.size() > LEDGER_DAYS) {
			state[S("ledger")] = L.slice(L.size() - LEDGER_DAYS);
		}
	}
	Dictionary s = e[side];
	// JS.num(e[side].get(cat)) + v: always a float.
	s[cat] = num(s.get(cat, Variant())) + v;
}

void earn(Dictionary state, double v, const String &cat) {
	state[S("money")] = num(state[S("money")]) + v;
	Dictionary stats = state[S("stats")];
	stats[S("earned")] = num(stats[S("earned")]) + v;
	book(state, "in", cat, v);
}

void spend(Dictionary state, double v, const String &cat) {
	state[S("money")] = num(state[S("money")]) - v;
	Dictionary stats = state[S("stats")];
	stats[S("spent")] = num(stats[S("spent")]) + v;
	book(state, "out", cat, v);
}

int64_t take_from_binder(Dictionary state, const String &sid, const String &cid, double n) {
	Dictionary binders = state[S("binder")];
	Variant bv = binders.get(sid, Variant());
	if (bv.get_type() != Variant::DICTIONARY) {
		return 0;
	}
	Dictionary binder = bv;
	double have = num(binder.get(cid, Variant()));
	int64_t k = int64_t(std::fmax(0.0, std::fmin(have, std::floor(n))));
	if (!k) {
		return 0;
	}
	double left = have - double(k);
	binder[cid] = left;
	if (left == 0.0) {
		binder.erase(cid);
		bump(state, "_ownVer");
	}
	return k;
}

static const int64_t BINDER_JOURNAL = 512;

void journal_adds(Dictionary state, const String &sid, const Array &ids) {
	const int64_t v0 = int64_t(state.get(S("_binderVer"), 0));
	state[S("_binderVer")] = v0 + 1;
	Variant jv = state.get(S("_bj"), Variant());
	Dictionary j;
	bool fresh = jv.get_type() != Variant::DICTIONARY;
	if (!fresh) {
		j = jv;
		fresh = int64_t(j[S("to")]) != v0 || Array(j[S("adds")]).size() >= BINDER_JOURNAL;
	}
	if (fresh) {
		j = Dictionary();
		j[S("from")] = v0;
		j[S("to")] = v0;
		j[S("adds")] = Array();
		state[S("_bj")] = j;
	}
	Array adds = j[S("adds")];
	Array e;
	e.append(sid);
	e.append(ids);
	adds.append(e);
	j[S("to")] = v0 + 1;
}

} // namespace ics_sim
