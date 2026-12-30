#include "LifecycleController.h"

#include <QDateTime>
#include <algorithm>
#include <QDir>
#include <QFile>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>

#include <QLoggingCategory>
#include <QRegularExpression>
#include <QStandardPaths>

#include <csignal>

Q_LOGGING_CATEGORY(lcLife, "htl.lifecycle")

LifecycleController::LifecycleController(const Config *config, UnitBackend *backend, WindowSource *windows,
                                         NameSource *names, QObject *parent)
    : QObject(parent)
    , m_config(config)
    , m_backend(backend)
    , m_windows(windows)
    , m_names(names)
{
    m_startTimer.setSingleShot(true);
    m_stopTimer.setSingleShot(true);
    connect(&m_startTimer, &QTimer::timeout, this, [this] {
        if (m_state == State::Launching)
            failStart(QStringLiteral("%1 did not become ready within %2 s").arg(m_app.label).arg(m_app.startTimeout));
    });
    connect(&m_stopTimer, &QTimer::timeout, this, [this] { onStopDeadline(m_op); });
    m_windowGone.setSingleShot(true);
    m_windowGone.setInterval(WindowHandoffMs);
    connect(&m_windowGone, &QTimer::timeout, this, [this] {
        if (m_state != State::Running || matchingWindow())
            return;
        qCInfo(lcLife) << m_app.id << "window closed";
        beginClose();
    });

    connect(m_backend, &UnitBackend::unitChanged, this, [this](int bus, const QString &name) {
        if (bus == UnitBackend::User && name == m_app.unitName())
            refreshUnitState();
        else if (bus == UnitBackend::User)
            checkSuspended(name);
    });
    connect(m_windows, &WindowSource::windowsChanged, this, &LifecycleController::evaluate);
    connect(m_names, &NameSource::namesChanged, this, &LifecycleController::evaluate);
}

QString LifecycleController::stateName() const
{
    switch (m_state) {
    case State::Launcher: return QStringLiteral("launcher");
    case State::Launching: return QStringLiteral("launching");
    case State::Running: return QStringLiteral("running");
    case State::Closing: return QStringLiteral("closing");
    case State::Error: return QStringLiteral("error");
    }
    return {};
}

QString LifecycleController::errorKind() const
{
    switch (m_errorKind) {
    case ErrorKind::StartFailed: return QStringLiteral("start");
    case ErrorKind::StopIncomplete: return QStringLiteral("stop");
    case ErrorKind::None: break;
    }
    return {};
}

QString LifecycleController::errorTitle() const
{
    switch (m_errorKind) {
    case ErrorKind::StartFailed: return QStringLiteral("%1 didn’t start").arg(m_app.label);
    case ErrorKind::StopIncomplete: return QStringLiteral("%1 is still closing").arg(m_app.label);
    case ErrorKind::None: break;
    }
    return {};
}

void LifecycleController::setState(State s)
{
    if (s == m_state)
        return;
    qCInfo(lcLife) << "state" << stateName() << "->" << [s] {
        switch (s) {
        case State::Launcher: return "launcher";
        case State::Launching: return "launching";
        case State::Running: return "running";
        case State::Closing: return "closing";
        case State::Error: return "error";
        }
        return "";
    }() << m_app.id;
    if (m_asleepApplied && s != State::Running) {
        applySuspended(m_app, false);
        m_asleepApplied = false;
    }
    m_state = s;
    m_windowGone.stop();
    if (s != State::Running)
        m_frontWindow = false;
    if (s == State::Launcher) {
        m_sessionArguments.clear();
        m_session.clear();
        if (const AppSpec *a = m_config->app(m_app.id))
            m_app.label = a->label;
    }
    if (s == State::Launching)
        m_seenWindows.clear();
    if (s == State::Running)
        m_runningSince = QDateTime::currentMSecsSinceEpoch();
    else if (s != State::Closing)
        m_runningSince = 0;
    saveState();
    Q_EMIT changed();
    if (s == State::Launcher && (!m_closeQueue.isEmpty() || (m_pending && m_confirmed)))
        QTimer::singleShot(0, this, &LifecycleController::continueQueue);
}

// ---------------------------------------------------------------- startup

