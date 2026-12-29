import test from 'node:test';
import assert from 'node:assert/strict';
import { createWorker } from '../src/worker.mjs';
import { manifest, providers } from '../src/index.js';

// Trimmed copies of the markup each site serves, answered without the network.
function site(routes) {
  const seen = [];
  const worker = createWorker({ manifest, providers, fetchImpl: async (input, init) => {
    const request = input instanceof Request ? input : new Request(input, init);
    seen.push({ url: request.url, method: request.method, body: request.method === 'POST' ? await request.text() : '' });
    const hit = Object.keys(routes).find(key => request.url === key);
    return hit ? new Response(routes[hit], { status: 200 }) : new Response('missing', { status: 404 });
  } });
  const call = async (provider, method, body) => {
    const response = await worker.fetch(new Request(`https://worker.example/v1/${provider}/${method}`, {
      method: 'POST', headers: { 'content-type': 'application/json' }, body: JSON.stringify(body)
    }));
    const payload = await response.json();
    if (!response.ok) throw new Error(payload.error);
    return payload.result;
  };
  return { call, seen };
}
const enabled = code => manifest.languages.find(row => row.code === code).providers
  .filter(row => row.enabled !== false).sort((a, b) => a.priority - b.priority).map(row => row.id);

test('working sources come before the unreliable ones, and Italian is offered', () => {
  assert.deepEqual(enabled('es'), ['zonatmo', 'mangaoni', 'niadd', 'mangadex']);
  assert.deepEqual(enabled('pt'), ['manga-livre-blog', 'taiyo', 'manga-online', 'manga-night', 'mangadex']);
  assert.deepEqual(enabled('it'), ['mangaworld', 'mangadex']);
});

test('MangaOni reads manga and manhwa, skips novels, and unpacks its page list', async () => {
  const packed = Buffer.from('https://cdn.example/solo/9/||["1.webp?up=1","2.webp?up=1"]||').toString('base64');
  const { call } = site({
    'https://manga-oni.com/buscar?q=Solo%20Leveling&p=1': `
      <a href="https://manga-oni.com/manhwa/solo-leveling-alt/" class="x"><div><img alt="Solo Leveling"></div></a>
      <div><a href="https://manga-oni.com/manhwa/solo-leveling-alt/" class="y">Solo Leveling</a></div>
      <div><a href="https://manga-oni.com/novela/solo-leveling-novela/" class="y">Solo Leveling (Novela)</a></div>
      <div><a href="https://manga-oni.com/manga/ace/" class="y">Ace&#039;s Story</a></div>`,
    'https://manga-oni.com/manhwa/solo-leveling-alt/': `
      <a href="https://manga-oni.com/lector/solo-leveling-alt/310126/cascada/"><span data-num="2.5"></span><h3>Capítulo 2.5 </h3></a>
      <a href="https://manga-oni.com/lector/solo-leveling-alt/9/" class=""><span data-num="1"></span><h3>Capítulo 1  — Inicio</h3></a>`,
    'https://manga-oni.com/lector/solo-leveling-alt/9/': `<script>var unicap = '${packed}';</script>`
  });
  const rows = await call('es/mangaoni', 'searchSeries', { query: 'Solo Leveling' });
  assert.deepEqual(rows.map(row => row.title), ['Solo Leveling', "Ace's Story"]);
  const chapters = await call('es/mangaoni', 'getChapters', { series: rows[0] });
  assert.deepEqual(chapters.map(row => [row.number, row.title]), [[1, 'Capítulo 1 — Inicio'], [2.5, 'Capítulo 2.5']]);
  assert.equal(chapters[1].url, 'https://manga-oni.com/lector/solo-leveling-alt/310126/');
  const pages = await call('es/mangaoni', 'getPages', { chapter: chapters[0] });
  assert.deepEqual(pages.map(page => page.url), ['https://cdn.example/solo/9/1.webp?up=1', 'https://cdn.example/solo/9/2.webp?up=1']);
  assert.equal(pages[0].referer, chapters[0].url);
});

