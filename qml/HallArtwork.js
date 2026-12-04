.pragma library

// Logical artwork keys for the Hall's individual printed pieces.
const filesByFranchise = {
    "attack-on-titan": ["author.webp", "board.webp", "kc.webp", "title.webp", "wings.webp"],
    "avatar": ["case-compact.webp", "case.webp", "elements-and-lotus.webp", "nickelodeon.webp", "wordmark.webp"],
    "dexter": ["field.webp", "field-compact.webp", "showtime.webp", "portrait.webp", "title.webp", "media.webp"],
    "dcau": ["field.webp", "field-compact.webp", "superman.webp", "steel-title.webp", "batman.webp", "publisher.webp"],
    "studio-ghibli": ["blue-character.webp", "canal.webp", "chihiro.webp", "cream-title.webp", "disc.webp", "field-compact.webp", "field.webp"],
    "the-witcher": ["saga-board.webp", "saga-left.webp", "saga-title.webp", "saga-emblem.webp"],
    "wizarding-world": ["field.webp", "field-compact.webp", "rowling.webp", "title.webp", "hogwarts.webp"],
    "dragon-ball": ["field.webp", "field-compact.webp", "jump.webp", "title.webp", "toriyama.webp", "shenron.webp", "viz.webp"],
    "dune": ["field.webp", "field-compact.webp", "herbert.webp", "d.webp", "u.webp", "n.webp", "e.webp", "ace.webp"],
    "jurassic-park": ["paper.webp", "publisher.webp", "skull.webp"],
    "middle-earth": ["cloth-spine.png", "ring-and-eye.png", "tolkien-monogram.png"],
    "westeros": ["author.png", "dragon.png", "paper.webp", "publisher.png", "wordmark.png"],
    "percy-jackson": ["binding.webp", "divider.webp", "hyperion.webp", "riordan.webp", "trident.webp", "wordmark.webp"],
    "james-bond": ["field-compact.webp", "field.webp", "fleming-quote.webp", "gold-mgm.webp", "silver-007.webp"],
    "star-wars": ["field-compact.webp", "field.webp", "formats.webp", "fox.webp", "lettering-compact.webp", "lettering.webp"],
    "star-trek": ["cbs-dvd.webp", "cosmic-title.webp", "dvd-paramount.webp", "field.webp", "field-compact.webp"],
    "slough-house": ["author.webp", "binding.webp", "imprint.webp", "title.webp"],
    "sherlock-holmes": ["glass.webp", "hat.webp", "leather.webp", "pipe.webp"],
    "naruto": ["author.webp", "binding.webp", "jump.webp", "leaf.webp", "naruto.webp", "viz.webp", "wordmark.webp"],
    "one-piece": ["binding.webp", "jump.webp", "luffy.webp", "oda.webp", "odyssey.webp", "viz.webp", "wordmark.webp"]
}

function urls(franchise, content) {
    const files = filesByFranchise[franchise] || []
    const resolved = {}
    for (const file of files) {
        const key = "assets/universes/hall/" + franchise + "/" + file
        const published = content ? (content.artworkGeneration, content.artworkUrl(key)) : ""
        resolved[key] = published || String(Qt.resolvedUrl("../" + key))
    }
    return resolved
}
