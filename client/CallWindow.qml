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

    flags: Platform.useMacWindowFrame
           ? Qt.Window | Qt.ExpandedClientAreaHint | Qt.NoTitleBarBackgroundHint
           : Qt.FramelessWindowHint
    width: 640
    height: 640
    minimumHeight: 480
    minimumWidth: 360
    color: theme.background
    visible: false
    title: Platform.useMacWindowFrame ? "" : qsTr("Call")
    onClosing: function(event) {
        event.accepted = false
        callView.closeCallView()
    }
    Material.theme: Material.Dark
    Material.accent: theme.accent

    MobileCallView {
        id: callView
        anchors.topMargin: topPanel.height
        desktopWindow: mainWindow
        appWindow: mainWindow.themeSource
    }

    Rectangle { // top panel
        id: topPanel
        width: parent.width
        height: Platform.useMacWindowFrame ? 5 + Math.max(25, SafeArea.margins.top) : 25

        color: theme.background

        MouseArea {
            anchors.fill: parent
            anchors.leftMargin: Platform.useMacWindowFrame ? 82 : 0
            onPressed: mainWindow.startSystemMove()
        }

        Row {
            visible: !Platform.useMacWindowFrame
            anchors.left: parent.left
            anchors.leftMargin: 11
            anchors.verticalCenter: parent.verticalCenter
            spacing: 8

            Logo {
                anchors.verticalCenter: parent.verticalCenter
                width: 11
                height: 12
                accentColor: mainWindow.theme.accent
            }
            Text {
                text: "patronus"
                color: mainWindow.theme.accent
                font.pixelSize: 11
                font.family: "Inter"
                font.weight: Font.Bold
            }
        }

        RowLayout {
            visible: !Platform.useMacWindowFrame
            anchors.right: parent.right
            height: parent.height
            spacing: 0

            PanelButton {
                icon.source: "resources/minimize.svg"
                icon.width: 4
                icon.height: 1
                icon.color: mainWindow.theme.accent
                onClicked: mainWindow.showMinimized()
            }

            PanelButton {
                icon.source: "resources/close.svg"
                icon.color: hovered ? mainWindow.theme.background : mainWindow.theme.accent
                panelBackground: hovered ? mainWindow.theme.redAccent : "transparent"
                onClicked: callView.closeCallView()
            }
        }
    }
}
