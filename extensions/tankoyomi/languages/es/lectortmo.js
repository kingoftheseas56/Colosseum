(function (root, factory) {
  const provider = factory();
  if (typeof module === 'object' && module.exports) module.exports = provider;
  else root.TankoyomiProvider = provider;
})(typeof globalThis !== 'undefined' ? globalThis : this, function () {
  'use strict';

  const BASE = 'https://lectortmo.vip';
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
    if (!pattern.test(url)) throw new Error(`LectorTMO ${kind} URL is invalid`);
    return url;
  };
  const SERIES = /^https:\/\/lectortmo\.vip\/manga\/[^\/\s"'<>]+\/$/;
  const CHAPTER = /^https:\/\/lectortmo\.vip\/manga-chapter\/[^\/\s"'<>]+\/$/;

  function searchSeries(ctx, query) {
    const fetchText = need(ctx, 'fetchText');
    return fetchText(`${BASE}/manga/`).then(function (html) {
      const nonce = html.match(/MnArchive\s*=\s*\{[\s\S]{0,600}?nonce:\s*"(\w+)"/);
      if (!nonce) throw new Error('LectorTMO search is unavailable');
      const form = { action: 'mn_archive_filter', nonce: nonce[1], paged: 1, search: query, orderby: 'views',
        media_type: '', genre: '', demographic: '', status: '' };
      return need(ctx, 'fetchJson')(`${BASE}/wp-admin/admin-ajax.php`, {
        method: 'POST',
        headers: { 'content-type': 'application/x-www-form-urlencoded', 'x-requested-with': 'XMLHttpRequest' },
        body: Object.keys(form).map(key => `${key}=${encodeURIComponent(form[key])}`).join('&')
      });
    }).then(function (reply) {
      const html = String(reply && reply.data && reply.data.html || '');
      const out = [], seen = new Set();
      const re = /<a href="(https:\/\/lectortmo\.vip\/manga\/([^\/"]+)\/)"[^>]*>[\s\S]*?<h3 class="manga-title">([\s\S]*?)<\/h3>/g;
      let m;
      while ((m = re.exec(html))) {
        const title = text(m[3]);
        if (!title || seen.has(m[2])) continue;
        seen.add(m[2]);
        out.push({ id: m[2], title, url: m[1], source: 'lectortmo', language: 'es', aliases: [] });
      }
      return out;
    });
  }

  function getChapters(ctx, series) {
    return need(ctx, 'fetchText')(checked(series, SERIES, 'series')).then(function (html) {
      const out = [], seen = new Set();
      const re = /<a href="(https:\/\/lectortmo\.vip\/manga-chapter\/([^\/"]+)\/)"\s+class="chapter-card[^>]*>([\s\S]*?)<\/a>/g;
      let m;
      while ((m = re.exec(html))) {
        const title = text((m[3].match(/<span class="font-bold[^>]*>([\s\S]*?)<\/span>/) || [])[1]);
        const number = title.match(/\d+(?:\.\d+)?/);
        if (!title || seen.has(m[2])) continue;
        seen.add(m[2]);
        out.push({
          id: m[2], title, number: number ? Number(number[0]) : null,
          url: m[1], source: 'lectortmo', language: 'es'
        });
      }
      return out.sort(byNumber);
    });
  }

  function getPages(ctx, chapter) {
    const url = checked(chapter, CHAPTER, 'chapter');
    return need(ctx, 'fetchText')(url).then(function (html) {
      const strip = html.match(/<main\b[^>]*\bid="reader-strip"[^>]*>([\s\S]*?)<\/main>/);
      const out = [];
      for (const image of (strip ? strip[1].match(/<img\b[^>]*>/g) || [] : [])) {
        const source = image.match(/\sdata-src="(https:\/\/[^"]+)"/) || image.match(/\ssrc="(https:\/\/[^"]+)"/);
        if (source) out.push({ index: out.length, url: source[1].replace(/&amp;/g, '&'), referer: url });
      }
      return out;
    });
  }

  return Object.freeze({
    id: 'lectortmo', name: 'LectorTMO', language: 'es', baseUrl: BASE,
    searchSeries, getChapters, getPages
  });
});
