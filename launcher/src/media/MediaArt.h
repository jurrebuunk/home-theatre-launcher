#pragma once

#include <QHash>
#include <QObject>
#include <QQueue>
#include <QSet>
#include <QVariantMap>

class Config;
class QNetworkAccessManager;
class QNetworkReply;

// Backgrounds from fanart.tv for what plays (the sleep screen) and for apps
// that name a film, show or artist as their backdrop. Results are cached in
// ~/.cache/home-theatre-launcher/info/media/.
//
//   artist name (MPRIS): MusicBrainz search, exact name match → artist id → fanart.tv
//   title (a video):     TMDB search (behavior.scraper.tmdbKeyFile) → film or show → fanart.tv
//   ids from the config: fanart.tv directly (movie: IMDb/TMDB id, tv: TheTVDB id, artist: MusicBrainz id)
//
// Only active with behavior.scraper.enable and fanartKeyFile; it sends what
// plays (artist, title) to these services.
class MediaArt : public QObject
{
    Q_OBJECT
    Q_PROPERTY(int revision READ revision NOTIFY changed)
    Q_PROPERTY(bool enabled READ enabled CONSTANT)

public:
    MediaArt(const Config *config, bool demo, QObject *parent = nullptr);

    int revision() const { return m_revision; }
    bool enabled() const { return m_enabled; }

    // kind: "artist-name", "title", "artist", "movie" or "tv". Returns the
    // background's file URL once known ("" until then) and starts a lookup.
    Q_INVOKABLE QString backdrop(const QString &kind, const QString &query);
    // Screenshots: a picture for a query.
    void demoSet(const QString &kind, const QString &query, const QString &url);

    // Pure helpers (unit tested)
    static QString pickArtist(const QByteArray &musicBrainzJson, const QString &name);
    static QString pickFanart(const QByteArray &fanartJson, const QString &kind);

Q_SIGNALS:
    void changed();

private:
    struct Job {
        QString key, kind, query;
    };
    QString dir() const;
    QString keyFor(const QString &kind, const QString &query) const;
    void next();
    void finish(const Job &job, const QString &file);
    // A service was busy or unreachable (MusicBrainz 503, a timeout): nothing
    // is cached; the lookup runs again later, waiting longer each time.
    void retryLater(const Job &job, const QString &why);
    static bool transient(const class QNetworkReply *reply);
    void fanart(const Job &job, const QString &kind, const QString &id);
    void tmdb(const Job &job);
    QNetworkReply *get(const QString &url);
    static QByteArray readKey(const QString &file);

    bool m_enabled = false;
    QByteArray m_fanartKey;
    QByteArray m_tmdbKey;
    QNetworkAccessManager *m_net = nullptr;
    QHash<QString, QVariantMap> m_entries;
    QSet<QString> m_pending;
    QHash<QString, qint64> m_retryAt;   // key → not before (ms since the epoch)
    QHash<QString, int> m_failures;     // key → transient failures in a row
    QQueue<Job> m_queue;
    bool m_busy = false;
    int m_revision = 0;
    QHash<QString, QString> m_demo;
};
