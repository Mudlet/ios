#include "MudletBridge.h"

#include "EngineThread.h"
#include "IEngine.h"
#include "IEngineHost.h"
#include "MudletEngine.h"
#include "NullFrontend.h"

#include <QDateTime>
#include <QEventLoop>
#include <QMetaObject>
#include <QString>
#include <QTimer>
#include <QUrl>
#include <QVariant>

#include <algorithm>
#include <atomic>
#include <array>
#include <condition_variable>
#include <cstdlib>
#include <deque>
#include <functional>
#include <limits>
#include <map>
#include <memory>
#include <mutex>
#include <thread>
#include <variant>

namespace mudlet_bridge {

namespace {

std::string utf8(const QString& text)
{
    return text.toStdString();
}

QString qt(const std::string& text)
{
    return QString::fromStdString(text);
}

std::vector<ColorRun> runsOf(const QList<::ColorRun>& runs)
{
    std::vector<ColorRun> out;
    out.reserve(runs.size());
    for (const auto& run : runs) {
        out.push_back({run.start, run.length, run.fg, run.bg, run.attributes, run.link});
    }
    return out;
}

std::vector<std::string> textsOf(const QStringList& texts)
{
    std::vector<std::string> out;
    out.reserve(texts.size());
    for (const auto& text : texts) {
        out.push_back(utf8(text));
    }
    return out;
}

void flatten(const QList<::BarButton>& buttons, int32_t parent, std::vector<BarButton>& out)
{
    for (const auto& button : buttons) {
        out.push_back({button.id, utf8(button.name), utf8(button.icon), utf8(button.styleSheet), button.pushDown,
                       button.checked, button.menu, parent});
        flatten(button.children, int32_t(out.size() - 1), out);
    }
}

Size sizeOf(const QSize& size)
{
    return {size.width(), size.height()};
}

Rect rectOf(const QRect& rect)
{
    return {rect.x(), rect.y(), rect.width(), rect.height()};
}

ScriptWindow windowOf(const ScriptWindowInfo& w)
{
    ScriptWindow out;
    out.name = utf8(w.name);
    out.kind = utf8(w.kind);
    out.parent = utf8(w.parent);
    out.parentKind = utf8(w.parentKind);
    out.geometry = rectOf(w.geometry);
    out.visible = w.visible;
    out.shown = w.shown;
    out.stackOrder = w.stackOrder;
    out.background = w.background;
    out.backgroundAlpha = w.backgroundAlpha;
    out.fontFamily = utf8(w.fontFamily);
    out.fontSize = w.fontSize;
    out.inDock = w.inDock;
    if (w.dock) {
        out.hasDock = true;
        out.dock = {w.dock->autoDock, utf8(w.dock->area), w.dock->floating, utf8(w.dock->title)};
    }
    if (w.console) {
        out.hasConsole = true;
        out.console = {w.console->scrolledBackTo.has_value(), w.console->scrolledBackTo.value_or(0), w.console->columns,
                       w.console->rows, w.console->scrollBar, w.console->timeStamps};
    }
    if (w.frameTabs) {
        out.hasFrameTabs = true;
        out.frameTabs = {textsOf(w.frameTabs->pages), textsOf(w.frameTabs->titles), w.frameTabs->current};
    }
    out.styleSheet = utf8(w.styleSheet);
    out.packages = textsOf(w.packages);
    out.mobile = w.mobile;
    return out;
}

Label labelOf(const LabelInfo& l)
{
    Label out;
    out.name = utf8(l.name);
    out.text = utf8(l.text);
    out.image = utf8(l.image);
    out.svg = l.svg;
    out.svgTint = l.svgTint;
    out.svgTintAlpha = l.svgTintAlpha;
    out.svgRotation = l.svgRotation;
    out.svgShearX = l.svgShearX;
    out.svgShearY = l.svgShearY;
    out.movie = utf8(l.movie);
    out.moviePaused = l.moviePaused;
    out.movieFrame = l.movieFrame;
    out.movieSpeed = l.movieSpeed;
    out.movieSize = sizeOf(l.movieSize);
    out.toolTip = utf8(l.toolTip);
    out.clickThrough = l.clickThrough;
    out.accessibleName = utf8(l.accessibleName);
    out.accessibleButton = l.accessibleButton;
    out.liveRegion = utf8(l.liveRegion);
    if (l.accessibleValue) {
        out.hasAccessibleValue = true;
        out.accessibleValue = {l.accessibleValue->value, l.accessibleValue->min, l.accessibleValue->max};
    }
    out.styleSheet = utf8(l.styleSheet);
    return out;
}

WindowText windowTextOf(const ::WindowText& text)
{
    WindowText out{text.lineCount, text.first, {}};
    out.rows.reserve(text.rows.size());
    for (const auto& row : text.rows) {
        out.rows.push_back({utf8(row.text), runsOf(row.runs), row.prompt, row.wrapped});
    }
    return out;
}

void flatten(const QVariant& value, std::string key, int32_t parent, VariantMap& out)
{
    VariantNode node;
    node.key = std::move(key);
    node.parent = parent;
    switch (value.typeId()) {
    case QMetaType::Bool:
        node.kind = VariantNode::Kind::boolean;
        node.boolean = value.toBool();
        break;
    case QMetaType::Int:
    case QMetaType::UInt:
    case QMetaType::LongLong:
    case QMetaType::ULongLong:
        node.kind = VariantNode::Kind::integer;
        node.integer = value.toLongLong();
        break;
    case QMetaType::Double:
    case QMetaType::Float:
        node.kind = VariantNode::Kind::real;
        node.real = value.toDouble();
        break;
    case QMetaType::QStringList:
    case QMetaType::QVariantList:
        node.kind = VariantNode::Kind::list;
        break;
    case QMetaType::QVariantMap:
        node.kind = VariantNode::Kind::map;
        break;
    default:
        node.string = utf8(value.toString());
        break;
    }
    out.push_back(std::move(node));
    const auto index = int32_t(out.size() - 1);
    if (out.back().kind == VariantNode::Kind::list) {
        for (const auto& member : value.toList()) {
            flatten(member, {}, index, out);
        }
    } else if (out.back().kind == VariantNode::Kind::map) {
        const QVariantMap members = value.toMap();
        for (auto it = members.cbegin(); it != members.cend(); ++it) {
            flatten(it.value(), utf8(it.key()), index, out);
        }
    }
}

VariantMap nodesOf(const QVariantMap& map)
{
    VariantMap out;
    for (auto it = map.cbegin(); it != map.cend(); ++it) {
        flatten(it.value(), utf8(it.key()), -1, out);
    }
    return out;
}

// A node's members by their parent, from -1; one that does not name a node before it is left out, so that no node
// can be its own member
std::vector<std::vector<size_t>> membersOf(const VariantMap& nodes)
{
    std::vector<std::vector<size_t>> members(nodes.size() + 1);
    for (size_t i = 0; i < nodes.size(); ++i) {
        const int32_t parent = nodes[i].parent;
        if (parent >= -1 && parent < int32_t(i)) {
            members[size_t(parent + 1)].push_back(i);
        }
    }
    return members;
}

QVariant variantOf(const VariantMap& nodes, const std::vector<std::vector<size_t>>& members, size_t index);

QVariantMap mapOf(const VariantMap& nodes, const std::vector<std::vector<size_t>>& members, int32_t parent)
{
    QVariantMap map;
    for (const size_t member : members[size_t(parent + 1)]) {
        map.insert(qt(nodes[member].key), variantOf(nodes, members, member));
    }
    return map;
}

QVariant variantOf(const VariantMap& nodes, const std::vector<std::vector<size_t>>& members, size_t index)
{
    const VariantNode& node = nodes[index];
    switch (node.kind) {
    case VariantNode::Kind::boolean:
        return node.boolean;
    case VariantNode::Kind::integer:
        if (node.integer >= std::numeric_limits<int>::min() && node.integer <= std::numeric_limits<int>::max()) {
            return int(node.integer);
        }
        return qlonglong(node.integer);
    case VariantNode::Kind::real:
        return node.real;
    case VariantNode::Kind::string:
        return qt(node.string);
    case VariantNode::Kind::list: {
        QVariantList list;
        for (const size_t member : members[index + 1]) {
            list.append(variantOf(nodes, members, member));
        }
        return list;
    }
    case VariantNode::Kind::map:
        return mapOf(nodes, members, int32_t(index));
    }
    return {};
}

QVariantMap variantMapOf(const VariantMap& nodes)
{
    return mapOf(nodes, membersOf(nodes), -1);
}

IEngine::ScriptItemKind scriptKind(int32_t kind)
{
    return IEngine::ScriptItemKind(std::clamp(kind, 0, int32_t(IEngine::ScriptItemKind::button)));
}

ErrorConsoleEntry entryOf(const ::ErrorConsoleEntry& e)
{
    return {e.n, e.at, e.debug, utf8(e.object), utf8(e.function), utf8(e.event), utf8(e.message), utf8(e.kind), e.item,
            e.line};
}

Point pointOf(const QPointF& point)
{
    return {point.x(), point.y()};
}

QPointF qtPoint(const Point& point)
{
    return {point.x, point.y};
}

::PointerEvent pointerOf(const PointerEvent& event)
{
    ::PointerEvent out;
    out.type = ::PointerEvent::Type(event.type);
    out.position = qtPoint(event.position);
    out.button = event.button;
    out.buttons = event.buttons;
    out.modifiers = event.modifiers;
    out.wheelY = event.wheelY;
    return out;
}

MapFrame mapFrameOf(const ::MapFrame& frame)
{
    MapFrame out;
    out.png.assign(frame.png.cbegin(), frame.png.cend());
    out.size = sizeOf(frame.size);
    out.viewOnly = frame.viewOnly;
    if (frame.view) {
        const MapViewInfo& view = *frame.view;
        out.hasView = true;
        out.view = {view.area, utf8(view.areaName), view.level, view.zoom, view.minZoom, view.maxZoom, view.following,
                    view.playerRoom, view.roomSize, view.moved, {}, {view.levels.cbegin(), view.levels.cend()}};
        for (const auto& room : view.rooms) {
            out.view.rooms.push_back({room.id, pointOf(room.position), utf8(room.name)});
        }
    }
    for (const auto& line : frame.info.lines) {
        out.info.lines.push_back({utf8(line.text), line.bold, line.italic, utf8(line.color)});
    }
    out.info.background = utf8(frame.info.background);
    out.info.backgroundAlpha = frame.info.backgroundAlpha;
    return out;
}

RoomDetails roomDetailsOf(const ::RoomDetails& room)
{
    RoomDetails out{room.id, utf8(room.name), room.areaId, utf8(room.area), room.x, room.y, room.z, room.steps, {},
                    utf8(room.symbol), room.env, utf8(room.color), room.weight, room.locked};
    for (const auto& exit : room.exits) {
        out.exits.push_back({utf8(exit.direction), exit.to, utf8(exit.toName), exit.locked});
    }
    return out;
}

IEngine::MapTarget mapTargetOf(int32_t map)
{
    return map == 1 ? IEngine::MapTarget::app : IEngine::MapTarget::mapper;
}


// What one profile, or the engine with none, shows, as events. The IFrontend calls this slice of the bridge does not
// carry yet are NullFrontend's, which show nothing.
class BridgeFrontend : public NullFrontend
{
public:
    BridgeFrontend(EventSink sink, void* context, std::string profile)
    : mSink(sink)
    , mContext(context)
    , mProfile(std::move(profile))
    {}

