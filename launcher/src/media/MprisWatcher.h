#pragma once

#include <QHash>
#include <QObject>
#include <QTimer>
#include <QVariantMap>

class QDBusMessage;

// Media players on the session bus (MPRIS: Spotify, browsers playing a
// video, mpv, …): what plays, its art and position. Each player is tied to
// the launcher app whose systemd unit (htl-app-<id>.service) holds its
// process, so home can show what a suspended app plays and the sleep screen
// what is playing now. Event driven, except for the position while playing.
class MprisWatcher : public QObject
{
    Q_OBJECT
    // The player playing right now (newest to start): {appId, title, artist,
    // album, art, lengthMs, positionMs, positionAt, playing}; empty if none plays.
    Q_PROPERTY(QVariantMap nowPlaying READ nowPlaying NOTIFY changed)
    Q_PROPERTY(int revision READ revision NOTIFY changed)

public:
    explicit MprisWatcher(bool demo, QObject *parent = nullptr);

    QVariantMap nowPlaying() const;
    int revision() const { return m_revision; }
    // What app `appId` plays: {title, artist, playing}; empty if it has no player.
    Q_INVOKABLE QVariantMap forApp(const QString &appId) const;
    // Everything app `appId`'s player shows, like nowPlaying (playing or not).
    Q_INVOKABLE QVariantMap playerFor(const QString &appId) const;
    // Call a player method (PlayPause, Next, Previous, …) on app `appId`'s player.
    Q_INVOKABLE void control(const QString &appId, const QString &method);

    void start();
    // Screenshots: a player that plays.
    void demoPlay(const QVariantMap &player);

    // Pure helpers (unit tested)
    static QString appIdFromCgroup(const QString &cgroup);
    static QVariantMap parseMetadata(const QVariantMap &metadata);

Q_SIGNALS:
    void changed();

private Q_SLOTS:
    void onNameOwnerChanged(const QString &name, const QString &oldOwner, const QString &newOwner);
    void onPropertiesChanged(const QDBusMessage &message);

private:
    struct Player {
        QString service;     // org.mpris.MediaPlayer2.…
        QString owner;       // unique name (:1.42)
        QString appId;
        QString status;      // Playing | Paused | Stopped
        QVariantMap meta;    // title, artist, album, art, lengthMs
        qint64 positionMs = 0;
        qint64 positionAt = 0;
        qint64 playingSince = 0;
    };
    void add(const QString &service, const QString &owner);
    void readAll(const QString &service);
    void apply(Player &p, const QVariantMap &props);
    void pollPositions();
    void bump();

    bool m_demo;
    QHash<QString, Player> m_players; // by service name
    QVariantMap m_demoPlayer;
    QTimer m_poll;
    int m_revision = 0;
};
