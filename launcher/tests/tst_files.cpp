#include "Config.h"
#include "files/FileShares.h"
#include "files/GalleryModel.h"
#include "files/MediaFiles.h"

#include <QDir>
#include <QFile>
#include <QImage>
#include <QTemporaryDir>
#include <QTest>
#include <QtEndian>

using namespace MediaFiles;

static void touch(const QString &path, const QByteArray &data = "x")
{
    QDir().mkpath(QFileInfo(path).absolutePath());
    QFile f(path);
    QVERIFY(f.open(QIODevice::WriteOnly));
    f.write(data);
}

// A JPEG-style APP1 block with DateTimeOriginal and a camera model.
static QByteArray exifBlock(const QByteArray &when, const QByteArray &model)
{
    QByteArray t("II*\0", 4);
    auto u16 = [&t](quint16 v) { char b[2]; qToLittleEndian(v, b); t.append(b, 2); };
    auto u32 = [&t](quint32 v) { char b[4]; qToLittleEndian(v, b); t.append(b, 4); };
    u32(8);                       // IFD0 at 8
    u16(2);                       // two entries
    const quint32 modelAt = 8 + 2 + 2 * 12 + 4;
    const quint32 subAt = modelAt + quint32(model.size() + 1);
    u16(0x0110); u16(2); u32(quint32(model.size() + 1)); u32(modelAt);
    u16(0x8769); u16(4); u32(1); u32(subAt);
    u32(0);
    t.append(model).append('\0');
    u16(1);
    u16(0x9003); u16(2); u32(20); u32(subAt + 2 + 12 + 4);
    u32(0);
    t.append(when).append('\0');
    return QByteArray("\xff\xd8\xff\xe1\x00\x00", 6) + QByteArray("Exif\0\0", 6) + t;
}

