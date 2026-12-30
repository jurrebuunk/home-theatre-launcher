#include "GalleryModel.h"
#include "FileShares.h"
#include "MediaFiles.h"

#include <QCoreApplication>
#include <QDir>
#include <QDirIterator>
#include <QFile>
#include <QFileInfo>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QLocale>
#include <QRegularExpression>
#include <QSaveFile>
#include <QSet>

using namespace MediaFiles;

static QPointer<FileShares> s_shares;

void GalleryModel::setShares(FileShares *shares) { s_shares = shares; }

GalleryModel::GalleryModel(QObject *parent)
    : QAbstractListModel(parent)
{
}

void GalleryModel::setAppId(const QString &v) { if (v != m_appId) { m_appId = v; Q_EMIT sourceChanged(); restart(); } }
void GalleryModel::setShareId(const QString &v) { if (v != m_shareId) { m_shareId = v; Q_EMIT sourceChanged(); restart(); } }
void GalleryModel::setFolder(const QString &v) { if (v != m_folder) { m_folder = v; Q_EMIT sourceChanged(); restart(); } }
void GalleryModel::setColumns(int v) { if (v > 0 && v != m_columns) { m_columns = v; rebuild(); } }
void GalleryModel::setGroupBy(const QString &v) { if (v != m_groupBy) { m_groupBy = v; rebuild(); } }
void GalleryModel::setNewestFirst(bool v) { if (v != m_newestFirst) { m_newestFirst = v; rebuild(); } }
void GalleryModel::setVideos(bool v) { if (v != m_videos) { m_videos = v; rebuild(); } }

QString GalleryModel::cacheFile() const
{
    QString name = m_appId + QLatin1Char('-') + m_shareId;
    if (!m_folder.isEmpty())
        return {}; // a folder's own gallery is not cached
    return FileShares::cacheDir() + QLatin1Char('/') + name + QStringLiteral(".json");
}

static QJsonObject toJson(const GalleryModel::Item &i)
{
    QJsonObject o{{"p", i.path}, {"k", i.isVideo ? "video" : "image"}};
    if (!i.video.isEmpty()) o.insert("v", i.video);
    if (i.live) o.insert("l", true);
    if (i.motion) o.insert("m", true);
    if (i.date) o.insert("d", double(i.date));
    if (i.level) o.insert("lv", i.level);
    if (!i.title.isEmpty()) o.insert("t", i.title);
    return o;
}

static GalleryModel::Item fromJson(const QJsonObject &o)
{
    GalleryModel::Item i;
    i.path = o.value("p").toString();
    i.isVideo = o.value("k").toString() == QLatin1String("video");
    i.video = o.value("v").toString();
    i.live = o.value("l").toBool();
    i.motion = o.value("m").toBool();
    i.date = qint64(o.value("d").toDouble());
    i.level = o.value("lv").toInt();
    i.title = o.value("t").toString();
    return i;
}

