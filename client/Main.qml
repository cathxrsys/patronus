import QtQuick
import QtQuick.Window
import QtQuick.Layouts
import QtQuick.Controls.impl as ControlsImpl
import QtQuick.Controls.Material
import QtQuick.Templates as T
import QtQuick.Effects
import QtQuick.Shapes
import QtQuick.Dialogs
import QtQml
import QtMultimedia
import Clipboard 1.0
import CoreCryptoAdapter 1.0
import App.Signals 1.0
import App.Ui 1.0
import Qr 1.0

import "qrcode.js" as QRLib
import "MessageDisplay.js" as MessageDisplay

Window {
    id: mainWindow

    function onboardingGutter(pageWidth) {
        return pageWidth < 500 ? 16 : 32
    }

    // Tracks the last QML text item that triggered showKeyboard(). Used in
    // onKeyboardHeightChanged handlers as fallback when activeFocusItem is null
    // (can happen when our IC-init fallback calls requestFocus(qtEditText)).
    property var lastKeyboardTarget: null

    // Height the mobile emoji picker currently reserves at the bottom of the
    // screen (0 when closed/desktop). Added into `stack`'s bottomMargin below
    // so it occupies the same space as the real IME — see emojiButton.
    property real emojiPanelHeight: 0
    readonly property real emojiPanelBottom: safeBottomInset > 0 ? 12 : 8
    readonly property real emojiPanelGap: 6
    // Most recent non-zero AndroidSystemUi.keyboardHeight seen this session,
    // so the panel can match the keyboard's own height even if opened before
    // the keyboard has ever been shown (first tap of a fresh session).
    property int lastKnownKeyboardHeight: 0

    // Servers currently replaying their offline backlog (between MainSignals'
    // syncStarted and syncEnded). While any is syncing we suppress "new message"
    // tray notifications: those messages are history being delivered right after
    // (re)connecting -- typically the user just opened the app, often straight
    // from a notification -- so re-notifying for them is redundant. Live messages
    // that arrive after the sync completes still notify normally.
    property var syncingServers: (new Set())
    function isSyncingBacklog() {
        return syncingServers && syncingServers.size > 0
    }

    Connections {
        target: MainSignals
        function onSyncStarted(serverId) { mainWindow.syncingServers.add(serverId) }
        function onSyncEnded(serverId) { mainWindow.syncingServers.delete(serverId) }
    }

    FontLoader { // geologica font
        id: geologicaFont
        source: "resources/fonts/geologica.ttf"
    }

    // Force Qt to load/rasterize the color-emoji font's glyph cache once, up
    // front, off-screen — so the very first emoji a user ever sees (e.g. the
    // first one inserted into an otherwise-empty composer) doesn't hit a
    // possible first-use render glitch before the font is "warmed up".
    Text {
        visible: false
        width: 1
        height: 1
        font.family: Fonts.emojiFamily
        font.pixelSize: 16
        text: "😀"
    }

    function _clamp01(x) { return Math.max(0, Math.min(1, x)) }

    function invertColor(c) {
        return Qt.rgba(1 - c.r, 1 - c.g, 1 - c.b, c.a)
    }

    function adjustContrast(c, factor) {
        function adj(v) { return _clamp01((v - 0.5) * factor + 0.5) }
        return Qt.rgba(adj(c.r), adj(c.g), adj(c.b), c.a)
    }

    // Linear blend between two colors (t=0 → a, t=1 → b), always opaque.
    // Used to lift the floating chat header / composer pills off the
    // background toward the accent so they read as raised surfaces. Every
    // theme has a dark background + light accent, so this always brightens.
    function mixColors(a, b, t) {
        return Qt.rgba(a.r + (b.r - a.r) * t,
                       a.g + (b.g - a.g) * t,
                       a.b + (b.b - a.b) * t,
                       1)
    }

    // Flatten a translucent color onto an opaque backdrop (src-over), returning
    // the opaque color you actually see. The chat bubbles are a very-low-alpha
    // accent tint whose raw RGB is full accent, so deriving a rim "2% brighter
    // than the bubble" requires first resolving what the bubble looks like over
    // the theme background, then lifting that — not lifting the raw fill.
    function compositeOver(src, dst) {
        var a = src.a
        return Qt.rgba(src.r * a + dst.r * (1 - a),
                       src.g * a + dst.g * (1 - a),
                       src.b * a + dst.b * (1 - a),
                       1)
    }

    // Call-log messages are persisted with a stable, language-independent
    // English key (see CallManager) instead of a translated string, so they
    // can be re-translated live here whenever the UI language changes.
    function callStatusText(text) {
        switch (text) {
        case "Missed Call": return qsTr("Missed Call")
        case "Discarded Call": return qsTr("Discarded Call")
        case "Accepted Call": return qsTr("Accepted Call")
        case "Contact is busy": return qsTr("Contact is busy")
        default: return text
        }
    }

    function documentExtension(name) {
        const dot = name.lastIndexOf(".")
        return dot > 0 ? name.slice(dot + 1).trim() : ""
    }

    function fileTypeIcon(name) {
        switch (documentExtension(name).toLowerCase()) {
        case "mp3": case "flac": case "wav": case "ogg":
        case "aac": case "m4a": case "wma": case "opus":
            return "resources/file-icons/file-music.svg"
        case "jpg": case "jpeg": case "png": case "bmp":
        case "gif": case "webp": case "tiff": case "tif":
        case "heic": case "heif": case "avif": case "svg":
            return "resources/file-icons/file-image.svg"
        case "mp4": case "avi": case "mkv": case "mov":
        case "flv": case "webm": case "m4v": case "wmv": case "3gp":
            return "resources/file-icons/file-video.svg"
        case "db": case "sqlite": case "sqlite3": case "sql":
            return "resources/file-icons/database.svg"
        case "txt": case "md": case "log": case "rtf":
            return "resources/file-icons/file-document.svg"
        case "xlsx": case "xls": case "csv": case "ods":
            return "resources/file-icons/file-excel.svg"
        case "docx": case "doc": case "odt":
            return "resources/file-icons/file-word.svg"
        case "pptx": case "ppt": case "odp":
            return "resources/file-icons/file-powerpoint.svg"
        case "zip": case "rar": case "7z": case "tar": case "gz":
        case "tgz": case "bz2": case "xz": case "zst":
            return "resources/file-icons/folder-zip.svg"
        case "pdf":
            return "resources/file-icons/file-pdf-box.svg"
        case "apk": case "apks": case "aab": case "xapk":
            return "resources/file-icons/android-logo-fill.svg"
        case "c": case "cpp": case "cc": case "cxx": case "h": case "hpp":
        case "py": case "pyx": case "pyd":
        case "go":
        case "cs":
        case "pas": case "pp":
        case "bas": case "vb":
        case "rs":
        case "php":
        case "js": case "jsx": case "mjs": case "cjs":
        case "ts": case "tsx":
        case "rb":
        case "java": case "kt": case "kts":
        case "swift":
        case "lua":
        case "r":
        case "m": case "mm":
        case "scala": case "sc":
        case "sh": case "bash": case "zsh": case "fish":
        case "pl": case "pm":
        case "hs": case "lhs":
        case "ex": case "exs":
        case "dart":
        case "zig":
        case "nim":
        case "d":
        case "jl":
        case "clj": case "cljs":
        case "ml": case "mli":
        case "f": case "f90": case "f95":
        case "asm": case "s":
        case "qml": case "json": case "xml": case "html": case "css":
            return "resources/file-icons/file-code.svg"
        default:
            return "resources/file-icons/file.svg"
        }
    }

    function formatFileSize(bytes) {
        if (bytes <= 0)
            return "0 B"

        const units = ["B", "KB", "MB", "GB", "TB"]
        let value = bytes
        let unitIndex = 0

        while (value >= 1024 && unitIndex < units.length - 1) {
            value /= 1024
            unitIndex += 1
        }

        const precision = unitIndex === 0 ? 0 : (value >= 10 ? 1 : 2)
        return value.toFixed(precision) + " " + units[unitIndex]
    }

    function documentDetails(name, bytes) {
        const extension = documentExtension(name).toUpperCase()
        const size = formatFileSize(bytes).replace(".", Qt.locale(languageChanger.currentLocale).decimalPoint)
        return extension ? size + " " + extension : size
    }

    readonly property var noteLimits: [1, 2, 5, 10, 60]
    function noteLimitIndex() {
        return Math.max(0, noteLimits.indexOf(Number(Settings.getTextSetting("videoNoteMinutes", "1"))))
    }

    function formatDuration(ms) {
        const totalSeconds = Math.max(0, Math.round(ms / 1000))
        const minutes = Math.floor(totalSeconds / 60)
        const seconds = totalSeconds % 60
        return minutes + ":" + (seconds < 10 ? "0" + seconds : seconds)
    }

    // Keep only the characters that are legal in an IP/domain:port address.
    // This strips spaces, tabs, \n, \r AND any invisible/zero-width junk
    // (U+200B, U+00AD, nbsp, ...) that the soft keyboard or clipboard injects
    // and that a plain \s replace would miss.
    function sanitizeServerAddress(value) {
        if (!value)
            return ""
        return value.replace(/[^0-9A-Za-z.:\-]/g, "")
    }

    // Debug helper: dump a string as a comma-separated list of char codes so
    // invisible/zero-width characters become visible in logcat.
    function debugCharCodes(value) {
        if (!value)
            return "<empty>"
        let out = []
        for (let i = 0; i < value.length; i++)
            out.push(value.charCodeAt(i))
        return out.join(",")
    }

    // Validate that a sanitized address looks like IP:PORT or DOMAIN:PORT
    // (port mandatory, 1-65535). localhost and bare domains are accepted.
    function isValidServerAddress(value) {
        const v = sanitizeServerAddress(value)
        const lastColon = v.lastIndexOf(":")
        if (lastColon <= 0 || lastColon === v.length - 1)
            return false

        const host = v.substring(0, lastColon)
        const portStr = v.substring(lastColon + 1)

        if (!/^[0-9]{1,5}$/.test(portStr))
            return false
        const port = parseInt(portStr, 10)
        if (port < 1 || port > 65535)
            return false

        const ipMatch = host.match(/^(\d{1,3})\.(\d{1,3})\.(\d{1,3})\.(\d{1,3})$/)
        if (ipMatch) {
            for (let i = 1; i <= 4; i++) {
                if (parseInt(ipMatch[i], 10) > 255)
                    return false
            }
            return true
        }

        const domainRe = /^(?=.{1,253}$)([a-zA-Z0-9](?:[a-zA-Z0-9-]{0,61}[a-zA-Z0-9])?)(\.[a-zA-Z0-9](?:[a-zA-Z0-9-]{0,61}[a-zA-Z0-9])?)*$/
        return domainRe.test(host)
    }

    function toLocalFileUrl(path) {
        return fileTransferManager.localFileUrl(path)
    }

    // One-line label for a reply quote. `preview` holds concrete text (a text
    // message's body or a file's name); when it is empty the message is a bare
    // media/voice item, so fall back to a localized label chosen by `kind`.
    function pinLabel(pin) {
        if (!pin) return ""
        return pin.call ? callStatusText(pin.text) : replyLabel(pin.kind, pin.text) || ""
    }

    function replyLabel(kind, preview) {
        if (preview && preview.length > 0)
            return preview
        switch (kind) {
        case "image": return qsTr("Photo")
        case "video": return qsTr("Video")
        case "audio": return qsTr("Voice message")
        case "file":  return qsTr("File")
        case "album": return qsTr("Album")
        default:      return preview
        }
    }

    // Keep the original text for sending and render a single, non-interactive
    // line locally. The same renderer handles the draft and the quoted bubble.
    component ReplyPreview: Loader {
        id: line
        required property string label
        required property var formats
        required property color foreground
        property bool animate: true
        readonly property var layout: active ? Emotes.previewLayout(label, 12, Fonts, formats) : ({})
        sourceComponent: EmoteText {
            content: line.layout.html ? line.layout : ({ html: Fonts.richText(line.label.split("\n", 1)[0], 12) })
            pixelSize: 12
            singleLine: true
            color: line.foreground
            playing: visible && line.animate && Application.state === Qt.ApplicationActive
            Accessible.role: Accessible.StaticText
            Accessible.name: line.label
        }
    }

    // Author name shown atop a reply quote. In a 1:1 chat the quoted message is
    // either ours or the current contact's.
    // Pure string logic only: `chats` is a chat-page id and is NOT in this root
    // scope, so callers resolve the contact's names themselves (in a scope where
    // `chats`/`contactsModel` exist) and pass them in. Referencing `chats` here
    // threw a ReferenceError and blanked the quote author.
    function replyAuthorName(isOwn, firstName, lastName) {
        if (isOwn)
            return qsTr("You")
        var full = ((firstName ? firstName : "") + " " + (lastName ? lastName : "")).trim()
        // Mirror the chat header (StyledName), which shows "Anonymous" when a
        // contact has no first/last name — so the quote is never blank.
        return full.length > 0 ? full : qsTr("Anonymous")
    }

    // Builds the reply snapshot fields from a chat message's model roles, used
    // both when starting a reply and when quoting inside a sent bubble.
    function replyPreviewFor(m) {
        if (m.isCall)
            return callStatusText(m.text)  // localized "Incoming/Outgoing/Missed call"
        if (m.isAlbum)
            return m.text ? m.text : ""  // caption, else localized "Album" by kind
        if (m.isAudio || m.isImage || m.isVideo)
            return ""  // bare media: localized at render time by kind
        if (m.isFile)
            return (m.fileName && m.fileName.length > 0) ? m.fileName : ""
        return m.text
    }
    function replyKindFor(m) {
        if (m.isAlbum) return "album"
        if (m.isAudio) return "audio"
        if (m.isImage) return "image"
        if (m.isVideo) return "video"
        if (m.isFile)  return "file"
        return ""
    }

    // Open the fullscreen media viewer on a playlist of items so the user can
    // swipe between them. Each entry: { path, isVideo, title }. Used by albums
    // (all downloaded photos/videos) and, via openMediaViewer, by single media
    // messages (a one-item list).
    function requestSecret(server, peer, mid) {
        if (mediaViewerPopup.visible || SecretVault.sensitive) return
        fileTransferManager.downloadFile(server, peer, mid, 0, function() {
            if (mediaViewerPopup.visible || AppSession.locked || stack.currentItem?.objectName !== "mainPage"
                    || !messageModel.isCurrentChat(server, peer) || !mainWindow.active) return
            const item = SecretVault.beginView(server, peer, mid)
            if (item.path) mainWindow.openMediaViewerList([item], 0, "secret")
        })
    }

    Connections {
        target: fileTransferManager
        function onTransferError(errorText) { AppNotifier.showNotification(qsTr("Secret media"), errorText) }
    }
    Connections {
        target: SecretVault
        function onDismiss() {
            if (mediaViewerPopup.privateMode) {
                mediaMenu.close()
                mediaViewerPopup.close()
            }
        }
    }

    function openMediaViewerList(items, startIndex, mode = "") {
        if (!items || items.length === 0)
            return

        var list = []
        for (var i = 0; i < items.length; ++i) {
            var it = items[i]
            list.push({
                path: it.path || "",
                url: it.url || (it.path ? toLocalFileUrl(it.path) : ""),
                isVideo: it.isVideo === true,
                title: it.title ? it.title : ""
            })
        }

        var idx = startIndex ? startIndex : 0
        if (idx < 0) idx = 0
        if (idx >= list.length) idx = list.length - 1

        if (mediaViewerPopup.opened)
            mediaViewerPopup.close()

        mediaViewerPopup.privateMode = mode
        mediaViewerPopup.seconds = mode === "secret" ? items[0].seconds : 0
        mediaViewerPopup.mediaItems = list
        mediaViewerPopup.startIndex = idx
        mediaViewerPopup.open()
    }

    function openAttachmentViewer(source, index) {
        mediaViewerPopup.startIndex = index
        mediaViewerPopup.attachmentSource = source
        viewerCaption.setDraft(source.initialCaption)
        mediaViewerPopup.open()
    }

    function closeAttachmentViewer(source) {
        if (mediaViewerPopup.attachmentSource === source)
            mediaViewerPopup.close()
    }

    function openMediaViewer(path, videoMode, title) {
        if (!path || path.length === 0)
            return
        openMediaViewerList([{ path: path, isVideo: videoMode, title: title || "" }], 0)
    }

    function saveFileToMobileDownloads(localPath, displayName) {
        if (!localPath || localPath.length === 0)
            return false

        const safeName = displayName && displayName.length > 0 ? displayName : qsTr("File")
        if (Platform.isAndroid && AndroidSystemUi.available) {
            const savedPath = AndroidSystemUi.savePublicFile(localPath, safeName, false, false)
            if (savedPath && savedPath.length > 0) {
                AppNotifier.showNotification(
                    qsTr("Saved to Downloads"),
                    qsTr("%1 saved to Downloads").arg(safeName)
                )
                return true
            }
        }

        AppNotifier.showNotification(qsTr("Save failed"), qsTr("Failed to save file to Downloads"))
        return false
    }

    // Platform-aware save into the Downloads folder: Android via MediaStore,
    // desktop via a direct copy in FileTransferManager.
    function saveToDownloads(localPath, name) {
        if (!localPath || localPath.length === 0)
            return false
        if (Platform.isAndroid && AndroidSystemUi.available)
            return saveFileToMobileDownloads(localPath, name)
        var ok = fileTransferManager.copyToDownloads(localPath, name ? name : "")
        AppNotifier.showNotification(
            ok ? qsTr("Saved to Downloads") : qsTr("Save failed"),
            ok ? qsTr("%1 saved to Downloads").arg(name ? name : qsTr("File"))
               : qsTr("Failed to save file to Downloads"))
        return ok
    }

    function colorLuminance(color) {
        return (0.2126 * color.r) + (0.7152 * color.g) + (0.0722 * color.b)
    }

    readonly property bool wallpaperBehindSystemBars: Platform.isAndroid && !!currentMainPage()
        && currentMainPage().conversationVisible
    onWallpaperBehindSystemBarsChanged: Qt.callLater(updateSystemBarStyle)
    onActiveChanged: if (active) Qt.callLater(updateSystemBarStyle)

    function updateSystemBarStyle() {
        if (!Platform.isAndroid || !AndroidSystemUi.available || !theme)
            return

        const darkIcons = colorLuminance(theme.background) > 0.6
        AndroidSystemUi.setStatusBarColor(theme.background, darkIcons, wallpaperBehindSystemBars)
    }

    function currentMainPage() {
        const currentItem = stack.currentItem
        if (currentItem && currentItem.objectName === "mainPage")
            return currentItem

        return null
    }

    // Bottom-nav-bar routing. "chats" pops back to the chats list; the other
    // tabs push their page (or replace the current tab page, so tab-to-tab
    // switching never stacks Settings→QR→AddContact on top of each other).
    function openChatsTab(key) {
        // Tapping the tab you are already on navigates nowhere, so never prompt
        // to save in that case.
        const cur = stack.currentItem ? stack.currentItem.objectName : ""
        const sameTab = (key === "settings" && cur === "settingsPage")
                     || (key === "add" && cur === "addContactPage")
                     || (key === "qr" && cur === "qrCodePage")
        if (sameTab)
            return
        // Leaving a page with unsaved edits: confirm first, then run the switch.
        if (mainWindow.maybeGuardLeave(function() { mainWindow.performOpenChatsTab(key) }))
            return
        mainWindow.performOpenChatsTab(key)
    }

    function performOpenChatsTab(key) {
        if (key === "chats") {
            while (stack.depth > 1 && stack.currentItem.objectName !== "mainPage")
                stack.pop()
            const mp = currentMainPage()
            if (mp)
                mp.resetMobileNavigation(mp.mobilePaneChats)
            return
        }

        const targetObj = key === "settings" ? "settingsPage"
                        : key === "add" ? "addContactPage"
                        : key === "qr" ? "qrCodePage" : ""
        if (targetObj === "")
            return
        const cur = stack.currentItem ? stack.currentItem.objectName : ""
        if (cur === targetObj)
            return
        const target = key === "settings" ? settingsPage
                     : key === "add" ? addContactPage : qrCodePage
        if (cur === "settingsPage" || cur === "addContactPage" || cur === "qrCodePage")
            stack.replace(target)
        else
            stack.push(target)
    }

    function clearPendingExitBack() {
        if (!exitBackPending)
            return

        exitBackPending = false
        exitBackTimer.stop()
    }

    function shouldConfirmExitFromRoot() {
        const mainPageItem = currentMainPage()
        return Platform.isMobile
            && stack.depth === 1
            && mainPageItem
            && mainPageItem.isMobileLayout
            && !mainPageItem.canNavigateMobileBack()
    }

    function handleRootExitBack() {
        if (!shouldConfirmExitFromRoot()) {
            clearPendingExitBack()
            return false
        }

        if (exitBackPending) {
            clearPendingExitBack()
            return false
        }

        exitBackPending = true
        exitBackTimer.restart()
        AppNotifier.showInfo(qsTr("Press back again to close the app"))
        return true
    }

    function canNavigateBack() {
        if (currentMainPage()?.noteOpen) return true
        if (openDocumentDialog.visible || avatarCrop.visible || mediaViewerPopup.opened || attachmentSheet.item?.visible)
            return true

        const mainPageItem = currentMainPage()
        if (mainPageItem && mainPageItem.isMobileLayout && mainPageItem.canNavigateMobileBack())
            return true

        return stack.depth > 1
    }

    // Unsaved-changes guard. If the page we are about to leave has pending edits
    // it wants confirmed first (the Settings page), hand it the navigation to
    // run once the user decides. Returns true when the page took over (a dialog
    // is now shown), false when the caller should just proceed as usual.
    function maybeGuardLeave(proceed) {
        const it = stack.currentItem
        if (it && it.hasUnsavedChanges === true
                && typeof it.requestLeaveConfirmation === "function") {
            it.requestLeaveConfirmation(proceed)
            return true
        }
        return false
    }

    function navigateBack() {
        if (currentMainPage()?.noteOpen) {
            currentMainPage().cancelNote()
            return true
        }
        if (AppSession.locked) return false
        if (activeSelection?.dismiss()) return true
        if (openDocumentDialog.visible) {
            openDocumentDialog.close()
            return true
        }
        if (avatarCrop.visible) {
            avatarCrop.close()
            return true
        }
        if (mediaMenu.visible) {
            mediaMenu.close()
            return true
        }
        if (secretSendDialog.visible) { secretSendDialog.close(); return true }
        if (mediaViewerPopup.opened) {
            clearPendingExitBack()
            if (viewerCaption.visible && (viewerCaption.emojiOpen || viewerCaption.inset > 0))
                viewerCaption.hideInput()
            else if (!mediaViewerPopup.attachmentSource?.busy)
                mediaViewerPopup.close()
            return true
        }

        if (attachmentSheet.item?.visible) {
            clearPendingExitBack()
            attachmentSheet.item.back()
            return true
        }

        // A guarded page already showing its unsaved-changes dialog: back cancels
        // the dialog and keeps us on the page rather than leaving it.
        const currentPage = stack.currentItem
        if (currentPage && typeof currentPage.dismissLeaveConfirmation === "function"
                && currentPage.dismissLeaveConfirmation()) {
            clearPendingExitBack()
            return true
        }

        if (currentPage && typeof currentPage.backToSettingsMenu === "function"
                && currentPage.backToSettingsMenu()) {
            clearPendingExitBack()
            return true
        }

        const mainPageItem = currentMainPage()
        if (mainPageItem && mainPageItem.closeComposerPopupIfOpen()) {
            clearPendingExitBack()
            return true
        }

        if (mainPageItem && mainPageItem.isMobileLayout && mainPageItem.navigateMobileBack()) {
            clearPendingExitBack()
            return true
        }

        if (stack.depth > 1) {
            if (mainWindow.maybeGuardLeave(function() { clearPendingExitBack(); stack.pop() }))
                return true
            clearPendingExitBack()
            stack.pop()
            return true
        }

        return handleRootExitBack()
    }

    // Theme ===========================================================

    ThemeDark {
        id: darkTheme
    }
    ThemeHighContrast {
        id: highContrastTheme
    }

    ThemeAmber {
        id: amberTheme
    }

    ThemeViolet {
        id: violetTheme
    }

    ThemeOcean {
        id: oceanTheme
    }

    ThemeRose {
        id: roseTheme
    }

    ThemeLime { id: limeTheme }
    ThemeGarnet { id: garnetTheme }

    ThemeNord {
        id: nordTheme
    }

    ThemeNight {
        id: nightTheme
    }

    ThemeGraphite {
        id: graphiteTheme
    }

    ThemeIndigo {
        id: indigoTheme
    }

    ThemeCoral {
        id: coralTheme
    }

    ThemeSage {
        id: sageTheme
    }

    ThemeCopper {
        id: copperTheme
    }

    ThemeTelegraph {
        id: telegraphTheme
    }

    GlassPreferences { id: glassPreferences }
    readonly property alias selectionGlass: glassPreferences
    readonly property Item selectionBackdrop: stack
    property Item activeSelection
    readonly property var desktopEditMenu: Platform.isDesktop ? editMenuLoader.item : null
    Loader {
        id: editMenuLoader
        active: Platform.isDesktop && !AppSession.locked
        sourceComponent: DesktopEditMenu {
            host: mainWindow
            onCopyAll: text => ClipboardHelper.setText(text)
        }
    }

    WallpaperPreferences {
        id: wallpaperPreferences
        ink: mainWindow.theme ? mainWindow.theme.accent : "white"
    }

    ThemeCatalog {
        id: themeCatalog
    }
    property string currentThemeKey: Settings.getTextSetting("themeKey", themeCatalog.defaultTheme)

    property var theme: themeLoader.item
    // Elevated surface for the floating chat header / composer / nav pills: the
    // theme background lifted ~3% toward white (a subtle, low-contrast neutral
    // lightening, like an #FFFFFF overlay at 3%) rather than tinted to accent.
    readonly property color chatPanelSurface: theme ? mainWindow.mixColors(theme.background, Qt.rgba(1, 1, 1, 1), 0.02) : "transparent"
    readonly property color settingsPanelSurface: theme ? mixColors(theme.background, theme.accent, 0.012) : "transparent"
    // Hairline highlight for those same panels' top/bottom edges (see
    // PanelBorder.qml) — the faint accent tint (aroundZeroAccent) so the rim
    // picks up the theme colour instead of a neutral white overlay.
    readonly property color chatPanelBorderColor: theme ? theme.aroundZeroAccent : "transparent"
    readonly property color glassBorderColor: {
        const color = chatPanelBorderColor
        const value = glassPreferences.borderOpacity
        if (!glassPreferences.active || value === 50)
            return color
        const alpha = value < 50 ? color.a * value / 50 : color.a + (1 - color.a) * (value - 50) / 50
        return Qt.alpha(color, alpha)
    }
    readonly property color messageBubbleFill: theme ? compositeOver(theme.aroundZeroAccent, theme.background) : "transparent"
    readonly property color messageBubbleRim: theme ? mixColors(messageBubbleFill, Qt.rgba(1, 1, 1, 1), 0.01) : "transparent"
    property bool exitBackPending: false
    property bool backGestureHandled: false
    QtObject {
        id: chatScrollPreferences
        property int multiplier: 1

        function restore() {
            const saved = Number(Settings.getTextSetting("chatScrollMultiplier", "1"))
            multiplier = Number.isInteger(saved) && saved >= 1 && saved <= 5 ? saved : 1
        }

        function save() {
            Settings.setTextSetting("chatScrollMultiplier", String(multiplier))
        }
    }

    QtObject {
        id: codePreferences
        readonly property var range: [10, 20]
        readonly property int defaultSize: 12
        property int pixelSize: defaultSize

        function restore() {
            const saved = Number(Settings.getTextSetting("codeFontSize", String(defaultSize)))
            pixelSize = Number.isInteger(saved) && saved >= range[0] && saved <= range[1] ? saved : defaultSize
        }

        function save() {
            Settings.setTextSetting("codeFontSize", String(pixelSize))
        }
    }

    readonly property alias codePixelSize: codePreferences.pixelSize

    QtObject {
        id: secretPreviewPreferences
        readonly property var range: [0, 100]
        readonly property int defaultDensity: 2
        readonly property int defaultSmoothness: 33
        property real position: 50
        property int smoothness: defaultSmoothness
        // Fine linear control up to the midpoint, then a quadratic ramp to 100%.
        readonly property real density: position <= 50
            ? defaultDensity * position / 50
            : defaultDensity + (100 - defaultDensity) * Math.pow((position - 50) / 50, 2)
        readonly property string densityLabel: String(Math.round(density * 100) / 100)
            .replace(".", Qt.locale(languageChanger.currentLocale).decimalPoint) + "%"

        function restore() {
            // Store the actual percentage so existing settings retain their density.
            const saved = Number(Settings.getTextSetting("secretDotDensity", "") || defaultDensity)
            const value = Number.isFinite(saved) && saved >= 0 && saved <= 100 ? saved : defaultDensity
            position = value <= defaultDensity
                ? 50 * value / defaultDensity
                : 50 + 50 * Math.sqrt((value - defaultDensity) / (100 - defaultDensity))
            const fade = Number(Settings.getTextSetting("secretDotSmoothness", "") || defaultSmoothness)
            smoothness = Number.isInteger(fade) && fade >= 0 && fade <= 100 ? fade : defaultSmoothness
        }

        function save() {
            Settings.setTextSetting("secretDotDensity", String(density))
            Settings.setTextSetting("secretDotSmoothness", String(smoothness))
        }
    }

    property bool smoothChatScrolling: false
    property bool accentIncomingMessages: false
    property bool useThemeCodeBackground: true
    property bool liveMediaPreviewEnabled: Settings.getBoolSetting("liveMediaPreview", true)

    function setTheme(themeKey) {
        currentThemeKey = themeKey
        Settings.setTextSetting("themeKey", themeKey)
        themeLoader.source = themeCatalog.sourceFor(themeKey) // sourceFor already handles fallback
    }

    onThemeChanged: updateSystemBarStyle()

    Loader {
        id: themeLoader
        asynchronous: false
        active: true
        source: themeCatalog.sourceFor(mainWindow.currentThemeKey)
    }

    // =================================================================


    Timer {
        id: exitBackTimer
        interval: 2000
        repeat: false
        onTriggered: mainWindow.exitBackPending = false
    }
    Timer {
        id: backGestureHandledTimer
        interval: 400
        repeat: false
        onTriggered: mainWindow.backGestureHandled = false
    }
    // Account reset / delete. Optionally tells every contact to clear the
    // conversation on their side (same e2e path as the per-chat "Clear history"),
    // then wipes the local database — contacts, messages, identity keys and all
    // settings — and returns to onboarding.
    function performAccountReset(clearRemote) {
        if (clearRemote) {
            var contacts = contactsModel.getContacts()
            for (var key in contacts) {
                var c = contacts[key]
                if (c && c.server && c.server.length > 0
                    && c.pubkeyFingerprint && c.pubkeyFingerprint.length > 0)
                    MainSignals.emitClearHistory(c.server, c.pubkeyFingerprint)
            }
            // Let the e2e clear messages flush before tearing everything down.
            accountResetTimer.restart()
        } else {
            mainWindow.finalizeAccountReset()
        }
    }
    function finalizeAccountReset() {
        voiceMessageManager.stopPlayback()
        voiceMessageManager.cancelRecording()
        connections.removeAllServers()
        db.wipeAllData()
        Settings.clearCache()
        Account.reloadIdentityCache()
        messageModel.closeCurrentChat()
        contactsModel.loadFromDatabase()
        Qt.callLater(function() {
            stack.clear()
            stack.push(welcomePage)
        })
    }
    Timer {
        id: accountResetTimer
        interval: 1500
        repeat: false
        onTriggered: mainWindow.finalizeAccountReset()
    }
    Connections {
        target: voiceMessageManager
        function onErrorOccurred(errorText) {
            if (errorText && errorText.length > 0)
                AppNotifier.showNotification(qsTr("Error"), errorText)
        }
    }
    Connections {
        target: callManager
        function onAudioError(error) {
            if (error && error.length > 0)
                AppNotifier.showNotification(qsTr("Call error"), error)
        }
    }
    Connections {
        target: connections
        function onTextMessageReceived(serverId, fromPubKey, message, mid) {
            if (!AppSession.locked || !db.isOpen) return
            contactsModel.incrementUnreadedCount(serverId, fromPubKey)
            if (Settings.getBoolSetting("notificationsEnabled") && !contactsModel.notificationsMuted(serverId, fromPubKey)
                    && !mainWindow.isSyncingBacklog()) {
                AppNotifier.showNotification(qsTr("New message"), qsTr("You have received a new message"))
                if (Platform.isDesktop && Settings.getBoolSetting("soundsEnabled")) notificationSound.play()
            }
        }
        // The reply may arrive after the add-contact page has closed.
        function onSessionEstablished(serverId, peer) {
            const home = mainWindow.sanitizeServerAddress(Settings.getTextSetting("serverAddress", ""))
            if (home === "" || home === "localhost:443") {
                Settings.setTextSetting("serverAddress", serverId)
                connections.addServer(serverId)
            }
        }
        function onIdentityBusy(serverId) { sessionWarning.showWarning(serverId, "", false) }
        function onSessionConflict(serverId, peer) { sessionWarning.showWarning(serverId, peer, false) }
        function onProtocolVersionMismatch(serverId, message) {
            if (!message || message.length === 0)
                return

            console.warn("Protocol version mismatch for", serverId, message)
            const serverText = serverId && serverId.length > 0
                ? qsTr("Server: %1").arg(serverId)
                : qsTr("Server: unknown")
            AppNotifier.showNotification(
                qsTr("Incompatible protocol version"),
                serverText + "\n" + message
            )
        }
    }
    Connections {
        target: MainSignals
        function onSettingSetBool(key, value) {
            if (key === "liveMediaPreview")
                mainWindow.liveMediaPreviewEnabled = value
        }
        // A contact's identity key was reported compromised — either in-band from
        // them (signature already verified) or relayed by a server when we tried
        // to reach them. New sessions with the key are refused server-side; here we
        // just make sure the user sees it. Existing sessions must be treated as
        // untrusted until the contact is re-verified in person.
        function onIdentityRevocationReceived(serverId, contactPubKey) {
            // The contact now shows a persistent HACKED badge (ContactsModel handles
            // the flag); here we just raise a one-off notification so the user notices.
            console.warn("Identity revocation received for", contactPubKey, "on", serverId)
            AppNotifier.showNotification(
                qsTr("Contact key compromised"),
                qsTr("A contact reported their key as hacked. Do not trust it until you re-verify in person."))
        }
    }
    // Shared by chat, profile setup and settings. Only a chat can send files.
    Loader {
        id: attachmentSheet
        visible: false
        active: Platform.isAndroid && !AppSession.locked
        sourceComponent: AttachmentSheet {
            host: mainWindow
            bridge: androidAttachments
            glass: glassPreferences
            font.family: geologicaFont.name
            font.pixelSize: 14
        }
    }

    function chooseAvatar() {
        if (!Platform.isAndroid) {
            Account.selectAvatar()
            return
        }
        Qt.inputMethod.hide()
        attachmentSheet.item.openGallery(true)
    }

    AvatarCropDialog {
        id: avatarCrop
        account: Account
        onSaved: {
            if (attachmentSheet.item?.visible && attachmentSheet.item.avatarMode)
                attachmentSheet.item.close()
        }
        host: mainWindow
        glass: glassPreferences
        titleBarHeight: topPanel.height
        font.family: geologicaFont.name
    }
    Connections {
        target: Account
        function onAvatarSelected(source) {
            if (AppSession.locked) Account.discardAvatarSelection()
            else avatarCrop.edit(source)
        }
    }
    Connections {
        target: contactsModel
        function onReverificationRequired(server, peer) {
            sessionWarning.showWarning(server, peer, true)
        }
    }
    ChatConfirmation {
        id: sessionWarning
        objectName: "sessionWarning"
        property string server
        property string peer
        property string contactName
        property string avatarUrl
        property bool waitingForUnlock: false
        property bool recheck: false
        readonly property bool hasPeer: peer.length > 0
        readonly property string heading: recheck ? qsTr("Verify this contact again")
            : hasPeer ? qsTr("New session request") : qsTr("Account already online")
        readonly property color surface: mainWindow.messageBubbleFill
        width: Math.min(392, mainWindow.width - 32)
        padding: width < 350 ? 18 : 24
        closePolicy: Popup.CloseOnEscape

        function showWarning(serverId, key, needsRecheck) {
            server = serverId
            peer = key
            recheck = needsRecheck
            if (AppSession.locked) {
                waitingForUnlock = true
                AppNotifier.showNotification(heading, qsTr("Open Patronus to check your connection."))
                return
            }
            waitingForUnlock = false
            const index = hasPeer ? contactsModel.findContactIndex(serverId, key) : -1
            const name = index < 0 ? "" : (contactsModel.getFirstName(index) + " " + contactsModel.getLastName(index)).trim()
            contactName = name || key.slice(0, 12)
            avatarUrl = index < 0 ? "" : contactsModel.getAvatarSource(index)
            if (!visible) open()
        }
        function openVerification() {
            close()
            const row = contactsModel.findContactIndex(server, peer)
            if (AppSession.locked || row < 0 || !contactsModel.get(row).needsReverification) return
            const page = stack.currentItem
            if (page?.objectName === "sessionFingerprintPage" &&
                page.fromServer === server && page.fromPubKey === peer) return
            stack.push(sessionFingerprintPage, { fromServer: server, fromPubKey: peer })
        }
        Connections {
            target: AppSession
            function onChanged() {
                if (AppSession.locked && sessionWarning.visible) {
                    sessionWarning.waitingForUnlock = true
                    sessionWarning.close()
                } else if (!AppSession.locked && sessionWarning.waitingForUnlock) {
                    sessionWarning.showWarning(sessionWarning.server, sessionWarning.peer, sessionWarning.recheck)
                }
            }
        }
        background: ContinuousRectangle {
            id: warningSurface
            readonly property bool glass: glassPreferences.active && GraphicsInfo.api !== GraphicsInfo.Software
            radius: 34
            color: warningSurface.glass ? "transparent" : sessionWarning.surface
            Loader {
                anchors.fill: parent
                active: sessionWarning.visible && warningSurface.glass
                sourceComponent: WallpaperGlass {
                    preferences: glassPreferences
                    backdropItem: stack
                    // Track the popup in overlay coordinates, including when
                    // it recentres after the content or window changes size.
                    sampleOrigin: sessionWarning.parent.mapToItem(stack, sessionWarning.x + warningSurface.x,
                                                                  sessionWarning.y + warningSurface.y)
                    cornerRadius: warningSurface.radius
                    backdrop: theme.background
                    blurRadius: Math.max(8, glassPreferences.blur)
                    tint: Math.max(0.67, glassPreferences.tint / 100)
                }
            }
            PanelBorder { edgeColor: mainWindow.messageBubbleRim }
        }
        contentItem: ColumnLayout {
            spacing: 0
            AvatarBackground {
                Layout.alignment: Qt.AlignHCenter
                Layout.preferredWidth: 68
                Layout.preferredHeight: 68
                showGradient: sessionPhoto.status !== Image.Ready
                color: theme.minimumAccent
                Image {
                    id: sessionPhoto
                    anchors.fill: parent
                    visible: status === Image.Ready
                    source: sessionWarning.visible && sessionWarning.avatarUrl.startsWith("image://avatars/")
                            ? sessionWarning.avatarUrl.split("?")[0] + "?circle=" + Math.round(68 * Screen.devicePixelRatio) : ""
                    cache: false
                    smooth: true
                }
                Text {
                    anchors.centerIn: parent
                    visible: sessionWarning.hasPeer && !sessionPhoto.visible
                    font.family: geologicaFont.name
                    font.pixelSize: 30
                    font.weight: Font.Medium
                    color: theme.accent
                    textFormat: Text.PlainText
                    text: Array.from(sessionWarning.contactName)[0]?.toUpperCase() ?? ""
                }
                ColorImage {
                    anchors.centerIn: parent
                    visible: !sessionWarning.hasPeer
                    source: "resources/lock.svg"
                    accentColor: theme.accent
                    width: 30
                    height: width
                }
                Rectangle {
                    visible: sessionWarning.hasPeer
                    anchors.bottom: parent.bottom
                    anchors.right: parent.right
                    anchors.margins: -3
                    width: 30
                    height: width
                    radius: width / 2
                    border.width: 3
                    border.color: sessionWarning.surface
                    color: theme.yellowAccent
                    ColorImage {
                        anchors.centerIn: parent
                        width: 14
                        height: width
                        source: "resources/key.svg"
                        accentColor: theme.background
                    }
                }
            }
            Text {
                Layout.fillWidth: true
                Layout.topMargin: 16
                text: sessionWarning.heading
                font.family: geologicaFont.name
                font.pixelSize: 20
                font.weight: Font.DemiBold
                color: theme.text
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.Wrap
            }
            Text {
                Layout.fillWidth: true
                Layout.topMargin: 7
                visible: sessionWarning.hasPeer
                textFormat: Text.PlainText
                text: sessionWarning.contactName + "  ·  " + sessionWarning.server
                elide: Text.ElideMiddle
                horizontalAlignment: Text.AlignHCenter
                font.family: geologicaFont.name
                font.pixelSize: 14
                font.weight: Font.Medium
                color: theme.accent
            }
            PrivacyNote {
                Layout.topMargin: 14
                textFormat: Text.PlainText
                text: sessionWarning.recheck
                      ? qsTr("Several messages in a row could not be read. Compare codes with your contact in person or over another trusted channel.")
                      : sessionWarning.hasPeer
                      ? qsTr("Your current session is unchanged. Check with your contact through another channel to confirm they sent this request.")
                      : qsTr("Close the other client to connect to %1.").arg(sessionWarning.server)
                horizontalAlignment: Text.AlignHCenter
                lineHeight: 1.24
                color: Qt.alpha(theme.text, 0.78)
            }
            EntryButton {
                objectName: "reverifyContact"
                visible: sessionWarning.recheck
                Layout.topMargin: 22
                text: qsTr("Verify")
                onClicked: sessionWarning.openVerification()
                background: ContinuousRectangle {
                    radius: height / 2
                    color: theme.accent
                    opacity: parent.down ? 0.8 : 1
                }
            }
            EntryButton {
                Layout.topMargin: sessionWarning.recheck ? 8 : 22
                secondary: true
                text: sessionWarning.recheck ? qsTr("Later") : qsTr("Got it")
                onClicked: sessionWarning.close()
                background: ContinuousRectangle {
                    radius: height / 2
                    color: Qt.alpha(theme.accent, parent.down ? 0.15 : parent.hovered ? 0.11 : 0.065)
                }
            }
        }
    }
    MessageDialog {
        id: updatePreviewDialog
        title: qsTr("Test update")
        text: qsTr("The test file opened successfully.")
        informativeText: UpdateManager.downloadedFileName
        buttons: MessageDialog.Ok
    }
    Connections {
        target: UpdateManager
        function onPreviewOpened() { updatePreviewDialog.open() }
        function onErrorOccurred(message) {
            if (message && message.length > 0)
                AppNotifier.showNotification(qsTr("Update error"), message)
        }
    }
    MediaPlayer { // notification sound
        id: notificationSound
        source: "resources/sounds/notification.wav"
        audioOutput: AudioOutput {}
    }
    MediaPlayer { // notification sound for current chat
        id: notificationCurrentChatSound
        source: "resources/sounds/notification_current_chat.wav"
        audioOutput: AudioOutput {}
    }
    // Keep the action independent of the list delegate. A download can finish
    // after the row has scrolled out of view or the user has switched chats.
    function withDocumentFile(doc, ready) {
        if (doc.path) {
            ready(doc.path)
        } else if (!fileTransferManager.downloadFile(doc.server, doc.contact, doc.mid, doc.index, ready)) {
            AppNotifier.showInfo(qsTr("Could not download file"))
        }
    }

    function saveDocument(doc) {
        if (Platform.isDesktop) {
            documentSaveDialog.document = doc
            documentSaveDialog.selectedFile = fileTransferManager.suggestedSaveUrl(doc.name)
            documentSaveDialog.open()
        } else {
            withDocumentFile(doc, path => mainWindow.saveToDownloads(path, doc.name))
        }
    }

    FileDialog {
        id: documentSaveDialog
        property var document
        title: qsTr("Save as…")
        fileMode: FileDialog.SaveFile
        onAccepted: {
            const destination = selectedFile
            mainWindow.withDocumentFile(document, path => {
                if (!fileTransferManager.saveAs(path, destination))
                    AppNotifier.showNotification(qsTr("Save failed"), qsTr("Failed to save file"))
            })
        }
    }

    component ChatConfirmation: Popup {
        parent: Overlay.overlay
        anchors.centerIn: Overlay.overlay
        width: Math.min(390, mainWindow.width - 40)
        padding: 20
        modal: true
        focus: true
        closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside
        Overlay.modal: Rectangle { color: Qt.rgba(0, 0, 0, 0.55) }
        background: ContinuousRectangle {
            radius: 16
            color: theme.background
            PanelBorder { edgeColor: mainWindow.messageBubbleRim }
        }
    }

    function confirmSecretSend(bar) {
        secretSendDialog.bar = bar
        secretInterval.currentIndex = 0
        secretSendDialog.open()
    }

    ChatConfirmation {
        id: secretSendDialog
        property var bar: null
        onClosed: bar = null
        contentItem: ColumnLayout {
            spacing: 12
            Text {
                Layout.fillWidth: true
                text: qsTr("Send secretly")
                color: theme.accent
                font.family: geologicaFont.name
                font.pixelSize: 17
                font.weight: Font.Medium
            }
            PrivacyNote { text: qsTr("Viewing timer") }
            SettingsComboBox {
                id: secretInterval
                host: mainWindow
                Accessible.name: qsTr("Viewing timer")
                Layout.fillWidth: true
                font.family: geologicaFont.name
                accentColor: theme.accent
                baseColor: theme.background
                model: [qsTr("Off"), qsTr("3 seconds"), qsTr("10 seconds")]
            }
            PrivacyNote {
                text: secretInterval.currentIndex === 0
                    ? qsTr("After viewing, each item moves to the recipient’s Secret vault.")
                    : qsTr("Each item disappears when time runs out or the viewer closes. It won’t go to the vault.")
            }
            PrivacyNote {
                color: theme.redAccent
                text: Platform.isAndroid
                    ? qsTr("After sending, Android may ask to delete the originals. Files imported from other apps may remain there.")
                    : qsTr("After sending, the selected originals will be deleted from this device. Only blurred previews will remain in chat.")
            }
            PrivacyNote { text: qsTr("Both clients must support secret media. Screen capture cannot always be blocked.") }
            EntryButton {
                text: qsTr("Send secretly")
                enabled: !!secretSendDialog.bar?.visible && !AppSession.locked
                onClicked: {
                    const bar = secretSendDialog.bar
                    const seconds = [0, 3, 10][secretInterval.currentIndex]
                    secretSendDialog.close()
                    if (bar?.allowSecret && bar.visible && bar.enabled && seconds !== undefined)
                        bar.submit(seconds)
                }
            }
            EntryButton {
                secondary: true
                text: qsTr("Cancel")
                onClicked: secretSendDialog.close()
            }
        }
    }

    Popup {
        id: openDocumentDialog
        property var document: null
        property string link: ""
        function askLink(url) {
            if (!/^https?:\/\//i.test(url)) return
            document = null
            link = url
            open()
        }
        function ask(doc) {
            link = ""
            document = doc
            open()
        }
        modal: true
        focus: true
        parent: Overlay.overlay
        anchors.centerIn: Overlay.overlay
        width: Math.min(390, mainWindow.width - 40)
        padding: 20
        closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside
        Overlay.modal: Rectangle { color: Qt.rgba(0, 0, 0, 0.55) }
        background: ContinuousRectangle {
            radius: 16
            color: theme.background
            PanelBorder { edgeColor: mainWindow.messageBubbleRim }
        }
        contentItem: ColumnLayout {
            spacing: 12
            Text {
                Layout.fillWidth: true
                text: openDocumentDialog.link ? qsTr("Do you really want to open this link?")
                                              : qsTr("Open this file in another app? That app may keep an unencrypted copy.")
                wrapMode: Text.WordWrap
                font.family: geologicaFont.name
                font.weight: Font.Medium
                font.pixelSize: 17
                color: theme.accent
            }
            Flickable {
                id: targetScroll
                Layout.fillWidth: true
                Layout.preferredHeight: Math.min(targetText.implicitHeight, mainWindow.height * 0.32)
                contentHeight: targetText.implicitHeight
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                ScrollIndicator.vertical: ScrollIndicator {}
                Text {
                    id: targetText
                    width: targetScroll.width
                    text: openDocumentDialog.link || openDocumentDialog.document?.name || ""
                    onTextChanged: targetScroll.contentY = 0
                    textFormat: Text.PlainText
                    wrapMode: Text.WrapAtWordBoundaryOrAnywhere
                    font.family: geologicaFont.name
                    font.pixelSize: 14
                    color: theme.halfAccent
                }
            }
            RowLayout {
                Layout.fillWidth: true
                Layout.topMargin: 6
                spacing: 8
                EntryButton {
                    text: qsTr("Cancel")
                    secondary: true
                    onClicked: openDocumentDialog.close()
                }
                EntryButton {
                    text: qsTr("Open")
                    onClicked: {
                        const doc = openDocumentDialog.document
                        const url = openDocumentDialog.link
                        openDocumentDialog.close()
                        if (url) {
                            if (!Qt.openUrlExternally(url))
                                AppNotifier.showInfo(qsTr("Could not open link"))
                            return
                        }
                        mainWindow.withDocumentFile(doc, path => {
                            if (!fileTransferManager.openLocalFile(path))
                                AppNotifier.showInfo(qsTr("Could not open file"))
                        })
                    }
                }
            }
        }
    }

    Popup {
        id: mediaViewerPopup
        modal: true
        focus: true
        closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside
        width: mainWindow.width
        height: mainWindow.height
        x: 0
        y: 0
        padding: 0

        // Playlist shown in the viewer. Each entry:
        //   { path: <local path>, url: <file or avatar URL>, isVideo: bool, title: string }
        // A single media message opens a one-item list; an album opens with all
        // of its downloaded photos/videos so they can be swiped between.
        property string privateMode: ""
        property bool revealed: false
        property int seconds: 0
        function reveal() {
            if (privateMode !== "secret" || revealed) return
            if (!SecretVault.firstFrame()) {
                close()
                AppNotifier.showNotification(qsTr("Secret media"), qsTr("Could not open this media."))
                return
            }
            revealed = true
            if (seconds > 0) countdown.start()
        }
        Timer {
            id: countdown
            interval: 1000
            repeat: true
            onTriggered: if (mediaViewerPopup.seconds > 0) --mediaViewerPopup.seconds
        }
        property var mediaItems: []
        property int startIndex: 0

        property var attachmentSource: null
        readonly property var pages: attachmentSource ? galleryPages : mediaViewerSwipe
        readonly property var currentPage: pages.currentItem
        readonly property var currentAttachment: attachmentSource
            ? attachmentSource.previewItem(galleryPages.currentIndex) : null
        readonly property string currentTitle: (currentPage && currentPage.mediaTitle) ? currentPage.mediaTitle : ""

        function saveFailed() {
            AppNotifier.showNotification(qsTr("Save failed"), qsTr("Failed to save file"))
        }

        function saveCurrent(gallery) {
            if (privateMode) return
            const item = attachmentSource ? { path: attachmentSource.previewPath,
                                              title: currentTitle, isVideo: currentPage.isVideo }
                                          : mediaItems[mediaViewerSwipe.currentIndex]
            if (attachmentSource && !item.path) return
            if (!item)
                return
            const path = item.path || Account.prepareAvatarExport(item.url)
            const name = item.path ? item.title : "avatar.png"
            if (!path) {
                saveFailed()
                return
            }
            if (Platform.isDesktop) {
                mediaSaveDialog.sourcePath = path
                mediaSaveDialog.selectedFile = fileTransferManager.suggestedSaveUrl(name)
                mediaSaveDialog.open()
                return
            }
            if (gallery) {
                const ok = Platform.isAndroid
                    ? AndroidSystemUi.savePublicFile(path, name, true, item.isVideo).length > 0
                    : fileTransferManager.copyToGallery(path, name, item.isVideo)
                if (ok)
                    AppNotifier.showNotification(qsTr("Saved to Gallery"), name)
                else
                    saveFailed()
            } else {
                mainWindow.saveToDownloads(path, name)
            }
            Account.clearAvatarExport()
        }

        FileDialog {
            id: mediaSaveDialog
            property string sourcePath
            title: qsTr("Save as…")
            fileMode: FileDialog.SaveFile
            onAccepted: {
                if (!fileTransferManager.saveAs(sourcePath, selectedFile))
                    mediaViewerPopup.saveFailed()
                Account.clearAvatarExport()
            }
            onRejected: Account.clearAvatarExport()
        }

        onOpened: {
            if (attachmentSource) {
                galleryPages.currentIndex = startIndex
                galleryPages.positionViewAtIndex(startIndex, ListView.Beginning)
                if (attachmentSource.previewIndex !== startIndex)
                    attachmentSource.previewAt(startIndex)
            } else mediaViewerSwipe.setCurrentIndex(startIndex)
        }

        // The popup has an exit animation. Drop decoded frames and stop audio
        // synchronously at the deadline, before the animation can run.
        onAboutToHide: {
            if (privateMode) {
                mediaItems = []
                revealed = false
                countdown.stop()
            }
        }
        onClosed: {
            if (attachmentSource) {
                viewerCaption.clear()
                attachmentSource.previewAt(-1)
            }
            mediaMenu.close()
            const viewingSecret = privateMode === "secret"
            attachmentSource = null
            mediaItems = []
            countdown.stop()
            revealed = false
            privateMode = ""
            if (viewingSecret) SecretVault.closeView()
            startIndex = 0
        }

        Overlay.modal: Rectangle {
            color: mediaViewerPopup.attachmentSource || mediaViewerPopup.privateMode ? "black" : Qt.rgba(0, 0, 0, 0.92)
        }

        background: Item {}

        Item {
            id: viewerContent
            anchors.fill: parent

            Menu {
                id: mediaMenu
                enter: MenuTransition {}
                exit: MenuTransition { closing: true }
                parent: viewerContent
                popupType: Popup.Item
                modal: false
                dim: false
                topInset: 0
                bottomInset: 0
                padding: 0
                margins: 8
                width: deleteMediaAction.visible ? deleteMediaAction.implicitWidth : Math.max(saveMediaAction.implicitWidth,
                                downloadMediaAction.visible ? downloadMediaAction.implicitWidth : 0)
                background: GlassMenuBackground { menu: mediaMenu }

                MyMenuItem {
                    id: saveMediaAction
                    visible: !mediaViewerPopup.privateMode
                    enabled: visible
                    height: visible ? implicitHeight : 0
                    text: Platform.isMobile ? qsTr("Save to Gallery") : qsTr("Save as…")
                    iconSource: Platform.isMobile ? "resources/photo.svg" : "resources/save.svg"
                    leftAlign: true
                    colorAccent: theme.accent
                    colorBackground: theme.background
                    colorHighlighted: mainWindow.adjustContrast(theme.background, 1.1)
                    onTriggered: mediaViewerPopup.saveCurrent(Platform.isMobile)
                }
                MyMenuItem {
                    id: downloadMediaAction
                    visible: Platform.isMobile && !mediaViewerPopup.privateMode
                    enabled: visible
                    height: visible ? implicitHeight : 0
                    text: qsTr("Save to Downloads")
                    iconSource: "resources/download.svg"
                    leftAlign: true
                    colorAccent: theme.accent
                    colorBackground: theme.background
                    colorHighlighted: mainWindow.adjustContrast(theme.background, 1.1)
                    onTriggered: mediaViewerPopup.saveCurrent(false)
                }
                MyMenuItem {
                    id: deleteMediaAction
                    visible: mediaViewerPopup.privateMode === "vault"
                    enabled: visible
                    height: visible ? implicitHeight : 0
                    text: qsTr("Delete")
                    iconSource: "resources/remove.svg"
                    isRed: true
                    leftAlign: true
                    colorRedAccent: theme.redAccent
                    colorBackground: theme.background
                    colorHighlighted: mainWindow.adjustContrast(theme.background, 1.1)
                    onTriggered: {
                        const index = mediaViewerSwipe.currentIndex
                        mediaViewerPopup.close()
                        if (!SecretVault.remove(index))
                            AppNotifier.showNotification(qsTr("Secret vault"), qsTr("Could not delete this item."))
                    }
                }
            }

            TapHandler {
                enabled: Platform.isDesktop && mediaViewerPopup.privateMode !== "secret"
                acceptedButtons: Qt.RightButton
                onTapped: function(point) {
                    mediaMenu.popup(point.position.x, point.position.y)
                }
            }

            SwipeView {
                id: mediaViewerSwipe
                visible: !mediaViewerPopup.attachmentSource
                anchors.fill: parent
                clip: true
                // While the current photo is zoomed in, a drag pans the image
                // instead of paging, so disable swiping to keep the two gestures
                // from fighting. Swiping is also pointless with a single item.
                interactive: count > 1 && !(currentItem && currentItem.zoomed)

                function setCurrentIndex(i) {
                    if (count <= 0)
                        return
                    if (i < 0) i = 0
                    if (i >= count) i = count - 1
                    currentIndex = i
                }

                Repeater {
                    model: mediaViewerPopup.mediaItems
                    delegate: mediaViewerPageComponent
                }
            }

            // The same photo gestures and video controls as a chat album, with
            // virtual pages so opening a folder never instantiates its entire grid.
            ListView {
                id: galleryPages
                anchors.fill: parent
                anchors.bottomMargin: viewerCaption.visible ? viewerCaption.height + viewerCaption.anchors.bottomMargin + 4 : 0
                visible: !!mediaViewerPopup.attachmentSource
                orientation: ListView.Horizontal
                snapMode: ListView.SnapOneItem
                highlightRangeMode: ListView.StrictlyEnforceRange
                highlightMoveDuration: 0
                boundsBehavior: Flickable.StopAtBounds
                clip: true
                interactive: !mediaViewerPopup.attachmentSource?.busy && !(currentItem && currentItem.zoomed)
                model: mediaViewerPopup.attachmentSource ? mediaViewerPopup.attachmentSource.mediaCount : 0
                delegate: mediaViewerPageComponent
                onCurrentIndexChanged: {
                    const source = mediaViewerPopup.attachmentSource
                    if (source && mediaViewerPopup.opened && currentIndex >= 0
                            && currentIndex !== source.previewIndex)
                        source.previewAt(currentIndex)
                }
            }
            BusyIndicator {
                anchors.centerIn: parent
                running: !!mediaViewerPopup.attachmentSource && !mediaViewerPopup.attachmentSource.previewPath
                         && !mediaViewerPopup.attachmentSource.previewFailed
                visible: running
            }
            Text {
                anchors.centerIn: parent
                visible: !!mediaViewerPopup.attachmentSource && mediaViewerPopup.attachmentSource.previewFailed
                color: "white"
                text: qsTr("Preview unavailable")
            }
            AttachmentCaption {
                id: viewerCaption
                visible: !!mediaViewerPopup.attachmentSource
                enabled: !mediaViewerPopup.attachmentSource?.busy && !!mediaViewerPopup.currentAttachment && !galleryPages.moving
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                anchors.leftMargin: 8
                anchors.rightMargin: 8
                anchors.bottomMargin: mainWindow.safeBottomInset + mainWindow.bottomInsetTrim + inset
                host: mainWindow
                glass: glassPreferences
                backdrop: galleryPages
                count: 1
                allowSecret: !!mediaViewerPopup.attachmentSource?.allowSecret && !mediaViewerPopup.attachmentSource.documents
                onSend: (text, seconds) => {
                    const item = mediaViewerPopup.currentAttachment
                    if (item && !galleryPages.moving)
                        mediaViewerPopup.attachmentSource.attach(text, item, seconds)
                }
            }
            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.bottom: viewerCaption.top
                anchors.bottomMargin: 8
                color: "white"
                visible: viewerCaption.visible && !!text
                text: mediaViewerPopup.attachmentSource?.warning || ""
            }
            BusyIndicator {
                anchors.centerIn: parent
                running: !!mediaViewerPopup.attachmentSource?.copying
                visible: running
            }
            Item {
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.margins: Platform.isMobile ? 10 : 20
                anchors.topMargin: Platform.isMobile ? mainWindow.safeTopInset + 8 : 20
                height: 44
                enabled: !mediaViewerPopup.attachmentSource?.busy

                RowLayout {
                    anchors.fill: parent
                    spacing: 8

                    MediaBubble {
                        host: mainWindow
                        glass: glassPreferences
                        backdrop: mediaViewerPopup.pages
                        Layout.preferredHeight: 44
                        Layout.preferredWidth: Math.ceil(viewerTitle.implicitWidth) + 32
                        Layout.minimumWidth: 0
                        Layout.maximumWidth: Math.ceil(viewerTitle.implicitWidth) + 32
                        Layout.fillWidth: true
                        Text {
                            id: viewerTitle
                            anchors.fill: parent
                            anchors.leftMargin: 14
                            anchors.rightMargin: 14
                            verticalAlignment: Text.AlignVCenter
                            text: mediaViewerPopup.privateMode === "secret"
                                ? (mediaViewerPopup.seconds ? qsTr("%1 s").arg(mediaViewerPopup.seconds) + " · " : "")
                                  + (mediaViewerPopup.revealed && mediaViewerPopup.currentTitle || qsTr("Secret media"))
                                : mediaViewerPopup.privateMode === "vault" ? qsTr("Secret vault")
                                : mediaViewerPopup.currentTitle || qsTr("Media")
                            textFormat: Text.PlainText
                            color: mainWindow.theme.accent
                            font.pixelSize: 14
                            font.family: Platform.isAndroid ? "Roboto" : geologicaFont.name
                            font.weight: Font.DemiBold
                            elide: Text.ElideMiddle
                        }
                    }
                    Item { Layout.fillWidth: true; Layout.preferredWidth: 0 }

                    Rectangle {
                        readonly property var picker: mediaViewerPopup.attachmentSource
                        readonly property var entry: mediaViewerPopup.currentAttachment
                        readonly property int number: entry ? picker.selected.indexOf(entry.uri) + 1 : 0
                        visible: !!entry
                        Layout.preferredWidth: 30
                        Layout.preferredHeight: 30
                        radius: 15
                        color: number ? mainWindow.theme.accent : "#55000000"
                        border.width: 2
                        border.color: "white"
                        Text {
                            anchors.centerIn: parent
                            text: parent.number || ""
                            font.bold: true
                            color: mainWindow.theme.background
                        }
                        MouseArea {
                            anchors.fill: parent
                            anchors.margins: -5
                            onClicked: parent.picker.toggle(parent.entry)
                        }
                    }

                    BottomButton {
                        visible: mediaViewerPopup.privateMode === "vault"
                                 || (Platform.isMobile && mediaViewerPopup.privateMode !== "secret")
                        Layout.preferredWidth: 44
                        Layout.preferredHeight: 44
                        background: MediaBubble {
                            host: mainWindow
                            glass: glassPreferences
                            backdrop: mediaViewerPopup.pages
                            roundButton: true
                        }
                        icon.source: "resources/menu.svg"
                        icon.color: mainWindow.theme.accent
                        icon.width: 22
                        icon.height: 22
                        onClicked: {
                            const pos = mapToItem(viewerContent, width, height)
                            mediaMenu.popup(pos.x - mediaMenu.width, pos.y + 6)
                        }
                    }

                    BottomButton {
                        Layout.preferredWidth: 44
                        Layout.preferredHeight: 44
                        background: MediaBubble {
                            host: mainWindow
                            glass: glassPreferences
                            backdrop: mediaViewerPopup.pages
                            roundButton: true
                        }
                        icon.source: "resources/close.svg"
                        icon.color: mainWindow.theme.accent
                        icon.width: 16
                        icon.height: 16
                        onClicked: mediaViewerPopup.close()
                    }
                }
            }
        }

        // ---- One swipe page: a zoomable photo or a playable video ----
        Component {
            id: mediaViewerPageComponent

            Item {
                id: page

                readonly property bool canShow: mediaViewerPopup.privateMode !== "secret" || mediaViewerPopup.revealed
                readonly property bool loadPage: mediaViewerPopup.privateMode !== "vault" || isCurrentPage
                readonly property var picker: mediaViewerPopup.attachmentSource
                readonly property var entry: picker ? picker.previewItem(index) : null
                readonly property bool isVideo: picker ? !!entry && entry.video : modelData.isVideo === true
                readonly property string mediaTitle: picker ? (entry ? entry.name : "") : (modelData.title || "")
                readonly property bool isCurrentPage: picker ? ListView.isCurrentItem : SwipeView.isCurrentItem
                readonly property url mediaUrl: picker
                    ? (isCurrentPage && picker.previewIndex === index ? picker.previewUrl : "")
                    : (modelData.url || "")
                Binding on width { when: !!page.picker; value: galleryPages.width }
                Binding on height { when: !!page.picker; value: galleryPages.height }
                // Read by SwipeView.interactive to block paging while zoomed in.
                property bool zoomed: imageLoader.item ? imageLoader.item.zoomed : false

                onIsCurrentPageChanged: {
                    if (!isCurrentPage && imageLoader.item)
                        imageLoader.item.resetZoom()
                }

                // -------- Photo (pinch / wheel / double-tap zoom + drag pan) --------
                Loader {
                    id: imageLoader
                    anchors.fill: parent
                    active: page.loadPage && !page.isVideo && (!page.picker || !!page.mediaUrl.toString())
                    visible: active
                    sourceComponent: Item {
                        id: zoomer
                        anchors.fill: parent
                        clip: true

                        readonly property real maxScale: 5.0
                        property bool zoomed: pinch.active || Math.abs(photo.scale - 1) > 0.001
                        property real wheelScale: 1

                        Timer {
                            id: wheelReturn
                            interval: 500
                            onTriggered: if (!pinch.active && zoomer.wheelScale < 1)
                                zoomer.resetZoom()
                        }

                        function resetZoom() {
                            wheelReturn.stop()
                            photo.scale = 1.0
                            photo.x = 0
                            photo.y = 0
                        }

                        // Zoom to targetScale, keeping the point (cx, cy) stationary
                        // (center-origin scaling => translate by (p - center)(1 - s)).
                        function zoomTo(targetScale, cx, cy) {
                            targetScale = Math.min(maxScale, targetScale)
                            if (Math.abs(targetScale - 1) < 0.001) {
                                resetZoom()
                                return
                            }
                            photo.x = (cx - zoomer.width / 2) * (1 - targetScale)
                            photo.y = (cy - zoomer.height / 2) * (1 - targetScale)
                            photo.scale = targetScale
                        }

                        Image {
                            id: photo
                            width: zoomer.width
                            height: zoomer.height
                            transformOrigin: Item.Center
                            fillMode: Image.PreserveAspectFit
                            asynchronous: true
                            cache: false
                            smooth: true
                            mipmap: !Platform.isAndroid
                            source: page.mediaUrl
                            visible: page.canShow
                            onStatusChanged: {
                                if (status === Image.Ready) mediaViewerPopup.reveal()
                                else if (status === Image.Error && mediaViewerPopup.privateMode === "secret")
                                    mediaViewerPopup.close()
                            }
                            autoTransform: true
                            sourceSize: page.picker ? Qt.size(3072, 3072) : Qt.size(-1, -1)

                            Behavior on scale {
                                enabled: !pinch.active
                                NumberAnimation { duration: 140; easing.type: Easing.OutCubic }
                            }
                            Behavior on x {
                                enabled: !pinch.active && !panArea.drag.active
                                NumberAnimation { duration: 140; easing.type: Easing.OutCubic }
                            }
                            Behavior on y {
                                enabled: !pinch.active && !panArea.drag.active
                                NumberAnimation { duration: 140; easing.type: Easing.OutCubic }
                            }
                        }

                        PinchArea {
                            id: pinch
                            anchors.fill: parent
                            property bool active: false
                            property real startDistance
                            property real startScale
                            property point anchor

                            function distance(event) {
                                return Math.hypot(event.point1.x - event.point2.x,
                                                  event.point1.y - event.point2.y)
                            }

                            onPinchStarted: function(event) {
                                startDistance = distance(event)
                                if (startDistance <= 0) {
                                    event.accepted = false
                                    return
                                }
                                wheelReturn.stop()
                                active = true
                                startScale = photo.scale
                                anchor = Qt.point(event.center.x - photo.x - photo.width / 2,
                                                  event.center.y - photo.y - photo.height / 2)
                            }
                            onPinchUpdated: function(event) {
                                if (event.pointCount !== 2)
                                    return
                                const ratio = Math.min(zoomer.maxScale / startScale,
                                                       distance(event) / startDistance)
                                photo.scale = startScale * ratio
                                photo.x = event.center.x - photo.width / 2 - anchor.x * ratio
                                photo.y = event.center.y - photo.height / 2 - anchor.y * ratio
                            }
                            onPinchFinished: {
                                active = false
                                if (photo.scale <= 1.001)
                                    zoomer.resetZoom()
                            }

                            // PinchArea filters events sent to its children. Keep
                            // taps and one-finger pans inside it to allow a second
                            // touch to take over without losing the first point.
                            MouseArea {
                                id: panArea
                                anchors.fill: parent
                                drag.target: !pinch.active && photo.scale > 1.01 ? photo : null
                                onDoubleClicked: mouse => {
                                    wheelReturn.stop()
                                    if (zoomer.zoomed)
                                        zoomer.resetZoom()
                                    else
                                        zoomer.zoomTo(2.5, mouse.x, mouse.y)
                                }
                            }
                        }

                        WheelHandler {
                            acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
                            onWheel: function(event) {
                                if (!event.angleDelta.y || pinch.active)
                                    return
                                // Accumulate against the target while the previous step is animating.
                                const base = wheelReturn.running ? zoomer.wheelScale : photo.scale
                                const factor = Math.pow(1.2, event.angleDelta.y / 120)
                                zoomer.wheelScale = Math.min(zoomer.maxScale, base * factor)
                                zoomer.zoomTo(zoomer.wheelScale, event.x, event.y)
                                wheelReturn.restart()
                            }
                        }
                    }
                }

                // -------- Video (own player, plays only while current) --------
                Loader {
                    id: videoLoader
                    anchors.fill: parent
                    active: page.loadPage && page.isVideo && (!page.picker || !!page.mediaUrl.toString())
                    visible: active
                    sourceComponent: Item {
                        anchors.fill: parent

                        AudioOutput { id: pageAudio; volume: 1.0; muted: !page.canShow }
                        Connections {
                            target: pageVideo.videoSink
                            enabled: mediaViewerPopup.privateMode === "secret" && !mediaViewerPopup.revealed
                            function onVideoFrameChanged() {
                                if (pageVideo.videoSink.videoSize.width > 0) mediaViewerPopup.reveal()
                            }
                        }
                        MediaPlayer {
                            id: pagePlayer
                            property url inputUrl: page.mediaUrl
                            onInputUrlChanged: fileTransferManager.loadVideo(this, inputUrl)
                            audioOutput: pageAudio
                            videoOutput: pageVideo
                            onErrorOccurred: if (mediaViewerPopup.privateMode === "secret") mediaViewerPopup.close()
                        }

                        Connections {
                            target: page
                            function onIsCurrentPageChanged() {
                                if (page.isCurrentPage) {
                                    pagePlayer.play()
                                } else {
                                    pagePlayer.pause()
                                    pagePlayer.position = 0
                                }
                            }
                        }
                        Component.onCompleted: if (page.isCurrentPage) pagePlayer.play()
                        Component.onDestruction: pagePlayer.stop()

                        VideoOutput {
                            id: pageVideo
                            visible: page.canShow
                            anchors.fill: parent
                            anchors.topMargin: 72
                            anchors.bottomMargin: 92
                            fillMode: VideoOutput.PreserveAspectFit
                        }

                        // TapHandler (not MouseArea) so a horizontal drag still
                        // reaches the SwipeView and pages between videos — a
                        // full-screen MouseArea would swallow the swipe.
                        TapHandler {
                            acceptedButtons: Qt.LeftButton
                            onTapped: {
                                if (pagePlayer.playbackState === MediaPlayer.PlayingState)
                                    pagePlayer.pause()
                                else
                                    pagePlayer.play()
                            }
                        }

                        Rectangle {
                            anchors.centerIn: parent
                            visible: pagePlayer.playbackState !== MediaPlayer.PlayingState
                            width: 64
                            height: 64
                            radius: 32
                            color: Qt.rgba(0, 0, 0, 0.45)
                            ColorImage {
                                anchors.centerIn: parent
                                width: 30
                                height: 30
                                source: "resources/play.svg"
                                accentColor: "white"
                            }
                        }

                        // Bottom control bar
                        ContinuousRectangle {
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.bottom: parent.bottom
                            anchors.margins: 20
                            height: 56
                            radius: 18
                            color: Qt.rgba(0, 0, 0, 0.35)

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 8
                                anchors.rightMargin: 14
                                spacing: 12

                                BottomButton {
                                    Layout.preferredWidth: 36
                                    Layout.preferredHeight: 36
                                    icon.source: pagePlayer.playbackState === MediaPlayer.PlayingState ? "resources/pause.svg" : "resources/play.svg"
                                    icon.color: mainWindow.theme.accent
                                    icon.width: 18
                                    icon.height: 18
                                    onClicked: {
                                        if (pagePlayer.playbackState === MediaPlayer.PlayingState)
                                            pagePlayer.pause()
                                        else
                                            pagePlayer.play()
                                    }
                                }

                                Slider {
                                    Layout.fillWidth: true
                                    from: 0
                                    to: Math.max(pagePlayer.duration, 1)
                                    value: pagePlayer.position
                                    onMoved: pagePlayer.setPosition(value)
                                }

                                Text {
                                    text: mainWindow.formatDuration(pagePlayer.position) + " / " + mainWindow.formatDuration(pagePlayer.duration)
                                    color: mainWindow.theme.halfAccent
                                    font.pixelSize: 11
                                    font.family: geologicaFont.name
                                }
                            }
                        }
                    }
                }
            }
        }
    }
    Material.theme: Material.Dark
    Material.accent: theme.accent
    flags: {
        if (Platform.useMacWindowFrame)
            return Qt.Window | Qt.ExpandedClientAreaHint | Qt.NoTitleBarBackgroundHint
        if (Platform.useCustomWindowFrame || Platform.mobilePreview)
            return Qt.Window | Qt.FramelessWindowHint
        return Qt.Window
    }
    property bool isWindowMaximized: false

    // Read the insets at the window edge, before the page layout consumes them.
    readonly property real safeTopInset: Platform.isMobile ? safeAreaProbe.SafeArea.margins.top : 0
    // Floating controls already provide some padding above the navigation bar.
    // Older Android opts into drawing under it only while a conversation is open.
    readonly property real bottomInsetTrim: 18
    readonly property real safeBottomInset: (AndroidSystemUi.available && (AndroidSystemUi.edgeToEdge || wallpaperBehindSystemBars)) ? Math.max(0, safeAreaProbe.SafeArea.margins.bottom - bottomInsetTrim) : 0
    property real restoreX: 0
    property real restoreY: 0
    property real restoreWidth: 1024
    property real restoreHeight: 640

    function centerOnCurrentScreen() {
        if (!screen) {
            return
        }

        x = screen.virtualX + (screen.width - width) / 2
        y = screen.virtualY + (screen.height - height) / 2
    }

    function toggleMaximize() {
        if (isWindowMaximized) {
            mainWindow.showNormal()
            x = restoreX
            y = restoreY
            width = restoreWidth
            height = restoreHeight
            isWindowMaximized = false
            return
        }

        restoreX = x
        restoreY = y
        restoreWidth = width
        restoreHeight = height

        mainWindow.showMaximized()
        isWindowMaximized = true
    }
    // Galaxy A26 portrait preview, 1080 × 2340 at a logical density of 3.
    readonly property size mobilePreviewSize: Qt.size(360, 780)
    width: Platform.mobilePreview ? mobilePreviewSize.width : 1024
    height: Platform.mobilePreview ? mobilePreviewSize.height : 640
    minimumHeight: Platform.mobilePreview ? mobilePreviewSize.height : 480
    minimumWidth: Platform.mobilePreview ? mobilePreviewSize.width : 640
    maximumHeight: Platform.mobilePreview ? mobilePreviewSize.height : 16777215
    maximumWidth: Platform.mobilePreview ? mobilePreviewSize.width : 16777215
    color: theme.background
    visible: true
    title: Platform.useMacWindowFrame ? "" : qsTr("Patronus")
    Component.onCompleted: {
        if (Platform.useFullScreenWindow) {
            mainWindow.showFullScreen()
        } else if (Platform.useMaximizedWindow) {
            mainWindow.showMaximized()
        } else {
            centerOnCurrentScreen()
        }

        Qt.callLater(updateSystemBarStyle)
    }
    onVisibilityChanged: function(visibility) {
        if (visibility === Window.Minimized || visibility === Window.Hidden) SecretVault.lock()
        isWindowMaximized = visibility === Window.Maximized || visibility === Window.FullScreen
    }
    // A modal popup can swallow Back before it reaches the root item.
    // Listen on its focused item while composing an attachment.
    Connections {
        target: !Platform.isMobile ? null
            : attachmentSheet.item?.visible && mainWindow.activeFocusItem
              ? mainWindow.activeFocusItem.Keys : mainWindow.contentItem.Keys
        function onReleased(event) {
            if ((event.key === Qt.Key_Back || event.key === Qt.Key_Escape) && mainWindow.navigateBack()) {
                mainWindow.backGestureHandled = true
                backGestureHandledTimer.restart()
                event.accepted = true
            }
        }
    }
    onClosing: function(close) {
        if (Platform.isAndroid && !mainWindow.backGestureHandled && mainWindow.navigateBack())
            close.accepted = false
    }
    MouseArea { // left edge
        visible: Platform.showResizeHandles
        anchors.left: parent.left
        anchors.top: parent.top
        anchors.bottom: parent.bottom
        width: Platform.showResizeHandles ? 5 : 0
        enabled: Platform.showResizeHandles
        cursorShape: Qt.SizeHorCursor
        onPressed: mainWindow.startSystemResize(Qt.LeftEdge)
        z: 500
    }
    MouseArea { // right edge
        visible: Platform.showResizeHandles
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.bottom: parent.bottom
        width: Platform.showResizeHandles ? 5 : 0
        enabled: Platform.showResizeHandles
        cursorShape: Qt.SizeHorCursor
        onPressed: mainWindow.startSystemResize(Qt.RightEdge)
        z: 500
    }
    MouseArea { // top edge
        visible: Platform.showResizeHandles
        anchors.top: parent.top
        anchors.left: parent.left
        anchors.right: parent.right
        height: Platform.showResizeHandles ? 5 : 0
        enabled: Platform.showResizeHandles
        cursorShape: Qt.SizeVerCursor
        onPressed: mainWindow.startSystemResize(Qt.TopEdge)
        z: 500
    }
    MouseArea { // bottom edge
        visible: Platform.showResizeHandles
        anchors.bottom: parent.bottom
        anchors.left: parent.left
        anchors.right: parent.right
        height: Platform.showResizeHandles ? 5 : 0
        enabled: Platform.showResizeHandles
        cursorShape: Qt.SizeVerCursor
        onPressed: mainWindow.startSystemResize(Qt.BottomEdge)
        z: 500
    }
    Item { // safe-area probe: fixed, full-window; exposes system insets via SafeArea
        id: safeAreaProbe
        anchors.fill: parent
        z: -1
    }
    Rectangle { // top panel
        id: topPanel
        width: parent.width
        height: 5 + (Platform.useMacWindowFrame ? Math.max(25, safeAreaProbe.SafeArea.margins.top) : 25)
        z: 300
        color: theme.background
        visible: Platform.isDesktop
        property var openMenu: null
        readonly property color menuText: theme.accent
        readonly property color menuMuted: mainWindow.mixColors(theme.background, theme.accent, 0.82)
        readonly property color menuHover: Qt.alpha(theme.accent, 0.08)
        readonly property bool showCommands: Platform.isDesktop && !AppSession.locked && stack.currentItem
            && stack.currentItem.objectName !== "welcomePage"
            && stack.currentItem.objectName !== "messageStatusInfoPage"
            && stack.currentItem.objectName !== "sessionFingerprintPage"
            && stack.currentItem.objectName !== "regPage"
            && stack.currentItem.objectName !== "warnPage"
            && stack.currentItem.objectName !== "createPage"
            && stack.currentItem.objectName !== "profileSetupPage"
            && stack.currentItem.objectName !== "e2eInfoPage"
            && stack.currentItem.objectName !== "changePasswordPage"
            && stack.currentItem.objectName !== "passwordPage"
            && stack.currentItem.objectName !== "addContactPage"
            && stack.currentItem.objectName !== "scanQrPage"
            && stack.currentItem.objectName !== "donatePage"

        function openPage(page, name) {
            function navigate() {
                if (stack.currentItem.objectName === name)
                    stack.pop()
                else
                    stack.push(page)
            }
            if (!mainWindow.maybeGuardLeave(navigate))
                navigate()
        }

        MouseArea {
            anchors.fill: parent
            enabled: Platform.isDesktop
            onPressed: mainWindow.startSystemMove()
        }
        RowLayout {
            anchors.fill: parent
            // Center the row in the native title bar; leave the extra header space below it.
            anchors.bottomMargin: Platform.useMacWindowFrame && mainWindow.visibility !== Window.FullScreen ? 6 : 0
            // Leave room for the native macOS window controls.
            anchors.leftMargin: Platform.useMacWindowFrame ? 82 : 10
            anchors.rightMargin: Platform.useMacWindowFrame ? 4 : 0
            spacing: 2

            Logo {
                visible: Platform.useCustomWindowFrame
                Layout.preferredWidth: 13
                Layout.preferredHeight: 13
                accentColor: theme.accent
            }
            Text {
                visible: Platform.useCustomWindowFrame
                Layout.rightMargin: topPanel.showCommands ? 8 : 0
                text: "Patronus"
                color: theme.accent
                font.pixelSize: 11
                font.bold: true
            }
            component HeaderMenu: T.Menu {
                id: menu
                transformOrigin: Item.TopLeft
                enter: MenuTransition {}
                exit: MenuTransition { closing: true }
                y: parent.height + 4
                popupType: Popup.Item
                dim: false
                onAboutToShow: topPanel.openMenu = menu
                onClosed: if (topPanel.openMenu === menu) topPanel.openMenu = null
                implicitWidth: contentChildren.reduce((w, item) => Math.max(w, item.implicitWidth + leftPadding + rightPadding), 190)
                implicitHeight: implicitContentHeight + topPadding + bottomPadding
                padding: 4
                spacing: 0
                contentItem: ListView {
                    model: menu.contentModel
                    currentIndex: menu.currentIndex
                    implicitHeight: contentHeight
                    interactive: false
                    clip: true
                }
                background: ContinuousRectangle {
                    radius: 6
                    color: mainWindow.chatPanelSurface
                    RectangularShadow {
                        anchors.fill: parent
                        z: -1
                        offset.y: 2
                        blur: 8
                        radius: parent.radius
                        color: Qt.rgba(0, 0, 0, 0.12)
                    }
                }
            }
            component HeaderMenuItem: T.MenuItem {
                id: entry
                required property string keySequence
                Shortcut {
                    id: hotkey
                    sequence: entry.keySequence
                    enabled: topPanel.showCommands && entry.enabled
                    autoRepeat: false
                    onActivated: {
                        if (topPanel.openMenu)
                            topPanel.openMenu.dismiss()
                        entry.triggered()
                    }
                }
                padding: 6
                horizontalPadding: 10
                hoverEnabled: true
                implicitWidth: implicitContentWidth + leftPadding + rightPadding
                implicitHeight: Math.max(20, implicitContentHeight) + topPadding + bottomPadding
                contentItem: RowLayout {
                    spacing: 24
                    Text {
                        Layout.fillWidth: true
                        text: entry.text
                        font.family: geologicaFont.name
                        font.pixelSize: 13
                        color: topPanel.menuText
                    }
                    Text {
                        text: hotkey.nativeText
                        font.family: geologicaFont.name
                        font.pixelSize: 11
                        color: topPanel.menuMuted
                    }
                }
                background: ContinuousRectangle {
                    radius: 4
                    color: entry.highlighted || entry.hovered ? topPanel.menuHover : "transparent"
                }
                HoverHandler { cursorShape: Qt.PointingHandCursor }
            }
            component HeaderCommand: AbstractButton {
                id: command
                property alias entries: dropdown.contentData
                onClicked: dropdown.open()
                Keys.onDownPressed: dropdown.open()
                HeaderMenu { id: dropdown }
                readonly property bool active: hovered || down || visualFocus || dropdown.visible
                visible: topPanel.showCommands
                hoverEnabled: true
                Layout.preferredHeight: 26
                Layout.alignment: Qt.AlignVCenter
                horizontalPadding: 10
                font.family: geologicaFont.name
                font.pixelSize: 13
                contentItem: Text {
                    text: command.text
                    font: command.font
                    color: command.active ? topPanel.menuText : topPanel.menuMuted
                    horizontalAlignment: Text.AlignHCenter
                    verticalAlignment: Text.AlignVCenter
                }
                background: ContinuousRectangle {
                    radius: 6
                    color: command.active ? topPanel.menuHover : "transparent"
                }
                HoverHandler { cursorShape: Qt.PointingHandCursor }
            }
            HeaderCommand {
                text: qsTr("Service")
                entries: [
                    HeaderMenuItem {
                        text: qsTr("Settings")
                        keySequence: "Ctrl+,"
                        onTriggered: topPanel.openPage(settingsPage, "settingsPage")
                    },
                    HeaderMenuItem {
                        text: qsTr("Updates")
                        keySequence: "Ctrl+Shift+U"
                        onTriggered: topPanel.openPage(updatesPage, "updatesPage")
                    },
                    HeaderMenuItem {
                        text: qsTr("Troubleshooting")
                        keySequence: "Ctrl+Shift+T"
                        onTriggered: topPanel.openPage(troubleshootingPage, "troubleshootingPage")
                    }
                ]
            }
            HeaderCommand {
                text: "QR"
                entries: [
                    HeaderMenuItem {
                        text: qsTr("Scan QR")
                        keySequence: "Ctrl+Shift+S"
                        onTriggered: topPanel.openPage(scanQrPage, "scanQrPage")
                    },
                    HeaderMenuItem {
                        text: qsTr("My QR")
                        keySequence: "Ctrl+Shift+M"
                        onTriggered: topPanel.openPage(qrCodePage, "qrCodePage")
                    }
                ]
            }
            HeaderCommand {
                text: qsTr("Help")
                entries: [
                    HeaderMenuItem {
                        text: qsTr("Donate")
                        keySequence: "Ctrl+Shift+D"
                        onTriggered: topPanel.openPage(donatePage, "donatePage")
                    },
                    HeaderMenuItem {
                        text: qsTr("About")
                        keySequence: "F1"
                        onTriggered: topPanel.openPage(aboutPage, "aboutPage")
                    }
                ]
            }
            Item {
                visible: !topPanel.showCommands
                Layout.fillWidth: true
            }
            Item {
                id: connectionStatusPanel
                visible: topPanel.showCommands
                Layout.fillWidth: true
                Layout.fillHeight: true
                Layout.minimumWidth: 0

                property string serverAddress: Settings.getTextSetting("serverAddress", qsTr("Not connected"))
                property bool serverAuthed: false
                property int serverPingMs: -1
                property bool prekeyGenerationActive: false
                property string prekeyGenerationText: ""

                Component.onCompleted: {
                    connectionStatusPanel.serverAuthed = connections.isConnected(connectionStatusPanel.serverAddress) && connections.isAuthenticated(connectionStatusPanel.serverAddress)
                    connectionStatusPanel.prekeyGenerationActive = connections.isPrekeyGenerationActive(connectionStatusPanel.serverAddress)
                    connectionStatusPanel.prekeyGenerationText = connections.prekeyGenerationStatusText(connectionStatusPanel.serverAddress)
                }

                property int connectionStatusVersion: 0
                Connections { // !
                    target: Settings
                    function onSettingChanged(settingName, value) {
                        if (settingName === "serverAddress") {
                            connectionStatusPanel.serverAddress = value
                            connectionStatusPanel.serverAuthed = connections.isConnected(value) && connections.isAuthenticated(value)
                            connectionStatusPanel.serverPingMs = -1
                            connectionStatusPanel.prekeyGenerationActive = connections.isPrekeyGenerationActive(value)
                            connectionStatusPanel.prekeyGenerationText = connections.prekeyGenerationStatusText(value)
                            connectionStatusPanel.connectionStatusVersion += 1
                        }
                    }
                }
                Connections { // !
                    target: connections
                    function onAuthChanged(serverId, success) {
                        if (serverId === connectionStatusPanel.serverAddress) {
                            connectionStatusPanel.serverAuthed = success
                            connectionStatusPanel.prekeyGenerationActive = connections.isPrekeyGenerationActive(serverId)
                            connectionStatusPanel.prekeyGenerationText = connections.prekeyGenerationStatusText(serverId)
                            connectionStatusPanel.connectionStatusVersion += 1
                        }
                    }
                    function onPrekeyGenerationStateChanged(serverId, active, generatedCount, targetCount) {
                        if (serverId === connectionStatusPanel.serverAddress) {
                            connectionStatusPanel.prekeyGenerationActive = active
                            connectionStatusPanel.prekeyGenerationText = active
                                ? qsTr("Generating prekeys")
                                : ""
                            connectionStatusPanel.connectionStatusVersion += 1
                        }
                    }
                    function onPongReceived(serverId, elapsedTime) {
                        if (serverId === connectionStatusPanel.serverAddress) {
                            connectionStatusPanel.serverPingMs = elapsedTime
                            connectionStatusPanel.connectionStatusVersion += 1
                        }
                    }
                }
                RowLayout {
                    anchors.fill: parent
                    spacing: 0

                    Text {
                        Layout.minimumWidth: 0
                        Layout.maximumWidth: parent.width * 0.35
                        elide: Text.ElideRight
                        id: prekeyGenerationStatusText
                        text: connectionStatusPanel.prekeyGenerationText
                        visible: connectionStatusPanel.prekeyGenerationActive && text.length > 0
                        color: theme.lowAccent
                        font.pixelSize: 10
                        font.family: geologicaFont.name
                        font.weight: Font.Light
                        horizontalAlignment: Text.AlignRight
                        Layout.alignment: Qt.AlignVCenter
                        Layout.rightMargin: 8
                        property int _forceUpdate: connectionStatusPanel.connectionStatusVersion
                    }
                    Text { // serverStatusText
                        id: serverStatusText
                        text: connectionStatusPanel.serverAddress
                        color: connectionStatusPanel.serverAuthed ? theme.accent : theme.lowAccent
                        font.pixelSize: 10
                        font.family: geologicaFont.name
                        font.weight: Font.Medium
                        horizontalAlignment: Text.AlignRight
                        elide: Text.ElideRight
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                        Layout.alignment: Qt.AlignVCenter
                        Layout.rightMargin: 5
                        property int _forceUpdate: connectionStatusPanel.connectionStatusVersion
                    }
                    Text { // serverStatus
                        id: serverStatus
                        Layout.minimumWidth: 0
                        elide: Text.ElideRight
                        text: qsTr("Connecting...")
                        color: theme.accent
                        font.pixelSize: 10
                        font.family: geologicaFont.name
                        font.weight: Font.Medium
                        horizontalAlignment: Text.AlignLeft
                        Layout.alignment: Qt.AlignVCenter
                        Layout.rightMargin: 5
                    }
                    Text { // serverPingText
                        id: serverPingText
                        text: connectionStatusPanel.serverPingMs >= 0 ? (connectionStatusPanel.serverPingMs + " ms") : "0 ms"
                        visible: connectionStatusPanel.serverPingMs >= 0
                        color: (connectionStatusPanel.serverPingMs >= 0 && connectionStatusPanel.serverPingMs < 500) ? theme.accent : theme.redAccent
                        font.pixelSize: 10
                        font.family: geologicaFont.name
                        font.weight: Font.Light
                        horizontalAlignment: Text.AlignRight
                        Layout.alignment: Qt.AlignVCenter
                        Layout.leftMargin: 5
                        Layout.rightMargin: 5
                        property int _forceUpdate: connectionStatusPanel.connectionStatusVersion
                    }
                    Rectangle { // serverStatusIndicator
                        id: serverStatusIndicator
                        color: connectionStatusPanel.serverAuthed ? "transparent" : theme.lowAccent
                        gradient: connectionStatusPanel.serverAuthed ? statusIndicatorGradient : null
                        radius: height / 2
                        antialiasing: true
                        layer.enabled: true
                        layer.smooth: true
                        Layout.preferredWidth: 10
                        Layout.preferredHeight: 10
                        Layout.leftMargin: 0
                        Layout.rightMargin: 12
                        Layout.alignment: Qt.AlignVCenter

                        Gradient {
                            id: statusIndicatorGradient
                            orientation: Gradient.Horizontal
                            GradientStop { position: 0.0; color: "#00c4dc" }
                            GradientStop { position: 1.0; color: "#00ef96" }
                        }
                    }
                }
                Connections { // ! issue: there can be multiple servers; revisit this
                    target: MainSignals
                    function onSyncStarted(serverId) {
                        if (serverId === connectionStatusPanel.serverAddress) {
                            console.log("Sync started signal received in QML.");
                            serverStatus.text = qsTr("Synchronizing...")
                        }
                    }
                    function onSyncEnded(serverId) {
                        if (serverId === connectionStatusPanel.serverAddress) {
                            console.log("Sync ended signal received in QML.");
                            serverStatus.text = qsTr("Connected")
                        }
                    }
                }
            }
            RowLayout { // window control buttons
                visible: Platform.showWindowControls
                Layout.alignment: Qt.AlignRight
                Layout.fillHeight: true
                Layout.margins: 0
                Layout.bottomMargin: 0
                Layout.topMargin: 0
                Layout.rightMargin: 0
                Layout.leftMargin: 0
                spacing: 0
                component WindowControl: PanelButton {
                    Layout.minimumWidth: mainWindow.width < 800 ? 40 : 60
                    Layout.preferredWidth: Layout.minimumWidth
                    Layout.maximumWidth: Layout.minimumWidth
                }
                WindowControl {
                    Layout.alignment: Qt.AlignRight
                    icon.source: "resources/minimize.svg"
                    icon.width: 4
                    icon.height: 1
                    icon.color: theme.accent
                    onClicked: {
                        mainWindow.showMinimized()
                    }
                }
                WindowControl { // maximize/restore button
                    Layout.alignment: Qt.AlignRight
                    enabled: stack.currentItem && stack.currentItem.objectName !== "welcomePage" && stack.currentItem.objectName !== "regPage" && stack.currentItem.objectName !== "warnPage" && stack.currentItem.objectName !== "createPage" && stack.currentItem.objectName !== "profileSetupPage"
                    icon.source: mainWindow.isWindowMaximized ? "resources/restore.svg" : "resources/maximize.svg"
                    icon.color: enabled ? theme.accent : theme.lowAccent
                    onClicked: {
                        mainWindow.toggleMaximize()
                    }
                }
                WindowControl { // close button
                    id: closeButton
                    Layout.alignment: Qt.AlignRight
                    icon.source: "resources/close.svg"
                    icon.color: theme.accent
                    onClicked: {
                        mainWindow.close()
                    }
                    HoverHandler {
                        onHoveredChanged: {
                            closeButton.panelBackground = hovered ? theme.redAccent : "transparent"
                            closeButton.icon.color = hovered ? theme.background : theme.accent
                        }
                    }
                }
            }
        }
    } // top panel
    StackView { // main stack of pages
        id: stack
        // Mobile: sit directly at the window top and drop by the real status-bar
        // inset (0 on non-edge-to-edge Android, where the window is already
        // inset). Desktop: below the custom title bar. This replaces the old
        // fixed ~45px gap that double-inset the content on Android 11.
        anchors.top: Platform.isMobile ? parent.top : topPanel.bottom
        // On edge-to-edge (Android 15+) the status bar is a transparent overlay,
        // so add breathing room below it — otherwise the header hugs the bar.
        // Non-edge-to-edge Android already has a solid status-bar shelf, so it
        // needs no extra gap (and adding one would reintroduce a visible offset).
        anchors.topMargin: Platform.isMobile ? mainWindow.safeTopInset + (AndroidSystemUi.available && AndroidSystemUi.edgeToEdge ? 6 : 0) : 0
        anchors.bottom: parent.bottom
        readonly property bool chatHandlesInsets: mainWindow.wallpaperBehindSystemBars && AndroidSystemUi.animatedKeyboardInsets
        readonly property real inputInset: Math.max(AndroidSystemUi.animatedKeyboardInsets ? AndroidSystemUi.keyboardHeight : 0,
                                                     mainWindow.emojiPanelHeight)
        anchors.bottomMargin: mainWindow.safeBottomInset + (chatHandlesInsets ? 0 : inputInset)
        anchors.left: parent.left
        anchors.right: parent.right
        width: parent.width
        visible: !AppSession.locked
        enabled: visible && !AppSession.busy
        initialItem: AppSession.locked ? null :
                     (!public_key_found) ? welcomePage : mainPage
    }
    Item {
        anchors.top: stack.top
        anchors.bottom: stack.bottom
        anchors.left: stack.left
        anchors.right: stack.right
        visible: Platform.isMobile
        z: 1000

        MouseArea {
            anchors.left: parent.left
            anchors.top: parent.top
            anchors.bottom: parent.bottom
            width: 18
            enabled: mainWindow.canNavigateBack() && !attachmentSheet.item?.visible
            preventStealing: true
            property real startX: 0

            onPressed: function(mouse) {
                startX = mouse.x
            }

            onReleased: function(mouse) {
                if (mouse.x - startX >= 48) {
                    mainWindow.backGestureHandled = true
                    backGestureHandledTimer.restart()
                    mainWindow.navigateBack()
                }
            }
        }

        // Persistent bottom tab bar (mobile). Lives in the root StackView overlay
        // so it stays put across Chats · Settings · Add contact · My QR instead of
        // being covered when those pages get pushed. The active tab tracks the
        // current stack page; taps route through mainWindow.openChatsTab().
        MobileTabBar {
            id: bottomNavBar
            host: mainWindow
            glass: glassPreferences
            backdrop: stack
            family: Platform.isAndroid ? "Roboto" : geologicaFont.name
            tabs: [
                { key: "chats", title: qsTr("Chats") },
                { key: "qr", title: qsTr("My QR") },
                { key: "add", title: qsTr("Add contact"), shortTitle: qsTranslate("DesktopAttachments", "Add") },
                { key: "settings", title: qsTr("Settings") }
            ]
            onChosen: key => mainWindow.openChatsTab(key)
            activeKey: {
                var it = stack.currentItem
                if (!it)
                    return ""
                switch (it.objectName) {
                case "settingsPage": return "settings"
                case "addContactPage": return "add"
                case "qrCodePage": return "qr"
                case "mainPage": return it.atChatsList ? "chats" : ""
                }
                return ""
            }
            visible: activeKey !== ""
            // The parent (the overlay Item) shrinks along with stack's bottom
            // margin when the IME opens, which would otherwise drag this
            // pill up above the keyboard. Cancel out that keyboard-only
            // portion so the pill stays pinned in place (covered by the
            // keyboard) instead of floating over it.
            anchors.bottomMargin: bottomGap - (stack.anchors.bottomMargin - mainWindow.safeBottomInset)
        }

    }
    Component { // troubleshooting page — live connection-health chain + copyable log
        id: troubleshootingPage
        Page {
            id: tsPage
            objectName: "troubleshootingPage"
            Rectangle {
                id: tsRoot
                anchors.fill: parent
                color: theme.background

                readonly property int rowH: Platform.isMobile ? 60 : 46
                readonly property int dotSize: 16
                readonly property int dotLeft: 8

                property string serverAddr: mainWindow.sanitizeServerAddress(Settings.getTextSetting("serverAddress", ""))
                property bool showLog: false
                // Bumped by the connection signals so appState re-evaluates.
                property int connVersion: 0
                // WS heartbeat: outcome + round-trip of the last ping. The transport
                // pings every ~10s of silence and drops the link if no pong in 20s,
                // so a live "Connected" node == the previous ping passed.
                property int pingState: 0
                property real lastPongMs: -1

                // 0 Idle · 1 InProgress · 2 Ok · 3 Failed (mirrors DiagnosticsManager::StepState)
                function stepColor(state) {
                    return state === 2 ? theme.accent
                         : state === 1 ? theme.yellowAccent
                         : state === 3 ? theme.redAccent
                         : theme.halfAccent
                }

                // Coarse lifecycle from the backend, single source of truth:
                // 0 not connected · 2 authenticating · 3 synchronizing · 4 ready.
                property int phase: {
                    connVersion // establish the dependency
                    if (serverAddr.length === 0)
                        return 0
                    return connections.connectionPhase(serverAddr)
                }
                // "Server application" (authentication handshake) step state.
                property int appState: {
                    if (serverAddr.length === 0)
                        return 3
                    if (phase >= 3) return 2   // authenticated (and beyond)
                    if (phase === 2) return 1  // authenticating…
                    return 3                   // not connected
                }
                // "Synchronization" (offline backlog drain) step state.
                property int syncState: {
                    if (serverAddr.length === 0)
                        return 0
                    if (phase >= 4) return 2   // up to date
                    if (phase === 3) return 1  // synchronizing…
                    return 0                   // not reached yet
                }

                function dnsSub() {
                    switch (diagnostics.dnsState) {
                    case 1: return qsTr("Resolving…")
                    case 2: return diagnostics.resolvedIp
                    case 3: return qsTr("Could not resolve host")
                    default: return "—"
                    }
                }
                function portSub() {
                    switch (diagnostics.portState) {
                    case 1: return qsTr("Connecting…")
                    case 2: return "TCP · " + qsTr("Port %1 open · %2 ms").arg(diagnostics.port).arg(diagnostics.portLatencyMs)
                    case 3: return "TCP · " + qsTr("Port %1 unreachable").arg(diagnostics.port)
                    default: return "—"
                    }
                }
                function appSub() {
                    switch (appState) {
                    case 1: return qsTr("Authenticating…")
                    case 2: return qsTr("Authenticated")
                    default: return serverAddr.length === 0 ? qsTr("No server configured") : qsTr("Not connected")
                    }
                }
                function syncSub() {
                    switch (syncState) {
                    case 1: return qsTr("Synchronizing...")
                    case 2: return qsTr("Up to date")
                    default: return "—"
                    }
                }
                function pingSub() {
                    connVersion // establish the dependency
                    if (serverAddr.length === 0)
                        return qsTr("No server configured")
                    if (pingState === 2)
                        return lastPongMs >= 0 ? qsTr("Alive · last pong %1 ms").arg(Math.round(lastPongMs)) : qsTr("Alive")
                    if (pingState === 3)
                        return qsTr("No pong — link down")
                    return qsTr("Waiting for heartbeat…")
                }

                property var steps: [
                    { title: qsTr("Your device"),        sub: qsTr("Active"), state: 2 },
                    { title: qsTr("DNS resolve"),        sub: dnsSub(),       state: diagnostics.dnsState },
                    { title: qsTr("Server connection"),  sub: portSub(),      state: diagnostics.portState },
                    { title: qsTr("Server application"), sub: appSub(),       state: appState },
                    { title: qsTr("Synchronization"),    sub: syncSub(),      state: syncState },
                    { title: qsTr("Connected"),          sub: pingSub(),      state: pingState }
                ]

                Connections {
                    target: connections
                    // A pong means the last heartbeat round-tripped: the link is alive.
                    function onPongReceived(serverId, elapsedTime) {
                        if (serverId === tsRoot.serverAddr) {
                            tsRoot.lastPongMs = elapsedTime
                            tsRoot.pingState = 2
                        }
                    }
                    function onAuthChanged(serverId, success) {
                        if (serverId === tsRoot.serverAddr) tsRoot.connVersion++
                    }
                    function onAuthenticated(serverId) {
                        if (serverId === tsRoot.serverAddr) tsRoot.connVersion++
                    }
                    function onOfflineSyncStarted(serverId) {
                        if (serverId === tsRoot.serverAddr) tsRoot.connVersion++
                    }
                    function onOfflineSyncEnded(serverId) {
                        if (serverId === tsRoot.serverAddr) tsRoot.connVersion++
                    }
                    function onConnectionStatusChanged(serverId, status) {
                        if (serverId === tsRoot.serverAddr) {
                            // A dropped link means the last ping failed (timed out).
                            const wasConnected = tsRoot.pingState === 2
                            tsRoot.pingState = connections.isConnected(serverId) ? 2 : 3
                            tsRoot.connVersion++
                            if (wasConnected && tsRoot.pingState === 3 && probeTimer.running)
                                diagnostics.runChecks(tsRoot.serverAddr)
                        }
                    }
                }

                Timer {
                    id: probeTimer
                    interval: 10000
                    repeat: true
                    triggeredOnStart: true
                    running: tsPage.StackView.status === StackView.Active
                             && mainWindow.visible && mainWindow.visibility !== Window.Minimized
                             && (!Platform.isMobile || Qt.application.state === Qt.ApplicationActive)
                    onTriggered: {
                        if (!diagnostics.running)
                            diagnostics.runChecks(tsRoot.serverAddr)
                    }
                    onRunningChanged: {
                        if (!running)
                            diagnostics.cancel()
                    }
                }

                Component.onCompleted: {
                    tsRoot.pingState = tsRoot.serverAddr.length === 0
                        ? 0
                        : (connections.isConnected(tsRoot.serverAddr) ? 2 : 3)
                    // Desktop shows the log permanently in its own right-hand pane.
                    if (!Platform.isMobile) {
                        tsRoot.showLog = true
                        logArea.text = diagnostics.logText()
                    }
                }

                BackButton {
                    id: tsBack
                    x: 16
                    y: 6
                    height: 44
                }

                Flickable {
                    id: tsViewport
                    anchors.fill: parent
                    anchors.topMargin: 56
                    anchors.bottomMargin: mainWindow.safeBottomInset
                    contentWidth: width
                    contentHeight: Math.max(height, sheet.height + 40)
                    flickableDirection: Flickable.VerticalFlick
                    boundsBehavior: Flickable.StopAtBounds
                    clip: true
                    ScrollBar.vertical: ScrollBar {}

                    ColumnLayout {
                        id: sheet
                        width: Math.min(tsViewport.width - (Platform.isMobile ? 48 : 64), 1000)
                        anchors.horizontalCenter: parent.horizontalCenter
                        y: (tsViewport.contentHeight - height) / 2
                        spacing: 6
                        Text {
                            Layout.fillWidth: true
                            text: qsTr("Connection troubleshooting")
                            color: theme.accent
                            font.pixelSize: Platform.isMobile ? 27 : 34
                            font.family: geologicaFont.name
                            font.weight: Font.DemiBold
                            wrapMode: Text.Wrap
                        }
                        Text {
                            Layout.fillWidth: true
                            text: tsRoot.serverAddr || qsTr("No server configured")
                            color: theme.accent
                            font.pixelSize: 15
                            font.family: geologicaFont.name
                            elide: Text.ElideRight
                        }
                        GridLayout {
                            Layout.fillWidth: true
                            Layout.topMargin: 18
                            columns: Platform.isMobile ? 1 : 2
                            columnSpacing: 32
                            rowSpacing: 16

                            ColumnLayout {
                                Layout.fillWidth: true
                                Layout.preferredWidth: Platform.isMobile ? sheet.width : sheet.width * 0.38
                                Layout.alignment: Qt.AlignTop
                                spacing: 16
                                Item {
                                    id: chain
                                    Layout.fillWidth: true
                                    implicitHeight: tsRoot.rowH * tsRoot.steps.length
                                    Column {
                                        anchors.fill: parent
                                        Repeater {
                                            model: tsRoot.steps
                                            delegate: Item {
                                                width: chain.width
                                                height: tsRoot.rowH

                                                Rectangle { // connector down to the next node
                                                    visible: index < tsRoot.steps.length - 1
                                                    width: 2
                                                    height: tsRoot.rowH
                                                    color: theme.lowAccent
                                                    x: tsRoot.dotLeft + tsRoot.dotSize / 2 - 1
                                                    y: tsRoot.rowH / 2
                                                    z: -1
                                                }
                                                Rectangle {
                                                    id: nodeDot
                                                    width: tsRoot.dotSize
                                                    height: tsRoot.dotSize
                                                    radius: width / 2
                                                    antialiasing: true
                                                    // An Ok node gets the same cyan→green gradient as the
                                                    // home-server connection dot in the bottom bar; other
                                                    // states stay a flat status colour.
                                                    color: modelData.state === 2 ? "transparent" : tsRoot.stepColor(modelData.state)
                                                    gradient: modelData.state === 2 ? nodeOkGradient : null
                                                    anchors.left: parent.left
                                                    anchors.leftMargin: tsRoot.dotLeft
                                                    anchors.verticalCenter: parent.verticalCenter
                                                    Gradient {
                                                        id: nodeOkGradient
                                                        orientation: Gradient.Horizontal
                                                        GradientStop { position: 0.0; color: "#00c4dc" }
                                                        GradientStop { position: 1.0; color: "#00ef96" }
                                                    }
                                                }
                                                Column {
                                                    anchors.left: nodeDot.right
                                                    anchors.leftMargin: 16
                                                    anchors.right: parent.right
                                                    anchors.verticalCenter: parent.verticalCenter
                                                    spacing: 2
                                                    Text {
                                                        text: modelData.title
                                                        color: theme.accent
                                                        font.pixelSize: 15
                                                        font.family: geologicaFont.name
                                                        font.weight: Font.Medium
                                                    }
                                                    Text {
                                                        width: parent.width
                                                        text: modelData.sub
                                                        color: tsRoot.stepColor(modelData.state)
                                                        font.pixelSize: 12
                                                        font.family: geologicaFont.name
                                                        elide: Text.ElideRight
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }
                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 8
                                    EntryButton {
                                        Layout.preferredWidth: 120
                                        text: diagnostics.running ? qsTr("Checking…") : qsTr("Recheck")
                                        enabled: !diagnostics.running
                                        onClicked: diagnostics.runChecks(tsRoot.serverAddr)
                                    }
                                    SettingsEntryButton {
                                        visible: Platform.isMobile
                                        Layout.fillWidth: true
                                        Layout.preferredWidth: 120
                                        secondary: true
                                        text: tsRoot.showLog ? qsTr("Hide details") : qsTr("Details")
                                        onClicked: {
                                            tsRoot.showLog = !tsRoot.showLog
                                            if (tsRoot.showLog)
                                                logArea.text = diagnostics.logText()
                                        }
                                    }
                                }
                            }
                            ContinuousRectangle {
                                id: logPanel
                                visible: tsRoot.showLog
                                Layout.fillWidth: true
                                Layout.preferredWidth: Platform.isMobile ? sheet.width : sheet.width * 0.62
                                Layout.preferredHeight: Platform.isMobile ? 300 : Math.max(344, chain.height + 60)
                                Layout.alignment: Qt.AlignTop
                                color: Qt.alpha(theme.text, 0.035)
                                radius: 8
                                Timer {
                                    interval: 1000
                                    repeat: true
                                    running: tsRoot.showLog
                                    onTriggered: {
                                        const latest = diagnostics.logText()
                                        if (logArea.text !== latest)
                                            logArea.text = latest
                                    }
                                }
                                FieldSelection {
                                    anchors.fill: logScroll
                                    editor: logArea
                                    viewport: logScroll.contentItem
                                }
                                ScrollView {
                                    id: logScroll
                                    anchors.fill: parent
                                    anchors.margins: 12
                                    anchors.bottomMargin: logActions.height + 16
                                    clip: true
                                    contentWidth: availableWidth
                                    TextArea {
                                        id: logArea
                                        ContextMenu.menu: null
                                        readOnly: true
                                        selectByMouse: true
                                        wrapMode: TextEdit.Wrap
                                        color: theme.halfAccent
                                        font.pixelSize: 12
                                        font.family: "monospace"
                                        background: null
                                    }
                                }
                                RowLayout {
                                    id: logActions
                                    anchors.left: parent.left
                                    anchors.right: parent.right
                                    anchors.bottom: parent.bottom
                                    anchors.margins: 8
                                    spacing: 8
                                    DiagnosticsButton {
                                        text: qsTr("Clear log")
                                        onClicked: {
                                            diagnostics.clearLog()
                                            logArea.text = ""
                                        }
                                    }
                                    DiagnosticsButton {
                                        text: copyResetTimer.running ? qsTr("Copied") : qsTr("Copy log")
                                        onClicked: {
                                            clipboardHelper.setText(diagnostics.logText())
                                            copyResetTimer.restart()
                                        }
                                        Timer {
                                            id: copyResetTimer
                                            interval: 1500
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
                component DiagnosticsButton: Button {
                    id: action
                    Layout.fillWidth: true
                    Layout.preferredWidth: 120
                    implicitHeight: Math.max(42, contentItem.implicitHeight + 12)
                    topInset: 0
                    bottomInset: 0
                    opacity: enabled ? 1 : 0.5
                    hoverEnabled: true
                    HoverHandler { cursorShape: Qt.PointingHandCursor }
                    background: ContinuousRectangle {
                        radius: 8
                        color: Qt.alpha(theme.accent, action.down ? 0.10 : action.hovered ? 0.06 : 0.03)
                        border.width: action.visualFocus ? 2 : 0
                        border.color: theme.accent
                    }
                    contentItem: Text {
                        text: action.text
                        color: theme.accent
                        font.family: geologicaFont.name
                        font.pixelSize: 14
                        font.weight: Font.Medium
                        horizontalAlignment: Text.AlignHCenter
                        verticalAlignment: Text.AlignVCenter
                        wrapMode: Text.Wrap
                    }
                }
            }
        }
    }

    Component { // donate page - page with donation details
        id: donatePage
        EntryPage {
            id: donatePageRoot
            objectName: "donatePage"

            readonly property string githubUrl: "https://github.com/cathxrsys/patronus"
            heading: qsTr("Donate")
            detail: qsTr("Our project is free, and we need your help.")

            // данные для открытого в данный момент QR
            property string qrName: ""
            property string qrAddress: ""
            property string qrIcon: ""

            function openQr(name, address, icon) {
                qrName = name
                qrAddress = address
                qrIcon = icon
                copiedLabel.opacity = 0
                qrPopup.open()
            }

            function copyAddress() {
                ClipboardHelper.setText(qrAddress)
                copiedLabel.opacity = 1
                copiedTimer.restart()
            }


            fields: GridLayout {
                Layout.fillWidth: true
                columns: 2
                columnSpacing: 10
                rowSpacing: 10
                DonationButton {
                    text: "GitHub"
                    iconSource: "resources/github.svg"
                    onClicked: Qt.openUrlExternally(donatePageRoot.githubUrl)
                }
                DonationButton {
                    text: "BTC"
                    iconSource: "resources/btc.svg"
                    onClicked: donatePageRoot.openQr("BTC",
                        "bc1qeh4hnvfr6phf2wmvz3c65s5zssz5nzculavqc9",
                        "resources/btc.svg")
                }
                DonationButton {
                    text: "ETH"
                    iconSource: "resources/eth.svg"
                    onClicked: donatePageRoot.openQr("ETH",
                        "0xCd63513ec76AFf7f946D280754976f6094C6047D",
                        "resources/eth.svg")
                }
                DonationButton {
                    text: "TRX"
                    iconSource: "resources/trx.svg"
                    onClicked: donatePageRoot.openQr("TRX",
                        "TTbqkbQ7gPvo9fdhVhGvLq7uv55kRhZ4gA",
                        "resources/trx.svg")
                }
            }

            component DonationButton: Button {
                id: action
                required property url iconSource
                Layout.fillWidth: true
                Layout.preferredWidth: 140
                implicitHeight: 64
                leftPadding: 12
                rightPadding: 12
                topInset: 0
                bottomInset: 0
                hoverEnabled: true
                HoverHandler { cursorShape: Qt.PointingHandCursor }
                background: ContinuousRectangle {
                    radius: 8
                    color: Qt.alpha(theme.accent, action.down ? 0.06 : action.hovered ? 0.035 : 0.015)
                    border.width: action.visualFocus ? 2 : 0
                    border.color: theme.accent
                }
                contentItem: Item {
                    Row {
                        anchors.centerIn: parent
                        spacing: 10
                        ColorImage {
                            anchors.verticalCenter: parent.verticalCenter
                            width: 24
                            height: width
                            source: action.iconSource
                            accentColor: theme.accent
                        }
                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            text: action.text
                            color: theme.text
                            font.family: geologicaFont.name
                            font.pixelSize: 15
                            font.weight: Font.Medium
                        }
                    }
                }
            }

            // ---------- Окно с QR ----------
            Popup {
                id: qrPopup
                modal: true
                focus: true
                anchors.centerIn: Overlay.overlay
                padding: 24
                closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside

                // затемнение фона под попапом
                Overlay.modal: Rectangle {
                    color: Qt.rgba(0, 0, 0, 0.45)   // чем больше последнее число, тем темнее
                }

                // размер QR ограничен и по ширине, и по высоте окна
                readonly property int qrSize: {
                    var maxSize = Platform.isMobile ? 260 : 280
                    var ow = Overlay.overlay ? Overlay.overlay.width : 400
                    var oh = Overlay.overlay ? Overlay.overlay.height : 700
                    var byWidth = ow - 2 * padding - 32   // 32 = запас под более широкую плашку адреса
                    var byHeight = oh - 2 * padding - 190 // место под название, адрес, "Copied" и отступы
                    return Math.max(140, Math.min(maxSize, byWidth, byHeight))
                }

                background: ContinuousRectangle {
                    color: theme.background
                    radius: 20
                }

                contentItem: Column {
                    spacing: 16

                    // карточка с QR (белая подложка нужна для надёжного сканирования)
                    ContinuousRectangle {
                        id: qrCard
                        anchors.horizontalCenter: parent.horizontalCenter
                        width: qrPopup.qrSize
                        height: qrPopup.qrSize
                        radius: 16
                        color: "#FFFFFF"

                        Canvas {
                            id: qrCanvas
                            anchors.fill: parent
                            anchors.margins: 6
                            renderTarget: Canvas.Image
                            antialiasing: true

                            property color moduleColor: "#1A1A1A"
                            property string data: donatePageRoot.qrAddress

                            onDataChanged: requestPaint()
                            onWidthChanged: requestPaint()
                            onPaint: {
                                var ctx = getContext("2d")
                                ctx.reset()
                                if (!data || data.length === 0)
                                    return

                                var qr = QRLib.qrcode(0, "H")
                                qr.addData(data)
                                qr.make()

                                var count = qr.getModuleCount()
                                var margin = 1
                                var cell = width / (count + margin * 2)
                                var logoZone = count * 0.14
                                var mid = count / 2

                                ctx.fillStyle = moduleColor

                                for (var r = 0; r < count; r++) {
                                    for (var c = 0; c < count; c++) {
                                        if (!qr.isDark(r, c))
                                            continue
                                        if (Math.abs(r + 0.5 - mid) < logoZone &&
                                            Math.abs(c + 0.5 - mid) < logoZone)
                                            continue

                                        var x = (c + margin) * cell
                                        var y = (r + margin) * cell
                                        var inFinder =
                                            (r < 7 && c < 7) ||
                                            (r < 7 && c >= count - 7) ||
                                            (r >= count - 7 && c < 7)

                                        ctx.beginPath()
                                        if (inFinder) {
                                            var rad = cell * 0.3
                                            ctx.moveTo(x + rad, y)
                                            ctx.arcTo(x + cell, y, x + cell, y + cell, rad)
                                            ctx.arcTo(x + cell, y + cell, x, y + cell, rad)
                                            ctx.arcTo(x, y + cell, x, y, rad)
                                            ctx.arcTo(x, y, x + cell, y, rad)
                                            ctx.closePath()
                                        } else {
                                            ctx.arc(x + cell / 2, y + cell / 2, cell * 0.46, 0, Math.PI * 2)
                                        }
                                        ctx.fill()
                                    }
                                }
                            }
                        }

                        // логотип по центру QR
                        ContinuousRectangle {
                            anchors.centerIn: parent
                            width: parent.width * 0.22
                            height: width
                            radius: width * 0.28
                            color: "#FFFFFF"

                            ColorImage {
                                anchors.centerIn: parent
                                width: parent.width * 0.68
                                height: width
                                source: donatePageRoot.qrIcon
                                accentColor: theme.background
                            }
                        }
                    }

                    // название монеты
                    Text {
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: donatePageRoot.qrName
                        color: theme.accent
                        font.pixelSize: Platform.isMobile ? 16 : 20
                        font.family: geologicaFont.name
                        font.weight: Font.Bold
                    }

                    // адрес: по нажатию копируется
                    ContinuousRectangle {
                        anchors.horizontalCenter: parent.horizontalCenter
                        width: qrPopup.qrSize + 32
                        height: addressText.implicitHeight + 20
                        radius: 10
                        color: Qt.rgba(theme.accent.r, theme.accent.g, theme.accent.b, 0.1)

                        Text {
                            id: addressText
                            anchors.centerIn: parent
                            width: parent.width - 20
                            text: donatePageRoot.qrAddress
                            color: theme.accent
                            font.pixelSize: Platform.isMobile ? 11 : 13
                            font.family: geologicaFont.name
                            horizontalAlignment: Text.AlignHCenter
                            wrapMode: Text.NoWrap
                            fontSizeMode: Text.HorizontalFit
                            minimumPixelSize: 8
                        }
                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: donatePageRoot.copyAddress()
                        }
                    }

                    // место под "Copied" занято всегда: меняется только прозрачность
                    Text {
                        id: copiedLabel
                        anchors.horizontalCenter: parent.horizontalCenter
                        opacity: 0
                        text: qsTr("Copied to clipboard")
                        color: theme.accent
                        font.pixelSize: 12
                        font.family: geologicaFont.name
                        Behavior on opacity { NumberAnimation { duration: 150 } }
                    }
                    Timer {
                        id: copiedTimer
                        interval: 1500
                        onTriggered: copiedLabel.opacity = 0
                    }
                }
            }
        }
    }
    Component {
        id: aboutPage
        EntryPage {
            objectName: "aboutPage"
            heading: qsTr("Patronus")
            detail: qsTr("Patronus is a messenger for end-to-end encrypted conversations. You can connect to your own server and add contacts by scanning their QR codes.")
            fields: Text {
                Layout.fillWidth: true
                text: qsTr("Current version: %1").arg(UpdateManager.currentVersion)
                color: theme.halfAccent
                font.family: geologicaFont.name
                font.pixelSize: 14
            }
        }
    }
    Component { // updatesPage - page with update information and controls
        id: updatesPage
        EntryPage {
            id: updatesView
            objectName: "updatesPage"
            fitFormToViewport: Platform.isDesktop
            heading: qsTr("Updates")
            Component.onCompleted: {
                if (!UpdateManager.downloadReady && !UpdateManager.downloadInProgress)
                    UpdateManager.refresh()
            }

            component UpdateText: Text {
                Layout.fillWidth: true
                Layout.minimumHeight: implicitHeight
                color: theme.halfAccent
                font.pixelSize: 15
                font.family: geologicaFont.name
                wrapMode: Text.Wrap
                textFormat: Text.PlainText
            }

            component VersionBadge: ContinuousRectangle {
                id: badge
                required property string label
                property bool highlighted: false
                width: Math.min(parent.width, badgeText.implicitWidth + 20)
                height: badgeText.height + 10
                radius: 8
                color: Qt.alpha(theme.accent, highlighted ? 0.085 : 0.035)
                PanelBorder { edgeColor: mainWindow.messageBubbleRim }

                Text {
                    id: badgeText
                    anchors.centerIn: parent
                    width: parent.width - 20
                    text: badge.label
                    font.family: geologicaFont.name
                    font.pixelSize: 12
                    font.weight: Font.Medium
                    color: badge.highlighted ? theme.accent : theme.halfAccent
                    wrapMode: Text.Wrap
                    textFormat: Text.PlainText
                }
            }

            fields: [
                Flow {
                    Layout.fillWidth: true
                    Layout.minimumHeight: implicitHeight
                    Layout.preferredHeight: implicitHeight
                    spacing: 6
                    VersionBadge { label: qsTr("Current version: %1").arg(UpdateManager.currentVersion) }
                    VersionBadge { label: qsTr("Current protocol version: %1").arg(UpdateManager.currentProtocolVersion) }
                    VersionBadge {
                        visible: UpdateManager.updateAvailable
                        highlighted: true
                        label: qsTr("Latest version: %1").arg(UpdateManager.latestVersion)
                    }
                    VersionBadge {
                        visible: UpdateManager.protocolMismatch
                        highlighted: true
                        label: qsTr("Latest protocol version: %1").arg(UpdateManager.latestProtocolVersion)
                    }
                },
                UpdateText {
                    text: UpdateManager.statusText
                    color: theme.accent
                    font.weight: Font.Medium
                },
                UpdateText {
                    font.pixelSize: 13
                    text: UpdateManager.repositoryConfigured
                          ? qsTr("Repository: %1").arg(UpdateManager.repository)
                          : qsTr("Set the GitHub repository in Settings to enable update checks. Use owner/repository format.")
                },
                ContinuousRectangle {
                    visible: UpdateManager.protocolMismatch
                    Layout.fillWidth: true
                    Layout.minimumHeight: implicitHeight
                    implicitHeight: protocolWarningText.implicitHeight + 24
                    radius: 8
                    color: Qt.alpha(theme.yellowAccent, 0.06)
                    UpdateText {
                        id: protocolWarningText
                        anchors.fill: parent
                        anchors.margins: 12
                        text: qsTr("Protocol versions differ. After installing the new version, you may lose connectivity to servers that still use a different protocol version.")
                        color: theme.yellowAccent
                    }
                },
                ContinuousRectangle {
                    id: notesBubble
                    visible: UpdateManager.releaseNotes.length > 0
                    Layout.fillWidth: true
                    readonly property real paddingHeight: notesHeader.height + 36
                    readonly property real bodyLimit: updatesView.fitFormToViewport ? 112
                        : 0.8 * Math.max(88, Math.min(mainWindow.height * 0.28, 220))
                    implicitHeight: paddingHeight + Math.min(notesBody.implicitHeight, bodyLimit)
                    Layout.fillHeight: updatesView.fitFormToViewport
                    Layout.minimumHeight: paddingHeight + Math.min(notesBody.implicitHeight, 36)
                    radius: 14
                    color: Qt.alpha(theme.accent, 0.035)
                    PanelBorder { edgeColor: mainWindow.messageBubbleRim }

                    UpdateText {
                        id: notesHeader
                        x: 14
                        y: 12
                        width: parent.width - 28
                        text: qsTr("Release Notes")
                        font.pixelSize: 13
                        font.weight: Font.DemiBold
                        color: theme.accent
                    }
                    ScrollView {
                        id: notesView
                        anchors.top: notesHeader.bottom
                        anchors.topMargin: 8
                        x: 14
                        width: parent.width - 28
                        height: Math.max(0, notesBubble.height - notesBubble.paddingHeight)
                        contentWidth: availableWidth
                        contentHeight: notesBody.implicitHeight
                        clip: true
                        ScrollBar.horizontal.policy: ScrollBar.AlwaysOff
                        UpdateText {
                            id: notesBody
                            width: notesView.availableWidth - 10
                            text: UpdateManager.releaseNotes
                            lineHeight: 1.15
                            color: theme.accent
                        }
                    }
                },
                ProgressBar {
                    Layout.minimumHeight: implicitHeight
                    Material.accent: theme.accent
                    visible: UpdateManager.downloadInProgress || UpdateManager.downloadReady
                    Layout.fillWidth: true
                    from: 0
                    to: 1
                    value: UpdateManager.downloadReady ? 1 : UpdateManager.downloadProgress
                    indeterminate: UpdateManager.downloadInProgress && UpdateManager.downloadBytesTotal <= 0
                },
                UpdateText {
                    visible: UpdateManager.downloadInProgress || UpdateManager.downloadReady
                    text: UpdateManager.downloadReady
                          ? qsTr("Downloaded file: %1").arg(UpdateManager.downloadedFileName)
                          : qsTr("Downloaded %1 of %2")
                              .arg(mainWindow.formatFileSize(UpdateManager.downloadBytesReceived))
                              .arg(UpdateManager.downloadBytesTotal > 0
                                  ? mainWindow.formatFileSize(UpdateManager.downloadBytesTotal)
                                  : qsTr("unknown"))
                },
                GridLayout {
                    Layout.fillWidth: true
                    Layout.minimumHeight: implicitHeight
                    columns: updatesView.fitFormToViewport && (downloadButton.visible || installButton.visible) ? 2 : 1
                    rowSpacing: 14
                    columnSpacing: 8
                    EntryButton {
                        Layout.minimumHeight: implicitHeight
                        id: downloadButton
                        visible: UpdateManager.updateAvailable && !UpdateManager.downloadReady
                        enabled: !UpdateManager.downloadInProgress && UpdateManager.repositoryConfigured
                        text: UpdateManager.downloadInProgress ? qsTr("Downloading update") : qsTr("Download update")
                        onClicked: UpdateManager.downloadUpdate()
                    }
                    EntryButton {
                        Layout.minimumHeight: implicitHeight
                        id: installButton
                        visible: UpdateManager.downloadReady
                        text: qsTr("Install update")
                        onClicked: UpdateManager.installUpdate()
                    }
                    EntryButton {
                        Layout.minimumHeight: implicitHeight
                        secondary: UpdateManager.updateAvailable || UpdateManager.downloadReady
                        text: UpdateManager.checking ? qsTr("Checking...") : qsTr("Check for updates")
                        enabled: !UpdateManager.checking && !UpdateManager.downloadInProgress
                        onClicked: UpdateManager.refresh()
                    }
                }
            ]
        }
    }

    // Rectangle.clip clips to a rectangle, even when radius is set. Mask the
    // whole tile so cropped video frames and overlays share the same corners.
    component ChatMediaTile: Rectangle {
        id: tile
        property bool circular: false
        clip: true
        layer.enabled: true
        layer.effect: circular ? circleEffect : cornerEffect
        Component {
            id: circleEffect
            ShaderEffect {
                property variant source
                fragmentShader: "qrc:/shaders/videoCircle.frag.qsb"
            }
        }
        Component {
            id: cornerEffect
            MultiEffect {
                maskEnabled: true
                maskSource: corners
                maskThresholdMin: 0.5
                maskSpreadAtMin: 1.0
            }
        }
        ContinuousRectangle {
            id: corners
            anchors.fill: parent
            radius: tile.radius
            antialiasing: true
            visible: false
            layer.enabled: !tile.circular
        }
    }

    component ChatPreviewPlayer: MediaPlayer {
        property url inputUrl
        onInputUrlChanged: fileTransferManager.loadVideo(this, inputUrl)
        required property bool livePreview
        required property bool keyboardInMotion
        property bool staticFrameReady: false
        property bool initialized: false
        loops: MediaPlayer.Infinite

        function syncPlayback() {
            if (!initialized)
                return
            if (keyboardInMotion || (!livePreview && staticFrameReady)) {
                if (playbackState === MediaPlayer.PlayingState)
                    pause()
            } else if (playbackState !== MediaPlayer.PlayingState) {
                play()
            }
        }

        Component.onCompleted: {
            initialized = true
            syncPlayback()
        }
        Component.onDestruction: stop()
        onKeyboardInMotionChanged: syncPlayback()
        onLivePreviewChanged: {
            staticFrameReady = false
            if (!livePreview)
                position = 0
            syncPlayback()
        }
        onMediaStatusChanged: {
            if (mediaStatus === MediaPlayer.LoadedMedia || mediaStatus === MediaPlayer.BufferedMedia)
                syncPlayback()
        }
        onPositionChanged: function(position) {
            if (!livePreview && !staticFrameReady && playbackState === MediaPlayer.PlayingState && position >= 1) {
                staticFrameReady = true
                pause()
            }
        }
    }

    component ContactInviteQr: QrImageItem {
        id: inviteQr
        required property bool active
        foreground: theme.accent
        background: "transparent"
        function refresh() {
            text = active ? Account.contactShareString() : ""
        }
        Component.onCompleted: refresh()
        onActiveChanged: refresh()
        Connections {
            target: Account
            function onInviteChanged() { inviteQr.refresh() }
        }
        Connections {
            target: Settings
            function onSettingChanged(name, value) {
                if (name === "serverAddress") inviteQr.refresh()
            }
        }
    }

    component ContactCodeField: ColumnLayout {
        id: contactCode
        required property string payload
        property bool compact: false
        readonly property real horizontalPadding: codeSurface.textInset
        spacing: 8

        Timer {
            id: copiedTimer
            interval: contactCode.compact ? 2000 : 2500
        }
        Text {
            visible: !contactCode.compact
            Layout.topMargin: 12
            text: qsTr("Contact code")
            color: theme.accent
            font.family: geologicaFont.name
            font.pixelSize: 13
            font.weight: Font.Medium
        }
        GlassFieldSurface {
            id: codeSurface
            Layout.fillWidth: true
            Layout.preferredHeight: qrPayloadText.implicitHeight + (contactCode.compact ? 12 : 24)
            baseColor: theme.background
            edgeColor: mainWindow.chatPanelBorderColor
            Text {
                id: qrPayloadText
                anchors.fill: parent
                anchors.leftMargin: parent.textInset
                anchors.rightMargin: parent.textInset
                text: contactCode.compact && copiedTimer.running ? qsTr("Copied") : contactCode.payload
                horizontalAlignment: contactCode.compact && copiedTimer.running ? Text.AlignHCenter : Text.AlignLeft
                textFormat: Text.PlainText
                verticalAlignment: Text.AlignVCenter
                wrapMode: contactCode.compact ? Text.NoWrap : Text.WrapAnywhere
                elide: contactCode.compact ? Text.ElideRight : Text.ElideNone
                color: theme.accent
                font.pixelSize: 12
                font.family: "Roboto"
            }
            MouseArea {
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                onClicked: {
                    ClipboardHelper.setText(contactCode.payload)
                    copiedTimer.restart()
                }
            }
        }
        Text {
            visible: !contactCode.compact
            Layout.fillWidth: true
            text: copiedTimer.running ? qsTr("Contact code copied")
                                     : Platform.isMobile ? qsTr("tap the code to copy it")
                                    : qsTr("click the code to copy it")
            color: theme.halfAccent
            font.pixelSize: 12
            font.family: geologicaFont.name
            wrapMode: Text.Wrap
        }
    }

    component ChatPaneDivider: Rectangle {
        width: 1
        height: parent.height
        color: Qt.alpha(theme.text, 0.04)
    }

    component ChatRowBackground: ContinuousRectangle {
        property bool pressed: false
        property bool dragging: false
        radius: 6
        color: dragging ? mainWindow.chatPanelSurface
             : pressed ? Qt.alpha(theme.accent, 0.10) : theme.aroundZeroAccent
        opacity: dragging || pressed ? 1 : 0.75
        PanelBorder {
            edgeColor: mainWindow.messageBubbleRim
        }
    }

    component ContactInfoButton: RightBarButton {
        id: action
        Layout.fillWidth: true
        Layout.alignment: Qt.AlignTop
        Layout.leftMargin: 3
        Layout.rightMargin: 3
        Layout.topMargin: 6
        font.family: geologicaFont.name
        font.weight: Font.Normal
        buttonColor: theme.accent
        hoverForeground: buttonColor
        background: ChatRowBackground {
            visible: action.hovered || action.pressed || action.visualFocus
        }
    }

    component SettingsAction: RightBarButton {
        cornerRadius: 12
        leftPadding: 14
        rightPadding: 14
        Layout.minimumHeight: 42
        Layout.preferredHeight: 42
        Layout.maximumHeight: 42
        hoverForeground: buttonColor
        hoverBackground: Qt.tint(backgroundColor, Qt.rgba(buttonColor.r, buttonColor.g, buttonColor.b, 0.075))
    }

    component SettingsEntryButton: EntryButton {
        Layout.fillWidth: false
        Layout.minimumWidth: 96
        Layout.preferredHeight: 44
        font.pixelSize: 14
    }

    component IconActionButton: SettingsEntryButton {
        id: iconAction
        height: 44
        contentItem: Item {
            implicitWidth: actionRow.implicitWidth
            implicitHeight: actionRow.implicitHeight
            RowLayout {
                id: actionRow
                anchors.centerIn: parent
                spacing: 8
                ColorImage {
                    Layout.preferredWidth: 16
                    Layout.preferredHeight: 16
                    source: iconAction.icon.source
                    accentColor: iconAction.secondary ? theme.accent : theme.background
                }
                Text {
                    text: iconAction.text
                    font: iconAction.font
                    color: iconAction.secondary ? theme.accent : theme.background
                }
            }
        }
    }

    component LockMenu: BubbleMenu {
        host: mainWindow
        compact: Platform.isDesktop
        transformOrigin: Item.TopRight
        x: parent.width - width
        y: parent.height
        BubbleMenu.Entry {
            text: qsTr("Lock interface")
            iconSource: "resources/lock.svg"
            onTriggered: AppSession.lockWithMode(true)
        }
        BubbleMenu.Entry {
            text: qsTr("Full lock")
            iconSource: "resources/secure.svg"
            onTriggered: AppSession.lockWithMode(false)
        }
    }

    component DangerAction: SettingsAction {
        id: danger
        Layout.fillWidth: true
        Layout.fillHeight: true
        Layout.minimumWidth: 0
        Layout.preferredWidth: 1
        Layout.minimumHeight: Math.max(44, dangerLabel.implicitHeight + 20)
        Layout.preferredHeight: Layout.minimumHeight
        Layout.maximumHeight: Infinity
        verticalPadding: 0
        leftPadding: 10
        rightPadding: 10
        buttonColor: theme.redAccent
        backgroundColor: Qt.rgba(buttonColor.r, buttonColor.g, buttonColor.b, 0.045)
        font.pixelSize: Platform.isMobile ? 12 : 14
        font.family: geologicaFont.name
        font.weight: Font.Normal
        contentItem: Item {
            ColorImage {
                id: dangerIcon
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                width: 18
                height: 18
                source: danger.icon.source
                accentColor: danger.buttonColor
            }
            Text {
                id: dangerLabel
                anchors.left: dangerIcon.right
                anchors.leftMargin: 8
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                text: danger.text
                font: danger.font
                color: danger.buttonColor
                wrapMode: Text.Wrap
            }
        }
    }

    component ProfileAvatar: Item {
        id: editor
        required property string initial
        property bool allowRemoval: false
        property bool hasPhoto: Account.hasAvatar("0")
        property int photoRevision: 0
        signal removeRequested()
        Layout.alignment: Qt.AlignHCenter
        Layout.preferredWidth: Platform.isMobile ? 90 : 70
        Layout.preferredHeight: Platform.isMobile ? 90 : 70

        AvatarBackground {
            id: profileSetupAvatarCircle
            anchors.fill: parent
            showGradient: !editor.hasPhoto
            color: theme.minimumAccent

            Text {
                id: profileSetupAvatarLetter
                anchors.centerIn: parent
                text: editor.initial
                font.pixelSize: Math.round(editor.width * (Platform.isMobile ? 40 / 90 : 30 / 70))
                font.family: geologicaFont.name
                color: theme.accent
                visible: !editor.hasPhoto
            }

            Image {
                anchors.fill: parent
                visible: editor.hasPhoto
                cache: false
                readonly property int diameter: Math.round(Math.min(width, height) * Screen.devicePixelRatio)
                source: editor.hasPhoto && diameter > 0
                        ? "image://avatars/0?circle=" + diameter + "&t=" + editor.photoRevision : ""
                fillMode: Image.PreserveAspectFit
                smooth: true
            }

            Connections {
                target: Account
                function onAvatarChanged() {
                    ++editor.photoRevision
                    editor.hasPhoto = Account.hasAvatar("0")
                }
            }

        }

        Rectangle {
            width: Math.round(editor.width * 0.31)
            height: width
            radius: width / 2
            color: theme.accent
            anchors.right: parent.right
            anchors.bottom: parent.bottom

            ColorImage {
                anchors.centerIn: parent
                width: Math.round(parent.width / 2)
                height: width
                source: "resources/photo.svg"
                accentColor: theme.background
            }

        }

        MouseArea {
            anchors.fill: parent
            cursorShape: Qt.PointingHandCursor
            acceptedButtons: editor.allowRemoval && editor.hasPhoto ? Qt.LeftButton | Qt.RightButton : Qt.LeftButton
            onClicked: function(mouse) {
                if (mouse.button === Qt.RightButton)
                    editor.removeRequested()
                else if (!mouse.wasHeld)
                    mainWindow.chooseAvatar()
            }
            onPressAndHold: function(mouse) {
                if (editor.allowRemoval && editor.hasPhoto && mouse.button === Qt.LeftButton)
                    editor.removeRequested()
                else
                    mouse.accepted = false
            }
        }
    }

    component AvatarHint: Text {
        text: qsTr("tap to set avatar")
        font.pixelSize: 11
        font.family: geologicaFont.name
        font.weight: Font.Light
        color: theme.halfAccent
        Layout.alignment: Qt.AlignHCenter
        topPadding: Platform.isMobile ? 8 : 4
        MouseArea {
            anchors.fill: parent
            cursorShape: Qt.PointingHandCursor
            onClicked: mainWindow.chooseAvatar()
        }
    }

    component GlassMenuBackground: ContinuousRectangle {
        id: menuSurface
        required property Menu menu
        readonly property bool glassEnabled: glassPreferences.active && glassPreferences.messageMenu
        implicitWidth: 150
        radius: 14
        color: glassEnabled ? "transparent" : mainWindow.chatPanelSurface
        border.color: mainWindow.chatPanelBorderColor
        border.width: glassEnabled ? 0 : 1

        Loader {
            anchors.fill: parent
            active: menuSurface.menu.visible && menuSurface.glassEnabled
            sourceComponent: WallpaperGlass {
                preferences: glassPreferences
                backdropItem: menuSurface.menu.parent
                sampleOrigin: Qt.point(menuSurface.menu.x + menuSurface.x, menuSurface.menu.y + menuSurface.y)
                cornerRadius: menuSurface.radius
                backdrop: theme.background
            }
        }
        PanelBorder {
            edgeColor: menuSurface.glassEnabled ? mainWindow.messageBubbleRim : mainWindow.chatPanelBorderColor
        }
    }

    component NavGlass: WallpaperGlass {
        required property Item panel
        anchors.fill: panel
        visible: panel.visible && glassPreferences.active
        preferences: glassPreferences
        cornerRadius: panel.height / 2
        backdrop: theme.background
    }

    // The update action and vault header share the same glass surface and label.
    component GlassPill: T.Button {
        id: pill
        required property Item backdropItem
        property Component leading
        implicitWidth: Math.max(148, implicitContentWidth + 40)
        implicitHeight: 44
        HoverHandler {
            enabled: pill.enabled
            cursorShape: Qt.PointingHandCursor
        }
        background: ContinuousRectangle {
            radius: height / 2
            color: glassPreferences.active ? "transparent" : mainWindow.messageBubbleFill
            NavGlass {
                panel: parent
                backdropItem: pill.backdropItem
            }
            PanelBorder { edgeColor: mainWindow.messageBubbleRim }
        }
        contentItem: Item {
            implicitWidth: label.implicitWidth + (iconLoader.visible ? iconLoader.width + 8 : 0)
            Row {
                anchors.centerIn: parent
                spacing: 8
                Loader {
                    id: iconLoader
                    visible: !!sourceComponent
                    anchors.verticalCenter: parent.verticalCenter
                    sourceComponent: pill.leading
                }
                Text {
                    id: label
                    anchors.verticalCenter: parent.verticalCenter
                    text: pill.text
                    color: theme.accent
                    font.family: geologicaFont.name
                    font.pixelSize: 15
                    font.weight: Font.Medium
                }
            }
        }
    }

    // Each bubble refracts the same wallpaper texture, including while scrolling.
    component BubbleGlass: ShaderEffect {
        anchors.fill: parent
        required property Item source
        required property vector2d sourceOrigin
        readonly property vector2d sourceSize: Qt.vector2d(Math.max(1, source.width), Math.max(1, source.height))
        readonly property vector2d panelSize: Qt.vector2d(width, height)
        readonly property real cornerRadius: parent.radius
        required property color backdrop
        readonly property real refraction: glassPreferences.refraction
        readonly property real dispersionStrength: glassPreferences.dispersionStrength / 100
        readonly property real dispersionDistance: glassPreferences.dispersionDistance
        readonly property real tint: glassPreferences.tint / 100
        readonly property real highlightStrength: glassPreferences.highlightBrightness / 100
        fragmentShader: "qrc:/shaders/wallpaperGlass.frag.qsb"
    }

    component BubbleWallpaper: Item {
        id: wallpaper
        readonly property bool blurEnabled: glassPreferences.glassBubbles && glassPreferences.blur > 0
        readonly property Item bubbleTexture: blurEnabled ? blurredTexture : artwork

        Item {
            id: artwork
            anchors.fill: parent
            layer.enabled: glassPreferences.glassBubbles
            layer.smooth: true
            ChatWallpaper {
                anchors.fill: parent
                preferences: wallpaperPreferences
            }
        }
        // Scrolling only moves the bubbles over the shared, fully blurred wallpaper.
        GlassBlur {
            id: blurredTexture
            anchors.fill: parent
            active: wallpaper.blurEnabled
            input: artwork
            sigma: glassPreferences.blur
        }
    }

    QtObject {
        id: voicePreferences
        property real speed: 1
        property string author: ""
        property string sentAt: ""

        function describe(own, first, last, timestamp) {
            author = mainWindow.replyAuthorName(own, first, last)
            const when = new Date(Number(timestamp) * 1000)
            const today = new Date()
            const yesterday = new Date()
            yesterday.setDate(today.getDate() - 1)
            const time = Qt.formatTime(when, "hh:mm")
            if (when.toDateString() === today.toDateString())
                sentAt = qsTr("today at %1").arg(time)
            else if (when.toDateString() === yesterday.toDateString())
                sentAt = qsTr("yesterday at %1").arg(time)
            else
                sentAt = Qt.formatDateTime(when, "dd.MM.yy hh:mm")
        }

        function restore() {
            const saved = Number(Settings.getTextSetting("voicePlaybackSpeed", "1"))
            speed = saved >= 0.5 && saved <= 2 ? Math.round(saved * 10) / 10 : 1
            voiceMessageManager.setPlaybackSpeed(speed)
        }

        function choose(rate) {
            if (speed === rate || !voiceMessageManager.setPlaybackSpeed(rate))
                return
            speed = rate
            Settings.setTextSetting("voicePlaybackSpeed", String(rate))
        }
    }

    // Include the fades in the scene sampled by the glass, below the controls.
    component FloatingPanelFades: Item {
        id: fades
        required property real topHeight
        required property real bottomHeight
        anchors.fill: parent
        visible: Platform.isDesktop && !glassPreferences.docked

        Rectangle {
            width: parent.width
            height: fades.topHeight
            gradient: Gradient {
                GradientStop { position: 0; color: theme.background }
                GradientStop { position: 1; color: Qt.alpha(theme.background, 0) }
            }
        }
        Rectangle {
            anchors.bottom: parent.bottom
            width: parent.width
            height: fades.bottomHeight
            gradient: Gradient {
                GradientStop { position: 0; color: Qt.alpha(theme.background, 0) }
                GradientStop { position: 1; color: theme.background }
            }
        }
    }

    component UnverifiedLock: ControlsImpl.IconImage {
        source: "resources/unlocked.svg"
        sourceSize: Qt.size(48, 48)
        Layout.preferredWidth: 15
        Layout.preferredHeight: 15
        Layout.alignment: Qt.AlignVCenter
        color: theme.redAccent
        Accessible.role: Accessible.Graphic
        Accessible.name: qsTr("Unverified contact")
    }

    component VerificationAction: T.Button {
        id: action
        property bool primary: false
        implicitWidth: label.implicitWidth + 26
        implicitHeight: 34
        hoverEnabled: true
        HoverHandler { cursorShape: Qt.PointingHandCursor }
        background: ContinuousRectangle {
            radius: height / 2
            color: Qt.alpha(theme.accent, action.down ? 0.19 : action.hovered || action.visualFocus
                            ? 0.14 : action.primary ? 0.09 : 0)
        }
        contentItem: Text {
            id: label
            text: action.text
            color: action.primary ? theme.accent : Qt.alpha(theme.text, 0.75)
            font.family: geologicaFont.name
            font.pixelSize: 13
            font.weight: Font.Medium
            verticalAlignment: Text.AlignVCenter
            horizontalAlignment: Text.AlignHCenter
        }
    }

    component GlassChatHeader: ContinuousRectangle {
        id: header
        required property bool floating
        property bool primary: false
        readonly property real fadeMidpoint: glassPreferences.headerFadePosition / 100
        color: glassPreferences.active ? "transparent" : (floating ? mainWindow.chatPanelSurface : theme.background)
        radius: floating ? height / 2 : 0
        anchors.top: parent.top
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.topMargin: floating ? 6 : 0
        anchors.leftMargin: floating ? 8 : 0
        anchors.rightMargin: floating ? 8 : 0
        height: 56

        Rectangle {
            anchors.fill: parent
            visible: header.primary && !header.floating && glassPreferences.active && glassPreferences.fadeHeader
            gradient: Gradient {
                GradientStop { position: Math.max(0, 2 * header.fadeMidpoint - 1); color: theme.background }
                GradientStop { position: Math.min(1, 2 * header.fadeMidpoint); color: Qt.alpha(theme.background, 0) }
            }
        }

        PanelBorder {
            visible: header.floating
            edgeColor: mainWindow.glassBorderColor
        }

        ChatPaneDivider {
            visible: !header.floating
            color: glassPreferences.active ? mainWindow.glassBorderColor : Qt.alpha(theme.text, 0.04)
            width: parent.width
            height: 1
            anchors.bottom: parent.bottom
        }

    }

    component PreviewConversation: Rectangle {
        readonly property alias wallpaper: previewWallpaper
        color: theme.background
        clip: true
        BubbleWallpaper {
            id: previewWallpaper
            anchors.fill: parent
        }
    }

    component MessageBubble: ContinuousRectangle {
        id: surface
        required property Item texture
        property vector2d textureOrigin: Qt.vector2d(x, y)
        property bool accented: false
        property bool bare: false
        property bool mediaMessage: false
        property bool inViewport: true
        readonly property color foreground: accented ? theme.background : theme.accent
        readonly property color secondaryForeground: accented ? theme.background : theme.halfAccent
        radius: 14
        readonly property bool glass: glassPreferences.glassBubbles && GraphicsInfo.api !== GraphicsInfo.Software
        color: bare || glass ? "transparent"
             : accented ? theme.accent : mediaMessage ? theme.background : mainWindow.messageBubbleFill
        BubbleGlass {
            visible: !surface.bare && surface.glass && surface.inViewport
            backdrop: surface.accented ? theme.accent : theme.background
            source: surface.texture
            sourceOrigin: surface.textureOrigin
        }
        PanelBorder {
            visible: !surface.bare && !surface.mediaMessage
            edgeColor: mainWindow.messageBubbleRim
        }
    }

    component CallMessageContent: Row {
        id: call
        required property MessageBubble surface
        required property string timeText
        property bool outgoing: false
        property bool missed: false
        property bool pinned: false
        property bool talking: false
        spacing: 24
        Column {
            spacing: 4
            Text {
                text: call.talking ? qsTr("Call in progress") : call.missed ? qsTr("Missed Call")
                    : call.outgoing ? qsTr("Outgoing Call") : qsTr("Incoming Call")
                color: call.surface.foreground
                font.pixelSize: 14
                font.family: geologicaFont.name
                font.weight: Font.Normal
            }
            Row {
                spacing: 6
                ControlsImpl.IconImage {
                    width: 16
                    height: width
                    anchors.verticalCenter: parent.verticalCenter
                    source: call.outgoing ? "resources/arrow-up-right.svg" : "resources/arrow-down-left.svg"
                    sourceSize: Qt.size(48, 48)
                    color: call.missed && !call.surface.accented ? theme.redAccent : call.surface.foreground
                }
                ControlsImpl.IconImage {
                    visible: call.pinned
                    width: 12
                    height: width
                    anchors.verticalCenter: parent.verticalCenter
                    source: "resources/pin-solid.svg"
                    sourceSize: Qt.size(48, 48)
                    color: call.surface.secondaryForeground
                }
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: call.timeText
                    font.pixelSize: 10
                    color: call.surface.secondaryForeground
                    opacity: 0.7
                }
            }
        }
        ControlsImpl.IconImage {
            width: 18
            height: width
            anchors.verticalCenter: parent.verticalCenter
            source: "resources/call.svg"
            sourceSize: Qt.size(64, 64)
            color: call.surface.foreground
        }
    }

    component GlassPreview: Item {
        id: preview
        readonly property bool floating: !glassPreferences.docked
        clip: true

        PreviewConversation {
            id: conversation
            anchors.fill: parent
            Repeater {
                model: [qsTr("Hello!"), qsTr("Good to see you!")]
                delegate: MessageBubble {
                    required property int index
                    required property string modelData
                    texture: conversation.wallpaper.bubbleTexture
                    x: index === 0 ? 14 : parent.width - width - 14
                    y: index === 0 ? 51 : 105
                    width: bubbleText.implicitWidth + 26
                    height: 36
                    accented: index === 0 && mainWindow.accentIncomingMessages
                    Text {
                        id: bubbleText
                        anchors.centerIn: parent
                        text: modelData
                        color: parent.accented ? theme.background : theme.text
                        font.family: geologicaFont.name
                        font.pixelSize: 14
                    }
                }
            }
            FloatingPanelFades {
                topHeight: previewHeader.y + previewHeader.height
                bottomHeight: height - composer.y
            }
        }
        WallpaperGlass {
            anchors.fill: previewHeader
            visible: glassPreferences.active
            preferences: glassPreferences
            backdropItem: conversation
            cornerRadius: previewHeader.radius
            backdrop: theme.background
        }
        GlassChatHeader {
            id: previewHeader
            primary: true
            floating: preview.floating
            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 14
                anchors.rightMargin: 14
                spacing: 10
                AvatarBackground {
                    Layout.preferredWidth: 32
                    Layout.preferredHeight: 32
                    showGradient: true
                    color: theme.minimumAccent
                    Text {
                        anchors.centerIn: parent
                        text: "A"
                        color: theme.accent
                        font.family: geologicaFont.name
                    }
                }
                Text {
                    Layout.fillWidth: true
                    text: "Alex"
                    color: theme.text
                    font.family: geologicaFont.name
                    font.weight: Font.Medium
                }
            }
        }
        WallpaperGlass {
            anchors.fill: composer
            visible: glassPreferences.active
            preferences: glassPreferences
            backdropItem: conversation
            cornerRadius: composer.radius
            backdrop: theme.background
        }
        GlassFieldSurface {
            id: composer
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            anchors.margins: preview.floating ? 8 : 0
            height: preview.floating ? 46 : 48
            radius: preview.floating ? height / 2 : 0
            baseColor: preview.floating ? mainWindow.chatPanelSurface : theme.background
            color: glassPreferences.active ? "transparent" : baseColor
            edgeColor: preview.floating ? mainWindow.glassBorderColor : "transparent"
            Rectangle {
                visible: !preview.floating
                width: parent.width
                height: 1
                color: mainWindow.glassBorderColor
            }
            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 16
                anchors.rightMargin: preview.floating ? 2 : 16
                spacing: 12
                ColorImage {
                    source: preview.floating ? "resources/smile.svg" : "resources/attach.svg"
                    accentColor: theme.accent
                }
                Text {
                    Layout.fillWidth: true
                    text: qsTr("Type a message...")
                    font.family: geologicaFont.name
                    font.pixelSize: 14
                    color: theme.halfAccent
                    elide: Text.ElideRight
                }
                ColorImage { visible: preview.floating; source: "resources/attach.svg"; accentColor: theme.accent }
                Rectangle {
                    implicitWidth: preview.floating ? 40 : 18
                    implicitHeight: implicitWidth
                    radius: width / 2
                    color: preview.floating ? theme.accent : "transparent"
                    ColorImage {
                        anchors.centerIn: parent
                        source: "resources/send.svg"
                        accentColor: preview.floating ? theme.background : theme.accent
                    }
                }
            }
        }
    }

    component PreviewGrid: Flickable {
        id: viewport
        required property var model
        required property Component delegate
        property bool singleRow: Platform.isMobile
        property int minimumCardWidth: 88
        readonly property int desktopColumns: Math.max(1, Math.min(8,
            Math.floor((width + cards.columnSpacing) / (minimumCardWidth + cards.columnSpacing))))
        property int fadeWidth: 36
        property color fadeColor: mainWindow.settingsPanelSurface
        readonly property real rowGap: cards.rowSpacing
        Layout.fillWidth: true
        Layout.minimumWidth: 0
        implicitHeight: cards.implicitHeight
        contentWidth: cards.width
        contentHeight: cards.implicitHeight
        clip: true
        interactive: singleRow
        flickableDirection: Flickable.HorizontalFlick
        boundsBehavior: Flickable.StopAtBounds

        WheelScroller {
            flickable: viewport.singleRow && Platform.isDesktop ? viewport : null
            orientation: Qt.Horizontal
            step: viewport.minimumCardWidth + cards.columnSpacing
        }

        function revealSelection() {
            if (!singleRow || !visible || width <= 0)
                return
            cards.ensurePolished()
            for (let i = 0; i < choices.count; ++i) {
                const card = choices.itemAt(i)
                if (card && card.selected) {
                    if (card.x < contentX || card.x + card.width > contentX + width)
                        contentX = Math.max(0, Math.min(contentWidth - width, card.x - (width - card.width) / 2))
                    break
                }
            }
        }
        Component.onCompleted: Qt.callLater(revealSelection)
        onVisibleChanged: if (visible) Qt.callLater(revealSelection)

        GridLayout {
            id: cards
            width: viewport.singleRow ? implicitWidth : viewport.width
            columns: viewport.singleRow ? Math.max(1, choices.count) : desktopColumns
            uniformCellWidths: true
            columnSpacing: viewport.singleRow ? 5 : 6
            rowSpacing: columnSpacing

            Repeater {
                id: choices
                model: viewport.model
                delegate: viewport.delegate
            }
        }

        Rectangle {
            parent: viewport
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.bottom: parent.bottom
            z: 1
            width: Math.min(viewport.fadeWidth, viewport.width / 2, Math.max(0, viewport.originX + viewport.contentWidth - viewport.contentX - viewport.width))
            visible: viewport.singleRow && width > 0
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position: 0; color: Qt.alpha(viewport.fadeColor, 0) }
                GradientStop { position: 1; color: viewport.fadeColor }
            }
        }
    }

    component PreviewButton: AbstractButton {
        id: card
        required property bool selected
        required property Component preview

        Layout.fillWidth: true
        Layout.preferredWidth: Platform.isMobile ? 88 : 1
        Layout.minimumWidth: 0
        Layout.preferredHeight: Platform.isMobile ? 76 : 88
        padding: Platform.isMobile ? 5 : 7
        Accessible.role: Accessible.RadioButton
        Accessible.checked: selected
        hoverEnabled: !Platform.isMobile
        HoverHandler { cursorShape: Qt.PointingHandCursor }

        background: ContinuousRectangle {
            radius: 14
            color: card.hovered || card.visualFocus ? mainWindow.chatPanelSurface : theme.background
            PanelBorder { edgeColor: mainWindow.messageBubbleRim }
        }
        contentItem: ColumnLayout {
            spacing: 4
            Item {
                Layout.fillWidth: true
                Layout.fillHeight: true
                Loader {
                    anchors.fill: parent
                    sourceComponent: card.preview
                }
                Rectangle {
                    visible: card.selected
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.margins: 3
                    width: 16
                    height: width
                    radius: width / 2
                    color: theme.accent
                    ColorImage {
                        anchors.centerIn: parent
                        width: 10
                        height: width
                        source: "resources/checked.svg"
                        accentColor: theme.background
                    }
                }
            }
            Text {
                Layout.fillWidth: true
                text: card.text
                horizontalAlignment: Text.AlignHCenter
                color: card.selected || card.visualFocus ? theme.accent : theme.text
                font.family: geologicaFont.name
                font.pixelSize: 12
                font.weight: card.selected ? Font.Medium : Font.Normal
                fontSizeMode: Text.HorizontalFit
                minimumPixelSize: 10
                elide: Text.ElideRight
            }
        }
    }

    component LanguagePicker: Item {
        id: picker
        property bool singleRow: Platform.isMobile
        property alias fadeWidth: languageGrid.fadeWidth
        property color surfaceColor: mainWindow.settingsPanelSurface
        property bool expanded: false
        readonly property int cardHeight: Platform.isMobile ? 76 : 88
        readonly property bool foldable: !singleRow && languageGrid.model.length > languageGrid.desktopColumns
        readonly property bool folded: foldable && !expanded
        Layout.fillWidth: true
        Layout.minimumWidth: 0
        implicitHeight: folded ? picker.cardHeight * 1.5 + languageGrid.rowGap
                               : languageGrid.implicitHeight + (foldable ? foldButton.height : 0)
        clip: true

        PreviewGrid {
            id: languageGrid
            singleRow: picker.singleRow
            width: parent.width
            height: implicitHeight
            fadeColor: picker.surfaceColor
            model: languageChanger.supportedLocales
            delegate: PreviewButton {
                id: languageCard
                required property int index
                required property string modelData
                Layout.preferredWidth: picker.singleRow ? languageGrid.minimumCardWidth : 1
                Layout.preferredHeight: picker.cardHeight
                enabled: !picker.folded || index < languageGrid.desktopColumns
                text: languageChanger.languageName(modelData)
                selected: languageChanger.currentLocale === modelData
                onClicked: languageChanger.loadLanguage(modelData)
                preview: Image {
                    source: "resources/flags/" + languageChanger.flagAssetCodeForLocale(languageCard.modelData) + ".svg"
                    asynchronous: true
                    fillMode: Image.PreserveAspectFit
                    sourceSize: Qt.size(96, 96)
                    // Some Android renderers draw these non-power-of-two mipmaps as transparent.
                    mipmap: !Platform.isAndroid
                }
            }
        }

        AbstractButton {
            id: foldButton
            visible: picker.foldable
            anchors.bottom: parent.bottom
            width: parent.width
            height: picker.folded ? picker.cardHeight / 2 : 28
            Accessible.name: qsTr("Language")
            Accessible.checkable: true
            Accessible.checked: picker.expanded
            onClicked: picker.expanded = !picker.expanded
            HoverHandler { cursorShape: Qt.PointingHandCursor }
            background: Rectangle {
                gradient: Gradient {
                    GradientStop { position: 0; color: Qt.alpha(picker.surfaceColor, picker.folded ? 0 : 1) }
                    GradientStop { position: 1; color: picker.surfaceColor }
                }
            }
            contentItem: Item {
                Chevron {
                    anchors.horizontalCenter: parent.horizontalCenter
                    anchors.bottom: parent.bottom
                    anchors.bottomMargin: 7
                    width: 15
                    height: 9
                    strokeWidth: 2
                    rotation: picker.expanded ? 180 : 0
                    color: foldButton.visualFocus || foldButton.hovered ? theme.accent : theme.text
                    Behavior on rotation { NumberAnimation { duration: 150; easing.type: Easing.OutCubic } }
                }
            }
        }
    }

    component ThemePreviewButton: PreviewButton {
        id: card
        required property var modelData
        readonly property var palette: modelData.palette
        text: modelData.label
        selected: mainWindow.currentThemeKey === modelData.key
        onClicked: mainWindow.setTheme(modelData.key)
        preview: ContinuousRectangle {
            radius: 6
            color: card.palette.background

            Rectangle {
                anchors.left: parent.left
                anchors.top: parent.top
                anchors.margins: 6
                width: parent.width * 0.38
                height: 3
                radius: 1.5
                color: card.palette.accent
            }
            Rectangle {
                x: 6
                y: parent.height * 0.36
                width: parent.width * 0.52
                height: parent.height * 0.23
                radius: height / 2
                color: mainWindow.mixColors(card.palette.background, card.palette.text, 0.26)
            }
            Rectangle {
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                anchors.margins: 5
                width: parent.width * 0.45
                height: parent.height * 0.24
                radius: height / 2
                color: card.palette.accent
            }
        }
    }

    // Build a section on its first visit. Keeping it until the page closes
    // preserves edits when switching between General and Profile.
    component SettingsSection: Loader {
        required property bool selected
        property bool visited: false
        Layout.fillWidth: true
        Layout.minimumWidth: 0
        focus: selected
        visible: selected && status === Loader.Ready
        active: selected || visited
        onLoaded: visited = true
    }

    component SettingsPanel: Pane {
        id: panel
        property string heading: ""
        property color headingColor: theme.halfAccent
        default property alias controls: panelBody.data

        Layout.fillWidth: true
        Layout.minimumWidth: 0
        padding: width < 420 ? 14 : 20

        background: ContinuousRectangle {
            radius: 18
            color: mainWindow.settingsPanelSurface
            border.color: Qt.rgba(theme.accent.r, theme.accent.g, theme.accent.b, 0.012)
        }
        contentItem: ColumnLayout {
            id: panelBody
            spacing: 10
            Text {
                visible: panel.heading.length > 0
                Layout.fillWidth: true
                Layout.bottomMargin: 2
                text: panel.heading
                color: panel.headingColor
                font.pixelSize: 16
                font.family: geologicaFont.name
                font.weight: Font.Medium
                wrapMode: Text.Wrap
            }
        }
    }

    component EntryPage: Page {
        id: entry
        property string heading
        property string detail
        property alias detailAlignment: detailText.horizontalAlignment
        property bool backAvailable: true
        property alias fields: form.data
        property Component illustration
        readonly property real compactBrandHeight: illustration ? illustrationLoader.implicitHeight : 68
        property bool centeredIntro: false
        property bool fitFormToViewport: false
        property bool usePageGutter: false
        readonly property bool wide: width >= 820 && !centeredIntro
        background: Rectangle { color: theme.background }

        property Item focusedField: null

        function revealField(field) {
            if (!field || !field.activeFocus)
                return
            const top = field.mapToItem(viewport.contentItem, 0, 0).y
            // The keyboard covers the navigation padding trimmed for floating controls.
            const keyboardOverlap = AndroidSystemUi.edgeToEdge && AndroidSystemUi.keyboardHeight > 0
                ? mainWindow.bottomInsetTrim : 0
            const bottom = top + field.height + 8 + keyboardOverlap
            if (bottom > viewport.contentY + viewport.height)
                viewport.contentY = Math.min(viewport.contentHeight - viewport.height, bottom - viewport.height)
            else if (top < viewport.contentY + 8)
                viewport.contentY = Math.max(0, top - 8)
        }

        header: Item {
            height: entry.backAvailable ? 56 : 0
            BackButton {
                visible: entry.backAvailable
                anchors.left: parent.left
                anchors.leftMargin: 16
                anchors.verticalCenter: parent.verticalCenter
                height: 44
            }

        }

        Flickable {
            id: viewport
            onHeightChanged: {
                if (entry.focusedField)
                    Qt.callLater(entry.revealField, entry.focusedField)
            }
            anchors.fill: parent
            clip: true
            contentWidth: width
            contentHeight: Math.max(height, sheet.height + (entry.fitFormToViewport ? 0 : 40))
            boundsBehavior: Flickable.StopAtBounds
            flickableDirection: Flickable.VerticalFlick
            ScrollBar.vertical: PatronusScrollBar { thumbColor: theme.accent }
            Item {
                id: sheet
                width: entry.usePageGutter ? viewport.width : Math.min(viewport.width - 32, entry.wide ? 900 : 484)
                height: entry.fitFormToViewport ? form.height + 24 : entry.wide ? Math.max(344, form.implicitHeight + 72, illustrationLoader.implicitHeight + 32)
                                   : entry.compactBrandHeight + form.implicitHeight + 52
                anchors.horizontalCenter: parent.horizontalCenter
                y: (viewport.contentHeight - height) / 2
                Item {
                    id: brand
                    visible: !entry.fitFormToViewport || entry.wide
                    x: 8
                    y: 8
                    width: entry.wide ? sheet.width * 0.39 : sheet.width - 16
                    height: entry.wide ? sheet.height - 16 : entry.compactBrandHeight
                    Loader {
                        id: illustrationLoader
                        anchors.centerIn: parent
                        width: parent.width
                        sourceComponent: entry.illustration
                    }
                    Logo {
                        visible: !entry.illustration
                        width: entry.wide ? 144 : 56
                        height: width
                        x: (entry.wide || entry.centeredIntro) ? (parent.width - width) / 2 : form.x - brand.x
                        y: entry.wide ? (Math.min(parent.height, viewport.height) - height) / 2 + viewport.contentY
                                      : (parent.height - height) / 2
                        accentColor: theme.accent
                    }
                }
                ColumnLayout {
                    id: form
                    x: entry.wide ? brand.x + brand.width + 36 : entry.usePageGutter ? mainWindow.onboardingGutter(entry.width) : 20
                    width: sheet.width - x - (entry.wide ? 36 : x)
                    height: entry.fitFormToViewport
                        ? Math.min(implicitHeight, Math.max(Layout.minimumHeight, viewport.height - 24))
                        : implicitHeight
                    y: entry.fitFormToViewport || entry.wide ? (sheet.height - height) / 2 : brand.y + brand.height + 20
                    spacing: entry.fitFormToViewport ? 8 : 14
                    Text {
                        Layout.fillWidth: true
                        horizontalAlignment: entry.centeredIntro ? Text.AlignHCenter : Text.AlignLeft
                        Layout.minimumHeight: implicitHeight
                        text: entry.heading
                        font.family: geologicaFont.name
                        font.pixelSize: entry.wide ? 34 : 27
                        font.weight: Font.DemiBold
                        color: theme.accent
                        wrapMode: Text.Wrap
                    }
                    Text {
                        id: detailText
                        Layout.fillWidth: true
                        visible: text.length > 0
                        Layout.bottomMargin: 8
                        text: entry.detail
                        font.family: geologicaFont.name
                        font.pixelSize: 16
                        lineHeight: 1.18
                        color: theme.halfAccent
                        wrapMode: Text.Wrap
                    }
                }
            }
        }
    }

    component EntryButton: EntryActionButton {
        colors: theme
        font.family: geologicaFont.name
    }
    component PasswordSetting: TextSetting {
        Layout.topMargin: 0
        Layout.minimumWidth: 0
        textWeight: Font.Normal
        accentColor: mainWindow.theme.accent
        lowAccentColor: mainWindow.theme.lowAccent
        backgroundColor: mainWindow.theme.background
        password: true
        enabled: !AppSession.busy
    }

    component PrivacyNote: Text {
        Layout.fillWidth: true
        Layout.minimumWidth: 0
        color: theme.halfAccent
        font.family: geologicaFont.name
        font.pixelSize: 14
        wrapMode: Text.Wrap
    }

    Shortcut {
        sequence: "Ctrl+L"
        enabled: Platform.isDesktop && AppSession.protectedProfile && !AppSession.locked
        autoRepeat: false
        onActivated: AppSession.lock()
    }
    Connections {
        target: AppSession
        function onLocking(full) {
            if (topPanel.openMenu) topPanel.openMenu.dismiss()
            secretSendDialog.close()
            mediaViewerPopup.close()
            mediaViewerPopup.mediaItems = []
            mediaSaveDialog.close()
            mediaSaveDialog.sourcePath = ""
            documentSaveDialog.close()
            documentSaveDialog.document = null
            openDocumentDialog.close()
            openDocumentDialog.document = null
            openDocumentDialog.link = ""
            avatarCrop.close()
            updatePreviewDialog.close()
            mainWindow.lastKeyboardTarget = null
            mainWindow.emojiPanelHeight = 0
            notificationSound.stop()
            notificationCurrentChatSound.stop()
            if (full) mainWindow.syncingServers = new Set()
            stack.clear(StackView.Immediate)
        }
        function onUnlocked() {
            if (Platform.isAndroid)
                Qt.inputMethod.hide()
            mainWindow.currentThemeKey = Settings.getTextSetting("themeKey", themeCatalog.defaultTheme)
            themeLoader.source = themeCatalog.sourceFor(mainWindow.currentThemeKey)
            mainWindow.liveMediaPreviewEnabled = Settings.getBoolSetting("liveMediaPreview", true)
            connectionStatusPanel.serverAddress = Settings.getTextSetting("serverAddress")
            stack.clear(StackView.Immediate)
            stack.push(Account.getPublicKey().length ? mainPage : welcomePage, StackView.Immediate)
        }
    }

    // A profile conversion can take time on a large archive. Keep the
    // old chat and settings out of view even if a lock is pending.
    Rectangle {
        anchors.fill: stack
        visible: AppSession.busy && !AppSession.locked
        color: theme.background
        z: 999999
        Loader {
            anchors.centerIn: parent
            active: parent.visible
            sourceComponent: BusyIndicator {
                Accessible.name: qsTr("Saving…")
            }
        }
    }

    // Kept outside the navigation stack. A transition, Back or a shortcut
    // must never be able to pop the lock screen.
    Loader {
        id: lockScreen
        active: AppSession.locked
        visible: active
        z: 1000000
        focus: active
        anchors.fill: stack
        sourceComponent: EntryPage {
            id: unlockPage
            objectName: "passwordPage"
            backAvailable: false
            centeredIntro: true
            detailAlignment: Text.AlignHCenter
            heading: AppSession.storageError ? qsTr("Cannot open local data") : qsTr("Enter your password")
            detail: AppSession.storageError ? qsTr("Check folder permissions and free space, then restart Patronus. The database may be damaged.")
                : db.isOpen ? qsTr("Patronus is locked. Notifications are still active.")
                                            : qsTr("Unlock your local data on this device.")
            fields: [
                MessageBubble {
                    id: lockCall
                    objectName: "lockCallBubble"
                    readonly property string status: callManager.callStatus
                    visible: db.isOpen && status.length > 0
                    Layout.alignment: Qt.AlignHCenter
                    implicitWidth: lockedContent.implicitWidth + 34
                    implicitHeight: lockedContent.implicitHeight + 16
                    accented: mainWindow.accentIncomingMessages && !lockedContent.outgoing
                    // Refract the lock page colour, never the private chat wallpaper.
                    texture: lockBackdrop
                    textureOrigin: Qt.vector2d(0, 0)
                    Rectangle {
                        id: lockBackdrop
                        width: 1
                        height: 1
                        color: theme.background
                        layer.enabled: glassPreferences.glassBubbles
                        visible: false
                    }
                    CallMessageContent {
                        id: lockedContent
                        x: 10
                        y: 8
                        surface: lockCall
                        timeText: callManager.callTime
                        outgoing: lockCall.status === "calling"
                        talking: lockCall.status === "active"
                    }
                },
                SettingsInput {
                    id: pass
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    horizontalAlignment: TextInput.AlignHCenter
                    leftPadding: rightPadding
                    accentColor: theme.accent
                    baseColor: theme.background
                    placeholderTextColor: theme.lowAccent
                    password: true
                    // Disabling the Android editor closes its input connection.
                    enabled: Platform.isAndroid || !AppSession.busy
                    objectName: "unlockPassword"
                    visible: !AppSession.storageError
                    Accessible.name: qsTr("Password")
                    onActiveFocusChanged: if (activeFocus) unlockPage.focusedField = pass
                    onAccepted: if (unlock.enabled) unlock.clicked()
                    SequentialAnimation on edgeColor {
                        id: flashPassword
                        running: false
                        ColorAnimation { to: theme.redAccent; duration: 100; easing.type: Easing.OutQuad }
                        PauseAnimation { duration: 180 }
                        ColorAnimation { to: Qt.alpha(pass.accentColor, 0.10); duration: 460; easing.type: Easing.InOutQuad }
                    }
                    // Wait for StackView.clear() to finish handing off focus.
                    function focusOnLock() {
                        if (visible && (Platform.isDesktop || (Platform.isAndroid && mainWindow.active)))
                            focusForInput()
                    }
                    Component.onCompleted: Qt.callLater(focusOnLock)
                    Connections {
                        target: mainWindow
                        enabled: Platform.isAndroid
                        function onActiveChanged() {
                            if (mainWindow.active) Qt.callLater(pass.focusOnLock)
                        }
                    }
                },
                EntryButton {
                    id: unlock
                    objectName: "unlockButton"
                    focusPolicy: Platform.isAndroid ? Qt.NoFocus : Qt.StrongFocus
                    visible: !AppSession.storageError
                    text: AppSession.busy ? qsTr("Unlocking…")
                        : AppSession.delayed ? qsTr("Please wait before trying again.") : qsTr("Unlock")
                    enabled: pass.length > 0 && !AppSession.busy && !AppSession.delayed
                    onClicked: {
                        AppSession.unlock(pass.text)
                        pass.clear()
                    }
                },
                Connections {
                    target: AppSession
                    function onFailed() {
                        pass.focusForInput()
                        flashPassword.restart()
                        pass.Accessible.announce(qsTr("Could not unlock. Check the password and database."), Accessible.Assertive)
                    }
                }
            ]
        }
    }
    Component { // mainPage
        id: mainPage
        Page {
            objectName: "mainPage"
            id: mainPagePage
            readonly property bool noteOpen: noteLoader.active
            property bool legacyRecordButton: Settings.getBoolSetting("legacyVoiceVideoButton", true)
            Connections {
                target: MainSignals
                function onSettingSetBool(key, value) {
                    if (key === "legacyVoiceVideoButton") mainPagePage.legacyRecordButton = value
                }
            }
            VideoNotePlayback {
                id: notePlayback
                transfers: fileTransferManager
                speed: voicePreferences.speed
            }
            function cancelNote() { noteLoader.item?.finish(false) }
            MediaDevices { id: inputDevices }
            Binding {
                target: AppSession
                property: "videoRecording"
                value: !!noteLoader.item?.started && !noteLoader.item.warning && !noteLoader.item.atLimit
            }
            Connections {
                target: callManager
                function onCallActivityChanged() {
                    if (callManager.callStatus) {
                        notePlayback.stopPlayback()
                        mainPagePage.cancelNote()
                    }
                }
            }
            Connections {
                target: voiceMessageManager
                function onPlayingStateChanged() {
                    if (voiceMessageManager.playingMessageId) notePlayback.stopPlayback()
                }
                function onRecordingChanged() {
                    if (voiceMessageManager.recording) notePlayback.stopPlayback()
                }
            }
            Connections {
                target: AppSession
                function onLocking() {
                    notePlayback.stopPlayback()
                    mainPagePage.cancelNote()
                }
            }
            Loader {
                id: noteLoader
                parent: mainWindow.contentItem
                anchors.fill: parent
                z: 5000
                active: false
                focus: active
                property string server
                property string peer

                function begin() {
                    if (active || chats.currentIndex < 0 || callManager.callStatus) return
                    server = contactsModel.getServer(chats.currentIndex)
                    peer = contactsModel.getPubKeyFingerprint(chats.currentIndex)
                    notePlayback.stopPlayback()
                    voiceMessageManager.stopPlayback()
                    emojiPicker.close()
                    Qt.inputMethod.hide()
                    active = true
                }
                sourceComponent: VideoNoteOverlay {
                    host: mainWindow
                    backdrop: messagesContainer
                    audioDevices: audioDeviceManager
                    preferences: Settings
                    held: recordGesture.holding
                    limitMs: 60000 * mainWindow.noteLimits[mainWindow.noteLimitIndex()]
                    onDone: noteLoader.active = false
                    onCaptured: recorder => {
                        if (AppSession.locked || mainChatContainer.currentContactRevoked
                                || !messageModel.isCurrentChat(noteLoader.server, noteLoader.peer)) return
                        if (fileTransferManager.sendVideoNote(noteLoader.server, noteLoader.peer,
                                recorder, replyDraft.replyToId, replyDraft.preview,
                                replyDraft.kind, replyDraft.isOwn))
                            replyDraft.clear()
                        else
                            AppNotifier.showNotification(qsTr("Error"), qsTr("Could not save video"))
                    }
                }
            }
            readonly property bool attachmentsVisible: !!attachmentSheet.item && attachmentSheet.item.visible
            readonly property bool keyboardInMotion: AndroidSystemUi.keyboardAnimating || legacyPan.running
            property int sideBarWidth: 300
            property int rightBarWidth: 350
            readonly property bool isMobileLayout: Platform.isMobile
            readonly property int menuHoldMs: 400
            // Popups are positioned in the window overlay, outside the page's
            // inset layout. Reserve the full system bars, including side navigation.
            readonly property real menuTopMargin: Platform.isMobile ? safeAreaProbe.SafeArea.margins.top + 8 : 0
            readonly property real menuLeftMargin: Platform.isMobile ? safeAreaProbe.SafeArea.margins.left + 8 : 0
            readonly property real menuRightMargin: Platform.isMobile ? safeAreaProbe.SafeArea.margins.right + 8 : 0
            readonly property real menuBottomMargin: Platform.isMobile ? safeAreaProbe.SafeArea.margins.bottom + stack.inputInset + 8 : 0
            component FirstContactInvite: ColumnLayout {
                id: invite
                required property bool active
                required property real qrSize
                visible: emptyInvite.active && emptyInvite.valid
                spacing: 10
                ContactInviteQr {
                    id: emptyInvite
                    Layout.alignment: Qt.AlignHCenter
                    Layout.preferredWidth: invite.qrSize
                    Layout.preferredHeight: Layout.preferredWidth
                    active: invite.active
                }
                ContactCodeField {
                    compact: true
                    Layout.alignment: Qt.AlignHCenter
                    Layout.fillWidth: false
                    Layout.preferredWidth: Math.ceil(inviteCaption.contentWidth) + 2 * horizontalPadding
                    payload: emptyInvite.text
                }
                Text {
                    id: inviteCaption
                    Layout.alignment: Qt.AlignHCenter
                    Layout.preferredWidth: Math.min(invite.width, Platform.isMobile ? 260 : 166)
                    text: qsTr("Let your contact scan this code to add you.")
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.Wrap
                    color: theme.halfAccent
                    font.family: geologicaFont.name
                    font.pixelSize: Platform.isMobile ? 14 : 15
                }
            }

            component FirstContactActions: ColumnLayout {
                id: actions
                required property int headingSize
                spacing: Platform.isMobile ? 8 : 12
                Text {
                    Layout.fillWidth: true
                    text: qsTr("Add your first contact")
                    wrapMode: Text.Wrap
                    color: theme.text
                    font.family: geologicaFont.name
                    font.pixelSize: actions.headingSize
                    font.weight: Font.DemiBold
                }
                Text {
                    Layout.fillWidth: true
                    text: qsTr("Scan your contact's QR code, or paste their contact code to add them.")
                    wrapMode: Text.Wrap
                    color: theme.halfAccent
                    font.family: geologicaFont.name
                    font.pixelSize: Platform.isMobile ? 14 : 15
                }
                GridLayout {
                    Layout.topMargin: 8
                    Layout.alignment: Qt.AlignLeft
                    Layout.minimumWidth: 0
                    columns: actions.width >= addButton.implicitWidth + scanButton.implicitWidth + columnSpacing ? 2 : 1
                    columnSpacing: 8
                    rowSpacing: 4
                    SettingsEntryButton {
                        id: addButton
                        text: qsTr("Add contact")
                        onClicked: stack.push(addContactPage)
                    }
                    SettingsEntryButton {
                        id: scanButton
                        text: qsTr("Scan QR")
                        secondary: true
                        onClicked: stack.push(scanQrPage)
                    }
                }
            }

            ChatConfirmation {
                id: chatActionDialog
                property string server
                property string peer
                property bool removing
                property bool saved

                function ask(removeChat) {
                    const contact = mainPagePage.openContact
                    if (!contact || (removeChat && contact.savedChat)) return
                    server = contact.server
                    peer = contact.pubkeyFingerprint
                    removing = removeChat
                    saved = contact.savedChat
                    open()
                }
                function confirm() {
                    close()
                    if (!messageModel.isCurrentChat(server, peer) || !contactsModel.hasContact(server, peer))
                        return
                    if (messageModel.indexOfMessageId(voiceMessageManager.playingMessageId) >= 0)
                        voiceMessageManager.stopPlayback()
                    if (removing) {
                        mainPagePage.closeCurrentChat()
                        MainSignals.emitContactRemove(server, peer)
                    } else {
                        replyDraft.clear()
                        MainSignals.emitClearHistory(server, peer)
                        if (mainPagePage.isMobileLayout && mainPagePage.mobilePane === mainPagePage.mobilePaneInfo)
                            mainPagePage.navigateMobileBack()
                    }
                }
                contentItem: ColumnLayout {
                    spacing: 20
                    Text {
                        Layout.fillWidth: true
                        text: chatActionDialog.removing ? qsTr("Remove this chat and end the session?")
                            : chatActionDialog.saved ? qsTr("Delete all saved messages on this device?")
                            : qsTr("Clear the chat history for both of you?")
                        wrapMode: Text.Wrap
                        font.family: geologicaFont.name
                        font.weight: Font.Medium
                        font.pixelSize: 17
                        color: theme.accent
                    }
                    RowLayout {
                        spacing: 8
                        EntryButton {
                            text: qsTr("Cancel")
                            secondary: true
                            onClicked: chatActionDialog.close()
                        }
                        EntryButton {
                            id: confirmChatAction
                            text: chatActionDialog.removing ? qsTr("Remove chat") : qsTr("Clear")
                            fillColor: theme.redAccent
                            onClicked: chatActionDialog.confirm()
                        }
                    }
                }
            }

            component ChatContextMenu: BubbleMenu {
                host: mainWindow
                compact: Platform.isDesktop
                topMargin: mainPagePage.menuTopMargin
                leftMargin: mainPagePage.menuLeftMargin
                rightMargin: mainPagePage.menuRightMargin
                bottomMargin: mainPagePage.menuBottomMargin
            }
            readonly property int mobilePaneChats: 0
            readonly property int mobilePaneChat: 1
            readonly property int mobilePaneInfo: 2
            property int mobilePane: mobilePaneChats
            readonly property bool onlySavedChat: chats.count === 1 && contactsModel.isSaved(0)
            // Exposed so the root-level bottom nav bar (which overlays the whole
            // StackView) can tell when this page is showing the chats list.
            readonly property bool atChatsList: mobilePane === mobilePaneChats
            readonly property bool conversationVisible: mobilePane === mobilePaneChat && chats.currentIndex >= 0
            property var mobileNavigationHistory: []
            property string homeServerAddress: Settings.getTextSetting("serverAddress", "")
            property bool homeServerConnected: false
            // Home-server lifecycle phase (see ConnectionManager::connectionPhase):
            // 0 not connected · 2 authenticating · 3 synchronizing · 4 ready.
            property int homeServerPhase: 0

            function refreshHomeServerStatus() {
                homeServerAddress = Settings.getTextSetting("serverAddress", "")
                homeServerPhase = homeServerAddress.length > 0
                    ? connections.connectionPhase(homeServerAddress) : 0
                // Green the moment we're authenticated (phase >= 3), i.e. before
                // the offline backlog has finished draining.
                homeServerConnected = homeServerPhase >= 3
            }

            Component.onCompleted: {
                wallpaperPreferences.restore()
                glassPreferences.restore()
                chatScrollPreferences.restore()
                codePreferences.restore()
                secretPreviewPreferences.restore()
                voicePreferences.restore()
                mainWindow.smoothChatScrolling = Settings.getBoolSetting("smoothChatScrolling", false)
                mainWindow.accentIncomingMessages = Settings.getBoolSetting("accentIncomingMessages", false)
                mainWindow.useThemeCodeBackground = Settings.getBoolSetting("useThemeCodeBackground", true)
                refreshHomeServerStatus()
                UpdateManager.checkAutomatically()
            }

            Timer {
                interval: 6 * 60 * 60 * 1000
                repeat: true
                running: Qt.application.state === Qt.ApplicationActive
                onTriggered: UpdateManager.checkAutomatically()
            }

            Connections {
                target: Settings
                function onSettingChanged(settingName, value) {
                    if (settingName === "serverAddress")
                        mainPagePage.refreshHomeServerStatus()
                }
            }

            Connections {
                target: connections
                function onConnectionStatusChanged(serverId, status) {
                    if (serverId === mainPagePage.homeServerAddress)
                        mainPagePage.refreshHomeServerStatus()
                }

                // Handshake done -> green indicator + "Synchronizing…" title,
                // without waiting for the backlog to finish.
                function onAuthenticated(serverId) {
                    if (serverId === mainPagePage.homeServerAddress)
                        mainPagePage.refreshHomeServerStatus()
                }

                function onAuthChanged(serverId, success) {
                    if (serverId === mainPagePage.homeServerAddress)
                        mainPagePage.refreshHomeServerStatus()
                }
            }

            function openChat(index, server, pubkeyFingerprint, unread) {
                if (AppSession.locked) return
                const hadUnreadMessages = unread > 0 && !contactsModel.isSaved(index)
                replyDraft.clear()
                desktopAttachments.close()
                chats.currentIndex = index
                messageModel.loadFromDatabase(server, pubkeyFingerprint)
                mainChatContainer.followBottomAfterOpen()
                if (hadUnreadMessages) {
                    connections.sendReadedSignal(server, pubkeyFingerprint)
                    MainSignals.emitAllMessagesReaded(server, pubkeyFingerprint)
                    // Reading the chat: drop the message notification(s) from the
                    // tray so the user doesn't have to swipe them away by hand.
                    // Notifications carry no per-chat id (the push is E2E-blind)
                    // and all collapse into one tray entry, so this clears "the"
                    // message notification. A live incoming call is left alone.
                    if (Platform.isAndroid && AndroidSystemUi.available)
                        AndroidSystemUi.clearMessageNotifications()
                }
                if (isMobileLayout)
                    showChatPane(true)
            }

            function closeCurrentChat() {
                if (chats.currentIndex === -1)
                    return false

                replyDraft.clear()
                desktopAttachments.close()
                messageModel.closeCurrentChat()
                chats.currentIndex = -1
                return true
            }

            function setMobilePane(targetPane, rememberCurrent) {
                if (!isMobileLayout || targetPane === mobilePane)
                    return false

                let nextHistory = mobileNavigationHistory.slice()
                if (rememberCurrent)
                    nextHistory.push(mobilePane)

                mobileNavigationHistory = nextHistory
                mobilePane = targetPane
                return true
            }

            function resetMobileNavigation(targetPane) {
                mobileNavigationHistory = []
                mobilePane = targetPane
            }

            function canNavigateMobileBack() {
                if (!isMobileLayout)
                    return false

                return mobileNavigationHistory.length > 0 || mobilePane !== mobilePaneChats
            }

            // Dismiss chat popups before navigating away from the chat.
            function closeComposerPopupIfOpen() {
                if (chatActionDialog.visible) {
                    chatActionDialog.close()
                    return true
                }
                if (chatHeaderMenu.visible) {
                    chatHeaderMenu.close()
                    return true
                }
                if (reactionPicker.visible) {
                    reactionPicker.close()
                    return true
                }
                if (sharedMessageMenu.visible) {
                    sharedMessageMenu.close()
                    return true
                }
                if (emojiPicker.visible) {
                    emojiPicker.close()
                    return true
                }
                return false
            }

            function navigateMobileBack() {
                if (!isMobileLayout)
                    return false

                let nextHistory = mobileNavigationHistory.slice()
                while (nextHistory.length > 0) {
                    const previousPane = nextHistory.pop()
                    if (previousPane !== mobilePaneInfo || chats.currentIndex !== -1) {
                        if (previousPane !== mobilePaneChat || chats.currentIndex !== -1) {
                            if (previousPane === mobilePaneChats) {
                                closeCurrentChat()
                                mobileNavigationHistory = []
                            } else {
                                mobileNavigationHistory = nextHistory
                            }
                            mobilePane = previousPane
                            return true
                        }
                    }
                }

                if (mobilePane !== mobilePaneChats) {
                    closeCurrentChat()
                    mobileNavigationHistory = []
                    mobilePane = mobilePaneChats
                    return true
                }

                return false
            }

            function showChatsPane(rememberCurrent) {
                if (!isMobileLayout)
                    return

                closeCurrentChat()
                mobileNavigationHistory = []
                mobilePane = mobilePaneChats
            }

            function showChatPane(rememberCurrent) {
                if (chats.currentIndex !== -1)
                    setMobilePane(mobilePaneChat, rememberCurrent === undefined ? mobilePane !== mobilePaneChat : rememberCurrent)
            }

            function openContactAvatar() {
                const index = chats.currentIndex
                if (index < 0)
                    return

                const server = contactsModel.getServer(index)
                const key = contactsModel.getPubKeyFingerprint(index)
                if (!Account.hasContactAvatar(server, key))
                    return

                mainWindow.openMediaViewerList([{
                    url: Account.getContactAvatarSource(server, key),
                    title: contactsModel.getFirstName(index)
                }], 0)
            }

            readonly property var openContact: chats.currentItem?.contact ?? null
            property int avatarRevision: 0
            readonly property string ownAvatar: {
                const revision = avatarRevision
                return Account.hasAvatar("0") ? "image://avatars/0?t=" + revision : ""
            }
            Connections {
                target: Account
                function onAvatarChanged() { mainPagePage.avatarRevision++ }
            }
            readonly property bool savedChatOpen: !!openContact?.savedChat
            readonly property bool showVerification: !!openContact && !savedChatOpen
                && !openContact.revoked && !openContact.sessionVerified

            function openFingerprint() {
                const c = openContact
                if (!c || c.savedChat) return
                stack.push(sessionFingerprintPage, { fromServer: c.server, fromPubKey: c.pubkeyFingerprint })
            }
            function showInfoPane(rememberCurrent) {
                if (savedChatOpen) return
                if (chats.currentIndex !== -1)
                    setMobilePane(mobilePaneInfo, rememberCurrent === undefined ? mobilePane !== mobilePaneInfo : rememberCurrent)
            }

            Rectangle {
                anchors.fill: parent
                color: theme.background
                RowLayout {
                    id: chatColumns
                    anchors.fill: parent
                    spacing: 0
                    ColumnLayout { // sideBar
                        id: sideBar
                        visible: !mainPagePage.isMobileLayout || mainPagePage.mobilePane === mainPagePage.mobilePaneChats
                        readonly property bool fullWidth: mainPagePage.isMobileLayout || chats.count === 0
                        // Leave room for the first-contact prompt in narrow windows.
                        readonly property real paneWidth: mainPagePage.onlySavedChat
                            ? Math.min(mainPagePage.sideBarWidth, Math.max(250, chatColumns.width - 312))
                            : mainPagePage.sideBarWidth
                        Layout.preferredWidth: fullWidth ? parent.width : paneWidth
                        Layout.minimumWidth: fullWidth ? 0 : paneWidth
                        Layout.maximumWidth: fullWidth ? parent.width : paneWidth
                        Layout.preferredHeight: parent.height
                        Layout.maximumHeight: parent.height
                        Layout.alignment: Qt.AlignLeft
                        Rectangle {
                            Layout.fillWidth: true
                            visible: mainPagePage.isMobileLayout || AppSession.protectedProfile || chats.count > 0 || mainPagePage.homeServerPhase === 3
                            Layout.preferredHeight: Platform.isMobile ? 36 : 50
                            z: 350
                            color: theme.background
                            RowLayout {
                                anchors.fill: parent
                                anchors.margins: 0
                                spacing: 0
                                Text { // Left sidebar title: app name, or sync status while the backlog drains
                                    text: mainPagePage.homeServerPhase === 3
                                          ? qsTr("Synchronizing...") : qsTr("Patronus")
                                    Layout.alignment: Qt.AlignLeft | (Platform.isMobile ? Qt.AlignTop : Qt.AlignVCenter)
                                    Layout.leftMargin: 12
                                    color: theme.accent
                                    font.pixelSize: 25
                                    font.family: geologicaFont.name
                                    font.weight: Font.Medium
                                }                          

                                Rectangle {
                                    visible: Platform.isMobile
                                    Layout.alignment: Qt.AlignVCenter
                                    Layout.leftMargin: 10
                                    Layout.preferredWidth: 10
                                    Layout.preferredHeight: 10
                                    radius: 5
                                    antialiasing: true
                                    layer.enabled: true
                                    layer.smooth: true
                                    color: mainPagePage.homeServerConnected ? "transparent" : "#05FFFFFF"
                                    gradient: mainPagePage.homeServerConnected ? homeServerIndicatorGradientMobile : null

                                    Gradient {
                                        id: homeServerIndicatorGradientMobile
                                        orientation: Gradient.Horizontal
                                        GradientStop { position: 0.0; color: "#00c4dc" }
                                        GradientStop { position: 1.0; color: "#00ef96" }
                                    }
                                }

                                

                                Item {
                                    Layout.fillWidth: true
                                }
                                BottomButton {
                                    id: headerLock
                                    objectName: "headerLock"
                                    visible: AppSession.protectedProfile
                                    icon.source: "resources/secure.svg"
                                    icon.width: 18
                                    icon.height: 18
                                    icon.color: theme.accent
                                    Accessible.name: qsTr("Lock now")
                                    onClicked: if (!headerLockMenu.visible) AppSession.lock()
                                    onPressAndHold: headerLockMenu.open()
                                    TapHandler {
                                        enabled: Platform.isDesktop
                                        acceptedButtons: Qt.RightButton
                                        onTapped: headerLockMenu.open()
                                    }
                                    LockMenu {
                                        id: headerLockMenu
                                        backdrop: chatColumns
                                    }
                                }
                                BottomButton {
                                    id: chatsMenuButton
                                    visible: mainPagePage.isMobileLayout
                                    Layout.alignment: (Platform.isMobile ? Qt.AlignTop : Qt.AlignVCenter)
                                    Layout.preferredWidth: 44
                                    Layout.preferredHeight: 36
                                    icon.source: "resources/menu.svg"
                                    icon.color: theme.accent
                                    icon.width: 20
                                    icon.height: 20
                                    onClicked: {
                                        chatsHeaderMenu.x = Math.max(0, chatsMenuButton.x + chatsMenuButton.width - chatsHeaderMenu.width)
                                        chatsHeaderMenu.y = chatsMenuButton.y + chatsMenuButton.height
                                        chatsHeaderMenu.open()
                                    }
                                }
                                Rectangle {
                                    Layout.preferredWidth: 10
                                    Layout.fillHeight: true
                                    color: "transparent"
                                    visible: Platform.isMobile
                                }
                                ChatContextMenu {
                                    id: chatsHeaderMenu
                                    backdrop: chatColumns
                                    transformOrigin: Item.TopRight
                                    width: Math.max(160, rowsSize.width)
                                    component ChatsMenuItem: BubbleMenu.Entry {
                                        iconLeftMargin: 8
                                        extraLabelMargin: 8
                                    }
                                    ChatsMenuItem {
                                        text: qsTr("Updates")
                                        onTriggered: stack.push(updatesPage)
                                        iconSource: "resources/update.svg"
                                    }
                                    ChatsMenuItem {
                                        text: qsTr("Donate")
                                        onTriggered: stack.push(donatePage)
                                        iconSource: "resources/donate.svg"
                                    }
                                    ChatsMenuItem {
                                        text: qsTr("Troubleshooting")
                                        onTriggered: stack.push(troubleshootingPage)
                                        iconSource: "resources/internet.svg"
                                    }
                                    ChatsMenuItem {
                                        text: qsTr("I've been hacked")
                                        isRed: true
                                        onTriggered: stack.push(hackedPage)
                                        iconSource: "resources/hacker.svg"
                                    }
                                }
                            }
                        }
                        ListView { // chats list
                            id: chats
                            readonly property var dateLocale: Qt.locale(languageChanger.currentLocale)
                            property date today: new Date()
                            function refreshDay() {
                                const now = new Date()
                                today = now
                                const midnight = new Date(now.getFullYear(), now.getMonth(), now.getDate() + 1)
                                dayTimer.interval = midnight.getTime() - now.getTime()
                                dayTimer.restart()
                            }
                            Component.onCompleted: refreshDay()
                            Timer {
                                id: dayTimer
                                onTriggered: chats.refreshDay()
                            }
                            Connections {
                                target: Application
                                function onStateChanged() {
                                    if (Application.state === Qt.ApplicationActive)
                                        chats.refreshDay()
                                }
                            }
                            // Reserve the list's space during initial loading and model resets
                            // so the sidebar title stays at the top even with no rows.
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            readonly property int rowHeight: 72
                            readonly property int rowRadius: 18
                            readonly property bool showFirstContact: mainPagePage.isMobileLayout && mainPagePage.onlySavedChat
                            readonly property real overlayHeight: updatePill.visible
                                ? updatePill.height + updatePill.anchors.bottomMargin + 8
                                : mainPagePage.isMobileLayout ? bottomNavBar.occupiedHeight : 0
                            // The first-contact footer reserves this space itself so its
                            // caption clears the floating tabs even at positionViewAtEnd().
                            bottomMargin: showFirstContact ? 0 : overlayHeight
                                + (mainPagePage.isMobileLayout && !updatePill.visible ? 16 : 0)
                            model: contactsModel
                            footer: count === 0 ? null : showFirstContact ? firstContactFooter : addContactFooter
                            Component {
                                id: firstContactFooter
                                Item {
                                    width: chats.width
                                    height: Math.max(prompt.implicitHeight + 32 + chats.overlayHeight,
                                                     chats.height - chats.rowHeight)
                                    ColumnLayout {
                                        id: prompt
                                        anchors.centerIn: parent
                                        anchors.verticalCenterOffset: -chats.overlayHeight / 2
                                        width: Math.min(380, parent.width - 32)
                                        spacing: 16
                                        FirstContactActions {
                                            Layout.fillWidth: true
                                            headingSize: 21
                                        }
                                        FirstContactInvite {
                                            Layout.alignment: Qt.AlignHCenter
                                            active: prompt.visible && mainPagePage.homeServerConnected
                                            qrSize: Math.min(prompt.width, 272)
                                        }
                                    }
                                }
                            }
                            spacing: 6
                            currentIndex: -1
                            property Item draggedChat: null
                            property real dragTop: 0
                            moveDisplaced: Transition {
                                enabled: chats.draggedChat !== null
                                NumberAnimation { property: "y"; duration: 140; easing.type: Easing.OutCubic }
                            }
                            function revealCurrentChat() {
                                forceLayout()
                                positionViewAtBeginning()
                                if (currentIndex >= 0)
                                    positionViewAtIndex(currentIndex, ListView.Contain)
                            }
                            Connections {
                                target: contactsModel
                                property int selectionBeforeMove: -1
                                function onRowsAboutToBeMoved() {
                                    selectionBeforeMove = chats.currentIndex
                                }
                                function onContactMoved(from, to) {
                                    const cur = selectionBeforeMove
                                    let next = cur
                                    if (cur === from)
                                        next = to
                                    else if (from < to && cur > from && cur <= to)
                                        next = cur - 1
                                    else if (from > to && cur >= to && cur < from)
                                        next = cur + 1
                                    chats.forceLayout()
                                    chats.currentIndex = next
                                }
                            }
                            delegate: ItemDelegate {
                                id: chatDelegate
                                readonly property var contact: model
                                width: chats.width
                                leftInset: 3
                                rightInset: 3
                                height: chats.rowHeight
                                readonly property bool dragging: chats.draggedChat === chatDelegate
                                z: dragging ? 3 : 1
                                transform: Translate {
                                    y: chatDelegate.dragging ? chats.dragTop - chatDelegate.y : 0
                                }
                                readonly property bool selectedChat: chats.currentIndex === index
                                hoverEnabled: !mainPagePage.isMobileLayout
                                property bool serverConnected: server.length > 0 ? connections.isConnected(server) : false
                                background: ChatRowBackground {
                                    radius: chats.rowRadius
                                    dragging: chatDelegate.dragging
                                    visible: chatDelegate.selectedChat || chatDelegate.hovered || chatMouseArea.pressed
                                }
                                readonly property bool isPinned: model.pinned
                                ChatContextMenu { // menu for each chat in the list
                                    id: optionsMenu3
                                    parent: chatColumns
                                    backdrop: chatColumns
                                    // Identify the target by stable (server, pubkey)
                                    // rather than row index: a message can bump a
                                    // contact to the top while this menu is open,
                                    // shifting indices out from under it.
                                    property string contactServer: ""
                                    property string contactPubKey: ""
                                    BubbleMenu.Entry {
                                        text: model.pinned ? qsTr("Unpin chat") : qsTr("Pin chat")
                                        iconSource: "resources/pin.svg"
                                        onTriggered: {
                                            const pinning = !model.pinned
                                            contactsModel.togglePinned(optionsMenu3.contactServer, optionsMenu3.contactPubKey)
                                            if (pinning)
                                                Qt.callLater(chats.positionViewAtBeginning)
                                        }
                                    }
                                    BubbleMenu.Entry {
                                        offered: !model.savedChat
                                        text: model.notificationsMuted ? qsTr("Enable notifications") : qsTr("Mute notifications")
                                        iconSource: model.notificationsMuted ? "resources/bell.svg" : "resources/bell-off.svg"
                                        onTriggered: contactsModel.setNotificationsMuted(optionsMenu3.contactServer,
                                            optionsMenu3.contactPubKey, !model.notificationsMuted)
                                    }
                                    BubbleMenu.Entry {
                                        offered: !model.savedChat
                                        text: qsTr("Remove")
                                        onTriggered: {
                                            if (optionsMenu3.contactPubKey.length === 0)
                                                return

                                            MainSignals.emitContactRemove(
                                                optionsMenu3.contactServer,
                                                optionsMenu3.contactPubKey
                                            )
                                        }
                                        isRed: true
                                        iconSource: "resources/remove.svg"
                                    }
                                }
                                MouseArea { // chatMouseArea
                                    id: chatMouseArea
                                    anchors.fill: parent
                                    property real grabY: 0
                                    property real pointerY: 0
                                    property bool held: false
                                    property bool reordering: false
                                    cursorShape: chatDelegate.dragging ? Qt.ClosedHandCursor : Qt.PointingHandCursor
                                    acceptedButtons: Qt.RightButton | Qt.LeftButton
                                    pressAndHoldInterval: mainPagePage.isMobileLayout
                                        ? mainPagePage.menuHoldMs : Qt.styleHints.mousePressAndHoldInterval
                                    preventStealing: model.pinned && (!mainPagePage.isMobileLayout || held)
                                    onPressed: (mouse) => {
                                        held = false
                                        grabY = mouse.y
                                        reordering = false
                                    }
                                    onPressAndHold: (mouse) => {
                                        if (mainPagePage.isMobileLayout && mouse.button === Qt.LeftButton) {
                                            held = true
                                            openChatMenu(mouse)
                                        } else {
                                            mouse.accepted = false
                                        }
                                    }
                                    function openChatMenu(mouse) {
                                        optionsMenu3.contactServer = server
                                        optionsMenu3.contactPubKey = pubkeyFingerprint
                                        const point = mapToItem(chatColumns, mouse.x, mouse.y)
                                        optionsMenu3.popup(point.x, point.y)
                                    }
                                    function placeDraggedChat() {
                                        const pitch = chatDelegate.height + chats.spacing
                                        const firstY = chats.originY
                                        const last = contactsModel.pinnedCount() - 1
                                        if (last < 0) return
                                        chats.dragTop = Math.max(firstY, Math.min(firstY + last * pitch,
                                            chats.contentY + pointerY - grabY))
                                        const to = Math.round((chats.dragTop - firstY) / pitch)
                                        if (to !== index)
                                            contactsModel.movePinned(server, pubkeyFingerprint, to)
                                    }
                                    function trackPointer(mouse) {
                                        if (!model.pinned || (mainPagePage.isMobileLayout && !held)) return
                                        pointerY = mapToItem(chats, mouse.x, mouse.y).y
                                        if (!reordering) {
                                            if (Math.abs(mouse.y - grabY) < Qt.styleHints.startDragDistance) return
                                            reordering = true
                                            if (optionsMenu3.visible) optionsMenu3.close()
                                            chats.dragTop = chatDelegate.y
                                            chats.draggedChat = chatDelegate
                                        }
                                        placeDraggedChat()
                                    }
                                    Timer {
                                        interval: 20
                                        repeat: true
                                        running: chatDelegate.dragging && (chatMouseArea.pointerY < 28
                                            || chatMouseArea.pointerY > chats.height - 28)
                                        onTriggered: {
                                            const bottom = Math.min(chats.contentHeight - chats.height + chats.bottomMargin,
                                                contactsModel.pinnedCount() * (chatDelegate.height + chats.spacing) - chats.height)
                                            const step = chatMouseArea.pointerY < 28 ? -10 : 10
                                            const next = chats.originY + Math.max(0, Math.min(bottom, chats.contentY - chats.originY + step))
                                            if (next !== chats.contentY) {
                                                chats.contentY = next
                                                chatMouseArea.placeDraggedChat()
                                            }
                                        }
                                    }
                                    onPositionChanged: (mouse) => {
                                        if (pressedButtons & Qt.LeftButton)
                                            trackPointer(mouse)
                                    }
                                    onReleased: (mouse) => {
                                        if (mouse.button === Qt.LeftButton) trackPointer(mouse)
                                        if (chatDelegate.dragging) chats.draggedChat = null
                                    }
                                    onCanceled: {
                                        held = false
                                        if (chatDelegate.dragging) chats.draggedChat = null
                                    }
                                    onClicked: (mouse) => {
                                        if (held || reordering) return
                                        if (mouse.button === Qt.RightButton) {
                                            openChatMenu(mouse)
                                            return;
                                        } else if (mouse.button == Qt.LeftButton) {
                                            mainPagePage.openChat(index, server, pubkeyFingerprint, unread)
                                        }
                                    }
                                }
                                RowLayout {
                                    anchors.fill: parent
                                    anchors.verticalCenter: parent.verticalCenter
                                    anchors.leftMargin: 10
                                    anchors.rightMargin: 10
                                    spacing: 10
                                    AvatarBackground { // avatar
                                        id: avatarContainer
                                        Layout.preferredWidth: 52
                                        Layout.preferredHeight: 52
                                        Layout.alignment: Qt.AlignVCenter
                                        showGradient: avatarLetter.visible
                                        color: theme.minimumAccent
                                        layer.enabled: true
                                        ColorImage {
                                            visible: model.savedChat
                                            anchors.centerIn: parent
                                            width: 26
                                            height: width
                                            source: "resources/bookmark.svg"
                                            accentColor: theme.accent
                                        }
                                        Text { // avatar letter
                                            id: avatarLetter
                                            anchors.centerIn: parent
                                            text: avatar
                                            font.pixelSize: 28
                                            font.family: geologicaFont.name
                                            color: theme.accent
                                            // Bound to the reactive `avatarSource` model role (not the
                                            // one-shot Account.hasContactAvatar() call) so it flips off
                                            // the moment a freshly-added contact's avatar arrives —
                                            // updateContact() sets avatarSource to an image://avatars/
                                            // URL and emits dataChanged, re-evaluating this.
                                            visible: !avatarSource.startsWith("image://avatars/")
                                        }
                                        Image { // avatar image
                                            id: avatarImg
                                            anchors.fill: parent
                                            visible: false
                                            source: avatarSource.startsWith("image://avatars/") ? avatarSource : ""
                                            mipmap: true
                                            fillMode: Image.PreserveAspectCrop
                                            smooth: true
                                            antialiasing: true
                                            layer.enabled: true
                                            layer.smooth: true
                                        }
                                        Connections { // !
                                            target: connections
                                            function onContactAvatarChanged(updatedServerId, updatedPubKeyFingerprint) {
                                                if (updatedServerId === server && updatedPubKeyFingerprint === pubkeyFingerprint) {
                                                    avatarImg.source = Account.getContactAvatarSource(server, pubkeyFingerprint) + "?t=" + Date.now();
                                                }
                                            }
                                        }
                                        Rectangle { // avatar mask
                                            id: mask
                                            anchors.fill: parent
                                            radius: avatarContainer.radius
                                            visible: false
                                            layer.enabled: true
                                            layer.smooth: true
                                        }
                                        MultiEffect { // avatar circle effect
                                            anchors.fill: parent
                                            source: avatarImg
                                            maskEnabled: true
                                            maskSource: mask
                                            // See avatarLetter above: reactive `avatarSource` role so the
                                            // masked image appears as soon as the avatar is received.
                                            visible: avatarSource.startsWith("image://avatars/")
                                            smooth: true
                                            antialiasing: true
                                            maskSpreadAtMin: 1.0
                                            maskThresholdMin: 0.6
                                        }
                                        Rectangle {
                                            visible: !model.savedChat && (isOnline || !serverConnected)
                                            width: 14
                                            height: 14
                                            radius: 7
                                            antialiasing: true
                                            // Online reuses the server-connection dot's
                                            // cyan→green gradient; offline stays red.
                                            color: isOnline ? "transparent" : theme.redAccent
                                            gradient: isOnline ? onlineDotGradient : null
                                            border.color: theme.background
                                            border.width: 2
                                            anchors.right: parent.right
                                            anchors.bottom: parent.bottom
                                            Gradient {
                                                id: onlineDotGradient
                                                orientation: Gradient.Horizontal
                                                GradientStop { position: 0.0; color: "#00c4dc" }
                                                GradientStop { position: 1.0; color: "#00ef96" }
                                            }
                                        }
                                        Connections {
                                            target: connections
                                            function onConnectionStatusChanged(serverId, status) {
                                                if (serverId === server) {
                                                    chatDelegate.serverConnected = connections.isConnected(server)
                                                }
                                            }
                                        }
                                    } // avatar
                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        Layout.alignment: Qt.AlignVCenter
                                        Layout.margins: 2
                                        spacing: 2
                                        // No clip here: it would cut the unique name's glow at the
                                        // avatar side. Children still elide, so nothing overflows.
                                        RowLayout {
                                            Layout.fillWidth: true
                                            spacing: 5
                                            StyledName { // firstname + lastname
                                                Layout.minimumWidth: 0
                                                Layout.maximumWidth: Math.ceil(implicitWidth) + 1
                                                firstName: model.firstName
                                                lastName: model.lastName
                                                styleCss: model.nameStyle
                                                fallbackColor: theme.halfAccent
                                                pixelSize: 14
                                                fontFamily: "Roboto"
                                                fontWeight: Font.Medium
                                                Layout.fillWidth: true
                                                Layout.preferredHeight: implicitHeight
                                                elide: Text.ElideRight
                                            }
                                            UnverifiedLock {
                                                objectName: "listVerificationLock"
                                                visible: !model.savedChat && !model.revoked && !model.sessionVerified
                                            }
                                            Item { Layout.fillWidth: true }
                                            Rectangle { // HACKED badge - contact's key was revoked as compromised
                                                visible: model.revoked === true
                                                Layout.alignment: Qt.AlignVCenter
                                                Layout.preferredHeight: 15
                                                Layout.preferredWidth: hackedBadgeText.implicitWidth + 10
                                                radius: 3
                                                color: theme.redAccent
                                                Text {
                                                    id: hackedBadgeText
                                                    anchors.centerIn: parent
                                                    text: qsTr("HACKED")
                                                    color: theme.background
                                                    font.pixelSize: 9
                                                    font.family: "Roboto"
                                                    font.weight: Font.Bold
                                                }
                                            }
                                            RowLayout {
                                                spacing: 3
                                                opacity: chatDelegate.selectedChat ? 1 : 0.6
                                                visible: model.lastActivity > 0
                                                ControlsImpl.IconImage {
                                                    visible: model.lastMessageOwn
                                                    Layout.preferredWidth: 14
                                                    Layout.preferredHeight: 14
                                                    source: MessageDisplay.statusIcon(model.sended, model.received, model.readed)
                                                    sourceSize: Qt.size(48, 48)
                                                    smooth: true
                                                    mipmap: true
                                                    color: theme.halfAccent
                                                }
                                                Text {
                                                    text: MessageDisplay.chatDate(model.lastActivity, chats.today, chats.dateLocale, qsTr("Yesterday"))
                                                    color: theme.halfAccent
                                                    font.pixelSize: 10
                                                    font.family: "Roboto"
                                                    font.weight: Font.Normal
                                                }
                                            }
                                        }
                                        RowLayout {
                                            id: previewRow
                                            Layout.fillWidth: true
                                            // Reserve two lines in every contact row so the name stays fixed.
                                            readonly property int slotHeight: 32
                                            Layout.minimumHeight: slotHeight
                                            Layout.preferredHeight: slotHeight
                                            Layout.maximumHeight: slotHeight
                                            readonly property string preview: mainWindow.callStatusText(lastMessage)
                                            readonly property var emotes: Emotes.previewLayout(preview, 12, Fonts, model.lastMessageFormats)
                                            Loader {
                                                Layout.fillWidth: true
                                                Layout.minimumWidth: 0
                                                Layout.fillHeight: true
                                                active: !!previewRow.emotes.html
                                                visible: active
                                                sourceComponent: Component {
                                                    EmoteText {
                                                        content: previewRow.emotes
                                                        pixelSize: 12
                                                        singleLine: true
                                                        color: theme.halfAccent
                                                        opacity: chatDelegate.selectedChat ? 1 : 0.6
                                                        playing: visible && Application.state === Qt.ApplicationActive && !mainPagePage.keyboardInMotion
                                                                 && chatDelegate.y + chatDelegate.height > chats.contentY
                                                                 && chatDelegate.y < chats.contentY + chats.height
                                                        Accessible.role: Accessible.StaticText
                                                        Accessible.name: previewRow.preview
                                                    }
                                                }
                                            }
                                            Text { // last message
                                                visible: !previewRow.emotes.html
                                                text: previewRow.preview
                                                color: theme.halfAccent
                                                font: Fonts.emoji("Roboto", 12, Font.Normal)
                                                Layout.fillWidth: true
                                                Layout.fillHeight: true
                                                verticalAlignment: Text.AlignTop
                                                elide: Text.ElideRight
                                                wrapMode: Text.WordWrap
                                                maximumLineCount: 2
                                                opacity: chatDelegate.selectedChat ? 1 : 0.6
                                                lineHeight: 0.9
                                            }
                                            ControlsImpl.IconImage {
                                                visible: chatDelegate.isPinned
                                                Layout.preferredWidth: 16
                                                Layout.preferredHeight: 16
                                                source: "resources/pin-solid.svg"
                                                sourceSize: Qt.size(64, 64)
                                                smooth: true
                                                mipmap: true
                                                color: theme.halfAccent
                                            }
                                            Rectangle { // unread messages counter
                                                Layout.alignment: Qt.AlignRight | Qt.AlignBottom
                                                Layout.preferredWidth: 18
                                                Layout.preferredHeight: 18
                                                visible: unread > 0
                                                radius: width / 2
                                                color: theme.accent
                                                Text {
                                                    anchors.fill: parent
                                                    anchors.centerIn: parent
                                                    horizontalAlignment: Text.AlignHCenter
                                                    verticalAlignment: Text.AlignVCenter
                                                    text: unread > 99 ? "99+" : unread
                                                    color: theme.background
                                                    font.pixelSize: 9
                                                    font.family: "Roboto"
                                                    font.weight: Font.Medium
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                            readonly property Component addContactFooter: ItemDelegate {
                                id: addContactRow
                                hoverEnabled: !mainPagePage.isMobileLayout
                                width: chats.width
                                leftInset: 3
                                rightInset: 3
                                height: chats.rowHeight + chats.spacing
                                topInset: chats.spacing
                                background: ChatRowBackground {
                                    radius: chats.rowRadius
                                    visible: addContactRow.hovered || addContactRow.pressed
                                }
                                HoverHandler {
                                    cursorShape: Qt.PointingHandCursor
                                }
                                onClicked: stack.push(addContactPage)
                                RowLayout {
                                    anchors.fill: parent
                                    anchors.topMargin: chats.spacing
                                    anchors.leftMargin: 10
                                    anchors.rightMargin: 10
                                    spacing: 10
                                    AvatarBackground {
                                        Layout.preferredWidth: 52
                                        Layout.preferredHeight: 52
                                        Layout.alignment: Qt.AlignVCenter
                                        showGradient: true
                                        color: theme.minimumAccent
                                        layer.enabled: true
                                        ColorImage {
                                            anchors.centerIn: parent
                                            width: 24
                                            height: 24
                                            source: "resources/add_contact.svg"
                                            accentColor: theme.accent
                                        }
                                    }
                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        Layout.fillHeight: true
                                        Layout.alignment: Qt.AlignVCenter
                                        Layout.margins: 2
                                        spacing: 2
                                        clip: true
                                        Text {
                                            text: qsTr("Add contact")
                                            color: theme.halfAccent
                                            font.pixelSize: 14
                                            font.family: "Roboto"
                                            font.weight: Font.Medium
                                            Layout.fillWidth: true
                                            elide: Text.ElideRight
                                        }
                                        Text {
                                            // Qt drops a trailing empty line unless it contains a glyph.
                                            text: qsTr("Start a new conversation") + "\n\u200b"
                                            color: theme.halfAccent
                                            font.pixelSize: 12
                                            font.family: "Roboto"
                                            font.weight: Font.Normal
                                            Layout.fillWidth: true
                                            elide: Text.ElideRight
                                            wrapMode: Text.WordWrap
                                            maximumLineCount: 2
                                            lineHeight: 0.9
                                            opacity: 0.6
                                        }
                                    }
                                }
                            }
                            ScrollBar.vertical: ScrollBar {
                                policy: ScrollBar.AsNeeded
                                visible: chats.contentHeight + chats.bottomMargin > chats.height
                                width: 6
                                minimumSize: 0.1
                                interactive: true
                                contentItem: Rectangle {
                                    radius: 5
                                    color: theme.accent
                                    opacity: 0.13
                                }
                                background: Rectangle {
                                    radius: 0
                                    color: "transparent"
                                    opacity: 0.1
                                }
                            }
                        }
                        Connections {
                            target: MainSignals
                            function onContactRemovedLocally(server, peer) {
                                // The list may already have selected a different row.
                                if (!messageModel.isCurrentChat(server, peer)) return
                                if (messageModel.indexOfMessageId(voiceMessageManager.playingMessageId) >= 0)
                                    voiceMessageManager.stopPlayback()
                                if (!mainPagePage.closeCurrentChat()) messageModel.closeCurrentChat()
                                if (mainPagePage.isMobileLayout)
                                    mainPagePage.resetMobileNavigation(mainPagePage.mobilePaneChats)
                            }
                        }
                        Connections {
                            target: chats
                            function onCurrentIndexChanged() {
                                if (mainPagePage.isMobileLayout && chats.currentIndex === -1)
                                    mainPagePage.resetMobileNavigation(mainPagePage.mobilePaneChats)
                            }
                        }
                    } // sideBar
                    Item { // sideBarResizer
                        id: sideBarResizer
                        visible: !sideBar.fullWidth
                        Layout.preferredWidth: visible ? 2 : 0
                        Layout.minimumWidth: visible ? 2 : 0
                        Layout.maximumWidth: visible ? 2 : 0
                        Layout.fillHeight: true
                        Layout.alignment: Qt.AlignRight
                        ChatPaneDivider { anchors.centerIn: parent }
                        MouseArea {
                            cursorShape: Qt.SizeHorCursor
                            height: parent.height
                            anchors.centerIn: parent
                            preventStealing: true
                            width: pressed ? 2000 : parent.width
                            property real startX
                            property real startWidth
                            onPressed: {
                                startX = mapToItem(null, mouse.x, 0). x
                                startWidth = sideBar.width
                            }
                            onPositionChanged: {
                                var mouseX = mapToItem(null, mouse.x, 0).x
                                let newWidth = startWidth + (mouseX - startX)
                                newWidth = Math.max(250, Math.min(600, newWidth))
                                mainPagePage.sideBarWidth = newWidth
                            }
                        }
                    }
                    Flickable {
                        id: emptyChats
                        visible: !sideBar.fullWidth && chats.currentIndex === -1
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        clip: true
                        contentWidth: width
                        contentHeight: emptyContent.visible ? Math.max(height, emptyContent.implicitHeight + 32) : height
                        interactive: contentHeight > height
                        boundsBehavior: Flickable.StopAtBounds

                        GridLayout {
                            id: emptyContent
                            visible: mainPagePage.onlySavedChat
                            readonly property bool wide: emptyChats.width >= 680
                            anchors.horizontalCenter: parent.horizontalCenter
                            y: (emptyChats.contentHeight - height) / 2
                            width: Math.min(wide && qrChoice.visible ? 808 : 360, Math.max(0, emptyChats.width - 48))
                            columns: wide && qrChoice.visible ? 3 : 1
                            columnSpacing: wide ? 32 : 0
                            rowSpacing: wide ? 0 : 16

                            FirstContactInvite {
                                id: qrChoice
                                active: emptyContent.visible && mainPagePage.homeServerConnected
                                qrSize: Math.min(emptyContent.width, emptyContent.wide ? 272 : 184)
                                Layout.column: 0
                                Layout.row: emptyContent.wide ? 0 : 2
                                Layout.alignment: Qt.AlignVCenter
                                Layout.fillWidth: true
                                Layout.preferredWidth: 280
                            }

                            Item {
                                id: choiceDivider
                                opacity: 0.72
                                visible: qrChoice.visible
                                Layout.column: emptyContent.wide ? 1 : 0
                                Layout.row: emptyContent.wide ? 0 : 1
                                Layout.alignment: Qt.AlignCenter
                                Layout.preferredWidth: emptyContent.wide ? orLabel.implicitWidth + 12 : Math.min(emptyContent.width, 244)
                                Layout.preferredHeight: emptyContent.wide ? 200 : orLabel.implicitHeight
                                Text {
                                    id: orLabel
                                    anchors.centerIn: parent
                                    text: qsTr("OR")
                                    color: theme.accent
                                    font.family: geologicaFont.name
                                    font.pixelSize: 13
                                    font.weight: Font.DemiBold
                                }
                                Repeater {
                                    model: 2
                                    Rectangle {
                                        required property int index
                                        readonly property bool vertical: emptyContent.wide
                                        width: vertical ? 1 : Math.max(0, orLabel.x - 12)
                                        height: vertical ? Math.max(0, orLabel.y - 12) : 1
                                        x: vertical ? Math.floor(choiceDivider.width / 2) : index * (choiceDivider.width - width)
                                        y: vertical ? index * (choiceDivider.height - height) : Math.floor(choiceDivider.height / 2)
                                        color: Qt.alpha(theme.accent, 0.16)
                                    }
                                }
                            }

                            FirstContactActions {
                                Layout.column: emptyContent.wide && qrChoice.visible ? 2 : 0
                                Layout.row: 0
                                Layout.fillWidth: true
                                Layout.minimumWidth: 0
                                Layout.preferredWidth: 356
                                Layout.alignment: Qt.AlignCenter
                                headingSize: emptyContent.wide ? 34 : 27
                            }
                        }
                    }
                    Item { // mainChatContainer
                        id: mainChatContainer
                        readonly property bool floatingPanels: mainPagePage.isMobileLayout || !glassPreferences.docked
                        // During an IME transition, keep a full-size list and move its
                        // visible end with the composer. Commit its viewport at rest.
                        readonly property real chatInset: stack.chatHandlesInsets ? stack.inputInset : 0
                        readonly property real visibleChatHeight: legacyPan.running ? legacyPanHeight : height - chatInset
                        readonly property real listLayoutHeight: legacyPan.running ? legacyLayoutHeight
                            : stack.chatHandlesInsets && AndroidSystemUi.keyboardAnimating ? height : height - chatInset

                        property real previousHeight: 0
                        property real previousWidth: 0
                        property real legacyLayoutHeight: 0
                        property real legacyPanHeight: 0
                        onHeightChanged: {
                            // Android 9–10 resizes the window in one step. Interpolate
                            // the displacement locally between those measured sizes.
                            if (Platform.isAndroid && !AndroidSystemUi.animatedKeyboardInsets
                                    && visible && mainPagePage.conversationVisible && width === previousWidth
                                    && previousHeight > 0 && Math.abs(height - previousHeight) > 48) {
                                const start = legacyPan.running ? legacyPanHeight : previousHeight
                                legacyPan.stop()
                                legacyLayoutHeight = Math.max(height, previousHeight, start)
                                legacyPan.from = start
                                legacyPan.to = height
                                legacyPan.start()
                            } else {
                                legacyPan.stop()
                            }
                            previousWidth = width
                            previousHeight = height
                        }
                        NumberAnimation {
                            id: legacyPan
                            target: mainChatContainer
                            property: "legacyPanHeight"
                            duration: 250
                            easing.type: Easing.OutCubic
                        }
                        readonly property int desktopContentInset: mainPagePage.isMobileLayout ? 0 : 10
                        property bool pendingScrollToBottom: false
                        property bool autoFollowBottom: false
                        property int scrollToBottomAttemptsRemaining: 0
                        // True when the open contact's key was revoked ("HACKED"): the
                        // message input is replaced with a notice and sending is disabled.
                        property bool currentContactRevoked: false
                        function refreshCurrentContactRevoked() {
                            currentContactRevoked = chats.currentIndex >= 0
                                ? contactsModel.getRevoked(chats.currentIndex)
                                : false
                        }
                        Connections {
                            target: chats
                            function onCurrentIndexChanged() {
                                mainChatContainer.refreshCurrentContactRevoked()
                            }
                        }
                        Connections {
                            target: MainSignals
                            function onIdentityRevocationReceived(serverId, contactPubKey) {
                                if (chats.currentIndex >= 0
                                    && serverId === contactsModel.getServer(chats.currentIndex)
                                    && contactPubKey === contactsModel.getPubKeyFingerprint(chats.currentIndex))
                                    mainChatContainer.currentContactRevoked = true
                            }
                        }
                        function performScrollToBottom() {
                            messagesList.forceLayout()
                            messagesList.positionViewAtEnd()
                        }
                        function followBottomAfterOpen() {
                            messagesList.scrollingTowardEnd = false
                            autoFollowBottom = true
                            scheduleScrollToBottom()
                        }
                        function stopFollowingBottom() {
                            autoFollowBottom = false
                            pendingScrollToBottom = false
                            scrollToBottomAttemptsRemaining = 0
                            scrollToBottomTimer.stop()
                        }
                        function followBottomIfNeeded() {
                            Qt.callLater(mainChatContainer.alignAfterResize)
                        }
                        function alignAfterResize() {
                            if (!visible || !autoFollowBottom || messagesList.height <= 0 || !messagesList.count)
                                return
                            if (pendingScrollToBottom)
                                tryScrollToBottom()
                            else if (!messagesList.atYEnd)
                                messagesList.positionViewAtEnd()
                        }
                        function tryScrollToBottom() {
                            if (!pendingScrollToBottom || !visible || messagesList.height <= 0 || messagesList.count <= 0)
                                return

                            performScrollToBottom()

                            if (messagesList.atYEnd) {
                                pendingScrollToBottom = false
                                scrollToBottomAttemptsRemaining = 0
                                scrollToBottomTimer.stop()
                                return
                            }

                            if (scrollToBottomAttemptsRemaining <= 0) {
                                pendingScrollToBottom = false
                                scrollToBottomTimer.stop()
                                performScrollToBottom()
                                return
                            }

                            scrollToBottomAttemptsRemaining -= 1
                            if (!scrollToBottomTimer.running)
                                scrollToBottomTimer.start()
                        }
                        function scheduleScrollToBottom() {
                            pendingScrollToBottom = true
                            if (scrollToBottomAttemptsRemaining <= 0)
                                scrollToBottomAttemptsRemaining = 48
                            tryScrollToBottom()
                        }
                        Timer {
                            id: scrollToBottomTimer
                            interval: 16
                            repeat: true
                            running: false
                            onTriggered: mainChatContainer.tryScrollToBottom()
                        }
                        // The wallpaper reaches the system bars while the message viewport stays inset.
                        readonly property real wallpaperTopExtension: mainWindow.wallpaperBehindSystemBars
                            ? stack.anchors.topMargin : 0
                        // When the stack shrinks for the emoji panel, keep the wallpaper
                        // behind it. With in-chat insets the wallpaper is already full height.
                        readonly property real wallpaperBottomExtension:
                            (mainWindow.wallpaperBehindSystemBars ? mainWindow.safeBottomInset : 0)
                            + (stack.chatHandlesInsets ? 0 : mainWindow.emojiPanelHeight)
                        clip: wallpaperTopExtension === 0 && wallpaperBottomExtension === 0
                        visible: chats.currentIndex !== -1 && (!mainPagePage.isMobileLayout || mainPagePage.mobilePane === mainPagePage.mobilePaneChat)
                        onVisibleChanged: {
                            if (visible)
                                tryScrollToBottom()
                            else
                                scrollToBottomTimer.stop()
                        }
                        Layout.preferredWidth: mainPagePage.isMobileLayout ? parent.width : parent.width * 0.5
                        Layout.fillHeight: true
                        Layout.fillWidth: true
                        Layout.alignment: Qt.AlignRight

                        Item {
                            id: pinPanel
                            anchors.top: chatHeaderRect.bottom
                            anchors.left: parent.left
                            anchors.right: parent.right
                            readonly property var livePins: messageModel.pinnedMessages
                            readonly property bool opened: livePins.length > 0
                            // Keep the last preview intact while it slides behind the header.
                            property var pins: []
                            onLivePinsChanged: if (livePins.length || !height) pins = livePins
                            onHeightChanged: if (!height && !opened) pins = []
                            property int current: -1
                            onPinsChanged: current = pins.length - 1
                            readonly property var pin: pins[current] ?? null
                            clip: true
                            visible: height > 0 && !!pin
                            enabled: opened
                            height: opened ? pinHeader.height + (pinHeader.floating ? 6 : 0) : 0
                            Behavior on height {
                                NumberAnimation { duration: 220; easing.type: Easing.OutCubic }
                            }

                            WallpaperGlass {
                                anchors.fill: pinHeader
                                visible: glassPreferences.active
                                preferences: glassPreferences
                                backdropItem: messagesContainer
                                cornerRadius: pinHeader.radius
                                sampleOrigin: Qt.point(pinPanel.x + x, pinPanel.y + y)
                                backdrop: theme.background
                            }
                            GlassChatHeader {
                                id: pinHeader
                                floating: chatHeaderRect.floating
                                height: 48
                                anchors.topMargin: pinPanel.height - height
                                RowLayout {
                                    anchors.fill: parent
                                    anchors.leftMargin: pinHeader.floating ? 18 : 12
                                    anchors.rightMargin: anchors.leftMargin
                                    spacing: 9
                                    Column {
                                        spacing: 2
                                        Repeater {
                                            model: Math.min(pinPanel.pins.length, 5)
                                            Rectangle {
                                                required property int index
                                                width: 3
                                                radius: 1.5
                                                height: 36 / Math.min(5, pinPanel.pins.length) - 2
                                                color: theme.accent
                                                opacity: index === Math.min(4, pinPanel.pins.length - 1 - pinPanel.current) ? 1 : 0.25
                                            }
                                        }
                                    }
                                    Image {
                                        visible: !!pinPanel.pin?.thumbnail
                                        Layout.preferredWidth: 32
                                        Layout.preferredHeight: 32
                                        source: visible ? fileTransferManager.localFileUrl(pinPanel.pin.thumbnail) : ""
                                        cache: false
                                        sourceSize: Qt.size(96, 96)
                                        asynchronous: true
                                        fillMode: Image.PreserveAspectCrop
                                        clip: true
                                    }
                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        Layout.minimumWidth: 0
                                        spacing: 2
                                        Text {
                                            Layout.fillWidth: true
                                            text: pinPanel.pins.length > 1
                                                ? qsTr("Pinned message #%1").arg(pinPanel.current + 1)
                                                : qsTr("Pinned message")
                                            font.family: geologicaFont.name
                                            font.pixelSize: 13
                                            font.weight: Font.Medium
                                            elide: Text.ElideRight
                                            color: theme.accent
                                        }
                                        RowLayout {
                                            Layout.fillWidth: true
                                            spacing: 4
                                            ColorImage {
                                                visible: pinPanel.pin?.kind === "file"
                                                Layout.preferredWidth: 13
                                                Layout.preferredHeight: 13
                                                source: mainWindow.fileTypeIcon(pinPanel.pin?.text ?? "")
                                                accentColor: theme.halfAccent
                                            }
                                            ReplyPreview {
                                                Layout.fillWidth: true
                                                Layout.minimumWidth: 0
                                                Layout.preferredHeight: 16
                                                active: !!pinPanel.pin
                                                label: mainWindow.pinLabel(pinPanel.pin)
                                                formats: []
                                                foreground: theme.halfAccent
                                                animate: !mainPagePage.keyboardInMotion
                                            }
                                        }
                                    }
                                    ColorImage {
                                        Layout.preferredWidth: 16
                                        Layout.preferredHeight: 16
                                        source: "resources/pin-solid.svg"
                                        accentColor: theme.halfAccent
                                    }
                                }
                                MouseArea {
                                    anchors.fill: parent
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        if (!pinPanel.pin) return
                                        messagesList.jumpToRepliedMid(pinPanel.pin.mid)
                                        pinPanel.current = (pinPanel.current + pinPanel.pins.length - 1) % pinPanel.pins.length
                                    }
                                }
                            }
                        }
                        // Keep the verification prompt between the pins and the voice player.
                        Item {
                            id: verificationPanel
                            objectName: "verificationPanel"
                            anchors.top: pinPanel.bottom
                            anchors.left: parent.left
                            anchors.right: parent.right
                            readonly property bool opened: mainPagePage.showVerification
                            readonly property bool compact: width < verificationLabel.implicitWidth + verificationActions.implicitWidth + 70
                            readonly property string code: mainPagePage.openContact?.sessionFingerprint ?? ""
                            property bool failed: false
                            onCodeChanged: failed = false
                            clip: true
                            height: opened ? verificationHeader.height + (verificationHeader.floating ? 6 : 0) : 0
                            visible: height > 0
                            enabled: opened
                            Behavior on height {
                                NumberAnimation { duration: 180; easing.type: Easing.OutCubic }
                            }
                            WallpaperGlass {
                                anchors.fill: verificationHeader
                                visible: verificationPanel.visible && glassPreferences.active
                                preferences: glassPreferences
                                backdropItem: messagesContainer
                                cornerRadius: verificationHeader.radius
                                sampleOrigin: Qt.point(verificationPanel.x + x, verificationPanel.y + y)
                                backdrop: theme.background
                            }
                            GlassChatHeader {
                                id: verificationHeader
                                floating: chatHeaderRect.floating
                                height: verificationPanel.compact ? 76 : 48
                                radius: floating ? 24 : 0
                                anchors.topMargin: verificationPanel.height - height
                                Row {
                                    x: verificationPanel.compact ? (parent.width - width) / 2
                                                                 : verificationHeader.floating ? 18 : 12
                                    anchors.verticalCenter: parent.verticalCenter
                                    anchors.verticalCenterOffset: verificationPanel.compact ? -19 : 0
                                    spacing: 8
                                    Rectangle {
                                        anchors.verticalCenter: parent.verticalCenter
                                        visible: !verificationPanel.compact
                                        width: 3
                                        height: 24
                                        radius: 1.5
                                        color: theme.redAccent
                                    }
                                    Text {
                                        id: verificationLabel
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: verificationPanel.failed ? qsTr("Could not save verification")
                                            : mainPagePage.openContact?.needsReverification ? qsTr("Compare codes again")
                                            : qsTr("Contact not verified")
                                        color: verificationPanel.failed ? theme.redAccent : theme.text
                                        font.family: geologicaFont.name
                                        font.pixelSize: 14
                                        font.weight: Font.Medium
                                    }
                                }
                                Row {
                                    id: verificationActions
                                    x: verificationPanel.compact ? (parent.width - width) / 2 : parent.width - width - 8
                                    anchors.verticalCenter: parent.verticalCenter
                                    anchors.verticalCenterOffset: verificationPanel.compact ? 13 : 0
                                    spacing: 4
                                    VerificationAction {
                                        objectName: "skipVerification"
                                        text: qsTr("Skip")
                                        enabled: verificationPanel.code.length > 0
                                        opacity: enabled ? 1 : 0.45
                                        onClicked: {
                                            const c = mainPagePage.openContact
                                            if (c) verificationPanel.failed = !contactsModel.acceptSessionManually(
                                                c.server, c.pubkeyFingerprint, verificationPanel.code)
                                        }
                                    }
                                    VerificationAction {
                                        objectName: "openVerification"
                                        primary: true
                                        text: qsTr("Verify")
                                        onClicked: mainPagePage.openFingerprint()
                                    }
                                }
                            }
                        }
                        Item {
                            id: voicePanel
                            anchors.top: verificationPanel.bottom
                            anchors.left: parent.left
                            anchors.right: parent.right
                            clip: true
                            readonly property bool opened: notePlayback.active || voiceMessageManager.playing || voiceMessageManager.playbackPaused
                            height: opened ? voiceHeader.height + (voiceHeader.floating ? 6 : 0) : 0
                            visible: height > 0
                            enabled: opened
                            Behavior on height {
                                NumberAnimation { duration: 220; easing.type: Easing.OutCubic }
                            }
                            WallpaperGlass {
                                anchors.fill: voiceHeader
                                visible: glassPreferences.active
                                preferences: glassPreferences
                                backdropItem: messagesContainer
                                cornerRadius: voiceHeader.radius
                                sampleOrigin: Qt.point(voicePanel.x + x, voicePanel.y + y)
                                backdrop: theme.background
                            }
                            GlassChatHeader {
                                id: voiceHeader
                                floating: chatHeaderRect.floating
                                height: 34
                                anchors.topMargin: voicePanel.height - height
                                VoicePlaybackControls {
                                    id: voiceControls
                                    anchors.fill: parent
                                    host: mainWindow
                                    player: notePlayback.active ? notePlayback : voiceMessageManager
                                    preferences: voicePreferences
                                    backdrop: messagesContainer
                                    family: geologicaFont.name
                                    author: voicePreferences.author
                                    sentAt: voicePreferences.sentAt
                                }
                            }
                        }
                        WallpaperGlass {
                            anchors.fill: chatHeaderRect
                            visible: glassPreferences.active
                            preferences: glassPreferences
                            backdropItem: messagesContainer
                            cornerRadius: chatHeaderRect.radius
                            backdrop: theme.background
                        }
                        GlassChatHeader {
                            id: chatHeaderRect
                            primary: true
                            floating: mainChatContainer.floatingPanels
                            readonly property int actionWidth: floating ? 38 : height

                            AvatarBackground { // header avatar
                                id: headerAvatarContainer
                                width: mainPagePage.isMobileLayout ? 40 : 34
                                height: mainPagePage.isMobileLayout ? 40 : 34
                                anchors.left: parent.left
                                anchors.leftMargin: mainPagePage.isMobileLayout ? 50 : 10 + mainChatContainer.desktopContentInset
                                anchors.verticalCenter: parent.verticalCenter
                                showGradient: headerAvatarLetter.visible
                                ColorImage {
                                    anchors.centerIn: parent
                                    visible: mainPagePage.savedChatOpen
                                    width: 21
                                    height: width
                                    source: "resources/bookmark.svg"
                                    accentColor: theme.accent
                                }
                                color: theme.minimumAccent
                                layer.enabled: true
                                Text {
                                    id: headerAvatarLetter
                                    opacity: mainPagePage.savedChatOpen ? 0 : 1
                                    anchors.centerIn: parent
                                    text: contactNameText.firstName.charAt(0)
                                    font.pixelSize: mainPagePage.isMobileLayout ? 18 : 16
                                    font.family: geologicaFont.name
                                    color: theme.accent
                                    visible: !headerAvatarImg.photo
                                }
                                Image {
                                    id: headerAvatarImg
                                    anchors.fill: parent
                                    visible: false
                                    property int revision: 0
                                    readonly property string avatar: mainPagePage.openContact?.avatarSource ?? ""
                                    readonly property bool photo: avatar.startsWith("image://avatars/")
                                    source: photo ? avatar.split("?")[0] + "?t=" + revision : ""
                                    mipmap: true
                                    fillMode: Image.PreserveAspectCrop
                                    smooth: true
                                    antialiasing: true
                                    layer.enabled: true
                                    layer.smooth: true
                                }
                                Connections {
                                    target: connections
                                    function onContactAvatarChanged(updatedServerId, updatedPubKeyFingerprint) {
                                        if (chats.currentIndex >= 0
                                                && updatedServerId === contactsModel.getServer(chats.currentIndex)
                                                && updatedPubKeyFingerprint === contactsModel.getPubKeyFingerprint(chats.currentIndex)) {
                                            headerAvatarImg.revision++
                                        }
                                    }
                                }
                                Rectangle { // mask
                                    id: headerAvatarMask
                                    anchors.fill: parent
                                    radius: headerAvatarContainer.radius
                                    visible: false
                                    layer.enabled: true
                                    layer.smooth: true
                                }
                                MultiEffect { // circle clip
                                    id: headerAvatarMaskEffect
                                    anchors.fill: parent
                                    source: headerAvatarImg
                                    maskEnabled: true
                                    maskSource: headerAvatarMask
                                    visible: headerAvatarImg.photo
                                    smooth: true
                                    antialiasing: true
                                    maskSpreadAtMin: 1.0
                                    maskThresholdMin: 0.6
                                }
                                MouseArea {
                                    anchors.fill: parent
                                    enabled: !mainPagePage.isMobileLayout && headerAvatarImg.status === Image.Ready
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: mainPagePage.openContactAvatar()
                                }
                            } // header avatar
                            MouseArea {
                                id: headerInfoTapArea
                                visible: mainPagePage.isMobileLayout && !mainPagePage.savedChatOpen
                                anchors.left: parent.left
                                anchors.leftMargin: 50
                                anchors.right: parent.right
                                anchors.rightMargin: 126
                                anchors.top: parent.top
                                anchors.bottom: parent.bottom
                                onClicked: mainPagePage.showInfoPane()
                            }
                            ColumnLayout {
                                anchors.fill: parent
                                anchors.leftMargin: mainPagePage.isMobileLayout ? 102 : 60 + mainChatContainer.desktopContentInset
                                anchors.rightMargin: mainPagePage.savedChatOpen
                                    ? (mainPagePage.isMobileLayout ? chatMenuButton.width + 10 : 12)
                                    : mainPagePage.isMobileLayout ? 126 : parent.width - timerButton.x
                                anchors.topMargin: 8
                                anchors.bottomMargin: 10
                                anchors.left: parent.left
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: 0
                                RowLayout {
                                    Layout.fillWidth: true
                                    Layout.minimumWidth: 0
                                    spacing: 5
                                    StyledName { // contactNameText
                                        id: contactNameText
                                        Layout.minimumWidth: 0
                                        Layout.maximumWidth: Math.ceil(implicitWidth) + 1
                                        Layout.fillWidth: true
                                        Layout.alignment: Qt.AlignVCenter
                                        Layout.margins: 0
                                        Layout.preferredHeight: implicitHeight
                                        firstName: mainPagePage.openContact?.firstName ?? ""
                                        lastName: mainPagePage.openContact?.lastName ?? ""
                                        styleCss: mainPagePage.openContact?.nameStyle ?? ""
                                        fallbackColor: theme.halfAccent
                                        pixelSize: 14
                                        fontFamily: "Roboto"
                                        elide: Text.ElideRight
                                    }
                                    UnverifiedLock {
                                        objectName: "headerVerificationLock"
                                        visible: mainPagePage.showVerification
                                    }
                                    Item { Layout.fillWidth: true }
                                }
                                Text { // lastOnlineText
                                    id: lastOnlineText
                                    visible: !mainPagePage.savedChatOpen
                                    Layout.fillWidth: true
                                    Layout.alignment: Qt.AlignVCenter
                                    property string currentServerId: chats.currentIndex >= 0 ? contactsModel.getServer(chats.currentIndex) : ""
                                    property string currentContactPubKey: chats.currentIndex >= 0 ? contactsModel.getPubKeyFingerprint(chats.currentIndex) : ""
                                    property string currentLastOnlineText: ""
                                    property bool currentIsOnline: chats.currentIndex >= 0 ? contactsModel.getIsOnline(chats.currentIndex) : false
                                    property bool currentServerConnected: false

                                    function refreshStatus() {
                                        currentServerId = chats.currentIndex >= 0 ? contactsModel.getServer(chats.currentIndex) : ""
                                        currentContactPubKey = chats.currentIndex >= 0 ? contactsModel.getPubKeyFingerprint(chats.currentIndex) : ""
                                        currentIsOnline = chats.currentIndex >= 0 ? contactsModel.getIsOnline(chats.currentIndex) : false
                                        currentServerConnected = currentServerId.length > 0 ? connections.isConnected(currentServerId) : false

                                        if (!currentServerConnected && currentServerId.length > 0) {
                                            currentLastOnlineText = qsTr("No connection to server")
                                        } else if (chats.currentIndex >= 0) {
                                            currentLastOnlineText = contactsModel.getLastOnlineDescription(chats.currentIndex)
                                        } else {
                                            currentLastOnlineText = ""
                                        }
                                    }

                                    text: currentLastOnlineText
                                    Layout.margins: 0
                                    color: !currentServerConnected && currentServerId.length > 0 ? theme.redAccent : (currentIsOnline ? theme.accent : theme.lowAccent)
                                    opacity: 0.6
                                    font.pixelSize: 12
                                    font.family: geologicaFont.name
                                    elide: Text.ElideRight
                                    Component.onCompleted: refreshStatus()
                                }
                                Connections { // !
                                    target: contactsModel
                                    function onLastOnlineUpdated(index) {
                                        if (index === chats.currentIndex
                                                && lastOnlineText.currentServerId === contactsModel.getServer(index)
                                                && lastOnlineText.currentContactPubKey === contactsModel.getPubKeyFingerprint(index)) {
                                            lastOnlineText.refreshStatus()
                                        }
                                    }
                                    function onContactUpdated(index) {
                                        if (index === chats.currentIndex) {
                                            lastOnlineText.refreshStatus()
                                        }
                                    }
                                }
                                Connections {
                                    target: chats
                                    function onCurrentIndexChanged() {
                                        lastOnlineText.refreshStatus()
                                        onlineStatusIndicator.refreshStatus()
                                    }
                                }
                                Connections {
                                    target: connections
                                    function onConnectionStatusChanged(serverId, status) {
                                        if (serverId === lastOnlineText.currentServerId) {
                                            lastOnlineText.refreshStatus()
                                            onlineStatusIndicator.refreshStatus()
                                        }
                                    }
                                }
                            } // ColumnLayout
                            BackButton {
                                visible: mainPagePage.isMobileLayout
                                display: AbstractButton.IconOnly
                                width: parent.height
                                height: parent.height
                                anchors.left: parent.left
                                anchors.verticalCenter: parent.verticalCenter
                                backAction: mainWindow.navigateBack
                            }

                            BottomButton { // timerButton
                                id: timerButton
                                visible: !mainPagePage.savedChatOpen
                                property string currentServerId: chats.currentIndex >= 0 ? contactsModel.getServer(chats.currentIndex) : ""
                                property string currentContactPubKey: chats.currentIndex >= 0 ? contactsModel.getPubKeyFingerprint(chats.currentIndex) : ""
                                property int currentTimerValue: 0

                                function refreshCurrentTimerValue() {
                                    if (chats.currentIndex < 0 || currentServerId.length === 0 || currentContactPubKey.length === 0) {
                                        currentTimerValue = 0
                                        return
                                    }

                                    currentTimerValue = contactsModel.getTimerValue(chats.currentIndex)
                                }

                                function setTimerValue(seconds) {
                                    // No-op when the picked duration already matches the active one,
                                    // so re-selecting the same value doesn't re-send/re-persist or
                                    // append a duplicate "Timer is set for..." info message.
                                    if (seconds === currentTimerValue) {
                                        return
                                    }
                                    MainSignals.emitSetTimer(currentServerId, currentContactPubKey, seconds)
                                }

                                height: parent.height
                                width: chatHeaderRect.actionWidth
                                anchors.right: callButton.left
                                anchors.rightMargin: chatHeaderRect.floating ? 0 : -14
                                anchors.leftMargin: 0
                                anchors.verticalCenter: parent.verticalCenter
                                anchors.verticalCenterOffset: currentTimerValue !== 0 ? -5 : 0
                                icon.source: "resources/timer.svg"
                                icon.color: theme.accent
                                icon.width: 22
                                icon.height: 22
                                Component.onCompleted: refreshCurrentTimerValue()
                                onCurrentServerIdChanged: refreshCurrentTimerValue()
                                onCurrentContactPubKeyChanged: refreshCurrentTimerValue()
                                onClicked: timerMenu.open()
                                PropertyAnimation {
                                    id: timerWobbleAnim1
                                    target: timerButton
                                    property: "rotation"
                                    from: 0
                                    to: 6
                                    duration: 60
                                    easing.type: Easing.InOutQuad
                                }
                                PropertyAnimation {
                                    id: timerWobbleAnim2
                                    target: timerButton
                                    property: "rotation"
                                    from: 6
                                    to: -6
                                    duration: 120
                                    easing.type: Easing.InOutQuad
                                }
                                PropertyAnimation {
                                    id: timerWobbleAnim3
                                    target: timerButton
                                    property: "rotation"
                                    from: -6
                                    to: 0
                                    duration: 60
                                    easing.type: Easing.InOutQuad
                                }
                                SequentialAnimation {
                                    id: timerWobbleAnim
                                    running: false
                                    loops: 2//Animation.Infinite
                                    onStopped: timerButton.rotation = 0
                                    animations: [
                                        timerWobbleAnim1,
                                        timerWobbleAnim2,
                                        timerWobbleAnim3
                                    ]
                                }
                                HoverHandler {
                                    id: timerHoverHandler
                                    onHoveredChanged: {
                                        if (hovered) {
                                            timerWobbleAnim.running = true
                                        } else {
                                            timerWobbleAnim.running = false
                                            timerButton.rotation = 0
                                        }
                                    }
                                }
                            } // timerButton
                            ContinuousRectangle {
                                id: timerValueIndicator
                                visible: timerButton.visible && timerButton.currentTimerValue !== 0
                                width: timerValueText.implicitWidth + 10
                                height: 20
                                radius: 8
                                color: theme.accent
                                border.color: theme.background
                                border.width: 2
                                anchors.horizontalCenter: timerButton.horizontalCenter
                                anchors.bottom: timerButton.bottom

                                Text {
                                    id: timerValueText
                                    anchors.centerIn: parent
                                    text: contactsModel.getTimerValueS(timerButton.currentTimerValue)
                                    color: theme.background
                                    font.pixelSize: 7
                                    font.family: "Roboto"
                                    font.weight: Font.Bold
                                }
                            }
                            Connections {
                                target: MainSignals
                                function handleSetTimer(serverId, contactPubKey, seconds) {
                                    if (serverId === timerButton.currentServerId
                                            && contactPubKey === timerButton.currentContactPubKey) {
                                        timerButton.currentTimerValue = seconds
                                    }
                                }
                                function onSetTimer(serverId, contactPubKey, seconds) {
                                    handleSetTimer(serverId, contactPubKey, seconds)
                                }
                                function onSetTimerReceived(serverId, contactPubKey, seconds) {
                                    handleSetTimer(serverId, contactPubKey, seconds)
                                }
                            }
                            ChoiceMenu {
                                id: timerMenu
                                host: mainWindow
                                backdrop: messagesContainer
                                font.family: geologicaFont.name
                                x: timerButton.x + timerButton.width - width
                                y: chatHeaderRect.height + 5
                                transformOrigin: Item.TopRight
                                height: Math.min(implicitHeight, Math.max(0, mainChatContainer.visibleChatHeight
                                                 - chatHeaderRect.y - y - margins))
                                currentValue: timerButton.currentTimerValue
                                choices: [
                                    { text: qsTr("Off"), value: 0 },
                                    { text: qsTr("1 second"), value: 1 },
                                    { text: qsTr("5 seconds"), value: 5 },
                                    { text: qsTr("10 seconds"), value: 10 },
                                    { text: qsTr("30 seconds"), value: 30 },
                                    { text: qsTr("1 minute"), value: 60 },
                                    { text: qsTr("5 minutes"), value: 300 },
                                    { text: qsTr("30 minutes"), value: 1800 },
                                    { text: qsTr("1 hour"), value: 3600 },
                                    { text: qsTr("12 hours"), value: 43200 },
                                    { text: qsTr("1 day"), value: 86400 },
                                    { text: qsTr("7 days"), value: 604800 }
                                ]
                                onChosen: value => timerButton.setTimerValue(value)
                            }
                            BottomButton { // callButton
                                id: callButton
                                visible: !mainPagePage.savedChatOpen
                                height: parent.height
                                width: chatHeaderRect.actionWidth
                                anchors.right: Platform.isMobile ? chatMenuButton.left : parent.right
                                anchors.rightMargin: mainChatContainer.desktopContentInset
                                anchors.leftMargin: 0
                                anchors.verticalCenter: parent.verticalCenter
                                icon.source: "resources/call.svg"
                                icon.color: theme.accent
                                icon.width: 20
                                icon.height: 20
                                onClicked: { // !!!
                                    console.log("Call button clicked")
                                    // The call always goes through: the call_request is sent
                                    // even if the contact is offline. The server queues it and
                                    // delivers it once the contact comes back online.
                                    callManager.startCall(
                                        contactsModel.getFirstName(chats.currentIndex),
                                        contactsModel.getAvatarSource(chats.currentIndex),
                                        contactsModel.getPubKeyFingerprint(chats.currentIndex),
                                        contactsModel.getServer(chats.currentIndex)
                                    );
                                }
                                PropertyAnimation {
                                    id: callWobbleAnim1
                                    target: callButton
                                    property: "rotation"
                                    from: 0
                                    to: 6
                                    duration: 60
                                    easing.type: Easing.InOutQuad
                                }
                                PropertyAnimation {
                                    id: callWobbleAnim2
                                    target: callButton
                                    property: "rotation"
                                    from: 6
                                    to: -6
                                    duration: 120
                                    easing.type: Easing.InOutQuad
                                }
                                PropertyAnimation {
                                    id: callWobbleAnim3
                                    target: callButton
                                    property: "rotation"
                                    from: -6
                                    to: 0
                                    duration: 60
                                    easing.type: Easing.InOutQuad
                                }
                                SequentialAnimation {
                                    id: callWobbleAnim
                                    running: false
                                    loops: 2//Animation.Infinite
                                    onStopped: callButton.rotation = 0
                                    animations: [
                                        callWobbleAnim1,
                                        callWobbleAnim2,
                                        callWobbleAnim3
                                    ]
                                }
                                HoverHandler {
                                    id: callHoverHandler
                                    onHoveredChanged: {
                                        if (hovered) {
                                            callWobbleAnim.running = true
                                        } else {
                                            callWobbleAnim.running = false
                                            callButton.rotation = 0
                                        }
                                    }
                                }
                            } // chatMenuButton
                            BottomButton {
                                id: chatMenuButton
                                visible: mainPagePage.isMobileLayout
                                height: parent.height
                                width: chatHeaderRect.actionWidth
                                anchors.right: parent.right
                                anchors.rightMargin: 10
                                anchors.leftMargin: 0
                                anchors.verticalCenter: parent.verticalCenter
                                icon.source: "resources/menu.svg"
                                icon.color: theme.accent
                                icon.width: 25
                                icon.height: 25
                                onClicked: {
                                    chatHeaderMenu.x = Math.max(0, chatMenuButton.x + chatMenuButton.width - chatHeaderMenu.width)
                                    chatHeaderMenu.y = chatMenuButton.y + chatMenuButton.height
                                    chatHeaderMenu.open()
                                }
                            }
                            ChatContextMenu {
                                id: chatHeaderMenu
                                backdrop: messagesContainer
                                transformOrigin: Item.TopRight
                                width: Math.max(180, rowsSize.width)
                                readonly property var contact: mainPagePage.openContact
                                readonly property bool hasPeer: !!contact && !contact.savedChat
                                BubbleMenu.Entry {
                                    offered: chatHeaderMenu.hasPeer
                                    text: qsTr("Contact info")
                                    onTriggered: mainPagePage.showInfoPane()
                                    iconSource: "resources/info.svg"
                                }
                                BubbleMenu.Entry {
                                    offered: chatHeaderMenu.hasPeer
                                    readonly property bool muted: !!chatHeaderMenu.contact?.notificationsMuted
                                    text: muted ? qsTr("Enable notifications") : qsTr("Mute notifications")
                                    iconSource: muted ? "resources/bell.svg" : "resources/bell-off.svg"
                                    onTriggered: {
                                        const contact = chatHeaderMenu.contact
                                        if (chatHeaderMenu.hasPeer)
                                            contactsModel.setNotificationsMuted(contact.server, contact.pubkeyFingerprint, !muted)
                                    }
                                }
                                BubbleMenu.Entry {
                                    text: qsTr("Clear chat")
                                    iconSource: "resources/clear.svg"
                                    isRed: true
                                    onTriggered: chatActionDialog.ask(false)
                                }
                                BubbleMenu.Entry {
                                    offered: chatHeaderMenu.hasPeer
                                    text: qsTr("Remove chat")
                                    iconSource: "resources/remove.svg"
                                    isRed: true
                                    onTriggered: chatActionDialog.ask(true)
                                }
                            }
                        }
                        Item { // messagesContainer
                            id: messagesContainer
                            // The floating controls sample this layer, which excludes the controls themselves.
                            z: -1
                            anchors.fill: parent
                            anchors.bottomMargin: legacyPan.running ? parent.height - mainChatContainer.legacyLayoutHeight : 0
                            clip: mainChatContainer.clip
                            BubbleWallpaper {
                                id: messageWallpaper
                                anchors.fill: parent
                                anchors.topMargin: -mainChatContainer.wallpaperTopExtension
                                anchors.bottomMargin: -mainChatContainer.wallpaperBottomExtension
                            }
                            // Catch outside left presses below the popup. Right clicks pass
                            // through to the message delegate so it can retarget the open menu.
                            MouseArea {
                                parent: messagesContainer.Overlay.overlay
                                anchors.fill: parent
                                z: -1
                                visible: sharedMessageMenu.visible
                                acceptedButtons: Qt.LeftButton
                                onPressed: sharedMessageMenu.close()
                            }
                            EmojiPicker {
                                id: reactionPicker
                                backdrop: messagesContainer
                                property var targetId: 0
                                reactionMode: true
                                keyboardInMotion: mainPagePage.keyboardInMotion
                                closePolicy: Popup.CloseOnPressOutside | Popup.CloseOnEscape
                                topMargin: mainPagePage.menuTopMargin
                                bottomMargin: mainPagePage.menuBottomMargin
                                onPicked: emoji => {
                                    messageModel.toggleReaction(targetId, emoji)
                                    close()
                                }
                            }
                            Connections {
                                target: messageModel
                                function onModelAboutToBeReset() {
                                    pinPanel.pins = []
                                    reactionPicker.close()
                                    sharedMessageMenu.close()
                                }
                            }
                            ChatConfirmation {
                                id: pinDialog
                                property var targetId: 0
                                property string server
                                property string peer
                                property string preview
                                function ask(mid) {
                                    targetId = mid
                                    server = contactsModel.getServer(chats.currentIndex)
                                    peer = contactsModel.getPubKeyFingerprint(chats.currentIndex)
                                    preview = mainWindow.pinLabel(messageModel.pinPreview(mid))
                                    privatePin.checked = false
                                    open()
                                }
                                contentItem: ColumnLayout {
                                    spacing: 12
                                    Text {
                                        Layout.fillWidth: true
                                        text: qsTr("Pin this message?")
                                        wrapMode: Text.WordWrap
                                        font.family: geologicaFont.name
                                        font.weight: Font.Medium
                                        font.pixelSize: 17
                                        color: theme.accent
                                    }
                                    Text {
                                        Layout.fillWidth: true
                                        Layout.minimumWidth: 0
                                        visible: text.length > 0
                                        text: pinDialog.preview
                                        textFormat: Text.PlainText
                                        wrapMode: Text.Wrap
                                        maximumLineCount: 2
                                        elide: Text.ElideRight
                                        font: Fonts.emoji(geologicaFont.name, 14, Font.Normal)
                                        color: theme.halfAccent
                                    }
                                    StyledCheckBox {
                                        id: privatePin
                                        theme: mainWindow.theme
                                        visible: !mainPagePage.savedChatOpen
                                        Layout.fillWidth: true
                                        Layout.preferredHeight: 36
                                        text: qsTr("Pin only for me")
                                        font.family: geologicaFont.name
                                    }
                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: 8
                                        EntryButton {
                                            text: qsTr("Cancel")
                                            secondary: true
                                            onClicked: pinDialog.close()
                                        }
                                        EntryButton {
                                            id: confirmPin
                                            text: qsTr("Pin")
                                            onClicked: {
                                                if (messageModel.isCurrentChat(pinDialog.server, pinDialog.peer))
                                                    messageModel.setPinned(pinDialog.targetId, true, privatePin.checked)
                                                pinDialog.close()
                                            }
                                        }
                                    }
                                }
                            }
                            ChatContextMenu {
                                id: sharedMessageMenu
                                modal: false
                                dim: false
                                closePolicy: Popup.CloseOnEscape
                                backdrop: messagesContainer
                                property var messageId: 0
                                property string messageText: ""
                                property bool messageIsOwn: false
                                property string messageKind: ""
                                property string messagePreview: ""
                                property bool messageReplyable: true
                                property bool secret: false
                                property bool messageDownloadable: false
                                property var document: null
                                property bool canAnnotate: false
                                property bool pinned: false
                                property bool pinNotice: false
                                property string reaction: ""
                                readonly property real barHeight: canAnnotate ? reactionBar.height + 6 : 0
                                width: Math.max(rowsSize.width + 2 * padding,
                                    canAnnotate ? Math.min(mainWindow.width - 24, Platform.isMobile ? 322 : 284) : 0)
                                height: barHeight + rowsSize.height + 2 * padding
                                topPadding: barHeight + padding
                                background: Item {
                                    ReactionBar {
                                        id: reactionBar
                                        // PopupItem takes presses before its negative-z background.
                                        parent: sharedMessageMenu.contentItem.parent
                                        z: 1
                                        visible: sharedMessageMenu.canAnnotate
                                        width: parent.width
                                        host: mainWindow
                                        glass: mainWindow.selectionGlass
                                        backdrop: messagesContainer
                                        mobile: Platform.isMobile
                                        emojiFamily: Fonts.emojiFamily
                                        selected: sharedMessageMenu.reaction
                                        onPicked: emoji => {
                                            messageModel.toggleReaction(sharedMessageMenu.messageId, emoji)
                                            sharedMessageMenu.close()
                                        }
                                        onExpand: {
                                            reactionPicker.targetId = sharedMessageMenu.messageId
                                            reactionPicker.x = sharedMessageMenu.x
                                            reactionPicker.y = sharedMessageMenu.y
                                            sharedMessageMenu.close()
                                            reactionPicker.open()
                                        }
                                    }
                                    MediaBubble {
                                        anchors.fill: parent
                                        anchors.topMargin: sharedMessageMenu.barHeight
                                        positionRoot: sharedMessageMenu.contentItem.parent
                                        host: mainWindow
                                        glass: mainWindow.selectionGlass
                                        glassEnabled: glass.active && glass.messageMenu
                                        backdrop: messagesContainer
                                    }
                                }
                                BubbleMenu.Entry {
                                    offered: sharedMessageMenu.canAnnotate
                                    text: sharedMessageMenu.pinned ? qsTr("Unpin") : qsTr("Pin")
                                    iconSource: sharedMessageMenu.pinned ? "resources/pin-solid.svg" : "resources/pin.svg"
                                    onTriggered: {
                                        if (sharedMessageMenu.pinned)
                                            messageModel.setPinned(sharedMessageMenu.messageId, false, false)
                                        else
                                            pinDialog.ask(sharedMessageMenu.messageId)
                                    }
                                }
                                BubbleMenu.Entry {
                                    text: qsTr("Reply")
                                    offered: sharedMessageMenu.messageReplyable
                                    onTriggered: replyDraft.start(
                                        sharedMessageMenu.messageId,
                                        sharedMessageMenu.messageIsOwn,
                                        sharedMessageMenu.messageKind,
                                        sharedMessageMenu.messagePreview)
                                    iconSource: "resources/reply.svg"
                                }
                                BubbleMenu.Entry {
                                    text: qsTr("Open")
                                    offered: !!sharedMessageMenu.document
                                    onTriggered: openDocumentDialog.ask(sharedMessageMenu.document)
                                    iconSource: "resources/arrow-up-right.svg"
                                }
                                BubbleMenu.Entry {
                                    readonly property bool saveAs: Platform.isDesktop && !!sharedMessageMenu.document
                                    text: saveAs ? qsTr("Save as…") : qsTr("Download")
                                    offered: sharedMessageMenu.messageDownloadable
                                    onTriggered: {
                                        if (sharedMessageMenu.document)
                                            mainWindow.saveDocument(sharedMessageMenu.document)
                                        else
                                            fileTransferManager.downloadToDownloads(
                                                contactsModel.getServer(chats.currentIndex),
                                                contactsModel.getPubKeyFingerprint(chats.currentIndex),
                                                sharedMessageMenu.messageId)
                                    }
                                    iconSource: saveAs ? "resources/save.svg" : "resources/download.svg"
                                }
                                BubbleMenu.Entry {
                                    text: qsTr("Copy")
                                    offered: !sharedMessageMenu.secret
                                    onTriggered: ClipboardHelper.setText(sharedMessageMenu.messageText)
                                    iconSource: "resources/copy.svg"
                                }
                                BubbleMenu.Entry {
                                    text: qsTr("Delete")
                                    isRed: true
                                    onTriggered: {
                                        const server = contactsModel.getServer(chats.currentIndex)
                                        const peer = contactsModel.getPubKeyFingerprint(chats.currentIndex)
                                        if (sharedMessageMenu.pinNotice)
                                            MainSignals.emitLocalMessageDelete(sharedMessageMenu.messageId, server, peer)
                                        else
                                            MainSignals.emitMessageDelete(sharedMessageMenu.messageId, server, peer)
                                    }
                                    iconSource: "resources/remove.svg"
                                }
                            }
                            Item {
                                id: messageViewport
                                anchors.fill: parent
                                anchors.bottomMargin: parent.height - mainChatContainer.listLayoutHeight
                                clip: true
                            }
                            ListView { // messagesList
                                parent: messageViewport
                                id: messagesList
                                // Cancel the underlying press when a mobile menu appears so
                                // lifting the finger cannot also open the file or media viewer.
                                readonly property bool covered: mainPagePage.attachmentsVisible
                                    || (mainPagePage.isMobileLayout && sharedMessageMenu.visible)
                                enabled: !covered
                                interactive: !covered
                                onCoveredChanged: if (covered) cancelFlick()
                                anchors.fill: parent
                                // Keep the resting endpoints clear of controls, but draw the
                                // neighboring rows through the glass as the conversation scrolls.
                                anchors.topMargin: voicePanel.y + voicePanel.height + 10
                                anchors.bottomMargin: revokedNotice.visible ? revokedNotice.height + revokedNotice.bottomClearance
                                    : chatInputBar.bottomClearance + chatInputBar.height + composeExtras.anchors.bottomMargin + composeExtras.height
                                transform: Translate {
                                    // Short conversations consume empty space below the last
                                    // row first. Keep history anchored when reading older rows.
                                    y: mainChatContainer.autoFollowBottom ? -Math.max(0,
                                        mainChatContainer.listLayoutHeight - mainChatContainer.visibleChatHeight
                                        - Math.max(0, messagesList.height - messagesList.contentHeight)) : 0
                                }
                                displayMarginBeginning: anchors.topMargin
                                displayMarginEnd: anchors.bottomMargin
                                anchors.leftMargin: mainPagePage.isMobileLayout ? 12 : mainChatContainer.desktopContentInset
                                anchors.rightMargin: mainPagePage.isMobileLayout ? 12 : mainChatContainer.desktopContentInset
                                spacing: 0
                                model: messageModel
                                reuseItems: false
                                // mid of the message to briefly highlight (after jumping to
                                // it from a reply quote); 0 = none. Cleared by the timer.
                                property double highlightMid: 0
                                Timer {
                                    id: replyHighlightTimer
                                    interval: 550
                                    onTriggered: messagesList.highlightMid = 0
                                }
                                // Re-centers a reply-jump target a few times: when the message is
                                // far off-screen its delegate (and neighbours) aren't measured yet,
                                // so the first positionViewAtIndex lands on estimated positions.
                                // Each re-position realizes/measures more rows and converges.
                                property int replyJumpIndex: -1
                                Timer {
                                    id: replyJumpTimer
                                    interval: 40
                                    repeat: true
                                    property int shots: 0
                                    onTriggered: {
                                        if (messagesList.replyJumpIndex < 0) { stop(); shots = 0; return }
                                        messagesList.forceLayout()
                                        messagesList.positionViewAtIndex(messagesList.replyJumpIndex, ListView.Center)
                                        shots += 1
                                        if (shots >= 4) { stop(); shots = 0; messagesList.replyJumpIndex = -1 }
                                    }
                                }
                                // Jump to (and briefly pulse) the message with the given mid.
                                // Lives on the ListView so both a reply-quote bubble AND the
                                // compose reply strip above the input can drive it.
                                function jumpToRepliedMid(mid) {
                                    if (!mid || mid <= 0)
                                        return
                                    var idx = messageModel.indexOfMessageId(mid)
                                    if (idx < 0)
                                        return
                                    // Stop stick-to-bottom first, otherwise the delegates that
                                    // realize during the jump grow contentHeight and snap the
                                    // view back to the end — the "flicker" the user saw.
                                    scrollingTowardEnd = false
                                    mainChatContainer.stopFollowingBottom()
                                    messagesList.forceLayout()
                                    messagesList.positionViewAtIndex(idx, ListView.Center)
                                    // Correct the landing over the next few frames (far items).
                                    messagesList.replyJumpIndex = idx
                                    replyJumpTimer.restart()
                                    // Re-arm cleanly so re-tapping the same quote pulses again.
                                    messagesList.highlightMid = 0
                                    messagesList.highlightMid = mid
                                    replyHighlightTimer.restart()
                                }
                                onHeightChanged: {
                                    // When the IME pan hands off to the resized viewport,
                                    // anchor the last row before this geometry is painted.
                                    if (Platform.isAndroid && mainChatContainer.visible && mainChatContainer.autoFollowBottom
                                            && count > 0 && height > 0 && !dragging && !flicking)
                                        positionViewAtEnd()
                                    else
                                        mainChatContainer.followBottomIfNeeded()
                                }
                                onContentHeightChanged: mainChatContainer.followBottomIfNeeded()
                                property bool scrollingTowardEnd: false
                                property real previousContentY: 0
                                property bool returningFromTop: false
                                onAtYEndChanged: if (atYEnd) scrollingTowardEnd = false
                                onContentYChanged: {
                                    if (movingVertically && !atYEnd) {
                                        // The spring can travel past the first row again before
                                        // settling. Ignore that motion until the gesture ends.
                                        if (contentY <= originY || verticalOvershoot < 0) {
                                            returningFromTop = true
                                            scrollingTowardEnd = false
                                        } else if (dragging || !returningFromTop) {
                                            returningFromTop = false
                                            scrollingTowardEnd = contentY > previousContentY
                                        }
                                        mainChatContainer.stopFollowingBottom()
                                    }
                                    previousContentY = contentY
                                }
                                onMovementEnded: {
                                    returningFromTop = false
                                    mainChatContainer.autoFollowBottom = atYEnd
                                }
                                onDraggingChanged: {
                                    if (dragging && !atYEnd)
                                        mainChatContainer.stopFollowingBottom()
                                    else if (!dragging)
                                        mainChatContainer.autoFollowBottom = atYEnd
                                }
                                WheelScroller {
                                    flickable: messagesList.covered ? null : messagesList
                                    smooth: mainWindow.smoothChatScrolling
                                    multiplier: chatScrollPreferences.multiplier
                                    // Wheel moves contentY directly, so the drag/flick
                                    // handlers above never run: keep the stick-to-bottom
                                    // flag in sync here, same as onMovementEnded.
                                    onScrolled: function(towardEnd) {
                                        messagesList.scrollingTowardEnd = towardEnd && !messagesList.atYBeginning && !messagesList.atYEnd
                                        mainChatContainer.autoFollowBottom = messagesList.atYEnd
                                    }
                                }
                                Connections { // !
                                    target: messageModel
                                    function onChatToBottom() {
                                        mainChatContainer.followBottomAfterOpen()
                                    }
                                }
                                delegate: Item {
                                    id: delegateItem
                                    width: messagesList.width
                                    height: bubble.height + (bubble.videoNote ? 5 : 10)
                                    property var messageId: model.mid
                                    z: activeFocus ? 2 : 0
                                    readonly property bool isInViewport: (y + height) >= (messagesList.contentY - 96)
                                        && y <= (messagesList.contentY + messagesList.height + 96)
                                    readonly property bool isMissedCall: isCall
                                        && (model.text === "Missed Call" || model.text === "Contact is busy")
                                    // Horizontal offset while swiping-to-reply (mobile). Snaps
                                    // back to 0 on release; the Behavior is disabled mid-drag so
                                    // the bubble tracks the finger 1:1.
                                    property real swipeOffset: 0
                                    Behavior on swipeOffset {
                                        enabled: !swipeHandler.active
                                        NumberAnimation { duration: 140; easing.type: Easing.OutCubic }
                                    }
                                    function describePlayback() {
                                        if (chats.currentIndex < 0)
                                            return
                                        voicePreferences.describe(model.isOwn,
                                            contactsModel.getFirstName(chats.currentIndex),
                                            contactsModel.getLastName(chats.currentIndex), model.timestamp)
                                    }
                                    function scrollToReplied(mid) {
                                        messagesList.jumpToRepliedMid(mid)
                                    }
                                    function startReplyFromModel() {
                                        if (isDate || isInfo)
                                            return
                                        replyDraft.start(model.mid, isOwn,
                                            mainWindow.replyKindFor(model),
                                            mainWindow.replyPreviewFor(model))
                                    }
                                    // Keep the original album index. The displayed list only
                                    // contains documents and may skip photos and videos.
                                    function documentFor(item) {
                                        return {
                                            server: contactsModel.getServer(chats.currentIndex),
                                            contact: contactsModel.getPubKeyFingerprint(chats.currentIndex),
                                            mid: messageId,
                                            index: item ? item.index : -1,
                                            name: (item ? item.fileName : fileName || model.text) || qsTr("File"),
                                            size: item ? item.fileSize : fileSize,
                                            path: item ? (item.downloaded ? item.localPath : "")
                                                       : (fileDownloaded ? fileLocalPath : "")
                                        }
                                    }
                                    readonly property var textBody: isAlbum ? messageContentLoader.item?.captionBody
                                        : (!isFile && !isDate && !isInfo && !isCall && !bubble.sticker ? messageContentLoader.item : null)
                                    function layoutAfterCodeToggle() {
                                        // Settle the nested columns and the list in the same frame.
                                        // The deferred resize handler otherwise paints a taller row
                                        // once before restoring the bottom of the conversation.
                                        const previousHeight = delegateItem.height
                                        if (isAlbum) messageContentLoader.item.forceLayout()
                                        contentColumn.forceLayout()
                                        // A jump of more than a viewport can recreate the delegate
                                        // and lose its expanded state. Keep the start in view instead.
                                        if (delegateItem.height - previousHeight > messagesList.height)
                                            mainChatContainer.stopFollowingBottom()
                                        if (mainChatContainer.autoFollowBottom && !messagesList.moving)
                                            mainChatContainer.performScrollToBottom()
                                        else
                                            messagesList.forceLayout()
                                    }
                                    function editorAt(x, y) {
                                        return textBody?.editorAt(delegateItem, x, y) ?? null
                                    }
                                    function openMessageMenu(menuX, menuY, doc, source) {
                                        if (isDate)
                                            return

                                        // Also handle right clicks in the margins and caption.
                                        if (!doc && isFile && !isImage && !isVideo && !isAudio)
                                            doc = documentFor(null)
                                        if (!doc && isAlbum && messageContentLoader.item)
                                            doc = messageContentLoader.item.documentAt(menuX, menuY)
                                        const menuPosition = (source || delegateItem).mapToItem(messagesContainer, menuX, menuY)
                                        sharedMessageMenu.document = doc || null
                                        sharedMessageMenu.x = Math.max(0, menuPosition.x)
                                        sharedMessageMenu.y = Math.max(0, menuPosition.y - (isInfo ? 0 : 50))
                                        sharedMessageMenu.messageId = messageId
                                        sharedMessageMenu.messageText = (!source && editorAt(menuX, menuY)?.copyText())
                                            || textBody?.plainText() || (isCall ? mainWindow.callStatusText(model.text) : model.text)
                                        sharedMessageMenu.messageIsOwn = isOwn
                                        sharedMessageMenu.messageKind = mainWindow.replyKindFor(model)
                                        sharedMessageMenu.messagePreview = mainWindow.replyPreviewFor(model)
                                        sharedMessageMenu.secret = model.secretSeconds >= 0
                                        sharedMessageMenu.canAnnotate = !sharedMessageMenu.secret && !isInfo && !(isOwn && model.fileTransferPending)
                                        sharedMessageMenu.pinNotice = dateText.pinNotice
                                        if (dateText.pinNotice) sharedMessageMenu.messageText = dateText.text
                                        sharedMessageMenu.pinned = model.messagePinned
                                        sharedMessageMenu.reaction = model.ownReaction
                                        sharedMessageMenu.messageReplyable = !isInfo
                                        sharedMessageMenu.messageDownloadable = !sharedMessageMenu.secret && (isFile || isImage || isVideo || isAudio || isAlbum)
                                        sharedMessageMenu.open()
                                    }
                                    // Behind the bubble so interactive media, links, text and
                                    // controls get the first chance to consume a short tap.
                                    MouseArea {
                                        anchors.fill: parent
                                        enabled: mainPagePage.isMobileLayout && !isDate
                                        acceptedButtons: Qt.LeftButton
                                        pressAndHoldInterval: mainPagePage.menuHoldMs
                                        onPressed: mouse => {
                                            if (delegateItem.textBody?.codeAt(delegateItem, mouse.x, mouse.y))
                                                mouse.accepted = false
                                        }
                                        onClicked: mouse => {
                                            if (!mouse.wasHeld && !isAlbum && delegateItem.textBody
                                                    && bubble.contains(bubble.mapFromItem(delegateItem, mouse.x, mouse.y)))
                                                delegateItem.openMessageMenu(mouse.x, mouse.y)
                                        }
                                        onPressAndHold: mouse => {
                                            if (delegateItem.textBody && !isAlbum)
                                                delegateItem.textBody.selectMessage()
                                            else
                                                delegateItem.openMessageMenu(mouse.x, mouse.y)
                                        }
                                    }
                                    // A MouseArea over the whole row overrides the cursors of
                                    // selectable text, links and buttons even with right clicks only.
                                    Item {
                                        anchors.fill: parent
                                        z: 1
                                        TapHandler {
                                            enabled: !mainPagePage.isMobileLayout && !isDate
                                            acceptedButtons: Qt.RightButton
                                            onTapped: point => delegateItem.openMessageMenu(point.position.x, point.position.y)
                                        }
                                    }
                                    function holdMedia(area, mouse) {
                                        if (!mainPagePage.isMobileLayout) {
                                            mouse.accepted = false
                                            return
                                        }
                                        const p = area.mapToItem(delegateItem, mouse.x, mouse.y)
                                        openMessageMenu(p.x, p.y)
                                    }
                                    // Swipe-left-to-reply (mobile). xAxis-only so vertical scrolling
                                    // still goes to the ListView; only a leftward drag reveals the
                                    // reply affordance and, past the threshold, starts the reply.
                                    DragHandler {
                                        id: swipeHandler
                                        enabled: messagesList.enabled && mainPagePage.isMobileLayout && !isDate && !isInfo
                                            && !((isAudio || bubble.videoNote) && messageContentLoader.item?.seeking)
                                            && !mainWindow.activeSelection?.draggingSelection
                                        target: null
                                        xAxis.enabled: true
                                        yAxis.enabled: false
                                        onActiveTranslationChanged: {
                                            if (active)
                                                delegateItem.swipeOffset = Math.max(-90, Math.min(0, activeTranslation.x))
                                        }
                                        onActiveChanged: {
                                            if (!active) {
                                                if (delegateItem.swipeOffset <= -46)
                                                    delegateItem.startReplyFromModel()
                                                delegateItem.swipeOffset = 0
                                            }
                                        }
                                    }
                                    ColorImage {
                                        source: "resources/reply.svg"
                                        accentColor: theme.accent
                                        width: 22
                                        height: 22
                                        anchors.right: parent.right
                                        anchors.rightMargin: 14
                                        anchors.verticalCenter: bubble.verticalCenter
                                        visible: mainPagePage.isMobileLayout && delegateItem.swipeOffset < 0
                                        opacity: Math.min(1, Math.abs(delegateItem.swipeOffset) / 46)
                                    }
                                    MessageBubble {
                                        id: bubble
                                        texture: messageWallpaper.bubbleTexture
                                        textureOrigin: Qt.vector2d(messagesList.x + delegateItem.x + bubble.x + delegateItem.swipeOffset,
                                                                  messagesList.y + delegateItem.y + bubble.y - messagesList.contentY - messageWallpaper.y)
                                        readonly property bool videoNote: isVideo && fileMediaType === "video_note"
                                        bare: sticker || isDate || isInfo || videoNote
                                        inViewport: delegateItem.isInViewport
                                        transform: Translate { x: delegateItem.swipeOffset }
                                        // Brief brightness pulse when jumped-to from a reply quote.
                                        // Driven by an explicit animation (not a State/Transition,
                                        // which wouldn't fade in for a just-created off-screen
                                        // delegate) triggered when highlightMid targets this message.
                                        ContinuousRectangle {
                                            id: highlightOverlay
                                            anchors.fill: parent
                                            radius: bubble.radius
                                            z: 100
                                            color: "white"
                                            opacity: 0
                                            visible: opacity > 0 && !bubble.sticker
                                            SequentialAnimation {
                                                id: highlightAnim
                                                NumberAnimation { target: highlightOverlay; property: "opacity"; from: 0.0; to: 0.4; duration: 160 }
                                                PauseAnimation { duration: 140 }
                                                NumberAnimation { target: highlightOverlay; property: "opacity"; to: 0.0; duration: 340 }
                                            }
                                            Connections {
                                                target: messagesList
                                                function onHighlightMidChanged() {
                                                    if (messagesList.highlightMid !== 0
                                                            && Number(messagesList.highlightMid) === Number(delegateItem.messageId))
                                                        highlightAnim.restart()
                                                }
                                            }
                                        }
                                        readonly property var emoteLayout: (!isFile || isAlbum) && !isCall && !isDate && !isInfo
                                            && model.text
                                            ? Emotes.messageLayout(model.text, isAlbum ? 13 : 14, Fonts, model.textFormats,
                                                mainWindow.accentIncomingMessages && !isOwn ? theme.background : theme.accent,
                                                model.text.includes("```") ? mainWindow.codePixelSize : codePreferences.defaultSize) : ({})
                                        readonly property bool sticker: !isAlbum && !isFile && !!emoteLayout.single?.id
                                        readonly property real stickerHeight: 8 * Math.round(14 * 1.28)
                                        readonly property real stickerWidth: sticker
                                            ? Math.min(maxPossibleWidth - 18, stickerHeight * emoteLayout.single.width / emoteLayout.single.height) : 0
                                        accented: !bare && mainWindow.accentIncomingMessages && !isOwn
                                        mediaMessage: isFile && !isAudio && (isImage || isVideo)
                                        readonly property int contentInset: videoNote ? 2 : 8
                                        readonly property real previewRadius: Math.max(0, radius - contentInset)
                                        readonly property real maxPossibleWidth: messagesList.width * 0.75
                                        readonly property real leftMargin: 0
                                        readonly property real rightMargin: 0
                                        readonly property real internalPadding: leftMargin + rightMargin
                                        readonly property real preferredFileWidth: Math.max(196, Math.min(maxPossibleWidth, 296))
                                        readonly property real preferredAudioWidth: Math.max(220, Math.min(maxPossibleWidth, 320))
                                        readonly property real preferredMediaWidth: videoNote ? Math.min(maxPossibleWidth, 272)
                                            : Math.max(240, Math.min(maxPossibleWidth, 360))
                                        readonly property real preferredAlbumWidth: Math.max(260, Math.min(maxPossibleWidth, 380))
                                        // The bubble must be wide enough for the reply quote (if any).
                                        readonly property bool hasReply: !isInfo && model.replyTo > 0
                                        readonly property real replyMinWidth: hasReply
                                            ? Math.min(maxPossibleWidth,
                                                Math.max(replyAuthorMetrics.boundingRect.width,
                                                    quotedPreview.layout.width ?? replyPreviewMetrics.boundingRect.width) + 34)
                                            : 0
                                        // messageLayout measures styled text, emoji and code gutters.
                                        readonly property real fullTextWidth: Math.max(
                                            (sticker ? stickerWidth : (emoteLayout.width ?? 0)) + internalPadding + 20,
                                            isAudio ? preferredAudioWidth : ((isImage || isVideo) ? preferredMediaWidth : (isFile ? preferredFileWidth : 0))
                                        )
                                        readonly property real footerWidth: (reactionLoader.active ? reactionLoader.implicitWidth + 8 : 0)
                                            + (videoNote ? noteTime.width + 10 : 0)
                                            + (isCall ? 0 : statusRow.implicitWidth) + 18
                                        readonly property real callBubbleWidth: isCall
                                            ? (messageContentLoader.item?.implicitWidth ?? 0) + 34 : 0
                                        width: isInfo ? (dateText.width + internalPadding) :
                                            (isDate ? (dateText.implicitWidth + internalPadding) :
                                            (isCall ? Math.max(80, footerWidth, Math.min(callBubbleWidth, maxPossibleWidth)) :
                                            Math.max(replyMinWidth, footerWidth,
                                            (isAlbum ? preferredAlbumWidth : (isAudio ? preferredAudioWidth : ((isImage || isVideo) ? preferredMediaWidth : (isFile ? preferredFileWidth : Math.max(80, Math.min(fullTextWidth, maxPossibleWidth)))))))))
                                        height: (isDate || isInfo) ? (dateText.implicitHeight + 12) : (contentColumn.height + 2 * contentInset)
                                        anchors.horizontalCenter: (isDate || isInfo) ? parent.horizontalCenter : undefined
                                        anchors.right: (!(isDate || isInfo) && isOwn) ? parent.right : undefined
                                        anchors.left: (!(isDate || isInfo) && !isOwn) ? parent.left : undefined
                                        anchors.rightMargin: rightMargin
                                        anchors.leftMargin: leftMargin
                                        TextMetrics {
                                            id: replyAuthorMetrics
                                            text: bubble.hasReply ? mainWindow.replyAuthorName(model.replyIsOwn, contactsModel.getFirstName(chats.currentIndex), contactsModel.getLastName(chats.currentIndex)) : ""
                                            font.pixelSize: 12
                                            font.family: geologicaFont.name
                                            font.weight: Font.DemiBold
                                        }
                                        TextMetrics {
                                            id: replyPreviewMetrics
                                            text: quotedPreview.label.split("\n", 1)[0]
                                            font: Fonts.emoji("Roboto", 12, Font.Normal)
                                        }
                                        Text { // dateText
                                            id: dateText
                                            visible: isDate || isInfo
                                            readonly property bool pinNotice: isInfo && model.replyKind === "pin"
                                            text: {
                                                if (!pinNotice) return model.text
                                                const preview = mainWindow.pinLabel(messageModel.pinPreview(model.replyTo))
                                                    .replace(/\s+/g, " ").trim()
                                                return preview ? qsTr("%1 “%2”").arg(model.text).arg(preview) : model.text
                                            }
                                            textFormat: Text.PlainText
                                            maximumLineCount: pinNotice ? 2 : undefined
                                            elide: pinNotice ? Text.ElideRight : Text.ElideNone
                                            anchors.centerIn: parent
                                            font: Fonts.emoji("Roboto", 12, Font.Normal)
                                            MouseArea {
                                                anchors.fill: parent
                                                enabled: dateText.pinNotice
                                                cursorShape: Qt.PointingHandCursor
                                                onClicked: delegateItem.scrollToReplied(model.replyTo)
                                            }
                                            color: theme.halfAccent
                                            anchors.rightMargin: 2
                                            opacity: isInfo ? 0.8 : 1.0
                                            // isDate strings are always short (e.g. "Today"), so let them
                                            // hug their natural width. isInfo strings are full sentences
                                            // (server/transfer errors) that must wrap instead of pushing the
                                            // bubble past the screen edge.
                                            wrapMode: isInfo ? Text.Wrap : Text.NoWrap
                                            horizontalAlignment: Text.AlignHCenter
                                            width: isInfo ? Math.min(implicitWidth, bubble.maxPossibleWidth - bubble.internalPadding) : implicitWidth
                                        }
                                        Column {
                                            id: contentColumn
                                            visible: !(isDate || isInfo)
                                            anchors.left: parent.left
                                            anchors.top: parent.top
                                            anchors.margins: bubble.contentInset
                                            anchors.leftMargin: isAlbum || bubble.mediaMessage ? bubble.contentInset : 10
                                            spacing: 4
                                            width: bubble.width - anchors.leftMargin - bubble.contentInset
                                            // Reply quote: a one-line snapshot of the message this
                                            // one replies to, shown above the content (text/file/media).
                                            ContinuousRectangle {
                                                id: replyQuote
                                                visible: bubble.hasReply
                                                width: parent.width
                                                height: visible ? (replyQuoteCol.implicitHeight + 10) : 0
                                                radius: 6
                                                color: Qt.alpha(bubble.foreground, 0.12)
                                                Rectangle {
                                                    id: replyQuoteBar
                                                    width: 3
                                                    radius: 1.5
                                                    anchors.left: parent.left
                                                    anchors.top: parent.top
                                                    anchors.bottom: parent.bottom
                                                    anchors.margins: 5
                                                    color: bubble.foreground
                                                }
                                                MouseArea {
                                                    anchors.fill: parent
                                                    hoverEnabled: true
                                                    cursorShape: Qt.PointingHandCursor
                                                    onClicked: delegateItem.scrollToReplied(model.replyTo)
                                                }
                                                Column {
                                                    id: replyQuoteCol
                                                    anchors.left: replyQuoteBar.right
                                                    anchors.leftMargin: 8
                                                    anchors.right: parent.right
                                                    anchors.rightMargin: 8
                                                    anchors.verticalCenter: parent.verticalCenter
                                                    spacing: 1
                                                    Text {
                                                        text: mainWindow.replyAuthorName(model.replyIsOwn, contactsModel.getFirstName(chats.currentIndex), contactsModel.getLastName(chats.currentIndex))
                                                        color: bubble.foreground
                                                        font.family: geologicaFont.name
                                                        font.pixelSize: 12
                                                        font.weight: Font.DemiBold
                                                        elide: Text.ElideRight
                                                        width: parent.width
                                                    }
                                                    ReplyPreview {
                                                        id: quotedPreview
                                                        active: bubble.hasReply
                                                        label: active ? mainWindow.replyLabel(model.replyKind, model.replyPreview) : ""
                                                        formats: active ? messageModel.formatsForReply(model.replyTo, model.replyPreview) : []
                                                        foreground: bubble.foreground
                                                        animate: delegateItem.isInViewport && !mainPagePage.keyboardInMotion
                                                        opacity: 0.85
                                                        width: parent.width
                                                    }
                                                }
                                            }
                                            Loader {
                                                id: messageContentLoader
                                                active: contentColumn.visible
                                                visible: active
                                                width: parent.width
                                                sourceComponent: isCall
                                                    ? callContentComponent
                                                    : (isAlbum
                                                       ? albumContentComponent
                                                       : (isAudio
                                                       ? audioContentComponent
                                                       : ((isFile && !isAudio && (isImage || isVideo))
                                                          ? mediaContentComponent
                                                          : ((isFile && !isAudio && !isImage && !isVideo)
                                                             ? fileContentComponent
                                                             : (bubble.sticker ? stickerComponent : textContentComponent)))))
                                                height: item ? item.implicitHeight : 0
                                            }
                                            Component {
                                                id: albumContentComponent

                                                Column {
                                                    id: albumRoot
                                                    readonly property alias captionBody: caption
                                                    width: contentColumn.width
                                                    spacing: 6
                                                    readonly property var allItems: model.albumItems ? model.albumItems : []
                                                    readonly property var mediaItems: allItems.filter(function(it) { return it.isImage || it.isVideo })
                                                    readonly property var fileItems: allItems.filter(function(it) { return !it.isImage && !it.isVideo })
                                                    // Transient per-item download state, kept separate from the item list
                                                    // above so progress ticks don't rebuild the grid/list delegates.
                                                    readonly property var progressList: model.albumProgress ? model.albumProgress : []
                                                    function itemDownloading(idx) {
                                                        return (progressList && idx < progressList.length && progressList[idx]) ? progressList[idx].downloading : false
                                                    }

                                                    // Keep the existing message menu over media. For a
                                                    // document-only message, target the nearest file row.
                                                    function documentAt(x, y) {
                                                        for (let i = 0; i < documentRows.count; ++i) {
                                                            const row = documentRows.itemAt(i)
                                                            if (!row) continue
                                                            const local = row.mapFromItem(delegateItem, x, y)
                                                            if (mediaItems.length ? row.contains(local)
                                                                    : i === documentRows.count - 1 || local.y <= row.height + 4)
                                                                return row.document
                                                        }
                                                        return null
                                                    }

                                                    function albumServer() { return contactsModel.getServer(chats.currentIndex) }
                                                    function albumPubKey() { return contactsModel.getPubKeyFingerprint(chats.currentIndex) }
                                                    function activateItem(it) {
                                                        if (it.downloaded) {
                                                            // Open a swipeable viewer over every downloaded photo/video
                                                            // in this album, starting on the tapped item.
                                                            var media = albumRoot.mediaItems
                                                            var list = []
                                                            var start = 0
                                                            for (var i = 0; i < media.length; ++i) {
                                                                var m = media[i]
                                                                if (!m.downloaded)
                                                                    continue
                                                                if (m.index === it.index)
                                                                    start = list.length
                                                                list.push({ path: m.localPath, isVideo: m.isVideo, title: m.fileName })
                                                            }
                                                            if (list.length === 0)
                                                                mainWindow.openMediaViewer(it.localPath, it.isVideo, it.fileName)
                                                            else
                                                                mainWindow.openMediaViewerList(list, start)
                                                        } else if (!itemDownloading(it.index)) {
                                                            fileTransferManager.downloadFile(albumServer(), albumPubKey(), model.mid, it.index)
                                                        }
                                                    }

                                                    Item {
                                                        width: parent.width
                                                        height: visible ? Math.min(width * 0.66, 220) : 0
                                                        visible: model.secretSeconds >= 0
                                                        Loader {
                                                            anchors.fill: parent
                                                            active: parent.visible
                                                            sourceComponent: SecretPreview {
                                                                mosaic: model.secretPreview || ""
                                                                dotDensity: secretPreviewPreferences.density
                                                                dotSmoothness: secretPreviewPreferences.smoothness
                                                                fallbackColor: mainWindow.chatPanelSurface
                                                                animate: delegateItem.isInViewport && !messagesList.covered
                                                                         && !mediaViewerPopup.visible && !AppSession.locked
                                                            }
                                                        }
                                                        Column {
                                                            anchors.centerIn: parent
                                                            spacing: 8
                                                            ColorImage {
                                                                anchors.horizontalCenter: parent.horizontalCenter
                                                                width: 28
                                                                height: 28
                                                                accentColor: "white"
                                                                source: "resources/lock.svg"
                                                            }
                                                            Text {
                                                                anchors.horizontalCenter: parent.horizontalCenter
                                                                color: "white"
                                                                font.family: geologicaFont.name
                                                                font.pixelSize: 14
                                                                text: albumRoot.itemDownloading(0) ? qsTr("Downloading…")
                                                                    : model.fileTransferPending ? model.fileTransferStatusText
                                                                    : qsTr("Secret media") + (model.secretSeconds > 0 ? " · " + qsTr("%1 s").arg(model.secretSeconds) : "")
                                                            }
                                                        }
                                                        MouseArea {
                                                            id: secretArea
                                                            anchors.fill: parent
                                                            pressAndHoldInterval: mainPagePage.menuHoldMs
                                                            cursorShape: isOwn ? Qt.ArrowCursor : Qt.PointingHandCursor
                                                            onPressAndHold: mouse => delegateItem.holdMedia(secretArea, mouse)
                                                            onClicked: mouse => {
                                                                if (!mouse.wasHeld && !isOwn && !albumRoot.itemDownloading(0))
                                                                    mainWindow.requestSecret(albumRoot.albumServer(), albumRoot.albumPubKey(), model.mid)
                                                            }
                                                        }
                                                    }

                                                    // ---- Media grid ----
                                                    Item {
                                                        id: mediaGrid
                                                        width: parent.width
                                                        visible: albumRoot.mediaItems.length > 0
                                                        readonly property var items: albumRoot.mediaItems
                                                        readonly property int n: items.length
                                                        readonly property real g: 3
                                                        readonly property real halfW: (width - g) / 2
                                                        readonly property real baseH: Math.min(width, 300)
                                                        function cols() { return n >= 5 ? 3 : 2 }
                                                        function cell5() { return (width - 2 * g) / 3 }
                                                        height: n <= 0 ? 0
                                                            : (n === 1 ? width * 0.66
                                                            : (n === 2 ? halfW
                                                            : (n === 3 ? baseH
                                                            : (n === 4 ? width
                                                            : (Math.ceil(n / 3) * cell5() + (Math.ceil(n / 3) - 1) * g)))))

                                                        function cellX(i) {
                                                            if (n === 1) return 0
                                                            if (n === 2) return i === 0 ? 0 : halfW + g
                                                            if (n === 3) return i === 0 ? 0 : halfW + g
                                                            if (n === 4) return (i % 2 === 0) ? 0 : halfW + g
                                                            return (i % 3) * (cell5() + g)
                                                        }
                                                        function cellY(i) {
                                                            if (n <= 2) return 0
                                                            if (n === 3) return i === 2 ? (baseH - g) / 2 + g : 0
                                                            if (n === 4) return i < 2 ? 0 : halfW + g
                                                            return Math.floor(i / 3) * (cell5() + g)
                                                        }
                                                        function cellW(i) {
                                                            if (n === 1) return width
                                                            if (n >= 5) return cell5()
                                                            return halfW
                                                        }
                                                        function cellH(i) {
                                                            if (n === 1) return width * 0.66
                                                            if (n === 2) return halfW
                                                            if (n === 3) return i === 0 ? baseH : (baseH - g) / 2
                                                            if (n === 4) return halfW
                                                            return cell5()
                                                        }

                                                        Repeater {
                                                            model: mediaGrid.items
                                                            delegate: ChatMediaTile {
                                                                x: mediaGrid.cellX(index)
                                                                y: mediaGrid.cellY(index)
                                                                width: mediaGrid.cellW(index)
                                                                height: mediaGrid.cellH(index)
                                                                radius: bubble.previewRadius
                                                                // Media placeholder tint — lifted above both (now dark)
                                                                // bubble backgrounds so the tile reads before its image loads.
                                                                color: Qt.alpha(bubble.foreground, 0.08)

                                                                Image {
                                                                    anchors.fill: parent
                                                                    visible: modelData.isImage && modelData.downloaded
                                                                    source: (modelData.isImage && modelData.downloaded) ? mainWindow.toLocalFileUrl(modelData.localPath) : ""
                                                                    fillMode: Image.PreserveAspectCrop
                                                                    asynchronous: true
                                                                    cache: false
                                                                }

                                                                // Decoded video frame for album items — there is no separate
                                                                // thumbnail concept in this app, so mirror the single-video-message
                                                                // preview (mediaContentComponent's videoPreviewLoader below).
                                                                Loader {
                                                                    id: albumVideoPreviewLoader
                                                                    anchors.fill: parent
                                                                    active: modelData.isVideo && modelData.downloaded && delegateItem.isInViewport
                                                                    visible: active

                                                                    sourceComponent: Item {
                                                                        anchors.fill: parent

                                                                        AudioOutput {
                                                                            id: albumPreviewAudioOutput
                                                                            volume: 0.0
                                                                            muted: true
                                                                        }

                                                                        ChatPreviewPlayer {
                                                                            livePreview: mainWindow.liveMediaPreviewEnabled
                                                                            keyboardInMotion: mainPagePage.keyboardInMotion
                                                                            inputUrl: mainWindow.toLocalFileUrl(modelData.localPath)
                                                                            audioOutput: albumPreviewAudioOutput
                                                                            videoOutput: albumPreviewVideoOutput
                                                                        }

                                                                        VideoOutput {
                                                                            id: albumPreviewVideoOutput
                                                                            anchors.fill: parent
                                                                            fillMode: VideoOutput.PreserveAspectCrop
                                                                        }
                                                                    }
                                                                }

                                                                // Play badge for video (downloaded or not)
                                                                Rectangle {
                                                                    anchors.centerIn: parent
                                                                    visible: modelData.isVideo && !albumRoot.itemDownloading(modelData.index)
                                                                    width: 40
                                                                    height: 40
                                                                    radius: 20
                                                                    color: Qt.rgba(0, 0, 0, 0.45)
                                                                    ColorImage {
                                                                        anchors.centerIn: parent
                                                                        source: modelData.downloaded ? "resources/play.svg" : "resources/download.svg"
                                                                        accentColor: "white"
                                                                        width: 20
                                                                        height: 20
                                                                    }
                                                                }
                                                                // Download badge for not-yet-downloaded images
                                                                Rectangle {
                                                                    anchors.centerIn: parent
                                                                    visible: modelData.isImage && !modelData.downloaded && !albumRoot.itemDownloading(modelData.index)
                                                                    width: 40
                                                                    height: 40
                                                                    radius: 20
                                                                    color: Qt.rgba(0, 0, 0, 0.45)
                                                                    ColorImage {
                                                                        anchors.centerIn: parent
                                                                        source: "resources/download.svg"
                                                                        accentColor: "white"
                                                                        width: 20
                                                                        height: 20
                                                                    }
                                                                }
                                                                // Downloading spinner
                                                                ColorImage {
                                                                    anchors.centerIn: parent
                                                                    visible: albumRoot.itemDownloading(modelData.index)
                                                                    source: "resources/loading.svg"
                                                                    accentColor: "white"
                                                                    width: 24
                                                                    height: 24
                                                                    RotationAnimation on rotation {
                                                                        running: albumRoot.itemDownloading(modelData.index)
                                                                        loops: Animation.Infinite
                                                                        from: 0
                                                                        to: 360
                                                                        duration: 900
                                                                    }
                                                                }
                                                                MouseArea {
                                                                    id: albumMediaArea
                                                                    pressAndHoldInterval: mainPagePage.menuHoldMs
                                                                    onPressAndHold: mouse => delegateItem.holdMedia(albumMediaArea, mouse)
                                                                    anchors.fill: parent
                                                                    hoverEnabled: true
                                                                    cursorShape: Qt.PointingHandCursor
                                                                    onClicked: albumRoot.activateItem(modelData)
                                                                }
                                                            }
                                                        }
                                                    }

                                                    // ---- File list ----
                                                    Column {
                                                        width: parent.width
                                                        spacing: 8
                                                        visible: albumRoot.fileItems.length > 0
                                                        Repeater {
                                                            id: documentRows
                                                            model: albumRoot.fileItems
                                                            delegate: ChatFileRow {
                                                                id: albumFile
                                                                required property var modelData
                                                                width: parent.width
                                                                document: delegateItem.documentFor(modelData)
                                                                details: mainWindow.documentDetails(document.name, document.size)
                                                                fileIcon: mainWindow.fileTypeIcon(document.name)
                                                                foreground: bubble.foreground
                                                                iconColor: bubble.accented ? theme.accent : theme.background
                                                                secondary: bubble.secondaryForeground
                                                                busy: albumRoot.itemDownloading(modelData.index)
                                                                progress: albumRoot.progressList[modelData.index]?.progress ?? 0
                                                                onActivated: openDocumentDialog.ask(document)
                                                                onCancelRequested: fileTransferManager.cancelDownload(
                                                                    document.server, document.contact, document.mid, document.index)
                                                                onMenuRequested: (x, y) => delegateItem.openMessageMenu(x, y, document, albumFile)
                                                            }
                                                        }
                                                    }

                                                    MessageBody {
                                                        id: caption
                                                        width: parent.width
                                                        visible: model.secretSeconds < 0 && !!model.text
                                                        host: mainWindow
                                                        backdrop: messagesContainer
                                                        mobile: Platform.isMobile
                                                        foreground: bubble.foreground
                                                        layout: bubble.emoteLayout
                                                        pixelSize: 13
                                                        playing: visible && delegateItem.isInViewport && Application.state === Qt.ApplicationActive && !mainPagePage.keyboardInMotion
                                                        onOpenLink: url => openDocumentDialog.askLink(url)
                                                        onCopyCode: text => ClipboardHelper.setText(text)
                                                        onCodeToggled: delegateItem.layoutAfterCodeToggle()
                                                    }
                                                }
                                            }
                                            Component {
                                                id: audioContentComponent

                                                Column {
                                                    readonly property alias seeking: waveformArea.pressed
                                                    width: contentColumn.width
                                                    spacing: 8
                                                    // Nudge the voice clip down a touch when it sits under a
                                                    // reply quote, so it isn't cramped against the citation.
                                                    topPadding: bubble.hasReply ? 2 : 0

                                                    Row {
                                                        width: parent.width
                                                        spacing: 12

                                                        Rectangle {
                                                            id: audioActionButton
                                                            width: 43
                                                            height: 43
                                                            radius: width / 2
                                                            color: Qt.alpha(bubble.foreground, 0.14)

                                                            ColorImage {
                                                                anchors.centerIn: parent
                                                                width: 19
                                                                height: 19
                                                                source: fileTransferPending
                                                                        ? "resources/cancel.svg"
                                                                        : (!fileDownloaded
                                                                           ? "resources/download.svg"
                                                                           : ((voiceMessageManager.playing && voiceMessageManager.playingMessageId === messageId)
                                                                              ? "resources/pause.svg"
                                                                              : "resources/play.svg"))
                                                                accentColor: bubble.foreground
                                                            }

                                                            MouseArea {
                                                                id: audioActionArea
                                                                pressAndHoldInterval: mainPagePage.menuHoldMs
                                                                onPressAndHold: mouse => delegateItem.holdMedia(audioActionArea, mouse)
                                                                anchors.fill: parent
                                                                cursorShape: Qt.PointingHandCursor
                                                                onClicked: {
                                                                    if (fileTransferPending) {
                                                                        if (!isOwn) {
                                                                            fileTransferManager.cancelDownload(
                                                                                contactsModel.getServer(chats.currentIndex),
                                                                                contactsModel.getPubKeyFingerprint(chats.currentIndex),
                                                                                messageId
                                                                            )
                                                                        } else {
                                                                            fileTransferManager.cancelUpload(
                                                                                contactsModel.getServer(chats.currentIndex),
                                                                                contactsModel.getPubKeyFingerprint(chats.currentIndex),
                                                                                messageId
                                                                            )
                                                                        }
                                                                    } else if (!fileDownloaded) {
                                                                        fileTransferManager.downloadFile(
                                                                            contactsModel.getServer(chats.currentIndex),
                                                                            contactsModel.getPubKeyFingerprint(chats.currentIndex),
                                                                            messageId
                                                                        )
                                                                    } else {
                                                                        delegateItem.describePlayback()
                                                                        voiceMessageManager.togglePlayback(messageId, fileLocalPath)
                                                                    }
                                                                }
                                                            }
                                                        }

                                                        Column {
                                                            width: parent.width - 65
                                                            spacing: 4

                                                            Row {
                                                                id: audioWaveformRow
                                                                width: parent.width
                                                                spacing: 0

                                                                readonly property bool isCurrentPlaybackMessage: voiceMessageManager.playingMessageId === messageId
                                                                readonly property int waveformBarCount: 90
                                                                readonly property int duration: isCurrentPlaybackMessage
                                                                    ? voiceMessageManager.playbackDurationMs : audioDurationMs
                                                                readonly property int position: waveformArea.pressed
                                                                    ? Math.round(waveformArea.ratio * duration)
                                                                    : (isCurrentPlaybackMessage ? voiceMessageManager.playbackPositionMs : 0)
                                                                readonly property real playbackRatio: duration > 0 ? position / duration : 0

                                                                Item {
                                                                    id: waveformTrack
                                                                    width: parent.width
                                                                    height: 24
                                                                    clip: true
                                                                    readonly property int actualBarCount: (audioWaveform && audioWaveform.length > 0) ? audioWaveform.length : audioWaveformRow.waveformBarCount
                                                                    readonly property int activeBarCount: Math.ceil(audioWaveformRow.playbackRatio * actualBarCount)
                                                                    readonly property real barSpacing: 1
                                                                    readonly property real barWidth: Math.max(1, (width - ((actualBarCount - 1) * barSpacing)) / actualBarCount)

                                                                    onActualBarCountChanged: waveformCanvas.requestPaint()
                                                                    onActiveBarCountChanged: waveformCanvas.requestPaint()

                                                                    Canvas {
                                                                        id: waveformCanvas
                                                                        anchors.fill: parent
                                                                        renderTarget: Canvas.Image
                                                                        readonly property color playedColor: bubble.foreground
                                                                        readonly property color idleColor: Qt.alpha(bubble.foreground, 0.08)

                                                                        onWidthChanged: requestPaint()
                                                                        onHeightChanged: requestPaint()
                                                                        onAvailableChanged: requestPaint()

                                                                        onPaint: {
                                                                            const context = getContext("2d")
                                                                            context.reset()

                                                                            const count = waveformTrack.actualBarCount
                                                                            if (count <= 0 || width <= 0 || height <= 0)
                                                                                return

                                                                            for (let index = 0; index < count; index += 1) {
                                                                                const barValue = (audioWaveform && audioWaveform.length > index)
                                                                                    ? audioWaveform[index]
                                                                                    : 28
                                                                                const normalizedHeight = 8 + (Math.max(0, Math.min(100, barValue)) / 100) * 14
                                                                                const barX = index * (waveformTrack.barWidth + waveformTrack.barSpacing)
                                                                                const barY = (height - normalizedHeight) / 2
                                                                                const isPlayed = index < waveformTrack.activeBarCount

                                                                                context.fillStyle = isPlayed ? playedColor : idleColor
                                                                                context.fillRect(barX, barY, waveformTrack.barWidth, normalizedHeight)
                                                                            }
                                                                        }
                                                                    }

                                                                    VoiceSeekArea {
                                                                        id: waveformArea
                                                                        anchors.fill: parent
                                                                        enabled: fileDownloaded && !fileTransferPending
                                                                        Binding {
                                                                            target: voiceControls
                                                                            property: "seekPreview"
                                                                            when: waveformArea.pressed && audioWaveformRow.isCurrentPlaybackMessage
                                                                            value: waveformArea.ratio
                                                                        }
                                                                        onSeekRequested: position => {
                                                                            delegateItem.describePlayback()
                                                                            voiceMessageManager.seekPlayback(messageId, fileLocalPath, position)
                                                                        }
                                                                    }
                                                                }
                                                            }

                                                            Text {
                                                                width: parent.width
                                                                text: fileTransferPending
                                                                    ? fileTransferStatusText
                                                                    : (fileDownloaded
                                                                       ? (((audioWaveformRow.isCurrentPlaybackMessage || waveformArea.pressed)
                                                                           ? (mainWindow.formatDuration(audioWaveformRow.position)
                                                                              + " / "
                                                                              + mainWindow.formatDuration(audioWaveformRow.duration))
                                                                           : mainWindow.formatDuration(audioDurationMs))
                                                                          + " • "
                                                                          + mainWindow.formatFileSize(fileSize))
                                                                       : qsTr("Download voice message"))
                                                                color: bubble.secondaryForeground
                                                                opacity: 0.78
                                                                font.pixelSize: 11
                                                                font.family: geologicaFont.name
                                                                elide: Text.ElideRight
                                                            }
                                                        }
                                                    }
                                                }
                                            }
                                            Component {
                                                id: mediaContentComponent

                                                Column {
                                                    id: mediaContent
                                                    readonly property bool seeking: !!roundPlayer.item?.seeking
                                                    readonly property int remaining: roundPlayer.item?.selected ? roundPlayer.item.remaining : audioDurationMs
                                                    width: contentColumn.width
                                                    spacing: 8

                                                        ChatMediaTile {
                                                        id: mediaPreview
                                                        width: parent.width
                                                        readonly property real previewAspectRatio: {
                                                            if (videoPreviewLoader.item && videoPreviewLoader.item.cachedAspectRatio > 0)
                                                                return videoPreviewLoader.item.cachedAspectRatio
                                                            if (canPreviewImage && mediaPreviewImageSource.status === Image.Ready && mediaPreviewImageSource.implicitHeight > 0)
                                                                return mediaPreviewImageSource.implicitWidth / mediaPreviewImageSource.implicitHeight
                                                            return isVideo ? (3 / 4) : (4 / 3)
                                                        }
                                                        height: {
                                                        if (bubble.videoNote) return width
                                                        const ratio = Math.max(0.2, previewAspectRatio)
                                                            const fittedHeight = width / ratio
                                                            return Math.max(180, Math.min(360, fittedHeight))
                                                        }
                                                        circular: bubble.videoNote
                                                        radius: circular ? width / 2 : bubble.previewRadius
                                                        color: Qt.alpha(bubble.foreground, 0.08)

                                                        readonly property bool canPreviewImage: isImage && fileDownloaded && fileLocalPath.length > 0
                                                        readonly property bool canPreviewVideo: isVideo && fileDownloaded && fileLocalPath.length > 0
                                                        readonly property string mediaUrl: mainWindow.toLocalFileUrl(fileLocalPath)

                                                        Loader {
                                                            id: roundPlayer
                                                            z: 1
                                                            anchors.fill: parent
                                                            active: bubble.videoNote && mediaPreview.canPreviewVideo && !fileTransferPending
                                                                && delegateItem.isInViewport && mainPagePage.visible && !AppSession.locked
                                                                && Qt.application.state === Qt.ApplicationActive
                                                            sourceComponent: VideoNotePlayer {
                                                                player: notePlayback
                                                                inputUrl: mediaPreview.mediaUrl
                                                                canPlay: !voiceMessageManager.recording && !callManager.callStatus
                                                                accent: theme.accent
                                                                holdInterval: mainPagePage.menuHoldMs
                                                                onActivated: {
                                                                    voiceMessageManager.stopPlayback()
                                                                    delegateItem.describePlayback()
                                                                }
                                                                onPlaybackStarted: messageModel.markVideoNotePlayed(messageId)
                                                                onHoldRequested: (area, mouse) => delegateItem.holdMedia(area, mouse)
                                                            }
                                                        }
                                                        Loader {
                                                            id: videoPreviewLoader
                                                            anchors.fill: parent
                                                            active: mediaPreview.canPreviewVideo && delegateItem.isInViewport
                                                                && (!bubble.videoNote || (roundPlayer.active && !roundPlayer.item?.selected))
                                                            visible: active

                                                            sourceComponent: Item {
                                                                id: videoPreviewItem
                                                                anchors.fill: parent

                                                                property real cachedAspectRatio: 0
                                                                AudioOutput {
                                                                    id: previewAudioOutput
                                                                    muted: true
                                                                }
                                                                ChatPreviewPlayer {
                                                                    livePreview: mainWindow.liveMediaPreviewEnabled && (!bubble.videoNote
                                                                        || (!noteLoader.active && !notePlayback.active
                                                                            && !voiceMessageManager.playingMessageId))
                                                                    keyboardInMotion: mainPagePage.keyboardInMotion
                                                                    inputUrl: mediaPreview.mediaUrl
                                                                    audioOutput: previewAudioOutput
                                                                    videoOutput: previewVideoOutput
                                                                }
                                                                VideoOutput {
                                                                    id: previewVideoOutput
                                                                    anchors.fill: parent
                                                                    anchors.margins: bubble.videoNote ? -2 : 0
                                                                    visible: true
                                                                    fillMode: VideoOutput.PreserveAspectCrop

                                                                    onSourceRectChanged: {
                                                                        if (sourceRect.height > 0) {
                                                                            videoPreviewItem.cachedAspectRatio = sourceRect.width / sourceRect.height
                                                                            mainChatContainer.followBottomIfNeeded()
                                                                        }
                                                                    }
                                                                }
                                                            }
                                                        }

                                                        Image {
                                                            id: mediaPreviewImageSource
                                                            anchors.fill: parent
                                                            visible: mediaPreview.canPreviewImage
                                                            source: mediaPreview.canPreviewImage ? mediaPreview.mediaUrl : ""
                                                            fillMode: Image.PreserveAspectCrop
                                                            asynchronous: true
                                                            cache: false
                                                            smooth: true
                                                            antialiasing: true
                                                            onStatusChanged: {
                                                                if (status === Image.Ready)
                                                                    mainChatContainer.followBottomIfNeeded()
                                                            }
                                                            onImplicitHeightChanged: mainChatContainer.followBottomIfNeeded()
                                                        }

                                                        Rectangle {
                                                            anchors.fill: parent
                                                            visible: !mediaPreview.canPreviewImage && !mediaPreview.canPreviewVideo
                                                            color: Qt.rgba(0, 0, 0, 0.14)
                                                        }

                                                        Rectangle {
                                                            anchors.left: parent.left
                                                            anchors.right: parent.right
                                                            anchors.bottom: parent.bottom
                                                            visible: !fileDownloaded
                                                            height: 52
                                                            color: Qt.rgba(0, 0, 0, 0.40)

                                                            Column {
                                                                anchors.fill: parent
                                                                anchors.margins: 10
                                                                spacing: 2

                                                                Text {
                                                                    width: parent.width
                                                                    text: fileName.length > 0 ? fileName : model.text
                                                                    textFormat: Text.PlainText
                                                                    color: "white"
                                                                    font.pixelSize: 12
                                                                    font.family: geologicaFont.name
                                                                    font.weight: Font.DemiBold
                                                                    elide: Text.ElideMiddle
                                                                }

                                                                Text {
                                                                    width: parent.width
                                                                    text: (fileTransferPending ? fileTransferStatusText : qsTr("Download media"))
                                                                          + (fileSize > 0 ? " • " + mainWindow.formatFileSize(fileSize) : "")
                                                                    color: Qt.rgba(1, 1, 1, 0.82)
                                                                    font.pixelSize: 11
                                                                    font.family: geologicaFont.name
                                                                    elide: Text.ElideRight
                                                                }
                                                            }
                                                        }

                                                        Rectangle {
                                                            anchors.centerIn: parent
                                                            z: 1
                                                            width: 54
                                                            height: 54
                                                            radius: 27
                                                            visible: fileTransferPending || !fileDownloaded || (isVideo && !bubble.videoNote)
                                                            color: Qt.rgba(0, 0, 0, 0.42)

                                                            ColorImage {
                                                                anchors.centerIn: parent
                                                                width: 20
                                                                height: 20
                                                                source: fileTransferPending
                                                                        ? "resources/cancel.svg"
                                                                        : (!fileDownloaded ? "resources/download.svg" : "resources/play.svg")
                                                                accentColor: "white"
                                                            }

                                                            MouseArea {
                                                                id: mediaActionArea
                                                                pressAndHoldInterval: mainPagePage.menuHoldMs
                                                                onPressAndHold: mouse => delegateItem.holdMedia(mediaActionArea, mouse)
                                                                anchors.fill: parent
                                                                cursorShape: Qt.PointingHandCursor
                                                                onClicked: {
                                                                    if (fileTransferPending) {
                                                                        if (!isOwn) {
                                                                            fileTransferManager.cancelDownload(
                                                                                contactsModel.getServer(chats.currentIndex),
                                                                                contactsModel.getPubKeyFingerprint(chats.currentIndex),
                                                                                messageId
                                                                            )
                                                                        } else {
                                                                            fileTransferManager.cancelUpload(
                                                                                contactsModel.getServer(chats.currentIndex),
                                                                                contactsModel.getPubKeyFingerprint(chats.currentIndex),
                                                                                messageId
                                                                            )
                                                                        }
                                                                    } else if (!fileDownloaded) {
                                                                        fileTransferManager.downloadFile(
                                                                            contactsModel.getServer(chats.currentIndex),
                                                                            contactsModel.getPubKeyFingerprint(chats.currentIndex),
                                                                            messageId
                                                                        )
                                                                    } else {
                                                                        mainWindow.openMediaViewer(
                                                                            fileLocalPath,
                                                                            isVideo,
                                                                            fileName.length > 0 ? fileName : model.text
                                                                        )
                                                                    }
                                                                }
                                                            }
                                                        }

                                                        MouseArea {
                                                            id: mediaPreviewArea
                                                            pressAndHoldInterval: mainPagePage.menuHoldMs
                                                            onPressAndHold: mouse => delegateItem.holdMedia(mediaPreviewArea, mouse)
                                                            anchors.fill: parent
                                                            enabled: !bubble.videoNote && !fileTransferPending && fileDownloaded
                                                            cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                                                            onClicked: {
                                                                mainWindow.openMediaViewer(
                                                                    fileLocalPath,
                                                                    isVideo,
                                                                    fileName.length > 0 ? fileName : model.text
                                                                )
                                                            }
                                                        }
                                                    }
                                                }
                                            }
                                            Component {
                                                id: fileContentComponent

                                                ChatFileRow {
                                                    id: standaloneFile
                                                    width: contentColumn.width
                                                    document: delegateItem.documentFor(null)
                                                    details: mainWindow.documentDetails(document.name, document.size)
                                                    fileIcon: mainWindow.fileTypeIcon(document.name)
                                                    foreground: bubble.foreground
                                                    iconColor: bubble.accented ? theme.accent : theme.background
                                                    secondary: bubble.secondaryForeground
                                                    busy: fileTransferPending
                                                    progress: fileTransferProgress
                                                    status: fileTransferStatusText
                                                    onActivated: openDocumentDialog.ask(document)
                                                    onCancelRequested: {
                                                        if (isOwn)
                                                            fileTransferManager.cancelUpload(document.server, document.contact, document.mid)
                                                        else
                                                            fileTransferManager.cancelDownload(document.server, document.contact, document.mid)
                                                    }
                                                    onMenuRequested: (x, y) => delegateItem.openMessageMenu(x, y, document, standaloneFile)
                                                }
                                            }
                                            Component {
                                                id: stickerComponent
                                                Item {
                                                    Accessible.role: Accessible.Graphic
                                                    Accessible.name: model.text
                                                    implicitHeight: bubble.stickerWidth * bubble.emoteLayout.single.height / bubble.emoteLayout.single.width
                                                    AnimatedImage {
                                                        anchors.centerIn: parent
                                                        width: bubble.stickerWidth
                                                        height: parent.height
                                                        source: bubble.emoteLayout.single.source
                                                        fillMode: Image.PreserveAspectFit
                                                        cache: false
                                                        asynchronous: true
                                                        playing: delegateItem.isInViewport && Application.state === Qt.ApplicationActive
                                                        paused: mainPagePage.keyboardInMotion
                                                    }
                                                }
                                            }
                                            Component {
                                                id: textContentComponent
                                                MessageBody {
                                                    id: messageBody
                                                    host: mainWindow
                                                    backdrop: messagesContainer
                                                    mobile: Platform.isMobile
                                                    foreground: bubble.foreground
                                                    layout: bubble.emoteLayout
                                                    playing: visible && delegateItem.isInViewport && Application.state === Qt.ApplicationActive && !mainPagePage.keyboardInMotion
                                                    onOpenLink: url => openDocumentDialog.askLink(url)
                                                    onTapped: position => delegateItem.openMessageMenu(position.x, position.y, null, messageBody)
                                                    onCopyCode: text => ClipboardHelper.setText(text)
                                                    onCodeToggled: delegateItem.layoutAfterCodeToggle()
                                                }
                                            }
                                            Component {
                                                id: callContentComponent
                                                CallMessageContent {
                                                    surface: bubble
                                                    outgoing: isOwn
                                                    missed: delegateItem.isMissedCall
                                                    pinned: model.messagePinned
                                                    timeText: model.callDurationSec > 0
                                                        ? model.time + " · " + mainWindow.formatDuration(model.callDurationSec * 1000)
                                                        : model.time
                                                }
                                            }
                                            Item {
                                                width: parent.width
                                                height: Math.max(isCall ? 0 : statusRow.implicitHeight, reactionLoader.implicitHeight, bubble.videoNote ? 16 : 0)
                                                visible: !isCall || reactionLoader.active
                                                Row {
                                                    id: noteTime
                                                    visible: bubble.videoNote
                                                    anchors.left: parent.left
                                                    anchors.verticalCenter: parent.verticalCenter
                                                    spacing: 5
                                                    Text {
                                                        text: bubble.videoNote ? mainWindow.formatDuration(messageContentLoader.item?.remaining ?? audioDurationMs) : ""
                                                        color: bubble.secondaryForeground
                                                        font.pixelSize: 12
                                                        font.weight: Font.Medium
                                                    }
                                                    Rectangle {
                                                        visible: bubble.videoNote && !videoNotePlayed
                                                        anchors.verticalCenter: parent.verticalCenter
                                                        width: 6
                                                        height: 6
                                                        radius: 3
                                                        color: theme.accent
                                                    }
                                                }
                                                Loader {
                                                    id: reactionLoader
                                                    anchors.left: parent.left
                                                    anchors.leftMargin: bubble.videoNote ? noteTime.width + 10 : 0
                                                    anchors.verticalCenter: parent.verticalCenter
                                                    // Keep the last chip alive until its exit completes.
                                                    readonly property bool hasReaction: !!model.ownReaction || !!model.peerReaction
                                                    property bool ready: false
                                                    active: false
                                                    Component.onCompleted: {
                                                        active = hasReaction
                                                        ready = true
                                                    }
                                                    onHasReactionChanged: if (ready && hasReaction) active = true
                                                    sourceComponent: MessageReactions {
                                                        playEntrance: reactionLoader.ready
                                                        onEmptied: if (!reactionLoader.hasReaction) reactionLoader.active = false
                                                        own: model.ownReaction
                                                        peer: model.peerReaction
                                                        ownAvatar: mainPagePage.ownAvatar
                                                        peerAvatar: headerAvatarImg.source.toString()
                                                        peerName: contactNameText.firstName
                                                        accent: bubble.foreground
                                                        base: bubble.accented ? theme.accent : theme.background
                                                        animate: delegateItem.isInViewport && !mainPagePage.keyboardInMotion
                                                                 && (!mainPagePage.isMobileLayout || !messagesList.moving)
                                                        onPicked: code => messageModel.toggleReaction(delegateItem.messageId, code)
                                                    }
                                                }
                                                Row { // time and status
                                                    id: statusRow
                                                    visible: !isCall
                                                    anchors.right: parent.right
                                                    anchors.bottom: parent.bottom
                                                    spacing: 4
                                                    ColorImage {
                                                        visible: model.messagePinned
                                                        width: 12
                                                        height: width
                                                        anchors.verticalCenter: parent.verticalCenter
                                                        source: "resources/pin-solid.svg"
                                                        accentColor: bubble.secondaryForeground
                                                        opacity: 0.7
                                                    }
                                                    Text { // time
                                                        text: model.time
                                                        font.pixelSize: 10
                                                        color: bubble.secondaryForeground
                                                        opacity: 0.7
                                                    }
                                                    ColorImage { // message status
                                                        visible: isOwn && !mainPagePage.savedChatOpen
                                                        width: 12; height: 12
                                                        accentColor: theme.accent
                                                        anchors.verticalCenter: parent.verticalCenter
                                                        source: MessageDisplay.statusIcon(isSended, isReceived, isReaded)

                                                        effectMaskSpreadAtMin: 1.2
                                                        effectMaskThresholdMin: 0.55

                                                        MouseArea {
                                                            anchors.fill: parent
                                                            cursorShape: Qt.PointingHandCursor
                                                            onClicked: {
                                                                stack.push(messageStatusInfoPage)
                                                            }
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                            // Follow the space reserved for the header, pins, player and reply.
                            FloatingPanelFades {
                                topHeight: messagesList.anchors.topMargin
                                bottomHeight: chatInputBar.visible ? messagesList.anchors.bottomMargin : 0
                            }
                        } // messagesContainer
                        // Active reply draft (the message currently being quoted
                        // in the composer). Populated from the message context menu
                        // or a swipe-to-reply, cleared on send or cancel.
                        QtObject {
                            id: replyDraft
                            property bool active: false
                            property double replyToId: 0
                            property string preview: ""
                            property var formats: []
                            property string kind: ""
                            property bool isOwn: false
                            function start(id, own, k, p) {
                                replyToId = id
                                isOwn = own
                                kind = k || ""
                                preview = p || ""
                                formats = messageModel.formatsForReply(id, preview)
                                active = true
                                messageInput.forceActiveFocus()
                            }
                            function clear() {
                                active = false
                                replyToId = 0
                                preview = ""
                                formats = []
                                kind = ""
                                isOwn = false
                            }
                        }

                        DesktopAttachments {
                            id: desktopAttachments
                            host: mainWindow
                            glass: glassPreferences
                            font.family: geologicaFont.name
                            onAddRequested: chatInputBar.pickAttachments(mediaMode)
                            allowSecret: !mainPagePage.savedChatOpen
                            onSendRequested: (paths, asFiles, caption, seconds) => {
                                if (chats.currentIndex < 0 || mainChatContainer.currentContactRevoked
                                        || server !== contactsModel.getServer(chats.currentIndex)
                                        || contact !== contactsModel.getPubKeyFingerprint(chats.currentIndex)) {
                                    close()
                                    return
                                }
                                const reply = replyDraft.active
                                const sent = seconds >= 0
                                    ? fileTransferManager.sendSecretMedia(server, contact, paths, [], seconds, caption)
                                    : fileTransferManager.sendFilesSeparately(server, contact, paths, asFiles, caption,
                                        reply ? replyDraft.replyToId : 0, reply ? replyDraft.preview : "",
                                        reply ? replyDraft.kind : "", reply && replyDraft.isOwn)
                                if (!sent) {
                                    showMissingFile()
                                    return
                                }
                                replyDraft.clear()
                                messageInput.clear()
                                close()
                                mainChatContainer.followBottomAfterOpen()
                            }
                            onClosed: if (chatInputBar.visible) messageInput.forceActiveFocus()
                        }
                        Connections {
                            target: fileTransferManager
                            function onFilesPicked(serverId, contactPubKey, items, mediaOnly) {
                                if (AppSession.locked) return
                                if (chats.currentIndex < 0 || mainChatContainer.currentContactRevoked
                                        || serverId !== contactsModel.getServer(chats.currentIndex)
                                        || contactPubKey !== contactsModel.getPubKeyFingerprint(chats.currentIndex))
                                    return
                                desktopAttachments.present(serverId, contactPubKey, items, mediaOnly, view.visibleEditorText)
                            }
                            function onSaveToDownloadsRequested(localPath, fileName) {
                                mainWindow.saveToDownloads(localPath, fileName)
                            }
                        }

                        Column {
                            id: composeExtras
                            readonly property bool floating: mainChatContainer.floatingPanels
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.leftMargin: floating ? 8 : 5 + mainChatContainer.desktopContentInset
                            anchors.rightMargin: floating ? 8 : 5 + mainChatContainer.desktopContentInset
                            anchors.bottom: chatInputBar.top
                            // Lift off the input pill so the strips read as separate
                            // floating cards instead of fusing with the composer.
                            anchors.bottomMargin: floating ? 8 : 0
                            spacing: floating ? 6 : 0

                            ContinuousRectangle {
                                id: replyStrip
                                x: inputBarBg.x - composeExtras.x
                                width: inputBarBg.width
                                visible: replyDraft.active
                                height: visible ? 48 : 0
                                radius: composeExtras.floating ? 18 : 0
                                color: glassPreferences.active ? "transparent"
                                     : composeExtras.floating ? mainWindow.chatPanelSurface : theme.background

                                WallpaperGlass {
                                    anchors.fill: parent
                                    visible: replyStrip.visible && glassPreferences.active
                                    preferences: glassPreferences
                                    backdropItem: messagesContainer
                                    sampleOrigin: Qt.point(composeExtras.x + replyStrip.x - messagesContainer.x,
                                                           composeExtras.y + replyStrip.y - messagesContainer.y)
                                    cornerRadius: replyStrip.radius
                                    backdrop: theme.background
                                }
                                PanelBorder {
                                    visible: composeExtras.floating
                                    edgeColor: glassPreferences.active ? mainWindow.glassBorderColor : mainWindow.chatPanelBorderColor
                                }

                                ColorImage {
                                    id: replyStripIcon
                                    source: "resources/reply.svg"
                                    accentColor: theme.accent
                                    width: 20
                                    height: 20
                                    anchors.left: parent.left
                                    anchors.leftMargin: 10
                                    anchors.verticalCenter: parent.verticalCenter
                                }
                                Rectangle {
                                    id: replyStripBar
                                    width: 2
                                    radius: 1
                                    height: 30
                                    color: theme.accent
                                    anchors.left: replyStripIcon.right
                                    anchors.leftMargin: 10
                                    anchors.verticalCenter: parent.verticalCenter
                                }
                                MouseArea {
                                    id: replyStripClose
                                    width: 34
                                    height: 34
                                    anchors.right: parent.right
                                    anchors.rightMargin: 8
                                    anchors.verticalCenter: parent.verticalCenter
                                    onClicked: replyDraft.clear()
                                    cursorShape: Qt.PointingHandCursor
                                    CloseGlyph {
                                        anchors.centerIn: parent
                                        width: 12
                                        color: theme.halfAccent
                                    }
                                }
                                Column {
                                    anchors.left: replyStripBar.right
                                    anchors.leftMargin: 10
                                    anchors.right: replyStripClose.left
                                    anchors.rightMargin: 8
                                    anchors.verticalCenter: parent.verticalCenter
                                    spacing: 2
                                    Text {
                                        text: mainWindow.replyAuthorName(replyDraft.isOwn, contactsModel.getFirstName(chats.currentIndex), contactsModel.getLastName(chats.currentIndex))
                                        color: theme.accent
                                        font.family: geologicaFont.name
                                        font.pixelSize: 12
                                        font.weight: Font.DemiBold
                                        elide: Text.ElideRight
                                        width: parent.width
                                    }
                                    ReplyPreview {
                                        active: replyDraft.active
                                        label: mainWindow.replyLabel(replyDraft.kind, replyDraft.preview)
                                        formats: replyDraft.formats
                                        foreground: theme.halfAccent
                                        animate: !mainPagePage.keyboardInMotion
                                        width: parent.width
                                    }
                                }
                                // Tapping the strip (anywhere but the close button) jumps to
                                // the quoted message, same pulse as tapping a reply bubble.
                                MouseArea {
                                    anchors.left: parent.left
                                    anchors.top: parent.top
                                    anchors.bottom: parent.bottom
                                    anchors.right: replyStripClose.left
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: messagesList.jumpToRepliedMid(replyDraft.replyToId)
                                }
                            }
                        }

                        Rectangle {
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.bottom: composeExtras.top
                            visible: !mainChatContainer.floatingPanels && chatInputBar.visible
                            height: visible ? 1 : 0
                            color: mainWindow.glassBorderColor
                        }

                        ChatDownButton {
                            host: mainWindow
                            glass: glassPreferences
                            backdrop: messagesContainer
                            id: jumpToLatest
                            width: 44
                            height: width
                            anchors.right: parent.right
                            anchors.rightMargin: messagesList.anchors.rightMargin
                            anchors.bottom: revokedNotice.visible ? revokedNotice.top : composeExtras.top
                            anchors.bottomMargin: -height + (height + 10) * opacity
                            visible: messagesList.scrollingTowardEnd && !messagesList.atYBeginning
                                     && !messagesList.atYEnd && messagesList.contentHeight > messagesList.height
                            onVisibleChanged: if (visible) slideIn.restart()
                            NumberAnimation {
                                id: slideIn
                                target: jumpToLatest
                                property: "opacity"
                                from: 0
                                to: 1
                                duration: 190
                                easing.type: Easing.OutCubic
                            }
                            Accessible.name: qsTr("Scroll to latest message")
                            focusPolicy: Qt.TabFocus
                            onClicked: {
                                messagesList.cancelFlick()
                                mainChatContainer.followBottomAfterOpen()
                            }
                        }

                        // The composer samples the conversation behind the input controls.
                        // Declared before chatInputBar so it paints behind the row;
                        // padded out past the row so the buttons sit inside the pill.
                        WallpaperGlass {
                            anchors.fill: inputBarBg
                            visible: inputBarBg.visible && glassPreferences.active
                            preferences: glassPreferences
                            backdropItem: messagesContainer
                            cornerRadius: inputBarBg.radius
                            backdrop: theme.background
                        }
                        GlassFieldSurface {
                            id: inputBarBg
                            color: glassPreferences.active ? "transparent" : baseColor
                            visible: chatInputBar.visible
                            radius: mainChatContainer.floatingPanels ? (view.Layout.minimumHeight - anchors.topMargin - anchors.bottomMargin) / 2 : 0
                            anchors.fill: chatInputBar
                            anchors.topMargin: mainChatContainer.floatingPanels ? -4 : 0
                            anchors.bottomMargin: mainChatContainer.floatingPanels ? -4 : 0
                            anchors.leftMargin: mainChatContainer.floatingPanels ? -6 : -chatInputBar.anchors.leftMargin
                            // No right overhang: the pill ends at the composer's right
                            // edge so the accent send circle lands flush in the corner.
                            anchors.rightMargin: mainChatContainer.floatingPanels ? 0 : -chatInputBar.anchors.rightMargin
                            baseColor: mainChatContainer.floatingPanels ? mainWindow.chatPanelSurface : theme.background
                            edgeColor: mainChatContainer.floatingPanels ? mainWindow.glassBorderColor : "transparent"
                        }
                        RowLayout {
                            id: chatInputBar
                            readonly property bool hasText: view.visibleEditorText.trim().length > 0
                            readonly property bool floating: mainChatContainer.floatingPanels
                            readonly property int singleLineHeight: floating ? 38 : 48
                            readonly property int actionWidth: floating ? 44 : 38
                            spacing: 2
                            // Android IME reset logic удалена

                            // Insert a picked emoji at the caret (or at the end if the
                            // field was never focused), then keep the caret after it.
                            function insertEmoji(emoji) {
                                var pos = messageInput.selectionStart
                                if (pos < messageInput.selectionEnd)
                                    messageInput.remove(pos, messageInput.selectionEnd)
                                // An emoji-only line renders with a visibly shorter cursor and
                                // field height than a mixed line — Qt computes a line's cursor/
                                // content metrics only from the font engines actually present ON
                                // it, and the bundled color-emoji fallback's own metrics run
                                // smaller than the primary Latin font. Anchoring the very first
                                // emoji into an empty field with an invisible zero-width space
                                // keeps a normal-metrics character on that line, so it never
                                // shrinks in the first place — stripped everywhere it matters
                                // (view.visibleEditorText, the placeholder) and never sent.
                                if (messageInput.text.length === 0) {
                                    messageInput.insert(pos, "\u200B")
                                    pos += 1
                                }
                                messageInput.insert(pos, emoji)
                                messageInput.cursorPosition = pos + emoji.length
                            }

                            function sendCurrentMessage() {
                                // Capture the text (incl. any IME pre-edit) BEFORE committing:
                                // committing can transiently empty visibleEditorText (pre-edit
                                // cleared before `text` catches up), which on mobile made a
                                // send tap dismiss the keyboard yet drop the message.
                                const draft = view.visibleEditorText
                                const trimmed = draft.trim()
                                let formats = emoteEditor.formats(draft.indexOf(trimmed), trimmed.length)
                                // Preserve indentation and literal trailing emoticons in code.
                                const hasCode = formats.some(range => (range[2] & 16) !== 0)
                                const oldText = hasCode ? draft : messageInput.finishEmoticon(trimmed)
                                if (hasCode && draft !== trimmed)
                                    formats = emoteEditor.formats(0, draft.length)
                                Qt.inputMethod.commit()
                                if (trimmed.length === 0)
                                    return

                                const contactPubKey = contactsModel.getPubKeyFingerprint(chats.currentIndex)
                                const contactServer = contactsModel.getServer(chats.currentIndex)
                                const localOnly = contactsModel.isSaved(chats.currentIndex)

                                // Snapshot + consume the reply draft before clearing it.
                                const rActive = replyDraft.active
                                const rTo = rActive ? replyDraft.replyToId : 0
                                const rPreview = rActive ? replyDraft.preview : ""
                                const rKind = rActive ? replyDraft.kind : ""
                                const rIsOwn = rActive ? replyDraft.isOwn : false

                                messageInput.clear()
                                const mid = messageModel.uniqId()
                                const messageTimestamp = Math.floor(Date.now() / 1000)
                                // Snapshot the disappearing-message timer now and send it
                                // with the message so the recipient stores the same TTL we
                                // do (see connectionpayloadprocessor: "timer" field).
                                const msgTimer = contactsModel.getTimerValue(chats.currentIndex)
                                console.log("mid = "   + mid)
                                replyDraft.clear()

                                messageModel.sendMessage(mid, contactServer, contactPubKey, oldText, messageTimestamp, rTo, rPreview, rKind, rIsOwn, formats)
                                messagesList.positionViewAtEnd()
                                chats.revealCurrentChat()
                                if (localOnly)
                                    return
                                MainSignals.emitMessageSended(mid, contactServer, contactPubKey, oldText, messageTimestamp, rTo, rPreview, rKind, rIsOwn, formats)
                                Qt.callLater(function() {
                                    var payload = {
                                        type: "text",
                                        timestamp: messageTimestamp,
                                        text: oldText,
                                        message_id: mid,
                                        timer: msgTimer
                                    }
                                    if (formats.length)
                                        payload.formats = formats
                                    const emotes = Emotes.references(payload.text)
                                    if (emotes.length)
                                        payload.custom_emotes = emotes
                                    if (rTo && rTo > 0) {
                                        payload.reply_to = rTo
                                        payload.reply_preview = rPreview
                                        payload.reply_kind = rKind
                                        payload.reply_author_is_sender = rIsOwn
                                    }
                                    connections.e2eSendJSON(contactServer,
                                        contactPubKey,
                                        JSON.stringify(payload),
                                        function(status) {
                                            if (status === "delivered") {
                                                console.log("Message " + mid + " delivered successfully")
                                                messageModel.updateMessageSendedStatus(contactServer, contactPubKey, mid)
                                                messageModel.updateMessageDeliveredStatus(contactServer, contactPubKey, mid)
                                                MainSignals.emitMessageStatusDelivered(mid, contactServer, contactPubKey)
                                            } else if (status === "received") {
                                                console.log("Server received message " + mid)
                                                messageModel.updateMessageSendedStatus(contactServer, contactPubKey, mid)
                                                MainSignals.emitMessageStatusSended(mid, contactServer, contactPubKey)
                                            }
                                        }
                                    )
                                })
                            }
                            visible: !mainChatContainer.currentContactRevoked
                            anchors.bottom: parent.bottom
                            // Android keeps the same clearance through every IME frame.
                            readonly property real bottomClearance: !mainPagePage.isMobileLayout
                                ? (mainChatContainer.floatingPanels ? 12 : 0)
                                : mainWindow.emojiPanelHeight > 0
                                    ? mainWindow.emojiPanelBottom + mainWindow.emojiPanelGap + (mainChatContainer.floatingPanels ? 4 : 0)
                                    : (Platform.isAndroid || Qt.inputMethod.visible ? 30 : 22)
                            anchors.bottomMargin: parent.height - mainChatContainer.visibleChatHeight + bottomClearance
                            anchors.left: parent.left
                            anchors.right: parent.right

                            // Left: 14 − 6px inputBarBg overhang ≈ 8px gap (matches the
                            // header). Right: 8 with no overhang, so the pill edge — and the
                            // accent send circle nested in its right cap — sits flush at 8px.
                            anchors.leftMargin: mainChatContainer.floatingPanels ? 14 : mainChatContainer.desktopContentInset
                            anchors.rightMargin: mainChatContainer.floatingPanels ? 8 : mainChatContainer.desktopContentInset

                            function pickAttachments(mediaOnly) {
                                attachOptionsPopup.close()
                                if (chats.currentIndex < 0 || voiceMessageManager.recording || mainChatContainer.currentContactRevoked)
                                    return
                                emojiPicker.close()
                                Qt.inputMethod.commit()
                                fileTransferManager.pickFilesForStaging(contactsModel.getServer(chats.currentIndex),
                                    contactsModel.getPubKeyFingerprint(chats.currentIndex), mediaOnly)
                            }

                            // Floating bars put emoji on the left and attachments beside the send button.
                            component ComposerSlot: Item {
                                visible: !voiceMessageManager.recording
                                Layout.preferredWidth: chatInputBar.floating ? 34 : 38
                                Layout.preferredHeight: chatInputBar.singleLineHeight
                                Layout.alignment: Qt.AlignBottom
                            }
                            ComposerSlot {
                                id: leadingSlot
                                Layout.leftMargin: chatInputBar.floating ? 2 : 0
                            }

                            BottomButton {
                                id: emojiButton
                                parent: chatInputBar.floating ? leadingSlot : trailingSlot
                                anchors.fill: parent
                                focusPolicy: Qt.NoFocus
                                icon.source: (Platform.isMobile && emojiPicker.visible) ? "resources/keyboard.svg" : "resources/smile.svg"
                                icon.color: theme.accent
                                icon.width: chatInputBar.floating ? 26 : 24
                                icon.height: chatInputBar.floating ? 26 : 24

                                onClicked: {
                                    if (chats.currentIndex === -1)
                                        return

                                    if (Platform.isMobile) {
                                        // Mobile: the picker docks at the bottom and REPLACES the
                                        // keyboard (like Telegram) instead of floating above this
                                        // button — toggling it means swapping which one occupies
                                        // that screen space.
                                        if (emojiPicker.visible) {
                                            emojiPicker.switchToKeyboard(messageInput)
                                        } else {
                                            // Capture the keyboard's current (or last-known) height
                                            // so the panel replaces it at the same size with no
                                            // layout jump. Keep the reservation at least as tall
                                            // as the panel when the keyboard is mid-animation.
                                            mainWindow.emojiPanelHeight = Math.max(220, AndroidSystemUi.keyboardHeight > 0
                                                    ? AndroidSystemUi.keyboardHeight
                                                    : (mainWindow.lastKnownKeyboardHeight > 0 ? mainWindow.lastKnownKeyboardHeight : 280))
                                            // Drop focus so Qt's Android integration hides the real
                                            // keyboard, but keep the caret rendered — it reads as
                                            // "still in the field", just typing via the panel instead.
                                            Qt.inputMethod.commit()
                                            messageInput.focus = false
                                            emojiPicker.open()
                                        }
                                        return
                                    }

                                    // Desktop: a small floating bubble above this button.
                                    if (emojiPicker.visible)
                                        emojiPicker.close()
                                    else
                                        emojiPicker.open()
                                    // Only reclaim focus if the tap actually took it away.
                                    if (!messageInput.activeFocus)
                                        messageInput.forceActiveFocus()
                                }

                                EmojiPicker {
                                    id: emojiPicker
                                    backdrop: Platform.isMobile ? messageWallpaper : messagesContainer
                                    keyboardInMotion: mainPagePage.keyboardInMotion
                                    // Desktop: a small bubble floating above the smile button.
                                    // Mobile: docks full-width at the bottom of the window,
                                    // replacing the keyboard's screen space (mainWindow.
                                    // emojiPanelHeight, reserved in `stack`'s bottomMargin above).
                                    parent: Platform.isMobile ? mainWindow.contentItem : emojiButton
                                    // Mobile: inset 8px from the left edge (paired with the
                                    // width below) so the docked panel doesn't sit flush to
                                    // the screen and matches the right-side gutter.
                                    x: Platform.isMobile ? 8 : chatInputBar.floating ? 0 : parent.width - width
                                    // Mobile: shift up by safeBottomInset so the panel's bottom
                                    // edge lands where the nav bar starts, mirroring the real
                                    // keyboard (a system surface that always sits above the nav
                                    // bar). Without this, the docked panel — anchored flush to
                                    // contentItem's raw bottom — runs under the opaque 3-button
                                    // nav bar with no breathing room; gesture nav has a near-zero
                                    // safeBottomInset so the bug was invisible there. Add a little
                                    // extra (button-nav only, where safeBottomInset is non-zero) so
                                    // the panel doesn't just kiss the nav bar's top edge.
                                    y: Platform.isMobile ? (parent.height - height - mainWindow.safeBottomInset - mainWindow.emojiPanelBottom) : (-height - 8)
                                    // Mobile: full width minus an 8px gutter on each side
                                    // (x: 8 above), so the panel stays clear of the screen
                                    // edges instead of running edge-to-edge / off-screen.
                                    width: Platform.isMobile ? parent.width - 16 : 348
                                    height: Platform.isMobile ? Math.max(220, mainWindow.emojiPanelHeight) : 296
                                    onClosed: {
                                        if (Platform.isMobile)
                                            mainWindow.emojiPanelHeight = 0
                                    }
                                    onPicked: function(emoji) {
                                        chatInputBar.insertEmoji(emoji)
                                        if (!Platform.isMobile && !messageInput.activeFocus)
                                            messageInput.forceActiveFocus()
                                    }
                                    onBackspace: emoteEditor.pickerBackspace()
                                }
                            }

                            Item {
                                id: recordingPanel
                                visible: voiceMessageManager.recording
                                Layout.fillWidth: true
                                Layout.preferredHeight: view._cachedH

                                Row {
                                    anchors.left: parent.left
                                    anchors.leftMargin: 8
                                    anchors.verticalCenter: parent.verticalCenter
                                    spacing: 8

                                    Rectangle {
                                        id: recordingDot
                                        anchors.verticalCenter: parent.verticalCenter
                                        width: 9
                                        height: width
                                        radius: width / 2
                                        color: theme.redAccent

                                        Timer {
                                            interval: 520
                                            repeat: true
                                            running: recordingPanel.visible
                                            onRunningChanged: recordingDot.opacity = 1
                                            onTriggered: recordingDot.opacity = 1 - recordingDot.opacity
                                        }
                                    }

                                    Text {
                                        readonly property int tenths: Math.floor(voiceMessageManager.recordingDurationMs / 100)
                                        text: String(Math.floor(tenths / 600)).padStart(2, "0") + ":"
                                              + String(Math.floor(tenths / 10) % 60).padStart(2, "0")
                                              + Qt.locale().decimalPoint + (tenths % 10)
                                        anchors.verticalCenter: parent.verticalCenter
                                        color: theme.accent
                                        font.pixelSize: 14
                                        font.family: "Roboto"
                                    }
                                }

                                T.Button {
                                    id: cancelRecordingButton
                                    anchors.centerIn: parent
                                    anchors.horizontalCenterOffset: (chatInputBar.width - parent.width) / 2 - parent.x
                                    height: parent.height
                                    implicitWidth: implicitContentWidth + 24
                                    hoverEnabled: false
                                    text: qsTr("Cancel")
                                    contentItem: Text {
                                        text: cancelRecordingButton.text
                                        horizontalAlignment: Text.AlignHCenter
                                        verticalAlignment: Text.AlignVCenter
                                        font.family: "Roboto"
                                        font.pixelSize: 14
                                        font.weight: Font.Normal
                                        color: theme.accent
                                        opacity: 0.62
                                    }
                                    background: ContinuousRectangle {
                                        color: "transparent"
                                        border.width: cancelRecordingButton.visualFocus ? 1 : 0
                                        border.color: theme.lowAccent
                                        radius: 4
                                    }
                                    HoverHandler { cursorShape: Qt.PointingHandCursor }
                                    onClicked: voiceMessageManager.cancelRecording()
                                }
                            }

                            Item { // message input container
                                id: view
                                visible: !voiceMessageManager.recording
                                // The committed text with the in-progress IME pre-edit spliced
                                // in AT THE CURSOR, not appended. When the caret is moved back
                                // into the middle of the field (e.g. "Г| Б В" while "Г" is still
                                // composing), preeditText belongs at cursorPosition — plain
                                // `text + preeditText` would reorder it to "Б ВГ" on send.
                                readonly property string visibleEditorText: {
                                    var t = emoteEditor.plainText
                                    var p = messageInput.preeditText
                                    var result
                                    if (p.length === 0)
                                        result = t
                                    else {
                                        var pos = messageInput.cursorPosition
                                        result = emoteEditor.expandedText(0, pos) + p
                                            + emoteEditor.expandedText(pos, messageInput.length)
                                    }
                                    // Strip the zero-width-space metrics anchor (see
                                    // chatInputBar.insertEmoji) — purely a local rendering aid,
                                    // never meant to count toward "is the field empty" here or
                                    // reach the actual sent message text.
                                    return result.replace(/\u200B/g, "")
                                }
                                Layout.fillWidth: true
                                Layout.minimumWidth: 50
                                Layout.minimumHeight: chatInputBar.singleLineHeight
                                Layout.maximumHeight: 120
                                // Cached height — updated imperatively so Layout.preferredHeight only
                                // changes when lines actually change, not on every cursor X-movement.
                                property real _cachedH: chatInputBar.singleLineHeight
                                function _updateH() {
                                    // Keep the measured editor height while its recording replacement is visible.
                                    if (voiceMessageManager.recording)
                                        return
                                    var cr = messageInput.cursorRectangle
                                    var cursorBottom = cr.y + cr.height + messageInput.bottomPadding
                                    var h = Math.max(messageInput.implicitHeight, cursorBottom)
                                    _cachedH = Math.min(Math.max(chatInputBar.singleLineHeight, h), 120)
                                }
                                Connections {
                                    target: messageInput
                                    function onCursorRectangleChanged() { view._updateH() }
                                    function onImplicitHeightChanged() { view._updateH() }
                                }
                                Layout.preferredHeight: _cachedH
                                ScrollView {
                                    id: messageInputScrollView
                                    clip: true
                                    anchors.fill: parent
                                    contentWidth: width
                                    ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

                                TextArea {
                                    id: messageInput
                                    ContextMenu.menu: null
                                    textFormat: TextEdit.PlainText
                                    EmoteEditor {
                                        id: emoteEditor
                                        editor: messageInput
                                        pixelSize: messageInput.font.pixelSize
                                        playing: messageInput.visible && Application.state === Qt.ApplicationActive && !mainPagePage.keyboardInMotion
                                    }
                                    onInputMethodComposingChanged: if (!inputMethodComposing) Qt.callLater(emoteEditor.refresh)
                                    width: messageInputScrollView.width
                                    selectedTextColor: theme.background
                                    cursorDelegate: chatCaret.cursorDelegate
                                    leftPadding: chatInputBar.floating ? 8 : 6
                                    rightPadding: 10
                                    topPadding: chatInputBar.floating ? 9 : 16
                                    bottomPadding: topPadding
                                    enabled: !voiceMessageManager.recording
                                    persistentSelection: true
                                    selectionColor: theme.accent

                                    // Text emoticon → emoji autoreplace (":)" → 🙂, "<3" → ❤️, …).
                                    // Longer patterns are listed first so ">:(" wins over ":(".
                                    property bool _autoReplacing: false
                                    readonly property var _emoticons: [
                                        [">:(", "😠"], [":-)", "🙂"], [":-(", "🙁"], [":-D", "😀"],
                                        [":'(", "😢"], ["</3", "💔"], ["<3", "❤️"], [":)", "🙂"],
                                        [":(", "🙁"], [":D", "😀"], [";)", "😉"], [":P", "😛"],
                                        [":p", "😛"], [":o", "😮"], [":O", "😮"], ["8)", "😎"],
                                        [":*", "😘"], ["xD", "😆"], ["XD", "😆"], [":|", "😐"]
                                    ]
                                    // :p, :o and :D may also start an emote code. Resolve these
                                    // legacy shortcuts once the word is complete or sent.
                                    function finishEmoticon(value) {
                                        return value.replace(/(^|\s)(:[pPoOD])$/, function(all, space, face) {
                                            return space + (face === ":D" ? "😀" : (face.toLowerCase() === ":p" ? "😛" : "😮"))
                                        })
                                    }
                                    readonly property string emotePrefix: {
                                        if (!activeFocus || inputMethodComposing || selectionStart !== selectionEnd)
                                            return ""
                                        if (text.includes("```") && emoteEditor.inCode(cursorPosition)) return ""
                                        const match = text.slice(0, cursorPosition).match(/:([a-zA-Z0-9_]{2,64})$/)
                                        return match ? match[0].toLowerCase() : ""
                                    }
                                    EmojiPicker {
                                        id: emoteHints
                                        backdrop: messagesContainer
                                        keyboardInMotion: mainPagePage.keyboardInMotion
                                        width: emojiPicker.width
                                        filteredItems: messageInput.emotePrefix
                                            ? Emotes.items.filter(item => item.code.startsWith(messageInput.emotePrefix))
                                            : []
                                        visible: filteredItems.length > 0 && !emojiPicker.visible
                                        closePolicy: Popup.NoAutoClose
                                        y: -height - 8
                                        onPicked: function(code) {
                                            const end = messageInput.cursorPosition
                                            const start = end - messageInput.emotePrefix.length
                                            messageInput.remove(start, end)
                                            messageInput.insert(start, code)
                                            emojiPicker.pushRecent(code)
                                        }
                                    }
                                    // IME selection updates can re-emit textChanged for unchanged text.
                                    property string lastDraftText: ""
                                    onTextChanged: {
                                        if (text === lastDraftText) return
                                        lastDraftText = text
                                        // Skip our own edits and in-progress IME composition.
                                        if (_autoReplacing || preeditText.length > 0)
                                            return
                                        var pos = cursorPosition
                                        if (pos <= 0 || (text.includes("```") && emoteEditor.inCode(pos)))
                                            return
                                        var before = text.substring(0, pos)
                                        if (/\s$/.test(before)) {
                                            const prefix = before.slice(0, -1)
                                            const done = finishEmoticon(prefix)
                                            if (done !== prefix) {
                                                _autoReplacing = true
                                                remove(pos - 3, pos - 1)
                                                insert(pos - 3, done.slice(-2))
                                                cursorPosition = pos
                                                _autoReplacing = false
                                                return
                                            }
                                        }
                                        for (var i = 0; i < _emoticons.length; i++) {
                                            var pat = _emoticons[i][0]
                                            if (/^:[pPoOD]$/.test(pat)) continue
                                            if (before.length >= pat.length
                                                    && before.substring(before.length - pat.length) === pat) {
                                                var startIdx = pos - pat.length
                                                // Only fire on a word boundary so we don't mangle
                                                // things like "http:)" or ":D" mid-word.
                                                var prev = startIdx > 0 ? text.charAt(startIdx - 1) : " "
                                                if (startIdx === 0 || prev === " " || prev === "\n" || prev === "\t") {
                                                    _autoReplacing = true
                                                    remove(startIdx, pos)
                                                    insert(startIdx, _emoticons[i][1])
                                                    _autoReplacing = false
                                                }
                                                break
                                            }
                                        }
                                    }

                                    inputMethodHints: Qt.ImhMultiLine
                                    // Emoji fallback in the composer too (matches message text).
                                    font: Fonts.emoji("Roboto", chatInputBar.floating ? 15 : 14, Font.Normal)
                                    color: theme.accent
                                    wrapMode: Text.WrapAtWordBoundaryOrAnywhere
                                    onCursorRectangleChanged: {
                                        if (!activeFocus && !chatCaret.emojiPanelOpen) return
                                        var fl = messageInputScrollView.contentItem
                                        if (!fl || fl.height <= 0) return
                                        var bp = messageInput.bottomPadding
                                        function doScroll() {
                                            var h = fl.height
                                            if (fl.contentY > cursorRectangle.y)
                                                fl.contentY = cursorRectangle.y
                                            else if (fl.contentY + h < cursorRectangle.y + cursorRectangle.height + bp)
                                                fl.contentY = Math.max(0, cursorRectangle.y + cursorRectangle.height + bp - h)
                                        }
                                        // At max height fl.height is stable — scroll synchronously (no frame lag).
                                        // While growing, fl.height updates in polish; defer until after that.
                                        if (view._cachedH >= 120)
                                            doScroll()
                                        else
                                            Qt.callLater(doScroll)
                                    }
                                    background: Rectangle {
                                        color: "transparent"
                                        radius: 0
                                    }
                                    Material.foreground: theme.accent
                                    Material.background: "transparent"
                                    
                                    Item {
                                        id: messageInputPlaceholder
                                        width: parent.width - messageInput.leftPadding - messageInput.rightPadding
                                        height: placeholderLabel.implicitHeight
                                        anchors.left: parent.left
                                        anchors.leftMargin: messageInput.leftPadding
                                        anchors.verticalCenter: parent.verticalCenter
                                        // .replace strips the zero-width-space metrics anchor (see
                                        // chatInputBar.insertEmoji) so a field holding only that
                                        // invisible character still shows the placeholder.
                                        visible: messageInput.text.replace(/\u200B/g, "").length === 0 && messageInput.preeditText.length === 0

                                        Text {
                                            id: placeholderLabel
                                            width: parent.width
                                            text: qsTr("Type a message...")
                                            color: theme.lowAccent
                                            font.pixelSize: chatInputBar.floating ? 14 : 13
                                            font.family: "Roboto"
                                            elide: Text.ElideRight
                                        }
                                    }
                                    Keys.onPressed: event => {
                                        if (!Platform.isDesktop || event.modifiers !== Qt.ControlModifier) return
                                        const style = event.key === Qt.Key_B ? 1 : event.key === Qt.Key_I ? 2
                                                    : event.key === Qt.Key_U ? 4 : event.key === Qt.Key_E ? 32
                                                    : event.key === Qt.Key_M ? 16 : 0
                                        if (style) event.accepted = emoteEditor.toggleFormat(style)
                                    }
                                    Keys.onReturnPressed: (event) => {
                                        if (Platform.isDesktop && !(event.modifiers & Qt.ShiftModifier)) {
                                            event.accepted = true
                                            chatInputBar.sendCurrentMessage()
                                            return
                                        }
                                        event.accepted = false
                                    }
                                }
                                } // ScrollView

                                EmojiCaret {
                                    id: chatCaret
                                    anchors.fill: messageInputScrollView
                                    emojiPanelOpen: Platform.isMobile && emojiPicker.visible
                                    editor: messageInput
                                    viewport: messageInputScrollView.contentItem
                                    backdrop: messagesContainer
                                    clipboardAdapter: emoteEditor
                                    formatter: emoteEditor
                                }
                            }
                            Connections {
                                target: Platform.isAndroid && AndroidSystemUi.available ? AndroidSystemUi : null
                                function onKeyboardHeightChanged() {
                                    if (AndroidSystemUi.keyboardHeight > 0) {
                                        // Remembered so the emoji panel can match the keyboard's
                                        // height even if opened before the keyboard ever showed.
                                        mainWindow.lastKnownKeyboardHeight = AndroidSystemUi.keyboardHeight
                                    }
                                }
                            }
                            Connections { // !!!!!! onTextMessageReceived
                                target: connections
                                function onTextMessageReceived(serverId, fromPubKey, message, mid) {
                                    if (AppSession.locked) return
                                    const notify = Settings.getBoolSetting("notificationsEnabled")
                                                && !contactsModel.notificationsMuted(serverId, fromPubKey)
                                    const playSound = notify && Settings.getBoolSetting("soundsEnabled")
                                    if (serverId === contactsModel.getServer(chats.currentIndex) && fromPubKey === contactsModel.getPubKeyFingerprint(chats.currentIndex)) {
                                        if (playSound && Settings.getBoolSetting("soundFromActiveChatEnabled")) {
                                            console.log("Playing notification sound for active chat")
                                            notificationCurrentChatSound.play()
                                        }
                                        connections.sendReadedSignal(contactsModel.getServer(chats.currentIndex), fromPubKey);
                                        messagesList.positionViewAtEnd()
                                        MainSignals.emitMessageReaded(serverId, fromPubKey, mid);
                                    } else {
                                        if (!Platform.isMobile && playSound) {
                                            console.log("Playing notification sound for inactive chat")
                                            notificationSound.play()
                                        }
                                        // Skip the tray notification while the offline
                                        // backlog is being replayed on (re)connect -- those
                                        // are old messages the user is opening the app to
                                        // read, not fresh arrivals. The unread count below
                                        // still updates.
                                        if (notify && !mainWindow.isSyncingBacklog()) {
                                            AppNotifier.showNotification(
                                                qsTr("New message"),
                                                qsTr("You have received a new message")
                                            )
                                        }
                                        contactsModel.incrementUnreadedCount(serverId, fromPubKey);
                                    }
                                }
                            }
                            Connections {
                                target: attachmentSheet.item
                                property string server
                                property string contact
                                function onAboutToShow() {
                                    if (target.avatarMode) return
                                    target.allowSecret = !mainPagePage.savedChatOpen
                                    server = contactsModel.getServer(chats.currentIndex)
                                    contact = contactsModel.getPubKeyFingerprint(chats.currentIndex)
                                }
                                function onSendRequested(paths, asFiles, caption, seconds, uris) {
                                    if (target.avatarMode) return
                                    if (chats.currentIndex < 0 || server !== contactsModel.getServer(chats.currentIndex)
                                            || contact !== contactsModel.getPubKeyFingerprint(chats.currentIndex)
                                            || mainChatContainer.currentContactRevoked) {
                                        target.close()
                                        return
                                    }
                                    const reply = replyDraft.active
                                    if (seconds >= 0) {
                                        if (!fileTransferManager.sendSecretMedia(server, contact, paths, uris, seconds, caption)) {
                                            target.warning = qsTr("Cannot send this media secretly.")
                                            return
                                        }
                                    } else fileTransferManager.sendAlbum(server, contact, paths, caption,
                                        reply ? replyDraft.replyToId : 0, reply ? replyDraft.preview : "",
                                        reply ? replyDraft.kind : "", reply && replyDraft.isOwn,
                                        paths.map(() => asFiles))
                                    messageInput.clear()
                                    replyDraft.clear()
                                    mainChatContainer.followBottomAfterOpen()
                                    target.close()
                                }
                            }
                            ComposerSlot { id: trailingSlot }
                            BottomButton {
                                id: attachButton
                                parent: chatInputBar.floating ? trailingSlot : leadingSlot
                                anchors.fill: parent
                                focusPolicy: Qt.NoFocus
                                icon.source: "resources/attach.svg"
                                icon.color: theme.accent
                                icon.width: chatInputBar.floating ? 32 : 30
                                icon.height: chatInputBar.floating ? 32 : 30
                                onClicked: {
                                    if (chats.currentIndex < 0) return
                                    if (Platform.isAndroid) {
                                        // Snapshot pre-edit and expanded emotes before dismissing the IME.
                                        const draft = view.visibleEditorText
                                        Qt.inputMethod.commit()
                                        emojiPicker.close()
                                        messageInput.focus = false
                                        Qt.inputMethod.hide()
                                        attachmentSheet.item.openGallery(false, draft)
                                    } else if (Platform.mobilePreview) {
                                        // The preview has neither the Android gallery nor desktop hover.
                                        if (attachOptionsPopup.visible) attachOptionsPopup.close()
                                        else attachOptionsPopup.open()
                                    } else {
                                        chatInputBar.pickAttachments(false)
                                    }
                                }

                                // On desktop, hover exposes both modes and a click picks documents.
                                HoverHandler {
                                    id: attachButtonHover
                                    enabled: !Platform.isMobile
                                    onHoveredChanged: {
                                        if (hovered) {
                                            if (chats.currentIndex !== -1 && !voiceMessageManager.recording && !desktopAttachments.visible)
                                                attachOptionsPopup.open()
                                        } else {
                                            attachHoverCloseTimer.restart()
                                        }
                                    }
                                }

                                // Grace period so moving the pointer from the button into the
                                // popup doesn't close it before the popup's own hover takes over.
                                Timer {
                                    id: attachHoverCloseTimer
                                    interval: 150
                                    onTriggered: {
                                        if (!attachButtonHover.hovered && !attachPopupHover.hovered)
                                            attachOptionsPopup.close()
                                    }
                                }

                                Popup {
                                    id: attachOptionsPopup
                                    parent: attachButton
                                    x: chatInputBar.floating ? parent.width - width : 0
                                    y: -height - 6
                                    width: Math.max(180, attachOptionsColumn.implicitWidth)
                                    height: attachOptionsColumn.implicitHeight
                                    padding: 0
                                    modal: false
                                    focus: false
                                    closePolicy: Popup.CloseOnPressOutsideParent | Popup.CloseOnEscape

                                    HoverHandler {
                                        id: attachPopupHover
                                        enabled: !Platform.isMobile
                                        onHoveredChanged: {
                                            if (!hovered)
                                                attachHoverCloseTimer.restart()
                                        }
                                    }

                                    background: ContinuousRectangle {
                                        id: attachMenuBackground
                                        radius: 12
                                        color: glassPreferences.active ? "transparent" : mainWindow.chatPanelSurface

                                        Loader {
                                            anchors.fill: parent
                                            active: attachOptionsPopup.visible && glassPreferences.active
                                            sourceComponent: WallpaperGlass {
                                                preferences: glassPreferences
                                                backdropItem: messagesContainer
                                                cornerRadius: attachMenuBackground.radius
                                                backdrop: theme.background
                                            }
                                        }
                                        PanelBorder {
                                            edgeColor: glassPreferences.active ? mainWindow.glassBorderColor : mainWindow.chatPanelBorderColor
                                        }
                                    }

                                    contentItem: ColumnLayout {
                                        id: attachOptionsColumn
                                        spacing: 0

                                        MyMenuItem {
                                            Layout.fillWidth: true
                                            leftAlign: true
                                            text: qsTr("Photos and videos")
                                            iconSource: "resources/photo.svg"
                                            colorAccent: theme.accent
                                            colorBackground: theme.background
                                            colorHighlighted: mainWindow.adjustContrast(theme.background, 1.1)
                                            onTriggered: chatInputBar.pickAttachments(true)
                                        }
                                        MyMenuItem {
                                            Layout.fillWidth: true
                                            leftAlign: true
                                            text: qsTr("File")
                                            iconSource: "resources/file.svg"
                                            colorAccent: theme.accent
                                            colorBackground: theme.background
                                            colorHighlighted: mainWindow.adjustContrast(theme.background, 1.1)
                                            onTriggered: chatInputBar.pickAttachments(false)
                                        }
                                    }
                                }
                            }

                            Item {
                                // The waves overflow this fixed composer slot.
                                Layout.preferredWidth: chatInputBar.actionWidth
                                Layout.minimumWidth: chatInputBar.actionWidth
                                Layout.maximumWidth: chatInputBar.actionWidth
                                Layout.preferredHeight: chatInputBar.singleLineHeight
                                Layout.minimumHeight: chatInputBar.singleLineHeight
                                Layout.maximumHeight: Layout.preferredHeight
                                Layout.alignment: Qt.AlignBottom
                                visible: voiceMessageManager.recording || !chatInputBar.hasText

                                BottomButton {
                                    id: voiceButton
                                    readonly property bool canRecordVideo: Platform.isAndroid || testVideoCamera
                                        || inputDevices.videoInputs.length > 0
                                    property bool videoMode: false
                                    onCanRecordVideoChanged: if (!canRecordVideo) videoMode = false
                                    function switchMode() {
                                        if (!canRecordVideo || voiceMessageManager.recording || noteLoader.active) return
                                        videoMode = !videoMode
                                        switchAnimation.restart()
                                    }
                                    RecordingGesture {
                                        id: recordGesture
                                        anchors.fill: parent
                                        legacy: mainPagePage.legacyRecordButton
                                        recording: voiceMessageManager.recording || noteLoader.active
                                        onToggleMode: voiceButton.switchMode()
                                        onActivate: voiceButton.click()
                                        onStartRecording: voiceButton.beginRecording()
                                        onFinishRecording: send => {
                                            if (noteLoader.active) noteLoader.item?.releaseRecording(send)
                                            else if (voiceMessageManager.recording) {
                                                if (send) voiceButton.sendVoice()
                                                else voiceMessageManager.cancelRecording()
                                            }
                                        }
                                    }
                                    Loader {
                                        parent: mainWindow.contentItem
                                        z: noteLoader.z + 1
                                        active: recordGesture.showGuide && !AppSession.locked
                                        width: 44
                                        height: 82
                                        readonly property point center: noteLoader.item?.recordButtonCenter ?? recordGesture.buttonCenter
                                        x: Math.max(4, Math.min(parent.width - width - 4, center.x - width / 2))
                                        y: Math.max(mainWindow.safeTopInset, center.y - height - 54)
                                        sourceComponent: MediaBubble {
                                            id: lockGuide
                                            host: mainWindow
                                            glass: mainWindow.selectionGlass
                                            backdrop: messagesContainer
                                            radius: width / 2
                                            border.width: 1
                                            border.color: Qt.alpha(theme.accent, 0.1)
                                            property real pull: recordGesture.progress
                                            Behavior on pull { NumberAnimation { duration: 70; easing.type: Easing.OutQuad } }
                                            opacity: Math.min(1, (1 - pull) * 2)
                                            ColorImage {
                                                anchors.horizontalCenter: parent.horizontalCenter
                                                y: 10
                                                width: 30
                                                height: width
                                                source: "resources/unlocked.svg"
                                                accentColor: theme.halfAccent
                                                opacity: Math.max(0, 1 - lockGuide.pull * 1.65)
                                            }
                                            ColorImage {
                                                anchors.horizontalCenter: parent.horizontalCenter
                                                y: 49 - 38 * lockGuide.pull
                                                width: 26
                                                height: width
                                                source: "resources/chevron-down.svg"
                                                rotation: 180
                                                accentColor: theme.halfAccent
                                            }
                                        }
                                    }
                                    NumberAnimation {
                                        id: switchAnimation
                                        target: voiceButton
                                        property: "scale"
                                        from: 0.75
                                        to: 1
                                        duration: 180
                                        easing.type: Easing.OutBack
                                    }
                                    anchors.centerIn: parent
                                    width: voiceMessageManager.recording ? 86 : parent.width
                                    height: voiceMessageManager.recording ? Math.max(parent.height, 86) : parent.height
                                    contentItem: RecordingButtonIcon {
                                        recordSource: voiceButton.videoMode ? "resources/video-note.svg" : "resources/mic.svg"
                                        showSend: voiceMessageManager.recording && !recordGesture.holding
                                        tint: chatInputBar.floating ? theme.background
                                            : mainWindow.mixColors(voiceButton.enabled ? theme.accent : theme.lowAccent,
                                                                   theme.background, voiceButtonBackground.expansion)
                                        iconSize: 24 + 10 * voiceButtonBackground.expansion
                                    }

                                    background: Item {
                                        id: voiceButtonBackground
                                        property real expansion: voiceMessageManager.recording ? 1 : 0
                                        Behavior on expansion {
                                            NumberAnimation { duration: 190; easing.type: Easing.OutCubic }
                                        }
                                        property real level: Math.sqrt(voiceMessageManager.recordingLevel)
                                        Behavior on level {
                                            NumberAnimation { duration: 155; easing.type: Easing.OutQuad }
                                        }

                                        component RecordingWave: VoiceWave {
                                            level: voiceButtonBackground.level
                                            expansion: voiceButtonBackground.expansion
                                            tint: theme.accent
                                        }

                                        RecordingWave {
                                            deformation: 0.80
                                            travelDirection: 1
                                            opacity: 0.26 * voiceButtonBackground.expansion
                                            peakScale: 1.71 + 1.59 * voiceButtonBackground.level
                                        }
                                        RecordingWave {
                                            deformation: 0.43
                                            travelDirection: -1
                                            rotation: 38
                                            opacity: 0.38 * voiceButtonBackground.expansion
                                            peakScale: 1.56 + 1.12 * voiceButtonBackground.level
                                        }

                                        RecordingWave {
                                            deformation: 0.08
                                            travelDirection: 1
                                            rotation: -22
                                            opacity: chatInputBar.floating ? 1 : voiceButtonBackground.expansion
                                            peakScale: 1.47 + 0.36 * voiceButtonBackground.level
                                        }

                                        Rectangle {
                                            visible: chatInputBar.floating && voiceButtonBackground.expansion < 1
                                            anchors.centerIn: parent
                                            width: 40
                                            height: width
                                            radius: width / 2
                                            color: theme.accent
                                        }
                                    }

                                    property string voiceServer
                                    property string voicePeer
                                    function beginRecording() {
                                        if (chats.currentIndex < 0 || AppSession.locked || callManager.callStatus
                                                || mainChatContainer.currentContactRevoked || noteLoader.active
                                                || voiceMessageManager.recording) return
                                        if (videoMode && canRecordVideo) {
                                            noteLoader.begin()
                                            return
                                        }
                                        voiceServer = contactsModel.getServer(chats.currentIndex)
                                        voicePeer = contactsModel.getPubKeyFingerprint(chats.currentIndex)
                                        emojiPicker.close()
                                        voiceMessageManager.startRecording()
                                    }
                                    function sendVoice() {
                                        if (chats.currentIndex < 0 || AppSession.locked || callManager.callStatus
                                                || mainChatContainer.currentContactRevoked
                                                || !messageModel.isCurrentChat(voiceServer, voicePeer)) {
                                            voiceMessageManager.cancelRecording()
                                            return
                                        }
                                        voiceMessageManager.stopRecordingAndSend(voiceServer, voicePeer,
                                            replyDraft.replyToId, replyDraft.preview, replyDraft.kind, replyDraft.isOwn)
                                        replyDraft.clear()
                                    }
                                    onClicked: {
                                        if (voiceMessageManager.recording) sendVoice()
                                        else if (mainPagePage.legacyRecordButton) switchMode()
                                        else beginRecording()
                                    }
                                }
                            }
                            BottomButton { // send button
                                id: sendButton
                                Layout.preferredWidth: chatInputBar.actionWidth
                                Layout.minimumWidth: chatInputBar.actionWidth
                                Layout.maximumWidth: chatInputBar.actionWidth
                                Layout.preferredHeight: chatInputBar.singleLineHeight
                                Layout.minimumHeight: chatInputBar.singleLineHeight
                                Layout.maximumHeight: chatInputBar.singleLineHeight
                                Layout.alignment: Qt.AlignBottom // bottom button
                                Layout.rightMargin: 0
                                icon.source: "resources/send.svg"
                                icon.color: chatInputBar.floating ? theme.background : theme.accent
                                icon.width: 24
                                icon.height: 24
                                visible: chatInputBar.hasText && !voiceMessageManager.recording

                                // Keep the action centered in the bottom row as the editor grows.
                                Rectangle {
                                    z: -1
                                    visible: chatInputBar.floating && sendButton.enabled
                                    width: 40
                                    height: 40
                                    radius: height / 2
                                    color: theme.accent
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    anchors.verticalCenter: parent.verticalCenter
                                }

                                // Enlarged tap target: the input bar sits a few px
                                // above the screen edge on mobile, so taps landing just
                                // below/around the icon used to miss. This extends the
                                // hit area (mostly downward, not left into the mic).
                                MouseArea {
                                    anchors.fill: parent
                                    anchors.topMargin: -10
                                    anchors.bottomMargin: -18
                                    anchors.rightMargin: -8
                                    anchors.leftMargin: 0
                                    enabled: sendButton.enabled
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: chatInputBar.sendCurrentMessage()
                                }
                            } // BottomButton
                        } // RowLayout
                        Item { // hacked notice - shown in place of the input bar for a revoked contact
                            id: revokedNotice
                            visible: mainChatContainer.currentContactRevoked
                            anchors.bottom: parent.bottom
                            readonly property real bottomClearance: Platform.isMobile ? 12 : 0
                            anchors.bottomMargin: parent.height - mainChatContainer.visibleChatHeight + bottomClearance
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.leftMargin: 5 + mainChatContainer.desktopContentInset
                            anchors.rightMargin: 5 + mainChatContainer.desktopContentInset
                            height: Math.max(Platform.isMobile ? 38 : 36, hackedNoticeRow.implicitHeight + 12)
                            RowLayout {
                                id: hackedNoticeRow
                                anchors.centerIn: parent
                                width: parent.width - 20
                                spacing: 8
                                ColorImage {
                                    source: "resources/hacker.svg"
                                    accentColor: theme.redAccent
                                    Layout.preferredWidth: 18
                                    Layout.preferredHeight: 18
                                    Layout.alignment: Qt.AlignVCenter
                                }
                                Text {
                                    text: qsTr("This contact was hacked. You can no longer message them.")
                                    color: theme.redAccent
                                    font.pixelSize: 12
                                    font.family: geologicaFont.name
                                    font.weight: Font.Light
                                    wrapMode: Text.WordWrap
                                    Layout.fillWidth: true
                                    Layout.alignment: Qt.AlignVCenter
                                }
                            }
                        }
                    } // Item mainChatContainer
                    Rectangle { // rightBarResizer
                        id: rightBarResizer
                        readonly property bool activeResizer: !mainPagePage.isMobileLayout && mainWindow.width >= 1200 && rightBarPanel.panelVisible
                        Layout.preferredWidth: activeResizer ? 2 : 0
                        Layout.minimumWidth: activeResizer ? 2 : 0
                        Layout.maximumWidth: activeResizer ? 2 : 0
                        Layout.fillHeight: true
                        Layout.alignment: Qt.AlignRight
                        color: "transparent"
                        opacity: 1.0
                        layer.enabled: true
                        visible: activeResizer
                        // gradient: Gradient {
                        //     GradientStop { position: 0.0; color: "transparent" }
                        //     GradientStop { position: 0.5; color: theme.lowestAccent }
                        //     GradientStop { position: 1.0; color: "transparent" }
                        //     orientation: Gradient.Vertical
                        // }
                        ChatPaneDivider { anchors.centerIn: parent }
                        MouseArea {
                            cursorShape: Qt.SizeHorCursor
                            height: parent.height
                            anchors.centerIn: parent
                            preventStealing: true
                            width: pressed ? 2000 : parent.width
                            property real startX
                            property real startWidth
                            onPressed: {
                                startX = mapToItem(null, mouse.x, 0).x
                                startWidth = mainPagePage.rightBarWidth
                            }
                            onPositionChanged: {
                                var mouseX = mapToItem(null, mouse.x, 0).x
                                let newWidth = startWidth - (mouseX - startX)
                                newWidth = Math.max(350, Math.min(550, newWidth))
                                mainPagePage.rightBarWidth = newWidth
                            }
                        }
                    }
                    Rectangle { // rightBarPanel
                        id: rightBarPanel
                        readonly property bool panelVisible: chats.currentIndex !== -1 && (mainPagePage.isMobileLayout
                            ? !mainPagePage.savedChatOpen && mainPagePage.mobilePane === mainPagePage.mobilePaneInfo
                            : mainWindow.width >= 1200)
                        Layout.preferredWidth: panelVisible ? (mainPagePage.isMobileLayout ? parent.width : rightBarWidth) : 0
                        Layout.minimumWidth: panelVisible ? (mainPagePage.isMobileLayout ? 0 : rightBarWidth) : 0
                        Layout.maximumWidth: panelVisible ? (mainPagePage.isMobileLayout ? parent.width : rightBarWidth) : 0
                        Layout.fillHeight: true
                        color: "transparent"
                        Layout.alignment: Qt.AlignRight
                        visible: panelVisible
                        ScrollView {
                            id: additionalPanelScroll
                            anchors.fill: parent
                            contentWidth: availableWidth
                            contentHeight: additionalPanel.implicitHeight + (mainPagePage.isMobileLayout ? 20 : 40)
                            WheelScroller { flickable: additionalPanelScroll.contentItem }
                            ScrollBar.vertical: ScrollBar {
                                policy: ScrollBar.AsNeeded
                                width: 6
                                minimumSize: 0.1
                                interactive: true
                                contentItem: Rectangle {
                                    radius: 3
                                    color: theme.accent
                                    opacity: 0.2
                                }
                                background: Rectangle {
                                    radius: 0
                                    color: "transparent"
                                    opacity: 0.1
                                }
                            }
                            ScrollBar.horizontal.policy: ScrollBar.AlwaysOff
                            ColumnLayout {
                                id: additionalPanel
                                width: parent.width - 20
                                x: 10
                                y: mainPagePage.isMobileLayout ? 10 : 30
                                spacing: 0
                                Rectangle {
                                    visible: mainPagePage.isMobileLayout
                                    Layout.fillWidth: true
                                    Layout.preferredHeight: 44
                                    color: theme.background

                                    BackButton {
                                        anchors.verticalCenter: parent.verticalCenter
                                        anchors.left: parent.left
                                        anchors.leftMargin: 20
                                        backAction: mainWindow.navigateBack
                                    }

                                    // Text {
                                    //     anchors.centerIn: parent
                                    //     text: qsTr("Contact info")
                                    //     color: theme.accent
                                    //     font.pixelSize: 15
                                    //     font.family: geologicaFont.name
                                    //     font.weight: Font.DemiBold
                                    // }
                                }
                                AvatarBackground { // avatar
                                    id: avatarContainer2
                                    Layout.preferredWidth: 70
                                    Layout.preferredHeight: 70
                                    Layout.topMargin: 30
                                    Layout.alignment: Qt.AlignTop | Qt.AlignHCenter
                                    showGradient: !headerAvatarImg.photo
                                    color: theme.minimumAccent
                                    layer.enabled: true
                                    ColorImage {
                                        anchors.centerIn: parent
                                        visible: mainPagePage.savedChatOpen
                                        width: 36
                                        height: width
                                        source: "resources/bookmark.svg"
                                        accentColor: theme.accent
                                    }
                                    Text {
                                        anchors.centerIn: parent
                                        text: additionalNameText.firstName.charAt(0)
                                        font.pixelSize: 34
                                        font.family: geologicaFont.name
                                        color: theme.accent
                                        visible: !mainPagePage.savedChatOpen && !headerAvatarImg.photo
                                    }
                                    Image {
                                        id: avatarImg2
                                        anchors.fill: parent
                                        visible: false
                                        source: headerAvatarImg.source
                                        mipmap: true
                                        fillMode: Image.PreserveAspectCrop
                                        smooth: true
                                        antialiasing: true
                                        layer.enabled: true
                                        layer.smooth: true
                                    }      
                                    Rectangle { // avatar mask
                                        id: mask2
                                        anchors.fill: parent
                                        radius: avatarContainer2.radius
                                        visible: false
                                        layer.enabled: true
                                        layer.smooth: true
                                    }
                                    MultiEffect { // avatar circle effect
                                        id: avatarMaskEffect2
                                        anchors.fill: parent
                                        source: avatarImg2
                                        maskEnabled: true
                                        maskSource: mask2
                                        visible: headerAvatarImg.photo
                                        smooth: true
                                        antialiasing: true
                                        maskSpreadAtMin: 1.0
                                        maskThresholdMin: 0.6
                                    }
                                    MouseArea {
                                        anchors.fill: parent
                                        enabled: mainPagePage.isMobileLayout && avatarImg2.status === Image.Ready
                                        onClicked: mainPagePage.openContactAvatar()
                                    }
                                    Rectangle {
                                        id: onlineStatusIndicator
                                        property string currentServerId: chats.currentIndex >= 0 ? contactsModel.getServer(chats.currentIndex) : ""
                                        property string currentContactPubKey: chats.currentIndex >= 0 ? contactsModel.getPubKeyFingerprint(chats.currentIndex) : ""
                                        property bool currentIsOnline: false
                                        property bool currentServerConnected: false

                                        function refreshStatus() {
                                            currentServerId = chats.currentIndex >= 0 ? contactsModel.getServer(chats.currentIndex) : ""
                                            currentContactPubKey = chats.currentIndex >= 0 ? contactsModel.getPubKeyFingerprint(chats.currentIndex) : ""
                                            currentIsOnline = chats.currentIndex >= 0 ? contactsModel.getIsOnline(chats.currentIndex) : false
                                            currentServerConnected = currentServerId.length > 0 ? connections.isConnected(currentServerId) : false
                                        }

                                        visible: !mainPagePage.savedChatOpen && currentServerId.length > 0 && (currentIsOnline || !currentServerConnected)
                                        width: 14
                                        height: 14
                                        radius: 7
                                        antialiasing: true
                                        color: currentIsOnline ? "transparent" : theme.redAccent
                                        gradient: currentIsOnline ? headerOnlineDotGradient : null
                                        border.color: theme.background
                                        border.width: 2
                                        anchors.right: parent.right
                                        anchors.bottom: parent.bottom
                                        Component.onCompleted: refreshStatus()
                                        Gradient {
                                            id: headerOnlineDotGradient
                                            orientation: Gradient.Horizontal
                                            GradientStop { position: 0.0; color: "#00c4dc" }
                                            GradientStop { position: 1.0; color: "#00ef96" }
                                        }
                                    }
                                    Connections { // !
                                        target: contactsModel
                                        function onContactUpdated(index) {
                                            if (index === chats.currentIndex
                                                    && onlineStatusIndicator.currentServerId === contactsModel.getServer(index)
                                                    && onlineStatusIndicator.currentContactPubKey === contactsModel.getPubKeyFingerprint(index)) {
                                                onlineStatusIndicator.refreshStatus()
                                            }
                                        }
                                    }
                                } // avatar
                                StyledName { // firstName + lastName
                                    id: additionalNameText
                                    firstName: contactNameText.firstName
                                    lastName: contactNameText.lastName
                                    styleCss: contactNameText.styleCss
                                    pixelSize: 14
                                    fontFamily: "Roboto"
                                    fontWeight: Font.Medium
                                    fallbackColor: theme.accent
                                    Layout.topMargin: 10
                                    Layout.bottomMargin: 20
                                    Layout.alignment: Qt.AlignTop | Qt.AlignHCenter
                                    Layout.fillWidth: true
                                    Layout.preferredHeight: implicitHeight
                                    Layout.rightMargin: 10
                                    Layout.leftMargin: 10
                                    elide: Text.ElideRight
                                    horizontalAlignment: Text.AlignHCenter
                                    wrapMode: Text.WordWrap
                                }
                                RowLayout {
                                    id: aboutContainer
                                    Layout.fillWidth: true
                                    Layout.preferredHeight: 50
                                    Layout.topMargin: 30
                                    Layout.bottomMargin: 30
                                    Layout.alignment: Qt.AlignTop | Qt.AlignHCenter
                                    visible: !mainPagePage.savedChatOpen && aboutText.text.length > 0
                                    Rectangle {
                                        Layout.alignment: Qt.AlignVCenter | Qt.AlignLeft
                                        Layout.preferredHeight: 50
                                        Layout.maximumHeight: 50
                                        Layout.minimumHeight: 50
                                        Layout.preferredWidth: 2
                                        Layout.maximumWidth: 2
                                        Layout.minimumWidth: 2
                                        color: "transparent"
                                        layer.enabled: true
                                        gradient: Gradient {
                                            GradientStop { position: 0.0; color: theme.background }
                                            GradientStop { position: 0.4; color: theme.lowAccent }
                                            GradientStop { position: 0.5; color: theme.accent }
                                            GradientStop { position: 0.6; color: theme.lowAccent }
                                            GradientStop { position: 1.0; color: theme.background }
                                            orientation: Gradient.Vertical
                                        }
                                    }
                                    Text { // about me
                                        Layout.alignment: Qt.AlignVCenter | Qt.AlignRight
                                        Layout.fillWidth: true
                                        id: aboutText
                                        text: mainPagePage.openContact?.aboutMe ?? ""
                                        font.pixelSize: 12
                                        font.family: "Roboto"
                                        font.weight: Font.Light
                                        color: theme.halfAccent
                                        Layout.leftMargin: 15
                                        Layout.rightMargin: 5
                                    }
                                }
                                ContactInfoButton {
                                    id: infoSecureButton
                                    visible: !mainPagePage.savedChatOpen
                                    icon.source: "resources/secure.svg"
                                    text: qsTr("Chat is protected by end-to-end encryption")
                                    onClicked: {
                                        stack.push(e2eInfoPage)
                                    }
                                }
                                ContactInfoButton {
                                    id: infoPubKeyButton
                                    visible: !mainPagePage.savedChatOpen
                                    icon.source: "resources/fingerprint.svg"
                                    property string originalText: qsTr("Public key:\n") + contactsModel.getPubKeyFingerprint(chats.currentIndex)
                                    text: qsTr("Public key:\n") + contactsModel.getPubKeyFingerprint(chats.currentIndex) // ! move to a variable
                                    Timer {
                                        id: copiedTimer
                                        interval: 1000
                                        onTriggered: {
                                            infoPubKeyButton.text = infoPubKeyButton.originalText
                                        }
                                    }
                                    onClicked: {
                                        ClipboardHelper.setText(contactsModel.getPubKeyFingerprint(chats.currentIndex))
                                        text = qsTr("Public key copied to clipboard")
                                        copiedTimer.restart()
                                    }
                                }
                                ContactInfoButton {
                                    id: infoSessionFingerprintButton
                                    visible: !mainPagePage.savedChatOpen

                                    readonly property string sessionFingerprint: mainPagePage.openContact?.sessionFingerprint ?? ""
                                    icon.source: "resources/key.svg"
                                    text: sessionFingerprint.length > 0
                                        ? qsTr("Session fingerprint:\n") + sessionFingerprint
                                        : qsTr("The fingerprint will appear after you exchange messages.")
                                    onClicked: mainPagePage.openFingerprint()
                                }
                                ContactInfoButton {
                                    id: infoServerButton
                                    visible: !mainPagePage.savedChatOpen
                                    icon.source: "resources/server.svg"
                                    property string originalText: contactsModel.getServer(chats.currentIndex)
                                    text: contactsModel.getServer(chats.currentIndex)
                                    Timer {
                                        id: serverCopiedTimer
                                        interval: 1000
                                        onTriggered: {
                                            infoServerButton.text = infoServerButton.originalText
                                        }
                                    }
                                    onClicked: {
                                        ClipboardHelper.setText(contactsModel.getServer(chats.currentIndex))
                                        text = qsTr("Server address copied to clipboard")
                                        serverCopiedTimer.restart()
                                    }
                                }
                                Connections { // !
                                    target: contactsModel
                                    function onContactUpdated(index) {
                                        if (index === chats.currentIndex) {
                                            infoServerButton.originalText = contactsModel.getServer(chats.currentIndex)
                                            infoServerButton.text = contactsModel.getServer(chats.currentIndex)
                                        }
                                    }
                                }
                                // RightBarButton { // infoQrButton
                                //     id: infoQRButton
                                //     Layout.alignment: Qt.AlignTop
                                //     Layout.fillWidth: true
                                //     // Layout.preferredHeight: 40
                                //     icon.source: "resources/qr.svg"
                                //     buttonColor: theme.accent
                                //     backgroundColor: theme.background
                                //     text: "Share QR"
                                //     font.pixelSize: 12
                                //     font.family: geologicaFont.name
                                //     font.weight: Font.Light
                                //     onClicked: {
                                //         console.log("Share QR clicked")
                                //     }
                                // }
                                ContactInfoButton {
                                    id: removeChatButton
                                    visible: !mainPagePage.savedChatOpen
                                    icon.source: "resources/remove.svg"
                                    buttonColor: theme.redAccent
                                    text: qsTr("Remove chat")
                                    onClicked: chatActionDialog.ask(true)
                                }
                                ContactInfoButton {
                                    id: clearChatButton
                                    icon.source: "resources/clear.svg"
                                    buttonColor: theme.redAccent
                                    text: qsTr("Clear history")
                                    onClicked: chatActionDialog.ask(false)
                                }
                                ContactInfoButton {
                                    id: donateRightButton
                                    Layout.topMargin: 10
                                    icon.source: "resources/donate.svg"
                                    buttonColor: theme.yellowAccent
                                    text: qsTr("Donate")
                                    onClicked: {
                                        stack.push(donatePage)
                                    }
                                }
                                Rectangle { // filler
                                    Layout.fillWidth: true
                                    Layout.fillHeight: true
                                    color: "transparent"
                                }
                            } // AdditionalPanel
                        } // scrollArea
                    }
                }
                GlassPill {
                    id: updatePill
                    backdropItem: chatColumns
                    property bool installPressed: false
                    property real ringProgress: UpdateManager.downloadReady ? 1 : UpdateManager.downloadProgress
                    readonly property bool showingProgress: UpdateManager.downloadInProgress
                        || (UpdateManager.downloadReady && ringProgress < 1)
                    Behavior on ringProgress {
                        enabled: UpdateManager.downloadInProgress || UpdateManager.downloadReady
                        NumberAnimation { duration: 100 }
                    }
                    visible: sideBar.visible && UpdateManager.updateAvailable
                    enabled: !showingProgress && !downloadClickGuard.running
                    Timer {
                        id: downloadClickGuard
                        interval: Qt.styleHints.mouseDoubleClickInterval
                    }
                    anchors.bottom: parent.bottom
                    anchors.bottomMargin: mainPagePage.isMobileLayout ? bottomNavBar.occupiedHeight + 8 : 12
                    x: sideBar.x + (sideBar.width - width) / 2
                    width: Math.min(sideBar.width - 24, implicitWidth)
                    height: implicitHeight
                    text: showingProgress ? qsTr("Downloading...")
                        : UpdateManager.downloadReady ? qsTr("Install update") : qsTr("Update")
                    onPressed: installPressed = UpdateManager.downloadReady
                    onClicked: {
                        if (UpdateManager.downloadReady) {
                            if (installPressed) UpdateManager.installUpdate()
                        } else {
                            downloadClickGuard.restart()
                            UpdateManager.downloadUpdate()
                        }
                        installPressed = false
                    }
                    leading: showingProgress ? progressRing : null
                    Component {
                        id: progressRing
                        Shape {
                            preferredRendererType: Shape.CurveRenderer
                            antialiasing: true
                            width: 18
                            height: 18
                            ShapePath {
                                strokeColor: theme.accent
                                strokeWidth: 2
                                fillColor: "transparent"
                                capStyle: ShapePath.RoundCap
                                PathAngleArc {
                                    centerX: 9
                                    centerY: 9
                                    radiusX: 7
                                    radiusY: 7
                                    startAngle: -90
                                    sweepAngle: UpdateManager.downloadBytesTotal > 0 || UpdateManager.downloadReady
                                        ? 360 * updatePill.ringProgress : 90
                                }
                            }
                            RotationAnimator on rotation {
                                running: UpdateManager.downloadInProgress && UpdateManager.downloadBytesTotal <= 0
                                from: 0
                                to: 360
                                duration: 900
                                loops: Animation.Infinite
                            }
                        }
                    }
                }
                RoundButton { // FAB - Add contact floating action button
                    id: addContactFab
                    // Replaced by the floating bottomNavBar (which has an Add contact
                    // tab); kept hidden rather than removed to preserve desktop refs.
                    visible: false
                    anchors.bottom: parent.bottom
                    anchors.right: parent.right
                    anchors.bottomMargin: 35
                    anchors.rightMargin: 35
                    width: 60
                    height: 60
                    z: 100
                    icon.source: "resources/add_chat.svg"
                    icon.color: theme.background
                    icon.width: 25
                    icon.height: 25
                    Material.background: theme.accent
                    Material.elevation: 6
                    onClicked: stack.push(addContactPage)
                }
            }
        }
    }
    Component { // sessionFingerprintPage - page for displaying the current session fingerprint used to verify the contact
        id: sessionFingerprintPage
        EntryPage {
            id: sessionPage
            objectName: "sessionFingerprintPage"
            required property string fromServer
            required property string fromPubKey
            property string fingerprint: ""
            property string contactName: ""
            property bool verified: false
            property bool needsReverification: false
            property bool revoked: false
            property bool entering: false
            property string feedback: ""
            readonly property bool available: fingerprint.length > 0 && !revoked && !AppSession.locked

            heading: qsTr("Session fingerprint")
            detail: revoked ? qsTr("This contact’s key was revoked.")
                : !fingerprint ? qsTr("The fingerprint will appear after you exchange messages.")
                : verified ? qsTr("It’s normal for the code to change as you chat.")
                : needsReverification ? qsTr("Several messages in a row could not be read. Compare codes with your contact in person or over another trusted channel.")
                : qsTr("Compare the code with your contact in person or over another trusted channel after all messages arrive.")

            function refresh() {
                const row = contactsModel.findContactIndex(fromServer, fromPubKey)
                if (row < 0) {
                    mismatchDialog.close()
                    fingerprint = ""
                    verified = false
                    needsReverification = false
                    if (stack.currentItem === sessionPage) stack.pop()
                    return
                }
                const c = contactsModel.get(row)
                contactName = (c.firstName + " " + c.lastName).trim()
                const changed = fingerprint !== c.sessionFingerprint
                const statusChanged = verified !== c.sessionVerified || revoked !== c.revoked
                revoked = c.revoked
                verified = c.sessionVerified && !revoked
                needsReverification = c.needsReverification && !revoked
                if (changed || statusChanged) {
                    const interrupted = entering || mismatchDialog.visible
                    sessionCopiedTimer.stop()
                    mismatchDialog.close()
                    codeField.clear()
                    fingerprint = c.sessionFingerprint
                    feedback = interrupted && changed && !revoked
                        ? qsTr("The code changed. Compare the new code.") : ""
                    if (verified || revoked) entering = false
                }
            }
            function checkCode() {
                if (!available || verified || !entering) return
                const digits = codeField.text.replace(/[-\s]/g, "")
                if (!/^[0-9]{20}$/.test(digits)) {
                    feedback = qsTr("Enter all 20 digits.")
                    return
                }
                if (!contactsModel.verifySession(fromServer, fromPubKey, fingerprint, codeField.text))
                    feedback = digits !== fingerprint.replace(/-/g, "")
                        ? qsTr("The codes do not match. Check the digits and try again.")
                        : qsTr("Could not save verification")
            }
            Component.onCompleted: refresh()
            Timer { id: sessionCopiedTimer; interval: 1000 }
            Connections {
                target: contactsModel
                function onContactUpdated(row) {
                    if (row === contactsModel.findContactIndex(sessionPage.fromServer, sessionPage.fromPubKey))
                        sessionPage.refresh()
                }
                function onModelReset() { sessionPage.refresh() }
            }
            Connections {
                target: MainSignals
                function onContactRemovedLocally(server, peer) {
                    if (server === sessionPage.fromServer && peer === sessionPage.fromPubKey)
                        sessionPage.refresh()
                }
            }
            fields: [
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 7
                    ControlsImpl.IconImage {
                        source: sessionPage.verified ? "resources/lock.svg" : "resources/unlocked.svg"
                        color: sessionPage.verified ? "#38ce9d" : theme.redAccent
                        Layout.preferredHeight: 18
                        Layout.preferredWidth: 18
                        sourceSize: Qt.size(48, 48)
                    }
                    Text {
                        objectName: "verificationStatus"
                        text: sessionPage.revoked ? qsTr("Key revoked")
                            : sessionPage.verified ? qsTr("Contact verified")
                            : sessionPage.needsReverification ? qsTr("Compare codes again") : qsTr("Contact not verified")
                        color: sessionPage.verified ? "#38ce9d" : theme.redAccent
                        font.family: geologicaFont.name
                        font.weight: Font.Medium
                        font.pixelSize: 14
                    }
                    Text {
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                        text: !sessionPage.verified && sessionPage.contactName ? "·  " + sessionPage.contactName : ""
                        textFormat: Text.PlainText
                        elide: Text.ElideRight
                        font.family: geologicaFont.name
                        color: Qt.alpha(theme.text, 0.8)
                        font.pixelSize: 14
                    }
                },
                SettingsInput {
                    id: codeField
                    objectName: "verificationCode"
                    visible: sessionPage.entering
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    accentColor: theme.accent
                    baseColor: mainWindow.chatPanelSurface
                    font.pixelSize: 16
                    horizontalAlignment: length ? TextInput.AlignHCenter : TextInput.AlignLeft
                    maximumLength: 40
                    inputMethodHints: Qt.ImhDigitsOnly | Qt.ImhSensitiveData | Qt.ImhNoPredictiveText
                    placeholderText: qsTr("20-digit code from your contact")
                    placeholderTextColor: Qt.alpha(theme.text, 0.55)
                    onTextEdited: sessionPage.feedback = ""
                    onAccepted: sessionPage.checkCode()
                    onActiveFocusChanged: if (activeFocus) sessionPage.revealField(codeField)
                },
                PrivacyNote {
                    visible: text.length > 0
                    color: theme.redAccent
                    text: sessionPage.feedback
                },
                EntryButton {
                    objectName: "verifySessionButton"
                    visible: !sessionPage.verified && !sessionPage.revoked
                    enabled: sessionPage.available
                    text: sessionPage.entering ? qsTr("Check code") : qsTr("Verify")
                    onClicked: {
                        if (sessionPage.entering) sessionPage.checkCode()
                        else {
                            sessionPage.entering = true
                            sessionPage.feedback = ""
                            codeField.focusForInput()
                        }
                    }
                },
                EntryButton {
                    objectName: "manualVerification"
                    visible: !sessionPage.verified && !sessionPage.revoked
                    enabled: sessionPage.available
                    text: qsTr("Skip verification")
                    secondary: true
                    onClicked: {
                        if (!contactsModel.acceptSessionManually(sessionPage.fromServer, sessionPage.fromPubKey, sessionPage.fingerprint))
                            sessionPage.feedback = qsTr("Could not save verification")
                    }
                },
                PrivacyNote {
                    visible: !sessionPage.verified && sessionPage.available && !sessionPage.entering
                    color: Qt.alpha(theme.text, 0.68)
                    text: qsTr("Skip marks this session as verified. Use it after comparing the codes manually.")
                },
                EntryButton {
                    objectName: "mismatchedCodes"
                    visible: sessionPage.available
                    text: qsTr("Codes do not match")
                    secondary: true
                    colors: ({ accent: theme.redAccent, background: theme.background, text: theme.text })
                    onClicked: {
                        mismatchDialog.code = sessionPage.fingerprint
                        mismatchDialog.open()
                    }
                }
            ]

            ChatConfirmation {
                id: mismatchDialog
                objectName: "mismatchDialog"
                property string code
                contentItem: ColumnLayout {
                    spacing: 14
                    Text {
                        Layout.fillWidth: true
                        text: qsTr("Delete contact and chat?")
                        font.family: geologicaFont.name
                        font.pixelSize: 19
                        font.weight: Font.DemiBold
                        wrapMode: Text.Wrap
                        color: theme.text
                    }
                    PrivacyNote {
                        textFormat: Text.PlainText
                        text: qsTr("This will permanently delete the chat with %1 and its attachments from this device. Both of you will need to remove the old session before reconnecting.").arg(sessionPage.contactName)
                    }
                    RowLayout {
                        Layout.fillWidth: true
                        EntryButton {
                            objectName: "cancelSessionDeletion"
                            text: qsTr("Cancel")
                            secondary: true
                            onClicked: mismatchDialog.close()
                        }
                        EntryButton {
                            objectName: "deleteMismatchedSession"
                            text: qsTr("Delete")
                            fillColor: theme.redAccent
                            onClicked: {
                                mismatchDialog.close()
                                if (sessionPage.available && !contactsModel.discardMismatchedSession(
                                        sessionPage.fromServer, sessionPage.fromPubKey, mismatchDialog.code))
                                    sessionPage.feedback = qsTr("Could not delete the chat. Reopen it and try again.")
                            }
                        }
                    }
                }
            }

            illustration: Column {
                visible: sessionPage.fingerprint.length > 0
                spacing: 16
                Grid {
                    anchors.horizontalCenter: parent.horizontalCenter
                    columns: 10
                    spacing: 2
                    readonly property int tileSize: Math.min(sessionPage.wide ? 20 : 14,
                                                             Math.max(1, Math.floor((parent.width - 18) / 10)))
                    Repeater {
                        model: sessionPage.fingerprintToColors(sessionPage.fingerprint)
                        Rectangle {
                            width: parent.tileSize
                            height: width
                            radius: 2
                            color: modelData
                        }
                    }
                }
                EntryButton {
                    width: parent.width
                    secondary: true
                    enabled: sessionPage.fingerprint.length > 0
                    text: sessionCopiedTimer.running ? qsTr("Fingerprint copied") : sessionPage.fingerprint
                    onClicked: {
                        ClipboardHelper.setText(sessionPage.fingerprint)
                        sessionCopiedTimer.restart()
                    }
                }
            }
            function fingerprintToColors(fp) {
                var colors = []
                var cleanFp = fp.replace(/-/g, "")
                var palette = [
                    theme.background,
                    theme.lowestAccent,
                    theme.lowAccent,
                    theme.halfAccent,
                    theme.accent,
                    theme.highAccent,
                    theme.highestAccent
                ]
                for (var i = 0; i < cleanFp.length; i++) {
                    var c = cleanFp.charAt(i)
                    var value
                    if (c >= '0' && c <= '9') {
                        value = parseInt(c)
                    } else if (c >= 'a' && c <= 'f') {
                        value = 10 + (c.charCodeAt(0) - 'a'.charCodeAt(0))
                    } else if (c >= 'A' && c <= 'F') {
                        value = 10 + (c.charCodeAt(0) - 'A'.charCodeAt(0))
                    } else {
                        value = 0
                    }
                    var highBits = Math.floor(value / 4)
                    var lowBits = value % 4
                    var xorValue = (value ^ i) % 7
                    var sumValue = (value + i) % 7
                    var invValue = (15 - value) % 7
                    colors.push(palette[Math.floor(highBits * 7 / 4)])
                    colors.push(palette[Math.floor(lowBits * 7 / 4)])
                    colors.push(palette[xorValue])
                    colors.push(palette[sumValue])
                    colors.push(palette[invValue])
                }
                return colors
            }
        }
    }
    Component { // settingsPage - page with account and application settings
        id: settingsPage
        Page {
            id: settingsPageRoot
            objectName: "settingsPage"
            onSectionChanged: if (section !== "vault" && SecretVault.unlocked) SecretVault.lock()
            StackView.onDeactivating: if (section === "vault") SecretVault.lock()

            // True while any account/server text field differs from what is
            // persisted. Bool toggles, theme and language save themselves the
            // instant they change, so they are deliberately not tracked here —
            // only the fields that wait for the Save button can be "unsaved".
            readonly property bool hasUnsavedChanges: !!profileSection.item?.dirty || !!generalSection.item?.dirty
            property bool showServerValidation: false

            // Navigation deferred until the user answers the unsaved-changes
            // dialog (set by requestLeaveConfirmation, run on Save / Don't save).
            property var pendingLeaveAction: null

            // Persist every settings field. Returns false and changes nothing
            // when the server address is invalid, so callers can keep the user
            // on the page to fix it.
            function saveAll() {
                // Flush any text still sitting in the IME composing region
                // (Android keyboards don't commit the last chars until a word
                // boundary, so "443" would be missing without this).
                Qt.inputMethod.commit()
                const address = generalSection.item?.address ?? Settings.getTextSetting("serverAddress")
                const cleanServer = mainWindow.sanitizeServerAddress(address)
                if (!mainWindow.isValidServerAddress(cleanServer))
                    return false
                profileSection.item?.save()
                generalSection.item?.save(cleanServer)
                connections.addServer(cleanServer)
                connections.translateAccountInfo()
                return true
            }

            // Called by mainWindow.maybeGuardLeave() when navigation is attempted
            // with unsaved edits: remember where we were headed and ask the user.
            function requestLeaveConfirmation(proceed) {
                pendingLeaveAction = proceed
                unsavedChangesDialog.open()
            }

            // Back / Escape while the dialog is up cancels it (stay on the page).
            // Returns true if there was a dialog to dismiss.
            function dismissLeaveConfirmation() {
                if (!unsavedChangesDialog.opened)
                    return false
                unsavedChangesDialog.close()
                return true
            }

            readonly property var sections: [
                { key: "general", title: qsTr("General"), icon: "resources/navigation/settings.svg",
                  description: qsTr("Language, server, updates") },
                { key: "profile", title: qsTr("Profile"), icon: "resources/profile.svg",
                  description: qsTr("Photo, name, bio") },
                { key: "appearance", title: qsTr("Appearance"), icon: "resources/brush.svg",
                  description: qsTr("Theme, wallpaper, glass effects") },
                { key: "security", title: qsTr("Security"), icon: "resources/lock.svg",
                  description: qsTr("Local password, auto-lock") },
                { key: "notifications", title: qsTr("Notifications"), icon: "resources/bell.svg",
                  description: qsTr("Alerts and chat sounds") },
                { key: "behavior", title: qsTr("Behavior"), icon: "resources/sliders.svg",
                  description: qsTr("Auto-downloads, calls, previews") },
                { key: "io", title: "IO", icon: "resources/mic.svg",
                  description: qsTr("Microphone selection") },
                { key: "vault", title: qsTr("Secret vault"), icon: "resources/lock.svg",
                  description: qsTr("Private photos and videos") }
            ]
            property string section: Platform.isMobile ? "" : "general"
            readonly property var currentSection: sections.find(item => item.key === section)

            function selectSection(key) {
                Qt.inputMethod.commit()
                Qt.inputMethod.hide()
                settingsPageRoot.forceActiveFocus()
                section = key
                const viewport = scrollArea1.contentItem
                viewport.cancelFlick()
                viewport.contentY = viewport.originY
            }

            function backToSettingsMenu() {
                if (!Platform.isMobile || !section)
                    return false
                selectSection("")
                return true
            }

            background: Rectangle { color: theme.background }

            ScrollView {
                id: sectionMenu
                visible: !Platform.isMobile || !settingsPageRoot.section
                width: Platform.isMobile ? parent.width : Math.min(280, Math.max(220, parent.width * 0.32))
                height: parent.height
                clip: true
                contentWidth: availableWidth
                leftPadding: Platform.isMobile ? 12 : 16
                rightPadding: leftPadding
                topPadding: Platform.isMobile ? 8 : 20
                bottomPadding: Platform.isMobile ? bottomNavBar.occupiedHeight + 14 : 20
                ScrollBar.vertical: PatronusScrollBar {
                    parent: sectionMenu
                    x: sectionMenu.mirrored ? 0 : sectionMenu.width - width
                    y: sectionMenu.topPadding
                    height: sectionMenu.availableHeight
                    thumbColor: theme.accent
                }
                ScrollBar.horizontal.policy: ScrollBar.AlwaysOff

                ColumnLayout {
                    width: sectionMenu.availableWidth
                    spacing: 2
                    BackButton {
                        visible: !Platform.isMobile
                        backAction: mainWindow.navigateBack
                    }
                    Text {
                        Layout.fillWidth: true
                        Layout.margins: 8
                        text: qsTr("Settings")
                        color: theme.accent
                        font.family: geologicaFont.name
                        font.pixelSize: 26
                        font.weight: Font.Medium
                    }
                    Pane {
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                        Layout.topMargin: 10
                        padding: 0
                        background: ContinuousRectangle {
                            id: menuSurface
                            radius: 16
                            color: theme.background
                            PanelBorder { edgeColor: mainWindow.messageBubbleRim }
                        }
                        contentItem: ColumnLayout {
                            spacing: 0
                            Repeater {
                                model: settingsPageRoot.sections
                                delegate: Button {
                                    id: sectionButton
                                    required property var modelData
                                    readonly property int highlightInset: 4
                                    HoverHandler { cursorShape: Qt.PointingHandCursor }
                                    Layout.fillWidth: true
                                    Layout.minimumWidth: 0
                                    implicitHeight: Math.max(56, implicitContentHeight + topPadding + bottomPadding)
                                    topInset: highlightInset
                                    bottomInset: highlightInset
                                    leftInset: highlightInset
                                    rightInset: highlightInset
                                    verticalPadding: 8
                                    leftPadding: Platform.isMobile ? 16 : 12
                                    rightPadding: leftPadding
                                    hoverEnabled: !Platform.isMobile
                                    highlighted: settingsPageRoot.section === modelData.key
                                    text: modelData.title
                                    Accessible.description: modelData.description
                                    onClicked: settingsPageRoot.selectSection(modelData.key)
                                    contentItem: RowLayout {
                                        spacing: Platform.isMobile ? 16 : 10
                                        ContinuousRectangle {
                                            implicitWidth: 28
                                            implicitHeight: 28
                                            radius: 10
                                            color: Qt.alpha(theme.accent, 0.13)
                                            ColorImage {
                                                anchors.centerIn: parent
                                                width: 20
                                                height: 20
                                                source: sectionButton.modelData.icon
                                                accentColor: theme.accent
                                            }
                                        }
                                        ColumnLayout {
                                            Layout.fillWidth: true
                                            Layout.minimumWidth: 0
                                            spacing: 3
                                            Text {
                                                Layout.fillWidth: true
                                                Layout.minimumWidth: 0
                                                text: sectionButton.text
                                                color: sectionButton.highlighted ? theme.accent : theme.halfAccent
                                                font.family: geologicaFont.name
                                                font.pixelSize: 15
                                                font.weight: sectionButton.highlighted ? Font.Medium : Font.Normal
                                                wrapMode: Text.Wrap
                                            }
                                            Text {
                                                Layout.fillWidth: true
                                                Layout.minimumWidth: 0
                                                text: sectionButton.modelData.description
                                                color: Qt.alpha(theme.text, 0.62)
                                                font.family: geologicaFont.name
                                                font.pixelSize: 12
                                                wrapMode: Text.Wrap
                                            }
                                        }
                                    }
                                    background: ChatRowBackground {
                                        radius: Math.max(0, menuSurface.radius - sectionButton.highlightInset)
                                        pressed: sectionButton.down
                                        visible: sectionButton.highlighted || sectionButton.hovered
                                            || sectionButton.visualFocus || sectionButton.down
                                    }
                                }
                            }
                        }
                    }
                    Text {
                        readonly property string platformName: Platform.isMobile ? "Android"
                            : Platform.useMacWindowFrame ? "macOS" : Platform.os === "windows" ? "Windows" : "Linux"
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                        Layout.topMargin: 14
                        horizontalAlignment: Text.AlignHCenter
                        text: "Patronus " + Qt.application.version + " · " + platformName
                        color: Qt.alpha(theme.text, 0.5)
                        font.family: geologicaFont.name
                        font.pixelSize: 12
                        wrapMode: Text.Wrap
                    }
                }
            }

            Rectangle {
                visible: !Platform.isMobile
                x: sectionMenu.width
                width: 1
                height: parent.height
                color: mainWindow.chatPanelBorderColor
            }

            Item {
                anchors.fill: parent
                anchors.leftMargin: Platform.isMobile ? 0 : sectionMenu.width + 1
                visible: settingsPageRoot.section !== ""

                ColumnLayout {
                    id: sectionHeader
                    anchors.top: parent.top
                    anchors.topMargin: Platform.isMobile ? 4 : 20
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: scrollArea1.width
                    BackButton {
                        visible: Platform.isMobile
                        Layout.bottomMargin: 8
                        backAction: settingsPageRoot.backToSettingsMenu
                    }
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 10
                        ColorImage {
                            visible: !Platform.isMobile
                            Layout.preferredWidth: 24
                            Layout.preferredHeight: Layout.preferredWidth
                            source: settingsPageRoot.currentSection?.icon || ""
                            accentColor: theme.accent
                        }
                        Text {
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            text: settingsPageRoot.currentSection?.title || ""
                            color: theme.accent
                            font.pixelSize: Platform.isMobile ? 24 : 28
                            font.family: geologicaFont.name
                            font.weight: Font.Medium
                            wrapMode: Text.Wrap
                        }
                        GlassPill {
                            objectName: "vaultPasswordAction"
                            backdropItem: settingsPageRoot.background
                            visible: vaultSection.selected && SecretVault.unlocked
                                && !!vaultSection.item && !vaultSection.item.editing
                            enabled: !SecretVault.busy && !AppSession.busy
                            text: SecretVault.protectedVault ? qsTr("Change password") : qsTr("Set password")
                            onClicked: vaultSection.item.editPassword(false)
                        }
                        SettingsEntryButton {
                            visible: settingsPageRoot.section === "profile" || settingsPageRoot.section === "general"
                            text: qsTr("Save")
                            onClicked: {
                                if (settingsPageRoot.saveAll()) {
                                    stack.pop()
                                } else {
                                    settingsPageRoot.selectSection("general")
                                    settingsPageRoot.showServerValidation = true
                                }
                            }
                        }
                    }
                }

                ScrollView {
                    id: scrollArea1
                    WheelScroller { flickable: scrollArea1.contentItem }
                    width: Math.min(parent.width - (Platform.isMobile ? 24 : 32), 720)
                    contentWidth: width
                    anchors.horizontalCenter: parent.horizontalCenter
                    anchors.top: sectionHeader.bottom
                    anchors.topMargin: 12
                    anchors.bottom: parent.bottom
                    clip: true
                    contentHeight: columnLayout.implicitHeight + (Platform.isMobile
                        && !(Platform.isAndroid && AndroidSystemUi.available && AndroidSystemUi.edgeToEdge
                             && AndroidSystemUi.keyboardHeight > 0) ? 90 : 0)
                    ScrollBar.vertical: PatronusScrollBar {
                        parent: scrollArea1
                        x: scrollArea1.mirrored ? 0 : scrollArea1.width - width
                        y: scrollArea1.topPadding
                        height: scrollArea1.availableHeight
                        thumbColor: theme.accent
                    }
                    ScrollBar.horizontal.policy: ScrollBar.AlwaysOff
                    ColumnLayout {
                        id: columnLayout
                        width: scrollArea1.width
                        spacing: 14
                        SettingsSection {
                            id: profileSection
                            selected: settingsPageRoot.section === "profile"
                            sourceComponent: profileContent
                        }
                        SettingsSection {
                            id: generalSection
                            selected: settingsPageRoot.section === "general"
                            sourceComponent: generalContent
                        }
                        SettingsSection {
                            id: appearanceSection
                            selected: settingsPageRoot.section === "appearance"
                            asynchronous: true
                            sourceComponent: appearanceContent
                        }
                        SettingsSection {
                            selected: settingsPageRoot.section === "security"
                            sourceComponent: securityContent
                        }
                        SettingsSection {
                            selected: settingsPageRoot.section === "notifications"
                            sourceComponent: notificationsContent
                        }
                        SettingsSection {
                            selected: settingsPageRoot.section === "behavior"
                            sourceComponent: behaviorContent
                        }
                        SettingsSection {
                            selected: settingsPageRoot.section === "io"
                            sourceComponent: ioContent
                        }
                        SettingsSection {
                            id: vaultSection
                            selected: settingsPageRoot.section === "vault"
                            active: selected
                            sourceComponent: vaultContent
                        }
                        Rectangle {
                            Layout.fillWidth: true
                            Layout.preferredHeight: 30
                            color: "transparent"
                        }
                    }
                }

                BusyIndicator {
                    anchors.centerIn: parent
                    running: appearanceSection.selected && appearanceSection.status === Loader.Loading
                    visible: running
                }

                Component {
                    id: profileContent
                    ColumnLayout {
                        spacing: 14
                        readonly property bool dirty: firstNameInput.inputText !== Settings.getTextSetting("firstName")
                            || lastNameInput.inputText !== Settings.getTextSetting("lastName")
                            || aboutMeInput.inputText !== Settings.getTextSetting("aboutMe")
                            || nameStyleField.styleCss !== Settings.getTextSetting("nameStyle")

                        function save() {
                            Settings.setTextSetting("firstName", firstNameInput.inputText)
                            Settings.setTextSetting("lastName", lastNameInput.inputText)
                            Settings.setTextSetting("aboutMe", aboutMeInput.inputText)
                            Settings.setTextSetting("nameStyle", nameStyleField.styleCss)
                        }

                        SettingsPanel {
                            heading: qsTr("Account")
                            GridLayout {
                                id: accountLayout
                                readonly property bool split: width >= 480
                                Layout.fillWidth: true
                                Layout.minimumWidth: 0
                                columns: split ? 2 : 1
                                columnSpacing: 24
                                rowSpacing: 18
                                ColumnLayout {
                                    Layout.alignment: Qt.AlignHCenter | Qt.AlignVCenter
                                    Layout.preferredWidth: accountLayout.split ? Math.round(accountLayout.width * 0.32) : accountLayout.width
                                    Layout.maximumWidth: Layout.preferredWidth
                                    Layout.minimumWidth: 0
                                    spacing: 5
                                    ProfileAvatar {
                                        id: settingsAvatar
                                        Layout.preferredWidth: accountLayout.split ? 108 : 94
                                        Layout.preferredHeight: Layout.preferredWidth
                                        initial: firstNameText.firstName.charAt(0).toUpperCase() || "A"
                                        allowRemoval: true
                                        onRemoveRequested: optionsMenu5.open()
                                    }
                                    Menu {
                                        id: optionsMenu5
                                        transformOrigin: Item.TopLeft
                                        enter: MenuTransition {}
                                        exit: MenuTransition { closing: true }
                                        parent: settingsAvatar
                                        y: settingsAvatar.height
                                        topInset: 0
                                        bottomInset: 0
                                        padding: 0
                                        property bool leftAlign: false
                                        property bool isRed: false
                                        background: ContinuousRectangle {
                                            implicitWidth: 100
                                            color: mainWindow.chatPanelSurface
                                            border.color: mainWindow.chatPanelBorderColor
                                            border.width: 1
                                            radius: 14

                                            PanelBorder {
                                                edgeColor: mainWindow.chatPanelBorderColor
                                            }
                                        }
                                        MyMenuItem {
                                            text: qsTr("Delete")
                                            onTriggered: {
                                                MainSignals.emitAvatarDeleted()
                                                settingsAvatar.hasPhoto = false
                                            }
                                            leftAlign: optionsMenu5.leftAlign
                                            isRed: true
                                            width: 100
                                            colorAccent: theme.accent
                                            colorBackground: theme.background
                                            colorHighlighted: mainWindow.adjustContrast(theme.background, 1.1)
                                            iconSource: "resources/remove.svg"
                                        }
                                    }
                                    StyledName {
                                        id: firstNameText
                                        Layout.topMargin: 3
                                        firstName: {
                                            var live = firstNameInput.inputText
                                            if (live && live.length > 0)
                                                return live
                                            // Fall back to the saved name so a transient empty
                                            // (IME quirk on focus) never flashes "Anonymous".
                                            var saved = Settings.getTextSetting("firstName")
                                            return (saved && saved.length > 0) ? saved : qsTr("Anonymous")
                                        }
                                        lastName: {
                                            var live = lastNameInput.inputText
                                            if (live && live.length > 0)
                                                return live
                                            return Settings.getTextSetting("lastName")
                                        }
                                        styleCss: nameStyleField.styleCss
                                        pixelSize: 14
                                        fontFamily: geologicaFont.name
                                        fontWeight: Font.Normal
                                        fallbackColor: theme.accent
                                        Layout.fillWidth: true
                                        Layout.minimumWidth: 0
                                        horizontalAlignment: Text.AlignHCenter
                                        elide: Text.ElideRight
                                    }
                                    AvatarHint { font.weight: Font.Normal }
                                }
                                ColumnLayout {
                                    Layout.fillWidth: true
                                    Layout.preferredWidth: accountLayout.split ? accountLayout.width - Math.round(accountLayout.width * 0.32) - accountLayout.columnSpacing : accountLayout.width
                                    Layout.minimumWidth: 0
                                    spacing: 10
                                    GridLayout {
                                        Layout.fillWidth: true
                                        columns: width >= 390 ? 2 : 1
                                        columnSpacing: 12
                                        rowSpacing: 10
                                        TextSetting {
                                            id: firstNameInput
                                            textWeight: Font.Normal
                                            Layout.preferredWidth: 1
                                            Layout.topMargin: 0
                                            accentColor: theme.accent
                                            lowAccentColor: theme.lowAccent
                                            lowestAccentColor: theme.lowestAccent
                                            backgroundColor: theme.background
                                            settingText: qsTr("First Name")
                                            settingName: "firstName"
                                        }
                                        TextSetting {
                                            id: lastNameInput
                                            textWeight: Font.Normal
                                            Layout.preferredWidth: 1
                                            Layout.topMargin: 0
                                            accentColor: theme.accent
                                            lowAccentColor: theme.lowAccent
                                            lowestAccentColor: theme.lowestAccent
                                            backgroundColor: theme.background
                                            settingText: qsTr("Last Name")
                                            settingName: "lastName"
                                        }
                                    }
                                    ManyTextSetting {
                                        id: aboutMeInput
                                        textWeight: Font.Normal
                                        Layout.topMargin: 0
                                        accentColor: theme.accent
                                        lowAccentColor: theme.lowAccent
                                        lowestAccentColor: theme.lowestAccent
                                        backgroundColor: theme.background
                                        settingText: qsTr("About Me")
                                        settingName: "aboutMe"
                                    }
                                }
                            }
                            SettingsAction {
                                id: infoPubKeyButton
                                Layout.alignment: Qt.AlignHCenter
                                Layout.preferredWidth: Math.min(accountLayout.width, 520)
                                Layout.minimumWidth: 0
                                Layout.topMargin: 6
                                icon.source: "resources/fingerprint.svg"
                                buttonColor: theme.accent
                                backgroundColor: "transparent"
                                hoverEnabled: false
                                background: ContinuousRectangle {
                                    radius: infoPubKeyButton.cornerRadius
                                    color: Qt.rgba(theme.accent.r, theme.accent.g, theme.accent.b,
                                                   infoPubKeyButton.down ? 0.19 : 0)
                                    Behavior on color { ColorAnimation { duration: 100 } }
                                }
                                readonly property string publicKey: Account.getPublicKey()
                                readonly property string label: copiedTimer.running
                                    ? qsTr("Public key copied to clipboard") : qsTr("Public key:\n").trim()
                                text: label + (keyValue.visible ? "\n" + publicKey : "")
                                topPadding: 0
                                bottomPadding: 0
                                font.pixelSize: Platform.isMobile ? 10 : 12
                                font.family: geologicaFont.name
                                font.weight: Font.Normal
                                contentItem: Item {
                                    RowLayout {
                                        anchors.centerIn: parent
                                        width: Math.min(implicitWidth, parent.width)
                                        spacing: 10
                                        ColorImage {
                                            Layout.preferredWidth: 18
                                            Layout.preferredHeight: 18
                                            source: infoPubKeyButton.icon.source
                                            accentColor: infoPubKeyButton.buttonColor
                                        }
                                        ColumnLayout {
                                            Layout.fillWidth: true
                                            Layout.minimumWidth: 0
                                            spacing: 0
                                            Text {
                                                Layout.fillWidth: true
                                                text: infoPubKeyButton.label
                                                horizontalAlignment: Text.AlignLeft
                                                font: infoPubKeyButton.font
                                                color: infoPubKeyButton.buttonColor
                                                elide: Text.ElideRight
                                            }
                                            Text {
                                                id: keyValue
                                                Layout.fillWidth: true
                                                visible: !copiedTimer.running && text.length > 0
                                                text: infoPubKeyButton.publicKey
                                                horizontalAlignment: Text.AlignLeft
                                                font: infoPubKeyButton.font
                                                color: infoPubKeyButton.buttonColor
                                                elide: Text.ElideMiddle
                                            }
                                        }
                                    }
                                }
                                Timer {
                                    id: copiedTimer
                                    interval: 1000
                                }
                                onClicked: {
                                    ClipboardHelper.setText(publicKey)
                                    copiedTimer.restart()
                                }
                            }
                        }
                        SettingsPanel {
                            heading: qsTr("Unique name style")
                            NameStyleField {
                                id: nameStyleField
                                host: mainWindow
                                textWeight: Font.Normal
                                Layout.fillWidth: true
                                Layout.topMargin: 0
                                accentColor: theme.accent
                                lowAccentColor: theme.lowAccent
                                lowestAccentColor: theme.lowestAccent
                                backgroundColor: theme.background
                                previewFirstName: firstNameInput.inputText
                                previewLastName: lastNameInput.inputText
                            }
                        }
                    }
                }

                Component {
                    id: generalContent
                    ColumnLayout {
                        spacing: 14
                        readonly property string address: serverAddressInput.inputText
                        readonly property bool dirty: address !== Settings.getTextSetting("serverAddress")
                            || updatesRepositoryInput.inputText !== Settings.getTextSetting("updatesRepository", updatesRepositoryInput.defaultValue)

                        function save(cleanServer) {
                            Settings.setTextSetting("serverAddress", cleanServer)
                            Settings.setTextSetting("updatesRepository", updatesRepositoryInput.inputText.trim() || updatesRepositoryInput.defaultValue)
                        }

                        SettingsPanel {
                            heading: qsTr("Language")
                            LanguagePicker {}
                        }
                        SettingsPanel {
                            heading: qsTr("For advanced users")
                            TextSetting {
                                id: serverAddressInput
                                textWeight: Font.Normal
                                Layout.topMargin: 0
                                accentColor: theme.accent
                                lowAccentColor: theme.lowAccent
                                lowestAccentColor: theme.lowestAccent
                                backgroundColor: theme.background
                                settingText: qsTr("Server Address")
                                settingName: "serverAddress"
                                placeholderText: "example.org:443"
                            }
                            Text {
                                visible: settingsPageRoot.showServerValidation && !mainWindow.isValidServerAddress(
                                    mainWindow.sanitizeServerAddress(serverAddressInput.inputText))
                                Layout.fillWidth: true
                                text: qsTr("Invalid server address")
                                color: theme.redAccent
                                wrapMode: Text.Wrap
                            }
                        }
                        SettingsPanel {
                            heading: qsTr("Updates")
                            TextSetting {
                                id: updatesRepositoryInput
                                textWeight: Font.Normal
                                Layout.topMargin: 0
                                accentColor: theme.accent
                                lowAccentColor: theme.lowAccent
                                lowestAccentColor: theme.lowestAccent
                                backgroundColor: theme.background
                                settingText: qsTr("Repository")
                                settingName: "updatesRepository"
                                defaultValue: "cathxrsys/patronus"
                                placeholderText: defaultValue
                            }
                            BoolSetting {
                                settingName: "autoCheckUpdates"
                                settingText: qsTr("Automatically check for updates")
                                accentColor: theme.accent
                                defaultValue: true
                                onToggled: checked => {
                                    if (checked) Qt.callLater(UpdateManager.checkAutomatically)
                                }
                            }
                        }
                        SettingsPanel {
                            heading: qsTr("Danger Zone")
                            headingColor: theme.redAccent
                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 10
                                DangerAction {
                                    icon.source: "resources/hacker.svg"
                                    text: qsTr("I've been hacked")
                                    onClicked: stack.push(hackedPage)
                                }
                                DangerAction {
                                    icon.source: "resources/remove.svg"
                                    text: qsTr("Reset app & delete account")
                                    onClicked: stack.push(resetPage)
                                }
                            }
                        }
                    }
                }

                Component {
                    id: appearanceContent
                    ColumnLayout {
                        spacing: 14
                        SettingsPanel {
                            heading: qsTr("Theme")
                            PreviewGrid {
                                minimumCardWidth: 78
                                model: [
                                    { key: "dark", label: "Dark", palette: telegraphTheme },
                                    { key: "violet", label: "Violet", palette: violetTheme },
                                    { key: "highContrast", label: "OLED", palette: highContrastTheme },
                                    { key: "amber", label: "Amber", palette: amberTheme },
                                    { key: "ocean", label: "Ocean", palette: oceanTheme },
                                    { key: "rose", label: "Rose", palette: roseTheme },
                                    { key: "terminal", label: "Terminal", palette: darkTheme },
                                    { key: "night", label: "Night", palette: nightTheme },
                                    { key: "graphite", label: "Graphite", palette: graphiteTheme },
                                    { key: "indigo", label: "Indigo", palette: indigoTheme },
                                    { key: "coral", label: "Coral", palette: coralTheme },
                                    { key: "sage", label: "Sage", palette: sageTheme },
                                    { key: "copper", label: "Copper", palette: copperTheme },
                                    { key: "nord", label: "Nord", palette: nordTheme },
                                    { key: "lime", label: "Lime", palette: limeTheme },
                                    { key: "garnet", label: "Garnet", palette: garnetTheme }
                                ]
                                delegate: ThemePreviewButton {}
                            }
                            BoolSetting {
                                accentColor: theme.accent
                                settingName: "accentIncomingMessages"
                                settingText: qsTr("Accent color for incoming messages")
                                defaultValue: false
                                onToggled: checked => mainWindow.accentIncomingMessages = checked
                            }
                        }
                        SettingsPanel {
                            visible: Platform.isDesktop
                            heading: qsTr("Chats")
                            BoolSetting {
                                accentColor: theme.accent
                                settingName: "smoothChatScrolling"
                                settingText: qsTr("Smooth scrolling")
                                defaultValue: false
                                onToggled: checked => mainWindow.smoothChatScrolling = checked
                            }
                            SettingsAdjustment {
                                visible: mainWindow.smoothChatScrolling
                                label: qsTr("Scroll step") + "  " + chatScrollPreferences.multiplier + "×"
                                key: "multiplier"
                                preferences: chatScrollPreferences
                                range: [1, 5]
                                accentColor: theme.accent
                                settingsFontFamily: geologicaFont.name
                            }
                        }
                        SettingsPanel {
                            id: secretMediaPanel
                            heading: qsTr("Secret media")
                            GridLayout {
                                Layout.fillWidth: true
                                columns: Platform.isDesktop && width >= 500 ? 2 : 1
                                uniformCellWidths: true
                                columnSpacing: 20
                                rowSpacing: 4
                                SettingsAdjustment {
                                    label: qsTr("Dot density") + "\u00a0\u00a0" + secretPreviewPreferences.densityLabel
                                    key: "position"
                                    preferences: secretPreviewPreferences
                                    range: secretPreviewPreferences.range
                                    accentColor: theme.accent
                                    settingsFontFamily: geologicaFont.name
                                }
                                SettingsAdjustment {
                                    label: qsTr("Smoothness") + "\u00a0\u00a0" + secretPreviewPreferences.smoothness + "%"
                                    key: "smoothness"
                                    preferences: secretPreviewPreferences
                                    range: secretPreviewPreferences.range
                                    accentColor: theme.accent
                                    settingsFontFamily: geologicaFont.name
                                }
                            }
                            SecretPreview {
                                Layout.fillWidth: true
                                Layout.preferredHeight: Platform.isMobile ? 112 : 136
                                // Synthetic sunset swatch. Never load a private message in settings.
                                mosaic: "KENcOGiHSY-YRn-SNWCHRVCHdE-FmGGI".repeat(2)
                                      + "JVBdQoaCdLOWsr-iwJeapWaJtGeN2YqB".repeat(2)
                                      + "JUBJQmhntJp9_8GC_JdlzlZhdz9pVEJz".repeat(2)
                                      + "FSxDJjJRUkBhdkRgcj5ZQipSLilLGylE".repeat(2)
                                dotDensity: secretPreviewPreferences.density
                                dotSmoothness: secretPreviewPreferences.smoothness
                                fallbackColor: mainWindow.chatPanelSurface
                                animate: visible && !AppSession.locked && inViewport
                                readonly property bool inViewport: {
                                    const viewport = scrollArea1.contentItem
                                    const top = secretMediaPanel.y - viewport.contentY
                                    return top < viewport.height && top + secretMediaPanel.height > 0
                                }
                                ColorImage {
                                    anchors.centerIn: parent
                                    width: 28
                                    height: 28
                                    source: "resources/lock.svg"
                                }
                            }
                        }
                        SettingsPanel {
                            heading: qsTr("Chat wallpaper")
                            WallpaperControls {
                                id: wallpaperControls
                                host: mainWindow
                                onPalettePicked: {
                                    if (!Platform.isMobile)
                                        return
                                    const viewport = scrollArea1.contentItem
                                    const top = wallpaperControls.mapToItem(viewport.contentItem, 0, 0).y - 6
                                    if (viewport.contentY > top) {
                                        viewport.cancelFlick()
                                        viewport.contentY = Math.max(viewport.originY, top)
                                    }
                                }
                                settingsFontFamily: geologicaFont.name
                                previewBorderColor: mainWindow.messageBubbleRim
                                surfaceColor: mainWindow.chatPanelSurface
                                preferences: wallpaperPreferences
                                backgroundColor: theme.background
                                textColor: theme.text
                                accentColor: theme.accent
                            }

                        }
                        SettingsPanel {
                            heading: qsTr("Liquid glass")
                            GridLayout {
                                Layout.fillWidth: true
                                columns: Platform.isDesktop && width >= 500 ? 2 : 1
                                uniformCellWidths: true
                                columnSpacing: 20
                                rowSpacing: 4
                                BoolSetting {
                                    accentColor: theme.accent
                                    settingName: "liquidGlassEnabled"
                                    settingText: qsTr("Enable liquid glass")
                                    onToggled: checked => glassPreferences.active = checked
                                }
                                BoolSetting {
                                    visible: Platform.isDesktop
                                    accentColor: theme.accent
                                    settingName: "liquidGlassDocked"
                                    settingText: qsTr("Docked")
                                    defaultValue: Platform.isDesktop
                                    onToggled: checked => glassPreferences.docked = checked
                                }
                                BoolSetting {
                                    visible: Platform.isDesktop && glassPreferences.active && glassPreferences.docked
                                    accentColor: theme.accent
                                    settingName: "liquidGlassFadeHeader"
                                    settingText: qsTr("Fade header into background")
                                    defaultValue: true
                                    onToggled: checked => glassPreferences.fadeHeader = checked
                                }
                                BoolSetting {
                                    visible: glassPreferences.active
                                    accentColor: theme.accent
                                    settingName: "liquidGlassMessageBubbles"
                                    settingText: qsTr("Glass message bubbles")
                                    defaultValue: true
                                    onToggled: checked => glassPreferences.messageBubbles = checked
                                }
                                BoolSetting {
                                    visible: glassPreferences.active
                                    accentColor: theme.accent
                                    settingName: "liquidGlassMessageMenu"
                                    settingText: qsTr("Glass context menus")
                                    defaultValue: true
                                    onToggled: checked => glassPreferences.messageMenu = checked
                                }
                            }
                            GridLayout {
                                Layout.fillWidth: true
                                visible: glassPreferences.active
                                columns: Platform.isDesktop && width >= 500 ? 2 : 1
                                uniformCellWidths: true
                                columnSpacing: 20
                                rowSpacing: 4
                                Repeater {
                                    model: glassPreferences.active ? [
                                        { key: "blur", label: qsTr("Blur") },
                                        { key: "refraction", label: qsTr("Refraction") },
                                        { key: "dispersionStrength", label: qsTr("Chromatic aberration strength") },
                                        { key: "dispersionDistance", label: qsTr("Color separation") },
                                        { key: "tint", label: qsTr("Theme tint") },
                                        { key: "borderOpacity", label: qsTr("Border opacity") },
                                        { key: "highlightBrightness", label: qsTr("Highlight brightness") }
                                    ] : []
                                    delegate: SettingsAdjustment {
                                        required property var modelData
                                        key: modelData.key
                                        label: modelData.label
                                        preferences: glassPreferences
                                        range: glassPreferences.ranges[key]
                                        settingsFontFamily: geologicaFont.name
                                        accentColor: theme.accent
                                    }
                                }
                                SettingsAdjustment {
                                    visible: Platform.isDesktop && glassPreferences.docked && glassPreferences.fadeHeader
                                    key: "headerFadePosition"
                                    label: qsTr("Header gradient position")
                                    preferences: glassPreferences
                                    range: glassPreferences.ranges[key]
                                    settingsFontFamily: geologicaFont.name
                                    accentColor: theme.accent
                                }
                            }
                            Loader {
                                active: Platform.isDesktop
                                visible: active
                                Layout.fillWidth: true
                                Layout.preferredHeight: active ? 204 : 0
                                sourceComponent: GlassPreview {}
                            }
                        }
                        SettingsPanel {
                            heading: qsTr("Code")
                            BoolSetting {
                                accentColor: theme.accent
                                settingName: "useThemeCodeBackground"
                                settingText: qsTr("Use the active theme's background")
                                defaultValue: true
                                onToggled: checked => mainWindow.useThemeCodeBackground = checked
                            }
                            SettingsAdjustment {
                                label: qsTr("Font size") + "\u00a0\u00a0" + codePreferences.pixelSize
                                key: "pixelSize"
                                preferences: codePreferences
                                range: codePreferences.range
                                accentColor: theme.accent
                                settingsFontFamily: geologicaFont.name
                            }
                            PreviewConversation {
                                id: codePreview
                                readonly property int inset: Platform.isMobile ? 10 : 14
                                Layout.fillWidth: true
                                implicitHeight: sampleBubble.height + 2 * inset
                                MessageBubble {
                                    id: sampleBubble
                                    texture: codePreview.wallpaper.bubbleTexture
                                    x: codePreview.inset
                                    y: codePreview.inset
                                    width: parent.width - 2 * codePreview.inset
                                    height: sampleCode.implicitHeight + 16
                                    CodeBlock {
                                        id: sampleCode
                                        x: 8
                                        y: 8
                                        width: parent.width - 16
                                        host: mainWindow
                                        backdrop: codePreview.wallpaper
                                        mobile: Platform.isMobile
                                        language: "python"
                                        code: "def stars(n):\n    return \"*\" * n\n\nprint(stars(5))"
                                        onCopyCode: text => ClipboardHelper.setText(text)
                                    }
                                }
                            }
                        }
                    }
                }

                Component {
                    id: vaultContent
                    ColumnLayout {
                        id: vault
                        spacing: 14
                        property bool editing: false
                        property bool removing: false
                        property string notice: ""
                        property bool problem: false

                        function reset() {
                            vaultPass.editor.clear()
                            vaultNew.editor.clear()
                            vaultConfirm.editor.clear()
                            editing = removing = problem = false
                            notice = ""
                        }
                        function editPassword(remove) {
                            reset()
                            editing = true
                            removing = remove
                            if (SecretVault.protectedVault) vaultPass.editor.forceActiveFocus()
                            else vaultNew.editor.forceActiveFocus()
                        }
                        function enter() {
                            if (!visible || SecretVault.unlocked || SecretVault.busy) return
                            if (!SecretVault.protectedVault)
                                SecretVault.unlock("")
                            else vaultPass.editor.forceActiveFocus()
                        }
                        Component.onCompleted: Qt.callLater(enter)
                        Component.onDestruction: SecretVault.lock()
                        Connections {
                            target: Qt.application
                            function onStateChanged() {
                                if (Qt.application.state === Qt.ApplicationActive) Qt.callLater(vault.enter)
                                else vault.reset()
                            }
                        }
                        Connections {
                            target: SecretVault
                            function onFailed() {
                                vault.problem = true
                                vault.notice = qsTr("Could not open the vault. Check the password and try again.")
                            }
                            function onPasswordSaved() {
                                vault.reset()
                                vault.notice = SecretVault.protectedVault ? qsTr("Password saved.") : qsTr("Password removed.")
                            }
                        }
                        SettingsPanel {
                            implicitWidth: 340
                            visible: !SecretVault.unlocked || vault.editing
                            heading: qsTr("Vault password")
                            enabled: !SecretVault.busy && !AppSession.busy
                            PrivacyNote {
                                text: vault.removing ? qsTr("Anyone with access to this profile will be able to open the vault.")
                                    : qsTr("Initially the vault uses your local password. You can change it independently.")
                            }
                            PasswordSetting {
                                id: vaultPass
                                editor.objectName: "vaultPassword"
                                visible: SecretVault.protectedVault
                                settingText: SecretVault.unlocked ? qsTr("Current password") : qsTr("Password")
                                onAccepted: {
                                    if (vaultNew.visible) vaultNew.editor.forceActiveFocus()
                                    else if (vaultSave.enabled) vaultSave.clicked()
                                }
                            }
                            PasswordSetting {
                                id: vaultNew
                                visible: vault.editing && !vault.removing
                                settingText: qsTr("New password")
                                onAccepted: vaultConfirm.editor.forceActiveFocus()
                            }
                            PasswordSetting {
                                id: vaultConfirm
                                visible: vaultNew.visible
                                settingText: qsTr("Repeat password")
                                onAccepted: if (vaultSave.enabled) vaultSave.clicked()
                            }
                            PrivacyNote {
                                visible: vaultConfirm.visible && !!vaultConfirm.inputText && vaultNew.inputText !== vaultConfirm.inputText
                                color: theme.redAccent
                                text: qsTr("Passwords do not match.")
                            }
                            EntryButton {
                                id: vaultSave
                                objectName: "openOrSaveVault"
                                text: !SecretVault.unlocked ? qsTr("Open vault")
                                    : vault.removing ? qsTr("Remove password") : qsTr("Save")
                                fillColor: vault.removing ? theme.redAccent : theme.accent
                                enabled: (!vaultPass.visible || !!vaultPass.inputText)
                                    && (!vaultNew.visible || (!!vaultNew.inputText.trim() && vaultNew.inputText === vaultConfirm.inputText))
                                onClicked: {
                                    vault.notice = ""
                                    Qt.inputMethod.hide()
                                    if (SecretVault.unlocked)
                                        SecretVault.changePassword(vaultPass.inputText, vault.removing ? "" : vaultNew.inputText)
                                    else SecretVault.unlock(vaultPass.inputText)
                                    vaultPass.editor.clear()
                                    vaultNew.editor.clear()
                                    vaultConfirm.editor.clear()
                                }
                            }
                            RowLayout {
                                visible: vault.editing
                                Layout.fillWidth: true
                                EntryButton {
                                    visible: SecretVault.protectedVault && !vault.removing
                                    Layout.preferredWidth: 1
                                    Layout.minimumWidth: 0
                                    secondary: true
                                    text: qsTr("Remove password")
                                    onClicked: vault.editPassword(true)
                                }
                                EntryButton {
                                    Layout.preferredWidth: 1
                                    Layout.minimumWidth: 0
                                    secondary: true
                                    text: qsTr("Cancel")
                                    onClicked: vault.reset()
                                }
                            }
                        }
                        PrivacyNote {
                            visible: !!vault.notice
                            color: vault.problem ? theme.redAccent : theme.accent
                            text: vault.notice
                        }
                        PrivacyNote {
                            visible: SecretVault.unlocked && !vault.editing && !SecretVault.items.length
                            text: qsTr("Secret photos and videos without a timer appear here after viewing.")
                        }
                        GridView {
                            id: vaultGrid
                            objectName: "vaultGallery"
                            visible: SecretVault.unlocked && !vault.editing && count > 0
                            Layout.fillWidth: true
                            Layout.preferredHeight: Math.min(Math.ceil(count / columns) * cellHeight,
                                Math.max(cellHeight * 2, scrollArea1.availableHeight - 14))
                            clip: true
                            readonly property int columns: Math.max(3, Math.floor(width / 128))
                            cellWidth: Math.max(1, Math.floor(width / columns))
                            cellHeight: cellWidth
                            model: SecretVault.items
                            ScrollBar.vertical: PatronusScrollBar { thumbColor: theme.accent }
                            delegate: Item {
                                id: tile
                                required property int index
                                required property var modelData
                                width: vaultGrid.cellWidth - 3
                                height: width
                                clip: true
                                readonly property url media: mainWindow.toLocalFileUrl(modelData.path)
                                Image {
                                    anchors.fill: parent
                                    visible: !tile.modelData.isVideo
                                    source: visible ? tile.media : ""
                                    fillMode: Image.PreserveAspectCrop
                                    autoTransform: true
                                    sourceSize: Qt.size(384, 384)
                                    cache: false
                                    asynchronous: true
                                }
                                Loader {
                                    anchors.fill: parent
                                    active: tile.modelData.isVideo
                                    sourceComponent: Item {
                                        ChatPreviewPlayer {
                                            inputUrl: tile.media
                                            videoOutput: tileVideo
                                            livePreview: false
                                            keyboardInMotion: false
                                        }
                                        VideoOutput {
                                            id: tileVideo
                                            anchors.fill: parent
                                            fillMode: VideoOutput.PreserveAspectCrop
                                        }
                                        ColorImage {
                                            anchors.centerIn: parent
                                            width: 24
                                            height: 24
                                            source: "resources/play.svg"
                                            accentColor: "white"
                                        }
                                    }
                                }
                                MouseArea {
                                    anchors.fill: parent
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: if (SecretVault.unlocked)
                                        mainWindow.openMediaViewerList(SecretVault.items, tile.index, "vault")
                                }
                            }
                        }
                    }
                }

                Component {
                    id: securityContent
                    ColumnLayout {
                        id: security
                        spacing: 14
                        property bool removing: false
                        property bool editing: !AppSession.protectedProfile
                        property string notice: ""
                        property bool problem: false
                        function reset() {
                            current.editor.clear()
                            replacement.editor.clear()
                            confirmPass.editor.clear()
                            editing = !AppSession.protectedProfile
                            removing = false
                            notice = ""
                            problem = false
                        }
                        onVisibleChanged: if (!visible) reset()
                        Connections {
                            target: AppSession
                            function onPasswordChanged() {
                                security.reset()
                                security.notice = AppSession.protectedProfile ? qsTr("Password saved.") : qsTr("Password removed.")
                            }
                            function onFailed() {
                                security.problem = true
                                security.notice = qsTr("Could not save changes. Check the current password and free disk space.")
                            }
                        }
                        SettingsPanel {
                            implicitWidth: 340
                            heading: qsTr("Local password")
                            PrivacyNote {
                                text: db.cleanupPending ? qsTr("Some older copies could not be removed. Close any open files and restart Patronus.")
                                    : security.removing ? qsTr("Removing the password will leave your local data unprotected.")
                                    : AppSession.protectedProfile && !security.editing ? qsTr("Your database and local attachments are protected. Original files and exported copies remain outside this protection.")
                                    : qsTr("Use a long, unique password. Your recovery phrase cannot unlock local history.")
                            }
                            PrivacyNote {
                                visible: !AppSession.protectedProfile && !SecretVault.protectedVault
                                text: qsTr("This also sets the initial password for your Secret vault.")
                            }
                            PrivacyNote {
                                visible: security.removing && SecretVault.protectedVault
                                text: qsTr("Your vault password will stay in place.")
                            }
                            PasswordSetting {
                                id: current
                                visible: security.editing && AppSession.protectedProfile
                                settingText: qsTr("Current password")
                                onAccepted: if (security.removing) { if (savePass.enabled) savePass.clicked() } else replacement.editor.forceActiveFocus()
                            }
                            PasswordSetting {
                                id: replacement
                                editor.objectName: "newPassword"
                                visible: security.editing && !security.removing
                                settingText: qsTr("New password")
                                onAccepted: confirmPass.editor.forceActiveFocus()
                            }
                            PasswordSetting {
                                id: confirmPass
                                editor.objectName: "confirmPassword"
                                visible: security.editing && !security.removing
                                settingText: qsTr("Repeat password")
                                onAccepted: if (savePass.enabled) savePass.clicked()
                            }
                            PrivacyNote {
                                visible: confirmPass.visible && confirmPass.inputText.length > 0 && confirmPass.inputText !== replacement.inputText
                                color: theme.redAccent
                                text: qsTr("Passwords do not match.")
                            }
                            PrivacyNote {
                                visible: !!security.notice || AppSession.delayed
                                color: security.problem ? theme.redAccent : theme.accent
                                text: AppSession.delayed ? qsTr("Please wait before trying again.") : security.notice
                            }
                            EntryButton {
                                id: savePass
                                objectName: "savePassword"
                                visible: security.editing
                                text: security.removing ? qsTr("Remove password")
                                    : AppSession.protectedProfile ? qsTr("Change password") : qsTr("Set password")
                                fillColor: security.removing ? theme.redAccent : theme.accent
                                enabled: !AppSession.busy && !AppSession.delayed && (!current.visible || current.inputText.length > 0)
                                    && (security.removing || (replacement.inputText.trim().length > 0 && replacement.inputText === confirmPass.inputText))
                                onClicked: {
                                    security.notice = ""
                                    Qt.inputMethod.hide()
                                    AppSession.changePassword(current.inputText, security.removing ? "" : replacement.inputText)
                                    current.editor.clear()
                                    replacement.editor.clear()
                                    confirmPass.editor.clear()
                                }
                            }
                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 10
                                visible: AppSession.protectedProfile
                                enabled: !AppSession.busy
                                EntryButton {
                                    Layout.minimumWidth: 0
                                    Layout.preferredWidth: 1
                                    Layout.fillHeight: true
                                    secondary: true
                                    text: security.editing ? qsTr("Cancel") : qsTr("Remove password")
                                    onClicked: {
                                        const remove = !security.editing
                                        security.reset()
                                        if (remove) {
                                            security.editing = security.removing = true
                                            current.editor.forceActiveFocus()
                                        }
                                    }
                                }
                                EntryButton {
                                    Layout.minimumWidth: 0
                                    Layout.preferredWidth: 1
                                    Layout.fillHeight: true
                                    text: qsTr("Change password")
                                    visible: !security.editing
                                    onClicked: { security.reset(); security.editing = true; current.editor.forceActiveFocus() }
                                }
                            }
                        }
                        SettingsPanel {
                            visible: AppSession.protectedProfile
                            enabled: !AppSession.busy
                            implicitWidth: 340
                            heading: qsTr("Auto-lock after inactivity")
                            SettingsComboBox {
                                id: intervalPicker
                                host: mainWindow
                                Accessible.name: qsTr("Auto-lock after inactivity")
                                Layout.fillWidth: true
                                font.family: geologicaFont.name
                                accentColor: theme.accent
                                baseColor: theme.background
                                readonly property var durations: [0,30,60,300,900,1800,3600]
                                model: [qsTr("Never"), qsTr("30 seconds"), qsTr("1 minute"), qsTr("5 minutes"), qsTr("15 minutes"), qsTr("30 minutes"), qsTr("1 hour")]
                                currentIndex: durations.indexOf(AppSession.timeoutSeconds)
                                onActivated: index => AppSession.configure(durations[index], AppSession.interfaceOnly)
                            }
                            StyledCheckBox {
                                objectName: "interfaceOnly"
                                Layout.preferredHeight: Platform.isMobile ? 44 : 32
                                Layout.fillWidth: true
                                Layout.minimumWidth: 0
                                theme: mainWindow.theme
                                text: qsTr("Lock interface only")
                                font.family: geologicaFont.name
                                checked: AppSession.interfaceOnly
                                onToggled: AppSession.configure(AppSession.timeoutSeconds, checked)
                            }
                            PrivacyNote {
                                text: AppSession.interfaceOnly
                                    ? qsTr("Messages and calls can arrive while locked. Unlock to answer a call. The database stays open and keys remain in memory.")
                                    : Platform.isAndroid
                                      ? qsTr("Full lock closes the database, disconnects and stops calls. Android may still show generic push notifications.")
                                      : qsTr("Full lock closes the database, disconnects and stops calls.")
                            }
                            IconActionButton {
                                objectName: "settingsLock"
                                Layout.fillWidth: true
                                text: qsTr("Lock now")
                                icon.source: "resources/secure.svg"
                                onClicked: if (!settingsLockMenu.visible) AppSession.lock()
                                onPressAndHold: settingsLockMenu.open()
                                TapHandler {
                                    enabled: Platform.isDesktop
                                    acceptedButtons: Qt.RightButton
                                    onTapped: settingsLockMenu.open()
                                }
                                LockMenu {
                                    id: settingsLockMenu
                                    backdrop: settingsPageRoot
                                }
                            }
                        }
                        SettingsPanel {
                            visible: Platform.isAndroid
                            implicitWidth: 340
                            heading: qsTr("Screenshots")
                            StyledCheckBox {
                                Layout.preferredHeight: 44
                                Layout.fillWidth: true
                                Layout.minimumWidth: 0
                                theme: mainWindow.theme
                                text: qsTr("Allow screenshots")
                                font.family: geologicaFont.name
                                property string choice: Settings.getTextSetting("allowScreenshots")
                                checked: choice === "" ? !AppSession.protectedProfile : choice === "1"
                                onToggled: {
                                    choice = checked ? "1" : "0"
                                    Settings.setTextSetting("allowScreenshots", choice)
                                }
                            }
                        }
                    }
                }
                Component {
                    id: notificationsContent
                    ColumnLayout {
                        spacing: 14
                        SettingsPanel {
                            BoolSetting {
                                accentColor: theme.accent
                                settingText: qsTr("Enable Notifications")
                                settingName: "notificationsEnabled"
                            }
                            BoolSetting {
                                accentColor: theme.accent
                                settingText: qsTr("Enable sounds")
                                settingName: "soundsEnabled"
                            }
                            BoolSetting {
                                accentColor: theme.accent
                                settingText: qsTr("Enable sound from active chat")
                                settingName: "soundFromActiveChatEnabled"
                            }
                        }
                    }
                }

                Component {
                    id: behaviorContent
                    ColumnLayout {
                        spacing: 14
                        GridLayout {
                            Layout.fillWidth: true
                            columns: width >= 600 ? 2 : 1
                            uniformCellWidths: true
                            columnSpacing: 14
                            rowSpacing: 14
                            SettingsPanel {
                                Layout.alignment: Qt.AlignTop
                                heading: qsTr("Auto-download")
                                BoolSetting {
                                    accentColor: theme.accent
                                    settingText: qsTr("Photos and videos")
                                    settingName: "autoDownloadMedia"
                                    defaultValue: true
                                }
                                BoolSetting {
                                    accentColor: theme.accent
                                    settingText: qsTr("Files")
                                    settingName: "autoDownloadFiles"
                                    defaultValue: false
                                }
                                BoolSetting {
                                    accentColor: theme.accent
                                    settingText: qsTr("Voice messages")
                                    settingName: "autoDownloadVoice"
                                    defaultValue: true
                                }
                            }
                            SettingsPanel {
                                Layout.alignment: Qt.AlignTop
                                heading: qsTr("Calls")
                                BoolSetting {
                                    accentColor: theme.accent
                                    settingText: qsTr("Enable sounds")
                                    settingName: "callSoundsEnabled"
                                    defaultValue: true
                                }
                                BoolSetting {
                                    visible: AndroidSystemUi.available
                                    accentColor: theme.accent
                                    settingText: qsTr("Enable vibration")
                                    settingName: "callVibrationEnabled"
                                    defaultValue: true
                                }
                            }
                            SettingsPanel {
                                Layout.alignment: Qt.AlignTop
                                heading: qsTr("Voice/Video messages")
                                Text {
                                    id: videoLengthLabel
                                    Layout.fillWidth: true
                                    Layout.minimumWidth: 0
                                    text: qsTr("Maximum video message length")
                                    color: theme.accent
                                    font.family: geologicaFont.name
                                    font.pixelSize: 14
                                    wrapMode: Text.Wrap
                                }
                                SettingsComboBox {
                                    host: mainWindow
                                    Accessible.name: videoLengthLabel.text
                                    Layout.fillWidth: true
                                    font.family: geologicaFont.name
                                    accentColor: theme.accent
                                    baseColor: theme.background
                                    model: [qsTr("1 minute"), qsTr("2 minutes"), qsTr("5 minutes"), qsTr("10 minutes"), qsTr("1 hour")]
                                    currentIndex: mainWindow.noteLimitIndex()
                                    onActivated: index => Settings.setTextSetting("videoNoteMinutes", String(mainWindow.noteLimits[index]))
                                }
                                BoolSetting {
                                    accentColor: theme.accent
                                    settingText: qsTr("Legacy voice/video button")
                                    settingName: "legacyVoiceVideoButton"
                                    defaultValue: true
                                }
                            }
                            SettingsPanel {
                                Layout.alignment: Qt.AlignTop
                                heading: qsTr("Media")
                                BoolSetting {
                                    accentColor: theme.accent
                                    settingText: qsTr("Live media-preview")
                                    settingName: "liveMediaPreview"
                                    defaultValue: true
                                }
                            }
                        }
                    }
                }

                Component {
                    id: ioContent
                    ColumnLayout {
                        spacing: 14
                        SettingsPanel {
                            heading: qsTr("Audio")
                            RowLayout {
                                Layout.fillWidth: true
                                Layout.preferredHeight: 44
                                Layout.topMargin: 0

                                Text {
                                    text: qsTr("Microphone")
                                    font.pixelSize: 14
                                    color: theme.accent
                                    Layout.alignment: Qt.AlignLeft
                                    font.family: geologicaFont.name
                                    font.weight: Font.Normal
                                    rightPadding: 10
                                }

                                SettingsComboBox {
                                    host: mainWindow
                                    Layout.fillWidth: true
                                    Layout.minimumWidth: 0
                                    Accessible.name: qsTr("Microphone")
                                    font.family: geologicaFont.name
                                    accentColor: theme.accent
                                    baseColor: theme.background
                                    model: audioDeviceManager.inputDevices
                                    textRole: "description"
                                    currentIndex: audioDeviceManager.selectedInputIndex
                                    onActivated: index => audioDeviceManager.setSelectedInputIndex(index)
                                }
                            }
                        }
                    }
                }
            }

            // Unsaved-changes confirmation. Shown when the user tries to leave
            // the settings page (back button, back gesture, or a bottom-nav tab)
            // with account/server edits that were never saved.
            Popup {
                id: unsavedChangesDialog
                modal: true
                focus: true
                dim: true
                closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside
                parent: Overlay.overlay
                anchors.centerIn: Overlay.overlay
                padding: 0

                // On a phone (or a very narrow desktop window) the buttons stack
                // vertically and the card hugs the screen width; otherwise it is
                // a compact centred card with the buttons in a row.
                readonly property bool compact: Platform.isMobile || mainWindow.width < 560
                width: compact ? Math.min(mainWindow.width - 48, 420) : 420

                Overlay.modal: Rectangle { color: Qt.rgba(0, 0, 0, 0.55) }
                background: Item {}

                // Reset transient state whenever it opens/closes so a stale error
                // never lingers and a dismissed dialog cancels the pending move.
                onOpened: dialogError.text = ""
                onClosed: settingsPageRoot.pendingLeaveAction = null

                contentItem: ContinuousRectangle {
                    id: dialogCard
                    implicitWidth: unsavedChangesDialog.width
                    implicitHeight: dialogColumn.implicitHeight + 48
                    radius: 16
                    color: theme.background
                    border.width: 1
                    border.color: theme.lowestAccent

                    ColumnLayout {
                        id: dialogColumn
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.top: parent.top
                        anchors.margins: 24
                        spacing: 14

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 12

                            Rectangle {
                                Layout.preferredWidth: 40
                                Layout.preferredHeight: 40
                                Layout.alignment: Qt.AlignTop
                                radius: width / 2
                                color: theme.minimumAccent
                                ColorImage {
                                    anchors.centerIn: parent
                                    width: 20
                                    height: 20
                                    source: "resources/save.svg"
                                    accentColor: theme.accent
                                }
                            }

                            ColumnLayout {
                                Layout.fillWidth: true
                                Layout.alignment: Qt.AlignVCenter
                                spacing: 6

                                Text {
                                    Layout.fillWidth: true
                                    text: qsTr("Save changes?")
                                    color: theme.accent
                                    font.pixelSize: 18
                                    font.family: geologicaFont.name
                                    font.weight: Font.Medium
                                    wrapMode: Text.WordWrap
                                }
                                Text {
                                    Layout.fillWidth: true
                                    text: qsTr("You have unsaved changes. Do you want to save them before leaving?")
                                    color: theme.halfAccent
                                    font.pixelSize: 13
                                    font.family: geologicaFont.name
                                    font.weight: Font.Normal
                                    wrapMode: Text.WordWrap
                                    lineHeight: 1.2
                                }
                            }
                        }

                        Text {
                            id: dialogError
                            Layout.fillWidth: true
                            visible: text.length > 0
                            text: ""
                            color: theme.redAccent
                            font.pixelSize: 12
                            font.family: geologicaFont.name
                            font.weight: Font.Normal
                            wrapMode: Text.WordWrap
                        }

                        GridLayout {
                            Layout.fillWidth: unsavedChangesDialog.compact
                            Layout.alignment: unsavedChangesDialog.compact ? Qt.AlignLeft : Qt.AlignRight
                            Layout.topMargin: 4
                            columns: unsavedChangesDialog.compact ? 1 : 3
                            rowSpacing: 8
                            columnSpacing: 8

                            // Cancel — stay on the page, discard nothing.
                            ContinuousRectangle {
                                Layout.fillWidth: unsavedChangesDialog.compact
                                implicitWidth: Math.max(104, cancelLabel.implicitWidth + 34)
                                implicitHeight: 42
                                radius: 8
                                color: cancelHover.containsMouse
                                       ? Qt.rgba(theme.accent.r, theme.accent.g, theme.accent.b, 0.08)
                                       : "transparent"
                                border.width: 1
                                border.color: theme.lowestAccent
                                Behavior on color { ColorAnimation { duration: 110 } }
                                Text {
                                    id: cancelLabel
                                    anchors.centerIn: parent
                                    text: qsTr("Cancel")
                                    color: theme.accent
                                    font.pixelSize: 13
                                    font.family: geologicaFont.name
                                    font.weight: Font.Normal
                                }
                                MouseArea {
                                    id: cancelHover
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: unsavedChangesDialog.close()
                                }
                            }

                            // Don't save — discard the edits and leave.
                            ContinuousRectangle {
                                Layout.fillWidth: unsavedChangesDialog.compact
                                implicitWidth: Math.max(104, discardLabel.implicitWidth + 34)
                                implicitHeight: 42
                                radius: 8
                                color: discardHover.containsMouse
                                       ? Qt.rgba(theme.redAccent.r, theme.redAccent.g, theme.redAccent.b, 0.10)
                                       : "transparent"
                                border.width: 1
                                border.color: theme.redAccent
                                Behavior on color { ColorAnimation { duration: 110 } }
                                Text {
                                    id: discardLabel
                                    anchors.centerIn: parent
                                    text: qsTr("Don't save")
                                    color: theme.redAccent
                                    font.pixelSize: 13
                                    font.family: geologicaFont.name
                                    font.weight: Font.Normal
                                }
                                MouseArea {
                                    id: discardHover
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        var act = settingsPageRoot.pendingLeaveAction
                                        unsavedChangesDialog.close()
                                        if (act) act()
                                    }
                                }
                            }

                            // Save — persist, then continue where we were headed.
                            ContinuousRectangle {
                                Layout.fillWidth: unsavedChangesDialog.compact
                                implicitWidth: Math.max(104, saveLabel.implicitWidth + 34)
                                implicitHeight: 42
                                radius: 8
                                color: saveHover.containsMouse ? Qt.darker(theme.accent, 1.12) : theme.accent
                                Behavior on color { ColorAnimation { duration: 110 } }
                                Text {
                                    id: saveLabel
                                    anchors.centerIn: parent
                                    text: qsTr("Save")
                                    color: theme.background
                                    font.pixelSize: 13
                                    font.family: geologicaFont.name
                                    font.weight: Font.Medium
                                }
                                MouseArea {
                                    id: saveHover
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        if (settingsPageRoot.saveAll()) {
                                            var act = settingsPageRoot.pendingLeaveAction
                                            unsavedChangesDialog.close()
                                            if (act) act()
                                        } else {
                                            dialogError.text = qsTr("Server address is invalid. Fix it before saving.")
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
    component AccountConfirmationPage: EntryPage {
        id: confirmation
        required property url warningIcon
        required property string actionText
        required property string warningText
        required property string statusText
        required property bool completed
        property string optionText: ""
        readonly property bool optionChecked: option.checked
        readonly property string confirmCode: {
            let digits = ""
            for (let i = 0; i < 16; ++i)
                digits += Math.floor(Math.random() * 10)
            return digits
        }
        signal confirmed()

        detail: completed ? statusText : warningText
        focusedField: codeField.activeFocus ? codeField : null
        illustration: Item {
            implicitHeight: confirmation.wide ? 144 : 64
            ColorImage {
                x: confirmation.wide ? (parent.width - width) / 2 : 12
                anchors.verticalCenter: parent.verticalCenter
                width: confirmation.wide ? 120 : 48
                height: width
                source: confirmation.warningIcon
                accentColor: theme.redAccent
            }
        }
        fields: [
            CheckBox {
                id: option
                visible: !confirmation.completed && confirmation.optionText.length > 0
                Layout.fillWidth: true
                spacing: 12
                text: confirmation.optionText
                Material.accent: theme.redAccent
                contentItem: Text {
                    leftPadding: option.indicator.width + option.spacing
                    verticalAlignment: Text.AlignVCenter
                    text: option.text
                    color: theme.text
                    font.family: geologicaFont.name
                    font.pixelSize: 15
                    wrapMode: Text.Wrap
                }
            },
            Text {
                id: codePrompt
                visible: !confirmation.completed
                Layout.fillWidth: true
                text: qsTr("Type this code to confirm:")
                color: theme.text
                font.family: geologicaFont.name
                font.pixelSize: 15
                wrapMode: Text.Wrap
            },
            Text {
                visible: !confirmation.completed
                Layout.fillWidth: true
                text: confirmation.confirmCode.replace(/(.{4})(?=.)/g, "$1 ")
                color: theme.redAccent
                font.family: geologicaFont.name
                font.weight: Font.DemiBold
                font.pixelSize: 20
                font.letterSpacing: 1
                wrapMode: Text.Wrap
            },
            SettingsInput {
                id: codeField
                visible: !confirmation.completed
                Layout.fillWidth: true
                accentColor: theme.accent
                baseColor: theme.background
                Accessible.name: codePrompt.text
                maximumLength: 16
                validator: RegularExpressionValidator { regularExpression: /[0-9]{0,16}/ }
                inputMethodHints: Qt.ImhDigitsOnly | Qt.ImhNoPredictiveText
                // Android may keep the final digit in the composing buffer.
                readonly property string enteredCode: (text + preeditText).replace(/[^0-9]/g, "")
                onActiveFocusChanged: if (activeFocus) Qt.callLater(confirmation.revealField, codeField)
            },
            EntryButton {
                id: submit
                visible: !confirmation.completed
                enabled: !confirmation.completed && codeField.enteredCode === confirmation.confirmCode
                text: confirmation.actionText
                background: ContinuousRectangle {
                    radius: 8
                    color: theme.redAccent
                    opacity: submit.down ? 0.8 : 1
                    border.color: theme.text
                    border.width: submit.visualFocus ? 2 : 0
                }
                onClicked: confirmation.confirmed()
            }
        ]
    }

    Component {
        id: hackedPage
        AccountConfirmationPage {
            objectName: "hackedPage"
            heading: qsTr("I've been hacked")
            warningIcon: "resources/hacker.svg"
            warningText: qsTr("This permanently revokes your key. Everyone you have chatted with will stop trusting it, all your sessions will be terminated, and no one will be able to start a new session with this identity.<br><br><b>This cannot be undone.</b> Afterwards you will have to create a new identity and re-verify it in person with every contact.")
            actionText: qsTr("Revoke my key")
            statusText: qsTr("Your key is already revoked. It can no longer be used, and your contacts have been notified. Create a new identity and re-verify it in person with each contact.")
            completed: Settings.getBoolSetting("ownIdentityRevoked", false)
            onConfirmed: {
                completed = true
                Settings.setBoolSetting("ownIdentityRevoked", true)
                connections.revokeIdentity()
            }
        }
    }

    Component {
        id: resetPage
        AccountConfirmationPage {
            objectName: "resetPage"
            heading: qsTr("Reset & delete account")
            warningIcon: "resources/remove.svg"
            warningText: qsTr("This erases everything on this device — all conversations, all contacts, your account and every setting.<br><br><b>This cannot be undone.</b>")
            optionText: qsTr("Clear all conversations at your contacts first")
            actionText: qsTr("Erase everything")
            statusText: qsTr("Erasing everything…")
            completed: false
            onConfirmed: {
                completed = true
                mainWindow.performAccountReset(optionChecked)
            }
        }
    }
    Component {
        id: messageStatusInfoPage
        EntryPage {
            objectName: "messageStatusInfoPage"
            heading: qsTr("Message statuses")

            component StatusRow: RowLayout {
                id: row
                required property url iconSource
                required property string description
                property bool spinning: false
                Layout.fillWidth: true
                Layout.minimumHeight: 40
                spacing: 14

                ColorImage {
                    Layout.preferredWidth: 22
                    Layout.preferredHeight: 22
                    source: row.iconSource
                    accentColor: theme.accent
                    RotationAnimator on rotation {
                        from: 0
                        to: 360
                        duration: 800
                        running: row.spinning && row.visible
                        loops: Animation.Infinite
                    }
                }
                Text {
                    Layout.fillWidth: true
                    text: row.description
                    color: theme.text
                    font.family: geologicaFont.name
                    font.pixelSize: 16
                    wrapMode: Text.Wrap
                }
            }

            fields: [
                StatusRow {
                    iconSource: "resources/sending.svg"
                    description: qsTr("Message sending to server")
                    spinning: true
                },
                StatusRow {
                    iconSource: "resources/internet.svg"
                    description: qsTr("Message sent to server but not yet delivered")
                },
                StatusRow {
                    iconSource: "resources/checked.svg"
                    description: qsTr("Message delivered to recipient")
                },
                StatusRow {
                    iconSource: "resources/double_checked.svg"
                    description: qsTr("Message read by recipient")
                }
            ]
        }
    }
    Component { // e2eInfoPage - page explaining end-to-end encryption and how it works in this messenger
        id: e2eInfoPage
        Page {
            id: encryptionPage
            objectName: "e2eInfoPage"
            readonly property bool desktop: Platform.isDesktop
            readonly property bool twoColumns: desktop || width >= 820
            background: Rectangle { color: theme.background }
            header: Item {
                height: 56
                BackButton {
                    anchors.left: parent.left
                    anchors.leftMargin: 16
                    anchors.verticalCenter: parent.verticalCenter
                    height: 44
                }
            }

            Flickable {
                id: encryptionViewport
                anchors.fill: parent
                contentWidth: width
                contentHeight: Math.max(height, sections.height + (encryptionPage.twoColumns ? 64 : 72))
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                flickableDirection: Flickable.VerticalFlick
                ScrollBar.vertical: ScrollBar {}

                GridLayout {
                    id: sections
                    width: Math.min(encryptionViewport.width - (encryptionPage.twoColumns ? 64 : 72),
                                    encryptionPage.twoColumns ? 960 : 444)
                    anchors.horizontalCenter: parent.horizontalCenter
                    y: (encryptionViewport.contentHeight - height) / 2 - (encryptionPage.twoColumns ? 0 : 8)
                    columns: encryptionPage.twoColumns ? 2 : 1
                    columnSpacing: encryptionPage.width >= 820 ? 48 : 24
                    rowSpacing: encryptionPage.desktop ? 32 : 14
                    readonly property real leftWidth: Math.round((width - columnSpacing) * 0.39)

                    Item {
                        Layout.preferredWidth: encryptionPage.twoColumns ? sections.leftWidth : sections.width
                        Layout.preferredHeight: encryptionPage.twoColumns ? 100 : 68
                        Layout.rowSpan: encryptionPage.twoColumns && !encryptionPage.desktop ? 3 : 1
                        Layout.bottomMargin: encryptionPage.twoColumns ? 0 : 6
                        Row {
                            anchors.centerIn: parent
                            spacing: encryptionPage.twoColumns ? 12 : 8
                            Repeater {
                                model: ["notebook.svg", "arrows.svg", "blowfish.svg", "arrows.svg", "notebook.svg"]
                                ColorImage {
                                    required property string modelData
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: (modelData === "arrows.svg" ? 0.5 : 1)
                                           * Math.min(encryptionPage.twoColumns ? 64 : 44, (parent.parent.width - 48) / 4)
                                    height: width
                                    source: "resources/" + modelData
                                    accentColor: theme.accent
                                }
                            }
                        }
                    }
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 14
                        Text {
                            Layout.fillWidth: true
                            text: qsTr("End-to-end encryption")
                            color: theme.text
                            font.family: geologicaFont.name
                            font.pixelSize: encryptionPage.twoColumns ? 34 : 27
                            font.weight: Font.DemiBold
                            wrapMode: Text.Wrap
                        }
                        Text {
                            Layout.fillWidth: true
                            Layout.bottomMargin: encryptionPage.desktop ? 0 : 8
                            text: qsTr("End-to-end encryption (E2EE) ensures that only you and your conversation partner can read your messages. No third parties, including servers, can access the content of your conversations.")
                            color: theme.text
                            opacity: 0.8
                            font.family: geologicaFont.name
                            font.pixelSize: 16
                            lineHeight: 1.18
                            wrapMode: Text.Wrap
                        }
                    }
                    ColumnLayout {
                        Layout.fillWidth: true
                        Layout.maximumWidth: encryptionPage.desktop ? sections.leftWidth : Infinity
                        Layout.alignment: Qt.AlignLeft | Qt.AlignTop
                        spacing: 14
                        Text {
                            Layout.fillWidth: true
                            text: qsTr("Encryption technologies")
                            color: theme.text
                            font.family: geologicaFont.name
                            font.pixelSize: 18
                            font.weight: Font.DemiBold
                            wrapMode: Text.Wrap
                        }
                        Flow {
                            Layout.fillWidth: true
                            spacing: 6
                            Repeater {
                                model: ["PQDH (Kyber1024 & X25519)", "XChaCha20Poly1305", "SHA256",
                                        "HKDF-SHA256", "HMAC-SHA256", "Ed25519", "Double Ratchet"]
                                ContinuousRectangle {
                                    required property string modelData
                                    implicitWidth: algorithm.implicitWidth + 20
                                    implicitHeight: algorithm.implicitHeight + 10
                                    radius: 8
                                    color: Qt.alpha(theme.accent, encryptionPage.desktop ? 0.07 : 0.10)
                                    Text {
                                        id: algorithm
                                        anchors.centerIn: parent
                                        text: parent.modelData
                                        color: theme.accent
                                        font.family: geologicaFont.name
                                        font.pixelSize: 13
                                        font.weight: Font.Medium
                                    }
                                }
                            }
                        }
                    }
                    Text {
                        Layout.fillWidth: true
                        Layout.alignment: Qt.AlignTop
                        Layout.topMargin: encryptionPage.desktop ? 0 : 8
                        text: qsTr("Imagine that the server is just a relay; it sees absolutely no data except your public data signature key and metadata such as your IP address, interaction activity, and interaction direction. Use Tor or i2p to hide your IP address from the server. Use a password to encrypt all data on your side.\n\nWe cannot guarantee the confidentiality of correspondence if the device on which the client application data is stored is hacked.")
                        color: theme.text
                        opacity: 0.8
                        font.family: geologicaFont.name
                        font.pixelSize: 16
                        lineHeight: 1.18
                        wrapMode: Text.Wrap
                    }
                }
            }
        }
    }
    Component {
        id: warnPage
        EntryPage {
            objectName: "warnPage"
            heading: qsTr("Recovery phrase")
            detail: qsTr("<b>Your mnemonic phrase is your responsibility.</b><br>Do not lose it and do not share it with anyone.")
            fields: EntryButton {
                text: qsTr("I understand")
                onClicked: stack.push(createPage, { mnemonicphrase: CoreCrypto.generate_mnemonicphrase() })
            }
        }
    }
    Component {
        id: createPage
        Page {
            id: recovery
            objectName: "createPage"
            property string mnemonicphrase
            readonly property bool split: width >= 800
            readonly property bool shortWindow: height < 465
            // Spend spare portrait height on separation before enlarging the word rows.
            readonly property real mobileSpacing: Platform.isMobile && !split
                ? Math.max(0, Math.min(1, (height - 580) / 160)) : 0
            readonly property real gutter: mainWindow.onboardingGutter(width)
            background: Rectangle { color: theme.background }
            header: Item {
                height: recovery.shortWindow ? 44 : 56
                BackButton {
                    anchors.left: parent.left
                    anchors.leftMargin: recovery.gutter
                    anchors.verticalCenter: parent.verticalCenter
                    height: 44
                }
            }

            GridLayout {
                id: phraseForm
                anchors.centerIn: parent
                width: Math.min(1080, parent.width - 2 * recovery.gutter)
                height: implicitHeight
                scale: Math.min(1, Math.max(1, parent.height - 16) / Math.max(1, height))
                columns: recovery.split ? 2 : 1
                columnSpacing: recovery.split ? 48 : 0
                rowSpacing: recovery.shortWindow ? 10 : 20 + 24 * recovery.mobileSpacing

                ColumnLayout {
                    Layout.row: 0
                    Layout.column: 0
                    Layout.fillWidth: true
                    Layout.preferredWidth: recovery.split ? 260 : phraseForm.width
                    Layout.alignment: Qt.AlignBottom
                    spacing: 10 + 4 * recovery.mobileSpacing
                    Text {
                        Layout.fillWidth: true
                        text: qsTr("Recovery phrase")
                        font.family: geologicaFont.name
                        font.pixelSize: recovery.split ? 36 : 27
                        font.weight: Font.DemiBold
                        color: theme.text
                        wrapMode: Text.Wrap
                    }
                    Text {
                        Layout.fillWidth: true
                        text: qsTr("Write the words down in this order and keep them somewhere safe.")
                        font.family: geologicaFont.name
                        font.pixelSize: 15
                        lineHeight: 1.18
                        color: theme.text
                        opacity: 0.8
                        wrapMode: Text.Wrap
                    }
                }
                GridLayout {
                    id: words
                    Layout.column: recovery.split ? 1 : 0
                    Layout.row: recovery.split ? 0 : 1
                    Layout.rowSpan: recovery.split ? 3 : 1
                    Layout.fillWidth: true
                    Layout.preferredWidth: recovery.split ? 510 : phraseForm.width
                    // Read down each column like a numbered list on paper.
                    flow: GridLayout.TopToBottom
                    readonly property int columnCount: width >= 510 ? (recovery.split ? 3 : 4)
                                                       : width >= 315 ? 3 : 2
                    rows: Math.max(1, Math.ceil(wordRepeater.count / columnCount))
                    columnSpacing: width < 420 ? 9 : 22
                    rowSpacing: recovery.shortWindow ? 2 : 5 + 6 * recovery.mobileSpacing
                    Repeater {
                        id: wordRepeater
                        model: recovery.mnemonicphrase.trim().split(/\s+/)
                        delegate: Item {
                            required property int index
                            required property string modelData
                            Layout.fillWidth: true
                            Layout.preferredWidth: 1
                            // A small gap after every four words gives the eye a resting place.
                            Layout.topMargin: (index % words.rows > 0 && index % words.rows % 4 === 0) ? 8 + 14 * recovery.mobileSpacing : 0
                            implicitHeight: Math.max(recovery.shortWindow ? 26 : 33, word.implicitHeight)
                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                width: 18
                                horizontalAlignment: Text.AlignRight
                                text: index + 1
                                color: theme.text
                                opacity: 0.58
                                font.family: geologicaFont.name
                                font.pixelSize: 12
                            }
                            Text {
                                id: word
                                anchors.verticalCenter: parent.verticalCenter
                                x: words.width < 420 ? 27 : 33
                                width: parent.width - x
                                text: modelData
                                color: theme.text
                                font.family: geologicaFont.name
                                font.pixelSize: words.width < 420 ? 16 : 18
                                wrapMode: Text.Wrap
                            }
                        }
                    }
                }
                EntryButton {
                    Layout.row: recovery.split ? 1 : 2
                    Layout.column: 0
                    Layout.alignment: Qt.AlignTop
                    Layout.maximumWidth: recovery.split ? 320 : 480
                    text: qsTr("I have saved my mnemonic phrase")
                    onClicked: {
                        if (Account.create(recovery.mnemonicphrase)) {
                            connections.addServers()
                            stack.push(profileSetupPage)
                        } else {
                            createError.visible = true
                        }
                    }
                }
                Text {
                    id: createError
                    Layout.row: recovery.split ? 2 : 3
                    Layout.column: 0
                    Layout.fillWidth: true
                    visible: false
                    text: qsTr("Could not create the account. Please try again.")
                    wrapMode: Text.Wrap
                    color: theme.redAccent
                    font.family: geologicaFont.name
                }
            }
        }
    }

    Component {
        id: profileSetupPage
        EntryPage {
            objectName: "profileSetupPage"
            usePageGutter: Platform.isMobile && !wide
            backAvailable: false
            heading: qsTr("set up your profile")
            detail: qsTr("You can change this anytime in Settings")
            fields: [
                SettingsPanel {
                    ProfileAvatar {
                        initial: setupFirstNameField.inputText.charAt(0).toUpperCase() || "?"
                    }
                    AvatarHint {}
                    GridLayout {
                        Layout.fillWidth: true
                        columns: width >= 390 ? 2 : 1
                        columnSpacing: 12
                        rowSpacing: 10
                        TextSetting {
                            id: setupFirstNameField
                            Layout.preferredWidth: 1
                            Layout.fillWidth: true
                            Layout.topMargin: 0
                            accentColor: theme.accent
                            lowAccentColor: theme.lowAccent
                            lowestAccentColor: theme.lowestAccent
                            backgroundColor: theme.background
                            settingText: qsTr("First Name")
                            settingName: "firstName"
                        }
                        TextSetting {
                            id: setupLastNameField
                            Layout.preferredWidth: 1
                            Layout.topMargin: 0
                            Layout.fillWidth: true
                            accentColor: theme.accent
                            lowAccentColor: theme.lowAccent
                            lowestAccentColor: theme.lowestAccent
                            backgroundColor: theme.background
                            settingText: qsTr("Last Name")
                            settingName: "lastName"
                        }
                    }
                    ManyTextSetting {
                        id: setupAboutMeField
                        Layout.topMargin: 0
                        Layout.fillWidth: true
                        accentColor: theme.accent
                        lowAccentColor: theme.lowAccent
                        lowestAccentColor: theme.lowestAccent
                        backgroundColor: theme.background
                        settingText: qsTr("About Me")
                        settingName: "aboutMe"
                    }
                },
                SettingsPanel {
                    heading: qsTr("Unique name style")
                    NameStyleField {
                        id: setupNameStyleField
                        host: mainWindow
                        Layout.fillWidth: true
                        accentColor: theme.accent
                        lowAccentColor: theme.lowAccent
                        lowestAccentColor: theme.lowestAccent
                        backgroundColor: theme.background
                        previewFirstName: setupFirstNameField.inputText
                        previewLastName: setupLastNameField.inputText
                    }
                },
                EntryButton {
                    text: qsTr("get started")
                    Layout.fillWidth: true
                    font.family: geologicaFont.name
                    onClicked: {
                        Qt.inputMethod.commit()
                        let firstName = setupFirstNameField.inputText.trim()
                        const lastName = setupLastNameField.inputText.trim()
                        if (firstName.length === 0 && lastName.length === 0)
                            firstName = qsTr("Anonymous")
                        Settings.setTextSetting("firstName", firstName)
                        Settings.setTextSetting("lastName", lastName)
                        Settings.setTextSetting("aboutMe", setupAboutMeField.inputText)
                        Settings.setTextSetting("nameStyle", setupNameStyleField.styleCss)
                        connections.translateAccountInfo()
                        stack.replace(null, mainPage)
                    }
                }
            ]
        }
    }
    Component {
        id: welcomePage
        EntryPage {
            objectName: "welcomePage"
            centeredIntro: Platform.isMobile
            backAvailable: false
            heading: qsTr("get started")
            detail: qsTr("reclaim your right to privacy in your correspondence")
            fields: [
                EntryButton {
                    text: qsTr("Create an account")
                    onClicked: stack.push(warnPage)
                },
                EntryButton {
                    text: qsTr("Restore an account")
                    secondary: true
                    onClicked: stack.push(regPage)
                },
                LanguagePicker {
                    singleRow: true
                    fadeWidth: 128
                    surfaceColor: theme.background
                }
            ]
        }
    }

    Component { // addContactPage - page for adding a new contact by entering their public key and the server address where they are registered
        id: addContactPage
        Page {
            id: addContactForm
            objectName: "addContactPage"

            function receiveScannedCode(payload) {
                inputContactCode.text = payload
                addContactStatusText.visible = true
                const parsed = Account.parseContactString(payload)
                const ownCode = parsed.valid && parsed.pubKey.toLowerCase() === Account.getPublicKey().toLowerCase()
                addContactStatusText.color = ownCode ? theme.redAccent : theme.accent
                addContactStatusText.text = ownCode ? qsTr("that's your own QR code — you can't add yourself")
                                                    : qsTr("QR scanned, press start session")
            }

            property string pendingAddContactServer: ""
            property string pendingAddContactPubKey: ""
            property string pendingAddContactInvite: ""
            property bool addContactInProgress: false
            property string waitingForServer: ""
            property string waitingForPeer: ""
            property int attemptNumber: 0

            Timer {
                id: addContactTimeout
                interval: 30000
                onTriggered: addContactForm.finishAddContactWithError(
                    addContactForm.waitingForPeer === "" ? qsTr("Connection timed out")
                    : qsTr("No reply yet. The contact will appear when they respond."))
            }

            // Fills the advanced fields from a pasted/scanned contact code.
            // Returns true when the code is a valid Patronus contact string.
            function applyContactCode(text) {
                const parsed = Account.parseContactString(text)
                if (!parsed.valid) {
                    return false
                }
                advPubKeyField.text = parsed.pubKey
                advServerField.text = parsed.server
                advInviteField.text = parsed.invite
                return true
            }

            function finishAddContactWithError(message) {
                addContactTimeout.stop()
                ++attemptNumber
                waitingForServer = ""
                waitingForPeer = ""
                addContactInProgress = false
                pendingAddContactServer = ""
                pendingAddContactPubKey = ""
                pendingAddContactInvite = ""
                addContactStatusText.visible = true
                addContactStatusText.text = message
                addContactStatusText.color = theme.redAccent
                addContactLoadingImage.visible = false
            }

            function requestPendingContactPreKey() {
                if (!addContactInProgress || pendingAddContactServer === "" || pendingAddContactPubKey === "") {
                    return
                }

                if (!connections.isConnected(pendingAddContactServer) || !connections.isAuthenticated(pendingAddContactServer)) {
                    return
                }

                const serverId = pendingAddContactServer
                const contactPubKey = pendingAddContactPubKey
                const inviteHex = pendingAddContactInvite

                pendingAddContactServer = ""
                pendingAddContactPubKey = ""
                pendingAddContactInvite = ""

                addContactStatusText.text = qsTr("establishing end2end session...")

                const attempt = attemptNumber
                connections.requestPreKey(serverId, contactPubKey, function(id, dh_pub, pq_pub, ed_pub, signature) {
                    if (attempt !== attemptNumber || !addContactInProgress) return
                    if (id === 503) {
                        finishAddContactWithError(qsTr("Contact is synchronizing. Try again shortly."))
                        return
                    }
                    if (id === false) {
                        finishAddContactWithError(qsTr("failed to request prekey from server"))
                        return
                    }
                    if (id === 404) {
                        finishAddContactWithError(qsTr("contact not found on server"))
                        return
                    }
                    if (id === 410) {
                        finishAddContactWithError(qsTr("this key has been revoked as compromised — do not trust it"))
                        return
                    }
                    if (id === 429) {
                        finishAddContactWithError(qsTr("server is rate-limiting prekey requests, try again shortly"))
                        return
                    }

                    if (typeof id !== "string" ||
                            !connections.startSessionWithPreKey(serverId, id, dh_pub, pq_pub, ed_pub, signature, contactPubKey, inviteHex)) {
                        finishAddContactWithError(qsTr("failed to start session, try again"))
                        return
                    }
                    waitingForServer = serverId
                    waitingForPeer = contactPubKey
                    addContactStatusText.text = qsTr("Waiting for a reply…")
                    addContactTimeout.restart()
                })
            }

            Connections {
                target: connections

                function onSessionEstablished(serverId, peer) {
                    if (waitingForServer !== serverId || waitingForPeer !== peer) return
                    addContactTimeout.stop()
                    waitingForServer = ""
                    waitingForPeer = ""
                    addContactLoadingImage.visible = false
                    addContactInProgress = false
                    addContactStatusText.text = qsTr("session started successfully")
                    if (stack.currentItem === addContactForm) stack.pop()
                }

                function onAuthChanged(serverId, success) {
                    if (!addContactInProgress || serverId !== pendingAddContactServer || success !== true) {
                        return
                    }

                    requestPendingContactPreKey()
                }
            }

            function startSession() {
                // Flush any text still sitting in the IME composing region,
                // then re-parse the pasted code (authoritative when present)
                // and validate the resulting pieces exactly like the settings
                // page does before we try to connect or store the contact.
                Qt.inputMethod.commit()
                if (inputContactCode.text.trim().length > 0
                        && !applyContactCode(inputContactCode.text)
                        && advPubKeyField.text.trim().length === 0) {
                    addContactStatusText.visible = true
                    addContactStatusText.text = qsTr("Invalid contact code")
                    addContactStatusText.color = theme.redAccent
                    return
                }
                const contactPubKey = advPubKeyField.text.trim().toLowerCase()
                const inviteHex = advInviteField.text.trim().toLowerCase()
                const cleanServer = mainWindow.sanitizeServerAddress(advServerField.text)
                if (!/^[0-9a-f]{64}$/.test(contactPubKey)) {
                    addContactStatusText.visible = true
                    addContactStatusText.text = qsTr("Invalid contact code: bad public key")
                    addContactStatusText.color = theme.redAccent
                    return
                }
                // Adding ourselves would create a self-contact that can
                // never establish a session (there is no second party to
                // answer the session_request). Reject scanning/pasting our
                // own contact code up front.
                if (contactPubKey === Account.getPublicKey().toLowerCase()) {
                    addContactStatusText.visible = true
                    addContactStatusText.text = qsTr("you can't add yourself as a contact")
                    addContactStatusText.color = theme.redAccent
                    return
                }
                if (!/^[0-9a-f]{32}$/.test(inviteHex)) {
                    addContactStatusText.visible = true
                    addContactStatusText.text = qsTr("Invalid contact code: bad invite code")
                    addContactStatusText.color = theme.redAccent
                    return
                }
                if (!mainWindow.isValidServerAddress(cleanServer)) {
                    addContactStatusText.visible = true
                    addContactStatusText.text = qsTr("Invalid server address")
                    addContactStatusText.color = theme.redAccent
                    return
                }
                if (contactsModel.hasContact(cleanServer, contactPubKey)) {
                    addContactStatusText.visible = true
                    addContactStatusText.text = qsTr("contact already exists")
                    addContactStatusText.color = theme.redAccent
                    return
                }
                ++attemptNumber
                addContactTimeout.restart()
                addContactInProgress = true
                pendingAddContactServer = cleanServer
                pendingAddContactPubKey = contactPubKey
                pendingAddContactInvite = inviteHex
                addContactLoadingImage.visible = true
                addContactStatusText.visible = true
                addContactStatusText.color = theme.accent
                addContactStatusText.text = qsTr("connecting to server...")
                connections.addServer(cleanServer)

                if (connections.isConnected(cleanServer) && connections.isAuthenticated(cleanServer)) {
                    requestPendingContactPreKey()
                }
            }

            readonly property bool wide: !Platform.isMobile && width >= 760
            background: Rectangle { color: theme.background }
            BackButton {
                id: contactBack
                x: 20
                y: 20
            }

            component ContactField: TextField {
                id: field
                ContextMenu.menu: null
                FieldSelection {}
                Layout.fillWidth: true
                Layout.preferredHeight: 46
                leftPadding: surface.textInset
                rightPadding: surface.textInset
                font.pixelSize: 14
                font.family: "Roboto"
                color: theme.accent
                selectionColor: theme.accent
                selectedTextColor: theme.background
                inputMethodHints: Qt.ImhNoPredictiveText | Qt.ImhNoAutoUppercase | Qt.ImhSensitiveData | Qt.ImhHiddenText
                background: GlassFieldSurface {
                    id: surface
                    baseColor: theme.background
                    edgeColor: Qt.alpha(theme.accent, 0.10)
                    inputFocused: field.activeFocus
                }
                onActiveFocusChanged: if (activeFocus) contactViewport.reveal(field)
            }

            component ContactLabel: Text {
                Layout.fillWidth: true
                wrapMode: Text.Wrap
                color: theme.accent
                font.family: geologicaFont.name
                font.pixelSize: 13
                font.weight: Font.Medium
            }

            Flickable {
                id: contactViewport
                anchors.fill: parent
                anchors.topMargin: contactBack.y + contactBack.height + 8
                anchors.bottomMargin: Platform.isMobile ? bottomNavBar.occupiedHeight + 4 + mainWindow.safeBottomInset : 16
                clip: true
                contentWidth: width
                contentHeight: Math.max(height, contactLayout.implicitHeight + 40)
                boundsBehavior: Flickable.StopAtBounds
                flickableDirection: Flickable.VerticalFlick
                ScrollBar.vertical: ScrollBar {}
                function reveal(field) {
                    const y = field.mapToItem(contentItem, 0, 0).y
                    if (y < contentY + 8)
                        contentY = Math.max(0, y - 8)
                    else if (y + field.height + 8 > contentY + height)
                        contentY = Math.min(contentHeight - height, y + field.height + 8 - height)
                }
                onHeightChanged: {
                    const field = mainWindow.activeFocusItem
                    if (field && field instanceof TextField && contactViewport.visible && addContactForm.StackView.status === StackView.Active)
                        Qt.callLater(function() { if (field && field.activeFocus) contactViewport.reveal(field) })
                }

                GridLayout {
                    id: contactLayout
                    anchors.centerIn: parent
                    width: Math.min(addContactForm.wide ? 880 : 420, Math.max(0, contactViewport.width - (addContactForm.wide ? 80 : 48)))
                    columns: addContactForm.wide ? 2 : 1
                    columnSpacing: 64
                    rowSpacing: 32

                    ColumnLayout {
                        Layout.fillWidth: true
                        Layout.preferredWidth: 350
                        Layout.minimumWidth: 0
                        Layout.alignment: Qt.AlignTop
                        spacing: 10
                        Text {
                            Layout.fillWidth: true
                            text: qsTr("Add contact")
                            wrapMode: Text.Wrap
                            color: theme.accent
                            font.family: geologicaFont.name
                            font.pixelSize: addContactForm.wide ? 34 : 27
                            font.weight: Font.DemiBold
                        }
                        Text {
                            Layout.fillWidth: true
                            text: qsTr("Scan your contact's QR code, or paste their contact code to add them.")
                            wrapMode: Text.Wrap
                            color: theme.halfAccent
                            font.family: geologicaFont.name
                            font.pixelSize: 15
                        }
                        Flow {
                            Layout.fillWidth: true
                            Layout.topMargin: 8
                            spacing: 8
                            IconActionButton {
                                text: qsTr("Scan QR")
                                icon.source: "resources/qr.svg"
                                onClicked: stack.push(scanQrPage, { contactForm: addContactForm })
                            }
                            IconActionButton {
                                text: qsTr("My QR")
                                secondary: true
                                icon.source: "resources/qr.svg"
                                onClicked: stack.push(qrCodePage)
                            }
                        }
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                        Layout.preferredWidth: 420
                        spacing: 8
                        ContactLabel { text: qsTr("Contact code") }
                        ContactField {
                            id: inputContactCode
                            onTextChanged: if (text.trim().length > 0) addContactForm.applyContactCode(text)
                        }
                        SettingsEntryButton {
                            text: advancedColumn.visible ? qsTr("hide details") : qsTr("show details")
                            secondary: true
                            leftPadding: 0
                            rightPadding: 0
                            Layout.minimumWidth: 0
                            Layout.alignment: Qt.AlignLeft
                            onClicked: advancedColumn.visible = !advancedColumn.visible
                        }
                        ColumnLayout {
                            id: advancedColumn
                            Layout.fillWidth: true
                            visible: false
                            spacing: 8
                            ContactLabel { text: qsTr("Public key:") }
                            ContactField { id: advPubKeyField }
                            ContactLabel { text: qsTr("Invite code:") }
                            ContactField { id: advInviteField }
                            ContactLabel { text: qsTr("Server address:") }
                            ContactField {
                                id: advServerField
                                text: mainWindow.sanitizeServerAddress(Settings.getTextSetting("serverAddress", "")) || "localhost:443"
                            }
                        }
                        RowLayout {
                            Layout.topMargin: 6
                            spacing: 12
                            SettingsEntryButton {
                                text: qsTr("start session")
                                enabled: !addContactForm.addContactInProgress
                                onClicked: addContactForm.startSession()
                            }
                            ColorImage {
                                id: addContactLoadingImage
                                source: "resources/loading.svg"
                                Layout.preferredWidth: 22
                                Layout.preferredHeight: 22
                                accentColor: theme.accent
                                visible: false
                                RotationAnimator on rotation {
                                    from: 0
                                    to: 360
                                    duration: 800
                                    running: addContactLoadingImage.visible
                                    loops: Animation.Infinite
                                }
                            }
                        }
                        Text {
                            id: addContactStatusText
                            Layout.fillWidth: true
                            visible: false
                            wrapMode: Text.Wrap
                            color: theme.accent
                            font.family: geologicaFont.name
                            font.pixelSize: 13
                        }
                    }
                }
            }
        }
    }
    Component { // qrCodePage - shows the user's own contact QR (public key + home server) for other people to scan
        id: qrCodePage
        Page {
            id: qrRoot
            objectName: "qrCodePage"

            readonly property string homeServer: mainWindow.sanitizeServerAddress(Settings.getTextSetting("serverAddress", ""))
            property bool homeServerConnected: false

            function refreshStatus() {
                homeServerConnected = homeServer.length > 0
                    && connections.isConnected(homeServer)
                    && connections.isAuthenticated(homeServer)
            }

            readonly property bool wide: !Platform.isMobile && width >= 720

            Component.onCompleted: refreshStatus()

            Connections {
                target: connections
                function onConnectionStatusChanged(serverId, status) {
                    if (serverId === qrRoot.homeServer)
                        qrRoot.refreshStatus()
                }
                function onAuthChanged(serverId, success) {
                    if (serverId === qrRoot.homeServer)
                        qrRoot.refreshStatus()
                }
            }

            Rectangle {
                anchors.fill: parent
                color: theme.background

                BackButton {
                    id: backButton
                    anchors.top: parent.top
                    anchors.left: parent.left
                    anchors.topMargin: 20
                    anchors.leftMargin: 20
                }

                // No connection to the home server -> treat as "no home server".
                ColumnLayout {
                    visible: !qrRoot.homeServerConnected
                    anchors.centerIn: parent
                    width: parent.width * 0.8
                    spacing: 14
                    ColorImage {
                        Layout.alignment: Qt.AlignHCenter
                        source: "resources/qr.svg"
                        width: 48
                        height: 48
                        accentColor: theme.halfAccent
                        opacity: 0.5
                    }
                    Text {
                        Layout.fillWidth: true
                        horizontalAlignment: Text.AlignHCenter
                        text: qsTr("QR generation is unavailable without an established home server.")
                        color: theme.halfAccent
                        font.pixelSize: 15
                        font.family: geologicaFont.name
                        font.weight: Font.Light
                        wrapMode: Text.WordWrap
                    }
                }

                Flickable {
                    id: qrViewport
                    visible: qrRoot.homeServerConnected
                    anchors.fill: parent
                    anchors.topMargin: backButton.y + backButton.height + 8
                    // The StackView already reserves the system navigation inset.
                    anchors.bottomMargin: Platform.isMobile ? bottomNavBar.height + bottomNavBar.anchors.bottomMargin + 4 : 16
                    contentWidth: width
                    contentHeight: Math.max(height, qrLayout.implicitHeight + 24)
                    interactive: contentHeight > height
                    clip: true
                    boundsBehavior: Flickable.StopAtBounds
                    flickableDirection: Flickable.VerticalFlick
                    ScrollBar.vertical: ScrollBar {}

                    GridLayout {
                        id: qrLayout
                        anchors.centerIn: parent
                        width: Math.min(qrRoot.wide ? 944 : 420, Math.max(0, qrViewport.width - (qrRoot.wide ? 80 : 48)))
                        columns: qrRoot.wide ? 2 : 1
                        columnSpacing: 40
                        rowSpacing: qrRoot.wide ? 0 : 12

                        ContactInviteQr {
                            id: qrCodeCard
                            Layout.alignment: Qt.AlignCenter
                            Layout.preferredWidth: qrRoot.wide ? Math.min(448, (qrLayout.width - qrLayout.columnSpacing) / 2)
                                                               : Math.min(296, qrLayout.width, Platform.isMobile
                                                                   ? Math.max(180, qrViewport.height - qrDetails.implicitHeight - qrLayout.rowSpacing - 24)
                                                                   : 296)
                            Layout.preferredHeight: Layout.preferredWidth
                            active: qrRoot.homeServerConnected
                        }

                        ColumnLayout {
                            id: qrDetails
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            spacing: 8

                            Text {
                                Layout.fillWidth: true
                                text: qsTr("My QR")
                                color: theme.accent
                                font.family: geologicaFont.name
                                font.pixelSize: qrRoot.wide ? 34 : 27
                                font.weight: Font.DemiBold
                                wrapMode: Text.Wrap
                            }
                            Text {
                                Layout.fillWidth: true
                                Layout.maximumWidth: Platform.isMobile ? 194 : Infinity
                                text: qsTr("Let your contact scan this code to add you.")
                                color: theme.halfAccent
                                font.family: geologicaFont.name
                                font.pixelSize: 15
                                wrapMode: Text.Wrap
                            }
                            ContactCodeField {
                                Layout.fillWidth: true
                                payload: qrCodeCard.text
                            }
                            Flow {
                                Layout.fillWidth: !Platform.isMobile
                                Layout.alignment: Platform.isMobile ? Qt.AlignHCenter : Qt.AlignLeft
                                Layout.preferredWidth: shareButton.implicitWidth + spacing + rotateButton.implicitWidth
                                Layout.maximumWidth: parent.width
                                Layout.topMargin: 8
                                spacing: 8
                                IconActionButton {
                                    id: shareButton
                                    text: qsTr("Share QR")
                                    icon.source: "resources/share.svg"
                                    onClicked: qrRoot.shareQr()
                                }
                                SettingsEntryButton {
                                    id: rotateButton
                                    text: qsTr("Rotate invite")
                                    height: 44
                                    secondary: true
                                    onClicked: {
                                        Account.rotateInviteSecret()
                                        shareStatus.show(qsTr("Invite rotated — previously shared codes no longer work"))
                                    }
                                }
                            }
                            Text {
                                id: shareStatus
                                visible: !Platform.isMobile || text.length > 0
                                Layout.fillWidth: true
                                Layout.minimumHeight: statusMetrics.lineSpacing * 2
                                wrapMode: Text.WordWrap
                                color: theme.halfAccent
                                font.pixelSize: 12
                                font.family: geologicaFont.name
                                FontMetrics { id: statusMetrics; font: shareStatus.font }
                                function show(message) {
                                    text = message
                                    shareStatusTimer.restart()
                                }
                                Timer {
                                    id: shareStatusTimer
                                    interval: 2500
                                    onTriggered: shareStatus.text = ""
                                }
                            }
                        }
                    }
                }
            }

            // Renders the QR card to a PNG and hands it to the platform share
            // sheet (Android) or, on desktop, copies it to the clipboard.
            function shareQr() {
                qrCodeCard.grabToImage(function(result) {
                    const path = AndroidSystemUi.shareableFilePath("patronus_qr.png")
                    if (!path || !result.saveToFile(path)) {
                        shareStatus.show(qsTr("Failed to prepare QR image"))
                        return
                    }
                    if (Platform.isAndroid && AndroidSystemUi.available
                            && AndroidSystemUi.shareImage(path, qrCodeCard.text)) {
                        return
                    }
                    if (ClipboardHelper.setImageFromFile(path)) {
                        shareStatus.show(qsTr("QR image copied to clipboard"))
                    } else {
                        shareStatus.show(qsTr("Failed to share QR"))
                    }
                })
            }
        }
    }
    Component { // scanQrPage - scans a contact's QR (public key + server) with the camera and fills the add-contact form
        id: scanQrPage
        Page {
            id: scanRoot
            objectName: "scanQrPage"

            property Item contactForm: null

            property string statusMessage: qsTr("Point the camera at a QR code")
            readonly property bool hasCamera: mediaDevices.videoInputs.length > 0

            function pickCamera() {
                const inputs = mediaDevices.videoInputs
                if (inputs.length === 0)
                    return null
                for (let i = 0; i < inputs.length; i++) {
                    if (inputs[i].position === CameraDevice.BackFace)
                        return inputs[i]
                }
                return inputs[0]
            }

            function startCamera() {
                if (!hasCamera) {
                    statusMessage = qsTr("No camera available")
                    return
                }
                const dev = pickCamera()
                if (dev)
                    camera.cameraDevice = dev
                camera.active = true
                qrScanner.active = true
            }

            function stopCamera() {
                qrScanner.active = false
                camera.active = false
            }

            function handleScanned(payload) {
                const parsed = Account.parseContactString(payload)
                if (!parsed.valid
                        || !mainWindow.isValidServerAddress(mainWindow.sanitizeServerAddress(parsed.server))) {
                    statusMessage = qsTr("This QR code is not a Patronus contact")
                    qrScanner.active = true
                    return
                }
                stopCamera()
                if (contactForm) {
                    contactForm.receiveScannedCode(payload)
                    stack.pop()
                } else {
                    const form = stack.replace(addContactPage)
                    if (form)
                        form.receiveScannedCode(payload)
                }
            }

            Component.onCompleted: qrScanner.requestCameraPermission()
            Component.onDestruction: stopCamera()

            MediaDevices { id: mediaDevices }

            CaptureSession {
                id: captureSession
                camera: Camera {
                    id: camera
                    active: false
                }
                videoOutput: videoOutput
            }

            QrScanner {
                id: qrScanner
                videoSink: videoOutput.videoSink
                onCodeScanned: (text) => scanRoot.handleScanned(text)
                onCameraPermissionGranted: scanRoot.startCamera()
                onCameraPermissionDenied:
                    scanRoot.statusMessage = qsTr("Camera permission is required to scan QR codes")
            }

            Rectangle {
                anchors.fill: parent
                color: theme.background

                VideoOutput {
                    id: videoOutput
                    anchors.centerIn: parent
                    width: Platform.isMobile ? parent.width : Math.min(parent.width * 0.8, parent.height * 0.7)
                    height: Platform.isMobile ? parent.height : width
                    fillMode: VideoOutput.PreserveAspectCrop
                    visible: camera.active
                }

                // Themed viewfinder frame over the preview.
                ContinuousRectangle {
                    anchors.centerIn: videoOutput
                    width: Math.min(videoOutput.width, videoOutput.height) * 0.7
                    height: width
                    color: "transparent"
                    border.color: theme.accent
                    border.width: 3
                    radius: 12
                    visible: camera.active
                }

                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    anchors.bottom: parent.bottom
                    anchors.bottomMargin: Platform.isMobile ? 70 : 45
                    width: parent.width * 0.85
                    horizontalAlignment: Text.AlignHCenter
                    text: scanRoot.statusMessage
                    color: theme.accent
                    font.pixelSize: 14
                    font.family: geologicaFont.name
                    font.weight: Font.Light
                    wrapMode: Text.WordWrap
                    style: Text.Outline
                    styleColor: theme.background
                }

                BackButton {
                    id: backButton
                    anchors.top: parent.top
                    anchors.left: parent.left
                    anchors.topMargin: 20
                    anchors.leftMargin: 20
                }
            }
        }
    }
    Component {
        id: regPage
        EntryPage {
            id: restore
            objectName: "regPage"
            heading: qsTr("Restore an account")
            detail: qsTr("Enter your recovery words in their original order.")
            readonly property string phrase: {
                if (wordFields.count !== 24)
                    return ""
                const parts = []
                for (let i = 0; i < wordFields.count; ++i) {
                    const field = wordFields.itemAt(i)
                    if (!field || /\s/.test(field.text))
                        return ""
                    if (field.text.length) {
                        if (parts.length !== i)
                            return ""
                        parts.push(field.text)
                    }
                }
                // The generator emits 24 words. Keep the validator's shorter
                // formats available for recovery without a length selector.
                return [12, 18, 24].includes(parts.length) ? parts.join(" ") : ""
            }

            function advance(index) {
                if (index < wordFields.count)
                    wordFields.itemAt(index).forceActiveFocus()
                else
                    confirmRestore.forceActiveFocus()
            }

            function editWord(field) {
                restoreError.visible = false
                const input = field.text
                if (!/\s/.test(input))
                    return
                const parts = input.trim().split(/\s+/)
                if (field.index + parts.length > wordFields.count) {
                    restoreError.visible = true
                    return
                }
                const end = field.index + parts.length
                for (let i = 0; i < parts.length; ++i)
                    wordFields.itemAt(field.index + i).text = parts[i]
                if (parts[0].length)
                    advance(end)
            }

            fields: [
                GridLayout {
                    Layout.fillWidth: true
                    columns: width >= 390 ? 3 : 2
                    columnSpacing: 8
                    rowSpacing: 8
                    Repeater {
                        id: wordFields
                        model: 24
                        delegate: TextField {
                            id: wordField
                            ContextMenu.menu: null
                            FieldSelection {}
                            selectionColor: theme.accent
                            selectedTextColor: theme.background
                            required property int index
                            Layout.fillWidth: true
                            Layout.preferredWidth: 1
                            Layout.preferredHeight: 44
                            leftPadding: 32
                            rightPadding: 6
                            font.family: geologicaFont.name
                            font.pixelSize: 15
                            color: theme.text
                            Accessible.name: restore.heading + ", " + (index + 1)
                            inputMethodHints: Qt.ImhNoPredictiveText | Qt.ImhNoAutoUppercase | Qt.ImhSensitiveData | Qt.ImhHiddenText
                            background: ContinuousRectangle {
                                radius: 9
                                color: theme.background
                                border.color: wordField.activeFocus ? theme.accent : theme.lowAccent
                                Text {
                                    anchors.left: parent.left
                                    anchors.leftMargin: 8
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: wordField.index + 1
                                    font.family: geologicaFont.name
                                    font.pixelSize: 12
                                    color: theme.text
                                    opacity: 0.65
                                }
                            }
                            onTextEdited: restore.editWord(wordField)
                            onAccepted: restore.advance(index + 1)
                            onActiveFocusChanged: {
                                if (activeFocus) {
                                    restore.focusedField = wordField
                                    restore.revealField(wordField)
                                    if (Platform.isAndroid && AndroidSystemUi.available) {
                                        mainWindow.lastKeyboardTarget = wordField
                                        InputMethod.show()
                                    }
                                }
                            }
                        }
                    }
                },
                Text {
                    id: restoreError
                    Layout.fillWidth: true
                    visible: false
                    text: qsTr("Invalid mnemonic phrase, try again")
                    color: theme.redAccent
                    font.family: geologicaFont.name
                    wrapMode: Text.Wrap
                },
                EntryButton {
                    id: confirmRestore
                    text: qsTr("Continue")
                    enabled: restore.phrase.length > 0
                    onClicked: {
                        Qt.inputMethod.commit()
                        if (Account.create(restore.phrase)) {
                            connections.addServers()
                            for (let i = 0; i < wordFields.count; ++i)
                                wordFields.itemAt(i).clear()
                            stack.replace(null, mainPage)
                        } else {
                            restoreError.visible = true
                        }
                    }
                }
            ]
        }
    }
}