void LifecycleController::startup()
{
    // What ran before the restart: the app in front and the suspended ones.
    QJsonObject saved;
    {
        QFile f(stateFile());
        if (f.open(QIODevice::ReadOnly))
            saved = QJsonDocument::fromJson(f.readAll()).object();
    }
    auto args = [](const QJsonValue &v) {
        QStringList out;
        for (const auto &a : v.toArray())
            out << a.toString();
        return out;
    };
    QHash<QString, QJsonObject> wasSuspended;
    for (const auto &v : saved.value("suspended").toArray()) {
        const QJsonObject o = v.toObject();
        const AppSpec *spec = m_config->app(o.value("id").toString());
        if (!spec)
            continue;
        if (o.value("remote").toBool()) {
            // Nothing runs here for a stream: keep it until its host says otherwise.
            Suspended r;
            r.app = *spec;
            r.arguments = args(o.value("arguments"));
            r.session = o.value("session").toObject().toVariantMap();
            applySession(r.app, r.arguments, r.session);
            r.runningSince = o.value("runningSince").toVariant().toLongLong();
            r.since = o.value("since").toVariant().toLongLong();
            r.remote = true;
            m_suspended << r;
        } else {
            wasSuspended.insert(spec->id, o);
        }
    }
    // Before suspend the file held just the app in front: {id, arguments, session}.
    const QJsonObject front = saved.contains("id") ? saved : saved.value("foreground").toObject();

    m_backend->listActiveUnits(UnitBackend::User, QStringLiteral("htl-app-*.service"), [this, wasSuspended, front, args](const QStringList &units) {
        QString adopt;
        for (const QString &unit : units) {
            QString id = unit;
            id.remove(QStringLiteral("htl-app-")).remove(QStringLiteral(".service"));
            const AppSpec *spec = m_config->app(id);
            if (spec && wasSuspended.contains(id)) {
                const QJsonObject o = wasSuspended.value(id);
                Suspended r;
                r.app = *spec;
                r.arguments = args(o.value("arguments"));
                r.session = o.value("session").toObject().toVariantMap();
                applySession(r.app, r.arguments, r.session);
                r.runningSince = o.value("runningSince").toVariant().toLongLong();
                r.since = o.value("since").toVariant().toLongLong();
                r.sawName = !r.app.readyDbusName.isEmpty() && m_names->hasName(r.app.readyDbusName);
                qCInfo(lcLife) << "adopting suspended app" << id;
                m_backend->watch(UnitBackend::User, unit);
                // A frozen unit stays frozen; sound settings are per stream, so mute again.
                if (r.app.whileSuspended == QLatin1String("mute"))
                    Q_EMIT muteRequested(unit, true);
                m_suspended << r;
                continue;
            }
            if (spec && adopt.isEmpty()) {
                adopt = id;
                continue;
            }
            qCInfo(lcLife) << "stopping stray unit" << unit;
            m_backend->stopUnit(UnitBackend::User, unit, [](bool, const QString &) {});
        }
        std::sort(m_suspended.begin(), m_suspended.end(), [](const Suspended &a, const Suspended &b) { return a.since > b.since; });
        Q_EMIT suspendedChanged();
        if (adopt.isEmpty()) {
            saveState();
            stopStraySystemUnits();
            return;
        }
        qCInfo(lcLife) << "adopting running app" << adopt;
        m_app = *m_config->app(adopt);
        if (front.value("id").toString() == adopt)
            setSession(args(front.value("arguments")), front.value("session").toObject().toVariantMap());
        for (int i = 0; i < m_config->apps().size(); ++i)
            if (m_config->apps().at(i).id == adopt)
                m_lastIndex = i;
        ++m_op;
        m_unitStarted = true;
        m_unitKnown = false;
        m_baseline.clear();
        m_sawWindow = matchingWindow().has_value();
        m_names->watchName(m_app.readyDbusName);
        m_sawName = !m_app.readyDbusName.isEmpty() && m_names->hasName(m_app.readyDbusName);
        m_backend->watch(UnitBackend::User, m_app.unitName());
        setState(State::Running);
        refreshUnitState();
    });
}

void LifecycleController::stopStraySystemUnits()
{
    // Nothing runs: no system unit belonging to any app may stay active
    // (e.g. no Android container behind the home screen).
    for (const AppSpec &a : m_config->apps()) {
        for (const QString &u : a.systemUnits) {
            m_backend->unitState(UnitBackend::System, u, [this, u](const UnitBackend::UnitState &st) {
                if (st.isRunning() && m_state == State::Launcher && !unitInUse(u)) {
                    qCInfo(lcLife) << "stopping idle system unit" << u;
                    m_backend->stopUnit(UnitBackend::System, u, [](bool, const QString &) {});
                }
            });
        }
    }
}

// ---------------------------------------------------------------- launching

void LifecycleController::launch(const QString &id)
{
    launchSession(id, {}, {});
}

void LifecycleController::play(const QString &id, const QString &file, const QString &title)
{
    launchSession(id, {file}, {{QStringLiteral("appName"), title}, {QStringLiteral("file"), file}});
}

QString LifecycleController::stateFile()
{
    return QStandardPaths::writableLocation(QStandardPaths::RuntimeLocation)
        + QStringLiteral("/home-theatre-launcher-session.json");
}

// Kept so a restarted launcher still knows what runs in front, what is
// suspended and what streams.
void LifecycleController::saveState() const
{
    QJsonArray suspended;
    for (const Suspended &r : m_suspended)
        suspended << QJsonObject{{"id", r.app.id},
                                 {"arguments", QJsonArray::fromStringList(r.arguments)},
                                 {"session", QJsonObject::fromVariantMap(r.session)},
                                 {"runningSince", r.runningSince},
                                 {"since", r.since},
                                 {"remote", r.remote}};
    QJsonObject o{{"suspended", suspended}};
    if (m_state != State::Launcher && m_state != State::Error && !m_app.id.isEmpty())
        o.insert("foreground", QJsonObject{{"id", m_app.id},
                                           {"arguments", QJsonArray::fromStringList(m_sessionArguments)},
                                           {"session", QJsonObject::fromVariantMap(m_session)}});
    if (suspended.isEmpty() && !o.contains("foreground")) {
        QFile::remove(stateFile());
        return;
    }
    QFile f(stateFile());
    if (f.open(QIODevice::WriteOnly | QIODevice::Truncate))
        f.write(QJsonDocument(o).toJson(QJsonDocument::Compact));
}