test('LectorTMO searches with the public form value printed on its own page', async () => {
  const { call, seen } = site({
    'https://lectortmo.vip/manga/': '<script>const MnArchive = { ajax: "x", nonce: "abc123" };</script>',
    'https://lectortmo.vip/wp-admin/admin-ajax.php': JSON.stringify({ success: true, data: { html: `
      <a href="https://lectortmo.vip/manga/one-piece-s6/" class="block"><div><h3 class="manga-title"><svg></svg>
      One Piece   </h3></div></a>` } }),
    'https://lectortmo.vip/manga/one-piece-s6/': `
      <a href="https://lectortmo.vip/manga-chapter/one-piece-cap-002/"
         class="chapter-card flex"><span class="text-sm">2</span><span class="font-bold text-sm">Capítulo 2</span></a>
      <a href="https://lectortmo.vip/manga-chapter/one-piece-cap-000-1/"
         class="chapter-card flex"><span class="text-sm">0.1</span><span class="font-bold text-sm">Capítulo 0.1</span></a>`,
    'https://lectortmo.vip/manga-chapter/one-piece-cap-002/': `
      <img src="https://ads.example/top.gif"><main id="reader-strip" class="reader-strip">
      <img src="https://cdn.example/holder.gif" data-src="https://cdn.example/1.webp"><img src="https://cdn.example/2.webp">
      </main><img src="https://ads.example/end.gif">`
  });
  const rows = await call('es/lectortmo', 'searchSeries', { query: 'One Piece' });
  assert.deepEqual(rows.map(row => [row.id, row.title]), [['one-piece-s6', 'One Piece']]);
  assert.match(seen[1].body, /nonce=abc123/);
  assert.match(seen[1].body, /search=One%20Piece/);
  const chapters = await call('es/lectortmo', 'getChapters', { series: rows[0] });
  assert.deepEqual(chapters.map(row => row.number), [0.1, 2]);
  const pages = await call('es/lectortmo', 'getPages', { chapter: chapters[1] });
  assert.deepEqual(pages.map(page => page.url), ['https://cdn.example/1.webp', 'https://cdn.example/2.webp']);
});

test('MangaWorld reads page-by-page and long-strip chapter links', async () => {
  const { call } = site({
    'https://www.mangaworld.me/archive?keyword=Solo%20Leveling': `
      <h3 class="card-title"><a href="https://www.mangaworld.me/manga/1738/solo-leveling" title="Solo Leveling">Solo Leveling</a></h3>`,
    'https://www.mangaworld.me/manga/1738/solo-leveling': `
      <a class="ch" href="https://www.mangaworld.me/manga/1738/solo-leveling/read/bb2?style=list" title="x"><span class="ch-label"><span class="ch-name">Capitolo 02</span></span></a>
      <a class="ch" href="https://www.mangaworld.me/manga/1738/solo-leveling/read/aa1" title="x"><span class="ch-label"><span class="ch-name">Capitolo 01.5</span></span></a>`,
    'https://www.mangaworld.me/manga/1738/solo-leveling/read/bb2?style=list':
      '<img class="logo" src="https://cdn.example/logo.png"><img class="reader-page" src="https://cdn.example/1.png" alt="1">'
  });
  const rows = await call('it/mangaworld', 'searchSeries', { query: 'Solo Leveling' });
  const chapters = await call('it/mangaworld', 'getChapters', { series: rows[0] });
  assert.deepEqual(chapters.map(row => row.number), [1.5, 2]);
  const pages = await call('it/mangaworld', 'getPages', { chapter: chapters[1] });
  assert.deepEqual(pages.map(page => page.url), ['https://cdn.example/1.png']);
});

test('Manga Livre Blog keeps half chapters apart and refuses a partial list', async () => {
  const item = (slug, label) => `<a href="https://mangalivre.blog/capitulo/${slug}/" class="chapter-link">
    <span class="chapter-number"> ${label} </span></a>`;
  const { call } = site({
    'https://mangalivre.blog/?s=Jujutsu%20Kaisen': `<a href="https://mangalivre.blog/manga/jujutsu-kaisen/" class="manga-card-link">
      <h3 class="manga-card-title">Jujutsu Kaisen</h3></a>`,
    'https://mangalivre.blog/manga/jujutsu-kaisen/': item('j-129-5', 'Capítulo 129: Capítulo 129.5') + item('j-129', 'Capítulo 129: Capítulo 129'),
    'https://mangalivre.blog/manga/partial/': `<div data-total-chapters="40">${item('p-1', 'Capítulo 1')}</div>`,
    'https://mangalivre.blog/capitulo/j-129/': `<div class="chapter-image-container" id="page-1">
      <img src="https://cdn.example/1.webp" alt="1"></div><img class="mjs-modal-gif" src="https://ads.example/x.gif">`
  });
  const rows = await call('pt/manga-livre-blog', 'searchSeries', { query: 'Jujutsu Kaisen' });
  const chapters = await call('pt/manga-livre-blog', 'getChapters', { series: rows[0] });
  assert.deepEqual(chapters.map(row => row.number), [129, 129.5]);
  const pages = await call('pt/manga-livre-blog', 'getPages', { chapter: chapters[0] });
  assert.deepEqual(pages.map(page => page.url), ['https://cdn.example/1.webp']);
  await assert.rejects(call('pt/manga-livre-blog', 'getChapters', { series: { url: 'https://mangalivre.blog/manga/partial/' } }), /incomplete/);
});