void GalleryModel::restart()
{
    const int gen = ++m_generation;
    if (!s_shares || m_appId.isEmpty() || m_shareId.isEmpty())
        return;
    const ShareSpec *share = s_shares->config()->share(m_appId, m_shareId);
    if (!share)
        return;
    // Last time's pictures first, so the gallery shows at once.
    QHash<QString, QVariantMap> dates;
    const QString cache = cacheFile();
    QList<Item> cached;
    if (!cache.isEmpty()) {
        QFile f(cache);
        if (f.open(QIODevice::ReadOnly)) {
            const QJsonObject root = QJsonDocument::fromJson(f.readAll()).object();
            for (const auto &v : root.value("items").toArray())
                cached << fromJson(v.toObject());
            const QJsonObject d = root.value("dates").toObject();
            for (auto it = d.begin(); it != d.end(); ++it)
                dates.insert(it.key(), it.value().toObject().toVariantMap());
        }
    }
    setItems(cached);
    m_loading = true;
    Q_EMIT loadingChanged();
    const ShareSpec copy = *share;
    const QString folder = m_folder;
    QPointer<GalleryModel> self(this);
    s_shares->pool()->start([self, gen, copy, folder, dates, cache]() mutable {
        // First what the names tell (seconds, also over WebDAV), then the dates
        // inside the files that need them.
        QHash<QString, QVariantMap> known = dates;
        const QList<Item> quick = scan(copy, folder, &known, false);
        QMetaObject::invokeMethod(qApp, [self, gen, quick] {
            if (self && self->m_generation == gen)
                self->setItems(quick);
        });
        const QList<Item> items = scan(copy, folder, &dates, true);
        if (!cache.isEmpty()) {
            QJsonArray arr;
            QList<Item> sorted = items;
            std::sort(sorted.begin(), sorted.end(), [](const Item &a, const Item &b) { return a.date > b.date; });
            for (const Item &i : sorted)
                arr << toJson(i);
            QJsonObject d;
            for (auto it = dates.cbegin(); it != dates.cend(); ++it)
                d.insert(it.key(), QJsonObject::fromVariantMap(it.value()));
            QSaveFile f(cache);
            if (f.open(QIODevice::WriteOnly)) {
                f.write(QJsonDocument(QJsonObject{{"items", arr}, {"dates", d}}).toJson(QJsonDocument::Compact));
                f.commit();
            }
        }
        QMetaObject::invokeMethod(qApp, [self, gen, items] {
            if (!self || self->m_generation != gen)
                return;
            self->setItems(items);
            self->m_loading = false;
            Q_EMIT self->loadingChanged();
        });
    });
}

void GalleryModel::reload() { restart(); }

// Formats that carry EXIF; other pictures (PNG screenshots, GIFs) are not read.
static bool hasExif(const QString &name)
{
    static const QSet<QString> exts{"jpg", "jpeg", "jpe", "jfif", "heic", "heif", "hif", "avif", "tif", "tiff", "dng",
                                    "cr2", "cr3", "nef", "nrw", "arw", "srf", "sr2", "orf", "rw2", "raf", "pef", "srw"};
    return exts.contains(QFileInfo(name).suffix().toLower());
}