void LifecycleController::applySession(AppSpec &app, const QStringList &arguments, const QVariantMap &session)
{
    if (session.isEmpty() && arguments.isEmpty())
        return;
    app.command += arguments;
    // A session can name its own ready window, e.g. Moonlight's stream window
    // instead of its menu window: home keeps the loading screen up until then.
    if (const QString title = session.value("readyTitle").toString(); !title.isEmpty()) {
        app.readyAppId.clear();
        app.readyAppIdRegex.clear();
        app.readyAnyWindow = false;
        app.readyTitleRegex = title;
        app.startTimeout = std::max(app.startTimeout, session.value("startTimeout").toInt());
    }
    if (!session.value("appName").toString().isEmpty())
        app.label = session.value("appName").toString();
}

void LifecycleController::setSession(const QStringList &arguments, const QVariantMap &session)
{
    m_sessionArguments = arguments;
    m_session = session;
    applySession(m_app, arguments, session);
    saveState();
}

void LifecycleController::launchSession(const QString &id, const QStringList &arguments, const QVariantMap &session)
{
    if (m_state != State::Launcher)
        return;
    const AppSpec *spec = m_config->app(id);
    if (!spec || (spec->type == QLatin1String("files") && arguments.isEmpty()))
        return; // a Files tile opens its shares; only its videos run (play())
    for (int i = 0; i < m_config->apps().size(); ++i)
        if (m_config->apps().at(i).id == id)
            m_lastIndex = i;

    if (const int i = suspendedIndex(id); i >= 0) {
        const Suspended &r = m_suspended.at(i);
        if (r.remote) {
            // The stream is started again (or another game of that host): Moonlight
            // itself asks before quitting a different game on the host.
            m_suspended.removeAt(i);
            saveState();
            Q_EMIT suspendedChanged();
        } else if (r.arguments == arguments) {
            resume(id); // the same app (or the same game) again
            return;
        }
    }
    if (!m_confirmed) {
        const QStringList closes = conflictsFor(*spec, arguments, session);
        if (!closes.isEmpty()) {
            m_pending = Pending{id, arguments, session, closes};
            Q_EMIT pendingChanged();
            return;
        }
    }

    if (m_cleanupIncomplete) {
        m_app = m_blockedApp;
        m_errorKind = ErrorKind::StopIncomplete;
        setState(State::Error);
        Q_EMIT changed();
        return;
    }

    m_app = *spec;
    setSession(arguments, session);
    m_errorKind = ErrorKind::None;
    m_pendingError = ErrorKind::None;
    m_errorReason.clear();
    m_errorDetails.clear();
    m_unitStarted = false;
    m_unitKnown = false;
    m_unit = {};
    m_sawWindow = false;
    m_sawName = false;
    m_baseline.clear();
    for (const WindowInfo &w : m_windows->windows())
        m_baseline.insert(w.id);
    m_names->watchName(m_app.readyDbusName);

    const int op = ++m_op;
    setState(State::Launching);
    m_startTimer.start(m_app.startTimeout * 1000);

    runHook(m_app.preStart, op, [this, op](bool ok, const QString &out) {
        if (!ok) {
            failStart(QStringLiteral("preStart hook failed: %1").arg(out));
            return;
        }
        startSystemUnits(0, op);
    });
}

void LifecycleController::runHook(const QStringList &argv, int op, std::function<void(bool, const QString &)> next)
{
    if (argv.isEmpty()) {
        next(true, QString());
        return;
    }
    m_backend->runCommand(argv, m_app.environment, m_app.hookTimeout, [this, op, next](bool ok, const QString &out) {
        if (alive(op))
            next(ok, out);
    });
}

void LifecycleController::startSystemUnits(int index, int op)
{
    if (index >= m_app.systemUnits.size()) {
        startApp(op);
        return;
    }
    const QString unit = m_app.systemUnits.at(index);
    m_backend->watch(UnitBackend::System, unit);
    m_backend->startUnit(UnitBackend::System, unit, [this, op, index, unit](bool ok, const QString &err) {
        if (!alive(op))
            return;
        if (!ok) {
            failStart(QStringLiteral("could not start %1: %2").arg(unit, err));
            return;
        }
        startSystemUnits(index + 1, op);
    });
}

void LifecycleController::startApp(int op)
{
    m_backend->resetFailed(UnitBackend::User, m_app.unitName());
    UnitBackend::TransientSpec spec;
    spec.name = m_app.unitName();
    spec.description = QStringLiteral("Home Theatre: %1").arg(m_app.label);
    spec.argv = m_app.command;
    spec.environment = m_app.environment;
    spec.workingDirectory = m_app.workingDirectory;
    spec.stopTimeoutSec = m_app.stopTimeout;
    m_backend->startTransient(spec, [this, op](bool ok, const QString &err) {
        if (!alive(op))
            return;
        if (!ok) {
            m_unitStarted = true;
            failStart(QStringLiteral("could not start %1: %2").arg(m_app.label, err));
            return;
        }
        m_unitStarted = true;
        refreshUnitState();
    });
}

