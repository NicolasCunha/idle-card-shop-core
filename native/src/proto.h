#ifndef ICS_PROTO_H
#define ICS_PROTO_H
#include <godot_cpp/variant/dictionary.hpp>
namespace ics_proto {
godot::Dictionary run(const godot::Dictionary &state, const godot::Dictionary &sets, int64_t seconds);
}
#endif
