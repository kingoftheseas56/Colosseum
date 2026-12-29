// One immutable instance per Tankoyomi language. Do not take the language from a request.
module.exports = function mangaDex(language) {
  const baseUrl = 'https://api.mangadex.org';
  const source = 'mangadex';
  const tags = language === 'pt' ? ['pt-br'] : language === 'es' ? ['es', 'es-la'] : [language];
  const uuid = /^[a-f0-9]{8}-(?:[a-f0-9]{4}-){3}[a-f0-9]{12}$/i;
  const filter = key => tags.map(tag => '&' + key + '[]=' + tag).join('');

  async function searchSeries(ctx, query) {
    const response = await ctx.fetchJson(baseUrl + '/manga?limit=32&title=' +
      encodeURIComponent(query) + filter('availableTranslatedLanguage'));
    return response.data.map(({ id, attributes: a }) => {
      const titles = [a.title, ...(a.altTitles || [])].flatMap(t => Object.values(t));
      const title = titles.find(t => t.toLowerCase() === query.toLowerCase()) || titles[0];
      return { id, title, url: 'https://mangadex.org/title/' + id, source, language };
    });
  }

  async function getChapters(ctx, series) {
    if (!uuid.test(series.id)) throw new Error('Invalid MangaDex series');
    const rows = new Map();
    let offset = 0;
    do {
      const page = await ctx.fetchJson(baseUrl + '/manga/' + series.id +
        '/feed?limit=500&offset=' + offset + '&order[chapter]=asc' + filter('translatedLanguage'));
      for (const { id, attributes: a } of page.data) {
        if (!uuid.test(id) || !tags.includes(a.translatedLanguage) || !a.pages || a.externalUrl) continue;
        const number = /^\d+(?:\.\d+)?$/.test(a.chapter) ? Number(a.chapter) : null;
        // Keep distinct volumes and unnumbered specials. Prefer the configured
        // regional variant, then a stable release ID for duplicate scans.
        const key = number == null ? id : (a.volume || '') + ':' + number;
        const old = rows.get(key);
        const rank = tags.indexOf(a.translatedLanguage);
        if (old && (old.rank < rank || (old.rank === rank && old.row.id <= id))) continue;
        const title = [a.chapter, a.title].filter(Boolean).join(' — ') || 'Oneshot';
        rows.set(key, { rank, row: { id, number, title, url: 'https://mangadex.org/chapter/' + id,
          source, language } });
      }
      offset += page.data.length;
      if (offset >= page.total) break;
      if (!page.data.length || offset >= 10000) throw new Error('Incomplete MangaDex feed');
    } while (true);
    return Array.from(rows.values(), item => item.row)
      .sort((a, b) => (a.number ?? Infinity) - (b.number ?? Infinity));
  }

  async function getPages(ctx, chapter) {
    if (!uuid.test(chapter.id)) throw new Error('Invalid MangaDex chapter');
    const home = await ctx.fetchJson(baseUrl + '/at-home/server/' + chapter.id);
    if (!/^https:\/\/(?:[a-z0-9-]+\.)*mangadex\.(?:network|org)$/i.test(home.baseUrl)
        || !/^[a-f0-9]+$/i.test(home.chapter.hash)) throw new Error('Invalid MangaDex image server');
    return home.chapter.data.map((name, index) => ({
      index, url: home.baseUrl + '/data/' + home.chapter.hash + '/' + encodeURIComponent(name),
      referer: 'https://mangadex.org/'
    }));
  }
  return Object.freeze({ id: source, name: 'MangaDex', language, baseUrl, searchSeries, getChapters, getPages });
};
