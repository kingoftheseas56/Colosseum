(function (root, factory) {
  const provider = factory();
  if (typeof module === 'object' && module.exports) module.exports = provider;
  else root.TankoyomiProvider = provider;
})(typeof globalThis !== 'undefined' ? globalThis : this, function () {
  'use strict';

  const BASE = 'https://mangalivre.blog';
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
    if (!pattern.test(url)) throw new Error(`Manga Livre Blog ${kind} URL is invalid`);
    return url;
  };
  const SERIES = /^https:\/\/mangalivre\.blog\/manga\/[^\/\s"'<>]+\/$/;
  const CHAPTER = /^https:\/\/mangalivre\.blog\/capitulo\/[^\/\s"'<>]+\/$/;

  function searchSeries(ctx, query) {
    return need(ctx, 'fetchText')(`${BASE}/?s=${encodeURIComponent(query)}`).then(function (html) {
      const out = [], seen = new Set();
      const re = /<a href="(https:\/\/mangalivre\.blog\/manga\/([^\/"]+)\/)" class="manga-card-link">[\s\S]*?<h3 class="manga-card-title">([\s\S]*?)<\/h3>/g;
      let m;
      while ((m = re.exec(html))) {
        const title = text(m[3]);
        if (!title || seen.has(m[2])) continue;
        seen.add(m[2]);
        out.push({ id: m[2], title, url: m[1], source: 'manga-livre-blog', language: 'pt', aliases: [] });
      }
      return out;
    });
  }

  function getChapters(ctx, series) {
    return need(ctx, 'fetchText')(checked(series, SERIES, 'series')).then(function (html) {
      const out = [], seen = new Set();
      const re = /<a href="(https:\/\/mangalivre\.blog\/capitulo\/([^\/"]+)\/)" class="chapter-link">[\s\S]*?<span class="chapter-number">([\s\S]*?)<\/span>/g;
      let m;
      while ((m = re.exec(html))) {
        const title = text(m[3]);
        // Half chapters read "Capítulo 129: Capítulo 129.5"; the last number is the real one.
        const numbers = title.match(/cap[ií]tulo\s+\d+(?:\.\d+)?/gi) || [];
        const number = String(numbers[numbers.length - 1] || title).match(/\d+(?:\.\d+)?/);
        if (!title || seen.has(m[2])) continue;
        seen.add(m[2]);
        out.push({
          id: m[2], title, number: number ? Number(number[0]) : null,
          url: m[1], source: 'manga-livre-blog', language: 'pt'
        });
      }
      // The site has also served this list in short pages. Never pass a partial list off as complete.
      const total = html.match(/data-total-chapters="(\d+)"/);
      if (total && out.length < Number(total[1])) throw new Error('Manga Livre Blog chapter list is incomplete');
      return out.sort(byNumber);
    });
  }

  function getPages(ctx, chapter) {
    const url = checked(chapter, CHAPTER, 'chapter');
    return need(ctx, 'fetchText')(url).then(function (html) {
      const out = [];
      const re = /<div class="chapter-image-container"[^>]*>\s*<img src="(https:\/\/[^"]+)"/g;
      let m;
      while ((m = re.exec(html))) out.push({ index: out.length, url: m[1].replace(/&amp;/g, '&'), referer: url });
      return out;
    });
  }

  return Object.freeze({
    id: 'manga-livre-blog', name: 'Manga Livre Blog', language: 'pt', baseUrl: BASE,
    searchSeries, getChapters, getPages
  });
});
