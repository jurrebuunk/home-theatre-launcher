#pragma once

#include "Config.h"
#include "Sources.h"
#include "UnitBackend.h"

#include <QObject>
#include <QHash>
#include <QSet>
#include <QTimer>

#include <optional>

// launcher → launching → running → closing → launcher, plus error recovery.
// One app is in front (the foreground state machine); others can be
// suspended: they keep running behind home (playing, muted or frozen) until
// they are resumed or closed. Every request is ignored unless the controller
// is idle, so repeated activation is harmless.
class LifecycleController : public QObject
{
    Q_OBJECT
    Q_PROPERTY(QString state READ stateName NOTIFY changed)
    Q_PROPERTY(QString appId READ appId NOTIFY changed)
    Q_PROPERTY(QString appLabel READ appLabel NOTIFY changed)
    Q_PROPERTY(QString appIcon READ appIcon NOTIFY changed)
    Q_PROPERTY(int lastIndex READ lastIndex NOTIFY changed)
    Q_PROPERTY(QString errorKind READ errorKind NOTIFY changed)
    Q_PROPERTY(QString errorTitle READ errorTitle NOTIFY changed)
    Q_PROPERTY(QString errorDetails READ errorDetails NOTIFY changed)
    Q_PROPERTY(bool cleanupIncomplete READ cleanupIncomplete NOTIFY changed)
    // ms since the epoch when the current app became ready (0 when none)
    Q_PROPERTY(qint64 runningSince READ runningSince NOTIFY changed)
    // Moonlight stream being played (host, hostName, appId, appName); empty for plain apps.
    Q_PROPERTY(QVariantMap session READ session NOTIFY changed)
    // Closing: [{label, state}] for the app and each of its system units;
    // state is "running", "stopping" or "stopped".
    Q_PROPERTY(QVariantList steps READ steps NOTIFY stepsChanged)
    // False while the app in front has no window of its own on screen (an app
    // whose window is optional, e.g. AirPlay music): the launcher stays up.
    Q_PROPERTY(bool appOnScreen READ appOnScreen NOTIFY changed)
    // The app in front may be suspended instead of closed.
    Q_PROPERTY(bool canSuspend READ canSuspend NOTIFY changed)
    // Suspended apps, newest first: [{id, label, title, remote, since, whileSuspended, art, session}].
    Q_PROPERTY(QVariantList suspended READ suspendedVariant NOTIFY suspendedChanged)
    // A launch waiting for "this closes that": {id, label, closes: [{id, label, title}]}; empty otherwise.
    Q_PROPERTY(QVariantMap pendingLaunch READ pendingLaunch NOTIFY pendingChanged)

public:
    enum class State { Launcher, Launching, Running, Closing, Error };
    enum class ErrorKind { None, StartFailed, StopIncomplete };
    // How long a running app may be without its window before that counts as closed.
    static constexpr int WindowHandoffMs = 2000;

    LifecycleController(const Config *config, UnitBackend *backend, WindowSource *windows, NameSource *names,
                        QObject *parent = nullptr);

    State state() const { return m_state; }
    const Config *config() const { return m_config; }
    QString stateName() const;
    QString appId() const { return m_app.id; }
    QString appLabel() const { return m_app.label; }
    QString appIcon() const { return m_app.icon; }
    int lastIndex() const { return m_lastIndex; }
    QString errorKind() const;
    QString errorTitle() const;
    QString errorDetails() const { return m_errorDetails; }
    bool cleanupIncomplete() const { return m_cleanupIncomplete; }
    qint64 runningSince() const { return m_runningSince; }
    QVariantMap session() const { return m_session; }
    QVariantList steps() const;
    bool canSuspend() const { return m_state == State::Running && m_app.suspendEnable; }
    bool appOnScreen() const { return !m_app.readyWindowOptional || m_frontWindow; }
    // An optional window may (not) be shown: off while AirPlay only plays
    // sound, so a window UxPlay left behind does not cover Now Playing.
    void setOptionalWindowAllowed(bool allowed);
    QVariantList suspendedVariant() const;
    QVariantMap pendingLaunch() const;
    bool hasLocalSuspended() const;

    // Adopt still-running apps after a launcher restart, stop strays.
    void startup();

    Q_INVOKABLE void launch(const QString &id);
    // A Files app's video, full screen in its player (mpv).
    Q_INVOKABLE void play(const QString &id, const QString &file, const QString &title);
    // Launch app `id` with extra arguments (e.g. `stream <host> <app>`) as a
    // session; `session.appName` replaces the label while it runs.
    void launchSession(const QString &id, const QStringList &arguments, const QVariantMap &session);
    // Close the app in front (or leave an error / the launcher's panels).
    Q_INVOKABLE void home();
    // The Home button: suspend the app in front when it allows that, else close it.
    Q_INVOKABLE void goHome();
    Q_INVOKABLE void suspend();
    // Sleep over the app in front: it stays in front (waking returns straight
    // into it) but plays, goes quiet or freezes as it would when suspended.
    void setAsleep(bool asleep);
    Q_INVOKABLE void resume(const QString &id);
    Q_INVOKABLE void closeSuspended(const QString &id);
    Q_INVOKABLE bool isSuspended(const QString &id) const;
    // Answer to pendingLaunch: close what it names, then launch.
    Q_INVOKABLE void confirmLaunch();
    Q_INVOKABLE void cancelLaunch();
    // A suspended stream ended on its host.
    void dropRemote(const QString &id);
    // A game runs on a streaming host (started here or from another device)
    // without a stream: it shows as suspended, so A resumes it.
    void addRemote(const QString &id, const QVariantMap &session);
    Q_INVOKABLE void retry();
    Q_INVOKABLE void stopAgain();
    Q_INVOKABLE void dismiss();

