pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls.Material
import QtQuick.Effects
import QtMultimedia
import QtCore as Core

Item {
    id: mainWindow

    anchors.fill: parent
    z: 10000
    focus: !minimized

    FontLoader {
        id: geologicaFont
        source: "resources/fonts/geologica.ttf"
    }

    property string themeId: Settings.getTextSetting("themeKey", themeCatalog.defaultTheme)
    property var appWindow: mainWindow.Window.window
    readonly property var theme: appWindow?.theme ?? themeLoader.item
    readonly property var glassHost: appWindow?.selectionGlass ? appWindow : mainWindow
    readonly property alias selectionGlass: fallbackGlass
    readonly property color messageBubbleFill: Qt.tint(theme.background, theme.aroundZeroAccent)
    readonly property color messageBubbleRim: Qt.tint(messageBubbleFill, Qt.rgba(1, 1, 1, 0.01))
    GlassPreferences { id: fallbackGlass }

    property string type: "incoming"
    property string status: "calling"
    property string firstName: "Anonymous"
    property string lastName: contactsModel.getLastNameByKey(contactServer, contactPubKey)
    property string contactNameStyle: contactsModel.getNameStyleByKey(contactServer, contactPubKey)
    property string avatarSource: "resources/avatars/anonymous.svg"
    property string descriptionCall: qsTr("If this number matches yours and your conversation partner's, then your call is secure.")
    property bool descriptionCallVisible: true
    property string mainTitleText: qsTr("Incoming Call")
    property string mainCallInfo: ""
    property string contactPubKey: ""
    property string contactServer: ""
    property string dh_pub: ""
    property string dh_id: ""
    property real callId: 0
    readonly property bool talking: status === "active"
    readonly property bool incoming: type === "incoming" && status === "request"
    readonly property bool landscape: height < 460 && width > height
    readonly property bool edgeToEdge: AndroidSystemUi.available && AndroidSystemUi.edgeToEdge
    property real desktopHeaderHeight: 0
    readonly property real safeTopInset: desktopHeaderHeight + (edgeToEdge ? SafeArea.margins.top : 0)
    readonly property real safeBottomInset: edgeToEdge ? SafeArea.margins.bottom : 0
    readonly property real sideInset: edgeToEdge ? Math.max(SafeArea.margins.left, SafeArea.margins.right) : 0
    readonly property real buttonSize: landscape ? 46 : Math.min(60, Math.max(46, width * 0.14))
    readonly property real heroSize: Math.min(156, width * 0.352, height * (landscape ? 0.23 : 0.19))
    property bool minimized: false
    property Window desktopWindow: null

    function minimizeCall() {
        showVerificationHint = false
        if (desktopWindow) desktopWindow.showMinimized()
        else minimized = true
    }
    property bool showVerificationHint: false
    property double acceptedAt: 0
    property int elapsedSeconds: 0
    readonly property string duration: {
        const hrs = Math.floor(elapsedSeconds / 3600)
        const mins = Math.floor(elapsedSeconds / 60) % 60
        return (hrs ? hrs + ":" : "") + String(mins).padStart(2, "0")
                + ":" + String(elapsedSeconds % 60).padStart(2, "0")
    }
    readonly property int latency: talking ? callController.relayLatencyMs : -1
    readonly property int bars: latency < 0 ? 0 : latency < 100 ? 4 : latency < 200 ? 3 : latency < 400 ? 2 : 1

    onTalkingChanged: {
        if (talking) acceptedAt = Date.now()
        elapsedSeconds = 0
    }

    Timer {
        interval: 1000
        repeat: true
        running: mainWindow.talking
        onTriggered: mainWindow.elapsedSeconds = Math.max(0, Math.floor((Date.now() - mainWindow.acceptedAt) / 1000))
    }

    onMinimizedChanged: {
        showVerificationHint = false
        if (!minimized) {
            Qt.inputMethod.hide()
            forceActiveFocus()
        }
    }

    property var callController: callManager
    readonly property var video: talking ? callController.video ?? null : null
    readonly property bool showingVideo: videoSurface.active
    readonly property bool showControls: !showingVideo || controlsVisible || showVerificationHint
    property real controlsOpacity: showControls ? 1 : 0
    Behavior on controlsOpacity {
        enabled: mainWindow.showingVideo
        NumberAnimation { duration: 320; easing.type: Easing.InOutQuad }
    }
    property bool controlsVisible: true
    property bool pendingCamera: false
    property string videoWarning: ""

    function wakeControls() {
        controlsVisible = true
        if (showingVideo) hideControls.restart()
    }
    function warnVideo(reason) {
        videoWarning = reason
        clearWarning.restart()
        wakeControls()
    }
    function requestCamera() {
        if (!video?.available || AppSession.locked || !visible || minimized) return
        if (cameraAccess.status === Qt.PermissionStatus.Granted) {
            pendingCamera = false
            video.startCamera()
        } else if (cameraAccess.status === Qt.PermissionStatus.Denied) {
            pendingCamera = false
            warnVideo(qsTr("Allow camera access in system settings"))
        } else {
            pendingCamera = true
            cameraAccess.request()
        }
    }
    Core.CameraPermission {
        id: cameraAccess
        onStatusChanged: if (mainWindow.pendingCamera) Qt.callLater(mainWindow.requestCamera)
    }
    Connections {
        target: mainWindow.video
        function onFailed(message) { mainWindow.warnVideo(message) }
    }
    onVideoChanged: { pendingCamera = false; videoWarning = "" }
    onShowingVideoChanged: wakeControls()
    onShowVerificationHintChanged: if (!showVerificationHint) wakeControls()
    Timer {
        id: hideControls
        interval: 10000
        onTriggered: if (!mainWindow.showVerificationHint) mainWindow.controlsVisible = false
    }
    Timer {
        id: clearWarning
        interval: 3500
        onTriggered: mainWindow.videoWarning = ""
    }
    property var connectionBridge: connections
    property var accountManager: Account
    // Set by CallManager when the call was surfaced from an FCM push: the system
    // notification ringer is already ringing, so we must not also ring in-app.
    property bool externalRing: false

    function isValidAvatarSource(source) {
        return !!source && source !== "||"
    }

    function resolvedAvatarSource() {
        const contactAvatar = mainWindow.accountManager
            ? mainWindow.accountManager.getContactAvatarSource(mainWindow.contactServer, mainWindow.contactPubKey)
            : ""

        if (mainWindow.isValidAvatarSource(contactAvatar))
            return contactAvatar + "?t=" + Date.now()
        if (mainWindow.isValidAvatarSource(mainWindow.avatarSource))
            return mainWindow.avatarSource
        return ""
    }

    function fallbackInitial() {
        return mainWindow.firstName && mainWindow.firstName.length > 0 ? mainWindow.firstName[0] : "?"
    }

    readonly property string pendingRingPath: {
        if (mainWindow.type === "outgoing" && mainWindow.status === "calling")
            return ":/qt/qml/client/resources/sounds/outgoing_calling.wav"
        if (mainWindow.type === "incoming" && mainWindow.status === "request")
            return ":/qt/qml/client/resources/sounds/incoming_call_Default.wav"
        return ""
    }

    onPendingRingPathChanged: {
        if (!AndroidSystemUi.available) {
            // A cached sound may already be ready before the controller
            // sets the call type. play() also queues playback while loading.
            if (pendingRingPath && Settings.getBoolSetting("callSoundsEnabled", true)) {
                if (type === "outgoing") callingSound.play()
                else requestSound.play()
            }
            return
        }
        // For FCM-surfaced incoming calls the notification ringer already rings;
        // skip the in-app ringtone/vibration to avoid a double ring. Outgoing
        // calls are never external, so they always ring here.
        if (pendingRingPath !== "" && !(mainWindow.externalRing && mainWindow.type === "incoming")) {
            if (Settings.getBoolSetting("callSoundsEnabled", true))
                AndroidSystemUi.startRingtone(pendingRingPath, mainWindow.type === "outgoing")
            if (Settings.getBoolSetting("callVibrationEnabled", true) && mainWindow.type === "incoming")
                AndroidSystemUi.startCallVibration(0)
        } else {
            AndroidSystemUi.stopRingtone()
            AndroidSystemUi.stopCallVibration()
        }
    }

    function stopRingSounds() {
        callingSound.stop()
        requestSound.stop()
        if (AndroidSystemUi.available) {
            AndroidSystemUi.stopRingtone()
            AndroidSystemUi.stopCallVibration()
        }
    }

    function dismissCallView(playDiscardTone) {
        stopRingSounds()

        if (playDiscardTone)
            discardSound.play()

        if (mainWindow.callController && mainWindow.callController.dismissCallUi)
            mainWindow.callController.dismissCallUi()
        else
            mainWindow.visible = false
    }

    function closeCallView() {
        stopRingSounds()

        if (mainWindow.type === "error") {
            mainWindow.dismissCallView(true)
            return
        }

        discardSound.play()

        // The caller hanging up before the call is answered is a missed call
        // (call_cancel); ending an active call is a normal hang up
        // (call_discard).
        if (mainWindow.type === "outgoing" && mainWindow.status !== "active") {
            mainWindow.callController.cancel(
                mainWindow.contactServer,
                mainWindow.contactPubKey,
                mainWindow.callId,
                true,
                mainWindow.status
            )
        } else {
            mainWindow.callController.discard(
                mainWindow.contactServer,
                mainWindow.contactPubKey,
                mainWindow.callId,
                mainWindow.type === "outgoing",
                mainWindow.status
            )
        }
    }

    function acceptCallView() {
        if (AppSession.locked || mainWindow.status !== "request") return
        stopRingSounds()
        acceptSound.play()

        mainWindow.status = "active"
        mainWindow.descriptionCallVisible = true

        mainWindow.callController.accept(
            mainWindow.contactServer,
            mainWindow.contactPubKey,
            mainWindow.dh_pub,
            mainWindow.dh_id,
            mainWindow.callId
        )

        mainWindow.mainCallInfo = mainWindow.connectionBridge.getCallKeysFingerprint()
    }

    // Returning focus to the call must not leave the chat keyboard over its controls.
    onVisibleChanged: {
        if (!visible) pendingCamera = false
        if (visible && !minimized && parent) Qt.inputMethod.hide()
    }

    // The view can be torn down directly from C++ (e.g. when the caller cancels
    // an incoming call). Make sure the ringtone and vibration always stop.
    Component.onDestruction: mainWindow.stopRingSounds()

    ThemeCatalog {
        id: themeCatalog
    }

    Loader {
        id: themeLoader
        asynchronous: false
        active: true
        source: themeCatalog.sourceFor(mainWindow.themeId)
    }

    onThemeIdChanged: {
        themeLoader.source = themeCatalog.sourceFor(mainWindow.themeId)
    }

    SoundEffect {
        id: callingSound
        source: "resources/sounds/outgoing_calling.wav"
        loops: SoundEffect.Infinite
    }

    SoundEffect {
        id: requestSound
        source: "resources/sounds/incoming_call_Default.wav"
        loops: SoundEffect.Infinite
    }

    SoundEffect {
        id: discardSound
        source: "resources/sounds/call_discard.wav"
        loops: 0
    }

    SoundEffect {
        id: acceptSound
        source: "resources/sounds/accept_call.wav"
        loops: 0
    }

    Connections {
        target: mainWindow.connectionBridge

        function onCallAcceptReceived() {
            stopRingSounds()
            acceptSound.play()
            mainWindow.status = "active"
            mainWindow.mainCallInfo = mainWindow.connectionBridge.getCallKeysFingerprint()
            mainWindow.descriptionCallVisible = true
        }

        function onCallDiscardReceived(serverId, contactPubKey, callId, reason) {
            if (mainWindow.contactServer === serverId
                    && mainWindow.contactPubKey === contactPubKey
                    && mainWindow.callId === callId) {
                mainWindow.stopRingSounds()
                if (mainWindow.type === "error") {
                    mainWindow.dismissCallView(true)
                    return
                }
                discardSound.play()
                // The callee was busy on another call. Show "Contact is busy" and
                // leave teardown to CallManager, which keeps the view up briefly;
                // do not discard() here, to avoid a double teardown.
                if (reason === "busy") {
                    mainWindow.mainCallInfo = qsTr("Contact is busy")
                    return
                }
                // discard() records the "Discarded Call" message and closes the
                // view. The contact who was called declined it.
                mainWindow.callController.discard(
                    mainWindow.contactServer,
                    mainWindow.contactPubKey,
                    mainWindow.callId,
                    mainWindow.type === "outgoing",
                    mainWindow.status
                )
            }
        }

        // The caller cancelled (missed call). CallManager records the missed
        // call in C++; here we just stop ringing and dismiss the view.
        function onCallCancelReceived(serverId, contactPubKey, callId) {
            if (mainWindow.contactServer === serverId
                    && mainWindow.contactPubKey === contactPubKey
                    && mainWindow.callId === callId) {
                mainWindow.dismissCallView(true)
            }
        }
    }

    Keys.onReleased: function(event) {
        if (event.key === Qt.Key_Back || event.key === Qt.Key_Escape) {
            event.accepted = true
            if (mainWindow.showVerificationHint) mainWindow.showVerificationHint = false
            else if (mainWindow.talking) mainWindow.minimizeCall()
            else mainWindow.closeCallView()
        }
    }

    // Share the chat scroll button's round glass surface, rim and settings.
    component CallAction: ChatDownButton {
        id: action
        required property string label
        required property url glyph
        property color ink: mainWindow.theme.accent
        property bool crossed: false
        property real angle: 0
        host: mainWindow.glassHost
        glass: host.selectionGlass
        // The gradient already darkens the picture under the controls.
        glassTint: mainWindow.showingVideo ? Math.min(0.65, glass.tint / 100) : glass.tint / 100
        backdrop: callBackground
        positionRoot: actions
        width: actions.width / actions.count
        height: actions.height
        diameter: mainWindow.buttonSize
        Accessible.name: label
        focusPolicy: Qt.TabFocus
        onPressed: mainWindow.wakeControls()
        bottomInset: height - diameter
        contentItem: Item {
            opacity: action.enabled ? 1 : 0.55
            Item {
                anchors.horizontalCenter: parent.horizontalCenter
                width: action.diameter
                height: width
                ColorImage {
                    anchors.centerIn: parent
                    width: Math.round(action.diameter * 0.50)
                    height: width
                    source: action.glyph
                    accentColor: action.ink
                    rotation: action.angle
                }
                Rectangle {
                    visible: action.crossed
                    anchors.centerIn: parent
                    width: action.diameter * 0.6
                    height: 2
                    radius: 1
                    rotation: 45
                    color: action.ink
                }
            }
            Text {
                visible: mainWindow.talking || mainWindow.type === "error"
                anchors.bottom: parent.bottom
                width: parent.width - 4
                anchors.horizontalCenter: parent.horizontalCenter
                text: action.label
                font.family: geologicaFont.name
                font.pixelSize: mainWindow.width < 345 ? 10 : 11
                minimumPixelSize: 9
                fontSizeMode: Text.HorizontalFit
                horizontalAlignment: Text.AlignHCenter
                elide: Text.ElideRight
                color: mainWindow.showingVideo ? "white" : mainWindow.theme.text
            }
        }
    }

    Item {
        anchors.fill: parent
        visible: !mainWindow.minimized

        Rectangle {
            id: callBackground
            anchors.fill: parent
            color: mainWindow.theme.background
            // Sample the live picture and its shading, keeping the controls
            // outside this subtree so the glass never captures itself.
            CallVideoSurface {
                id: videoSurface
                anchors.fill: parent
                streams: mainWindow.video
                sideInset: mainWindow.sideInset
                topInset: header.y + header.height + 10
                bottomInset: height - actions.y + 10
                onWindowDragRequested: if (mainWindow.desktopWindow) mainWindow.desktopWindow.startSystemMove()
                onTapped: {
                    if (mainWindow.showVerificationHint) mainWindow.showVerificationHint = false
                    else if (mainWindow.showControls) mainWindow.controlsVisible = false
                    else mainWindow.wakeControls()
                }
            }
            Rectangle {
                anchors.fill: parent
                opacity: mainWindow.controlsOpacity
                visible: mainWindow.showingVideo && opacity > 0
                gradient: Gradient {
                    GradientStop { position: 0; color: "#b0000000" }
                    GradientStop { position: 0.34; color: "transparent" }
                    GradientStop { position: 0.64; color: "transparent" }
                    GradientStop { position: 1; color: "#b0000000" }
                }
            }
        }

        Item {
            id: header
            anchors.top: parent.top
            anchors.topMargin: mainWindow.safeTopInset + (mainWindow.landscape ? 0 : 6)
            anchors.horizontalCenter: parent.horizontalCenter
            width: parent.width - 2 * mainWindow.sideInset
            height: 48
            opacity: mainWindow.controlsOpacity
            visible: mainWindow.talking && opacity > 0
            z: 2

            AbstractButton {
                id: codeButton
                anchors.centerIn: parent
                width: Math.min(228, parent.width - 108)
                height: parent.height
                padding: 0
                Accessible.name: mainWindow.mainCallInfo
                Accessible.description: mainWindow.descriptionCall
                onClicked: mainWindow.showVerificationHint = !mainWindow.showVerificationHint
                background: Item {}
                contentItem: Text {
                    text: mainWindow.mainCallInfo
                    textFormat: Text.PlainText
                    font.family: "JetBrains Mono"
                    font.pixelSize: 18
                    font.weight: Font.Medium
                    fontSizeMode: Text.HorizontalFit
                    minimumPixelSize: 10
                    horizontalAlignment: Text.AlignHCenter
                    verticalAlignment: Text.AlignVCenter
                    color: mainWindow.showingVideo ? "white" : mainWindow.theme.accent
                }
            }
            MediaBubble {
                host: mainWindow.glassHost
                glass: host.selectionGlass
                backdrop: callBackground
                positionRoot: header
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.top: codeButton.bottom
                visible: mainWindow.showVerificationHint
                width: Math.min(310, parent.width - 32)
                height: hint.implicitHeight + 24
                Text {
                    id: hint
                    anchors.centerIn: parent
                    width: parent.width - 28
                    text: mainWindow.descriptionCall
                    color: mainWindow.theme.accent
                    font.family: geologicaFont.name
                    font.pixelSize: 13
                    wrapMode: Text.WordWrap
                    horizontalAlignment: Text.AlignHCenter
                }
            }
        }

        Column {
            id: identity
            opacity: mainWindow.controlsOpacity
            visible: opacity > 0 && !(mainWindow.showingVideo && mainWindow.showVerificationHint)
            width: parent.width - 32 - 2 * mainWindow.sideInset
            anchors.horizontalCenter: parent.horizontalCenter
            y: mainWindow.showingVideo ? header.y + header.height : Math.min(actions.y - height - 12, Math.max(header.y + header.height + 8,
                        mainWindow.landscape ? (actions.y - height + header.height) / 2
                                             : mainWindow.height * 0.275 - mainWindow.heroSize / 2))
            spacing: mainWindow.landscape ? 4 : 8

            Item {
                width: parent.width
                visible: !mainWindow.showingVideo
                height: mainWindow.heroSize
                Item {
                    id: voiceHalo
                    anchors.centerIn: parent
                    // VoiceWave draws a 42-unit circle inside its 48-unit canvas.
                    width: 48
                    height: width
                    scale: mainWindow.heroSize / 42
                    readonly property var colors: avatarImg.status === Image.Ready && mainWindow.accountManager
                        ? mainWindow.accountManager.avatarWaveColors(avatarImg.source.toString()) : []
                    property real level: mainWindow.talking ? Math.sqrt(mainWindow.callController.remoteVoiceLevel) : 0
                    Behavior on level {
                        NumberAnimation { duration: 155; easing.type: Easing.OutQuad }
                    }
                    visible: level > 0
                    opacity: Math.min(1, level * 4) * (colors.length ? 1 : 0.5)

                    VoiceWave {
                        level: voiceHalo.level
                        tint: voiceHalo.colors[0] ?? mainWindow.theme.accent
                        deformation: 0.80
                        travelDirection: 1
                        opacity: 0.57
                        peakScale: 1 + 0.28 * level
                    }
                    VoiceWave {
                        level: voiceHalo.level
                        tint: voiceHalo.colors[1] ?? mainWindow.theme.accent
                        deformation: 0.43
                        travelDirection: -1
                        rotation: 38
                        opacity: 0.64
                        peakScale: 1 + 0.18 * level
                    }
                    VoiceWave {
                        level: voiceHalo.level
                        tint: voiceHalo.colors[2] ?? mainWindow.theme.accent
                        deformation: 0.08
                        travelDirection: 1
                        rotation: -22
                        opacity: 0.72
                        peakScale: 1 + 0.085 * level
                    }
                }
                Rectangle {
                    id: avatarContainer
                    width: mainWindow.heroSize
                    height: mainWindow.heroSize
                    radius: width / 2
                    color: Qt.tint(mainWindow.theme.background, mainWindow.theme.minimumAccent)
                    anchors.centerIn: parent
                    z: 2

                    Text {
                        anchors.centerIn: parent
                        text: mainWindow.fallbackInitial()
                        font.pixelSize: 34
                        font.family: geologicaFont.name
                        color: mainWindow.theme.accent
                        // Show the initial whenever no avatar image is actually
                        // displayed — empty source, a load error (e.g. an SVG
                        // fallback that doesn't render on Android) or still
                        // loading. Keying off source alone left the circle empty.
                        visible: avatarImg.status !== Image.Ready
                    }

                    Image {
                        id: avatarImg
                        anchors.fill: parent
                        visible: false
                        source: mainWindow.resolvedAvatarSource()
                        cache: false
                        fillMode: Image.PreserveAspectCrop
                        sourceSize: Qt.size(width * Screen.devicePixelRatio, height * Screen.devicePixelRatio)
                        smooth: true
                        antialiasing: true
                        layer.enabled: true
                        layer.smooth: true
                    }

                    Connections {
                        target: mainWindow.connectionBridge

                        function onContactAvatarChanged(updatedServerId, updatedPubKeyFingerprint) {
                            if (updatedServerId === mainWindow.contactServer && updatedPubKeyFingerprint === mainWindow.contactPubKey)
                                avatarImg.source = mainWindow.resolvedAvatarSource()
                        }
                    }

                    Rectangle {
                        id: avatarMask
                        anchors.fill: parent
                        radius: avatarContainer.radius
                        visible: false
                        layer.enabled: true
                        layer.smooth: true
                    }

                    MultiEffect {
                        anchors.fill: parent
                        source: avatarImg
                        maskEnabled: true
                        maskSource: avatarMask
                        visible: avatarImg.status === Image.Ready
                        smooth: true
                        antialiasing: true
                        maskSpreadAtMin: 1.0
                        maskThresholdMin: 0.6
                    }
                }
            }

            Item { visible: !mainWindow.showingVideo; width: 1; height: mainWindow.landscape ? 0 : Math.round(mainWindow.heroSize * 0.105) }

            StyledName {
                width: parent.width
                firstName: mainWindow.firstName
                lastName: mainWindow.lastName
                styleCss: mainWindow.showingVideo ? "" : mainWindow.contactNameStyle
                fontFamily: geologicaFont.name
                fallbackColor: mainWindow.showingVideo ? "white" : mainWindow.theme.accent
                pixelSize: mainWindow.showingVideo ? 18 : mainWindow.landscape ? 20 : Math.round(Math.max(22, Math.min(30, mainWindow.width * 0.07)))
                fontWeight: Font.Medium
                horizontalAlignment: Text.AlignHCenter
                elide: Text.ElideRight
            }

            Row {
                anchors.horizontalCenter: parent.horizontalCenter
                spacing: 6
                Row {
                    anchors.verticalCenter: parent.verticalCenter
                    visible: mainWindow.talking
                    spacing: 1.5
                    height: 12
                    Repeater {
                        model: 4
                        Rectangle {
                            required property int index
                            anchors.bottom: parent.bottom
                            width: 3
                            height: 3 + index * 3
                            radius: 0.8
                            color: mainWindow.showingVideo ? "white" : mainWindow.theme.halfAccent
                            opacity: index < mainWindow.bars ? 1 : 0.25
                        }
                    }
                }
                Text {
                    text: mainWindow.talking ? mainWindow.duration : mainWindow.mainCallInfo
                    horizontalAlignment: Text.AlignHCenter
                    font.family: geologicaFont.name
                    font.pixelSize: 15
                    font.features: ({ "tnum": 1 })
                    color: mainWindow.showingVideo ? "white" : mainWindow.theme.halfAccent
                }
            }

            Text {
                width: parent.width
                visible: mainWindow.type === "error"
                text: mainWindow.descriptionCall
                textFormat: Text.PlainText
                font.pixelSize: 13
                font.family: geologicaFont.name
                wrapMode: Text.Wrap
                maximumLineCount: 3
                elide: Text.ElideRight
                horizontalAlignment: Text.AlignHCenter
                color: mainWindow.showingVideo ? "white" : mainWindow.theme.halfAccent
            }
        }

        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.bottom: actions.top
            anchors.bottomMargin: 10
            width: parent.width - 32
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.Wrap
            text: mainWindow.videoWarning
            visible: text.length > 0
            color: mainWindow.showingVideo ? "white" : mainWindow.theme.text
            style: mainWindow.showingVideo ? Text.Outline : Text.Normal
            styleColor: "#88000000"
            font.family: geologicaFont.name
            font.pixelSize: 14
        }

        Row {
            id: actions
            opacity: mainWindow.controlsOpacity
            visible: opacity > 0
            readonly property int count: mainWindow.talking ? 4 : mainWindow.incoming ? 2 : 1
            width: Math.min(parent.width - 2 * mainWindow.sideInset, count * 116) * (mainWindow.talking ? 0.94 : 1)
            height: mainWindow.buttonSize + (mainWindow.landscape ? 19 : 23)
            anchors.bottom: parent.bottom
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.bottomMargin: Math.max(mainWindow.landscape ? 8 : 20, mainWindow.safeBottomInset + 6)

            CallAction {
                visible: mainWindow.talking
                readonly property bool switchCamera: !!mainWindow.video?.cameraActive
                readonly property bool routed: AndroidSystemUi.available && AndroidSystemUi.speakerphoneOn
                enabled: !switchCamera || (!!mainWindow.video?.canFlip && mainWindow.video.localVisible)
                crossed: !switchCamera && !AndroidSystemUi.available && mainWindow.callController.speakerMuted
                glyph: switchCamera ? "resources/flip-camera.svg"
                       : AndroidSystemUi.available && !routed ? "resources/speaker-quiet.svg" : "resources/speaker.svg"
                label: switchCamera ? qsTr("Switch camera") : qsTr("Speaker")
                Accessible.checked: !switchCamera && (routed || crossed)
                onClicked: {
                    if (switchCamera) mainWindow.video.flip()
                    else if (AndroidSystemUi.available) AndroidSystemUi.toggleSpeakerphone()
                    else mainWindow.callController.speakerMuted = !crossed
                }
            }
            CallAction {
                visible: mainWindow.talking
                enabled: !!mainWindow.video?.available
                glyph: "resources/video-camera.svg"
                label: crossed ? qsTr("Start video") : qsTr("Stop video")
                crossed: !mainWindow.video?.enabled
                Accessible.checked: !crossed
                onClicked: {
                    if (crossed) mainWindow.requestCamera()
                    else mainWindow.video.stopCamera()
                }
            }
            CallAction {
                visible: mainWindow.talking
                glyph: "resources/mic.svg"
                label: crossed ? qsTr("Unmute") : qsTr("Mute")
                crossed: mainWindow.callController.microphoneMuted
                Accessible.checked: crossed
                onClicked: mainWindow.callController.microphoneMuted = !crossed
            }
            CallAction {
                glyph: mainWindow.type === "error" ? "resources/close.svg" : "resources/call.svg"
                angle: mainWindow.type === "error" ? 0 : 135
                surfaceTint: mainWindow.talking ? mainWindow.theme.redAccent : mainWindow.theme.background
                glassTint: glass.tint / 100
                ink: mainWindow.talking ? "white" : mainWindow.theme.redAccent
                label: mainWindow.type === "error" ? qsTr("Close")
                       : mainWindow.incoming ? qsTr("Decline")
                       : mainWindow.talking ? qsTr("End call") : qsTr("Cancel")
                onClicked: mainWindow.closeCallView()
            }
            CallAction {
                visible: mainWindow.incoming
                glyph: "resources/call.svg"
                label: qsTr("Answer")
                onClicked: mainWindow.acceptCallView()
            }
        }
    }

    AbstractButton {
        visible: mainWindow.minimized
        anchors.top: parent.top
        anchors.topMargin: mainWindow.safeTopInset + 6
        anchors.horizontalCenter: parent.horizontalCenter
        width: returnRow.implicitWidth + 32
        height: 44
        Accessible.name: qsTr("Return to call")
        onClicked: mainWindow.minimized = false
        background: ContinuousRectangle {
            radius: height / 2
            color: Qt.tint(mainWindow.theme.background, mainWindow.theme.minimumAccent)
            PanelBorder { edgeColor: mainWindow.theme.lowAccent }
        }
        contentItem: Item {
            Row {
                id: returnRow
                anchors.centerIn: parent
                spacing: 8
                ColorImage {
                    anchors.verticalCenter: parent.verticalCenter
                    width: 16
                    height: width
                    source: "resources/call.svg"
                    accentColor: mainWindow.theme.accent
                }
                Text {
                    text: mainWindow.duration
                    font.family: geologicaFont.name
                    font.pixelSize: 14
                    color: mainWindow.theme.text
                }
            }
        }
    }
}
