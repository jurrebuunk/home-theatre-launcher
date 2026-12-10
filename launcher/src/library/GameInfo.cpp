#include "GameInfo.h"

#include "Config.h"
#include "library/GameLibrary.h"

#include <QCryptographicHash>
#include <QDateTime>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QImage>
#include <QImageReader>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QLoggingCategory>
#include <QNetworkAccessManager>
#include <QNetworkReply>
#include <QRegularExpression>
#include <QSaveFile>
#include <QStandardPaths>
#include <QTextDocumentFragment>
#include <QUrl>
#include <QUrlQuery>

Q_LOGGING_CATEGORY(lcInfo, "htl.info")

namespace {
constexpr int TimeoutMs = 15000;
// Entries from older versions are looked up again (2: logos).
constexpr int EntryVersion = 2;
constexpr qint64 RetryAfterMs = qint64(7) * 24 * 3600 * 1000; // look again for games that had nothing

// The first sentences of a text, at most about `limit` characters.
QString shorten(const QString &text, int limit = 260)
{
    const QString t = text.simplified();
    if (t.size() <= limit)
        return t;
    int cut = -1;
    for (int i = 0; i < limit; ++i)
        if (t.at(i) == QLatin1Char('.') && (i + 1 == t.size() || t.at(i + 1) == QLatin1Char(' ')))
            cut = i + 1;
    return cut > 60 ? t.left(cut) : t.left(limit).section(QLatin1Char(' '), 0, -2) + QStringLiteral("…");
}
} // namespace

GameInfo::GameInfo(const Config *config, bool demo, QObject *parent)
    : QObject(parent)
    , m_demo(demo)
{
    const QVariantMap s = config->scraper();
    m_enabled = s.value("enable").toBool() && !demo;
    if (!m_enabled)
        return;

    m_language = s.value("language").toString();
    static const QRegularExpression languageCode(QStringLiteral("\\A[a-z][a-z0-9]*(?:-[a-z0-9]+)*\\z"));
    if (!languageCode.match(m_language).hasMatch())
        m_language = QStringLiteral("en");
    if (const QString keyFile = s.value("steamGridDbKeyFile").toString(); !keyFile.isEmpty()) {
        QFile f(keyFile);
        if (f.open(QIODevice::ReadOnly))
            m_sgdbKey = f.readAll().trimmed();
        else
            qCWarning(lcInfo) << "cannot read" << keyFile;
    }
    m_net = new QNetworkAccessManager(this);
}

// ---------------------------------------------------------------- helpers

QString GameInfo::gameId(const QString &file)
{
    QFile f(file);
    if (!f.open(QIODevice::ReadOnly))
        return {};
    const QByteArray head = f.read(0x210);
    qint64 at = 0;
    if (head.startsWith("WBFS"))
        at = 0x200;
    else if (head.startsWith("RVZ\x01") || head.startsWith("WIA\x01"))
        at = 0x58;
    const QByteArray id = head.mid(at, 6);
    static const QRegularExpression valid(QStringLiteral("^[A-Z0-9]{6}$"));
    const QString s = QString::fromLatin1(id);
    return valid.match(s).hasMatch() ? s : QString();
}

QString GameInfo::normalized(const QString &title)
{
    QString t = title.toLower();
    t.remove(QRegularExpression(QStringLiteral("[™®©:'’!.,\\-–—]")));
    return t.simplified();
}

QString GameInfo::gameTdbRegion(const QString &id)
{
    switch (id.size() >= 4 ? id.at(3).toLatin1() : 0) {
    case 'E': case 'N': return QStringLiteral("US");
    case 'J': return QStringLiteral("JA");
    case 'K': case 'Q': case 'T': return QStringLiteral("KO");
    case 'D': return QStringLiteral("DE");
    case 'F': return QStringLiteral("FR");
    case 'S': return QStringLiteral("ES");
    case 'I': return QStringLiteral("IT");
    case 'H': return QStringLiteral("NL");
    default: return QStringLiteral("EN");
    }
}

