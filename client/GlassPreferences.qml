import QtQuick

QtObject {
    property bool active: true
    property bool docked: Platform.isDesktop
    property bool fadeHeader: true
    property int headerFadePosition: 64
    property bool messageBubbles: true
    readonly property bool glassBubbles: active && messageBubbles
    property bool messageMenu: true
    property int blur: 2
    property int refraction: 13
    property int dispersionStrength: 61
    property int dispersionDistance: 6
    property int tint: 67
    property int highlightBrightness: 18
    property int borderOpacity: 50
    readonly property var ranges: ({ headerFadePosition: [5, 95], blur: [0, 12], refraction: [0, 16],
                                     dispersionStrength: [0, 100], dispersionDistance: [0, 12],
                                     tint: [0, 100], borderOpacity: [0, 100], highlightBrightness: [0, 200] })

    function restore() {
        docked = Settings.getBoolSetting("liquidGlassDocked", Platform.isDesktop)
        active = Settings.getBoolSetting("liquidGlassEnabled", true)
        fadeHeader = Settings.getBoolSetting("liquidGlassFadeHeader", true)
        messageBubbles = Settings.getBoolSetting("liquidGlassMessageBubbles", true)
        messageMenu = Settings.getBoolSetting("liquidGlassMessageMenu", true)
        const saved = Settings.getTextSetting("liquidGlass", "")
        let values = {}
        try {
            values = JSON.parse(saved || "{}") || {}
        } catch (error) {
            console.warn("Invalid liquid glass settings", error)
        }
        function read(key, fallback) {
            return Number.isInteger(values[key])
                ? Math.max(ranges[key][0], Math.min(ranges[key][1], values[key])) : fallback
        }
        headerFadePosition = read("headerFadePosition", 64)
        blur = read("blur", 2)
        refraction = read("refraction", 13)
        dispersionStrength = read("dispersionStrength", 61)
        dispersionDistance = read("dispersionDistance", 6)
        tint = read("tint", 67)
        highlightBrightness = read("highlightBrightness", 18)
        borderOpacity = read("borderOpacity", 50)
    }

    function save() {
        Settings.setTextSetting("liquidGlass", JSON.stringify({
            blur, refraction, dispersionStrength, dispersionDistance, tint,
            borderOpacity, highlightBrightness, headerFadePosition
        }))
    }
}
