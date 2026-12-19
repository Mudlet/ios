#include "EngineThread.h"

#include <QCoreApplication>
#include <QGuiApplication>
#include <QMetaObject>
#include <QtPlugin>

#include <future>

#ifdef QT_STATIC
// Qt for iOS is static: the platform -platform names must be linked in, and Q_IMPORT_PLUGIN's reference is what keeps
// the linker from dropping it. Not Qt's own CMake plugin import, which an Xcode app linking the engine never runs.
Q_IMPORT_PLUGIN(QOffscreenIntegrationPlugin)
#endif
#ifdef Q_OS_IOS
// The rest of Qt for iOS's plugins the engine uses, each of which Qt finds by its static import alone: TLS for games
// and https, sound (FFmpeg's, which plays the Ogg, Opus and WebM that Darwin's cannot), scripts' text to speech, and the
// image formats labels show beyond PNG
Q_IMPORT_PLUGIN(QSecureTransportBackend)
Q_IMPORT_PLUGIN(QFFmpegMediaPlugin)
Q_IMPORT_PLUGIN(QTextToSpeechDarwinPlugin)
Q_IMPORT_PLUGIN(QJpegPlugin)
Q_IMPORT_PLUGIN(QGifPlugin)
Q_IMPORT_PLUGIN(QSvgPlugin)
#endif

struct EngineThread::Private
{
    QGuiApplication* app = nullptr;
};

EngineThread::EngineThread(const std::function<Owned()>& setUp)
: d(std::make_unique<Private>())
{
    std::promise<void> ready;
    auto started = ready.get_future();
    mThread = std::thread([this, &setUp, &ready] {
        // QGuiApplication keeps references to both for its whole life, and takes the arguments it reads out of them,
        // so each start has its own
        char arg0[] = "Mudlet";
        char arg1[] = "-platform";
        char arg2[] = "offscreen";
        int argc = 3;
        char* argv[] = {arg0, arg1, arg2, nullptr};
        mId = std::this_thread::get_id();
        QGuiApplication app(argc, argv);
        d->app = &app;
        Owned owned = setUp();
        ready.set_value();
        app.exec();
        // Before the application, as the engine saves its profiles as it goes, running an event loop of its own
        owned.reset();
        d->app = nullptr;
    });
    // Also what makes mId and d->app, written on Qt's thread, safe to read here and on any thread this one hands to
    started.wait();
}

EngineThread::~EngineThread()
{
    // quit() ends every event loop running then, and the engine's own on the way out still run after it
    post([] {
        QCoreApplication::quit();
    });
    mThread.join();
}

void EngineThread::post(std::function<void()> work)
{
    QMetaObject::invokeMethod(d->app, std::move(work), Qt::QueuedConnection);
}

void EngineThread::call(const std::function<void()>& work)
{
    if (onEngineThread()) {
        work();
        return;
    }
    QMetaObject::invokeMethod(d->app, work, Qt::BlockingQueuedConnection);
}
