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

    // On the test's thread, which the engine's waits for meanwhile, the script that asked still running; every other
    // request gets the answer for none, as with no server
    static void serve(void* context, const mb::HostRequest* request, mb::HostAnswer*)
    {
        auto* events = static_cast<Events*>(context);
        if (request->kind == mb::HostRequest::Kind::pickFile && events->onPickFile) {
            events->onPickFile(request->text);
        }
    }

    // Given a file dialog's title; set and called on the test's thread only
    std::function<void(const std::string& title)> onPickFile;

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

    bool hasStatus(const std::string& profile, const std::string& keyValue)
    {
        const std::lock_guard lock(mMutex);
        const auto& statuses = mProfiles[profile].statuses;
        return std::find(statuses.cbegin(), statuses.cend(), keyValue) != statuses.cend();
    }

    // The values of profile's statuses of key, waiting up to timeout for count of them; an engine status's profile is
    // ""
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

    size_t saveAnswers() { return waitForStatuses("", "save", 0, std::chrono::seconds(0)).size(); }

    // Whether the engine's save answer of index (from 0) arrived after profile's profileClosed
    bool saveAnswerAfterClose(size_t index, const std::string& profile)
    {
        const std::lock_guard lock(mMutex);
        bool closed = false;
        size_t answer = 0;
        for (const auto& entry : mOrder) {
            if (entry == "closed " + profile) {
                closed = true;
            } else if (entry.rfind("save=", 0) == 0 && answer++ == index) {
                return closed;
            }
        }
        return false;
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
    };

    void take(const mb::Event& event)
    {
        const std::lock_guard lock(mMutex);
        mKinds.push_back(event.kind);
        const bool callers = std::this_thread::get_id() == mCaller;
        auto& shown = mProfiles[event.profile];
        if (event.kind == mb::Event::Kind::line) {
            shown.lines.push_back({event.text, event.runs, callers});
        } else if (event.kind == mb::Event::Kind::tail) {
            shown.tail = Line{event.text, event.runs, callers};
        } else if (event.kind == mb::Event::Kind::status || event.kind == mb::Event::Kind::engineStatus) {
            shown.statuses.push_back(event.key + "=" + event.text);
            mOrder.push_back(event.key + "=" + event.text);
        } else if (event.kind == mb::Event::Kind::profileClosed) {
            mOrder.push_back("closed " + event.profile);
        } else if (event.kind == mb::Event::Kind::certificateRefused && event.flag) {
            shown.refused = event.certificate;
        }
        mChanged.notify_all();
    }

    std::thread::id mCaller;
    std::mutex mMutex;
    std::condition_variable mChanged;
    std::vector<mb::Event::Kind> mKinds;
    std::map<std::string, Shown> mProfiles;
    // The statuses and closes, in the order they arrived
    std::vector<std::string> mOrder;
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
    // a - b, which may be below 0, for a count that fell short
    auto less = [](size_t a, size_t b) { return std::to_string(static_cast<long>(a) - static_cast<long>(b)); };

    Events events(std::this_thread::get_id());
    mb::Engine* engine = mb::start(configDir, &Events::sink, &Events::serve, &events);
    report("engine started on its own thread");

    // The default session, named by no profile, before any profile opens
    mb::LuaProblem problem;
    check(mb::checkLua(engine, "", "if then", problem), "checkLua through the default session finds bad Lua");
    mb::VariantMap values;
    const std::string idleSettings = mb::settings(engine, "", {"autoClearInputLine"}, values);
    check(idleSettings == "no profile running", "the default session answers for itself: " + idleSettings);

    // Each save() is answered, even with nothing to save; saves counts the answers asked for so far
    size_t saves = 1;
    mb::save(engine);
    const auto idleSave = events.waitForStatuses("", "save", saves, std::chrono::seconds(10));
    check(idleSave.size() == 1 && idleSave[0] == "saved",
          "a save with no profile open answers once, saved: "
                  + (idleSave.empty() ? std::string("(none)") : idleSave[0]));
    // Leaving the front saves, answered as one save() is; coming back saves nothing
    mb::setAppState(engine, false, true);
    mb::setAppState(engine, true, false);
    ++saves;
    const auto leftSave = events.waitForStatuses("", "save", saves, std::chrono::seconds(10));
    std::this_thread::sleep_for(std::chrono::milliseconds(200));
    check(events.saveAnswers() == saves && leftSave.back() == "saved",
          "leaving the front and coming back answer one save: " + less(events.saveAnswers(), 1));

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
    // began: the first takes the profile as it is when asked, and writes it in the background, for long enough with
    // this many aliases that it mostly still runs when the second is asked; else it is tried again
    const std::string bulk = mb::runLua(engine, "Smoke",
                                        "for i = 1, 3000 do permAlias('smokeBulk' .. i, '', '^smokeBulk' .. i .. '$', "
                                        "'echo(\"' .. string.rep('bulk ', 200) .. '\")') end");
    check(bulk.empty(), "runLua, 3000 aliases: " + said(bulk, "ran"));
    std::string between;
    int tries = 0;
    bool stillRan = false;
    while (!stillRan && tries < 5) {
        between = "smokeSavedBetween" + std::to_string(++tries);
        mb::save(engine);
        ++saves;
        const std::string alias = mb::runLua(engine, "Smoke",
                                             "permAlias('" + between + "', '', '^" + between + "$', '')");
        check(alias.empty(), "runLua, an alias made between two saves: " + said(alias, "ran"));
        if (events.saveAnswers() < saves) {
            mb::save(engine);
            ++saves;
            stillRan = true;
        } else {
            const auto ended = events.waitForStatuses("", "save", saves, std::chrono::seconds(0));
            check(ended.size() == saves && ended.back() == "saved",
                  "a save that ended before the next was asked saved");
        }
    }
    check(stillRan, "the first save still ran as the second was asked, in " + std::to_string(tries) + " tries");
    const auto bothSaves = events.waitForStatuses("", "save", saves, std::chrono::seconds(30));
    check(bothSaves.size() == saves && bothSaves[saves - 2] == "saved" && bothSaves[saves - 1] == "saved",
          "two saves asked back to back answer twice, saved: " + less(bothSaves.size() + 2, saves));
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
    check(newestSave.str().find(between) != std::string::npos,
          "the alias made between them is in the newest save: " + (newest.empty() ? std::string("(none)") : newest));

    // A close asked during a save waits for it, and a save asked then for the close; a script that runs once the first
    // save has ended refuses the close, and the save held for it is answered still, refused for that script too. The
    // script opens a file dialog, from which the test asks for them; tried again if the save had already ended
    bool firstSaveRan = false;
    std::string hold;
    std::string closingHeld = "(not asked)";
    std::vector<std::string> heldSaves;
    events.onPickFile = [&](const std::string& title) {
        firstSaveRan = title == "smokeHold" && events.saveAnswers() < saves;
        if (!firstSaveRan) {
            return;
        }
        closingHeld = mb::closeProfile(engine, "Smoke");
        mb::save(engine);
        heldSaves = events.waitForStatuses("", "save", saves + 1, std::chrono::seconds(10));
    };
    for (tries = 0; !firstSaveRan && tries < 5; ++tries) {
        mb::save(engine);
        ++saves;
        hold = mb::runLua(engine, "Smoke", "invokeFileDialog(true, 'smokeHold')");
        events.waitForStatuses("", "save", saves, std::chrono::seconds(30));
    }
    events.onPickFile = {};
    ++saves;
    check(hold.empty() && firstSaveRan,
          "a script held its file dialog open while a save ran, in " + std::to_string(tries)
                  + " tries: " + said(hold, "ran"));
    check(closingHeld.empty(), "closeProfile from the dialog: " + said(closingHeld, "closing"));
    const auto smokeStates = events.waitForStatuses("Smoke", "profile", 0, std::chrono::seconds(0));
    check(!smokeStates.empty() && smokeStates.back().rfind("Smoke not closed: ", 0) == 0,
          "the script refused the close: " + (smokeStates.empty() ? std::string("(none)") : smokeStates.back()));
    check(heldSaves.size() == saves && heldSaves[saves - 2] == "saved"
                  && heldSaves[saves - 1].rfind("not saved: A profile is running a script", 0) == 0,
          "the save held for the refused close answered as the script ran: "
                  + (heldSaves.size() == saves ? heldSaves[saves - 1] : std::to_string(heldSaves.size()) + " answers"));
    mb::save(engine);
    ++saves;
    const auto afterScript = events.waitForStatuses("", "save", saves, std::chrono::seconds(30));
    check(afterScript.size() == saves && afterScript.back() == "saved",
          "a save once the script ended saved: " + (afterScript.size() == saves ? afterScript.back() : "(none)"));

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

    // A profile opened alongside the others, unconnected, once it runs Lua
    auto openAlongside = [&](const std::string& name) {
        mb::Profile alongside;
        alongside.name = name;
        alongside.host = host;
        alongside.port = port;
        const std::string savedAlongside = mb::saveProfile(engine, alongside);
        check(savedAlongside.empty(), "saveProfile " + name + ": " + said(savedAlongside, "saved"));
        const std::string opened = mb::openProfile(engine, name, {}, {}, false, true);
        check(opened.empty(), "openProfile " + name + ", alongside, unconnected: " + said(opened, "opened"));
        std::string runs = "(not asked)";
        const auto asked = std::chrono::steady_clock::now();
        while (!runs.empty() && std::chrono::steady_clock::now() - asked < std::chrono::seconds(30)) {
            runs = mb::runLua(engine, name, "");
            if (!runs.empty()) {
                std::this_thread::sleep_for(std::chrono::milliseconds(100));
            }
        }
        check(runs.empty(), name + " loaded: " + said(runs, "runs Lua"));
    };
    // Its sysExitEvent handler opens a file dialog, from which the test asks for a save while the profile closes;
    // waits for the close
    auto closeAskingSave = [&](const std::string& name) {
        const std::string title = "smokeExit" + name;
        const std::string handler = mb::runLua(engine, name, "registerAnonymousEventHandler('sysExitEvent', function() "
                                                             "invokeFileDialog(true, '" + title + "') end)");
        check(handler.empty(), "runLua, " + name + "'s sysExitEvent handler: " + said(handler, "ran"));
        bool asked = false;
        events.onPickFile = [&](const std::string& picked) {
            if (picked == title) {
                mb::save(engine);
                asked = true;
            }
        };
        const std::string closing = mb::closeProfile(engine, name);
        check(closing.empty(), "closeProfile " + name + ": " + said(closing, "closing"));
        const auto closeAsked = std::chrono::steady_clock::now();
        while (!asked && std::chrono::steady_clock::now() - closeAsked < std::chrono::seconds(30)) {
            mb::serveHost(engine);
            std::this_thread::sleep_for(std::chrono::milliseconds(10));
        }
        events.onPickFile = {};
        ++saves;
        check(asked, "a save asked from " + name + "'s sysExitEvent, as it closed");
    };
    long closes = 0;

    // A close asked during a save goes ahead once that save ends, though saves keep being asked through another
    // profile that runs beside it
    openAlongside("Beside");
    mb::save(engine);
    const size_t besideSavesFrom = saves;
    ++saves;
    const std::string closing = mb::closeProfile(engine, "Smoke");
    check(closing.empty(), "closeProfile: " + said(closing, "closing"));
    const auto closeAsked = std::chrono::steady_clock::now();
    while (!events.waitFor(mb::Event::Kind::profileClosed, std::chrono::seconds(0))
           && std::chrono::steady_clock::now() - closeAsked < std::chrono::seconds(10)) {
        mb::save(engine);
        ++saves;
    }
    ++closes;
    check(events.waitFor(mb::Event::Kind::profileClosed, std::chrono::seconds(0)),
          "the profile closed while saves were asked, " + std::to_string(saves - besideSavesFrom - 1) + " of them");
    const auto closeSaves = events.waitForStatuses("", "save", saves, std::chrono::seconds(30));
    check(closeSaves.size() == saves, "each of the " + std::to_string(saves - besideSavesFrom)
                                          + " saves asked around the close answered once: "
                                          + less(closeSaves.size(), besideSavesFrom));
    check(std::all_of(closeSaves.cbegin() + std::min(besideSavesFrom, closeSaves.size()), closeSaves.cend(),
                      [](const std::string& answer) { return answer == "saved"; }),
          "and each saved, the close going ahead beside them");

    // A save asked while the last profile closes is answered once the close, which saves it, has ended
    closeAskingSave("Beside");
    check(events.waitFor(mb::Event::Kind::profileClosed, ++closes, std::chrono::seconds(30)), "Beside closed");
    const auto lastSave = events.waitForStatuses("", "save", saves, std::chrono::seconds(30));
    const std::string lastAnswer = lastSave.size() == saves ? lastSave.back() : std::string("(none)");
    check(lastAnswer == "saved" && events.saveAnswerAfterClose(saves - 1, "Beside"),
          "a save asked as it closed answered saved, after the close: " + lastAnswer);
    // With none open, at once
    mb::save(engine);
    ++saves;
    const auto noneOpen = events.saveAnswers();
    check(noneOpen == saves, "a save with every profile closed answered at once: " + less(noneOpen + 1, saves));

    // A save asked while the last profile closes, whose own save cannot be written, as its folder is a file, answers
    // that it was not saved
    openAlongside("Unsaved");
    const auto unsavedFolder =
            std::filesystem::path(config.empty() ? std::string() : config[0]) / "profiles" / "Unsaved" / "current";
    std::error_code moved;
    std::filesystem::rename(unsavedFolder, unsavedFolder.string() + ".kept", moved);
    std::ofstream(unsavedFolder) << "not a folder";
    closeAskingSave("Unsaved");
    check(events.waitFor(mb::Event::Kind::profileClosed, ++closes, std::chrono::seconds(30)), "Unsaved closed");
    const auto unsavedSave = events.waitForStatuses("", "save", saves, std::chrono::seconds(30));
    const std::string unsavedAnswer = unsavedSave.size() == saves ? unsavedSave.back() : std::string("(none)");
    check(unsavedAnswer.rfind("not saved: Unsaved closed without its save", 0) == 0,
          "a save asked as a profile closed unsaved answered not saved: " + unsavedAnswer);
    std::filesystem::remove(unsavedFolder, moved);
    std::filesystem::rename(unsavedFolder.string() + ".kept", unsavedFolder, moved);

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
    check(events.waitFor(mb::Event::Kind::profileClosed, ++closes, std::chrono::seconds(30)), "it closed");

    mb::stop(engine);
    report("engine stopped");
    report(failures ? "engine smoke test FAILED" : "engine smoke test passed");
    return failures ? 1 : 0;
}
