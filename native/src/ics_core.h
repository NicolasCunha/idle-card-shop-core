#ifndef ICS_CORE_H
#define ICS_CORE_H

#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/variant/array.hpp>
#include <godot_cpp/variant/dictionary.hpp>
#include <godot_cpp/variant/packed_byte_array.hpp>
#include <godot_cpp/variant/packed_float64_array.hpp>

namespace godot {

// Hot loops of the simulation (desktop 3.10.0). Each function does exactly
// what its GDScript twin in scripts/core/game.gd does, in the same order and
// with the same random draws, so results match with or without this library.
class IcsCore : public RefCounted {
	GDCLASS(IcsCore, RefCounted)

protected:
	static void _bind_methods();

public:
	static double weight_total(const PackedFloat64Array &base, const PackedFloat64Array &price, const PackedByteArray &seen, double budget);
	static int64_t weight_pick(const PackedFloat64Array &base, const PackedFloat64Array &price, const PackedByteArray &seen, double budget, double r);
	static void market_seed(const String &seed);
	static double market_multiplier(const String &set_id, const String &card_id, const Variant &reprint_of, int64_t day);
	static int64_t hash53(const String &s);
	static double goods_space(const Dictionary &goods, int64_t box_space);
	static Array roll_booster(const Array &plan, const Dictionary &by_rarity, const Dictionary &rarities, Object *rng);
	static Dictionary proto_run(const Dictionary &state, const Dictionary &sets, int64_t seconds);
	static void routine_setup(const Dictionary &env);
	static void routine_tick(const Dictionary &state, const Dictionary &sets, const Dictionary &emp, const Dictionary &r, double dt, int64_t flags, const Variant &rng);
	static void tick_employee(const Dictionary &state, const Dictionary &sets, const Dictionary &emp, double dt, int64_t flags, const Variant &rng);
	static void world_setup(const Dictionary &env);
	static Dictionary world_tick(const Dictionary &state, const Dictionary &sets, double dt, int64_t now, int64_t flags, Object *rng);
	static Dictionary world_catch_up(const Dictionary &state, const Dictionary &sets, int64_t from_ms, int64_t total, int64_t done, int64_t until_usec, int64_t step, int64_t flags, Object *rng);
	static Variant open_booster(const Dictionary &state, const Dictionary &cset, const Array &plan, Object *rng);
};

} // namespace godot

#endif
