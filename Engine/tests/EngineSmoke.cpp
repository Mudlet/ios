#include "EngineSmoke.h"

// Only the bridge's own header, as the Swift app has: this file is built without Qt's headers, which shows the
// bridge's API needs none
#include "MudletBridge.h"

#include <cstdlib>
#include <algorithm>
#include <chrono>
#include <condition_variable>
#include <filesystem>
#include <fstream>
#include <functional>
#include <map>
#include <mutex>
#include <optional>
#include <regex>
#include <sstream>
#include <thread>
#include <utility>
#include <vector>

namespace {

namespace mb = mudlet_bridge;

struct FilePick
{
    int64_t id = 0;
    bool folder = false;
    std::string title;
    std::string location;
};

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
        if (request->kind != mb::HostRequest::Kind::awaitFilePick || !events->onPickFile) {
            return;
        }
        // The bridge asks before the pick's event has reached Events; it asks again until the pick is answered
        if (const FilePick pick = events->pick(request->number); pick.id != 0) {
            events->onPickFile(pick);
        }
    }

    // Given a file pick a call of the test's thread waits for, which it is to answer; set and called on the test's
    // thread only
    std::function<void(const FilePick& pick)> onPickFile;

    // The file pick asked for with id, or one with none if there is none
    FilePick pick(int64_t id)
    {
        std::lock_guard lock(mMutex);
        const auto found = std::ranges::find(mPicks, id, &FilePick::id);
        return found == mPicks.end() ? FilePick() : *found;
    }

    // waitForPick counts the picks asked for from here on
    void countPicksFromHere()
    {
        std::lock_guard lock(mMutex);
        mPicksBefore = mPicks.size();
    }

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

    // How many events of kind have arrived
    long count(mb::Event::Kind kind)
    {
        std::lock_guard lock(mMutex);
        return std::count(mKinds.cbegin(), mKinds.cend(), kind);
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
        mCalled.reset();
    }

    // What that call returned, waiting up to timeout for it to be made
    std::optional<std::string> waitForCalled(std::chrono::seconds timeout)
    {
        std::unique_lock lock(mMutex);
        mChanged.wait_for(lock, timeout, [&] { return mCalled.has_value(); });
        return mCalled;
    }

    // The count-th file pick asked for, from 1, since countPicksFromHere(), waiting up to timeout for it
    std::optional<FilePick> waitForPick(size_t count, std::chrono::seconds timeout)
    {
        std::unique_lock lock(mMutex);
        if (!mChanged.wait_for(lock, timeout, [&] { return mPicks.size() >= mPicksBefore + count; })) {
            return std::nullopt;
        }
        return mPicks[mPicksBefore + count - 1];
    }

    // How many of profile's statuses begin with prefix
    size_t statusCount(const std::string& profile, const std::string& prefix)
    {
        std::lock_guard lock(mMutex);
        const auto& statuses = mProfiles[profile].statuses;
        return std::count_if(statuses.cbegin(), statuses.cend(),
                             [&](const std::string& status) { return status.rfind(prefix, 0) == 0; });
    }

    // The count-th status of profile, from 1, as "key=text", that starts with prefix, waiting up to timeout for it
    std::optional<std::string> waitForStatus(const std::string& profile, const std::string& prefix,
                                             std::chrono::seconds timeout, size_t count = 1)
    {
        std::unique_lock lock(mMutex);
        std::optional<std::string> found;
        mChanged.wait_for(lock, timeout, [&] {
            size_t seen = 0;
            for (const auto& status : mProfiles[profile].statuses) {
                if (status.rfind(prefix, 0) == 0 && ++seen == count) {
                    found = status;
                    return true;
                }
            }
            return false;
        });
        return found;
    }

    // The ids of the picks the engine said no longer wait, unanswered
    std::vector<int64_t> endedPicks()
    {
        const std::lock_guard lock(mMutex);
        return mEndedPicks;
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

    // Whether the engine's save answer of index (from 0) arrived after the last of what() lists as entry: "closed " and
    // a profile for its profileClosed, "profile=" and a profile's status, or a mark()
    bool saveAnswerAfter(size_t index, const std::string& entry)
    {
        const std::lock_guard lock(mMutex);
        const long last = lastIndexOf(entry);
        long answer = -1;
        size_t answers = 0;
        for (size_t at = 0; at < mOrder.size(); ++at) {
            if (mOrder[at].rfind("save=", 0) == 0 && answers++ == index) {
                answer = static_cast<long>(at);
                break;
            }
        }
        return last >= 0 && answer > last;
    }

    // Whether the last of entry came after the last of earlier
    bool cameAfter(const std::string& entry, const std::string& earlier)
    {
        const std::lock_guard lock(mMutex);
        const long earlierAt = lastIndexOf(earlier);
        return earlierAt >= 0 && lastIndexOf(entry) > earlierAt;
    }

    // What the test did, among the statuses and closes, to order them by
    void mark(const std::string& what)
    {
        const std::lock_guard lock(mMutex);
        mOrder.push_back(what);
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
            mOrder.push_back(event.key + "=" + event.text);
        } else if (event.kind == mb::Event::Kind::profileClosed) {
            mOrder.push_back("closed " + event.profile);
        } else if (event.kind == mb::Event::Kind::certificateRefused && event.flag) {
            shown.refused = event.certificate;
        } else if (event.kind == mb::Event::Kind::secureOffer && event.flag) {
            ++shown.secureOffers;
        } else if (event.kind == mb::Event::Kind::filePick) {
            mPicks.push_back({event.number, event.flag, event.text, event.key});
        } else if (event.kind == mb::Event::Kind::filePickEnded) {
            mEndedPicks.push_back(event.number);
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

    long lastIndexOf(const std::string& entry) const
    {
        const auto found = std::find(mOrder.crbegin(), mOrder.crend(), entry);
        return found == mOrder.crend() ? -1 : static_cast<long>(mOrder.crend() - found) - 1;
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
    // The statuses and closes, in the order they arrived
    std::vector<std::string> mOrder;
    std::vector<FilePick> mPicks;
    size_t mPicksBefore = 0;
    std::vector<int64_t> mEndedPicks;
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
    auto counted = [](size_t answers, size_t saves) {
        return std::to_string(answers) + " answers to " + std::to_string(saves) + " saves";
    };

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
          "leaving the front and coming back answer one save: " + counted(events.saveAnswers(), saves));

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

    // A profile's save writes each of its aliases, so with enough of them it outlasts the calls a test makes around it.
    // A try that lost that race doubles them for the next, up to a cap, so a fast machine catches it too
    auto addAliases = [&](const std::string& name, int& count, int to) {
        to = std::min(to, 48000);
        if (to <= count) {
            return;
        }
        const std::string lua = "for i = " + std::to_string(count + 1) + ", " + std::to_string(to) + " do permAlias('"
                + name + "Bulk' .. i, '', '^" + name + "Bulk' .. i .. '$', 'echo(\"' .. string.rep('bulk ', 200) .. '\")') end";
        const std::string ran = mb::runLua(engine, name, lua);
        check(ran.empty(), "runLua, " + name + "'s aliases to " + std::to_string(to) + ": " + said(ran, "ran"));
        count = to;
    };
    auto inTries = [](int tries, int aliases) {
        return ", in " + std::to_string(tries) + " tries, with up to " + std::to_string(aliases) + " aliases";
    };

    // A save asked for while one runs is answered too, after it, by a save that keeps what changed since the first
    // began: the first takes the profile as it is when asked, and writes it in the background, for long enough with
    // Smoke's aliases that it mostly still runs when the second is asked; else it is tried again. The engine's thread
    // answers a save and runs a call, one at a time, so a first not yet answered when the second call has returned
    // still ran as it was asked
    int smokeAliases = 0;
    addAliases("Smoke", smokeAliases, 6000);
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
        mb::save(engine);
        ++saves;
        stillRan = events.saveAnswers() < saves - 1;
        if (!stillRan) {
            const auto ended = events.waitForStatuses("", "save", saves, std::chrono::seconds(30));
            check(ended.size() == saves && ended[saves - 2] == "saved" && ended[saves - 1] == "saved",
                  "two saves, the first ended before the second was asked, each saved: " + counted(ended.size(), saves));
            addAliases("Smoke", smokeAliases, smokeAliases * 2);
        }
    }
    check(stillRan, "the first save still ran as the second was asked" + inTries(tries, smokeAliases));
    const auto bothSaves = events.waitForStatuses("", "save", saves, std::chrono::seconds(30));
    check(bothSaves.size() == saves && bothSaves[saves - 2] == "saved" && bothSaves[saves - 1] == "saved",
          "two saves asked back to back answer twice, saved: " + counted(bothSaves.size(), saves));
    const auto config = events.waitForStatuses("", "configDir", 1, std::chrono::seconds(1));
    const std::filesystem::path profilesFolder =
            std::filesystem::path(config.empty() ? std::string() : config[0]) / "profiles";
    // A profile's newest save and its path: Mudlet names each by when it began, yyyy-MM-dd#HH-mm-ss.xml, which sort
    // as they were made, as two saves in a second, or a file's time, may not
    auto newestSave = [&](const std::string& name) {
        static const std::regex saveName(R"(\d{4}-\d{2}-\d{2}#\d{2}-\d{2}-\d{2}\.xml)");
        std::string newest;
        std::error_code noSaves;
        for (const auto& file : std::filesystem::directory_iterator(profilesFolder / name / "current", noSaves)) {
            const std::string fileName = file.path().filename().string();
            if (std::regex_match(fileName, saveName)
                && (newest.empty() || fileName > std::filesystem::path(newest).filename().string())) {
                newest = file.path().string();
            }
        }
        std::ostringstream text;
        text << std::ifstream(newest).rdbuf();
        return std::make_pair(text.str(), newest.empty() ? std::string("(none)") : newest);
    };
    const auto [smokeSave, smokeSavePath] = newestSave("Smoke");
    check(smokeSave.find(between) != std::string::npos, "the alias made between them is in the newest save: " + smokeSavePath);

    // A close asked during a save waits for it, and a save asked then for the close; a script that runs once the first
    // save has ended refuses the close, and the save held for it is answered still, refused for that script too. The
    // script opens a file dialog, from which the test asks for them; tried again if the save had ended before both
    // calls returned
    bool firstSaveRan = false;
    bool heldAsked = false;
    std::string hold;
    std::string closingHeld = "(not asked)";
    std::vector<std::string> heldSaves;
    events.onPickFile = [&](const FilePick& pick) {
        if (pick.title != "smokeHold") {
            return;
        }
        closingHeld = mb::closeProfile(engine, "Smoke");
        mb::save(engine);
        heldAsked = true;
        firstSaveRan = events.saveAnswers() < saves;
        heldSaves = events.waitForStatuses("", "save", saves + 1, std::chrono::seconds(10));
        mb::answerFilePick(engine, pick.id, "");
    };
    for (tries = 0; !firstSaveRan && tries < 10; ++tries) {
        heldAsked = false;
        mb::save(engine);
        ++saves;
        hold = mb::runLua(engine, "Smoke", "invokeFileDialog(true, 'smokeHold')");
        saves += heldAsked ? 1 : 0;
        events.waitForStatuses("", "save", saves, std::chrono::seconds(30));
        if (!firstSaveRan) {
            addAliases("Smoke", smokeAliases, smokeAliases * 2);
        }
    }
    events.onPickFile = {};
    check(hold.empty() && firstSaveRan,
          "a script held its file dialog open while a save ran" + inTries(tries, smokeAliases) + ": " + said(hold, "ran"));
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
    // Its sysExitEvent handler opens a file dialog, from which the test asks for a save while the profile closes
    auto closeAskingSave = [&](const std::string& name) {
        const std::string title = "smokeExit" + name;
        const std::string handler = mb::runLua(engine, name, "registerAnonymousEventHandler('sysExitEvent', function() "
                                                             "invokeFileDialog(true, '" + title + "') end)");
        check(handler.empty(), "runLua, " + name + "'s sysExitEvent handler: " + said(handler, "ran"));
        bool asked = false;
        // The close sends sysExitEvent within closeProfile's call, which awaits its pick: none can be answered after
        events.onPickFile = [&](const FilePick& pick) {
            if (pick.title == title && !asked) {
                mb::save(engine);
                asked = true;
                mb::answerFilePick(engine, pick.id, "");
            }
        };
        const std::string closing = mb::closeProfile(engine, name);
        check(closing.empty(), "closeProfile " + name + ": " + said(closing, "closing"));
        events.onPickFile = {};
        ++saves;
        check(asked, "a save asked from " + name + "'s sysExitEvent, within closeProfile's call");
    };
    // A profile's saves cannot be written while its folder of them is a file; mendSaves puts the folder back
    auto breakSaves = [&](const std::string& name) {
        const auto folder = profilesFolder / name / "current";
        std::error_code moved;
        if (std::filesystem::exists(folder, moved)) {
            std::filesystem::rename(folder, folder.string() + ".kept", moved);
        }
        check(!moved, "moved " + name + "'s saves aside: " + (moved ? moved.message() : std::string("moved")));
        std::ofstream(folder) << "not a folder";
    };
    auto mendSaves = [&](const std::string& name) {
        const auto folder = profilesFolder / name / "current";
        std::error_code mended;
        std::filesystem::remove(folder, mended);
        if (!mended && std::filesystem::exists(folder.string() + ".kept", mended)) {
            std::filesystem::rename(folder.string() + ".kept", folder, mended);
        }
        check(!mended, "put " + name + "'s saves back: " + (mended ? mended.message() : std::string("put back")));
    };
    long closes = 0;
    // An answer names each close once
    auto occurrences = [](const std::string& text, const std::string& part) {
        size_t count = 0;
        for (size_t at = text.find(part); at != std::string::npos; at = text.find(part, at + part.size())) {
            ++count;
        }
        return count;
    };

    // A profile a script closes while saves are asked, whose own save cannot be written, makes them answer not saved:
    // the running save, which leaves a profile whose close has begun to the close, and the one waiting behind it, which
    // still saves the profiles that run on. Smoke's many aliases make its save mostly outlast the second's call and the
    // close; else they are tried again
    bool closedDuringSaves = false;
    std::vector<std::string> closedAnswers;
    std::string afterClose;
    for (tries = 0; !closedDuringSaves && tries < 6; ++tries) {
        openAlongside("ScriptClosed");
        breakSaves("ScriptClosed");
        mb::save(engine);
        mb::save(engine);
        saves += 2;
        const bool queued = events.saveAnswers() < saves - 1;
        afterClose = "smokeSavedAfterClose" + std::to_string(tries);
        const std::string closer = mb::runLua(engine, "Smoke", "closeProfile('ScriptClosed') permAlias('" + afterClose
                                                                       + "', '', '^" + afterClose + "$', '')");
        check(closer.empty(), "runLua, closeProfile('ScriptClosed') and an alias: " + said(closer, "ran"));
        check(events.waitFor(mb::Event::Kind::profileClosed, ++closes, std::chrono::seconds(30)), "ScriptClosed closed");
        const auto answers = events.waitForStatuses("", "save", saves, std::chrono::seconds(30));
        closedAnswers.assign(answers.size() >= 2 ? answers.cend() - 2 : answers.cbegin(), answers.cend());
        closedDuringSaves = queued && events.saveAnswerAfter(saves - 2, "closed ScriptClosed");
        if (!closedDuringSaves) {
            report(std::string("tried again: ") + (queued ? "ScriptClosed closed after the first save ended" : "the first save ended before the second was asked"));
            addAliases("Smoke", smokeAliases, smokeAliases * 2);
        }
        mendSaves("ScriptClosed");
    }
    check(closedDuringSaves, "ScriptClosed closed as one save ran and another waited" + inTries(tries, smokeAliases));
    const auto forTheClose = [&occurrences](const std::string& answer) {
        return answer.rfind("not saved: ", 0) == 0 && occurrences(answer, "ScriptClosed closed without its save") == 1;
    };
    check(closedAnswers.size() == 2 && std::all_of(closedAnswers.cbegin(), closedAnswers.cend(), forTheClose),
          "both answered not saved, for the close: "
                  + (closedAnswers.size() == 2 ? closedAnswers[0] + " | " + closedAnswers[1] : std::string("(none)")));
    const auto [afterCloseSave, afterCloseSavePath] = newestSave("Smoke");
    check(afterCloseSave.find(afterClose) != std::string::npos,
          "the waiting one saved Smoke still, with the alias made after the first began: " + afterCloseSavePath);

    // A profile a script opened with loadProfile(), which the engine runs no MudletProfile for, closing unsaved while
    // no save runs nor waits, is told by the next save, and only by it
    mb::Profile loose;
    loose.name = "Loose";
    loose.host = host;
    loose.port = port;
    const std::string savedLoose = mb::saveProfile(engine, loose);
    check(savedLoose.empty(), "saveProfile Loose: " + said(savedLoose, "saved"));
    auto looseClosesUnsaved = [&](const std::string& opener) {
        const std::string loaded = mb::runLua(engine, opener, "assert(loadProfile('Loose', true))");
        check(loaded.empty(), "runLua in " + opener + ", loadProfile('Loose'): " + said(loaded, "loaded"));
        breakSaves("Loose");
        const std::string looseClosing = mb::runLua(engine, opener, "assert(closeProfile('Loose'))");
        check(looseClosing.empty(), "runLua in " + opener + ", closeProfile('Loose'): " + said(looseClosing, "closing"));
        std::string looseOpen = "(not asked)";
        const auto looseCloseAsked = std::chrono::steady_clock::now();
        while (!looseOpen.empty() && std::chrono::steady_clock::now() - looseCloseAsked < std::chrono::seconds(30)) {
            looseOpen = mb::runLua(engine, opener, "assert(not getProfiles().Loose.loaded, 'still loaded')");
            if (!looseOpen.empty()) {
                std::this_thread::sleep_for(std::chrono::milliseconds(100));
            }
        }
        check(looseOpen.empty(), "Loose closed: " + said(looseOpen, "closed"));
        mendSaves("Loose");
        mb::save(engine);
        mb::save(engine);
        saves += 2;
        const auto looseAnswers = events.waitForStatuses("", "save", saves, std::chrono::seconds(30));
        check(looseAnswers.size() == saves && looseAnswers[saves - 2].rfind("not saved: Loose closed without its save", 0) == 0
                      && occurrences(looseAnswers[saves - 2], "Loose closed without its save") == 1
                      && looseAnswers[saves - 1] == "saved",
              "the next save answered not saved, for Loose's close, and the one after it saved: "
                      + (looseAnswers.size() == saves ? looseAnswers[saves - 2] + " | " + looseAnswers[saves - 1]
                                                      : counted(looseAnswers.size(), saves)));
    };
    // Beside another the app opened, whose session lists Loose too
    openAlongside("Pair");

    // With no connection, a link that sends GMCP is refused by the name the app reads to tell the player why
    const std::string fed = mb::runLua(engine, "Pair", "feedTriggers('\\27]8;;gmcp:IRE.Target.Set%20%22rat%22\\27\\\\"
                                                       "Target the rat\\27]8;;\\27\\\\\\n')");
    check(fed.empty(), "runLua, a line with a GMCP link: " + said(fed, "ran"));
    const auto target = events.waitForLine("Pair", "Target the rat", std::chrono::seconds(30));
    if (check(target && !target->runs.empty() && target->runs[0].link > 0, "the line shows the link")) {
        const std::string unsent = mb::followLink(engine, "Pair", "", target->runs[0].link, -1);
        check(unsent == "gmcpOff", "followLink with no connection: " + said(unsent, "ran"));
    }

    looseClosesUnsaved("Smoke");

    // So does one the app opened, which its own session and Smoke's list too
    breakSaves("Pair");
    const std::string closingPair = mb::closeProfile(engine, "Pair");
    check(closingPair.empty(), "closeProfile Pair: " + said(closingPair, "closing"));
    check(events.waitFor(mb::Event::Kind::profileClosed, ++closes, std::chrono::seconds(30)), "Pair closed");
    mendSaves("Pair");
    mb::save(engine);
    mb::save(engine);
    saves += 2;
    const auto pairAnswers = events.waitForStatuses("", "save", saves, std::chrono::seconds(30));
    check(pairAnswers.size() == saves && pairAnswers[saves - 2].rfind("not saved: Pair closed without its save", 0) == 0
                  && occurrences(pairAnswers[saves - 2], "Pair closed without its save") == 1
                  && pairAnswers[saves - 1] == "saved",
          "the next save answered not saved, once for Pair's close, and the one after it saved: "
                  + (pairAnswers.size() == saves ? pairAnswers[saves - 2] + " | " + pairAnswers[saves - 1]
                                                 : counted(pairAnswers.size(), saves)));

    // A save that cannot write a profile still running answers not saved, with why
    breakSaves("Smoke");
    mb::save(engine);
    ++saves;
    const auto brokenSave = events.waitForStatuses("", "save", saves, std::chrono::seconds(30));
    const std::string brokenAnswer = brokenSave.size() == saves ? brokenSave.back() : std::string("(none)");
    check(brokenAnswer.rfind("not saved: ", 0) == 0 && brokenAnswer.find("Smoke") != std::string::npos,
          "a save that could not write Smoke answered not saved, for Smoke: " + brokenAnswer);
    mendSaves("Smoke");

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
    const std::string soundsStopped = mb::runLua(engine, "Smoke", "stopSounds()");
    check(soundsStopped.empty(), "runLua, stopSounds(): " + said(soundsStopped, "ran"));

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
    closes += 2;
    check(events.waitFor(mb::Event::Kind::profileClosed, closes, std::chrono::seconds(30)), "Busy and Offer closed");

    // A close asked during a save goes ahead once that save ends, though saves keep being asked through another
    // profile that runs beside it
    openAlongside("Beside");
    mb::save(engine);
    const size_t besideSavesFrom = saves;
    ++saves;
    events.countPicksFromHere();
    // A script's file dialog, from a timer, so that no call of this thread waits for it: answered later than a host
    // request waits for an app that has not taken it up, which the player picking a file may well be
    mb::runLua(engine, "Smoke",
               "tempTimer(0, function() send('echo picked [' .. invokeFileDialog(true, 'Pick a file') .. ']') end)");
    const auto pick = events.waitForPick(1, std::chrono::seconds(30));
    if (check(pick.has_value(), "invokeFileDialog() asked the app for a file")) {
        // Desktop's invokeFileDialog(true) is the file dialog, false the folder's
        check(!pick->folder && pick->title == "Pick a file" && !pick->location.empty(),
              "for a file, with its title, into the profile's folder: \"" + pick->title + "\", \"" + pick->location
                  + "\"");
        const auto askedAt = std::chrono::steady_clock::now();
        std::this_thread::sleep_for(std::chrono::milliseconds(mb::hostRequestTimeoutMs() + 1000));
        // From a thread other than the one that started the engine and makes the calls, as the app's picker may
        std::thread answering([&] { mb::answerFilePick(engine, pick->id, "/picked/file.txt"); });
        answering.join();
        const auto picked = events.waitForLine("Smoke", "You said: picked", std::chrono::seconds(30));
        const auto took = std::chrono::duration_cast<std::chrono::seconds>(std::chrono::steady_clock::now() - askedAt);
        check(picked && picked->text == "You said: picked [/picked/file.txt]",
              "the script got the path answered " + std::to_string(took.count()) + " s later: \""
                  + (picked ? picked->text : std::string()) + "\"");
    }

    // A newer pick replaces the older, whose script gets none, and an answer to the older is then ignored
    mb::runLua(engine, "Smoke",
               "tempTimer(0, function() send('echo first [' .. invokeFileDialog(true, 'First') .. ']') end)");
    const auto older = events.waitForPick(2, std::chrono::seconds(30));
    mb::runLua(engine, "Smoke",
               "tempTimer(0, function() send('echo second [' .. invokeFileDialog(false, 'Second') .. ']') end)");
    const auto newer = events.waitForPick(3, std::chrono::seconds(30));
    if (check(older && newer && newer->id != older->id && newer->folder,
              "a second pick was asked for while the first waited")) {
        check(events.endedPicks() == std::vector<int64_t>{older->id}, "the app was told the older waits no longer");
        mb::answerFilePick(engine, older->id, "/stale");
        mb::answerFilePick(engine, newer->id, "/second");
        const auto second = events.waitForLine("Smoke", "You said: second", std::chrono::seconds(30));
        check(second && second->text == "You said: second [/second]",
              "the newer got its answer: \"" + (second ? second->text : std::string()) + "\"");
        const auto first = events.waitForLine("Smoke", "You said: first", std::chrono::seconds(30));
        check(first && first->text == "You said: first []",
              "the older got none, not the stale answer: \"" + (first ? first->text : std::string()) + "\"");
        check(events.endedPicks() == std::vector<int64_t>{older->id}, "not of the newer, which it answered");
    }

    // A close while a script waits for a file is refused, as desktop's modal dialog leaves no way to close the
    // profile: closing it would delete the Lua state the script's wait returns into
    mb::runLua(engine, "Smoke",
               "tempTimer(0, function() send('echo kept [' .. invokeFileDialog(true, 'Kept') .. ']') end)");
    const auto kept = events.waitForPick(4, std::chrono::seconds(30));
    const long opensBeforeSwitch = events.count(mb::Event::Kind::profileOpened);
    const size_t refusedBefore = events.statusCount("Smoke", "profile=Smoke not closed");
    if (check(kept.has_value(), "a pick waits as the profile is asked to close")) {
        const std::string closingPicking = mb::closeProfile(engine, "Smoke");
        check(closingPicking.empty(), "closeProfile while it waits: " + said(closingPicking, "asked"));
        const auto notClosed =
            events.waitForStatus("Smoke", "profile=Smoke not closed", std::chrono::seconds(30), refusedBefore + 1);
        check(notClosed.has_value(), "the close was refused: \"" + notClosed.value_or(std::string()) + "\"");
        check(!events.waitFor(mb::Event::Kind::profileClosed, closes + 1, std::chrono::seconds(0)),
              "and the profile stayed open");
        // A switch to another profile closes this one first, which is refused the same way: the switch is called
        // off, not left to happen once the pick is answered and the profile closes
        const std::string switching = mb::openProfile(engine, "Busy", {}, {}, false, false);
        check(switching.empty(), "openProfile Busy in its place while it waits: " + said(switching, "asked"));
        const auto switchRefused =
            events.waitForStatus("Smoke", "profile=Smoke not closed", std::chrono::seconds(30), refusedBefore + 2);
        check(switchRefused.has_value(), "its close for the switch was refused too");
        check(!events.waitForPick(5, std::chrono::seconds(0)) && events.endedPicks().size() == 1,
              "and the pick still waits, unreplaced and not ended");
        mb::answerFilePick(engine, kept->id, "/kept");
        const auto keptLine = events.waitForLine("Smoke", "You said: kept", std::chrono::seconds(30));
        check(keptLine && keptLine->text == "You said: kept [/kept]",
              "the script got its answer in the profile still open: \""
                  + (keptLine ? keptLine->text : std::string()) + "\"");
    }

    const std::string closing = mb::closeProfile(engine, "Smoke");
    check(closing.empty(), "closeProfile: " + said(closing, "closing"));
    const auto closeAsked = std::chrono::steady_clock::now();
    while (!events.waitFor(mb::Event::Kind::profileClosed, closes + 1, std::chrono::seconds(0))
           && std::chrono::steady_clock::now() - closeAsked < std::chrono::seconds(30)) {
        mb::save(engine);
        ++saves;
        std::this_thread::sleep_for(std::chrono::milliseconds(10));
    }
    check(events.waitFor(mb::Event::Kind::profileClosed, ++closes, std::chrono::seconds(0)),
          "the profile closed while saves were asked, " + std::to_string(saves - besideSavesFrom - 1) + " of them");
    check(!events.waitFor(mb::Event::Kind::profileOpened, opensBeforeSwitch + 1, std::chrono::seconds(3)),
          "and Busy, whose switch its refused close called off, did not open in its place");
    const auto closeSaves = events.waitForStatuses("", "save", saves, std::chrono::seconds(30));
    check(closeSaves.size() == saves, "each of the " + std::to_string(saves - besideSavesFrom)
                                          + " saves asked around the close answered once: "
                                          + counted(closeSaves.size(), saves));
    check(std::all_of(closeSaves.cbegin() + std::min(besideSavesFrom, closeSaves.size()), closeSaves.cend(),
                      [](const std::string& answer) { return answer == "saved"; }),
          "and each saved, the close going ahead beside them");

    // A save asked while the last profile closes is answered once the close, which saves it, has ended
    closeAskingSave("Beside");
    check(events.waitFor(mb::Event::Kind::profileClosed, ++closes, std::chrono::seconds(30)), "Beside closed");
    const auto lastSave = events.waitForStatuses("", "save", saves, std::chrono::seconds(30));
    const std::string lastAnswer = lastSave.size() == saves ? lastSave.back() : std::string("(none)");
    check(lastAnswer == "saved" && events.saveAnswerAfter(saves - 1, "closed Beside"),
          "a save asked as it closed answered saved, after the close: " + lastAnswer);
    // With none open, at once
    mb::save(engine);
    ++saves;
    const auto noneOpen = events.saveAnswers();
    check(noneOpen == saves, "a save with every profile closed answered at once: " + counted(noneOpen, saves));

    // Saves asked while a profile loads are answered once the load has ended, as nothing can be saved meanwhile, each
    // once
    events.callOn("Unsaved", "profile=Unsaved loaded", [&] {
        mb::save(engine);
        mb::save(engine);
        mb::save(engine);
        return std::to_string(events.saveAnswers());
    });
    openAlongside("Unsaved");
    saves += 3;
    const auto answersAsLoading = events.waitForCalled(std::chrono::seconds(30));
    const auto loadSaves = events.waitForStatuses("", "save", saves, std::chrono::seconds(30));
    std::this_thread::sleep_for(std::chrono::milliseconds(200));
    const bool eachSaved = loadSaves.size() == saves && events.saveAnswers() == saves
            && std::all_of(loadSaves.cend() - 3, loadSaves.cend(), [](const std::string& answer) { return answer == "saved"; });
    check(answersAsLoading && *answersAsLoading == std::to_string(saves - 3) && eachSaved,
          "three saves asked as Unsaved loaded each answered saved, once the load had ended: "
                  + counted(events.saveAnswers(), saves) + ", "
                  + (answersAsLoading ? *answersAsLoading : std::string("(not asked)")) + " answers as they were asked");

    // A save asked while the last profile closes, whose own save cannot be written, answers that it was not saved
    breakSaves("Unsaved");
    closeAskingSave("Unsaved");
    check(events.waitFor(mb::Event::Kind::profileClosed, ++closes, std::chrono::seconds(30)), "Unsaved closed");
    const auto unsavedSave = events.waitForStatuses("", "save", saves, std::chrono::seconds(30));
    const std::string unsavedAnswer = unsavedSave.size() == saves ? unsavedSave.back() : std::string("(none)");
    check(unsavedAnswer.rfind("not saved: Unsaved closed without its save", 0) == 0,
          "a save asked as a profile closed unsaved answered not saved: " + unsavedAnswer);
    mendSaves("Unsaved");

    // The session that last close leaves, which lists Unsaved still, is the next to open: a start refused, which leaves
    // that list as it was, tells no save of Unsaved again, and one that runs lists only its own pool's closes
    mb::setStartScreenSize(engine, 70000, 25);
    const std::string openedRefused = mb::openProfile(engine, "Smoke", {}, {}, false, true);
    check(openedRefused.empty(), "openProfile Smoke, too wide to start: " + said(openedRefused, "opened"));
    check(events.waitFor(mb::Event::Kind::profileClosed, ++closes, std::chrono::seconds(30)), "its start was refused");
    mb::setStartScreenSize(engine, 0, 0);
    mb::save(engine);
    ++saves;
    const auto afterRefused = events.waitForStatuses("", "save", saves, std::chrono::seconds(30));
    check(afterRefused.size() == saves && afterRefused.back() == "saved",
          "a save after the refused start saved: "
                  + (afterRefused.size() == saves ? afterRefused.back() : counted(afterRefused.size(), saves)));
    openAlongside("Unsaved");
    looseClosesUnsaved("Unsaved");
    check(mb::closeProfile(engine, "Unsaved").empty(), "closeProfile Unsaved");
    check(events.waitFor(mb::Event::Kind::profileClosed, ++closes, std::chrono::seconds(30)), "Unsaved closed again");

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
    check(!events.waitForStatuses("Secure", "profile", 1, std::chrono::seconds(30)).empty(), "Secure began to open");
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

    const char* const probeLoops = std::getenv("PROBE_LOOPS");
    for (int loop = 0, bulk = 0; loop < std::atoi(probeLoops ? probeLoops : "0"); ++loop) {
        report("probe " + std::to_string(loop) + ": Secure opens");
        long closed = events.count(mb::Event::Kind::profileClosed);
        const std::string secureAgain = mb::openProfile(engine, "Secure", {}, {}, true, false);
        check(secureAgain.empty(), "probe: openProfile Secure: " + said(secureAgain, "opened"));
        std::this_thread::sleep_for(std::chrono::seconds(5));
        mb::closeProfile(engine, "Secure");
        check(events.waitFor(mb::Event::Kind::profileClosed, closed + 1, std::chrono::seconds(120)), "probe: Secure closed");
        report("probe " + std::to_string(loop) + ": Last opens");
        openAlongside("Last");
        addAliases("Last", bulk, 3000);
        mb::save(engine);
        mb::save(engine);
        saves += 2;
        const long opens = events.count(mb::Event::Kind::profileOpened);
        report("probe " + std::to_string(loop) + ": Smoke opens as Last closes");
        const std::string again = mb::openProfile(engine, "Smoke", {}, {}, false, false);
        check(again.empty(), "probe: openProfile Smoke: " + said(again, "opened"));
        check(events.waitFor(mb::Event::Kind::profileOpened, opens + 1, std::chrono::seconds(120)), "probe: opened");
        mb::runLua(engine, "Smoke", "tempTimer(0, function() end)");
        check(events.waitForStatuses("", "save", saves, std::chrono::seconds(120)).size() >= saves, "probe: saves answered");
        closed = events.count(mb::Event::Kind::profileClosed);
        const std::string closing = mb::closeProfile(engine, "Smoke");
        check(closing.empty(), "probe: closeProfile Smoke: " + said(closing, "closing"));
        check(events.waitFor(mb::Event::Kind::profileClosed, closed + 1, std::chrono::seconds(120)), "probe: Smoke closed");
    }

    // Each save asked as the engine stops is answered once: one still waiting when the engine's thread ends its
    // event loop answers not saved, else it runs and is answered by its end, which the stop waits for. Which of
    // them is Qt's to settle; the many aliases make the first mostly outlast the second's call, else they are tried
    // again
    openAlongside("Last");
    int lastAliases = 0;
    addAliases("Last", lastAliases, 3000);
    bool waitedAtStop = false;
    for (tries = 0; !waitedAtStop && tries < 5; ++tries) {
        mb::save(engine);
        mb::save(engine);
        saves += 2;
        waitedAtStop = events.saveAnswers() < saves - 1;
        if (!waitedAtStop) {
            events.waitForStatuses("", "save", saves, std::chrono::seconds(30));
            addAliases("Last", lastAliases, lastAliases * 2);
        }
    }
    check(waitedAtStop, "a save waited behind another as the engine was stopped" + inTries(tries, lastAliases));
    // A stop while a script waits for a file ends its wait
    const long opensBeforeReopen = events.count(mb::Event::Kind::profileOpened);
    const std::string reopened = mb::openProfile(engine, "Smoke", {}, {}, false, false);
    check(reopened.empty(), "openProfile Smoke again: " + said(reopened, "opened"));
    check(events.waitFor(mb::Event::Kind::profileOpened, opensBeforeReopen + 1, std::chrono::seconds(30)),
          "profileOpened arrived for it");
    events.countPicksFromHere();
    mb::runLua(engine, "Smoke", "tempTimer(0, function() invokeFileDialog(true, 'Never answered') end)");
    const auto stopped = events.waitForPick(1, std::chrono::seconds(30));
    check(stopped.has_value(), "a pick waits as the engine stops");
    // A pick asked once the stop has begun, by the sysExitEvent the stop's close sends, returns none at once, asking
    // the app nothing
    const std::string onExit = mb::runLua(
        engine, "Smoke",
        "registerAnonymousEventHandler('sysExitEvent', function() "
        "echo('picked at exit [' .. invokeFileDialog(true, 'At exit') .. ']\\n') end)");
    check(onExit.empty(), "runLua, a pick at exit: " + said(onExit, "ran"));

    mb::stop(engine);
    const auto atStop = events.waitForStatuses("", "save", saves, std::chrono::seconds(0));
    check(atStop.size() == saves && atStop[saves - 2] == "saved"
                  && (atStop[saves - 1] == "saved" || atStop[saves - 1] == "not saved: closing"),
          "the running save answered saved, and the one waiting saved or not saved: closing: "
                  + counted(atStop.size(), saves)
                  + (atStop.size() < 2 ? std::string() : ", the last two " + atStop[atStop.size() - 2] + " | " + atStop.back()));
    if (atStop.size() == saves) {
        report("the save that waited at the stop " + std::string(atStop.back() == "saved" ? "ran before it" : "did not run")
               + ": " + atStop.back());
    }
    report("engine stopped");
    const auto ended = events.endedPicks();
    check(stopped && std::find(ended.begin(), ended.end(), stopped->id) != ended.end(),
          "the app was told the stop ended its wait");
    const auto atExit = events.waitForPick(2, std::chrono::seconds(0));
    check(!atExit, "a pick asked as the engine stopped never reached the app: \""
                       + (atExit ? atExit->title : std::string()) + "\"");
    const auto pickedAtExit = events.waitForLine("Smoke", "picked at exit", std::chrono::seconds(0));
    check(pickedAtExit && pickedAtExit->text == "picked at exit []",
          "and its script got none: \"" + (pickedAtExit ? pickedAtExit->text : std::string()) + "\"");
    report(failures ? "engine smoke test FAILED" : "engine smoke test passed");
    return failures ? 1 : 0;
}
