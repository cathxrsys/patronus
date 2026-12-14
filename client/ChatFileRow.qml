import QtQuick
import QtQuick.Controls.Material
import QtQuick.Shapes

Item {
    id: row
    required property var document
    required property string details
    required property url fileIcon
    required property color foreground
    required property color secondary
    required property color iconColor
    property bool busy: false
    property real progress: 0
    property string status: ""
    readonly property bool standalone: document.index < 0

    signal activated()
    signal cancelRequested()
    signal menuRequested(real x, real y)

    implicitHeight: Math.max(circle.height, labels.implicitHeight)
    FontLoader { id: geologica; source: "resources/fonts/geologica.ttf" }

    Rectangle {
        id: circle
        anchors.left: parent.left
        anchors.verticalCenter: parent.verticalCenter
        width: row.standalone ? 50 : 40
        height: width
        radius: width / 2
        color: row.foreground
        ColorImage {
            anchors.centerIn: parent
            width: parent.width * 0.6
            height: width
            source: row.busy ? "resources/file-icons/close-thick.svg"
                : row.document.path ? row.fileIcon : "resources/file-icons/download.svg"
            accentColor: row.iconColor
        }
        Shape {
            anchors.fill: parent
            visible: row.busy
            layer.enabled: visible
            layer.samples: 4
            ShapePath {
                strokeWidth: 2
                strokeColor: row.iconColor
                fillColor: "transparent"
                capStyle: ShapePath.RoundCap
                PathAngleArc {
                    centerX: circle.radius
                    centerY: circle.radius
                    radiusX: circle.radius - 3
                    radiusY: circle.radius - 3
                    startAngle: -90
                    sweepAngle: Math.max(6, 360 * row.progress)
                }
            }
        }
    }

    Column {
        id: labels
        anchors.left: circle.right
        anchors.leftMargin: 10
        anchors.right: parent.right
        anchors.rightMargin: options.visible ? options.width : 0
        anchors.verticalCenter: parent.verticalCenter
        spacing: 2
        Text {
            width: parent.width
            text: row.document.name
            textFormat: Text.PlainText
            elide: Text.ElideMiddle
            color: row.foreground
            font.family: geologica.name
            font.pixelSize: row.standalone ? 12 : 13
            font.weight: row.standalone ? Font.Bold : Font.Medium
        }
        Text {
            width: parent.width
            text: row.details
            textFormat: Text.PlainText
            elide: Text.ElideRight
            color: row.secondary
            opacity: 0.8
            font.family: geologica.name
            font.pixelSize: 11
        }
        Text {
            width: parent.width
            visible: row.busy && row.status.length > 0
            text: row.status
            elide: Text.ElideRight
            color: row.secondary
            font.family: geologica.name
            font.pixelSize: 11
        }
    }

    MouseArea {
        anchors.fill: parent
        acceptedButtons: Platform.isMobile ? Qt.LeftButton : Qt.LeftButton | Qt.RightButton
        cursorShape: Qt.PointingHandCursor
        pressAndHoldInterval: 400
        onPressAndHold: mouse => {
            if (Platform.isMobile) row.menuRequested(mouse.x, mouse.y)
            else mouse.accepted = false
        }
        onClicked: mouse => {
            if (mouse.button === Qt.RightButton)
                row.menuRequested(mouse.x, mouse.y)
            else if (row.busy && mouse.x <= circle.width)
                row.cancelRequested()
            else
                row.activated()
        }
    }
    AbstractButton {
        id: options
        visible: Platform.isMobile
        anchors.right: parent.right
        anchors.rightMargin: -4
        anchors.verticalCenter: parent.verticalCenter
        width: 40
        height: 40
        padding: 10
        Accessible.name: row.document.name
        contentItem: ColorImage {
            source: "resources/menu.svg"
            accentColor: row.foreground
        }
        onClicked: row.menuRequested(x + width / 2, y + height / 2)
    }
}
