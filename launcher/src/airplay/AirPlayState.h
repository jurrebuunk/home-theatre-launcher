#pragma once

#include <QFileSystemWatcher>
#include <QObject>
#include <QString>

// What the AirPlay receiver (htl-airplay receiver, see airplay/htl-airplay.py)
// is doing, from its state file in $XDG_RUNTIME_DIR/htl-airplay: idle, a PIN
// shown for a new device, or a device playing (music, mirroring or video).
class AirPlayState : public QObject
{
    Q_OBJECT
    // The launcher has an "airplay" app (services.home-theatre-launcher.airplay.enable).
    Q_PROPERTY(bool enabled READ enabled CONSTANT)
    Q_PROPERTY(QString state READ state NOTIFY changed)     // idle | pin | playing
    Q_PROPERTY(QString mode READ mode NOTIFY changed)       // audio | mirror | video
    Q_PROPERTY(QString device READ device NOTIFY changed)   // the phone's name
    Q_PROPERTY(QString pin READ pin NOTIFY changed)
    Q_PROPERTY(double since READ since NOTIFY changed)      // s since the epoch, when it started playing

public:
    explicit AirPlayState(bool enabled, QObject *parent = nullptr);

    bool enabled() const { return m_enabled; }
    QString state() const { return m_state; }
    QString mode() const { return m_mode; }
    QString device() const { return m_device; }
    QString pin() const { return m_pin; }
    double since() const { return m_since; }

    // Drop the device (Not now / Cancel): the receiver restarts.
    Q_INVOKABLE void disconnect();
    // Screenshots: show a state without a receiver.
    void debugSet(const QString &state, const QString &mode, const QString &device, const QString &pin);

    static QString directory();

Q_SIGNALS:
    void changed();

private:
    void read();

    bool m_enabled;
    bool m_debug = false;
    QFileSystemWatcher m_watcher;
    QString m_state = QStringLiteral("idle");
    QString m_mode;
    QString m_device;
    QString m_pin;
    double m_since = 0;
};
