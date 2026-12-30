#include "FileShares.h"
#include "MediaFiles.h"

#include <QRegularExpression>
#include <QColorSpace>
#include <QCoreApplication>
#include <QCryptographicHash>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QImageReader>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QPointer>
#include <QProcess>
#include <QRunnable>
#include <QStandardPaths>
#include <QStorageInfo>
#include <QThread>
#include <QTimer>
#include <QUrl>

#include <dirent.h>

using namespace MediaFiles;

static std::atomic<bool> s_thumbsPaused{false};

FileShares::FileShares(const Config *config, QObject *parent)
    : QObject(parent)
    , m_config(config)
{
    // Reads that hang on a dead server keep their thread: room for a few.
    m_pool.setMaxThreadCount(8);
}

FileShares::~FileShares()
{
    m_pool.clear();
    // Hung reads are not waited for (the process is exiting).
    m_pool.waitForDone(200);
}

QString FileShares::cacheDir()
{
    const QString dir = QStandardPaths::writableLocation(QStandardPaths::GenericCacheLocation)
        + QStringLiteral("/home-theatre-launcher/files");
    QDir().mkpath(dir);
    return dir;
}

void FileShares::setStatus(const QString &key, const QString &value)
{
    if (m_status.value(key).toString() == value)
        return;
    m_status.insert(key, value);
    Q_EMIT statusChanged();
}

void FileShares::check(const QString &appId, const QString &shareId)
{
    const ShareSpec *s = m_config->share(appId, shareId);
    if (!s)
        return;
    const QString key = appId + QLatin1Char('/') + shareId;
    const int gen = ++m_checks[key];
    if (m_status.value(key).toString() != QLatin1String("online"))
        setStatus(key, QStringLiteral("checking"));
    const QString path = s->path;
    const bool mounted = s->kind == QLatin1String("webdav");
    QPointer<FileShares> self(this);
    m_pool.start([self, key, gen, path, mounted] {
        bool ok = false;
        if (DIR *d = ::opendir(QFile::encodeName(path).constData())) {
            ok = ::readdir(d) != nullptr;
            ::closedir(d);
        }
        // A WebDAV share is a FUSE mount: an empty folder means it is not mounted.
        if (ok && mounted)
            ok = QDir::cleanPath(QStorageInfo(path).rootPath()) == QDir::cleanPath(path);
        QMetaObject::invokeMethod(qApp, [self, key, gen, ok] {
            if (self && self->m_checks.value(key) == gen)
                self->setStatus(key, ok ? QStringLiteral("online") : QStringLiteral("offline"));
        });
    });
    QTimer::singleShot(10000, this, [this, key, gen] {
        if (m_checks.value(key) == gen && m_status.value(key).toString() == QLatin1String("checking"))
            setStatus(key, QStringLiteral("offline"));
    });
}

// "IMG_2" before "IMG_10", ignoring case (no locale data needed).
static bool naturalLess(const QString &a, const QString &b)
{
    int i = 0, j = 0;
    while (i < a.size() && j < b.size()) {
        if (a.at(i).isDigit() && b.at(j).isDigit()) {
            int ei = i, ej = j;
            while (ei < a.size() && a.at(ei).isDigit()) ++ei;
            while (ej < b.size() && b.at(ej).isDigit()) ++ej;
            const QString na = a.mid(i, ei - i), nb = b.mid(j, ej - j);
            const QString ta = na.size() > 1 ? QString(na).remove(QRegularExpression(QStringLiteral("^0+(?=.)"))) : na;
            const QString tb = nb.size() > 1 ? QString(nb).remove(QRegularExpression(QStringLiteral("^0+(?=.)"))) : nb;
            if (ta.size() != tb.size())
                return ta.size() < tb.size();
            if (ta != tb)
                return ta < tb;
            i = ei;
            j = ej;
            continue;
        }
        const QChar ca = a.at(i).toLower(), cb = b.at(j).toLower();
        if (ca != cb)
            return ca < cb;
        ++i;
        ++j;
    }
    return a.size() - i < b.size() - j;
}

