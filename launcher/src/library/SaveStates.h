#pragma once

#include <QObject>
#include <QVariantList>

class Config;
class LifecycleController;
class OverlayState;
class Prefs;

// Save states from the in-app menu for apps with saveStates (e.g. Dolphin):
// the menu closes, the app gets focus back, then the app's save / load
// command runs with "{slot}" replaced (typically a key press sent to the
// emulator). The launcher remembers when each slot was saved, per game.
class SaveStates : public QObject
{
    Q_OBJECT
    Q_PROPERTY(int slotCount READ slotCount NOTIFY changed)
    Q_PROPERTY(QVariantList times READ times NOTIFY changed)

public:
    SaveStates(const Config *config, LifecycleController *life, OverlayState *overlay, Prefs *prefs, bool demo,
               QObject *parent = nullptr);

    int slotCount() const;
    QVariantList times() const;

    Q_INVOKABLE void save(int slot);
    Q_INVOKABLE void load(int slot);

    // "{slot}" → slot in every argument (unit tested).
    static QStringList commandFor(const QStringList &templ, int slot);

Q_SIGNALS:
    void changed();

private:
    void run(const QStringList &templ, int slot);
    QString game() const;

    const Config *m_config;
    LifecycleController *m_life;
    OverlayState *m_overlay;
    Prefs *m_prefs;
    bool m_demo;
};
