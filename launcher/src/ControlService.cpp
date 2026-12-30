#include "ControlService.h"
#include "moonlight/MoonlightLibrary.h"

#include "idle/IdleMonitor.h"
#include "lifecycle/LifecycleController.h"
#include "network/NetworkSettings.h"
#include "audio/SoundManager.h"
#include "notify/Notifier.h"
#include "ui/OverlayState.h"

#include <QDBusConnection>
#include <QLoggingCategory>

Q_LOGGING_CATEGORY(lcControl, "htl.control")

ControlService::ControlService(LifecycleController *life, NetworkSettings *network, IdleMonitor *idle,
                               OverlayState *overlay, QObject *parent)
    : QObject(parent)
    , m_life(life)
    , m_network(network)
    , m_idle(idle)
    , m_overlay(overlay)
{
    connect(m_life, &LifecycleController::changed, this, [this] { Q_EMIT StateChanged(state()); });
    // Waking (any input) gives the app in front its sound / CPU back.
    connect(m_idle, &IdleMonitor::idleChanged, this, [this] {
        if (!m_idle->idle())
            m_life->setAsleep(false);
    });
}

bool ControlService::registerOnBus()
{
    QDBusConnection bus = QDBusConnection::sessionBus();
    if (!bus.registerObject(QStringLiteral("/nl/jurrebuunk/HomeTheatre"), this,
                            QDBusConnection::ExportScriptableSlots | QDBusConnection::ExportScriptableSignals
                                | QDBusConnection::ExportScriptableProperties)) {
        qCWarning(lcControl) << "cannot register control object";
        return false;
    }
    if (!bus.registerService(QStringLiteral("nl.jurrebuunk.HomeTheatre"))) {
        qCWarning(lcControl) << "cannot own nl.jurrebuunk.HomeTheatre (another launcher running?)";
        return false;
    }
    return true;
}

QString ControlService::state() const
{
    return m_life->stateName();
}

QString ControlService::appId() const
{
    return m_life->appId();
}

void ControlService::Launch(const QString &id)
{
    m_idle->activity();
    if (const AppSpec *a = m_life->config()->app(id); a && a->type == QLatin1String("files")) {
        Q_EMIT openAppRequested(id);
        return;
    }
    m_life->launch(id);
}

void ControlService::Home()
{
    m_life->home();
}

void ControlService::OpenBluetooth()
{
    m_idle->activity();
    Q_EMIT openBluetoothRequested();
}

void ControlService::OpenNetwork()
{
    m_idle->activity();
    Q_EMIT openNetworkRequested();
}

bool ControlService::idle() const
{
    return m_idle->idle();
}

bool ControlService::overlayOpen() const
{
    return m_overlay->isOpen();
}

int ControlService::volume() const
{
    return m_sound ? m_sound->volume() : 0;
}

QStringList ControlService::SoundOutputs()
{
    QStringList out;
    if (m_sound)
        for (const QVariant &v : m_sound->outputs()) {
            const QVariantMap o = v.toMap();
            out << (o.value("current").toBool() ? QStringLiteral("*") : QString()) + o.value("name").toString()
                    + QLatin1Char(' ') + o.value("label").toString();
        }
    return out;
}

void ControlService::SetSoundOutput(const QString &name)
{
    if (m_sound)
        m_sound->setOutput(name);
}

void ControlService::SetVolume(int percent)
{
    if (m_sound)
        m_sound->setVolume(percent);
}

void ControlService::VolumeStep(int direction)
{
    if (m_sound)
        m_sound->step(direction);
}

QStringList ControlService::Notifications()
{
    return m_notifier ? m_notifier->titles() : QStringList();
}

void ControlService::ToggleOverlay()
{
    m_overlay->toggle();
}

void ControlService::EnterIdle()
{
    m_idle->enter();
}

void ControlService::Sleep()
{
    if (m_idle->idle())
        return;
    // Straight to sleep over the app; waking goes straight back into it.
    m_overlay->close();
    m_life->setAsleep(true);
    m_idle->sleep();
}

void ControlService::Suspend()
{
    m_life->suspend();
}

void ControlService::Resume(const QString &id)
{
    m_idle->activity();
    m_life->resume(id);
}

void ControlService::CloseSuspended(const QString &id)
{
    m_life->closeSuspended(id);
}

QStringList ControlService::suspended() const
{
    QStringList out;
    for (const QVariant &v : m_life->suspendedVariant()) {
        const QVariantMap m = v.toMap();
        QString line = m.value("id").toString() + QLatin1Char(' ') + m.value("title").toString();
        if (m.value("remote").toBool())
            line += QStringLiteral(" remote");
        out << line.trimmed();
    }
    return out;
}

void ControlService::Wake()
{
    m_idle->activity();
}

QStringList ControlService::NetworkInterfaces()
{
    QStringList out;
    for (const QVariant &v : m_network->interfaces())
        out << v.toMap().value("name").toString() + QLatin1Char(' ') + v.toMap().value("kind").toString();
    return out;
}

QStringList ControlService::WifiNetworks()
{
    QStringList out;
    for (const WifiRow &r : m_network->networks()->rows())
        out << r.ssid;
    return out;
}

void ControlService::WifiScan()
{
    if (!m_network->scanning())
        m_network->toggleScan();
}

QString ControlService::WifiConnect(const QString &ssid, const QString &password)
{
    return m_network->connectNetwork(ssid, password);
}

QString ControlService::WifiConnectStatus()
{
    const QVariantMap c = m_network->connecting();
    const QString stage = c.value("stage").toString();
    return stage == QLatin1String("error") ? QStringLiteral("error: ") + c.value("message").toString() : stage;
}

QString ControlService::SetIpv4(const QString &name, const QString &method, const QString &address,
                                const QString &gateway, const QString &dns)
{
    return m_network->setIpv4(name, method, address, gateway, dns);
}

void ControlService::OpenMoonlight()
{
    m_idle->activity();
    Q_EMIT openMoonlightRequested();
}

QStringList ControlService::MoonlightHosts()
{
    QStringList out;
    if (m_moonlight)
        for (const QVariant &v : m_moonlight->hosts()) {
            const QVariantMap h = v.toMap();
            out << QStringLiteral("%1 %2 %3").arg(h.value("uuid").toString(), h.value("state").toString(),
                                                 h.value("name").toString());
        }
    return out;
}

QStringList ControlService::MoonlightFound()
{
    QStringList out;
    if (m_moonlight)
        for (const QVariant &v : m_moonlight->found()) {
            const QVariantMap h = v.toMap();
            out << QStringLiteral("%1 %2").arg(h.value("address").toString(), h.value("name").toString());
        }
    return out;
}

QStringList ControlService::MoonlightApps()
{
    QStringList out;
    if (m_moonlight)
        for (const QVariant &v : m_moonlight->apps()) {
            const QVariantMap a = v.toMap();
            out << QStringLiteral("%1 %2%3").arg(a.value("id").toString(), a.value("name").toString(),
                                                a.value("running").toBool() ? QStringLiteral(" *") : QString());
        }
    return out;
}

QString ControlService::MoonlightStream(const QString &host, const QString &app)
{
    if (!m_moonlight || !m_moonlight->available())
        return QStringLiteral("no moonlight app configured");
    m_idle->activity();
    return m_moonlight->streamByName(host, app);
}

void ControlService::MoonlightStopPlaying()
{
    if (m_moonlight)
        m_moonlight->stopPlaying();
}

QString ControlService::Session()
{
    const QVariantMap s = m_life->session();
    if (s.isEmpty())
        return {};
    return s.value("appName").toString() + QLatin1Char('@') + s.value("hostName").toString();
}
