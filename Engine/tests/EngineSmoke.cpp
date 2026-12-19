#include "EngineSmoke.h"

// Only the bridge's own header, as the Swift app has: this file is built without Qt's headers, which shows the
// bridge's API needs none
#include "MudletBridge.h"

#include <algorithm>
#include <chrono>
#include <condition_variable>
#include <filesystem>
#include <fstream>
#include <functional>
#include <map>
#include <mutex>
#include <optional>
#include <sstream>
#include <thread>
#include <utility>
#include <vector>

namespace {

namespace mb = mudlet_bridge;

struct Line
{
    std::string text;
    std::vector<mb::ColorRun> runs;
    bool onCallersThread = false;
};

// What the engine tells, kept for the test's thread to wait on
class Events
{
public:
    explicit Events(std::thread::id caller)
    : mCaller(caller)
    {}

    static void sink(void* context, const mb::Event* event) { static_cast<Events*>(context)->take(*event); }

    // The first line, or the tail, of profile whose text starts with prefix, waiting up to timeout for it
    std::optional<Line> waitForLine(const std::string& profile, const std::string& prefix,
                                    std::chrono::seconds timeout)
    {
        return waitForMatch(profile, timeout, [&](const std::string& text) { return text.rfind(prefix, 0) == 0; });
    }

    // The same for a line that holds part anywhere
    std::optional<Line> waitForText(const std::string& profile, const std::string& part, std::chrono::seconds timeout)
    {
        return waitForMatch(profile, timeout, [&](const std::string& text) { return text.find(part) != std::string::npos; });
    }

    // Waits until count lines of profile hold part
    bool waitForLines(const std::string& profile, const std::string& part, long count, std::chrono::seconds timeout)
    {
        std::unique_lock lock(mMutex);
        return mChanged.wait_for(lock, timeout, [&] {
            const auto& lines = mProfiles[profile].lines;
            return std::count_if(lines.cbegin(), lines.cend(), [&](const Line& line) {
                return line.text.find(part) != std::string::npos;
            }) >= count;
        });
    }

    bool waitFor(mb::Event::Kind kind, std::chrono::seconds timeout)
    {
        std::unique_lock lock(mMutex);
        return mChanged.wait_for(lock, timeout, [&] {
            return std::find(mKinds.cbegin(), mKinds.cend(), kind) != mKinds.cend();
        });
    }

    // Waits until the event of kind has arrived count times in all
    bool waitFor(mb::Event::Kind kind, long count, std::chrono::seconds timeout)
    {
        std::unique_lock lock(mMutex);
        return mChanged.wait_for(lock, timeout, [&] { return std::count(mKinds.cbegin(), mKinds.cend(), kind) >= count; });
    }

    // The certificate the engine said it refused for profile, waiting up to timeout for one
    std::optional<mb::Certificate> waitForRefusedCertificate(const std::string& profile, std::chrono::seconds timeout)
    {
        std::unique_lock lock(mMutex);
        mChanged.wait_for(lock, timeout, [&] { return mProfiles[profile].refused.has_value(); });
        return mProfiles[profile].refused;
    }

    // Waits until profile's secure port has been offered count times in all
    bool waitForSecureOffers(const std::string& profile, long count, std::chrono::seconds timeout)
    {
        std::unique_lock lock(mMutex);
        return mChanged.wait_for(lock, timeout, [&] { return mProfiles[profile].secureOffers >= count; });
    }

    // Calls call on the engine's thread as profile reports the status keyValue, which the engine tells while in the
    // state it reports, for a call that must reach it in that state rather than at the test's next call
    void callOn(const std::string& profile, const std::string& keyValue, std::function<std::string()> call)
    {
        const std::lock_guard lock(mMutex);
        mCallOn = {profile, keyValue, std::move(call)};
    }

    // What that call returned, waiting up to timeout for it to be made
    std::optional<std::string> waitForCalled(std::chrono::seconds timeout)
    {
        std::unique_lock lock(mMutex);
        mChanged.wait_for(lock, timeout, [&] { return mCalled.has_value(); });
        return mCalled;
    }