void LifecycleController::refreshUnitState()
{
    if (m_app.id.isEmpty())
        return;
    const int op = m_op;
    // Queries take two D-Bus round trips and can overlap; an older one finishing
    // last (e.g. from the reset before a start) must not overwrite a newer state.
    const int query = ++m_unitQuery;
    m_backend->unitState(UnitBackend::User, m_app.unitName(), [this, op, query](const UnitBackend::UnitState &st) {
        if (!alive(op) || query != m_unitQuery)
            return;
        m_unit = st;
        m_unitKnown = true;
        evaluate();
    });
}

bool LifecycleController::windowMatches(const WindowInfo &w) const
{
    if (m_app.readyAnyWindow && !m_baseline.contains(w.id))
        return true;
    if (!m_app.readyAppId.isEmpty() && w.appId == m_app.readyAppId)
        return true;
    if (!m_app.readyAppIdRegex.isEmpty() && QRegularExpression(m_app.readyAppIdRegex).match(w.appId).hasMatch())
        return true;
    if (!m_app.readyTitleRegex.isEmpty() && QRegularExpression(m_app.readyTitleRegex).match(w.title).hasMatch())
        return true;
    return false;
}

std::optional<WindowInfo> LifecycleController::matchingWindow() const
{
    for (const WindowInfo &w : m_windows->windows())
        if (windowMatches(w))
            return w;
    return std::nullopt;
}

void LifecycleController::evaluate()
{
    if (m_state == State::Launching) {
        if (!m_unitStarted || !m_unitKnown)
            return;
        if (m_unit.isStopped() && m_app.exitOnUnitExit) {
            failStart(QStringLiteral("%1 %2").arg(m_app.label, m_unit.describe()));
            return;
        }
        const bool unitOk = m_unit.active == QLatin1String("active") || !m_app.exitOnUnitExit;
        const std::optional<WindowInfo> win = m_app.hasWindowRule() ? matchingWindow() : std::nullopt;
        const bool windowOk = !m_app.hasWindowRule() || m_app.readyWindowOptional || !m_windows->available()
            || win.has_value();
        const bool nameOk = m_app.readyDbusName.isEmpty() || m_names->hasName(m_app.readyDbusName);
        if (unitOk && windowOk && nameOk) {
            m_startTimer.stop();
            m_sawWindow = win.has_value();
            m_sawName = !m_app.readyDbusName.isEmpty();
            if (win)
                m_seenWindows.insert(win->id);
            setState(State::Running);
            updateFrontWindow();
            if (win)
                m_windows->activate(win->id);
        }
        return;
    }

    if (m_state == State::Running) {
        if (m_unitKnown && m_unit.isStopped() && m_app.exitOnUnitExit) {
            qCInfo(lcLife) << m_app.id << "exited:" << m_unit.describe();
            beginClose();
            return;
        }
        if (m_app.hasWindowRule())
            for (const WindowInfo &w : m_windows->windows())
                if (windowMatches(w) && !m_seenWindows.contains(w.id)) {
                    m_seenWindows.insert(w.id);
                    // A window that comes later (AirPlay starts mirroring): to the front.
                    if (m_app.readyWindowOptional && m_optionalWindowAllowed)
                        m_windows->activate(w.id);
                }
        updateFrontWindow();
        if (m_app.exitOnWindowClosed && m_app.hasWindowRule() && m_windows->available()) {
            if (matchingWindow()) {
                m_sawWindow = true;
                m_windowGone.stop();
            } else if (m_sawWindow && !m_windowGone.isActive()) {
                qCInfo(lcLife) << m_app.id << "window gone, waiting" << WindowHandoffMs << "ms for another";
                m_windowGone.start();
            }
        }
        if (m_app.exitOnDbusNameLost && !m_app.readyDbusName.isEmpty()) {
            if (m_names->hasName(m_app.readyDbusName))
                m_sawName = true;
            else if (m_sawName) {
                qCInfo(lcLife) << m_app.id << "lost bus name" << m_app.readyDbusName;
                beginClose();
                return;
            }
        }
    }
}

void LifecycleController::updateFrontWindow()
{
    const bool has = m_state == State::Running && m_app.readyWindowOptional && m_optionalWindowAllowed
        && matchingWindow().has_value();
    if (has == m_frontWindow)
        return;
    m_frontWindow = has;
    Q_EMIT changed();
}

void LifecycleController::setOptionalWindowAllowed(bool allowed)
{
    if (allowed == m_optionalWindowAllowed)
        return;
    m_optionalWindowAllowed = allowed;
    const bool before = m_frontWindow;
    updateFrontWindow();
    // Allowed again (mirroring resumed): bring its window up.
    if (allowed && m_frontWindow && !before)
        if (const auto w = matchingWindow())
            m_windows->activate(w->id);
}

void LifecycleController::failStart(const QString &reason)
{
    qCWarning(lcLife) << "start failed:" << reason;
    m_pendingError = ErrorKind::StartFailed;
    m_errorReason = reason;
    m_errorDetails = reason;
    fetchJournal();
    beginClose();
}

void LifecycleController::fetchJournal()
{
    const QString journalctl = QStandardPaths::findExecutable(QStringLiteral("journalctl"));
    if (journalctl.isEmpty() || !m_unitStarted)
        return;
    const QString unit = m_app.unitName();
    m_backend->runCommand({journalctl, QStringLiteral("--user"), QStringLiteral("-u"), unit, QStringLiteral("-n"),
                           QStringLiteral("15"), QStringLiteral("-o"), QStringLiteral("cat"),
                           QStringLiteral("--no-pager")},
                          {}, 3, [this, unit](bool, const QString &out) {
                              if (m_app.unitName() != unit || out.trimmed().isEmpty())
                                  return;
                              m_errorDetails += QStringLiteral("\n\n") + out.trimmed();
                              Q_EMIT changed();
                          });
}

