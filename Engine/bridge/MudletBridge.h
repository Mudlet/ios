#pragma once

// The engine as the Swift app reaches it: plain C++ (the standard library only, no Qt), which Swift imports with its
// C++ interoperability. Every call here may be made from any thread but the engine's; it runs on the engine's thread
// (EngineThread) and returns once done there, but for the few that say they do not wait. What the engine tells the app
// arrives at the EventSink, in order, on the engine's thread: the sink copies what it needs and returns, handing the
// rest to the app's own thread. It must not call back into the bridge, which would wait for the engine's thread it is
// running on.
//
// A script's calls that need the app's answer (IEngineHost's clipboard, web pages and speech) wait on the engine's
// thread for the HostServer to answer on the thread that started the engine, the app's: at once while that thread
// waits in a call here, else once it calls serveHost() at the hostRequest event. A script's file dialog waits longer,
// for as long as the player takes: the filePick event asks for it, and answerFilePick() answers it, unless
// filePickEnded says it waits no longer.
//
// A refusal is native/api's: a string that is empty once done, or says why not. The IEngineControl calls take what
// MudletEngine takes; a profile's session calls name the open profile they are for, or none (an empty name) for
// IEngineControl's defaultSession(), what takes a profile's requests while none is open.

#include <cstdint>
#include <string>
#include <vector>

