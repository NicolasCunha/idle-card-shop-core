#ifndef ICS_ROUTINES_H
#define ICS_ROUTINES_H

#include <godot_cpp/core/object.hpp>
#include <godot_cpp/variant/dictionary.hpp>

// Staff routines (scripts/core/routines.gd Routines.tick and run_step), in
// C++ (desktop 3.10.0). Same steps, same order, same results; the rare paths
// (level-ups, the logic log, cache rebuilds, slab steps) call the GDScript
// rules through the scripts handed to setup().
namespace ics_rt {

using namespace godot;

enum Flags {
	PAUSE = 1, // Game.pause_releases (offline catch-up)
	NAPS = 2, // Routines.naps
	LOG_INFO = 4, // LogicLog.on(INFO)
	LOG_DEBUG = 8, // LogicLog.on(DEBUG)
	PROF = 16, // Game.prof != null
	LOG_WARN = 32, // LogicLog.on(WARN)
};

void setup(const Dictionary &env);
void tick(Dictionary state, const Dictionary &sets, Dictionary emp, const Dictionary &r, double dt, int64_t flags, const Variant &rng);
void tick_employee(Dictionary state, const Dictionary &sets, Dictionary emp, double dt, int64_t flags, const Variant &rng);

} // namespace ics_rt

#endif
