.pragma library

// Zero is an existing group without a chosen color. Only the small integer
// travels through the session snapshot, never a color string from a page.
const names = ["", "Blue", "Turquoise", "Green", "Yellow", "Orange", "Rose", "Pink", "Violet"]
const colors = ["transparent", "#83b9ff", "#48d4c2", "#9ad486", "#f4c849", "#ffa666", "#f48186", "#f9a4ce", "#bc9fff"]

function accent(index) {
    return colors[index] || colors[0]
}
