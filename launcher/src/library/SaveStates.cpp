#include "SaveStates.h"

#include "Config.h"
#include "lifecycle/LifecycleController.h"
#include "state/Prefs.h"
#include "ui/OverlayState.h"

#include <QDateTime>
#include <QLoggingCategory>
#include <QProcess>
#include <QTimer>

Q_LOGGING_CATEGORY(lcSaves, "htl.saves")

namespace {
// Long enough for the menu surface to unmap and focus to return to the app.
constexpr int FocusReturnMs = 400;
}

SaveStates::SaveStates(const Config *config, LifecycleController *life, OverlayState *overlay, Prefs *prefs, bool demo,
                       QObject *parent)
    : QObject(parent)
    , m_config(config)
    , m_life(life)
    , m_overlay(overlay)
    , m_prefs(prefs)
    , m_demo(demo)
{
    connect(m_life, &LifecycleController::changed, this, &SaveStates::changed);
    connect(m_prefs, &Prefs::savesChanged, this, &SaveStates::changed);
}

int SaveStates::slotCount() const
{
    const AppSpec *app = m_config->app(m_life->appId());
    return app ? app->saveSlots : 0;
}

QString SaveStates::game() const
{
    const QString file = m_life->session().value(QStringLiteral("file")).toString();
    return file.isEmpty() ? QStringLiteral("-") : file;
}

QVariantList SaveStates::times() const
{
    return m_prefs->saveTimes(m_life->appId(), game(), slotCount());
}

QStringList SaveStates::commandFor(const QStringList &templ, int slot)
{
    QStringList out;
    for (const QString &a : templ)
        out << QString(a).replace(QLatin1String("{slot}"), QString::number(slot));
    return out;
}

void SaveStates::save(int slot)
{
    const AppSpec *app = m_config->app(m_life->appId());
    if (!app || slot < 1 || slot > app->saveSlots)
        return;
    run(app->saveCommand, slot);
    m_prefs->recordSave(app->id, game(), slot, QDateTime::currentMSecsSinceEpoch());
}

void SaveStates::load(int slot)
{
    const AppSpec *app = m_config->app(m_life->appId());
    if (!app || slot < 1 || slot > app->saveSlots)
        return;
    run(app->loadCommand, slot);
}

void SaveStates::run(const QStringList &templ, int slot)
{
    m_overlay->close();
    const QStringList argv = commandFor(templ, slot);
    if (argv.isEmpty() || m_demo) {
        qCInfo(lcSaves) << "would run" << argv;
        return;
    }
    QTimer::singleShot(FocusReturnMs, this, [argv] {
        if (!QProcess::startDetached(argv.first(), argv.mid(1)))
            qCWarning(lcSaves) << "cannot run" << argv;
    });
}