    void line(const QString& text, const QList<::ColorRun>& runs, bool isPrompt, qint64 time, qint64 lineId) override
    {
        Event event = make(Event::Kind::line);
        event.text = utf8(text);
        event.runs = runsOf(runs);
        event.flag = isPrompt;
        event.time = time;
        event.lineId = lineId;
        deliver(event);
    }

    void lineUpdated(qint64 lineId, const QString& text, const QList<::ColorRun>& runs, bool isPrompt, bool deleted) override
    {
        Event event = make(Event::Kind::lineUpdated);
        event.lineId = lineId;
        event.text = utf8(text);
        event.runs = runsOf(runs);
        event.flag = isPrompt;
        event.flag2 = deleted;
        deliver(event);
    }

    void tail(const QString& text, const QList<::ColorRun>& runs, bool isPrompt, qint64 time) override
    {
        Event event = make(Event::Kind::tail);
        event.text = utf8(text);
        event.runs = runsOf(runs);
        event.flag = isPrompt;
        event.time = time;
        deliver(event);
    }

    void cleared() override { deliver(make(Event::Kind::cleared)); }

    void notify(const QString& title, const QString& text, int expireMs) override
    {
        Event event = make(Event::Kind::notify);
        event.key = utf8(title);
        event.text = utf8(text);
        event.number = expireMs;
        deliver(event);
    }

    void status(const QString& key, const QString& value) override
    {
        Event event = make(Event::Kind::status);
        event.key = utf8(key);
        event.text = utf8(value);
        deliver(event);
    }

    void hiddenInput(bool wanted) override
    {
        Event event = make(Event::Kind::hiddenInput);
        event.flag = wanted;
        deliver(event);
    }

    void history(const QStringList& lines) override
    {
        Event event = make(Event::Kind::history);
        event.texts = textsOf(lines);
        deliver(event);
    }

    void commandLine(const QString& text) override
    {
        Event event = make(Event::Kind::commandLine);
        event.text = utf8(text);
        deliver(event);
    }

    void announce(const QString& text, bool assertive) override
    {
        Event event = make(Event::Kind::announce);
        event.text = utf8(text);
        event.flag = assertive;
        deliver(event);
    }

    void attention(int ms) override
    {
        Event event = make(Event::Kind::attention);
        event.number = ms;
        deliver(event);
    }

    void moveTypedLine() override { deliver(make(Event::Kind::moveTypedLine)); }

    void linksChanged(const QList<int>& ids) override
    {
        Event event = make(Event::Kind::linksChanged);
        event.ids.assign(ids.cbegin(), ids.cend());
        deliver(event);
    }

    void buttonBars(const QList<::ButtonBar>& bars) override
    {
        Event event = make(Event::Kind::buttonBars);
        for (const auto& bar : bars) {
            ButtonBar out{bar.id, utf8(bar.name), utf8(bar.styleSheet), utf8(bar.place), bar.vertical, bar.columns,
                          bar.fillerOffset, {}};
            flatten(bar.buttons, -1, out.buttons);
            event.bars.push_back(std::move(out));
        }
        deliver(event);
    }

    void commands(const QList<AddonCommandInfo>& commands) override
    {
        Event event = make(Event::Kind::commands);
        for (const auto& c : commands) {
            event.commands.push_back({c.id, utf8(c.package), utf8(c.name), utf8(c.icon), utf8(c.tooltip),
                                      utf8(c.menuPath), utf8(c.shortcut), c.onMenu, c.onToolbar, c.enabled,
                                      c.checkable, c.checked, c.pinned, c.pulse});
        }
        deliver(event);
    }

    void keyBindings(const QList<::KeyBinding>& bindings) override
    {
        Event event = make(Event::Kind::keyBindings);
        for (const auto& binding : bindings) {
            event.bindings.push_back({binding.key, binding.modifiers});
        }
        deliver(event);
    }

    void windows(const QList<ScriptWindowInfo>& windows, const QList<LabelInfo>& labels,
                 const QList<TextBoxInfo>& textBoxes) override
    {
        Event event = make(Event::Kind::windows);
        for (const auto& window : windows) {
            event.windows.push_back(windowOf(window));
        }
        for (const auto& label : labels) {
            event.labels.push_back(labelOf(label));
        }
        for (const auto& box : textBoxes) {
            event.textBoxes.push_back({utf8(box.name), utf8(box.text), box.readOnly, utf8(box.placeholder),
                                       utf8(box.styleSheet), box.tabMovesFocus});
        }
        deliver(event);
    }

    void windowText(const QString& window, const ::WindowText& text) override
    {
        Event event = make(Event::Kind::windowText);
        event.key = utf8(window);
        event.windowText = windowTextOf(text);
        deliver(event);
    }

    void mainArea(const ::MainArea& area) override
    {
        Event event = make(Event::Kind::mainArea);
        event.mainArea = {sizeOf(area.size), sizeOf(area.grid), rectOf(area.textRect), area.borderColor, area.adaptive,
                          {}};
        for (const auto& look : area.looks) {
            event.mainArea.looks.push_back({utf8(look.look), textsOf(look.packages), look.mobile});
        }
        deliver(event);
    }

    void windowCommandLine(const QString& name, const QString& text) override
    {
        Event event = make(Event::Kind::windowCommandLine);
        event.key = utf8(name);
        event.text = utf8(text);
        deliver(event);
    }

    void packagesChanged() override { deliver(make(Event::Kind::packagesChanged)); }

    void packageInstalled(const QString& path, PackageInstallResult result, const QString& error) override
    {
        Event event = make(Event::Kind::packageInstalled);
        event.key = utf8(path);
        event.state = int32_t(result);
        event.text = utf8(error);
        deliver(event);
    }

    void errorConsoleEntry(const ::ErrorConsoleEntry& entry) override
    {
        Event event = make(Event::Kind::errorConsoleEntry);
        event.errorEntry = entryOf(entry);
        deliver(event);
    }

    void errorConsoleCleared() override { deliver(make(Event::Kind::errorConsoleCleared)); }

    void scriptsStopped(bool stopped) override
    {
        Event event = make(Event::Kind::scriptsStopped);
        event.flag = stopped;
        deliver(event);
    }

