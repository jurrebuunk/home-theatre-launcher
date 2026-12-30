#include "WindowController.h"

#include "input/InputRouter.h"
#include "lifecycle/LifecycleController.h"
#include "notify/Notifier.h"
#include "ui/OverlayState.h"
#include "idle/IdleMonitor.h"

#include <QTimer>
#include <QMargins>

#include <algorithm>

#include <LayerShellQt/Window>
#include <QGuiApplication>
#include <QKeyEvent>
#include <QLoggingCategory>
#include <QScreen>
#include <QQuickWindow>

Q_LOGGING_CATEGORY(lcWindow, "htl.window")

WindowController::WindowController(QQuickWindow *window, LifecycleController *life, InputRouter *input,
                                   OverlayState *overlay, bool layerShell, QObject *parent)
    : QObject(parent)
    , m_window(window)
    , m_life(life)
    , m_input(input)
    , m_overlay(overlay)
    , m_layerShell(layerShell)
{
    if (m_layerShell) {
        auto *layer = LayerShellQt::Window::get(m_window);
        layer->setLayer(LayerShellQt::Window::LayerOverlay);
        layer->setKeyboardInteractivity(LayerShellQt::Window::KeyboardInteractivityExclusive);
        layer->setAnchors(LayerShellQt::Window::Anchors(LayerShellQt::Window::AnchorTop | LayerShellQt::Window::AnchorBottom
                                                        | LayerShellQt::Window::AnchorLeft
                                                        | LayerShellQt::Window::AnchorRight));
        layer->setExclusiveZone(-1);
        layer->setScope(QStringLiteral("home-theatre-launcher"));
    }
    connect(m_life, &LifecycleController::changed, this, &WindowController::update);
    connect(m_life, &LifecycleController::suspendedChanged, this, &WindowController::update);
    // Debounced: an HDMI output often flaps a few times while a TV wakes.
    auto *settle = new QTimer(this);
    settle->setSingleShot(true);
    settle->setInterval(700);
    connect(settle, &QTimer::timeout, this, &WindowController::rehome);
    connect(qGuiApp, &QGuiApplication::screenAdded, settle, qOverload<>(&QTimer::start));
    connect(qGuiApp, &QGuiApplication::primaryScreenChanged, settle, qOverload<>(&QTimer::start));
    connect(m_overlay, &OverlayState::openChanged, this, &WindowController::update);
    update();
}

void WindowController::setCursorShield(QQuickWindow *shield)
{
    m_shield = shield;
    if (!m_shield || !m_layerShell)
        return;
    auto *layer = LayerShellQt::Window::get(m_shield);
    layer->setLayer(LayerShellQt::Window::LayerOverlay);
    layer->setKeyboardInteractivity(LayerShellQt::Window::KeyboardInteractivityNone);
    layer->setAnchors(LayerShellQt::Window::Anchors(LayerShellQt::Window::AnchorTop | LayerShellQt::Window::AnchorLeft));
    layer->setExclusiveZone(-1);
    layer->setScope(QStringLiteral("home-theatre-cursor"));
}

void WindowController::showShield()
{
    if (!m_shield || !m_layerShell || m_window->property("pointerShown").toBool())
        return;
    qreal x = m_window->property("pointerX").toReal();
    qreal y = m_window->property("pointerY").toReal();
    if (x <= 0 && y <= 0) { // never moved: where the compositor put it
        x = m_window->width() / 2.0;
        y = m_window->height() / 2.0;
    }
    const int half = m_shield->width() / 2;
    LayerShellQt::Window::get(m_shield)->setMargins(QMargins(std::max(0, int(x) - half), std::max(0, int(y) - half), 0, 0));
    if (m_shield->isVisible())
        m_shield->hide();
    m_shield->show();
}

void WindowController::setIdle(IdleMonitor *idle)
{
    m_idle = idle;
    connect(m_idle, &IdleMonitor::idleChanged, this, &WindowController::update);
    update();
}

