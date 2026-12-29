.pragma library

// Editorial stories concern the song or album, never a particular pressing.
// Keep version suffixes intact. Artist names alone cannot identify a band.
const rollingStone = ["Rolling Stone", "https://au.rollingstone.com/music/music-lists/50-greatest-eminem-songs-63715/my-name-is-1998-63761"]
const radioX = ["Radio X", "https://www.radiox.co.uk/features/bands-that-changed-their-names/"]
const stories = {
    "artist|a74b1b7f-71a5-4011-9441-d0b5e4122711": [radioX,
        "Radiohead took their first name, On a Friday, from the day they rehearsed at school. When their label asked for a new one, they found it on a Talking Heads record. The song was called “Radio Head”."],
    "artist|b10bbbfc-cf9e-42e0-be17-e2c3e1d2600d": [radioX,
        "John Lennon’s school, Quarry Bank, gave the Quarry Men their name. Before settling on the Beatles, Lennon, McCartney and Harrison also played as Johnny and the Moondogs."],
    "artist|a3cb23fc-acd3-4ce0-8f36-1e5aa6a18432": [radioX,
        "Larry Mullen’s school band went through two names, Feedback and the Hype. The Edge’s older brother left in 1978, and the four musicians who stayed became U2."],
    "artist|8bfac288-ccc5-448d-9573-c33ea2aa5c30": [radioX,
        "At their first gig in Hollywood in 1983, the Red Hot Chili Peppers billed themselves as Tony Flow and the Majestic Masters of Mayhem. The club asked them back."],
    "artist|8538e728-ca0b-4321-b7e5-cff6565dd4c0": [radioX,
        "Vince Clarke played guitar in Composition of Sound. Hearing Orchestral Manoeuvres in the Dark persuaded him to switch to electronics. With Dave Gahan on vocals, the band became Depeche Mode."],
    "artist|b95ce3ff-3d05-4e87-9e01-c97b66af13d4": [rollingStone,
        "Dr. Dre remembers playing a beat for Eminem on their first day in the studio together. Within seconds, Eminem had the opening of “My Name Is”."],
    "album|radiohead|in rainbows": [["TIME", "https://content.time.com/time/quotes/0,26174,1666973,00.html"],
        "At checkout, the original In Rainbows download had a question mark where the price should have been. Clicking it let fans know they could name their price. Clicking again confirmed that Radiohead really meant it."],
    "song|radiohead|nude": [["The Guardian", "https://www.theguardian.com/technology/blog/2008/apr/03/liveintheusradioheadoffer"],
        "Radiohead sold “Nude” in five separate parts on the US iTunes Store. Fans who bought all five during the promotion could get the GarageBand project and remix the song themselves."],
    "album|eminem|the marshall mathers lp": [rollingStone,
        "When Jimmy Iovine heard an early version of the album, he loved it but couldn’t hear a lead single. Dr. Dre agreed. The song that came out of that pressure was “The Real Slim Shady”."],
    "song|eminem|kill you": [rollingStone,
        "Eminem can’t remember why he called Dr. Dre that day in 1999. What he remembers is the jazz loop playing in the background. He wanted it for himself, and it became the beat for “Kill You”."],
    "song|eminem|stan": [rollingStone,
        "The voice that opens “Stan” comes from a song about small acts of kindness. Producer The 45 King sampled Dido’s “Thank You” for a story about a fan waiting for a reply."],
    "song|eminem|lose yourself": [rollingStone,
        "Eminem and Jeff Bass had a demo years before 8 Mile. Eminem waited until he had the screenplay to write the words, then recorded them while he was still playing Rabbit."],
    "song|eminem|my name is": [rollingStone,
        "The beat Dr. Dre played at his first session with Eminem came from a 1975 Labi Siffre record, “I Got The…”. Dre remembers Eminem finding the hook almost as soon as the drums started."],
    "song|eminem|the real slim shady": [rollingStone,
        "Dr. Dre thought the album already had its second or third single. The search for the first one produced “The Real Slim Shady”, which reached No. 4 on the Billboard Hot 100."]
}

function lookup(kind, query) {
    if (!query) return null
    const identity = kind === "artist" ? query.mbid : [query.artist, query.title].join("|")
    if (!identity || (kind !== "artist" && String(query.artist).includes("|"))) return null
    const entry = stories[kind + "|" + identity.toLowerCase()]
    return entry ? {source: entry[0][0], url: entry[0][1], text: entry[1]} : null
}
