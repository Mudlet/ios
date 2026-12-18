#pragma once

#include <functional>
#include <memory>
#include <thread>

// Qt and the engine on a thread of their own in the app's process. iOS gives an app one process, and UIKit its main
// thread, so Qt cannot have either: QGuiApplication is made here with the offscreen platform, which needs no UIKit, and
// its event loop runs on this thread for the engine's sockets, timers and Lua (docs/architecture.md, "The engine's
// thread").
//
// Nothing of Qt that keeps per-thread data (a QObject, a QTimer, a QEventLoop) may be made on another thread before
// this starts: Qt takes the first thread that does for its main thread, and its application then belongs elsewhere.
class EngineThread
{
public:
    // What setUp made, kept until Qt's event loop has ended, then destroyed on Qt's thread before the application
    using Owned = std::shared_ptr<void>;

    // Starts the thread and Qt on it, then runs setUp there, returning once setUp has returned. One per process, as
    // Qt allows one application.
    explicit EngineThread(const std::function<Owned()>& setUp);
    // Ends Qt's event loop, as a quit does, destroys what setUp made and the application on Qt's thread, and joins it.
    // Not from Qt's thread.
    ~EngineThread();
    EngineThread(const EngineThread&) = delete;
    EngineThread& operator=(const EngineThread&) = delete;

    // Runs work on Qt's thread, in the order posted, without waiting for it
    void post(std::function<void()> work);
    // Runs work on Qt's thread and waits for it to return; on Qt's thread, runs it at once
    void call(const std::function<void()>& work);
    bool onEngineThread() const { return std::this_thread::get_id() == mId; }

private:
    struct Private;
    std::unique_ptr<Private> d;
    std::thread mThread;
    std::thread::id mId;
};
