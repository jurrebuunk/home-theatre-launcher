#include "AirPlayState.h"

#include <QDir>
#include <QFile>
#include <QJsonDocument>
#include <QJsonObject>
#include <QLoggingCategory>
#include <QProcess>
#include <QStandardPaths>

Q_LOGGING_CATEGORY(lcAirPlay, "htl.airplay")

AirPlayState::AirPlayState(bool enabled, QObject *parent)
    : QObject(parent)
    , m_enabled(enabled)
{
    if (!m_enabled)
        return;
    QDir().mkpath(directory());
    m_watcher.addPath(directory());
    // The receiver replaces the file (write + rename): watch the folder.
    connect(&m_watcher, &QFileSystemWatcher::directoryChanged, this, &AirPlayState::read);
    connect(&m_watcher, &QFileSystemWatcher::fileChanged, this, &AirPlayState::read);
    read();
}

QString AirPlayState::directory()
{
    return QStandardPaths::writableLocation(QStandardPaths::RuntimeLocation) + QStringLiteral("/htl-airplay");
}

void AirPlayState::read()
{
    if (m_debug)
        return;
    QFile f(directory() + QStringLiteral("/state.json"));
    QJsonObject o;
    if (f.open(QIODevice::ReadOnly))
        o = QJsonDocument::fromJson(f.readAll()).object();
    const QString state = o.value("state").toString(QStringLiteral("idle"));
    const QString mode = o.value("mode").toString();
    const QString device = o.value("device").toString();
    const QString pin = o.value("pin").toString();
    const double since = o.value("since").toDouble();
    if (state == m_state && mode == m_mode && device == m_device && pin == m_pin && since == m_since)
        return;
    qCInfo(lcAirPlay) << "receiver:" << state << mode << device;
    m_state = state;
    m_mode = mode;
    m_device = device;
    m_pin = pin;
    m_since = since;
    Q_EMIT changed();
}

void AirPlayState::disconnect()
{
    if (!m_enabled || m_debug)
        return;
    qCInfo(lcAirPlay) << "dropping the device";
    QProcess::startDetached(QStringLiteral("systemctl"),
                            {QStringLiteral("--user"), QStringLiteral("kill"), QStringLiteral("--kill-whom=main"),
                             QStringLiteral("-s"), QStringLiteral("SIGUSR1"), QStringLiteral("htl-airplay.service")});
}

void AirPlayState::debugSet(const QString &state, const QString &mode, const QString &device, const QString &pin)
{
    m_debug = true;
    m_enabled = true;
    m_state = state;
    m_mode = mode;
    m_device = device;
    m_pin = pin;
    Q_EMIT changed();
}
