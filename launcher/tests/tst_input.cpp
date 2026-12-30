#include "Config.h"
#include "bluetooth/BluetoothManager.h"
#include "bluetooth/DeviceModel.h"
#include "input/InputRouter.h"
#include "lifecycle/SystemdBackend.h"

#include <QDir>
#include <QFile>
#include <QSignalSpy>
#include <QTemporaryDir>
#include <QTest>
#include <linux/input-event-codes.h>

class TestInput : public QObject
{
    Q_OBJECT
private Q_SLOTS:
    // DualSense: hid_playstation reports the battery as a power supply, not over BlueZ.
    void kernelBatteries()
    {
        QCOMPARE(BluetoothManager::kernelCapacity("73\n", ""), 73);
        QCOMPARE(BluetoothManager::kernelCapacity("", "Low\n"), 20);
        QCOMPARE(BluetoothManager::kernelCapacity("", ""), -1);
        QCOMPARE(BluetoothManager::uniqFromUevent("HID_ID=0005:0000054C:00000CE6\nHID_UNIQ=a0:ab:51:5f:0c:4e\n"),
                 QStringLiteral("A0:AB:51:5F:0C:4E"));

        QTemporaryDir dir;
        const QString ps = dir.filePath("ps-controller-battery-a0:ab:51:5f:0c:4e");
        QDir().mkpath(ps + "/device");
        auto write = [](const QString &f, const QByteArray &v) { QFile o(f); QVERIFY(o.open(QIODevice::WriteOnly)); o.write(v); };
        write(ps + "/scope", "Device\n");
        write(ps + "/capacity", "15\n");
        write(ps + "/device/uevent", "HID_NAME=DualSense Wireless Controller\nHID_UNIQ=a0:ab:51:5f:0c:4e\n");
        QDir().mkpath(dir.filePath("BAT0"));
        write(dir.filePath("BAT0/scope"), "System\n");

        Config config;
        BluetoothManager bt(&config, true);
        bt.setPowerSupplyDir(dir.path());
        bt.addTestDevice("/org/bluez/hci0/dev_A0_AB_51_5F_0C_4E",
                         {{"Address", "A0:AB:51:5F:0C:4E"}, {"Name", "DualSense"}, {"Connected", true}});
        QSignalSpy spy(&bt, &BluetoothManager::batteryChanged);
        bt.pollKernelBatteries();
        QCOMPARE(spy.count(), 1);
        QCOMPARE(spy.at(0).at(1).toInt(), 15);
        QCOMPARE(bt.batteryForAddress("a0:ab:51:5f:0c:4e"), 15);
        bt.pollKernelBatteries(); // unchanged: no new signal
        QCOMPARE(spy.count(), 1);
    }
    void classify()
    {
        QCOMPARE(InputRouter::classify(true, false, false), InputRouter::Kind::Gamepad);
        QCOMPARE(InputRouter::classify(false, true, true), InputRouter::Kind::Keyboard);
        QCOMPARE(InputRouter::classify(false, false, true), InputRouter::Kind::Remote);
        QCOMPARE(InputRouter::classify(false, false, false), InputRouter::Kind::Ignored);
    }
    void vendorGlyphs()
    {
        QCOMPARE(InputRouter::glyphsForVendor(0x045e, "xbox"), QStringLiteral("xbox"));
        QCOMPARE(InputRouter::glyphsForVendor(0x054c, "xbox"), QStringLiteral("playstation"));
        QCOMPARE(InputRouter::glyphsForVendor(0x1234, "playstation"), QStringLiteral("playstation"));
        QCOMPARE(InputRouter::glyphsForVendor(0x1234, "keyboard"), QStringLiteral("xbox"));
    }
    void wiiRemote()
    {
        QVERIFY(InputRouter::isWiiRemote("Nintendo Wii Remote"));
        QVERIFY(InputRouter::isWiiRemote("Nintendo Wii Remote Classic Controller"));
        QVERIFY(!InputRouter::isWiiRemote("Nintendo Switch Pro Controller"));
    }
    void customDevices()
    {
        const QVariantList devices{
            QVariantMap{{"id", "air"}, {"vendor", "1915"}, {"product", "1025"}},
            QVariantMap{{"id", "named"}, {"name", "media remote"}},
        };
        QCOMPARE(InputRouter::customDevice(devices, 0x1915, 0x1025, "XING WEI 2.4G"), QStringLiteral("air"));
        QCOMPARE(InputRouter::customDevice(devices, 0x1915, 0x1026, "x"), QString());
        QCOMPARE(InputRouter::customDevice(devices, 0x1234, 0x1, "Some Media Remote Keys"), QStringLiteral("named"));
        QCOMPARE(InputRouter::customDevice({}, 0x1915, 0x1025, "x"), QString());
    }
    void stick()
    {
        QCOMPARE(InputRouter::axisDirection(0.1, -0.2, 0.5), int(InputRouter::None));
        QCOMPARE(InputRouter::axisDirection(-0.9, 0.2, 0.5), int(InputRouter::Left));
        QCOMPARE(InputRouter::axisDirection(0.3, 0.8, 0.5), int(InputRouter::Down));
        QCOMPARE(InputRouter::axisDirection(0.2, -0.6, 0.5), int(InputRouter::Up));
    }
    void controllerUse()
    {
        QVERIFY(InputRouter::isUse(EV_KEY, BTN_SOUTH, 1, 0, 0.5));
        QVERIFY(!InputRouter::isUse(EV_KEY, BTN_SOUTH, 0, 0, 0.5)); // release
        QVERIFY(InputRouter::isUse(EV_ABS, ABS_RX, 0, -0.8, 0.5));
        QVERIFY(!InputRouter::isUse(EV_ABS, ABS_X, 0, 0.1, 0.5)); // stick noise
        QVERIFY(InputRouter::isUse(EV_ABS, ABS_HAT0Y, -1, -1, 0.5));
        QVERIFY(InputRouter::isUse(EV_ABS, ABS_RZ, 200, 0.6, 0.5));
        QVERIFY(!InputRouter::isUse(EV_ABS, ABS_Z, 10, -0.9, 0.5)); // trigger at rest
        QVERIFY(!InputRouter::isUse(EV_ABS, ABS_MT_POSITION_X, 300, 0.9, 0.5)); // touchpad, gyro, …
    }
    void overlayCombos()
    {
        const auto combos = InputRouter::parseCombos({"BTN_MODE", "BTN_SELECT+BTN_START", "NOPE", "KEY_F1+NOPE"});
        QCOMPARE(combos.size(), 2);
        QCOMPARE(combos.at(0).size(), 1);
        QCOMPARE(combos.at(1).size(), 2);
    }
    void deviceKinds()
    {
        QCOMPARE(DeviceModel::kindForIcon("input-gaming", "DualSense"), QStringLiteral("gamepad"));
        QCOMPARE(DeviceModel::kindForIcon("input-keyboard", "Media Remote"), QStringLiteral("remote"));
        QCOMPARE(DeviceModel::kindForIcon("audio-headphones", "x"), QStringLiteral("headphones"));
        QCOMPARE(DeviceModel::kindForIcon("audio-card", "Soundbar"), QStringLiteral("speaker"));
        QCOMPARE(DeviceModel::kindForIcon("", "x"), QStringLiteral("device"));
    }
    void unitPathEscaping()
    {
        QCOMPARE(SystemdBackend::unitPath("htl-app-moonlight.service"),
                 QStringLiteral("/org/freedesktop/systemd1/unit/htl_2dapp_2dmoonlight_2eservice"));
        QCOMPARE(SystemdBackend::unitPath("waydroid-container.service"),
                 QStringLiteral("/org/freedesktop/systemd1/unit/waydroid_2dcontainer_2eservice"));
    }
};

QTEST_GUILESS_MAIN(TestInput)
#include "tst_input.moc"
