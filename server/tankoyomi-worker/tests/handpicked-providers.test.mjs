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
  assert.deepEqual(enabled('es'), ['zonatmo', 'mangaoni', 'niadd']);
  assert.deepEqual(enabled('pt'), ['manga-livre-blog', 'taiyo', 'manga-online', 'manga-night']);
  assert.deepEqual(enabled('it'), ['mangaworld']);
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
