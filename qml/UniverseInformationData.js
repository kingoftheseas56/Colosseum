.pragma library

// Creator credits remain visible while the world descriptions are in editorial review.
var worlds = {
    // a TV-show Universe: the End Credits roll, named "Written in Blood" (Hemanth 2026-11-30)
    "Dexter": {
        creator: "Jeff Lindsay",
        filmPeople: [
            { role: "Original novels", name: "Jeff Lindsay" },
            { role: "Original showrunner", name: "Clyde Phillips" },
            { role: "Dexter Morgan", name: "Michael C. Hall" }
        ],
        synopsis: "Tonight’s the night."
    },
    "Star Trek": {
        creditsOnly: true,
        creditsPeopleHeading: "Special Thanks",
        filmPeople: [
            { role: "Created by", name: "Gene Roddenberry" },
            { role: "Original series story editor", name: "D. C. Fontana" },
            { role: "Original series theme", name: "Alexander Courage" },
            { role: "The Original Series", name: "William Shatner · Leonard Nimoy · Nichelle Nichols" }
        ],
        catalogueMarks: {
            "Grand Comics Database (GCD)": "../assets/universes/literary/sherlock-holmes/gcd-mark.png"
        }
    },
    "Star Wars": {
        creditsBackdrop: "literary/star-wars/credits-starfield.svg",
        creditsPeopleHeading: "Special Thanks",
        creditsOnly: true,
        filmPeople: [
            { name: "George Lucas", thanks: "For a galaxy we wanted to see beyond the edge of the screen." },
            { name: "Ralph McQuarrie", thanks: "For giving us our first look at that galaxy." },
            { name: "John Williams", thanks: "For the music that made a desert sunset feel like a promise." },
            { name: "Ben Burtt", thanks: "For making even the droids sound like someone we knew." }
        ],
        catalogueMarks: {
            "Grand Comics Database (GCD)": "../assets/universes/literary/sherlock-holmes/gcd-mark.png"
        }
    },
    "DC Animated Universe": {
        creditsPeopleHeading: "Special Thanks",
        creditsOnly: true,
        filmPeople: [
            { name: "Bruce Timm", thanks: "For a Gotham we could recognize by silhouette alone." },
            { name: "Paul Dini", thanks: "For making us care what happened to Mr. Freeze." },
            { name: "Kevin Conroy", thanks: "For letting us hear the man beneath the cowl." },
            { name: "Mark Hamill", thanks: "For a laugh that could turn the whole room cold." }
        ],
        catalogueMarks: {
            "Grand Comics Database (GCD)": "../assets/universes/literary/sherlock-holmes/gcd-mark.png"
        }
    },
    "Avatar: The Last Airbender": {
        creator: "Michael Dante DiMartino and Bryan Konietzko",
        scenicCredits: {
            art: "literary/avatar-the-last-airbender/credits-diptych.webp",
            sourceWidth: 1182,
            panelHeight: 665
        },
        filmPeople: [
            { role: "Executive Producers", name: "Michael Dante DiMartino\nBryan Konietzko" },
            { role: "Head Writer", name: "Aaron Ehasz" },
            { role: "Writers", name: "John O’Bryan · Elizabeth Welch Ehasz · Tim Hedrick" },
            { role: "Original Score", name: "Jeremy Zuckerman" },
            { role: "Production", name: "Nickelodeon Animation Studio" }
        ],
        synopsis: "After a century frozen in ice, young Avatar Aang journeys with friends to master the four elements and bring balance to a world at war with the Fire Nation.",
        sourceTitle: "Cinemeta · Avatar: The Last Airbender",
        catalogueMarks: {
            "Cinemeta": "../assets/universes/information/stremio-black.svg",
            "YouTube Music": "../assets/universes/information/youtubemusic-black.svg",
            "Grand Comics Database (GCD)": "../assets/universes/literary/sherlock-holmes/gcd-mark.png"
        }
    },
    "Sherlock Holmes": {
        sectionTitle: "The Final Deduction",
        creator: "Arthur Conan Doyle",
        synopsis: "The complete collection of Sherlock Holmes’s adventures in crime, including all four novels and fifty-six short stories featuring Sir Arthur Conan Doyle’s classic hero.",
        sourceTitle: "Penguin Random House · The Complete Sherlock Holmes",
        catalogueMarks: {
            "Cinemeta": "../assets/universes/information/stremio-black.svg",
            "YouTube Music": "../assets/universes/information/youtubemusic-black.svg",
            "Grand Comics Database (GCD)": "../assets/universes/literary/sherlock-holmes/gcd-mark.png"
        }
    },
    "Jurassic Park": {
        creator: "Michael Crichton",
        filmPeople: [
            { role: "Original novels", name: "Michael Crichton" },
            { role: "Original film director", name: "Steven Spielberg" },
            { role: "Original film score", name: "John Williams" },
            { role: "Animatronics", name: "Stan Winston" }
        ],
        synopsis: "An astonishing technique for recovering and cloning dinosaur DNA has been discovered. Creatures once extinct now roam Jurassic Park.",
        sourceTitle: "Michael Crichton · Jurassic Park"
    },
    "James Bond": {
        creator: "Ian Fleming",
        filmPeople: [
            { role: "1962–71, 1983", name: "Sean Connery" },
            { role: "1969", name: "George Lazenby" },
            { role: "1973–85", name: "Roger Moore" },
            { role: "1987–89", name: "Timothy Dalton" },
            { role: "1995–2002", name: "Pierce Brosnan" },
            { role: "2006–21", name: "Daniel Craig" }
        ],
        synopsis: "Fleming’s first novel, Casino Royale, was published in 1953, a spy thriller which introduced James Bond to the world.",
        sourceTitle: "Ian Fleming Publications · Ian Fleming"
    },
    "Studio Ghibli": {
        creator: "Hayao Miyazaki, Isao Takahata and Toshio Suzuki",
        filmPeople: [
            { role: "11 films", name: "Hayao Miyazaki" },
            { role: "5 films", name: "Isao Takahata" },
            { role: "1 film", name: "Tomomi Mochizuki" },
            { role: "1 film", name: "Yoshifumi Kondō" },
            { role: "1 film", name: "Hiroyuki Morita" },
            { role: "3 films", name: "Gorō Miyazaki" },
            { role: "2 films", name: "Hiromasa Yonebayashi" }
        ],
        synopsis: "Studio Ghibli is one of the most acclaimed and influential animation studios in the world.",
        sourceTitle: "GKIDS · Studio Ghibli Collection"
    },
    "Harry Potter": {
        sectionTitle: "Platform 9¾",
        centeredQuote: true,
        creator: "J. K. Rowling",
        synopsis: "You\u2019re a wizard, Harry",
        catalogueMarks: {
            "Cinemeta": "../assets/universes/information/stremio-black.svg",
            "YouTube Music": "../assets/universes/information/youtubemusic-black.svg"
        }
    },
    "Slow Horses": {
        sectionTitle: "Slough House",
        centeredQuote: true,
        synopsis: "If Moscow rules meant watch your back, London rules meant cover your arse.",
        creator: "Mick Herron"
    },
    "Percy Jackson": { sectionTitle: "Camp Half-Blood", creator: "Rick Riordan" },
    "Dune": { sectionTitle: "Arrakis", creator: "Frank Herbert" },
    "Lord of the Rings": {
        sectionTitle: "The Red Book",
        centeredQuote: true,
        creator: "J. R. R. Tolkien",
        synopsis: "One Ring to rule them all",
        catalogueMarks: {
            "Cinemeta": "../assets/universes/information/stremio-black.svg",
            "YouTube Music": "../assets/universes/information/youtubemusic-black.svg",
            "Grand Comics Database (GCD)": "../assets/universes/literary/sherlock-holmes/gcd-mark.png"
        }
    },
    "A Song of Ice and Fire": {
        sectionTitle: "The Shadow Lands",
        creator: "George R. R. Martin",
        centeredQuote: true,
        synopsis: "The night is dark and full of terrors."
    }
};

var catalogues = [
    // Apple_Books_Icon_blk.svg from the Apple Books Identity Guidelines icon kit.
    { name: "Apple Books", mark: "../assets/universes/information/apple-books-black.svg" },
    // The catalogue’s own monochrome mask icon, https://meta.audiosilo.app/safari-pinned-tab.svg.
    { name: "AudioSilo", mark: "../assets/universes/information/audiosilo-black.svg" },
    { name: "Cinemeta", mark: "../assets/universes/information/stremio-black.svg" },
    { name: "YouTube Music", mark: "../assets/universes/information/youtubemusic-black.svg" },
    // The existing assets/icons/trackers/myanimelist.svg paths in black ink.
    { name: "MyAnimeList (MAL)", source: "MyAnimeList", mark: "../assets/universes/information/myanimelist-black.svg" },
    { name: "Grand Comics Database (GCD)", source: "Grand Comics Database", mark: "../assets/universes/literary/sherlock-holmes/gcd-mark.png" }
];