QList<GalleryModel::Item> GalleryModel::scan(const ShareSpec &share, const QString &onlyFolder,
                                             QHash<QString, QVariantMap> *dates, bool readHeaders)
{
    QList<GalleryFolder> folders = share.folders;
    if (!onlyFolder.isEmpty())
        folders = {GalleryFolder{QDir(share.path).relativeFilePath(onlyFolder), true, {}}};
    if (folders.isEmpty())
        folders = {GalleryFolder{QString(), true, {}}};

    QList<Item> out;
    QSet<QString> seen;
    QHash<QString, QVariantMap> used;
    for (const GalleryFolder &gf : folders) {
        const QString root = QDir::cleanPath(share.path + QLatin1Char('/') + gf.path);
        QList<QRegularExpression> exclude;
        for (const QString &g : gf.exclude)
            exclude << QRegularExpression(QRegularExpression::wildcardToRegularExpression(
                g, QRegularExpression::UnanchoredWildcardConversion));
        // Folder by folder, so Live Photo pairs are found within their folder.
        QStringList pending{root};
        while (!pending.isEmpty()) {
            const QString dirPath = pending.takeFirst();
            const QString relDir = QDir(root).relativeFilePath(dirPath);
            bool skip = false;
            for (const auto &re : exclude) {
                const QString relShare = QDir(share.path).relativeFilePath(dirPath);
                if (re.match(relShare).hasMatch() || re.match(relShare + QLatin1Char('/')).hasMatch())
                    skip = true;
            }
            if (skip)
                continue;
            QDir dir(dirPath);
            const QFileInfoList entries = dir.entryInfoList(QDir::Dirs | QDir::Files | QDir::NoDotAndDotDot, QDir::Name);
            QStringList names;
            for (const QFileInfo &fi : entries) {
                if (fi.fileName().startsWith(QLatin1Char('.')) || fi.fileName().startsWith(QLatin1String("@eaDir"))
            || fi.fileName().startsWith(QLatin1Char('#')))
                    continue;
                if (fi.isDir()) {
                    if (gf.recursive)
                        pending << fi.absoluteFilePath();
                } else {
                    names << fi.fileName();
                }
            }
            const QStringList folderParts = relDir == QLatin1String(".") ? QStringList()
                                                                        : relDir.split(QLatin1Char('/'), Qt::SkipEmptyParts);
            const Section section = matchPatterns(share.patterns, folderParts);
            const auto pairs = livePairs(names);
            QSet<QString> paired;
            for (const QString &v : pairs)
                paired.insert(v);
            for (const QFileInfo &fi : entries) {
                if (fi.isDir())
                    continue;
                const QString name = fi.fileName();
                const Kind kind = kindOf(name);
                if ((kind != Kind::Image && kind != Kind::Video) || paired.contains(name) || name.startsWith(QLatin1Char('.')))
                    continue;
                const QString path = fi.absoluteFilePath();
                if (seen.contains(path))
                    continue;
                seen.insert(path);
                Item it;
                it.path = path;
                it.isVideo = kind == Kind::Video;
                if (pairs.contains(name)) {
                    it.live = true;
                    it.video = dir.absoluteFilePath(pairs.value(name));
                } else if (kind == Kind::Image && isMotionPhoto(name)) {
                    it.live = it.motion = true;
                }
                it.title = section.title;
                // Date: the folder's, made exact by the file name or EXIF when they agree.
                QDateTime exact = dateFromName(name);
                const bool folderDay = section.ok && section.month && section.day;
                if (!exact.isValid() && !folderDay) {
                    const QString key = path;
                    const qint64 size = fi.size();
                    const qint64 mtime = fi.lastModified().toSecsSinceEpoch();
                    QVariantMap c = dates->value(key);
                    const bool stale = c.value("s").toLongLong() != size || c.value("m").toLongLong() != mtime;
                    if (stale && !readHeaders) {
                        c.clear(); // read later
                    } else if (stale) {
                        ThumbnailProvider::waitWhilePaused();
                        QDateTime t;
                        QFile f(path);
                        if ((it.isVideo || hasExif(name)) && f.open(QIODevice::ReadOnly)) {
                            if (it.isVideo) {
                                t = movieDate(f.read(64 * 1024));
                                if (!t.isValid() && f.size() > 256 * 1024) {
                                    f.seek(f.size() - 256 * 1024);
                                    t = movieDate(f.read(256 * 1024));
                                }
                            } else {
                                t = exif(f.read(128 * 1024)).taken;
                            }
                        }
                        c = {{"s", size}, {"m", mtime}, {"t", t.isValid() ? t.toMSecsSinceEpoch() : 0}};
                    }
                    if (!c.isEmpty())
                        used.insert(key, c);
                    const qint64 t = c.value("t").toLongLong();
                    if (t)
                        exact = QDateTime::fromMSecsSinceEpoch(t);
                }
                // Only a month in the name (2023-01_screenshot4.png): that month.
                const QDate month = exact.isValid() ? QDate() : monthFromFileName(name);
                const int year = exact.isValid() || month.isValid() ? 0 : yearFromFileName(name);
                if (section.ok && section.year) {
                    const bool agrees = exact.isValid() && exact.date().year() == section.year
                                        && (!section.month || exact.date().month() == section.month);
                    if (agrees) {
                        it.date = exact.toMSecsSinceEpoch();
                        it.level = 3;
                    } else {
                        it.date = QDateTime(QDate(section.year, section.month ? section.month : 1,
                                                  section.day ? section.day : 1), QTime(12, 0)).toMSecsSinceEpoch();
                        it.level = section.day ? 3 : section.month ? 2 : 1;
                    }
                } else if (exact.isValid()) {
                    it.date = exact.toMSecsSinceEpoch();
                    it.level = 3;
                } else if (month.isValid()) {
                    it.date = QDateTime(month, QTime(12, 0)).toMSecsSinceEpoch();
                    it.level = 2;
                } else if (year) {
                    it.date = QDateTime(QDate(year, 1, 1), QTime(12, 0)).toMSecsSinceEpoch();
                    it.level = 1;
                }
                out << it;
            }
        }
    }
    *dates = used;
    return out;
}

