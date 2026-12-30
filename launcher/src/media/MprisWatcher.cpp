#include "MprisWatcher.h"

#include <QDBusArgument>
#include <QDBusConnection>
#include <QDBusConnectionInterface>
#include <QDBusMessage>
#include <QDBusPendingCallWatcher>
#include <QDBusReply>
#include <QDBusVariant>
#include <QDateTime>
#include <QFile>
#include <QLoggingCategory>
#include <QRegularExpression>

#include <algorithm>

Q_LOGGING_CATEGORY(lcMpris, "htl.mpris")

namespace {
const QString kPrefix = QStringLiteral("org.mpris.MediaPlayer2.");
const QString kPath = QStringLiteral("/org/mpris/MediaPlayer2");
const QString kPlayer = QStringLiteral("org.mpris.MediaPlayer2.Player");
const QString kProps = QStringLiteral("org.freedesktop.DBus.Properties");

// D-Bus a{sv} / as values arrive wrapped; unwrap what MPRIS uses.
QVariant plain(const QVariant &v)
{
    if (v.canConvert<QDBusVariant>())
        return plain(v.value<QDBusVariant>().variant());
    if (v.userType() == qMetaTypeId<QDBusArgument>()) {
        const QDBusArgument arg = v.value<QDBusArgument>();
        if (arg.currentType() == QDBusArgument::MapType)
            return qdbus_cast<QVariantMap>(arg);
        if (arg.currentType() == QDBusArgument::ArrayType)
            return qdbus_cast<QStringList>(arg);
    }
    return v;
}
} // namespace

MprisWatcher::MprisWatcher(bool demo, QObject *parent)
    : QObject(parent)
    , m_demo(demo)
{
    m_poll.setInterval(3000);
    connect(&m_poll, &QTimer::timeout, this, &MprisWatcher::pollPositions);
}

QString MprisWatcher::appIdFromCgroup(const QString &cgroup)
{
    static const QRegularExpression re(QStringLiteral("/htl-app-([a-z0-9][a-z0-9-]*)\\.service"));
    const QRegularExpressionMatch m = re.match(cgroup);
    return m.hasMatch() ? m.captured(1) : QString();
}

QVariantMap MprisWatcher::parseMetadata(const QVariantMap &metadata)
{
    QVariantMap out;
    out.insert("title", plain(metadata.value("xesam:title")).toString());
    const QVariant artist = plain(metadata.value("xesam:artist"));
    out.insert("artist", artist.toStringList().isEmpty() ? artist.toString() : artist.toStringList().join(QStringLiteral(", ")));
    out.insert("album", plain(metadata.value("xesam:album")).toString());
    out.insert("art", plain(metadata.value("mpris:artUrl")).toString());
    out.insert("lengthMs", plain(metadata.value("mpris:length")).toLongLong() / 1000);
    return out;
}

void MprisWatcher::start()
{
    if (m_demo)
        return;
    QDBusConnection bus = QDBusConnection::sessionBus();
    if (!bus.isConnected())
        return;
    bus.connect(QStringLiteral("org.freedesktop.DBus"), QStringLiteral("/org/freedesktop/DBus"),
                QStringLiteral("org.freedesktop.DBus"), QStringLiteral("NameOwnerChanged"), this,
                SLOT(onNameOwnerChanged(QString, QString, QString)));
    // Every player's property changes, one match rule.
    bus.connect(QString(), kPath, kProps, QStringLiteral("PropertiesChanged"), this,
                SLOT(onPropertiesChanged(QDBusMessage)));
    const QDBusReply<QStringList> names = bus.interface()->registeredServiceNames();
    for (const QString &n : names.value())
        if (n.startsWith(kPrefix))
            add(n, bus.interface()->serviceOwner(n).value());
}

void MprisWatcher::onNameOwnerChanged(const QString &name, const QString &, const QString &newOwner)
{
    if (!name.startsWith(kPrefix))
        return;
    if (newOwner.isEmpty()) {
        if (m_players.remove(name))
            bump();
        return;
    }
    add(name, newOwner);
}

void MprisWatcher::add(const QString &service, const QString &owner)
{
    Player p;
    p.service = service;
    p.owner = owner;
    const QDBusReply<uint> pid = QDBusConnection::sessionBus().interface()->servicePid(service);
    if (pid.isValid()) {
        QFile f(QStringLiteral("/proc/%1/cgroup").arg(pid.value()));
        if (f.open(QIODevice::ReadOnly))
            p.appId = appIdFromCgroup(QString::fromUtf8(f.readAll()));
    }
    qCInfo(lcMpris) << "player" << service << "app" << (p.appId.isEmpty() ? QStringLiteral("-") : p.appId);
    m_players.insert(service, p);
    readAll(service);
}

void MprisWatcher::readAll(const QString &service)
{
    QDBusMessage msg = QDBusMessage::createMethodCall(service, kPath, kProps, QStringLiteral("GetAll"));
    msg << kPlayer;
    auto *w = new QDBusPendingCallWatcher(QDBusConnection::sessionBus().asyncCall(msg, 3000), this);
    connect(w, &QDBusPendingCallWatcher::finished, this, [this, service](QDBusPendingCallWatcher *w) {
        w->deleteLater();
        QDBusPendingReply<QVariantMap> reply = *w;
        auto it = m_players.find(service);
        if (reply.isError() || it == m_players.end())
            return;
        apply(*it, reply.value());
    });
}