void WindowController::setIndicators(QQuickWindow *window, Notifier *notifier)
{
    m_indicators = window;
    m_notifier = notifier;
    if (!m_indicators || !m_layerShell)
        return; // windowed/dev mode: drawn inside the main window instead
    m_indicators->setFlag(Qt::WindowTransparentForInput, true);
    auto *layer = LayerShellQt::Window::get(m_indicators);
    layer->setLayer(LayerShellQt::Window::LayerOverlay);
    layer->setKeyboardInteractivity(LayerShellQt::Window::KeyboardInteractivityNone);
    layer->setAnchors(LayerShellQt::Window::Anchors(LayerShellQt::Window::AnchorTop | LayerShellQt::Window::AnchorBottom
                                                    | LayerShellQt::Window::AnchorLeft
                                                    | LayerShellQt::Window::AnchorRight));
    layer->setExclusiveZone(-1);
    layer->setScope(QStringLiteral("home-theatre-indicators"));
    connect(m_notifier, &Notifier::activeChanged, this, [this] { updateIndicators(false); });
}

void WindowController::updateIndicators(bool raise)
{
    if (!m_indicators || !m_layerShell)
        return;
    if (m_notifier->active()) {
        // Re-map to stay above a launcher surface that was just mapped.
        if (raise && m_indicators->isVisible())
            m_indicators->hide();
        if (!m_indicators->isVisible())
            m_indicators->show();
    } else if (m_indicators->isVisible()) {
        // Let the pop-out animations finish first.
        QTimer::singleShot(400, this, [this] {
            if (!m_notifier->active())
                m_indicators->hide();
        });
    }
}

void WindowController::update()
{
    const bool running = m_life->state() == LifecycleController::State::Running;
    const bool menu = running && m_overlay->isOpen();
    const bool asleep = m_idle && m_idle->idle();
    // An app in front without a window of its own (AirPlay music): the
    // launcher shows what it plays and takes the remote.
    const bool ownScreen = running && !m_life->appOnScreen();
    m_input->setNavigationEnabled(!running || menu || asleep || ownScreen);
    // Controllers are the launcher's alone over a running app (menu, sleep)
    // and on home while apps are suspended, so those do not react to them.
    m_input->setGrabbed(menu || (running && (asleep || ownScreen)) || (!running && m_life->hasLocalSuspended()));
    if (running && !menu && !asleep && !ownScreen) {
        if (m_window->isVisible()) {
            m_window->hide();
            // The app comes to the front: keep a resting, hidden pointer hidden.
            showShield();
        }
        return;
    }
    if (m_shield && m_shield->isVisible())
        m_shield->hide();
    if (!m_window->isVisible()) {
        if (m_layerShell)
            m_window->show();
        else
            m_window->showFullScreen();
    }
    m_window->requestActivate();
    updateIndicators(true);
}

void WindowController::rehome()
{
    QScreen *screen = QGuiApplication::primaryScreen();
    if (!screen || screen->name().isEmpty() || screen->geometry().isEmpty())
        return; // still only the placeholder
    for (QQuickWindow *w : {m_window, m_indicators}) {
        if (!w)
            continue;
        const bool visible = w->isVisible();
        if (w->screen() == screen && !visible)
            continue;
        qCInfo(lcWindow) << "moving" << w->objectName() << "to output" << screen->name();
        // A layer surface belongs to one output: unmap, move, map again.
        if (visible)
            w->hide();
        w->setScreen(screen);
        if (!m_layerShell)
            w->resize(screen->size());
        if (visible)
            w->show();
    }
    update();
}

void WindowController::injectNavigation(int action, int selectKey, int backKey)
{
    if (!m_window->isVisible())
        return;
    int key = 0;
    switch (action) {
    case InputRouter::Up: key = Qt::Key_Up; break;
    case InputRouter::Down: key = Qt::Key_Down; break;
    case InputRouter::Left: key = Qt::Key_Left; break;
    case InputRouter::Right: key = Qt::Key_Right; break;
    case InputRouter::Select: key = selectKey; break;
    case InputRouter::Back: key = backKey; break;
    case InputRouter::Delete: key = Qt::Key_Delete; break;
    case InputRouter::Menu: key = Qt::Key_Menu; break;
    case InputRouter::Alt: key = Qt::Key_F2; break;
    default: return;
    }
    QKeyEvent press(QEvent::KeyPress, key, Qt::NoModifier);
    QKeyEvent release(QEvent::KeyRelease, key, Qt::NoModifier);
    QGuiApplication::sendEvent(m_window, &press);
    QGuiApplication::sendEvent(m_window, &release);
}