    void map(const std::optional<::MapFrame>& frame) override { deliverMap(Event::Kind::map, frame); }

    void appMap(const std::optional<::MapFrame>& frame) override { deliverMap(Event::Kind::appMap, frame); }

    void mapDownload(const ::MapDownload& download) override
    {
        Event event = make(Event::Kind::mapDownload);
        event.mapDownload = {download.offered, utf8(download.host), int32_t(download.state), utf8(download.label),
                             download.value, download.maximum, download.cancelable, utf8(download.error)};
        deliver(event);
    }

    void mapFile(const ::MapFile& file) override
    {
        Event event = make(Event::Kind::mapFile);
        event.mapFile = {int32_t(file.operation), int32_t(file.state), utf8(file.label), file.value, file.maximum,
                         file.cancelable, utf8(file.error)};
        deliver(event);
    }

    void sounds(const ::Sounds& sounds) override
    {
        Event event = make(Event::Kind::sounds);
        event.sounds = {sounds.played, sounds.scriptsMuted, sounds.gameMuted};
        deliver(event);
    }

    void secureOffer(bool offered) override
    {
        Event event = make(Event::Kind::secureOffer);
        event.flag = offered;
        deliver(event);
    }

    void certificateRefused(const std::optional<RefusedCertificate>& certificate) override
    {
        Event event = make(Event::Kind::certificateRefused);
        if (certificate) {
            event.flag = true;
            Certificate& out = event.certificate;
            out.issuedTo = utf8(certificate->issuedTo);
            out.issuer = utf8(certificate->issuer);
            out.hasExpires = certificate->expires.isValid();
            out.expires = out.hasExpires ? certificate->expires.toMSecsSinceEpoch() : 0;
            out.serial = utf8(certificate->serial);
            out.expired = certificate->expired;
            out.selfSigned = certificate->selfSigned;
            out.others = certificate->others;
            out.errors = textsOf(certificate->errors);
        }
        deliver(event);
    }

    void replayRecording(bool recording, const QString& file) override
    {
        Event event = make(Event::Kind::replayRecording);
        event.flag = recording;
        event.text = utf8(file);
        deliver(event);
    }

    void replay(const ::Replay& replay) override
    {
        Event event = make(Event::Kind::replay);
        event.replay = {replay.playing, replay.paused, replay.speed};
        deliver(event);
    }

private:
    void deliverMap(Event::Kind kind, const std::optional<::MapFrame>& frame) const
    {
        Event event = make(kind);
        if (frame) {
            event.flag = true;
            event.mapFrame = mapFrameOf(*frame);
        }
        deliver(event);
    }

    Event make(Event::Kind kind) const
    {
        Event event;
        event.kind = kind;
        event.profile = mProfile;
        return event;
    }

    void deliver(const Event& event) const { mSink(mContext, &event); }

    EventSink mSink;
    void* mContext;
    std::string mProfile;
};

// The host requests of scripts, from the engine's thread, waiting for the app's thread to answer them in order. The
// engine's thread waits in an event loop of its own, not a lock: the answer may call into the engine, which that loop
// then serves. The app's thread answers at serveHost() and also while it waits in a call: a script that call runs (a
// send that runs an alias) would otherwise wait for an app that is waiting for it.
//
// A script's file pick waits the same way, but for answerPick(), from any thread, with no time limit, as the player
// may take long over it. One started during a call the app's thread waits in holds that call until answered, so the
// app is asked to run its own event loop meanwhile (awaitFilePick), as a modal dialog would.
class HostRequests
{
public:
    HostRequests(EventSink sink, HostServer server, void* context)
    : mSink(sink)
    , mServer(server)
    , mContext(context)
    , mAppThread(std::this_thread::get_id())
    {}

    // On the engine's thread: the app's answer, or none once the engine stops or the app has not taken it up in time
    HostAnswer ask(const HostRequest& request)
    {
        auto pending = std::make_shared<Pending>();
        pending->request = request;
        pending->asked = true;
        if (!queue(pending)) {
            return {};
        }
        QEventLoop loop;
        // Only while no answer is on its way: an answer the app has begun is waited for
        QTimer unanswered;
        unanswered.setSingleShot(true);
        QObject::connect(&unanswered, &QTimer::timeout, &loop, [&] {
            const std::lock_guard lock(mMutex);
            if (!pending->claimed) {
                loop.quit();
            }
        });
        {
            const std::lock_guard lock(mMutex);
            if (pending->answered) {
                return pending->answer;
            }
            pending->loop = &loop;
        }
        unanswered.start(hostRequestTimeoutMs());
        // Returns at once once the application is quitting, as the engine stops
        loop.exec();
        const std::lock_guard lock(mMutex);
        pending->loop = nullptr;
        if (!pending->answered) {
            withdraw(pending);
            return {};
        }
        return pending->answer;
    }

    // On the engine's thread: a request with no answer, which keeps its place among those waiting
    void tell(const HostRequest& request)
    {
        auto pending = std::make_shared<Pending>();
        pending->request = request;
        queue(pending);
    }

    // On the app's thread; elsewhere, nothing
    void serve()
    {
        if (servesHere()) {
            while (serveOne()) {}
        }
    }

    // On the engine's thread: the path answerPick() gives, or empty once a newer pick replaces this one or the engine
    // stops, which filePickEnded tells the app
    QString pick(bool folder, const QString& title, const QString& location)
    {
        QEventLoop loop;
        FilePick pick;
        pick.loop = &loop;
        int64_t replaced = 0;
        {
            const std::lock_guard lock(mMutex);
            if (mStopping) {
                return {};
            }
            pick.id = ++lastPickId;
            if (mPick) {
                // Its script returns only once this one's has, as its wait is the loop this one runs in, so the app is
                // told now, not as that wait ends
                replaced = mPick->id;
                mPick->told = true;
                end(*mPick, {});
            }
            mPick = &pick;
            mChanged.notify_all();
        }
        if (replaced) {
            tellEnded(replaced);
        }
        Event event;
        event.kind = Event::Kind::filePick;
        event.number = pick.id;
        event.flag = folder;
        event.text = utf8(title);
        event.key = utf8(location);
        mSink(mContext, &event);
        // Returns immediately when the application is quitting, as the engine stops
        loop.exec();
        bool untold = false;
        {
            const std::lock_guard lock(mMutex);
            if (mPick == &pick) {
                mPick = nullptr;
            }
            untold = !pick.told;
        }
        if (untold) {
            tellEnded(pick.id);
        }
        return qt(pick.path);
    }

    // From any thread
    void answerPick(int64_t id, const std::string& path)
    {
        const std::lock_guard lock(mMutex);
        if (mPick && mPick->id == id) {
            mPick->told = true;
            end(*mPick, path);
            mPick = nullptr;
            mChanged.notify_all();
        }
    }

    // The id the last pick was given, before a call that may start one
    int64_t lastPick()
    {
        return lastPickId;
    }

    // A question the call's own work asks of the thread waiting in it (a map file's cancelAsked)
    struct CallerQuestion
    {
        std::function<bool()> ask;
        bool asked = false;
        bool answered = false;
        bool answer = false;
    };

    // On the engine's thread, in a call's work: the answer the thread waiting in serveUntil() gives the question
    bool askCaller(CallerQuestion& question)
    {
        std::unique_lock lock(mMutex);
        question.asked = true;
        question.answered = false;
        mChanged.notify_all();
        mChanged.wait(lock, [&] { return question.answered; });
        return question.answer;
    }

    // Until done, as a call on the engine's thread sets it with finish(), answers the call's question, if it has one;
    // on the app's thread, also serves the requests, and while a pick started during the call waits, asks the app to
    // run its event loop. With a question, the requests are served only while the engine's thread waits in an event
    // loop, for a script's request or a pick: their handling may call into the engine, which the engine's thread
    // would never serve while it waits for the question's answer.
    void serveUntil(const bool& done, int64_t picksBefore, CallerQuestion* question = nullptr)
    {
        const bool serving = servesHere();
        for (;;) {
            int64_t picking = 0;
            bool asked = false;
            {
                std::unique_lock lock(mMutex);
                const auto picked = [&] {
                    return mPick && mPick->id > picksBefore;
                };
                const auto servable = [&] {
                    return !mWaiting.empty() && (!question || firstAsked() || picked());
                };
                mChanged.wait(lock, [&] {
                    return done || (question && question->asked) || (serving && (servable() || picked()));
                });
                if (done) {
                    return;
                }
                if (question && question->asked) {
                    question->asked = false;
                    asked = true;
                } else if (!servable()) {
                    picking = mPick->id;
                } else if (question) {
                    if (const auto waiting = firstAsked()) {
                        // Its answer is on its way, after those before it, so its wait is not given up meanwhile
                        waiting->claimed = true;
                    }
                }
            }
            if (asked) {
                const bool answer = question->ask();
                const std::lock_guard lock(mMutex);
                question->answer = answer;
                question->answered = true;
                mChanged.notify_all();
            } else if (picking) {
                HostRequest request;
                request.kind = HostRequest::Kind::awaitFilePick;
                request.number = picking;
                HostAnswer none;
                mServer(mContext, &request, &none);
            } else {
                serveOne();
            }
        }
    }

