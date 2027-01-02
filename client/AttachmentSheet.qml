pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Effects
import QtCore
import QtQuick.Shapes

Popup {
    id: sheet
    required property var host
    required property var bridge
    required property var glass
    property bool allowSecret: false
    property int pendingSeconds: -1
    property var pendingOriginals: []
    signal sendRequested(var paths, bool asFiles, string caption, int seconds, var uris)
    parent: host.contentItem
    width: parent.width
    height: parent.height
    padding: 0
    margins: 0
    modal: true
    dim: false
    focus: true
    closePolicy: Popup.NoAutoClose
    background: null

    readonly property color ink: host.theme.text
    readonly property color accent: host.theme.accent
    readonly property real bottom: host.safeBottomInset + 18
    readonly property real listBottomMargin: choosing ? bottom + caption.height + caption.inset + 12
                                                     : host.safeBottomInset + tabs.occupiedHeight + 12
    readonly property real maximum: height - host.safeTopInset
    readonly property real initial: Math.min(maximum, Math.max(390, height * 0.65))
    property real extent: initial
    property int generation: 0
    property int access: 0
    property bool avatarMode: false
    property bool files: false
    property bool originals: false
    property bool loading: false
    property bool more: false
    property bool copying: false
    property bool browsing: false
    property bool cameraOpen: false
    property bool requestingCamera: false
    property int offset: 0
    property int mediaCount: 0
    property string folderId: ""
    property string folderName: ""
    property bool foldersOpen: false
    property bool fetchingFolders: false
    property var folders: []
    property var selected: []
    property var selectionInfo: ({})
    property var localPaths: ({})
    property bool imported: false
    property string pendingCaption: ""
    property string initialCaption: ""
    property int pendingCount: 0
    property bool sendingPreview: false
    property string warning: ""
    readonly property bool documents: files || originals
    readonly property bool busy: copying || browsing
    readonly property bool expanded: panel.height >= maximum - 1
    readonly property bool choosing: selected.length > 0
    readonly property bool hasHeader: !files && (expanded || originals || folderId !== "" || imported)
    // GridView and the viewer share a stable, full-length virtual model.
    // Only the pages near the viewport have metadata and thumbnails.
    property var pages: ({})
    property var pendingPages: ({})
    property url previewUrl: ""
    property string previewPath: ""
    property int previewIndex: -1
    property bool previewFailed: false
    ListModel { id: library }

    function openGallery(forAvatar, draft = "") {
        if (visible) return
        avatarMode = forAvatar
        initialCaption = forAvatar ? "" : draft
        open()
    }

    function resetRows() {
        mediaCount = 0
        pages = {}
        pendingPages = {}
        library.clear()
        scrollHold.stop()
        fetchVisible.stop()
    }

    function pageStart(i) {
        return i - i % bridge.pageSize
    }

    function ensurePage(i) {
        if (files || imported || i < 0 || i >= mediaCount) return
        const start = pageStart(i)
        if (pages[start] || pendingPages[start]) return
        pendingPages[start] = true
        bridge.load(false, start, generation, folderId, avatarMode)
    }

    function previewItem(i) {
        if (i < 0 || i >= mediaCount) return null
        if (imported || files) return library.get(i)
        const start = pageStart(i)
        return pages[start]?.[i - start] || null
    }

    // Throttle jumps during fast scrolling. Don't walk through every skipped
    // page on the way to a distant month.
    Timer {
        id: fetchVisible
        interval: 45
        onTriggered: {
            if (!grid.visible || !sheet.mediaCount || grid.cellHeight <= 0) return
            const first = grid.firstVisible
            const last = Math.min(sheet.mediaCount - 1, first + Math.ceil(grid.height / grid.cellHeight) * 3 + 3)
            sheet.ensurePage(first)
            sheet.ensurePage(last)
            if (!fastScroll.pressed) {
                sheet.ensurePage(first - 12)
                sheet.ensurePage(last + 12)
            }
        }
    }

    function previewAt(i) {
        const item = previewItem(i)
        previewFailed = false
        previewUrl = ""
        previewPath = ""
        previewIndex = i
        if (!item || localPaths[item.uri]) {
            bridge.preview("")
            if (item) { previewUrl = item.uri; previewPath = localPaths[item.uri] }
        } else {
            bridge.preview(item.uri)
        }
        if (i >= 0) {
            ensurePage(i)
            ensurePage(i + 2)
            ensurePage(i - 2)
        }
    }
    function openPreview(i) {
        if (avatarMode) {
            const item = previewItem(i)
            if (busy || !item || !item.image) return
            warning = ""
            copying = true
            bridge.prepare([{uri: item.uri, name: item.name}], generation)
            return
        }
        caption.hideInput()
        host.openAttachmentViewer(sheet, i)
    }
    function back() {
        if (busy) return
        if (cameraOpen) {
            if (!cameraView.cameraBusy) cameraOpen = false
        } else if (foldersOpen) {
            foldersOpen = false
        } else if (caption.emojiOpen || caption.inset > 0) {
            caption.hideInput()
        } else if (choosing) {
            clearSelection()
            if (imported) showPage(files, originals)
        } else if (imported) {
            showPage(files, originals)
        } else if (folderId) {
            chooseFolder("", "")
        } else if (originals) {
            showPage(true, false)
        } else if (expanded) {
            settle(initial)
        } else {
            close()
        }
    }

    function clearSelection() {
        selected = []
        selectionInfo = {}
        caption.hideInput()
    }
    function showPage(fileTab, originalMode) {
        clearSelection()
        localPaths = {}
        imported = false
        files = fileTab
        originals = originalMode
        warning = ""
        chooseFolder("", "")
    }

    function chooseFolder(id, name) {
        foldersOpen = false
        folderId = id
        folderName = name
        reload()
    }
    function showFolders() {
        if (foldersOpen) {
            foldersOpen = false
            return
        }
        caption.hideInput()
        if (!expanded) settle(maximum)
        foldersOpen = true
        if (!folders.length && !fetchingFolders) {
            fetchingFolders = true
            bridge.folders(generation, avatarMode)
        }
    }
    function reload() {
        generation++
        fetchingFolders = false
        more = false
        resetRows()
        offset = 0
        more = files
        loading = true
        grid.positionViewAtBeginning()
        recent.positionViewAtBeginning()
        bridge.load(files, 0, generation, folderId, avatarMode)
    }

    function nextPage() {
        if (loading || !more || busy || imported) return
        loading = true
        bridge.load(files, offset, generation, folderId, avatarMode)
    }

    function toggle(item) {
        if (!item || busy) return
        const uri = item.uri
        let copy = selected.slice()
        const i = copy.indexOf(uri)
        if (i < 0) {
            copy.push(uri)
            // Snapshot names before switching folders invalidates ListModel rows.
            selectionInfo[uri] = {uri: uri, name: item.name}
        } else {
            copy.splice(i, 1)
            delete selectionInfo[uri]
        }
        selected = copy
        if (!copy.length) caption.hideInput()
    }

    // Camera and system picker already returned private local copies. Give
    // them the same explicit send step, without a second copy or chat draft.
    function showImported(paths) {
        if (!paths.length) return
        generation++
        warning = ""
        // Only a second visit to the document picker extends the current list.
        // The camera and the gallery fallback start their own selection.
        const append = files && imported
        if (!append) {
            clearSelection()
            imported = true
            more = loading = false
            resetRows()
        }
        const map = append ? Object.assign({}, localPaths) : {}
        for (const path of paths) {
            const info = fileTransferManager.classifyFile(path)
            const item = {uri: host.toLocalFileUrl(path).toString(), name: info.name,
                          bytes: Number(info.size), modified: 0, image: info.isImage, video: info.isVideo}
            if (map[item.uri]) continue
            map[item.uri] = path
            library.append(item)
            toggle(item)
        }
        localPaths = map
        mediaCount = library.count
        grid.positionViewAtBeginning()
        recent.positionViewAtBeginning()
    }

    function attach(text, singleItem = null, seconds = -1) {
        if (busy) return
        // A send from the viewer always refers to its current page. Leave the
        // grid selection and its separate caption intact if preparation fails.
        const items = singleItem ? [{ uri: singleItem.uri, name: singleItem.name }]
                                 : selected.map(uri => selectionInfo[uri])
        if (!items.length) return
        warning = ""
        sendingPreview = !!singleItem
        pendingCount = items.length
        pendingCaption = text
        pendingSeconds = seconds
        pendingOriginals = items.map(item => item.uri)
        copying = true
        if (imported) finishSend(items.map(item => localPaths[item.uri]))
        else bridge.prepare(items, generation)
    }
    function finishSend(paths) {
        copying = false
        if (paths.length !== pendingCount) {
            warning = qsTr("Some files could not be attached")
            return
        }
        if (sendingPreview) host.closeAttachmentViewer(sheet)
        sendRequested(paths, documents, pendingCaption, pendingSeconds, pendingOriginals)
    }

    function browse() {
        if (busy) return
        if (avatarMode) {
            // Single-photo system fallback for limited library access.
            Account.selectAvatar()
            return
        }
        Qt.inputMethod.commit()
        caption.hideInput()
        browsing = true
        bridge.browse(!files, generation)
    }

    function request() {
        bridge.requestAccess(avatarMode)
        permissionPoll.start()
    }
    function settle(targetHeight) {
        snap.stop()
        snap.to = targetHeight
        snap.start()
    }

    onAboutToShow: {
        extent = initial
        folders = []
        foldersOpen = false
        access = bridge.access(avatarMode)
        showPage(false, false)
        caption.setDraft(initialCaption)
        if (access === 0) request()
        else if (access < 0) permissionPoll.start()
    }
    onAboutToHide: {
        cameraOpen = false
        caption.hideInput()
    }
    onClosed: {
        snap.stop()
        permissionPoll.stop()
        generation++
        more = false
        requestingCamera = cameraOpen = copying = browsing = false
        clearSelection()
        caption.clear()
        initialCaption = pendingCaption = ""
        foldersOpen = false
        localPaths = {}
        resetRows()
    }
    enter: Transition {
        NumberAnimation { target: panel; property: "slide"; from: 1; to: 0; duration: 250; easing.type: Easing.OutCubic }
        NumberAnimation { target: shade; property: "opacity"; from: 0; to: 1; duration: 200 }
    }
    exit: Transition {
        NumberAnimation { target: panel; property: "slide"; to: 1; duration: 180; easing.type: Easing.InQuad }
        NumberAnimation { target: shade; property: "opacity"; to: 0; duration: 180 }
    }
    Timer {
        id: permissionPoll
        interval: 200
        repeat: true
        onTriggered: {
            const result = sheet.bridge.access(sheet.avatarMode)
            if (result < 0) return
            stop()
            sheet.access = result
            sheet.folders = []
            sheet.reload()
        }
    }
    Connections {
        target: sheet.bridge
        function onPreviewReady(url, path) {
            sheet.previewPath = path
            sheet.previewFailed = !url.toString()
            sheet.previewUrl = url
        }
        function onFoldersLoaded(token, groups, error) {
            if (token !== sheet.generation) return
            sheet.fetchingFolders = false
            sheet.folders = Array.from(groups)
            if (error) {
                sheet.foldersOpen = false
                sheet.warning = qsTr("Could not load files")
            }
        }
        function onLoaded(token, start, items, total, hasMore, error) {
            if (token !== sheet.generation) return
            sheet.loading = false
            if (sheet.files) {
                for (const item of items) library.append(item)
                sheet.mediaCount = library.count
                sheet.offset = start + sheet.bridge.pageSize
                sheet.more = hasMore
            } else {
                delete sheet.pendingPages[start]
                if (!error) {
                    sheet.pages[start] = Array.from(items)
                    if (start === 0) sheet.mediaCount = Math.max(total, items.length)
                    sheet.pagesChanged()
                }
                if (sheet.previewIndex >= 0 && sheet.pageStart(sheet.previewIndex) === start) {
                    if (sheet.previewItem(sheet.previewIndex)) sheet.previewAt(sheet.previewIndex)
                    else sheet.previewFailed = true
                }
            }
            if (error && sheet.access > 0) sheet.warning = qsTr("Could not load files")
        }
        function onPrepared(token, paths) {
            if (token !== sheet.generation) return
            if (sheet.avatarMode) {
                sheet.copying = false
                if (paths.length === 1) Account.editAvatar(paths[0])
                else sheet.warning = qsTranslate("AvatarCropDialog", "Could not open this image.")
            } else if (sheet.browsing) {
                sheet.browsing = false
                sheet.showImported(paths)
            } else if (sheet.copying) {
                sheet.finishSend(paths)
            }
        }
    }

    function thumb(uri) {
        return "image://attachment/" + encodeURIComponent(uri)
    }

    component Bubble: MediaBubble {
        host: sheet.host
        glass: sheet.glass
        backdrop: sheetSurface
    }

    component LabelText: Text {
        color: sheet.ink
        font.family: sheet.font.family
        font.pixelSize: sheet.font.pixelSize
        elide: Text.ElideRight
        verticalAlignment: Text.AlignVCenter
    }
    component Action: ContinuousRectangle {
        id: action
        property string title
        property bool prominent: false
        signal tapped()
        height: 44
        radius: height / 2
        color: prominent ? sheet.accent : hit.pressed ? sheet.host.theme.lowAccent : "transparent"
        opacity: enabled ? 1 : 0.5
        LabelText {
            anchors.fill: parent
            anchors.margins: 4
            text: action.title
            font.bold: true
            font.pixelSize: action.title.length === 1 ? 26 : sheet.font.pixelSize
            horizontalAlignment: Text.AlignHCenter
            color: action.prominent ? sheet.host.theme.background : sheet.accent
        }
        MouseArea { id: hit; anchors.fill: parent; onClicked: action.tapped() }
    }
    component Badge: Item {
        id: badge
        required property int number
        signal tapped()
        width: 44
        height: 44
        Rectangle {
            anchors.centerIn: parent
            width: 24
            height: width
            radius: 12
            border.width: 2
            border.color: "white"
            color: badge.number ? sheet.accent : "#55000000"
            LabelText {
                anchors.centerIn: parent
                text: badge.number || ""
                color: sheet.host.theme.background
                font.bold: true
            }
        }
        Rectangle {
            anchors.centerIn: parent
            width: 26
            height: 26
            radius: 13
            color: "transparent"
            border.width: 1
            border.color: sheet.host.theme.background
        }
        TapHandler { onTapped: badge.tapped() }
    }

    Rectangle {
        id: shade
        anchors.fill: parent
        color: "#88000000"
        MouseArea { anchors.fill: parent; onClicked: sheet.back() }
    }
    Item {
        id: panel
        property real slide: 0
        y: sheet.height - height * (1 - slide)
        width: parent.width
        height: Math.min(sheet.maximum, Math.max(sheet.extent, sheet.choosing ? caption.inset + caption.height + 160 : 0))
        clip: true
        enabled: !sheet.busy && !sheet.cameraOpen
        // A separate source keeps the floating glass bar out of its own texture.
        Item {
            id: sheetSurface
            enabled: !sheet.foldersOpen
            anchors.fill: parent
            ContinuousRectangle {
                id: panelBackground
                anchors.fill: parent
                anchors.bottomMargin: -22
                radius: 22
                color: sheet.host.theme.background
            }
            MouseArea { anchors.fill: parent }
            Item {
                id: header
                width: parent.width
                // Let the grid run behind the floating buttons. Only reserve
                // space when an access prompt or error needs a tap target.
                height: sheet.hasHeader && notices.height > 0 ? 60 : 30 * (1 - galleryHeader.reveal)
                clip: true
                Rectangle {
                    visible: !sheet.hasHeader
                    anchors.horizontalCenter: parent.horizontalCenter
                    y: 12
                    width: 38
                    height: 4
                    radius: 2
                    color: sheet.ink
                    opacity: 0.28
                }
                MouseArea {
                    anchors.fill: parent
                    property real origin
                    property real startHeight
                    onPressed: mouse => {
                        snap.stop()
                        origin = mapToItem(sheet.contentItem, 0, mouse.y).y
                        startHeight = panel.height
                    }
                    onPositionChanged: mouse => {
                        const dy = mapToItem(sheet.contentItem, 0, mouse.y).y - origin
                        sheet.extent = Math.max(100, Math.min(sheet.maximum, startHeight - dy))
                    }
                    onReleased: {
                        if (sheet.extent < sheet.initial - 48) sheet.close()
                        else if (sheet.maximum - sheet.extent < 54) sheet.settle(sheet.maximum)
                        else if (sheet.extent < sheet.initial + 34 || sheet.extent < startHeight - 48)
                            sheet.settle(sheet.initial)
                    }
                    onDoubleClicked: sheet.extent = panel.height > sheet.initial ? sheet.initial : sheet.maximum
                    NumberAnimation { id: snap; target: sheet; property: "extent"; duration: 160; easing.type: Easing.OutCubic }
                }
            }
            Column {
                id: notices
                anchors.top: header.bottom
                width: parent.width
                LabelText {
                    width: parent.width
                    height: 38
                    visible: text.length > 0
                    text: sheet.warning
                    horizontalAlignment: Text.AlignHCenter
                }
                Row {
                    width: parent.width
                    visible: !sheet.files && !sheet.imported && !sheet.selected.length && (sheet.access < 2 || (!sheet.mediaCount && !sheet.loading))
                    Action {
                        visible: sheet.access < 2
                        width: parent.width / 2
                        title: sheet.access ? qsTr("Manage access") : qsTr("Allow access")
                        onTapped: sheet.request()
                    }
                    Action {
                        width: sheet.access < 2 ? parent.width / 2 : parent.width
                        title: qsTr("System picker")
                        onTapped: sheet.browse()
                    }
                }
            }
            GridView {
                id: grid
                anchors.top: notices.bottom
                anchors.bottom: parent.bottom
                bottomMargin: sheet.avatarMode ? sheet.bottom : sheet.listBottomMargin
                width: parent.width
                visible: !sheet.files
                clip: true
                interactive: sheet.expanded && !pull.resizing && !pull.collapsed && !fastScroll.pressed
                cellWidth: width / 3
                cellHeight: cellWidth
                boundsBehavior: Flickable.StopAtBounds
                readonly property int firstMedia: sheet.originals || sheet.folderId || sheet.imported ? 0 : 1
                readonly property int firstVisible: Math.max(0,
                    Math.floor((contentY - originY) / cellHeight) * 3 - firstMedia)
                model: visible ? sheet.mediaCount + firstMedia : 0
                onContentYChanged: if (visible && !fetchVisible.running) fetchVisible.start()
                delegate: Item {
                    id: tile
                    required property int index
                    readonly property int mediaIndex: index - grid.firstMedia
                    readonly property bool cameraTile: mediaIndex < 0
                    readonly property var entry: cameraTile ? null : sheet.previewItem(mediaIndex)
                    readonly property int selection: entry ? sheet.selected.indexOf(entry.uri) + 1 : 0
                    width: grid.cellWidth
                    height: grid.cellHeight
                    Accessible.role: Accessible.Button
                    Accessible.name: cameraTile ? qsTr("Camera") : entry ? entry.name : ""
                    Accessible.onPressAction: {
                        if (cameraTile) sheet.openCamera()
                        else if (entry) sheet.openPreview(mediaIndex)
                    }
                    Rectangle {
                        anchors.fill: parent
                        anchors.margins: 1
                        color: tile.cameraTile ? "black" : sheet.host.theme.background
                        Image {
                            anchors.fill: parent
                            anchors.margins: tile.selection ? Math.round(tile.width * 0.055) : 0
                            Behavior on anchors.margins { NumberAnimation { duration: 125; easing.type: Easing.OutCubic } }
                            source: !tile.entry ? "" : tile.entry.image && tile.entry.uri.startsWith("file:")
                                    ? tile.entry.uri : sheet.thumb(tile.entry.uri)
                            sourceSize: Qt.size(420,420)
                            autoTransform: true
                            asynchronous: true
                            fillMode: Image.PreserveAspectCrop
                        }
                        ColorImage {
                            anchors.centerIn: parent
                            visible: tile.cameraTile || !!(tile.entry && tile.entry.video)
                            source: tile.cameraTile ? "resources/camera.svg" : "resources/play.svg"
                            width: tile.cameraTile ? 34 : 24
                            height: width
                        }
                        TapHandler {
                            onTapped: point => {
                                if (tileBadge.visible && tileBadge.contains(Qt.point(
                                        point.position.x - tileBadge.x, point.position.y - tileBadge.y))) return
                                if (tile.cameraTile) sheet.openCamera()
                                else if (tile.entry) sheet.openPreview(tile.mediaIndex)
                            }
                        }
                        Badge {
                            id: tileBadge
                            anchors.right: parent.right
                            // Keep the first row selectable under the floating album title.
                            y: tile.index === 1 ? galleryHeader.reveal * 48 : 0
                            visible: !sheet.avatarMode && !!tile.entry
                            number: tile.selection
                            onTapped: sheet.toggle(tile.entry)
                        }
                    }
                }
            }
            Item {
                anchors.fill: grid
                visible: grid.visible
                // Move the panel in window coordinates. GridView takes over on
                // the next swipe once the panel reaches its top stop.
                PointHandler {
                    id: pull
                    property real startHeight
                    property real topY
                    property bool resizing: false
                    property bool collapsed: false
                    onActiveChanged: {
                        if (active) {
                            snap.stop()
                            startHeight = panel.height
                            topY = grid.atYBeginning ? point.scenePosition.y : -1
                            resizing = !sheet.expanded
                            collapsed = false
                        } else {
                            if (resizing && !collapsed) {
                                if (sheet.maximum - sheet.extent < 54) sheet.settle(sheet.maximum)
                                else if (sheet.extent - sheet.initial < 34) sheet.settle(sheet.initial)
                            }
                            resizing = false
                        }
                    }
                    onPointChanged: {
                        if (!active || collapsed) return
                        const y = point.scenePosition.y
                        const dy = point.scenePressPosition.y - y
                        if (resizing && Math.abs(dy) > 4)
                            sheet.extent = Math.min(sheet.maximum, Math.max(sheet.initial, startHeight + dy))
                        if (!grid.atYBeginning) {
                            topY = -1
                        } else if (topY < 0 || y < topY) {
                            topY = y
                        } else if (y - topY > 50 && startHeight > sheet.initial + 1) {
                            collapsed = true
                            grid.cancelFlick()
                            sheet.settle(sheet.initial)
                        }
                    }
                }
            }
            ListView {
                id: recent
                anchors.top: notices.bottom
                anchors.bottom: parent.bottom
                bottomMargin: sheet.listBottomMargin
                width: parent.width
                visible: sheet.files
                clip: true
                model: visible ? library : null
                onAtYEndChanged: if (visible && atYEnd) sheet.nextPage()
                header: Column {
                    width: recent.width
                    Repeater {
                        model: 2
                        delegate: FileRow {
                            required property int index
                            visible: !sheet.selected.length && !sheet.imported
                            title: index ? qsTr("Gallery") : qsTr("Internal storage")
                            subtitle: index ? qsTr("Send without compression") : qsTr("Browse files and folders")
                            icon: index ? "resources/gallery-solid.svg" : "resources/folder.svg"
                            onTapped: index ? sheet.showPage(false, true) : sheet.browse()
                        }
                    }
                    Item {
                        width: parent.width
                        height: sheet.imported ? 52 : 44
                        LabelText {
                            anchors.fill: parent
                            leftPadding: 18
                            rightPadding: addMore.visible ? addMore.width + 24 : 18
                            text: sheet.imported ? qsTr("Selected files") : qsTr("Recent files")
                            font.bold: true
                            color: sheet.accent
                        }
                        AbstractButton {
                            id: addMore
                            anchors.right: parent.right
                            anchors.rightMargin: 10
                            anchors.verticalCenter: parent.verticalCenter
                            width: 44
                            height: width
                            visible: sheet.imported
                            enabled: !sheet.busy
                            Accessible.name: qsTr("Add more")
                            background: Bubble {
                                // The button is inside sheetSurface, so sample only its background.
                                backdrop: panelBackground
                                roundButton: true
                            }
                            contentItem: Item {
                                Shape {
                                    anchors.centerIn: parent
                                    width: 18
                                    height: 18
                                    ShapePath {
                                        strokeColor: sheet.accent
                                        strokeWidth: 2
                                        capStyle: ShapePath.RoundCap
                                        fillColor: "transparent"
                                        startX: 0; startY: 9
                                        PathLine { x: 18; y: 9 }
                                        PathMove { x: 9; y: 0 }
                                        PathLine { x: 9; y: 18 }
                                    }
                                }
                            }
                            onClicked: sheet.browse()
                        }
                    }
                }
                delegate: FileRow {
                    required property string name
                    required property string uri
                    required property bool image
                    required property bool video
                    required property real bytes
                    required property real modified
                    title: name
                    subtitle: sheet.host.formatFileSize(bytes) + (modified ? "  ·  " + Qt.formatDateTime(new Date(modified * 1000), "dd.MM.yyyy hh:mm") : "")
                    thumbnail: image && uri.startsWith("file:") ? uri : image || video ? sheet.thumb(uri) : ""
                    number: sheet.selected.indexOf(uri) + 1
                    onTapped: sheet.toggle({uri, name, image, video})
                }
                footer: LabelText {
                    width: recent.width
                    height: 48
                    visible: !sheet.loading && !library.count
                    horizontalAlignment: Text.AlignHCenter
                    text: qsTr("No recent files available")
                    opacity: 0.65
                }
            }
        }
        // Header and time indicator float above the grid. Their shader samples
        // only the content layer, excluding the bubbles themselves.
        Item {
            id: galleryHeader
            property real reveal: sheet.hasHeader || sheet.foldersOpen ? 1 : 0
            Behavior on reveal { NumberAnimation { duration: 210; easing.type: Easing.OutCubic } }
            y: -height + (height + 8) * reveal
            opacity: reveal
            visible: reveal > 0
            enabled: reveal > 0.75
            width: parent.width
            height: 44
            Bubble {
                id: folderButton
                anchors.centerIn: parent
                height: 44
                width: Math.min(parent.width - 124, folderTitle.implicitWidth + (sheet.imported ? 36 : 54))
                LabelText {
                    id: folderTitle
                    anchors.verticalCenter: parent.verticalCenter
                    x: 18
                    width: parent.width - (sheet.imported ? 36 : 54)
                    textFormat: Text.PlainText
                    font.family: "Roboto"
                    font.pixelSize: 16
                    font.bold: true
                    color: sheet.accent
                    text: sheet.imported ? qsTr("Selected") : sheet.folderName || qsTr("Gallery")
                }
                Shape {
                    visible: !sheet.imported
                    anchors.verticalCenter: parent.verticalCenter
                    anchors.right: parent.right
                    anchors.rightMargin: 16
                    width: 10
                    height: 6
                    rotation: sheet.foldersOpen ? 180 : 0
                    ShapePath {
                        strokeWidth: -1
                        fillColor: sheet.accent
                        startX: 0; startY: 0
                        PathLine { x: 10; y: 0 }
                        PathLine { x: 5; y: 6 }
                        PathLine { x: 0; y: 0 }
                    }
                }
                MouseArea {
                    anchors.fill: parent
                    enabled: !sheet.imported
                    onClicked: sheet.showFolders()
                }
            }
            Bubble {
                x: 10
                width: 44
                height: 44
                roundButton: true
                Accessible.role: Accessible.Button
                Accessible.name: qsTr("Back")
                Accessible.onPressAction: sheet.back()
                Shape {
                    anchors.centerIn: parent
                    width: 10
                    height: 18
                    ShapePath {
                        fillColor: "transparent"
                        strokeColor: sheet.accent
                        strokeWidth: 2
                        capStyle: ShapePath.RoundCap
                        joinStyle: ShapePath.RoundJoin
                        startX: 9; startY: 1
                        PathLine { x: 1; y: 9 }
                        PathLine { x: 9; y: 17 }
                    }
                }
                MouseArea { anchors.fill: parent; onClicked: sheet.back() }
            }
        }
        Timer { id: scrollHold; interval: 1800 }
        Item {
            id: monthIndicator
            readonly property bool tracking: grid.moving || fastScroll.pressed
            onTrackingChanged: if (!tracking) scrollHold.restart()
            visible: opacity > 0 && !sheet.files && !sheet.foldersOpen && sheet.expanded && scrollRange > 0
            opacity: tracking || scrollHold.running ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: 150 } }
            width: parent.width
            height: 44
            readonly property real scrollRange: grid.contentHeight + grid.bottomMargin - grid.height
            readonly property real trackTop: Math.max(grid.y, galleryHeader.y + galleryHeader.height) + 8
            readonly property real distance: Math.max(1, grid.y + grid.height - grid.bottomMargin - height - trackTop)
            readonly property real progress: Math.max(0, Math.min(1,
                (grid.contentY - grid.originY) / Math.max(1, scrollRange)))
            y: trackTop + progress * distance
            readonly property var entry: visible ? sheet.previewItem(grid.firstVisible) : null
            Bubble {
                visible: !!monthIndicator.entry && monthIndicator.entry.modified > 0
                height: 34
                width: monthLabel.implicitWidth + 26
                anchors.right: parent.right
                anchors.rightMargin: 35
                anchors.verticalCenter: parent.verticalCenter
                LabelText {
                    id: monthLabel
                    anchors.centerIn: parent
                    font.family: "Roboto"
                    font.bold: true
                    text: {
                        if (!monthIndicator.entry) return ""
                        const date = new Date(monthIndicator.entry.modified * 1000)
                        const month = Qt.locale(languageChanger.currentLocale).standaloneMonthName(date.getMonth(), Locale.LongFormat)
                        return month.charAt(0).toUpperCase() + month.slice(1) + " " + date.getFullYear()
                    }
                }
            }
            Rectangle {
                anchors.right: parent.right
                anchors.rightMargin: -16
                width: 44
                height: width
                radius: 22
                color: "black"
                Shape {
                    x: 9
                    y: 12
                    width: 12
                    height: 20
                    ShapePath {
                        fillColor: "transparent"
                        strokeColor: "white"
                        strokeWidth: 2
                        capStyle: ShapePath.RoundCap
                        joinStyle: ShapePath.RoundJoin
                        startX: 1; startY: 6
                        PathLine { x: 6; y: 1 }
                        PathLine { x: 11; y: 6 }
                        PathMove { x: 1; y: 14 }
                        PathLine { x: 6; y: 19 }
                        PathLine { x: 11; y: 14 }
                    }
                }
            }
            MouseArea {
                id: fastScroll
                anchors.right: parent.right
                width: 44
                height: parent.height
                preventStealing: true
                property real pressY
                property real startProgress
                onPressed: mouse => {
                    grid.cancelFlick()
                    pressY = mapToItem(panel, mouse.x, mouse.y).y
                    startProgress = monthIndicator.progress
                }
                onPositionChanged: mouse => {
                    if (!pressed) return
                    const dy = mapToItem(panel, mouse.x, mouse.y).y - pressY
                    const fraction = Math.max(0, Math.min(1, startProgress + dy / monthIndicator.distance))
                    grid.contentY = grid.originY + fraction * monthIndicator.scrollRange
                }
                onReleased: fetchVisible.restart()
            }
        }
        ContinuousRectangle {
            visible: sheet.foldersOpen
            anchors.fill: parent
            anchors.margins: 10
            anchors.topMargin: galleryHeader.y + galleryHeader.height + 8
            anchors.bottomMargin: sheet.bottom
            color: sheet.host.theme.background
            radius: 20
            PanelBorder { edgeColor: sheet.host.messageBubbleRim }
            MouseArea { anchors.fill: parent }
            ListView {
                anchors.fill: parent
                anchors.margins: 8
                clip: true
                model: sheet.folders
                delegate: ContinuousRectangle {
                    id: folder
                    required property var modelData
                    width: ListView.view.width
                    height: 54
                    radius: 14
                    readonly property real inset: 6
                    color: press.pressed || sheet.folderId === modelData.id
                           ? Qt.alpha(sheet.accent, 0.09) : "transparent"
                    RoundedThumb {
                        id: cover
                        x: folder.inset
                        anchors.verticalCenter: parent.verticalCenter
                        width: parent.height - 2 * folder.inset
                        height: width
                        corner: folder.radius - folder.inset
                        source: sheet.thumb(folder.modelData.cover)
                    }
                    LabelText {
                        id: folderLabel
                        anchors.left: cover.right
                        anchors.leftMargin: 12
                        anchors.verticalCenter: parent.verticalCenter
                        width: Math.min(implicitWidth, parent.width - x - folderCount.implicitWidth - 22)
                        textFormat: Text.PlainText
                        font.family: "Roboto"
                        font.weight: Font.Medium
                        font.pixelSize: 15
                        text: folder.modelData.name || qsTr("Gallery")
                    }
                    LabelText {
                        id: folderCount
                        anchors.left: folderLabel.right
                        anchors.leftMargin: 8
                        anchors.verticalCenter: parent.verticalCenter
                        font.family: "Roboto"
                        font.pixelSize: 13
                        text: folder.modelData.count
                        opacity: 0.6
                    }
                    MouseArea {
                        id: press
                        anchors.fill: parent
                        onClicked: sheet.chooseFolder(folder.modelData.id, folder.modelData.name)
                    }
                }
            }
            BusyIndicator { anchors.centerIn: parent; running: sheet.fetchingFolders }
            LabelText {
                anchors.centerIn: parent
                visible: !sheet.fetchingFolders && !sheet.folders.length
                text: qsTr("No albums available")
            }
        }
        MobileTabBar {
            id: tabs
            visible: !sheet.avatarMode && !sheet.choosing && !sheet.foldersOpen
            host: sheet.host
            glass: sheet.glass
            family: "Roboto"
            backdrop: sheetSurface
            anchors.bottomMargin: sheet.host.safeBottomInset + bottomGap
            activeKey: sheet.documents ? "file" : "gallery"
            tabs: [
                { key: "gallery", title: qsTr("Gallery") },
                { key: "file", title: qsTr("File") }
            ]
            onChosen: key => {
                if (sheet.originals || key !== activeKey)
                    sheet.showPage(key === "file", false)
            }
        }
        AttachmentCaption {
            id: caption
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            anchors.leftMargin: 8
            anchors.rightMargin: 8
            anchors.bottomMargin: sheet.bottom + inset
            host: sheet.host
            glass: sheet.glass
            backdrop: sheetSurface
            count: sheet.selected.length
            visible: sheet.choosing && !sheet.foldersOpen
            allowSecret: sheet.allowSecret && !sheet.documents && !sheet.avatarMode
            onSend: (text, seconds) => sheet.attach(text, null, seconds)
        }
    }

    component RoundedThumb: Image {
        id: thumbImage
        required property real corner
        sourceSize: Qt.size(144, 144)
        asynchronous: true
        autoTransform: true
        fillMode: Image.PreserveAspectCrop
        visible: status === Image.Ready
        layer.enabled: visible
        layer.effect: MultiEffect { maskEnabled: true; maskSource: thumbMask }
        ContinuousRectangle {
            id: thumbMask
            anchors.fill: parent
            radius: thumbImage.corner
            visible: false
            layer.enabled: thumbImage.visible
        }
    }

    component FileRow: Rectangle {
        id: row
        required property string title
        required property string subtitle
        property url icon: ""
        property url thumbnail: ""
        property int number: -1
        signal tapped()
        width: recent.width
        height: 66
        color: rowHit.pressed ? sheet.host.theme.lowAccent : "transparent"
        ContinuousRectangle {
            anchors.verticalCenter: parent.verticalCenter
            x: 16
            width: 44
            height: 44
            radius: 7
            color: Qt.tint(sheet.host.theme.background, "#55000000")
            RoundedThumb {
                id: previewImage
                anchors.fill: parent
                corner: parent.radius
                source: row.thumbnail
            }
            ColorImage {
                anchors.centerIn: parent
                visible: row.number < 0
                source: row.icon
                width: 24
                height: 24
                accentColor: sheet.accent
            }
            LabelText {
                visible: row.number >= 0 && !previewImage.visible
                anchors.centerIn: parent
                width: parent.width - 6
                horizontalAlignment: Text.AlignHCenter
                font.family: "Roboto"
                font.pixelSize: 12
                font.bold: true
                minimumPixelSize: 8
                fontSizeMode: Text.HorizontalFit
                color: sheet.accent
                textFormat: Text.PlainText
                text: row.title.lastIndexOf(".") > 0 ? row.title.split(".").pop().toUpperCase() : "—"
            }
        }
        Column {
            anchors.verticalCenter: parent.verticalCenter
            x: 74
            width: parent.width - 128
            spacing: 4
            LabelText {
                width: parent.width
                text: row.title
                textFormat: Text.PlainText
                font.family: "Roboto"
                font.bold: true
            }
            LabelText { width: parent.width; text: row.subtitle; opacity: 0.68; font.pixelSize: 12 }
        }
        Badge {
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            visible: row.number >= 0
            enabled: false
            number: row.number
        }
        MouseArea { id: rowHit; anchors.fill: parent; onClicked: row.tapped() }
    }

    function openCamera() {
        caption.hideInput()
        if (permission.status === Qt.PermissionStatus.Granted) cameraOpen = true
        else if (permission.status === Qt.PermissionStatus.Denied)
            warning = qsTr("Allow camera access in Android settings")
        else {
            requestingCamera = true
            permission.request()
        }
    }
    CameraPermission {
        id: permission
        onStatusChanged: {
            if (!sheet.visible || !sheet.requestingCamera) return
            sheet.requestingCamera = false
            if (status === Qt.PermissionStatus.Granted) sheet.cameraOpen = true
            if (status === Qt.PermissionStatus.Denied)
                sheet.warning = qsTr("Allow camera access in Android settings")
        }
    }
    Rectangle {
        anchors.fill: parent
        color: "black"
        visible: sheet.cameraOpen
        MouseArea { anchors.fill: parent }
    }
    Loader {
        id: cameraView
        readonly property bool cameraBusy: !!item && (item as AttachmentCamera).busy
        anchors.fill: parent
        active: sheet.visible && sheet.cameraOpen
        sourceComponent: AttachmentCamera {
            bridge: sheet.bridge
            photosOnly: sheet.avatarMode
            foreground: sheet.host.active
            inset: sheet.bottom
            topInset: sheet.host.safeTopInset
            onCaptured: path => {
                sheet.cameraOpen = false
                if (sheet.avatarMode) Account.editAvatar(path)
                else sheet.showImported([path])
            }
            onFailed: message => {
                sheet.warning = message
                sheet.cameraOpen = false
            }
        }
    }
    Action {
        anchors.top: parent.top
        anchors.topMargin: sheet.host.safeTopInset + 10
        x: 14
        visible: sheet.cameraOpen && !(cameraView.cameraBusy)
        width: 46
        title: "×"
        color: "#99000000"
        onTapped: sheet.back()
    }
    BusyIndicator {
        anchors.centerIn: parent
        running: sheet.copying || (sheet.loading && !sheet.mediaCount)
        visible: running
    }
}