void MprisWatcher::onPropertiesChanged(const QDBusMessage &message)
{
    const QList<QVariant> args = message.arguments();
    if (args.size() < 2 || args.at(0).toString() != kPlayer)
        return;
    for (auto it = m_players.begin(); it != m_players.end(); ++it)
        if (it->owner == message.service()) {
            apply(*it, plain(args.at(1)).toMap());
            return;
        }
}

void MprisWatcher::apply(Player &p, const QVariantMap &props)
{
    bool changedAny = false;
    if (props.contains("PlaybackStatus")) {
        const QString status = plain(props.value("PlaybackStatus")).toString();
        if (status == QLatin1String("Playing") && p.status != status)
            p.playingSince = QDateTime::currentMSecsSinceEpoch();
        changedAny |= status != p.status;
        p.status = status;
    }
    if (props.contains("Metadata")) {
        p.meta = parseMetadata(plain(props.value("Metadata")).toMap());
        changedAny = true;
    }
    if (props.contains("Position")) {
        p.positionMs = plain(props.value("Position")).toLongLong() / 1000;
        p.positionAt = QDateTime::currentMSecsSinceEpoch();
        changedAny = true;
    }
    const bool anyPlaying = std::any_of(m_players.cbegin(), m_players.cend(),
                                        [](const Player &q) { return q.status == QLatin1String("Playing"); });
    if (anyPlaying && !m_poll.isActive())
        m_poll.start();
    else if (!anyPlaying)
        m_poll.stop();
    if (changedAny)
        bump();
}

// Position is not announced while it moves: ask the playing players.
void MprisWatcher::pollPositions()
{
    for (const Player &p : std::as_const(m_players)) {
        if (p.status != QLatin1String("Playing"))
            continue;
        const QString service = p.service;
        QDBusMessage msg = QDBusMessage::createMethodCall(service, kPath, kProps, QStringLiteral("Get"));
        msg << kPlayer << QStringLiteral("Position");
        auto *w = new QDBusPendingCallWatcher(QDBusConnection::sessionBus().asyncCall(msg, 2000), this);
        connect(w, &QDBusPendingCallWatcher::finished, this, [this, service](QDBusPendingCallWatcher *w) {
            w->deleteLater();
            QDBusPendingReply<QDBusVariant> reply = *w;
            auto it = m_players.find(service);
            if (reply.isError() || it == m_players.end())
                return;
            it->positionMs = reply.value().variant().toLongLong() / 1000;
            it->positionAt = QDateTime::currentMSecsSinceEpoch();
            bump();
        });
    }
}

void MprisWatcher::bump()
{
    ++m_revision;
    Q_EMIT changed();
}

QVariantMap MprisWatcher::nowPlaying() const
{
    if (!m_demoPlayer.isEmpty())
        return m_demoPlayer;
    const Player *best = nullptr;
    for (const Player &p : m_players)
        if (p.status == QLatin1String("Playing") && !p.meta.value("title").toString().isEmpty()
            && (!best || p.playingSince > best->playingSince))
            best = &p;
    if (!best)
        return {};
    QVariantMap out = best->meta;
    out.insert("appId", best->appId);
    out.insert("positionMs", best->positionMs);
    out.insert("positionAt", best->positionAt);
    out.insert("playing", true);
    return out;
}

QVariantMap MprisWatcher::forApp(const QString &appId) const
{
    if (!m_demoPlayer.isEmpty())
        return m_demoPlayer.value("appId").toString() == appId ? m_demoPlayer : QVariantMap();
    const Player *best = nullptr;
    for (const Player &p : m_players)
        if (p.appId == appId && !p.meta.value("title").toString().isEmpty()
            && (!best || (p.status == QLatin1String("Playing") && best->status != QLatin1String("Playing"))))
            best = &p;
    if (!best)
        return {};
    return {{"title", best->meta.value("title")}, {"artist", best->meta.value("artist")},
            {"playing", best->status == QLatin1String("Playing")}};
}

QVariantMap MprisWatcher::playerFor(const QString &appId) const
{
    if (!m_demoPlayer.isEmpty())
        return m_demoPlayer.value("appId").toString() == appId ? m_demoPlayer : QVariantMap();
    const Player *best = nullptr;
    for (const Player &p : m_players)
        if (p.appId == appId
            && (!best || (p.status == QLatin1String("Playing") && best->status != QLatin1String("Playing"))))
            best = &p;
    if (!best)
        return {};
    QVariantMap out = best->meta;
    out.insert("appId", best->appId);
    out.insert("positionMs", best->positionMs);
    out.insert("positionAt", best->positionAt);
    out.insert("playing", best->status == QLatin1String("Playing"));
    return out;
}

void MprisWatcher::control(const QString &appId, const QString &method)
{
    static const QStringList allowed{QStringLiteral("PlayPause"), QStringLiteral("Play"), QStringLiteral("Pause"),
                                     QStringLiteral("Next"), QStringLiteral("Previous")};
    if (m_demo || !allowed.contains(method))
        return;
    for (const Player &p : std::as_const(m_players))
        if (p.appId == appId) {
            QDBusConnection::sessionBus().asyncCall(QDBusMessage::createMethodCall(
                p.service, QStringLiteral("/org/mpris/MediaPlayer2"), QStringLiteral("org.mpris.MediaPlayer2.Player"),
                method));
            return;
        }
}

void MprisWatcher::demoPlay(const QVariantMap &player)
{
    m_demoPlayer = player;
    m_demoPlayer.insert("playing", true);
    m_demoPlayer.insert("positionAt", QDateTime::currentMSecsSinceEpoch());
    bump();
}
