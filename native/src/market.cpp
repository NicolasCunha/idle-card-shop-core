#include "market.h"

#include <cmath>
#include <mutex>
#include <unordered_map>

namespace ics_market {

static const int64_t EVENT_WINDOW = 40;
static const double EVENT_CHANCE = 0.22;
static const int64_t EVENT_LOOKBACK = 10;
static const double REPRINT_HYPE_FACTOR = 0.6;
static const double LOG_CAP = 1.1;

static std::string g_seed = "idlecardshop-market-v1";

struct Event {
	bool has = false;
	int64_t start = 0, rise = 0, plateau = 0, fall = 0, residual_decay = 0;
	double lm = 0, mag = 0, residual = 0;
};
static std::unordered_map<std::string, Event> g_events;
// The Market tab prices cards on a worker thread while the game ticks.
static std::recursive_mutex g_lock;

void set_seed(const godot::String &seed) {
	std::lock_guard<std::recursive_mutex> guard(g_lock);
	std::string next = seed.is_empty() ? std::string("idlecardshop-market-v1") : std::string(seed.utf8().get_data());
	if (next != g_seed) {
		g_seed = next;
		g_events.clear();
	}
}

// cyrb53 over UTF-16 code units (ASCII keys: one unit per byte; others go
// through Godot's UTF-16 conversion).
uint64_t hash53(const std::string &s) {
	uint32_t h1 = 0xdeadbeefu, h2 = 0x41c6ce57u;
	bool ascii = true;
	for (unsigned char c : s) {
		if (c >= 0x80) {
			ascii = false;
			break;
		}
	}
	auto mix = [&](uint32_t ch) {
		h1 = (h1 ^ ch) * 2654435761u;
		h2 = (h2 ^ ch) * 1597334677u;
	};
	if (ascii) {
		for (unsigned char c : s) {
			mix(c);
		}
	} else {
		godot::Char16String u = godot::String::utf8(s.c_str()).utf16();
		for (int64_t i = 0; i < u.length(); i++) {
			mix(uint32_t(uint16_t(u[i])));
		}
	}
	uint32_t a = (h1 ^ (h1 >> 16)) * 2246822507u ^ (h2 ^ (h2 >> 13)) * 3266489909u;
	uint32_t b = (h2 ^ (h2 >> 16)) * 2246822507u ^ (a ^ (a >> 13)) * 3266489909u;
	return 4294967296ull * (2097151ull & b) + a;
}

static inline double rnd(const std::string &body) {
	std::lock_guard<std::recursive_mutex> guard(g_lock);
	return double(hash53(g_seed + "|" + body)) / 9007199254740992.0;
}

static inline std::string num(int64_t v) {
	return std::to_string(v);
}

static inline double smooth(double t) {
	if (t <= 0.0) {
		return 0.0;
	}
	if (t >= 1.0) {
		return 1.0;
	}
	return t * t * (3.0 - 2.0 * t);
}

static inline int64_t js_round(double x) {
	return int64_t(std::floor(x + 0.5));
}

double rand_body(const std::string &body) {
	return rnd(body);
}

static double smooth_noise(const std::string &key, int64_t day, int64_t period, double amp) {
	double q = double(day) / double(period);
	int64_t i = int64_t(std::floor(q));
	double t = q - double(i);
	double a = rnd(key + "|" + num(period) + "|" + num(i)) * 2.0 - 1.0;
	double b = rnd(key + "|" + num(period) + "|" + num(i + 1)) * 2.0 - 1.0;
	return amp * (a + (b - a) * smooth(t));
}

static Event make_event(const std::string &key, int64_t w) {
	Event e;
	const std::string sw = "|" + num(w);
	if (rnd(key + "|ev" + sw) >= EVENT_CHANCE) {
		return e;
	}
	e.has = true;
	bool up = rnd(key + "|up" + sw) < 0.7;
	double r = rnd(key + "|mag" + sw);
	e.mag = up ? (0.15 + r * r * 0.85) : -(0.1 + r * 0.3);
	e.lm = std::log(1.0 + e.mag);
	e.rise = js_round(std::fmax(7.0, std::fabs(e.lm) * 45.0) + rnd(key + "|rise" + sw) * 10.0);
	e.plateau = int64_t(std::floor(rnd(key + "|plat" + sw) * 25.0));
	e.fall = js_round(std::fmax(10.0, std::fabs(e.lm) * 55.0) + rnd(key + "|fall" + sw) * 30.0);
	e.residual = rnd(key + "|res" + sw) * 0.5;
	e.residual_decay = 60 + int64_t(std::floor(rnd(key + "|rdec" + sw) * 120.0));
	e.start = w * EVENT_WINDOW + int64_t(std::floor(rnd(key + "|start" + sw) * double(EVENT_WINDOW)));
	return e;
}

static Event event_for_window(const std::string &key, int64_t w) {
	std::lock_guard<std::recursive_mutex> guard(g_lock);
	std::string k = key + "|" + num(w);
	auto it = g_events.find(k);
	if (it != g_events.end()) {
		return it->second;
	}
	if (g_events.size() > 400000) {
		g_events.clear();
	}
	return g_events.emplace(k, make_event(key, w)).first->second;
}

static double event_shape(const Event &ev, int64_t day) {
	int64_t x = day - ev.start;
	if (x < 0) {
		return 0.0;
	}
	if (x < ev.rise) {
		return smooth(double(x) / double(ev.rise));
	}
	int64_t after_plat = ev.rise + ev.plateau;
	if (x < after_plat) {
		return 1.0;
	}
	if (x < after_plat + ev.fall) {
		return 1.0 - (1.0 - ev.residual) * smooth(double(x - after_plat) / double(ev.fall));
	}
	return ev.residual * (1.0 - smooth(double(x - after_plat - ev.fall) / double(ev.residual_decay)));
}

double card_log_multiplier(const std::string &set_id, const std::string &card_id, const std::string &reprint_of, int64_t day) {
	const std::string own = set_id + ":" + card_id;
	double lm = smooth_noise(own, day, 9, 0.025) + smooth_noise(own, day, 23, 0.05);
	lm += smooth_noise("set:" + set_id, day, 35, 0.08);
	const bool reprint = !reprint_of.empty();
	const double hype = reprint ? REPRINT_HYPE_FACTOR : 1.0;
	const std::string group = reprint ? reprint_of : own;
	int64_t w0 = int64_t(std::floor(double(day) / double(EVENT_WINDOW)));
	for (int64_t w = w0 - EVENT_LOOKBACK; w < w0 + 1; w++) {
		const Event ev = event_for_window(group, w);
		if (ev.has) {
			lm += ev.lm * event_shape(ev, day) * hype;
		}
	}
	return LOG_CAP * std::tanh(lm / LOG_CAP);
}

double card_multiplier(const std::string &set_id, const std::string &card_id, const std::string &reprint_of, int64_t day) {
	return std::exp(card_log_multiplier(set_id, card_id, reprint_of, day));
}

} // namespace ics_market
