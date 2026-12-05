import QtQuick

Rectangle {
    id: circle
    required property bool showGradient
    radius: width / 2

    ShaderEffect {
        anchors.fill: parent
        visible: circle.showGradient
        property color accent: Qt.rgba(circle.color.r, circle.color.g, circle.color.b, 1)
        fragmentShader: "qrc:/shaders/avatarGradient.frag.qsb"
    }
}
