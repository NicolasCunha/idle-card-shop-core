#ifndef ICS_SIM_H
#define ICS_SIM_H

#include <godot_cpp/core/object.hpp>
#include <godot_cpp/variant/array.hpp>
#include <godot_cpp/variant/dictionary.hpp>
#include <godot_cpp/variant/string_name.hpp>
#include <godot_cpp/variant/variant.hpp>

// Helpers shared by the native rules (desktop 3.10.0). They act on the same
// state Dictionary as the GDScript rules and keep each value's type (an int
// stays an int, a float a float), so saves come out byte for byte the same.
namespace ics_sim {

using namespace godot;

// Interned keys and texts, cached by the literal's address: building a
// String from a C string on every lookup was a tenth of the native time.
// Lookups with a StringName find the String keys of GDScript dictionaries.
const StringName &S(const char *k);
const String &SV(const char *t);

double num(const Variant &v); // JS.num
bool truthy(const Variant &v); // JS.truthy
Variant add(const Variant &v, double d); // v + d, keeping v's type (null counts as int 0)
void add_to(Dictionary d, const Variant &key, double v);
void bump(Dictionary state, const StringName &key); // state[key] = int(state.get(key, 0)) + 1
void book(Dictionary state, const String &side, const String &cat, double v); // Game._book
void earn(Dictionary state, double v, const String &cat); // Game._earn
void spend(Dictionary state, double v, const String &cat); // Game._spend
void journal_adds(Dictionary state, const String &sid, const Array &ids); // Game._journal_adds
int64_t take_from_binder(Dictionary state, const String &sid, const String &cid, double n); // Game._take_from_binder

} // namespace ics_sim

#endif
