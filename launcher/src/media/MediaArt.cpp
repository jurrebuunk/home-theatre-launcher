#include "MediaArt.h"

#include "Config.h"

#include <QCryptographicHash>
#include <QDateTime>
#include <QDir>
#include <QFile>
#include <QImage>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QLoggingCategory>
#include <QNetworkAccessManager>
#include <QNetworkReply>
#include <QSaveFile>
#include <QStandardPaths>
#include <QTimer>
#include <QUrl>
#include <QUrlQuery>

#include <algorithm>

Q_LOGGING_CATEGORY(lcArt, "htl.mediaart")

namespace {
constexpr int TimeoutMs = 15000;
constexpr qint64 RetryAfterMs = qint64(7) * 24 * 3600 * 1000; // look again for what had nothing
}

QByteArray MediaArt::readKey(const QString &file)
{
    if (file.isEmpty())
        return {};
    QFile f(file);
    if (!f.open(QIODevice::ReadOnly)) {
        qCWarning(lcArt) << "cannot read" << file;
        return {};
    }
    return f.readAll().trimmed();
}

MediaArt::MediaArt(const Config *config, bool demo, QObject *parent)
    : QObject(parent)
{
    const QVariantMap s = config->scraper();
    if (demo || !s.value("enable").toBool())
        return;
    m_fanartKey = readKey(s.value("fanartKeyFile").toString());
    m_tmdbKey = readKey(s.value("tmdbKeyFile").toString());
    m_enabled = !m_fanartKey.isEmpty();
    if (m_enabled)
        m_net = new QNetworkAccessManager(this);
}

QString MediaArt::dir() const
{
    return QStandardPaths::writableLocation(QStandardPaths::GenericCacheLocation)
        + QStringLiteral("/home-theatre-launcher/info/media");
}

QString MediaArt::keyFor(const QString &kind, const QString &query) const
{
    return QString::fromLatin1(
        QCryptographicHash::hash((kind + QLatin1Char('\n') + query.trimmed().toLower()).toUtf8(), QCryptographicHash::Sha1)
            .toHex()
            .left(20));
}

QString MediaArt::backdrop(const QString &kind, const QString &query)
{
    if (const QString d = m_demo.value(kind + QLatin1Char('\n') + query); !d.isEmpty())
        return d;
    if (!m_enabled || query.trimmed().isEmpty())
        return {};
    if (kind == QLatin1String("title") && m_tmdbKey.isEmpty())
        return {};
    const QString key = keyFor(kind, query);
    if (!m_entries.contains(key)) {
        QFile f(dir() + QLatin1Char('/') + key + QStringLiteral(".json"));
        m_entries.insert(key, f.open(QIODevice::ReadOnly) ? QJsonDocument::fromJson(f.readAll()).object().toVariantMap()
                                                         : QVariantMap());
    }
    const QVariantMap e = m_entries.value(key);
    const QString file = e.value("file").toString();
    const bool stale = e.isEmpty()
        || (file.isEmpty() && QDateTime::currentMSecsSinceEpoch() - e.value("checked").toLongLong() > RetryAfterMs);
    if (stale && !m_pending.contains(key) && QDateTime::currentMSecsSinceEpoch() >= m_retryAt.value(key)) {
        m_pending.insert(key);
        m_queue.enqueue({key, kind, query.trimmed()});
        QMetaObject::invokeMethod(this, &MediaArt::next, Qt::QueuedConnection);
    }
    return file.isEmpty() ? QString() : QUrl::fromLocalFile(dir() + QLatin1Char('/') + file).toString();
}

void MediaArt::demoSet(const QString &kind, const QString &query, const QString &url)
{
    m_demo.insert(kind + QLatin1Char('\n') + query, url);
    ++m_revision;
    Q_EMIT changed();
}

QNetworkReply *MediaArt::get(const QString &url)
{
    QNetworkRequest req{QUrl(url)};
    req.setHeader(QNetworkRequest::UserAgentHeader, QStringLiteral(
        "home-theatre-launcher/" HTL_INFO_VERSION " (+https://github.com/jurrebuunk/home-theatre-launcher)"));
    req.setRawHeader("Accept", "application/json");
    req.setTransferTimeout(TimeoutMs);
    return m_net->get(req);
}

