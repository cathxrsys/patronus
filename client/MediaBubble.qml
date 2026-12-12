pragma ComponentBehavior: Bound
import QtQuick

// Samples the media underneath the control, excluding the control itself.
Rectangle {
    id: bubble
    required property var host
    required property var glass
    required property Item backdrop
    property bool roundButton: false
    readonly property bool glassEnabled: roundButton ? glass.active : glass.glassBubbles

    radius: roundButton ? height / 2 : 14
    color: glassEnabled ? "transparent" : roundButton ? host.theme.background : host.messageBubbleFill
    WallpaperGlass {
        anchors.fill: parent
        visible: bubble.glassEnabled && bubble.visible
        preferences: bubble.glass
        backdropItem: bubble.backdrop
        cornerRadius: bubble.radius
        backdrop: bubble.host.theme.background
        sampleOrigin: bubble.parent && bubble.parent.parent
            ? bubble.parent.parent.mapToItem(bubble.backdrop, bubble.parent.x + bubble.x, bubble.parent.y + bubble.y)
            : Qt.point(0, 0)
    }
    PanelBorder { edgeColor: bubble.host.messageBubbleRim }
}
