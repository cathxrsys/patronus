import QtQuick

// Grow from the popup's transformOrigin without changing the layout or
// offset used by Qt to keep menus inside the window.
Transition {
    id: motion
    property bool closing: false
    NumberAnimation {
        property: "opacity"
        from: motion.closing ? 1 : 0
        to: motion.closing ? 0 : 1
        duration: motion.closing ? 90 : 120
        easing.type: motion.closing ? Easing.InQuad : Easing.OutQuad
    }
    NumberAnimation {
        property: "scale"
        from: motion.closing ? 1 : 0.9
        to: motion.closing ? 0.95 : 1
        duration: motion.closing ? 100 : 175
        easing.type: motion.closing ? Easing.InQuad : Easing.OutCubic
    }
}