QString MediaArt::pickArtist(const QByteArray &json, const QString &name)
{
    const QString want = name.trimmed().toCaseFolded();
    for (const QJsonValue &v : QJsonDocument::fromJson(json).object().value("artists").toArray()) {
        const QJsonObject a = v.toObject();
        if (a.value("score").toInt() < 90)
            continue;
        bool match = a.value("name").toString().toCaseFolded() == want;
        for (const QJsonValue &alias : a.value("aliases").toArray())
            match = match || alias.toObject().value("name").toString().toCaseFolded() == want;
        if (match)
            return a.value("id").toString();
    }
    return {};
}

QString MediaArt::pickFanart(const QByteArray &json, const QString &kind)
{
    const QString field = kind == QLatin1String("artist") ? QStringLiteral("artistbackground")
        : kind == QLatin1String("tv")                     ? QStringLiteral("showbackground")
                                                          : QStringLiteral("moviebackground");
    QJsonArray images = QJsonDocument::fromJson(json).object().value(field).toArray();
    // The most liked picture.
    QString best;
    int likes = -1;
    for (const QJsonValue &v : images) {
        const QJsonObject o = v.toObject();
        const int l = o.value("likes").toString().toInt();
        if (l > likes) {
            likes = l;
            best = o.value("url").toString();
        }
    }
    return best;
}

void MediaArt::next()
{
    if (m_busy || m_queue.isEmpty())
        return;
    m_busy = true;
    const Job job = m_queue.dequeue();
    QDir().mkpath(dir());
    if (job.kind == QLatin1String("artist") || job.kind == QLatin1String("movie") || job.kind == QLatin1String("tv")) {
        fanart(job, job.kind, job.query);
    } else if (job.kind == QLatin1String("title")) {
        tmdb(job);
    } else if (job.kind == QLatin1String("artist-name")) {
        QUrl url(QStringLiteral("https://musicbrainz.org/ws/2/artist/"));
        QUrlQuery q;
        q.addQueryItem(QStringLiteral("query"), QStringLiteral("artist:\"%1\"").arg(QString(job.query).remove(QLatin1Char('"'))));
        q.addQueryItem(QStringLiteral("fmt"), QStringLiteral("json"));
        q.addQueryItem(QStringLiteral("limit"), QStringLiteral("5"));
        url.setQuery(q);
        QNetworkReply *r = get(url.toString(QUrl::FullyEncoded));
        connect(r, &QNetworkReply::finished, this, [this, r, job] {
            r->deleteLater();
            if (transient(r)) {
                retryLater(job, QStringLiteral("MusicBrainz: ") + r->errorString());
                return;
            }
            const QString mbid = r->error() == QNetworkReply::NoError ? pickArtist(r->readAll(), job.query) : QString();
            if (mbid.isEmpty())
                finish(job, {});
            else
                fanart(job, QStringLiteral("artist"), mbid);
        });
    } else {
        finish(job, {});
    }
}

void MediaArt::tmdb(const Job &job)
{
    QUrl url(QStringLiteral("https://api.themoviedb.org/3/search/multi"));
    QUrlQuery q;
    q.addQueryItem(QStringLiteral("api_key"), QString::fromLatin1(m_tmdbKey));
    q.addQueryItem(QStringLiteral("query"), job.query);
    url.setQuery(q);
    QNetworkReply *r = get(url.toString(QUrl::FullyEncoded));
    connect(r, &QNetworkReply::finished, this, [this, r, job] {
        r->deleteLater();
        if (transient(r)) {
            retryLater(job, QStringLiteral("TMDB: ") + r->errorString());
            return;
        }
        const QJsonArray results = QJsonDocument::fromJson(r->readAll()).object().value("results").toArray();
        for (const QJsonValue &v : results) {
            const QJsonObject o = v.toObject();
            const QString type = o.value("media_type").toString();
            const QString id = QString::number(o.value("id").toInteger());
            if (type == QLatin1String("movie")) {
                fanart(job, QStringLiteral("movie"), id);
                return;
            }
            if (type == QLatin1String("tv")) {
                // fanart.tv files shows under their TheTVDB id.
                QUrl ext(QStringLiteral("https://api.themoviedb.org/3/tv/%1/external_ids").arg(id));
                ext.setQuery(QStringLiteral("api_key=") + QString::fromLatin1(m_tmdbKey));
                QNetworkReply *e = get(ext.toString(QUrl::FullyEncoded));
                connect(e, &QNetworkReply::finished, this, [this, e, job] {
                    e->deleteLater();
                    if (transient(e)) {
                        retryLater(job, QStringLiteral("TMDB: ") + e->errorString());
                        return;
                    }
                    const qint64 tvdb = QJsonDocument::fromJson(e->readAll()).object().value("tvdb_id").toInteger();
                    if (tvdb > 0)
                        fanart(job, QStringLiteral("tv"), QString::number(tvdb));
                    else
                        finish(job, {});
                });
                return;
            }
        }
        finish(job, {});
    });
}

