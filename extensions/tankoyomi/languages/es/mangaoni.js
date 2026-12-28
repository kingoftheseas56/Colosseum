(function (root, factory) {
  const provider = factory();
  if (typeof module === 'object' && module.exports) module.exports = provider;
  else root.TankoyomiProvider = provider;
})(typeof globalThis !== 'undefined' ? globalThis : this, function () {
  'use strict';

  const BASE = 'https://manga-oni.com';
  const need = (ctx, name) => {
    if (!ctx || typeof ctx[name] !== 'function') throw new Error(`Tankoyomi runtime missing ${name}()`);
    return ctx[name].bind(ctx);
  };
  const text = value => String(value || '').replace(/<[^>]*>/g, ' ')
    .replace(/&#(\d+);/g, (_, code) => String.fromCharCode(Number(code)))
    .replace(/&quot;/g, '"').replace(/&amp;/g, '&').replace(/\s+/g, ' ').trim();
  const byNumber = (a, b) =>
    (a.number == null ? 1e12 : a.number) - (b.number == null ? 1e12 : b.number);
  const checked = (value, pattern, kind) => {
    const url = String(typeof value === 'string' ? value : value && value.url || '');
    if (!pattern.test(url)) throw new Error(`MangaOni ${kind} URL is invalid`);
    return url;
  };
  const SERIES = /^https:\/\/manga-oni\.com\/(?:manga|manhwa|manhua)\/[^\/\s"'<>]+\/$/;
  const CHAPTER = /^https:\/\/manga-oni\.com\/lector\/[^\/\s"'<>]+\/\d+\/$/;

  function searchSeries(ctx, query) {
    return need(ctx, 'fetchText')(`${BASE}/buscar?q=${encodeURIComponent(query)}&p=1`).then(function (html) {
      const out = [], seen = new Set();
      // Each result links its cover first and its title second; only the title link is plain text.
      // Novels share the search page and stay out: they have no comic pages.
      const re = /<a href="(https:\/\/manga-oni\.com\/(?:manga|manhwa|manhua)\/([^\/"]+)\/)"[^>]*>([^<]+)<\/a>/g;
      let m;
      while ((m = re.exec(html))) {
        const title = text(m[3]);
        if (!title || seen.has(m[2])) continue;
        seen.add(m[2]);
        out.push({ id: m[2], title, url: m[1], source: 'mangaoni', language: 'es', aliases: [] });
      }
      return out;
    });
  }

  function getChapters(ctx, series) {
    return need(ctx, 'fetchText')(checked(series, SERIES, 'series')).then(function (html) {
      const out = [], seen = new Set();
      // Long-strip series link to /cascada/, the same chapter in a scrolling layout.
      const re = /<a href="(https:\/\/manga-oni\.com\/lector\/[^\/"]+\/(\d+)\/)(?:cascada\/)?"[^>]*>([\s\S]*?)<\/a>/g;
      let m;
      while ((m = re.exec(html))) {
        const number = m[3].match(/data-num="(\d+(?:\.\d+)?)"/);
        if (!number || seen.has(m[2])) continue;
        seen.add(m[2]);
        out.push({
          id: m[2], title: text(m[3]) || `Capítulo ${number[1]}`, number: Number(number[1]),
          url: m[1], source: 'mangaoni', language: 'es'
        });
      }
      return out.sort(byNumber);
    });
  }

  function getPages(ctx, chapter) {
    const url = checked(chapter, CHAPTER, 'chapter');
    return need(ctx, 'fetchText')(url).then(function (html) {
      // The reader carries Base64 of: folder URL || ["file", ...] ||
      const packed = html.match(/\bunicap\s*=\s*'([A-Za-z0-9+\/=]+)'/);
      if (!packed) throw new Error('MangaOni page data is missing');
      const parts = need(ctx, 'decodeBase64')(packed[1].slice(0, packed[1].length - packed[1].length % 4)).split('||');
      if (!/^https:\/\/[^\s"'<>]+\/$/.test(parts[0])) throw new Error('MangaOni page data is invalid');
      return JSON.parse(parts[1]).map((file, index) => ({ index, url: parts[0] + file, referer: url }));
    });
  }

  return Object.freeze({
    id: 'mangaoni', name: 'MangaOni', language: 'es', baseUrl: BASE,
    searchSeries, getChapters, getPages
  });
});
