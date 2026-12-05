#ifndef ICS_CORE_H
#define ICS_CORE_H

#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/variant/dictionary.hpp>

namespace godot {

// The simulation (desktop 3.10.0, docs/sdd/native-core.md): Game.tick and the
// offline catch-up run here on C++ data (world*.cpp), loaded from the state
// Dictionary and written back into it. Also the market's daily card prices.
class IcsCore : public RefCounted {
	GDCLASS(IcsCore, RefCounted)

protected:
	static void _bind_methods();

public:
	static void market_seed(const String &seed);
	static double market_multiplier(const String &set_id, const String &card_id, const Variant &reprint_of, int64_t day);
	static int64_t hash53(const String &s);
	static void world_setup(const Dictionary &env);
	static Dictionary world_tick(const Dictionary &state, const Dictionary &sets, double dt, int64_t now, int64_t flags, Object *rng);
	static Dictionary world_catch_up(const Dictionary &state, const Dictionary &sets, int64_t from_ms, int64_t total, int64_t done, int64_t until_usec, int64_t step, int64_t flags, Object *rng);
	static Dictionary world_step(const Dictionary &state, const Dictionary &sets, int64_t emp, const Dictionary &step, bool end, int64_t flags, Object *rng);
	static Dictionary world_do(const Dictionary &state, const Dictionary &sets, const String &what, int64_t flags, Object *rng);
};

} // namespace godot

#endif