// ---------------------------------------------------------------- closing

void LifecycleController::home()
{
    switch (m_state) {
    case State::Launching:
    case State::Running:
        beginClose();
        break;
    case State::Launcher:
        Q_EMIT homeAtLauncher();
        break;
    case State::Error:
        dismiss();
        break;
    case State::Closing:
        break;
    }
}

void LifecycleController::beginClose()
{
    if (m_state == State::Closing)
        return;
    const int op = ++m_op;
    m_startTimer.stop();
    m_stepState.clear();
    setStep(QString(), QStringLiteral("stopping"));
    for (const QString &u : m_app.systemUnits)
        setStep(u, QStringLiteral("running"));
    setState(State::Closing);
    // Budget: stop command + unit stop (systemd escalates to SIGKILL) + grace.
    m_stopTimer.start((m_app.stopTimeout * 2 + 5) * 1000);

    auto stopUnit = [this, op] {
        m_backend->stopUnit(UnitBackend::User, m_app.unitName(), [this, op](bool ok, const QString &err) {
            if (!alive(op))
                return;
            if (!ok)
                qCWarning(lcLife) << "stop job for" << m_app.unitName() << "ended:" << err;
            setStep(QString(), ok ? QStringLiteral("stopped") : QStringLiteral("stopping"));
            stopSystemUnits(m_app.systemUnits.size() - 1, op);
        });
    };
    if (m_app.stopCommand.isEmpty()) {
        stopUnit();
        return;
    }
    m_backend->runCommand(m_app.stopCommand, m_app.environment, m_app.stopTimeout,
                          [this, op, stopUnit](bool ok, const QString &out) {
                              if (!alive(op))
                                  return;
                              if (!ok)
                                  qCWarning(lcLife) << "stopCommand failed:" << out;
                              stopUnit();
                          });
}

void LifecycleController::stopSystemUnits(int index, int op)
{
    if (index < 0) {
        verifyStopped(op);
        return;
    }
    const QString unit = m_app.systemUnits.at(index);
    if (unitInUse(unit)) {
        setStep(unit, QStringLiteral("stopped"));
        stopSystemUnits(index - 1, op);
        return;
    }
    setStep(unit, QStringLiteral("stopping"));
    m_backend->stopUnit(UnitBackend::System, unit, [this, op, index, unit](bool ok, const QString &err) {
        if (!alive(op))
            return;
        if (!ok)
            qCWarning(lcLife) << "stop job for" << unit << "ended:" << err;
        setStep(unit, ok ? QStringLiteral("stopped") : QStringLiteral("stopping"));
        stopSystemUnits(index - 1, op);
    });
}

void LifecycleController::verifyStopped(int op)
{
    // Collect the state of the app unit and every system unit, then decide.
    struct Check {
        int pending = 0;
        QStringList stillRunning;
    };
    auto check = std::make_shared<Check>();
    const auto units = QList<QPair<UnitBackend::Bus, QString>>{{UnitBackend::User, m_app.unitName()}}
        + [this] {
              QList<QPair<UnitBackend::Bus, QString>> l;
              for (const QString &u : m_app.systemUnits)
                  if (!unitInUse(u))
                      l << qMakePair(UnitBackend::System, u);
              return l;
          }();
    check->pending = units.size();
    auto decide = [this, op, check] {
        if (!alive(op))
            return;
        if (!m_app.readyDbusName.isEmpty() && m_names->hasName(m_app.readyDbusName))
            check->stillRunning << m_app.readyDbusName;
        if (check->stillRunning.isEmpty()) {
            finishClose(op);
            return;
        }
        qCInfo(lcLife) << "still running:" << check->stillRunning;
        m_errorDetails = QStringLiteral("Still running: %1").arg(check->stillRunning.join(QStringLiteral(", ")));
        // Re-check shortly; bounded by the stop deadline.
        QTimer::singleShot(500, this, [this, op] {
            if (alive(op))
                verifyStopped(op);
        });
    };
    for (const auto &[bus, unit] : units) {
        m_backend->unitState(bus, unit, [check, decide, unit](const UnitBackend::UnitState &st) {
            if (st.isRunning())
                check->stillRunning << unit;
            if (--check->pending == 0)
                decide();
        });
    }
}

void LifecycleController::finishClose(int op)
{
    m_stopTimer.stop();
    runHook(m_app.postStop, op, [this](bool ok, const QString &out) {
        if (!ok) {
            qCWarning(lcLife) << "postStop hook failed:" << out;
            m_errorDetails += QStringLiteral("\npostStop hook failed: %1").arg(out);
        }
        m_cleanupIncomplete = false;
        m_unitStarted = false;
        if (m_pendingError == ErrorKind::StartFailed) {
            m_errorKind = ErrorKind::StartFailed;
            m_pendingError = ErrorKind::None;
            setState(State::Error);
        } else {
            m_errorKind = ErrorKind::None;
            setState(State::Launcher);
            stopStraySystemUnits();
        }
        Q_EMIT changed();
    });
}

