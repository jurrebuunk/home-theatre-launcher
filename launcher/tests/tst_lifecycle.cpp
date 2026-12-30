#include "Config.h"
#include "lifecycle/Fakes.h"
#include "lifecycle/LifecycleController.h"

#include <QFile>
#include <QSignalSpy>
#include <QTemporaryDir>
#include <QTest>

// Exercises the state machine against in-memory systemd/window/bus fakes.
class TestLifecycle : public QObject
{
    Q_OBJECT

    Config config;
    QTemporaryDir runtime; // session file of a running stream
    FakeUnitBackend *units = nullptr;
    FakeWindowSource *windows = nullptr;
    FakeNameSource *names = nullptr;
    LifecycleController *life = nullptr;

    static constexpr auto U = UnitBackend::User;
    static constexpr auto S = UnitBackend::System;

private Q_SLOTS:
    void initTestCase()
    {
        qputenv("XDG_RUNTIME_DIR", runtime.path().toUtf8());
        QVERIFY2(config.loadJson(R"({"version":1,"apps":[
            {"id":"stream","label":"Stream","command":["/bin/stream"],
             "ready":{"window":{"appId":"stream.app"}},"timeouts":{"start":1,"stop":1}},
            {"id":"android","label":"Android","command":["/bin/android","show"],
             "systemUnits":["container.service"],"stopCommand":["/bin/android-stop"],
             "ready":{"dbusName":"android.Session"},"exitWhen":{"windowClosed":false},
             "timeouts":{"start":1,"stop":1}},
            {"id":"plain","label":"Plain","command":["/bin/plain"],"timeouts":{"start":1,"stop":1}}
        ]})"),
                 qPrintable(config.errors().join('\n')));
    }

    void init()
    {
        units = new FakeUnitBackend(this);
        windows = new FakeWindowSource(this);
        names = new FakeNameSource(this);
        life = new LifecycleController(&config, units, windows, names, this);
    }
    void cleanup()
    {
        QFile::remove(runtime.path() + "/home-theatre-launcher-session.json");
        delete life;
        delete units;
        delete windows;
        delete names;
    }

    void happyPathWindowReadiness()
    {
        life->launch("stream");
        QCOMPARE(life->stateName(), QStringLiteral("launching"));
        QTRY_COMPARE(units->activeState(U, "htl-app-stream.service"), QStringLiteral("active"));
        // process is up, but no window yet → still launching
        QTest::qWait(20);
        QCOMPARE(life->stateName(), QStringLiteral("launching"));
        const quint32 w = windows->add("stream.app");
        QTRY_COMPARE(life->stateName(), QStringLiteral("running"));
        QCOMPARE(windows->activated, QList<quint32>{w});

        // closing the window ends the session and cleans up
        windows->remove(w);
        QTRY_COMPARE(life->stateName(), QStringLiteral("launcher"));
        QCOMPARE(units->activeState(U, "htl-app-stream.service"), QStringLiteral("inactive"));
    }

    void doubleActivationIgnored()
    {
        life->launch("stream");
        life->launch("stream");
        life->launch("plain");
        QTRY_COMPARE(units->activeState(U, "htl-app-stream.service"), QStringLiteral("active"));
        QTest::qWait(20);
        QCOMPARE(units->startedCount, 1);
        QCOMPARE(life->appId(), QStringLiteral("stream"));
    }

    void processOnlyReadinessAndCrash()
    {
        life->launch("plain");
        QTRY_COMPARE(life->stateName(), QStringLiteral("running"));
        units->setState(U, "htl-app-plain.service", "failed", 2, 11); // SIGSEGV
        QTRY_COMPARE(life->stateName(), QStringLiteral("launcher"));
    }

    void startTimeout()
    {
        life->launch("stream"); // never shows a window
        QTRY_COMPARE_WITH_TIMEOUT(life->stateName(), QStringLiteral("error"), 3000);
        QCOMPARE(life->errorKind(), QStringLiteral("start"));
        QVERIFY(life->errorDetails().contains("did not become ready"));
        QCOMPARE(units->activeState(U, "htl-app-stream.service"), QStringLiteral("inactive"));
        // Retry launches again
        life->retry();
        QCOMPARE(life->stateName(), QStringLiteral("launching"));
    }

    void exitDuringStartIsError()
    {
        life->launch("stream");
        QTRY_COMPARE(units->activeState(U, "htl-app-stream.service"), QStringLiteral("active"));
        units->setState(U, "htl-app-stream.service", "failed", 1, 3);
        QTRY_COMPARE(life->stateName(), QStringLiteral("error"));
        QVERIFY(life->errorDetails().contains("exited with status 3"));
        life->dismiss();
        QCOMPARE(life->stateName(), QStringLiteral("launcher"));
    }

    void unitFailsToStart()
    {
        units->failToStart.insert("htl-app-plain.service");
        life->launch("plain");
        QTRY_COMPARE(life->stateName(), QStringLiteral("error"));
        QCOMPARE(life->errorKind(), QStringLiteral("start"));
    }

    void homeWhileLaunchingAndRunning()
    {
        life->launch("stream");
        QTRY_COMPARE(units->activeState(U, "htl-app-stream.service"), QStringLiteral("active"));
        life->home();
        QCOMPARE(life->stateName(), QStringLiteral("closing"));
        QTRY_COMPARE(life->stateName(), QStringLiteral("launcher"));

        life->launch("stream");
        windows->add("stream.app");
        QTRY_COMPARE(life->stateName(), QStringLiteral("running"));
        life->home();
        QTRY_COMPARE(life->stateName(), QStringLiteral("launcher"));
        QCOMPARE(units->activeState(U, "htl-app-stream.service"), QStringLiteral("inactive"));
    }

    void systemUnitsAndStopCommand()
    {
        life->launch("android");
        QTRY_COMPARE(units->activeState(S, "container.service"), QStringLiteral("active"));
        QTRY_COMPARE(units->activeState(U, "htl-app-android.service"), QStringLiteral("active"));
        QCOMPARE(life->stateName(), QStringLiteral("launching"));
        names->set("android.Session", true);
        QTRY_COMPARE(life->stateName(), QStringLiteral("running"));

        // Home: stop command, app unit, system unit, verify bus name gone.
        life->home();
        QTest::qWait(50);
        QCOMPARE(life->stateName(), QStringLiteral("closing")); // session name still present
        names->set("android.Session", false);
        QTRY_COMPARE(life->stateName(), QStringLiteral("launcher"));
        QCOMPARE(units->activeState(S, "container.service"), QStringLiteral("inactive"));
        const QString log = units->log.join('\n');
        QVERIFY(log.indexOf("run /bin/android-stop") < log.indexOf("stop htl-app-android.service"));
        QVERIFY(log.indexOf("stop htl-app-android.service") < log.indexOf("stop container.service"));
    }

    // Moonlight swaps its Qt menu window for the SDL stream window: a window
    // that is replaced within the grace period does not end the session.
    void windowHandoffKeepsRunning()
    {
        life->launch("stream");
        const quint32 menu = windows->add("stream.app");
        QTRY_COMPARE(life->stateName(), QStringLiteral("running"));
        windows->remove(menu);
        QTest::qWait(LifecycleController::WindowHandoffMs / 4);
        windows->add("stream.app", "stream window");
        QTest::qWait(LifecycleController::WindowHandoffMs + 300);
        QCOMPARE(life->stateName(), QStringLiteral("running"));
        QCOMPARE(units->activeState(U, "htl-app-stream.service"), QStringLiteral("active"));
        // the process exiting still ends it
        units->setState(U, "htl-app-stream.service", "inactive");
        QTRY_COMPARE(life->stateName(), QStringLiteral("launcher"));
    }

    void busNameLossEndsSession()
    {
        life->launch("android");
        QTRY_COMPARE(units->activeState(U, "htl-app-android.service"), QStringLiteral("active"));
        names->set("android.Session", true);
        QTRY_COMPARE(life->stateName(), QStringLiteral("running"));
        names->set("android.Session", false);
        QTRY_COMPARE(life->stateName(), QStringLiteral("launcher"));
        QCOMPARE(units->activeState(S, "container.service"), QStringLiteral("inactive"));
    }

    void stuckStopBlocksLaunches()
    {
        units->ignoreStop.insert("htl-app-plain.service");
        life->launch("plain");
        QTRY_COMPARE(life->stateName(), QStringLiteral("running"));
        life->home();
        // stop budget = stop*2 + 5 s
        QTRY_COMPARE_WITH_TIMEOUT(life->stateName(), QStringLiteral("error"), 9000);
        QCOMPARE(life->errorKind(), QStringLiteral("stop"));
        QVERIFY(life->cleanupIncomplete());

        life->dismiss();
        QCOMPARE(life->stateName(), QStringLiteral("launcher"));
        life->launch("stream"); // blocked → shows the stop error again
        QCOMPARE(life->stateName(), QStringLiteral("error"));
        QCOMPARE(life->errorKind(), QStringLiteral("stop"));
        QCOMPARE(life->appId(), QStringLiteral("plain"));
        QCOMPARE(units->startedCount, 1);

        life->stopAgain(); // SIGKILL clears it
        QTRY_COMPARE(life->stateName(), QStringLiteral("launcher"));
        QVERIFY(!life->cleanupIncomplete());
        QVERIFY(units->log.join('\n').contains("kill htl-app-plain.service 9"));
    }

    void adoptionAfterRestart()
    {
        units->setState(U, "htl-app-plain.service", "active");
        units->setState(U, "htl-app-unknown.service", "active");
        units->setState(S, "container.service", "active");
        life->startup();
        QTRY_COMPARE(life->stateName(), QStringLiteral("running"));
        QCOMPARE(life->appId(), QStringLiteral("plain"));
        QTRY_COMPARE(units->activeState(U, "htl-app-unknown.service"), QStringLiteral("inactive"));
        units->setState(U, "htl-app-plain.service", "inactive");
        QTRY_COMPARE(life->stateName(), QStringLiteral("launcher"));
        // nothing running → stray system units of apps are stopped
        QTRY_COMPARE(units->activeState(S, "container.service"), QStringLiteral("inactive"));
    }

    void streamSession()
    {
        life->launchSession("plain", {"stream", "uuid-1", "Ember Coast"},
                            {{"host", "uuid-1"}, {"hostName", "Gaming PC"}, {"appName", "Ember Coast"}});
        QCOMPARE(life->appLabel(), QStringLiteral("Ember Coast"));
        QTRY_COMPARE(life->stateName(), QStringLiteral("running"));
        QVERIFY(units->log.contains("startTransient htl-app-plain.service /bin/plain stream uuid-1 Ember Coast"));
        QCOMPARE(life->session().value("hostName").toString(), QStringLiteral("Gaming PC"));

        // A restarted launcher still knows what is streaming.
        LifecycleController restarted(&config, units, windows, names);
        restarted.startup();
        QTRY_COMPARE(restarted.stateName(), QStringLiteral("running"));
        QCOMPARE(restarted.appLabel(), QStringLiteral("Ember Coast"));
        QCOMPARE(restarted.session().value("host").toString(), QStringLiteral("uuid-1"));

        life->home();
        QTRY_COMPARE(life->stateName(), QStringLiteral("launcher"));
        QVERIFY(life->session().isEmpty());
        QCOMPARE(life->appLabel(), QStringLiteral("Plain"));

        // A plain launch carries no session.
        life->launch("plain");
        QTRY_COMPARE(life->stateName(), QStringLiteral("running"));
        QVERIFY(life->session().isEmpty());
        QVERIFY(units->log.contains("startTransient htl-app-plain.service /bin/plain"));
    }

    void preStartHookFailure()
    {
        Config c;
        QVERIFY(c.loadJson(R"({"version":1,"apps":[{"id":"h","label":"H","command":["/bin/h"],
            "hooks":{"preStart":["/bin/fail"]}}]})"));
        LifecycleController l(&c, units, windows, names);
        units->failingCommands.insert("/bin/fail");
        l.launch("h");
        QTRY_COMPARE(l.stateName(), QStringLiteral("error"));
        QVERIFY(l.errorDetails().contains("preStart"));
        QCOMPARE(units->startedCount, 0);
    }

    // ------------------------------------------------------------ suspend

    void suspendResumeAndClose()
    {
        life->launch("stream");
        const quint32 w = windows->add("stream.app");
        QTRY_COMPARE(life->stateName(), QStringLiteral("running"));
        QVERIFY(life->canSuspend());
        QSignalSpy mute(life, &LifecycleController::muteRequested);

        life->goHome(); // Home suspends: the app keeps running
        QCOMPARE(life->stateName(), QStringLiteral("launcher"));
        QVERIFY(life->isSuspended("stream"));
        QCOMPARE(units->activeState(U, "htl-app-stream.service"), QStringLiteral("active"));
        QCOMPARE(mute.count(), 0); // whileSuspended defaults to play

        life->resume("stream");
        QCOMPARE(life->stateName(), QStringLiteral("running"));
        QVERIFY(!life->isSuspended("stream"));
        QCOMPARE(windows->activated.last(), w);

        life->suspend();
        life->closeSuspended("stream");
        QCOMPARE(life->stateName(), QStringLiteral("closing"));
        QTRY_COMPARE(life->stateName(), QStringLiteral("launcher"));
        QCOMPARE(units->activeState(U, "htl-app-stream.service"), QStringLiteral("inactive"));
        QVERIFY(life->suspendedVariant().isEmpty());
    }

    void launchingASuspendedAppResumesIt()
    {
        life->launch("plain");
        QTRY_COMPARE(life->stateName(), QStringLiteral("running"));
        life->suspend();
        life->launch("plain");
        QCOMPARE(life->stateName(), QStringLiteral("running"));
        QCOMPARE(units->startedCount, 1);
    }

    void suspendedAppExits()
    {
        life->launch("plain");
        QTRY_COMPARE(life->stateName(), QStringLiteral("running"));
        life->suspend();
        QSignalSpy exited(life, &LifecycleController::suspendedExited);
        units->setState(U, "htl-app-plain.service", "failed", 1, 1);
        Q_EMIT units->unitChanged(U, "htl-app-plain.service");
        QTRY_COMPARE(exited.count(), 1);
        QVERIFY(!life->isSuspended("plain"));
        QCOMPARE(life->stateName(), QStringLiteral("launcher"));
    }

    void suspendedSystemUnitsStayUp()
    {
        // Android suspended keeps its container; another app's close does not stop it.
        life->launch("android");
        QTRY_COMPARE(units->activeState(S, "container.service"), QStringLiteral("active"));
        names->set("android.Session", true);
        QTRY_COMPARE(life->stateName(), QStringLiteral("running"));
        life->suspend();
        life->launch("plain");
        QTRY_COMPARE(life->stateName(), QStringLiteral("running"));
        life->home();
        QTRY_COMPARE(life->stateName(), QStringLiteral("launcher"));
        QTest::qWait(50);
        QCOMPARE(units->activeState(S, "container.service"), QStringLiteral("active"));
        QCOMPARE(units->activeState(U, "htl-app-android.service"), QStringLiteral("active"));
    }

    void freezeAndMute()
    {
        Config c;
        QVERIFY(c.loadJson(R"({"version":1,"apps":[
            {"id":"emu","label":"Emu","command":["/bin/emu"],"suspend":{"whileSuspended":"freeze","exclusive":"game"}},
            {"id":"emu2","label":"Emu 2","command":["/bin/emu2"],"suspend":{"whileSuspended":"mute","exclusive":"game"}},
            {"id":"fixed","label":"Fixed","command":["/bin/fixed"],"suspend":{"enable":false}}]})"));
        LifecycleController l(&c, units, windows, names);
        QSignalSpy mute(&l, &LifecycleController::muteRequested);
        l.launch("emu");
        QTRY_COMPARE(l.stateName(), QStringLiteral("running"));
        l.suspend();
        QVERIFY(units->frozen.contains("htl-app-emu.service"));

        // Same group: asks first, then closes the suspended one and starts.
        l.launch("emu2");
        QCOMPARE(l.stateName(), QStringLiteral("launcher"));
        QCOMPARE(l.pendingLaunch().value("closes").toList().size(), 1);
        l.confirmLaunch();
        QVERIFY(!units->frozen.contains("htl-app-emu.service")); // thawed to be stopped
        QTRY_COMPARE(l.stateName(), QStringLiteral("running"));
        QCOMPARE(l.appId(), QStringLiteral("emu2"));
        QCOMPARE(units->activeState(U, "htl-app-emu.service"), QStringLiteral("inactive"));
        QVERIFY(l.pendingLaunch().isEmpty());

        l.suspend();
        QCOMPARE(mute.count(), 1);
        QCOMPARE(mute.last().at(1).toBool(), true);
        l.resume("emu2");
        QCOMPARE(mute.last().at(1).toBool(), false);

        // Cannot be suspended: Home closes it.
        l.home();
        QTRY_COMPARE(l.stateName(), QStringLiteral("launcher"));
        l.launch("fixed");
        QTRY_COMPARE(l.stateName(), QStringLiteral("running"));
        QVERIFY(!l.canSuspend());
        l.goHome();
        QCOMPARE(l.stateName(), QStringLiteral("closing"));
        QTRY_COMPARE(l.stateName(), QStringLiteral("launcher"));
    }

    void sleepOverTheAppInFront()
    {
        Config c;
        QVERIFY(c.loadJson(R"({"version":1,"apps":[
            {"id":"emu","label":"Emu","command":["/bin/emu"],"suspend":{"whileSuspended":"freeze"}}]})"));
        LifecycleController l(&c, units, windows, names);
        l.launch("emu");
        QTRY_COMPARE(l.stateName(), QStringLiteral("running"));
        l.setAsleep(true);
        QCOMPARE(l.stateName(), QStringLiteral("running")); // stays in front
        QVERIFY(units->frozen.contains("htl-app-emu.service"));
        l.setAsleep(false);
        QVERIFY(!units->frozen.contains("htl-app-emu.service"));
        l.setAsleep(true);
        l.home(); // closing while asleep thaws it first
        QVERIFY(!units->frozen.contains("htl-app-emu.service"));
        QTRY_COMPARE(l.stateName(), QStringLiteral("launcher"));
    }

    void cancelledLaunchKeepsSuspended()
    {
        Config c;
        QVERIFY(c.loadJson(R"({"version":1,"apps":[
            {"id":"a","label":"A","command":["/bin/a"],"suspend":{"exclusive":"game"}},
            {"id":"b","label":"B","command":["/bin/b"],"suspend":{"exclusive":"game"}}]})"));
        LifecycleController l(&c, units, windows, names);
        l.launch("a");
        QTRY_COMPARE(l.stateName(), QStringLiteral("running"));
        l.suspend();
        l.launch("b");
        QVERIFY(!l.pendingLaunch().isEmpty());
        l.cancelLaunch();
        QVERIFY(l.pendingLaunch().isEmpty());
        QVERIFY(l.isSuspended("a"));
        QCOMPARE(units->activeState(U, "htl-app-b.service"), QStringLiteral("inactive"));
    }

    void suspendLimitClosesOldest()
    {
        Config c;
        QVERIFY(c.loadJson(R"({"version":1,"behavior":{"suspend":{"max":1}},"apps":[
            {"id":"a","label":"A","command":["/bin/a"]},
            {"id":"b","label":"B","command":["/bin/b"]}]})"));
        LifecycleController l(&c, units, windows, names);
        l.launch("a");
        QTRY_COMPARE(l.stateName(), QStringLiteral("running"));
        l.suspend();
        l.launch("b");
        const QVariantList closes = l.pendingLaunch().value("closes").toList();
        QCOMPARE(closes.size(), 1);
        QCOMPARE(closes.first().toMap().value("id").toString(), QStringLiteral("a"));
    }

    void suspendedStreamIsRemote()
    {
        QSignalSpy resumeRemote(life, &LifecycleController::resumeRemoteRequested);
        QSignalSpy closeRemote(life, &LifecycleController::closeRemoteRequested);
        life->launchSession("stream", {"stream", "uuid-1", "Ember Coast"},
                            {{"host", "uuid-1"}, {"hostName", "Gaming PC"}, {"appId", 4}, {"appName", "Ember Coast"}});
        windows->add("stream.app");
        QTRY_COMPARE(life->stateName(), QStringLiteral("running"));
        life->suspend(); // disconnects: the local client closes, the game stays on the host
        QCOMPARE(life->stateName(), QStringLiteral("closing"));
        QTRY_COMPARE(life->stateName(), QStringLiteral("launcher"));
        QCOMPARE(units->activeState(U, "htl-app-stream.service"), QStringLiteral("inactive"));
        const QVariantMap entry = life->suspendedVariant().value(0).toMap();
        QVERIFY(entry.value("remote").toBool());
        QCOMPARE(entry.value("title").toString(), QStringLiteral("Ember Coast"));

        life->resume("stream");
        QCOMPARE(resumeRemote.count(), 1);
        life->closeSuspended("stream");
        QCOMPARE(closeRemote.count(), 1);
        QVERIFY(life->suspendedVariant().isEmpty());
    }

    void adoptionKeepsSuspended()
    {
        life->launch("plain");
        QTRY_COMPARE(life->stateName(), QStringLiteral("running"));
        life->suspend();
        life->launch("stream");
        windows->add("stream.app");
        QTRY_COMPARE(life->stateName(), QStringLiteral("running"));

        LifecycleController restarted(&config, units, windows, names);
        restarted.startup();
        QTRY_COMPARE(restarted.stateName(), QStringLiteral("running"));
        QCOMPARE(restarted.appId(), QStringLiteral("stream"));
        QVERIFY(restarted.isSuspended("plain"));
        QCOMPARE(units->activeState(U, "htl-app-plain.service"), QStringLiteral("active"));
    }
};

QTEST_GUILESS_MAIN(TestLifecycle)
#include "tst_lifecycle.moc"
