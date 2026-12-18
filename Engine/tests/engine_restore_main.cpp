// The engine's restore of the session, through the bridge alone as the Swift app has it (no Qt headers), in three
// runs of this program over one config dir, which run_engine_restore.py makes in turn:
//   open:    opens a profile connected to the fake game, then ends the process with no mudlet_bridge::stop(), as iOS
//            kills a suspended app
//   restore: a new engine brings the profile back by itself, reconnected, then stops in order
//   none:    after that orderly stop, a new engine brings nothing back
// Each says "engine restore test (<mode>) passed" when every check passed.

#include "MudletBridge.h"

#include <algorithm>
#include <chrono>
#include <condition_variable>
#include <cstdio>
#include <cstdlib>
#include <filesystem>
#include <mutex>
#include <string>
#include <vector>

namespace {

namespace mb = mudlet_bridge;

const std::string profileName = "Restore";
// IEngineHost::ProfileState
constexpr int32_t restoring = 3;

class Events
{
public:
    static void sink(void* context, const mb::Event* event) { static_cast<Events*>(context)->take(*event); }

    // The states of the profileOpened events for the profile, waiting up to timeout for the first
    std::vector<int32_t> waitForOpened(std::chrono::seconds timeout)
    {
        std::unique_lock lock(mMutex);
        mChanged.wait_for(lock, timeout, [&] { return !mOpenedStates.empty(); });
        return mOpenedStates;
    }

    bool waitForStatus(const std::string& keyValue, std::chrono::seconds timeout)
    {
        std::unique_lock lock(mMutex);
        return mChanged.wait_for(lock, timeout, [&] { return has(mStatuses, keyValue); });
    }

    bool waitForLine(const std::string& text, std::chrono::seconds timeout)
    {
        std::unique_lock lock(mMutex);
        return mChanged.wait_for(lock, timeout, [&] { return has(mLines, text); });
    }

    std::string restoreStatuses()
    {
        const std::lock_guard lock(mMutex);
        std::string all;
        for (const auto& value : mRestoreStatuses) {
            all += (all.empty() ? "" : ", ") + value;
        }
        return all.empty() ? "none" : all;
    }

private:
    static bool has(const std::vector<std::string>& list, const std::string& value)
    {
        return std::find(list.cbegin(), list.cend(), value) != list.cend();
    }

    void take(const mb::Event& event)
    {
        const std::lock_guard lock(mMutex);
        if (event.kind == mb::Event::Kind::engineStatus && event.key == "restore") {
            mRestoreStatuses.push_back(event.text);
        } else if (event.profile != profileName) {
            return;
        } else if (event.kind == mb::Event::Kind::profileOpened) {
            mOpenedStates.push_back(event.state);
        } else if (event.kind == mb::Event::Kind::status) {
            mStatuses.push_back(event.key + "=" + event.text);
        } else if (event.kind == mb::Event::Kind::line || event.kind == mb::Event::Kind::tail) {
            mLines.push_back(event.text);
        }
        mChanged.notify_all();
    }

    std::mutex mMutex;
    std::condition_variable mChanged;
    std::vector<int32_t> mOpenedStates;
    std::vector<std::string> mStatuses;
    std::vector<std::string> mLines;
    std::vector<std::string> mRestoreStatuses;
};

int failures = 0;

void report(const std::string& line)
{
    std::printf("%s\n", line.c_str());
    std::fflush(stdout);
}

bool check(bool ok, const std::string& what)
{
    report((ok ? "ok: " : "FAILED: ") + what);
    failures += ok ? 0 : 1;
    return ok;
}

int finish(const std::string& mode)
{
    report("engine restore test (" + mode + ") " + (failures ? "FAILED" : "passed"));
    return failures ? 1 : 0;
}

} // namespace

// usage: engine_restore open|restore|none <host> <port> <config-dir>
int main(int argc, char* argv[])
{
    const std::string mode = argc == 5 ? argv[1] : "";
    if (mode != "open" && mode != "restore" && mode != "none") {
        std::fprintf(stderr, "usage: %s open|restore|none <host> <port> <config-dir>\n", argv[0]);
        return 2;
    }
    const std::string host = argv[2];
    const int port = std::atoi(argv[3]);
    const std::string configDir = argv[4];
    const std::filesystem::path sessionFile = std::filesystem::path(configDir) / "engine-session.json";

    Events events;
    mb::Engine* engine = mb::start(configDir, &Events::sink, nullptr, &events);

    if (mode == "open") {
        mb::Profile profile;
        profile.name = profileName;
        profile.host = host;
        profile.port = port;
        const std::string saved = mb::saveProfile(engine, profile);
        check(saved.empty(), "saveProfile: " + (saved.empty() ? "saved" : saved));
        const std::string opened = mb::openProfile(engine, profileName, {}, {}, true, false);
        check(opened.empty(), "openProfile: " + (opened.empty() ? "opened" : opened));
        check(events.waitForStatus("connection=connected", std::chrono::seconds(60)), "the profile connected");
        check(std::filesystem::exists(sessionFile), "the engine keeps " + sessionFile.string());
        const int status = finish(mode);
        // No stop() and no destructors: the process ends as a kill ends it
        std::_Exit(status);
    }

    // A restore begins from the event loop once the engine has started, so it may already have begun
    const bool pending = mb::restorePending(engine);
    if (mode == "restore") {
        const std::vector<int32_t> states = events.waitForOpened(std::chrono::seconds(30));
        check(pending || !states.empty(),
              std::string("restorePending() was true, or a restore had begun; it was ") + (pending ? "true" : "false"));
        check(!states.empty() && states.front() == restoring,
              "profileOpened arrived with state restoring (" + std::to_string(restoring) + ")");
        check(events.waitForStatus("connection=connected", std::chrono::seconds(60)), "the profile reconnected");
        const std::string sent = mb::send(engine, profileName, "echo restored");
        check(sent.empty(), "send: " + (sent.empty() ? "sent" : sent));
        check(events.waitForLine("You said: restored", std::chrono::seconds(30)),
              "the game answered the restored profile");
    } else {
        check(!pending, "restorePending() is false");
        const std::vector<int32_t> states = events.waitForOpened(std::chrono::seconds(10));
        check(states.empty(), "no profileOpened arrived in 10 s");
    }
    report("restore statuses: " + events.restoreStatuses());
    mb::stop(engine);
    check(!std::filesystem::exists(sessionFile), "the orderly stop removed " + sessionFile.string());
    return finish(mode);
}
