#include "Config.h"
#include "library/GameInfo.h"

#include <QFile>
#include <QImage>
#include <QTemporaryDir>
#include <QTest>
#include <QUrl>

class TestGameInfo : public QObject
{
    Q_OBJECT
private Q_SLOTS:
    void disabledByDefault()
    {
        const Config config;
        GameInfo info(&config, false);
        QVERIFY(!info.enabled());
        QVERIFY(info.info("stream", "Portal 2").isEmpty());
    }

    void discId_data()
    {
        QTest::addColumn<QByteArray>("header");
        QTest::addColumn<QString>("expected");
        QTest::newRow("iso") << QByteArray("RMCP01") << QStringLiteral("RMCP01");
        QTest::newRow("wbfs") << (QByteArray("WBFS") + QByteArray(0x200 - 4, '\0') + "RMCE01")
                             << QStringLiteral("RMCE01");
        QTest::newRow("rvz") << (QByteArray("RVZ\x01") + QByteArray(0x58 - 4, '\0') + "SUPP01")
                            << QStringLiteral("SUPP01");
        QTest::newRow("wia") << (QByteArray("WIA\x01") + QByteArray(0x58 - 4, '\0') + "RMCP01")
                            << QStringLiteral("RMCP01");
        QTest::newRow("invalid") << QByteArray("WBFS") << QString();
    }

    void discId()
    {
        QFETCH(QByteArray, header);
        QFETCH(QString, expected);
        QTemporaryDir tmp;
        QVERIFY(tmp.isValid());
        QFile disc(tmp.filePath("game"));
        QVERIFY(disc.open(QIODevice::WriteOnly));
        QCOMPARE(disc.write(header), header.size());
        disc.close();
        QCOMPARE(GameInfo::gameId(disc.fileName()), expected);
    }

    void moonlightShortcuts()
    {
        Config config;
        QVERIFY(config.loadJson(R"({"version":1,"apps":[],"behavior":{"scraper":{"enable":true}}})"));
        GameInfo info(&config, false);
        QVERIFY(info.info("stream", "Desktop").value("description").toString().contains("desktop"));
        QVERIFY(info.info("stream", "Steam Big Picture").value("description").toString().contains("Steam"));
    }

    void liveProviders()
    {
        if (!qEnvironmentVariableIsSet("HTL_TEST_LIVE_SCRAPER"))
            QSKIP("Set HTL_TEST_LIVE_SCRAPER=1 to contact Steam, Wikipedia and GameTDB");

        QTemporaryDir tmp;
        QVERIFY(tmp.isValid());
        qputenv("XDG_CACHE_HOME", tmp.path().toUtf8());
        QFile disc(tmp.filePath("Mario Kart Wii (Europe).iso"));
        QVERIFY(disc.open(QIODevice::WriteOnly));
        QCOMPARE(disc.write("RMCP01"), 6);
        disc.close();

        Config config;
        QVERIFY(config.loadJson(R"({"version":1,"apps":[],"behavior":{"scraper":{"enable":true}}})"));
        GameInfo info(&config, false);
        QVERIFY(info.enabled());
        QVERIFY(info.info("stream", "Portal 2").value("description").toString().isEmpty());
        QVERIFY(info.info("stream", "Grand Theft Auto VI").value("description").toString().isEmpty());
        QVERIFY(info.info("wii", "Mario Kart Wii", disc.fileName()).value("description").toString().isEmpty());
        QTRY_COMPARE_WITH_TIMEOUT(info.revision(), 3, 120000);

        GameInfo cached(&config, false);
        const QVariantMap stream = cached.info("stream", "Portal 2");
        const QVariantMap wii = cached.info("wii", "Mario Kart Wii", disc.fileName());
        QVERIFY(!stream.value("description").toString().isEmpty());
        QVERIFY(!QImage(QUrl(stream.value("hero").toString()).toLocalFile()).isNull());
        QVERIFY(!cached.info("stream", "Grand Theft Auto VI").value("description").toString().isEmpty());
        QVERIFY(!wii.value("description").toString().isEmpty());
        QVERIFY(!QImage(QUrl(wii.value("art").toString()).toLocalFile()).isNull());
    }
};

QTEST_MAIN(TestGameInfo)
#include "tst_gameinfo.moc"