    // Demo/screenshot support: show a state without touching any process.
    void debugShow(const QString &state, const QString &appId, const QString &errorKind);
    void debugSession(const QVariantMap &session);
    void debugSteps(const QVariantList &units, const QStringList &states);
    void debugSuspend(const QString &appId, const QVariantMap &session, bool remote);

Q_SIGNALS:
    void changed();
    void homeAtLauncher();
    void stepsChanged();
    void suspendedChanged();
    void pendingChanged();
    // A suspended app stopped by itself (crash, quit from inside).
    void suspendedExited(const QString &label);
    // Sound of an app's unit on/off while it is suspended (whileSuspended = mute).
    void muteRequested(const QString &unit, bool muted);
    // Suspended streams live on their host: Moonlight resumes or quits them.
    void resumeRemoteRequested(const QString &id, const QVariantMap &session);
    void closeRemoteRequested(const QString &id, const QVariantMap &session);

private:
    struct Suspended {
        AppSpec app;             // with the session applied (command, label, ready rule)
        QStringList arguments;
        QVariantMap session;
        qint64 runningSince = 0;
        qint64 since = 0;
        QList<quint32> windows;  // its windows when it was suspended
        QSet<quint32> baseline;
        bool sawName = false;
        bool remote = false;     // a stream: nothing runs here, the game runs on the host
    };

    void setState(State s);
    void setSession(const QStringList &arguments, const QVariantMap &session);
    static void applySession(AppSpec &app, const QStringList &arguments, const QVariantMap &session);
    static QString stateFile();
    void saveState() const;
    bool alive(int op) const { return op == m_op; }
    void runHook(const QStringList &argv, int op, std::function<void(bool, const QString &)> next);
    void startSystemUnits(int index, int op);
    void startApp(int op);
    void refreshUnitState();
    void evaluate();
    bool windowMatches(const WindowInfo &w) const;
    std::optional<WindowInfo> matchingWindow() const;
    void failStart(const QString &reason);
    void beginClose();
    void stopSystemUnits(int index, int op);
    void verifyStopped(int op);
    void finishClose(int op);
    void onStopDeadline(int op);
    void fetchJournal();
    void stopStraySystemUnits();

    int suspendedIndex(const QString &id) const;
    // Pause / mute (or undo that) for a suspended app.
    void applySuspended(const AppSpec &app, bool on);
    void checkSuspended(const QString &unit);
    void suspendedEnded(int index);
    // A system unit another (suspended) app still needs.
    bool unitInUse(const QString &unit) const;
    QStringList conflictsFor(const AppSpec &spec, const QStringList &arguments, const QVariantMap &session) const;
    void continueQueue();

    const Config *m_config;
    UnitBackend *m_backend;
    WindowSource *m_windows;
    NameSource *m_names;

    State m_state = State::Launcher;
    AppSpec m_app;
    int m_lastIndex = 0;
    int m_op = 0;
    qint64 m_runningSince = 0;
    QVariantMap m_session;
    QHash<QString, QString> m_stepState; // "" (app) or unit name → state
    void setStep(const QString &key, const QString &state);
    QStringList m_sessionArguments;

    UnitBackend::UnitState m_unit;
    bool m_unitKnown = false;
    bool m_unitStarted = false;
    int m_unitQuery = 0; // only the newest state query counts
    QSet<quint32> m_baseline;
    QSet<quint32> m_seenWindows; // matching windows while in front
    bool m_sawWindow = false;
    bool m_sawName = false;
    bool m_frontWindow = false; // readyWindowOptional: its window is there
    bool m_optionalWindowAllowed = true;
    void updateFrontWindow();

    QList<Suspended> m_suspended;
    bool m_asleepApplied = false;
    struct Pending {
        QString id;
        QStringList arguments;
        QVariantMap session;
        QStringList closes;
    };
    std::optional<Pending> m_pending;
    QStringList m_closeQueue;
    bool m_confirmed = false;

    ErrorKind m_errorKind = ErrorKind::None;
    ErrorKind m_pendingError = ErrorKind::None;
    QString m_errorReason;
    QString m_errorDetails;
    bool m_cleanupIncomplete = false;
    AppSpec m_blockedApp;

    QTimer m_startTimer;
    QTimer m_stopTimer;
    // A matching window vanished while the process lives: wait for its next one
    // (e.g. Moonlight's menu window handing over to the stream window).
    QTimer m_windowGone;
};