void GalleryModel::group(QList<Item> items, const QString &by, bool newestFirst, bool videos, QList<Item> *flat,
                         QList<QPair<QString, QString>> *headers, QList<int> *firsts)
{
    if (!videos)
        items.erase(std::remove_if(items.begin(), items.end(), [](const Item &i) { return i.isVideo; }), items.end());
    // Pictures known only to the year (or month) sort just before it starts,
    // so newest first they follow the year's dated pictures instead of
    // splitting its January (or its first day).
    const auto sortKey = [](const Item &i) -> qint64 {
        if (i.level == 1 || i.level == 2) {
            const QDate d = QDateTime::fromMSecsSinceEpoch(i.date).date();
            return QDateTime(QDate(d.year(), i.level == 1 ? 1 : d.month(), 1), QTime(0, 0)).toMSecsSinceEpoch() - 1;
        }
        return i.date;
    };
    std::stable_sort(items.begin(), items.end(), [newestFirst, sortKey](const Item &a, const Item &b) {
        if ((a.date == 0) != (b.date == 0))
            return a.date != 0; // undated last
        const qint64 ka = sortKey(a), kb = sortKey(b);
        if (ka != kb)
            return newestFirst ? ka > kb : ka < kb;
        return a.path < b.path;
    });
    const QLocale en(QLocale::English);
    auto keyOf = [&](const Item &i) -> QString {
        if (!i.date)
            return QStringLiteral("~undated");
        const QDate d = QDateTime::fromMSecsSinceEpoch(i.date).date();
        if (by == QLatin1String("event") && !i.title.isEmpty())
            return QStringLiteral("e:") + i.title + QString::number(d.year());
        if (by == QLatin1String("year") || i.level == 1)
            return QString::number(d.year());
        if (by == QLatin1String("day") && i.level >= 3)
            return d.toString(Qt::ISODate);
        return d.toString(QStringLiteral("yyyy-MM"));
    };
    auto titleOf = [&](const Item &i) -> QString {
        if (!i.date)
            return QStringLiteral("Undated");
        const QDate d = QDateTime::fromMSecsSinceEpoch(i.date).date();
        if (by == QLatin1String("event") && !i.title.isEmpty())
            return i.title;
        if (by == QLatin1String("year") || i.level == 1)
            return QString::number(d.year());
        if (by == QLatin1String("day") && i.level >= 3)
            return en.toString(d, QStringLiteral("d MMMM yyyy"));
        return en.toString(d, QStringLiteral("MMMM yyyy"));
    };
    QString current;
    QStringList titles;
    auto closeSection = [&] {
        if (headers->isEmpty())
            return;
        auto &h = headers->last();
        if (by == QLatin1String("event")) {
            // " · August 2024" under an event, nothing extra for a month.
            if (!current.startsWith(QLatin1String("e:")))
                return;
            const Item &first = flat->at(firsts->last());
            h.second = QStringLiteral(" · ") + en.toString(QDateTime::fromMSecsSinceEpoch(first.date).date(), QStringLiteral("MMMM yyyy"));
        } else if (by != QLatin1String("year") && !titles.isEmpty()) {
            h.second = QStringLiteral(" · ") + titles.mid(0, 2).join(QStringLiteral(", "));
        }
    };
    for (const Item &i : items) {
        const QString key = keyOf(i);
        if (key != current || headers->isEmpty()) {
            closeSection();
            current = key;
            titles.clear();
            headers->append({titleOf(i), QString()});
            firsts->append(int(flat->size()));
        }
        if (!i.title.isEmpty() && !titles.contains(i.title))
            titles << i.title;
        flat->append(i);
    }
    closeSection();
}

void GalleryModel::setHold(bool hold)
{
    if (hold == m_hold)
        return;
    m_hold = hold;
    Q_EMIT holdChanged();
    if (!m_hold && m_hasPending) {
        m_hasPending = false;
        setItems(m_pending);
        m_pending.clear();
    }
}