void LifecycleController::onStopDeadline(int op)
{
    if (!alive(op) || m_state != State::Closing)
        return;
    ++m_op; // cancel the running stop chain
    m_closeQueue.clear();
    m_confirmed = false;
    if (m_pending) {
        m_pending.reset();
        Q_EMIT pendingChanged();
    }
    qCWarning(lcLife) << m_app.id << "did not stop in time";
    m_cleanupIncomplete = true;
    m_blockedApp = m_app;
    m_errorKind = ErrorKind::StopIncomplete;
    m_pendingError = ErrorKind::None;
    if (m_errorDetails.isEmpty())
        m_errorDetails = QStringLiteral("%1 did not stop within %2 s").arg(m_app.label).arg(m_app.stopTimeout * 2 + 5);
    setState(State::Error);
    Q_EMIT changed();
}

// ---------------------------------------------------------------- error actions

void LifecycleController::retry()
{
    if (m_state != State::Error || m_errorKind != ErrorKind::StartFailed)
        return;
    const QString id = m_app.id;
    const QStringList arguments = m_sessionArguments;
    const QVariantMap session = m_session;
    setState(State::Launcher);
    launchSession(id, arguments, session);
}

void LifecycleController::stopAgain()
{
    if (m_state != State::Error || m_errorKind != ErrorKind::StopIncomplete)
        return;
    m_backend->killUnit(UnitBackend::User, m_app.unitName(), SIGKILL);
    m_errorDetails.clear();
    beginClose();
}

void LifecycleController::dismiss()
{
    if (m_state != State::Error)
        return;
    setState(State::Launcher);
}

void LifecycleController::debugShow(const QString &state, const QString &appId, const QString &errorKind)
{
    if (const AppSpec *a = m_config->app(appId))
        m_app = *a;
    m_errorKind = errorKind == QLatin1String("start") ? ErrorKind::StartFailed
        : errorKind == QLatin1String("stop")          ? ErrorKind::StopIncomplete
                                                      : ErrorKind::None;
    m_errorDetails = m_errorKind == ErrorKind::StartFailed
        ? QStringLiteral("%1 exited with status 1 (exit-code)").arg(m_app.label)
        : QStringLiteral("Still running: htl-app-%1.service").arg(m_app.id);
    static const QHash<QString, State> states{{"launcher", State::Launcher}, {"launching", State::Launching},
                                              {"running", State::Running}, {"closing", State::Closing},
                                              {"error", State::Error}};
    m_state = states.value(state, State::Launcher);
    m_runningSince = m_state == State::Running ? QDateTime::currentMSecsSinceEpoch() - 84 * 60 * 1000 : 0;
    Q_EMIT changed();
}

void LifecycleController::setStep(const QString &key, const QString &state)
{
    if (m_stepState.value(key) == state && m_stepState.contains(key))
        return;
    m_stepState.insert(key, state);
    Q_EMIT stepsChanged();
}

QVariantList LifecycleController::steps() const
{
    // "Session" for the app process itself, then each unit by its name without ".service".
    QVariantList out;
    out << QVariantMap{{"label", QStringLiteral("Session")}, {"state", m_stepState.value(QString(), QStringLiteral("running"))}};
    for (const QString &u : m_app.systemUnits) {
        QString name = u;
        if (name.endsWith(QLatin1String(".service")))
            name.chop(8);
        out << QVariantMap{{"label", name}, {"state", m_stepState.value(u, QStringLiteral("running"))}};
    }
    return out;
}

void LifecycleController::debugSteps(const QVariantList &units, const QStringList &states)
{
    m_app.systemUnits.clear();
    for (const QVariant &u : units)
        m_app.systemUnits << u.toString();
    m_stepState.clear();
    m_stepState.insert(QString(), states.value(0));
    for (int i = 0; i < m_app.systemUnits.size(); ++i)
        m_stepState.insert(m_app.systemUnits.at(i), states.value(i + 1));
    Q_EMIT stepsChanged();
}

void LifecycleController::debugSession(const QVariantMap &session)
{
    m_session = session;
    m_app.label = session.value("appName").toString();
    Q_EMIT changed();
}

// ---------------------------------------------------------------- suspend

void LifecycleController::goHome()
{
    if (canSuspend())
        suspend();
    else
        home();
}

void LifecycleController::suspend()
{
    if (!canSuspend())
        return;
    Suspended r;
    r.app = m_app;
    r.arguments = m_sessionArguments;
    r.session = m_session;
    r.runningSince = m_runningSince;
    r.since = QDateTime::currentMSecsSinceEpoch();
    r.baseline = m_baseline;
    r.sawName = m_sawName;
    for (const WindowInfo &w : m_windows->windows())
        if (m_seenWindows.contains(w.id) || windowMatches(w))
            r.windows << w.id;
    // A stream: the game keeps running on the host, the local client closes.
    r.remote = !m_session.value("host").toString().isEmpty();
    qCInfo(lcLife) << "suspend" << m_app.id << (r.remote ? "(on its host)" : r.app.whileSuspended);
    m_suspended.prepend(r);
    Q_EMIT suspendedChanged();
    if (r.remote) {
        beginClose();
        return;
    }
    applySuspended(r.app, true);
    ++m_op; // nothing of the foreground machine may touch it now
    m_startTimer.stop();
    m_stopTimer.stop();
    m_unitStarted = false;
    m_unitKnown = false;
    setState(State::Launcher);
    m_app = AppSpec();
}

