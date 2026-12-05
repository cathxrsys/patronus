import QtQuick
import "WallpaperArt.js" as Art

QtObject {
    required property color ink
    property string design: "space"
    property string palette: "theme"
    property int density: 100
    property int strength: 13
    property int spacing: 82
    property int variation: 30
    property int tilt: 35
    property int seed: 17

    function restore() {
        const saved = Settings.getTextSetting("chatWallpaper", "")
        let data = {}
        try {
            data = JSON.parse(saved || "{}") || {}
        } catch (error) {
            console.warn("Invalid chat wallpaper settings", error)
        }
        function number(key, fallback, min, max) {
            return Number.isInteger(data[key]) ? Math.max(min, Math.min(max, data[key])) : fallback
        }
        design = (data.design === "plain" || Array.isArray(Art.motifs[data.design])) ? data.design : "space"
        palette = Array.isArray(Art.gradients[data.palette]) ? data.palette : "theme"
        density = number("density", 100, ...Art.ranges.density)
        strength = number("strength", 13, ...Art.ranges.strength)
        spacing = number("spacing", 82, ...Art.ranges.spacing)
        variation = number("variation", 30, ...Art.ranges.variation)
        tilt = number("tilt", 35, ...Art.ranges.tilt)
        seed = number("seed", 17, 0, 2147483647)
    }

    function save() {
        Settings.setTextSetting("chatWallpaper", JSON.stringify({
            design, palette, density, strength, spacing, variation, tilt, seed
        }))
    }
}