class TestFiles : public QObject
{
    Q_OBJECT
private Q_SLOTS:
    void kinds()
    {
        QCOMPARE(kindOf("IMG_0412.HEIC"), Kind::Image);
        QCOMPARE(kindOf("DSC_1022.ARW"), Kind::Image);
        QCOMPARE(kindOf("photo.jxl"), Kind::Image);
        QCOMPARE(kindOf("IMG_0415.MOV"), Kind::Video);
        QCOMPARE(kindOf("drone.mkv"), Kind::Video);
        QCOMPARE(kindOf("route.gpx"), Kind::Other);
        QCOMPARE(kindOf("README"), Kind::Other);
        QVERIFY(isMotionPhoto("PXL_20240603_184412.MP.jpg"));
        QVERIFY(isMotionPhoto("MVIMG_20190101_101010.jpg"));
        QVERIFY(!isMotionPhoto("IMG_0001.jpg"));
    }
    void livePhotosPairByName()
    {
        const auto pairs = livePairs({"IMG_0412.HEIC", "IMG_0412.MOV", "IMG_0413.JPG", "IMG_0414.jpg", "img_0414.mov",
                                      "clip.mp4"});
        QCOMPARE(pairs.value("IMG_0412.HEIC"), QStringLiteral("IMG_0412.MOV"));
        QCOMPARE(pairs.value("IMG_0414.jpg"), QStringLiteral("img_0414.mov"));
        QVERIFY(!pairs.contains("IMG_0413.JPG"));
        QCOMPARE(pairs.size(), 2);
    }
    void datesFromNames()
    {
        QCOMPARE(dateFromName("PXL_20240603_184412.jpg"), QDateTime(QDate(2024, 6, 3), QTime(18, 44, 12)));
        QCOMPARE(dateFromName("IMG-20240603-WA0001.jpg").date(), QDate(2024, 6, 3));
        QCOMPARE(dateFromName("2024-06-03 18.44.12.jpg"), QDateTime(QDate(2024, 6, 3), QTime(18, 44, 12)));
        QCOMPARE(dateFromName("Screenshot_2023-11-05-09-30-00.png").date(), QDate(2023, 11, 5));
        QVERIFY(!dateFromName("IMG_0412.HEIC").isValid());
        QVERIFY(!dateFromName("2023-01_screenshot4.png").isValid());
        QCOMPARE(monthFromFileName("2023-01_screenshot4.png"), QDate(2023, 1, 1));
        QCOMPARE(yearFromFileName("2024_Snapchat-1005970793.jpg"), 2024);
        QCOMPARE(yearFromFileName("IMG_2024.jpg"), 0);
        QCOMPARE(dateFromName("2008-08-11_11-27-24_IMG_0035.jpg"), QDateTime(QDate(2008, 8, 11), QTime(11, 27, 24)));
        QVERIFY(!dateFromName("DSC_20249999.jpg").isValid());
    }
    void exifDate()
    {
        const Exif e = exif(exifBlock("2024:08:12 19:42:05", "iPhone 15 Pro"));
        QCOMPARE(e.taken, QDateTime(QDate(2024, 8, 12), QTime(19, 42, 5)));
        QCOMPARE(e.camera, QStringLiteral("iPhone 15 Pro"));
        QVERIFY(!exif("no exif here").taken.isValid());
    }
    void movieDates()
    {
        QByteArray mvhd("....mvhd", 8);
        mvhd.append(char(0)).append(QByteArray(3, 0));
        char b[4];
        qToBigEndian<quint32>(quint32(2082844800LL + QDateTime(QDate(2024, 8, 13), QTime(9, 30), QTimeZone::UTC).toSecsSinceEpoch()), b);
        mvhd.append(b, 4);
        QCOMPARE(movieDate(mvhd).toUTC(), QDateTime(QDate(2024, 8, 13), QTime(9, 30), QTimeZone::UTC));
        QByteArray motion = QByteArray("\xff\xd8 jpeg bytes ", 14) + QByteArray("\0\0\0\x18" "ftypmp42", 12) + "rest";
        QCOMPARE(motionVideoOffset(motion), qint64(14));
    }
    void sectionPatterns_data()
    {
        QTest::addColumn<QString>("folders");
        QTest::addColumn<int>("year");
        QTest::addColumn<int>("month");
        QTest::addColumn<int>("day");
        QTest::addColumn<QString>("title");
        QTest::newRow("full") << "2024/2024-08-12 Texel" << 2024 << 8 << 12 << "Texel";
        QTest::newRow("month name") << "2023/11 November" << 2023 << 11 << 0 << "";
        QTest::newRow("year title") << "2019/Kerst" << 2019 << 0 << 0 << "Kerst";
        QTest::newRow("title year") << "Norway 2022" << 2022 << 0 << 0 << "Norway";
        QTest::newRow("underscores") << "2024/2024_06_01_Garden" << 2024 << 6 << 1 << "Garden";
        QTest::newRow("deeper") << "2024/2024-08-12 Texel/raw" << 2024 << 8 << 12 << "Texel";
    }
    void sectionPatterns()
    {
        QFETCH(QString, folders);
        QFETCH(int, year);
        QFETCH(int, month);
        QFETCH(int, day);
        QFETCH(QString, title);
        const QStringList patterns{"{year}/{year}-{month}-{day} {title}", "{year}/{month} {any}", "{year}/{title}",
                                   "{title} {year}"};
        const Section s = matchPatterns(patterns, folders.split('/'));
        QVERIFY(s.ok);
        QCOMPARE(s.year, year);
        QCOMPARE(s.month, month);
        QCOMPARE(s.day, day);
        QCOMPARE(s.title, title);
    }
    // Erik's Synology: Afbeeldingen and Video's as they are on the NAS.
    void synologyLayout_data()
    {
        QTest::addColumn<QString>("folders");
        QTest::addColumn<int>("year");
        QTest::addColumn<int>("month");
        QTest::addColumn<QString>("title");
        QTest::newRow("year_month") << "2003/2003_10" << 2003 << 10 << "";
        QTest::newRow("event in month") << "2008/2008_07/Zwemvierdaagse 2008" << 2008 << 7 << "Zwemvierdaagse 2008";
        QTest::newRow("year/month") << "2018/06" << 2018 << 6 << "";
        QTest::newRow("year/title") << "2016/DVD Arendsen" << 2016 << 0 << "DVD Arendsen";
        QTest::newRow("year only") << "2026" << 2026 << 0 << "";
        QTest::newRow("range") << "1956-1960" << 1956 << 0 << "";
        QTest::newRow("camera") << "DCIM/Camera/2026/11" << 2026 << 11 << "";
        QTest::newRow("collection range") << "TIA/1991-1995" << 1991 << 0 << "";
    }
    void synologyLayout()
    {
        QFETCH(QString, folders);
        QFETCH(int, year);
        QFETCH(int, month);
        QFETCH(QString, title);
        const QStringList patterns{"{year}/{year}-{month}/{title}", "{year}/{year}-{month}", "{year}/{month}",
                                   "{year}/{title}", "{year}-{any}", "{year}", "**/{year}/{month}",
                                   "{any}/{year}-{any}"};
        const Section s = matchPatterns(patterns, folders.split('/'));
        QVERIFY(s.ok);
        QCOMPARE(s.year, year);
        QCOMPARE(s.month, month);
        QCOMPARE(s.title, title);
    }
    void yearOnlyFollowsTheYear()
    {
        auto item = [](const char *path, QDate d, int level) {
            GalleryModel::Item i;
            i.path = QString::fromLatin1(path);
            i.date = QDateTime(d, QTime(12, 0)).toMSecsSinceEpoch();
            i.level = level;
            return i;
        };
        const QList<GalleryModel::Item> items{item("a", QDate(2025, 1, 20), 3), item("b", QDate(2025, 1, 1), 1),
                                              item("c", QDate(2025, 1, 5), 3), item("d", QDate(2024, 12, 3), 3)};
        QList<GalleryModel::Item> flat;
        QList<QPair<QString, QString>> headers;
        QList<int> firsts;
        GalleryModel::group(items, "month", true, true, &flat, &headers, &firsts);
        QStringList titles;
        for (const auto &h : headers)
            titles << h.first;
        QCOMPARE(titles, (QStringList{"January 2025", "2025", "December 2024"}));
    }
    void patternMisses()
    {
        QVERIFY(!matchPattern("{year}/{title}", {"Scans"}).ok);
        QVERIFY(!matchPattern("{year}", {}).ok);
        QVERIFY(matchPattern("**/{year}", {"a", "b", "2021"}).ok);
        QCOMPARE(monthFromName("augustus"), 8);
        QCOMPARE(monthFromName("Okt"), 10);
        QCOMPARE(monthFromName("13"), 0);
    }
    void folderListing()
    {
        QTemporaryDir dir;
        touch(dir.filePath("b.txt"));
        touch(dir.filePath("IMG_2.HEIC"));
        touch(dir.filePath("IMG_2.MOV"));
        touch(dir.filePath("IMG_10.jpg"));
        touch(dir.filePath("Sub/x.jpg"));
        touch(dir.filePath(".hidden.jpg"));
        bool ok = false;
        const QVariantList e = FileShares::readFolder(dir.path(), &ok);
        QVERIFY(ok);
        QStringList names;
        for (const QVariant &v : e)
            names << v.toMap().value("name").toString();
        QCOMPARE(names, (QStringList{"Sub", "IMG_2.HEIC", "IMG_10.jpg", "b.txt"}));
        QVERIFY(e.at(1).toMap().value("live").toBool());
        QVERIFY(e.at(1).toMap().value("video").toString().endsWith("IMG_2.MOV"));
        QCOMPARE(e.at(3).toMap().value("kind").toString(), QStringLiteral("other"));
    }
    void galleryScanAndGroups()
    {
        QTemporaryDir dir;
        touch(dir.filePath("Gallery/2024/2024-08-12 Texel/IMG_0412.HEIC"));
        touch(dir.filePath("Gallery/2024/2024-08-12 Texel/IMG_0412.MOV"));
        touch(dir.filePath("Gallery/2024/2024-08-12 Texel/notes.txt"));
        touch(dir.filePath("Gallery/2024/2024-08-12 Texel/raw/IMG_0412.dng"));
        touch(dir.filePath("Gallery/PXL_20240603_184412.jpg"));
        touch(dir.filePath("Gallery/2019/Kerst/IMG_7731.jpg"));
        touch(dir.filePath("Gallery/Scans/scan-001.jpg"));
        touch(dir.filePath("Gallery/Scans/clip.mp4"));
        touch(dir.filePath("Elsewhere/other.jpg"));
        ShareSpec s;
        s.id = "photos";
        s.path = dir.path();
        s.gallery = true;
        s.folders = {GalleryFolder{"Gallery", true, {"**/raw"}}};
        s.patterns = {"{year}/{year}-{month}-{day} {title}", "{year}/{title}"};
        QHash<QString, QVariantMap> dates;
        const auto items = GalleryModel::scan(s, QString(), &dates);
        QCOMPARE(items.size(), 5); // MOV folded into the HEIC, raw excluded, txt and Elsewhere left out

        QList<GalleryModel::Item> flat;
        QList<QPair<QString, QString>> headers;
        QList<int> firsts;
        GalleryModel::group(items, "month", true, true, &flat, &headers, &firsts);
        QStringList titles;
        for (const auto &h : headers)
            titles << h.first;
        QCOMPARE(titles, (QStringList{"August 2024", "June 2024", "2019", "Undated"}));
        QCOMPARE(headers.at(0).second, QStringLiteral(" · Texel"));
        QVERIFY(flat.at(0).live);

        flat.clear(); headers.clear(); firsts.clear();
        GalleryModel::group(items, "event", true, false, &flat, &headers, &firsts);
        titles.clear();
        for (const auto &h : headers)
            titles << h.first;
        QCOMPARE(titles, (QStringList{"Texel", "June 2024", "Kerst", "Undated"}));
        QCOMPARE(flat.size(), 4); // pictures only
    }
};

QTEST_MAIN(TestFiles)
#include "tst_files.moc"