void LifecycleController::setAsleep(bool asleep)
{
    const bool apply = asleep && m_state == State::Running && m_app.suspendEnable;
    if (apply == m_asleepApplied)
        return;
    qCInfo(lcLife) << (apply ? "asleep over" : "awake in") << m_app.id;
    applySuspended(m_app, apply);
    m_asleepApplied = apply;
}

void LifecycleController::resume(const QString &id)
{
    if (m_state != State::Launcher)
        return;
    const int i = suspendedIndex(id);
    if (i < 0)
        return;
    if (m_suspended.at(i).remote) {
        Q_EMIT resumeRemoteRequested(id, m_suspended.at(i).session);
        return;
    }
    const Suspended r = m_suspended.takeAt(i);
    Q_EMIT suspendedChanged();
    applySuspended(r.app, false);
    qCInfo(lcLife) << "resume" << id;
    for (int k = 0; k < m_config->apps().size(); ++k)
        if (m_config->apps().at(k).id == id)
            m_lastIndex = k;
    m_app = r.app;
    m_sessionArguments = r.arguments;
    m_session = r.session;
    m_baseline = r.baseline;
    m_errorKind = ErrorKind::None;
    m_pendingError = ErrorKind::None;
    ++m_op;
    m_unitStarted = true;
    m_unitKnown = false;
    m_sawName = r.sawName;
    m_sawWindow = false;
    std::optional<quint32> window;
    for (const WindowInfo &w : m_windows->windows())
        if (r.windows.contains(w.id)) {
            window = w.id;
            m_sawWindow = true;
            m_seenWindows.insert(w.id);
        }
    if (!window)
        if (const auto w = matchingWindow()) {
            window = w->id;
            m_sawWindow = true;
        }
    setState(State::Running);
    m_runningSince = r.runningSince;
    updateFrontWindow();
    Q_EMIT changed();
    if (window)
        m_windows->activate(*window);
    refreshUnitState();
}

void LifecycleController::closeSuspended(const QString &id)
{
    if (m_state != State::Launcher)
        return;
    const int i = suspendedIndex(id);
    if (i < 0)
        return;
    const Suspended r = m_suspended.takeAt(i);
    Q_EMIT suspendedChanged();
    saveState();
    if (r.remote) {
        Q_EMIT closeRemoteRequested(id, r.session);
        if (m_state == State::Launcher && (!m_closeQueue.isEmpty() || m_pending))
            QTimer::singleShot(0, this, &LifecycleController::continueQueue);
        return;
    }
    qCInfo(lcLife) << "close suspended" << id;
    applySuspended(r.app, false); // a frozen app cannot handle its stop signal
    for (int k = 0; k < m_config->apps().size(); ++k)
        if (m_config->apps().at(k).id == id)
            m_lastIndex = k;
    m_app = r.app;
    m_sessionArguments = r.arguments;
    m_session = r.session;
    m_runningSince = r.runningSince;
    m_errorKind = ErrorKind::None;
    m_pendingError = ErrorKind::None;
    m_errorDetails.clear();
    m_unitStarted = true;
    beginClose();
}

bool LifecycleController::isSuspended(const QString &id) const
{
    return suspendedIndex(id) >= 0;
}

bool LifecycleController::hasLocalSuspended() const
{
    return std::any_of(m_suspended.cbegin(), m_suspended.cend(), [](const Suspended &r) { return !r.remote; });
}

void LifecycleController::dropRemote(const QString &id)
{
    const int i = suspendedIndex(id);
    if (i < 0 || !m_suspended.at(i).remote)
        return;
    qCInfo(lcLife) << "suspended stream ended on its host:" << id;
    m_suspended.removeAt(i);
    saveState();
    Q_EMIT suspendedChanged();
}

void LifecycleController::addRemote(const QString &id, const QVariantMap &session)
{
    const AppSpec *spec = m_config->app(id);
    if (!spec || suspendedIndex(id) >= 0 || (m_state != State::Launcher && m_state != State::Error && m_app.id == id))
        return;
    qCInfo(lcLife) << "running on its host:" << session.value("appName").toString();
    Suspended r;
    r.app = *spec;
    r.session = session;
    applySession(r.app, {}, session);
    r.since = QDateTime::currentMSecsSinceEpoch();
    r.runningSince = r.since;
    r.remote = true;
    m_suspended.prepend(r);
    saveState();
    Q_EMIT suspendedChanged();
}

int LifecycleController::suspendedIndex(const QString &id) const
{
    for (int i = 0; i < m_suspended.size(); ++i)
        if (m_suspended.at(i).app.id == id)
            return i;
    return -1;
}

void LifecycleController::applySuspended(const AppSpec &app, bool on)
{
    if (app.whileSuspended == QLatin1String("freeze"))
        m_backend->freezeUnit(UnitBackend::User, app.unitName(), on);
    else if (app.whileSuspended == QLatin1String("mute"))
        Q_EMIT muteRequested(app.unitName(), on);
}

void LifecycleController::checkSuspended(const QString &unit)
{
    for (const Suspended &r : std::as_const(m_suspended))
        if (!r.remote && r.app.unitName() == unit) {
            m_backend->unitState(UnitBackend::User, unit, [this, unit](const UnitBackend::UnitState &st) {
                if (!st.isStopped())
                    return;
                for (int i = 0; i < m_suspended.size(); ++i)
                    if (!m_suspended.at(i).remote && m_suspended.at(i).app.unitName() == unit) {
                        suspendedEnded(i);
                        return;
                    }
            });
            return;
        }
}