QVariantList FileShares::readFolder(const QString &path, bool *ok)
{
    QDir dir(path);
    const QFileInfoList all = dir.entryInfoList(QDir::Dirs | QDir::Files | QDir::NoDotAndDotDot, QDir::NoSort);
    if (ok)
        *ok = dir.exists();
    QList<QFileInfo> folders, files;
    QStringList names;
    for (const QFileInfo &fi : all) {
        if (fi.fileName().startsWith(QLatin1Char('.')) || fi.fileName().startsWith(QLatin1String("@eaDir"))
            || fi.fileName().startsWith(QLatin1Char('#')))
            continue;
        if (fi.isDir())
            folders << fi;
        else {
            files << fi;
            names << fi.fileName();
        }
    }
    const auto byName = [](const QFileInfo &a, const QFileInfo &b) { return naturalLess(a.fileName(), b.fileName()); };
    std::sort(folders.begin(), folders.end(), byName);
    std::sort(files.begin(), files.end(), byName);
    const QHash<QString, QString> pairs = livePairs(names);
    QSet<QString> pairedVideos;
    for (const QString &v : pairs)
        pairedVideos.insert(v);

    QVariantList out, media, other;
    for (const QFileInfo &fi : folders)
        out << QVariantMap{{"name", fi.fileName()}, {"path", fi.absoluteFilePath()}, {"kind", "folder"}};
    for (const QFileInfo &fi : files) {
        const QString name = fi.fileName();
        if (pairedVideos.contains(name))
            continue;
        const Kind kind = kindOf(name);
        QVariantMap e{{"name", name}, {"path", fi.absoluteFilePath()}, {"kind", kindName(kind)}};
        if (kind == Kind::Image) {
            if (pairs.contains(name)) {
                e.insert("live", true);
                e.insert("video", dir.absoluteFilePath(pairs.value(name)));
            } else if (isMotionPhoto(name)) {
                e.insert("live", true);
                e.insert("motion", true);
            }
        }
        const QDateTime d = dateFromName(name);
        e.insert("date", d.isValid() ? d.toMSecsSinceEpoch() : fi.lastModified().toMSecsSinceEpoch());
        (kind == Kind::Other ? other : media) << e;
    }
    return out + media + other;
}

int FileShares::list(const QString &path)
{
    const int request = ++m_request;
    QPointer<FileShares> self(this);
    m_pool.start([self, request, path] {
        bool ok = false;
        const QVariantList entries = readFolder(path, &ok);
        QMetaObject::invokeMethod(qApp, [self, request, path, entries, ok] {
            if (self)
                Q_EMIT self->listed(request, path, entries, ok);
        });
    });
    return request;
}

static QByteArray readHead(const QString &path, qint64 n)
{
    QFile f(path);
    if (!f.open(QIODevice::ReadOnly))
        return {};
    return f.read(n);
}

static QByteArray readTail(const QString &path, qint64 n)
{
    QFile f(path);
    if (!f.open(QIODevice::ReadOnly))
        return {};
    if (f.size() > n)
        f.seek(f.size() - n);
    return f.read(n);
}

void FileShares::describe(const QString &path)
{
    QPointer<FileShares> self(this);
    m_pool.start([self, path] {
        ThumbnailProvider::waitWhilePaused();
        QVariantMap info;
        const QFileInfo fi(path);
        info.insert("bytes", fi.size());
        const Kind kind = kindOf(fi.fileName());
        QDateTime taken;
        if (kind == Kind::Image) {
            const Exif e = exif(readHead(path, 256 * 1024));
            taken = e.taken;
            info.insert("camera", e.camera);
            QImageReader r(path);
            r.setAutoTransform(true);
            QSize size = r.size();
            if (size.isValid() && (r.transformation() & QImageIOHandler::TransformationRotate90))
                size.transpose();
            if (size.isValid())
                info.insert("size", QStringLiteral("%1 × %2").arg(size.width()).arg(size.height()));
            const QString ext = fi.suffix().toUpper();
            info.insert("format", ext == QLatin1String("JPG") ? QStringLiteral("JPEG") : ext);
        } else if (kind == Kind::Video) {
            taken = movieDate(readHead(path, 128 * 1024));
            if (!taken.isValid())
                taken = movieDate(readTail(path, 512 * 1024));
            info.insert("format", fi.suffix().toUpper());
        }
        if (!taken.isValid())
            taken = dateFromName(fi.fileName());
        // Unknown: the viewer keeps the date the gallery gave it (from the folder).
        if (taken.isValid())
            info.insert("taken", taken.toMSecsSinceEpoch());
        QMetaObject::invokeMethod(qApp, [self, path, info] {
            if (self)
                Q_EMIT self->described(path, info);
        });
    });
}

