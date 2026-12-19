#include "EngineSmoke.h"

#include "EngineThread.h"
#include "IEngine.h"
#include "IEngineHost.h"
#include "MudletEngine.h"
#include "NullFrontend.h"

#include <QUrl>

#include <algorithm>

#include <chrono>
#include <condition_variable>
#include <cstdlib>
#include <mutex>
#include <optional>
#include <vector>

namespace {

struct Line
{
    QString text;
    QList<ColorRun> runs;
    bool onEngineThread = false;
};

// What the profile shows, kept for the test's thread to wait on
class SmokeFrontend : public NullFrontend
{
public:
    explicit SmokeFrontend(const EngineThread* const* qt)
    : mQt(qt)
    {}

    void line(const QString& text, const QList<ColorRun>& runs, bool, qint64, qint64) override
    {
        const std::lock_guard lock(mMutex);
        mLines.push_back({text, runs, *mQt && (*mQt)->onEngineThread()});
        mChanged.notify_all();
    }

    // A line not yet ended by the next, as a prompt or the last line the game sent so far
    void tail(const QString& text, const QList<ColorRun>& runs, bool, qint64) override
    {
        const std::lock_guard lock(mMutex);
        mTail = Line{text, runs, *mQt && (*mQt)->onEngineThread()};
        mChanged.notify_all();
    }

    void closed()
    {
        const std::lock_guard lock(mMutex);
        mClosed = true;
        mChanged.notify_all();
    }

    bool waitForClosed(std::chrono::seconds timeout)
    {
        std::unique_lock lock(mMutex);
        return mChanged.wait_for(lock, timeout, [this] {
            return mClosed;
        });
    }

    void status(const QString& key, const QString& value) override
    {
        const std::lock_guard lock(mMutex);
        mStatuses.push_back(key + QLatin1Char('=') + value);
        mChanged.notify_all();
    }

    // The first line whose text starts with prefix, or the tail if it does, waiting up to timeout for it
    std::optional<Line> waitForLine(const QString& prefix, std::chrono::seconds timeout)
    {
        std::unique_lock lock(mMutex);
        std::optional<Line> found;
        mChanged.wait_for(lock, timeout, [&] {
            for (const auto& line : mLines) {
                if (line.text.startsWith(prefix)) {
                    found = line;
                    return true;
                }
            }
            if (mTail && mTail->text.startsWith(prefix)) {
                found = mTail;
                return true;
            }
            return false;
        });
        return found;
    }

    QStringList texts()
    {
        const std::lock_guard lock(mMutex);
        QStringList texts;
        for (const auto& line : mLines) {
            texts << line.text;
        }
        if (mTail) {
            texts << QStringLiteral("(tail) ") + mTail->text;
        }
        return texts;
    }

    QStringList statuses()
    {
        const std::lock_guard lock(mMutex);
        return mStatuses;
    }

private:
    const EngineThread* const* mQt;
    std::mutex mMutex;
    std::condition_variable mChanged;
    std::vector<Line> mLines;
    std::optional<Line> mTail;
    QStringList mStatuses;
    bool mClosed = false;
};

class SmokeHost : public IEngineHost
{
public:
    explicit SmokeHost(const EngineThread* const* qt)
    : frontend(qt)
    {}

    IFrontend* profileOpened(const QString&, IEngine* opened, ProfileState, bool) override
    {
        session = opened;
        return &frontend;
    }
    void profileState(const QString&, ProfileState) override {}
    void profilePasswordGiven(const QString&, bool) override {}
    void profileClosed(const QString&) override
    {
        session = nullptr;
        frontend.closed();
    }
    void profilesChanged() override {}
    void engineStatus(const QString&, const QString&) override {}
    IFrontend* controlFrontend() override { return &control; }
    QString clipboardText() override { return {}; }
    void setClipboardText(const QString&) override {}
    QString pickFile(bool, const QString&, const QString&) override { return {}; }
    bool openWebPage(const QUrl&) override { return false; }
    bool speakForScripts(const QString&) override { return false; }

    SmokeFrontend frontend;
    NullFrontend control;
    // Read and written on Qt's thread only
    IEngine* session = nullptr;
};

} // namespace

