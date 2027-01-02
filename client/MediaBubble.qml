pragma ComponentBehavior: Bound
import QtQuick

// Samples the media underneath the control, excluding the control itself.
ContinuousRectangle {
    id: bubble
    required property var host
    required property var glass
    required property Item backdrop
    // The popup or control whose position moves this surface over the chat.
    property Item positionRoot: parent
    property bool roundButton: false
    property color surfaceTint: host.theme.background
    property real glassTint: glass.tint / 100
    property bool glassEnabled: roundButton ? glass.active : glass.glassBubbles

    radius: roundButton ? height / 2 : 14
    color: glassEnabled ? "transparent" : roundButton ? surfaceTint : host.messageBubbleFill
    WallpaperGlass {
        anchors.fill: parent
        visible: bubble.glassEnabled && bubble.visible
        preferences: bubble.glass
        backdropItem: bubble.backdrop
        cornerRadius: bubble.radius
        backdrop: bubble.surfaceTint
        tint: bubble.glassTint
        sampleOrigin: {
            // mapToItem alone doesn't track movement of intermediate items.
            // Read their offsets up to the popup, ignoring its temporary
            // entrance scale so the sampled patch stays put as it opens.
            const root = bubble.positionRoot
            if (!root || !root.parent || !visible) return Qt.point(0, 0)
            let dx = 0, dy = 0
            for (let item = bubble; item && item !== root; item = item.parent) {
                dx += item.x
                dy += item.y
            }
            return root.parent.mapToItem(bubble.backdrop, root.x + dx, root.y + dy)
        }
    }
    PanelBorder { edgeColor: bubble.host.messageBubbleRim }
}