test('MangaSkai filters novels, preserves fractions, and uses the ordered reader URLs', async () => {
  const base = 'https://mangaskai.com/wp/';
  const { call } = site({
    [base + 'oeuvres']: JSON.stringify({ types: ['manga', 'webnovel'], s: [
      [1, 'Dandadan', 'dandadan', '', '', 0], [2, 'Dandadan Novel', 'novel', '', '', 1]
    ] }),
    [base + 'fiche/dandadan']: JSON.stringify({ s: { slug: 'dandadan', chapitres: [
      { slug: 'chapitre-2', nom: 'Chapitre 2' }, { slug: 'chapitre-1-5', nom: 'Chapitre 1.5' },
      { slug: 'chapitre-1', nom: 'Chapitre 1', ext: 'https://publisher.example' }
    ] } }),
    [base + 'chapitre/dandadan/chapitre-1-5']: JSON.stringify({
      serie: { slug: 'dandadan' }, chapitre: { slug: 'chapitre-1-5' },
      pages: [{ u: '/p/a.webp' }, { u: '/p/b.webp' }]
    })
  });
  const matches = await call('fr/mangaskai', 'searchSeries', { query: 'Dan Da Dan' });
  assert.equal(matches.length, 1);
  const rows = await call('fr/mangaskai', 'getChapters', { series: matches[0] });
  assert.deepEqual(rows.map(c => c.number), [1.5, 2]);
  const pages = await call('fr/mangaskai', 'getPages', { chapter: rows[0] });
  assert.equal(pages[1].url, 'https://mangaskai.com/p/b.webp');
});

test('Toonmori preserves signed query strings and skips no listed page across a filename gap', async () => {
  const url = 'https://toonmori.com/manga/sakamoto-days/';
  const { call } = site({
    'https://toonmori.com/?s=Sakamoto%20Days': '<a class="tm-card-main" href="' + url + '"><h3>Sakamoto Days — ซากาโมโตะ เดยส์</h3></a>',
    [url]: '<a class="tm-ep" href="' + url + 'ep-284/" data-number="284"></a>',
    [url + 'ep-284/']: [2, 4].map(i => '<div class="tm-page" data-tm-protected-page><img src="https://img.example/' + i + '.png?t=test&#038;sig=demo"></div>').join('')
  });
  const [series] = await call('th/toonmori', 'searchSeries', { query: 'Sakamoto Days' });
  assert.equal(series.title, 'Sakamoto Days');
  const [chapter] = await call('th/toonmori', 'getChapters', { series });
  assert.equal(chapter.number, 284);
  const pages = await call('th/toonmori', 'getPages', { chapter });
  assert.deepEqual(pages[1], { index: 1, url: 'https://img.example/4.png?t=test&sig=demo', referer: 'https://toonmori.com/' });
});

test('MangaDex is last for every language, filters external and wrong-language chapters and pages the feed', async () => {
  for (const { code } of manifest.languages) {
    assert.equal(enabled(code).at(-1), 'mangadex');
    assert.equal(providers[code + '/mangadex'].language, code);
  }
  const id = '00000000-0000-0000-0000-000000000000';
  const chapter = (n, lang, num, externalUrl = null) => ({
    id: id.slice(0, -1) + n, attributes: { translatedLanguage: lang, chapter: num, pages: 8, externalUrl }
  });
  const worker = createWorker({ manifest, providers, fetchImpl: async (input, init) => {
    const u = new URL(input);
    assert.match(init.headers.get('user-agent'), /^Colosseum-Tankoyomi/);
    assert.deepEqual(u.searchParams.getAll('translatedLanguage[]'), ['es', 'es-la']);
    const data = u.searchParams.get('offset') === '0'
      ? [chapter(1, 'es-la', '9'), chapter(2, 'en', '1'), chapter(3, 'es', '3', 'https://example.org')]
      : [chapter(4, 'es', '9'), chapter(5, 'es', '2.5')];
    return Response.json({ total: 5, data });
  } });
  const res = await worker.fetch(new Request('https://worker.example/v1/es/mangadex/getChapters', {
    method: 'POST', headers: { 'content-type': 'application/json' }, body: JSON.stringify({ series: { id } })
  }));
  const data = await res.json();
  assert.deepEqual(data.result.map(row => row.number), [2.5, 9]);
  assert.equal(data.result[1].id, id.slice(0, -1) + '4');
});

test('MangaDex matches alternate titles and supplies the reader origin for full-quality pages', async () => {
  const id = '11111111-1111-1111-1111-111111111111';
  const { call } = site({
    'https://api.mangadex.org/manga?limit=32&title=Kimetsu%20no%20Yaiba&availableTranslatedLanguage[]=it':
      JSON.stringify({ data: [{ id, attributes: { title: { en: 'Demon Slayer' }, altTitles: [{ 'ja-ro': 'Kimetsu no Yaiba' }] } }] }),
    ['https://api.mangadex.org/at-home/server/' + id]: JSON.stringify({
      baseUrl: 'https://node.mangadex.network', chapter: { hash: 'ab12', data: ['1.jpg'], dataSaver: ['small.jpg'] }
    })
  });
  const [series] = await call('it/mangadex', 'searchSeries', { query: 'Kimetsu no Yaiba' });
  assert.equal(series.title, 'Kimetsu no Yaiba');
  assert.deepEqual(await call('it/mangadex', 'getPages', { chapter: { id } }), [
    { index: 0, url: 'https://node.mangadex.network/data/ab12/1.jpg', referer: 'https://mangadex.org/' }
  ]);
  await assert.rejects(call('it/mangadex', 'getPages', { chapter: { id: '../search' } }), /Invalid MangaDex/);
});
