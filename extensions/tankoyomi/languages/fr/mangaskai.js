(function (root, factory) {
  const provider = factory();
  if (typeof module === 'object' && module.exports) module.exports = provider;
  else root.TankoyomiProvider = provider;
})(globalThis, function () {
  'use strict';
  const baseUrl = 'https://mangaskai.com';
  const source = 'mangaskai', language = 'fr';
  const slug = value => /^[a-z0-9][a-z0-9_-]*$/i.test(value || '');
  const fold = value => value.normalize('NFD').replace(/[\u0300-\u036f]/g, '')
    .toLowerCase().replace(/[^\p{L}\p{N}]/gu, '');

  function searchSeries(ctx, query) {
    const term = fold(query);
    return ctx.fetchJson(baseUrl + '/wp/oeuvres').then(data => {
      const matches = [];
      for (const [, title, id, , , type] of data.s) {
        if (!slug(id) || !term || !fold(title).includes(term)
            || !['manga', 'manhwa', 'manhua'].includes(data.types[type])) continue;
        matches.push({ id, title, source, language, url: baseUrl + '/' + data.types[type] + '/' + id + '/' });
      }
      return matches;
    });
  }

  function getChapters(ctx, series) {
    if (!slug(series.id)) throw new Error('Invalid MangaSkai series');
    return ctx.fetchJson(baseUrl + '/wp/fiche/' + series.id).then(({ s }) => {
      if (s.slug !== series.id) throw new Error('Unexpected MangaSkai series');
      const seen = new Set(), rows = [];
      for (const ch of s.chapitres) {
        if (ch.ext || !slug(ch.slug) || seen.has(ch.slug)) continue;
        seen.add(ch.slug);
        const match = ch.nom.match(/chapitre\s+(\d+(?:[.,]\d+)?)/i);
        const id = series.id + '/' + ch.slug;
        rows.push({ id, title: ch.nom, number: match ? Number(match[1].replace(',', '.')) : null,
          url: baseUrl + '/wp/chapitre/' + id, source, language });
      }
      return rows.sort((a, b) => (a.number ?? Infinity) - (b.number ?? Infinity));
    });
  }

  function getPages(ctx, chapter) {
    const parts = String(chapter.id).split('/');
    if (parts.length !== 2 || !parts.every(slug)) throw new Error('Invalid MangaSkai chapter');
    return ctx.fetchJson(baseUrl + '/wp/chapitre/' + chapter.id).then(data => {
      if (data.serie.slug !== parts[0] || data.chapitre.slug !== parts[1])
        throw new Error('Unexpected MangaSkai chapter');
      return data.pages.map(({ u }, index) => {
        if (!/^\/p\//.test(u)) throw new Error('Invalid MangaSkai page');
        return { index, url: baseUrl + u, referer: baseUrl + '/' };
      });
    });
  }
  return { id: source, name: 'MangaSkai', language, baseUrl, searchSeries, getChapters, getPages };
});
