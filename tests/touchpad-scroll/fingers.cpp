// Fingers for tests/touchpad-scroll.nix: a QML module, Fingers, that hands
// a window the events Qt's Wayland plugin makes of a touchpad
// (QWaylandInputDevice::Pointer::flushScrollEvent), or of a mouse wheel.

#include <qpa/qwindowsysteminterface.h>
#include <qqml.h>
#include <qqmlextensionplugin.h>
#include <qquickitem.h>
#include <qquickwindow.h>

class Fingers : public QObject {
    Q_OBJECT

public:
    using QObject::QObject;

    Q_INVOKABLE void down(QQuickItem* over) {
        m_error = 0;
        send(over, 0, 0, Qt::ScrollBegin, Qt::MouseEventNotSynthesized);
    }

    // `distance` is what the compositor says, down the page above 0.
    Q_INVOKABLE void move(QQuickItem* over, qreal distance) {
        const int pixels = qRound(distance + m_error);
        m_error += distance - pixels;
        const int angle = qRound(distance * -12);
        if (angle != 0)
            send(over, -pixels, angle, Qt::ScrollUpdate, Qt::MouseEventSynthesizedBySystem);
    }

    Q_INVOKABLE void up(QQuickItem* over) { send(over, 0, 0, Qt::ScrollEnd, Qt::MouseEventSynthesizedBySystem); }

    Q_INVOKABLE void notch(QQuickItem* over) {
        send(over, -15, -120, Qt::NoScrollPhase, Qt::MouseEventNotSynthesized);
    }

private:
    static void send(QQuickItem* over, int pixels, int angle, Qt::ScrollPhase phase, Qt::MouseEventSource source) {
        const QPointF at = over->mapToScene(QPointF(over->width() / 2, over->height() / 2));
        QWindowSystemInterface::handleWheelEvent(
            over->window(), at, at, QPoint(0, pixels), QPoint(0, angle), Qt::NoModifier, phase, source);
    }

    qreal m_error = 0;
};

class FingersPlugin : public QQmlExtensionPlugin {
    Q_OBJECT
    Q_PLUGIN_METADATA(IID QQmlExtensionInterface_iid)

public:
    void registerTypes(const char* uri) override {
        qmlRegisterSingletonType<Fingers>(uri, 1, 0, "Fingers", [](QQmlEngine*, QJSEngine*) { return new Fingers; });
    }
};

#include "fingers.moc"
