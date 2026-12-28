(function (root, factory) {
  const provider = factory();
  if (typeof module === 'object' && module.exports) module.exports = provider;
  else root.TankoyomiProvider = provider;
})(typeof globalThis !== 'undefined' ? globalThis : this, function () {
  'use strict';

  const BASE = 'https://www.mangaworld.me';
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
    if (!pattern.test(url)) throw new Error(`MangaWorld ${kind} URL is invalid`);
    return url;
  };
  const SERIES = /^https:\/\/www\.mangaworld\.me\/manga\/\d+\/[^\/\s"'<>]+$/;
  const CHAPTER = /^https:\/\/www\.mangaworld\.me\/manga\/\d+\/[^\/\s"'<>]+\/read\/[a-f0-9]+$/;

  function searchSeries(ctx, query) {
    return need(ctx, 'fetchText')(`${BASE}/archive?keyword=${encodeURIComponent(query)}`).then(function (html) {
      const out = [], seen = new Set();
      const re = /<h3 class="card-title"><a href="(https:\/\/www\.mangaworld\.me\/manga\/(\d+)\/[^\/"]+)"[^>]*>([\s\S]*?)<\/a>/g;
      let m;
      while ((m = re.exec(html))) {
        const title = text(m[3]);
        if (!title || seen.has(m[2])) continue;
        seen.add(m[2]);
        out.push({ id: m[2], title, url: m[1], source: 'mangaworld', language: 'it', aliases: [] });
      }
      return out;
    });
  }

  function getChapters(ctx, series) {
    return need(ctx, 'fetchText')(checked(series, SERIES, 'series')).then(function (html) {
      const out = [], seen = new Set();
      // Long-strip series link chapters with ?style=list already attached.
      const re = /<a class="ch" href="(https:\/\/www\.mangaworld\.me\/manga\/\d+\/[^\/"]+\/read\/([a-f0-9]+))(?:\?style=list)?"[^>]*>[\s\S]*?<span class="ch-name">([\s\S]*?)<\/span>/g;
      let m;
      while ((m = re.exec(html))) {
        const title = text(m[3]);
        const number = title.match(/capitolo\s+(\d+(?:\.\d+)?)/i);
        if (!title || seen.has(m[2])) continue;
        seen.add(m[2]);
        out.push({
          id: m[2], title, number: number ? Number(number[1]) : null,
          url: m[1], source: 'mangaworld', language: 'it'
        });
      }
      return out.sort(byNumber);
    });
  }

  function getPages(ctx, chapter) {
    const url = checked(chapter, CHAPTER, 'chapter');
    return need(ctx, 'fetchText')(`${url}?style=list`).then(function (html) {
      const out = [];
      const re = /<img class="reader-page" src="(https:\/\/[^"]+)"/g;
      let m;
      while ((m = re.exec(html))) out.push({ index: out.length, url: m[1].replace(/&amp;/g, '&'), referer: url });
      return out;
    });
  }

  return Object.freeze({
    id: 'mangaworld', name: 'MangaWorld', language: 'it', baseUrl: BASE,
    searchSeries, getChapters, getPages
  });
});
