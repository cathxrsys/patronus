.pragma library

const motifs = {
    "space": [
        "ringed-planet",
        "astronaut-helmet",
        "lunar-module",
        "telescope",
        "satellite",
        "rocket-flight",
        "moon-orbit",
        "observatory"
    ],
    "garden": [
        "fern",
        "lotus-flower",
        "acorn",
        "vanilla-flower",
        "sprout",
        "sunflower",
        "dandelion-flower",
        "pine-tree"
    ],
    "sea": [
        "manta-ray",
        "jellyfish",
        "sperm-whale",
        "octopus",
        "coral",
        "porcupinefish",
        "clownfish",
        "angler-fish"
    ],
    "trail": [
        "camping-tent",
        "campfire",
        "backpack",
        "compass",
        "mountains",
        "wood-canoe",
        "binoculars",
        "boots"
    ],
    "cafe": [
        "croissant",
        "coffee-beans",
        "cake-slice",
        "teapot",
        "coffee-cup",
        "cupcake",
        "strawberry",
        "bread"
    ],
    "music": [
        "guitar",
        "headphones",
        "saxophone",
        "drum",
        "trumpet",
        "piano-keys",
        "pan-flute",
        "tambourine"
    ],
    "winter": [
        "santa-hat",
        "snowman",
        "present",
        "candy-canes",
        "snowflake-1",
        "firework-rocket",
        "winter-gloves",
        "ringing-bell"
    ],
    "computer": [
        "computer-fan",
        "keyboard",
        "laptop",
        "microchip",
        "processor",
        "server-rack",
        "usb-key",
        "mouse"
    ],
    "hacker": [
        "hooded-figure",
        "cyber-eye",
        "spy",
        "lockpicks",
        "circuitry",
        "padlock-open",
        "lock-spy",
        "combination-lock"
    ],
    "gaming": [
        "game-console",
        "console-controller",
        "gamepad-cross",
        "joystick",
        "retro-controller",
        "trophy-cup",
        "meeple",
        "rolling-dices"
    ]
}

const gradients = {
    aurora: ["#63edce", "#7baaff", "#bf8bff"],
    sunset: ["#ffc767", "#ff876f", "#da79ef"],
    ocean: ["#6df5cf", "#4fc3ef", "#737cfa"],
    blossom: ["#ffacd0", "#ce9cfa", "#90caff"],
    ember: ["#ffdc63", "#ff8c35", "#e84546"],
    forest: ["#cbec80", "#64bc79", "#328e83"],
    glacier: ["#e8fbff", "#9fd8e9", "#6a92cf"],
    berry: ["#ff83ba", "#be498d", "#7449aa"],
    prism: ["#83e3ff", "#bd88ff", "#ffcf74"]
}

// Saturated Poisson-disc sampling. Shuffle a dense pool of jittered candidates
// and keep a candidate only if it clears every already accepted illustration.
// Thus each rejected point lies within minGap of an actual illustration.
const fieldSide = 32
let cachedSeed = -1
let cachedField = []

function sampleField(seed) {
    if (seed === cachedSeed)
        return cachedField

    let state = seed
    function random() {
        state = (state + 0x6d2b79f5) | 0
        let t = Math.imul(state ^ (state >>> 15), state | 1)
        t ^= t + Math.imul(t ^ (t >>> 7), t | 61)
        return ((t ^ (t >>> 14)) >>> 0) / 4294967296
    }

    const subdivisions = 5
    const resolution = fieldSide * subdivisions
    const order = Array.from({ length: resolution * resolution }, (_, i) => i)
    const buckets = Array.from({ length: fieldSide * fieldSide }, () => [])
    const field = []
    const minGap = 0.79

    function fits(x, y) {
        for (let dy = -1; dy <= 1; ++dy) {
            for (let dx = -1; dx <= 1; ++dx) {
                const col = (Math.floor(x) + dx + fieldSide) % fieldSide
                const row = (Math.floor(y) + dy + fieldSide) % fieldSide
                for (const point of buckets[row * fieldSide + col]) {
                    // Wrap the distance so coverage stays even across field edges.
                    const ax = Math.abs(x - point.x)
                    const ay = Math.abs(y - point.y)
                    const sx = Math.min(ax, fieldSide - ax)
                    const sy = Math.min(ay, fieldSide - ay)
                    if (sx * sx + sy * sy < minGap * minGap)
                        return false
                }
            }
        }
        return true
    }

    for (let remaining = order.length; remaining > 0; --remaining) {
        const index = Math.floor(random() * remaining)
        const cell = order[index]
        order[index] = order[remaining - 1]
        const x = (cell % resolution + random()) / subdivisions
        const y = (Math.floor(cell / resolution) + random()) / subdivisions
        if (fits(x, y)) {
            const point = { x, y, motif: random(), size: random() * 2 - 1, angle: random() * 2 - 1 }
            buckets[Math.floor(y) * fieldSide + Math.floor(x)].push(point)
            field.push(point)
        }
    }
    cachedSeed = seed
    cachedField = field
    return field
}

function scatter(columns, rows, seed) {
    if (columns <= 0 || rows <= 0)
        return []
    const field = sampleField(seed)
    const visible = []
    // Include rotated, maximum-size motifs just outside a high-density viewport.
    const margin = 1.0
    for (let top = -fieldSide; top < rows + margin; top += fieldSide) {
        for (let left = -fieldSide; left < columns + margin; left += fieldSide) {
            for (const point of field) {
                const x = left + point.x
                const y = top + point.y
                if (x >= -margin && x <= columns + margin && y >= -margin && y <= rows + margin)
                    visible.push({ x, y, motif: point.motif, size: point.size, angle: point.angle })
            }
        }
    }
    return visible
}


// Shared by the settings controls and the persisted-value validation.
const ranges = {
    strength: [0, 100],
    spacing: [28, 240],
    variation: [0, 85],
    tilt: [0, 180],
    density: [20, 260]
}
