(function (root) {
    const base = "https://xoxocomic.com";
    function key(s) {
        return String(s).toLowerCase().replace(/&amp;/g, "&").replace(/&/g, "and").replace(/[^a-z0-9]/g, "");
    }
    function getPages(ctx, issue) {
        const title = key(issue.title);
        const number = String(issue.number);
        if (!title || !/^\d+$/.test(number)) throw new Error("Unknown issue");
        return ctx.fetchText(base + "/search-comic?keyword=" + encodeURIComponent(issue.title)).then(function (html) {
            const series = /href=["']https:\/\/xoxocomic\.com\/comic\/([a-z0-9-]+)["'][^>]*>\s*([^<]+?)\s*<\/a>/gi;
            const dated = [], plain = [];
            let m;
            while ((m = series.exec(html))) {
                const name = key(m[2]);
                const choices = issue.startYear && name === title + issue.startYear ? dated : name === title ? plain : null;
                if (choices && choices.indexOf(m[1]) < 0) choices.push(m[1]);
            }
            const matches = dated.length ? dated : plain;
            if (matches.length !== 1) throw new Error("No unique comic series");
            const path = base + "/comic/" + matches[0] + "/issue-" + number + "/";
            const url = path + "all";
            return ctx.fetchText(url).then(function (body) {
                const heading = /<title>([^<]+?) Issue #(\d+) \(Full Pages\)/i.exec(body);
                const count = /Issue #\d+: (\d+) pages?\b/i.exec(body);
                if (!heading || heading[2] !== number || key(heading[1]) !== (dated.length ? title + issue.startYear : title)
                        || !count || Number(count[1]) < 1 || Number(count[1]) > 1000) throw new Error("Unexpected issue");
                const pages = [];
                const image = /<img\b[^>]*\bdata-original=["']([^"']+)["']/gi;
                let hit, folder;
                while ((hit = image.exec(body))) {
                    if (hit[1].indexOf(path) !== 0) continue;
                    const file = /^(\d+)\/(\d+)\.(?:jpg|webp|png)$/i.exec(hit[1].slice(path.length));
                    if (!file || (folder && folder !== file[1]) || Number(file[2]) !== pages.length + 1)
                        throw new Error("Invalid issue sequence");
                    folder = file[1];
                    pages.push({index: pages.length, url: hit[1], referer: url});
                }
                if (pages.length !== Number(count[1])) throw new Error("Incomplete issue");
                return pages;
            });
        });
    }
    root.TankoyomiProvider = { id: "xoxocomic", getPages: getPages };
})(this);
