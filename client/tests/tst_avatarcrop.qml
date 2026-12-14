import QtQuick
import QtTest
import ".."

Item {
    id: scene
    width: 640
    height: 600
    readonly property var theme: ({ background: "#111", text: "#fff", accent: "#fc0",
                                    lowestAccent: "#222", redAccent: "red" })
    readonly property var preferences: ({ active: false, glassBubbles: false, refraction: 0,
                                         tint: 0, blur: 0, highlightBrightness: 0 })
    readonly property color messageBubbleFill: "#222"
    readonly property color messageBubbleRim: "#333"
    readonly property int safeBottomInset: 12

    property var crop
    function saveAvatarCrop(x, y, zoom, turns) {
        crop = { x, y, zoom, turns }
        return true
    }
    function discardAvatarSelection() {}

    AvatarCropDialog {
        id: dialog
        host: scene
        account: scene
        glass: scene.preferences
        mobile: false
    }

    TestCase {
        name: "AvatarCrop"
        when: windowShown
        function openPhoto(mobile) {
            scene.crop = null
            dialog.mobile = mobile
            dialog.edit(Qt.resolvedUrl("../../avatars-test/1.jpg"))
            const photo = findChild(dialog.contentItem, "cropPhoto")
            tryCompare(photo, "status", Image.Ready)
            verify(waitForPolish(scene.Window.window))
            return photo
        }
        function cleanup() {
            dialog.close()
        }
        function test_mobilePan() {
            const photo = openPhoto(true)
            const stage = photo.parent
            dialog.setZoom(2)
            const cx = stage.cropX
            const cy = stage.cropY
            mouseDrag(stage, cx, cy, 50, 20)
            compare(stage.cropX, cx)
            compare(stage.cropY, cy)
            verify(dialog.centerX < 0.5)
            verify(dialog.centerY < 0.5)
            const pos = photo.mapFromItem(stage, cx, cy)
            const width = photo.width
            const height = photo.height
            dialog.save()
            fuzzyCompare(scene.crop.x, pos.x / width, 0.001)
            fuzzyCompare(scene.crop.y, pos.y / height, 0.001)
            compare(scene.crop.zoom, 2)
        }
        function test_desktopFrame() {
            const photo = openPhoto(false)
            const stage = photo.parent
            const width = photo.width
            const initial = stage.diameter
            mouseDrag(stage, stage.cropX, stage.cropY, 20, 15)
            verify(dialog.centerX > 0.5)
            verify(dialog.centerY > 0.5)
            mouseDrag(stage, stage.cropX + initial / 2, stage.cropY + initial / 2, -40, -40)
            verify(stage.diameter < initial)
            compare(photo.width, width)
            const diameter = stage.diameter
            const pos = photo.mapFromItem(stage, stage.cropX, stage.cropY)
            dialog.save()
            fuzzyCompare(scene.crop.zoom, width / diameter, 0.001)
            fuzzyCompare(scene.crop.x, pos.x / width, 0.001)
            fuzzyCompare(scene.crop.y, pos.y / width, 0.001)
        }
        function test_clamp() {
            openPhoto(true)
            dialog.setZoom(8)
            dialog.moveCenter(-1, 2)
            compare(dialog.centerX, 0.125)
            compare(dialog.centerY, 0.875)
            dialog.setZoom(0.5)
            compare(dialog.centerX, 0.5)
            compare(dialog.centerY, 0.5)
        }
    }
}
