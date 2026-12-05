#ifndef ICS_SIM_H
#define ICS_SIM_H

#include <godot_cpp/core/object.hpp>
#include <godot_cpp/variant/array.hpp>
#include <godot_cpp/variant/dictionary.hpp>
#include <godot_cpp/variant/string_name.hpp>
#include <godot_cpp/variant/variant.hpp>

// Helpers shared by the native rules (desktop 3.10.0).
namespace ics_sim {

using namespace godot;

// Interned keys and texts, cached by the literal's address: building a
// String from a C string on every lookup was a tenth of the native time.
// Lookups with a StringName find the String keys of GDScript dictionaries.
const StringName &S(const char *k);
const String &SV(const char *t);

double num(const Variant &v); // JS.num
bool truthy(const Variant &v); // JS.truthy

} // namespace ics_sim

#endif
