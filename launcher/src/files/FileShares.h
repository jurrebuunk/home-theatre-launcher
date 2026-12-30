#pragma once

#include "Config.h"

#include <QHash>
#include <QObject>
#include <QQuickAsyncImageProvider>
#include <QThreadPool>
#include <QVariantMap>

#include <atomic>

// The shares of Files apps (QML: Files). Everything that touches a share runs
// on worker threads: a dead server can hang a read, the UI never waits for it.
class FileShares : public QObject
{
    Q_OBJECT
    // "<app>/<share>" → "checking" | "online" | "offline"
    Q_PROPERTY(QVariantMap status READ status NOTIFY statusChanged)

public:
    explicit FileShares(const Config *config, QObject *parent = nullptr);
    ~FileShares() override;

    QVariantMap status() const { return m_status; }
    const Config *config() const { return m_config; }
    QThreadPool *pool() { return &m_pool; }
    static QString cacheDir();

    // Is the share there? Offline after 10 s without an answer.
    Q_INVOKABLE void check(const QString &appId, const QString &shareId);
    // A folder's entries, via listed(): folders first, then pictures and videos
    // (Live Photo videos folded into their still), then everything else.
    Q_INVOKABLE int list(const QString &path);
    // Taken, camera, size of one picture or video, via described().
    Q_INVOKABLE void describe(const QString &path);
    // The video inside a motion photo as a local file, via motionReady().
    Q_INVOKABLE void prepareMotion(const QString &path);
    // Up to four pictures of a share's gallery (from its last scan) for its card.
    Q_INVOKABLE QStringList covers(const QString &appId, const QString &shareId) const;
    Q_INVOKABLE QString thumb(const QString &path) const;
    Q_INVOKABLE QString photo(const QString &path) const;
    Q_INVOKABLE QString fileUrl(const QString &path) const;
    // A share's own folder name for paths below it: "Gallery / 2024".
    Q_INVOKABLE QString relative(const QString &appId, const QString &shareId, const QString &path) const;

    // Worker side (also unit tested): one folder's entries.
    static QVariantList readFolder(const QString &path, bool *ok);

Q_SIGNALS:
    void statusChanged();
    void listed(int request, const QString &path, const QVariantList &entries, bool ok);
    void described(const QString &path, const QVariantMap &info);
    void motionReady(const QString &path, const QString &url);

private:
    void setStatus(const QString &key, const QString &value);

    const Config *m_config;
    QThreadPool m_pool;
    QVariantMap m_status;
    QHash<QString, int> m_checks; // key → generation
    int m_request = 0;
};

// image://photo/<percent-encoded path>: a picture for the screen, decoded at
// the requested size (EXIF-rotated) and made plain 8-bit sRGB. HEIC from an
// iPhone decodes to wide-colour 10-bit, which the GPU renderer shows black.
class PhotoProvider : public QQuickAsyncImageProvider
{
public:
    PhotoProvider();
    ~PhotoProvider() override;
    QQuickImageResponse *requestImageResponse(const QString &id, const QSize &requestedSize) override;
    static QImage load(const QString &path, QSize bound);

private:
    QThreadPool m_pool;
    int m_priority = 0;
};

// image://thumb/<percent-encoded path>: a small picture of a photo or a video
// frame, cached on disk (keyed by path, size and date).
class ThumbnailProvider : public QQuickAsyncImageProvider
{
public:
    explicit ThumbnailProvider(QString ffmpeg = QString());
    ~ThumbnailProvider() override;
    QQuickImageResponse *requestImageResponse(const QString &id, const QSize &requestedSize) override;

    static QImage makeThumb(const QString &path, const QString &ffmpeg, const QString &cacheDir);
    // While an app (a video) is in front, all Files background work (thumbnails,
    // pictures, dates) waits: playback gets the CPU. waitWhilePaused() blocks a worker.
    static void setPaused(bool paused);
    static bool paused();
    static void waitWhilePaused();

private:
    QString m_ffmpeg;
    QThreadPool m_pool;
    int m_priority = 0;
};
