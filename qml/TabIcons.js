.pragma library

const worldFiles = {
    tankoban: "comic-book.svg",
    biblio: "book-library.svg",
    theatre: "projector-simple.svg",
    vinyl: "music.svg",
    feria: "feria-tv.svg"
}

const sectionKeys = [
    "universes", "tributes", "discover", "explore", "books", "series", "audiobooks", "library", "manga", "comics",
    "movies", "shows", "anime", "home", "songs", "albums", "artists"
]

function worldSource(key) {
    return Object.prototype.hasOwnProperty.call(worldFiles, key)
        ? Qt.resolvedUrl("../assets/icons/" + worldFiles[key]) : ""
}

function worldTileColors(key, theme) {
    switch (key) {
    case "tankoban": return [theme.worldTankobanTile, theme.worldTankobanTileDeep]
    case "biblio":   return [theme.worldBiblioTile, theme.worldBiblioTileDeep]
    case "theatre":  return [theme.worldTheatreTile, theme.worldTheatreTileDeep]
    case "vinyl":    return [theme.worldVinylTile, theme.worldVinylTileDeep]
    case "feria":    return [theme.worldFeriaTile, theme.worldFeriaTileDeep]
    default:         return ["transparent", "transparent"]
    }
}

function sectionSource(key) {
    return sectionKeys.indexOf(key) >= 0 ? Qt.resolvedUrl("../assets/icons/tabs/" + key + ".svg") : ""
}
