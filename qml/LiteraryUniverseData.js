.pragma library
.import "AvatarUniverseData.js" as Avatar
.import "DCAUStandardData.js" as DCAU
.import "StarWarsStandardData.js" as StarWars
.import "StarTrekUniverseData.js" as StarTrek

// Catalogue identities from the reviewed visual passes and November 2026 audit.
var profiles = {
    "Avatar: The Last Airbender": Avatar.profile,
    "DC Animated Universe": DCAU.profile,
    "Star Wars": StarWars.profile,
    "Star Trek": StarTrek.profile,
    "Dexter": {
        "title": "Dexter",
        "summary": "The television series and its branches sit beside Jeff Lindsay’s original eight novels. The TV and book stories are separate continuities.",
        "order": ["films", "soundtracks", "novels", "audiobooks", "beyond", "featured", "gallery", "information"],
        "screenLabel": "TV Shows",
        "bookGroups": [
            {
                "title": "The Dexter novels",
                "items": [
                    {"id": "419283307", "medium": "book", "title": "Darkly Dreaming Dexter", "ratingSource": "Apple Books", "author": "Jeff Lindsay", "cover": "saga/da4a81b949a24bb571df.jpg"},
                    {"id": "419944917", "medium": "book", "title": "Dearly Devoted Dexter", "ratingSource": "Apple Books", "author": "Jeff Lindsay", "cover": "saga/13e961dfba69c8af987b.jpg"},
                    {"id": "419944376", "medium": "book", "title": "Dexter in the Dark", "ratingSource": "Apple Books", "author": "Jeff Lindsay", "cover": "saga/e5962cb27bd1c188fad2.jpg"},
                    {"id": "419945847", "medium": "book", "title": "Dexter by Design", "ratingSource": "Apple Books", "author": "Jeff Lindsay", "cover": "saga/6712fa0fddecdfed8c76.jpg"},
                    {"id": "419946482", "medium": "book", "title": "Dexter Is Delicious", "ratingSource": "Apple Books", "author": "Jeff Lindsay", "cover": "saga/385bca567c992faa586a.jpg"},
                    {"id": "422544796", "medium": "book", "title": "Double Dexter", "ratingSource": "Apple Books", "author": "Jeff Lindsay", "cover": "saga/f2b6647eaf5bce679a96.jpg"},
                    {"id": "640426933", "medium": "book", "title": "Dexter's Final Cut", "ratingSource": "Apple Books", "author": "Jeff Lindsay", "cover": "saga/00a3962d9cb564a2d3ba.jpg"},
                    {"id": "928920753", "medium": "book", "title": "Dexter Is Dead", "ratingSource": "Apple Books", "author": "Jeff Lindsay", "cover": "saga/15a7dfdf46dbd9f0be38.jpg"}
                ]
            }
        ],
        "screenGroups": [
            {
                "title": "The original run",
                "items": [
                    {"id": "tt0773262:1", "medium": "screen", "title": "Dexter · Season 1", "ratingSource": "Cinemeta", "seriesId": "tt0773262", "type": "series", "requestedSeason": 1, "cover": "saga/74cce0fd4059bed24a10.jpg", "releaseInfo": "2006", "synopsis": "He's smart. He's lovable. He's Dexter Morgan, America's favorite serial killer, who spends his days solving crimes and his nights committing them."},
                    {"id": "tt1595870", "medium": "screen", "title": "Dexter: Early Cuts", "ratingSource": "Cinemeta", "seriesId": "tt1595870", "type": "series", "cover": "saga/477b470973db77280d80.jpg", "releaseInfo": "2009", "synopsis": "Animated web series providing background and depth to Dexter's character and relationships."},
                    {"id": "tt0773262:2", "medium": "screen", "title": "Dexter · Season 2", "ratingSource": "Cinemeta", "seriesId": "tt0773262", "type": "series", "requestedSeason": 2, "cover": "saga/48a60c9b0d98d2ecfc21.jpg", "releaseInfo": "2007", "synopsis": "He's smart. He's lovable. He's Dexter Morgan, America's favorite serial killer, who spends his days solving crimes and his nights committing them."},
                    {"id": "tt0773262:3", "medium": "screen", "title": "Dexter · Season 3", "ratingSource": "Cinemeta", "seriesId": "tt0773262", "type": "series", "requestedSeason": 3, "cover": "saga/d6dbfb93c3739c8e5fc5.jpg", "releaseInfo": "2008", "synopsis": "He's smart. He's lovable. He's Dexter Morgan, America's favorite serial killer, who spends his days solving crimes and his nights committing them."},
                    {"id": "tt0773262:4", "medium": "screen", "title": "Dexter · Season 4", "ratingSource": "Cinemeta", "seriesId": "tt0773262", "type": "series", "requestedSeason": 4, "cover": "saga/885918268beeb86dfcdf.jpg", "releaseInfo": "2009", "synopsis": "He's smart. He's lovable. He's Dexter Morgan, America's favorite serial killer, who spends his days solving crimes and his nights committing them."},
                    {"id": "tt0773262:5", "medium": "screen", "title": "Dexter · Season 5", "ratingSource": "Cinemeta", "seriesId": "tt0773262", "type": "series", "requestedSeason": 5, "cover": "saga/e75905297df02469035c.jpg", "releaseInfo": "2010", "synopsis": "He's smart. He's lovable. He's Dexter Morgan, America's favorite serial killer, who spends his days solving crimes and his nights committing them."},
                    {"id": "tt0773262:6", "medium": "screen", "title": "Dexter · Season 6", "ratingSource": "Cinemeta", "seriesId": "tt0773262", "type": "series", "requestedSeason": 6, "cover": "saga/1806ebe52707e0b46892.jpg", "releaseInfo": "2011", "synopsis": "He's smart. He's lovable. He's Dexter Morgan, America's favorite serial killer, who spends his days solving crimes and his nights committing them."},
                    {"id": "tt0773262:7", "medium": "screen", "title": "Dexter · Season 7", "ratingSource": "Cinemeta", "seriesId": "tt0773262", "type": "series", "requestedSeason": 7, "cover": "saga/b364eb9960c2f0edf034.jpg", "releaseInfo": "2012", "synopsis": "He's smart. He's lovable. He's Dexter Morgan, America's favorite serial killer, who spends his days solving crimes and his nights committing them."},
                    {"id": "tt0773262:8", "medium": "screen", "title": "Dexter · Season 8", "ratingSource": "Cinemeta", "seriesId": "tt0773262", "type": "series", "requestedSeason": 8, "cover": "saga/f499ebedf41b045f1fc0.jpg", "releaseInfo": "2013", "synopsis": "He's smart. He's lovable. He's Dexter Morgan, America's favorite serial killer, who spends his days solving crimes and his nights committing them."}
                ]
            },
            {
                "title": "The continuation",
                "items": [
                    {"id": "tt14164730:1", "medium": "screen", "title": "Dexter: New Blood · Season 1", "ratingSource": "Cinemeta", "seriesId": "tt14164730", "type": "series", "requestedSeason": 1, "cover": "saga/fe63581a7964a3f55987.jpg", "releaseInfo": "2021", "synopsis": "Ten years after faking his death in Miami and moving to Upstate New York under an assumed name, Dexter gets an unexpected visit from the son he abandoned."},
                    {"id": "tt33043892:1", "medium": "screen", "title": "Dexter: Resurrection · Season 1", "ratingSource": "Cinemeta", "seriesId": "tt33043892", "type": "series", "requestedSeason": 1, "cover": "saga/b6acdbb4db0ca1451965.jpg", "releaseInfo": "2025", "synopsis": "Dexter Morgan awakens from a coma and sets out for New York City, determined to find Harrison and make things right. But when Miami Metro's Angel Batista arrives with questions, Dexter realizes his past is catching up to him fast."},
                    {"id": "tt33043892:2", "medium": "screen", "title": "Dexter: Resurrection · Season 2", "ratingSource": "Cinemeta", "seriesId": "tt33043892", "type": "series", "requestedSeason": 2, "cover": "saga/bc12096f612a11b0f696.jpg", "releaseInfo": "2026", "synopsis": "Dexter Morgan awakens from a coma and sets out for New York City, determined to find Harrison and make things right. But when Miami Metro's Angel Batista arrives with questions, Dexter realizes his past is catching up to him fast."}
                ]
            }
        ],
        "recordings": [
            {"id": "audiosilo:darkly-dreaming-dexter:jeff-lindsay-2012", "medium": "audiobook", "title": "Darkly Dreaming Dexter", "ratingSource": "AudioSilo", "workId": "darkly-dreaming-dexter", "recordingId": "jeff-lindsay-2012", "author": "Jeff Lindsay", "year": "2012", "date": "2012-03-27", "narrator": "Jeff Lindsay", "runtime": 471, "synopsis": "Random House Audio", "cover": "saga/a39046775d8a0e637cef.jpg", "editionKeys": ["Jeff Lindsay"]},
            {"id": "audiosilo:dearly-devoted-dexter:jeff-lindsay-2012", "medium": "audiobook", "title": "Dearly Devoted Dexter", "ratingSource": "AudioSilo", "workId": "dearly-devoted-dexter", "recordingId": "jeff-lindsay-2012", "author": "Jeff Lindsay", "year": "2012", "date": "2012-03-27", "narrator": "Jeff Lindsay", "runtime": 504, "synopsis": "Random House Audio", "cover": "saga/609910b9525222d2570f.jpg", "editionKeys": ["Jeff Lindsay"]},
            {"id": "audiosilo:dexter-in-the-dark:jeff-lindsay-2013", "medium": "audiobook", "title": "Dexter in the Dark", "ratingSource": "AudioSilo", "workId": "dexter-in-the-dark", "recordingId": "jeff-lindsay-2013", "author": "Jeff Lindsay", "year": "2013", "date": "2013-04-16", "narrator": "Jeff Lindsay", "runtime": 628, "synopsis": "Random House Audio", "cover": "saga/e471dbfd7df05cae7e48.jpg", "editionKeys": ["Jeff Lindsay"]},
            {"id": "audiosilo:dexter-by-design:jeff-lindsay-2014", "medium": "audiobook", "title": "Dexter by Design", "ratingSource": "AudioSilo", "workId": "dexter-by-design", "recordingId": "jeff-lindsay-2014", "author": "Jeff Lindsay", "year": "2014", "date": "2014-11-04", "narrator": "Jeff Lindsay", "runtime": 597, "synopsis": "Random House Audio", "cover": "saga/1c418c55511d0c217bb8.jpg", "editionKeys": ["Jeff Lindsay"]},
            {"id": "audiosilo:dexter-is-delicious:jeff-lindsay-2010", "medium": "audiobook", "title": "Dexter Is Delicious", "ratingSource": "AudioSilo", "workId": "dexter-is-delicious", "recordingId": "jeff-lindsay-2010", "author": "Jeff Lindsay", "year": "2010", "date": "2010-09-07", "narrator": "Jeff Lindsay", "runtime": 679, "synopsis": "Random House Audio", "cover": "saga/8a80bffe6677c5dc33cf.jpg", "editionKeys": ["Jeff Lindsay"]},
            {"id": "audiosilo:double-dexter:jeff-lindsay-2011", "medium": "audiobook", "title": "Double Dexter", "ratingSource": "AudioSilo", "workId": "double-dexter", "recordingId": "jeff-lindsay-2011", "author": "Jeff Lindsay", "year": "2011", "date": "2011-10-18", "narrator": "Jeff Lindsay", "runtime": 752, "synopsis": "Random House Audio", "cover": "saga/599376f248d351bf6876.jpg", "editionKeys": ["Jeff Lindsay"]},
            {"id": "audiosilo:dexters-final-cut:jeff-lindsay-2013", "medium": "audiobook", "title": "Dexter's Final Cut", "ratingSource": "AudioSilo", "workId": "dexters-final-cut", "recordingId": "jeff-lindsay-2013", "author": "Jeff Lindsay", "year": "2013", "date": "2013-09-17", "narrator": "Jeff Lindsay", "runtime": 863, "synopsis": "Random House Audio", "cover": "saga/0cc2b276fc9f328b0f47.jpg", "editionKeys": ["Jeff Lindsay"]},
            {"id": "audiosilo:dexter-is-dead:jeff-lindsay-2015", "medium": "audiobook", "title": "Dexter Is Dead", "ratingSource": "AudioSilo", "workId": "dexter-is-dead", "recordingId": "jeff-lindsay-2015", "author": "Jeff Lindsay", "year": "2015", "date": "2015-07-07", "narrator": "Jeff Lindsay", "runtime": 716, "synopsis": "Random House Audio", "cover": "saga/f42d8595710492d28bb8.jpg", "editionKeys": ["Jeff Lindsay"]},
            {"id": "audiosilo:darkly-dreaming-dexter:nick-landrum-2004", "medium": "audiobook", "title": "Darkly Dreaming Dexter", "ratingSource": "AudioSilo", "workId": "darkly-dreaming-dexter", "recordingId": "nick-landrum-2004", "author": "Jeff Lindsay", "year": "2004", "date": "2004-09-29", "narrator": "Nick Landrum", "runtime": 494, "synopsis": "Recorded Books", "cover": "saga/83543e7bb932d0b50e3a.jpg", "editionKeys": ["Nick Landrum"]},
            {"id": "audiosilo:dearly-devoted-dexter:nick-landrum-2008", "medium": "audiobook", "title": "Dearly Devoted Dexter", "ratingSource": "AudioSilo", "workId": "dearly-devoted-dexter", "recordingId": "nick-landrum-2008", "author": "Jeff Lindsay", "year": "2008", "date": "2008-01-31", "narrator": "Nick Landrum", "runtime": 564, "synopsis": "Recorded Books", "cover": "saga/f81ea3651eadde2432a7.jpg", "editionKeys": ["Nick Landrum"]},
            {"id": "audiosilo:dexter-by-design:nick-landrum-2009", "medium": "audiobook", "title": "Dexter by Design", "ratingSource": "AudioSilo", "workId": "dexter-by-design", "recordingId": "nick-landrum-2009", "author": "Jeff Lindsay", "year": "2009", "date": "2009-09-08", "narrator": "Nick Landrum", "runtime": 634, "synopsis": "Recorded Books", "cover": "saga/5c3f84e4813d1decbd92.jpg", "editionKeys": ["Nick Landrum"]}
        ],
        "albums": [
            {"id": "MPREb_8QE5P1x2cav", "medium": "music", "title": "Dexter: Season 1", "ratingSource": "YouTube Music", "browseId": "MPREb_8QE5P1x2cav", "artists": ["Various Artists"], "year": "2007", "cover": "saga/083351f0ea821cba0c1d.jpg"},
            {"id": "MPREb_gxETb363h67", "medium": "music", "title": "Dexter Season 6", "ratingSource": "YouTube Music", "browseId": "MPREb_gxETb363h67", "artists": ["Various Artists"], "year": "2012", "cover": "saga/d1c9129a316a341a9c07.jpg"},
            {"id": "MPREb_xYJF38JJs56", "medium": "music", "title": "Dexter: New Blood (Original Series Score)", "ratingSource": "YouTube Music", "browseId": "MPREb_xYJF38JJs56", "artists": ["Pat Irwin"], "year": "2022", "cover": "saga/61fe5623e9cc65a6fb79.jpg"},
            {"id": "MPREb_KAEnb7dRu4O", "medium": "music", "title": "Dexter: Resurrection, Vol. 1 (Original Series Soundtrack)", "ratingSource": "YouTube Music", "browseId": "MPREb_KAEnb7dRu4O", "artists": ["Pat Irwin"], "year": "2026", "cover": "saga/72a775d87e6d80fff421.jpg"}
        ],
        "shelves": [
            {
                "key": "screen-prequel",
                "title": "Prequel",
                "items": [
                    {"id": "tt32252772:1", "medium": "screen", "title": "Dexter: Original Sin · Season 1", "ratingSource": "Cinemeta", "seriesId": "tt32252772", "type": "series", "requestedSeason": 1, "cover": "saga/610f7fad1c6ff156232d.jpg", "releaseInfo": "2024", "synopsis": "A young Dexter Morgan transitions into an avenging serial killer."}
                ],
                "square": false
            },
            {
                "key": "screen-companions",
                "title": "Companion shows",
                "items": [
                    {"id": "tt2820528", "medium": "screen", "title": "Dexter: The Dark Defender", "ratingSource": "Cinemeta", "seriesId": "tt2820528", "type": "series", "cover": "saga/8eba6ca52522de2d7a98.jpg", "releaseInfo": "2007", "synopsis": "A highly stylized web-series dedicated to the victims of the popular TV Series main hero Dexter Morgan, a serial killer of serial killers. Done in the style similar to comic books."},
                    {"id": "tt35429558", "medium": "screen", "title": "Dexter: Final Cut", "ratingSource": "Cinemeta", "seriesId": "tt35429558", "type": "series", "cover": "https://images.metahub.space/poster/medium/tt35429558/img", "releaseInfo": "2024", "synopsis": "The official after show for Dexter: Original Sin."},
                    {"id": "tt35513085", "medium": "screen", "title": "Dexter's Kill Room", "ratingSource": "Cinemeta", "seriesId": "tt35513085", "type": "series", "cover": "https://images.metahub.space/poster/medium/tt35513085/img", "releaseInfo": "2024", "synopsis": "Welcome to Dexter's Kill Room, where the knives are sharp, and the commentary's even sharper. Get ready for shocking twists, hilarious reactions, and behind-the-scenes secrets you won't want to miss."}
                ],
                "square": false
            },
            {
                "key": "comics",
                "title": "Comics",
                "items": [
                    {"id": "gcd:75235", "medium": "comic", "title": "Dexter", "ratingSource": "Grand Comics Database", "gcdId": 75235, "issueIds": [{"id": "1124955", "title": "Dexter #1"}, {"id": "1137638", "title": "Dexter #2"}, {"id": "1140380", "title": "Dexter #3"}, {"id": "1145555", "title": "Dexter #4"}, {"id": "1161266", "title": "Dexter #5"}], "catalogueUrl": "https://www.comics.org/series/75235/", "cover": "saga/9e3b8909fe55eabff78f.jpg"},
                    {"id": "gcd:79114", "medium": "comic", "title": "Dexter Down Under", "ratingSource": "Grand Comics Database", "gcdId": 79114, "issueIds": [{"id": "1180324", "title": "Dexter Down Under #1"}, {"id": "1189793", "title": "Dexter Down Under #2"}, {"id": "1198570", "title": "Dexter Down Under #3"}, {"id": "1208434", "title": "Dexter Down Under #4"}, {"id": "1216261", "title": "Dexter Down Under #5"}], "catalogueUrl": "https://www.comics.org/series/79114/", "cover": "saga/d916314b792c2aa1426e.jpg"}
                ],
                "square": false
            },
            {
                "key": "score-releases",
                "title": "Additional scores",
                "items": [
                    {"id": "MPREb_TEX2udedmaS", "medium": "music", "title": "Draw the Circle (From \"Dexter,\" Season 7, Ep. 6: \"Do the Wrong Thing\")", "ratingSource": "YouTube Music", "browseId": "MPREb_TEX2udedmaS", "artists": [], "year": "2014", "cover": "saga/79a3074421dc9bacff06.jpg"}
                ],
                "square": true
            },
            {
                "key": "songs",
                "title": "Songs & recordings",
                "items": [
                    {"id": "KWnhuDZMkuc", "medium": "music", "title": "Dexter Main Title", "ratingSource": "YouTube Music", "videoId": "KWnhuDZMkuc", "artists": [], "year": "2007", "cover": "https://i.ytimg.com/vi/KWnhuDZMkuc/hqdefault.jpg"},
                    {"id": "76RD456vU7I", "medium": "music", "title": "Dexter Main Title (Remix)", "ratingSource": "YouTube Music", "videoId": "76RD456vU7I", "artists": [], "year": "2007", "cover": "https://i.ytimg.com/vi/76RD456vU7I/hqdefault.jpg"},
                    {"id": "4yMX84KyfKM", "medium": "music", "title": "Blood Theme", "ratingSource": "YouTube Music", "videoId": "4yMX84KyfKM", "artists": [], "year": "2007", "cover": "https://i.ytimg.com/vi/4yMX84KyfKM/hqdefault.jpg"},
                    {"id": "MvB89DjM7k8", "medium": "music", "title": "Blood Theme Variations", "ratingSource": "YouTube Music", "videoId": "MvB89DjM7k8", "artists": [], "year": "2012", "cover": "https://i.ytimg.com/vi/MvB89DjM7k8/hqdefault.jpg"},
                    {"id": "StMTBpPIgrg", "medium": "music", "title": "Blood Theme (Alaska In Winter Remix)", "ratingSource": "YouTube Music", "videoId": "StMTBpPIgrg", "artists": [], "year": "2012", "cover": "https://i.ytimg.com/vi/StMTBpPIgrg/hqdefault.jpg"},
                    {"id": "5atZk-a5jBk", "medium": "music", "title": "Tonight's the Night (The Ice Truckers)", "ratingSource": "YouTube Music", "videoId": "5atZk-a5jBk", "artists": [], "year": "2012", "cover": "https://i.ytimg.com/vi/5atZk-a5jBk/hqdefault.jpg"},
                    {"id": "lTPdLyhchZo", "medium": "music", "title": "Blood Theme (Resurrection, Vol. 1)", "ratingSource": "YouTube Music", "videoId": "lTPdLyhchZo", "artists": [], "year": "2026", "cover": "https://i.ytimg.com/vi/lTPdLyhchZo/hqdefault.jpg"}
                ],
                "square": true
            }
        ],
        "gallery": [
            {"title": "Dexter", "cover": "saga/0da1e070e1f221065a1c.jpg"},
            {"title": "Dexter: New Blood", "cover": "saga/267f6f8b49e0ede4c8a9.jpg"},
            {"title": "Dexter: Original Sin", "cover": "saga/55c37d2c171109f7de78.jpg"},
            {"title": "Dexter: Resurrection", "cover": "saga/ffd4e705c0029fc71ac0.jpg"}
        ],
        "editions": [
            {"key": "Jeff Lindsay", "name": "Jeff Lindsay", "label": "", "portrait": "saga/f4c02ae7072d1a2cb038.jpg"},
            {"key": "Nick Landrum", "name": "Nick Landrum", "label": "", "portrait": "saga/83543e7bb932d0b50e3a.jpg"}
        ],
        "facts": [
            {"label": "Creator", "value": "Jeff Lindsay"},
            {"label": "Books", "value": "8"},
            {"label": "Screen titles", "value": "4"},
            {"label": "Audio recordings", "value": "11"}
        ],
        "feature": {
            "title": "Dexter: Resurrection · Season 2",
            "trailer": "nTOf1FIsBcs",
            "cover": "https://images.metahub.space/background/medium/tt33043892/img",
            "credit": "Paramount+"
        }
    },
    "Slow Horses": {
        "title": "Slow Horses",
        "summary": "Explore the first six seasons of Slow Horses, then follow the Slough House novels in reading order.",
        "order": ["films", "soundtracks", "novels", "audiobooks", "beyond", "featured", "gallery", "information"],
        "screenLabel": "TV Shows",
        "bookGroups": [
            {
                "title": "The Slough House novels",
                "items": [
                    {"id": "486493534", "medium": "book", "title": "Slow Horses", "ratingSource": "Apple Books", "author": "Mick Herron", "year": "2010", "cover": "saga/b79003f4bca4f21d524f.jpg"},
                    {"id": "534961973", "medium": "book", "title": "Dead Lions", "ratingSource": "Apple Books", "author": "Mick Herron", "year": "2013", "cover": "saga/dace87b3602543b4922b.jpg"},
                    {"id": "989623008", "medium": "book", "title": "Real Tigers", "ratingSource": "Apple Books", "author": "Mick Herron", "year": "2016", "cover": "saga/20cf61eb76a49ca8d247.jpg"},
                    {"id": "1132961708", "medium": "book", "title": "Spook Street", "ratingSource": "Apple Books", "author": "Mick Herron", "year": "2017", "cover": "saga/fa9c2f353c98bfbc5343.jpg"},
                    {"id": "1299518809", "medium": "book", "title": "London Rules", "ratingSource": "Apple Books", "author": "Mick Herron", "year": "2018", "cover": "saga/051bbde22671549ba1ee.jpg"},
                    {"id": "1436428012", "medium": "book", "title": "Joe Country", "ratingSource": "Apple Books", "author": "Mick Herron", "year": "2019", "cover": "saga/06e317e9a88554501fdf.jpg"},
                    {"id": "1512660332", "medium": "book", "title": "Slough House", "ratingSource": "Apple Books", "author": "Mick Herron", "year": "2021", "cover": "saga/95fbc673474b9e526752.jpg"},
                    {"id": "1565703023", "medium": "book", "title": "Bad Actors", "ratingSource": "Apple Books", "author": "Mick Herron", "year": "2022", "cover": "saga/b37834c4e008327edfa4.jpg"},
                    {"id": "6739274159", "medium": "book", "title": "Clown Town", "ratingSource": "Apple Books", "author": "Mick Herron", "year": "2025", "cover": "saga/a46a4ce6ae0e9c169f6d.jpg"}
                ]
            }
        ],
        "screenGroups": [
            {
                "title": "Slow Horses",
                "items": [
                    {"id": "tt5875444:1", "medium": "screen", "title": "Slow Horses · Season 1", "ratingSource": "Cinemeta", "seriesId": "tt5875444", "type": "series", "requestedSeason": 1, "cover": "saga/d4a51d103e463d82d29a.jpg", "releaseInfo": "2022", "synopsis": "Slow Horses · Season 1"},
                    {"id": "tt5875444:2", "medium": "screen", "title": "Slow Horses · Season 2", "ratingSource": "Cinemeta", "seriesId": "tt5875444", "type": "series", "requestedSeason": 2, "cover": "saga/4dfe28ab353a1b01c310.jpg", "releaseInfo": "2022", "synopsis": "Slow Horses · Season 2"},
                    {"id": "tt5875444:3", "medium": "screen", "title": "Slow Horses · Season 3", "ratingSource": "Cinemeta", "seriesId": "tt5875444", "type": "series", "requestedSeason": 3, "cover": "saga/40a971992011904187f7.jpg", "releaseInfo": "2023", "synopsis": "Slow Horses · Season 3"},
                    {"id": "tt5875444:4", "medium": "screen", "title": "Slow Horses · Season 4", "ratingSource": "Cinemeta", "seriesId": "tt5875444", "type": "series", "requestedSeason": 4, "cover": "saga/abd0eb59f95ae44a04a9.jpg", "releaseInfo": "2024", "synopsis": "Slow Horses · Season 4"},
                    {"id": "tt5875444:5", "medium": "screen", "title": "Slow Horses · Season 5", "ratingSource": "Cinemeta", "seriesId": "tt5875444", "type": "series", "requestedSeason": 5, "cover": "saga/9072acf94f16143480ec.jpg", "releaseInfo": "2025", "synopsis": "Slow Horses · Season 5"},
                    {"id": "tt5875444:6", "medium": "screen", "title": "Slow Horses · Season 6", "ratingSource": "Cinemeta", "seriesId": "tt5875444", "type": "series", "requestedSeason": 6, "cover": "saga/7e1e90f815d3bcbab723.jpg", "releaseInfo": "2026", "synopsis": "Slow Horses · Season 6"}
                ]
            }
        ],
        "recordings": [
            {"id": "audiosilo:slow-horses:gerard-doyle-2017", "medium": "audiobook", "title": "Slow Horses", "ratingSource": "AudioSilo", "workId": "slow-horses", "recordingId": "gerard-doyle-2017", "author": "Mick Herron", "year": "2017", "date": "2017-01-24", "narrator": "Gerard Doyle", "runtime": 646, "synopsis": "Blackstone Publishing", "editionLabel": "Blackstone Publishing · 2017", "cover": "saga/9687b24cfce684dfb0ac.jpg", "editionKeys": ["Gerard Doyle · Blackstone Publishing · 2017"]},
            {"id": "audiosilo:slow-horses:sean-barrett-2025", "medium": "audiobook", "title": "Slow Horses", "ratingSource": "AudioSilo", "workId": "slow-horses", "recordingId": "sean-barrett-2025", "author": "Mick Herron", "year": "2025", "date": "2025-07-15", "narrator": "Sean Barrett", "runtime": 584, "synopsis": "Baskerville", "cover": "saga/32ad44858e007e82fe5a.jpg", "editionKeys": ["Sean Barrett"]},
            {"id": "audiosilo:slow-horses:gerard-doyle-2026", "medium": "audiobook", "title": "Slow Horses", "ratingSource": "AudioSilo", "workId": "slow-horses", "recordingId": "gerard-doyle-2026", "author": "Mick Herron", "year": "2026", "date": "2026-01-13", "narrator": "Gerard Doyle", "runtime": 730, "synopsis": "Recorded Books", "editionLabel": "Recorded Books · 2026", "cover": "saga/4a946781fe046e63c20d.jpg", "editionKeys": ["Gerard Doyle · Recorded Books · 2026"]},
            {"id": "audiosilo:dead-lions:michael-healy-2013", "medium": "audiobook", "title": "Dead Lions", "ratingSource": "AudioSilo", "workId": "dead-lions", "recordingId": "michael-healy-2013", "author": "Mick Herron", "year": "2013", "date": "2013-05-07", "narrator": "Michael Healy", "runtime": 653, "synopsis": "Blackstone Publishing", "cover": "saga/897c1cc87ac30de43f12.jpg", "editionKeys": ["Michael Healy"]},
            {"id": "audiosilo:dead-lions:sean-barrett-2014", "medium": "audiobook", "title": "Dead Lions", "ratingSource": "AudioSilo", "workId": "dead-lions", "recordingId": "sean-barrett-2014", "author": "Mick Herron", "year": "2014", "date": "2014-02-10", "narrator": "Sean Barrett", "runtime": 663, "synopsis": "Isis Publishing Ltd", "cover": "saga/afca20819f52e5268c23.jpg", "editionKeys": ["Sean Barrett"]},
            {"id": "audiosilo:dead-lions:gerard-doyle-2022", "medium": "audiobook", "title": "Dead Lions", "ratingSource": "AudioSilo", "workId": "dead-lions", "recordingId": "gerard-doyle-2022", "author": "Mick Herron", "year": "2022", "date": "2022-05-18", "narrator": "Gerard Doyle", "runtime": 685, "synopsis": "Recorded Books", "cover": "saga/00ca8ad89b4842835eee.jpg", "editionKeys": ["Gerard Doyle · Blackstone Publishing · 2017", "Gerard Doyle · Recorded Books · 2026"]},
            {"id": "audiosilo:real-tigers:gerard-doyle-2016", "medium": "audiobook", "title": "Real Tigers", "ratingSource": "AudioSilo", "workId": "real-tigers", "recordingId": "gerard-doyle-2016", "author": "Mick Herron", "year": "2016", "date": "2016-01-21", "narrator": "Gerard Doyle", "runtime": 658, "synopsis": "Recorded Books", "cover": "saga/bfc6cea617123a4ba322.jpg", "editionKeys": ["Gerard Doyle · Blackstone Publishing · 2017", "Gerard Doyle · Recorded Books · 2026"]},
            {"id": "audiosilo:real-tigers:sean-barrett-2016", "medium": "audiobook", "title": "Real Tigers", "ratingSource": "AudioSilo", "workId": "real-tigers", "recordingId": "sean-barrett-2016", "author": "Mick Herron", "year": "2016", "date": "2016-03-01", "narrator": "Sean Barrett", "runtime": 649, "synopsis": "Isis Publishing Ltd", "cover": "saga/4aa852421ee0aa50e387.jpg", "editionKeys": ["Sean Barrett"]},
            {"id": "audiosilo:spook-street:gerard-doyle-2017", "medium": "audiobook", "title": "Spook Street", "ratingSource": "AudioSilo", "workId": "spook-street", "recordingId": "gerard-doyle-2017", "author": "Mick Herron", "year": "2017", "date": "2017-02-21", "narrator": "Gerard Doyle", "runtime": 632, "synopsis": "Recorded Books", "cover": "saga/bf9fb9547dd5028ac557.jpg", "editionKeys": ["Gerard Doyle · Blackstone Publishing · 2017", "Gerard Doyle · Recorded Books · 2026"]},
            {"id": "audiosilo:spook-street:sean-barrett-2023", "medium": "audiobook", "title": "Spook Street", "ratingSource": "AudioSilo", "workId": "spook-street", "recordingId": "sean-barrett-2023", "author": "Mick Herron", "year": "2023", "date": "2023-11-23", "narrator": "Sean Barrett", "runtime": 621, "synopsis": "Baskerville", "cover": "saga/2830cca368b99a7391d1.jpg", "editionKeys": ["Sean Barrett"]},
            {"id": "audiosilo:london-rules:sean-barrett-2018", "medium": "audiobook", "title": "London Rules", "ratingSource": "AudioSilo", "workId": "london-rules", "recordingId": "sean-barrett-2018", "author": "Mick Herron", "year": "2018", "date": "2018-02-01", "narrator": "Sean Barrett", "runtime": 657, "synopsis": "Baskerville", "cover": "saga/942b036fe6ab55ea93af.jpg", "editionKeys": ["Sean Barrett"]},
            {"id": "audiosilo:london-rules:gerard-doyle-2018", "medium": "audiobook", "title": "London Rules", "ratingSource": "AudioSilo", "workId": "london-rules", "recordingId": "gerard-doyle-2018", "author": "Mick Herron", "year": "2018", "date": "2018-06-13", "narrator": "Gerard Doyle", "runtime": 687, "synopsis": "Recorded Books", "cover": "saga/3acc726e8f3ace22bbb8.jpg", "editionKeys": ["Gerard Doyle · Blackstone Publishing · 2017", "Gerard Doyle · Recorded Books · 2026"]},
            {"id": "audiosilo:joe-country:gerard-doyle-2019", "medium": "audiobook", "title": "Joe Country", "ratingSource": "AudioSilo", "workId": "joe-country", "recordingId": "gerard-doyle-2019", "author": "Mick Herron", "year": "2019", "date": "2019-06-14", "narrator": "Gerard Doyle", "runtime": 694, "synopsis": "Recorded Books", "cover": "saga/ff189994b54ba34c198c.jpg", "editionKeys": ["Gerard Doyle · Blackstone Publishing · 2017", "Gerard Doyle · Recorded Books · 2026"]},
            {"id": "audiosilo:joe-country:sean-barrett-2019", "medium": "audiobook", "title": "Joe Country", "ratingSource": "AudioSilo", "workId": "joe-country", "recordingId": "sean-barrett-2019", "author": "Mick Herron", "year": "2019", "date": "2019-06-20", "narrator": "Sean Barrett", "runtime": 646, "synopsis": "Baskerville", "cover": "saga/0ff66fd6d5521af6177d.jpg", "editionKeys": ["Sean Barrett"]},
            {"id": "audiosilo:slough-house:sean-barrett-2021", "medium": "audiobook", "title": "Slough House", "ratingSource": "AudioSilo", "workId": "slough-house", "recordingId": "sean-barrett-2021", "author": "Mick Herron", "year": "2021", "date": "2021-02-04", "narrator": "Sean Barrett", "runtime": 588, "synopsis": "Baskerville", "cover": "saga/3e61c3f9b238f59542ef.jpg", "editionKeys": ["Sean Barrett"]},
            {"id": "audiosilo:slough-house:gerard-doyle-2021", "medium": "audiobook", "title": "Slough House", "ratingSource": "AudioSilo", "workId": "slough-house", "recordingId": "gerard-doyle-2021", "author": "Mick Herron", "year": "2021", "date": "2021-02-12", "narrator": "Gerard Doyle", "runtime": 613, "synopsis": "Recorded Books", "cover": "saga/a53d22e0e004ffd50ebb.jpg", "editionKeys": ["Gerard Doyle · Blackstone Publishing · 2017", "Gerard Doyle · Recorded Books · 2026"]},
            {"id": "audiosilo:bad-actors:gerard-doyle-2022", "medium": "audiobook", "title": "Bad Actors", "ratingSource": "AudioSilo", "workId": "bad-actors", "recordingId": "gerard-doyle-2022", "author": "Mick Herron", "year": "2022", "date": "2022-05-10", "narrator": "Gerard Doyle", "runtime": 651, "synopsis": "Recorded Books", "cover": "saga/78d69fde093ef8be35eb.jpg", "editionKeys": ["Gerard Doyle · Blackstone Publishing · 2017", "Gerard Doyle · Recorded Books · 2026"]},
            {"id": "audiosilo:bad-actors:sean-barrett-2022", "medium": "audiobook", "title": "Bad Actors", "ratingSource": "AudioSilo", "workId": "bad-actors", "recordingId": "sean-barrett-2022", "author": "Mick Herron", "year": "2022", "date": "2022-05-12", "narrator": "Sean Barrett", "runtime": 628, "synopsis": "Baskerville", "cover": "saga/dc45f8ebce3a0c1fc3cb.jpg", "editionKeys": ["Sean Barrett"]},
            {"id": "audiosilo:clown-town:gerard-doyle-2025", "medium": "audiobook", "title": "Clown Town", "ratingSource": "AudioSilo", "workId": "clown-town", "recordingId": "gerard-doyle-2025", "author": "Mick Herron", "year": "2025", "date": "2025-09-09", "narrator": "Gerard Doyle", "runtime": 724, "synopsis": "Recorded Books", "cover": "saga/9656ed885f43ffbe1efd.jpg", "editionKeys": ["Gerard Doyle · Blackstone Publishing · 2017", "Gerard Doyle · Recorded Books · 2026"]},
            {"id": "audiosilo:clown-town:sean-barrett-2025", "medium": "audiobook", "title": "Clown Town", "ratingSource": "AudioSilo", "workId": "clown-town", "recordingId": "sean-barrett-2025", "author": "Mick Herron", "year": "2025", "date": "2025-09-11", "narrator": "Sean Barrett", "runtime": 726, "synopsis": "Baskerville", "cover": "saga/b5a2e584add7156a3100.jpg", "editionKeys": ["Sean Barrett"]},
            {"id": "audiosilo:the-list-mick-herron:gerard-doyle-2019", "medium": "audiobook", "title": "The List", "ratingSource": "AudioSilo", "workId": "the-list-mick-herron", "recordingId": "gerard-doyle-2019", "author": "Mick Herron", "year": "2019", "date": "2019-07-12", "narrator": "Gerard Doyle", "runtime": 113, "synopsis": "Recorded Books", "cover": "saga/28d1b0e0efe9851354a1.jpg", "editionKeys": ["Gerard Doyle · Blackstone Publishing · 2017", "Gerard Doyle · Recorded Books · 2026"]},
            {"id": "audiosilo:the-list-mick-herron:sean-barrett-2023", "medium": "audiobook", "title": "The List", "ratingSource": "AudioSilo", "workId": "the-list-mick-herron", "recordingId": "sean-barrett-2023", "author": "Mick Herron", "year": "2023", "date": "2023-11-28", "narrator": "Sean Barrett", "runtime": 113, "synopsis": "Baskerville", "cover": "saga/18e9f5937695d0e31be4.jpg", "editionKeys": ["Sean Barrett"]},
            {"id": "audiosilo:the-drop-mick-herron:sean-barrett-2018", "medium": "audiobook", "title": "The Drop", "ratingSource": "AudioSilo", "workId": "the-drop-mick-herron", "recordingId": "sean-barrett-2018", "author": "Mick Herron", "year": "2018", "date": "2018-11-01", "narrator": "Sean Barrett", "runtime": 121, "synopsis": "Baskerville", "cover": "saga/cb8051374684a438feb6.jpg", "editionKeys": ["Sean Barrett"]},
            {"id": "audiosilo:the-marylebone-drop:gerard-doyle-2019", "medium": "audiobook", "title": "The Drop", "ratingSource": "AudioSilo", "workId": "the-marylebone-drop", "recordingId": "gerard-doyle-2019", "author": "Mick Herron", "year": "2019", "date": "2019-06-04", "narrator": "Gerard Doyle", "runtime": 128, "synopsis": "Recorded Books", "cover": "saga/d1eda1de818acbb6fa13.jpg", "editionKeys": ["Gerard Doyle · Blackstone Publishing · 2017", "Gerard Doyle · Recorded Books · 2026"]},
            {"id": "audiosilo:the-catch-mick-herron:sean-barrett-2020", "medium": "audiobook", "title": "The Catch", "ratingSource": "AudioSilo", "workId": "the-catch-mick-herron", "recordingId": "sean-barrett-2020", "author": "Mick Herron", "year": "2020", "date": "2020-01-09", "narrator": "Sean Barrett", "runtime": 120, "synopsis": "Baskerville", "cover": "saga/3c009014124ec0749aa8.jpg", "editionKeys": ["Sean Barrett"]},
            {"id": "audiosilo:the-catch-mick-herron:gerard-doyle-2020", "medium": "audiobook", "title": "The Catch", "ratingSource": "AudioSilo", "workId": "the-catch-mick-herron", "recordingId": "gerard-doyle-2020", "author": "Mick Herron", "year": "2020", "date": "2020-02-06", "narrator": "Gerard Doyle", "runtime": 129, "synopsis": "Recorded Books", "cover": "saga/df18608a727b7e1137e4.jpg", "editionKeys": ["Gerard Doyle · Blackstone Publishing · 2017", "Gerard Doyle · Recorded Books · 2026"]},
            {"id": "audiosilo:standing-by-the-wall:sean-barrett-2022", "medium": "audiobook", "title": "Standing by the Wall", "ratingSource": "AudioSilo", "workId": "standing-by-the-wall", "recordingId": "sean-barrett-2022", "author": "Mick Herron", "year": "2022", "date": "2022-11-03", "narrator": "Sean Barrett", "runtime": 66, "synopsis": "Baskerville", "cover": "saga/c812b4993f71fa392c7f.jpg", "editionKeys": ["Sean Barrett"]},
            {"id": "audiosilo:standing-by-the-wall:gerard-doyle-2023", "medium": "audiobook", "title": "Standing by the Wall: The Collected Slough House Novellas", "ratingSource": "AudioSilo", "workId": "standing-by-the-wall", "recordingId": "gerard-doyle-2023", "author": "Mick Herron", "year": "2023", "date": "2023-01-17", "narrator": "Gerard Doyle", "runtime": 497, "synopsis": "Recorded Books", "cover": "saga/e3d90daaf383883b1477.jpg", "editionKeys": ["Gerard Doyle · Blackstone Publishing · 2017", "Gerard Doyle · Recorded Books · 2026"]},
            {"id": "audiosilo:reconstruction-mick-herron:gerard-doyle-2026", "medium": "audiobook", "title": "Reconstruction", "ratingSource": "AudioSilo", "workId": "reconstruction-mick-herron", "recordingId": "gerard-doyle-2026", "author": "Mick Herron", "year": "2026", "date": "2026-03-18", "narrator": "Gerard Doyle", "runtime": 733, "synopsis": "Recorded Books", "cover": "saga/01ca13c4c629453b184e.jpg", "editionKeys": ["Gerard Doyle · Blackstone Publishing · 2017", "Gerard Doyle · Recorded Books · 2026"]},
            {"id": "audiosilo:nobody-walks:gerard-doyle-2015", "medium": "audiobook", "title": "Nobody Walks", "ratingSource": "AudioSilo", "workId": "nobody-walks", "recordingId": "gerard-doyle-2015", "author": "Mick Herron", "year": "2015", "date": "2015-02-17", "narrator": "Gerard Doyle", "runtime": 452, "synopsis": "Recorded Books", "cover": "saga/de411657bf5710a87a30.jpg", "editionKeys": ["Gerard Doyle · Blackstone Publishing · 2017", "Gerard Doyle · Recorded Books · 2026"]},
            {"id": "audiosilo:the-secret-hours:gerard-doyle-2023", "medium": "audiobook", "title": "The Secret Hours", "ratingSource": "AudioSilo", "workId": "the-secret-hours", "recordingId": "gerard-doyle-2023", "author": "Mick Herron", "year": "2023", "date": "2023-09-12", "narrator": "Gerard Doyle", "runtime": 768, "synopsis": "Recorded Books", "cover": "saga/5fdf29e885976882e17f.jpg", "editionKeys": ["Gerard Doyle · Blackstone Publishing · 2017", "Gerard Doyle · Recorded Books · 2026"]}
        ],
        "albums": [
            {"id": "MPREb_jPJ7Zg8S6t5", "medium": "music", "title": "Slow Horses: Season 1 (ATV+ Original Series Soundtrack)", "ratingSource": "YouTube Music", "browseId": "MPREb_jPJ7Zg8S6t5", "artists": ["Daniel Pemberton"], "year": "2022", "cover": "saga/638e9fda34699c4c6eee.jpg"},
            {"id": "MPREb_ivNnFCaBotr", "medium": "music", "title": "Slow Horses: Season 2 (Apple TV+ Original Series Soundtrack)", "ratingSource": "YouTube Music", "browseId": "MPREb_ivNnFCaBotr", "artists": ["Daniel Pemberton & Toydrum"], "year": "2023", "cover": "saga/b1189d727dffac8dd7e0.jpg"},
            {"id": "MPREb_Qw0BgKnWBld", "medium": "music", "title": "Slow Horses: Seasons 3 & 4 (Apple TV+ Original Series Soundtrack)", "ratingSource": "YouTube Music", "browseId": "MPREb_Qw0BgKnWBld", "artists": ["Daniel Pemberton & Toydrum"], "year": "2024", "cover": "saga/e4edede8d2750ae63379.jpg"},
            {"id": "_gcDSD1c3So", "medium": "music", "title": "Strange Game", "ratingSource": "YouTube Music", "videoId": "_gcDSD1c3So", "artists": [], "year": "2022", "cover": "https://i.ytimg.com/vi/_gcDSD1c3So/hqdefault.jpg"}
        ],
        "shelves": [
            {
                "key": "books-0",
                "title": "Short fiction & collections",
                "items": [
                    {"id": "946779333", "medium": "book", "title": "The List: A Novella", "ratingSource": "Apple Books", "author": "Mick Herron", "year": "2015", "cover": "saga/546877610254bc55d370.jpg"},
                    {"id": "1384277840", "medium": "book", "title": "The Drop / The Marylebone Drop", "ratingSource": "Apple Books", "author": "Mick Herron", "year": "2018", "cover": "saga/0c7a85d8c2231f771c69.jpg"},
                    {"id": "1484298253", "medium": "book", "title": "The Catch: A Novella", "ratingSource": "Apple Books", "author": "Mick Herron", "year": "2020", "cover": "saga/b5024d305d1078f8cd62.jpg"},
                    {"id": "6443415031", "medium": "book", "title": "Standing by the Wall: A Slough House Interlude", "ratingSource": "Apple Books", "author": "Mick Herron", "year": "2022", "cover": "saga/33f1e56aa9dbb0b731bb.jpg"},
                    {"id": "6443129009", "medium": "book", "title": "Standing by the Wall: The Collected Slough House Novellas", "ratingSource": "Apple Books", "author": "Mick Herron", "year": "2022", "synopsis": "Also published in the UK as Watch the Quiet Snow. Both collections contain the same five novellas.", "cover": "saga/aa3e9af432889e05f04b.jpg"},
                    {"id": "1557163307", "medium": "book", "title": "Dolphin Junction: Stories", "ratingSource": "Apple Books", "author": "Mick Herron", "year": "2021", "cover": "saga/1f5ab8dbc6087dc49c01.jpg"},
                    {"id": "6618141582", "medium": "book", "title": "The Slough House Thrillers Books 1-9", "ratingSource": "Apple Books", "author": "Mick Herron", "year": "2025", "cover": "saga/cb5a9c022c9bfe3b7bdf.jpg"}
                ],
                "square": false
            },
            {
                "key": "books-1",
                "title": "Connected intelligence files",
                "items": [
                    {"id": "486480209", "medium": "book", "title": "Reconstruction", "ratingSource": "Apple Books", "author": "Mick Herron", "year": "2008", "cover": "saga/8960637305d0b020321a.jpg"},
                    {"id": "912167661", "medium": "book", "title": "Nobody Walks", "ratingSource": "Apple Books", "author": "Mick Herron", "year": "2015", "cover": "saga/4e6fc8910e5b265d85e3.jpg"},
                    {"id": "6445130876", "medium": "book", "title": "The Secret Hours", "ratingSource": "Apple Books", "author": "Mick Herron", "year": "2023", "cover": "saga/8fa543b5e5918dcb7e1f.jpg"}
                ],
                "square": false
            },
            {
                "key": "oxford-books",
                "title": "Oxford novels & collections",
                "items": [
                    {"id": "486493512", "medium": "book", "title": "Down Cemetery Road", "ratingSource": "Apple Books", "author": "Mick Herron", "year": "2009", "cover": "saga/e0210192b3b287a70c5d.jpg", "synopsis": "From the New York Times bestselling author of Slow Horses and now an Original Series from Apple TV starring Emma Thompson and Ruth Wilson.Diamond Dagger winner Mick Herron's debut novel introduces Sarah Tucker, whose search for a missing child unravels a murderous conspiracy.This deluxe edition of a modern classic includes a foreword by Emma Thompson and discussion questions for book clubs.It’s an evening like any other when an explosion rips through the leafy Oxford suburb Sarah Tucker calls home. In the aftermath, a house now stands devastated, with two adults dead and a young girl missing.Frustrated by the police, who seem more interested in keeping the neighbors from rubbernecking than in searching for the missing child, Sarah becomes obsessed with finding her, and enlists the help of Oxford private investigator Zoë Boehm. But their search reveals more secrets than answers. As Zoë and Sarah draw closer to the truth, they are caught in a web of conspiracy and come up against government forces, cold-blooded mercenaries and vengeful loners.Down Cemetery Road, the first book in the Zoë Boehm series, is CWA Diamond Dagger winner Mick Herron’s debut novel."},
                    {"id": "486490338", "medium": "book", "title": "The Last Voice You Hear", "ratingSource": "Apple Books", "author": "Mick Herron", "year": "2009", "cover": "saga/d50ecc58fbdb3997457b.jpg", "synopsis": "By the New York Times bestselling author of Slow HorsesThe hunter becomes the hunted in the thrilling follow-up to Down Cemetery Road, now an Apple Original series. After narrowly escaping an attempt on her life, Oxford private investigator Zoë Boehm is determined to keep a low profile. So when Caroline Daniels takes a fatal fall in front of a train and her boyfriend fails to turn up at the funeral, Zoë turns down the case—despite the insistence of Caroline’s boss, who is convinced it was foul play. Then, a local teen boy plunges from the top of a London tower block and dies in disturbingly similar circumstances, and Zoë has no option but to follow the evidence.With the help of her close friend Sarah Tucker, Zoë attempts to track down Caroline’s boyfriend, who seems to have vanished without a trace. As her search uncovers dangerous threads, including police corruption and a potential serial killer at work, she begins to suspect she’s being watched. Has the killer found her first—and if he has, will that make her the next victim?"},
                    {"id": "486486676", "medium": "book", "title": "Why We Die", "ratingSource": "Apple Books", "author": "Mick Herron", "year": "2009", "cover": "saga/0211e72d2d10b9807bdc.jpg", "synopsis": "By the New York Times bestselling author of Slow HorsesA straightforward jewelry store robbery turns out to be anything but in the third installment in the Zoë Boehm thrillers—from the author of Down Cemetery Road, now an Apple Original series.Oxford Private Investigator Zoë Boehm has creditors on her tail and debts to pay—which is why she agrees to solve a simple local robbery in exchange for a big reward. As she tracks down the thieves on behalf of the shop’s owner, her investigation leads her to a strange cast of characters—including a suicidal widower, a disgraced cop, and an abused wife—and she begins to suspect that the case goes much deeper than the jewelry shop’s proprietor led her to believe. As the case turns lethal, and Zoë faces a web of dangerous criminals and deadlier secrets, she will learn firsthand that some debts can only be paid in blood."},
                    {"id": "486493479", "medium": "book", "title": "Smoke and Whispers", "ratingSource": "Apple Books", "author": "Mick Herron", "year": "2009", "cover": "saga/6530a8f152c9a0a41ce7.jpg", "synopsis": "By the New York Times bestselling author of Slow HorsesOxford private detective Zoë Boehm turns up dead in Newcastle, launching her friend Sarah Tucker into an investigation with several leads but no one she can trust. The thrilling fourth installment in the series that begins with Down Cemetery Road, now an Apple Original series.When a body is hauled from the River Tyne, Sarah Tucker heads to Newcastle for a closer look. She identifies the dead woman as private detective Zoë Boehm, but putting a name to the corpse only raises further questions. Did Zoë kill herself, or did one of her old cases come back to haunt her? Why was she wearing the jacket a murderer had stolen years before? And what’s brought Sarah’s former sparring partner Gerard Inchon to the same broken-down hotel where she’s staying? Coincidence is an excuse that soon appears pretty unconvincing. Sarah can’t leave until she’s found the answers to her questions, however dangerous they might turn out to be."},
                    {"id": "6736519953", "medium": "book", "title": "Zoë Boehm Thrillers Books 1–4", "ratingSource": "Apple Books", "author": "Mick Herron", "year": "2025", "cover": "saga/dbc3517128b55b9b0361.jpg"}
                ],
                "square": false
            },
            {
                "key": "oxford-audio",
                "title": "Oxford audiobooks",
                "items": [
                    {"id": "audiosilo:down-cemetery-road:anna-bentinck-2011", "medium": "audiobook", "title": "Down Cemetery Road", "ratingSource": "AudioSilo", "workId": "down-cemetery-road", "recordingId": "anna-bentinck-2011", "author": "Mick Herron", "date": "2011-03-29", "publisher": "Isis Publishing Ltd", "narrator": "Anna Bentinck", "runtime": 808, "cover": "https://m.media-amazon.com/images/I/81CupGPAy-L.jpg"},
                    {"id": "audiosilo:down-cemetery-road:julia-franklin-2020", "medium": "audiobook", "title": "Down Cemetery Road", "ratingSource": "AudioSilo", "workId": "down-cemetery-road", "recordingId": "julia-franklin-2020", "author": "Mick Herron", "date": "2020-08-01", "publisher": "Isis Publishing Ltd", "narrator": "Julia Franklin", "runtime": 826, "cover": "https://m.media-amazon.com/images/I/815Waw62H5L.jpg"},
                    {"id": "audiosilo:smoke-and-whispers:anna-bentinck-2009", "medium": "audiobook", "title": "Smoke and Whispers", "ratingSource": "AudioSilo", "workId": "smoke-and-whispers", "recordingId": "anna-bentinck-2009", "author": "Mick Herron", "date": "2009-08-19", "publisher": "ISIS Audio Books", "narrator": "Anna Bentinck", "runtime": 606, "cover": "https://m.media-amazon.com/images/I/81rFYgExsXL.jpg"},
                    {"id": "audiosilo:smoke-and-whispers:julia-franklin-2020", "medium": "audiobook", "title": "Smoke and Whispers", "ratingSource": "AudioSilo", "workId": "smoke-and-whispers", "recordingId": "julia-franklin-2020", "author": "Mick Herron", "date": "2020-08-01", "publisher": "Isis Publishing Ltd", "narrator": "Julia Franklin", "runtime": 547, "cover": "https://m.media-amazon.com/images/I/81Q+7YY8xnL.jpg"},
                    {"id": "audiosilo:the-last-voice-you-hear:anna-bentinck-2016", "medium": "audiobook", "title": "The Last Voice You Hear", "ratingSource": "AudioSilo", "workId": "the-last-voice-you-hear", "recordingId": "anna-bentinck-2016", "author": "Mick Herron", "date": "2016-07-27", "publisher": "Isis Publishing Ltd", "narrator": "Anna Bentinck", "runtime": 658, "cover": "https://m.media-amazon.com/images/I/71OqIjJh2kL.jpg"},
                    {"id": "audiosilo:why-we-die-mick-herron:alix-dunmore-2025", "medium": "audiobook", "title": "Why We Die", "ratingSource": "AudioSilo", "workId": "why-we-die-mick-herron", "recordingId": "alix-dunmore-2025", "author": "Mick Herron", "date": "2025-09-16", "publisher": "Recorded Books", "narrator": "Alix Dunmore", "runtime": 602, "cover": "https://m.media-amazon.com/images/I/91sa+skSUtL.jpg"},
                    {"id": "audiosilo:why-we-die-mick-herron:anna-bentinck-2011", "medium": "audiobook", "title": "Why We Die", "ratingSource": "AudioSilo", "workId": "why-we-die-mick-herron", "recordingId": "anna-bentinck-2011", "author": "Mick Herron", "date": "2011-01-24", "publisher": "Isis Publishing Ltd", "narrator": "Anna Bentinck", "runtime": 715, "cover": "https://m.media-amazon.com/images/I/91UdoPd7cUL.jpg"},
                    {"id": "audiosilo:why-we-die-mick-herron:julia-franklin-2020", "medium": "audiobook", "title": "Why We Die", "ratingSource": "AudioSilo", "workId": "why-we-die-mick-herron", "recordingId": "julia-franklin-2020", "author": "Mick Herron", "date": "2020-08-01", "publisher": "Isis Publishing Ltd", "narrator": "Julia Franklin", "runtime": 682, "cover": "https://m.media-amazon.com/images/I/91uLn1n2PiL.jpg"}
                ],
                "square": true
            },
            {
                "key": "oxford-tv",
                "title": "Oxford on screen",
                "items": [
                    {"id": "tt32132630:1", "medium": "screen", "title": "Down Cemetery Road", "ratingSource": "Cinemeta", "seriesId": "tt32132630", "type": "series", "requestedSeason": 1, "cover": "https://images.metahub.space/poster/medium/tt32132630/img"}
                ],
                "square": false
            },
            {
                "key": "oxford-scores",
                "title": "Oxford soundtrack",
                "items": [
                    {"id": "MPREb_cfCCbsWl0A6", "medium": "music", "title": "Down Cemetery Road: Season 1 (Apple Original Series Soundtrack)", "ratingSource": "YouTube Music", "browseId": "MPREb_cfCCbsWl0A6", "artists": [], "year": "2025", "cover": "saga/31e20c6b2109e122e27f.jpg"},
                    {"id": "CEsH33b0_ys", "medium": "music", "title": "Woman's Touch — Down Cemetery Road opening title sequence", "ratingSource": "YouTube Music", "videoId": "CEsH33b0_ys", "artists": [], "year": "2025", "cover": "https://i.ytimg.com/vi/CEsH33b0_ys/hqdefault.jpg"}
                ],
                "square": true
            },
            {
                "key": "other-editions",
                "title": "Other editions",
                "items": [
                    {"id": "6758462894", "medium": "book", "title": "Watch the Quiet Snow: The Slough House Novellas", "ratingSource": "Apple Books", "author": "Mick Herron", "year": "2026", "cover": "saga/9b4fbc2c3bd4809dda77.jpg"}
                ],
                "square": false
            },
            {
                "key": "songs",
                "title": "Songs & recordings",
                "items": [
                    {"id": "tegw25qqbAs", "medium": "music", "title": "Strange Game", "ratingSource": "YouTube Music", "videoId": "tegw25qqbAs", "artists": [], "year": "2022", "cover": "https://i.ytimg.com/vi/tegw25qqbAs/hqdefault.jpg"},
                    {"id": "mmuW6XCvBcw", "medium": "music", "title": "Slough House (Strange Game)", "ratingSource": "YouTube Music", "videoId": "mmuW6XCvBcw", "artists": [], "year": "2022", "cover": "https://i.ytimg.com/vi/mmuW6XCvBcw/hqdefault.jpg"}
                ],
                "square": true
            }
        ],
        "gallery": [
            {"title": "Slow Horses", "cover": "saga/fc2f9fcb5b128f0a805a.jpg"}
        ],
        "editions": [
            {"key": "Gerard Doyle · Blackstone Publishing · 2017", "name": "Gerard Doyle", "label": "Blackstone Publishing · 2017", "portrait": "saga/9f8b9c1c97b88beeee88.jpg"},
            {"key": "Gerard Doyle · Recorded Books · 2026", "name": "Gerard Doyle", "label": "Recorded Books · 2026", "portrait": "saga/9f8b9c1c97b88beeee88.jpg"},
            {"key": "Sean Barrett", "name": "Sean Barrett", "label": "", "portrait": "saga/32ad44858e007e82fe5a.jpg"},
            {"key": "Michael Healy", "name": "Michael Healy", "label": "", "portrait": "saga/897c1cc87ac30de43f12.jpg"}
        ],
        "facts": [
            {"label": "Creator", "value": "Mick Herron"},
            {"label": "Books", "value": "19"},
            {"label": "Screen titles", "value": "1"},
            {"label": "Audio recordings", "value": "39"}
        ],
        "feature": {
            "title": "Slow Horses · Season 6",
            "trailer": "mZbJxpYHLuI",
            "cover": "https://images.metahub.space/background/medium/tt5875444/img",
            "credit": "Apple TV"
        }
    },
    "Percy Jackson": {
        "title": "Percy Jackson",
        "summary": "The Greek gods never left. Percy Jackson finds their world hiding in ours, from Camp Half-Blood to Olympus. The shelves follow Riordan’s series; the films and television adaptations have a cinema wall of their own.",
        "order": ["novels", "films", "audiobooks", "soundtracks", "beyond", "featured", "gallery", "information"],
        "screenLabel": "Films & TV",
        "bookGroups": [
            {
                "title": "Percy Jackson and the Olympians",
                "items": [
                    {"id": "365824737", "medium": "book", "title": "The Lightning Thief", "ratingSource": "Apple Books", "author": "Rick Riordan", "year": "2009", "synopsis": "Apple Books ebook edition · 2009-05-02.", "cover": "saga/bd881f0120d6186e29ba.jpg"},
                    {"id": "365824750", "medium": "book", "title": "The Sea of Monsters", "ratingSource": "Apple Books", "author": "Rick Riordan", "year": "2009", "synopsis": "Apple Books ebook edition · 2009-05-02.", "cover": "saga/65a3e71e3ea9d0f979f1.jpg"},
                    {"id": "365824741", "medium": "book", "title": "The Titan's Curse", "ratingSource": "Apple Books", "author": "Rick Riordan", "year": "2009", "synopsis": "Apple Books ebook edition · 2009-05-02.", "cover": "saga/fc78506ec947ab421dc9.jpg"},
                    {"id": "365824753", "medium": "book", "title": "The Battle of the Labyrinth", "ratingSource": "Apple Books", "author": "Rick Riordan", "year": "2009", "synopsis": "Apple Books ebook edition · 2009-05-02.", "cover": "saga/05aaad1544f28af3c6d0.jpg"},
                    {"id": "365824744", "medium": "book", "title": "The Last Olympian", "ratingSource": "Apple Books", "author": "Rick Riordan", "synopsis": "Apple Books ebook edition.", "cover": "saga/fb44ff9e2e0a6cf26f23.jpg"}
                ]
            },
            {
                "title": "Senior Year",
                "items": [
                    {"id": "6443942852", "medium": "book", "title": "The Chalice of the Gods", "ratingSource": "Apple Books", "author": "Rick Riordan", "year": "2023", "synopsis": "Apple Books ebook edition · 2023-09-26.", "cover": "saga/fbf2591660c23e2ed753.jpg"},
                    {"id": "6476804931", "medium": "book", "title": "Wrath of the Triple Goddess", "ratingSource": "Apple Books", "author": "Rick Riordan", "year": "2024", "synopsis": "Apple Books ebook edition · 2024-09-24.", "cover": "saga/98fe5787236add680712.jpg"}
                ]
            },
            {
                "title": "The Heroes of Olympus",
                "items": [
                    {"id": "391536844", "medium": "book", "title": "The Lost Hero", "ratingSource": "Apple Books", "author": "Rick Riordan", "synopsis": "Apple Books ebook edition.", "cover": "saga/8b619555570a8b26f775.jpg"},
                    {"id": "441275857", "medium": "book", "title": "The Son of Neptune", "ratingSource": "Apple Books", "author": "Rick Riordan", "synopsis": "Apple Books ebook edition.", "cover": "saga/67cbabdafac48a096114.jpg"},
                    {"id": "518423493", "medium": "book", "title": "The Mark of Athena", "ratingSource": "Apple Books", "author": "Rick Riordan", "synopsis": "Apple Books ebook edition.", "cover": "saga/5ae9a60a42cf51c9113d.jpg"},
                    {"id": "624286498", "medium": "book", "title": "The House of Hades", "ratingSource": "Apple Books", "author": "Rick Riordan", "synopsis": "Apple Books ebook edition.", "cover": "saga/05bc88bf5301cf19a96b.jpg"},
                    {"id": "724056463", "medium": "book", "title": "The Blood of Olympus", "ratingSource": "Apple Books", "author": "Rick Riordan", "synopsis": "Apple Books ebook edition.", "cover": "saga/49b5cfa46c06999d87a4.jpg"}
                ]
            },
            {
                "title": "The Kane Chronicles",
                "items": [
                    {"id": "370297597", "medium": "book", "title": "The Red Pyramid", "ratingSource": "Apple Books", "author": "Rick Riordan", "synopsis": "Apple Books ebook edition.", "cover": "saga/be35bcdb5665b21e3400.jpg"},
                    {"id": "430040670", "medium": "book", "title": "The Throne of Fire", "ratingSource": "Apple Books", "author": "Rick Riordan", "synopsis": "Apple Books ebook edition.", "cover": "saga/48dce3a2e669afe40222.jpg"},
                    {"id": "493555379", "medium": "book", "title": "The Serpent's Shadow", "ratingSource": "Apple Books", "author": "Rick Riordan", "synopsis": "Apple Books ebook edition.", "cover": "saga/f6a0a253174fa3b14b28.jpg"}
                ]
            },
            {
                "title": "Magnus Chase and the Gods of Asgard",
                "items": [
                    {"id": "926589717", "medium": "book", "title": "The Sword of Summer", "ratingSource": "Apple Books", "author": "Rick Riordan", "synopsis": "Apple Books ebook edition.", "cover": "saga/ef12bae94594bb355441.jpg"},
                    {"id": "1047292768", "medium": "book", "title": "The Hammer of Thor", "ratingSource": "Apple Books", "author": "Rick Riordan", "synopsis": "Apple Books ebook edition.", "cover": "saga/8224336d2d3bb81bb121.jpg"},
                    {"id": "1162584973", "medium": "book", "title": "The Ship of the Dead", "ratingSource": "Apple Books", "author": "Rick Riordan", "synopsis": "Apple Books ebook edition.", "cover": "saga/3442fcd0439cf84ec318.jpg"}
                ]
            },
            {
                "title": "The Trials of Apollo",
                "items": [
                    {"id": "1047291297", "medium": "book", "title": "The Hidden Oracle", "ratingSource": "Apple Books", "author": "Rick Riordan", "synopsis": "Apple Books ebook edition.", "cover": "saga/37890ff22d11dcc0b882.jpg"},
                    {"id": "1111068923", "medium": "book", "title": "The Dark Prophecy", "ratingSource": "Apple Books", "author": "Rick Riordan", "synopsis": "Apple Books ebook edition.", "cover": "saga/e4c433c1e610e9267ec7.jpg"},
                    {"id": "1233862284", "medium": "book", "title": "The Burning Maze", "ratingSource": "Apple Books", "author": "Rick Riordan", "synopsis": "Apple Books ebook edition.", "cover": "saga/036b940915668b5e40d4.jpg"},
                    {"id": "1445780956", "medium": "book", "title": "The Tyrant's Tomb", "ratingSource": "Apple Books", "author": "Rick Riordan", "synopsis": "Apple Books ebook edition.", "cover": "saga/ae0fa816e5abc3cd771f.jpg"},
                    {"id": "1486477604", "medium": "book", "title": "The Tower of Nero", "ratingSource": "Apple Books", "author": "Rick Riordan", "synopsis": "Apple Books ebook edition.", "cover": "saga/434a8a56b2f10f8bd8ed.jpg"}
                ]
            },
            {
                "title": "A Nico di Angelo Adventure",
                "items": [
                    {"id": "6443662850", "medium": "book", "title": "The Sun and the Star", "ratingSource": "Apple Books", "author": "Rick Riordan, Mark Oshiro", "synopsis": "Apple Books ebook edition.", "cover": "saga/38fc3d41befede811a90.jpg"},
                    {"id": "6742758002", "medium": "book", "title": "The Court of the Dead", "ratingSource": "Apple Books", "author": "Rick Riordan, Mark Oshiro", "synopsis": "Apple Books ebook edition.", "cover": "saga/8fd7e6b729a085d77459.jpg"}
                ]
            },
            {
                "title": "Camp Half-Blood: From the World of Percy Jackson",
                "items": [
                    {"id": "6759634752", "medium": "book", "title": "The Wild Zone", "ratingSource": "Apple Books", "author": "Rick Riordan, Annabelle Oh", "year": "2026", "synopsis": "Apple Books ebook edition · 2026-09-29.", "cover": "saga/fa4d2416c608398e5647.jpg"},
                    {"id": "6786112981", "medium": "book", "title": "The Rite of Aphrodite", "ratingSource": "Apple Books", "author": "Rick Riordan, Kyle Lukoff", "year": "2027", "synopsis": "Apple Books ebook edition · 2027-03-30.", "cover": "saga/e9b932137778525ac711.jpg"}
                ]
            }
        ],
        "screenGroups": [
            {
                "title": "Films",
                "items": [
                    {"id": "tt0814255", "medium": "screen", "title": "Percy Jackson & the Olympians: The Lightning Thief", "ratingSource": "Cinemeta", "seriesId": "tt0814255", "type": "movie", "cover": "saga/5ddcd6427cc13bcce86c.jpg", "releaseInfo": "2010", "synopsis": "A troubled teen discovers he is the son of Poseidon and sets out with friends to recover Zeus's stolen lightning bolt before a war among the gods erupts."},
                    {"id": "tt1854564", "medium": "screen", "title": "Percy Jackson: Sea of Monsters", "ratingSource": "Cinemeta", "seriesId": "tt1854564", "type": "movie", "cover": "saga/ef94d9a60168ee47d54f.jpg", "releaseInfo": "2013", "synopsis": "In order to restore their dying safe haven, the son of Poseidon and his friends embark on a quest to the Sea of Monsters, to find the mythical Golden Fleece, all the while trying to stop an ancient evil from rising."}
                ]
            },
            {
                "title": "Disney+ series",
                "items": [
                    {"id": "tt12324366:1", "medium": "screen", "title": "Percy Jackson and the Olympians · Season 1", "ratingSource": "Cinemeta", "seriesId": "tt12324366", "type": "series", "cover": "saga/4185d9adc0c23833e08c.jpg", "releaseInfo": "2023", "synopsis": "Demigod Percy Jackson leads a quest across America to prevent a war among the Olympian gods.", "requestedSeason": 1},
                    {"id": "tt12324366:2", "medium": "screen", "title": "Percy Jackson and the Olympians · Season 2", "ratingSource": "Cinemeta", "seriesId": "tt12324366", "type": "series", "cover": "saga/cceaf01ae2a4e192b771.jpg", "releaseInfo": "2023", "synopsis": "Demigod Percy Jackson leads a quest across America to prevent a war among the Olympian gods.", "requestedSeason": 2},
                    {"id": "tt12324366:3", "medium": "screen", "title": "Percy Jackson and the Olympians · Season 3", "ratingSource": "Cinemeta", "seriesId": "tt12324366", "type": "series", "cover": "saga/d0adaaaeb4db36488321.jpg", "releaseInfo": "2023", "synopsis": "Demigod Percy Jackson leads a quest across America to prevent a war among the Olympian gods.", "requestedSeason": 3}
                ]
            }
        ],
        "recordings": [
            {"id": "audiosilo:the-lightning-thief:jesse-bernstein-2005", "medium": "audiobook", "title": "The Lightning Thief", "ratingSource": "AudioSilo", "workId": "the-lightning-thief", "recordingId": "jesse-bernstein-2005", "author": "Rick Riordan", "year": "2005", "narrator": "Jesse Bernstein", "runtime": 602, "synopsis": "Listening Library · Unabridged · 2005", "cover": "saga/3e3374d77ac314881954.jpg", "editionKeys": ["Jesse Bernstein"]},
            {"id": "audiosilo:the-lightning-thief:jesse-bernstein-2010", "medium": "audiobook", "title": "The Lightning Thief", "ratingSource": "AudioSilo", "workId": "the-lightning-thief", "recordingId": "jesse-bernstein-2010", "author": "Rick Riordan", "year": "2010", "narrator": "Jesse Bernstein", "runtime": 613, "synopsis": "Puffin · Unabridged · 2010-01-13", "cover": "saga/c372e611382ccca62dfd.jpg", "editionKeys": ["Jesse Bernstein"]},
            {"id": "audiosilo:the-sea-of-monsters:jesse-bernstein-2006", "medium": "audiobook", "title": "The Sea of Monsters", "ratingSource": "AudioSilo", "workId": "the-sea-of-monsters", "recordingId": "jesse-bernstein-2006", "author": "Rick Riordan", "year": "2006", "narrator": "Jesse Bernstein", "runtime": 476, "synopsis": "Listening Library · Unabridged · 2006", "cover": "saga/b8148b83716cb950c7d0.jpg", "editionKeys": ["Jesse Bernstein"]},
            {"id": "audiosilo:the-sea-of-monsters:jesse-bernstein-2010", "medium": "audiobook", "title": "The Sea of Monsters", "ratingSource": "AudioSilo", "workId": "the-sea-of-monsters", "recordingId": "jesse-bernstein-2010", "author": "Rick Riordan", "year": "2010", "narrator": "Jesse Bernstein", "runtime": 475, "synopsis": "Puffin · Unabridged · 2010-01-15", "cover": "saga/8dbb97253fcb8d0d77b6.jpg", "editionKeys": ["Jesse Bernstein"]},
            {"id": "audiosilo:the-titans-curse:jesse-bernstein-2007", "medium": "audiobook", "title": "The Titan's Curse", "ratingSource": "AudioSilo", "workId": "the-titans-curse", "recordingId": "jesse-bernstein-2007", "author": "Rick Riordan", "year": "2007", "narrator": "Jesse Bernstein", "runtime": 529, "synopsis": "Listening Library · Unabridged · 2007", "cover": "saga/52a15f5cf0b48c030e22.jpg", "editionKeys": ["Jesse Bernstein"]},
            {"id": "audiosilo:the-titans-curse:jesse-bernstein-2010", "medium": "audiobook", "title": "The Titan's Curse", "ratingSource": "AudioSilo", "workId": "the-titans-curse", "recordingId": "jesse-bernstein-2010", "author": "Rick Riordan", "year": "2010", "narrator": "Jesse Bernstein", "runtime": 528, "synopsis": "Puffin · Unabridged · 2010-01-14", "cover": "saga/b9278709e1816175a87a.jpg", "editionKeys": ["Jesse Bernstein"]},
            {"id": "audiosilo:the-battle-of-the-labyrinth:jesse-bernstein-2008", "medium": "audiobook", "title": "The Battle of the Labyrinth", "ratingSource": "AudioSilo", "workId": "the-battle-of-the-labyrinth", "recordingId": "jesse-bernstein-2008", "author": "Rick Riordan", "year": "2008", "narrator": "Jesse Bernstein", "runtime": 633, "synopsis": "Listening Library · Unabridged · 2008", "cover": "saga/6d2039485be05f701a68.jpg", "editionKeys": ["Jesse Bernstein"]},
            {"id": "audiosilo:the-battle-of-the-labyrinth:jesse-bernstein-2010", "medium": "audiobook", "title": "The Battle of the Labyrinth", "ratingSource": "AudioSilo", "workId": "the-battle-of-the-labyrinth", "recordingId": "jesse-bernstein-2010", "author": "Rick Riordan", "year": "2010", "narrator": "Jesse Bernstein", "runtime": 632, "synopsis": "Puffin · Unabridged · 2010-01-21", "cover": "saga/7351fc2f120e06f0321a.jpg", "editionKeys": ["Jesse Bernstein"]},
            {"id": "audiosilo:the-last-olympian:jesse-bernstein-2009", "medium": "audiobook", "title": "The Last Olympian", "ratingSource": "AudioSilo", "workId": "the-last-olympian", "recordingId": "jesse-bernstein-2009", "author": "Rick Riordan", "year": "2009", "narrator": "Jesse Bernstein", "runtime": 661, "synopsis": "Listening Library · Unabridged · 2009", "cover": "saga/f97ac1a5ffb8aa58f68c.jpg", "editionKeys": ["Jesse Bernstein"]},
            {"id": "audiosilo:the-last-olympian:jesse-bernstein-2010", "medium": "audiobook", "title": "The Last Olympian", "ratingSource": "AudioSilo", "workId": "the-last-olympian", "recordingId": "jesse-bernstein-2010", "author": "Rick Riordan", "year": "2010", "narrator": "Jesse Bernstein", "runtime": 660, "synopsis": "Puffin · Unabridged · 2010-07-01", "cover": "saga/7bee795524634b400d0e.jpg", "editionKeys": ["Jesse Bernstein"]},
            {"id": "audiosilo:percy-jackson-and-the-olympians-the-chalice-of-the-gods:jesse-bernstein-2023", "medium": "audiobook", "title": "The Chalice of the Gods", "ratingSource": "AudioSilo", "workId": "percy-jackson-and-the-olympians-the-chalice-of-the-gods", "recordingId": "jesse-bernstein-2023", "author": "Rick Riordan", "year": "2023", "narrator": "Jesse Bernstein", "runtime": 425, "synopsis": "Penguin Audio · Unabridged · 2023", "cover": "saga/1aa92844430fc91e30fc.jpg", "editionKeys": ["Jesse Bernstein"]},
            {"id": "audiosilo:wrath-of-the-triple-goddess:jesse-bernstein-2024", "medium": "audiobook", "title": "Wrath of the Triple Goddess", "ratingSource": "AudioSilo", "workId": "wrath-of-the-triple-goddess", "recordingId": "jesse-bernstein-2024", "author": "Rick Riordan", "year": "2024", "narrator": "Jesse Bernstein", "runtime": 518, "synopsis": "Disney Hyperion · Unabridged · 2024", "cover": "saga/64e874d6a5221536e09e.jpg", "editionKeys": ["Jesse Bernstein"]},
            {"id": "audiosilo:percy-jackson-the-olympians:jesse-bernstein-2009", "medium": "audiobook", "title": "The Demigod Files", "ratingSource": "AudioSilo", "workId": "percy-jackson-the-olympians", "recordingId": "jesse-bernstein-2009", "author": "Rick Riordan", "year": "2009", "narrator": "Jesse Bernstein", "runtime": 187, "synopsis": "Listening Library · Unabridged · 2009", "cover": "saga/4ec10b8aff6d26781eaa.jpg", "editionKeys": ["Jesse Bernstein"]},
            {"id": "audiosilo:percy-jacksons-greek-gods:jesse-bernstein-2014", "medium": "audiobook", "title": "Percy Jackson's Greek Gods", "ratingSource": "AudioSilo", "workId": "percy-jacksons-greek-gods", "recordingId": "jesse-bernstein-2014", "author": "Rick Riordan", "year": "2014", "narrator": "Jesse Bernstein", "runtime": 743, "synopsis": "Listening Library · Unabridged · 2014", "cover": "saga/d4b7fe321a8f7f11bb0a.jpg", "editionKeys": ["Jesse Bernstein"]},
            {"id": "audiosilo:percy-jackson-and-the-greek-gods:jesse-bernstein-2015", "medium": "audiobook", "title": "Percy Jackson's Greek Gods", "ratingSource": "AudioSilo", "workId": "percy-jackson-and-the-greek-gods", "recordingId": "jesse-bernstein-2015", "author": "Rick Riordan", "year": "2015", "narrator": "Jesse Bernstein", "runtime": 743, "synopsis": "Puffin · Unabridged · 2015-05-07", "cover": "saga/e191d8f318e50f6e433d.jpg", "editionKeys": ["Jesse Bernstein"]},
            {"id": "audiosilo:percy-jacksons-greek-heroes:jesse-bernstein-2015", "medium": "audiobook", "title": "Percy Jackson's Greek Heroes", "ratingSource": "AudioSilo", "workId": "percy-jacksons-greek-heroes", "recordingId": "jesse-bernstein-2015", "author": "Rick Riordan", "year": "2015", "narrator": "Jesse Bernstein", "runtime": 947, "synopsis": "Listening Library · Unabridged · 2015", "cover": "saga/09a6d1e277154552dc36.jpg", "editionKeys": ["Jesse Bernstein"]},
            {"id": "audiosilo:percy-jackson-and-the-greek-heroes:jesse-bernstein-2015", "medium": "audiobook", "title": "Percy Jackson's Greek Heroes", "ratingSource": "AudioSilo", "workId": "percy-jackson-and-the-greek-heroes", "recordingId": "jesse-bernstein-2015", "author": "Rick Riordan", "year": "2015", "narrator": "Jesse Bernstein", "runtime": 946, "synopsis": "Puffin · Unabridged · 2015-08-06", "cover": "saga/9e3c89f2c9961a915095.jpg", "editionKeys": ["Jesse Bernstein"]},
            {"id": "audiosilo:from-percy-jackson-camp-half-blood-confidential:jesse-bernstein-2017", "medium": "audiobook", "title": "Camp Half-Blood Confidential", "ratingSource": "AudioSilo", "workId": "from-percy-jackson-camp-half-blood-confidential", "recordingId": "jesse-bernstein-2017", "author": "Rick Riordan", "year": "2017", "narrator": "Jesse Bernstein", "runtime": 202, "synopsis": "Listening Library · Unabridged · 2017", "cover": "saga/0fe0571165e75e95784b.jpg", "editionKeys": ["Jesse Bernstein"]},
            {"id": "audiosilo:the-lost-hero:joshua-swanson-2010", "medium": "audiobook", "title": "The Lost Hero", "ratingSource": "AudioSilo", "workId": "the-lost-hero", "recordingId": "joshua-swanson-2010", "author": "Rick Riordan", "year": "2010", "narrator": "Joshua Swanson", "runtime": 994, "synopsis": "Listening Library · Unabridged · 2010-10-12", "cover": "saga/f54581aeb163ee7bea8d.jpg", "editionKeys": ["Joshua Swanson"]},
            {"id": "audiosilo:the-lost-hero:joshua-swanson-2014", "medium": "audiobook", "title": "The Lost Hero", "ratingSource": "AudioSilo", "workId": "the-lost-hero", "recordingId": "joshua-swanson-2014", "author": "Rick Riordan", "year": "2014", "narrator": "Joshua Swanson", "runtime": 994, "synopsis": "Puffin · Unabridged · 2014-03-27", "cover": "saga/44e66d81183a6c398cf0.jpg", "editionKeys": ["Joshua Swanson"]},
            {"id": "audiosilo:the-lost-hero:sean-welsh-brown-2022", "medium": "audiobook", "title": "The Lost Hero", "ratingSource": "AudioSilo", "workId": "the-lost-hero", "recordingId": "sean-welsh-brown-2022", "author": "Rick Riordan", "year": "2022", "narrator": "Sean Welsh Brown & Rainy Fields & Avi Roque", "runtime": 995, "synopsis": "Disney Hyperion · Unabridged · 2022", "cover": "saga/6e9a2e43cfa0ceac2ef4.jpg", "editionKeys": ["Sean Welsh Brown & Rainy Fields & Avi Roque"]},
            {"id": "audiosilo:the-son-of-neptune:joshua-swanson-2014", "medium": "audiobook", "title": "The Son of Neptune", "ratingSource": "AudioSilo", "workId": "the-son-of-neptune", "recordingId": "joshua-swanson-2014", "author": "Rick Riordan", "year": "2014", "narrator": "Joshua Swanson", "runtime": 809, "synopsis": "Penguin Books Ltd · Unabridged · 2014", "cover": "saga/7177663f67584beebbfb.jpg", "editionKeys": ["Joshua Swanson"]},
            {"id": "audiosilo:the-mark-of-athena:joshua-swanson-2012", "medium": "audiobook", "title": "The Mark of Athena", "ratingSource": "AudioSilo", "workId": "the-mark-of-athena", "recordingId": "joshua-swanson-2012", "author": "Rick Riordan", "year": "2012", "narrator": "Joshua Swanson", "runtime": 909, "synopsis": "Listening Library · Unabridged · 2012", "cover": "saga/6bde189c7a662f8cfb28.jpg", "editionKeys": ["Joshua Swanson"]},
            {"id": "audiosilo:the-mark-of-athena:joshua-swanson-2014", "medium": "audiobook", "title": "The Mark of Athena", "ratingSource": "AudioSilo", "workId": "the-mark-of-athena", "recordingId": "joshua-swanson-2014", "author": "Rick Riordan", "year": "2014", "narrator": "Joshua Swanson", "runtime": 908, "synopsis": "Puffin · Unabridged · 2014-03-27", "cover": "saga/f0e97dd0360762bfc756.jpg", "editionKeys": ["Joshua Swanson"]},
            {"id": "audiosilo:the-house-of-hades:nick-chamian-2013", "medium": "audiobook", "title": "The House of Hades", "ratingSource": "AudioSilo", "workId": "the-house-of-hades", "recordingId": "nick-chamian-2013", "author": "Rick Riordan", "year": "2013", "narrator": "Nick Chamian", "runtime": 1052, "synopsis": "Listening Library · Unabridged · 2013", "cover": "saga/a0b726101f681e65e681.jpg", "editionKeys": ["Nick Chamian"]},
            {"id": "audiosilo:the-house-of-hades:nick-chamian-2014", "medium": "audiobook", "title": "The House of Hades", "ratingSource": "AudioSilo", "workId": "the-house-of-hades", "recordingId": "nick-chamian-2014", "author": "Rick Riordan", "year": "2014", "narrator": "Nick Chamian", "runtime": 1051, "synopsis": "Puffin · Unabridged · 2014-03-27", "cover": "saga/581f27317f8bce03670e.jpg", "editionKeys": ["Nick Chamian"]},
            {"id": "audiosilo:the-blood-of-olympus:nick-chamian-2014", "medium": "audiobook", "title": "The Blood of Olympus", "ratingSource": "AudioSilo", "workId": "the-blood-of-olympus", "recordingId": "nick-chamian-2014", "author": "Rick Riordan", "year": "2014", "narrator": "Nick Chamian", "runtime": 866, "synopsis": "Listening Library · Unabridged · 2014", "cover": "saga/b152390aaa5bca5f9f9b.jpg", "editionKeys": ["Nick Chamian"]},
            {"id": "audiosilo:the-heroes-of-olympus:rick-riordan-2012", "medium": "audiobook", "title": "The Demigod Diaries", "ratingSource": "AudioSilo", "workId": "the-heroes-of-olympus", "recordingId": "rick-riordan-2012", "author": "Rick Riordan", "year": "2012", "narrator": "Rick Riordan & Jesse Bernstein & Nick Chamian & Aaron Groben & Joshua Swanson", "runtime": 333, "synopsis": "Listening Library · Unabridged · 2012", "cover": "saga/ec1c6c9ef363115f28f5.jpg", "editionKeys": ["Rick Riordan & Jesse Bernstein & Nick Chamian & Aaron Groben & Joshua Swanson"]},
            {"id": "audiosilo:the-red-pyramid:grace-capeless-2023", "medium": "audiobook", "title": "The Red Pyramid", "ratingSource": "AudioSilo", "workId": "the-red-pyramid", "recordingId": "grace-capeless-2023", "author": "Rick Riordan", "year": "2023", "narrator": "Grace Capeless & James Fouhey", "runtime": 874, "synopsis": "Disney Hyperion · Unabridged · 2023", "cover": "saga/07b093e3c387ce1bf740.jpg", "editionKeys": ["Grace Capeless & James Fouhey"]},
            {"id": "audiosilo:the-red-pyramid:jane-collingwood-2013", "medium": "audiobook", "title": "The Red Pyramid", "ratingSource": "AudioSilo", "workId": "the-red-pyramid", "recordingId": "jane-collingwood-2013", "author": "Rick Riordan", "year": "2013", "narrator": "Jane Collingwood & Joseph May", "runtime": 824, "synopsis": "Puffin · Unabridged · 2013-01-24", "cover": "saga/973c936f781196d6665a.jpg", "editionKeys": ["Jane Collingwood & Joseph May"]},
            {"id": "audiosilo:the-red-pyramid:katherine-kellgren-2010", "medium": "audiobook", "title": "The Red Pyramid", "ratingSource": "AudioSilo", "workId": "the-red-pyramid", "recordingId": "katherine-kellgren-2010", "author": "Rick Riordan", "year": "2010", "narrator": "Katherine Kellgren & Kevin R. Free", "runtime": 872, "synopsis": "Brilliance Audio · Unabridged · 2010-05-04", "cover": "saga/ab2f5cf0fa8efba5be4a.jpg", "editionKeys": ["Katherine Kellgren & Kevin R. Free"]},
            {"id": "audiosilo:the-throne-of-fire:grace-capeless-2022", "medium": "audiobook", "title": "The Throne of Fire", "ratingSource": "AudioSilo", "workId": "the-throne-of-fire", "recordingId": "grace-capeless-2022", "author": "Rick Riordan", "year": "2022", "narrator": "Grace Capeless & James Fouhey", "runtime": 772, "synopsis": "Disney Hyperion · Unabridged · 2022", "cover": "saga/6c7aefff830c12fe0fa0.jpg", "editionKeys": ["Grace Capeless & James Fouhey"]},
            {"id": "audiosilo:the-throne-of-fire:jane-collingwood-2013", "medium": "audiobook", "title": "The Throne of Fire", "ratingSource": "AudioSilo", "workId": "the-throne-of-fire", "recordingId": "jane-collingwood-2013", "author": "Rick Riordan", "year": "2013", "narrator": "Jane Collingwood & Joseph May", "runtime": 735, "synopsis": "Puffin · Unabridged · 2013-01-24", "cover": "saga/7273c2f37eec89978a57.jpg", "editionKeys": ["Jane Collingwood & Joseph May"]},
            {"id": "audiosilo:the-throne-of-fire:katherine-kellgren-2011", "medium": "audiobook", "title": "The Throne of Fire", "ratingSource": "AudioSilo", "workId": "the-throne-of-fire", "recordingId": "katherine-kellgren-2011", "author": "Rick Riordan", "year": "2011", "narrator": "Katherine Kellgren & Kevin R. Free", "runtime": 768, "synopsis": "Brilliance Audio · Unabridged · 2011-05-03", "cover": "saga/f4d508be78c33b1df1ca.jpg", "editionKeys": ["Katherine Kellgren & Kevin R. Free"]},
            {"id": "audiosilo:the-serpents-shadow:grace-capeless-2025", "medium": "audiobook", "title": "The Serpent's Shadow", "ratingSource": "AudioSilo", "workId": "the-serpents-shadow", "recordingId": "grace-capeless-2025", "author": "Rick Riordan", "year": "2025", "narrator": "Grace Capeless & James Fouhey", "runtime": 680, "synopsis": "Disney Hyperion · Unabridged · 2025-10-30", "cover": "saga/8dda98679dc92736afc6.jpg", "editionKeys": ["Grace Capeless & James Fouhey"]},
            {"id": "audiosilo:the-serpents-shadow:katherine-kellgren-2012", "medium": "audiobook", "title": "The Serpent's Shadow", "ratingSource": "AudioSilo", "workId": "the-serpents-shadow", "recordingId": "katherine-kellgren-2012", "author": "Rick Riordan", "year": "2012", "narrator": "Katherine Kellgren & Kevin R. Free", "runtime": 682, "synopsis": "Brilliance Audio · Unabridged · 2012-05-01", "cover": "saga/f17df64e946697ff7130.jpg", "editionKeys": ["Katherine Kellgren & Kevin R. Free"]},
            {"id": "audiosilo:from-the-kane-chronicles:kevin-r-free-2018", "medium": "audiobook", "title": "Brooklyn House Magician's Manual", "ratingSource": "AudioSilo", "workId": "from-the-kane-chronicles", "recordingId": "kevin-r-free-2018", "author": "Rick Riordan", "year": "2018", "narrator": "Kevin R. Free & Fiona Hardingham & Donnabella Mortel & Kaleo Griffith & Jason Culp & Rob Shapiro", "runtime": 200, "synopsis": "Listening Library · Unabridged · 2018", "cover": "saga/488fc7f4607ac98a093e.jpg", "editionKeys": ["Kevin R. Free & Fiona Hardingham & Donnabella Mortel & Kaleo Griffith & Jason Culp & Rob Shapiro"]},
            {"id": "audiosilo:demigods-and-magicians:rick-riordan-2017", "medium": "audiobook", "title": "Demigods and Magicians", "ratingSource": "AudioSilo", "workId": "demigods-and-magicians", "recordingId": "rick-riordan-2017", "author": "Rick Riordan", "year": "2017", "narrator": "Rick Riordan", "runtime": 272, "synopsis": "Penguin Audio · Unabridged · 2017", "cover": "saga/f9c6099ad76aecf683b8.jpg", "editionKeys": ["Rick Riordan"]},
            {"id": "audiosilo:the-sword-of-summer:christopher-guetig-2015", "medium": "audiobook", "title": "The Sword of Summer", "ratingSource": "AudioSilo", "workId": "the-sword-of-summer", "recordingId": "christopher-guetig-2015", "author": "Rick Riordan", "year": "2015", "narrator": "Christopher Guetig", "runtime": 921, "synopsis": "Listening Library · Unabridged · 2015", "cover": "saga/9a56e0203a1388a96eb7.jpg", "editionKeys": ["Christopher Guetig"]},
            {"id": "audiosilo:the-hammer-of-thor:kieran-culkin-2016", "medium": "audiobook", "title": "The Hammer of Thor", "ratingSource": "AudioSilo", "workId": "the-hammer-of-thor", "recordingId": "kieran-culkin-2016", "author": "Rick Riordan", "year": "2016", "narrator": "Kieran Culkin", "runtime": 634, "synopsis": "Listening Library · Unabridged · 2016", "cover": "saga/18569c525e9fb8337d98.jpg", "editionKeys": ["Kieran Culkin"]},
            {"id": "audiosilo:the-ship-of-the-dead:michael-crouch-2017", "medium": "audiobook", "title": "The Ship of the Dead", "ratingSource": "AudioSilo", "workId": "the-ship-of-the-dead", "recordingId": "michael-crouch-2017", "author": "Rick Riordan", "year": "2017", "narrator": "Michael Crouch", "runtime": 779, "synopsis": "Listening Library · Unabridged · 2017", "cover": "saga/029dac1ea948c0bd9758.jpg", "editionKeys": ["Michael Crouch"]},
            {"id": "audiosilo:for-magnus-chase:kieran-culkin-2016", "medium": "audiobook", "title": "Hotel Valhalla Guide to the Norse Worlds", "ratingSource": "AudioSilo", "workId": "for-magnus-chase", "recordingId": "kieran-culkin-2016", "author": "Rick Riordan", "year": "2016", "narrator": "Kieran Culkin", "runtime": 110, "synopsis": "Listening Library · Unabridged · 2016", "cover": "saga/4468d376234d047e39e5.jpg", "editionKeys": ["Kieran Culkin"]},
            {"id": "audiosilo:hotel-valhalla-guide-to-the-norse-worlds:kieran-culkin-2017", "medium": "audiobook", "title": "Hotel Valhalla Guide to the Norse Worlds", "ratingSource": "AudioSilo", "workId": "hotel-valhalla-guide-to-the-norse-worlds", "recordingId": "kieran-culkin-2017", "author": "Rick Riordan", "year": "2017", "narrator": "Kieran Culkin", "runtime": 106, "synopsis": "Puffin · Unabridged · 2017-10-05", "cover": "saga/142fea0eebd16fccb8c1.jpg", "editionKeys": ["Kieran Culkin"]},
            {"id": "audiosilo:9-from-the-nine-worlds:bahni-turpin-2018", "medium": "audiobook", "title": "9 from the Nine Worlds", "ratingSource": "AudioSilo", "workId": "9-from-the-nine-worlds", "recordingId": "bahni-turpin-2018", "author": "Rick Riordan", "year": "2018", "narrator": "Bahni Turpin & Devon Sorvari & Larry Herron & Nick Chamian & Paul Boehmer & Robertson Dean & Sile Bermingham & Stephen Graybill & Will Damron", "runtime": 184, "synopsis": "Puffin · Unabridged · 2018-10-02", "cover": "saga/07c9f8216771efba7b57.jpg", "editionKeys": ["Bahni Turpin & Devon Sorvari & Larry Herron & Nick Chamian & Paul Boehmer & Robertson Dean & Sile Bermingham & Stephen Graybill & Will Damron"]},
            {"id": "audiosilo:9-from-the-nine-worlds:various-2018", "medium": "audiobook", "title": "9 from the Nine Worlds", "ratingSource": "AudioSilo", "workId": "9-from-the-nine-worlds", "recordingId": "various-2018", "author": "Rick Riordan", "year": "2018", "narrator": "Various", "runtime": 185, "synopsis": "Listening Library · Unabridged · 2018", "cover": "saga/12a76bbf47ba07cdebed.jpg", "editionKeys": ["Various"]},
            {"id": "audiosilo:the-trials-of-apollo-book-one:robbie-daymond-2016", "medium": "audiobook", "title": "The Hidden Oracle", "ratingSource": "AudioSilo", "workId": "the-trials-of-apollo-book-one", "recordingId": "robbie-daymond-2016", "author": "Rick Riordan", "year": "2016", "narrator": "Robbie Daymond", "runtime": 634, "synopsis": "Listening Library · Unabridged · 2016", "cover": "saga/3ee1a1216fcf6f107d0f.jpg", "editionKeys": ["Robbie Daymond"]},
            {"id": "audiosilo:the-dark-prophecy:robbie-daymond-2017", "medium": "audiobook", "title": "The Dark Prophecy", "ratingSource": "AudioSilo", "workId": "the-dark-prophecy", "recordingId": "robbie-daymond-2017", "author": "Rick Riordan", "year": "2017", "narrator": "Robbie Daymond", "runtime": 752, "synopsis": "Listening Library · Unabridged · 2017", "cover": "saga/e04bda8eff724639ce76.jpg", "editionKeys": ["Robbie Daymond"]},
            {"id": "audiosilo:the-burning-maze:robbie-daymond-2018", "medium": "audiobook", "title": "The Burning Maze", "ratingSource": "AudioSilo", "workId": "the-burning-maze", "recordingId": "robbie-daymond-2018", "author": "Rick Riordan", "year": "2018", "narrator": "Robbie Daymond", "runtime": 789, "synopsis": "Listening Library · Unabridged · 2018", "cover": "saga/7d976e7edbbd678eeb6d.jpg", "editionKeys": ["Robbie Daymond"]},
            {"id": "audiosilo:the-tyrants-tomb:robbie-daymond-2019", "medium": "audiobook", "title": "The Tyrant's Tomb", "ratingSource": "AudioSilo", "workId": "the-tyrants-tomb", "recordingId": "robbie-daymond-2019", "author": "Rick Riordan", "year": "2019", "narrator": "Robbie Daymond", "runtime": 802, "synopsis": "Listening Library · Unabridged · 2019", "cover": "saga/4ce21047c7882caa9a73.jpg", "editionKeys": ["Robbie Daymond"]},
            {"id": "audiosilo:the-tower-of-nero:robbie-daymond-2020", "medium": "audiobook", "title": "The Tower of Nero", "ratingSource": "AudioSilo", "workId": "the-tower-of-nero", "recordingId": "robbie-daymond-2020", "author": "Rick Riordan", "year": "2020", "narrator": "Robbie Daymond", "runtime": 733, "synopsis": "Listening Library · Unabridged · 2020", "cover": "saga/50b01d5477a74011d5d7.jpg", "editionKeys": ["Robbie Daymond"]},
            {"id": "audiosilo:camp-jupiter-classified:erin-cahill-2020", "medium": "audiobook", "title": "Camp Jupiter Classified", "ratingSource": "AudioSilo", "workId": "camp-jupiter-classified", "recordingId": "erin-cahill-2020", "author": "Rick Riordan", "year": "2020", "narrator": "Erin Cahill", "runtime": 91, "synopsis": "Penguin Audio · Unabridged · 2020", "cover": "saga/0fe7f2dc80ea9a7e341c.jpg", "editionKeys": ["Erin Cahill"]},
            {"id": "audiosilo:the-trials-of-apollo-camp-jupiter-classified-an-official-rick-riordan-companionbook-a-probatios-jour:erin-cahill-2020", "medium": "audiobook", "title": "Camp Jupiter Classified", "ratingSource": "AudioSilo", "workId": "the-trials-of-apollo-camp-jupiter-classified-an-official-rick-riordan-companionbook-a-probatios-jour", "recordingId": "erin-cahill-2020", "author": "Rick Riordan", "year": "2020", "narrator": "Erin Cahill", "runtime": 91, "synopsis": "Listening Library · Unabridged · 2020-05-05", "cover": "saga/f9098dcb59c952c4ade4.jpg", "editionKeys": ["Erin Cahill"]},
            {"id": "audiosilo:from-the-world-of-percy-jackson-the-sun-and-the-star-the-nico-di-angelo-adventures:a-j-beckles-2023", "medium": "audiobook", "title": "The Sun and the Star", "ratingSource": "AudioSilo", "workId": "from-the-world-of-percy-jackson-the-sun-and-the-star-the-nico-di-angelo-adventures", "recordingId": "a-j-beckles-2023", "author": "Rick Riordan, Mark Oshiro", "year": "2023", "narrator": "A.J. Beckles", "runtime": 809, "synopsis": "Puffin · Unabridged · 2023-05-02", "cover": "saga/b3e95d1815102a57d2d3.jpg", "editionKeys": ["A.J. Beckles"]},
            {"id": "audiosilo:the-court-of-the-dead:a-j-beckles-2025", "medium": "audiobook", "title": "The Court of the Dead", "ratingSource": "AudioSilo", "workId": "the-court-of-the-dead", "recordingId": "a-j-beckles-2025", "author": "Rick Riordan, Mark Oshiro", "year": "2025", "narrator": "A.J. Beckles & Mieko Gavia", "runtime": 773, "synopsis": "Disney Hyperion · Unabridged · 2025-09-26", "cover": "saga/1d2403579d5b87a9f043.jpg", "editionKeys": ["A.J. Beckles & Mieko Gavia"]}
        ],
        "albums": [],
        "shelves": [
            {
                "key": "books-0",
                "title": "Percy Jackson / Kane Chronicles crossover stories",
                "items": [
                    {"id": "624286658", "medium": "book", "title": "The Son of Sobek", "ratingSource": "Apple Books", "author": "Rick Riordan", "synopsis": "Apple Books ebook edition.", "cover": "saga/4fbc5ae335e12f33e140.jpg"},
                    {"id": "1003979086", "medium": "book", "title": "The Staff of Serapis", "ratingSource": "Apple Books", "author": "Rick Riordan", "synopsis": "Apple Books ebook edition.", "cover": "saga/60c0e49695e1d697fc62.jpg"},
                    {"id": "930952815", "medium": "book", "title": "The Crown of Ptolemy", "ratingSource": "Apple Books", "author": "Rick Riordan", "synopsis": "Apple Books ebook edition.", "cover": "saga/35964f0217a67cd8c2ab.jpg"},
                    {"id": "1046720392", "medium": "book", "title": "Demigods and Magicians", "ratingSource": "Apple Books", "author": "Rick Riordan", "year": "2016", "synopsis": "Apple Books ebook edition · 2016-04-05.", "cover": "saga/bed7c798e26d3af6efea.jpg"}
                ],
                "square": false
            },
            {
                "key": "books-1",
                "title": "Companions and short fiction",
                "items": [
                    {"id": "365962123", "medium": "book", "title": "The Demigod Files", "ratingSource": "Apple Books", "author": "Rick Riordan", "synopsis": "Apple Books ebook edition.", "cover": "saga/6f12354d7ccaedcea2f5.jpg"},
                    {"id": "529968284", "medium": "book", "title": "The Demigod Diaries", "ratingSource": "Apple Books", "author": "Rick Riordan, Haley Riordan (contributing story)", "synopsis": "Apple Books ebook edition.", "cover": "saga/9baab6c458142ce0ac25.jpg"},
                    {"id": "797836419", "medium": "book", "title": "Percy Jackson's Greek Gods", "ratingSource": "Apple Books", "author": "Rick Riordan, John Rocco (illustrator)", "synopsis": "Apple Books ebook edition.", "cover": "saga/fd85a6f2546a0c6ff85d.jpg"},
                    {"id": "928527764", "medium": "book", "title": "Percy Jackson's Greek Heroes", "ratingSource": "Apple Books", "author": "Rick Riordan, John Rocco (illustrator)", "synopsis": "Apple Books ebook edition.", "cover": "saga/ed4caa625f573ee6c433.jpg"},
                    {"id": "1185021217", "medium": "book", "title": "Camp Half-Blood Confidential", "ratingSource": "Apple Books", "author": "Rick Riordan", "synopsis": "Apple Books ebook edition.", "cover": "saga/55315ff4395ef01e37ec.jpg"},
                    {"id": "1501451144", "medium": "book", "title": "Camp Jupiter Classified", "ratingSource": "Apple Books", "author": "Rick Riordan", "year": "2020", "synopsis": "Apple Books ebook edition · 2020-05-05.", "cover": "saga/7287f5812f5f97f4a62a.jpg"},
                    {"id": "1271412135", "medium": "book", "title": "Percy Jackson and the Singer of Apollo", "ratingSource": "Apple Books", "author": "Rick Riordan", "year": "2017", "synopsis": "Apple Books ebook edition · 2017-11-14.", "cover": "saga/9bfe3e49ec9e473e58f9.jpg"},
                    {"id": "6444627792", "medium": "book", "title": "The Sword of Hades", "ratingSource": "Apple Books", "author": "Rick Riordan", "year": "2023", "synopsis": "Apple Books ebook edition · 2023-01-10.", "cover": "saga/ec8b2c31a05140d0bc80.jpg"},
                    {"id": "6736534619", "medium": "book", "title": "Percy Jackson and the Olympians: A Guide to Gods & Monsters", "ratingSource": "Apple Books", "author": "Stephanie True Peters", "year": "2025", "synopsis": "Apple Books ebook edition · 2025-06-03.", "cover": "saga/a02edaf548651bcdfba8.jpg"},
                    {"id": "510793021", "medium": "book", "title": "The Kane Chronicles Survival Guide", "ratingSource": "Apple Books", "author": "Rick Riordan", "synopsis": "Apple Books ebook edition.", "cover": "saga/7ed661847a78f88c1240.jpg"},
                    {"id": "1294909640", "medium": "book", "title": "Brooklyn House Magician's Manual", "ratingSource": "Apple Books", "author": "Rick Riordan", "synopsis": "Apple Books ebook edition.", "cover": "saga/8a04647fd15f329eaa09.jpg"},
                    {"id": "1116772791", "medium": "book", "title": "Hotel Valhalla Guide to the Norse Worlds", "ratingSource": "Apple Books", "author": "Rick Riordan", "synopsis": "Apple Books ebook edition.", "cover": "saga/614141341c3797ad6c6b.jpg"},
                    {"id": "1347760134", "medium": "book", "title": "9 from the Nine Worlds", "ratingSource": "Apple Books", "author": "Rick Riordan", "synopsis": "Apple Books ebook edition.", "cover": "saga/f9b6b936290a65ebe0c9.jpg"},
                    {"id": "998755525", "medium": "book", "title": "The Demigods of Olympus: An Interactive Adventure", "ratingSource": "Apple Books", "author": "Rick Riordan", "year": "2015", "synopsis": "Apple Books ebook edition · 2015-07-14.", "cover": "saga/3b6bf3e9267f0af0f7b0.jpg"}
                ],
                "square": false
            },
            {
                "key": "books-2",
                "title": "Collected and sampler editions",
                "items": [
                    {"id": "915611714", "medium": "book", "title": "Percy Jackson and the Olympians: Books I–III", "ratingSource": "Apple Books", "author": "Rick Riordan", "year": "2014", "synopsis": "Apple Books ebook edition · 2014-09-16.", "cover": "saga/a8125610c83178491a81.jpg"},
                    {"id": "692992934", "medium": "book", "title": "Percy Jackson: The Complete Series (Books 1–5)", "ratingSource": "Apple Books", "author": "Rick Riordan", "year": "2013", "synopsis": "Apple Books ebook edition · 2013-07-04.", "cover": "saga/ac8ddd91d6593d8415da.jpg"},
                    {"id": "646931461", "medium": "book", "title": "The Complete Kane Chronicles", "ratingSource": "Apple Books", "author": "Rick Riordan", "synopsis": "Apple Books ebook edition.", "cover": "saga/dcadaa6c022d760b2326.jpg"},
                    {"id": "1444493227", "medium": "book", "title": "Heroes of Olympus: The Complete Series (Books 1–5)", "ratingSource": "Apple Books", "author": "Rick Riordan", "year": "2018", "synopsis": "Apple Books ebook edition · 2018-12-13.", "cover": "saga/a6c6623e2dc6a70b9959.jpg"},
                    {"id": "1444380237", "medium": "book", "title": "Magnus Chase: The Complete Series (Books 1–3)", "ratingSource": "Apple Books", "author": "Rick Riordan", "year": "2018", "synopsis": "Apple Books ebook edition · 2018-12-13.", "cover": "saga/79ac243a01af4887f499.jpg"},
                    {"id": "1476448275", "medium": "book", "title": "Percy Jackson Demigod Collection", "ratingSource": "Apple Books", "author": "Rick Riordan", "synopsis": "Apple Books ebook edition.", "cover": "saga/1c1d19d917224790e641.jpg"},
                    {"id": "1466165297", "medium": "book", "title": "Rick Riordan Series Sampler", "ratingSource": "Apple Books", "author": "Rick Riordan", "year": "2019", "synopsis": "Apple Books ebook edition · 2019-05-31.", "cover": "saga/45f956e921bd095a644a.jpg"}
                ],
                "square": false
            },
            {
                "key": "screen-0",
                "title": "Behind the scenes",
                "items": [
                    {"id": "tt31037863", "medium": "screen", "title": "A Hero's Journey: The Making of Percy Jackson and the Olympians", "ratingSource": "Cinemeta", "seriesId": "tt31037863", "type": "movie", "cover": "saga/6bfe30c8d6e651f54b90.jpg", "releaseInfo": "2024", "synopsis": "Alongside a passionate cast and crew, follow Walker Scobell, Leah Sava Jeffries and Aryan Simhadri as they step into worlds fit for gods, battle unforgettable creatures, and perform legendary stunts."},
                    {"id": "tt39172675", "medium": "screen", "title": "Percy Jackson and the Olympians Season 2: A Special Look", "ratingSource": "Cinemeta", "seriesId": "tt39172675", "type": "movie", "cover": "https://images.metahub.space/poster/medium/tt39172675/img", "releaseInfo": "2025", "synopsis": "Sail into the Sea of Monsters in this special look at 'Percy Jackson and the Olympians Season 2.'"},
                    {"id": "tt39387287", "medium": "screen", "title": "Percy Jackson and the Olympians Official Podcast", "ratingSource": "Cinemeta", "seriesId": "tt39387287", "type": "series", "cover": "saga/7c1746acf44e3af14467.jpg", "releaseInfo": "2025", "synopsis": "Hosted by Aryan Simhadri, it features behind-the-scenes stories, cast and crew interviews (including Rick Riordan), and fun insights that celebrate the world and fandom of Percy Jackson."}
                ],
                "square": false
            },
            {
                "key": "graphics",
                "title": "Graphic novel adaptations",
                "items": [
                    {"id": "gcd:1253869", "medium": "comic", "title": "The Lightning Thief (The Graphic Novel)", "ratingSource": "Grand Comics Database", "gcdId": 82911, "issueIds": [{"id": "1253869", "title": "The Lightning Thief (The Graphic Novel)"}, {"id": "1856849", "title": "The Lightning Thief (The Graphic Novel)"}, {"id": "1552424", "title": "The Lightning Thief (The Graphic Novel)"}, {"id": "1799807", "title": "The Lightning Thief (The Graphic Novel)"}, {"id": "2447424", "title": "The Lightning Thief (The Graphic Novel)"}], "catalogueUrl": "https://www.comics.org/issue/1253869/", "cover": "saga/0ab4950cabf33b491b1f.jpg"},
                    {"id": "gcd:1253870", "medium": "comic", "title": "The Sea of Monsters (The Graphic Novel)", "ratingSource": "Grand Comics Database", "gcdId": 82911, "issueIds": [{"id": "1253870", "title": "The Sea of Monsters (The Graphic Novel)"}, {"id": "1856853", "title": "The Sea of Monsters (The Graphic Novel)"}, {"id": "1552425", "title": "The Sea of Monsters (The Graphic Novel)"}, {"id": "1887340", "title": "The Sea of Monsters (The Graphic Novel)"}, {"id": "2447425", "title": "The Sea of Monsters (The Graphic Novel)"}], "catalogueUrl": "https://www.comics.org/issue/1253870/", "cover": ""},
                    {"id": "gcd:1253871", "medium": "comic", "title": "The Titan's Curse (The Graphic Novel)", "ratingSource": "Grand Comics Database", "gcdId": 82911, "issueIds": [{"id": "1253871", "title": "The Titan's Curse (The Graphic Novel)"}, {"id": "1856870", "title": "The Titan's Curse (The Graphic Novel)"}, {"id": "1619317", "title": "The Titan's Curse (The Graphic Novel)"}, {"id": "2027264", "title": "The Titan's Curse (The Graphic Novel)"}, {"id": "2447423", "title": "The Titan's Curse (The Graphic Novel)"}], "catalogueUrl": "https://www.comics.org/issue/1253871/", "cover": ""},
                    {"id": "gcd:1856742", "medium": "comic", "title": "The Battle of the Labyrinth (The Graphic Novel)", "ratingSource": "Grand Comics Database", "gcdId": 82911, "issueIds": [{"id": "1856742", "title": "The Battle of the Labyrinth (The Graphic Novel)"}, {"id": "1856923", "title": "The Battle of the Labyrinth (The Graphic Novel)"}, {"id": "1997082", "title": "The Battle of the Labyrinth (The Graphic Novel)"}], "catalogueUrl": "https://www.comics.org/issue/1856742/", "cover": "saga/fd0b6ebc9dfed276d767.jpg"},
                    {"id": "gcd:2010872", "medium": "comic", "title": "The Last Olympian (The Graphic Novel)", "ratingSource": "Grand Comics Database", "gcdId": 82911, "issueIds": [{"id": "2010872", "title": "The Last Olympian (The Graphic Novel)"}, {"id": "2010871", "title": "The Last Olympian (The Graphic Novel)"}, {"id": "2201110", "title": "The Last Olympian (The Graphic Novel)"}], "catalogueUrl": "https://www.comics.org/issue/2010872/", "cover": ""},
                    {"id": "gcd:1559054", "medium": "comic", "title": "The Lost Hero (The Graphic Novel)", "ratingSource": "Grand Comics Database", "gcdId": 100191, "issueIds": [{"id": "1559054", "title": "The Lost Hero (The Graphic Novel)"}, {"id": "1559055", "title": "The Lost Hero (The Graphic Novel)"}], "catalogueUrl": "https://www.comics.org/issue/1559054/", "cover": ""},
                    {"id": "gcd:1813960", "medium": "comic", "title": "The Son of Neptune (The Graphic Novel)", "ratingSource": "Grand Comics Database", "gcdId": 100189, "issueIds": [{"id": "1813960", "title": "The Son of Neptune (The Graphic Novel)"}], "catalogueUrl": "https://www.comics.org/issue/1813960/", "cover": "saga/614105193716eaf86750.jpg"},
                    {"id": "gcd:2570744", "medium": "comic", "title": "The Mark of Athena (The Graphic Novel)", "ratingSource": "Grand Comics Database", "gcdId": 100189, "issueIds": [{"id": "2570744", "title": "The Mark of Athena (The Graphic Novel)"}], "catalogueUrl": "https://www.comics.org/issue/2570744/", "cover": "saga/3d7c0cd7386644e87655.jpg"},
                    {"id": "gcd:2660434", "medium": "comic", "title": "The House of Hades (The Graphic Novel)", "ratingSource": "Grand Comics Database", "gcdId": 100189, "issueIds": [{"id": "2660434", "title": "The House of Hades (The Graphic Novel)"}], "catalogueUrl": "https://www.comics.org/issue/2660434/", "cover": "saga/d790d42445ef6a496acd.jpg"},
                    {"id": "gcd:1449139", "medium": "comic", "title": "The Red Pyramid (The Graphic Novel)", "ratingSource": "Grand Comics Database", "gcdId": 91716, "issueIds": [{"id": "1449139", "title": "The Red Pyramid (The Graphic Novel)"}, {"id": "1448226", "title": "The Red Pyramid (The Graphic Novel)"}], "catalogueUrl": "https://www.comics.org/issue/1449139/", "cover": ""},
                    {"id": "gcd:1449140", "medium": "comic", "title": "The Throne of Fire (The Graphic Novel)", "ratingSource": "Grand Comics Database", "gcdId": 91716, "issueIds": [{"id": "1449140", "title": "The Throne of Fire (The Graphic Novel)"}, {"id": "1448227", "title": "The Throne of Fire (The Graphic Novel)"}], "catalogueUrl": "https://www.comics.org/issue/1449140/", "cover": "saga/2dfbe65fc08c6c042a34.jpg"},
                    {"id": "gcd:1745899", "medium": "comic", "title": "The Serpent's Shadow (The Graphic Novel)", "ratingSource": "Grand Comics Database", "gcdId": 91716, "issueIds": [{"id": "1745899", "title": "The Serpent's Shadow (The Graphic Novel)"}, {"id": "1745898", "title": "The Serpent's Shadow (The Graphic Novel)"}], "catalogueUrl": "https://www.comics.org/issue/1745899/", "cover": "saga/7b1ad2b5a682a6dfda68.jpg"}
                ],
                "square": false
            },
            {
                "key": "alternate-books",
                "title": "Other editions",
                "items": [
                    {"id": "1291416802", "medium": "book", "title": "The Lightning Thief", "ratingSource": "Apple Books", "author": "Rick Riordan", "year": "2018", "cover": "saga/30c848ea42f708c5dd18.jpg", "synopsis": "Percy Jackson is about to be kicked out of boarding school . . . again. And that's the least of his troubles. Lately, mythological monsters and the gods of Mount Olympus seem to be walking straight out of the pages of Percy's Greek mythology textbook and into his life. And worse, he's angered a few of them. Zeus's master lightning bolt has been stolen, and Percy is the prime suspect. Now Percy and his friends have just ten days to find and return Zeus's stolen property and bring peace to a warring Mount Olympus. But to succeed on his quest, Percy will have to do more than catch the true thief: he must come to terms with the father who abandoned him; solve the riddle of the Oracle, which warns him of betrayal by a friend; and unravel a treachery more powerful than the gods themselves. This deluxe edition of the internationally best-selling first book in the Percy Jackson and the Olympians series, lavishly illustrated by series artist John Rocco, is a must-have for Riordan fans."},
                    {"id": "6471891156", "medium": "book", "title": "The Lightning Thief", "ratingSource": "Apple Books", "author": "Rick Riordan", "year": "2023", "cover": "saga/e9069a650a2e23d309a5.jpg", "synopsis": "The first book in the New York Times best-selling saga with a cover image and an 8-page photo insert from the Disney+ series! Read the book that launched Percy Jackson into the stratosphere before the Disney+ series comes out! \n   Lately, mythological monsters and the Olympian gods seem to be walking straight out of the pages of Percy Jackson's Greek mythology textbook and into his life. Zeus's master lightning bolt has been stolen, and Percy is the prime suspect. Percy and his friends have just ten days to find and return Zeus's stolen property and bring peace to a warring Mount Olympus. Whether you are new to Percy or a longtime fan, this tie-in eBook edition with full-color photos from the Disney+ series is a must-have for your library. "},
                    {"id": "1478978155", "medium": "book", "title": "Camp Jupiter Classified", "ratingSource": "Apple Books", "author": "Rick Riordan", "year": "2020", "cover": "saga/ed344b22bf9c7569de63.jpg"},
                    {"id": "6747759037", "medium": "book", "title": "The Crown of Ptolemy", "ratingSource": "Apple Books", "author": "Rick Riordan", "cover": "saga/4e31adb377ac3bf36b17.jpg", "synopsis": "In their first encounter, demigod Percy Jackson and magician Carter Kane had to battle a giant crocodile on Long Island. A month later, Annabeth Chase ran into Carter's sister, Sadie, on the A train to Rockaway, where the pair fought a god named Serapis. Now trouble is brewing again, this time on Governor's Island. An ancient Egyptian magician named Setne has come back from the dead and is experimenting with Egyptian and Greek magic, trying to become a god himself. He's so powerful and tricky that all four—Percy, Annabeth, Carter, and Sadie—have to team up against him. But their usual weapons and spells aren't going to cut it this time. Will the heroes be taken down by a wannabe god who looks like Elvis, or will they rise to the challenge? Told from Percy's point of view, this third demigod-magician crossover story has all of the spunk and action that Rick Riordan fans crave."},
                    {"id": "6828185529", "medium": "book", "title": "Percy Jackson and the Olympians: The Complete Series", "ratingSource": "Apple Books", "author": "Rick Riordan", "year": "2026", "cover": "saga/4f782750a24912c420bd.jpg", "synopsis": "The complete New York Times best-selling series, Percy Jackson &amp; the Olympians—now in ebook!\n   This digital edition of the complete Percy Jackson &amp; the Olympians series is a perfect gift for Percy fans, as well as readers just discovering this epic blockbuster adventure.\n   Including:\n   The Lightning Thief, Book One\n   The Sea of Monsters, Book Two\n   The Titan's Curse, Book Three\n   The Battle of the Labyrinth, Book Four\n   The Last Olympian, Book FiveThe Percy Jackson Live Action Series is now on Disney+."}
                ],
                "square": false
            }
        ],
        "gallery": [
            {"title": "Percy Jackson & the Olympians: The Lightning Thief", "cover": "saga/b68e5bb746af1f987a53.jpg"},
            {"title": "Percy Jackson: Sea of Monsters", "cover": "saga/7680ceb9b08b6da2d04f.jpg"},
            {"title": "Percy Jackson and the Olympians", "cover": "saga/eab260db9db7479126ac.jpg"}
        ],
        "editions": [
            {"key": "Jesse Bernstein", "name": "Jesse Bernstein", "label": "", "portrait": "saga/3e3374d77ac314881954.jpg"},
            {"key": "Joshua Swanson", "name": "Joshua Swanson", "label": "", "portrait": "saga/f54581aeb163ee7bea8d.jpg"},
            {"key": "Sean Welsh Brown & Rainy Fields & Avi Roque", "name": "Sean Welsh Brown & Rainy Fields & Avi Roque", "label": "", "portrait": "saga/6e9a2e43cfa0ceac2ef4.jpg"},
            {"key": "Nick Chamian", "name": "Nick Chamian", "label": "", "portrait": "saga/a0b726101f681e65e681.jpg"},
            {"key": "Rick Riordan & Jesse Bernstein & Nick Chamian & Aaron Groben & Joshua Swanson", "name": "Rick Riordan & Jesse Bernstein & Nick Chamian & Aaron Groben & Joshua Swanson", "label": "", "portrait": "saga/ec1c6c9ef363115f28f5.jpg"},
            {"key": "Grace Capeless & James Fouhey", "name": "Grace Capeless & James Fouhey", "label": "", "portrait": "saga/07b093e3c387ce1bf740.jpg"},
            {"key": "Jane Collingwood & Joseph May", "name": "Jane Collingwood & Joseph May", "label": "", "portrait": "saga/973c936f781196d6665a.jpg"},
            {"key": "Katherine Kellgren & Kevin R. Free", "name": "Katherine Kellgren & Kevin R. Free", "label": "", "portrait": "saga/ab2f5cf0fa8efba5be4a.jpg"},
            {"key": "Kevin R. Free & Fiona Hardingham & Donnabella Mortel & Kaleo Griffith & Jason Culp & Rob Shapiro", "name": "Kevin R. Free & Fiona Hardingham & Donnabella Mortel & Kaleo Griffith & Jason Culp & Rob Shapiro", "label": "", "portrait": "saga/488fc7f4607ac98a093e.jpg"},
            {"key": "Rick Riordan", "name": "Rick Riordan", "label": "", "portrait": "saga/50b6ae2183eeba29e252.jpg"},
            {"key": "Christopher Guetig", "name": "Christopher Guetig", "label": "", "portrait": "saga/9a56e0203a1388a96eb7.jpg"},
            {"key": "Kieran Culkin", "name": "Kieran Culkin", "label": "", "portrait": "saga/18569c525e9fb8337d98.jpg"},
            {"key": "Michael Crouch", "name": "Michael Crouch", "label": "", "portrait": "saga/029dac1ea948c0bd9758.jpg"},
            {"key": "Bahni Turpin & Devon Sorvari & Larry Herron & Nick Chamian & Paul Boehmer & Robertson Dean & Sile Bermingham & Stephen Graybill & Will Damron", "name": "Bahni Turpin & Devon Sorvari & Larry Herron & Nick Chamian & Paul Boehmer & Robertson Dean & Sile Bermingham & Stephen Graybill & Will Damron", "label": "", "portrait": "saga/07c9f8216771efba7b57.jpg"},
            {"key": "Various", "name": "Various", "label": "", "portrait": "saga/12a76bbf47ba07cdebed.jpg"},
            {"key": "Robbie Daymond", "name": "Robbie Daymond", "label": "", "portrait": "saga/3ee1a1216fcf6f107d0f.jpg"},
            {"key": "Erin Cahill", "name": "Erin Cahill", "label": "", "portrait": "saga/0fe7f2dc80ea9a7e341c.jpg"},
            {"key": "A.J. Beckles", "name": "A.J. Beckles", "label": "", "portrait": "saga/b3e95d1815102a57d2d3.jpg"},
            {"key": "A.J. Beckles & Mieko Gavia", "name": "A.J. Beckles & Mieko Gavia", "label": "", "portrait": "saga/1d2403579d5b87a9f043.jpg"}
        ],
        "facts": [
            {"label": "Creator", "value": "Rick Riordan"},
            {"label": "Books", "value": "52"},
            {"label": "Screen titles", "value": "6"},
            {"label": "Audio recordings", "value": "54"}
        ],
        "feature": {
            "title": "Percy Jackson and the Olympians · Season 3",
            "trailer": "UrJmNU1GeMg",
            "cover": "https://images.metahub.space/background/medium/tt12324366/img",
            "credit": "Disney+"
        }
    },
    "Dune": {
        "title": "Dune",
        "summary": "Start with Frank Herbert’s six novels, or explore the expanded saga by series. The films and television adaptations have their own poster wall.",
        "order": ["novels", "films", "audiobooks", "soundtracks", "beyond", "featured", "gallery", "information"],
        "screenLabel": "Films & TV",
        "bookGroups": [
            {
                "title": "Frank Herbert original six",
                "items": [
                    {"id": "597944491", "medium": "book", "title": "Dune", "ratingSource": "Apple Books", "author": "Frank Herbert", "cover": "saga/e50d3260f94e17d34470.jpg"},
                    {"id": "357914731", "medium": "book", "title": "Dune Messiah", "ratingSource": "Apple Books", "author": "Frank Herbert", "cover": "saga/184c62a8052fe19cfb99.jpg"},
                    {"id": "357987322", "medium": "book", "title": "Children of Dune", "ratingSource": "Apple Books", "author": "Frank Herbert", "cover": "saga/392f0eb752527654010b.jpg"},
                    {"id": "357969577", "medium": "book", "title": "God Emperor of Dune", "ratingSource": "Apple Books", "author": "Frank Herbert", "cover": "saga/586b03701d983126f6f2.jpg"},
                    {"id": "357994537", "medium": "book", "title": "Heretics of Dune", "ratingSource": "Apple Books", "author": "Frank Herbert", "cover": "saga/f7a48bf9f0055c31c3a9.jpg"},
                    {"id": "396269736", "medium": "book", "title": "Chapterhouse: Dune", "ratingSource": "Apple Books", "author": "Frank Herbert", "cover": "saga/90881123c27decfd93be.jpg"}
                ]
            },
            {
                "title": "Prelude to Dune",
                "items": [
                    {"id": "422546785", "medium": "book", "title": "Dune: House Atreides", "ratingSource": "Apple Books", "author": "Brian Herbert, Kevin J. Anderson", "cover": "saga/b7d3a5d3ad31e96064c3.jpg"},
                    {"id": "420037363", "medium": "book", "title": "Dune: House Harkonnen", "ratingSource": "Apple Books", "author": "Brian Herbert, Kevin J. Anderson", "cover": "saga/2c397dc2747aa321e879.jpg"},
                    {"id": "421043315", "medium": "book", "title": "Dune: House Corrino", "ratingSource": "Apple Books", "author": "Brian Herbert, Kevin J. Anderson", "cover": "saga/6a13850b3c5215c4c230.jpg"}
                ]
            },
            {
                "title": "Legends of Dune",
                "items": [
                    {"id": "386006491", "medium": "book", "title": "Dune: The Butlerian Jihad", "ratingSource": "Apple Books", "author": "Brian Herbert, Kevin J. Anderson", "cover": "saga/eb6d895df2662ca79047.jpg"},
                    {"id": "380490616", "medium": "book", "title": "Dune: The Machine Crusade", "ratingSource": "Apple Books", "author": "Brian Herbert, Kevin J. Anderson", "cover": "saga/19448873e62994d39c4d.jpg"},
                    {"id": "378318505", "medium": "book", "title": "Dune: The Battle of Corrin", "ratingSource": "Apple Books", "author": "Brian Herbert, Kevin J. Anderson", "cover": "saga/23c0bfaa1034f3cb3730.jpg"}
                ]
            },
            {
                "title": "Sequels",
                "items": [
                    {"id": "385974372", "medium": "book", "title": "Hunters of Dune", "ratingSource": "Apple Books", "author": "Brian Herbert, Kevin J. Anderson", "cover": "saga/570dd5d1711967427ce1.jpg"},
                    {"id": "385999225", "medium": "book", "title": "Sandworms of Dune", "ratingSource": "Apple Books", "author": "Brian Herbert, Kevin J. Anderson", "cover": "saga/ba2e97491b3833882099.jpg"}
                ]
            },
            {
                "title": "Heroes of Dune",
                "items": [
                    {"id": "385986549", "medium": "book", "title": "Paul of Dune", "ratingSource": "Apple Books", "author": "Brian Herbert, Kevin J. Anderson", "cover": "saga/3c2b4a775cd14ebc73f0.jpg"},
                    {"id": "383911722", "medium": "book", "title": "The Winds of Dune", "ratingSource": "Apple Books", "author": "Brian Herbert, Kevin J. Anderson", "cover": "saga/bfd1a7108b732ed77a80.jpg"}
                ]
            },
            {
                "title": "Great Schools of Dune",
                "items": [
                    {"id": "458310787", "medium": "book", "title": "Sisterhood of Dune", "ratingSource": "Apple Books", "author": "Brian Herbert, Kevin J. Anderson", "cover": "saga/cd1e8143e216be6d5fb6.jpg"},
                    {"id": "721309603", "medium": "book", "title": "Mentats of Dune", "ratingSource": "Apple Books", "author": "Brian Herbert, Kevin J. Anderson", "cover": "saga/8db570aa5ae40ace1e1f.jpg"},
                    {"id": "1090886078", "medium": "book", "title": "Navigators of Dune", "ratingSource": "Apple Books", "author": "Brian Herbert, Kevin J. Anderson", "cover": "saga/267a79ca0696708c837f.jpg"}
                ]
            },
            {
                "title": "Caladan trilogy",
                "items": [
                    {"id": "1521273946", "medium": "book", "title": "Dune: The Duke of Caladan", "ratingSource": "Apple Books", "author": "Brian Herbert, Kevin J. Anderson", "cover": "saga/98ca5c526eecd40a3fa0.jpg"},
                    {"id": "1544784908", "medium": "book", "title": "Dune: The Lady of Caladan", "ratingSource": "Apple Books", "author": "Brian Herbert, Kevin J. Anderson", "cover": "saga/c248f7c0a1e48ed8b6b2.jpg"},
                    {"id": "1600083328", "medium": "book", "title": "Dune: The Heir of Caladan", "ratingSource": "Apple Books", "author": "Brian Herbert, Kevin J. Anderson", "cover": "saga/d75d26fb71ea734bd551.jpg"}
                ]
            },
            {
                "title": "Standalone prelude",
                "items": [
                    {"id": "6446494513", "medium": "book", "title": "Princess of Dune", "ratingSource": "Apple Books", "author": "Brian Herbert, Kevin J. Anderson", "cover": "saga/b7baed12fd577ab80d78.jpg"}
                ]
            }
        ],
        "screenGroups": [
            {
                "title": "Villeneuve films",
                "items": [
                    {"id": "tt1160419", "medium": "screen", "title": "Dune", "ratingSource": "Cinemeta", "seriesId": "tt1160419", "type": "movie", "cover": "saga/35166da4476fc523cd5d.jpg", "releaseInfo": "2021"},
                    {"id": "tt15239678", "medium": "screen", "title": "Dune: Part Two", "ratingSource": "Cinemeta", "seriesId": "tt15239678", "type": "movie", "cover": "saga/5d6984908ddbc46c359d.jpg", "releaseInfo": "2024"},
                    {"id": "tt31378509", "medium": "screen", "title": "Dune: Part Three", "ratingSource": "Cinemeta", "seriesId": "tt31378509", "type": "movie", "cover": "saga/71fd83d54031cc3d25e2.jpg", "releaseInfo": "2026", "synopsis": "Scheduled for December 2026. Not yet released."}
                ]
            },
            {
                "title": "David Lynch film",
                "items": [
                    {"id": "tt0087182", "medium": "screen", "title": "Dune", "ratingSource": "Cinemeta", "seriesId": "tt0087182", "type": "movie", "cover": "saga/dd622ade1b744b98e2a2.jpg", "releaseInfo": "1984"}
                ]
            },
            {
                "title": "Television miniseries",
                "items": [
                    {"id": "tt0142032", "medium": "screen", "title": "Frank Herbert's Dune (2000)", "ratingSource": "Cinemeta", "seriesId": "tt0142032", "type": "series", "cover": "saga/0d648e275553560a3bf6.jpg", "releaseInfo": "2000"},
                    {"id": "tt0287839", "medium": "screen", "title": "Frank Herbert's Children of Dune (2003)", "ratingSource": "Cinemeta", "seriesId": "tt0287839", "type": "series", "cover": "saga/9c2bef8e6d6835f015ec.jpg", "releaseInfo": "2003"}
                ]
            },
            {
                "title": "Dune: Prophecy",
                "items": [
                    {"id": "tt10466872:1", "medium": "screen", "title": "Dune: Prophecy · Season 1", "ratingSource": "Cinemeta", "seriesId": "tt10466872", "type": "series", "cover": "saga/073bb2369018839e68c6.jpg", "releaseInfo": "2024", "requestedSeason": 1}
                ]
            }
        ],
        "recordings": [
            {"id": "audiosilo:dune-house-atreides-house-trilogy-book-1:scott-brick-2009", "medium": "audiobook", "title": "House Atreides", "ratingSource": "AudioSilo", "workId": "dune-house-atreides-house-trilogy-book-1", "recordingId": "scott-brick-2009", "author": "Brian Herbert, Kevin J. Anderson", "year": "2009", "narrator": "Scott Brick", "synopsis": "Scott Brick", "cover": "saga/7004e7927891c24dd795.jpg", "editionKeys": ["Scott Brick"]},
            {"id": "audiosilo:house-harkonnen-house-trilogy-book-2:scott-brick-2009", "medium": "audiobook", "title": "House Harkonnen", "ratingSource": "AudioSilo", "workId": "house-harkonnen-house-trilogy-book-2", "recordingId": "scott-brick-2009", "author": "Brian Herbert, Kevin J. Anderson", "year": "2009", "narrator": "Scott Brick", "synopsis": "Scott Brick", "cover": "saga/91339a584927ebdaaa54.jpg", "editionKeys": ["Scott Brick"]},
            {"id": "audiosilo:dune-the-butlerian-jihad:scott-brick-2003", "medium": "audiobook", "title": "The Butlerian Jihad", "ratingSource": "AudioSilo", "workId": "dune-the-butlerian-jihad", "recordingId": "scott-brick-2003", "author": "Brian Herbert, Kevin J. Anderson", "year": "2003", "narrator": "Scott Brick", "synopsis": "Scott Brick", "cover": "saga/a54d5084d70b70382f84.jpg", "editionKeys": ["Scott Brick"]},
            {"id": "audiosilo:dune-the-machine-crusade:scott-brick-2021", "medium": "audiobook", "title": "The Machine Crusade", "ratingSource": "AudioSilo", "workId": "dune-the-machine-crusade", "recordingId": "scott-brick-2021", "author": "Brian Herbert, Kevin J. Anderson", "year": "2021", "narrator": "Scott Brick", "synopsis": "Scott Brick", "cover": "saga/ae88c369495923b22f04.jpg", "editionKeys": ["Scott Brick"]},
            {"id": "audiosilo:dune-the-battle-of-corrin:scott-brick-2004", "medium": "audiobook", "title": "The Battle of Corrin", "ratingSource": "AudioSilo", "workId": "dune-the-battle-of-corrin", "recordingId": "scott-brick-2004", "author": "Brian Herbert, Kevin J. Anderson", "year": "2004", "narrator": "Scott Brick", "synopsis": "Scott Brick", "cover": "saga/e2dc6747d3c64de3ff00.jpg", "editionKeys": ["Scott Brick"]},
            {"id": "audiosilo:sisterhood-of-dune:scott-brick-2021", "medium": "audiobook", "title": "Sisterhood of Dune", "ratingSource": "AudioSilo", "workId": "sisterhood-of-dune", "recordingId": "scott-brick-2021", "author": "Brian Herbert, Kevin J. Anderson", "year": "2021", "narrator": "Scott Brick", "synopsis": "Scott Brick", "cover": "saga/5de585d8799b252a93e2.jpg", "editionKeys": ["Scott Brick"]},
            {"id": "audiosilo:mentats-of-dune:scott-brick-2014", "medium": "audiobook", "title": "Mentats of Dune", "ratingSource": "AudioSilo", "workId": "mentats-of-dune", "recordingId": "scott-brick-2014", "author": "Brian Herbert, Kevin J. Anderson", "year": "2014", "narrator": "Scott Brick", "synopsis": "Scott Brick", "cover": "saga/c0274cd783f1b281cdd4.jpg", "editionKeys": ["Scott Brick"]},
            {"id": "audiosilo:navigators-of-dune:scott-brick-2016", "medium": "audiobook", "title": "Navigators of Dune", "ratingSource": "AudioSilo", "workId": "navigators-of-dune", "recordingId": "scott-brick-2016", "author": "Brian Herbert, Kevin J. Anderson", "year": "2016", "narrator": "Scott Brick", "synopsis": "Scott Brick", "cover": "saga/169da278b00113a4f16d.jpg", "editionKeys": ["Scott Brick"]},
            {"id": "audiosilo:paul-of-dune:scott-brick-2008", "medium": "audiobook", "title": "Paul of Dune", "ratingSource": "AudioSilo", "workId": "paul-of-dune", "recordingId": "scott-brick-2008", "author": "Brian Herbert, Kevin J. Anderson", "year": "2008", "narrator": "Scott Brick", "synopsis": "Scott Brick", "cover": "saga/0dac3c2c1b8f2bcdf547.jpg", "editionKeys": ["Scott Brick"]},
            {"id": "audiosilo:the-winds-of-dune:scott-brick-2021", "medium": "audiobook", "title": "The Winds of Dune", "ratingSource": "AudioSilo", "workId": "the-winds-of-dune", "recordingId": "scott-brick-2021", "author": "Kevin J. Anderson, Brian Herbert", "year": "2021", "narrator": "Scott Brick", "synopsis": "Scott Brick", "cover": "saga/7be515ba5fe21b10a2c3.jpg", "editionKeys": ["Scott Brick"]},
            {"id": "audiosilo:princess-of-dune:scott-brick-2023", "medium": "audiobook", "title": "Princess of Dune", "ratingSource": "AudioSilo", "workId": "princess-of-dune", "recordingId": "scott-brick-2023", "author": "Brian Herbert, Kevin J. Anderson", "year": "2023", "narrator": "Scott Brick", "synopsis": "Scott Brick", "cover": "saga/ca9f551f9ca13526b780.jpg", "editionKeys": ["Scott Brick"]},
            {"id": "audiosilo:dune-the-duke-of-caladan:scott-brick-2020", "medium": "audiobook", "title": "The Duke of Caladan", "ratingSource": "AudioSilo", "workId": "dune-the-duke-of-caladan", "recordingId": "scott-brick-2020", "author": "Brian Herbert, Kevin J. Anderson", "year": "2020", "narrator": "Scott Brick", "synopsis": "Scott Brick", "cover": "saga/000d313ed237120761e1.jpg", "editionKeys": ["Scott Brick"]},
            {"id": "audiosilo:dune-the-lady-of-caladan:scott-brick-2021", "medium": "audiobook", "title": "The Lady of Caladan", "ratingSource": "AudioSilo", "workId": "dune-the-lady-of-caladan", "recordingId": "scott-brick-2021", "author": "Brian Herbert, Kevin J. Anderson", "year": "2021", "narrator": "Scott Brick", "synopsis": "Scott Brick", "cover": "saga/111f8b81b1b4abc93f64.jpg", "editionKeys": ["Scott Brick"]},
            {"id": "audiosilo:dune-the-heir-of-caladan:scott-brick-2022", "medium": "audiobook", "title": "The Heir of Caladan", "ratingSource": "AudioSilo", "workId": "dune-the-heir-of-caladan", "recordingId": "scott-brick-2022", "author": "Brian Herbert, Kevin J. Anderson", "year": "2022", "narrator": "Scott Brick", "synopsis": "Scott Brick", "cover": "saga/458a5e53e6fabe8c97e2.jpg", "editionKeys": ["Scott Brick"]},
            {"id": "audiosilo:hunters-of-dune:scott-brick-2006", "medium": "audiobook", "title": "Hunters of Dune", "ratingSource": "AudioSilo", "workId": "hunters-of-dune", "recordingId": "scott-brick-2006", "author": "Brian Herbert, Kevin J. Anderson", "year": "2006", "narrator": "Scott Brick", "synopsis": "Scott Brick", "cover": "saga/fcd463efd00d632ff563.jpg", "editionKeys": ["Scott Brick"]},
            {"id": "audiosilo:sandworms-of-dune:scott-brick-2021", "medium": "audiobook", "title": "Sandworms of Dune", "ratingSource": "AudioSilo", "workId": "sandworms-of-dune", "recordingId": "scott-brick-2021", "author": "Brian Herbert, Kevin J. Anderson", "year": "2021", "narrator": "Scott Brick", "synopsis": "Scott Brick", "cover": "saga/43f70c23a71434880d00.jpg", "editionKeys": ["Scott Brick"]},
            {"id": "audiosilo:dune:byron-jennings-2007", "medium": "audiobook", "title": "Dune", "ratingSource": "AudioSilo", "workId": "dune", "recordingId": "byron-jennings-2007", "author": "Frank Herbert", "year": "2007", "narrator": "Ensemble recordings", "synopsis": "Byron Jennings, David R. Gordon, Euan Morton, Ilyana Kadushin, Jason Culp, Kent Broadhurst, Oliver Wyman, Orlagh Cassidy, Patricia Kilgarriff, Scott Brick, Scott Sowers, Simon Vance", "cover": "saga/274768bdc4c52d6ebdf9.jpg", "editionKeys": ["Ensemble recordings"]},
            {"id": "audiosilo:dune-messiah:scott-brick-2007", "medium": "audiobook", "title": "Dune Messiah", "ratingSource": "AudioSilo", "workId": "dune-messiah", "recordingId": "scott-brick-2007", "author": "Frank Herbert", "year": "2007", "narrator": "Ensemble recordings", "synopsis": "Scott Brick, Katherine Kellgren, Euan Morton, Simon Vance", "cover": "saga/c711c94b5f7df0dc4665.jpg", "editionKeys": ["Ensemble recordings"]},
            {"id": "audiosilo:children-of-dune:scott-brick-2008", "medium": "audiobook", "title": "Children of Dune", "ratingSource": "AudioSilo", "workId": "children-of-dune", "recordingId": "scott-brick-2008", "author": "Frank Herbert", "year": "2008", "narrator": "Ensemble recordings", "synopsis": "Scott Brick, Simon Vance", "cover": "saga/28dbe602e162a695880f.jpg", "editionKeys": ["Ensemble recordings"]},
            {"id": "audiosilo:god-emperor-of-dune:simon-vance-2007", "medium": "audiobook", "title": "God Emperor of Dune", "ratingSource": "AudioSilo", "workId": "god-emperor-of-dune", "recordingId": "simon-vance-2007", "author": "Frank Herbert", "year": "2007", "narrator": "Simon Vance, Scott Brick & Katherine Kellgren", "synopsis": "Simon Vance", "cover": "saga/bbb595ff04debc0ed93b.jpg", "editionKeys": ["Simon Vance, Scott Brick & Katherine Kellgren"]},
            {"id": "audiosilo:heretics-of-dune:simon-vance-2008-2", "medium": "audiobook", "title": "Heretics of Dune", "ratingSource": "AudioSilo", "workId": "heretics-of-dune", "recordingId": "simon-vance-2008-2", "author": "Frank Herbert", "year": "2008", "narrator": "Simon Vance", "synopsis": "Simon Vance", "cover": "saga/fc70930c285a9ba85bf1.jpg", "editionKeys": ["Simon Vance"]},
            {"id": "audiosilo:chapterhouse-dune:euan-morton-2009", "medium": "audiobook", "title": "Chapterhouse: Dune", "ratingSource": "AudioSilo", "workId": "chapterhouse-dune", "recordingId": "euan-morton-2009", "author": "Frank Herbert", "year": "2009", "narrator": "Ensemble recordings", "synopsis": "Euan Morton, Katherine Kellgren, Scott Brick, Simon Vance", "cover": "saga/9144fe9f0f701517be79.jpg", "editionKeys": ["Ensemble recordings"]},
            {"id": "audiosilo:the-dune-audio-collection:frank-herbert-2007", "medium": "audiobook", "title": "The Dune Audio Collection", "ratingSource": "AudioSilo", "workId": "the-dune-audio-collection", "recordingId": "frank-herbert-2007", "author": "Frank Herbert", "year": "2007", "narrator": "Frank Herbert", "synopsis": "Frank Herbert", "cover": "saga/eef346af599b5beb9033.jpg", "editionKeys": ["Frank Herbert"]}
        ],
        "albums": [
            {"id": "MPREb_kpQzTGLELYP", "medium": "music", "title": "Dune (Original Motion Picture Soundtrack)", "ratingSource": "YouTube Music", "browseId": "MPREb_kpQzTGLELYP", "artists": ["Hans Zimmer"], "year": "2021", "cover": "saga/5fe71b5577d67bfd59ef.jpg"},
            {"id": "MPREb_3Yu1D2in5OR", "medium": "music", "title": "The Dune Sketchbook (Music from the Soundtrack)", "ratingSource": "YouTube Music", "browseId": "MPREb_3Yu1D2in5OR", "artists": ["Hans Zimmer"], "year": "2021", "cover": "saga/38fc55d81321c1582b08.jpg"},
            {"id": "MPREb_6fxt2Q52AhX", "medium": "music", "title": "Dune: Part Two (Original Motion Picture Soundtrack)", "ratingSource": "YouTube Music", "browseId": "MPREb_6fxt2Q52AhX", "artists": ["Hans Zimmer"], "year": "2024", "cover": "saga/88f831e5c1c8ceba9e03.jpg"},
            {"id": "MPREb_88YX9xY1JKT", "medium": "music", "title": "Dune (Original Motion Picture Soundtrack)", "ratingSource": "YouTube Music", "browseId": "MPREb_88YX9xY1JKT", "artists": ["Toto"], "year": "1984", "cover": "saga/848e107586c765710a38.jpg"},
            {"id": "MPREb_YgcAePbOBdg", "medium": "music", "title": "Frank Herbert's DUNE - Original Soundtrack from the Sci-Fi Channel MiniSeries", "ratingSource": "YouTube Music", "browseId": "MPREb_YgcAePbOBdg", "artists": ["Graeme Revell"], "year": "2001", "cover": "saga/44a5356aaaae8c58c67b.jpg"},
            {"id": "MPREb_08nXD2vJOgF", "medium": "music", "title": "Children Of Dune (Original Television Soundtrack)", "ratingSource": "YouTube Music", "browseId": "MPREb_08nXD2vJOgF", "artists": ["Brian Tyler"], "year": "2002", "cover": "saga/1eb37aabf8ec159adc5d.jpg"},
            {"id": "MPREb_pk1ORYakw7f", "medium": "music", "title": "Dune: Prophecy (Soundtrack from the HBO® Original Series)", "ratingSource": "YouTube Music", "browseId": "MPREb_pk1ORYakw7f", "artists": ["Volker Bertelmann"], "year": "2024", "cover": "saga/2b1d749e7a3614438abd.jpg"}
        ],
        "shelves": [
            {
                "key": "companion-recordings",
                "title": "Companion audiobooks",
                "items": [
                    {"id": "audiosilo:the-road-to-dune:scott-brick-2005", "medium": "audiobook", "title": "The Road to Dune", "ratingSource": "AudioSilo", "workId": "the-road-to-dune", "recordingId": "scott-brick-2005", "author": "Frank Herbert, Brian Herbert, Kevin J. Anderson", "year": "2005", "narrator": "Scott Brick", "synopsis": "Scott Brick", "cover": "saga/102834912ce30cdabb98.jpg"},
                    {"id": "audiosilo:tales-of-dune-expanded-edition:scott-brick-2018", "medium": "audiobook", "title": "Tales of Dune: Expanded Edition", "ratingSource": "AudioSilo", "workId": "tales-of-dune-expanded-edition", "recordingId": "scott-brick-2018", "author": "Brian Herbert, Kevin J. Anderson", "year": "2018", "narrator": "Scott Brick", "synopsis": "Scott Brick", "cover": "saga/6c21001437391dc859fa.jpg"},
                    {"id": "audiosilo:sands-of-dune:scott-brick-2022", "medium": "audiobook", "title": "Sands of Dune", "ratingSource": "AudioSilo", "workId": "sands-of-dune", "recordingId": "scott-brick-2022", "author": "Brian Herbert, Kevin J. Anderson", "year": "2022", "narrator": "Scott Brick", "synopsis": "Scott Brick", "cover": "saga/834d342fb3e18e545c8e.jpg"},
                    {"id": "audiosilo:dreamer-of-dune:scott-brick-2022", "medium": "audiobook", "title": "Dreamer of Dune", "ratingSource": "AudioSilo", "workId": "dreamer-of-dune", "recordingId": "scott-brick-2022", "author": "Brian Herbert", "year": "2022", "narrator": "Scott Brick", "synopsis": "Scott Brick", "cover": "saga/f27ae38bd2a4e834b534.jpg"}
                ],
                "square": true
            },
            {
                "key": "companion-books",
                "title": "Companion books",
                "items": [
                    {"id": "1163763702", "medium": "book", "title": "Dune: Red Plague", "ratingSource": "Apple Books", "year": "2016", "cover": "saga/0614405114bed55e1a98.jpg", "synopsis": "New York Times bestselling authors Brian Herbert and Kevin J. Anderson continue Frank Herbert's science fiction Dune epic with this Tor.com original story, Dune: Red Plague. A fatal red plague is spreading among the people of Walgis, a world that has joined the anti-technology Butlerian movement, led by Manford Torondo. As the population continues to suffer and die from the disease, hope arrives in the form of vaccines transported by Venport Holdings. But Torondo believes Venport's act of charity is actually Walgis's test of faith...At the Publisher's request, this title is being sold without Digital Rights Management Software (DRM) applied."},
                    {"id": "6443118095", "medium": "book", "title": "Tales of Dune", "ratingSource": "Apple Books", "year": "2017", "cover": "saga/57c406d60a3b2fbb749f.jpg", "synopsis": "Eight epic science fiction tales set in the breathtaking world of Dune.Brian Herbert and Kevin J. Anderson have written thirteen international bestselling novels set in this epic universe. But the wealth of material leaves many side tales or interesting ideas that can be told, hors d'oeuvres to accompany the exotic main course.Sometimes, a short story is exactly what's needed.Tales of Dune collects eight of Herbert and Anderson's Dune short stories, ranging from the period of the Butlerian Jihad, to the time of young Paul Atreides, to a story set during the events of the novel Dune, to the very end of Frank Herbert's future history.These are the missing pieces in the epic of Dune.Includes the stories:\"Hunting Harkonnens\"\"Whipping Mek\"\"The Faces of a Martyr\"\"Red Plague\"\"Wedding Silk\"\"A Whisper of Calandan Seas\"\"Sea Child\"\"Treasure in the Sand\""},
                    {"id": "1580395880", "medium": "book", "title": "Sands of Dune", "ratingSource": "Apple Books", "year": "2022", "cover": "saga/cbf0f6169be58ddc1813.jpg", "synopsis": "Collected for the first time, these Dune novellas by bestselling authors Brian Herbert and Kevin J. Anderson shine a light upon the darker corners of the Dune universe. Spanning space and time, Sands of Dune is essential reading for any fan of the series.The world of Dune has shaped an entire generation of science fiction. From the sand blasted world of Arrakis, to the splendor of the imperial homeworld of Kaitain, readers have lived in a universe of treachery and wonder.Now, these stories expand on the Dune universe, telling of the lost years of Gurney Halleck as he works with smugglers on Arrakis in a deadly gambit for revenge; inside the ranks of the Sardaukar as the child of a betrayed nobleman becomes one of the Emperor’s most ruthless fighters; a young firebrand Fremen woman, a guerrilla fighter against the ruthless Harkonnens, who will one day become Shadout Mapes.At the Publisher's request, this title is being sold without Digital Rights Management Software (DRM) applied."},
                    {"id": "424009229", "medium": "book", "title": "The Road to Dune", "ratingSource": "Apple Books", "year": "2005", "cover": "saga/53cd819e02ceede50c53.jpg", "synopsis": "Embark on a Journey Through the Dune Universe with Unpublished Chapters, Original Stories, and a New NovellaThe Road to Dune is an essential companion for any fan of Frank Herbert's Dune, offering a wealth of insider information and never-before-published content. This collection includes deleted chapters and scenes from Dune and Dune Messiah, correspondence between Frank Herbert and renowned editor John W. Campbell Jr., and \"They Stopped the Moving Sands,\" the article that inspired the Dune saga.Readers will also discover a trove of original material, including excerpts from Frank Herbert's letters chronicling his journey to publish his groundbreaking work and \"Spice Planet,\" an all-new 60,000-word novella by Brian Herbert and Kevin J. Anderson based on Frank Herbert's own outline.The Road to Dune is a must-have addition to any science fiction collection, offering unparalleled insights into the making of the best-selling science fiction novel of all time. Step inside the minds of the creators and explore the rich tapestry of the Dune universe as never before.At the Publisher's request, this title is being sold without Digital Rights Management Software (DRM) applied."},
                    {"id": "385982679", "medium": "book", "title": "Dreamer of Dune: The Biography of Frank Herbert", "ratingSource": "Apple Books", "year": "2003", "cover": "saga/f42f1a64e5d36eb4991f.jpg", "synopsis": "Everyone knows Frank Herbert's Dune.This amazing and complex epic, combining politics, religion, human evolution, and ecology, has captured the imagination of generations of readers. One of the most popular science fiction novels ever written, it has become a worldwide phenomenon, winning awards, selling millions of copies around the world. In the prophetic year of 1984, Dune was made into a motion picture directed by David Lynch, and it has recently been produced as a three-part miniseries on the Sci-Fi Channel. Though he is best remembered for Dune, Frank Herbert was the author of more than twenty books at the time of his tragic death in 1986, including such classic novels as The Green Brain, The Santaroga Barrier, The White Plague and Dosadi Experiment.Brian Herbert, Frank Herbert's eldest son, tells the provocative story of his father's extraordinary life in this honest and loving chronicle. He has also brought to light all the events in Herbert's life that would find their way into speculative fiction's greatest epic.From his early years in Tacoma, Washington, and his education at the University of Washington, Seattle, and in the Navy, through the years of trying his hand as a TV cameraman, radio commentator, reporter, and editor of several West Coast newspaper, to the difficult years of poverty while struggling to become a published writer, Herbert worked long and hard before finding success after the publication of Dune in 1965. Brian Herbert writes about these years with a truthful intensity that brings every facet of his father's brilliant, and sometimes troubled, genius to full light.Insightful and provocative, containing family photos never published anywhere, this absorbing biography offers Brian Herbert's unique personal perspective on one of the most enigmatic and creative talents of our time.Dreamer of Dune is a 2004 Hugo Award Nominee for Best Related Work.At the Publisher's request, this title is being sold without Digital Rights Management Software (DRM) applied."},
                    {"id": "1601704872", "medium": "book", "title": "The Art and Soul of Dune", "ratingSource": "Apple Books", "year": "2021", "cover": "saga/f232383d8e94acbda5ce.jpg", "synopsis": "Immerse yourself in the world of Denis Villeneuve’s Dune and discover the incredible creative journey that brought Frank Herbert’s iconic novel to the big screen.Frank Herbert’s science fiction classic&#xa0;Dune&#xa0;has been brought to life like never before in the breathtaking film adaptation from acclaimed director Denis Villeneuve (Blade Runner 2049, Arrival). Now fans can be part of this creative journey with&#xa0;The Art and Soul of Dune, the official companion to the hugely anticipated movie event.Written by Dune executive producer Tanya Lapointe, this visually dazzling exploration of the filmmaking process gives unparalleled insight into the project’s genesis—from its striking environmental and creature designs to its intricate costume concepts and landmark digital effects.&#xa0;The Art and Soul of Dune&#xa0;also features exclusive interviews with key members of the cast and crew, including Denis Villeneuve, Timothée Chalamet, Rebecca Ferguson, Oscar Isaac, and many more, delivering a uniquely candid account of the hugely ambitious international shoot. Showcasing Villeneuve’s visionary approach to realizing Herbert’s science fiction classic,&#xa0;The Art and Soul of Dune&#xa0;is an essential companion to the director’s latest masterpiece."},
                    {"id": "6477788506", "medium": "book", "title": "The Art and Soul of Dune: Part Two", "ratingSource": "Apple Books", "year": "2024", "cover": "saga/d0ee64c7658e78cc4ab8.jpg", "synopsis": "Journey into the making of Denis Villeneuve’s Dune: Part Two and discover the incredible creative process that brought this new installment to life.The Art and Soul of Dune: Part Two captures the breathtaking behind-the-scenes journey behind the making of Dune: Part Two, the second film in director Denis Villeneuve’s six-time Oscar-winning film adaptation of author Frank Herbert’s science fiction classic. Written by Dune: Part Two producer Tanya Lapointe (p.g.a.), this visually dazzling exploration of the filmmaking process gives unparalleled insight into the project’s genesis—from its striking environmental designs to its intricate costume concepts and landmark digital effects. The Art and Soul of Dune: Part Two also features exclusive interviews with key members of the cast and crew, including Denis Villeneuve, production designer Patrice Vermette, and many more, delivering a uniquely candid account of the hugely ambitious international shoot. Showcasing Villeneuve’s visionary approach, The Art and Soul of Dune: Part Two is an essential companion to the director’s latest masterpiece."},
                    {"id": "6476990108", "medium": "book", "title": "Dune: Exposures", "ratingSource": "Apple Books", "year": "2024", "cover": "saga/c9579440c57dd70fe00a.jpg", "synopsis": "Explore the creation of Denis Villeneuve’s film adaptations of Dune through this evocative fusion of actor Josh Brolin’s sublime writing and cinematographer Greig Fraser’s intimate set photography.During the shooting of Dune: Part One and Dune: Part Two, Greig Fraser went beyond standard unit photography and documented the filming process using still photography on a variety of cameras. This led the cinematographer on an unexpected creative journey that yielded an electrifying gallery of photographs. Meanwhile, Brolin, who plays Warmaster Gurney Halleck in the two films, shares his on-set experience through his vivid, poignant writing. Brolin and Fraser developed a unique bond during production, solidifying a connection that led to this remarkable collaboration that seamlessly juxtaposes the actor’s enthralling writing with the cinematographer’s striking images. An exceptional new way to experience life on the set of the Dune film adaptations, this thrilling ode to the art of filmmaking from two of the most revered artists in the industry is an unmissable publishing event. STUNNING IMAGES: Curated from photos shot throughout the filming of Dune and Dune: Part Two by cinematographer Greig Fraser, this remarkable volume features his intimate images coupled with Josh Brolin’s poignant writing. EXCLUSIVE CONTENT: Witness candid moments between director Denis Villeneuve and key cast members, including Timothée Chalamet, Rebecca Ferguson, Oscar Isaac, Josh Brolin, Zendaya, and Javier Bardem. UNPARALLELED COLLECTOR’S ITEM: Singular and unprecedented, Dune: Exposures is a powerful tribute to the films that offers fans a rare and unique look into the experience of creating the movies. COMPLETE YOUR DUNE FILM COLLECTION: Dune: Exposures is the perfect companion volume to the acclaimed Insight Editions book The Art and Soul of Dune and its sequel The Art and Soul of Dune: Part Two"},
                    {"id": "6450514451", "medium": "book", "title": "Dune Part One: The Photography", "ratingSource": "Apple Books", "year": "2023", "cover": "saga/ade72b3c36ead2edc3a3.jpg", "synopsis": "Experience the creation of Denis Villeneuve’s Dune like never before with this startling collection of photography by Chiabella James.From the cliffs of Norway to the deserts of Jordan, unit photographer Chiabella James was on set to capture every moment of Dune, director Denis Villeneuve’s Oscar-nominated sci-fi epic based on Frank Herbert’s classic novel. Curated from thousands of stills shot throughout the filming of Dune, this deluxe volume compiles the most compelling photos to form a remarkable visual journey that fully captures the unique spirit of the production. Encompassing the epic vistas witnessed on location shoots, through to candid moments between Villeneuve and key cast members including Timothée Chalamet, Rebecca Ferguson, Oscar Isaac, Josh Brolin, Zendaya, Sharon Duncan-Brewster, and Jason Momoa, this book also features a foreword by executive producer Tanya Lapointe (The Art and Soul of Dune), a preface by Ferguson, and an afterword by Brian Herbert. DAZZLING IMAGES: Curated from thousands of photos shot throughout the filming of Dune, this visually stunning compilation features the most remarkable photos from the set, including the epic vistas of location shoots. BEHIND-THE-SCENES CONTENT: Witness candid moments between director Denis Villeneuve and key cast members, including Timothée Chalamet, Rebecca Ferguson, Oscar Isaac, Josh Brolin, Zendaya, Sharon Duncan-Brewster, and Jason Momoa, plus never-before-seen photos from the set. THE IDEAL COLLECTOR’S ITEM: Dune Part One: The Photography is the quintessential collectible for fans of director Denis Villeneuve and film enthusiasts everywhere. COMPLETE YOUR DUNE FILM COLLECTION: Dune Part One: The Photography is the perfect companion volume to the gorgeous Insight Editions book The Art and Soul of Dune."},
                    {"id": "1543506591", "medium": "book", "title": "Frank Herbert's Dune Saga Collection: Books 1–3", "ratingSource": "Apple Books", "year": "2020", "cover": "saga/53cacc32577dab6adf41.jpg", "synopsis": "Perfect for longtime fans and new readers alike-this eBook collection includes the first three novels in Frank Herbert’s Dune saga: DUNE, DUNE MESSIAH, and CHILDREN OF DUNEIn the far future, on a remote planet, an epic adventure awaits. Here are the first three novels of Frank Herbert’s magnificent Dune saga—a triumph of the imagination and one of the bestselling science fiction series of all time.The Dune Saga begins on the desert planet Arrakis with the story of the boy Paul Atreides—who would become known as Muad’Dib—and of a great family’s ambition to bring to fruition humankind’s most ancient and unattainable dream...."},
                    {"id": "1513813852", "medium": "book", "title": "Frank Herbert's Dune Saga Collection: Books 1–6", "ratingSource": "Apple Books", "year": "2020", "cover": "saga/71d59d14368d78347ff9.jpg", "synopsis": "Perfect for longtime fans and new readers alike—this eBook collection includes all six original novels in the Dune Saga written by Frank Herbert.In the far future, on a remote planet, an epic adventure awaits. Here are the first six novels of Frank Herbert’s magnificent Dune saga—a triumph of the imagination and one of the bestselling science fiction series of all time.The Dune Saga begins on the desert planet Arrakis with the story of the boy Paul Atreides—who would become known as Muad’Dib—and of a great family’s ambition to bring to fruition humankind’s most ancient and unattainable dream....Includes Books 1 - 6: DUNE • DUNE MESSIAH • CHILDREN OF DUNE • GOD EMPEROR OF DUNE • HERETICS OF DUNE • CHAPTERHOUSE: DUNE"},
                    {"id": "1236941427", "medium": "book", "title": "Dune: Legends, Heroes, Schools", "ratingSource": "Apple Books", "year": "2017", "cover": "saga/394afd0827cb36fc07a9.jpg", "synopsis": "This discounted ebook bundle includes Legends of Dune: The Butlerian Jihad, The Machine Crusade, The Battle of Corrin; Heroes of Dune: Paul of Dune, The Winds of Dune; Schools of Dune: Sisterhood of Dune, Mentats of Dune, Navigators of Dune Frank Herbert's Dune series is one of the great creations of imaginative literature, science fiction's answer to The Lord of the Rings. Brian Herbert–-Frank Herbert’s son–-and coauthor Kevin J. Anderson have continued the series, keeping the original author’s vision alive, bringing the saga to millions of new readers, and carrying on this brilliantly imaginative epic of high adventure, unforgettable characters, and immense scope. Tor books by Brian Herbert and Kevin J. AndersonDune Universe books by Brian Herbert and Kevin J. Anderson Dreamer of Dune: The Biography of Frank Herbert by Brian Herbert The Butlerian Jihad The Machine Crusade The Battle of Corrin The Road to Dune by Frank Herbert, Brian Herbert, and Kevin J. Anderson Hunters of Dune Sandworms of Dune Paul of Dune The Winds of Dune Sisterhood of Dune Mentats of Dune Navigators of DuneThe Hellhole Trilogy by Brian Herbert and Kevin J. Anderson Hellhole Hellhole Awakening Hellhole InfernoOther books The Little Green Book of Chairman Rahma by Brian Herbert The Forgotten Heroes by Brian HerbertAt the Publisher's request, this title is being sold without Digital Rights Management Software (DRM) applied."},
                    {"id": "6499146016", "medium": "book", "title": "The Caladan Trilogy", "ratingSource": "Apple Books", "year": "2024", "cover": "saga/35ca1727733209d602fa.jpg", "synopsis": "This ebook bundle includes: Dune: The Duke of Caladan, Dune: The Lady of Caladan, and Dune: The Heir of Caladan.New York Times bestselling authors Brian Herbert, the son of Frank Herbert, and Kevin J. Anderson present The Caladan Trilogy, a prequel series to the timeless Dune novels.Dune: The Duke of Caladan — Through patience and loyalty, Leto serves the Golden Lion Throne. Where others scheme, the Duke of Caladan acts. But Leto’s powerful enemies are starting to feel that he is rising beyond his station, and House Atreides rises too high. With unseen enemies circling, Leto must decide if the twin burdens of duty and honor are worth the price of his life, family, and love.Dune: The Lady of Caladan — Lady Jessica, mother of Paul, and consort to Leto Atreides. The Lady of Caladan has already betrayed her ancient order of the Bene Gesserit, but now she must decide if her loyalty to the Sisterhood is more important than the love of her own family. Meanwhile, events in the greater empire are accelerating beyond the control of even the Reverend Mother, and Lady Jessica's family is on a collision course with destiny.Dune: The Heir of Caladan — The story now concludes with Paul becoming the leader that he needs to be on the way to his pivotal role as Muad’Dib. Any Dune fan will devour this tale of a legend coming into his own.At the Publisher's request, this title is being sold without Digital Rights Management Software (DRM) applied."}
                ],
                "square": false
            },
            {
                "key": "comics",
                "title": "Graphic novels & comics",
                "items": [
                    {"id": "gcd:3014", "medium": "comic", "title": "Dune", "ratingSource": "Grand Comics Database", "gcdId": 3014, "issueIds": [{"id": "210540", "title": "Dune (Marvel 1985) #1"}, {"id": "210541", "title": "Dune (Marvel 1985) #2"}, {"id": "210542", "title": "Dune (Marvel 1985) #3"}], "catalogueUrl": "https://www.comics.org/series/3014/", "cover": ""},
                    {"id": "gcd:166968", "medium": "comic", "title": "Dune: The Graphic Novel", "ratingSource": "Grand Comics Database", "gcdId": 166968, "issueIds": [{"id": "2171609", "title": "Dune: The Graphic Novel, Book 1: Dune"}, {"id": "2425936", "title": "Dune: The Graphic Novel, Book 2: Muad'Dib"}, {"id": "2647769", "title": "Dune: The Graphic Novel, Book 3: The Prophet"}], "catalogueUrl": "https://www.comics.org/series/166968/", "cover": "saga/10000fb2185ebb9a8e84.jpg"},
                    {"id": "gcd:165324", "medium": "comic", "title": "Dune: House Atreides", "ratingSource": "Grand Comics Database", "gcdId": 165324, "issueIds": [{"id": "2157845", "title": "Dune: House Atreides #1"}, {"id": "2169202", "title": "Dune: House Atreides #2"}, {"id": "2180034", "title": "Dune: House Atreides #3"}, {"id": "2188882", "title": "Dune: House Atreides #4"}, {"id": "2212159", "title": "Dune: House Atreides #5"}, {"id": "2219545", "title": "Dune: House Atreides #6"}, {"id": "2225865", "title": "Dune: House Atreides #7"}, {"id": "2235890", "title": "Dune: House Atreides #8"}, {"id": "2257327", "title": "Dune: House Atreides #9"}, {"id": "2264586", "title": "Dune: House Atreides #10"}, {"id": "2270222", "title": "Dune: House Atreides #11"}, {"id": "2282397", "title": "Dune: House Atreides #12"}], "catalogueUrl": "https://www.comics.org/series/165324/", "cover": ""},
                    {"id": "gcd:195266", "medium": "comic", "title": "Dune: House Harkonnen", "ratingSource": "Grand Comics Database", "gcdId": 195266, "issueIds": [{"id": "2481404", "title": "Dune: House Harkonnen #1"}, {"id": "2496149", "title": "Dune: House Harkonnen #2"}, {"id": "2509870", "title": "Dune: House Harkonnen #3"}, {"id": "2524327", "title": "Dune: House Harkonnen #4"}, {"id": "2533100", "title": "Dune: House Harkonnen #5"}, {"id": "2548978", "title": "Dune: House Harkonnen #6"}, {"id": "2557271", "title": "Dune: House Harkonnen #7"}, {"id": "2563534", "title": "Dune: House Harkonnen #8"}, {"id": "2569148", "title": "Dune: House Harkonnen #9"}, {"id": "2572954", "title": "Dune: House Harkonnen #10"}, {"id": "2580019", "title": "Dune: House Harkonnen #11"}, {"id": "2603100", "title": "Dune: House Harkonnen #12"}], "catalogueUrl": "https://www.comics.org/series/195266/", "cover": ""},
                    {"id": "gcd:210098", "medium": "comic", "title": "Dune: House Corrino", "ratingSource": "Grand Comics Database", "gcdId": 210098, "issueIds": [{"id": "2617357", "title": "Dune: House Corrino #1"}, {"id": "2625962", "title": "Dune: House Corrino #2"}, {"id": "2633524", "title": "Dune: House Corrino #3"}, {"id": "2640701", "title": "Dune: House Corrino #4"}, {"id": "2654279", "title": "Dune: House Corrino #5"}, {"id": "2659945", "title": "Dune: House Corrino #6"}, {"id": "2672412", "title": "Dune: House Corrino #7"}, {"id": "2684544", "title": "Dune: House Corrino #8"}], "catalogueUrl": "https://www.comics.org/series/210098/", "cover": ""},
                    {"id": "gcd:184744", "medium": "comic", "title": "Dune: Waters of Kanly", "ratingSource": "Grand Comics Database", "gcdId": 184744, "issueIds": [{"id": "2398690", "title": "Dune: Waters of Kanly #1"}, {"id": "2409941", "title": "Dune: Waters of Kanly #2"}, {"id": "2418054", "title": "Dune: Waters of Kanly #3"}, {"id": "2425932", "title": "Dune: Waters of Kanly #4"}], "catalogueUrl": "https://www.comics.org/series/184744/", "cover": ""},
                    {"id": "gcd:39463", "medium": "comic", "title": "Dune (Marvel Super Special #36)", "ratingSource": "Grand Comics Database", "gcdId": 2401, "issueIds": [{"id": "39463", "title": "Dune (Marvel Super Special #36)"}], "catalogueUrl": "https://www.comics.org/issue/39463/", "cover": ""},
                    {"id": "gcd:306629", "medium": "comic", "title": "The Marvel Comics Illustrated Version of Dune", "ratingSource": "Grand Comics Database", "gcdId": 19473, "issueIds": [{"id": "306629", "title": "The Marvel Comics Illustrated Version of Dune"}], "catalogueUrl": "https://www.comics.org/issue/306629/", "cover": ""},
                    {"id": "gcd:1450337", "medium": "comic", "title": "Dune", "ratingSource": "Grand Comics Database", "gcdId": 91962, "issueIds": [{"id": "1450337", "title": "Dune"}], "catalogueUrl": "https://www.comics.org/issue/1450337/", "cover": ""},
                    {"id": "gcd:2232970", "medium": "comic", "title": "Dune: House Atreides Vol. 1", "ratingSource": "Grand Comics Database", "gcdId": 173377, "issueIds": [{"id": "2232970", "title": "Dune: House Atreides Vol. 1"}], "catalogueUrl": "https://www.comics.org/issue/2232970/", "cover": "saga/1cb4d6e33cdb1393f178.jpg"},
                    {"id": "gcd:2270147", "medium": "comic", "title": "Dune: House Atreides Vol. 2", "ratingSource": "Grand Comics Database", "gcdId": 173377, "issueIds": [{"id": "2270147", "title": "Dune: House Atreides Vol. 2"}], "catalogueUrl": "https://www.comics.org/issue/2270147/", "cover": "saga/70366dc873300e2fcf2d.jpg"},
                    {"id": "gcd:2390936", "medium": "comic", "title": "Dune: House Atreides Vol. 3", "ratingSource": "Grand Comics Database", "gcdId": 173377, "issueIds": [{"id": "2390936", "title": "Dune: House Atreides Vol. 3"}], "catalogueUrl": "https://www.comics.org/issue/2390936/", "cover": "saga/a061f70f5a118725b520.jpg"},
                    {"id": "gcd:2248427", "medium": "comic", "title": "Dune: Blood of the Sardaukar #1", "ratingSource": "Grand Comics Database", "gcdId": 174420, "issueIds": [{"id": "2248427", "title": "Dune: Blood of the Sardaukar #1"}], "catalogueUrl": "https://www.comics.org/issue/2248427/", "cover": ""},
                    {"id": "gcd:2426404", "medium": "comic", "title": "Dune: The Graphic Novel, Book 1: Dune (Deluxe Collector's Edition)", "ratingSource": "Grand Comics Database", "gcdId": 178529, "issueIds": [{"id": "2426404", "title": "Dune: The Graphic Novel, Book 1: Dune (Deluxe Collector's Edition)"}], "catalogueUrl": "https://www.comics.org/issue/2426404/", "cover": "saga/3469aca3aa293bb9c383.jpg"},
                    {"id": "gcd:2724451", "medium": "comic", "title": "Dune: The Graphic Novel, Book 2: Muad'Dib (Deluxe Collector's Edition)", "ratingSource": "Grand Comics Database", "gcdId": 178529, "issueIds": [{"id": "2724451", "title": "Dune: The Graphic Novel, Book 2: Muad'Dib (Deluxe Collector's Edition)"}], "catalogueUrl": "https://www.comics.org/issue/2724451/", "cover": "saga/a9b8b437bdafc0756e8e.jpg"},
                    {"id": "gcd:2793866", "medium": "comic", "title": "Dune: The Graphic Novel, Book 3: The Prophet (Deluxe Collector's Edition)", "ratingSource": "Grand Comics Database", "gcdId": 178529, "issueIds": [{"id": "2793866", "title": "Dune: The Graphic Novel, Book 3: The Prophet (Deluxe Collector's Edition)"}], "catalogueUrl": "https://www.comics.org/issue/2793866/", "cover": "saga/79837f23b71a2cf375d5.jpg"},
                    {"id": "gcd:2294650", "medium": "comic", "title": "Dune: A Whisper of Caladan Seas #1", "ratingSource": "Grand Comics Database", "gcdId": 179928, "issueIds": [{"id": "2294650", "title": "Dune: A Whisper of Caladan Seas #1"}], "catalogueUrl": "https://www.comics.org/issue/2294650/", "cover": ""},
                    {"id": "gcd:2400577", "medium": "comic", "title": "Dune: Tales from Arrakeen", "ratingSource": "Grand Comics Database", "gcdId": 184974, "issueIds": [{"id": "2400577", "title": "Dune: Tales from Arrakeen"}], "catalogueUrl": "https://www.comics.org/issue/2400577/", "cover": "saga/d29e09d51ab64f505f00.jpg"},
                    {"id": "gcd:2467440", "medium": "comic", "title": "Dune: The Official Movie Graphic Novel", "ratingSource": "Grand Comics Database", "gcdId": 194150, "issueIds": [{"id": "2467440", "title": "Dune: The Official Movie Graphic Novel"}], "catalogueUrl": "https://www.comics.org/issue/2467440/", "cover": ""},
                    {"id": "gcd:2493162", "medium": "comic", "title": "Dune: Waters of Kanly", "ratingSource": "Grand Comics Database", "gcdId": 196535, "issueIds": [{"id": "2493162", "title": "Dune: Waters of Kanly"}], "catalogueUrl": "https://www.comics.org/issue/2493162/", "cover": ""},
                    {"id": "gcd:2572955", "medium": "comic", "title": "Dune: House Harkonnen Vol. 1", "ratingSource": "Grand Comics Database", "gcdId": 204922, "issueIds": [{"id": "2572955", "title": "Dune: House Harkonnen Vol. 1"}], "catalogueUrl": "https://www.comics.org/issue/2572955/", "cover": "saga/fa9de4e9f53e4952a90e.jpg"},
                    {"id": "gcd:2612145", "medium": "comic", "title": "Dune: House Harkonnen Vol. 2", "ratingSource": "Grand Comics Database", "gcdId": 204922, "issueIds": [{"id": "2612145", "title": "Dune: House Harkonnen Vol. 2"}], "catalogueUrl": "https://www.comics.org/issue/2612145/", "cover": ""},
                    {"id": "gcd:2637518", "medium": "comic", "title": "Dune: House Harkonnen Vol. 3", "ratingSource": "Grand Comics Database", "gcdId": 204922, "issueIds": [{"id": "2637518", "title": "Dune: House Harkonnen Vol. 3"}], "catalogueUrl": "https://www.comics.org/issue/2637518/", "cover": "saga/005175e7b62ec147fd2c.jpg"},
                    {"id": "gcd:2654291", "medium": "comic", "title": "Dune: House Atreides Vol. 1", "ratingSource": "Grand Comics Database", "gcdId": 214849, "issueIds": [{"id": "2654291", "title": "Dune: House Atreides Vol. 1"}], "catalogueUrl": "https://www.comics.org/issue/2654291/", "cover": ""},
                    {"id": "gcd:2688345", "medium": "comic", "title": "Dune: House Atreides Vol. 2", "ratingSource": "Grand Comics Database", "gcdId": 214849, "issueIds": [{"id": "2688345", "title": "Dune: House Atreides Vol. 2"}], "catalogueUrl": "https://www.comics.org/issue/2688345/", "cover": ""},
                    {"id": "gcd:2722975", "medium": "comic", "title": "Dune: House Atreides Vol. 3", "ratingSource": "Grand Comics Database", "gcdId": 214849, "issueIds": [{"id": "2722975", "title": "Dune: House Atreides Vol. 3"}], "catalogueUrl": "https://www.comics.org/issue/2722975/", "cover": ""},
                    {"id": "gcd:2683435", "medium": "comic", "title": "Dune: House Corrino Vol. 1", "ratingSource": "Grand Comics Database", "gcdId": 218107, "issueIds": [{"id": "2683435", "title": "Dune: House Corrino Vol. 1"}], "catalogueUrl": "https://www.comics.org/issue/2683435/", "cover": ""},
                    {"id": "gcd:2734687", "medium": "comic", "title": "Dune: House Corrino Vol. 2", "ratingSource": "Grand Comics Database", "gcdId": 218107, "issueIds": [{"id": "2734687", "title": "Dune: House Corrino Vol. 2"}], "catalogueUrl": "https://www.comics.org/issue/2734687/", "cover": ""},
                    {"id": "gcd:2785392", "medium": "comic", "title": "Dune: House Corrino Vol. 3", "ratingSource": "Grand Comics Database", "gcdId": 218107, "issueIds": [{"id": "2785392", "title": "Dune: House Corrino Vol. 3"}], "catalogueUrl": "https://www.comics.org/issue/2785392/", "cover": ""},
                    {"id": "gcd:2752140", "medium": "comic", "title": "Dune: Edge of a Crysknife: Hiding Among Harkonnens #1", "ratingSource": "Grand Comics Database", "gcdId": 225454, "issueIds": [{"id": "2752140", "title": "Dune: Edge of a Crysknife: Hiding Among Harkonnens #1"}], "catalogueUrl": "https://www.comics.org/issue/2752140/", "cover": ""},
                    {"id": "gcd:2766342", "medium": "comic", "title": "Dune: Edge of a Crysknife: Rage of Shai-Hulud #1", "ratingSource": "Grand Comics Database", "gcdId": 227096, "issueIds": [{"id": "2766342", "title": "Dune: Edge of a Crysknife: Rage of Shai-Hulud #1"}], "catalogueUrl": "https://www.comics.org/issue/2766342/", "cover": ""},
                    {"id": "gcd:2774324", "medium": "comic", "title": "Dune: House Harkonnen Vol. 1", "ratingSource": "Grand Comics Database", "gcdId": 228375, "issueIds": [{"id": "2774324", "title": "Dune: House Harkonnen Vol. 1"}], "catalogueUrl": "https://www.comics.org/issue/2774324/", "cover": ""},
                    {"id": "gcd:2808206", "medium": "comic", "title": "Dune: House Harkonnen Vol. 2", "ratingSource": "Grand Comics Database", "gcdId": 228375, "issueIds": [{"id": "2808206", "title": "Dune: House Harkonnen Vol. 2"}], "catalogueUrl": "https://www.comics.org/issue/2808206/", "cover": ""},
                    {"id": "gcd:2835405", "medium": "comic", "title": "Dune: House Harkonnen Vol. 3", "ratingSource": "Grand Comics Database", "gcdId": 228375, "issueIds": [{"id": "2835405", "title": "Dune: House Harkonnen Vol. 3"}], "catalogueUrl": "https://www.comics.org/issue/2835405/", "cover": ""},
                    {"id": "gcd:2797710", "medium": "comic", "title": "Dune House Atreides Deluxe Edition", "ratingSource": "Grand Comics Database", "gcdId": 231088, "issueIds": [{"id": "2797710", "title": "Dune House Atreides Deluxe Edition"}], "catalogueUrl": "https://www.comics.org/issue/2797710/", "cover": ""},
                    {"id": "gcd:2850369", "medium": "comic", "title": "Dune: Edge of a Crysknife", "ratingSource": "Grand Comics Database", "gcdId": 239025, "issueIds": [{"id": "2850369", "title": "Dune: Edge of a Crysknife"}], "catalogueUrl": "https://www.comics.org/issue/2850369/", "cover": ""}
                ],
                "square": false
            },
            {
                "key": "songs",
                "title": "Songs & recordings",
                "items": [
                    {"id": "92UHxNergwE", "medium": "music", "title": "Desert Chant (from \"Dune: Part Three\")", "ratingSource": "YouTube Music", "videoId": "92UHxNergwE", "artists": [], "year": "2026", "cover": "https://i.ytimg.com/vi/92UHxNergwE/hqdefault.jpg"},
                    {"id": "BdtiYwSP9ko", "medium": "music", "title": "Paul's Dream", "ratingSource": "YouTube Music", "videoId": "BdtiYwSP9ko", "artists": [], "year": "2021", "cover": "https://i.ytimg.com/vi/BdtiYwSP9ko/hqdefault.jpg"},
                    {"id": "AgzE2TeXCl0", "medium": "music", "title": "Ripples in the Sand", "ratingSource": "YouTube Music", "videoId": "AgzE2TeXCl0", "artists": [], "year": "2021", "cover": "https://i.ytimg.com/vi/AgzE2TeXCl0/hqdefault.jpg"},
                    {"id": "Czil7hiZPR0", "medium": "music", "title": "Main Titles | Dune: Prophecy (Soundtrack from the HBO® Original Series)", "ratingSource": "YouTube Music", "videoId": "Czil7hiZPR0", "artists": [], "year": "2024", "cover": "https://i.ytimg.com/vi/Czil7hiZPR0/hqdefault.jpg"},
                    {"id": "rP-qyILyw9Y", "medium": "music", "title": "Dune: House Atreides (Live)", "ratingSource": "YouTube Music", "videoId": "rP-qyILyw9Y", "artists": [], "year": "2023", "cover": "https://i.ytimg.com/vi/rP-qyILyw9Y/hqdefault.jpg"},
                    {"id": "DMRgiIFOIu4", "medium": "music", "title": "Dune: Paul's Dream (Live)", "ratingSource": "YouTube Music", "videoId": "DMRgiIFOIu4", "artists": [], "year": "2025", "cover": "https://i.ytimg.com/vi/DMRgiIFOIu4/hqdefault.jpg"},
                    {"id": "wO8Zr_q3YK4", "medium": "music", "title": "Dune II Suite: Part 1, Intro", "ratingSource": "YouTube Music", "videoId": "wO8Zr_q3YK4", "artists": [], "year": "2025", "cover": "https://i.ytimg.com/vi/wO8Zr_q3YK4/hqdefault.jpg"},
                    {"id": "gMWIjDsskis", "medium": "music", "title": "Dune II Suite: Part 2, A Time of Quiet Between the Storms", "ratingSource": "YouTube Music", "videoId": "gMWIjDsskis", "artists": [], "year": "2025", "cover": "https://i.ytimg.com/vi/gMWIjDsskis/hqdefault.jpg"},
                    {"id": "KdogwoaZRoU", "medium": "music", "title": "Prophecy Theme", "ratingSource": "YouTube Music", "videoId": "KdogwoaZRoU", "artists": [], "year": "1984", "cover": "https://i.ytimg.com/vi/KdogwoaZRoU/hqdefault.jpg"},
                    {"id": "yE4pPzrkgsM", "medium": "music", "title": "Main Title", "ratingSource": "YouTube Music", "videoId": "yE4pPzrkgsM", "artists": [], "year": "1984", "cover": "https://i.ytimg.com/vi/yE4pPzrkgsM/hqdefault.jpg"},
                    {"id": "6Aea290NCzo", "medium": "music", "title": "Main Theme", "ratingSource": "YouTube Music", "videoId": "6Aea290NCzo", "artists": [], "cover": "https://i.ytimg.com/vi/6Aea290NCzo/hqdefault.jpg"},
                    {"id": "YKMlu-eF4ik", "medium": "music", "title": "Main Title (House Atreides)", "ratingSource": "YouTube Music", "videoId": "YKMlu-eF4ik", "artists": [], "year": "2003", "cover": "https://i.ytimg.com/vi/YKMlu-eF4ik/hqdefault.jpg"},
                    {"id": "05m-aCed9KQ", "medium": "music", "title": "End Title", "ratingSource": "YouTube Music", "videoId": "05m-aCed9KQ", "artists": [], "year": "2003", "cover": "https://i.ytimg.com/vi/05m-aCed9KQ/hqdefault.jpg"},
                    {"id": "44GwH-KUFEc", "medium": "music", "title": "House Atreides", "ratingSource": "YouTube Music", "videoId": "44GwH-KUFEc", "artists": [], "year": "2021", "cover": "https://i.ytimg.com/vi/44GwH-KUFEc/hqdefault.jpg"}
                ],
                "square": true
            },
            {
                "key": "companion-scores",
                "title": "Companion music",
                "items": [
                    {"id": "MPREb_fv76ra8UUQ5", "medium": "music", "title": "The Art and Soul of Dune (Companion Book Music)", "ratingSource": "YouTube Music", "browseId": "MPREb_fv76ra8UUQ5", "artists": ["Hans Zimmer"], "year": "2021", "cover": "saga/973b37ab623a3ab1553e.jpg"}
                ],
                "square": true
            }
        ],
        "gallery": [
            {"title": "Dune (2021)", "cover": "saga/31e668be78390932f26e.jpg"},
            {"title": "Dune: Part Two", "cover": "saga/fcf2708b7ea54815ed01.jpg"},
            {"title": "Dune: Prophecy", "cover": "saga/94f7df7bac5365ba5070.jpg"}
        ],
        "editions": [
            {"key": "Scott Brick", "name": "Scott Brick", "label": "", "portrait": "saga/c8fb84a75ec2befc9693.jpg"},
            {"key": "Ensemble recordings", "name": "Ensemble recordings", "label": "", "portrait": "saga/274768bdc4c52d6ebdf9.jpg"},
            {"key": "Simon Vance, Scott Brick & Katherine Kellgren", "name": "Simon Vance, Scott Brick & Katherine Kellgren", "label": "", "portrait": "saga/bbb595ff04debc0ed93b.jpg"},
            {"key": "Simon Vance", "name": "Simon Vance", "label": "", "portrait": "saga/fc70930c285a9ba85bf1.jpg"},
            {"key": "Frank Herbert", "name": "Frank Herbert", "label": "", "portrait": "saga/eef346af599b5beb9033.jpg"}
        ],
        "facts": [
            {"label": "Creator", "value": "Frank Herbert"},
            {"label": "Books", "value": "23"},
            {"label": "Screen titles", "value": "7"},
            {"label": "Audio recordings", "value": "27"}
        ],
        "feature": {
            "title": "Dune: Part Three",
            "trailer": "uJqaGLmZpGo",
            "cover": "https://images.metahub.space/background/medium/tt31378509/img"
        }
    },
    "Lord of the Rings": {
        "title": "Middle-earth",
        "summary": "From the Shire to Mordor, explore Tolkien’s books and the later histories of Middle-earth. The Theatre wall keeps Peter Jackson’s trilogies, The Rings of Power, and animated adaptations in separate groups.",
        "order": ["novels", "films", "audiobooks", "soundtracks", "beyond", "featured", "gallery", "information"],
        "screenLabel": "Films & TV",
        "bookGroups": [
            {
                "title": "The Hobbit & The Lord of the Rings",
                "items": [
                    {"id": "1602694961", "medium": "book", "title": "The Hobbit", "ratingSource": "Apple Books", "author": "J. R. R. Tolkien", "year": "2012", "synopsis": "Standard ebook. Apple Books edition · 2012-02-15.", "cover": "saga/5bbdd31457fb25d7029c.jpg"},
                    {"id": "1602695831", "medium": "book", "title": "The Fellowship of the Ring", "ratingSource": "Apple Books", "author": "J. R. R. Tolkien", "year": "2012", "synopsis": "Standard ebook. Apple Books edition · 2012-02-15.", "cover": "saga/c93547eae9ecdc908061.jpg"},
                    {"id": "1602696018", "medium": "book", "title": "The Two Towers", "ratingSource": "Apple Books", "author": "J. R. R. Tolkien", "year": "2012", "synopsis": "Standard ebook. Apple Books edition · 2012-02-15.", "cover": "saga/745dcc99abcc075e8526.jpg"},
                    {"id": "1602695647", "medium": "book", "title": "The Return of the King", "ratingSource": "Apple Books", "author": "J. R. R. Tolkien", "year": "2012", "synopsis": "Standard ebook. Apple Books edition · 2012-02-15.", "cover": "saga/d9a218bb5ac3a3f9605e.jpg"},
                    {"id": "1602695461", "medium": "book", "title": "The Lord of the Rings", "ratingSource": "Apple Books", "author": "J. R. R. Tolkien", "year": "2012", "synopsis": "Single-volume edition of all three parts, shown separately from the individual volumes.", "cover": "saga/9e73350d4831ca9ee249.jpg"}
                ]
            },
            {
                "title": "The Silmarillion & the Great Tales",
                "items": [
                    {"id": "1602671153", "medium": "book", "title": "The Silmarillion", "ratingSource": "Apple Books", "author": "J. R. R. Tolkien, Christopher Tolkien (editor)", "year": "2012", "synopsis": "Standard ebook. Apple Books edition · 2012-02-15.", "cover": "saga/5b149e82ca1ae6c0b4c6.jpg"},
                    {"id": "1602727636", "medium": "book", "title": "The Children of Húrin", "ratingSource": "Apple Books", "author": "J. R. R. Tolkien, Christopher Tolkien (editor)", "year": "2012", "synopsis": "Standard ebook. Apple Books edition · 2012-02-15.", "cover": "saga/919ed1cb62ea24b6eeb0.jpg"},
                    {"id": "1602727246", "medium": "book", "title": "Beren and Lúthien", "ratingSource": "Apple Books", "author": "J. R. R. Tolkien, Christopher Tolkien (editor)", "year": "2017", "synopsis": "Edited manuscript versions. Apple Books edition · 2017-06-01.", "cover": "saga/ed82e80a32a83b2c6861.jpg"},
                    {"id": "1602733345", "medium": "book", "title": "The Fall of Gondolin", "ratingSource": "Apple Books", "author": "J. R. R. Tolkien, Christopher Tolkien (editor)", "year": "2018", "synopsis": "Edited manuscript versions. Apple Books edition · 2018-08-30.", "cover": "saga/6a3cf7547c86666cc7ef.jpg"}
                ]
            }
        ],
        "screenGroups": [
            {
                "title": "The Lord of the Rings films",
                "items": [
                    {"id": "tt0120737", "medium": "screen", "title": "The Lord of the Rings: The Fellowship of the Ring", "ratingSource": "Cinemeta", "seriesId": "tt0120737", "type": "movie", "cover": "saga/a7e0faf27c442a1df190.jpg", "releaseInfo": "2001", "synopsis": "A meek Hobbit from the Shire and eight companions set out on a journey to destroy the powerful One Ring and save Middle-earth from the Dark Lord Sauron."},
                    {"id": "tt0167261", "medium": "screen", "title": "The Lord of the Rings: The Two Towers", "ratingSource": "Cinemeta", "seriesId": "tt0167261", "type": "movie", "cover": "saga/157009cf785b06029c8b.jpg", "releaseInfo": "2002", "synopsis": "While Frodo and Sam edge closer to Mordor with the help of the shifty Gollum, the divided fellowship makes a stand against Sauron's new ally, Saruman, and his hordes of Isengard."},
                    {"id": "tt0167260", "medium": "screen", "title": "The Lord of the Rings: The Return of the King", "ratingSource": "Cinemeta", "seriesId": "tt0167260", "type": "movie", "cover": "saga/203884727c6cdae8b4e6.jpg", "releaseInfo": "2003", "synopsis": "Gandalf and Aragorn lead the World of Men against Sauron's army to draw his gaze from Frodo and Sam as they approach Mount Doom with the One Ring."}
                ]
            },
            {
                "title": "The Hobbit films",
                "items": [
                    {"id": "tt0903624", "medium": "screen", "title": "The Hobbit: An Unexpected Journey", "ratingSource": "Cinemeta", "seriesId": "tt0903624", "type": "movie", "cover": "saga/a51faa932a1fbdad3e57.jpg", "releaseInfo": "2012", "synopsis": "A reluctant Hobbit, Bilbo Baggins, sets out to the Lonely Mountain with a spirited group of dwarves to reclaim their mountain home and the gold within it from the dragon Smaug."},
                    {"id": "tt1170358", "medium": "screen", "title": "The Hobbit: The Desolation of Smaug", "ratingSource": "Cinemeta", "seriesId": "tt1170358", "type": "movie", "cover": "saga/16b6d45e138828825e15.jpg", "releaseInfo": "2013", "synopsis": "The dwarves, along with Bilbo Baggins and Gandalf the Grey, continue their quest to reclaim the Lonely Mountain, their homeland, from the dragon Smaug."},
                    {"id": "tt2310332", "medium": "screen", "title": "The Hobbit: The Battle of the Five Armies", "ratingSource": "Cinemeta", "seriesId": "tt2310332", "type": "movie", "cover": "saga/b8346d0fcb03305d2d0f.jpg", "releaseInfo": "2014", "synopsis": "Bilbo Baggins and company are forced to engage in a war against an array of combatants and keep the Lonely Mountain from falling into the hands of a rising darkness."}
                ]
            },
            {
                "title": "The Rings of Power · TV",
                "items": [
                    {"id": "tt7631058:1", "medium": "screen", "title": "The Rings of Power · Season 1", "ratingSource": "Cinemeta", "seriesId": "tt7631058", "type": "series", "requestedSeason": 1, "cover": "saga/0918f084a5cc2aa4f760.jpg", "releaseInfo": "2022", "synopsis": "The Lord of the Rings: The Rings of Power · Prime Video"},
                    {"id": "tt7631058:2", "medium": "screen", "title": "The Rings of Power · Season 2", "ratingSource": "Cinemeta", "seriesId": "tt7631058", "type": "series", "requestedSeason": 2, "cover": "saga/746b1030afb21ace3dd8.jpg", "releaseInfo": "2024", "synopsis": "The Lord of the Rings: The Rings of Power · Prime Video"},
                    {"id": "tt7631058:3", "medium": "screen", "title": "The Rings of Power · Season 3", "ratingSource": "Cinemeta", "seriesId": "tt7631058", "type": "series", "requestedSeason": 3, "cover": "saga/3e57cb877239ea22709b.jpg", "releaseInfo": "2026", "synopsis": "The Lord of the Rings: The Rings of Power · Prime Video"}
                ]
            },
            {
                "title": "Animation",
                "items": [
                    {"id": "tt0077687", "medium": "screen", "title": "The Hobbit", "ratingSource": "Cinemeta", "seriesId": "tt0077687", "type": "movie", "cover": "saga/59c939eb60b7997577c8.jpg", "releaseInfo": "1977", "synopsis": "A homebody hobbit in Middle Earth gets talked into joining a quest with a group of dwarves to recover their treasure from a dragon."},
                    {"id": "tt0077869", "medium": "screen", "title": "The Lord of the Rings", "ratingSource": "Cinemeta", "seriesId": "tt0077869", "type": "movie", "cover": "saga/d9380b6b672d6d77eb4c.jpg", "releaseInfo": "1978", "synopsis": "The Fellowship of the Ring embark on a journey to destroy the One Ring and end Sauron's reign over Middle-earth."},
                    {"id": "tt0079802", "medium": "screen", "title": "The Return of the King", "ratingSource": "Cinemeta", "seriesId": "tt0079802", "type": "movie", "cover": "saga/7444ec93d29dd818f76d.jpg", "releaseInfo": "1980", "synopsis": "Two Hobbits struggle to destroy the Ring in Mount Doom while their friends desperately fight evil Lord Sauron's forces in a final battle."},
                    {"id": "tt14824600", "medium": "screen", "title": "The Lord of the Rings: The War of the Rohirrim", "ratingSource": "Cinemeta", "seriesId": "tt14824600", "type": "movie", "cover": "saga/cf39fbd83d9eac9ac8cf.jpg", "releaseInfo": "2024", "synopsis": "A sudden attack by Wulf, a clever and traitorous lord of Rohan seeking vengeance for the death of his father, forces Helm Hammerhand, the King of Rohan, and his people to make a daring last stand in the ancient stronghold of the H..."}
                ]
            }
        ],
        "recordings": [
            {"id": "audiosilo:the-hobbit:andy-serkis-2020", "medium": "audiobook", "title": "The Hobbit", "ratingSource": "AudioSilo", "workId": "the-hobbit", "recordingId": "andy-serkis-2020", "author": "J. R. R. Tolkien", "year": "2020", "narrator": "Andy Serkis", "runtime": 624, "synopsis": "HarperCollins · unabridged · 2020-09-03", "cover": "saga/c9f14abd8a23ec40dca7.jpg", "editionKeys": ["Andy Serkis"]},
            {"id": "audiosilo:the-fellowship-of-the-ring:andy-serkis-2021", "medium": "audiobook", "title": "The Fellowship of the Ring", "ratingSource": "AudioSilo", "workId": "the-fellowship-of-the-ring", "recordingId": "andy-serkis-2021", "author": "J. R. R. Tolkien", "year": "2021", "narrator": "Andy Serkis", "runtime": 1358, "synopsis": "HarperCollins · unabridged · 2021-09-16", "cover": "saga/6fdb27fcffe425b42b7c.jpg", "editionKeys": ["Andy Serkis"]},
            {"id": "audiosilo:the-two-towers:andy-serkis-2021", "medium": "audiobook", "title": "The Two Towers", "ratingSource": "AudioSilo", "workId": "the-two-towers", "recordingId": "andy-serkis-2021", "author": "J. R. R. Tolkien", "year": "2021", "narrator": "Andy Serkis", "runtime": 1247, "synopsis": "HarperCollins · unabridged · 2021-09-16", "cover": "saga/4736c4840b3db44b8457.jpg", "editionKeys": ["Andy Serkis"]},
            {"id": "audiosilo:the-return-of-the-king:andy-serkis-2021", "medium": "audiobook", "title": "The Return of the King", "ratingSource": "AudioSilo", "workId": "the-return-of-the-king", "recordingId": "andy-serkis-2021", "author": "J. R. R. Tolkien", "year": "2021", "narrator": "Andy Serkis", "runtime": 1312, "synopsis": "HarperCollins · unabridged · 2021-09-16", "cover": "saga/19f69b9e356b3be8795b.jpg", "editionKeys": ["Andy Serkis"]},
            {"id": "audiosilo:the-silmarillion:andy-serkis-2023", "medium": "audiobook", "title": "The Silmarillion", "ratingSource": "AudioSilo", "workId": "the-silmarillion", "recordingId": "andy-serkis-2023", "author": "J. R. R. Tolkien", "year": "2023", "narrator": "Andy Serkis", "runtime": 1164, "synopsis": "HarperCollins · unabridged · 2023-06-22", "cover": "saga/4336e359fc77ba431382.jpg", "editionKeys": ["Andy Serkis"]},
            {"id": "audiosilo:the-hobbit:an-ensemble-cast-2007", "medium": "audiobook", "title": "The Hobbit", "ratingSource": "AudioSilo", "workId": "the-hobbit", "recordingId": "an-ensemble-cast-2007", "author": "J. R. R. Tolkien", "year": "2007", "narrator": "Full cast", "runtime": 253, "synopsis": "Highbridge Audio · dramatized adaptation · 2007-05-18", "cover": "saga/069d1bc6855e30c261ae.jpg", "editionKeys": ["Full cast"]},
            {"id": "audiosilo:the-hobbit:bernard-cribbins-2013", "medium": "audiobook", "title": "The Hobbit", "ratingSource": "AudioSilo", "workId": "the-hobbit", "recordingId": "bernard-cribbins-2013", "author": "J. R. R. Tolkien", "year": "2013", "narrator": "Bernard Cribbins & David Wood & Jan Francis & Maurice Denham", "runtime": 147, "synopsis": "BBC Digital Audio · abridged · 2013-10-01", "cover": "saga/851cbf0899071789a46c.jpg", "editionKeys": ["Bernard Cribbins & David Wood & Jan Francis & Maurice Denham"]},
            {"id": "audiosilo:the-hobbit:martin-shaw-2005", "medium": "audiobook", "title": "The Hobbit", "ratingSource": "AudioSilo", "workId": "the-hobbit", "recordingId": "martin-shaw-2005", "author": "J. R. R. Tolkien", "year": "2005", "narrator": "Martin Shaw", "runtime": 357, "synopsis": "HarperCollins · abridged · 2005-10-11", "cover": "saga/1928bfc39ab93cc4881d.jpg", "editionKeys": ["Martin Shaw"]},
            {"id": "audiosilo:the-hobbit:rob-inglis-2008", "medium": "audiobook", "title": "The Hobbit", "ratingSource": "AudioSilo", "workId": "the-hobbit", "recordingId": "rob-inglis-2008", "author": "J. R. R. Tolkien", "year": "2008", "narrator": "Rob Inglis", "runtime": 659, "synopsis": "HarperCollins Publishers Limited · unabridged · 2008", "cover": "saga/686e17ad9d74b1254d6f.jpg", "editionKeys": ["Rob Inglis"]},
            {"id": "audiosilo:the-fellowship-of-the-ring:ensemble-cast-2007", "medium": "audiobook", "title": "The Fellowship of the Ring", "ratingSource": "AudioSilo", "workId": "the-fellowship-of-the-ring", "recordingId": "ensemble-cast-2007", "author": "J. R. R. Tolkien", "year": "2007", "narrator": "Full cast", "runtime": 204, "synopsis": "Highbridge Audio · dramatized adaptation · 2007-05-18", "cover": "saga/ed5867dc5dd4d306ba7b.jpg", "editionKeys": ["Full cast"]},
            {"id": "audiosilo:the-fellowship-of-the-ring:rob-inglis-2005", "medium": "audiobook", "title": "The Fellowship of the Ring", "ratingSource": "AudioSilo", "workId": "the-fellowship-of-the-ring", "recordingId": "rob-inglis-2005", "author": "J. R. R. Tolkien", "year": "2005", "narrator": "Rob Inglis", "runtime": 1195, "synopsis": "HarperCollins Publishers Limited · unabridged · 2005", "cover": "saga/b60edd089038208906c0.jpg", "editionKeys": ["Rob Inglis"]},
            {"id": "audiosilo:the-two-towers:ensemble-cast-2007", "medium": "audiobook", "title": "The Two Towers", "ratingSource": "AudioSilo", "workId": "the-two-towers", "recordingId": "ensemble-cast-2007", "author": "J. R. R. Tolkien", "year": "2007", "narrator": "Full cast", "runtime": 208, "synopsis": "Highbridge Audio · dramatized adaptation · 2007-05-18", "cover": "saga/e1b927c87762c980c0df.jpg", "editionKeys": ["Full cast"]},
            {"id": "audiosilo:the-two-towers:rob-inglis-2005", "medium": "audiobook", "title": "The Two Towers", "ratingSource": "AudioSilo", "workId": "the-two-towers", "recordingId": "rob-inglis-2005", "author": "J. R. R. Tolkien", "year": "2005", "narrator": "Rob Inglis", "runtime": 996, "synopsis": "HarperCollins · unabridged · 2005", "cover": "saga/74d6e3032a2b4c45797a.jpg", "editionKeys": ["Rob Inglis"]},
            {"id": "audiosilo:the-return-of-the-king:full-cast-2007", "medium": "audiobook", "title": "The Return of the King", "ratingSource": "AudioSilo", "workId": "the-return-of-the-king", "recordingId": "full-cast-2007", "author": "J. R. R. Tolkien", "year": "2007", "narrator": "Full cast", "runtime": 213, "synopsis": "HighBridge, a division of Recorded Books · dramatized adaptation · 2007-05-18", "cover": "saga/7f689eea09e11d1de2e5.jpg", "editionKeys": ["Full cast"]},
            {"id": "audiosilo:the-return-of-the-king:rob-inglis-2005", "medium": "audiobook", "title": "The Return of the King", "ratingSource": "AudioSilo", "workId": "the-return-of-the-king", "recordingId": "rob-inglis-2005", "author": "J. R. R. Tolkien", "year": "2005", "narrator": "Rob Inglis", "runtime": 1030, "synopsis": "HarperCollins Publishers Limited · unabridged · 2005", "cover": "saga/4a6d1402d035df113551.jpg", "editionKeys": ["Rob Inglis"]},
            {"id": "audiosilo:the-silmarillion:martin-shaw-2015", "medium": "audiobook", "title": "The Silmarillion", "ratingSource": "AudioSilo", "workId": "the-silmarillion", "recordingId": "martin-shaw-2015", "author": "J. R. R. Tolkien", "year": "2015", "narrator": "Martin Shaw", "runtime": 900, "synopsis": "HarperCollins Publishers Limited · unabridged · 2015", "cover": "saga/60123a223aa3980c18bd.jpg", "editionKeys": ["Martin Shaw"]},
            {"id": "audiosilo:unfinished-tales:timothy-west-2021", "medium": "audiobook", "title": "Unfinished Tales", "ratingSource": "AudioSilo", "workId": "unfinished-tales", "recordingId": "timothy-west-2021", "author": "Christopher Tolkien, J. R. R. Tolkien", "year": "2021", "narrator": "Timothy West & Samuel West", "runtime": 1314, "synopsis": "HarperCollins · unabridged · 2021", "cover": "saga/a75e4135dcd2b8a848e6.jpg", "editionKeys": ["Timothy West & Samuel West"]},
            {"id": "audiosilo:the-children-of-hurin:christopher-lee-2006", "medium": "audiobook", "title": "The Children of Húrin", "ratingSource": "AudioSilo", "workId": "the-children-of-hurin", "recordingId": "christopher-lee-2006", "author": "J. R. R. Tolkien", "year": "2007", "narrator": "Christopher Lee", "runtime": 471, "synopsis": "HarperCollins Publishers Ltd · unabridged · 2007-09", "cover": "", "editionKeys": ["Christopher Lee"]},
            {"id": "audiosilo:beren-and-luthien:timothy-west-2020", "medium": "audiobook", "title": "Beren and Lúthien", "ratingSource": "AudioSilo", "workId": "beren-and-luthien", "recordingId": "timothy-west-2020", "author": "Christopher Tolkien, J. R. R. Tolkien", "year": "2020", "narrator": "Timothy West & Samuel West", "runtime": 415, "synopsis": "HarperCollins · unabridged · 2020", "cover": "saga/da705a9c15cd93f3dbef.jpg", "editionKeys": ["Timothy West & Samuel West"]},
            {"id": "audiosilo:the-fall-of-gondolin:timothy-west-2019", "medium": "audiobook", "title": "The Fall of Gondolin", "ratingSource": "AudioSilo", "workId": "the-fall-of-gondolin", "recordingId": "timothy-west-2019", "author": "J. R. R. Tolkien, Christopher Tolkien", "year": "2019", "narrator": "Timothy West & Samuel West", "runtime": 499, "synopsis": "HarperCollins · unabridged · 2019", "cover": "saga/d6f5b6d34492492002e3.jpg", "editionKeys": ["Timothy West & Samuel West"]},
            {"id": "audiosilo:the-fall-of-numenor:samuel-west-2022", "medium": "audiobook", "title": "The Fall of Númenor", "ratingSource": "AudioSilo", "workId": "the-fall-of-numenor", "recordingId": "samuel-west-2022", "author": "Brian Sibley, J. R. R. Tolkien", "year": "2022", "narrator": "Samuel West", "runtime": 654, "synopsis": "HarperCollins · unabridged · 2022", "cover": "saga/b4e52a9e1efa1927202b.jpg", "editionKeys": ["Samuel West"]},
            {"id": "audiosilo:the-adventures-of-tom-bombadil:derek-jacobi-2010", "medium": "audiobook", "title": "The Adventures of Tom Bombadil", "ratingSource": "AudioSilo", "workId": "the-adventures-of-tom-bombadil", "recordingId": "derek-jacobi-2010", "author": "J. R. R. Tolkien", "year": "2010", "narrator": "Derek Jacobi", "runtime": 83, "synopsis": "HarperCollins · unabridged · 2010", "cover": "saga/d0a85621c5d945d014ea.jpg", "editionKeys": ["Derek Jacobi"]},
            {"id": "audiosilo:the-letters-of-j-r-r-tolkien:samuel-west-2024", "medium": "audiobook", "title": "The Letters of J.R.R. Tolkien", "ratingSource": "AudioSilo", "workId": "the-letters-of-j-r-r-tolkien", "recordingId": "samuel-west-2024", "author": "J. R. R. Tolkien, Humphrey Carpenter, Christopher Tolkien", "year": "2024", "narrator": "Samuel West & Mike Grady & Chris Smith", "runtime": 1742, "synopsis": "HarperCollins · unabridged · 2024", "cover": "saga/c8bc17791e78da9d067e.jpg", "editionKeys": ["Samuel West & Mike Grady & Chris Smith"]},
            {"id": "audiosilo:tales-from-the-perilous-realm:derek-jacobi-2016", "medium": "audiobook", "title": "Tales from the Perilous Realm", "ratingSource": "AudioSilo", "workId": "tales-from-the-perilous-realm", "recordingId": "derek-jacobi-2016", "author": "J. R. R. Tolkien", "year": "2016", "narrator": "Derek Jacobi", "runtime": 462, "synopsis": "HarperCollins · unabridged · 2016-06-23", "cover": "saga/a49c8ab978951bc7c89d.jpg", "editionKeys": ["Derek Jacobi"]}
        ],
        "albums": [
            {"id": "MPREb_09eGyxqCIYE", "medium": "music", "title": "The Lord of the Rings: The Fellowship of the Ring (Original Motion Picture Soundtrack)", "ratingSource": "YouTube Music", "browseId": "MPREb_09eGyxqCIYE", "artists": ["Howard Shore"], "year": "2001", "cover": "saga/8315d68cde5de6d820b6.jpg"},
            {"id": "MPREb_wwVRBumXJR0", "medium": "music", "title": "The Lord of the Rings: The Fellowship of the Ring - The Complete Recordings", "ratingSource": "YouTube Music", "browseId": "MPREb_wwVRBumXJR0", "artists": ["Howard Shore"], "year": "2005", "cover": "saga/00a333c294b420b79ba2.jpg"},
            {"id": "MPREb_IxIpts1uuXO", "medium": "music", "title": "The Lord of the Rings: The Two Towers (Original Motion Picture Soundtrack)", "ratingSource": "YouTube Music", "browseId": "MPREb_IxIpts1uuXO", "artists": ["Howard Shore"], "year": "2002", "cover": "saga/e0605460767f982d2638.jpg"},
            {"id": "MPREb_yAjNigs5kVj", "medium": "music", "title": "The Lord of the Rings: The Two Towers - The Complete Recordings", "ratingSource": "YouTube Music", "browseId": "MPREb_yAjNigs5kVj", "artists": ["Howard Shore"], "year": "2006", "cover": "saga/1e10179788db12dc8d6d.jpg"},
            {"id": "MPREb_Sim3duZjSBQ", "medium": "music", "title": "The Lord of the Rings: The Return of the King (Original Motion Picture Soundtrack)", "ratingSource": "YouTube Music", "browseId": "MPREb_Sim3duZjSBQ", "artists": ["Howard Shore"], "year": "2003", "cover": "saga/750d03abfad5d3de50be.jpg"},
            {"id": "MPREb_3tia1pV3wA4", "medium": "music", "title": "The Lord of the Rings: The Return of the King - The Complete Recordings", "ratingSource": "YouTube Music", "browseId": "MPREb_3tia1pV3wA4", "artists": ["Howard Shore"], "cover": "saga/910254de6a5500643ad1.jpg"},
            {"id": "MPREb_gn1Tb6SyDUT", "medium": "music", "title": "The Hobbit: An Unexpected Journey (Original Motion Picture Soundtrack)", "ratingSource": "YouTube Music", "browseId": "MPREb_gn1Tb6SyDUT", "artists": ["Howard Shore"], "year": "2012", "cover": "saga/db715209278d2f9561b3.jpg"},
            {"id": "MPREb_H8RFIFls9Rr", "medium": "music", "title": "The Hobbit: The Desolation of Smaug (Original Motion Picture Soundtrack)", "ratingSource": "YouTube Music", "browseId": "MPREb_H8RFIFls9Rr", "artists": ["Howard Shore"], "year": "2013", "cover": "saga/cf79cc358694c101688e.jpg"},
            {"id": "MPREb_pK7FaphGAIY", "medium": "music", "title": "The Hobbit: The Battle of the Five Armies (Original Motion Picture Soundtrack)", "ratingSource": "YouTube Music", "browseId": "MPREb_pK7FaphGAIY", "artists": ["Howard Shore"], "year": "2014", "cover": "saga/ad0fd2b9902480ee4774.jpg"},
            {"id": "MPREb_qkaI8v5Bc4b", "medium": "music", "title": "The Lord of the Rings: The Rings of Power (Season One: Amazon Original Series Soundtrack)", "ratingSource": "YouTube Music", "browseId": "MPREb_qkaI8v5Bc4b", "artists": ["Bear McCreary · Howard Shore"], "year": "2022", "cover": "saga/a82def90a22539c9d3e0.jpg"},
            {"id": "MPREb_3ybYButM2OU", "medium": "music", "title": "The Lord of the Rings: The Rings of Power (Season 2: Amazon Original Series Soundtrack)", "ratingSource": "YouTube Music", "browseId": "MPREb_3ybYButM2OU", "artists": ["Bear McCreary"], "year": "2024", "cover": "saga/3ea237c1844cb217a35d.jpg"},
            {"id": "MPREb_cNY6XVQazt8", "medium": "music", "title": "The Lord of the Rings: The Rings of Power (Season 3: Prime Original Series Soundtrack)", "ratingSource": "YouTube Music", "browseId": "MPREb_cNY6XVQazt8", "artists": ["Bear McCreary"], "year": "2026", "cover": "saga/329cda6fee08ba2baaec.jpg"},
            {"id": "MPREb_HkNTdmxsNw6", "medium": "music", "title": "The Lord of the Rings: The War of the Rohirrim (Original Motion Picture Soundtrack)", "ratingSource": "YouTube Music", "browseId": "MPREb_HkNTdmxsNw6", "artists": ["Stephen Gallagher"], "year": "2024", "cover": "saga/be7ff109a8ff0dac4ec9.jpg"},
            {"id": "MPREb_KGBKLqE4Y9Z", "medium": "music", "title": "The Lord of the Rings (Original Soundtrack from the Animated Film)", "ratingSource": "YouTube Music", "browseId": "MPREb_KGBKLqE4Y9Z", "artists": ["Leonard Rosenman"], "cover": "saga/bccf770384e84f5c9772.jpg"}
        ],
        "shelves": [
            {
                "key": "books-0",
                "title": "Unfinished Tales & other histories",
                "items": [
                    {"id": "1602733743", "medium": "book", "title": "Unfinished Tales of Númenor and Middle-earth", "ratingSource": "Apple Books", "author": "J. R. R. Tolkien, Christopher Tolkien (editor)", "year": "2012", "synopsis": "Standard ebook. Apple Books edition · 2012-02-15.", "cover": "saga/b44f0d36f60ffcb2a1be.jpg"},
                    {"id": "1602733926", "medium": "book", "title": "The Nature of Middle-earth", "ratingSource": "Apple Books", "author": "J. R. R. Tolkien, Carl F. Hostetter (editor)", "year": "2021", "synopsis": "Edited collection. Apple Books edition · 2021-09-02.", "cover": "saga/f44b48dd62d36b7e5def.jpg"},
                    {"id": "1624463763", "medium": "book", "title": "The Fall of Númenor", "ratingSource": "Apple Books", "author": "J. R. R. Tolkien, Brian Sibley (editor), Alan Lee (illustrator)", "year": "2022", "synopsis": "Illustrated edited collection. Apple Books edition · 2022-11-15.", "cover": "saga/6f87054a4272ad26cab0.jpg"},
                    {"id": "449764782", "medium": "book", "title": "The History of The Hobbit", "ratingSource": "Apple Books", "author": "John D. Rateliff, J. R. R. Tolkien", "year": "2011", "synopsis": "Revised expanded combined edition. Apple Books edition · 2011-11-24.", "cover": "saga/6bada9f95c8c0bafdc7f.jpg"}
                ],
                "square": false
            },
            {
                "key": "books-1",
                "title": "The History of Middle-earth · Volumes 1–12",
                "items": [
                    {"id": "422046714", "medium": "book", "title": "The Book of Lost Tales 1", "ratingSource": "Apple Books", "author": "J. R. R. Tolkien, Christopher Tolkien (editor)", "year": "2011", "synopsis": "History of Middle-earth volume 1. Apple Books edition · 2011-02-24.", "cover": "saga/636bb62a83ab3f0bbcbf.jpg"},
                    {"id": "422046720", "medium": "book", "title": "The Book of Lost Tales 2", "ratingSource": "Apple Books", "author": "J. R. R. Tolkien, Christopher Tolkien (editor)", "year": "2011", "synopsis": "History of Middle-earth volume 2. Apple Books edition · 2011-03-03.", "cover": "saga/2d0db1d26a0285cc7a07.jpg"},
                    {"id": "429138751", "medium": "book", "title": "The Lays of Beleriand", "ratingSource": "Apple Books", "author": "J. R. R. Tolkien, Christopher Tolkien (editor)", "year": "2019", "synopsis": "History of Middle-earth volume 3. Apple Books edition · 2019-09-20.", "cover": "saga/81d18774bc2884d76b36.jpg"},
                    {"id": "429138756", "medium": "book", "title": "The Shaping of Middle-earth", "ratingSource": "Apple Books", "author": "J. R. R. Tolkien, Christopher Tolkien (editor)", "synopsis": "History of Middle-earth volume 4. Apple Books edition.", "cover": "saga/e161b5807d456d15ce69.jpg"},
                    {"id": "429138760", "medium": "book", "title": "The Lost Road and Other Writings", "ratingSource": "Apple Books", "author": "J. R. R. Tolkien, Christopher Tolkien (editor)", "synopsis": "History of Middle-earth volume 5. Apple Books edition.", "cover": "saga/602abc1278aaac211b96.jpg"},
                    {"id": "435822873", "medium": "book", "title": "The Return of the Shadow", "ratingSource": "Apple Books", "author": "J. R. R. Tolkien, Christopher Tolkien (editor)", "synopsis": "History of Middle-earth volume 6. Apple Books edition.", "cover": "saga/0cef92da66de001c5c4c.jpg"},
                    {"id": "435822981", "medium": "book", "title": "The Treason of Isengard", "ratingSource": "Apple Books", "author": "J. R. R. Tolkien, Christopher Tolkien (editor)", "synopsis": "History of Middle-earth volume 7. Apple Books edition.", "cover": "saga/cef244915250cb04f61f.jpg"},
                    {"id": "435822970", "medium": "book", "title": "The War of the Ring", "ratingSource": "Apple Books", "author": "J. R. R. Tolkien, Christopher Tolkien (editor)", "synopsis": "History of Middle-earth volume 8. Apple Books edition.", "cover": "saga/93b72667b986d85c0de1.jpg"},
                    {"id": "435822975", "medium": "book", "title": "Sauron Defeated", "ratingSource": "Apple Books", "author": "J. R. R. Tolkien, Christopher Tolkien (editor)", "synopsis": "History of Middle-earth volume 9. Apple Books edition.", "cover": "saga/69eb1a0686da2acfab87.jpg"},
                    {"id": "1572611848", "medium": "book", "title": "Morgoth's Ring", "ratingSource": "Apple Books", "author": "J. R. R. Tolkien, Christopher Tolkien (editor)", "synopsis": "History of Middle-earth volume 10. Apple Books edition.", "cover": "saga/a4edd2b81323a5a320f8.jpg"},
                    {"id": "440337158", "medium": "book", "title": "The War of the Jewels", "ratingSource": "Apple Books", "author": "J. R. R. Tolkien, Christopher Tolkien (editor)", "year": "2022", "synopsis": "History of Middle-earth volume 11. Apple Books edition · 2022-01-07.", "cover": "saga/e13692e7f349c18dcbf4.jpg"},
                    {"id": "440337268", "medium": "book", "title": "The Peoples of Middle-earth", "ratingSource": "Apple Books", "author": "J. R. R. Tolkien, Christopher Tolkien (editor)", "year": "2022", "synopsis": "History of Middle-earth volume 12. Apple Books edition · 2022-12-25.", "cover": "saga/563c13fc83f138e055a6.jpg"}
                ],
                "square": false
            },
            {
                "key": "books-2",
                "title": "Tales & poetry",
                "items": [
                    {"id": "6477756479", "medium": "book", "title": "The Adventures of Tom Bombadil", "ratingSource": "Apple Books", "author": "J. R. R. Tolkien, Christina Scull (editor), Wayne G. Hammond (editor), Pauline Baynes (illustrator)", "year": "2024", "synopsis": "Expanded annotated edition. Apple Books edition · 2024-08-20.", "cover": "saga/e0d31360346f219c930b.jpg"}
                ],
                "square": false
            },
            {
                "key": "books-3",
                "title": "Companions",
                "items": [
                    {"id": "1602733117", "medium": "book", "title": "The Atlas of Middle-earth", "ratingSource": "Apple Books", "author": "Karen Wynn Fonstad", "year": "2014", "synopsis": "Revised atlas. Apple Books edition · 2014-06-10.", "cover": "saga/f1fcbf8ba81e418957b7.jpg"}
                ],
                "square": false
            },
            {
                "key": "illustrated",
                "title": "Illustrated editions",
                "items": [
                    {"id": "1602733630", "medium": "book", "title": "The Hobbit", "ratingSource": "Apple Books", "author": "J. R. R. Tolkien", "year": "2012", "cover": "saga/b4a13a308a1d68fef291.jpg", "synopsis": "This beautiful gift edition&#xa0;of The Hobbit, J.R.R. Tolkien's classic prelude to his&#xa0;Lord of the Rings&#xa0;trilogy, features cover art, illustrations, and watercolor paintings by the artist Alan Lee.&#xa0;Bilbo Baggins is a hobbit who enjoys a comfortable, unambitious life, rarely traveling any farther than his pantry or cellar. But his contentment is disturbed when the wizard Gandalf and a company of dwarves arrive on his doorstep one day to whisk him away on an epic adventure. They have launched a plot to raid the treasure hoard guarded by Smaug the Magnificent, a large and very dangerous dragon. Bilbo reluctantly joins their epic quest, unaware that on his journey to the Lonely Mountain he will encounter both a magic ring and a frightening creature known as Gollum.&#xa0;Written for J.R.R. Tolkien's own children, The Hobbit has sold many millions of copies worldwide and established itself as a modern classic of fantasy literature."},
                    {"id": "6446484137", "medium": "book", "title": "The Hobbit Illustrated by the Author", "ratingSource": "Apple Books", "author": "J. R. R. Tolkien", "year": "2023", "cover": "saga/874bf0edb559ffbdea9e.jpg", "synopsis": "For the first time ever, a special enhanced edition of the enchanting prelude to&#xa0;The Lord of the Rings, illustrated throughout with over 50 sketches, drawings, paintings and maps by J.R.R. Tolkien himself.Bilbo Baggins is a hobbit who enjoys a comfortable, unambitious life, rarely travelling further than the pantry of his hobbit-hole in Bag End. But his contentment is disturbed when the wizard, Gandalf, and a company of thirteen dwarves arrive on his doorstep one day to whisk him away on an unexpected journey ‘there and back again.’ They have a plot to raid the treasure hoard of Smaug the Magnificent, a large and very dangerous dragon . . .Written for J.R.R. Tolkien’s own children,&#xa0;The Hobbit&#xa0;was published on 21 September 1937. With a beautiful cover design, a handful of black &amp; white drawings and two maps by the author himself, the book became an instant success and was reprinted shortly afterwards with five color plates.Tolkien’s own selection of finished paintings and drawings have become inseparable from his text, adorning editions of&#xa0;The Hobbit&#xa0;for more than 85 years. But the published art has afforded only a glimpse of Tolkien’s creative process, and many additional sketches, colored drawings and maps – although exhibited and published elsewhere – have never appeared within the pages of&#xa0;The Hobbit.In this unique enhanced edition of Tolkien’s enchanting classic tale, the full panoply of his art is reproduced for the first time, presenting more than 50 illustrations to accompany Bilbo Baggins on his adventure ‘there and back again.’"},
                    {"id": "6782001013", "medium": "book", "title": "The Hobbit", "ratingSource": "Apple Books", "author": "J. R. R. Tolkien", "year": "2026", "cover": "saga/48ff7a207c5f1d3cb9be.jpg"},
                    {"id": "1602728897", "medium": "book", "title": "The Lord of the Rings Illustrated", "ratingSource": "Apple Books", "author": "J. R. R. Tolkien", "cover": "saga/42dfee9e8775fb737f3a.jpg", "synopsis": "For the first time ever, a very special collector’s edition of J. R. R. Tolkien’s classic masterpiece, The Lord of the Rings, gorgeously illustrated throughout in color by the author himself.Since it was first published in 1954,&#xa0;The Lord of the Rings&#xa0;has been a book people have treasured. Steeped in unrivaled magic and otherworldliness, Tolkien’s sweeping high fantasy book and epic adventure has touched the hearts of young and old alike. More than 150 million copies of its many editions have been sold around the world, and occasional collectors’ editions become prized and valuable items of publishing.This one-volume, jacketed hardcover edition contains the complete text, fully corrected and reset, which is printed in red and black and features, for the very first time, thirty color illustrations, maps and sketches drawn by Tolkien himself as he composed this epic fantasy novel. These include the pages from the Book of Mazarbul, marvelous facsimiles created by Tolkien to accompany the famous ‘Bridge of Khazad-dum’ chapter. Also appearing are two maps drawn by Christopher Tolkien revealing all the detail of Middle-earth.This beautifully crafted volume brings readers closer to Tolkien’s vision than ever before.Original Artwork by Tolkien: For the very first time, this landmark edition features thirty color illustrations, maps, and sketches drawn by the author himself.The Complete Epic: Contains the full text of this fantasy classic, fully corrected and reset.Exclusive Facsimiles: Includes marvelous reproductions of the pages from the Book of Mazarbul, created by Tolkien for the iconic ‘Bridge of Khazad-dum’ chapter.Detailed Maps of Middle-earth: Comes with two maps drawn by Christopher Tolkien, revealing the world in intricate detail."},
                    {"id": "1617787445", "medium": "book", "title": "The Silmarillion Illustrated Edition", "ratingSource": "Apple Books", "author": "J. R. R. Tolkien", "year": "2022", "cover": "saga/a063475185c0b42140bb.jpg", "synopsis": "Experience Middle-earth like never before in this special edition of the forerunner to The Lord of the Rings, illustrated throughout in color by J.R.R. Tolkien himself. The Silmarillion&#xa0;is a doorway to the history, mythology, key characters, and defining tales of the early ages of Middle-earth—an essential volume for any Tolkien reader eager for a deeper journey.The Silmarilli were three perfect jewels, fashioned by Fëanor, most gifted of the Elves, and within them was imprisoned the last Light of the Two Trees of Valinor. But the first Dark Lord, Morgoth, stole the jewels and set them within his iron crown, guarded in the impenetrable fortress of Angband in the north of Middle-earth.This high fantasy saga is the history of the rebellion of Fëanor and his kindred against the gods, their exile from Valinor and return to Middle-earth, and their war, hopeless despite all the heroism, against the great Enemy. The Silmarillion is the ancient drama to which the characters in The Lord of the Rings look back, and in whose events some of them such as Elrond and Galadriel took part.The book also includes several shorter works that expand on Tolkien's world-building: the Ainulindalë, a myth of the Creation, and the Valaquenta, in which the nature and powers of each of the gods is described. The Akallabêth recounts the downfall of the great island kingdom of Númenor at the end of the Second Age, and Of the Rings of Power tells of the great events at the end of the Third Age, as narrated in The Lord of the Rings.Tolkien could not publish The Silmarillion in his lifetime, as it grew with him, so he would leave it to his son, Christopher Tolkien, to edit the work from many manuscripts and bring his father’s great vision to publishable form, so completing this epic fantasy masterpiece and the literary achievement of a lifetime. This special edition presents anew this seminal first step towards mapping out the posthumous publishing of Middle-earth, and the beginning of an illustrious forty years and more than twenty books celebrating his father’s legacy.This definitive new edition includes, by way of an introduction, a letter written by Tolkien in 1951 which provides a brilliant exposition of the earlier Ages, and for the first time in its history is presented with Tolkien’s own paintings and drawings, which reveal the breathtaking grandeur and beauty of his vision of the First Age of Middle-earth, the foundation of his complete legendarium.This foundational history of the Elder Days is the bedrock of Tolkien’s entire legendarium, featuring:The Music of Creation: From the Music of the Ainur that sang the world into being to the forging of the Silmarils—three perfect jewels that held the last Light of the Two Trees of Valinor.The First Dark Lord: Witness the rise of Morgoth, the great Enemy, and his theft of the Silmarils, setting in motion a hopeless, heroic war that defines an age for all of Middle-earth.The Exile of the Noldor: Discover the history of Fëanor’s rebellion and the flight of the Elves from Valinor, an ancient drama that characters like Elrond and Galadriel look back on with sorrow.Illustrations by the Author: For the first time in its history, experience Tolkien’s vision in his own breathtaking paintings and drawings, revealing the grandeur and beauty of the First Age.Lost Tales of the Elder Days: Explore shorter works covering the myth of Creation, the nature of the gods, the catastrophic downfall of the island kingdom of Númenor, and the history of the Rings of Power."}
                ],
                "square": false
            },
            {
                "key": "graphics",
                "title": "Graphic novel adaptations",
                "items": [
                    {"id": "gcd:28897", "medium": "comic", "title": "The Hobbit: A Graphic Novel", "ratingSource": "Grand Comics Database", "gcdId": 28897, "issueIds": [], "catalogueUrl": "https://www.comics.org/series/28897/", "cover": "saga/321d040a3e747aa2e173.jpg"}
                ],
                "square": false
            },
            {
                "key": "score-releases",
                "title": "Additional scores",
                "items": [
                    {"id": "MPREb_osYkOowOVUB", "medium": "music", "title": "The Lord of the Rings: The Rings of Power (Season One, Episode One: A Shadow of the Past - Amazon Original Series Soundtrack)", "ratingSource": "YouTube Music", "browseId": "MPREb_osYkOowOVUB", "artists": [], "year": "2022", "cover": "saga/3741eefe720d3d47495f.jpg"},
                    {"id": "MPREb_VSwsygI1rAL", "medium": "music", "title": "The Lord of the Rings: The Rings of Power (Season One, Episode Two: Adrift - Amazon Original Series Soundtrack)", "ratingSource": "YouTube Music", "browseId": "MPREb_VSwsygI1rAL", "artists": [], "year": "2022", "cover": "saga/1d088dc12438e5832274.jpg"},
                    {"id": "MPREb_IoaP6QYSnlX", "medium": "music", "title": "The Lord of the Rings: The Rings of Power (Season One, Episode Three: Adar - Amazon Original Series Soundtrack)", "ratingSource": "YouTube Music", "browseId": "MPREb_IoaP6QYSnlX", "artists": [], "year": "2022", "cover": "saga/220c665cc40cce4b14ce.jpg"},
                    {"id": "MPREb_blFDXqOuoQj", "medium": "music", "title": "The Lord of the Rings: The Rings of Power (Season One, Episode Four: The Great Wave - Amazon Original Series Soundtrack)", "ratingSource": "YouTube Music", "browseId": "MPREb_blFDXqOuoQj", "artists": [], "year": "2022", "cover": "saga/329e49abb5775df765ef.jpg"},
                    {"id": "MPREb_YnHDXO0srjx", "medium": "music", "title": "The Lord of the Rings: The Rings of Power (Season One, Episode Five: Partings) [Amazon Original Series Soundtrack]", "ratingSource": "YouTube Music", "browseId": "MPREb_YnHDXO0srjx", "artists": [], "year": "2022", "cover": "saga/dacf19c719fce1ae0ece.jpg"},
                    {"id": "MPREb_MQxKahlNLwl", "medium": "music", "title": "The Lord of the Rings: The Rings of Power (Season One, Episode Six: Udûn - Amazon Original Series Soundtrack)", "ratingSource": "YouTube Music", "browseId": "MPREb_MQxKahlNLwl", "artists": [], "year": "2022", "cover": "saga/c0d03ff3f3575cce44ae.jpg"},
                    {"id": "MPREb_WGMOaMUtB2F", "medium": "music", "title": "The Lord of the Rings: The Rings of Power (Season One, Episode Seven: The Eye - Amazon Original Series Soundtrack)", "ratingSource": "YouTube Music", "browseId": "MPREb_WGMOaMUtB2F", "artists": [], "year": "2022", "cover": "saga/2d113754b2a2754cc1cc.jpg"},
                    {"id": "MPREb_b2ItiIVN1L8", "medium": "music", "title": "The Lord of the Rings: The Rings of Power (Season One, Episode Eight: Alloyed - Amazon Original Series Soundtrack)", "ratingSource": "YouTube Music", "browseId": "MPREb_b2ItiIVN1L8", "artists": [], "year": "2022", "cover": "saga/4364e0dac5af6a245d73.jpg"},
                    {"id": "MPREb_CYWJINnF7c1", "medium": "music", "title": "The Lord of the Rings: The Rings of Power (Season Two, Episode One: Elven Kings Under The Sky - Amazon Original Series Soundtrack)", "ratingSource": "YouTube Music", "browseId": "MPREb_CYWJINnF7c1", "artists": [], "year": "2024", "cover": "saga/8eec21c155c845d80bc9.jpg"},
                    {"id": "MPREb_tky0NKlWoDZ", "medium": "music", "title": "The Lord of the Rings: The Rings of Power (Season Two, Episode Two: Where The Stars Are Strange - Amazon Original Series Soundtrack)", "ratingSource": "YouTube Music", "browseId": "MPREb_tky0NKlWoDZ", "artists": [], "year": "2024", "cover": "saga/465bcf9039b9a029680f.jpg"},
                    {"id": "MPREb_RgWTDkEVkER", "medium": "music", "title": "The Lord of the Rings: The Rings of Power (Season Two, Episode Three: The Eagle And The Sceptre - Amazon Original Series Soundtrack)", "ratingSource": "YouTube Music", "browseId": "MPREb_RgWTDkEVkER", "artists": [], "year": "2024", "cover": "saga/6c59eacbf6be87c2a002.jpg"},
                    {"id": "MPREb_UYrzYWY5h1E", "medium": "music", "title": "The Lord of the Rings: The Rings of Power (Season Two, Episode Four: Eldest - Amazon Original Series Soundtrack)", "ratingSource": "YouTube Music", "browseId": "MPREb_UYrzYWY5h1E", "artists": [], "year": "2024", "cover": "saga/ce75243c699c422ab879.jpg"},
                    {"id": "MPREb_ItmJg9MANhx", "medium": "music", "title": "The Lord of the Rings: The Rings of Power (Season Two, Episode Five: Halls Of Stone - Amazon Original Series Soundtrack)", "ratingSource": "YouTube Music", "browseId": "MPREb_ItmJg9MANhx", "artists": [], "year": "2024", "cover": "saga/c84747af44ff1fbcb691.jpg"},
                    {"id": "MPREb_6ZrZSITE9BD", "medium": "music", "title": "The Lord of the Rings: The Rings of Power (Season Two, Episode Six: Where Is He? - Amazon Original Series Soundtrack)", "ratingSource": "YouTube Music", "browseId": "MPREb_6ZrZSITE9BD", "artists": [], "year": "2024", "cover": "saga/9e0401c1580db0129808.jpg"},
                    {"id": "MPREb_roIhz0jrjXk", "medium": "music", "title": "The Lord of the Rings: The Rings of Power (Season Two, Episode Seven: Doomed To Die - Amazon Original Series Soundtrack)", "ratingSource": "YouTube Music", "browseId": "MPREb_roIhz0jrjXk", "artists": [], "year": "2024", "cover": "saga/bbc00d134afa856ef54c.jpg"},
                    {"id": "MPREb_GVhPwKRN0j2", "medium": "music", "title": "The Lord of the Rings: The Rings of Power (Season Two, Episode Eight: Shadow And Flame - Amazon Original Series Soundtrack)", "ratingSource": "YouTube Music", "browseId": "MPREb_GVhPwKRN0j2", "artists": [], "year": "2024", "cover": "saga/3847cf4ef246662b212c.jpg"}
                ],
                "square": true
            },
            {
                "key": "songs",
                "title": "Songs & recordings",
                "items": [
                    {"id": "nt3Ggo1CE3g", "medium": "music", "title": "May It Be", "ratingSource": "YouTube Music", "videoId": "nt3Ggo1CE3g", "artists": [], "year": "2020", "cover": "https://i.ytimg.com/vi/nt3Ggo1CE3g/hqdefault.jpg"},
                    {"id": "yPwZQiYsL4w", "medium": "music", "title": "Gollum's Song", "ratingSource": "YouTube Music", "videoId": "yPwZQiYsL4w", "artists": [], "cover": "https://i.ytimg.com/vi/yPwZQiYsL4w/hqdefault.jpg"},
                    {"id": "MNJ0vIUj4ww", "medium": "music", "title": "Song of the Lonely Mountain", "ratingSource": "YouTube Music", "videoId": "MNJ0vIUj4ww", "artists": [], "cover": "https://i.ytimg.com/vi/MNJ0vIUj4ww/hqdefault.jpg"},
                    {"id": "LKCojXWLNEM", "medium": "music", "title": "I See Fire", "ratingSource": "YouTube Music", "videoId": "LKCojXWLNEM", "artists": [], "year": "2022", "cover": "https://i.ytimg.com/vi/LKCojXWLNEM/hqdefault.jpg"},
                    {"id": "q8ir8rVl2Z4", "medium": "music", "title": "The Last Goodbye", "ratingSource": "YouTube Music", "videoId": "q8ir8rVl2Z4", "artists": [], "year": "2014", "cover": "https://i.ytimg.com/vi/q8ir8rVl2Z4/hqdefault.jpg"},
                    {"id": "DsHDUIxNX3o", "medium": "music", "title": "The Rider", "ratingSource": "YouTube Music", "videoId": "DsHDUIxNX3o", "artists": [], "year": "2024", "cover": "https://i.ytimg.com/vi/DsHDUIxNX3o/hqdefault.jpg"},
                    {"id": "oemkWt36hvk", "medium": "music", "title": "The Rider", "ratingSource": "YouTube Music", "videoId": "oemkWt36hvk", "artists": [], "year": "2024", "cover": "https://i.ytimg.com/vi/oemkWt36hvk/hqdefault.jpg"},
                    {"id": "F1efWC-qEjM", "medium": "music", "title": "The Rings of Power Main Title", "ratingSource": "YouTube Music", "videoId": "F1efWC-qEjM", "artists": [], "cover": "https://i.ytimg.com/vi/F1efWC-qEjM/hqdefault.jpg"},
                    {"id": "KqC0YxJROP0", "medium": "music", "title": "Where the Shadows Lie", "ratingSource": "YouTube Music", "videoId": "KqC0YxJROP0", "artists": [], "year": "2022", "cover": "https://i.ytimg.com/vi/KqC0YxJROP0/hqdefault.jpg"},
                    {"id": "1Iga35OFeNE", "medium": "music", "title": "Morning Shall Come", "ratingSource": "YouTube Music", "videoId": "1Iga35OFeNE", "artists": [], "year": "2026", "cover": "https://i.ytimg.com/vi/1Iga35OFeNE/hqdefault.jpg"},
                    {"id": "t15lgu_vk2Q", "medium": "music", "title": "Morning Shall Come", "ratingSource": "YouTube Music", "videoId": "t15lgu_vk2Q", "artists": [], "year": "2026", "cover": "https://i.ytimg.com/vi/t15lgu_vk2Q/hqdefault.jpg"},
                    {"id": "7XX0KPpkr8Y", "medium": "music", "title": "A Long-Expected Party (Live from Paris)", "ratingSource": "YouTube Music", "videoId": "7XX0KPpkr8Y", "artists": [], "year": "2024", "cover": "https://i.ytimg.com/vi/7XX0KPpkr8Y/hqdefault.jpg"}
                ],
                "square": true
            },
            {
                "key": "upcoming-film",
                "title": "Upcoming films",
                "items": [
                    {"id": "tt32328070", "seriesId": "tt32328070", "medium": "screen", "type": "movie", "title": "The Hunt for Gollum", "ratingSource": "Cinemeta", "cover": "saga/71f398b0b4622a520135.jpg"}
                ]
            }
        ],
        "gallery": [
            {"title": "The Fellowship of the Ring", "cover": "saga/d941e6e82a63220b3acc.jpg"},
            {"title": "The Two Towers", "cover": "saga/0ef5ab7222c321bbd00c.jpg"},
            {"title": "The Return of the King", "cover": "saga/1f4dfe3d09889e4adc8c.jpg"},
            {"title": "The Rings of Power", "cover": "saga/340d26678bdb91ce83bc.jpg"}
        ],
        "editions": [
            {"key": "Andy Serkis", "name": "Andy Serkis", "label": "", "portrait": "saga/91929b64d88e51c5525e.jpg"},
            {"key": "Full cast", "name": "Full cast", "label": "", "portrait": "saga/069d1bc6855e30c261ae.jpg"},
            {"key": "Bernard Cribbins & David Wood & Jan Francis & Maurice Denham", "name": "Bernard Cribbins & David Wood & Jan Francis & Maurice Denham", "label": "", "portrait": "saga/851cbf0899071789a46c.jpg"},
            {"key": "Martin Shaw", "name": "Martin Shaw", "label": "", "portrait": "saga/1928bfc39ab93cc4881d.jpg"},
            {"key": "Rob Inglis", "name": "Rob Inglis", "label": "", "portrait": "saga/686e17ad9d74b1254d6f.jpg"},
            {"key": "Timothy West & Samuel West", "name": "Timothy West & Samuel West", "label": "", "portrait": "saga/a75e4135dcd2b8a848e6.jpg"},
            {"key": "Christopher Lee", "name": "Christopher Lee", "label": "", "portrait": ""},
            {"key": "Samuel West", "name": "Samuel West", "label": "", "portrait": "saga/b4e52a9e1efa1927202b.jpg"},
            {"key": "Derek Jacobi", "name": "Derek Jacobi", "label": "", "portrait": "saga/d0a85621c5d945d014ea.jpg"},
            {"key": "Samuel West & Mike Grady & Chris Smith", "name": "Samuel West & Mike Grady & Chris Smith", "label": "", "portrait": "saga/c8bc17791e78da9d067e.jpg"}
        ],
        "facts": [
            {"label": "Creator", "value": "J. R. R. Tolkien"},
            {"label": "Books", "value": "27"},
            {"label": "Screen titles", "value": "11"},
            {"label": "Audio recordings", "value": "24"}
        ],
        "feature": {
            "title": "The Rings of Power · Season 3",
            "trailer": "maP_Kyy3DCA",
            "credit": "Prime Video",
            "cover": "https://images.metahub.space/background/medium/tt7631058/img"
        }
    },
    "A Song of Ice and Fire": {
        "title": "A Song of Ice and Fire",
        "order": ["novels", "comics", "films", "soundtracks", "audiobooks", "beyond", "featured", "gallery", "information"],
        "screenLabel": "TV Shows",
        "bookGroups": [
            {
                "title": "The novels",
                "items": [
                    {"id": "419935229", "medium": "book", "title": "A Game of Thrones", "ratingSource": "Apple Books", "author": "George R. R. Martin", "year": "1996", "cover": "saga/51b3d3392be03be852b2.jpg"},
                    {"id": "419935303", "medium": "book", "title": "A Clash of Kings", "ratingSource": "Apple Books", "author": "George R. R. Martin", "year": "1998", "cover": "saga/ab005374619eeea7dbaa.jpg"},
                    {"id": "419935315", "medium": "book", "title": "A Storm of Swords", "ratingSource": "Apple Books", "author": "George R. R. Martin", "year": "2000", "cover": "saga/d58a8efd375a9fe5b0a2.jpg"},
                    {"id": "419935414", "medium": "book", "title": "A Feast for Crows", "ratingSource": "Apple Books", "author": "George R. R. Martin", "year": "2005", "cover": "saga/cd67ef3cc6b07e783245.jpg"},
                    {"id": "424007351", "medium": "book", "title": "A Dance with Dragons", "ratingSource": "Apple Books", "author": "George R. R. Martin", "year": "2011", "cover": "saga/308881da762f031a7de4.jpg"}
                ]
            }
        ],
        "screenGroups": [
            {
                "title": "Game of Thrones",
                "items": [
                    {"id": "tt0944947:1", "medium": "screen", "title": "Game of Thrones · Season 1", "ratingSource": "Cinemeta", "seriesId": "tt0944947", "type": "series", "requestedSeason": 1, "cover": "saga/478fa813b3e7fd93196a.jpg", "releaseInfo": "2011"},
                    {"id": "tt0944947:2", "medium": "screen", "title": "Game of Thrones · Season 2", "ratingSource": "Cinemeta", "seriesId": "tt0944947", "type": "series", "requestedSeason": 2, "cover": "saga/bdefcb11c05ad36f78e6.jpg", "releaseInfo": "2012"},
                    {"id": "tt0944947:3", "medium": "screen", "title": "Game of Thrones · Season 3", "ratingSource": "Cinemeta", "seriesId": "tt0944947", "type": "series", "requestedSeason": 3, "cover": "saga/96dcb3f431b2fb721e03.jpg", "releaseInfo": "2013"},
                    {"id": "tt0944947:4", "medium": "screen", "title": "Game of Thrones · Season 4", "ratingSource": "Cinemeta", "seriesId": "tt0944947", "type": "series", "requestedSeason": 4, "cover": "saga/3ab1dc77e261bd00edd4.jpg", "releaseInfo": "2014"},
                    {"id": "tt0944947:5", "medium": "screen", "title": "Game of Thrones · Season 5", "ratingSource": "Cinemeta", "seriesId": "tt0944947", "type": "series", "requestedSeason": 5, "cover": "saga/2584ac33b2ba369ac0e7.jpg", "releaseInfo": "2015"},
                    {"id": "tt0944947:6", "medium": "screen", "title": "Game of Thrones · Season 6", "ratingSource": "Cinemeta", "seriesId": "tt0944947", "type": "series", "requestedSeason": 6, "cover": "saga/a81b5e396e17de653f6e.jpg", "releaseInfo": "2016"},
                    {"id": "tt0944947:7", "medium": "screen", "title": "Game of Thrones · Season 7", "ratingSource": "Cinemeta", "seriesId": "tt0944947", "type": "series", "requestedSeason": 7, "cover": "saga/499593e4053c1a71c5a9.jpg", "releaseInfo": "2017"},
                    {"id": "tt0944947:8", "medium": "screen", "title": "Game of Thrones · Season 8", "ratingSource": "Cinemeta", "seriesId": "tt0944947", "type": "series", "requestedSeason": 8, "cover": "saga/06476178e7481f2b9da7.jpg", "releaseInfo": "2019"}
                ]
            },
            {
                "title": "House of the Dragon",
                "items": [
                    {"id": "tt11198330:1", "medium": "screen", "title": "House of the Dragon · Season 1", "ratingSource": "Cinemeta", "seriesId": "tt11198330", "type": "series", "requestedSeason": 1, "cover": "saga/a1901c19675f8fcb04d2.jpg", "releaseInfo": "2022"},
                    {"id": "tt11198330:2", "medium": "screen", "title": "House of the Dragon · Season 2", "ratingSource": "Cinemeta", "seriesId": "tt11198330", "type": "series", "requestedSeason": 2, "cover": "saga/99262075a8a33e5bf315.jpg", "releaseInfo": "2024"},
                    {"id": "tt11198330:3", "medium": "screen", "title": "House of the Dragon · Season 3", "ratingSource": "Cinemeta", "seriesId": "tt11198330", "type": "series", "requestedSeason": 3, "cover": "saga/b772f0d93050f3eb47ce.jpg", "releaseInfo": "2026"}
                ]
            },
            {
                "title": "A Knight of the Seven Kingdoms",
                "items": [
                    {"id": "tt27497448:1", "medium": "screen", "title": "A Knight of the Seven Kingdoms · Season 1", "ratingSource": "Cinemeta", "seriesId": "tt27497448", "type": "series", "requestedSeason": 1, "cover": "saga/2cc87cf2c65a6720e0bb.jpg", "releaseInfo": "2026"}
                ]
            }
        ],
        "recordings": [
            {"id": "audiosilo:a-game-of-thrones:roy-dotrice-2004", "medium": "audiobook", "title": "A Game of Thrones", "ratingSource": "AudioSilo", "workId": "a-game-of-thrones", "recordingId": "roy-dotrice-2004", "author": "George R. R. Martin", "year": "2004", "narrator": "Roy Dotrice", "cover": "saga/5402528be98a15e9ab82.jpg", "editionKeys": ["Roy Dotrice"]},
            {"id": "audiosilo:a-storm-of-swords:roy-dotrice-2011-2", "medium": "audiobook", "title": "A Storm of Swords: Blood and Gold", "ratingSource": "AudioSilo", "workId": "a-storm-of-swords", "recordingId": "roy-dotrice-2011-2", "author": "George R. R. Martin", "year": "2011", "narrator": "Roy Dotrice", "partLabel": "Part 2 only", "cover": "saga/86fbd30e7d9cd21f8f67.jpg", "editionKeys": ["Roy Dotrice"]},
            {"id": "audiosilo:a-feast-for-crows:roy-dotrice-2011", "medium": "audiobook", "title": "A Feast for Crows", "ratingSource": "AudioSilo", "workId": "a-feast-for-crows", "recordingId": "roy-dotrice-2011", "author": "George R. R. Martin", "year": "2011", "narrator": "Roy Dotrice", "cover": "saga/6817769f544e6628b8d7.jpg", "editionKeys": ["Roy Dotrice"]},
            {"id": "audiosilo:a-dance-with-dragons:roy-dotrice-2011-2", "medium": "audiobook", "title": "A Dance with Dragons: After the Feast", "ratingSource": "AudioSilo", "workId": "a-dance-with-dragons", "recordingId": "roy-dotrice-2011-2", "author": "George R. R. Martin", "year": "2011", "narrator": "Roy Dotrice", "partLabel": "Part 2 only", "cover": "saga/be465308e8d618b90b64.jpg", "editionKeys": ["Roy Dotrice"]}
        ],
        "albums": [
            {"id": "MPREb_jkTXrWk8BSr", "medium": "music", "title": "Game Of Thrones (Music From The HBO Series)", "ratingSource": "YouTube Music", "browseId": "MPREb_jkTXrWk8BSr", "artists": ["Ramin Djawadi"], "year": "2011", "cover": "saga/264785e666e0966da385.jpg"},
            {"id": "MPREb_HRZhqQ1GZXQ", "medium": "music", "title": "Game Of Thrones: Season 2 (Music From The HBO Series)", "ratingSource": "YouTube Music", "browseId": "MPREb_HRZhqQ1GZXQ", "artists": ["Ramin Djawadi"], "year": "2012", "cover": "saga/eee9689b778515c13655.jpg"},
            {"id": "MPREb_o6Q9t62lT7M", "medium": "music", "title": "Game Of Thrones: Season 3 (Music from the HBO Series)", "ratingSource": "YouTube Music", "browseId": "MPREb_o6Q9t62lT7M", "artists": ["Ramin Djawadi"], "year": "2013", "cover": "saga/e7d33d374a9480acc158.jpg"},
            {"id": "MPREb_7pBBJ1jd1R3", "medium": "music", "title": "Game Of Thrones: Season 4 (Music from the HBO Series)", "ratingSource": "YouTube Music", "browseId": "MPREb_7pBBJ1jd1R3", "artists": ["Ramin Djawadi"], "year": "2014", "cover": "saga/418069fbb0b46d17d97f.jpg"},
            {"id": "MPREb_y2Qm8VuuD7C", "medium": "music", "title": "Game Of Thrones: Season 5 (Music from the HBO Series)", "ratingSource": "YouTube Music", "browseId": "MPREb_y2Qm8VuuD7C", "artists": ["Ramin Djawadi"], "year": "2015", "cover": "saga/5b14bbeb8cdb23315ac0.jpg"},
            {"id": "MPREb_H8YUMmjha6U", "medium": "music", "title": "Game of Thrones (Music from the HBO® Series - Season 6)", "ratingSource": "YouTube Music", "browseId": "MPREb_H8YUMmjha6U", "artists": ["Ramin Djawadi"], "year": "2016", "cover": "saga/2f8676ca07d287a5a2d7.jpg"},
            {"id": "MPREb_mzc9NUfBwmF", "medium": "music", "title": "Game Of Thrones: Season 7 (Music from the HBO Series)", "ratingSource": "YouTube Music", "browseId": "MPREb_mzc9NUfBwmF", "artists": ["Ramin Djawadi"], "year": "2017", "cover": "saga/d74a5a4ae55b318e4ca5.jpg"},
            {"id": "MPREb_yPFiB37kgFP", "medium": "music", "title": "Game Of Thrones: Season 8 (Music from the HBO Series)", "ratingSource": "YouTube Music", "browseId": "MPREb_yPFiB37kgFP", "artists": ["Ramin Djawadi"], "year": "2019", "cover": "saga/d5a5dd9bc3374fdb5339.jpg"},
            {"id": "MPREb_YaxOpq4EJCP", "medium": "music", "title": "House of the Dragon: Season 1 (Soundtrack from the HBO® Series)", "ratingSource": "YouTube Music", "browseId": "MPREb_YaxOpq4EJCP", "artists": ["Ramin Djawadi"], "year": "2022", "cover": "saga/ca5739044c25bc12aec8.jpg"},
            {"id": "MPREb_IKbzD6mLk4x", "medium": "music", "title": "House of the Dragon: Season 2 (Soundtrack from the HBO® Series)", "ratingSource": "YouTube Music", "browseId": "MPREb_IKbzD6mLk4x", "artists": ["Ramin Djawadi"], "year": "2024", "cover": "saga/b887cd5c56f043dd2ce0.jpg"},
            {"id": "MPREb_o7Bm3Zh7a3I", "medium": "music", "title": "House of the Dragon: Season 3 (Soundtrack from the HBO® Series)", "ratingSource": "YouTube Music", "browseId": "MPREb_o7Bm3Zh7a3I", "artists": ["Ramin Djawadi"], "year": "2026", "cover": "saga/a22478c35f7e5a343c93.jpg"},
            {"id": "MPREb_1RuNYwHNwD4", "medium": "music", "title": "A Knight of the Seven Kingdoms: Season 1 (Soundtrack from the HBO® Original Series)", "ratingSource": "YouTube Music", "browseId": "MPREb_1RuNYwHNwD4", "artists": ["Dan Romer"], "year": "2026", "cover": "saga/0e7fe26f1c6a703c7865.jpg"}
        ],
        "albumHeading": "Game of Thrones",
        "albumDividerTitle": "House of the Dragon · A Knight of the Seven Kingdoms",
        "comics": {
            "title": "A Game of Thrones: The Graphic Novel",
            "series": {
                "id": "gcd:68750",
                "medium": "comic",
                "title": "A Game of Thrones: The Graphic Novel (collected series)",
                "ratingSource": "Grand Comics Database",
                "gcdId": 68750,
                "issueIds": [
                    {"id": "1008868", "title": "A Game of Thrones: The Graphic Novel, Volume 1"},
                    {"id": "1664715", "title": "A Game of Thrones: The Graphic Novel, Volume 2"},
                    {"id": "1664716", "title": "A Game of Thrones: The Graphic Novel, Volume 3"},
                    {"id": "1664717", "title": "A Game of Thrones: The Graphic Novel, Volume 4"}
                ],
                "catalogueUrl": "https://www.comics.org/series/68750/",
                "cover": "saga/abb16aaba2e452c5b713.jpg"
            },
            "volumes": [
                {"id": "gcd:1008868", "medium": "comic", "title": "A Game of Thrones: The Graphic Novel, Volume 1", "ratingSource": "Grand Comics Database", "gcdId": 68750, "issueIds": [{"id": "1008868", "title": "A Game of Thrones: The Graphic Novel, Volume 1"}], "catalogueUrl": "https://www.comics.org/issue/1008868/", "cover": "saga/abb16aaba2e452c5b713.jpg"},
                {"id": "gcd:1664715", "medium": "comic", "title": "A Game of Thrones: The Graphic Novel, Volume 2", "ratingSource": "Grand Comics Database", "gcdId": 68750, "issueIds": [{"id": "1664715", "title": "A Game of Thrones: The Graphic Novel, Volume 2"}], "catalogueUrl": "https://www.comics.org/issue/1664715/", "cover": "saga/1678d79601927cda013d.jpg"},
                {"id": "gcd:1664716", "medium": "comic", "title": "A Game of Thrones: The Graphic Novel, Volume 3", "ratingSource": "Grand Comics Database", "gcdId": 68750, "issueIds": [{"id": "1664716", "title": "A Game of Thrones: The Graphic Novel, Volume 3"}], "catalogueUrl": "https://www.comics.org/issue/1664716/", "cover": "saga/cedebef49e7950ce9741.jpg"},
                {"id": "gcd:1664717", "medium": "comic", "title": "A Game of Thrones: The Graphic Novel, Volume 4", "ratingSource": "Grand Comics Database", "gcdId": 68750, "issueIds": [{"id": "1664717", "title": "A Game of Thrones: The Graphic Novel, Volume 4"}], "catalogueUrl": "https://www.comics.org/issue/1664717/", "cover": "saga/e53b3904e8c2911b2355.jpg"}
            ],
            "rows": [
                {
                    "key": "clash-of-kings",
                    "title": "A Clash of Kings",
                    "items": [
                        {"id": "gcd:114719", "medium": "comic", "title": "A Clash of Kings · Dynamite Part I", "ratingSource": "Grand Comics Database", "gcdId": 114719, "issueIds": [], "catalogueUrl": "https://www.comics.org/series/114719/", "cover": "saga/03100ac34d4b28e442a7.jpg"},
                        {"id": "gcd:155323", "medium": "comic", "title": "A Clash of Kings · Dynamite Part II (numbering restarts)", "ratingSource": "Grand Comics Database", "gcdId": 155323, "issueIds": [], "catalogueUrl": "https://www.comics.org/series/155323/", "cover": "saga/37092d6c20aed10dadb8.jpg"}
                    ],
                    "square": false
                }
            ]
        },
        "shelves": [
            {
                "key": "dunk-egg",
                "title": "Dunk & Egg",
                "items": [
                    {"id": "957178117", "medium": "book", "title": "A Knight of the Seven Kingdoms", "ratingSource": "Apple Books", "author": "George R. R. Martin", "year": "2015", "cover": "saga/ee273567ccb6b1e1c9e0.jpg"}
                ],
                "square": false
            },
            {
                "key": "histories",
                "title": "Histories of Westeros",
                "items": [
                    {"id": "1373366236", "medium": "book", "title": "Fire & Blood", "ratingSource": "Apple Books", "author": "George R. R. Martin", "year": "2018", "cover": "saga/5f7b4b1ea2af6285984e.jpg"},
                    {"id": "687069972", "medium": "book", "title": "The World of Ice & Fire: The Untold History of Westeros and the Game of Thrones", "ratingSource": "Apple Books", "author": "George R. R. Martin", "year": "2014", "cover": "saga/a45957e94047328ccc2a.jpg"},
                    {"id": "1607019048", "medium": "book", "title": "The Rise of the Dragon: An Illustrated History of the Targaryen Dynasty, Volume One", "ratingSource": "Apple Books", "author": "George R. R. Martin", "year": "2022", "cover": "saga/8590152a4e6e7c7d0d6f.jpg"},
                    {"id": "tt7937220", "medium": "screen", "title": "Game of Thrones: Conquest & Rebellion: An Animated History of the Seven Kingdoms", "ratingSource": "Cinemeta", "seriesId": "tt7937220", "type": "movie", "cover": "saga/dc9bebb0c5eb5bdba34b.jpg", "releaseInfo": "2017"}
                ],
                "square": false
            },
            {
                "key": "companion-recordings",
                "title": "Companion audiobooks",
                "items": [
                    {"id": "audiosilo:a-knight-of-the-seven-kingdoms:harry-lloyd-2015", "medium": "audiobook", "title": "A Knight of the Seven Kingdoms", "ratingSource": "AudioSilo", "workId": "a-knight-of-the-seven-kingdoms", "recordingId": "harry-lloyd-2015", "author": "George R. R. Martin", "year": "2015", "narrator": "Harry Lloyd", "cover": "saga/58d9e785277def8dae7c.jpg"},
                    {"id": "audiosilo:the-world-of-ice-and-fire:nicholas-guy-smith-2014", "medium": "audiobook", "title": "The World of Ice & Fire", "ratingSource": "AudioSilo", "workId": "the-world-of-ice-and-fire", "recordingId": "nicholas-guy-smith-2014", "author": "George R. R. Martin", "year": "2014", "narrator": "Nicholas Guy Smith", "cover": "saga/34231420815b358ea925.jpg"},
                    {"id": "audiosilo:the-rise-of-the-dragon:harry-lloyd-2022", "medium": "audiobook", "title": "The Rise of the Dragon: An Illustrated History", "ratingSource": "AudioSilo", "workId": "the-rise-of-the-dragon", "recordingId": "harry-lloyd-2022", "author": "George R. R. Martin", "year": "2022", "narrator": "Harry Lloyd", "cover": "saga/8361e7d846779f005567.jpg"},
                    {"id": "audiosilo:legends-vol-4:frank-muller-1999", "medium": "audiobook", "title": "Legends Vol. 4", "ratingSource": "AudioSilo", "workId": "legends-vol-4", "recordingId": "frank-muller-1999", "author": "George R. R. Martin", "year": "1999", "narrator": "Frank Muller", "cover": "saga/c92f72426d04a393311f.jpg"},
                    {"id": "audiosilo:legends-ii-volume-i:alyssa-bresnahan-2003", "medium": "audiobook", "title": "Legends II, Volume I", "ratingSource": "AudioSilo", "workId": "legends-ii-volume-i", "recordingId": "alyssa-bresnahan-2003", "author": "George R. R. Martin", "year": "2003", "narrator": "Alyssa Bresnahan", "cover": "saga/8833f3d1856bab736c9e.jpg"},
                    {"id": "audiosilo:warriors:patrick-lawlor-2010", "medium": "audiobook", "title": "Warriors", "ratingSource": "AudioSilo", "workId": "warriors", "recordingId": "patrick-lawlor-2010", "author": "George R. R. Martin", "year": "2010", "narrator": "Patrick Lawlor", "cover": "saga/1ab948133b09dbd9fd25.jpg"},
                    {"id": "audiosilo:dangerous-women:claudia-black-2013", "medium": "audiobook", "title": "Dangerous Women", "ratingSource": "AudioSilo", "workId": "dangerous-women", "recordingId": "claudia-black-2013", "author": "George R. R. Martin", "year": "2013", "narrator": "Claudia Black", "cover": "saga/fc4e47ca25c054991579.jpg"},
                    {"id": "audiosilo:rogues:george-r-r-martin-2014", "medium": "audiobook", "title": "Rogues", "ratingSource": "AudioSilo", "workId": "rogues", "recordingId": "george-r-r-martin-2014", "author": "George R. R. Martin", "year": "2014", "narrator": "George R. R. Martin", "cover": "saga/5aaaf717f8f0d8f91608.jpg"},
                    {"id": "audiosilo:the-book-of-swords:elliot-hill-2017", "medium": "audiobook", "title": "The Book of Swords", "ratingSource": "AudioSilo", "workId": "the-book-of-swords", "recordingId": "elliot-hill-2017", "author": "George R. R. Martin", "year": "2017", "narrator": "Elliot Hill", "cover": "saga/3eb10dc9636e672a3f9d.jpg"}
                ],
                "square": true
            },
            {
                "key": "collections",
                "title": "Collections & anthologies",
                "items": [
                    {"id": "558103363", "medium": "book", "title": "The A Song of Ice and Fire Series", "ratingSource": "Apple Books", "author": "George R. R. Martin", "cover": "saga/a00c007cbed0e37a467a.jpg"},
                    {"id": "420332797", "medium": "book", "title": "Legends II", "ratingSource": "Apple Books", "author": "George R. R. Martin", "cover": "saga/18cb09649881c04caa11.jpg"},
                    {"id": "680757450", "medium": "book", "title": "Dangerous Women", "ratingSource": "Apple Books", "author": "George R. R. Martin", "cover": "saga/5b24cebb59537d65f2c0.jpg"},
                    {"id": "841782969", "medium": "book", "title": "Rogues", "ratingSource": "Apple Books", "author": "George R. R. Martin", "cover": "saga/9c05b3b2d631e4ec45ab.jpg"},
                    {"id": "1195420336", "medium": "book", "title": "The Book of Swords", "ratingSource": "Apple Books", "author": "George R. R. Martin", "cover": "saga/0d20b382ae89a7c0cbd4.jpg"}
                ],
                "square": false
            },
            {
                "key": "companion-books",
                "title": "Literary companions",
                "items": [
                    {"id": "657310074", "medium": "book", "title": "The Wit & Wisdom of Tyrion Lannister", "ratingSource": "Apple Books", "author": "George R. R. Martin", "cover": "saga/2a83c742cadf842bbc7a.jpg"},
                    {"id": "488566397", "medium": "book", "title": "A Feast of Ice and Fire: The Official Game of Thrones Companion Cookbook", "ratingSource": "Apple Books", "author": "George R. R. Martin", "cover": "saga/76374cd1af2e3a4a107c.jpg"},
                    {"id": "951399044", "medium": "book", "title": "From the Sands of Dorne: A Feast of Ice & Fire Companion Cookbook", "ratingSource": "Apple Books", "author": "George R. R. Martin", "cover": "saga/25fd42a4e32f2d1e0dd0.jpg"},
                    {"id": "6458879522", "medium": "book", "title": "The Official Game of Thrones Cookbook", "ratingSource": "Apple Books", "author": "George R. R. Martin", "cover": "saga/8fd18c9c0ed5c90c168c.jpg"},
                    {"id": "935322646", "medium": "book", "title": "Inside HBO's Game of Thrones", "ratingSource": "Apple Books", "author": "George R. R. Martin", "cover": "saga/d2830ad76dd382c8a52b.jpg"},
                    {"id": "1590029948", "medium": "book", "title": "Inside HBO's Game of Thrones: Seasons 3 & 4", "ratingSource": "Apple Books", "author": "George R. R. Martin", "cover": "saga/3ced9f9a8f3725aa3f67.jpg"}
                ],
                "square": false
            },
            {
                "key": "screen-companions",
                "title": "Screen companions",
                "items": [
                    {"id": "tt10090796", "medium": "screen", "title": "Game of Thrones: The Last Watch", "ratingSource": "Cinemeta", "seriesId": "tt10090796", "type": "movie", "cover": "saga/ff11120b001e564d9a24.jpg"},
                    {"id": "tt26761151", "medium": "screen", "title": "House of the Dragon: The House That Dragons Built", "ratingSource": "Cinemeta", "seriesId": "tt26761151", "type": "series", "cover": "saga/0ab11252cadba429ba90.jpg"},
                    {"id": "tt39402244", "medium": "screen", "title": "A Knight in the Making", "ratingSource": "Cinemeta", "seriesId": "tt39402244", "type": "series", "cover": "saga/3f71d4b5993b9ef16928.jpg"},
                    {"id": "tt4437700", "medium": "screen", "title": "Game of Thrones: A Day in the Life", "ratingSource": "Cinemeta", "seriesId": "tt4437700", "type": "movie", "cover": "saga/91a551240d3fda9aab8f.jpg"},
                    {"id": "tt7136312", "medium": "screen", "title": "Game of Thrones: The Story So Far (2017)", "ratingSource": "Cinemeta", "seriesId": "tt7136312", "type": "movie", "cover": "saga/816f9d252f16dc30106d.jpg"},
                    {"id": "tt10178104", "medium": "screen", "title": "Game of Thrones: The Story So Far (2019)", "ratingSource": "Cinemeta", "seriesId": "tt10178104", "type": "movie", "cover": ""},
                    {"id": "tt2972984", "medium": "screen", "title": "Game of Thrones: You Win or You Die — Inside the HBO Series", "ratingSource": "Cinemeta", "seriesId": "tt2972984", "type": "movie", "cover": ""},
                    {"id": "tt3645842", "medium": "screen", "title": "Game of Thrones: The Politics of Power — A Look Back at Season 3", "ratingSource": "Cinemeta", "seriesId": "tt3645842", "type": "movie", "cover": ""},
                    {"id": "tt5665732", "medium": "screen", "title": "After the Thrones", "ratingSource": "Cinemeta", "seriesId": "tt5665732", "type": "series", "cover": "saga/f5b88257c2f10163e51d.jpg"},
                    {"id": "tt4215716", "medium": "screen", "title": "Thronecast", "ratingSource": "Cinemeta", "seriesId": "tt4215716", "type": "series", "cover": "saga/999b675ce7a08977f278.jpg"}
                ],
                "square": false
            },
            {
                "key": "songs",
                "title": "Themes & songs",
                "items": [
                    {"id": "Ov5ljc44Ajs", "medium": "music", "title": "Main Title", "ratingSource": "YouTube Music", "videoId": "Ov5ljc44Ajs", "artists": ["Ramin Djawadi"], "cover": "saga/75487bf7978cd25ac424.jpg"},
                    {"id": "4Ax_XbFLAuM", "medium": "music", "title": "Main Title (House of the Dragon season 3)", "ratingSource": "YouTube Music", "videoId": "4Ax_XbFLAuM", "artists": ["WaterTower Music"], "cover": "saga/74065eefcc2568a6db60.jpg"},
                    {"id": "FJ_eHXN6gRg", "medium": "music", "title": "The Prince That Was Promised", "ratingSource": "YouTube Music", "videoId": "FJ_eHXN6gRg", "artists": ["Ramin Djawadi"], "cover": "saga/a6f0ef316c268352fa7c.jpg"},
                    {"id": "2-F7K6UZEVg", "medium": "music", "title": "Jenny of Oldstones", "ratingSource": "YouTube Music", "videoId": "2-F7K6UZEVg", "artists": ["Florence + The Machine"], "cover": "saga/b2891073b30d8fae5f0b.jpg"}
                ],
                "square": true
            },
            {
                "key": "performances",
                "title": "Official performances",
                "items": [
                    {"id": "vz7t36Ks_yY", "medium": "music", "title": "Truth (Live on KCRW)", "ratingSource": "YouTube Music", "videoId": "vz7t36Ks_yY", "artists": ["KCRW"], "cover": "saga/1847fc6e3fec871dffe6.jpg"},
                    {"id": "RZ07zICTCcc", "medium": "music", "title": "Needle (Live on KCRW)", "ratingSource": "YouTube Music", "videoId": "RZ07zICTCcc", "artists": ["KCRW"], "cover": "saga/89bb5bc05f9cbf9c466c.jpg"}
                ],
                "square": true
            },
            {
                "key": "other-editions",
                "title": "Other editions",
                "items": [
                    {"id": "1155737033", "medium": "book", "title": "A Game of Thrones: Enhanced Edition", "ratingSource": "Apple Books", "author": "George R. R. Martin", "cover": "saga/76ec03b902d51c46764b.jpg"},
                    {"id": "1121003099", "medium": "book", "title": "A Game of Thrones: The Illustrated Edition", "ratingSource": "Apple Books", "author": "George R. R. Martin", "cover": "saga/e112ca9fbd084c9435f0.jpg"},
                    {"id": "1155737515", "medium": "book", "title": "A Clash of Kings: Enhanced Edition", "ratingSource": "Apple Books", "author": "George R. R. Martin", "cover": "saga/30e1d2b1d7fc1c73af33.jpg"},
                    {"id": "1453312287", "medium": "book", "title": "A Clash of Kings: The Illustrated Edition", "ratingSource": "Apple Books", "author": "George R. R. Martin", "cover": "saga/8f7f2b2893615f3577a8.jpg"},
                    {"id": "1155737622", "medium": "book", "title": "A Storm of Swords: Enhanced Edition", "ratingSource": "Apple Books", "author": "George R. R. Martin", "cover": "saga/c7dd8afdcf9b17ffb80e.jpg"},
                    {"id": "1498368639", "medium": "book", "title": "A Storm of Swords: The Illustrated Edition", "ratingSource": "Apple Books", "author": "George R. R. Martin", "cover": "saga/8e5557d6627f172722c6.jpg"},
                    {"id": "1155737938", "medium": "book", "title": "A Feast for Crows: Enhanced Edition", "ratingSource": "Apple Books", "author": "George R. R. Martin", "cover": "saga/41f77e701ad3bc3ac1b4.jpg"},
                    {"id": "6741528784", "medium": "book", "title": "A Feast for Crows: The Illustrated Edition", "ratingSource": "Apple Books", "author": "George R. R. Martin", "cover": "saga/55d3649562840b4bbda7.jpg"},
                    {"id": "1155737979", "medium": "book", "title": "A Dance with Dragons: Enhanced Edition", "ratingSource": "Apple Books", "author": "George R. R. Martin", "cover": "saga/1d91ce979988155a22e3.jpg"}
                ],
                "square": false
            },
            {
                "key": "upcoming-film",
                "title": "Upcoming films",
                "items": [
                    {"id": "tt31205904", "medium": "screen", "title": "Game of Thrones: Aegon's Conquest", "ratingSource": "Cinemeta", "seriesId": "tt31205904", "type": "movie", "cover": ""}
                ],
                "square": false
            }
        ],
        "gallery": [],
        "editions": [
            {"key": "Roy Dotrice", "name": "Roy Dotrice", "label": "", "portrait": "saga/5d3fbbf183634341909b.jpg"}
        ],
        "feature": {
            "title": "House of the Dragon · Season 3",
            "trailer": "xZUavocHU2g",
            "cover": "https://images.metahub.space/background/medium/tt11198330/img",
            "credit": "HBO"
        }
    },
    "Jurassic Park": {
        "title": "Jurassic Park",
        "fillShelfWalls": true,
        "order": ["films", "soundtracks", "television", "novels", "audiobooks", "beyond", "featured", "information"],
        "informationStyle": "filmCredits",
        "screenLabel": "Films",
        "screenGroups": [
            {
                "title": "Jurassic Park",
                "items": [
                    {"id": "tt0107290", "seriesId": "tt0107290", "type": "movie", "title": "Jurassic Park", "medium": "screen", "ratingSource": "Cinemeta", "releaseInfo": "1993", "cover": "literary/jurassic-park/film-tt0107290.jpg"},
                    {"id": "tt0119567", "seriesId": "tt0119567", "type": "movie", "title": "The Lost World: Jurassic Park", "medium": "screen", "ratingSource": "Cinemeta", "releaseInfo": "1997", "cover": "literary/jurassic-park/film-tt0119567.jpg"},
                    {"id": "tt0163025", "seriesId": "tt0163025", "type": "movie", "title": "Jurassic Park III", "medium": "screen", "ratingSource": "Cinemeta", "releaseInfo": "2001", "cover": "literary/jurassic-park/film-tt0163025.jpg"}
                ]
            },
            {
                "title": "Jurassic World",
                "items": [
                    {"id": "tt0369610", "seriesId": "tt0369610", "type": "movie", "title": "Jurassic World", "medium": "screen", "ratingSource": "Cinemeta", "releaseInfo": "2015", "cover": "literary/jurassic-park/film-tt0369610.jpg"},
                    {"id": "tt4881806", "seriesId": "tt4881806", "type": "movie", "title": "Jurassic World: Fallen Kingdom", "medium": "screen", "ratingSource": "Cinemeta", "releaseInfo": "2018", "cover": "literary/jurassic-park/film-tt4881806.jpg"},
                    {"id": "tt8041270", "seriesId": "tt8041270", "type": "movie", "title": "Jurassic World: Dominion", "medium": "screen", "ratingSource": "Cinemeta", "releaseInfo": "2022", "cover": "literary/jurassic-park/film-tt8041270.jpg"},
                    {"id": "tt31036941", "seriesId": "tt31036941", "type": "movie", "title": "Jurassic World: Rebirth", "medium": "screen", "ratingSource": "Cinemeta", "releaseInfo": "2025", "cover": "literary/jurassic-park/film-tt31036941.jpg"}
                ]
            }
        ],
        "episodeGroups": [
            {
                "title": "Camp Cretaceous",
                "items": [
                    {"id": "tt10436228:1", "seriesId": "tt10436228", "type": "series", "title": "Jurassic World: Camp Cretaceous · Season 1", "medium": "screen", "ratingSource": "Cinemeta", "releaseInfo": "2020–2022", "cover": "literary/jurassic-park/season-tt10436228-1.jpg", "requestedSeason": 1},
                    {"id": "tt10436228:2", "seriesId": "tt10436228", "type": "series", "title": "Jurassic World: Camp Cretaceous · Season 2", "medium": "screen", "ratingSource": "Cinemeta", "releaseInfo": "2020–2022", "cover": "literary/jurassic-park/season-tt10436228-2.jpg", "requestedSeason": 2},
                    {"id": "tt10436228:3", "seriesId": "tt10436228", "type": "series", "title": "Jurassic World: Camp Cretaceous · Season 3", "medium": "screen", "ratingSource": "Cinemeta", "releaseInfo": "2020–2022", "cover": "literary/jurassic-park/season-tt10436228-3.jpg", "requestedSeason": 3},
                    {"id": "tt10436228:4", "seriesId": "tt10436228", "type": "series", "title": "Jurassic World: Camp Cretaceous · Season 4", "medium": "screen", "ratingSource": "Cinemeta", "releaseInfo": "2020–2022", "cover": "literary/jurassic-park/season-tt10436228-4.jpg", "requestedSeason": 4},
                    {"id": "tt10436228:5", "seriesId": "tt10436228", "type": "series", "title": "Jurassic World: Camp Cretaceous · Season 5", "medium": "screen", "ratingSource": "Cinemeta", "releaseInfo": "2020–2022", "cover": "literary/jurassic-park/season-tt10436228-5.jpg", "requestedSeason": 5}
                ]
            },
            {
                "title": "Chaos Theory",
                "items": [
                    {"id": "tt29899148:1", "seriesId": "tt29899148", "type": "series", "title": "Jurassic World: Chaos Theory · Season 1", "medium": "screen", "ratingSource": "Cinemeta", "releaseInfo": "2024–2025", "cover": "literary/jurassic-park/season-tt29899148-1.jpg", "requestedSeason": 1},
                    {"id": "tt29899148:2", "seriesId": "tt29899148", "type": "series", "title": "Jurassic World: Chaos Theory · Season 2", "medium": "screen", "ratingSource": "Cinemeta", "releaseInfo": "2024–2025", "cover": "literary/jurassic-park/season-tt29899148-2.jpg", "requestedSeason": 2},
                    {"id": "tt29899148:3", "seriesId": "tt29899148", "type": "series", "title": "Jurassic World: Chaos Theory · Season 3", "medium": "screen", "ratingSource": "Cinemeta", "releaseInfo": "2024–2025", "cover": "literary/jurassic-park/season-tt29899148-3.jpg", "requestedSeason": 3},
                    {"id": "tt29899148:4", "seriesId": "tt29899148", "type": "series", "title": "Jurassic World: Chaos Theory · Season 4", "medium": "screen", "ratingSource": "Cinemeta", "releaseInfo": "2024–2025", "cover": "literary/jurassic-park/season-tt29899148-4.jpg", "requestedSeason": 4}
                ]
            }
        ],
        "bookGroups": [
            {
                "title": "Michael Crichton",
                "items": [
                    {"id": "522236288", "title": "Jurassic Park", "medium": "book", "ratingSource": "Apple Books", "cover": "literary/jurassic-park/book-522236288.jpg", "author": "Michael Crichton"},
                    {"id": "419956429", "title": "The Lost World", "medium": "book", "ratingSource": "Apple Books", "cover": "literary/jurassic-park/book-419956429.jpg", "author": "Michael Crichton"}
                ]
            }
        ],
        "albums": [
            {"id": "MPREb_TTd1AymO2ca", "browseId": "MPREb_TTd1AymO2ca", "title": "Jurassic Park", "medium": "music", "ratingSource": "YouTube Music", "artists": ["John Williams"], "cover": "literary/jurassic-park/album-MPREb_TTd1AymO2ca.jpg"},
            {"id": "MPREb_ud5vWwGU9cd", "browseId": "MPREb_ud5vWwGU9cd", "title": "The Lost World: Jurassic Park (Original Motion Picture Score)", "medium": "music", "ratingSource": "YouTube Music", "artists": ["John Williams"], "cover": "literary/jurassic-park/album-MPREb_ud5vWwGU9cd.jpg"},
            {"id": "MPREb_TqKtkWMGyt4", "browseId": "MPREb_TqKtkWMGyt4", "title": "Jurassic Park III", "medium": "music", "ratingSource": "YouTube Music", "artists": ["Various Artists"], "cover": "literary/jurassic-park/album-MPREb_TqKtkWMGyt4.jpg"},
            {"id": "MPREb_NmjXQas1f5s", "browseId": "MPREb_NmjXQas1f5s", "title": "Jurassic World (Original Motion Picture Soundtrack)", "medium": "music", "ratingSource": "YouTube Music", "artists": ["Michael Giacchino"], "cover": "literary/jurassic-park/album-MPREb_NmjXQas1f5s.jpg"},
            {"id": "MPREb_MEcOqJZHaVz", "browseId": "MPREb_MEcOqJZHaVz", "title": "Jurassic World: Fallen Kingdom (Original Motion Picture Soundtrack) (Deluxe Edition)", "medium": "music", "ratingSource": "YouTube Music", "artists": ["Michael Giacchino"], "cover": "literary/jurassic-park/album-MPREb_MEcOqJZHaVz.jpg"},
            {"id": "MPREb_rEdeKsprA59", "browseId": "MPREb_rEdeKsprA59", "title": "Jurassic World Dominion (Original Motion Picture Soundtrack)", "medium": "music", "ratingSource": "YouTube Music", "artists": ["Michael Giacchino"], "cover": "literary/jurassic-park/album-MPREb_rEdeKsprA59.jpg"},
            {"id": "MPREb_OujBS09MAIl", "browseId": "MPREb_OujBS09MAIl", "title": "Jurassic World Rebirth (Original Motion Picture Soundtrack)", "medium": "music", "ratingSource": "YouTube Music", "artists": ["Alexandre Desplat"], "cover": "literary/jurassic-park/album-MPREb_OujBS09MAIl.jpg"}
        ],
        "recordings": [
            {"id": "audiosilo:jurassic-park:scott-brick-2015", "medium": "audiobook", "workId": "jurassic-park", "recordingId": "scott-brick-2015", "title": "Jurassic Park", "ratingSource": "AudioSilo", "author": "Michael Crichton", "year": "2015", "narrator": "Scott Brick", "editionKeys": ["Scott Brick"], "synopsis": "Brilliance Audio", "runtime": 910, "cover": "literary/jurassic-park/audio-jurassic-park-scott-brick-2015.jpg"},
            {"id": "audiosilo:the-lost-world-michael-crichton:scott-brick-2007", "medium": "audiobook", "workId": "the-lost-world-michael-crichton", "recordingId": "scott-brick-2007", "title": "The Lost World", "ratingSource": "AudioSilo", "author": "Michael Crichton", "year": "2007", "narrator": "Scott Brick", "editionKeys": ["Scott Brick"], "synopsis": "Random House Audio", "runtime": 918, "cover": "literary/jurassic-park/audio-the-lost-world-michael-crichton-scott-brick-2007.jpg"},
            {"id": "audiosilo:the-lost-world-michael-crichton:anthony-heald-2001", "medium": "audiobook", "workId": "the-lost-world-michael-crichton", "recordingId": "anthony-heald-2001", "title": "The Lost World", "ratingSource": "AudioSilo", "author": "Michael Crichton", "year": "2001", "narrator": "Anthony Heald", "editionKeys": ["Anthony Heald"], "synopsis": "Random House Audio", "runtime": 231, "cover": "literary/jurassic-park/audio-the-lost-world-michael-crichton-anthony-heald-2001.jpg"}
        ],
        "editions": [
            {
                "key": "Scott Brick",
                "name": "Scott Brick",
                "label": "Unabridged"
            },
            {
                "key": "Anthony Heald",
                "name": "Anthony Heald",
                "label": "Abridged"
            }
        ],
        "shelves": [
            {
                "key": "jp-0",
                "title": "LEGO Jurassic World",
                "items": [
                    {"id": "tt10872880", "seriesId": "tt10872880", "type": "series", "title": "Lego Jurassic World: Legend of Isla Nublar", "medium": "screen", "ratingSource": "Cinemeta", "releaseInfo": "2018–2020", "cover": "literary/jurassic-park/film-tt10872880.jpg"}
                ]
            },
            {
                "key": "jp-1",
                "title": "Documentaries",
                "items": [
                    {"id": "tt0256908", "seriesId": "tt0256908", "type": "movie", "title": "The Making of 'Jurassic Park'", "medium": "screen", "ratingSource": "Cinemeta", "releaseInfo": "1995", "cover": "literary/jurassic-park/film-tt0256908.jpg"},
                    {"id": "tt0254542", "seriesId": "tt0254542", "type": "movie", "title": "The Making of 'The Lost World'", "medium": "screen", "ratingSource": "Cinemeta", "releaseInfo": "1997", "cover": "literary/jurassic-park/film-tt0254542.jpg"},
                    {"id": "tt0362841", "seriesId": "tt0362841", "type": "movie", "title": "The Making Of  Jurassic Park III", "medium": "screen", "ratingSource": "Cinemeta", "releaseInfo": "2001", "cover": "literary/jurassic-park/film-tt0362841.jpg"},
                    {"id": "tt20857638", "seriesId": "tt20857638", "type": "movie", "title": "Jurassic Greatest Moments: Jurassic Park to Jurassic World", "medium": "screen", "ratingSource": "Cinemeta", "releaseInfo": "2022", "cover": "literary/jurassic-park/film-tt20857638.jpg"},
                    {"id": "tt37520402", "seriesId": "tt37520402", "type": "movie", "title": "Jurassic World Rebirth: The Making of a New Era", "medium": "screen", "ratingSource": "Cinemeta", "releaseInfo": "2025", "cover": "literary/jurassic-park/film-tt37520402.jpg"},
                    {"id": "tt16368084", "seriesId": "tt16368084", "type": "movie", "title": "The Making of Jurassic World VelociCoaster", "medium": "screen", "ratingSource": "Cinemeta", "releaseInfo": "2021", "cover": "literary/jurassic-park/film-tt16368084.jpg"}
                ]
            },
            {
                "key": "jp-2",
                "title": "Film Novelizations",
                "items": [
                    {"id": "1294049256", "title": "Jurassic Park: The Deluxe Novelization (Jurassic Park)", "medium": "book", "ratingSource": "Apple Books", "cover": "literary/jurassic-park/book-1294049256.jpg", "author": ""},
                    {"id": "965654125", "title": "Jurassic World Special Edition Junior Novelization ", "medium": "book", "ratingSource": "Apple Books", "cover": "literary/jurassic-park/book-965654125.jpg", "author": ""},
                    {"id": "1323714029", "title": "Jurassic World: Fallen Kingdom: The Junior Novelization (Jurassic World: Fallen  Kingdom)", "medium": "book", "ratingSource": "Apple Books", "cover": "literary/jurassic-park/book-1323714029.jpg", "author": ""},
                    {"id": "1591535029", "title": "Jurassic World Dominion: The Junior Novelization  (Jurassic World Dominion)", "medium": "book", "ratingSource": "Apple Books", "cover": "literary/jurassic-park/book-1591535029.jpg", "author": ""}
                ]
            },
            {
                "key": "jp-3",
                "title": "Camp Cretaceous Novels",
                "items": [
                    {"id": "1499290610", "title": "Camp Cretaceous, Volume One: The Deluxe Junior Novelization (Jurassic World:  Camp Cretaceous)", "medium": "book", "ratingSource": "Apple Books", "cover": "literary/jurassic-park/book-1499290610.jpg", "author": ""},
                    {"id": "1536070020", "title": "Camp Cretaceous, Volume Two: The Deluxe Junior Novelization (Jurassic World:  Camp Cretaceous)", "medium": "book", "ratingSource": "Apple Books", "cover": "literary/jurassic-park/book-1536070020.jpg", "author": ""},
                    {"id": "1536236947", "title": "Camp Cretaceous, Volume Three: The Deluxe Junior Novelization (Jurassic World:  Camp Cretaceous)", "medium": "book", "ratingSource": "Apple Books", "cover": "literary/jurassic-park/book-1536236947.jpg", "author": ""},
                    {"id": "1585275555", "title": "Camp Cretaceous, Volume Four: The Deluxe Junior Novelization (Jurassic World:  Camp Cretaceous)", "medium": "book", "ratingSource": "Apple Books", "cover": "literary/jurassic-park/book-1585275555.jpg", "author": ""}
                ]
            },
            {
                "key": "jp-4",
                "title": "Chaos Theory Novels",
                "items": [
                    {"id": "6474380980", "title": "Chaos Theory, Volume One: The Junior Novelization (Jurassic World)", "medium": "book", "ratingSource": "Apple Books", "cover": "literary/jurassic-park/book-6474380980.jpg", "author": ""},
                    {"id": "6621189965", "title": "Chaos Theory, Volume Two: The Junior Novelization (Jurassic World)", "medium": "book", "ratingSource": "Apple Books", "cover": "literary/jurassic-park/book-6621189965.jpg", "author": ""},
                    {"id": "6740839598", "title": "Chaos Theory, Volume Three: The Junior Novelization (Jurassic World)", "medium": "book", "ratingSource": "Apple Books", "cover": "literary/jurassic-park/book-6740839598.jpg", "author": ""},
                    {"id": "6749725499", "title": "Chaos Theory, Volume Four: The Junior Novelization (Jurassic World)", "medium": "book", "ratingSource": "Apple Books", "cover": "literary/jurassic-park/book-6749725499.jpg", "author": ""}
                ]
            },
            {
                "key": "jp-5",
                "title": "Companion Books",
                "items": [
                    {"id": "1323714268", "title": "The Evolution of Claire (Jurassic World)", "medium": "book", "ratingSource": "Apple Books", "cover": "literary/jurassic-park/book-1323714268.jpg", "author": ""},
                    {"id": "1591535408", "title": "Maisie Lockwood Adventures #1: Off the Grid (Jurassic World)", "medium": "book", "ratingSource": "Apple Books", "cover": "literary/jurassic-park/book-1591535408.jpg", "author": ""},
                    {"id": "1610664048", "title": "Maisie Lockwood Adventures #2: The Yosemite Six (Jurassic World)", "medium": "book", "ratingSource": "Apple Books", "cover": "literary/jurassic-park/book-1610664048.jpg", "author": ""},
                    {"id": "6466819592", "title": "Jurassic Park: The Official Script Book", "medium": "book", "ratingSource": "Apple Books", "cover": "literary/jurassic-park/book-6466819592.jpg", "author": ""},
                    {"id": "965654048", "title": "Jurassic World Dinosaur Field Guide (Jurassic World)", "medium": "book", "ratingSource": "Apple Books", "cover": "literary/jurassic-park/book-965654048.jpg", "author": ""}
                ]
            },
            {
                "key": "jp-series-scores",
                "title": "Chaos Theory Scores",
                "items": [
                    {"id": "MPREb_sIQVFRqguI4", "browseId": "MPREb_sIQVFRqguI4", "title": "Jurassic World: Chaos Theory (Original Soundtrack)", "medium": "music", "ratingSource": "YouTube Music", "artists": ["Leo Birenberg"], "cover": "literary/jurassic-park/album-MPREb_sIQVFRqguI4.jpg"},
                    {"id": "MPREb_N1JtYgwMbBm", "browseId": "MPREb_N1JtYgwMbBm", "title": "Jurassic World: Chaos Theory (Music from the Original Series)", "medium": "music", "ratingSource": "YouTube Music", "artists": ["Leo Birenberg"], "cover": "literary/jurassic-park/album-MPREb_N1JtYgwMbBm.jpg"}
                ],
                "square": true
            },
            {
                "key": "jp-maisie-audio",
                "title": "Maisie Lockwood Audiobooks",
                "items": [
                    {"id": "audiosilo:maisie-lockwood-adventures-1-off-the-grid-jurassic-world:rachel-l-jacobs-2022", "medium": "audiobook", "workId": "maisie-lockwood-adventures-1-off-the-grid-jurassic-world", "recordingId": "rachel-l-jacobs-2022", "title": "Maisie Lockwood Adventures #1: Off the Grid (Jurassic World)", "ratingSource": "AudioSilo", "author": "Tess Sharpe", "year": "2022", "narrator": "Rachel L. Jacobs", "editionKeys": ["Rachel L. Jacobs"], "synopsis": "Listening Library", "runtime": 242, "cover": "literary/jurassic-park/audio-maisie-lockwood-adventures-1-off-the-grid-jurassic-world-rachel-l-jacobs-2022.jpg"},
                    {"id": "audiosilo:maisie-lockwood-adventures-2-the-yosemite-six-jurassic-world:rachel-l-jacobs-2022", "medium": "audiobook", "workId": "maisie-lockwood-adventures-2-the-yosemite-six-jurassic-world", "recordingId": "rachel-l-jacobs-2022", "title": "Maisie Lockwood Adventures #2: The Yosemite Six (Jurassic World)", "ratingSource": "AudioSilo", "author": "Tess Sharpe", "year": "2022", "narrator": "Rachel L. Jacobs", "editionKeys": ["Rachel L. Jacobs"], "synopsis": "Listening Library", "runtime": 238, "cover": "literary/jurassic-park/audio-maisie-lockwood-adventures-2-the-yosemite-six-jurassic-world-rachel-l-jacobs-2022.jpg"}
                ],
                "square": true
            }
        ],
        "gallery": [],
        "feature": {
            "title": "Jurassic World Rebirth",
            "credit": "Universal Pictures",
            "trailer": "smavD1fopZ8",
            "cover": "literary/jurassic-park/featured-smavD1fopZ8.jpg"
        }
    },
    "James Bond": {
        "title": "James Bond",
        "fillShelfWalls": true,
        "informationStyle": "filmCredits",
        "order": ["films", "soundtracks", "novels", "information"],
        "screenLabel": "Films",
        "bookGroups": [
            {
                "title": "The Fleming originals",
                "items": [
                    {"id": "6442942098", "title": "Casino Royale", "medium": "book", "ratingSource": "Apple Books", "cover": "literary/james-bond/book-6442942098.jpg", "author": "Ian Fleming"},
                    {"id": "6442942812", "title": "Live and Let Die", "medium": "book", "ratingSource": "Apple Books", "cover": "literary/james-bond/book-6442942812.jpg", "author": "Ian Fleming"},
                    {"id": "6442942814", "title": "Moonraker", "medium": "book", "ratingSource": "Apple Books", "cover": "literary/james-bond/book-6442942814.jpg", "author": "Ian Fleming"},
                    {"id": "6442942630", "title": "Diamonds Are Forever", "medium": "book", "ratingSource": "Apple Books", "cover": "literary/james-bond/book-6442942630.jpg", "author": "Ian Fleming"},
                    {"id": "6443385114", "title": "From Russia with Love", "medium": "book", "ratingSource": "Apple Books", "cover": "literary/james-bond/book-6443385114.jpg", "author": "Ian Fleming"},
                    {"id": "6443794349", "title": "Dr. No", "medium": "book", "ratingSource": "Apple Books", "cover": "literary/james-bond/book-6443794349.jpg", "author": "Ian Fleming"},
                    {"id": "6445432960", "title": "Goldfinger", "medium": "book", "ratingSource": "Apple Books", "cover": "literary/james-bond/book-6445432960.jpg", "author": "Ian Fleming"},
                    {"id": "6445634664", "title": "For Your Eyes Only", "medium": "book", "ratingSource": "Apple Books", "cover": "literary/james-bond/book-6445634664.jpg", "author": "Ian Fleming"},
                    {"id": "6445634519", "title": "Thunderball", "medium": "book", "ratingSource": "Apple Books", "cover": "literary/james-bond/book-6445634519.jpg", "author": "Ian Fleming"},
                    {"id": "6445634808", "title": "The Spy Who Loved Me", "medium": "book", "ratingSource": "Apple Books", "cover": "literary/james-bond/book-6445634808.jpg", "author": "Ian Fleming"},
                    {"id": "6445634776", "title": "On Her Majesty's Secret Service", "medium": "book", "ratingSource": "Apple Books", "cover": "literary/james-bond/book-6445634776.jpg", "author": "Ian Fleming"},
                    {"id": "6445634522", "title": "You Only Live Twice", "medium": "book", "ratingSource": "Apple Books", "cover": "literary/james-bond/book-6445634522.jpg", "author": "Ian Fleming"},
                    {"id": "6445634642", "title": "The Man with the Golden Gun", "medium": "book", "ratingSource": "Apple Books", "cover": "literary/james-bond/book-6445634642.jpg", "author": "Ian Fleming"},
                    {"id": "6445634809", "title": "Octopussy and The Living Daylights", "medium": "book", "ratingSource": "Apple Books", "cover": "literary/james-bond/book-6445634809.jpg", "author": "Ian Fleming"}
                ]
            }
        ],
        "screenGroups": [
            {
                "title": "Sean Connery",
                "items": [
                    {"id": "tt0055928", "seriesId": "tt0055928", "medium": "screen", "type": "movie", "title": "Dr. No", "ratingSource": "Cinemeta", "cover": "literary/james-bond/film-tt0055928.jpg", "releaseInfo": "1962"},
                    {"id": "tt0057076", "seriesId": "tt0057076", "medium": "screen", "type": "movie", "title": "From Russia with Love", "ratingSource": "Cinemeta", "cover": "literary/james-bond/film-tt0057076.jpg", "releaseInfo": "1964"},
                    {"id": "tt0058150", "seriesId": "tt0058150", "medium": "screen", "type": "movie", "title": "Goldfinger", "ratingSource": "Cinemeta", "cover": "literary/james-bond/film-tt0058150.jpg", "releaseInfo": "1965"},
                    {"id": "tt0059800", "seriesId": "tt0059800", "medium": "screen", "type": "movie", "title": "Thunderball", "ratingSource": "Cinemeta", "cover": "literary/james-bond/film-tt0059800.jpg", "releaseInfo": "1965"},
                    {"id": "tt0062512", "seriesId": "tt0062512", "medium": "screen", "type": "movie", "title": "You Only Live Twice", "ratingSource": "Cinemeta", "cover": "literary/james-bond/film-tt0062512.jpg", "releaseInfo": "1967"},
                    {"id": "tt0066995", "seriesId": "tt0066995", "medium": "screen", "type": "movie", "title": "Diamonds Are Forever", "ratingSource": "Cinemeta", "cover": "literary/james-bond/film-tt0066995.jpg", "releaseInfo": "1971"},
                    {"id": "tt0086006", "seriesId": "tt0086006", "medium": "screen", "type": "movie", "title": "Never Say Never Again", "ratingSource": "Cinemeta", "cover": "literary/james-bond/film-tt0086006.jpg", "releaseInfo": "1983", "mark": "Unofficial"}
                ]
            },
            {
                "title": "George Lazenby",
                "items": [
                    {"id": "tt0064757", "seriesId": "tt0064757", "medium": "screen", "type": "movie", "title": "On Her Majesty's Secret Service", "ratingSource": "Cinemeta", "cover": "literary/james-bond/film-tt0064757.jpg", "releaseInfo": "1969"}
                ]
            },
            {
                "title": "Roger Moore",
                "items": [
                    {"id": "tt0070328", "seriesId": "tt0070328", "medium": "screen", "type": "movie", "title": "Live and Let Die", "ratingSource": "Cinemeta", "cover": "literary/james-bond/film-tt0070328.jpg", "releaseInfo": "1973"},
                    {"id": "tt0071807", "seriesId": "tt0071807", "medium": "screen", "type": "movie", "title": "The Man with the Golden Gun", "ratingSource": "Cinemeta", "cover": "literary/james-bond/film-tt0071807.jpg", "releaseInfo": "1974"},
                    {"id": "tt0076752", "seriesId": "tt0076752", "medium": "screen", "type": "movie", "title": "The Spy Who Loved Me", "ratingSource": "Cinemeta", "cover": "literary/james-bond/film-tt0076752.jpg", "releaseInfo": "1977"},
                    {"id": "tt0079574", "seriesId": "tt0079574", "medium": "screen", "type": "movie", "title": "Moonraker", "ratingSource": "Cinemeta", "cover": "literary/james-bond/film-tt0079574.jpg", "releaseInfo": "1979"},
                    {"id": "tt0082398", "seriesId": "tt0082398", "medium": "screen", "type": "movie", "title": "For Your Eyes Only", "ratingSource": "Cinemeta", "cover": "literary/james-bond/film-tt0082398.jpg", "releaseInfo": "1981"},
                    {"id": "tt0086034", "seriesId": "tt0086034", "medium": "screen", "type": "movie", "title": "Octopussy", "ratingSource": "Cinemeta", "cover": "literary/james-bond/film-tt0086034.jpg", "releaseInfo": "1983"},
                    {"id": "tt0090264", "seriesId": "tt0090264", "medium": "screen", "type": "movie", "title": "A View to a Kill", "ratingSource": "Cinemeta", "cover": "literary/james-bond/film-tt0090264.jpg", "releaseInfo": "1985"}
                ]
            },
            {
                "title": "Timothy Dalton",
                "items": [
                    {"id": "tt0093428", "seriesId": "tt0093428", "medium": "screen", "type": "movie", "title": "The Living Daylights", "ratingSource": "Cinemeta", "cover": "literary/james-bond/film-tt0093428.jpg", "releaseInfo": "1987"},
                    {"id": "tt0097742", "seriesId": "tt0097742", "medium": "screen", "type": "movie", "title": "Licence to Kill", "ratingSource": "Cinemeta", "cover": "literary/james-bond/film-tt0097742.jpg", "releaseInfo": "1989"}
                ]
            },
            {
                "title": "Pierce Brosnan",
                "items": [
                    {"id": "tt0113189", "seriesId": "tt0113189", "medium": "screen", "type": "movie", "title": "GoldenEye", "ratingSource": "Cinemeta", "cover": "literary/james-bond/film-tt0113189.jpg", "releaseInfo": "1995"},
                    {"id": "tt0120347", "seriesId": "tt0120347", "medium": "screen", "type": "movie", "title": "Tomorrow Never Dies", "ratingSource": "Cinemeta", "cover": "literary/james-bond/film-tt0120347.jpg", "releaseInfo": "1997"},
                    {"id": "tt0143145", "seriesId": "tt0143145", "medium": "screen", "type": "movie", "title": "The World Is Not Enough", "ratingSource": "Cinemeta", "cover": "literary/james-bond/film-tt0143145.jpg", "releaseInfo": "1999"},
                    {"id": "tt0246460", "seriesId": "tt0246460", "medium": "screen", "type": "movie", "title": "Die Another Day", "ratingSource": "Cinemeta", "cover": "literary/james-bond/film-tt0246460.jpg", "releaseInfo": "2002"}
                ]
            },
            {
                "title": "Daniel Craig",
                "items": [
                    {"id": "tt0381061", "seriesId": "tt0381061", "medium": "screen", "type": "movie", "title": "Casino Royale", "ratingSource": "Cinemeta", "cover": "literary/james-bond/film-tt0381061.jpg", "releaseInfo": "2006"},
                    {"id": "tt0830515", "seriesId": "tt0830515", "medium": "screen", "type": "movie", "title": "Quantum of Solace", "ratingSource": "Cinemeta", "cover": "literary/james-bond/film-tt0830515.jpg", "releaseInfo": "2008"},
                    {"id": "tt1074638", "seriesId": "tt1074638", "medium": "screen", "type": "movie", "title": "Skyfall", "ratingSource": "Cinemeta", "cover": "literary/james-bond/film-tt1074638.jpg", "releaseInfo": "2012"},
                    {"id": "tt2379713", "seriesId": "tt2379713", "medium": "screen", "type": "movie", "title": "Spectre", "ratingSource": "Cinemeta", "cover": "literary/james-bond/film-tt2379713.jpg", "releaseInfo": "2015"},
                    {"id": "tt2382320", "seriesId": "tt2382320", "medium": "screen", "type": "movie", "title": "No Time to Die", "ratingSource": "Cinemeta", "cover": "literary/james-bond/film-tt2382320.jpg", "releaseInfo": "2021"}
                ]
            }
        ],
        "recordings": [],
        "editions": [],
        "shelves": [],
        "gallery": [],
        "albumGroups": [
            {
                "title": "Sean Connery",
                "items": [
                    {"id": "MPREb_XU7Uk7lIwKz", "medium": "music", "browseId": "MPREb_XU7Uk7lIwKz", "filmId": "tt0055928", "title": "Dr. No", "ratingSource": "YouTube Music", "artists": ["Monty Norman"], "cover": "literary/james-bond/score-MPREb_XU7Uk7lIwKz.jpg"},
                    {"id": "MPREb_HtdhgQkpAq5", "medium": "music", "browseId": "MPREb_HtdhgQkpAq5", "filmId": "tt0057076", "title": "From Russia With Love (Original Motion Picture Soundtrack)", "ratingSource": "YouTube Music", "artists": ["John Barry"], "cover": "literary/james-bond/score-MPREb_HtdhgQkpAq5.jpg"},
                    {"id": "MPREb_DPh6lyGvTLw", "medium": "music", "browseId": "MPREb_DPh6lyGvTLw", "filmId": "tt0058150", "title": "Goldfinger (Original Motion Picture Soundtrack)", "ratingSource": "YouTube Music", "artists": ["John Barry"], "cover": "literary/james-bond/score-MPREb_DPh6lyGvTLw.jpg"},
                    {"id": "MPREb_pNVFxkUwetT", "medium": "music", "browseId": "MPREb_pNVFxkUwetT", "filmId": "tt0062512", "title": "You Only Live Twice (Original Motion Picture Soundtrack)", "ratingSource": "YouTube Music", "artists": ["John Barry"], "cover": "literary/james-bond/score-MPREb_pNVFxkUwetT.jpg"},
                    {"id": "MPREb_v3MogXcMRqI", "medium": "music", "browseId": "MPREb_v3MogXcMRqI", "filmId": "tt0066995", "title": "Diamonds Are Forever (Original Motion Picture Soundtrack)", "ratingSource": "YouTube Music", "artists": ["John Barry"], "cover": "literary/james-bond/score-MPREb_v3MogXcMRqI.jpg"}
                ]
            },
            {
                "title": "George Lazenby",
                "items": [
                    {"id": "MPREb_WIC1iOBTmen", "medium": "music", "browseId": "MPREb_WIC1iOBTmen", "filmId": "tt0064757", "title": "On Her Majesty's Secret Service (Original Motion Picture Soundtrack)", "ratingSource": "YouTube Music", "artists": ["John Barry"], "cover": "literary/james-bond/score-MPREb_WIC1iOBTmen.jpg"}
                ]
            },
            {
                "title": "Roger Moore",
                "items": [
                    {"id": "MPREb_14rs6l20MJc", "medium": "music", "browseId": "MPREb_14rs6l20MJc", "filmId": "tt0070328", "title": "Live And Let Die (Original Motion Picture Soundtrack)", "ratingSource": "YouTube Music", "artists": ["George Martin"], "cover": "literary/james-bond/score-MPREb_14rs6l20MJc.jpg"},
                    {"id": "MPREb_VZvWuRXJErQ", "medium": "music", "browseId": "MPREb_VZvWuRXJErQ", "filmId": "tt0076752", "title": "The Spy Who Loved Me (Original Motion Picture Soundtrack)", "ratingSource": "YouTube Music", "artists": ["Marvin Hamlisch"], "cover": "literary/james-bond/score-MPREb_VZvWuRXJErQ.jpg"},
                    {"id": "MPREb_r26amdzuwOl", "medium": "music", "browseId": "MPREb_r26amdzuwOl", "filmId": "tt0079574", "title": "Moonraker (Music From The Motion Picture)", "ratingSource": "YouTube Music", "artists": ["John Barry"], "cover": "literary/james-bond/score-MPREb_r26amdzuwOl.jpg"},
                    {"id": "MPREb_xUnHGZotrQd", "medium": "music", "browseId": "MPREb_xUnHGZotrQd", "filmId": "tt0086034", "title": "Octopussy (Original Motion Picture Soundtrack)", "ratingSource": "YouTube Music", "artists": ["John Barry"], "cover": "literary/james-bond/score-MPREb_xUnHGZotrQd.jpg"}
                ]
            },
            {
                "title": "Timothy Dalton",
                "items": [
                    {"id": "MPREb_xdWVTVXxt9w", "medium": "music", "browseId": "MPREb_xdWVTVXxt9w", "filmId": "tt0093428", "title": "The Living Daylights (Original Soundtrack)", "ratingSource": "YouTube Music", "artists": ["John Barry"], "cover": "literary/james-bond/score-MPREb_xdWVTVXxt9w.jpg"},
                    {"id": "MPREb_6YsYTzw9qXL", "medium": "music", "browseId": "MPREb_6YsYTzw9qXL", "filmId": "tt0097742", "title": "Licence To Kill (Original Motion Picture Soundtrack)", "ratingSource": "YouTube Music", "artists": ["Various Artists"], "cover": "literary/james-bond/score-MPREb_6YsYTzw9qXL.jpg"}
                ]
            },
            {
                "title": "Pierce Brosnan",
                "items": [
                    {"id": "MPREb_Lz6S3UM5lEk", "medium": "music", "browseId": "MPREb_Lz6S3UM5lEk", "filmId": "tt0113189", "title": "Goldeneye", "ratingSource": "YouTube Music", "artists": ["Eric Serra"], "cover": "literary/james-bond/score-MPREb_Lz6S3UM5lEk.jpg"},
                    {"id": "MPREb_VSNOAYdMHcA", "medium": "music", "browseId": "MPREb_VSNOAYdMHcA", "filmId": "tt0120347", "title": "Tomorrow Never Dies", "ratingSource": "YouTube Music", "artists": ["Various Artists"], "cover": "literary/james-bond/score-MPREb_VSNOAYdMHcA.jpg"},
                    {"id": "MPREb_w5ec7ejZvaI", "medium": "music", "browseId": "MPREb_w5ec7ejZvaI", "filmId": "tt0143145", "title": "The World Is Not Enough (Original Soundtrack)", "ratingSource": "YouTube Music", "artists": ["David Arnold"], "cover": "literary/james-bond/score-MPREb_w5ec7ejZvaI.jpg"},
                    {"id": "MPREb_sYZEsrwkZfI", "medium": "music", "browseId": "MPREb_sYZEsrwkZfI", "filmId": "tt0246460", "title": "Music From The MGM Motion Picture Die Another Day", "ratingSource": "YouTube Music", "artists": ["Various Artists"], "cover": "literary/james-bond/score-MPREb_sYZEsrwkZfI.jpg"}
                ]
            },
            {
                "title": "Daniel Craig",
                "items": [
                    {"id": "MPREb_zcY34in5N8F", "medium": "music", "browseId": "MPREb_zcY34in5N8F", "filmId": "tt0381061", "title": "Casino Royale", "ratingSource": "YouTube Music", "artists": ["Original Motion Picture Soundtrack"], "cover": "literary/james-bond/score-MPREb_zcY34in5N8F.jpg"},
                    {"id": "MPREb_cyQST9kNGSk", "medium": "music", "browseId": "MPREb_cyQST9kNGSk", "filmId": "tt0830515", "title": "Quantum of Solace: Original Motion Picture Soundtrack", "ratingSource": "YouTube Music", "artists": ["Original Soundtrack"], "cover": "literary/james-bond/score-MPREb_cyQST9kNGSk.jpg"},
                    {"id": "MPREb_Md08cG2BLD5", "medium": "music", "browseId": "MPREb_Md08cG2BLD5", "filmId": "tt1074638", "title": "Skyfall", "ratingSource": "YouTube Music", "artists": ["Thomas Newman"], "cover": "literary/james-bond/score-MPREb_Md08cG2BLD5.jpg"},
                    {"id": "MPREb_f36aVLCPp9y", "medium": "music", "browseId": "MPREb_f36aVLCPp9y", "filmId": "tt2379713", "title": "Spectre (Original Motion Picture Soundtrack)", "ratingSource": "YouTube Music", "artists": ["Thomas Newman"], "cover": "literary/james-bond/score-MPREb_f36aVLCPp9y.jpg"},
                    {"id": "MPREb_Z6LSVRltyKE", "medium": "music", "browseId": "MPREb_Z6LSVRltyKE", "filmId": "tt2382320", "title": "No Time To Die (Original Motion Picture Soundtrack)", "ratingSource": "YouTube Music", "artists": ["Hans Zimmer"], "cover": "literary/james-bond/score-MPREb_Z6LSVRltyKE.jpg"}
                ]
            }
        ]
    },
    "Studio Ghibli": {
        "title": "Studio Ghibli",
        "fillShelfWalls": true,
        "informationStyle": "filmCredits",
        "order": ["films", "soundtracks", "beyond", "featured", "information"],
        "screenLabel": "Films",
        "bookGroups": [],
        "screenGroups": [
            {
                "title": "Hayao Miyazaki",
                "items": [
                    {"id": "tt0087544", "seriesId": "tt0087544", "medium": "screen", "type": "movie", "title": "Nausicaä of the Valley of the Wind", "ratingSource": "Cinemeta", "cover": "literary/studio-ghibli/film-tt0087544.jpg", "releaseInfo": "1987"},
                    {"id": "tt0092067", "seriesId": "tt0092067", "medium": "screen", "type": "movie", "title": "Castle in the Sky", "ratingSource": "Cinemeta", "cover": "literary/studio-ghibli/film-tt0092067.jpg", "releaseInfo": "1991"},
                    {"id": "tt0096283", "seriesId": "tt0096283", "medium": "screen", "type": "movie", "title": "My Neighbor Totoro", "ratingSource": "Cinemeta", "cover": "literary/studio-ghibli/film-tt0096283.jpg", "releaseInfo": "1990"},
                    {"id": "tt0097814", "seriesId": "tt0097814", "medium": "screen", "type": "movie", "title": "Kiki's Delivery Service", "ratingSource": "Cinemeta", "cover": "literary/studio-ghibli/film-tt0097814.jpg", "releaseInfo": "1990"},
                    {"id": "tt0104652", "seriesId": "tt0104652", "medium": "screen", "type": "movie", "title": "Porco Rosso", "ratingSource": "Cinemeta", "cover": "literary/studio-ghibli/film-tt0104652.jpg", "releaseInfo": "1994"},
                    {"id": "tt0119698", "seriesId": "tt0119698", "medium": "screen", "type": "movie", "title": "Princess Mononoke", "ratingSource": "Cinemeta", "cover": "literary/studio-ghibli/film-tt0119698.jpg", "releaseInfo": "1997"},
                    {"id": "tt0245429", "seriesId": "tt0245429", "medium": "screen", "type": "movie", "title": "Spirited Away", "ratingSource": "Cinemeta", "cover": "literary/studio-ghibli/film-tt0245429.jpg", "releaseInfo": "2003"},
                    {"id": "tt0347149", "seriesId": "tt0347149", "medium": "screen", "type": "movie", "title": "Howl's Moving Castle", "ratingSource": "Cinemeta", "cover": "literary/studio-ghibli/film-tt0347149.jpg", "releaseInfo": "2005"},
                    {"id": "tt0876563", "seriesId": "tt0876563", "medium": "screen", "type": "movie", "title": "Ponyo", "ratingSource": "Cinemeta", "cover": "literary/studio-ghibli/film-tt0876563.jpg", "releaseInfo": "2009"},
                    {"id": "tt2013293", "seriesId": "tt2013293", "medium": "screen", "type": "movie", "title": "The Wind Rises", "ratingSource": "Cinemeta", "cover": "literary/studio-ghibli/film-tt2013293.jpg", "releaseInfo": "2014"},
                    {"id": "tt6587046", "seriesId": "tt6587046", "medium": "screen", "type": "movie", "title": "The Boy and the Heron", "ratingSource": "Cinemeta", "cover": "literary/studio-ghibli/film-tt6587046.jpg", "releaseInfo": "2023"}
                ]
            },
            {
                "title": "Isao Takahata",
                "items": [
                    {"id": "tt0095327", "seriesId": "tt0095327", "medium": "screen", "type": "movie", "title": "Grave of the Fireflies", "ratingSource": "Cinemeta", "cover": "literary/studio-ghibli/film-tt0095327.jpg", "releaseInfo": "1989"},
                    {"id": "tt0102587", "seriesId": "tt0102587", "medium": "screen", "type": "movie", "title": "Only Yesterday", "ratingSource": "Cinemeta", "cover": "literary/studio-ghibli/film-tt0102587.jpg", "releaseInfo": "2016"},
                    {"id": "tt0110008", "seriesId": "tt0110008", "medium": "screen", "type": "movie", "title": "Pom Poko", "ratingSource": "Cinemeta", "cover": "literary/studio-ghibli/film-tt0110008.jpg", "releaseInfo": "1995"},
                    {"id": "tt0206013", "seriesId": "tt0206013", "medium": "screen", "type": "movie", "title": "My Neighbors the Yamadas", "ratingSource": "Cinemeta", "cover": "literary/studio-ghibli/film-tt0206013.jpg", "releaseInfo": "2000"},
                    {"id": "tt2576852", "seriesId": "tt2576852", "medium": "screen", "type": "movie", "title": "The Tale of the Princess Kaguya", "ratingSource": "Cinemeta", "cover": "literary/studio-ghibli/film-tt2576852.jpg", "releaseInfo": "2013"}
                ]
            },
            {
                "title": "The Studio's other directors",
                "items": [
                    {"id": "tt0108432", "seriesId": "tt0108432", "medium": "screen", "type": "movie", "title": "Ocean Waves", "ratingSource": "Cinemeta", "cover": "literary/studio-ghibli/film-tt0108432.jpg", "releaseInfo": "1994"},
                    {"id": "tt0113824", "seriesId": "tt0113824", "medium": "screen", "type": "movie", "title": "Whisper of the Heart", "ratingSource": "Cinemeta", "cover": "literary/studio-ghibli/film-tt0113824.jpg", "releaseInfo": "1996"},
                    {"id": "tt0347618", "seriesId": "tt0347618", "medium": "screen", "type": "movie", "title": "The Cat Returns", "ratingSource": "Cinemeta", "cover": "literary/studio-ghibli/film-tt0347618.jpg", "releaseInfo": "2005"},
                    {"id": "tt0495596", "seriesId": "tt0495596", "medium": "screen", "type": "movie", "title": "Tales from Earthsea", "ratingSource": "Cinemeta", "cover": "literary/studio-ghibli/film-tt0495596.jpg", "releaseInfo": "2006"},
                    {"id": "tt1568921", "seriesId": "tt1568921", "medium": "screen", "type": "movie", "title": "The Secret World of Arrietty", "ratingSource": "Cinemeta", "cover": "literary/studio-ghibli/film-tt1568921.jpg", "releaseInfo": "2012"},
                    {"id": "tt1798188", "seriesId": "tt1798188", "medium": "screen", "type": "movie", "title": "From Up on Poppy Hill", "ratingSource": "Cinemeta", "cover": "literary/studio-ghibli/film-tt1798188.jpg", "releaseInfo": "2011"},
                    {"id": "tt3398268", "seriesId": "tt3398268", "medium": "screen", "type": "movie", "title": "When Marnie Was There", "ratingSource": "Cinemeta", "cover": "literary/studio-ghibli/film-tt3398268.jpg", "releaseInfo": "2015"},
                    {"id": "tt12441478", "seriesId": "tt12441478", "medium": "screen", "type": "movie", "title": "Earwig and the Witch", "ratingSource": "Cinemeta", "cover": "literary/studio-ghibli/film-tt12441478.jpg", "releaseInfo": "2020"}
                ]
            }
        ],
        "recordings": [],
        "editions": [],
        "shelves": [
            {
                "key": "studio-manga",
                "title": "Manga",
                "items": [
                    {"id": "mal:651", "seriesId": "651", "malId": "651", "provider": "anilist", "medium": "manga", "title": "Nausicaä of the Valley of the Wind", "ratingSource": "MyAnimeList", "cover": "literary/studio-ghibli/manga-651.jpg"}
                ]
            },
            {
                "key": "studio-books",
                "title": "Books",
                "items": [
                    {"id": "6759577533", "title": "The Studio Ghibli Chronicles", "medium": "book", "ratingSource": "Apple Books", "cover": "literary/studio-ghibli/book-6759577533.jpg", "author": ""},
                    {"id": "1556295962", "title": "Starting Point: 1979-1996", "medium": "book", "ratingSource": "Apple Books", "cover": "literary/studio-ghibli/book-1556295962.jpg", "author": ""},
                    {"id": "1556301378", "title": "Turning Point: 1997-2008", "medium": "book", "ratingSource": "Apple Books", "cover": "literary/studio-ghibli/book-1556301378.jpg", "author": ""},
                    {"id": "6757773255", "title": "Zen and Ghibli", "medium": "book", "ratingSource": "Apple Books", "cover": "literary/studio-ghibli/book-6757773255.jpg", "author": ""}
                ]
            }
        ],
        "gallery": [],
        "albumGroups": [
            {
                "title": "Hayao Miyazaki",
                "items": [
                    {"id": "MPREb_gpZJaaFFzL4", "medium": "music", "browseId": "MPREb_gpZJaaFFzL4", "filmId": "tt0087544", "title": "Nausicaä of the Valley of the Wind Soundtrack: Towards the Faraway Land", "ratingSource": "YouTube Music", "artists": ["Joe Hisaishi"], "cover": "literary/studio-ghibli/score-MPREb_gpZJaaFFzL4.jpg"},
                    {"id": "MPREb_8SLBRyVAkkr", "medium": "music", "browseId": "MPREb_8SLBRyVAkkr", "filmId": "tt0092067", "title": "Laputa: Castle in the Sky Soundtrack -The Mystery of the Levitation Stone-", "ratingSource": "YouTube Music", "artists": ["Joe Hisaishi"], "cover": "literary/studio-ghibli/score-MPREb_8SLBRyVAkkr.jpg"},
                    {"id": "MPREb_4mtq5C03jAB", "medium": "music", "browseId": "MPREb_4mtq5C03jAB", "filmId": "tt0096283", "title": "My Neighbor Totoro Soundtrack Collection", "ratingSource": "YouTube Music", "artists": ["Joe Hisaishi"], "cover": "literary/studio-ghibli/score-MPREb_4mtq5C03jAB.jpg"},
                    {"id": "MPREb_XK1vJQGWMc9", "medium": "music", "browseId": "MPREb_XK1vJQGWMc9", "filmId": "tt0097814", "title": "Kiki's Delivery Service Soundtrack Music Collection", "ratingSource": "YouTube Music", "artists": ["Joe Hisaishi"], "cover": "literary/studio-ghibli/score-MPREb_XK1vJQGWMc9.jpg"},
                    {"id": "MPREb_8cnCifFDeJV", "medium": "music", "browseId": "MPREb_8cnCifFDeJV", "partLabel": "Porco Rosso", "filmId": "tt0104652", "title": "Porco Rosso", "ratingSource": "YouTube Music", "artists": ["Joe Hisaishi"], "cover": "literary/studio-ghibli/score-MPREb_8cnCifFDeJV.jpg"},
                    {"id": "MPREb_na5qtbN80uQ", "medium": "music", "browseId": "MPREb_na5qtbN80uQ", "filmId": "tt0119698", "title": "Princess Mononoke Soundtrack", "ratingSource": "YouTube Music", "artists": ["Joe Hisaishi"], "cover": "literary/studio-ghibli/score-MPREb_na5qtbN80uQ.jpg"},
                    {"id": "MPREb_X80BdVgk6eN", "medium": "music", "browseId": "MPREb_X80BdVgk6eN", "filmId": "tt0245429", "title": "Spirited Away Soundtrack", "ratingSource": "YouTube Music", "artists": ["Joe Hisaishi"], "cover": "literary/studio-ghibli/score-MPREb_X80BdVgk6eN.jpg"},
                    {"id": "MPREb_7cBPNZrOwEN", "medium": "music", "browseId": "MPREb_7cBPNZrOwEN", "filmId": "tt0347149", "title": "Howl's Moving Castle Soundtrack", "ratingSource": "YouTube Music", "artists": ["Joe Hisaishi"], "cover": "literary/studio-ghibli/score-MPREb_7cBPNZrOwEN.jpg"},
                    {"id": "MPREb_xBXzcrFWbpS", "medium": "music", "browseId": "MPREb_xBXzcrFWbpS", "filmId": "tt0876563", "title": "Ponyo on the Cliff by the Sea Soundtrack", "ratingSource": "YouTube Music", "artists": ["Joe Hisaishi"], "cover": "literary/studio-ghibli/score-MPREb_xBXzcrFWbpS.jpg"},
                    {"id": "MPREb_8w6768D59yo", "medium": "music", "browseId": "MPREb_8w6768D59yo", "filmId": "tt2013293", "title": "The Wind Rises Soundtrack", "ratingSource": "YouTube Music", "artists": ["Joe Hisaishi"], "cover": "literary/studio-ghibli/score-MPREb_8w6768D59yo.jpg"},
                    {"id": "MPREb_G0QelqdzRKG", "medium": "music", "browseId": "MPREb_G0QelqdzRKG", "filmId": "tt6587046", "title": "君たちはどう生きるか オリジナルサウンドトラック", "ratingSource": "YouTube Music", "artists": ["久石 譲"], "cover": "literary/studio-ghibli/score-MPREb_G0QelqdzRKG.jpg"}
                ]
            },
            {
                "title": "Isao Takahata",
                "items": [
                    {"id": "MPREb_hs1NdQstPzZ", "medium": "music", "browseId": "MPREb_hs1NdQstPzZ", "filmId": "tt0102587", "title": "Only Yesterday Original Soundtrack", "ratingSource": "YouTube Music", "artists": ["Katsu Hoshi"], "cover": "literary/studio-ghibli/score-MPREb_hs1NdQstPzZ.jpg"},
                    {"id": "MPREb_AXRxVTcFLY0", "medium": "music", "browseId": "MPREb_AXRxVTcFLY0", "partLabel": "Pom Poko", "filmId": "tt0110008", "title": "Pom Poko", "ratingSource": "YouTube Music", "artists": ["Hasso Gakudan"], "cover": "literary/studio-ghibli/score-MPREb_AXRxVTcFLY0.jpg"},
                    {"id": "MPREb_28RCZRLn8rW", "medium": "music", "browseId": "MPREb_28RCZRLn8rW", "filmId": "tt2576852", "title": "The Tale of The Princess Kaguya Soundtrack", "ratingSource": "YouTube Music", "artists": ["Joe Hisaishi"], "cover": "literary/studio-ghibli/score-MPREb_28RCZRLn8rW.jpg"}
                ]
            },
            {
                "title": "The Studio's other directors",
                "items": [
                    {"id": "MPREb_nEZCf9AEk6O", "medium": "music", "browseId": "MPREb_nEZCf9AEk6O", "filmId": "tt0108432", "title": "The Ocean Waves (Original Soundtrack)", "ratingSource": "YouTube Music", "artists": ["Shigeru Nagata"], "cover": "literary/studio-ghibli/score-MPREb_nEZCf9AEk6O.jpg"},
                    {"id": "MPREb_GKknaDRE9uY", "medium": "music", "browseId": "MPREb_GKknaDRE9uY", "filmId": "tt0113824", "title": "Whisper of the Heart Soundtrack", "ratingSource": "YouTube Music", "artists": ["Yuji Nomi"], "cover": "literary/studio-ghibli/score-MPREb_GKknaDRE9uY.jpg"},
                    {"id": "MPREb_pXuqqb9vDZc", "medium": "music", "browseId": "MPREb_pXuqqb9vDZc", "filmId": "tt0347618", "title": "The Cat Returns (Original Soundtrack)", "ratingSource": "YouTube Music", "artists": ["Yuji Nomi"], "cover": "literary/studio-ghibli/score-MPREb_pXuqqb9vDZc.jpg"},
                    {"id": "MPREb_hkWsubFDITZ", "medium": "music", "browseId": "MPREb_hkWsubFDITZ", "filmId": "tt0495596", "title": "Tales from Earthsea Soundtrack", "ratingSource": "YouTube Music", "artists": ["Tamiya Terashima"], "cover": "literary/studio-ghibli/score-MPREb_hkWsubFDITZ.jpg"},
                    {"id": "MPREb_iLzGuXDMytc", "medium": "music", "browseId": "MPREb_iLzGuXDMytc", "filmId": "tt1568921", "title": "Arrietty Soundtrack", "ratingSource": "YouTube Music", "artists": ["Cécile Corbel"], "cover": "literary/studio-ghibli/score-MPREb_iLzGuXDMytc.jpg"},
                    {"id": "MPREb_Na6qkRJC0WI", "medium": "music", "browseId": "MPREb_Na6qkRJC0WI", "filmId": "tt1798188", "title": "From Up On Poppy Hill Soundtrack", "ratingSource": "YouTube Music", "artists": ["Satoshi Takebe"], "cover": "literary/studio-ghibli/score-MPREb_Na6qkRJC0WI.jpg"},
                    {"id": "MPREb_MFA7nOtLSBE", "medium": "music", "browseId": "MPREb_MFA7nOtLSBE", "filmId": "tt3398268", "title": "When Marnie Was There Soundtrack Music Collection", "ratingSource": "YouTube Music", "artists": ["Takatsugu Muramatsu"], "cover": "literary/studio-ghibli/score-MPREb_MFA7nOtLSBE.jpg"}
                ]
            }
        ],
        "feature": {
            "title": "The Boy and the Heron",
            "credit": "GKIDS Films",
            "trailer": "t5khm-VjEu4",
            "cover": "literary/studio-ghibli/featured-t5khm-VjEu4.jpg"
        }
    },
    "Sherlock Holmes": {
        "title": "Sherlock Holmes",
        "screenLabel": "Screen Adaptations",
        "order": [
            "novels",
            "continuations",
            "films",
            "audiobooks",
            "audioDramas",
            "comics",
            "soundtracks",
            "behindTheScenes",
            "featured",
            "information"
        ],
        "bookGroups": [
            {
                "title": "The Doyle Canon",
                "items": [
                    {
                        "id": "395540660",
                        "title": "A Study in Scarlet",
                        "medium": "book",
                        "ratingSource": "Apple Books",
                        "cover": "literary/sherlock-holmes/book-395540660.jpg",
                        "appleId": "395540660",
                        "author": "Arthur Conan Doyle",
                        "year": "1887"
                    },
                    {
                        "id": "395537209",
                        "title": "The Sign of the Four",
                        "medium": "book",
                        "ratingSource": "Apple Books",
                        "cover": "literary/sherlock-holmes/book-395537209.jpg",
                        "appleId": "395537209",
                        "author": "Arthur Conan Doyle",
                        "year": "1890"
                    },
                    {
                        "id": "1070877076",
                        "title": "The Adventures of Sherlock Holmes",
                        "medium": "book",
                        "ratingSource": "Apple Books",
                        "cover": "literary/sherlock-holmes/book-1070877076.jpg",
                        "appleId": "1070877076",
                        "author": "Arthur Conan Doyle",
                        "year": "1892"
                    },
                    {
                        "id": "492292162",
                        "title": "The Memoirs of Sherlock Holmes",
                        "medium": "book",
                        "ratingSource": "Apple Books",
                        "cover": "literary/sherlock-holmes/book-492292162.jpg",
                        "appleId": "492292162",
                        "author": "Arthur Conan Doyle",
                        "year": "1894"
                    },
                    {
                        "id": "496782692",
                        "title": "The Hound of the Baskervilles",
                        "medium": "book",
                        "ratingSource": "Apple Books",
                        "cover": "literary/sherlock-holmes/book-496782692.jpg",
                        "appleId": "496782692",
                        "author": "Arthur Conan Doyle",
                        "year": "1902"
                    },
                    {
                        "id": "395539542",
                        "title": "The Return of Sherlock Holmes",
                        "medium": "book",
                        "ratingSource": "Apple Books",
                        "cover": "literary/sherlock-holmes/book-395539542.jpg",
                        "appleId": "395539542",
                        "author": "Arthur Conan Doyle",
                        "year": "1905"
                    },
                    {
                        "id": "501906639",
                        "title": "The Valley of Fear",
                        "medium": "book",
                        "ratingSource": "Apple Books",
                        "cover": "literary/sherlock-holmes/book-501906639.jpg",
                        "appleId": "501906639",
                        "author": "Arthur Conan Doyle",
                        "year": "1915"
                    },
                    {
                        "id": "498694520",
                        "title": "His Last Bow",
                        "medium": "book",
                        "ratingSource": "Apple Books",
                        "cover": "literary/sherlock-holmes/book-498694520.jpg",
                        "appleId": "498694520",
                        "author": "Arthur Conan Doyle",
                        "year": "1917"
                    },
                    {
                        "id": "807489521",
                        "title": "The Case-Book of Sherlock Holmes",
                        "medium": "book",
                        "ratingSource": "Apple Books",
                        "cover": "literary/sherlock-holmes/book-807489521.jpg",
                        "appleId": "807489521",
                        "author": "Arthur Conan Doyle & W.W. Robson",
                        "year": "1927"
                    }
                ]
            }
        ],
        "screenGroups": [
            {
                "title": "Granada",
                "items": [
                    {
                        "id": "tt0086661",
                        "title": "The Adventures of Sherlock Holmes",
                        "medium": "screen",
                        "ratingSource": "Cinemeta",
                        "cover": "literary/sherlock-holmes/screen-tt0086661.jpg",
                        "seriesId": "tt0086661",
                        "type": "series",
                        "releaseInfo": "1984",
                        "synopsis": "Sherlock Holmes and Dr Watson solve the mysteries of copper beeches, a Greek interpreter, the Norwood builder, a resident patient, the red-headed league, and one final problem."
                    }
                ]
            },
            {
                "title": "BBC Sherlock",
                "items": [
                    {
                        "id": "tt1475582:1",
                        "title": "Sherlock · Season 1",
                        "medium": "screen",
                        "ratingSource": "Cinemeta",
                        "cover": "literary/sherlock-holmes/bbc-sherlock-season-1.jpg",
                        "seriesId": "tt1475582",
                        "type": "series",
                        "releaseInfo": "2010",
                        "synopsis": "In modern-day London, brilliant but eccentric detective Sherlock Holmes teams with war veteran Dr. John Watson to crack baffling crimes, outwit formidable foes, and aid Scotland Yard with razor-sharp deduction.",
                        "requestedSeason": 1
                    },
                    {
                        "id": "tt1475582:2",
                        "title": "Sherlock · Season 2",
                        "medium": "screen",
                        "ratingSource": "Cinemeta",
                        "cover": "literary/sherlock-holmes/bbc-sherlock-season-2.jpg",
                        "seriesId": "tt1475582",
                        "type": "series",
                        "releaseInfo": "2012",
                        "synopsis": "In modern-day London, brilliant but eccentric detective Sherlock Holmes teams with war veteran Dr. John Watson to crack baffling crimes, outwit formidable foes, and aid Scotland Yard with razor-sharp deduction.",
                        "requestedSeason": 2
                    },
                    {
                        "id": "tt1475582:3",
                        "title": "Sherlock · Season 3",
                        "medium": "screen",
                        "ratingSource": "Cinemeta",
                        "cover": "literary/sherlock-holmes/bbc-sherlock-season-3.jpg",
                        "seriesId": "tt1475582",
                        "type": "series",
                        "releaseInfo": "2014",
                        "synopsis": "In modern-day London, brilliant but eccentric detective Sherlock Holmes teams with war veteran Dr. John Watson to crack baffling crimes, outwit formidable foes, and aid Scotland Yard with razor-sharp deduction.",
                        "requestedSeason": 3
                    },
                    {
                        "id": "tt1475582:4",
                        "title": "Sherlock · Season 4",
                        "medium": "screen",
                        "ratingSource": "Cinemeta",
                        "cover": "literary/sherlock-holmes/bbc-sherlock-season-4.jpg",
                        "seriesId": "tt1475582",
                        "type": "series",
                        "releaseInfo": "2017",
                        "synopsis": "In modern-day London, brilliant but eccentric detective Sherlock Holmes teams with war veteran Dr. John Watson to crack baffling crimes, outwit formidable foes, and aid Scotland Yard with razor-sharp deduction.",
                        "requestedSeason": 4
                    }
                ]
            },
            {
                "title": "Guy Ritchie",
                "items": [
                    {
                        "id": "tt0988045",
                        "title": "Sherlock Holmes",
                        "medium": "screen",
                        "ratingSource": "Cinemeta",
                        "cover": "literary/sherlock-holmes/screen-tt0988045.jpg",
                        "seriesId": "tt0988045",
                        "type": "movie",
                        "releaseInfo": "2009",
                        "synopsis": "Detective Sherlock Holmes and his stalwart partner Watson engage in a battle of wits and brawn with a nemesis whose plot is a threat to all of England."
                    },
                    {
                        "id": "tt1515091",
                        "title": "Sherlock Holmes: A Game of Shadows",
                        "medium": "screen",
                        "ratingSource": "Cinemeta",
                        "cover": "literary/sherlock-holmes/screen-tt1515091.jpg",
                        "seriesId": "tt1515091",
                        "type": "movie",
                        "releaseInfo": "2011",
                        "synopsis": "Detective Sherlock Holmes is on the trail of criminal mastermind Professor Moriarty, who is carrying out a string of random crimes across Europe."
                    }
                ]
            },
            {
                "title": "Rathbone & Bruce",
                "items": [
                    {
                        "id": "tt0031448",
                        "title": "The Hound of the Baskervilles",
                        "medium": "screen",
                        "ratingSource": "Cinemeta",
                        "cover": "literary/sherlock-holmes/screen-tt0031448.jpg",
                        "seriesId": "tt0031448",
                        "type": "movie",
                        "releaseInfo": "1939",
                        "synopsis": "Sherlock Holmes and Dr Watson investigate the legend of a supernatural hound, a beast that may be stalking a young heir on the fog-shrouded moorland that makes up his estate."
                    },
                    {
                        "id": "tt0031022",
                        "title": "The Adventures of Sherlock Holmes",
                        "medium": "screen",
                        "ratingSource": "Cinemeta",
                        "cover": "literary/sherlock-holmes/screen-tt0031022.jpg",
                        "seriesId": "tt0031022",
                        "type": "movie",
                        "releaseInfo": "1939",
                        "synopsis": "The master sleuth hunts his archenemy, Professor Moriarty, who is planning the crime of the century."
                    },
                    {
                        "id": "tt0035318",
                        "title": "Sherlock Holmes and the Voice of Terror",
                        "medium": "screen",
                        "ratingSource": "Cinemeta",
                        "cover": "literary/sherlock-holmes/screen-tt0035318.jpg",
                        "seriesId": "tt0035318",
                        "type": "movie",
                        "releaseInfo": "1942",
                        "synopsis": "When a German saboteur jeeringly predicts to the nation new depredations, via their radio \"Voice of Terror\", the Intelligence Inner Council summons Sherlock Holmes (Basil Rathbone) to help in the crisis."
                    },
                    {
                        "id": "tt0035317",
                        "title": "Sherlock Holmes and the Secret Weapon",
                        "medium": "screen",
                        "ratingSource": "Cinemeta",
                        "cover": "literary/sherlock-holmes/screen-tt0035317.jpg",
                        "seriesId": "tt0035317",
                        "type": "movie",
                        "releaseInfo": "1943",
                        "synopsis": "Sherlock Holmes and Doctor Watson must protect a Swiss inventor of an advanced bomb sight from falling into German hands."
                    },
                    {
                        "id": "tt0036348",
                        "title": "Sherlock Holmes Faces Death",
                        "medium": "screen",
                        "ratingSource": "Cinemeta",
                        "cover": "literary/sherlock-holmes/screen-tt0036348.jpg",
                        "seriesId": "tt0036348",
                        "type": "movie",
                        "releaseInfo": "1943",
                        "synopsis": "During WWII, several murders occur at a convalescent home where Dr. Watson has volunteered his services. He summons Holmes for help and the master detective proceeds to solve the crime from a long list of suspects including the ow..."
                    },
                    {
                        "id": "tt0037303",
                        "title": "The Spider Woman",
                        "medium": "screen",
                        "ratingSource": "Cinemeta",
                        "cover": "literary/sherlock-holmes/screen-tt0037303.jpg",
                        "seriesId": "tt0037303",
                        "type": "movie",
                        "releaseInfo": "1944",
                        "synopsis": "Sherlock Holmes investigates a series of so-called \"pajama suicides\". He knows the female villain behind them is as cunning as Moriarty and as venomous as a spider."
                    },
                    {
                        "id": "tt0037248",
                        "title": "The Scarlet Claw",
                        "medium": "screen",
                        "ratingSource": "Cinemeta",
                        "cover": "literary/sherlock-holmes/screen-tt0037248.jpg",
                        "seriesId": "tt0037248",
                        "type": "movie",
                        "releaseInfo": "1944",
                        "synopsis": "After a gentlewoman is found dead with her throat torn out, the villagers blame a supernatural monster. But Sherlock Holmes, who gets drawn into the case from nearby Quebec, suspects a human murderer."
                    },
                    {
                        "id": "tt0037168",
                        "title": "The Pearl of Death",
                        "medium": "screen",
                        "ratingSource": "Cinemeta",
                        "cover": "literary/sherlock-holmes/screen-tt0037168.jpg",
                        "seriesId": "tt0037168",
                        "type": "movie",
                        "releaseInfo": "1944",
                        "synopsis": "After a valuable pearl with a sinister reputation is stolen, Sherlock Holmes must investigate its link to a series of brutal murders."
                    },
                    {
                        "id": "tt0037794",
                        "title": "The House of Fear",
                        "medium": "screen",
                        "ratingSource": "Cinemeta",
                        "cover": "literary/sherlock-holmes/screen-tt0037794.jpg",
                        "seriesId": "tt0037794",
                        "type": "movie",
                        "releaseInfo": "1945",
                        "synopsis": "Sherlock Holmes investigates a series of deaths at a castle with each foretold by the delivery of orange pips to the victims."
                    },
                    {
                        "id": "tt0038259",
                        "title": "The Woman in Green",
                        "medium": "screen",
                        "ratingSource": "Cinemeta",
                        "cover": "literary/sherlock-holmes/screen-tt0038259.jpg",
                        "seriesId": "tt0038259",
                        "type": "movie",
                        "releaseInfo": "1945",
                        "synopsis": "Sherlock Holmes investigates when young women around London turn up murdered."
                    },
                    {
                        "id": "tt0038008",
                        "title": "Pursuit to Algiers",
                        "medium": "screen",
                        "ratingSource": "Cinemeta",
                        "cover": "literary/sherlock-holmes/screen-tt0038008.jpg",
                        "seriesId": "tt0038008",
                        "type": "movie",
                        "releaseInfo": "1945",
                        "synopsis": "Holmes is recruited to escort the heir to a European throne safely back to his homeland after his father's assassination."
                    },
                    {
                        "id": "tt0039017",
                        "title": "Terror by Night",
                        "medium": "screen",
                        "ratingSource": "Cinemeta",
                        "cover": "literary/sherlock-holmes/screen-tt0039017.jpg",
                        "seriesId": "tt0039017",
                        "type": "movie",
                        "releaseInfo": "1946",
                        "synopsis": "When the fabled Star of Rhodesia diamond is stolen on a London to Edinburgh train and the son of its owner is murdered, Sherlock Holmes must discover which of his suspicious fellow passengers is responsible."
                    },
                    {
                        "id": "tt0038494",
                        "title": "Dressed to Kill",
                        "medium": "screen",
                        "ratingSource": "Cinemeta",
                        "cover": "literary/sherlock-holmes/screen-tt0038494.jpg",
                        "seriesId": "tt0038494",
                        "type": "movie",
                        "releaseInfo": "1946",
                        "synopsis": "A trio of music boxes contains the hidden secret to riches, and a group of criminals will kill for them. In Vibrant Color."
                    }
                ]
            },
            {
                "title": "Enola Holmes",
                "items": [
                    {
                        "id": "tt7846844",
                        "title": "Enola Holmes",
                        "medium": "screen",
                        "ratingSource": "Cinemeta",
                        "cover": "literary/sherlock-holmes/screen-tt7846844.jpg",
                        "seriesId": "tt7846844",
                        "type": "movie",
                        "releaseInfo": "2020",
                        "synopsis": "When Enola Holmes, Sherlock's sister, discovers her mother is missing, she endeavors to find her, becoming a super-sleuth in her own right as she outwits her famous brother and unravels a dangerous conspiracy."
                    },
                    {
                        "id": "tt14641788",
                        "title": "Enola Holmes 2",
                        "medium": "screen",
                        "ratingSource": "Cinemeta",
                        "cover": "literary/sherlock-holmes/screen-tt14641788.jpg",
                        "seriesId": "tt14641788",
                        "type": "movie",
                        "releaseInfo": "2022",
                        "synopsis": "Now a detective-for-hire, Enola Holmes takes on her first official case to find a missing girl as the sparks of a dangerous conspiracy ignite a mystery that requires the help of friends - and Sherlock himself - to unravel."
                    },
                    {
                        "id": "tt32278481",
                        "title": "Enola Holmes 3",
                        "medium": "screen",
                        "ratingSource": "Cinemeta",
                        "cover": "literary/sherlock-holmes/screen-tt32278481.jpg",
                        "seriesId": "tt32278481",
                        "type": "movie",
                        "releaseInfo": "2026",
                        "synopsis": "Detective Enola Holmes heads to Malta, where her aspirations merge in her most complex and dangerous case yet."
                    }
                ]
            },
            {
                "title": "Other Adaptations",
                "items": [
                    {
                        "id": "tt2191671",
                        "title": "Elementary",
                        "medium": "screen",
                        "ratingSource": "Cinemeta",
                        "cover": "literary/sherlock-holmes/screen-tt2191671.jpg",
                        "seriesId": "tt2191671",
                        "type": "series",
                        "releaseInfo": "2012",
                        "synopsis": "A crime-solving duo that cracks the NYPD's most impossible cases. Following his fall from grace in London, eccentric Sherlock escapes to New York where his father forces him to live with his worst nightmare--a sober companion, Dr...."
                    },
                    {
                        "id": "tt3168230",
                        "title": "Mr. Holmes",
                        "medium": "screen",
                        "ratingSource": "Cinemeta",
                        "cover": "literary/sherlock-holmes/screen-tt3168230.jpg",
                        "seriesId": "tt3168230",
                        "type": "movie",
                        "releaseInfo": "2015",
                        "synopsis": "An aged, retired Sherlock Holmes deals with dementia, as he tries to remember his final case, and a mysterious woman, whose memory haunts him. He also befriends a fan, the young son of his housekeeper, who wants him to work again."
                    },
                    {
                        "id": "tt7755494",
                        "title": "Miss Sherlock",
                        "medium": "screen",
                        "ratingSource": "Cinemeta",
                        "cover": "literary/sherlock-holmes/screen-tt7755494.jpg",
                        "seriesId": "tt7755494",
                        "type": "series",
                        "releaseInfo": "2018",
                        "synopsis": "Inspired by Sir Arthur Conan Doyle's classic literary characters, the series follows Dr. Wato-san Tachibana and Sara Shelly \"Sherlock\" Futaba, an eccentric police consultant who uses deduction to solve strange cases in modern-day ..."
                    },
                    {
                        "id": "tt10893694",
                        "title": "The Irregulars",
                        "medium": "screen",
                        "ratingSource": "Cinemeta",
                        "cover": "literary/sherlock-holmes/screen-tt10893694.jpg",
                        "seriesId": "tt10893694",
                        "type": "series",
                        "releaseInfo": "2021",
                        "synopsis": "Set in Victorian London, the series follows a gang of troubled street teens who are manipulated into solving crimes for the sinister Doctor Watson and his mysterious business partner, the elusive Sherlock Holmes."
                    },
                    {
                        "id": "tt31322085",
                        "title": "Sherlock & Daughter",
                        "medium": "screen",
                        "ratingSource": "Cinemeta",
                        "cover": "literary/sherlock-holmes/screen-tt31322085.jpg",
                        "seriesId": "tt31322085",
                        "type": "series",
                        "releaseInfo": "2025",
                        "synopsis": "Sherlock Holmes faces a sinister case risking friends' lives. American Amelia joins, seeking her father after her mother's murder. Despite differences, they solve a conspiracy and her mother's case."
                    },
                    {
                        "id": "tt8599532",
                        "title": "Young Sherlock",
                        "medium": "screen",
                        "ratingSource": "Cinemeta",
                        "cover": "literary/sherlock-holmes/screen-tt8599532.jpg",
                        "seriesId": "tt8599532",
                        "type": "series",
                        "releaseInfo": "2026",
                        "synopsis": "A disgraced, young Sherlock Holmes finds himself wrapped up in a murder case that threatens his liberty. His first ever case unravels a globe-trotting conspiracy, culminating in an explosive showdown that changes his life forever."
                    },
                    {
                        "id": "tt42451288",
                        "title": "The Death of Sherlock Holmes",
                        "medium": "screen",
                        "ratingSource": "Cinemeta",
                        "cover": "literary/sherlock-holmes/screen-tt42451288.jpg",
                        "seriesId": "tt42451288",
                        "type": "series",
                        "releaseInfo": "2027",
                        "synopsis": "A man, rescued half-dead from an icy mountain stream in the Bernese Alps, begins the search for his identity with no memory, and in doing so uncovers a bloody conspiracy."
                    }
                ]
            },
            {
                "title": "Animation",
                "items": [
                    {
                        "id": "tt0088109",
                        "title": "Sherlock Hound",
                        "medium": "screen",
                        "ratingSource": "Cinemeta",
                        "cover": "literary/sherlock-holmes/screen-tt0088109.jpg",
                        "seriesId": "tt0088109",
                        "type": "series",
                        "releaseInfo": "1984",
                        "synopsis": "The adventures of the canine detective Sherlock Hound and his loyal companions Dr. Watson, Mrs. Hudson and Inspector Lestrade."
                    },
                    {
                        "id": "tt12831098",
                        "title": "Moriarty the Patriot",
                        "medium": "screen",
                        "ratingSource": "Cinemeta",
                        "cover": "literary/sherlock-holmes/screen-tt12831098.jpg",
                        "seriesId": "tt12831098",
                        "type": "series",
                        "releaseInfo": "2020",
                        "synopsis": "William James Moriarty lives as a regular noble while also being a consultant for the common folk to solve their problems. However, deep inside him lies a desire to destroy the current structure that dominates British society."
                    },
                    {
                        "id": "tt0091149",
                        "title": "The Great Mouse Detective",
                        "medium": "screen",
                        "ratingSource": "Cinemeta",
                        "cover": "literary/sherlock-holmes/screen-tt0091149.jpg",
                        "seriesId": "tt0091149",
                        "type": "movie",
                        "releaseInfo": "1986",
                        "synopsis": "Basil, the rodent Sherlock Holmes, investigates the kidnapping of a toy maker and uncovers its link to his archenemy, Professor Ratigan."
                    }
                ]
            }
        ],
        "albumGroups": [
            {
                "title": "Granada",
                "items": [
                    {
                        "id": "MPREb_QjvQizHeWbz",
                        "title": "Sherlock Holmes (Original TV Soundtrack) (2024 DigiMIX)",
                        "medium": "music",
                        "ratingSource": "YouTube Music",
                        "cover": "literary/sherlock-holmes/album-MPREb_QjvQizHeWbz.jpg",
                        "browseId": "MPREb_QjvQizHeWbz",
                        "artists": [
                            "Patrick Gowers"
                        ],
                        "year": ""
                    }
                ]
            },
            {
                "title": "BBC Sherlock",
                "items": [
                    {
                        "id": "MPREb_mEKI5iSmVWB",
                        "title": "Sherlock (Soundtrack from the TV series)",
                        "medium": "music",
                        "ratingSource": "YouTube Music",
                        "cover": "literary/sherlock-holmes/album-MPREb_mEKI5iSmVWB.jpg",
                        "browseId": "MPREb_mEKI5iSmVWB",
                        "artists": [
                            "David Arnold",
                            "Michael Price"
                        ],
                        "year": "2012"
                    },
                    {
                        "id": "MPREb_QdalvAQMADU",
                        "title": "Sherlock - Series 2 (Soundtrack from the TV Series)",
                        "medium": "music",
                        "ratingSource": "YouTube Music",
                        "cover": "literary/sherlock-holmes/album-MPREb_QdalvAQMADU.jpg",
                        "browseId": "MPREb_QdalvAQMADU",
                        "artists": [
                            "David Arnold",
                            "Michael Price"
                        ],
                        "year": "2012"
                    },
                    {
                        "id": "MPREb_YdSIdukj1ps",
                        "title": "Sherlock: Music from Series 3 (Original Television Soundtrack)",
                        "medium": "music",
                        "ratingSource": "YouTube Music",
                        "cover": "literary/sherlock-holmes/album-MPREb_YdSIdukj1ps.jpg",
                        "browseId": "MPREb_YdSIdukj1ps",
                        "artists": [
                            "David Arnold",
                            "Michael Price"
                        ],
                        "year": "2014"
                    },
                    {
                        "id": "MPREb_NEr8LOWWJ00",
                        "title": "Sherlock: The Abominable Bride (Original Television Soundtrack)",
                        "medium": "music",
                        "ratingSource": "YouTube Music",
                        "cover": "literary/sherlock-holmes/album-MPREb_NEr8LOWWJ00.jpg",
                        "browseId": "MPREb_NEr8LOWWJ00",
                        "artists": [
                            "David Arnold",
                            "Michael Price"
                        ],
                        "year": "2017"
                    },
                    {
                        "id": "MPREb_ZasWdmBl5fw",
                        "title": "Sherlock Series 4 (Original Television Soundtrack)",
                        "medium": "music",
                        "ratingSource": "YouTube Music",
                        "cover": "literary/sherlock-holmes/album-MPREb_ZasWdmBl5fw.jpg",
                        "browseId": "MPREb_ZasWdmBl5fw",
                        "artists": [
                            "David Arnold",
                            "Michael Price"
                        ],
                        "year": ""
                    }
                ]
            },
            {
                "title": "Guy Ritchie",
                "items": [
                    {
                        "id": "MPREb_cDh7XNoXfXz",
                        "title": "Sherlock Holmes (Original Motion Picture Soundtrack)",
                        "medium": "music",
                        "ratingSource": "YouTube Music",
                        "cover": "literary/sherlock-holmes/album-MPREb_cDh7XNoXfXz.jpg",
                        "browseId": "MPREb_cDh7XNoXfXz",
                        "artists": [
                            "Hans Zimmer"
                        ],
                        "year": "2010"
                    },
                    {
                        "id": "MPREb_Ie05zEMDin7",
                        "title": "Sherlock Holmes: A Game of Shadows (Original Motion Picture Soundtrack)",
                        "medium": "music",
                        "ratingSource": "YouTube Music",
                        "cover": "literary/sherlock-holmes/album-MPREb_Ie05zEMDin7.jpg",
                        "browseId": "MPREb_Ie05zEMDin7",
                        "artists": [
                            "Hans Zimmer"
                        ],
                        "year": "2011"
                    }
                ]
            }
        ],
        "recordings": [
            {
                "id": "audiosilo:a-study-in-scarlet-a-sherlock-holmes-mystery-unabridged:ben-werling-2023",
                "title": "A Study in Scarlet",
                "medium": "audiobook",
                "ratingSource": "AudioSilo",
                "cover": "literary/sherlock-holmes/audio-a-study-in-scarlet-a-sherlock-holmes-mystery-unabridged-ben-werling-2023.jpg",
                "workId": "a-study-in-scarlet-a-sherlock-holmes-mystery-unabridged",
                "recordingId": "ben-werling-2023",
                "author": "Arthur Conan Doyle",
                "narrator": "Ben Werling, Kevin Theis, Sara Nichols",
                "runtime": 242,
                "date": "2023-03-17",
                "year": "2023",
                "synopsis": "Soundcraft Audiobooks",
                "editionKeys": [
                    "soundcraft"
                ]
            },
            {
                "id": "audiosilo:the-sign-of-the-four-soundcraft-audiobooks:ben-werling-2023",
                "title": "The Sign of the Four",
                "medium": "audiobook",
                "ratingSource": "AudioSilo",
                "cover": "literary/sherlock-holmes/audio-the-sign-of-the-four-soundcraft-audiobooks-ben-werling-2023.jpg",
                "workId": "the-sign-of-the-four-soundcraft-audiobooks",
                "recordingId": "ben-werling-2023",
                "author": "Arthur Conan Doyle",
                "narrator": "Ben Werling, Kevin Theis, Sara Nichols",
                "runtime": 237,
                "date": "2023-01-01",
                "year": "2023",
                "synopsis": "SoundCraft Audiobooks",
                "editionKeys": [
                    "soundcraft"
                ]
            },
            {
                "id": "audiosilo:the-adventures-of-sherlock-holmes:ben-werling-2023",
                "title": "The Adventures of Sherlock Holmes",
                "medium": "audiobook",
                "ratingSource": "AudioSilo",
                "cover": "literary/sherlock-holmes/audio-the-adventures-of-sherlock-holmes-ben-werling-2023.jpg",
                "workId": "the-adventures-of-sherlock-holmes",
                "recordingId": "ben-werling-2023",
                "author": "Arthur Conan Doyle",
                "narrator": "Ben Werling, Kevin Theis, Sara Nichols",
                "runtime": 575,
                "date": "2023-05-25",
                "year": "2023",
                "synopsis": "SoundCraft Audiobooks",
                "editionKeys": [
                    "soundcraft"
                ]
            },
            {
                "id": "audiosilo:the-memoirs-of-sherlock-holmes:ben-werling-2024",
                "title": "The Memoirs of Sherlock Holmes",
                "medium": "audiobook",
                "ratingSource": "AudioSilo",
                "cover": "literary/sherlock-holmes/audio-the-memoirs-of-sherlock-holmes-ben-werling-2024.jpg",
                "workId": "the-memoirs-of-sherlock-holmes",
                "recordingId": "ben-werling-2024",
                "author": "Arthur Conan Doyle",
                "narrator": "Ben Werling, Kevin Theis, Sara Nichols",
                "runtime": 533,
                "date": "2024-03-01",
                "year": "2024",
                "synopsis": "SoundCraft Audiobooks",
                "editionKeys": [
                    "soundcraft"
                ]
            },
            {
                "id": "audiosilo:the-hound-of-the-baskervilles:ben-werling-2024",
                "title": "The Hound of the Baskervilles",
                "medium": "audiobook",
                "ratingSource": "AudioSilo",
                "cover": "literary/sherlock-holmes/audio-the-hound-of-the-baskervilles-ben-werling-2024.jpg",
                "workId": "the-hound-of-the-baskervilles",
                "recordingId": "ben-werling-2024",
                "author": "Arthur Conan Doyle",
                "narrator": "Ben Werling, Kevin Theis, Sara Nichols",
                "runtime": 322,
                "date": "2024-05-14",
                "year": "2024",
                "synopsis": "SoundCraft Audiobooks",
                "editionKeys": [
                    "soundcraft"
                ]
            },
            {
                "id": "audiosilo:return-of-sherlock-holmes:ben-werling-2025",
                "title": "The Return of Sherlock Holmes",
                "medium": "audiobook",
                "ratingSource": "AudioSilo",
                "cover": "literary/sherlock-holmes/audio-return-of-sherlock-holmes-ben-werling-2025.jpg",
                "workId": "return-of-sherlock-holmes",
                "recordingId": "ben-werling-2025",
                "author": "Arthur Conan Doyle",
                "narrator": "Ben Werling, Kevin Theis, Sara Nichols",
                "runtime": 638,
                "date": "2025-01-06",
                "year": "2025",
                "synopsis": "SoundCraft Audiobooks",
                "editionKeys": [
                    "soundcraft"
                ]
            },
            {
                "id": "audiosilo:the-valley-of-fear:ben-werling-2025",
                "title": "The Valley of Fear",
                "medium": "audiobook",
                "ratingSource": "AudioSilo",
                "cover": "literary/sherlock-holmes/audio-the-valley-of-fear-ben-werling-2025.jpg",
                "workId": "the-valley-of-fear",
                "recordingId": "ben-werling-2025",
                "author": "Arthur Conan Doyle",
                "narrator": "Ben Werling, Kevin Theis, Sara Nichols",
                "runtime": 327,
                "date": "2025-06-24",
                "year": "2025",
                "synopsis": "SoundCraft Audiobooks",
                "editionKeys": [
                    "soundcraft"
                ]
            },
            {
                "id": "audiosilo:his-last-bow:ben-werling-2026",
                "title": "His Last Bow",
                "medium": "audiobook",
                "ratingSource": "AudioSilo",
                "cover": "literary/sherlock-holmes/audio-his-last-bow-ben-werling-2026.jpg",
                "workId": "his-last-bow",
                "recordingId": "ben-werling-2026",
                "author": "Arthur Conan Doyle, Bert Coules",
                "narrator": "Ben Werling, Kevin Theis, Sara Nichols",
                "runtime": 346,
                "date": "2026-01-29",
                "year": "2026",
                "synopsis": "SoundCraft Audiobooks",
                "editionKeys": [
                    "soundcraft"
                ]
            },
            {
                "id": "audiosilo:the-case-book-of-sherlock-holmes:ben-werling-2022",
                "title": "The Case-Book of Sherlock Holmes",
                "medium": "audiobook",
                "ratingSource": "AudioSilo",
                "cover": "literary/sherlock-holmes/audio-the-case-book-of-sherlock-holmes-ben-werling-2022.jpg",
                "workId": "the-case-book-of-sherlock-holmes",
                "recordingId": "ben-werling-2022",
                "author": "Arthur Conan Doyle",
                "narrator": "Ben Werling, Kevin Theis, Sara Nichols",
                "runtime": 474,
                "date": "2022-12-12",
                "year": "2022",
                "synopsis": "SoundCraft Audiobooks",
                "editionKeys": [
                    "soundcraft"
                ]
            },
            {
                "id": "audiosilo:the-adventures-of-sherlock-holmes:david-clarke",
                "title": "The Adventures of Sherlock Holmes",
                "medium": "audiobook",
                "ratingSource": "AudioSilo",
                "cover": "literary/sherlock-holmes/audio-the-adventures-of-sherlock-holmes-david-clarke.jpg",
                "workId": "the-adventures-of-sherlock-holmes",
                "recordingId": "david-clarke",
                "author": "Arthur Conan Doyle",
                "narrator": "David Clarke",
                "runtime": 656,
                "date": "",
                "year": "",
                "synopsis": "LibriVox",
                "editionKeys": [
                    "clarke"
                ]
            },
            {
                "id": "audiosilo:the-memoirs-of-sherlock-holmes:david-clarke",
                "title": "The Memoirs of Sherlock Holmes",
                "medium": "audiobook",
                "ratingSource": "AudioSilo",
                "cover": "literary/sherlock-holmes/audio-the-memoirs-of-sherlock-holmes-david-clarke.jpg",
                "workId": "the-memoirs-of-sherlock-holmes",
                "recordingId": "david-clarke",
                "author": "Arthur Conan Doyle",
                "narrator": "David Clarke",
                "runtime": 533,
                "date": "",
                "year": "",
                "synopsis": "LibriVox",
                "editionKeys": [
                    "clarke"
                ]
            },
            {
                "id": "audiosilo:the-adventures-of-sherlock-holmes:derek-jacobi-2009",
                "title": "The Adventures of Sherlock Holmes",
                "medium": "audiobook",
                "ratingSource": "AudioSilo",
                "cover": "literary/sherlock-holmes/audio-the-adventures-of-sherlock-holmes-derek-jacobi-2009.jpg",
                "workId": "the-adventures-of-sherlock-holmes",
                "recordingId": "derek-jacobi-2009",
                "author": "Arthur Conan Doyle",
                "narrator": "Derek Jacobi",
                "runtime": 664,
                "date": "2009-09-08",
                "year": "2009",
                "synopsis": "Audible Studios",
                "editionKeys": [
                    "jacobi"
                ]
            },
            {
                "id": "audiosilo:sherlock-holmes-the-definitive-collection:stephen-fry-2017",
                "title": "Sherlock Holmes: The Definitive Collection",
                "medium": "audiobook",
                "ratingSource": "AudioSilo",
                "cover": "literary/sherlock-holmes/audio-sherlock-holmes-the-definitive-collection-stephen-fry-2017.jpg",
                "workId": "sherlock-holmes-the-definitive-collection",
                "recordingId": "stephen-fry-2017",
                "author": "Arthur Conan Doyle, Stephen Fry",
                "narrator": "Stephen Fry",
                "runtime": 4317,
                "date": "2017-02-27",
                "year": "2017",
                "synopsis": "Audible Studios",
                "editionKeys": [
                    "fry"
                ]
            },
            {
                "id": "audiosilo:the-complete-sherlock-holmes-the-heirloom-collection:simon-vance-2013",
                "title": "The Complete Sherlock Holmes: The Heirloom Collection",
                "medium": "audiobook",
                "ratingSource": "AudioSilo",
                "cover": "literary/sherlock-holmes/audio-the-complete-sherlock-holmes-the-heirloom-collection-simon-vance-2013.jpg",
                "workId": "the-complete-sherlock-holmes-the-heirloom-collection",
                "recordingId": "simon-vance-2013",
                "author": "Arthur Conan Doyle",
                "narrator": "Simon Vance",
                "runtime": 3485,
                "date": "2013",
                "year": "2013",
                "synopsis": "Brilliance Audio",
                "editionKeys": [
                    "vance"
                ]
            }
        ],
        "editions": [
            {
                "key": "soundcraft",
                "name": "Ben Werling & cast",
                "label": "SoundCraft",
                "portrait": "literary/sherlock-holmes/audio-a-study-in-scarlet-a-sherlock-holmes-mystery-unabridged-ben-werling-2023.jpg"
            },
            {
                "key": "clarke",
                "name": "David Clarke",
                "label": "LibriVox",
                "portrait": "literary/sherlock-holmes/audio-the-adventures-of-sherlock-holmes-david-clarke.jpg"
            },
            {
                "key": "jacobi",
                "name": "Derek Jacobi",
                "label": "Audible Studios",
                "portrait": "literary/sherlock-holmes/audio-the-adventures-of-sherlock-holmes-derek-jacobi-2009.jpg"
            },
            {
                "key": "fry",
                "name": "Stephen Fry",
                "label": "Definitive Collection",
                "portrait": "literary/sherlock-holmes/audio-sherlock-holmes-the-definitive-collection-stephen-fry-2017.jpg"
            },
            {
                "key": "vance",
                "name": "Simon Vance",
                "label": "Heirloom Collection",
                "portrait": "literary/sherlock-holmes/audio-the-complete-sherlock-holmes-the-heirloom-collection-simon-vance-2013.jpg"
            }
        ],
        "shelves": [],
        "gallery": [],
        "facts": [],
        "feature": {
            "title": "Enola Holmes 3",
            "credit": "Netflix",
            "trailer": "n_pEJjq-9xQ",
            "cover": "literary/sherlock-holmes/featured-enola-3.jpg"
        },
        "useWorkAuthor": true,
        "companionBookGroups": [
            {
                "title": "Doyle & Companion Books",
                "items": [
                    {
                        "id": "419950563",
                        "title": "Sherlock Holmes: The Complete Novels and Stories, Volumes I and II",
                        "medium": "book",
                        "ratingSource": "Apple Books",
                        "cover": "literary/sherlock-holmes/book-419950563.jpg",
                        "appleId": "419950563",
                        "author": "Arthur Conan Doyle",
                        "year": ""
                    },
                    {
                        "id": "1094988781",
                        "title": "The Field Bazaar",
                        "medium": "book",
                        "ratingSource": "Apple Books",
                        "cover": "literary/sherlock-holmes/book-1094988781.jpg",
                        "appleId": "1094988781",
                        "author": "Arthur Conan Doyle",
                        "year": "1896"
                    },
                    {
                        "id": "1225026030",
                        "title": "How Watson Learned the Trick",
                        "medium": "book",
                        "ratingSource": "Apple Books",
                        "cover": "literary/sherlock-holmes/book-1225026030.jpg",
                        "appleId": "1225026030",
                        "author": "Arthur Conan Doyle",
                        "year": "1924"
                    },
                    {
                        "id": "814041104",
                        "title": "The Theatrical Sherlock Holmes",
                        "medium": "book",
                        "ratingSource": "Apple Books",
                        "cover": "literary/sherlock-holmes/book-814041104.jpg",
                        "appleId": "814041104",
                        "author": "Arthur Conan Doyle & William Gillette",
                        "year": ""
                    },
                    {
                        "id": "6751455181",
                        "title": "Sherlock Holmes: A Drama in Four Acts",
                        "medium": "book",
                        "ratingSource": "Apple Books",
                        "cover": "literary/sherlock-holmes/book-6751455181.jpg",
                        "appleId": "6751455181",
                        "author": "William Gillette & Arthur Conan Doyle & Rafat Allam (ebook record credit)",
                        "year": "1899"
                    },
                    {
                        "id": "6751455260",
                        "title": "The Crown Diamond",
                        "medium": "book",
                        "ratingSource": "Apple Books",
                        "cover": "literary/sherlock-holmes/book-6751455260.jpg",
                        "appleId": "6751455260",
                        "author": "Arthur Conan Doyle & Rafat Allam (ebook record credit)",
                        "year": "1921"
                    },
                    {
                        "id": "1151497627",
                        "title": "Sherlock Holmes and the Disappearing Diamond",
                        "medium": "book",
                        "ratingSource": "Apple Books",
                        "cover": "literary/sherlock-holmes/book-1151497627.jpg",
                        "appleId": "1151497627",
                        "author": "Sam Hearn",
                        "year": "2016"
                    },
                    {
                        "id": "1489445219",
                        "title": "The Art of Sherlock Holmes: West Palm Beach",
                        "medium": "book",
                        "ratingSource": "Apple Books",
                        "cover": "literary/sherlock-holmes/book-1489445219.jpg",
                        "appleId": "1489445219",
                        "author": "Various authors and artists",
                        "year": "2019"
                    },
                    {
                        "id": "6781305956",
                        "title": "The Art of Sherlock Holmes: USA Edition 1",
                        "medium": "book",
                        "ratingSource": "Apple Books",
                        "cover": "literary/sherlock-holmes/book-6781305956.jpg",
                        "appleId": "6781305956",
                        "author": "Various authors and artists",
                        "year": ""
                    },
                    {
                        "id": "1544224923",
                        "title": "The Art of Sherlock Holmes: Global 1",
                        "medium": "book",
                        "ratingSource": "Apple Books",
                        "cover": "literary/sherlock-holmes/book-1544224923.jpg",
                        "appleId": "1544224923",
                        "author": "Various authors and artists",
                        "year": "2020"
                    },
                    {
                        "id": "1544224530",
                        "title": "The Art of Sherlock Holmes: Global 2",
                        "medium": "book",
                        "ratingSource": "Apple Books",
                        "cover": "literary/sherlock-holmes/book-1544224530.jpg",
                        "appleId": "1544224530",
                        "author": "Various authors and artists",
                        "year": "2020"
                    }
                ]
            }
        ],
        "continuationGroups": [
            {
                "title": "Young Sherlock Holmes · Andrew Lane",
                "items": [
                    {
                        "id": "426351580",
                        "title": "Death Cloud",
                        "medium": "book",
                        "ratingSource": "Apple Books",
                        "cover": "literary/sherlock-holmes/book-426351580.jpg",
                        "appleId": "426351580",
                        "author": "Andrew Lane",
                        "year": ""
                    },
                    {
                        "id": "426337265",
                        "title": "Red Leech",
                        "medium": "book",
                        "ratingSource": "Apple Books",
                        "cover": "literary/sherlock-holmes/book-426337265.jpg",
                        "appleId": "426337265",
                        "author": "Andrew Lane",
                        "year": ""
                    },
                    {
                        "id": "441675922",
                        "title": "Black Ice",
                        "medium": "book",
                        "ratingSource": "Apple Books",
                        "cover": "literary/sherlock-holmes/book-441675922.jpg",
                        "appleId": "441675922",
                        "author": "Andrew Lane",
                        "year": ""
                    },
                    {
                        "id": "480091600",
                        "title": "Fire Storm",
                        "medium": "book",
                        "ratingSource": "Apple Books",
                        "cover": "literary/sherlock-holmes/book-480091600.jpg",
                        "appleId": "480091600",
                        "author": "Andrew Lane",
                        "year": ""
                    },
                    {
                        "id": "551907715",
                        "title": "Snake Bite",
                        "medium": "book",
                        "ratingSource": "Apple Books",
                        "cover": "literary/sherlock-holmes/book-551907715.jpg",
                        "appleId": "551907715",
                        "author": "Andrew Lane",
                        "year": ""
                    },
                    {
                        "id": "702717552",
                        "title": "Knife Edge",
                        "medium": "book",
                        "ratingSource": "Apple Books",
                        "cover": "literary/sherlock-holmes/book-702717552.jpg",
                        "appleId": "702717552",
                        "author": "Andrew Lane",
                        "year": ""
                    },
                    {
                        "id": "893068391",
                        "title": "Stone Cold",
                        "medium": "book",
                        "ratingSource": "Apple Books",
                        "cover": "literary/sherlock-holmes/book-893068391.jpg",
                        "appleId": "893068391",
                        "author": "Andrew Lane",
                        "year": ""
                    },
                    {
                        "id": "1014320620",
                        "title": "Night Break",
                        "medium": "book",
                        "ratingSource": "Apple Books",
                        "cover": "literary/sherlock-holmes/book-1014320620.jpg",
                        "appleId": "1014320620",
                        "author": "Andrew Lane",
                        "year": ""
                    },
                    {
                        "id": "485508411",
                        "title": "Young Sherlock Holmes: Bedlam: Short Reads",
                        "medium": "book",
                        "ratingSource": "Apple Books",
                        "cover": "literary/sherlock-holmes/book-485508411.jpg",
                        "appleId": "485508411",
                        "author": "Andrew Lane",
                        "year": "2011"
                    }
                ]
            },
            {
                "title": "Continuation Novels · Anthony Horowitz",
                "items": [
                    {
                        "id": "431730541",
                        "title": "The House of Silk",
                        "medium": "book",
                        "ratingSource": "Apple Books",
                        "cover": "literary/sherlock-holmes/book-431730541.jpg",
                        "appleId": "431730541",
                        "author": "Anthony Horowitz",
                        "year": "2011"
                    },
                    {
                        "id": "885044841",
                        "title": "Moriarty",
                        "medium": "book",
                        "ratingSource": "Apple Books",
                        "cover": "literary/sherlock-holmes/book-885044841.jpg",
                        "appleId": "885044841",
                        "author": "Anthony Horowitz",
                        "year": "2014"
                    },
                    {
                        "id": "1063531765",
                        "title": "The House at Baker Street",
                        "medium": "book",
                        "ratingSource": "Apple Books",
                        "cover": "literary/sherlock-holmes/book-1063531765.jpg",
                        "appleId": "1063531765",
                        "author": "Michelle Birkby",
                        "year": "2016"
                    },
                    {
                        "id": "1138295019",
                        "title": "The Women of Baker Street",
                        "medium": "book",
                        "ratingSource": "Apple Books",
                        "cover": "literary/sherlock-holmes/book-1138295019.jpg",
                        "appleId": "1138295019",
                        "author": "Michelle Birkby",
                        "year": "2017"
                    },
                    {
                        "id": "1195993655",
                        "title": "The Perils of Sherlock Holmes",
                        "medium": "book",
                        "ratingSource": "Apple Books",
                        "cover": "literary/sherlock-holmes/book-1195993655.jpg",
                        "appleId": "1195993655",
                        "author": "Loren D. Estleman",
                        "year": "2012"
                    },
                    {
                        "id": "1196078620",
                        "title": "Sons of Moriarty and More Stories of Sherlock Holmes",
                        "medium": "book",
                        "ratingSource": "Apple Books",
                        "cover": "literary/sherlock-holmes/book-1196078620.jpg",
                        "appleId": "1196078620",
                        "author": "Loren D. Estleman",
                        "year": "2013"
                    }
                ]
            }
        ],
        "behindTheScenesShelves": [
            {
                "title": "Documentaries",
                "items": [
                    {
                        "id": "tt2632340",
                        "title": "How Sherlock Changed the World",
                        "medium": "screen",
                        "ratingSource": "Cinemeta",
                        "cover": "literary/sherlock-holmes/screen-tt2632340.jpg",
                        "seriesId": "tt2632340",
                        "type": "movie",
                        "releaseInfo": "2013",
                        "synopsis": "Special reveals for the first time the astonishing impact that Holmes has had on the development of real criminal investigation and forensic techniques."
                    }
                ],
                "key": "documentary",
                "square": false
            }
        ],
        "audioDramaShelves": [
            {
                "title": "Radio & Full-Cast Adaptations",
                "items": [
                    {
                        "id": "audiosilo:sherlock-holmes-the-complete-bbc-collection:clive-merrison-2023",
                        "title": "Sherlock Holmes: The Complete BBC Collection",
                        "medium": "audiobook",
                        "ratingSource": "AudioSilo",
                        "cover": "literary/sherlock-holmes/audio-sherlock-holmes-the-complete-bbc-collection-clive-merrison-2023.jpg",
                        "workId": "sherlock-holmes-the-complete-bbc-collection",
                        "recordingId": "clive-merrison-2023",
                        "author": "Bert Coules, Arthur Conan Doyle",
                        "narrator": "Clive Merrison, Michael Williams, Brian Blessed, Judi Dench, Andrew Sachs, Robert Glenister, Harriet Walters, Full Cast",
                        "runtime": 2914,
                        "date": "2023",
                        "year": "2023",
                        "synopsis": "BBC Audio",
                        "editionKeys": []
                    },
                    {
                        "id": "audiosilo:the-further-adventures-of-sherlock-holmes:andrew-sachs-2018",
                        "title": "The Further Adventures of Sherlock Holmes",
                        "medium": "audiobook",
                        "ratingSource": "AudioSilo",
                        "cover": "literary/sherlock-holmes/audio-the-further-adventures-of-sherlock-holmes-andrew-sachs-2018.jpg",
                        "workId": "the-further-adventures-of-sherlock-holmes",
                        "recordingId": "andrew-sachs-2018",
                        "author": "Bert Coules",
                        "narrator": "Andrew Sachs, Clive Merrison, Full Cast",
                        "runtime": 708,
                        "date": "2018-06-28",
                        "year": "2018",
                        "synopsis": "BBC Audio",
                        "editionKeys": []
                    },
                    {
                        "id": "audiosilo:the-adventures-of-sherlock-holmes:clive-merrison-2017",
                        "title": "The Adventures of Sherlock Holmes",
                        "medium": "audiobook",
                        "ratingSource": "AudioSilo",
                        "cover": "literary/sherlock-holmes/audio-the-adventures-of-sherlock-holmes-clive-merrison-2017.jpg",
                        "workId": "the-adventures-of-sherlock-holmes",
                        "recordingId": "clive-merrison-2017",
                        "author": "Arthur Conan Doyle",
                        "narrator": "Clive Merrison, Full Cast, Michael Williams",
                        "runtime": 524,
                        "date": "2017-07-27",
                        "year": "2017",
                        "synopsis": "BBC Audio",
                        "editionKeys": []
                    },
                    {
                        "id": "audiosilo:return-of-sherlock-holmes:clive-merrison-2017",
                        "title": "The Return of Sherlock Holmes",
                        "medium": "audiobook",
                        "ratingSource": "AudioSilo",
                        "cover": "literary/sherlock-holmes/audio-return-of-sherlock-holmes-clive-merrison-2017.jpg",
                        "workId": "return-of-sherlock-holmes",
                        "recordingId": "clive-merrison-2017",
                        "author": "Arthur Conan Doyle",
                        "narrator": "Clive Merrison, Full Cast, Michael Williams",
                        "runtime": 525,
                        "date": "2017-10-05",
                        "year": "2017",
                        "synopsis": "BBC Audio",
                        "editionKeys": []
                    },
                    {
                        "id": "audiosilo:his-last-bow:clive-merrison-2017",
                        "title": "His Last Bow",
                        "medium": "audiobook",
                        "ratingSource": "AudioSilo",
                        "cover": "literary/sherlock-holmes/audio-his-last-bow-clive-merrison-2017.jpg",
                        "workId": "his-last-bow",
                        "recordingId": "clive-merrison-2017",
                        "author": "Arthur Conan Doyle, Bert Coules",
                        "narrator": "Clive Merrison, Full Cast, Michael Williams",
                        "runtime": 352,
                        "date": "2017-06-01",
                        "year": "2017",
                        "synopsis": "BBC Audio",
                        "editionKeys": []
                    },
                    {
                        "id": "audiosilo:the-case-book-of-sherlock-holmes:clive-merrison-2017",
                        "title": "The Case-Book of Sherlock Holmes",
                        "medium": "audiobook",
                        "ratingSource": "AudioSilo",
                        "cover": "literary/sherlock-holmes/audio-the-case-book-of-sherlock-holmes-clive-merrison-2017.jpg",
                        "workId": "the-case-book-of-sherlock-holmes",
                        "recordingId": "clive-merrison-2017",
                        "author": "Arthur Conan Doyle",
                        "narrator": "Clive Merrison, Full Cast, Michael Williams",
                        "runtime": 526,
                        "date": "2017-07-27",
                        "year": "2017",
                        "synopsis": "BBC Audio",
                        "editionKeys": []
                    },
                    {
                        "id": "audiosilo:sherlock-holmes-the-final-problem-and-the-empty-house:alan-cox-2015",
                        "title": "The Final Problem and The Empty House",
                        "medium": "audiobook",
                        "ratingSource": "AudioSilo",
                        "cover": "literary/sherlock-holmes/audio-sherlock-holmes-the-final-problem-and-the-empty-house-alan-cox-2015.jpg",
                        "workId": "sherlock-holmes-the-final-problem-and-the-empty-house",
                        "recordingId": "alan-cox-2015",
                        "author": "Arthur Conan Doyle, Nicholas Briggs",
                        "narrator": "Alan Cox, Beth Chalmers, John Banks, Nicholas Briggs, Richard Earl",
                        "runtime": 146,
                        "date": "2015-09-11",
                        "year": "2015",
                        "synopsis": "Big Finish Productions",
                        "editionKeys": []
                    },
                    {
                        "id": "audiosilo:sherlock-holmes-the-hound-of-the-baskervilles-dramatized:barnaby-edwards-2015",
                        "title": "The Hound of the Baskervilles",
                        "medium": "audiobook",
                        "ratingSource": "AudioSilo",
                        "cover": "literary/sherlock-holmes/audio-sherlock-holmes-the-hound-of-the-baskervilles-dramatized-barnaby-edwards-2015.jpg",
                        "workId": "sherlock-holmes-the-hound-of-the-baskervilles-dramatized",
                        "recordingId": "barnaby-edwards-2015",
                        "author": "Arthur Conan Doyle, Richard Dinnick",
                        "narrator": "Barnaby Edwards, John Banks, Nicholas Briggs, Richard Earl, Samuel Clemens",
                        "runtime": 155,
                        "date": "2015-09-21",
                        "year": "2015",
                        "synopsis": "Big Finish Productions",
                        "editionKeys": []
                    },
                    {
                        "id": "audiosilo:sherlock-holmes-the-reification-of-hans-gerber:nicholas-briggs-2011",
                        "title": "The Reification of Hans Gerber",
                        "medium": "audiobook",
                        "ratingSource": "AudioSilo",
                        "cover": "literary/sherlock-holmes/audio-sherlock-holmes-the-reification-of-hans-gerber-nicholas-briggs-2011.jpg",
                        "workId": "sherlock-holmes-the-reification-of-hans-gerber",
                        "recordingId": "nicholas-briggs-2011",
                        "author": "George Mann",
                        "narrator": "Nicholas Briggs, Richard Earl, James Albrecht, John Dorney, Andrew Havill, Terry Molloy, Dan Starkey, Rebecca Tanwen",
                        "runtime": 151,
                        "date": "2011",
                        "year": "2011",
                        "synopsis": "Big Finish",
                        "editionKeys": []
                    },
                    {
                        "id": "audiosilo:sherlock-holmes-the-speckled-band-dramatized:jane-goddard-2015",
                        "title": "The Speckled Band",
                        "medium": "audiobook",
                        "ratingSource": "AudioSilo",
                        "cover": "literary/sherlock-holmes/audio-sherlock-holmes-the-speckled-band-dramatized-jane-goddard-2015.jpg",
                        "workId": "sherlock-holmes-the-speckled-band-dramatized",
                        "recordingId": "jane-goddard-2015",
                        "author": "Arthur Conan Doyle",
                        "narrator": "Jane Goddard, Nicholas Briggs, Richard Earl",
                        "runtime": 60,
                        "date": "2015-08-24",
                        "year": "2015",
                        "synopsis": "Big Finish Productions",
                        "editionKeys": []
                    }
                ],
                "key": "radio-dramas",
                "square": true
            }
        ],
        "audioCompanionShelves": [
            {
                "title": "Companion Audiobooks",
                "items": [
                    {
                        "id": "audiosilo:the-best-of-sherlock-holmes-volume-ii:ben-werling-2025",
                        "title": "The Best of Sherlock Holmes, Volume II",
                        "medium": "audiobook",
                        "ratingSource": "AudioSilo",
                        "cover": "literary/sherlock-holmes/audio-the-best-of-sherlock-holmes-volume-ii-ben-werling-2025.jpg",
                        "workId": "the-best-of-sherlock-holmes-volume-ii",
                        "recordingId": "ben-werling-2025",
                        "author": "Arthur Conan Doyle",
                        "narrator": "Ben Werling, Kevin Theis, Sara Nichols",
                        "runtime": 1488,
                        "date": "2025",
                        "year": "2025",
                        "synopsis": "SoundCraft Audiobooks",
                        "editionKeys": []
                    },
                    {
                        "id": "audiosilo:the-house-of-silk:derek-jacobi-2011",
                        "title": "The House of Silk",
                        "medium": "audiobook",
                        "ratingSource": "AudioSilo",
                        "cover": "literary/sherlock-holmes/audio-the-house-of-silk-derek-jacobi-2011.jpg",
                        "workId": "the-house-of-silk",
                        "recordingId": "derek-jacobi-2011",
                        "author": "Anthony Horowitz",
                        "narrator": "Derek Jacobi",
                        "runtime": 642,
                        "date": "2011",
                        "year": "2011",
                        "synopsis": "Hachette Audio",
                        "editionKeys": []
                    },
                    {
                        "id": "audiosilo:the-house-of-silk-a-sherlock-holmes-novel-booktrack-edition:derek-jacobi-2018",
                        "title": "The House of Silk: Booktrack Edition",
                        "medium": "audiobook",
                        "ratingSource": "AudioSilo",
                        "cover": "literary/sherlock-holmes/audio-the-house-of-silk-a-sherlock-holmes-novel-booktrack-edition-derek-jacobi-2018.jpg",
                        "workId": "the-house-of-silk-a-sherlock-holmes-novel-booktrack-edition",
                        "recordingId": "derek-jacobi-2018",
                        "author": "Anthony Horowitz",
                        "narrator": "Derek Jacobi",
                        "runtime": 623,
                        "date": "2018-09-14",
                        "year": "2018",
                        "synopsis": "Little, Brown & Company",
                        "editionKeys": []
                    },
                    {
                        "id": "audiosilo:moriarty-sherlock-holmes-horowitz-book-2:julian-rhind-tutt-2014",
                        "title": "Moriarty",
                        "medium": "audiobook",
                        "ratingSource": "AudioSilo",
                        "cover": "literary/sherlock-holmes/audio-moriarty-sherlock-holmes-horowitz-book-2-julian-rhind-tutt-2014.jpg",
                        "workId": "moriarty-sherlock-holmes-horowitz-book-2",
                        "recordingId": "julian-rhind-tutt-2014",
                        "author": "Anthony Horowitz",
                        "narrator": "Julian Rhind-Tutt",
                        "runtime": 597,
                        "date": "2014",
                        "year": "2014",
                        "synopsis": "HarperAudio",
                        "editionKeys": []
                    }
                ],
                "key": "companion-audio",
                "square": true
            }
        ],
        "comics": {
            "rows": [
                {
                    "title": "Comic Series",
                    "items": [
                        {
                            "id": "gcd:36141",
                            "gcdId": 36141,
                            "title": "The Trial of Sherlock Holmes",
                            "ratingSource": "Grand Comics Database",
                            "medium": "comic",
                            "catalogueUrl": "https://www.comics.org/series/36141/",
                            "cover": "literary/sherlock-holmes/comic-36141.jpg",
                            "issueIds": [
                                {
                                    "id": "643441",
                                    "title": "The Trial of Sherlock Holmes #2"
                                },
                                {
                                    "id": "623626",
                                    "title": "The Trial of Sherlock Holmes #1"
                                },
                                {
                                    "id": "656033",
                                    "title": "The Trial of Sherlock Holmes #3"
                                },
                                {
                                    "id": "673922",
                                    "title": "The Trial of Sherlock Holmes #4"
                                },
                                {
                                    "id": "673923",
                                    "title": "The Trial of Sherlock Holmes #5"
                                }
                            ],
                            "nativeCatalogueOnly": true,
                            "year": "2009"
                        },
                        {
                            "id": "gcd:55671",
                            "gcdId": 55671,
                            "title": "Sherlock Holmes: Year One",
                            "ratingSource": "Grand Comics Database",
                            "medium": "comic",
                            "catalogueUrl": "https://www.comics.org/series/55671/",
                            "cover": "literary/sherlock-holmes/comic-55671.jpg",
                            "issueIds": [
                                {
                                    "id": "835007",
                                    "title": "Sherlock Holmes: Year One #4"
                                },
                                {
                                    "id": "806493",
                                    "title": "Sherlock Holmes: Year One #1"
                                },
                                {
                                    "id": "812236",
                                    "title": "Sherlock Holmes: Year One #2"
                                },
                                {
                                    "id": "815764",
                                    "title": "Sherlock Holmes: Year One #3"
                                },
                                {
                                    "id": "857297",
                                    "title": "Sherlock Holmes: Year One #5"
                                },
                                {
                                    "id": "875793",
                                    "title": "Sherlock Holmes: Year One #6"
                                }
                            ],
                            "nativeCatalogueOnly": true,
                            "year": "2011"
                        },
                        {
                            "id": "gcd:70394",
                            "gcdId": 70394,
                            "title": "Sherlock Holmes: The Liverpool Demon",
                            "ratingSource": "Grand Comics Database",
                            "medium": "comic",
                            "catalogueUrl": "https://www.comics.org/series/70394/",
                            "cover": "literary/sherlock-holmes/comic-70394.jpg",
                            "issueIds": [
                                {
                                    "id": "1079811",
                                    "title": "Sherlock Holmes: The Liverpool Demon #2"
                                },
                                {
                                    "id": "1038201",
                                    "title": "Sherlock Holmes: The Liverpool Demon #1"
                                },
                                {
                                    "id": "1096782",
                                    "title": "Sherlock Holmes: The Liverpool Demon #3"
                                },
                                {
                                    "id": "1108071",
                                    "title": "Sherlock Holmes: The Liverpool Demon #4"
                                },
                                {
                                    "id": "1120205",
                                    "title": "Sherlock Holmes: The Liverpool Demon #5"
                                }
                            ],
                            "nativeCatalogueOnly": true,
                            "year": "2012"
                        },
                        {
                            "id": "gcd:123949",
                            "gcdId": 123949,
                            "title": "Sherlock Holmes: The Vanishing Man",
                            "ratingSource": "Grand Comics Database",
                            "medium": "comic",
                            "catalogueUrl": "https://www.comics.org/series/123949/",
                            "cover": "literary/sherlock-holmes/comic-123949.jpg",
                            "issueIds": [
                                {
                                    "id": "1802244",
                                    "title": "Sherlock Holmes: The Vanishing Man #1"
                                },
                                {
                                    "id": "1814750",
                                    "title": "Sherlock Holmes: The Vanishing Man #2"
                                },
                                {
                                    "id": "1825112",
                                    "title": "Sherlock Holmes: The Vanishing Man #3"
                                },
                                {
                                    "id": "1836138",
                                    "title": "Sherlock Holmes: The Vanishing Man #4"
                                }
                            ],
                            "nativeCatalogueOnly": true,
                            "year": "2018"
                        },
                        {
                            "id": "gcd:40871",
                            "gcdId": 40871,
                            "title": "Victorian Undead",
                            "ratingSource": "Grand Comics Database",
                            "medium": "comic",
                            "catalogueUrl": "https://www.comics.org/series/40871/",
                            "cover": "literary/sherlock-holmes/comic-40871.jpg",
                            "issueIds": [
                                {
                                    "id": "691909",
                                    "title": "Victorian Undead #2"
                                },
                                {
                                    "id": "691908",
                                    "title": "Victorian Undead #1"
                                },
                                {
                                    "id": "705455",
                                    "title": "Victorian Undead #3"
                                },
                                {
                                    "id": "728279",
                                    "title": "Victorian Undead #4"
                                },
                                {
                                    "id": "739567",
                                    "title": "Victorian Undead #5"
                                },
                                {
                                    "id": "750756",
                                    "title": "Victorian Undead #6"
                                }
                            ],
                            "nativeCatalogueOnly": true,
                            "year": "2010"
                        },
                        {
                            "id": "gcd:62410",
                            "gcdId": 62410,
                            "title": "Moriarty",
                            "ratingSource": "Grand Comics Database",
                            "medium": "comic",
                            "catalogueUrl": "https://www.comics.org/series/62410/",
                            "cover": "literary/sherlock-holmes/comic-62410.jpg",
                            "issueIds": [
                                {
                                    "id": "904825",
                                    "title": "Moriarty #8"
                                },
                                {
                                    "id": "900484",
                                    "title": "Moriarty #1"
                                },
                                {
                                    "id": "900485",
                                    "title": "Moriarty #2"
                                },
                                {
                                    "id": "900486",
                                    "title": "Moriarty #3"
                                },
                                {
                                    "id": "900487",
                                    "title": "Moriarty #4"
                                },
                                {
                                    "id": "900488",
                                    "title": "Moriarty #5"
                                },
                                {
                                    "id": "900489",
                                    "title": "Moriarty #6"
                                },
                                {
                                    "id": "900497",
                                    "title": "Moriarty #7"
                                },
                                {
                                    "id": "920769",
                                    "title": "Moriarty #9"
                                }
                            ],
                            "nativeCatalogueOnly": true,
                            "year": "2011"
                        },
                        {
                            "id": "gcd:98150",
                            "gcdId": 98150,
                            "title": "The Baker Street Peculiars",
                            "ratingSource": "Grand Comics Database",
                            "medium": "comic",
                            "catalogueUrl": "https://www.comics.org/series/98150/",
                            "cover": "literary/sherlock-holmes/comic-98150.jpg",
                            "issueIds": [
                                {
                                    "id": "1542798",
                                    "title": "The Baker Street Peculiars #1"
                                },
                                {
                                    "id": "1553570",
                                    "title": "The Baker Street Peculiars #2"
                                },
                                {
                                    "id": "1570240",
                                    "title": "The Baker Street Peculiars #3"
                                },
                                {
                                    "id": "1579010",
                                    "title": "The Baker Street Peculiars #4"
                                }
                            ],
                            "nativeCatalogueOnly": true,
                            "year": "2016"
                        }
                    ],
                    "key": "comic-series",
                    "square": false
                },
                {
                    "title": "Collected Comics",
                    "items": [
                        {
                            "id": "gcd:92121",
                            "gcdId": 92121,
                            "title": "Sherlock Holmes vs. Harry Houdini",
                            "ratingSource": "Grand Comics Database",
                            "medium": "comic",
                            "catalogueUrl": "https://www.comics.org/series/92121/",
                            "cover": "literary/sherlock-holmes/comic-92121.jpg",
                            "issueIds": [],
                            "nativeCatalogueOnly": true,
                            "year": "2015"
                        },
                        {
                            "id": "gcd:137881",
                            "gcdId": 137881,
                            "title": "Sherlock Holmes: The Vanishing Man",
                            "ratingSource": "Grand Comics Database",
                            "medium": "comic",
                            "catalogueUrl": "https://www.comics.org/series/137881/",
                            "cover": "literary/sherlock-holmes/comic-137881.jpg",
                            "issueIds": [
                                {
                                    "id": "1814750",
                                    "title": "Sherlock Holmes: The Vanishing Man #2"
                                },
                                {
                                    "id": "1825112",
                                    "title": "Sherlock Holmes: The Vanishing Man #3"
                                },
                                {
                                    "id": "1836138",
                                    "title": "Sherlock Holmes: The Vanishing Man #4"
                                }
                            ],
                            "nativeCatalogueOnly": true,
                            "year": "2019"
                        }
                    ],
                    "key": "collected-comics",
                    "square": false
                }
            ]
        },
        "scoreShelves": [
            {
                "title": "Additional Scores",
                "items": [
                    {
                        "id": "MPREb_cp0uQYkM4zf",
                        "title": "Enola Holmes (Music from the Netflix Film)",
                        "medium": "music",
                        "ratingSource": "YouTube Music",
                        "cover": "literary/sherlock-holmes/album-MPREb_cp0uQYkM4zf.jpg",
                        "browseId": "MPREb_cp0uQYkM4zf",
                        "artists": [
                            "Daniel Pemberton"
                        ],
                        "year": "2020"
                    },
                    {
                        "id": "MPREb_7WGI3ZlHOSI",
                        "title": "Enola Holmes 2 (Music from the Netflix Film)",
                        "medium": "music",
                        "ratingSource": "YouTube Music",
                        "cover": "literary/sherlock-holmes/album-MPREb_7WGI3ZlHOSI.jpg",
                        "browseId": "MPREb_7WGI3ZlHOSI",
                        "artists": [
                            "Daniel Pemberton"
                        ],
                        "year": "2022"
                    },
                    {
                        "id": "MPREb_8Mp4aVkKZGq",
                        "title": "Enola Holmes 3 (Music from the Netflix Film)",
                        "medium": "music",
                        "ratingSource": "YouTube Music",
                        "cover": "literary/sherlock-holmes/album-MPREb_8Mp4aVkKZGq.jpg",
                        "browseId": "MPREb_8Mp4aVkKZGq",
                        "artists": [
                            "Aaron May",
                            "David Ridley"
                        ],
                        "year": "2026"
                    },
                    {
                        "id": "MPREb_EE2EMky9pue",
                        "title": "Young Sherlock (Prime Original Series Soundtrack)",
                        "medium": "music",
                        "ratingSource": "YouTube Music",
                        "cover": "literary/sherlock-holmes/album-MPREb_EE2EMky9pue.jpg",
                        "browseId": "MPREb_EE2EMky9pue",
                        "artists": [
                            "Chris Benstead"
                        ],
                        "year": "2026"
                    },
                    {
                        "id": "MPREb_yufGDZV4N5O",
                        "title": "TV Animation MORIARTY THE PATRIOT Original Sound Track",
                        "medium": "music",
                        "ratingSource": "YouTube Music",
                        "cover": "literary/sherlock-holmes/album-MPREb_yufGDZV4N5O.jpg",
                        "browseId": "MPREb_yufGDZV4N5O",
                        "artists": [
                            "Asami Tachibana"
                        ],
                        "year": "2021"
                    },
                    {
                        "id": "MPREb_ZIcSfNV9zxy",
                        "title": "Sherlock Holmes (Classic Themes From 221B Baker Street)",
                        "medium": "music",
                        "ratingSource": "YouTube Music",
                        "cover": "literary/sherlock-holmes/album-MPREb_ZIcSfNV9zxy.jpg",
                        "browseId": "MPREb_ZIcSfNV9zxy",
                        "artists": [
                            "Lanny Meyers"
                        ],
                        "year": "1996"
                    }
                ],
                "key": "additional-scores",
                "square": true
            },
            {
                "title": "Moriarty the Patriot · Themes",
                "items": [
                    {
                        "id": "hWPfPXLXF-o",
                        "title": "DYING WISH",
                        "medium": "music",
                        "ratingSource": "YouTube Music",
                        "cover": "literary/sherlock-holmes/theme-hWPfPXLXF-o.jpg",
                        "videoId": "hWPfPXLXF-o",
                        "artists": [
                            "Tasuku Hatanaka"
                        ],
                        "year": ""
                    },
                    {
                        "id": "Xe9c85B9Uc8",
                        "title": "ALPHA",
                        "medium": "music",
                        "ratingSource": "YouTube Music",
                        "cover": "literary/sherlock-holmes/theme-Xe9c85B9Uc8.jpg",
                        "videoId": "Xe9c85B9Uc8",
                        "artists": [
                            "STEREO DIVE FOUNDATION"
                        ],
                        "year": ""
                    },
                    {
                        "id": "Vq3zc1dcd9U",
                        "title": "TWISTED HEARTS",
                        "medium": "music",
                        "ratingSource": "YouTube Music",
                        "cover": "literary/sherlock-holmes/theme-Vq3zc1dcd9U.jpg",
                        "videoId": "Vq3zc1dcd9U",
                        "artists": [
                            "Tasuku Hatanaka"
                        ],
                        "year": ""
                    },
                    {
                        "id": "D6n2rPCO238",
                        "title": "OMEGA",
                        "medium": "music",
                        "ratingSource": "YouTube Music",
                        "cover": "literary/sherlock-holmes/theme-D6n2rPCO238.jpg",
                        "videoId": "D6n2rPCO238",
                        "artists": [
                            "STEREO DIVE FOUNDATION"
                        ],
                        "year": ""
                    }
                ],
                "key": "anime-themes",
                "square": true
            }
        ]
    }
};
