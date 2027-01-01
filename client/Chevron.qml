pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Shapes

// Down by default. Keep the rounded ends inside the requested bounds.
Shape {
    id: glyph
    required property color color
    property real strokeWidth: 1.8
    implicitWidth: 12
    implicitHeight: 7
    preferredRendererType: Shape.CurveRenderer
    antialiasing: true

    ShapePath {
        strokeColor: glyph.color
        strokeWidth: glyph.strokeWidth
        fillColor: "transparent"
        capStyle: ShapePath.RoundCap
        joinStyle: ShapePath.RoundJoin
        startX: strokeWidth / 2
        startY: strokeWidth / 2
        PathLine { x: glyph.width / 2; y: glyph.height - glyph.strokeWidth / 2 }
        PathLine { x: glyph.width - glyph.strokeWidth / 2; y: glyph.strokeWidth / 2 }
    }
}
