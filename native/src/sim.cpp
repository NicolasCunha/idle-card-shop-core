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

} // namespace ics_sim
