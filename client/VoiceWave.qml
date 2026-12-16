import QtQuick
import QtQuick.Shapes

Shape {
    id: wave
    required property color tint
    required property real level
    property real expansion: 1
    required property real deformation
    required property real peakScale
    scale: 0.9 + (peakScale - 0.9) * wave.expansion
    // Blend each Bézier coordinate from a circle toward the moving contour.
    function contour(circle, irregular) {
        return circle + deformation * (irregular - circle)
    }
    required property int travelDirection
    Behavior on rotation {
        NumberAnimation { duration: driftTimer.interval }
    }
    property point drift: Qt.point(0, 0)
    Behavior on drift {
        PropertyAnimation { duration: driftTimer.interval; easing.type: Easing.InOutSine }
    }
    Timer {
        id: driftTimer
        running: wave.visible
        triggeredOnStart: true
        repeat: true
        interval: 600
        onTriggered: {
            const level = wave.level
            interval = Math.round((650 + Math.random() * 250) * (1 - (0.25 + 0.39 * wave.deformation) * level))
            const speed = (42 + 115 * level) * (0.5 + 0.5 * wave.deformation)
            wave.rotation += wave.travelDirection * speed * interval / 1000
            const reach = 2.4 + 2.6 * level
            wave.drift = Qt.point((2 * Math.random() - 1) * reach,
                                  (2 * Math.random() - 1) * reach)
        }
    }
    anchors.centerIn: parent
    visible: wave.expansion > 0
    width: 48
    height: 48
    preferredRendererType: Shape.CurveRenderer
    antialiasing: true

    ShapePath {
        strokeWidth: -1
        fillColor: wave.tint
        startX: wave.contour(24, 21 + wave.drift.x)
        startY: 3
        PathCubic {
            control1X: wave.contour(29.57, 29 + wave.drift.x); control1Y: 3
            control2X: wave.contour(34.91, 31); control2Y: wave.contour(5.21, 9 + wave.drift.y * 0.4)
            x: wave.contour(38.85, 36); y: wave.contour(9.15, 10 + wave.drift.y * 0.4)
        }
        PathCubic {
            control1X: wave.contour(42.79, 41); control1Y: wave.contour(13.09, 11 + wave.drift.y * 0.4)
            control2X: wave.contour(45, 46); control2Y: wave.contour(18.43, 15)
            x: wave.contour(45, 46); y: wave.contour(24, 23 + wave.drift.y)
        }
        PathCubic {
            control1X: wave.contour(45, 46); control1Y: wave.contour(35.6, 36 + wave.drift.y)
            control2X: wave.contour(35.6, 36); control2Y: 45
            x: wave.contour(24, 25 - wave.drift.x); y: 45
        }
        PathCubic {
            control1X: wave.contour(12.4, 14 - wave.drift.x); control1Y: 45
            control2X: 3; control2Y: wave.contour(35.6, 40)
            x: 3; y: wave.contour(24, 27 - wave.drift.y)
        }
        PathCubic {
            control1X: 3; control1Y: wave.contour(12.4, 14 - wave.drift.y)
            control2X: wave.contour(12.4, 8 + wave.drift.x); control2Y: 3
            x: wave.contour(24, 21 + wave.drift.x); y: 3
        }
    }
}