    void finish(bool& done)
    {
        const std::lock_guard lock(mMutex);
        done = true;
        mChanged.notify_all();
    }

    bool servesHere() const { return mServer && std::this_thread::get_id() == mAppThread; }

    // From stop(): the requests to come get none, as nothing answers them, and the pick waiting an empty path
    void stop()
    {
        const std::lock_guard lock(mMutex);
        mStopping = true;
        if (mPick) {
            end(*mPick, {});
            mPick = nullptr;
        }
        mChanged.notify_all();
    }

private:
    struct Pending
    {
        HostRequest request;
        HostAnswer answer;
        // ask()'s, whose script waits in an event loop until it is answered, rather than tell()'s
        bool asked = false;
        bool claimed = false;
        bool answered = false;
        // Where ask() waits, while it does
        QEventLoop* loop = nullptr;
    };

    // On the stack of pick(), which waits in loop
    struct FilePick
    {
        int64_t id = 0;
        std::string path;
        QEventLoop* loop = nullptr;
        // The app knows it waits no longer: it answered, or was told of its replacement
        bool told = false;
    };

    // On the engine's thread, as the sink's events are
    void tellEnded(int64_t id)
    {
        Event event;
        event.kind = Event::Kind::filePickEnded;
        event.number = id;
        mSink(mContext, &event);
    }

    // Under mMutex
    static void end(FilePick& pick, const std::string& path)
    {
        pick.path = path;
        // Queued, as the loop is the engine's thread's, and may be one a newer pick's runs inside
        QMetaObject::invokeMethod(pick.loop, [loop = pick.loop] { loop->quit(); }, Qt::QueuedConnection);
    }

    bool queue(const std::shared_ptr<Pending>& pending)
    {
        {
            const std::lock_guard lock(mMutex);
            if (!mServer || mStopping) {
                return false;
            }
            mWaiting.push_back(pending);
            mChanged.notify_all();
        }
        Event event;
        event.kind = Event::Kind::hostRequest;
        mSink(mContext, &event);
        return true;
    }

    // Under mMutex: the first request a script waits for, if any
    std::shared_ptr<Pending> firstAsked() const
    {
        const auto found = std::find_if(mWaiting.begin(), mWaiting.end(), [](const std::shared_ptr<Pending>& pending) {
            return pending->asked;
        });
        return found == mWaiting.end() ? nullptr : *found;
    }

    // Under mMutex
    void withdraw(const std::shared_ptr<Pending>& pending)
    {
        pending->claimed = true;
        std::erase(mWaiting, pending);
    }

    bool serveOne()
    {
        std::shared_ptr<Pending> pending;
        {
            const std::lock_guard lock(mMutex);
            if (mWaiting.empty()) {
                return false;
            }
            pending = mWaiting.front();
            mWaiting.pop_front();
            pending->claimed = true;
        }
        HostAnswer answer;
        mServer(mContext, &pending->request, &answer);
        const std::lock_guard lock(mMutex);
        pending->answer = std::move(answer);
        pending->answered = true;
        if (pending->loop) {
            // Queued, as the loop is the engine's thread's; dropped with the loop if ask() has gone
            QMetaObject::invokeMethod(pending->loop, [loop = pending->loop] { loop->quit(); }, Qt::QueuedConnection);
        }
        return true;
    }

    EventSink mSink;
    HostServer mServer;
    void* mContext;
    std::thread::id mAppThread;
    std::mutex mMutex;
    std::condition_variable mChanged;
    std::deque<std::shared_ptr<Pending>> mWaiting;
    bool mStopping = false;
    // The pick waiting, the newest; those it replaced wait only to return. Set and cleared by pick() on the engine's
    // thread, ended from any thread by answerPick() and stop(), always under mMutex.
    FilePick* mPick = nullptr;
    // Across the engines of the process, so that an answer for an earlier engine's pick, given late, matches none of a
    // later one's
    static inline std::atomic<int64_t> lastPickId{0};
};

// The engine's host: what it tells of the profiles becomes events, and it keeps each open profile's session for the
// calls that name it. Lives, as the frontends it hands out, until the engine is gone.
class BridgeHost : public IEngineHost
{
public:
    BridgeHost(EventSink sink, void* context, HostRequests& requests)
    : mSink(sink)
    , mContext(context)
    , mControl(sink, context, {})
    , mRequests(requests)
    {}

    IFrontend* profileOpened(const QString& name, IEngine* session, ProfileState state, bool passwordGiven) override
    {
        mSessions[name] = session;
        auto& frontend = mFrontends[name];
        if (!frontend) {
            frontend = std::make_unique<BridgeFrontend>(mSink, mContext, utf8(name));
        }
        Event event = profileEvent(Event::Kind::profileOpened, name);
        event.state = int32_t(state);
        event.flag = passwordGiven;
        mSink(mContext, &event);
        return frontend.get();
    }

    void profileState(const QString& name, ProfileState state) override
    {
        Event event = profileEvent(Event::Kind::profileState, name);
        event.state = int32_t(state);
        mSink(mContext, &event);
    }

    void profilePasswordGiven(const QString& name, bool given) override
    {
        Event event = profileEvent(Event::Kind::profilePasswordGiven, name);
        event.flag = given;
        mSink(mContext, &event);
    }

    void profileClosed(const QString& name) override
    {
        mSessions.erase(name);
        const Event event = profileEvent(Event::Kind::profileClosed, name);
        mSink(mContext, &event);
    }

    void profilesChanged() override
    {
        const Event event = profileEvent(Event::Kind::profilesChanged, {});
        mSink(mContext, &event);
    }

    // Not IEngineHost's: the answer to openProfileLater()
    void openAnswered(int64_t id, const QString& refusal)
    {
        Event event = profileEvent(Event::Kind::openAnswered, {});
        event.number = id;
        event.text = utf8(refusal);
        mSink(mContext, &event);
    }

    void engineStatus(const QString& key, const QString& value) override
    {
        Event event = profileEvent(Event::Kind::engineStatus, {});
        event.key = utf8(key);
        event.text = utf8(value);
        mSink(mContext, &event);
    }

    IFrontend* controlFrontend() override { return &mControl; }

    QString clipboardText() override { return qt(mRequests.ask({HostRequest::Kind::clipboardText, {}, {}, false}).text); }

    void setClipboardText(const QString& text) override
    {
        mRequests.tell({HostRequest::Kind::setClipboardText, utf8(text), {}, false});
    }

    QString pickFile(bool folder, const QString& title, const QString& location) override
    {
        return mRequests.pick(folder, title, location);
    }

    bool openWebPage(const QUrl& url) override
    {
        return mRequests.ask({HostRequest::Kind::openWebPage, utf8(url.toString(QUrl::FullyEncoded)), {}, false}).flag;
    }

    bool speakForScripts(const QString& text) override
    {
        return mRequests.ask({HostRequest::Kind::speakForScripts, utf8(text), {}, false}).flag;
    }

    IEngine* session(const std::string& name) const
    {
        const auto found = mSessions.find(qt(name));
        return found == mSessions.end() ? nullptr : found->second;
    }

private:
    static Event profileEvent(Event::Kind kind, const QString& name)
    {
        Event event;
        event.kind = kind;
        event.profile = utf8(name);
        return event;
    }