    bool hasStatus(const std::string& profile, const std::string& keyValue)
    {
        const std::lock_guard lock(mMutex);
        const auto& statuses = mProfiles[profile].statuses;
        return std::find(statuses.cbegin(), statuses.cend(), keyValue) != statuses.cend();
    }

    // The values of profile's statuses of key, waiting up to timeout for count of them; an engine status's profile is ""
    std::vector<std::string> waitForStatuses(const std::string& profile, const std::string& key, size_t count,
                                             std::chrono::seconds timeout)
    {
        std::unique_lock lock(mMutex);
        std::vector<std::string> values;
        mChanged.wait_for(lock, timeout, [&] {
            values.clear();
            for (const auto& status : mProfiles[profile].statuses) {
                if (status.rfind(key + "=", 0) == 0) {
                    values.push_back(status.substr(key.size() + 1));
                }
            }
            return values.size() >= count;
        });
        return values;
    }

    std::string shown(const std::string& profile)
    {
        const std::lock_guard lock(mMutex);
        const auto& shown = mProfiles[profile];
        std::string all;
        for (const auto& line : shown.lines) {
            all += line.text + " | ";
        }
        return all + "(tail) " + (shown.tail ? shown.tail->text : std::string());
    }

private:
    std::optional<Line> waitForMatch(const std::string& profile, std::chrono::seconds timeout,
                                     const std::function<bool(const std::string&)>& matches)
    {
        std::unique_lock lock(mMutex);
        std::optional<Line> found;
        mChanged.wait_for(lock, timeout, [&] {
            const auto& shown = mProfiles[profile];
            for (const auto& line : shown.lines) {
                if (matches(line.text)) {
                    found = line;
                    return true;
                }
            }
            if (shown.tail && matches(shown.tail->text)) {
                found = shown.tail;
                return true;
            }
            return false;
        });
        return found;
    }

    struct Shown
    {
        std::vector<Line> lines;
        std::optional<Line> tail;
        std::vector<std::string> statuses;
        std::optional<mb::Certificate> refused;
        long secureOffers = 0;
    };

    void take(const mb::Event& event)
    {
        std::unique_lock lock(mMutex);
        mKinds.push_back(event.kind);
        const bool callers = std::this_thread::get_id() == mCaller;
        auto& shown = mProfiles[event.profile];
        if (event.kind == mb::Event::Kind::line) {
            shown.lines.push_back({event.text, event.runs, callers});
        } else if (event.kind == mb::Event::Kind::tail) {
            shown.tail = Line{event.text, event.runs, callers};
        } else if (event.kind == mb::Event::Kind::status || event.kind == mb::Event::Kind::engineStatus) {
            shown.statuses.push_back(event.key + "=" + event.text);
        } else if (event.kind == mb::Event::Kind::certificateRefused && event.flag) {
            shown.refused = event.certificate;
        } else if (event.kind == mb::Event::Kind::secureOffer && event.flag) {
            ++shown.secureOffers;
        }
        mChanged.notify_all();
        if (mCallOn && event.kind == mb::Event::Kind::status && event.profile == mCallOn->profile
            && event.key + "=" + event.text == mCallOn->keyValue) {
            const auto call = std::exchange(mCallOn, std::nullopt)->call;
            // Unlocked, as the call's own events come back here
            lock.unlock();
            std::string called = call();
            lock.lock();
            mCalled = std::move(called);
            mChanged.notify_all();
        }
    }

    struct CallOn
    {
        std::string profile;
        std::string keyValue;
        std::function<std::string()> call;
    };

    std::thread::id mCaller;
    std::mutex mMutex;
    std::condition_variable mChanged;
    std::vector<mb::Event::Kind> mKinds;
    std::map<std::string, Shown> mProfiles;
    std::optional<CallOn> mCallOn;
    std::optional<std::string> mCalled;
};

} // namespace

