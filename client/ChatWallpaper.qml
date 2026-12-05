import QtQuick
import App.Ui 1.0
import "WallpaperArt.js" as Art

Loader {
    id: wallpaper
    required property var preferences
    readonly property var motifs: Art.motifs[preferences.design] || []
    active: visible && motifs.length > 0 && opacity > 0 && width > 0 && height > 0
    opacity: preferences.strength / 100
    clip: true

    sourceComponent: WallpaperSurface {
        sources: wallpaper.motifs.map(name => Qt.resolvedUrl("resources/wallpapers/" + name + ".svg"))
        colors: Art.gradients[preferences.palette] || [preferences.ink]
        pitch: preferences.spacing / Math.sqrt(preferences.density / 100)
        baseSize: Math.min(42, preferences.spacing * 0.43)
        points: Art.scatter(Math.ceil(width / pitch), Math.ceil(height / pitch), preferences.seed)
        variation: preferences.variation / 100
        tilt: preferences.tilt
    }
}
