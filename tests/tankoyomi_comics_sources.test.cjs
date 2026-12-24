const test = require("node:test");
const assert = require("node:assert/strict");
const manifest = require("../extensions/tankoyomi-comics/manifest.json");
const [primary, backup, third] = manifest.providers.map(p =>
    require("../extensions/tankoyomi-comics/" + p.entry).TankoyomiProvider);
const issue = { title: "The Boys", number: "7", startYear: 2006, year: 2007 };

function fixture(routes) {
    return { fetchText: async url => {
        assert.ok(Object.hasOwn(routes, url), "unexpected lookup " + url);
        return routes[url];
    }};
}

test("issue sources stay outside the English manga chain", () => {
    assert.deepEqual(manifest.types, ["comic"]);
    assert.deepEqual([primary.id, backup.id, third.id], ["readcomicsonline", "readfreecomicsonline", "xoxocomic"]);
    assert.ok(!require("../extensions/tankoyomi/manifest.json").languages
        .flatMap(l => l.providers).some(p => [primary.id, backup.id, third.id].includes(p.id)));
});

test("primary matches exact series and rejects missing pages", async () => {
    const cdn = "https://cdn.readcomicsonline.lol/pages/The-Boys/7/";
    const page = n => JSON.stringify({pageNumber:n, url:cdn + n + ".webp"});
    const url = "https://readcomicsonline.lol/comic/The-Boys/7";
    const routes = {
        "https://readcomicsonline.lol/search?q=The%20Boys":
            '<a href="/comic/The-Boys-Dear-Becky"></a><a href="/comic/The-Boys"></a>',
        [url]: JSON.stringify([page(2), page(1)])
    };
    const rows = await primary.getPages(fixture(routes), issue);
    assert.deepEqual(rows.map(p => p.url), [cdn+"1.webp", cdn+"2.webp"]);
    routes[url] = page(2);
    await assert.rejects(primary.getPages(fixture(routes), issue), /Incomplete/);
});

test("backup checks number and release year, omits unrelated images and duplicates", async () => {
    const img = n => '<img src="https://readfreecomicsonline.com/wp-content/uploads/2026/05/the-boys-7-2007-page-' + n + '.webp">';
    const url = "https://readfreecomicsonline.com/the-boys-issue-7-2007/";
    const rows = await backup.getPages(fixture({[url]:img(1)+img(1)+img(2).replace("the-boys", "The-Boys")+img(3).replace("7-2007","72-2012")}),issue);
    assert.deepEqual(rows.map(p => p.index),[0,1]);
    await assert.rejects(backup.getPages(fixture({[url]:img(1)+img(3)}),issue),/Incomplete/);
});

test("XoxoComic selects the correct run and requires an exact, complete page sequence", async () => {
    const info = { title:"Ultimate Spider-Man", number:"1", startYear:2000 };
    const base = "https://xoxocomic.com";
    const search = base + "/search-comic?keyword=Ultimate%20Spider-Man";
    const series = year => base + "/comic/ultimate-spider-man-" + year;
    const link = year => '<a href="' + series(year) + '">Ultimate Spider-Man (' + year + ')</a>';
    const path = series(2000) + "/issue-1/";
    const img = n => '<img data-original="' + path + '22285/' + n + '.jpg">';
    const header = '<title>Ultimate Spider-Man (2000) Issue #1 (Full Pages) - Xoxocomic</title>Issue #1: 2 pages';
    const routes = { [search]: link(2024)+link(2000), [path+"all"]:header+img(1)+img(2) };
    const pages = await third.getPages(fixture(routes), info);
    assert.deepEqual(pages.map(p => p.index), [0,1]);
    assert.equal(pages[0].referer, path+"all");
    for (const body of [header+img(1), header+img(2)+img(1), header+img(1)+img(2).replace("22285","999"),
            header+img(1)+img(2).replace("xoxocomic.com","example.org"), header.replace("2000","2024")+img(1)+img(2)]) {
        routes[path+"all"] = body;
        await assert.rejects(third.getPages(fixture(routes), info), /Incomplete|Invalid|Unexpected/);
    }
    routes[search] = link(2024);
    await assert.rejects(third.getPages(fixture(routes), info), /No unique/);
});
