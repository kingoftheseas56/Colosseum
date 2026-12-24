(function (root) {
    const base = "https://readfreecomicsonline.com";
    function getPages(ctx, issue) {
        const slug = String(issue.title).toLowerCase().replace(/['’]/g, "").replace(/[^a-z0-9]+/g, "-").replace(/^-|-$/g, "");
        const number = String(issue.number);
        const year = String(issue.year);
        if (!slug || !/^\d+$/.test(number) || !/^\d{4}$/.test(year)) throw new Error("Unknown issue or release year");
        const url = base + "/" + slug + "-issue-" + number + "-" + year + "/";
        return ctx.fetchText(url).then(function (html) {
            const pages = [];
            const pattern = /<img\b[^>]*?\b(?:data-src|src)=["'](https:\/\/readfreecomicsonline\.com\/wp-content\/uploads\/\d+\/\d+\/([^"']+?)-page-(\d+)\.(?:webp|png|jpe?g))["']/gi;
            let match;
            while ((match = pattern.exec(html))) {
                if (match[2].toLowerCase() !== slug + "-" + number + "-" + year) continue;
                const index = Number(match[3]) - 1;
                if (index < 0 || index >= 1000) throw new Error("Invalid page number");
                pages[index] = { index: index, url: match[1], referer: url };
            }
            if (!pages.length || Object.keys(pages).length !== pages.length) throw new Error("Incomplete issue");
            return pages;
        });
    }
    root.TankoyomiProvider = { id: "readfreecomicsonline", getPages: getPages };
})(this);