namespace mudlet_bridge {

// native/api's ColorRun
struct ColorRun
{
    int32_t start = 0;
    int32_t length = 0;
    int32_t fg = -1;
    int32_t bg = -1;
    int32_t attributes = 0;
    int32_t link = 0;
};

// native/api's Profile
struct Profile
{
    std::string name;
    std::string host;
    int32_t port = 23;
    bool tls = false;
    std::string login;
    bool autoReconnect = false;
};

// native/api's Link: an item of its menu, and the link as it is now. Its colours and styles are unset unless their
// has flags say otherwise, where the run's own apply
struct LinkItem
{
    std::string label;
    bool enabled = true;
    bool separator = false;
};

struct Link
{
    std::string tooltip;
    bool menu = false;
    std::string menuTitle;
    std::vector<LinkItem> items;
    bool spoiler = false;
    bool revealed = false;
    bool disabled = false;
    bool concealed = false;
    bool visited = false;
    bool selected = false;
    bool hasFg = false;
    int32_t fg = -1;
    bool hasBg = false;
    int32_t bg = -1;
    bool hasStyles = false;
    int32_t styles = 0;
};

// native/api's BarButton, a bar's buttons flattened: a menu's children follow it with parent its index in the bar's
// list, and the bar's own buttons have parent -1
struct BarButton
{
    int32_t id = 0;
    std::string name;
    std::string icon;
    std::string styleSheet;
    bool pushDown = false;
    bool checked = false;
    bool menu = false;
    int32_t parent = -1;
};

// native/api's ButtonBar
struct ButtonBar
{
    int32_t id = 0;
    std::string name;
    std::string styleSheet;
    std::string place;
    bool vertical = false;
    int32_t columns = 1;
    int32_t fillerOffset = 0;
    std::vector<BarButton> buttons;
};

// native/api's AddonCommandInfo
struct AddonCommand
{
    int32_t id = 0;
    std::string package;
    std::string name;
    std::string icon;
    std::string tooltip;
    std::string menuPath;
    std::string shortcut;
    bool onMenu = false;
    bool onToolbar = false;
    bool enabled = true;
    bool checkable = false;
    bool checked = false;
    bool pinned = false;
    bool pulse = false;
};

// native/api's KeyBinding
struct KeyBinding
{
    int32_t key = 0;
    int32_t modifiers = 0;
};

// QSize and QRect: Qt's invalid size, for none, is -1 by -1
struct Size
{
    int32_t width = -1;
    int32_t height = -1;
};

struct Rect
{
    int32_t x = 0;
    int32_t y = 0;
    int32_t width = 0;
    int32_t height = 0;
};

// native/api's ScriptWindowInfo and its optional parts, each unset unless its has flag says otherwise
struct WindowDock
{
    bool autoDock = true;
    std::string area;
    bool floating = false;
    std::string title;
};

struct WindowConsole
{
    bool hasScrolledBackTo = false;
    int32_t scrolledBackTo = 0;
    int32_t columns = 0;
    int32_t rows = 0;
    bool scrollBar = false;
    bool timeStamps = false;
};

struct FrameTabs
{
    std::vector<std::string> pages;
    std::vector<std::string> titles;
    int32_t current = 0;
};

struct ScriptWindow
{
    std::string name;
    std::string kind;
    std::string parent;
    std::string parentKind;
    Rect geometry;
    bool visible = false;
    bool shown = false;
    int32_t stackOrder = 0;
    int32_t background = -1;
    int32_t backgroundAlpha = 255;
    std::string fontFamily;
    double fontSize = 0;
    bool inDock = false;
    bool hasDock = false;
    WindowDock dock;
    bool hasConsole = false;
    WindowConsole console;
    bool hasFrameTabs = false;
    FrameTabs frameTabs;
    std::string styleSheet;
    std::vector<std::string> packages;
    bool mobile = true;
};

// native/api's LabelInfo; its accessible value is unset unless hasAccessibleValue
struct AccessibleValue
{
    double value = 0;
    double min = 0;
    double max = 100;
};

struct Label
{
    std::string name;
    std::string text;
    std::string image;
    bool svg = false;
    int32_t svgTint = -1;
    int32_t svgTintAlpha = 255;
    double svgRotation = 0;
    double svgShearX = 0;
    double svgShearY = 0;
    std::string movie;
    bool moviePaused = false;
    int32_t movieFrame = -1;
    int32_t movieSpeed = 100;
    Size movieSize;
    std::string toolTip;
    bool clickThrough = false;
    std::string accessibleName;
    bool accessibleButton = false;
    std::string liveRegion;
    bool hasAccessibleValue = false;
    AccessibleValue accessibleValue;
    std::string styleSheet;
};

// native/api's TextBoxInfo
struct TextBox
{
    std::string name;
    std::string text;
    bool readOnly = false;
    std::string placeholder;
    std::string styleSheet;
    bool tabMovesFocus = false;
};

// native/api's WindowText
struct WindowRow
{
    std::string text;
    std::vector<ColorRun> runs;
    bool prompt = false;
    bool wrapped = false;
};

struct WindowText
{
    int32_t lineCount = 0;
    int32_t first = 0;
    std::vector<WindowRow> rows;
};

// native/api's MainArea
struct Look
{
    std::string look;
    std::vector<std::string> packages;
    bool mobile = true;
};

struct MainArea
{
    Size size;
    Size grid;
    Rect textRect;
    int32_t borderColor = -1;
    bool adaptive = false;
    std::vector<Look> looks;
};

// native/api's MainWindowDevice
struct MainWindowDevice
{
    bool coarsePointer = false;
    bool hover = true;
    double devicePixelRatio = 1;
    double pixelScale = 1;
};

// A QVariant of a QVariantMap, flattened as a bar's buttons are: a list's or map's members follow it, in order, with
// parent its index in the vector, and the map's own members have parent -1. key is its name in the map it is in, and
// empty in a list. QStringList crosses as a list of strings; a QVariant of any other type as an empty string.
struct VariantNode
{
    enum class Kind : int32_t { boolean, integer, real, string, list, map };
    Kind kind = Kind::string;
    std::string key;
    bool boolean = false;
    int64_t integer = 0;
    double real = 0;
    std::string string;
    int32_t parent = -1;
};

using VariantMap = std::vector<VariantNode>;
using Strings = std::vector<std::string>;

// native/api's IEngine::Proxy
struct Proxy
{
    bool use = false;
    std::string host;
    int32_t port = 0;
    std::string user;
};

// A setting setSettings() did not take, and why
struct Refused
{
    std::string key;
    std::string reason;
};

using RefusedList = std::vector<Refused>;

// native/api's ScriptItemInfo
struct ScriptItem
{
    int32_t id = 0;
    int32_t parent = 0;
    std::string name;
    bool folder = false;
    bool enabled = false;
    bool active = false;
    std::string package;
    std::string error;
    std::string summary;
};

using ScriptItems = std::vector<ScriptItem>;

// native/api's IEngine::ScriptSearchMatch and ScriptSearch; kind and field in IEngine's orders of ScriptItemKind and
// ScriptSearchField
struct ScriptSearchMatch
{
    int32_t kind = 0;
    int32_t item = 0;
    std::string name;
    int32_t field = 0;
    int32_t index = 0;
    std::string text;
    int32_t start = 0;
};

struct ScriptSearch
{
    std::vector<ScriptSearchMatch> matches;
    bool more = false;
};

// native/api's IEngine::VariableKey, Variable and Variables; type in IEngine::VariableType's order
struct VariableKey
{
    std::string name;
    int32_t type = 3;
};

using VariablePath = std::vector<VariableKey>;

struct Variable
{
    VariableKey key;
    int32_t type = 0;
    std::string value;
    bool hidden = false;
    int32_t members = 0;
    bool membersIndexed = false;
};

struct Variables
{
    std::vector<Variable> variables;
    int32_t hiddenLeftOut = 0;
};

// native/api's PackageInfo
struct Package
{
    std::string name;
    std::string title;
    std::string author;
    std::string version;
    std::string description;
    std::string icon;
    bool mobile = false;
};

using Packages = std::vector<Package>;

// native/api's IEngine::LuaProblem
struct LuaProblem
{
    int32_t line = 0;
    std::string message;
};

// native/api's ErrorConsoleEntry
struct ErrorConsoleEntry
{
    int64_t n = 0;
    int64_t at = 0;
    bool debug = false;
    std::string object;
    std::string function;
    std::string event;
    std::string message;
    std::string kind;
    int32_t item = 0;
    int32_t line = 0;
};

// QPointF
struct Point
{
    double x = 0;
    double y = 0;
};

// native/api's PointerEvent; type in its Type's order: press, release, doubleClick, move, enter, leave, wheel
struct PointerEvent
{
    int32_t type = 3;
    Point position;
    int32_t button = 0;
    int32_t buttons = 0;
    int32_t modifiers = 0;
    int32_t wheelY = 0;
};

// native/api's MapRoomPlace, MapViewInfo, MapInfoLine, MapInfo and MapFrame; a frame's view is unset unless hasView
struct MapRoomPlace
{
    int32_t id = 0;
    Point position;
    std::string name;
};

struct MapView
{
    int32_t area = 0;
    std::string areaName;
    int32_t level = 0;
    double zoom = 0;
    double minZoom = 0;
    double maxZoom = 0;
    bool following = true;
    int32_t playerRoom = 0;
    double roomSize = 0;
    int64_t moved = 0;
    std::vector<MapRoomPlace> rooms;
    std::vector<int32_t> levels;
};

struct MapInfoLine
{
    std::string text;
    bool bold = false;
    bool italic = false;
    std::string color;
};

struct MapInfo
{
    std::vector<MapInfoLine> lines;
    std::string background;
    int32_t backgroundAlpha = 255;
};

struct MapFrame
{
    std::vector<uint8_t> png;
    Size size;
    bool viewOnly = true;
    bool hasView = false;
    MapView view;
    MapInfo info;
};

// native/api's MapDownload; state in MapDownload::State's order: none, downloading, loaded, failed, cancelled
struct MapDownload
{
    bool offered = false;
    std::string host;
    int32_t state = 0;
    std::string label;
    int32_t value = 0;
    int32_t maximum = 0;
    bool cancelable = false;
    std::string error;
};

// native/api's MapFile; operation in MapFile::Operation's order (load, save), state in MapFile::State's (running,
// done, failed, cancelled)
struct MapFile
{
    int32_t operation = 0;
    int32_t state = 0;
    std::string label;
    int32_t value = 0;
    int32_t maximum = 0;
    bool cancelable = false;
    std::string error;
};

// native/api's RoomMatch, match in RoomMatch::Match's order: exact, prefix, contains, id; and RoomList
struct RoomMatch
{
    int32_t id = 0;
    std::string name;
    int32_t areaId = 0;
    std::string area;
    int32_t match = 2;
    int32_t steps = -1;
};

struct RoomList
{
    std::vector<RoomMatch> rooms;
    bool more = false;
};

// native/api's RoomExitInfo and RoomDetails
struct RoomExit
{
    std::string direction;
    int32_t to = 0;
    std::string toName;
    bool locked = false;
};

struct RoomDetails
{
    int32_t id = 0;
    std::string name;
    int32_t areaId = 0;
    std::string area;
    int32_t x = 0;
    int32_t y = 0;
    int32_t z = 0;
    int32_t steps = -1;
    std::vector<RoomExit> exits;
    std::string symbol;
    int32_t env = -1;
    std::string color;
    int32_t weight = 1;
    bool locked = false;
};

// native/api's MapEnvInfo and MapAreaInfo
struct MapEnv
{
    int32_t env = 0;
    std::string color;
};

struct MapArea
{
    int32_t id = 0;
    std::string name;
};

// Named, as Swift takes a C++ template by a name alone
using MapEnvs = std::vector<MapEnv>;
using MapAreas = std::vector<MapArea>;

// IEngine::RoomEdit: each part is kept unless its has flag says otherwise
struct RoomEdit
{
    bool hasName = false;
    std::string name;
    bool hasSymbol = false;
    std::string symbol;
    bool hasEnv = false;
    int32_t env = 0;
    bool hasWeight = false;
    int32_t weight = 0;
    bool hasLocked = false;
    bool locked = false;
    bool hasPosition = false;
    int32_t x = 0;
    int32_t y = 0;
    int32_t z = 0;
};

// native/api's Sounds
struct Sounds
{
    bool played = false;
    bool scriptsMuted = false;
    bool gameMuted = false;
};

// native/api's RefusedCertificate; expires, in ms since the epoch, is unset unless hasExpires
struct Certificate
{
    std::string issuedTo;
    std::string issuer;
    bool hasExpires = false;
    int64_t expires = 0;
    std::string serial;
    bool expired = false;
    bool selfSigned = false;
    bool others = false;
    std::vector<std::string> errors;
};

// native/api's Replay
struct Replay
{
    bool playing = false;
    bool paused = false;
    int32_t speed = 0;
};

// native/api's PngImage
struct PngImage
{
    std::vector<uint8_t> png;
    Size size;
};

using Strings = std::vector<std::string>;

// One call of IEngineHost or IFrontend, as the app is to make it
struct Event
{
    enum class Kind : int32_t {
        // IEngineHost: profile, state (IEngineHost::ProfileState) and, for profileOpened, flag (passwordGiven)
        profileOpened,
        profileState,
        profilePasswordGiven,
        profileClosed,
        profilesChanged,
        // key and text (the value)
        engineStatus,
        // IFrontend, for profile, or the engine's own frontend when profile is empty: text, runs, flag (isPrompt),
        // time and lineId as IFrontend::line takes them; lineUpdated's flag2 is deleted
        line,
        lineUpdated,
        tail,
        cleared,
        // key and text (the value)
        status,
        // flag (wanted)
        hiddenInput,
        // text
        commandLine,
        // key (the title), text and number (expireMs)
        notify,
        // text, flag (assertive)
        announce,
        // number (ms)
        attention,
        moveTypedLine,
        // texts
        history,
        // ids
        linksChanged,
        // bars
        buttonBars,
        // commands
        commands,
        // bindings
        keyBindings,
        // windows, labels and textBoxes
        windows,
        // key (the window) and windowText
        windowText,
        // mainArea
        mainArea,
        // key (the window's name) and text
        windowCommandLine,
        // sounds
        sounds,
        // flag (offered)
        secureOffer,
        // flag (there is one) and certificate
        certificateRefused,
        // flag (recording) and text (the file)
        replayRecording,
        // replay
        replay,
        // The engine's: a script waits for the app's answer, which serveHost() gives
        hostRequest,
        // A script's file dialog waits for answerFilePick(): number (its id), flag (folder), text (the title) and key
        // (the folder to copy the file into)
        filePick,
        // number (a filePick's id): it waits no longer, unanswered, as a newer one replaced it or the engine stopped
        filePickEnded,
        packagesChanged,
        // key (the path), state (PackageInstallResult's order) and text (the error)
        packageInstalled,
        // errorEntry
        errorConsoleEntry,
        errorConsoleCleared,
        // flag (stopped)
        scriptsStopped,
        // flag (whether there is a frame) and mapFrame
        map,
        appMap,
        // mapDownload
        mapDownload,
        // mapFile
        mapFile,
        // number (the id openProfileLater() was given) and text (the engine's refusal, empty when it opened the
        // profile): the open is over, its profile loaded or refused
        openAnswered,
    };
    Sounds sounds;
    Certificate certificate;
    Replay replay;
    Kind kind = Kind::line;
    std::string profile;
    std::string key;
    std::string text;
    std::vector<std::string> texts;
    std::vector<ColorRun> runs;
    std::vector<int32_t> ids;
    std::vector<ButtonBar> bars;
    std::vector<AddonCommand> commands;
    std::vector<KeyBinding> bindings;
    std::vector<ScriptWindow> windows;
    std::vector<Label> labels;
    std::vector<TextBox> textBoxes;
    WindowText windowText;
    MainArea mainArea;
    ErrorConsoleEntry errorEntry;
    MapFrame mapFrame;
    MapDownload mapDownload;
    MapFile mapFile;
    int64_t time = 0;
    int64_t lineId = 0;
    int64_t number = 0;
    int32_t state = 0;
    bool flag = false;
    bool flag2 = false;
};

using EventSink = void (*)(void* context, const Event* event);

// One IEngineHost call a script makes that the app answers, and the answer
struct HostRequest
{
    enum class Kind : int32_t {
        // answer: text
        clipboardText,
        // text; no answer
        setClipboardText,
        // text (the URL, encoded); answer: flag (opened)
        openWebPage,
        // text; answer: flag (the app's screen reader took it)
        speakForScripts,
        // number (the id of a filePick waiting); no answer. A script asked for a file during the call the app's thread
        // waits in, which cannot return until the pick is answered: the app runs its own event loop once, briefly,
        // so that the player can, and is asked again until then.
        awaitFilePick,
    };
    Kind kind = Kind::clipboardText;
    std::string text;
    int64_t number = 0;
    bool flag = false;
};

struct HostAnswer
{
    std::string text;
    bool flag = false;
};

// Answers request into answer, on the thread that started the engine. It may call into the bridge, as the engine's
// thread serves calls while it waits.
using HostServer = void (*)(void* context, const HostRequest* request, HostAnswer* answer);
// How long a script's host request waits for the app to take it up before the script gets the answer for none: long
// enough for an app busy drawing, short enough that a script does not seem hung. A file pick waits with no limit. A
// function, as Swift does not import a constexpr variable of a namespace.
constexpr int hostRequestTimeoutMs()
{
    return 10000;
}

// The running engine; one per process, as Qt allows one application
struct Engine;

// Starts Qt and the engine on a thread of their own. configDir empty keeps the engine's files where Android's are, in
// QStandardPaths::AppDataLocation; else they go under it (tests). sink gets every event, and server every host request,
// with context; with no server, scripts get the answers for none: an empty clipboard, no page, the engine's own text
// to speech. Null while another engine runs, as Qt's application is one at a time, also one whose stop waits for the
// call it was asked in to return: stop()'s stopped tells when it no longer does.
Engine* start(const std::string& configDir, EventSink sink, HostServer server, void* context);
// Called, with its context, once the engine has stopped and another may start: on the thread whose call stopped it
using Stopped = void (*)(void* context);
// Saves and closes the open profiles, then stops Qt and its thread, then calls stopped, if given. A script's request
// still waiting gets the answer for none, as a file pick does an empty path. The sink does get filePickEnded for each
// pick the stop ends; it is LiveEngineControl that drops it, with every event after its stop(), so that its
// IEngineHost hears nothing more. Asked from inside a bridge call or a host answer (the event loop the app runs at
// awaitFilePick, a map file's cancelAsked), it returns at once and the stop happens as the outermost of them returns;
// the engine is not to be used after it.
void stop(Engine* engine, Stopped stopped = nullptr, void* context = nullptr);
// Answers the host requests waiting, through the server; from the thread that started the engine, else does nothing
void serveHost(Engine* engine);
// The player's answer to the filePick event id: the path chosen, empty for a cancel or a failure. From any thread until
// stop() is called, as stop() frees what it reaches, and without waiting for the engine's thread; an id no longer
// waiting, as one a newer pick replaced, is ignored. A pick asked in a call here waits with that call: with a
// HostServer, the app's thread is handed awaitFilePick meanwhile to show the picker; without one, only another thread
// can answer it.
void answerFilePick(Engine* engine, int64_t id, const std::string& path);

// IEngineControl
void setAppState(Engine* engine, bool active, bool minimized);
void save(Engine* engine);
std::vector<Profile> profiles(Engine* engine);
std::string saveProfile(Engine* engine, const Profile& profile);
std::string deleteProfile(Engine* engine, const std::string& name, bool onlyUnused);
std::string openProfile(Engine* engine, const std::string& name, const std::string& gamePassword,
                        const std::string& proxyPassword, bool connect, bool alongside);
// As openProfile(), without waiting: the open runs on Qt's thread, and the sink gets openAnswered with this id once it
// returns. A profile's first load installs Mudlet's default packages there, which takes seconds on a fast device, and
// a call that waits for it holds the app's thread as long.
void openProfileLater(Engine* engine, int64_t id, const std::string& name, const std::string& gamePassword,
                      const std::string& proxyPassword, bool connect, bool alongside);
std::string closeProfile(Engine* engine, const std::string& name);
bool restorePending(Engine* engine);
// Without waiting, as it answers nothing, and in order with the calls around it
void setFront(Engine* engine, const std::string& name);
void setStartScreenSize(Engine* engine, int32_t columns, int32_t rows);
void setStartMainWindowSize(Engine* engine, int32_t width, int32_t height);
void setStartMainWindowDevice(Engine* engine, const MainWindowDevice& device);

// IEngine, for the open profile named; each refuses a profile that is not open
// tls: -1 for the profile's own choice, 0 off, 1 on
std::string connectTo(Engine* engine, const std::string& profile, const std::string& host, int32_t port, int32_t tls);
std::string send(Engine* engine, const std::string& profile, const std::string& line);
std::string sendHidden(Engine* engine, const std::string& profile, const std::string& line);
std::string dismissHidden(Engine* engine, const std::string& profile);
std::string disconnectFromGame(Engine* engine, const std::string& profile);
std::string runLua(Engine* engine, const std::string& profile, const std::string& code);
std::string setScreenSize(Engine* engine, const std::string& profile, int32_t columns, int32_t rows);
// The completion, empty for none or a profile that is not open
std::string complete(Engine* engine, const std::string& profile, const std::string& text, bool fromHistory);
std::vector<std::string> history(Engine* engine, const std::string& profile);
// The link id of window ("main" for the main console) as it is now, into link
std::string link(Engine* engine, const std::string& profile, const std::string& window, int32_t id, Link& link);
// item: the index of its menu's item, -1 for the link itself
std::string followLink(Engine* engine, const std::string& profile, const std::string& window, int32_t id, int32_t item);
std::string pressButton(Engine* engine, const std::string& profile, int32_t id);
std::string activateCommand(Engine* engine, const std::string& profile, int32_t id);
// IEngine::KeyPress's order into result: 0 a binding ran, 1 a command ran, 2 no binding, 3 the line keeps the key.
// hasText false for a key that typed nothing the UI knows
std::string pressKey(Engine* engine, const std::string& profile, int32_t key, int32_t modifiers, bool hasText,
                     const std::string& text, int32_t& result);
std::string setMainWindowSize(Engine* engine, const std::string& profile, int32_t width, int32_t height);
std::string setMainWindowDevice(Engine* engine, const std::string& profile, const MainWindowDevice& device);
// Up to count rows of a console from row first, into text; false for a name that is not a console's or a profile that
// is not open
bool windowText(Engine* engine, const std::string& profile, const std::string& window, int32_t first, int32_t count,
                WindowText& text);
std::string placeUserWindow(Engine* engine, const std::string& profile, const std::string& name, const Rect& geometry,
                            bool floating);
std::string closeUserWindow(Engine* engine, const std::string& profile, const std::string& name);
std::string sendWindowCommandLine(Engine* engine, const std::string& profile, const std::string& name,
                                  const std::string& text);
// text: what the player typed, then what the box holds
std::string setTextBoxText(Engine* engine, const std::string& profile, const std::string& name, std::string& text);
std::string selectFrameTab(Engine* engine, const std::string& profile, const std::string& name);
std::string followLabelLink(Engine* engine, const std::string& profile, const std::string& label,
                            const std::string& href);
// The image file at path as PNG, into image; size -1 by -1 (or 0 by 0) for its own, frame -1 for the first
std::string image(Engine* engine, const std::string& profile, const std::string& path, const Size& size, int32_t frame,
                  PngImage& image);
std::string answerSecureOffer(Engine* engine, const std::string& profile, bool accept);
std::string setReplayRecording(Engine* engine, const std::string& profile, bool record);
std::string playReplay(Engine* engine, const std::string& profile, const std::string& path);
std::string setReplayPaused(Engine* engine, const std::string& profile, bool paused);
std::string stopReplay(Engine* engine, const std::string& profile);
std::string changeReplaySpeed(Engine* engine, const std::string& profile, bool faster);
std::string dropOnMainConsole(Engine* engine, const std::string& profile, const Strings& paths, const std::string& text,
                              int32_t x, int32_t y);
std::string setScriptsStopped(Engine* engine, const std::string& profile, bool stopped);
std::string setTimeStamps(Engine* engine, const std::string& profile, bool shown);
std::string proxy(Engine* engine, const std::string& profile, Proxy& proxy);
std::string setProxy(Engine* engine, const std::string& profile, const Proxy& proxy);
std::string settings(Engine* engine, const std::string& profile, const Strings& keys, VariantMap& values);
std::string setSettings(Engine* engine, const std::string& profile, const VariantMap& values,
                        RefusedList& refused);
// The script item calls take kind in IEngine::ScriptItemKind's order
std::string scriptItems(Engine* engine, const std::string& profile, int32_t kind, ScriptItems& items);
std::string scriptItem(Engine* engine, const std::string& profile, int32_t kind, int32_t item, VariantMap& fields);
std::string addScriptItem(Engine* engine, const std::string& profile, int32_t kind, int32_t parent, int32_t position,
                          bool folder, const std::string& name, int32_t& id);
std::string editScriptItem(Engine* engine, const std::string& profile, int32_t kind, int32_t item,
                           const VariantMap& fields);
std::string enableScriptItem(Engine* engine, const std::string& profile, int32_t kind, int32_t item, bool enabled);
std::string moveScriptItem(Engine* engine, const std::string& profile, int32_t kind, int32_t item, int32_t parent,
                           int32_t position);
std::string deleteScriptItem(Engine* engine, const std::string& profile, int32_t kind, int32_t item);
std::string searchScriptItems(Engine* engine, const std::string& profile, const std::string& text, bool caseSensitive,
                              bool wholeWord, int32_t limit, ScriptSearch& search);
std::string variables(Engine* engine, const std::string& profile, const VariablePath& path, bool showHidden,
                      Variables& variables);
std::string packages(Engine* engine, const std::string& profile, Packages& packages);
std::string installPackage(Engine* engine, const std::string& profile, const std::string& path);
std::string uninstallPackage(Engine* engine, const std::string& profile, const std::string& name);
// false for code that compiles, or a profile that is not open; else its problem, into problem
bool checkLua(Engine* engine, const std::string& profile, const std::string& code, LuaProblem& problem);
// Empty for a profile that is not open
std::vector<ErrorConsoleEntry> errorConsole(Engine* engine, const std::string& profile);
std::string clearErrorConsole(Engine* engine, const std::string& profile);

// map: IEngine::MapTarget's order, 0 the mapper window's map, 1 the app's own
// What the UI's pointer did on a script window (IEngine::pointer())
std::string pointer(Engine* engine, const std::string& profile, const std::string& window, const PointerEvent& event);
std::string mapPointer(Engine* engine, const std::string& profile, const PointerEvent& event);
std::string setMapViewOnly(Engine* engine, const std::string& profile, bool viewOnly);
std::string setMapScale(Engine* engine, const std::string& profile, double scale, double density);
std::string setAppMapSize(Engine* engine, const std::string& profile, const Size& size, double scale);
std::string appMapPointer(Engine* engine, const std::string& profile, const PointerEvent& event);
std::string findRooms(Engine* engine, const std::string& profile, const std::string& text, RoomList& list);
std::string showRoom(Engine* engine, const std::string& profile, int32_t map, int32_t room);
std::string moveMap(Engine* engine, const std::string& profile, int32_t map, const Point& pan, double zoom,
                    const Point& about, int64_t seq);
std::string followPlayer(Engine* engine, const std::string& profile, int32_t map);
std::string showMapLevel(Engine* engine, const std::string& profile, int32_t map, int32_t level);
std::string showMapArea(Engine* engine, const std::string& profile, int32_t map, int32_t area);
std::string roomInfo(Engine* engine, const std::string& profile, int32_t room, RoomDetails& details);
std::string walkToRoom(Engine* engine, const std::string& profile, int32_t room);
std::string mapAreas(Engine* engine, const std::string& profile, MapAreas& areas);
// Each edit gives the room to show after it into details
std::string editRoom(Engine* engine, const std::string& profile, int32_t room, const RoomEdit& edit,
                     RoomDetails& details);
std::string setRoomExit(Engine* engine, const std::string& profile, int32_t room, const std::string& direction,
                        int32_t to, bool bothWays, RoomDetails& details);
std::string lockRoomExit(Engine* engine, const std::string& profile, int32_t room, const std::string& direction,
                         bool locked, RoomDetails& details);
std::string addRoom(Engine* engine, const std::string& profile, int32_t beside, const std::string& direction,
                    RoomDetails& details);
std::string deleteRoom(Engine* engine, const std::string& profile, int32_t room);
std::string setPlayerRoom(Engine* engine, const std::string& profile, int32_t room);
std::string renameArea(Engine* engine, const std::string& profile, int32_t area, const std::string& name);
std::string mapEnvs(Engine* engine, const std::string& profile, MapEnvs& envs);
std::string downloadMap(Engine* engine, const std::string& profile);
std::string cancelMapDownload(Engine* engine, const std::string& profile);
// Asked, with its context, on the thread that called loadMapFile() or saveMapFile(), which waits for the engine's
// thread to ask between the steps of the load or save: true stops it. Null asks nothing. It may stop() the engine, but
// a call into the engine from it is refused, as the engine's thread is waiting for the answer: one that gives a refusal
// says so, and the others do nothing and give their empty answer.
using CancelAsked = bool (*)(void* context);
std::string loadMapFile(Engine* engine, const std::string& profile, const std::string& path, CancelAsked cancelAsked,
                        void* context);
std::string saveMapFile(Engine* engine, const std::string& profile, const std::string& path, CancelAsked cancelAsked,
                        void* context);
std::string deleteMap(Engine* engine, const std::string& profile);

} // namespace mudlet_bridge
