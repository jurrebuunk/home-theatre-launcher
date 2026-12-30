#include "KeyAliases.h"

#include <QGuiApplication>
#include <QKeyEvent>
#include <QQuickItem>
#include <QQuickWindow>

int KeyAliases::aliasFor(int key, Qt::KeyboardModifiers modifiers)
{
    if (modifiers & ~(Qt::ShiftModifier | Qt::KeypadModifier))
        return 0;
    switch (key) {
    case Qt::Key_M: return Qt::Key_Menu;
    case Qt::Key_X: return Qt::Key_Delete;
    case Qt::Key_Y: return Qt::Key_F2;
    default: return 0;
    }
}

static bool inTextEntry(QObject *focus)
{
    for (auto *item = qobject_cast<QQuickItem *>(focus); item; item = item->parentItem())
        if (item->property("textEntry").toBool())
            return true;
    return false;
}

bool KeyAliases::eventFilter(QObject *watched, QEvent *event)
{
    if (event->type() != QEvent::KeyPress && event->type() != QEvent::KeyRelease)
        return false;
    auto *window = qobject_cast<QQuickWindow *>(watched);
    if (!window)
        return false;
    auto *key = static_cast<QKeyEvent *>(event);
    const int alias = aliasFor(key->key(), key->modifiers());
    if (alias == 0 || inTextEntry(window->activeFocusItem()))
        return false;
    QKeyEvent replaced(key->type(), alias, Qt::NoModifier, QString(), key->isAutoRepeat());
    QGuiApplication::sendEvent(window, &replaced);
    return true;
}
