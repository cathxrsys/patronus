import QtQuick
import "WallpaperArt.js" as Art

QtObject {
    required property color ink
    property string design: "winter"
    property string palette: "berry"
    property int density: 260
    property int strength: 49
    property int spacing: 47
    property int variation: 30
    property int tilt: 40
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
        design = (data.design === "plain" || Array.isArray(Art.motifs[data.design])) ? data.design : "winter"
        palette = (data.palette === "theme" || Array.isArray(Art.gradients[data.palette])) ? data.palette : "berry"
        density = number("density", 260, ...Art.ranges.density)
        strength = number("strength", 49, ...Art.ranges.strength)
        spacing = number("spacing", 47, ...Art.ranges.spacing)
        variation = number("variation", 30, ...Art.ranges.variation)
        tilt = number("tilt", 40, ...Art.ranges.tilt)
        seed = number("seed", 17, 0, 2147483647)
    }

    function save() {
        Settings.setTextSetting("chatWallpaper", JSON.stringify({
            design, palette, density, strength, spacing, variation, tilt, seed
        }))
    }
}
