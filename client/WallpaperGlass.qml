import QtQuick

ShaderEffect {
    id: glass
    required property var preferences
    required property Item backdropItem
    required property real cornerRadius
    required property color backdrop
    readonly property real refraction: preferences.refraction
    readonly property real dispersionStrength: (preferences.dispersionStrength ?? 0) / 100
    readonly property real dispersionDistance: preferences.dispersionDistance ?? 0
    readonly property real highlightStrength: preferences.highlightBrightness / 100
    property real tint: preferences.tint / 100
    property real blurRadius: preferences.blur
    readonly property real sampleMargin: Math.ceil(refraction + blurRadius * 3 + 2)
    property point sampleOrigin: parent.mapToItem(backdropItem, x, y)
    // Keep fine text in the captured patch even at the largest blur setting.
    readonly property real samplingScale: Math.min(2, Screen.devicePixelRatio)
    readonly property size patchPixels: Qt.size(Math.max(1, Math.ceil((width + 2 * sampleMargin) * samplingScale)),
                                                Math.max(1, Math.ceil((height + 2 * sampleMargin) * samplingScale)))
    readonly property real sigma: blurRadius * samplingScale
    property vector2d panelSize: Qt.vector2d(width, height)
    readonly property vector2d sourceOrigin: sigma > 0 ? Qt.vector2d(0, 0) : Qt.vector2d(sampleMargin, sampleMargin)
    readonly property vector2d sourceSize: sigma > 0 ? panelSize : Qt.vector2d(scenePatch.sourceRect.width, scenePatch.sourceRect.height)
    readonly property Item source: sigma > 0 ? blurredTexture : scenePatch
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
    GlassBlur {
        id: blurredTexture
        anchors.fill: parent
        active: glass.visible && glass.sigma > 0
        input: scenePatch
        sigma: glass.sigma
        margin: glass.sampleMargin
        patchPixels: glass.patchPixels
    }
}