void MediaArt::fanart(const Job &job, const QString &kind, const QString &id)
{
    const QString section = kind == QLatin1String("artist") ? QStringLiteral("music")
        : kind == QLatin1String("tv")                       ? QStringLiteral("tv")
                                                            : QStringLiteral("movies");
    QUrl url(QStringLiteral("https://webservice.fanart.tv/v3/%1/%2").arg(section, QString(QUrl::toPercentEncoding(id))));
    url.setQuery(QStringLiteral("api_key=") + QString::fromLatin1(m_fanartKey));
    QNetworkReply *r = get(url.toString(QUrl::FullyEncoded));
    connect(r, &QNetworkReply::finished, this, [this, r, job, kind] {
        r->deleteLater();
        if (transient(r)) {
            retryLater(job, QStringLiteral("fanart.tv: ") + r->errorString());
            return;
        }
        const QString picture = r->error() == QNetworkReply::NoError ? pickFanart(r->readAll(), kind) : QString();
        if (picture.isEmpty()) {
            finish(job, {});
            return;
        }
        QNetworkReply *img = get(picture);
        connect(img, &QNetworkReply::finished, this, [this, img, job] {
            img->deleteLater();
            if (transient(img)) {
                retryLater(job, QStringLiteral("picture: ") + img->errorString());
                return;
            }
            QImage image;
            if (img->error() != QNetworkReply::NoError || !image.loadFromData(img->readAll())) {
                finish(job, {});
                return;
            }
            if (image.width() > 1920)
                image = image.scaledToWidth(1920, Qt::SmoothTransformation);
            const QString name = job.key + QStringLiteral(".jpg");
            finish(job, image.save(dir() + QLatin1Char('/') + name, "JPG", 88) ? name : QString());
        });
    });
}

bool MediaArt::transient(const QNetworkReply *reply)
{
    switch (reply->error()) {
    case QNetworkReply::NoError:
    case QNetworkReply::ContentNotFoundError: // fanart.tv: nothing for this id
        return false;
    default:
        break;
    }
    // Anything else (busy, rate limited, timeout, offline) says nothing about
    // whether a picture exists.
    return true;
}

void MediaArt::retryLater(const Job &job, const QString &why)
{
    const int n = m_failures.value(job.key) + 1;
    m_failures.insert(job.key, n);
    const qint64 wait = std::min<qint64>(qint64(30000) << std::min(n - 1, 6), qint64(30) * 60 * 1000);
    m_retryAt.insert(job.key, QDateTime::currentMSecsSinceEpoch() + wait);
    qCInfo(lcArt) << job.kind << job.query << "lookup failed (" << why << "), again in" << wait / 1000 << "s";
    m_pending.remove(job.key);
    m_busy = false;
    // Whoever shows it asks again (revision) once the wait is over.
    QTimer::singleShot(int(wait) + 100, this, [this] {
        ++m_revision;
        Q_EMIT changed();
    });
    QTimer::singleShot(1100, this, &MediaArt::next);
}

void MediaArt::finish(const Job &job, const QString &file)
{
    m_failures.remove(job.key);
    m_retryAt.remove(job.key);
    const QVariantMap e{{"kind", job.kind}, {"query", job.query}, {"file", file},
                        {"checked", QDateTime::currentMSecsSinceEpoch()}};
    m_entries.insert(job.key, e);
    QSaveFile f(dir() + QLatin1Char('/') + job.key + QStringLiteral(".json"));
    if (f.open(QIODevice::WriteOnly)) {
        f.write(QJsonDocument(QJsonObject::fromVariantMap(e)).toJson(QJsonDocument::Compact));
        f.commit();
    }
    qCInfo(lcArt) << job.kind << job.query << (file.isEmpty() ? "no backdrop" : "backdrop found");
    m_pending.remove(job.key);
    m_busy = false;
    ++m_revision;
    Q_EMIT changed();
    // MusicBrainz allows one request a second.
    QTimer::singleShot(1100, this, &MediaArt::next);
}
