#pragma once

#include <QEvent>
#include <QObject>
#include <QPointer>
#include <QQuickItem>
#include <QWheelEvent>
#include <QtQml>
#include <algorithm>
#include <cmath>

// Snappy mouse-wheel scrolling for a Flickable / ScrollView on desktop.
//
// Qt turns every mouse-wheel notch into a small physics "flick" that decelerates
// over a few hundred milliseconds, so a wheel feels floaty, moves in tiny steps
// and lags when spun quickly (each notch restarts the deceleration instead of
// adding up). A pure-QML WheelHandler cannot fix this: Flickable installs its own
// event filter that swallows wheel events coming from its children before any
// handler sees them. So we do exactly what Flickable does — install an event
// filter directly on the Flickable — but ours runs first and turns each notch
// into an immediate, fixed-size jump.
//
// Touchpad / high-resolution pixel scrolling (and therefore Android touch) is
// left untouched: those arrive as synthesized events which we pass straight
// through to Flickable's native smooth handling.
//
//     ScrollView {
//         id: view
//         WheelScroller { flickable: view.contentItem }   // contentItem == internal Flickable
//         ColumnLayout { ... }
//     }
class WheelScroller : public QObject {
  Q_OBJECT
  Q_PROPERTY(QQuickItem* flickable READ flickable WRITE setFlickable NOTIFY
                 flickableChanged)
  Q_PROPERTY(bool smooth MEMBER m_smooth)
  Q_PROPERTY(int multiplier MEMBER m_multiplier)
  Q_PROPERTY(Qt::Orientation orientation MEMBER m_orientation)
  Q_PROPERTY(qreal step READ step WRITE setStep NOTIFY stepChanged)

 public:
  explicit WheelScroller(QObject* parent = nullptr) : QObject(parent) {}

  QQuickItem* flickable() const { return m_flickable; }
  void setFlickable(QQuickItem* flickable) {
    if (m_flickable == flickable) {
      return;
    }
    if (m_flickable) {
      m_flickable->removeEventFilter(this);
    }
    m_flickable = flickable;
    if (m_flickable) {
      m_flickable->installEventFilter(this);
    }
    emit flickableChanged();
  }

  // How far one wheel notch scrolls, in pixels.
  qreal step() const { return m_step; }
  void setStep(qreal step) {
    if (qFuzzyCompare(m_step, step)) {
      return;
    }
    m_step = step;
    emit stepChanged();
  }

 signals:
  void flickableChanged();
  void stepChanged();
  // Emitted after the wheel actually changed the content position. Lets callers
  // keep e.g. a "stick to bottom" flag in sync (Flickable's onMovementEnded /
  // onDraggingChanged never fire for a wheel-driven direct move).
  void scrolled(bool towardEnd);

 protected:
  bool eventFilter(QObject* watched, QEvent* event) override {
    if (watched != m_flickable || event->type() != QEvent::Wheel) {
      return QObject::eventFilter(watched, event);
    }

    auto* wheel = static_cast<QWheelEvent*>(event);

    // Only claim real mouse wheels. Touchpads / high-res gestures arrive as
    // synthesized events and already scroll smoothly; leaving them to Flickable
    // also keeps Wayland touchpad and Android touch behaving natively.
    if (wheel->source() != Qt::MouseEventNotSynthesized ||
        !wheel->pixelDelta().isNull()) {
      return QObject::eventFilter(watched, event);
    }

    const int angle = wheel->angleDelta().y();
    if (angle == 0) {
      return QObject::eventFilter(watched, event);  // horizontal-only wheel
    }

    const bool horizontal = m_orientation == Qt::Horizontal;
    const char* positionProperty = horizontal ? "contentX" : "contentY";
    const qreal extent = m_flickable->property(horizontal ? "contentWidth" : "contentHeight").toReal();
    const qreal span = extent - (horizontal ? m_flickable->width() : m_flickable->height());
    if (span <= 0) {
      return QObject::eventFilter(watched, event);
    }

    const qreal origin = m_flickable->property(horizontal ? "originX" : "originY").toReal();
    const qreal position = m_flickable->property(positionProperty).toReal();
    // angleDelta is in 1/8-degree units; 120 == one notch.
    const qreal target = std::clamp(position - (angle / 120.0) * m_step * m_multiplier, origin, origin + span);

    if (!qFuzzyCompare(target, position)) {
      if (m_smooth) {
        // With constant deceleration, stopping distance is v² / (2a).
        const qreal distance = position - target;
        const qreal nativeDeceleration = m_flickable->property("flickDeceleration").toReal();
        // Scale velocity and deceleration together for a quicker wheel flick
        // over the same distance. Flickable captures deceleration at launch.
        constexpr qreal speedFactor = 1.25;
        const qreal deceleration = nativeDeceleration * speedFactor * speedFactor;
        const qreal current = -m_flickable->property(
            horizontal ? "horizontalVelocity" : "verticalVelocity").toReal();
        const qreal carriedSpeedSquared = current * distance > 0 ? current * current : 0;
        const qreal velocity = std::copysign(
            std::sqrt(carriedSpeedSquared + 2 * deceleration * std::abs(distance)), distance);
        m_flickable->setProperty("flickDeceleration", deceleration);
        QMetaObject::invokeMethod(m_flickable, "flick",
                                  Q_ARG(qreal, horizontal ? velocity : 0.0),
                                  Q_ARG(qreal, horizontal ? 0.0 : velocity));
        m_flickable->setProperty("flickDeceleration", nativeDeceleration);
        return true;
      }
      QMetaObject::invokeMethod(m_flickable, "cancelFlick");
      m_flickable->setProperty(positionProperty, target);
      emit scrolled(target > position);
    }
    return true;  // consume, so Flickable's own smooth-scroll never runs
  }

 private:
  QPointer<QQuickItem> m_flickable;
  Qt::Orientation m_orientation = Qt::Vertical;
  bool m_smooth = false;
  int m_multiplier = 1;
  qreal m_step = 75.0;
};