void LifecycleController::suspendedEnded(int index)
{
    const Suspended r = m_suspended.takeAt(index);
    qCInfo(lcLife) << "suspended app exited:" << r.app.id;
    Q_EMIT muteRequested(r.app.unitName(), false);
    Q_EMIT suspendedChanged();
    saveState();
    // Clean up behind it like a close would, without taking the screen.
    for (const QString &u : r.app.systemUnits)
        if (!unitInUse(u) && !(m_state != State::Launcher && m_app.systemUnits.contains(u)))
            m_backend->stopUnit(UnitBackend::System, u, [](bool, const QString &) {});
    if (!r.app.postStop.isEmpty())
        m_backend->runCommand(r.app.postStop, r.app.environment, r.app.hookTimeout, [](bool, const QString &) {});
    Q_EMIT suspendedExited(r.app.label);
}

bool LifecycleController::unitInUse(const QString &unit) const
{
    for (const Suspended &r : m_suspended)
        if (!r.remote && r.app.systemUnits.contains(unit))
            return true;
    return false;
}

QStringList LifecycleController::conflictsFor(const AppSpec &spec, const QStringList &arguments,
                                              const QVariantMap &) const
{
    QStringList out;
    for (const Suspended &r : m_suspended) {
        const bool sameApp = r.app.id == spec.id && !r.remote && r.arguments != arguments; // another game, same unit
        const bool group = !spec.exclusive.isEmpty() && r.app.exclusive == spec.exclusive && r.app.id != spec.id;
        if (sameApp || group)
            out << r.app.id;
    }
    // At most behavior.suspend.max apps wait in the background: the oldest makes room.
    const int max = m_config->suspend().value("max").toInt();
    if (max > 0) {
        int local = 0;
        for (const Suspended &r : m_suspended)
            if (!r.remote && !out.contains(r.app.id))
                ++local;
        for (int i = m_suspended.size() - 1; i >= 0 && local >= max; --i) {
            const Suspended &r = m_suspended.at(i);
            if (!r.remote && !out.contains(r.app.id)) {
                out << r.app.id;
                --local;
            }
        }
    }
    return out;
}

QVariantMap LifecycleController::pendingLaunch() const
{
    if (!m_pending)
        return {};
    const AppSpec *spec = m_config->app(m_pending->id);
    QVariantList closes;
    for (const QString &id : m_pending->closes)
        if (const int i = suspendedIndex(id); i >= 0)
            closes << QVariantMap{{"id", id}, {"label", m_config->app(id) ? m_config->app(id)->label : id},
                                  {"title", m_suspended.at(i).app.label},
                                  {"remote", m_suspended.at(i).remote},
                                  {"hostName", m_suspended.at(i).session.value("hostName")}};
    const QString title = m_pending->session.value("appName").toString();
    return {{"id", m_pending->id}, {"label", title.isEmpty() && spec ? spec->label : title}, {"closes", closes}};
}

void LifecycleController::confirmLaunch()
{
    if (!m_pending || m_state != State::Launcher)
        return;
    m_closeQueue = m_pending->closes;
    m_confirmed = true;
    continueQueue();
}

void LifecycleController::cancelLaunch()
{
    m_closeQueue.clear();
    m_confirmed = false;
    if (m_pending) {
        m_pending.reset();
        Q_EMIT pendingChanged();
    }
}

void LifecycleController::continueQueue()
{
    if (m_state != State::Launcher)
        return;
    while (!m_closeQueue.isEmpty()) {
        const QString id = m_closeQueue.takeFirst();
        if (suspendedIndex(id) < 0)
            continue;
        closeSuspended(id); // a local app: closing view, back here when it is done
        if (m_state != State::Launcher)
            return;
    }
    if (!m_pending || !m_confirmed)
        return;
    const Pending p = *m_pending;
    m_pending.reset();
    Q_EMIT pendingChanged();
    launchSession(p.id, p.arguments, p.session);
    m_confirmed = false;
}

QVariantList LifecycleController::suspendedVariant() const
{
    QVariantList out;
    for (const Suspended &r : m_suspended) {
        const AppSpec *spec = m_config->app(r.app.id);
        out << QVariantMap{{"id", r.app.id},
                           {"label", spec ? spec->label : r.app.label},
                           {"title", r.session.value("appName").toString()},
                           {"remote", r.remote},
                           {"since", r.since},
                           {"whileSuspended", r.app.whileSuspended},
                           {"art", r.session.value("art").toString()},
                           {"session", r.session}};
    }
    return out;
}

void LifecycleController::debugSuspend(const QString &appId, const QVariantMap &session, bool remote)
{
    const AppSpec *spec = m_config->app(appId);
    if (!spec)
        return;
    Suspended r;
    r.app = *spec;
    r.session = session;
    applySession(r.app, {}, session);
    r.since = QDateTime::currentMSecsSinceEpoch() - 10 * 60 * 1000;
    r.runningSince = r.since - 60 * 60 * 1000;
    r.remote = remote;
    m_suspended << r;
    Q_EMIT suspendedChanged();
}