int runEngineSmoke(const std::string& host, int port, int tlsPort, int soundPort, const std::string& configDir,
                   const std::function<void(const std::string&)>& report)
{
    int failures = 0;
    auto check = [&](bool ok, const std::string& what) {
        report((ok ? "ok: " : "FAILED: ") + what);
        failures += ok ? 0 : 1;
        return ok;
    };
    auto said = [](const std::string& refusal, const std::string& done) {
        return refusal.empty() ? done : refusal;
    };

    Events events(std::this_thread::get_id());
    mb::Engine* engine = mb::start(configDir, &Events::sink, nullptr, &events);
    report("engine started on its own thread");

    // The default session, named by no profile, before any profile opens
    mb::LuaProblem problem;
    check(mb::checkLua(engine, "", "if then", problem), "checkLua through the default session finds bad Lua");
    mb::VariantMap values;
    const std::string idleSettings = mb::settings(engine, "", {"autoClearInputLine"}, values);
    check(idleSettings == "no profile running", "the default session answers for itself: " + idleSettings);

    // Each save() is answered, even with nothing to save
    mb::save(engine);
    const auto idleSave = events.waitForStatuses("", "save", 1, std::chrono::seconds(10));
    check(idleSave.size() == 1 && idleSave[0].rfind("saved", 0) == 0,
          "a save with no profile open answers once, saved: " + (idleSave.empty() ? std::string("(none)") : idleSave[0]));

    mb::Profile profile;
    profile.name = "Smoke";
    profile.host = host;
    profile.port = port;
    const std::string saved = mb::saveProfile(engine, profile);
    check(saved.empty(), "saveProfile: " + said(saved, "saved"));
    const auto listed = mb::profiles(engine);
    check(std::any_of(listed.cbegin(), listed.cend(), [](const mb::Profile& p) { return p.name == "Smoke"; }),
          "profiles() lists it");
    const std::string opened = mb::openProfile(engine, "Smoke", {}, {}, true, false);
    check(opened.empty(), "openProfile: " + said(opened, "opened"));
    check(events.waitFor(mb::Event::Kind::profileOpened, std::chrono::seconds(30)), "profileOpened arrived");

    const auto red = events.waitForLine("Smoke", "Red bold", std::chrono::seconds(60));
    if (check(red.has_value(), "the game's banner arrived")) {
        check(red->text == "Red bold normal green", "its text: \"" + red->text + "\"");
        const bool boldRed = !red->runs.empty() && red->runs[0].start == 0 && red->runs[0].length == 8
                && red->runs[0].fg != -1 && (red->runs[0].attributes & 1);
        check(boldRed, "\"Red bold\" is one bold run of a colour (" + std::to_string(red->runs.size()) + " runs)");
        const bool green = std::any_of(red->runs.cbegin(), red->runs.cend(), [](const mb::ColorRun& run) {
            return run.start == 16 && run.length == 5 && run.fg != -1 && !(run.attributes & 1);
        });
        check(green, "\"green\" is a run of a colour, not bold");
        check(!red->onCallersThread, "the line came on the engine's thread, not the caller's");
    }

    const std::string sent = mb::send(engine, "Smoke", "echo smoke");
    check(sent.empty(), "send: " + said(sent, "sent"));
    const std::string nowhere = mb::send(engine, "Nobody", "echo lost");
    check(!nowhere.empty(), "send to a profile that is not open is refused: " + nowhere);
    const auto answer = events.waitForLine("Smoke", "You said:", std::chrono::seconds(30));
    check(answer.has_value() && answer->text == "You said: smoke",
          "the game answered the command: \"" + (answer ? answer->text : std::string()) + "\"");
    if (!answer) {
        report("the lines shown: " + events.shown("Smoke"));
    }
    check(events.hasStatus("Smoke", "connection=connected"), "the connection reported connected");

    // A save asked for while one runs is answered too, after it, by a save that keeps what changed since the first
    // began: the first takes the profile as it is when asked, and writes it in the background
    mb::save(engine);
    const std::string alias = mb::runLua(engine, "Smoke", "permAlias('smokeSavedBetween', '', '^smokeSavedBetween$', '')");
    check(alias.empty(), "runLua, an alias made between two saves: " + said(alias, "ran"));
    mb::save(engine);
    const auto bothSaves = events.waitForStatuses("", "save", 3, std::chrono::seconds(30));
    check(bothSaves.size() == 3 && bothSaves[1] == "saved" && bothSaves[2] == "saved",
          "two saves asked back to back answer twice, saved: " + std::to_string(bothSaves.size()) + " save statuses in all");
    const auto config = events.waitForStatuses("", "configDir", 1, std::chrono::seconds(1));
    std::string newest;
    std::error_code noSaves;
    if (!config.empty()) {
        std::filesystem::file_time_type newestTime;
        for (const auto& file : std::filesystem::directory_iterator(
                     std::filesystem::path(config[0]) / "profiles" / "Smoke" / "current", noSaves)) {
            if (file.path().extension() == ".xml" && (newest.empty() || file.last_write_time() >= newestTime)) {
                newest = file.path().string();
                newestTime = file.last_write_time();
            }
        }
    }
    std::ostringstream newestSave;
    newestSave << std::ifstream(newest).rdbuf();
    check(newestSave.str().find("smokeSavedBetween") != std::string::npos,
          "the alias made between them is in the newest save: " + (newest.empty() ? std::string("(none)") : newest));

    // A game's sound in Ogg Vorbis, looped: Mudlet raises sysMediaStarted as Qt reports the player playing, which
    // takes only the file's headers, and again for the next pass only once the first reached its end, which takes
    // FFmpeg demuxing and decoding all of it. The purge makes the engine fetch it from the game every run
    const std::string handlers = mb::runLua(engine, "Smoke",
            "purgeMediaCache() "
            "for _, e in ipairs({'sysMediaStarted', 'sysMediaFinished'}) do "
            "registerAnonymousEventHandler(e, function(name, file) "
            "echo('[sound] ' .. name .. ' ' .. tostring(file) .. '\\n') end) "
            "end");
    check(handlers.empty(), "runLua, the sound's event handlers: " + said(handlers, "ran"));
    // fake_telnet.py's gmcp command, as a game sends MCMP's Client.Media.Play
    const std::string asked = mb::send(engine, "Smoke",
            "gmcp Client.Media.Play {\"name\": \"tone.ogg\", \"url\": \"http://" + host + ":"
                + std::to_string(soundPort) + "/\", \"type\": \"sound\", \"key\": \"smoke\", \"loops\": -1}");
    check(asked.empty(), "send, for the game's sound: " + said(asked, "sent"));
    const bool passed = events.waitForLines("Smoke", "[sound] sysMediaStarted tone.ogg", 2, std::chrono::seconds(30));
    check(passed, "the game's tone.ogg played one pass to its end and started the next");
    if (!passed) {
        report("the lines shown: " + events.shown("Smoke"));
    }
    const std::string stopped = mb::runLua(engine, "Smoke", "stopSounds()");
    check(stopped.empty(), "runLua, stopSounds(): " + said(stopped, "ran"));

    // fake_telnet.py's mssp command, as a game tells of its secure port, which Mudlet offers for a game named, not for
    // an IP address. An answer while another profile loads is refused, and a UI puts the offer away on a refusal, so
    // the engine offers it again, once, when no profile loads
    mb::Profile offer;
    offer.name = "Offer";
    offer.host = "localhost";
    offer.port = port;
    const std::string savedOffer = mb::saveProfile(engine, offer);
    check(savedOffer.empty(), "saveProfile Offer, by name: " + said(savedOffer, "saved"));
    const std::string openedOffer = mb::openProfile(engine, "Offer", {}, {}, true, true);
    check(openedOffer.empty(), "openProfile Offer, beside Smoke: " + said(openedOffer, "opened"));
    check(events.waitForLine("Offer", "Red bold", std::chrono::seconds(60)).has_value(), "Offer connected");
    const std::string offered = mb::send(engine, "Offer", "mssp " + std::to_string(tlsPort));
    check(offered.empty(), "send, for the game's secure port: " + said(offered, "sent"));
    check(events.waitForSecureOffers("Offer", 1, std::chrono::seconds(30)), "the game's secure port was offered");
    mb::Profile busy;
    busy.name = "Busy";
    busy.host = host;
    busy.port = port;
    const std::string savedBusy = mb::saveProfile(engine, busy);
    check(savedBusy.empty(), "saveProfile Busy: " + said(savedBusy, "saved"));
    // Busy's load is over before the test's next call reaches the engine, so the answers are made from its middle
    events.callOn("Busy", "profile=Busy loaded", [engine] {
        return mb::answerSecureOffer(engine, "Offer", false) + "|" + mb::answerSecureOffer(engine, "Offer", false);
    });
    const std::string openedBusy = mb::openProfile(engine, "Busy", {}, {}, false, true);
    check(openedBusy.empty(), "openProfile Busy, beside them: " + said(openedBusy, "opened"));
    const auto whileBusy = events.waitForCalled(std::chrono::seconds(60));
    const auto busyAt = whileBusy ? whileBusy->find("busy") : std::string::npos;
    check(busyAt != std::string::npos && whileBusy->find("busy", busyAt + 1) != std::string::npos,
          "two answers while Busy loads are refused: " + (whileBusy ? said(*whileBusy, "taken") : "never made"));
    check(events.waitForSecureOffers("Offer", 2, std::chrono::seconds(60)), "the offer was made again once Busy loaded");
    check(!events.waitForSecureOffers("Offer", 3, std::chrono::seconds(2)), "and only once for the two refusals");
    const std::string declined = mb::answerSecureOffer(engine, "Offer", false);
    check(declined.empty(), "the offer made again is answered: " + said(declined, "declined"));
    for (const char* name : {"Busy", "Offer"}) {
        const std::string closingOther = mb::closeProfile(engine, name);
        check(closingOther.empty(), std::string("closeProfile ") + name + ": " + said(closingOther, "closing"));
    }
    check(events.waitFor(mb::Event::Kind::profileClosed, 2, std::chrono::seconds(30)), "Busy and Offer closed");

    const std::string closing = mb::closeProfile(engine, "Smoke");
    check(closing.empty(), "closeProfile: " + said(closing, "closing"));
    check(events.waitFor(mb::Event::Kind::profileClosed, 3, std::chrono::seconds(30)), "the profile closed");

    // Over TLS to a game whose certificate is self-signed, which Mudlet refuses as its GUI does unless the profile
    // accepts it: its reasons can only come from Qt's TLS backend checking the certificate
    mb::Profile secure;
    secure.name = "Secure";
    secure.host = host;
    secure.port = tlsPort;
    secure.tls = true;
    const std::string savedSecure = mb::saveProfile(engine, secure);
    check(savedSecure.empty(), "saveProfile Secure, with TLS: " + said(savedSecure, "saved"));
    const std::string openedSecure = mb::openProfile(engine, "Secure", {}, {}, true, false);
    check(openedSecure.empty(), "openProfile Secure: " + said(openedSecure, "opened"));
    check(events.waitFor(mb::Event::Kind::profileOpened, 4, std::chrono::seconds(30)), "profileOpened arrived for it");
    const auto askedAt = std::chrono::steady_clock::now();
    const auto reason = events.waitForLine("Secure", "[ ALERT ] - ", std::chrono::seconds(60));
    const auto waited = std::chrono::duration_cast<std::chrono::seconds>(std::chrono::steady_clock::now() - askedAt);
    check(reason.has_value(), "Mudlet's alert of the refusal, after " + std::to_string(waited.count()) + " s: \""
                                  + (reason ? reason->text : std::string()) + "\"");
    // Each backend words it its own way: OpenSSL's "self-signed", Secure Transport's "root CA ... not trusted"
    const auto refused = events.waitForRefusedCertificate("Secure", std::chrono::seconds(10));
    const bool refusedOurs = refused && !refused->errors.empty();
    check(refusedOurs, "the engine refused the game's certificate, issued to \"" + (refused ? refused->issuedTo : std::string())
                           + "\", for: \"" + (refused && !refused->errors.empty() ? refused->errors.front() : std::string()) + "\"");
    const std::string secureShown = events.shown("Secure");
    check(secureShown.find("Red bold") == std::string::npos, "none of the game's text arrived over it");
    check(!events.hasStatus("Secure", "connection=connected"), "it never reported connected");
    if (!reason || !refusedOurs) {
        report("the lines shown: " + secureShown);
    }
    const std::string closingSecure = mb::closeProfile(engine, "Secure");
    check(closingSecure.empty(), "closeProfile Secure: " + said(closingSecure, "closing"));
    check(events.waitFor(mb::Event::Kind::profileClosed, 4, std::chrono::seconds(30)), "it closed");

    mb::stop(engine);
    report("engine stopped");
    report(failures ? "engine smoke test FAILED" : "engine smoke test passed");
    return failures ? 1 : 0;
}
