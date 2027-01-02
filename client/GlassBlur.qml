pragma ComponentBehavior: Bound
import QtQuick

// Finish both blur axes before refraction so all channels sample the same image.
ShaderEffectSource {
    id: blur
    required property Item input
    required property bool active
    required property real sigma
    property real margin: 0
    property size patchPixels: textureSize

    visible: false
    smooth: true
    sourceItem: active ? verticalPass : null
    // Keep the padding for the filter, but store only the visible area at
    // one texel per logical pixel. Every nonzero blur is at least one pixel.
    sourceRect: Qt.rect(margin, margin, width, height)
    textureSize: Qt.size(Math.max(1, Math.ceil(width)), Math.max(1, Math.ceil(height)))

    component BlurPass: ShaderEffect {
        required property Item source
        required property vector2d texelStep
        readonly property real sigma: blur.sigma
        width: blur.width + 2 * blur.margin
        height: blur.height + 2 * blur.margin
        visible: false
        fragmentShader: "qrc:/shaders/glassBlur.frag.qsb"
    }

    BlurPass {
        id: horizontalPass
        source: blur.input
        texelStep: Qt.vector2d(1 / blur.patchPixels.width, 0)
    }
    ShaderEffectSource {
        id: horizontalTexture
        sourceItem: blur.active ? horizontalPass : null
        textureSize: blur.patchPixels
        visible: false
        smooth: true
    }
    BlurPass {
        id: verticalPass
        source: horizontalTexture
        texelStep: Qt.vector2d(0, 1 / blur.patchPixels.height)
    }
}