QString GameInfo::plainText(const QString &html)
{
    return QTextDocumentFragment::fromHtml(html).toPlainText().simplified();
}

QString GameInfo::dir() const
{
    return QStandardPaths::writableLocation(QStandardPaths::CacheLocation) + QStringLiteral("/info");
}

QString GameInfo::keyFor(const QString &kind, const QString &title, const QString &file) const
{
    QString base = kind + QLatin1Char(':') + (file.isEmpty() ? normalized(title) : file);
    // Include the Wikipedia language. This also invalidates the old
    // Steam-only stream cache, where non-Steam games were cached as misses.
    base += QLatin1Char(':') + m_language;
    if (!m_sgdbKey.isEmpty())
        base += QLatin1String(":sgdb");
    return kind + QLatin1Char('-')
        + QString::fromLatin1(QCryptographicHash::hash(base.toUtf8(), QCryptographicHash::Sha1).toHex().left(16));
}

// ---------------------------------------------------------------- cache

void GameInfo::load(const QString &key)
{
    QFile f(dir() + QLatin1Char('/') + key + QStringLiteral(".json"));
    if (f.open(QIODevice::ReadOnly))
        m_entries.insert(key, QJsonDocument::fromJson(f.readAll()).object().toVariantMap());
}

void GameInfo::store(const QString &key, const QVariantMap &entry)
{
    QDir().mkpath(dir());
    QSaveFile f(dir() + QLatin1Char('/') + key + QStringLiteral(".json"));
    if (f.open(QIODevice::WriteOnly)) {
        f.write(QJsonDocument::fromVariant(entry).toJson(QJsonDocument::Compact));
        f.commit();
    }
    m_entries.insert(key, entry);
    ++m_revision;
    Q_EMIT changed();
}

QVariantMap GameInfo::info(const QString &kind, const QString &title, const QString &file)
{
    if (m_demo) {
        static const QHash<QString, QString> demo{
            {"ember coast", "A lighthouse keeper sails a burning archipelago to relight the coast before the long night."},
            {"night circuit", "Neon street racing through a city that rebuilds its roads every lap."},
            {"hollow peaks", "Climb, glide and camp across mountains that remember every path you take."},
            {"harbor kart", "Four friends, one harbour and twelve tracks between the cranes and the ferries."},
            {"lantern bowl", "Bowling by lantern light, with lanes that tilt, spin and glow."},
            {"sky garden", "Tend floating islands and keep the bees, birds and weather in balance."},
        };
        return {{"description", demo.value(normalized(title))}, {"hero", QString()}, {"art", QString()}};
    }
    if (!m_enabled)
        return {};
    if (kind == QLatin1String("stream")) {
        const QString name = normalized(title);
        if (name == QLatin1String("desktop"))
            return {{"description", tr("Use your streaming PC's desktop from the TV.")}};
        if (name == QLatin1String("steam big picture"))
            return {{"description", tr("Browse and launch games in Steam's controller-friendly interface.")}};
    }
    const QString key = keyFor(kind, title, file);
    if (!m_entries.contains(key))
        load(key);
    const QVariantMap e = m_entries.value(key);
    const bool stale = e.isEmpty() || e.value("v").toInt() < EntryVersion
        || (!m_sgdbKey.isEmpty() && !e.value("sgdb").toBool()
            && (e.value("hero").toString().isEmpty() || e.value("logo").toString().isEmpty()))
        || (e.value("description").toString().isEmpty() && e.value("hero").toString().isEmpty()
            && e.value("art").toString().isEmpty()
            && QDateTime::currentMSecsSinceEpoch() - e.value("checked").toLongLong() > RetryAfterMs);
    if (stale && !m_pending.contains(key)) {
        m_pending.insert(key);
        m_queue.enqueue({key, kind, title, file});
        QMetaObject::invokeMethod(this, &GameInfo::next, Qt::QueuedConnection);
    }
    auto url = [this](const QString &name) {
        return name.isEmpty() ? QString() : QUrl::fromLocalFile(dir() + QLatin1Char('/') + name).toString();
    };
    return {{"description", e.value("description")}, {"hero", url(e.value("hero").toString())},
            {"art", url(e.value("art").toString())}, {"logo", url(e.value("logo").toString())}};
}