void GalleryModel::setItems(const QList<Item> &items)
{
    if (m_hold && !m_items.isEmpty()) {
        m_pending = items;
        m_hasPending = true;
        return;
    }
    m_items = items;
    rebuild();
}

void GalleryModel::rebuild()
{
    beginResetModel();
    m_flat.clear();
    m_rows.clear();
    m_sectionOf.clear();
    m_sectionList.clear();
    QList<QPair<QString, QString>> headers;
    QList<int> firsts;
    group(m_items, m_groupBy, m_newestFirst, m_videos, &m_flat, &headers, &firsts);
    for (int s = 0; s < headers.size(); ++s) {
        const int first = firsts.at(s);
        const int end = s + 1 < firsts.size() ? firsts.at(s + 1) : int(m_flat.size());
        m_sectionList << QVariantMap{{"title", headers.at(s).first}, {"row", int(m_rows.size())}};
        m_rows << Row{true, headers.at(s).first, headers.at(s).second, s, first, 0};
        for (int i = first; i < end; i += m_columns)
            m_rows << Row{false, QString(), QString(), s, i, std::min(m_columns, end - i)};
        for (int i = first; i < end; ++i)
            m_sectionOf << s;
    }
    endResetModel();
    Q_EMIT layoutChanged();
}

int GalleryModel::rowCount(const QModelIndex &parent) const
{
    return parent.isValid() ? 0 : int(m_rows.size());
}

QVariantMap GalleryModel::itemMap(int i) const
{
    if (i < 0 || i >= m_flat.size())
        return {};
    const Item &it = m_flat.at(i);
    return {{"index", i}, {"path", it.path}, {"kind", it.isVideo ? "video" : "image"}, {"live", it.live},
            {"video", it.video}, {"motion", it.motion}, {"date", it.date}, {"level", it.level}, {"title", it.title},
            {"section", m_sectionOf.value(i)},
            {"thumb", s_shares ? s_shares->thumb(it.path) : QString()}};
}

QVariant GalleryModel::data(const QModelIndex &index, int role) const
{
    if (!index.isValid() || index.row() >= m_rows.size())
        return {};
    const Row &r = m_rows.at(index.row());
    switch (role) {
    case HeaderRole: return r.header;
    case TitleRole: return r.title;
    case SubRole: return r.sub;
    case SectionRole: return r.section;
    case ItemsRole: {
        QVariantList out;
        for (int i = r.first; i < r.first + r.count; ++i)
            out << itemMap(i);
        return out;
    }
    }
    return {};
}

QHash<int, QByteArray> GalleryModel::roleNames() const
{
    return {{HeaderRole, "header"}, {TitleRole, "title"}, {SubRole, "sub"}, {ItemsRole, "items"}, {SectionRole, "section"}};
}

QVariantMap GalleryModel::item(int index) const
{
    QVariantMap m = itemMap(index);
    const int s = m.value("section").toInt();
    if (!m.isEmpty() && s < m_sectionList.size())
        m.insert("sectionTitle", m_sectionList.at(s).toMap().value("title"));
    return m;
}

int GalleryModel::step(int index, int rows) const
{
    const int r = rowOf(index);
    if (r < 0 || rows == 0)
        return index;
    const int col = index - m_rows.at(r).first;
    int t = r + rows;
    while (t >= 0 && t < m_rows.size() && m_rows.at(t).header)
        t += rows > 0 ? 1 : -1;
    if (t < 0 || t >= m_rows.size())
        return index;
    const Row &row = m_rows.at(t);
    return row.first + std::min(col, row.count - 1);
}

int GalleryModel::firstOf(int section) const
{
    for (const Row &row : m_rows)
        if (!row.header && row.section == section)
            return row.first;
    return -1;
}

int GalleryModel::indexOf(const QString &path) const
{
    for (int i = 0; i < m_flat.size(); ++i)
        if (m_flat.at(i).path == path)
            return i;
    return -1;
}

int GalleryModel::rowOf(int index) const
{
    for (int r = 0; r < m_rows.size(); ++r) {
        const Row &row = m_rows.at(r);
        if (!row.header && index >= row.first && index < row.first + row.count)
            return r;
    }
    return -1;
}