void FileShares::prepareMotion(const QString &path)
{
    QPointer<FileShares> self(this);
    m_pool.start([self, path] {
        QString url;
        const QFileInfo fi(path);
        const QByteArray key = QCryptographicHash::hash(
            (path + QString::number(fi.size()) + QString::number(fi.lastModified().toSecsSinceEpoch())).toUtf8(),
            QCryptographicHash::Sha1).toHex();
        const QString dir = cacheDir() + QStringLiteral("/motion");
        QDir().mkpath(dir);
        const QString out = dir + QLatin1Char('/') + QString::fromLatin1(key) + QStringLiteral(".mp4");
        if (QFileInfo::exists(out)) {
            url = QUrl::fromLocalFile(out).toString();
        } else {
            QFile f(path);
            if (f.open(QIODevice::ReadOnly) && f.size() < 200 * 1024 * 1024) {
                const QByteArray all = f.readAll();
                // Skip the JPEG's own boxes: look in the second half first, then everywhere.
                qint64 at = motionVideoOffset(all.mid(all.size() / 3), all.size() / 3);
                if (at < 0)
                    at = motionVideoOffset(all);
                QFile o(out);
                if (at > 0 && o.open(QIODevice::WriteOnly)) {
                    o.write(all.constData() + at, all.size() - at);
                    o.close();
                    url = QUrl::fromLocalFile(out).toString();
                }
            }
        }
        QMetaObject::invokeMethod(qApp, [self, path, url] {
            if (self)
                Q_EMIT self->motionReady(path, url);
        });
    });
}

QStringList FileShares::covers(const QString &appId, const QString &shareId) const
{
    QFile f(cacheDir() + QStringLiteral("/%1-%2.json").arg(appId, shareId));
    if (!f.open(QIODevice::ReadOnly))
        return {};
    const QJsonArray items = QJsonDocument::fromJson(f.readAll()).object().value("items").toArray();
    QStringList out;
    // Newest first in the cache: the first pictures are the latest.
    for (const auto &v : items) {
        const QJsonObject o = v.toObject();
        if (o.value("k").toString() == QLatin1String("image"))
            out << thumb(o.value("p").toString());
        if (out.size() == 4)
            break;
    }
    return out;
}

QString FileShares::thumb(const QString &path) const
{
    return QStringLiteral("image://thumb/") + QString::fromLatin1(QUrl::toPercentEncoding(path));
}

QString FileShares::photo(const QString &path) const
{
    return QStringLiteral("image://photo/") + QString::fromLatin1(QUrl::toPercentEncoding(path));
}

QString FileShares::fileUrl(const QString &path) const
{
    return QUrl::fromLocalFile(path).toString();
}

QString FileShares::relative(const QString &appId, const QString &shareId, const QString &path) const
{
    const ShareSpec *s = m_config->share(appId, shareId);
    if (!s)
        return path;
    QString rel = QDir(s->path).relativeFilePath(path);
    if (rel == QLatin1String("."))
        return s->label;
    return rel.split(QLatin1Char('/'), Qt::SkipEmptyParts).join(QStringLiteral(" / "));
}

// ------------------------------------------------------------------ pictures
// Plain 8-bit sRGB: what every renderer can show.
static QImage forScreen(QImage img)
{
    if (img.isNull())
        return img;
    if (img.colorSpace().isValid() && img.colorSpace() != QColorSpace(QColorSpace::SRgb))
        img.convertToColorSpace(QColorSpace(QColorSpace::SRgb));
    return img.convertToFormat(img.hasAlphaChannel() ? QImage::Format_ARGB32_Premultiplied : QImage::Format_RGB32);
}

QImage PhotoProvider::load(const QString &path, QSize bound)
{
    QImageReader r(path);
    r.setAutoTransform(true);
    QSize raw = r.size();
    if (bound.isEmpty())
        bound = QSize(1920, 1080);
    // The scaled size applies before rotation.
    if (r.transformation() & QImageIOHandler::TransformationRotate90)
        bound.transpose();
    if (raw.isValid() && (raw.width() > bound.width() || raw.height() > bound.height())
        && r.supportsOption(QImageIOHandler::ScaledSize))
        r.setScaledSize(raw.scaled(bound, Qt::KeepAspectRatio));
    QImage img = r.read();
    if (img.isNull())
        return img;
    if (r.transformation() & QImageIOHandler::TransformationRotate90)
        bound.transpose();
    if (img.width() > bound.width() || img.height() > bound.height())
        img = img.scaled(bound, Qt::KeepAspectRatio, Qt::SmoothTransformation);
    return forScreen(img);
}

namespace {
class PhotoResponse : public QQuickImageResponse, public QRunnable
{
public:
    PhotoResponse(QString path, QSize size) : m_path(std::move(path)), m_size(size) { setAutoDelete(false); }
    void run() override
    {
        ThumbnailProvider::waitWhilePaused();
        m_image = PhotoProvider::load(m_path, m_size);
        Q_EMIT finished();
    }
    QQuickTextureFactory *textureFactory() const override { return QQuickTextureFactory::textureFactoryForImage(m_image); }

private:
    QString m_path;
    QSize m_size;
    QImage m_image;
};
} // namespace

PhotoProvider::PhotoProvider() { m_pool.setMaxThreadCount(2); }

PhotoProvider::~PhotoProvider()
{
    m_pool.clear();
    m_pool.waitForDone(500);
}