void GameInfo::shrinkCache()
{
    const QDir d(dir());
    for (const QString &name : d.entryList({QStringLiteral("*-hero.*"), QStringLiteral("*-logo.*")}, QDir::Files)) {
        const bool hero = name.contains(QLatin1String("-hero."));
        const QString path = d.filePath(name);
        QImageReader reader(path);
        if (reader.size().width() <= (hero ? 1920 : 960))
            continue;
        QImage img = reader.read();
        if (!img.isNull())
            img.scaledToWidth(hero ? 1920 : 960, Qt::SmoothTransformation).save(path, nullptr, hero ? 88 : -1);
    }
}

// ---------------------------------------------------------------- lookups

QNetworkReply *GameInfo::get(const QString &url, bool authorized)
{
    QNetworkRequest req{QUrl(url)};
    req.setHeader(QNetworkRequest::UserAgentHeader, QStringLiteral(
        "home-theatre-launcher/" HTL_INFO_VERSION " (+https://github.com/jurrebuunk/home-theatre-launcher)"));
    req.setTransferTimeout(TimeoutMs);
    if (authorized)
        req.setRawHeader("Authorization", "Bearer " + m_sgdbKey);
    return m_net->get(req);
}

void GameInfo::download(const QString &url, const QString &path, std::function<void(bool)> done)
{
    QNetworkReply *r = get(url);
    connect(r, &QNetworkReply::finished, this, [r, path, done] {
        r->deleteLater();
        const QByteArray body = r->readAll();
        if (r->error() != QNetworkReply::NoError || body.size() < 1024) {
            done(false);
            return;
        }
        // Backgrounds and logos come up to 3840 px wide: keep them at screen
        // size, so showing one is a quick decode instead of a slow one.
        const bool hero = path.contains(QLatin1String("-hero."));
        const bool logo = path.contains(QLatin1String("-logo."));
        QImage img;
        if ((hero || logo) && img.loadFromData(body) && img.width() > (hero ? 1920 : 960)) {
            img = img.scaledToWidth(hero ? 1920 : 960, Qt::SmoothTransformation);
            done(img.save(path, nullptr, hero ? 88 : -1));
            return;
        }
        QSaveFile f(path);
        const bool ok = f.open(QIODevice::WriteOnly) && f.write(body) == body.size() && f.commit();
        done(ok);
    });
}

void GameInfo::next()
{
    if (m_busy || m_queue.isEmpty())
        return;
    m_busy = true;
    const Job job = m_queue.dequeue();
    QDir().mkpath(dir());
    QVariantMap entry{{"title", job.title}, {"checked", QDateTime::currentMSecsSinceEpoch()}, {"v", EntryVersion}};
    if (job.kind == QLatin1String("stream")) {
        steam(job, entry);
        return;
    }
    // Wii: box art from GameTDB by the disc's ID, unless a picture sits next to the game.
    const QString id = gameId(job.file);
    entry.insert("gameId", id);
    bool hasArt = false;
    const QFileInfo fi(job.file);
    for (const char *ext : {"jpg", "jpeg", "png", "webp"})
        hasArt = hasArt || QFileInfo::exists(fi.absolutePath() + QLatin1Char('/') + fi.completeBaseName() + QLatin1Char('.') + QLatin1String(ext));
    if (id.isEmpty() || hasArt) {
        wikipedia(job, entry, 0);
        return;
    }
    QStringList regions{gameTdbRegion(id), QStringLiteral("EN"), QStringLiteral("US")};
    regions.removeDuplicates();
    gameTdb(job, entry, id, regions);
}

