#pragma once

#include <QObject>
#include <QVariantMap>

// Small things the launcher remembers between runs, in
// $XDG_STATE_HOME/home-theatre-launcher/prefs.json (nothing is written in
// demo mode):
//  * recent[appId]: the last game played with an app (home "Continue"),
//  * stream: Moonlight resolution / frame rate / bitrate / statistics,
//  * swapAB, gamepadMouse: controller options from the in-app menu,
//  * saves[appId][game][slot]: when a save state was written.
class Prefs : public QObject
{
    Q_OBJECT
    Q_PROPERTY(QVariantMap recent READ recent NOTIFY recentChanged)
    Q_PROPERTY(QVariantMap stream READ stream NOTIFY streamChanged)
    Q_PROPERTY(bool swapAB READ swapAB WRITE setSwapAB NOTIFY controllerChanged)
    Q_PROPERTY(bool gamepadMouse READ gamepadMouse WRITE setGamepadMouse NOTIFY controllerChanged)

public:
    explicit Prefs(const QString &file, QObject *parent = nullptr);
    static QString defaultFile();
    // Demo / screenshots: recently played games and a few save states.
    void seedDemo();

    QVariantMap recent() const { return m_data.value(QStringLiteral("recent")).toMap(); }
    QVariantMap stream() const { return m_data.value(QStringLiteral("stream")).toMap(); }
    bool swapAB() const { return m_data.value(QStringLiteral("swapAB")).toBool(); }
    bool gamepadMouse() const { return m_data.value(QStringLiteral("gamepadMouse")).toBool(); }

    void setRecent(const QString &appId, const QVariantMap &entry);
    // key: resolution ("" auto, 720, 1080, 1440, 4K) | fps (0 auto) | bitrate (kbps, 0 auto) | overlay (bool)
    Q_INVOKABLE void setStream(const QString &key, const QVariant &value);
    void setSwapAB(bool on);
    void setGamepadMouse(bool on);

    // ms since the epoch per slot (1-based index; 0 = empty).
    Q_INVOKABLE QVariantList saveTimes(const QString &appId, const QString &game, int slotCount) const;
    void recordSave(const QString &appId, const QString &game, int slot, qint64 when);

    // Files: how a share's gallery is shown (groupBy, newestFirst, videos), per "<app>/<share>".
    Q_INVOKABLE QVariantMap filesView(const QString &key) const;
    Q_INVOKABLE void setFilesView(const QString &key, const QVariantMap &view);

    // `moonlight stream` options for the current stream settings.
    QStringList streamArguments() const;

Q_SIGNALS:
    void recentChanged();
    void streamChanged();
    void controllerChanged();
    void savesChanged();

private:
    void save() const;

    QString m_file;
    QVariantMap m_data;
};