QQuickImageResponse *PhotoProvider::requestImageResponse(const QString &id, const QSize &requestedSize)
{
    auto *r = new PhotoResponse(QUrl::fromPercentEncoding(id.toLatin1()), requestedSize);
    m_pool.start(r, ++m_priority);
    return r;
}

// ------------------------------------------------------------------ thumbnails
namespace {
class ThumbResponse : public QQuickImageResponse, public QRunnable
{
public:
    ThumbResponse(QString path, QString ffmpeg)
        : m_path(std::move(path)), m_ffmpeg(std::move(ffmpeg))
    {
        setAutoDelete(false);
    }
    void run() override
    {
        ThumbnailProvider::waitWhilePaused();
        // Scrolled past before its turn: skip the work.
        if (!m_cancelled)
            m_image = ThumbnailProvider::makeThumb(m_path, m_ffmpeg, FileShares::cacheDir() + QStringLiteral("/thumbs"));
        Q_EMIT finished();
    }
    void cancel() override { m_cancelled = true; }
    QQuickTextureFactory *textureFactory() const override
    {
        return QQuickTextureFactory::textureFactoryForImage(m_image);
    }

private:
    QString m_path;
    QString m_ffmpeg;
    QImage m_image;
    std::atomic<bool> m_cancelled{false};
};
} // namespace

void ThumbnailProvider::setPaused(bool paused) { s_thumbsPaused = paused; }
bool ThumbnailProvider::paused() { return s_thumbsPaused; }
void ThumbnailProvider::waitWhilePaused()
{
    while (s_thumbsPaused)
        QThread::msleep(250);
}

ThumbnailProvider::ThumbnailProvider(QString ffmpeg)
    : m_ffmpeg(ffmpeg.isEmpty() ? QStringLiteral("ffmpeg") : std::move(ffmpeg))
{
    m_pool.setMaxThreadCount(2); // the TV has two cores; playback comes first
}

ThumbnailProvider::~ThumbnailProvider()
{
    m_pool.clear();
    m_pool.waitForDone(500);
}

QQuickImageResponse *ThumbnailProvider::requestImageResponse(const QString &id, const QSize &)
{
    auto *r = new ThumbResponse(QUrl::fromPercentEncoding(id.toLatin1()), m_ffmpeg);
    // Newest first: what is on screen now beats what was asked for earlier.
    m_pool.start(r, ++m_priority);
    return r;
}

QImage ThumbnailProvider::makeThumb(const QString &path, const QString &ffmpeg, const QString &cacheDir)
{
    constexpr int Long = 640;
    const QFileInfo fi(path);
    if (!fi.exists())
        return {};
    const QByteArray key = QCryptographicHash::hash(
        (path + QLatin1Char('|') + QString::number(fi.size()) + QLatin1Char('|')
         + QString::number(fi.lastModified().toSecsSinceEpoch())).toUtf8(),
        QCryptographicHash::Sha1).toHex();
    QDir().mkpath(cacheDir);
    const QString cached = cacheDir + QLatin1Char('/') + QString::fromLatin1(key) + QStringLiteral(".jpg");
    QImage img;
    if (img.load(cached))
        return img;

    if (kindOf(fi.fileName()) == Kind::Video) {
        // One frame through a pipe (the cache may be full); saved when there is room.
        for (const char *at : {"1", "0"}) {
            QProcess p;
            p.start(ffmpeg, {QStringLiteral("-v"), QStringLiteral("error"), QStringLiteral("-ss"), QLatin1String(at),
                             QStringLiteral("-i"), path, QStringLiteral("-frames:v"), QStringLiteral("1"),
                             QStringLiteral("-vf"), QStringLiteral("scale=%1:-2").arg(Long), QStringLiteral("-f"),
                             QStringLiteral("image2pipe"), QStringLiteral("-c:v"), QStringLiteral("mjpeg"),
                             QStringLiteral("-")});
            if (!p.waitForFinished(60000))
                p.kill();
            if (img.loadFromData(p.readAllStandardOutput(), "JPG")) {
                img.save(cached, "JPG", 85);
                return img;
            }
        }
        return {};
    }

    QImageReader r(path);
    r.setAutoTransform(true);
    QSize s = r.size();
    if (s.isValid() && (s.width() > Long || s.height() > Long) && r.supportsOption(QImageIOHandler::ScaledSize)) {
        r.setScaledSize(s.scaled(Long, Long, Qt::KeepAspectRatio));
    }
    img = r.read();
    if (img.isNull())
        return {};
    if (img.width() > Long || img.height() > Long)
        img = img.scaled(Long, Long, Qt::KeepAspectRatio, Qt::SmoothTransformation);
    img = forScreen(img);
    img.save(cached, "JPG", 85);
    return img;
}