void GameInfo::gameTdb(const Job &job, QVariantMap entry, const QString &id, QStringList regions)
{
    if (regions.isEmpty()) {
        wikipedia(job, entry, 0);
        return;
    }
    const QString region = regions.takeFirst();
    const QString art = job.key + QStringLiteral("-cover.png");
    download(QStringLiteral("https://art.gametdb.com/wii/cover/%1/%2.png").arg(region, id),
             dir() + QLatin1Char('/') + art, [this, job, entry, id, art, regions](bool ok) mutable {
                 if (ok) {
                     entry.insert("art", art);
                     wikipedia(job, entry, 0);
                 } else {
                     gameTdb(job, entry, id, regions);
                 }
             });
}

void GameInfo::steam(const Job &job, QVariantMap entry)
{
    QUrl url(QStringLiteral("https://store.steampowered.com/api/storesearch/"));
    url.setQuery({{"term", job.title}, {"l", "english"}, {"cc", "US"}});
    QNetworkReply *r = get(url.toString(QUrl::FullyEncoded));
    connect(r, &QNetworkReply::finished, this, [this, r, job, entry]() mutable {
        r->deleteLater();
        int appId = 0;
        const QJsonArray items = QJsonDocument::fromJson(r->readAll()).object().value("items").toArray();
        for (const QJsonValue &v : items)
            if (normalized(v.toObject().value("name").toString()) == normalized(job.title)) {
                appId = v.toObject().value("id").toInt();
                break;
            }
        if (appId == 0) {
            wikipedia(job, entry, 0);
            return;
        }
        entry.insert("steamAppId", appId);
        QNetworkReply *d = get(QStringLiteral("https://store.steampowered.com/api/appdetails?appids=%1&filters=basic&l=english").arg(appId));
        connect(d, &QNetworkReply::finished, this, [this, d, job, entry, appId]() mutable {
            d->deleteLater();
            const QJsonObject data = QJsonDocument::fromJson(d->readAll()).object()
                                         .value(QString::number(appId)).toObject().value("data").toObject();
            const QString text = plainText(data.value("short_description").toString());
            if (!text.isEmpty())
                entry.insert("description", shorten(text));
            const QString hero = job.key + QStringLiteral("-hero.jpg");
            download(QStringLiteral("https://cdn.cloudflare.steamstatic.com/steam/apps/%1/library_hero.jpg").arg(appId),
                     dir() + QLatin1Char('/') + hero, [this, job, entry, hero, appId](bool ok) mutable {
                         if (ok)
                             entry.insert("hero", hero);
                         // The game's logo (transparent PNG) for next to the title.
                         const QString logo = job.key + QStringLiteral("-logo.png");
                         download(QStringLiteral("https://cdn.cloudflare.steamstatic.com/steam/apps/%1/logo.png").arg(appId),
                                  dir() + QLatin1Char('/') + logo, [this, job, entry, logo](bool ok) mutable {
                                      if (ok)
                                          entry.insert("logo", logo);
                                      if (entry.value("description").toString().isEmpty())
                                          wikipedia(job, entry, 0);
                                      else
                                          steamGridDb(job, entry);
                                  });
                     });
        });
    });
}

