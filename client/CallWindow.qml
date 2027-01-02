import QtQuick
import QtQuick.Layouts
import QtQuick.Controls.Material

Window {
    id: mainWindow

    // Expose the same call state and lock-screen actions as the embedded view.
    property var themeSource
    readonly property var theme: callView.theme
    property alias type: callView.type
    property alias status: callView.status
    property alias firstName: callView.firstName
    property alias avatarSource: callView.avatarSource
    property alias descriptionCall: callView.descriptionCall
    property alias descriptionCallVisible: callView.descriptionCallVisible
    property alias mainTitleText: callView.mainTitleText
    property alias mainCallInfo: callView.mainCallInfo
    property alias contactPubKey: callView.contactPubKey
    property alias contactServer: callView.contactServer
    property alias dh_pub: callView.dh_pub
    property alias dh_id: callView.dh_id
    property alias callId: callView.callId
    property alias externalRing: callView.externalRing

    function acceptCallView() { callView.acceptCallView() }
    function closeCallView() { callView.closeCallView() }

    // This is a separate desktop window even when the chat previews a phone.
    readonly property bool nativeMacFrame: Platform.os === "osx"
    flags: nativeMacFrame
           ? Qt.Window | Qt.ExpandedClientAreaHint | Qt.NoTitleBarBackgroundHint
           : Qt.FramelessWindowHint
    width: 640
    height: 640
    minimumHeight: 480
    minimumWidth: 360
    color: theme.background
    visible: false
    title: nativeMacFrame ? "" : qsTr("Call")
    onClosing: function(event) {
        event.accepted = false
        callView.closeCallView()
    }
    Material.theme: Material.Dark
    Material.accent: theme.accent

    MobileCallView {
        id: callView
        anchors.topMargin: showingVideo ? 0 : topPanel.height
        desktopHeaderHeight: showingVideo ? topPanel.height : 0
        desktopWindow: mainWindow
        appWindow: mainWindow.themeSource
    }

    Rectangle { // top panel
        id: topPanel
        z: callView.z + 1
        width: parent.width
        height: mainWindow.nativeMacFrame ? 5 + Math.max(25, SafeArea.margins.top) : 25

        color: callView.showingVideo ? "#44000000" : theme.background

        MouseArea {
            anchors.fill: parent
            anchors.leftMargin: mainWindow.nativeMacFrame ? 82 : 0
            onPressed: mainWindow.startSystemMove()
        }

        Row {
            visible: !mainWindow.nativeMacFrame
            anchors.left: parent.left
            anchors.leftMargin: 11
            anchors.verticalCenter: parent.verticalCenter
            spacing: 8

            Logo {
                anchors.verticalCenter: parent.verticalCenter
                width: 11
                height: 12
                accentColor: callView.showingVideo ? "white" : mainWindow.theme.accent
            }
            Text {
                text: "patronus"
                color: callView.showingVideo ? "white" : mainWindow.theme.accent
                font.pixelSize: 11
                font.family: "Inter"
                font.weight: Font.Bold
            }
        }

        RowLayout {
            visible: !mainWindow.nativeMacFrame
            anchors.right: parent.right
            height: parent.height
            spacing: 0

            PanelButton {
                icon.source: "resources/minimize.svg"
                icon.width: 4
                icon.height: 1
                icon.color: callView.showingVideo ? "white" : mainWindow.theme.accent
                onClicked: mainWindow.showMinimized()
            }

            PanelButton {
                icon.source: "resources/close.svg"
                icon.color: hovered ? mainWindow.theme.background : callView.showingVideo ? "white" : mainWindow.theme.accent
                panelBackground: hovered ? mainWindow.theme.redAccent : "transparent"
                onClicked: callView.closeCallView()
            }
        }
    }

    // Keep the native resize grips above both the picture and the title bar.
    Repeater {
        model: Platform.showResizeHandles ? [
            Qt.LeftEdge, Qt.RightEdge, Qt.TopEdge, Qt.BottomEdge,
            Qt.LeftEdge | Qt.TopEdge, Qt.RightEdge | Qt.TopEdge,
            Qt.LeftEdge | Qt.BottomEdge, Qt.RightEdge | Qt.BottomEdge
        ] : []
        delegate: MouseArea {
            required property int modelData
            readonly property bool horizontal: (modelData & (Qt.LeftEdge | Qt.RightEdge)) !== 0
            readonly property bool vertical: (modelData & (Qt.TopEdge | Qt.BottomEdge)) !== 0
            readonly property bool corner: horizontal && vertical
            readonly property int grip: corner ? 12 : 6
            z: topPanel.z + (corner ? 2 : 1)
            width: horizontal ? grip : parent.width
            height: vertical ? grip : parent.height
            x: (modelData & Qt.RightEdge) ? parent.width - width : 0
            y: (modelData & Qt.BottomEdge) ? parent.height - height : 0
            cursorShape: !corner ? (horizontal ? Qt.SizeHorCursor : Qt.SizeVerCursor)
                         : modelData === (Qt.LeftEdge | Qt.TopEdge) || modelData === (Qt.RightEdge | Qt.BottomEdge)
                           ? Qt.SizeFDiagCursor : Qt.SizeBDiagCursor
            onPressed: mainWindow.startSystemResize(modelData)
        }
    }
}
