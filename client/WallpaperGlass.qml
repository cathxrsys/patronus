import QtQuick

ShaderEffect {
    id: glass
    required property var preferences
    required property Item backdropItem
    required property real cornerRadius
    required property color backdrop
    readonly property real refraction: preferences.refraction
    readonly property real highlightStrength: preferences.highlightBrightness / 100
    readonly property real tint: preferences.tint / 100
    readonly property real sampleMargin: Math.ceil(refraction + preferences.blur * 3 + 2)
    readonly property point sampleOrigin: parent.mapToItem(backdropItem, x, y)
    // Keep fine text in the captured patch even at the largest blur setting.
    readonly property real samplingScale: Math.min(2, Screen.devicePixelRatio)
    readonly property size patchPixels: Qt.size(Math.max(1, Math.ceil((width + 2 * sampleMargin) * samplingScale)),
                                                Math.max(1, Math.ceil((height + 2 * sampleMargin) * samplingScale)))
    readonly property real sigma: preferences.blur * samplingScale
    readonly property real texelHeight: 1 / patchPixels.height
    property vector2d panelSize: Qt.vector2d(width, height)
    readonly property vector2d sourceOrigin: Qt.vector2d(sampleMargin, sampleMargin)
    readonly property vector2d sourceSize: Qt.vector2d(width + 2 * sampleMargin, height + 2 * sampleMargin)
    property var source: sigma > 0 ? horizontalTexture : scenePatch
    fragmentShader: "qrc:/shaders/wallpaperGlass.frag.qsb"

    ShaderEffectSource {
        id: scenePatch
        sourceItem: glass.visible ? glass.backdropItem : null
        sourceRect: Qt.rect(glass.sampleOrigin.x - glass.sampleMargin, glass.sampleOrigin.y - glass.sampleMargin,
                            glass.width + 2 * glass.sampleMargin, glass.height + 2 * glass.sampleMargin)
        textureSize: glass.sigma > 0 ? glass.patchPixels : Qt.size(0, 0)
        visible: false
        smooth: true
    }
    ShaderEffect {
        id: horizontalPass
        width: scenePatch.sourceRect.width
        height: scenePatch.sourceRect.height
        visible: false
        property var source: scenePatch
        property real sigma: glass.sigma
        property real texelWidth: 1 / glass.patchPixels.width
        fragmentShader: "qrc:/shaders/glassBlurHorizontal.frag.qsb"
    }
    ShaderEffectSource {
        id: horizontalTexture
        sourceItem: glass.visible && glass.sigma > 0 ? horizontalPass : null
        textureSize: glass.patchPixels
        visible: false
        smooth: true
    }
}
