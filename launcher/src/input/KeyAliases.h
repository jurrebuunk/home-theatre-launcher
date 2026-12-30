#pragma once

#include <QObject>

// Letter keys on a remote's keyboard stand in for controller buttons the
// remote lacks: M is Menu, X is Delete (Close / X), Y is the Y action (F2).
// Text fields (items with `textEntry: true` up their parent chain) keep the
// letters.
class KeyAliases : public QObject
{
    Q_OBJECT
public:
    using QObject::QObject;
    // The key a letter stands for, or 0 when it stays itself.
    static int aliasFor(int key, Qt::KeyboardModifiers modifiers);

protected:
    bool eventFilter(QObject *watched, QEvent *event) override;
};
