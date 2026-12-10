#pragma once

#include <QHash>
#include <QObject>
#include <QQueue>
#include <QSet>
#include <QVariantMap>

#include <functional>

class Config;
class QNetworkAccessManager;
class QNetworkReply;

// Looks up a short description and a wide background picture for games, so
// the libraries can show them under the title and behind it. Results are
// cached in ~/.cache/home-theatre-launcher/info/.
//
//   PC games (game streaming): Steam store search → short description and
//     the game's library hero (3840×1240); Wikipedia for missing descriptions.
//   Wii games (library files): the disc's game ID (from the ISO, WBFS, RVZ or
//     WIA header) → box art from GameTDB when the game has none; the
//     description from the Wikipedia article.
//   Either, with behavior.scraper.steamGridDbKeyFile: a hero from SteamGridDB
//     when Steam has none (Wii games in particular).
//
// Only active with behavior.scraper.enable; it sends game titles (and Wii
// game IDs) to these services.
class GameInfo : public QObject
{
    Q_OBJECT
    // Bumped whenever any entry changes, so QML bindings re-read info().
    Q_PROPERTY(int revision READ revision NOTIFY changed)
    Q_PROPERTY(bool enabled READ enabled CONSTANT)

public:
    GameInfo(const Config *config, bool demo, QObject *parent = nullptr);

    int revision() const { return m_revision; }
    bool enabled() const { return m_enabled; }

    // kind: "stream" (title = app name) or "wii" (file = game path).
    // Returns {description, hero, art} known so far ("" when not (yet) known)
    // and starts a lookup if there is none yet.
    // Scales cached backgrounds and logos from older versions to screen size.
    void shrinkCache();
    Q_INVOKABLE QVariantMap info(const QString &kind, const QString &title, const QString &file = QString());

    // Pure helpers (unit tested)
    static QString gameId(const QString &file);          // "RMCE01", or "" if unknown
    static QString normalized(const QString &title);      // for matching store names
    static QString gameTdbRegion(const QString &gameId);  // "US", "EN", "JA", …
    static QString plainText(const QString &html);

Q_SIGNALS:
    void changed();

private:
    struct Job {
        QString key;
        QString kind;
        QString title;
        QString file;
    };
    QString keyFor(const QString &kind, const QString &title, const QString &file) const;
    QString dir() const;
    void load(const QString &key);
    void store(const QString &key, const QVariantMap &entry);
    void next();
    void finish(const Job &job, QVariantMap entry);
    void steam(const Job &job, QVariantMap entry);
    void gameTdb(const Job &job, QVariantMap entry, const QString &id, QStringList regions);
    void wikipedia(const Job &job, QVariantMap entry, int attempt);
    void steamGridDb(const Job &job, QVariantMap entry);
    void sgdbAsset(const Job &job, QVariantMap entry, int id, const QString &kind);
    void download(const QString &url, const QString &path, std::function<void(bool)> done);
    QNetworkReply *get(const QString &url, bool authorized = false);

    bool m_enabled = false;
    bool m_demo = false;
    QString m_language;
    QByteArray m_sgdbKey;
    QNetworkAccessManager *m_net = nullptr;
    QHash<QString, QVariantMap> m_entries;
    QSet<QString> m_pending;
    QQueue<Job> m_queue;
    bool m_busy = false;
    int m_revision = 0;
};
