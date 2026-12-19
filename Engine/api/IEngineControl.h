#pragma once

#include "Profile.h"

#include <QList>
#include <QString>

class IEngine;
struct MainWindowDevice;

// What the host asks of the whole engine, apart from any one profile: its profiles, and the app's state. A profile it
// starts is told to IEngineHost, with the IEngine that runs it.
class IEngineControl
{
public:
    virtual ~IEngineControl() = default;
    // The app in front (active) or not, and its window minimized or sent to the background; leaving the front saves,
    // answered as one save() is
    virtual void setAppState(bool active, bool minimized) = 0;
    // Writes every open profile now, as the system may stop the engine without warning. While the engine runs, each
    // call is answered by one engineStatus "save", in the order called:
    // - "saved" once the profiles are written: at once when no profile runs, loads or closes, unless a close since the
    //   last answer did not save; after a load ends; or once the closing ones, which save themselves, have closed
    // - "not saved: " and why, the profiles still running being written all the same; the reasons, joined by "; ":
    //   - a close that did not write its profile, since the last answer or while the save waited or ran
    //   - a profile a script opened with loadProfile() that closed unsaved since the last answer
    //   - the save's own error, or why it ended unanswered
    // - "not saved: closing", as the engine stops, for one still waiting, followed by the closes that did not write
    //   their profile, each after "; "
    // One called while a save runs is answered after it, by the save that follows it, which keeps what changed since
    // the running one began. A load that never ends, or a profile stuck stopping, leaves the saves waiting for it
    // unanswered. A profile whose close failed can be named twice in one answer, for its close and in the save's own
    // error. A close that failed while another profile loaded can be named again by a later answer, a profile's own
    // close then as a script's, as the loading profile's session lists it too. The host must not call save() from
    // within engineStatus, where the answers would come out of order; the Swift host, which hops to the main actor
    // first, never does.
    virtual void save() = 0;

    // The last opened or created first. The others return why they did nothing, empty once done.
    virtual QList<Profile> profiles() const = 0;
    // Creates a profile, or updates the one with that name, ignoring case
    virtual QString saveProfile(const Profile& profile) = 0;
    // With onlyUnused, a profile that holds more than its connection details is left as it is, and that is no refusal
    virtual QString deleteProfile(const QString& name, bool onlyUnused) = 0;
    // Starts that profile. With alongside, beside those open, leaving it as it is if already open; without, first
    // closing and saving the others. The passwords are for this run only.
    virtual QString openProfile(const QString& name, const ProfilePasswords& passwords, bool connect, bool alongside) = 0;
    // Saves and closes that open profile
    virtual QString closeProfile(const QString& name) = 0;
    // What takes a version 13 UI's profile requests while no profile is open: a connect or Lua there may open one
    virtual IEngine* defaultSession() = 0;
    // Whether a restore is yet to reopen a profile the engine before this one had open
    virtual bool restorePending() const = 0;
    // The open profile the player now looks at, as a desktop tab brought forward
    virtual void setFront(const QString& name) = 0;
    // The UI's console in characters, Mudlet's main window in pixels and what it is drawn on, as each profile opened
    // later starts with them until its own socket gives its own: kept, not given to the profiles open now
    virtual void setStartScreenSize(int columns, int rows) = 0;
    virtual void setStartMainWindowSize(int width, int height) = 0;
    virtual void setStartMainWindowDevice(const MainWindowDevice& device) = 0;
};