void GameInfo::wikipedia(const Job &job, QVariantMap entry, int attempt)
{
    const QString title = job.file.isEmpty() ? job.title : GameLibrary::titleFor(QFileInfo(job.file).fileName());
    QStringList candidates{title};
    if (m_language == QLatin1String("en"))
        candidates.append(title + QStringLiteral(" (video game)"));
    if (attempt >= candidates.size()) {
        steamGridDb(job, entry);
        return;
    }
    QString page = candidates.at(attempt);
    page.replace(QLatin1Char(' '), QLatin1Char('_'));
    QNetworkReply *r = get(QStringLiteral("https://%1.wikipedia.org/api/rest_v1/page/summary/%2")
                               .arg(m_language, QString::fromLatin1(QUrl::toPercentEncoding(page))));
    connect(r, &QNetworkReply::finished, this, [this, r, job, entry, attempt]() mutable {
        r->deleteLater();
        const QJsonObject o = QJsonDocument::fromJson(r->readAll()).object();
        const QString extract = o.value("extract").toString();
        const QString summary = o.value("description").toString();
        const bool game = job.kind == QLatin1String("stream")
            ? summary.contains(QLatin1String("video game"), Qt::CaseInsensitive)
                || extract.contains(QLatin1String("video game"), Qt::CaseInsensitive)
            : extract.contains(QLatin1String("game"), Qt::CaseInsensitive);
        if (o.value("type").toString() == QLatin1String("standard") && !extract.isEmpty()
            && (m_language != QLatin1String("en") || game)) {
            entry.insert("description", shorten(extract));
            steamGridDb(job, entry);
        } else {
            wikipedia(job, entry, attempt + 1);
        }
    });
}

void GameInfo::steamGridDb(const Job &job, QVariantMap entry)
{
    const bool needHero = entry.value("hero").toString().isEmpty();
    const bool needLogo = entry.value("logo").toString().isEmpty();
    if (m_sgdbKey.isEmpty() || (!needHero && !needLogo)) {
        finish(job, entry);
        return;
    }
    entry.insert("sgdb", true); // looked up once with the key
    const QString title = job.kind == QLatin1String("wii") ? GameLibrary::titleFor(QFileInfo(job.file).fileName()) : job.title;
    QNetworkReply *r = get(QStringLiteral("https://www.steamgriddb.com/api/v2/search/autocomplete/")
                               + QString::fromLatin1(QUrl::toPercentEncoding(title)), true);
    connect(r, &QNetworkReply::finished, this, [this, r, job, entry]() mutable {
        r->deleteLater();
        const QJsonArray games = QJsonDocument::fromJson(r->readAll()).object().value("data").toArray();
        if (games.isEmpty()) {
            finish(job, entry);
            return;
        }
        sgdbAsset(job, entry, games.first().toObject().value("id").toInt(), QStringLiteral("heroes"));
    });
}

// Downloads the first static hero, then logo, of SteamGridDB game `id` that the entry lacks.
void GameInfo::sgdbAsset(const Job &job, QVariantMap entry, int id, const QString &kind)
{
    const bool hero = kind == QLatin1String("heroes");
    const QString field = hero ? QStringLiteral("hero") : QStringLiteral("logo");
    auto then = [this, job, id, hero](QVariantMap e) {
        if (hero)
            sgdbAsset(job, e, id, QStringLiteral("logos"));
        else
            finish(job, e);
    };
    if (!entry.value(field).toString().isEmpty()) {
        then(entry);
        return;
    }
    QNetworkReply *h = get(QStringLiteral("https://www.steamgriddb.com/api/v2/%1/game/%2?types=static").arg(kind).arg(id), true);
    connect(h, &QNetworkReply::finished, this, [this, h, job, entry, field, then]() mutable {
        h->deleteLater();
        const QJsonArray items = QJsonDocument::fromJson(h->readAll()).object().value("data").toArray();
        if (items.isEmpty()) {
            then(entry);
            return;
        }
        const QString url = items.first().toObject().value("url").toString();
        const QString name = job.key + QLatin1Char('-') + field + QLatin1Char('.') + QFileInfo(QUrl(url).path()).suffix();
        download(url, dir() + QLatin1Char('/') + name, [entry, field, name, then](bool ok) mutable {
            if (ok)
                entry.insert(field, name);
            then(entry);
        });
    });
}

void GameInfo::finish(const Job &job, QVariantMap entry)
{
    qCInfo(lcInfo) << job.kind << job.title << "description:" << !entry.value("description").toString().isEmpty()
                   << "hero:" << entry.value("hero").toString() << "logo:" << entry.value("logo").toString() << "art:" << entry.value("art").toString();
    m_pending.remove(job.key);
    store(job.key, entry);
    m_busy = false;
    next();
}
