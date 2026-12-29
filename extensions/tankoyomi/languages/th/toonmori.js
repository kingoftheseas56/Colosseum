(function (root, factory) {
  const provider = factory();
  if (typeof module === 'object' && module.exports) module.exports = provider;
  else root.TankoyomiProvider = provider;
})(globalThis, function () {
  'use strict';
  const baseUrl = 'https://toonmori.com';
  const source = 'toonmori', language = 'th';
  const decode = s => s.replace(/&#(\d+);/g, (_, n) => String.fromCodePoint(Number(n)))
    .replace(/&amp;/g, '&').replace(/&quot;/g, '"');

  function searchSeries(ctx, query) {
    return ctx.fetchText(baseUrl + '/?s=' + encodeURIComponent(query)).then(html => {
      const rows = [];
      const card = /<a class="tm-card-main" href="(https:\/\/toonmori\.com\/manga\/([^/"?#]+)\/)"[^>]*>([\s\S]*?)<\/a>/g;
      let m;
      while ((m = card.exec(html))) {
        const heading = m[3].match(/<h3>([^<]+)<\/h3>/);
        if (!heading) continue;
        const titles = decode(heading[1]).split(/\s+—\s+/);
        const title = titles.find(t => t.toLowerCase() === query.toLowerCase()) || titles[0];
        rows.push({ id: m[2], url: m[1], title, aliases: titles.slice(1), source, language });
      }
      return rows;
    });
  }

  function getChapters(ctx, series) {
    if (!/^https:\/\/toonmori\.com\/manga\/[^/"?#\s]+\/$/.test(series.url))
      throw new Error('Invalid Toonmori series');
    return ctx.fetchText(series.url).then(html => {
      const rows = [], seen = new Set();
      const link = /<a [^>]*class="tm-ep" href="([^"]+)" data-number="(\d+(?:\.\d+)?)"/g;
      let m;
      while ((m = link.exec(html))) {
        if (!m[1].startsWith(series.url) || seen.has(m[1])) continue;
        seen.add(m[1]);
        rows.push({ id: m[1].slice(baseUrl.length), url: m[1], number: Number(m[2]),
          title: 'ตอนที่ ' + m[2], source, language });
      }
      return rows.sort((a, b) => a.number - b.number);
    });
  }

  function getPages(ctx, chapter) {
    if (!/^https:\/\/toonmori\.com\/manga\/[^/"?#\s]+\/ep-[\d.-]+\/$/.test(chapter.url))
      throw new Error('Invalid Toonmori chapter');
    return ctx.fetchText(chapter.url).then(html => {
      const rows = [];
      // Keep document order. The CDN omits some separator filenames.
      const image = /<div class="tm-page"[^>]*>\s*<img [^>]*?src="([^"]+)"/g;
      let m;
      while ((m = image.exec(html))) {
        const url = decode(m[1]);
        if (!/^https:\/\//.test(url)) throw new Error('Invalid Toonmori page');
        rows.push({ index: rows.length, url, referer: baseUrl + '/' });
      }
      return rows;
    });
  }
  return { id: source, name: 'Toonmori', language, baseUrl, searchSeries, getChapters, getPages };
});
