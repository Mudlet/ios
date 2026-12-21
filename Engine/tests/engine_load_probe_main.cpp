// Probe, not for merging: how long a call from the app's thread waits while the engine loads a new profile, which
// installs Mudlet's default packages. Opens the profile with openProfileLater() and times profiles() calls, each waiting
// for Qt's thread, until the open is answered.
#include "MudletBridge.h"

#include <algorithm>
#include <atomic>
#include <chrono>
#include <cstdlib>
#include <cstdio>
#include <string>
#include <vector>

namespace {
namespace mb = mudlet_bridge;
using Clock = std::chrono::steady_clock;

std::atomic<bool> answered{false};
std::atomic<int64_t> loadMs{-1};

void sink(void*, const mb::Event* event)
{
    if (event->kind == mb::Event::Kind::openAnswered) {
        std::printf("openAnswered id %lld refusal \"%s\"\n", static_cast<long long>(event->number), event->text.c_str());
        answered = true;
    } else if (event->kind == mb::Event::Kind::status && event->key == "profileLoadMs") {
        loadMs = std::atoll(event->text.c_str());
    } else if (event->kind == mb::Event::Kind::status && event->key == "profile") {
        std::printf("status profile: %s\n", event->text.c_str());
    }
    std::fflush(stdout);
}

void probe(mb::Engine* engine, const std::string& name, const std::string& host, int64_t id)
{
    mb::Profile profile;
    profile.name = name;
    profile.host = host;
    profile.port = 23;
    std::printf("saveProfile %s: \"%s\"\n", name.c_str(), mb::saveProfile(engine, profile).c_str());
    answered = false;
    loadMs = -1;
    const auto begun = Clock::now();
    mb::openProfileLater(engine, id, name, {}, {}, false, true);
    std::vector<double> waits;
    while (!answered) {
        const auto before = Clock::now();
        (void)mb::profiles(engine);
        waits.push_back(std::chrono::duration<double, std::milli>(Clock::now() - before).count());
    }
    const double total = std::chrono::duration<double, std::milli>(Clock::now() - begun).count();
    std::vector<double> sorted = waits;
    std::sort(sorted.begin(), sorted.end());
    const auto at = [&](double share) { return sorted.empty() ? 0 : sorted[size_t(share * double(sorted.size() - 1))]; };
    std::printf("%s: open answered after %.0f ms (profileLoadMs %lld); %zu calls during it, longest %.0f ms, "
                "p99 %.0f, p90 %.0f, median %.1f ms\n",
                name.c_str(), total, static_cast<long long>(loadMs.load()), waits.size(), sorted.empty() ? 0 : sorted.back(),
                at(0.99), at(0.9), at(0.5));
    std::printf("the 10 longest: ");
    for (size_t i = 0; i < std::min<size_t>(10, sorted.size()); ++i) {
        std::printf("%.0f ", sorted[sorted.size() - 1 - i]);
    }
    std::printf("ms\n");
    std::fflush(stdout);
}
} // namespace

// usage: engine_load_probe <config-dir>
int main(int argc, char* argv[])
{
    if (argc != 2) {
        return 2;
    }
    mb::Engine* engine = mb::start(argv[1], &sink, nullptr, nullptr);
    probe(engine, "Generic", "example.org", 1);
    probe(engine, "Achaea", "achaea.com", 2);
    mb::stop(engine, nullptr, nullptr);
    return 0;
}