    EventSink mSink;
    void* mContext;
    BridgeFrontend mControl;
    HostRequests& mRequests;
    std::map<QString, IEngine*> mSessions;
    std::map<QString, std::unique_ptr<BridgeFrontend>> mFrontends;
};

// What setUp makes on Qt's thread: the host first, as the engine tells it of the profiles it closes as it goes
struct Running
{
    std::unique_ptr<BridgeHost> host;
    std::unique_ptr<MudletEngine> engine;
};

} // namespace

struct Engine
{
    std::unique_ptr<HostRequests> requests;
    std::unique_ptr<EngineThread> qt;
    Running* running = nullptr;
    // The bridge calls and host answers under way, and a stop() asked during one of them, which waits for the last
    std::atomic<int> busy{0};
    std::atomic<bool> stopAsked{false};
    Stopped stopped = nullptr;
    void* stoppedContext = nullptr;
};

namespace {

// Whether an engine has started and not yet stopped: Qt's application is one at a time, and a stop asked inside a call
// waits for that call to return
std::atomic<bool> engineAlive{false};

void finishStop(Engine* engine)
{
    const Stopped stopped = engine->stopped;
    void* context = engine->stoppedContext;
    engine->qt.reset();
    delete engine;
    engineAlive = false;
    if (stopped) {
        stopped(context);
    }
}

// Marks a bridge call or host answer under way. The app can stop the engine from inside one, as an answer runs the
// app's own event loop (awaitFilePick) and cancelAsked is the app's code: the stop then waits for the outermost to
// return, as the engine's thread may be waiting in it, and the call still reads the engine as it unwinds.
class Busy
{
public:
    explicit Busy(Engine* engine)
    : mEngine(engine)
    {
        ++mEngine->busy;
    }
    ~Busy()
    {
        if (--mEngine->busy == 0 && mEngine->stopAsked) {
            finishStop(mEngine);
        }
    }
    Busy(const Busy&) = delete;
    Busy& operator=(const Busy&) = delete;

private:
    Engine* mEngine;
};

// Set on the thread a map file's cancelAsked runs on while it runs. Qt's thread waits for its answer, between two steps
// of the load or save, and serves no call meanwhile: one would wait for it for good.
thread_local bool askingCancel = false;

class AskingCancel
{
public:
    AskingCancel()
    {
        askingCancel = true;
    }
    ~AskingCancel()
    {
        askingCancel = false;
    }
    AskingCancel(const AskingCancel&) = delete;
    AskingCancel& operator=(const AskingCancel&) = delete;
};

const QString askingCancelRefusal = QStringLiteral("a map file's cancelAsked cannot call into the engine");

// Runs work on Qt's thread and waits for it, answering host requests meanwhile on the app's thread; from inside a map
// file's cancelAsked, does not run it
void call(Engine* engine, const std::function<void()>& work)
{
    if (askingCancel) {
        // Most calls cannot say they were refused, and give their empty answer
        qWarning("MudletBridge: a call into the engine from inside a map file's cancelAsked was refused");
        return;
    }
    const Busy busy(engine);
    HostRequests& requests = *engine->requests;
    if (!requests.servesHere()) {
        engine->qt->call(work);
        return;
    }
    bool done = false;
    const int64_t picksBefore = requests.lastPick();
    engine->qt->post([&] {
        work();
        requests.finish(done);
    });
    requests.serveUntil(done, picksBefore);
}

// On Qt's thread. The default session is asked for at each call, as the engine hands that role from profile to
// profile as they open and close.
IEngine* sessionNamed(Engine* engine, const std::string& profile)
{
    return profile.empty() ? engine->running->engine->defaultSession() : engine->running->host->session(profile);
}

// Runs work with the open profile's session on Qt's thread, or refuses
std::string withSession(Engine* engine, const std::string& profile, const std::function<QString(IEngine*)>& work)
{
    QString refusal = askingCancelRefusal;
    call(engine, [&] {
        IEngine* session = sessionNamed(engine, profile);
        refusal = session ? work(session) : QStringLiteral("no open profile is called %1").arg(qt(profile));
    });
    return utf8(refusal);
}

} // namespace

Engine* start(const std::string& configDir, EventSink sink, HostServer server, void* context)
{
    if (engineAlive.exchange(true)) {
        return nullptr;
    }
    if (!configDir.empty()) {
        // MudletEngine reads these as it is made
        setenv("MUDLET_CONFIG_DIR", (configDir + "/mudlet").c_str(), 1);
        setenv("MUDLET_ENGINE_STATE", (configDir + "/engine-session.json").c_str(), 1);
    }
    auto* engine = new Engine;
    engine->requests = std::make_unique<HostRequests>(sink, server, context);
    engine->qt = std::make_unique<EngineThread>([engine, sink, context] {
        auto running = std::make_shared<Running>();
        running->host = std::make_unique<BridgeHost>(sink, context, *engine->requests);
        running->engine = std::make_unique<MudletEngine>(running->host.get());
        engine->running = running.get();
        return EngineThread::Owned(running);
    });
    return engine;
}

void stop(Engine* engine, Stopped stopped, void* context)
{
    engine->stopped = stopped;
    engine->stoppedContext = context;
    engine->requests->stop();
    if (engine->busy > 0) {
        engine->stopAsked = true;
        return;
    }
    finishStop(engine);
}

void serveHost(Engine* engine)
{
    const Busy busy(engine);
    engine->requests->serve();
}

void answerFilePick(Engine* engine, int64_t id, const std::string& path)
{
    engine->requests->answerPick(id, path);
}

void setAppState(Engine* engine, bool active, bool minimized)
{
    call(engine, [&] {
        engine->running->engine->setAppState(active, minimized);
    });
}

void save(Engine* engine)
{
    call(engine, [&] {
        engine->running->engine->save();
    });
}

std::vector<Profile> profiles(Engine* engine)
{
    std::vector<Profile> out;
    call(engine, [&] {
        for (const auto& profile : engine->running->engine->profiles()) {
            out.push_back({utf8(profile.name), utf8(profile.host), profile.port, profile.tls, utf8(profile.login),
                           profile.autoReconnect});
        }
    });
    return out;
}

std::string saveProfile(Engine* engine, const Profile& profile)
{
    ::Profile saved;
    saved.name = qt(profile.name);
    saved.host = qt(profile.host);
    saved.port = profile.port;
    saved.tls = profile.tls;
    saved.login = qt(profile.login);
    saved.autoReconnect = profile.autoReconnect;
    QString refusal = askingCancelRefusal;
    call(engine, [&] {
        refusal = engine->running->engine->saveProfile(saved);
    });
    return utf8(refusal);
}

std::string deleteProfile(Engine* engine, const std::string& name, bool onlyUnused)
{
    QString refusal = askingCancelRefusal;
    call(engine, [&] {
        refusal = engine->running->engine->deleteProfile(qt(name), onlyUnused);
    });
    return utf8(refusal);
}

std::string openProfile(Engine* engine, const std::string& name, const std::string& gamePassword,
                        const std::string& proxyPassword, bool connect, bool alongside)
{
    const ProfilePasswords passwords{qt(gamePassword), qt(proxyPassword)};
    QString refusal = askingCancelRefusal;
    call(engine, [&] {
        refusal = engine->running->engine->openProfile(qt(name), passwords, connect, alongside);
    });
    return utf8(refusal);
}

void openProfileLater(Engine* engine, int64_t id, const std::string& name, const std::string& gamePassword,
                      const std::string& proxyPassword, bool connect, bool alongside)
{
    // Posted, so it runs before the quit a stop posts after it, while the engine is still there
    engine->qt->post([engine, id, name = qt(name), passwords = ProfilePasswords{qt(gamePassword), qt(proxyPassword)},
                      connect, alongside] {
        const QString refusal = engine->running->engine->openProfile(name, passwords, connect, alongside);
        engine->running->host->openAnswered(id, refusal);
    });
}

std::string closeProfile(Engine* engine, const std::string& name)
{
    QString refusal = askingCancelRefusal;
    call(engine, [&] {
        refusal = engine->running->engine->closeProfile(qt(name));
    });
    return utf8(refusal);
}

bool restorePending(Engine* engine)
{
    bool pending = false;
    call(engine, [&] {
        pending = engine->running->engine->restorePending();
    });
    return pending;
}

void setFront(Engine* engine, const std::string& name)
{
    // Not waited for, as it answers nothing: the app brings a game forward while another loads (openProfileLater)
    engine->qt->post([engine, name = qt(name)] {
        engine->running->engine->setFront(name);
    });
}

void setStartScreenSize(Engine* engine, int32_t columns, int32_t rows)
{
    call(engine, [&] {
        engine->running->engine->setStartScreenSize(columns, rows);
    });
}

void setStartMainWindowSize(Engine* engine, int32_t width, int32_t height)
{
    call(engine, [&] {
        engine->running->engine->setStartMainWindowSize(width, height);
    });
}

void setStartMainWindowDevice(Engine* engine, const MainWindowDevice& device)
{
    const ::MainWindowDevice given{device.coarsePointer, device.hover, device.devicePixelRatio, device.pixelScale};
    call(engine, [&] {
        engine->running->engine->setStartMainWindowDevice(given);
    });
}

std::string connectTo(Engine* engine, const std::string& profile, const std::string& host, int32_t port, int32_t tls)
{
    if (port <= 0 || port > 65535) {
        return "the port must be from 1 to 65535";
    }
    const std::optional<bool> useTls = tls < 0 ? std::nullopt : std::optional<bool>(tls > 0);
    return withSession(engine, profile, [&](IEngine* session) {
        session->connectTo(qt(host), quint16(port), useTls);
        return QString();
    });
}

std::string send(Engine* engine, const std::string& profile, const std::string& line)
{
    return withSession(engine, profile, [&](IEngine* session) {
        session->send(qt(line));
        return QString();
    });
}

std::string sendHidden(Engine* engine, const std::string& profile, const std::string& line)
{
    return withSession(engine, profile, [&](IEngine* session) {
        session->sendHidden(qt(line));
        return QString();
    });
}

std::string dismissHidden(Engine* engine, const std::string& profile)
{
    return withSession(engine, profile, [](IEngine* session) {
        session->dismissHidden();
        return QString();
    });
}

std::string disconnectFromGame(Engine* engine, const std::string& profile)
{
    return withSession(engine, profile, [](IEngine* session) {
        session->disconnectFromGame();
        return QString();
    });
}

std::string runLua(Engine* engine, const std::string& profile, const std::string& code)
{
    return withSession(engine, profile, [&](IEngine* session) {
        session->runLua(qt(code));
        return QString();
    });
}

std::string setScreenSize(Engine* engine, const std::string& profile, int32_t columns, int32_t rows)
{
    return withSession(engine, profile, [&](IEngine* session) {
        session->setScreenSize(columns, rows);
        return QString();
    });
}

std::string complete(Engine* engine, const std::string& profile, const std::string& text, bool fromHistory)
{
    QString completion;
    withSession(engine, profile, [&](IEngine* session) {
        completion = session->complete(qt(text), fromHistory);
        return QString();
    });
    return utf8(completion);
}

std::vector<std::string> history(Engine* engine, const std::string& profile)
{
    QStringList lines;
    withSession(engine, profile, [&](IEngine* session) {
        lines = session->history();
        return QString();
    });
    return textsOf(lines);
}

std::string link(Engine* engine, const std::string& profile, const std::string& window, int32_t id, Link& link)
{
    return withSession(engine, profile, [&](IEngine* session) {
        ::Link found;
        const QString refusal = session->link(qt(window), id, found);
        if (refusal.isEmpty()) {
            link = Link{};
            link.tooltip = utf8(found.tooltip);
            link.menu = found.menu;
            link.menuTitle = utf8(found.menuTitle);
            for (const auto& item : found.items) {
                link.items.push_back({utf8(item.label), item.enabled, item.separator});
            }
            link.spoiler = found.spoiler;
            link.revealed = found.revealed;
            link.disabled = found.disabled;
            link.concealed = found.concealed;
            link.visited = found.visited;
            link.selected = found.selected;
            link.hasFg = found.fg.has_value();
            link.fg = found.fg.value_or(-1);
            link.hasBg = found.bg.has_value();
            link.bg = found.bg.value_or(-1);
            link.hasStyles = found.styles.has_value();
            link.styles = found.styles.value_or(0);
        }
        return refusal;
    });
}

std::string followLink(Engine* engine, const std::string& profile, const std::string& window, int32_t id, int32_t item)
{
    const std::optional<int> menuItem = item < 0 ? std::nullopt : std::optional<int>(item);
    return withSession(engine, profile, [&](IEngine* session) {
        return session->followLink(qt(window), id, menuItem);
    });
}

std::string pressButton(Engine* engine, const std::string& profile, int32_t id)
{
    return withSession(engine, profile, [&](IEngine* session) {
        return session->pressButton(id);
    });
}

std::string activateCommand(Engine* engine, const std::string& profile, int32_t id)
{
    return withSession(engine, profile, [&](IEngine* session) {
        return session->activateCommand(id);
    });
}

std::string pressKey(Engine* engine, const std::string& profile, int32_t key, int32_t modifiers, bool hasText,
                     const std::string& text, int32_t& result)
{
    const std::optional<QString> typed = hasText ? std::optional<QString>(qt(text)) : std::nullopt;
    return withSession(engine, profile, [&](IEngine* session) {
        const auto pressed = session->pressKey(key, modifiers, typed);
        if (const auto* refusal = std::get_if<QString>(&pressed)) {
            return *refusal;
        }
        result = int32_t(std::get<IEngine::KeyPress>(pressed));
        return QString();
    });
}

std::string setMainWindowSize(Engine* engine, const std::string& profile, int32_t width, int32_t height)
{
    return withSession(engine, profile, [&](IEngine* session) {
        return session->setMainWindowSize(width, height);
    });
}

std::string setMainWindowDevice(Engine* engine, const std::string& profile, const MainWindowDevice& device)
{
    const ::MainWindowDevice given{device.coarsePointer, device.hover, device.devicePixelRatio, device.pixelScale};
    return withSession(engine, profile, [&](IEngine* session) {
        return session->setMainWindowDevice(given);
    });
}

bool windowText(Engine* engine, const std::string& profile, const std::string& window, int32_t first, int32_t count,
                WindowText& text)
{
    std::optional<::WindowText> found;
    withSession(engine, profile, [&](IEngine* session) {
        found = session->windowText(qt(window), first, count);
        return QString();
    });
    if (!found) {
        return false;
    }
    text = windowTextOf(*found);
    return true;
}

std::string placeUserWindow(Engine* engine, const std::string& profile, const std::string& name, const Rect& geometry,
                            bool floating)
{
    const QRect placed(geometry.x, geometry.y, geometry.width, geometry.height);
    return withSession(engine, profile, [&](IEngine* session) {
        return session->placeUserWindow(qt(name), placed, floating);
    });
}

std::string closeUserWindow(Engine* engine, const std::string& profile, const std::string& name)
{
    return withSession(engine, profile, [&](IEngine* session) {
        return session->closeUserWindow(qt(name));
    });
}

std::string sendWindowCommandLine(Engine* engine, const std::string& profile, const std::string& name,
                                  const std::string& text)
{
    return withSession(engine, profile, [&](IEngine* session) {
        return session->sendWindowCommandLine(qt(name), qt(text));
    });
}

std::string setTextBoxText(Engine* engine, const std::string& profile, const std::string& name, std::string& text)
{
    QString held = qt(text);
    const std::string refusal = withSession(engine, profile, [&](IEngine* session) {
        return session->setTextBoxText(qt(name), held);
    });
    text = utf8(held);
    return refusal;
}

std::string selectFrameTab(Engine* engine, const std::string& profile, const std::string& name)
{
    return withSession(engine, profile, [&](IEngine* session) {
        return session->selectFrameTab(qt(name));
    });
}

std::string followLabelLink(Engine* engine, const std::string& profile, const std::string& label,
                            const std::string& href)
{
    return withSession(engine, profile, [&](IEngine* session) {
        return session->followLabelLink(qt(label), qt(href));
    });
}

std::string setScriptsStopped(Engine* engine, const std::string& profile, bool stopped)
{
    return withSession(engine, profile, [&](IEngine* session) {
        return session->setScriptsStopped(stopped);
    });
}

std::string setTimeStamps(Engine* engine, const std::string& profile, bool shown)
{
    return withSession(engine, profile, [&](IEngine* session) {
        return session->setTimeStamps(shown);
    });
}

std::string proxy(Engine* engine, const std::string& profile, Proxy& proxy)
{
    return withSession(engine, profile, [&](IEngine* session) {
        const auto read = session->proxy();
        if (const auto* refusal = std::get_if<QString>(&read)) {
            return *refusal;
        }
        const auto& found = std::get<IEngine::Proxy>(read);
        proxy = {found.use, utf8(found.host), found.port, utf8(found.user)};
        return QString();
    });
}

std::string setProxy(Engine* engine, const std::string& profile, const Proxy& proxy)
{
    const IEngine::Proxy given{proxy.use, qt(proxy.host), proxy.port, qt(proxy.user)};
    return withSession(engine, profile, [&](IEngine* session) {
        return session->setProxy(given);
    });
}

std::string settings(Engine* engine, const std::string& profile, const Strings& keys, VariantMap& values)
{
    QStringList asked;
    for (const auto& key : keys) {
        asked.append(qt(key));
    }
    return withSession(engine, profile, [&](IEngine* session) {
        const auto read = session->settings(asked);
        if (const auto* refusal = std::get_if<QString>(&read)) {
            return *refusal;
        }
        values = nodesOf(std::get<QVariantMap>(read));
        return QString();
    });
}

std::string setSettings(Engine* engine, const std::string& profile, const VariantMap& values,
                        RefusedList& refused)
{
    const QVariantMap given = variantMapOf(values);
    return withSession(engine, profile, [&](IEngine* session) {
        QMap<QString, QString> notTaken;
        const QString refusal = session->setSettings(given, notTaken);
        refused.clear();
        for (auto it = notTaken.cbegin(); it != notTaken.cend(); ++it) {
            refused.push_back({utf8(it.key()), utf8(it.value())});
        }
        return refusal;
    });
}

std::string scriptItems(Engine* engine, const std::string& profile, int32_t kind, ScriptItems& items)
{
    return withSession(engine, profile, [&](IEngine* session) {
        const auto read = session->scriptItems(scriptKind(kind));
        if (const auto* refusal = std::get_if<QString>(&read)) {
            return *refusal;
        }
        items.clear();
        for (const auto& i : std::get<QList<ScriptItemInfo>>(read)) {
            items.push_back({i.id, i.parent, utf8(i.name), i.folder, i.enabled, i.active, utf8(i.package),
                             utf8(i.error), utf8(i.summary)});
        }
        return QString();
    });
}

std::string scriptItem(Engine* engine, const std::string& profile, int32_t kind, int32_t item, VariantMap& fields)
{
    return withSession(engine, profile, [&](IEngine* session) {
        const auto read = session->scriptItem(scriptKind(kind), item);
        if (const auto* refusal = std::get_if<QString>(&read)) {
            return *refusal;
        }
        fields = nodesOf(std::get<QVariantMap>(read));
        return QString();
    });
}

std::string addScriptItem(Engine* engine, const std::string& profile, int32_t kind, int32_t parent, int32_t position,
                          bool folder, const std::string& name, int32_t& id)
{
    return withSession(engine, profile, [&](IEngine* session) {
        const auto added = session->addScriptItem(scriptKind(kind), parent, position, folder, qt(name));
        if (const auto* refusal = std::get_if<QString>(&added)) {
            return *refusal;
        }
        id = std::get<int>(added);
        return QString();
    });
}

std::string editScriptItem(Engine* engine, const std::string& profile, int32_t kind, int32_t item,
                           const VariantMap& fields)
{
    const QVariantMap given = variantMapOf(fields);
    return withSession(engine, profile, [&](IEngine* session) {
        return session->editScriptItem(scriptKind(kind), item, given);
    });
}

std::string enableScriptItem(Engine* engine, const std::string& profile, int32_t kind, int32_t item, bool enabled)
{
    return withSession(engine, profile, [&](IEngine* session) {
        return session->enableScriptItem(scriptKind(kind), item, enabled);
    });
}

std::string moveScriptItem(Engine* engine, const std::string& profile, int32_t kind, int32_t item, int32_t parent,
                           int32_t position)
{
    return withSession(engine, profile, [&](IEngine* session) {
        return session->moveScriptItem(scriptKind(kind), item, parent, position);
    });
}

std::string deleteScriptItem(Engine* engine, const std::string& profile, int32_t kind, int32_t item)
{
    return withSession(engine, profile, [&](IEngine* session) {
        return session->deleteScriptItem(scriptKind(kind), item);
    });
}

std::string searchScriptItems(Engine* engine, const std::string& profile, const std::string& text, bool caseSensitive,
                              bool wholeWord, int32_t limit, ScriptSearch& search)
{
    return withSession(engine, profile, [&](IEngine* session) {
        const auto found = session->searchScriptItems(qt(text), caseSensitive, wholeWord, limit);
        if (const auto* refusal = std::get_if<QString>(&found)) {
            return *refusal;
        }
        const auto& result = std::get<IEngine::ScriptSearch>(found);
        search = ScriptSearch{};
        search.more = result.more;
        for (const auto& m : result.matches) {
            search.matches.push_back({int32_t(m.kind), m.item, utf8(m.name), int32_t(m.field), m.index, utf8(m.text),
                                      m.start});
        }
        return QString();
    });
}

std::string variables(Engine* engine, const std::string& profile, const VariablePath& path, bool showHidden,
                      Variables& variables)
{
    QList<IEngine::VariableKey> keys;
    for (const auto& key : path) {
        keys.append({qt(key.name), IEngine::VariableType(std::clamp(key.type, 0,
                                                                    int32_t(IEngine::VariableType::function)))});
    }
    return withSession(engine, profile, [&](IEngine* session) {
        const auto listed = session->variables(keys, showHidden);
        if (const auto* refusal = std::get_if<QString>(&listed)) {
            return *refusal;
        }
        const auto& result = std::get<IEngine::Variables>(listed);
        variables = Variables{};
        variables.hiddenLeftOut = result.hiddenLeftOut;
        for (const auto& v : result.variables) {
            variables.variables.push_back({{utf8(v.key.name), int32_t(v.key.type)}, int32_t(v.type), utf8(v.value),
                                           v.hidden, v.members, v.membersIndexed});
        }
        return QString();
    });
}

std::string packages(Engine* engine, const std::string& profile, Packages& packages)
{
    return withSession(engine, profile, [&](IEngine* session) {
        const auto listed = session->packages();
        if (const auto* refusal = std::get_if<QString>(&listed)) {
            return *refusal;
        }
        packages.clear();
        for (const auto& p : std::get<QList<PackageInfo>>(listed)) {
            packages.push_back({utf8(p.name), utf8(p.title), utf8(p.author), utf8(p.version), utf8(p.description),
                                utf8(p.icon), p.mobile});
        }
        return QString();
    });
}

std::string installPackage(Engine* engine, const std::string& profile, const std::string& path)
{
    return withSession(engine, profile, [&](IEngine* session) {
        return session->installPackage(qt(path));
    });
}

std::string uninstallPackage(Engine* engine, const std::string& profile, const std::string& name)
{
    return withSession(engine, profile, [&](IEngine* session) {
        return session->uninstallPackage(qt(name));
    });
}

bool checkLua(Engine* engine, const std::string& profile, const std::string& code, LuaProblem& problem)
{
    std::optional<IEngine::LuaProblem> found;
    withSession(engine, profile, [&](IEngine* session) {
        found = session->checkLua(qt(code));
        return QString();
    });
    if (!found) {
        return false;
    }
    problem = {found->line, utf8(found->message)};
    return true;
}

std::vector<ErrorConsoleEntry> errorConsole(Engine* engine, const std::string& profile)
{
    std::vector<ErrorConsoleEntry> out;
    withSession(engine, profile, [&](IEngine* session) {
        for (const auto& entry : session->errorConsole()) {
            out.push_back(entryOf(entry));
        }
        return QString();
    });
    return out;
}

std::string clearErrorConsole(Engine* engine, const std::string& profile)
{
    return withSession(engine, profile, [](IEngine* session) {
        session->clearErrorConsole();
        return QString();
    });
}

std::string pointer(Engine* engine, const std::string& profile, const std::string& window, const PointerEvent& event)
{
    const ::PointerEvent given = pointerOf(event);
    return withSession(engine, profile, [&](IEngine* session) {
        return session->pointer(qt(window), given);
    });
}

std::string mapPointer(Engine* engine, const std::string& profile, const PointerEvent& event)
{
    const ::PointerEvent given = pointerOf(event);
    return withSession(engine, profile, [&](IEngine* session) {
        return session->mapPointer(given);
    });
}

std::string setMapViewOnly(Engine* engine, const std::string& profile, bool viewOnly)
{
    return withSession(engine, profile, [&](IEngine* session) {
        return session->setMapViewOnly(viewOnly);
    });
}

std::string setMapScale(Engine* engine, const std::string& profile, double scale, double density)
{
    return withSession(engine, profile, [&](IEngine* session) {
        return session->setMapScale(scale, density);
    });
}

std::string setAppMapSize(Engine* engine, const std::string& profile, const Size& size, double scale)
{
    const QSize given(size.width, size.height);
    return withSession(engine, profile, [&](IEngine* session) {
        return session->setAppMapSize(given, scale);
    });
}

std::string appMapPointer(Engine* engine, const std::string& profile, const PointerEvent& event)
{
    const ::PointerEvent given = pointerOf(event);
    return withSession(engine, profile, [&](IEngine* session) {
        return session->appMapPointer(given);
    });
}

std::string findRooms(Engine* engine, const std::string& profile, const std::string& text, RoomList& list)
{
    return withSession(engine, profile, [&](IEngine* session) {
        auto found = session->findRooms(qt(text));
        if (const auto* refusal = std::get_if<QString>(&found)) {
            return *refusal;
        }
        const ::RoomList& rooms = std::get<::RoomList>(found);
        list = RoomList{};
        list.more = rooms.more;
        for (const auto& room : rooms.rooms) {
            list.rooms.push_back({room.id, utf8(room.name), room.areaId, utf8(room.area), int32_t(room.match),
                                  room.steps});
        }
        return QString();
    });
}

std::string showRoom(Engine* engine, const std::string& profile, int32_t map, int32_t room)
{
    return withSession(engine, profile, [&](IEngine* session) {
        return session->showRoom(mapTargetOf(map), room);
    });
}

std::string moveMap(Engine* engine, const std::string& profile, int32_t map, const Point& pan, double zoom,
                    const Point& about, int64_t seq)
{
    return withSession(engine, profile, [&](IEngine* session) {
        return session->moveMap(mapTargetOf(map), qtPoint(pan), zoom, qtPoint(about), seq);
    });
}

std::string followPlayer(Engine* engine, const std::string& profile, int32_t map)
{
    return withSession(engine, profile, [&](IEngine* session) {
        return session->followPlayer(mapTargetOf(map));
    });
}

std::string showMapLevel(Engine* engine, const std::string& profile, int32_t map, int32_t level)
{
    return withSession(engine, profile, [&](IEngine* session) {
        return session->showMapLevel(mapTargetOf(map), level);
    });
}

std::string showMapArea(Engine* engine, const std::string& profile, int32_t map, int32_t area)
{
    return withSession(engine, profile, [&](IEngine* session) {
        return session->showMapArea(mapTargetOf(map), area);
    });
}

namespace {

// A room an IEngine call gave into details, or why it gave none
QString takeRoom(const std::variant<::RoomDetails, QString>& given, RoomDetails& details)
{
    if (const auto* refusal = std::get_if<QString>(&given)) {
        return *refusal;
    }
    details = roomDetailsOf(std::get<::RoomDetails>(given));
    return {};
}

} // namespace

std::string roomInfo(Engine* engine, const std::string& profile, int32_t room, RoomDetails& details)
{
    return withSession(engine, profile, [&](IEngine* session) {
        return takeRoom(session->roomInfo(room), details);
    });
}

std::string walkToRoom(Engine* engine, const std::string& profile, int32_t room)
{
    return withSession(engine, profile, [&](IEngine* session) {
        return session->walkToRoom(room);
    });
}

std::string mapAreas(Engine* engine, const std::string& profile, MapAreas& areas)
{
    return withSession(engine, profile, [&](IEngine* session) {
        const auto found = session->mapAreas();
        if (const auto* refusal = std::get_if<QString>(&found)) {
            return *refusal;
        }
        areas.clear();
        for (const auto& area : std::get<QList<MapAreaInfo>>(found)) {
            areas.push_back({area.id, utf8(area.name)});
        }
        return QString();
    });
}

std::string editRoom(Engine* engine, const std::string& profile, int32_t room, const RoomEdit& edit,
                     RoomDetails& details)
{
    IEngine::RoomEdit given;
    if (edit.hasName) {
        given.name = qt(edit.name);
    }
    if (edit.hasSymbol) {
        given.symbol = qt(edit.symbol);
    }
    if (edit.hasEnv) {
        given.env = edit.env;
    }
    if (edit.hasWeight) {
        given.weight = edit.weight;
    }
    if (edit.hasLocked) {
        given.locked = edit.locked;
    }
    if (edit.hasPosition) {
        given.position = std::array<int, 3>{edit.x, edit.y, edit.z};
    }
    return withSession(engine, profile, [&](IEngine* session) {
        return takeRoom(session->editRoom(room, given), details);
    });
}

std::string setRoomExit(Engine* engine, const std::string& profile, int32_t room, const std::string& direction,
                        int32_t to, bool bothWays, RoomDetails& details)
{
    return withSession(engine, profile, [&](IEngine* session) {
        return takeRoom(session->setRoomExit(room, qt(direction), to, bothWays), details);
    });
}

std::string lockRoomExit(Engine* engine, const std::string& profile, int32_t room, const std::string& direction,
                         bool locked, RoomDetails& details)
{
    return withSession(engine, profile, [&](IEngine* session) {
        return takeRoom(session->lockRoomExit(room, qt(direction), locked), details);
    });
}

std::string addRoom(Engine* engine, const std::string& profile, int32_t beside, const std::string& direction,
                    RoomDetails& details)
{
    return withSession(engine, profile, [&](IEngine* session) {
        return takeRoom(session->addRoom(beside, qt(direction)), details);
    });
}

std::string deleteRoom(Engine* engine, const std::string& profile, int32_t room)
{
    return withSession(engine, profile, [&](IEngine* session) {
        return session->deleteRoom(room);
    });
}

std::string setPlayerRoom(Engine* engine, const std::string& profile, int32_t room)
{
    return withSession(engine, profile, [&](IEngine* session) {
        return session->setPlayerRoom(room);
    });
}

std::string renameArea(Engine* engine, const std::string& profile, int32_t area, const std::string& name)
{
    return withSession(engine, profile, [&](IEngine* session) {
        return session->renameArea(area, qt(name));
    });
}

std::string mapEnvs(Engine* engine, const std::string& profile, MapEnvs& envs)
{
    return withSession(engine, profile, [&](IEngine* session) {
        const auto found = session->mapEnvs();
        if (const auto* refusal = std::get_if<QString>(&found)) {
            return *refusal;
        }
        envs.clear();
        for (const auto& env : std::get<QList<MapEnvInfo>>(found)) {
            envs.push_back({env.env, utf8(env.color)});
        }
        return QString();
    });
}

std::string downloadMap(Engine* engine, const std::string& profile)
{
    return withSession(engine, profile, [](IEngine* session) {
        return session->downloadMap();
    });
}

std::string cancelMapDownload(Engine* engine, const std::string& profile)
{
    return withSession(engine, profile, [](IEngine* session) {
        return session->cancelMapDownload();
    });
}

namespace {

// The load or save runs on Qt's thread, which asks cancelAsked() of the calling thread and waits for the answer: the
// app's callback is the main actor's, and the main thread waits in this call, so it is asked there. That wait serves
// the host requests and file picks as call()'s does, as a script the load runs (a sysMapLoaded handler) may ask for
// one. While no script waits, a request needing no answer (setClipboardText) is held until the load returns: handling
// it could call into the engine, whose thread is blocked waiting for cancelAsked.
std::string runMapFile(Engine* engine, const std::string& profile, const std::string& path, bool load,
                       CancelAsked cancelAsked, void* context)
{
    if (askingCancel) {
        return utf8(askingCancelRefusal);
    }
    const Busy busy(engine);
    HostRequests& requests = *engine->requests;
    HostRequests::CallerQuestion question;
    question.ask = [&] {
        const AskingCancel asking;
        return cancelAsked(context);
    };
    const std::function<bool()> askCaller = [&] {
        return cancelAsked && requests.askCaller(question);
    };
    bool done = false;
    QString refusal;
    const int64_t picksBefore = requests.lastPick();
    engine->qt->post([&] {
        IEngine* session = sessionNamed(engine, profile);
        refusal = !session ? QStringLiteral("no open profile is called %1").arg(qt(profile))
                  : load   ? session->loadMapFile(qt(path), askCaller)
                           : session->saveMapFile(qt(path), askCaller);
        requests.finish(done);
    });
    requests.serveUntil(done, picksBefore, &question);
    return utf8(refusal);
}

} // namespace

std::string loadMapFile(Engine* engine, const std::string& profile, const std::string& path, CancelAsked cancelAsked,
                        void* context)
{
    return runMapFile(engine, profile, path, true, cancelAsked, context);
}

std::string saveMapFile(Engine* engine, const std::string& profile, const std::string& path, CancelAsked cancelAsked,
                        void* context)
{
    return runMapFile(engine, profile, path, false, cancelAsked, context);
}

std::string deleteMap(Engine* engine, const std::string& profile)
{
    return withSession(engine, profile, [](IEngine* session) {
        return session->deleteMap();
    });
}

std::string image(Engine* engine, const std::string& profile, const std::string& path, const Size& size, int32_t frame,
                  PngImage& image)
{
    const std::optional<int> wanted = frame < 0 ? std::nullopt : std::optional<int>(frame);
    return withSession(engine, profile, [&](IEngine* session) {
        auto found = session->image(qt(path), QSize(size.width, size.height), wanted);
        if (const auto* refusal = std::get_if<QString>(&found)) {
            return *refusal;
        }
        const auto& png = std::get<::PngImage>(found);
        image.png.assign(png.png.cbegin(), png.png.cend());
        image.size = sizeOf(png.size);
        return QString();
    });
}

std::string answerSecureOffer(Engine* engine, const std::string& profile, bool accept)
{
    return withSession(engine, profile, [&](IEngine* session) {
        return session->answerSecureOffer(accept);
    });
}

std::string setReplayRecording(Engine* engine, const std::string& profile, bool record)
{
    return withSession(engine, profile, [&](IEngine* session) {
        return session->setReplayRecording(record);
    });
}

std::string playReplay(Engine* engine, const std::string& profile, const std::string& path)
{
    return withSession(engine, profile, [&](IEngine* session) {
        return session->playReplay(qt(path));
    });
}

std::string setReplayPaused(Engine* engine, const std::string& profile, bool paused)
{
    return withSession(engine, profile, [&](IEngine* session) {
        return session->setReplayPaused(paused);
    });
}

std::string stopReplay(Engine* engine, const std::string& profile)
{
    return withSession(engine, profile, [](IEngine* session) {
        return session->stopReplay();
    });
}

std::string changeReplaySpeed(Engine* engine, const std::string& profile, bool faster)
{
    return withSession(engine, profile, [&](IEngine* session) {
        return session->changeReplaySpeed(faster);
    });
}

std::string dropOnMainConsole(Engine* engine, const std::string& profile, const Strings& paths, const std::string& text,
                              int32_t x, int32_t y)
{
    QStringList dropped;
    for (const auto& path : paths) {
        dropped << qt(path);
    }
    return withSession(engine, profile, [&](IEngine* session) {
        return session->dropOnMainConsole(dropped, qt(text), x, y);
    });
}

} // namespace mudlet_bridge
