#pragma once

#include "IFrontend.h"

// An IFrontend that shows nothing, for a test to override what it looks at
class NullFrontend : public IFrontend
{
public:
    void line(const QString&, const QList<ColorRun>&, bool, qint64, qint64) override {}
    void lineUpdated(qint64, const QString&, const QList<ColorRun>&, bool, bool) override {}
    void tail(const QString&, const QList<ColorRun>&, bool, qint64) override {}
    void cleared() override {}
    void notify(const QString&, const QString&, int) override {}
    void status(const QString&, const QString&) override {}
    void hiddenInput(bool) override {}
    void history(const QStringList&) override {}
    void commandLine(const QString&) override {}
    void announce(const QString&, bool) override {}
    void linksChanged(const QList<int>&) override {}
    void attention(int) override {}
    void moveTypedLine() override {}
    void windows(const QList<ScriptWindowInfo>&, const QList<LabelInfo>&, const QList<TextBoxInfo>&) override {}
    void windowText(const QString&, const WindowText&) override {}
    void mainArea(const MainArea&) override {}
    void windowCommandLine(const QString&, const QString&) override {}
    void buttonBars(const QList<ButtonBar>&) override {}
    void commands(const QList<AddonCommandInfo>&) override {}
    void keyBindings(const QList<KeyBinding>&) override {}
    void map(const std::optional<MapFrame>&) override {}
    void appMap(const std::optional<MapFrame>&) override {}
    void mapDownload(const MapDownload&) override {}
    void mapFile(const MapFile&) override {}
    void sounds(const Sounds&) override {}
    void packagesChanged() override {}
    void packageInstalled(const QString&, PackageInstallResult, const QString&) override {}
    void errorConsoleEntry(const ErrorConsoleEntry&) override {}
    void errorConsoleCleared() override {}
    void secureOffer(bool) override {}
    void certificateRefused(const std::optional<RefusedCertificate>&) override {}
    void scriptsStopped(bool) override {}
    void replayRecording(bool, const QString&) override {}
    void replay(const Replay&) override {}
};
