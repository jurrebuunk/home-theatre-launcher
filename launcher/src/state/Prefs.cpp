#include "Prefs.h"

#include <QDateTime>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QJsonDocument>
#include <QJsonObject>
#include <QSaveFile>

Prefs::Prefs(const QString &file, QObject *parent)
    : QObject(parent)
    , m_file(file)
{
    if (m_file.isEmpty())
        return;
    QFile f(m_file);
    if (f.open(QIODevice::ReadOnly))
        m_data = QJsonDocument::fromJson(f.readAll()).object().toVariantMap();
}

QString Prefs::defaultFile()
{
    QString base = qEnvironmentVariable("XDG_STATE_HOME");
    if (base.isEmpty())
        base = QDir::homePath() + QStringLiteral("/.local/state");
    return base + QStringLiteral("/home-theatre-launcher/prefs.json");
}

void Prefs::save() const
{
    if (m_file.isEmpty())
        return;
    QDir().mkpath(QFileInfo(m_file).absolutePath());
    QSaveFile f(m_file);
    if (!f.open(QIODevice::WriteOnly))
        return;
    f.write(QJsonDocument::fromVariant(m_data).toJson(QJsonDocument::Indented));
    f.commit();
}

void Prefs::setRecent(const QString &appId, const QVariantMap &entry)
{
    QVariantMap r = recent();
    if (r.value(appId).toMap() == entry)
        return;
    r.insert(appId, entry);
    m_data.insert(QStringLiteral("recent"), r);
    save();
    Q_EMIT recentChanged();
}

QVariantMap Prefs::filesView(const QString &key) const
{
    return m_data.value(QStringLiteral("files")).toMap().value(key).toMap();
}

void Prefs::setFilesView(const QString &key, const QVariantMap &view)
{
    QVariantMap all = m_data.value(QStringLiteral("files")).toMap();
    all.insert(key, view);
    m_data.insert(QStringLiteral("files"), all);
    save();
}

void Prefs::setStream(const QString &key, const QVariant &value)
{
    static const QStringList keys{QStringLiteral("resolution"), QStringLiteral("fps"), QStringLiteral("bitrate"),
                                  QStringLiteral("overlay")};
    if (!keys.contains(key))
        return;
    QVariantMap s = stream();
    s.insert(key, value);
    m_data.insert(QStringLiteral("stream"), s);
    save();
    Q_EMIT streamChanged();
}

void Prefs::setSwapAB(bool on)
{
    if (on == swapAB())
        return;
    m_data.insert(QStringLiteral("swapAB"), on);
    save();
    Q_EMIT controllerChanged();
}

void Prefs::setGamepadMouse(bool on)
{
    if (on == gamepadMouse())
        return;
    m_data.insert(QStringLiteral("gamepadMouse"), on);
    save();
    Q_EMIT controllerChanged();
}

QVariantList Prefs::saveTimes(const QString &appId, const QString &game, int slotCount) const
{
    const QVariantMap times = m_data.value(QStringLiteral("saves")).toMap().value(appId).toMap().value(game).toMap();
    QVariantList out;
    for (int i = 1; i <= slotCount; ++i)
        out << times.value(QString::number(i), 0).toLongLong();
    return out;
}

void Prefs::recordSave(const QString &appId, const QString &game, int slot, qint64 when)
{
    QVariantMap saves = m_data.value(QStringLiteral("saves")).toMap();
    QVariantMap app = saves.value(appId).toMap();
    QVariantMap g = app.value(game).toMap();
    g.insert(QString::number(slot), when);
    app.insert(game, g);
    saves.insert(appId, app);
    m_data.insert(QStringLiteral("saves"), saves);
    save();
    Q_EMIT savesChanged();
}

QStringList Prefs::streamArguments() const
{
    const QVariantMap s = stream();
    QStringList out;
    const QString res = s.value(QStringLiteral("resolution")).toString();
    if (res == QLatin1String("720") || res == QLatin1String("1080") || res == QLatin1String("1440")
        || res == QLatin1String("4K"))
        out << QStringLiteral("--") + res;
    if (const int fps = s.value(QStringLiteral("fps")).toInt(); fps > 0)
        out << QStringLiteral("--fps") << QString::number(fps);
    if (const int kbps = s.value(QStringLiteral("bitrate")).toInt(); kbps > 0)
        out << QStringLiteral("--bitrate") << QString::number(kbps);
    if (s.contains(QStringLiteral("overlay")))
        out << (s.value(QStringLiteral("overlay")).toBool() ? QStringLiteral("--performance-overlay")
                                                            : QStringLiteral("--no-performance-overlay"));
    if (m_data.contains(QStringLiteral("swapAB")))
        out << (swapAB() ? QStringLiteral("--swap-gamepad-buttons") : QStringLiteral("--no-swap-gamepad-buttons"));
    return out;
}

void Prefs::seedDemo()
{
    const qint64 now = QDateTime::currentMSecsSinceEpoch();
    m_data.insert(QStringLiteral("recent"),
                  QVariantMap{{"moonlight", QVariantMap{{"title", "Ember Coast"},
                                                        {"art", "image://icon/background/boxart-ember-coast"},
                                                        {"host", "demo-gaming"}, {"hostName", "Gaming PC"},
                                                        {"gameId", 4}}},
                              {"wii", QVariantMap{{"title", "Harbor Kart"},
                                                  {"art", "image://icon/background/boxart-harbor-kart"},
                                                  {"file", "/demo/Wii/Harbor Kart.rvz"}}}});
    m_data.insert(QStringLiteral("saves"),
                  QVariantMap{{"wii", QVariantMap{{"/demo/Wii/Harbor Kart.rvz",
                                                   QVariantMap{{"1", now - 2 * 3600 * 1000},
                                                               {"2", now - 26 * 3600 * 1000},
                                                               {"3", now - 3 * 24 * 3600 * 1000}}}}}});
    m_data.insert(QStringLiteral("stream"), QVariantMap{{"resolution", "4K"}, {"fps", 60}, {"bitrate", 80000}});
}
