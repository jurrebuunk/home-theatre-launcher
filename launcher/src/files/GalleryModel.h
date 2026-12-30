#pragma once

#include <QAbstractListModel>
#include <QDateTime>
#include <QPointer>
#include <QVariantList>

class FileShares;
struct ShareSpec;

// A share's gallery as rows for a ListView: a heading row per time section,
// then rows of `columns` pictures. The pictures come from the share's
// gallery folders, read in the background and kept in a small cache, so a
// gallery opens at once with what was there last time and then updates.
class GalleryModel : public QAbstractListModel
{
    Q_OBJECT
    Q_PROPERTY(QString appId READ appId WRITE setAppId NOTIFY sourceChanged)
    Q_PROPERTY(QString shareId READ shareId WRITE setShareId NOTIFY sourceChanged)
    // A folder instead of the configured gallery folders ("Gallery of this folder").
    Q_PROPERTY(QString folder READ folder WRITE setFolder NOTIFY sourceChanged)
    Q_PROPERTY(int columns READ columns WRITE setColumns NOTIFY layoutChanged)
    Q_PROPERTY(QString groupBy READ groupBy WRITE setGroupBy NOTIFY layoutChanged) // year | month | day | event
    Q_PROPERTY(bool newestFirst READ newestFirst WRITE setNewestFirst NOTIFY layoutChanged)
    Q_PROPERTY(bool videos READ videos WRITE setVideos NOTIFY layoutChanged)
    // Rail: [{title, row}]
    Q_PROPERTY(QVariantList sections READ sections NOTIFY layoutChanged)
    Q_PROPERTY(int itemCount READ itemCount NOTIFY layoutChanged)
    Q_PROPERTY(bool loading READ loading NOTIFY loadingChanged)
    // While true (the viewer is open) new results wait, so indexes stay put.
    Q_PROPERTY(bool hold READ hold WRITE setHold NOTIFY holdChanged)

public:
    enum Roles { HeaderRole = Qt::UserRole + 1, TitleRole, SubRole, ItemsRole, SectionRole };

    struct Item {
        QString path;
        QString video;      // Live Photo's MOV
        bool isVideo = false;
        bool live = false;
        bool motion = false;
        qint64 date = 0;    // ms since epoch, 0: undated
        int level = 0;      // 0 undated, 1 year, 2 month, 3 day
        QString title;      // event, from the folder name
    };

    explicit GalleryModel(QObject *parent = nullptr);
    static void setShares(FileShares *shares);

    QString appId() const { return m_appId; }
    QString shareId() const { return m_shareId; }
    QString folder() const { return m_folder; }
    int columns() const { return m_columns; }
    QString groupBy() const { return m_groupBy; }
    bool newestFirst() const { return m_newestFirst; }
    bool videos() const { return m_videos; }
    QVariantList sections() const { return m_sectionList; }
    int itemCount() const { return int(m_flat.size()); }
    bool loading() const { return m_loading; }
    bool hold() const { return m_hold; }
    void setHold(bool hold);
    void setAppId(const QString &v);
    void setShareId(const QString &v);
    void setFolder(const QString &v);
    void setColumns(int v);
    void setGroupBy(const QString &v);
    void setNewestFirst(bool v);
    void setVideos(bool v);

    int rowCount(const QModelIndex &parent = QModelIndex()) const override;
    QVariant data(const QModelIndex &index, int role) const override;
    QHash<int, QByteArray> roleNames() const override;

    // Flat index (display order) → {path, kind, live, video, motion, date, title, section}
    Q_INVOKABLE QVariantMap item(int index) const;
    Q_INVOKABLE int rowOf(int index) const;
    // Where a picture is now (the order changes when dates come in); -1 when gone.
    Q_INVOKABLE int indexOf(const QString &path) const;
    // The picture a row up (-1) or down (+1) from `index`, same column where it can.
    Q_INVOKABLE int step(int index, int rows) const;
    // The first picture of a time section.
    Q_INVOKABLE int firstOf(int section) const;
    Q_INVOKABLE void reload();

    // Worker side, also used by tests.
    // readHeaders false: only folder and file names (and dates read before),
    // quick even on a slow share; true also reads EXIF / movie dates.
    static QList<Item> scan(const ShareSpec &share, const QString &onlyFolder, QHash<QString, QVariantMap> *dates,
                            bool readHeaders = true);
    static void group(QList<Item> items, const QString &by, bool newestFirst, bool videos,
                      QList<Item> *flat, QList<QPair<QString, QString>> *headers, QList<int> *firsts);

Q_SIGNALS:
    void sourceChanged();
    void layoutChanged();
    void loadingChanged();
    void holdChanged();

private:
    struct Row {
        bool header = false;
        QString title;
        QString sub;
        int section = 0;
        int first = 0; // flat index of the first item
        int count = 0;
    };
    void restart();
    void setItems(const QList<Item> &items);
    void rebuild();
    QString cacheFile() const;
    QVariantMap itemMap(int i) const;

    QString m_appId, m_shareId, m_folder;
    int m_columns = 5;
    QString m_groupBy = QStringLiteral("month");
    bool m_newestFirst = true;
    bool m_videos = true;
    bool m_loading = false;
    bool m_hold = false;
    bool m_hasPending = false;
    QList<Item> m_pending;
    int m_generation = 0;
    QList<Item> m_items;
    QList<Item> m_flat;
    QList<int> m_sectionOf;
    QList<Row> m_rows;
    QVariantList m_sectionList;
};
