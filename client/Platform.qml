pragma Singleton

import QtQuick

QtObject {
    readonly property string os: Qt.platform.os
    readonly property bool mobilePreview: mobilePreviewEnabled
    readonly property bool isAndroid: os === "android"
    readonly property bool isDesktop: !mobilePreview && (os === "linux" || os === "windows" || os === "osx")
    readonly property bool isMobile: isAndroid || mobilePreview

    readonly property bool useFullScreenWindow: false
    readonly property bool useMaximizedWindow: isAndroid
    readonly property bool showWindowControls: isDesktop
    readonly property bool useCustomWindowFrame: isDesktop
    readonly property bool showResizeHandles: isDesktop
}