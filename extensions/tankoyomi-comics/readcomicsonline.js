// League supplies issue identity. Never select a similar title or a spin-off.
(function (root) {
    const base = "https://readcomicsonline.lol";
    function key(text) {
        return String(text).toLowerCase().replace(/&/g, "and").replace(/[^a-z0-9]/g, "");
    }
    function getPages(ctx, issue) {
        const title = key(issue.title);
        const number = String(issue.number);
        if (!title || !/^\d+(?:\.\d+)?$/.test(number)) throw new Error("Unnumbered issue");
        return ctx.fetchText(base + "/search?q=" + encodeURIComponent(issue.title)).then(function (html) {
            const matches = [];
            const link = /href="\/comic\/([a-z0-9._-]+)"/gi;
            let m;
            while ((m = link.exec(html))) {
                const slug = m[1];
                if (key(slug) !== title && !(issue.startYear && key(slug) === title + issue.startYear)) continue;
                if (matches.indexOf(slug) === -1) matches.push(slug);
            }
            const dated = matches.filter(function (s) { return key(s) === title + issue.startYear; });
            const choices = dated.length ? dated : matches;
            if (choices.length !== 1) throw new Error("No unique comic series");
            const path = choices[0] + "/" + number;
            const url = base + "/comic/" + path;
            return ctx.fetchText(url).then(function (body) {
                const data = body.replace(/\\"/g, '"');
                const expected = /"numberOfPages":(\d+)/.exec(data);
                const pages = [];
                const prefix = "https://cdn.readcomicsonline.lol/pages/" + path + "/";
                const page = /"pageNumber":(\d+),"url":"([^"]+)"/g;
                let hit;
                while ((hit = page.exec(data))) {
                    if (hit[2].indexOf(prefix) !== 0) continue;
                    const index = Number(hit[1]) - 1;
                    if (index < 0 || index >= 1000) throw new Error("Invalid page number");
                    pages[index] = { index: index, url: hit[2], referer: url };
                }
                if (!pages.length || (expected && Number(expected[1]) !== pages.length)
                        || Object.keys(pages).length !== pages.length) throw new Error("Incomplete issue");
                return pages;
            });
        });
    }
    root.TankoyomiProvider = { id: "readcomicsonline", getPages: getPages };
})(this);
