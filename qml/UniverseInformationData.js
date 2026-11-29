.pragma library

// Each synopsis is a verbatim excerpt from the credited article's lead.
function wikipedia(creator, synopsis, sourceTitle, sourceUrl) {
    return {
        creator: creator,
        synopsis: synopsis,
        sourceTitle: sourceTitle,
        sourceUrl: sourceUrl,
        licenseName: "CC BY-SA 4.0",
        licenseUrl: "https://creativecommons.org/licenses/by-sa/4.0/"
    };
}

var worlds = {
    "Harry Potter": wikipedia(
        "J. K. Rowling",
        "The fictional universe of the Harry Potter series of novels contains two distinct societies: the \"wizarding world\" and the \"Muggle world\".",
        "Fictional universe of Harry Potter",
        "https://en.wikipedia.org/w/index.php?title=Fictional_universe_of_Harry_Potter&oldid=1378848630"
    ),
    "Slow Horses": wikipedia(
        "Mick Herron",
        "The series follows River Cartwright and his colleagues, a group of humiliated MI5 agents, who have been relegated to paper-pushing jobs.",
        "Slough House (novel series)",
        "https://en.wikipedia.org/w/index.php?title=Slough_House_(novel_series)&oldid=1385890877"
    ),
    "Percy Jackson": wikipedia(
        "Rick Riordan",
        "The series follows the protagonist, Percy Jackson, a young demigod who must prevent the Titans, led by Kronos, from destroying the world.",
        "Percy Jackson & the Olympians",
        "https://en.wikipedia.org/w/index.php?title=Percy_Jackson_%26_the_Olympians&oldid=1388224567"
    ),
    "Dune": wikipedia(
        "Frank Herbert",
        "Dune is set in the distant future in a feudal interstellar society, descended from terrestrial humans, in which various noble houses control planetary fiefs.",
        "Dune (novel)",
        "https://en.wikipedia.org/w/index.php?title=Dune_(novel)&oldid=1388199402"
    ),
    "Lord of the Rings": wikipedia(
        "J. R. R. Tolkien",
        "Middle-earth is the main continent of Earth (Arda) in an imaginary period of the past, ending with Tolkien's Third Age, about 6,000 years ago.",
        "Middle-earth",
        "https://en.wikipedia.org/w/index.php?title=Middle-earth&oldid=1388641349"
    )
};

var catalogues = [
    // Apple_Books_Icon_blk.svg from the Apple Books Identity Guidelines icon kit.
    { name: "Apple Books", mark: "../assets/universes/information/apple-books-black.svg" },
    // The catalogue’s own monochrome mask icon, https://meta.audiosilo.app/safari-pinned-tab.svg.
    { name: "AudioSilo", mark: "../assets/universes/information/audiosilo-black.svg" },
    { name: "Cinemeta", mark: "" },
    { name: "YouTube Music", mark: "" },
    // The existing assets/icons/trackers/myanimelist.svg paths in black ink.
    { name: "MyAnimeList (MAL)", mark: "../assets/universes/information/myanimelist-black.svg" },
    { name: "Grand Comics Database (GCD)", mark: "" }
];
