// Two-finger scrolling in the shell's own menus, as far as in other apps.
//
// Hyprland says how far the fingers went, and the caelestia dots have it
// say 0.3 of that (touchpad.scroll_factor), which suits browsers and
// editors: Firefox multiplies it by 4, Chromium by 12, and both let the
// page glide on when the fingers leave. Qt Quick takes the distance as it
// is and stops dead, so the shell's lists crawled. Worse, a step of less
// than a pixel, which 0.3 makes common, has no distance left in the event,
// and a list takes such an event for a notch of a mouse wheel.
//
// So, for every window of the shell's: the distance times 4, what's left
// under a pixel kept for the next step, and the list let go of at the
// speed the fingers had. The list slows down and stops at its ends by
// itself, as after a drag with a finger, and comes back from past them.
//
// Touchpads only. A mouse wheel's events have no phase, and pass as they
// are; so does the angle in a touchpad's, which is what the volume, the
// brightness and the workspaces go by.
//
// Compiled into the shell's plugin by home/caelestia.nix; tested by
// tests/touchpad-scroll.nix.

#include <qcoreapplication.h>
#include <qevent.h>
#include <qlist.h>
#include <qpointer.h>
#include <qquickitem.h>
#include <qquickwindow.h>
#include <qtimer.h>

#include <cmath>

namespace {

constexpr qreal s_distance = 4;         // Firefox's, so Zen's
constexpr qreal s_anglePerPixel = 12;   // what Qt's Wayland plugin makes of a pixel
constexpr quint64 s_speedWindow = 100;  // ms of movement the speed is taken from
constexpr qreal s_slowestGlide = 200;   // px/s; slower than that, the list stays put
constexpr int s_fakeFlick = 30;         // ms, for the lists' own flick to be over

class TouchpadScroll : public QObject {
public:
    using QObject::QObject;

    bool eventFilter(QObject* target, QEvent* event) override {
        if (event->type() != QEvent::Wheel || m_resending)
            return false;
        auto* const window = qobject_cast<QQuickWindow*>(target);
        if (!window)
            return false;

        auto* const wheel = static_cast<QWheelEvent*>(event);
        switch (wheel->phase()) {
        case Qt::ScrollBegin:
            m_down = true;
            m_rest = {};
            m_steps.clear();
            return false;
        case Qt::ScrollUpdate:
            return update(window, wheel);
        case Qt::ScrollEnd:
            m_down = false;
            end(window, wheel);
            return true;
        default:
            return false;
        }
    }

private:
    struct Step {
        quint64 time;
        QPointF distance;
    };

    void resend(QQuickWindow* window, const QWheelEvent* wheel, QPoint pixels) {
        QWheelEvent copy(wheel->position(), wheel->globalPosition(), pixels, wheel->angleDelta(), wheel->buttons(),
            wheel->modifiers(), wheel->phase(), wheel->inverted(), wheel->source(), wheel->pointingDevice());
        copy.setTimestamp(wheel->timestamp());
        m_resending = true;
        QCoreApplication::sendEvent(window, &copy);
        m_resending = false;
    }

    bool update(QQuickWindow* window, const QWheelEvent* wheel) {
        // The angle has the distance to a twelfth of a pixel; the pixels
        // are already rounded.
        const QPointF distance = QPointF(wheel->angleDelta()) / s_anglePerPixel * s_distance;
        m_steps.append({ wheel->timestamp(), distance });
        while (m_steps.size() > 1 && m_steps.first().time + s_speedWindow < wheel->timestamp())
            m_steps.removeFirst();

        m_rest += distance;
        const QPoint pixels(static_cast<int>(std::trunc(m_rest.x())), static_cast<int>(std::trunc(m_rest.y())));
        m_rest -= pixels;
        // Not a pixel yet: sent on, it would be a mouse wheel's.
        if (!pixels.isNull())
            resend(window, wheel, pixels);
        return true;
    }

    void end(QQuickWindow* window, const QWheelEvent* wheel) {
        // The one the fingers were moving, which it no longer says once
        // it hears they've left.
        const QPointer<QQuickItem> list = dragged(window->contentItem());
        const QPointF speed = speedAt(wheel->timestamp());
        m_steps.clear();
        resend(window, wheel, {});
        if (!list)
            return;

        const qreal x = glide(speed.x(), list->property("atXBeginning").toBool(), list->property("atXEnd").toBool());
        const qreal y = glide(speed.y(), list->property("atYBeginning").toBool(), list->property("atYEnd").toBool());
        if (!qFuzzyIsNull(x) || !qFuzzyIsNull(y))
            QMetaObject::invokeMethod(list, "flick", Q_ARG(qreal, x), Q_ARG(qreal, y));
        else
            // Pulled past its end, a list of the shell's stayed there:
            // StyledFlickable's and StyledListView's way out of another
            // bug (doneFakeFlick, over in 10 ms) stops the animation that
            // Qt brings it back with. So once more, after that.
            QTimer::singleShot(s_fakeFlick, list, [this, list] {
                if (!m_down && list && !list->property("moving").toBool())
                    QMetaObject::invokeMethod(list, "returnToBounds");
            });
    }

    // Pixels a second over the last steps; none if the fingers rested
    // before they left.
    [[nodiscard]] QPointF speedAt(quint64 now) const {
        if (m_steps.size() < 2 || m_steps.last().time + s_speedWindow < now)
            return {};
        const auto elapsed = m_steps.last().time - m_steps.first().time;
        if (elapsed == 0)
            return {};
        QPointF sum;
        for (qsizetype i = 1; i < m_steps.size(); ++i)
            sum += m_steps.at(i).distance;
        return sum * 1000 / static_cast<qreal>(elapsed);
    }

    static qreal glide(qreal speed, bool atBeginning, bool atEnd) {
        if (std::abs(speed) < s_slowestGlide || (speed > 0 && atBeginning) || (speed < 0 && atEnd))
            return 0;
        return speed;
    }

    static QQuickItem* dragged(QQuickItem* item) {
        if (item->inherits("QQuickFlickable") && item->property("dragging").toBool())
            return item;
        const auto children = item->childItems();
        for (auto* const child : children) {
            if (auto* const found = dragged(child))
                return found;
        }
        return nullptr;
    }

    QPointF m_rest;
    QList<Step> m_steps;
    bool m_resending = false;
    bool m_down = false;
};

// Once per program, when the plugin is loaded. That can be on the thread
// that reads QML files, and a filter has to live on the main one.
void install() {
    auto* const app = QCoreApplication::instance();
    QMetaObject::invokeMethod(
        app, [app] { app->installEventFilter(new TouchpadScroll(app)); }, Qt::QueuedConnection);
}

} // namespace

Q_COREAPP_STARTUP_FUNCTION(install)
