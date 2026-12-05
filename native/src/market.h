#ifndef ICS_MARKET_H
#define ICS_MARKET_H

#include <godot_cpp/variant/string.hpp>
#include <cstdint>
#include <string>

// Deterministic daily market: a line-by-line port of scripts/core/market.gd
// (itself ported from js/market.js; tests/ref/market_ref.json holds JS output).
namespace ics_market {

void set_seed(const godot::String &seed);
uint64_t hash53(const std::string &s);
double rand_body(const std::string &body);
double smooth_noise(const std::string &key, int64_t day, int64_t period, double amp); // Market.rand: the parts joined with "|"
double card_log_multiplier(const std::string &set_id, const std::string &card_id, const std::string &reprint_of, int64_t day);
double card_multiplier(const std::string &set_id, const std::string &card_id, const std::string &reprint_of, int64_t day);

} // namespace ics_market

#endif
