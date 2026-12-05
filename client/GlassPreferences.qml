import QtQuick

QtObject {
    property bool active: true
    property bool docked: false
    property int blur: 4
    property int refraction: 8
    property int tint: 40
    property int highlightBrightness: 100
    property int borderOpacity: 50
    readonly property var ranges: ({ blur: [0, 12], refraction: [0, 16], tint: [0, 100], borderOpacity: [0, 100], highlightBrightness: [0, 200] })

    function restore() {
        docked = Settings.getBoolSetting("liquidGlassDocked", false)
        active = Settings.getBoolSetting("liquidGlassEnabled", true)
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
        blur = read("blur", 4)
        refraction = read("refraction", 8)
        tint = read("tint", 40)
        highlightBrightness = read("highlightBrightness", 100)
        borderOpacity = read("borderOpacity", 50)
    }

    function save() {
        Settings.setTextSetting("liquidGlass", JSON.stringify({ blur, refraction, tint, borderOpacity, highlightBrightness }))
    }
}