int runEngineSmoke(const std::string& host, int port, const std::string& configDir,
                   const std::function<void(const std::string&)>& report)
{
    int failures = 0;
    auto check = [&](bool ok, const QString& what) {
        report(std::string(ok ? "ok: " : "FAILED: ") + what.toStdString());
        failures += ok ? 0 : 1;
        return ok;
    };
    // MudletEngine reads these as it is made, on Qt's thread
    setenv("MUDLET_CONFIG_DIR", (configDir + "/mudlet").c_str(), 1);
    setenv("MUDLET_ENGINE_STATE", (configDir + "/engine-session.json").c_str(), 1);

    const EngineThread* qtSeen = nullptr;
    SmokeHost smokeHost(&qtSeen);
    MudletEngine* engine = nullptr;
    {
        EngineThread qt([&] {
            auto made = std::make_shared<MudletEngine>(&smokeHost);
            engine = made.get();
            return EngineThread::Owned(made);
        });
        qtSeen = &qt;
        report("engine started on its own thread");

        const QString name = QStringLiteral("Smoke");
        QString saved, opened;
        qt.call([&] {
            Profile profile;
            profile.name = name;
            profile.host = QString::fromStdString(host);
            profile.port = port;
            saved = engine->saveProfile(profile);
            opened = engine->openProfile(name, {}, true, false);
        });
        check(saved.isEmpty(), QStringLiteral("saveProfile: %1").arg(saved.isEmpty() ? QStringLiteral("saved") : saved));
        check(opened.isEmpty(), QStringLiteral("openProfile: %1").arg(opened.isEmpty() ? QStringLiteral("opened") : opened));

        const auto red = smokeHost.frontend.waitForLine(QStringLiteral("Red bold"), std::chrono::seconds(60));
        if (check(red.has_value(), QStringLiteral("the game's banner arrived"))) {
            check(red->text == QStringLiteral("Red bold normal green"), QStringLiteral("its text: \"%1\"").arg(red->text));
            const bool boldRed = !red->runs.isEmpty() && red->runs[0].start == 0 && red->runs[0].length == 8
                    && red->runs[0].fg != -1 && (red->runs[0].attributes & ColorRun::bold);
            check(boldRed, QStringLiteral("\"Red bold\" is one bold run of a colour (%1 runs)").arg(red->runs.size()));
            const bool green = std::any_of(red->runs.cbegin(), red->runs.cend(), [](const ColorRun& run) {
                return run.start == 16 && run.length == 5 && run.fg != -1 && !(run.attributes & ColorRun::bold);
            });
            check(green, QStringLiteral("\"green\" is a run of a colour, not bold"));
            check(red->onEngineThread, QStringLiteral("the line came on the engine's thread"));
        }

        bool sent = false;
        qt.call([&] {
            if (smokeHost.session) {
                smokeHost.session->send(QStringLiteral("echo smoke"));
                sent = true;
            }
        });
        check(sent, QStringLiteral("the profile has a session to send through"));
        const auto answer = smokeHost.frontend.waitForLine(QStringLiteral("You said:"), std::chrono::seconds(30));
        check(answer.has_value() && answer->text == QStringLiteral("You said: smoke"),
              QStringLiteral("the game answered the command: \"%1\"").arg(answer ? answer->text : QString()));
        if (!answer) {
            report("the lines shown: " + smokeHost.frontend.texts().join(QStringLiteral(" | ")).toStdString());
        }
        check(smokeHost.frontend.statuses().contains(QStringLiteral("connection=connected")),
              QStringLiteral("the connection reported connected"));

        QString closing;
        qt.call([&] {
            closing = engine->closeProfile(name);
        });
        check(closing.isEmpty(), QStringLiteral("closeProfile: %1").arg(closing.isEmpty() ? QStringLiteral("closing") : closing));
        check(smokeHost.frontend.waitForClosed(std::chrono::seconds(30)), QStringLiteral("the profile closed"));
    }
    report("engine stopped");
    report(failures ? "engine smoke test FAILED" : "engine smoke test passed");
    return failures ? 1 : 0;
}
