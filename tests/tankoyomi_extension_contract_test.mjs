import fs from 'node:fs';
import vm from 'node:vm';

const root = 'extensions/tankoyomi';
const manifestPath = `${root}/manifest.json`;
let failures = 0;
const check = (ok, msg) => {
  console.log(`${ok ? '  ok  ' : '  FAIL'} ${msg}`);
  if (!ok) failures++;
};

check(fs.existsSync(manifestPath), 'Tankoyomi manifest exists');
check(fs.existsSync(`${root}/tankoyomi.js`), 'Tankoyomi router exists');

let manifest = {};
if (fs.existsSync(manifestPath)) {
  manifest = JSON.parse(fs.readFileSync(manifestPath, 'utf8'));
}

check(manifest.id === 'colosseum.well.tankoyomi', 'stable extension id');
check(manifest.defaultLanguage === 'en', 'English is the default language');
check(manifest.fallbackPolicy === 'same-language-only', 'never silently crosses languages');
const languages = manifest.languages || [];
check(languages.map(x => x.code).join(',') === 'en,es,pt,fr,it,th', 'language order is English, Spanish, Portuguese, French, Italian, then Thai');
check(languages.map(x => x.label).join('|') === 'English|Espa\u00f1ol|Portugu\u00eas (Brasil)|Fran\u00e7ais|Italiano|ไทย',
  'language labels preserve their intended UTF-8 text');

const en = languages.find(x => x.code === 'en') || {};
const es = languages.find(x => x.code === 'es') || {};
const pt = languages.find(x => x.code === 'pt') || {};
const fr = languages.find(x => x.code === 'fr') || {};
check((en.providers || []).map(x => x.id).join(',') === 'weebcentral,mangadex',
  'English routes to WeebCentral then MangaDex');
check((es.providers || []).map(x => x.id).join(',') === 'zonatmo,mangaoni,lectortmo,niadd,mangasin,mangadex',
  'Spanish inventory keeps the open Spanish sources before the MangaSin addon');
check((es.providers || []).filter(x => x.enabled === false).map(x => x.id).join(',') === 'lectortmo,mangasin',
  'LectorTMO and MangaSin remain disabled by default until user opt-in');
check(!(es.providers || []).some(x => x.id === 'lectorxd'),
  'LectorXD stays parked outside the Spanish production inventory');
check((pt.providers || []).map(x => x.id).join(',') === 'manga-livre-blog,taiyo,manga-online,manga-night,mangadex',
  'Portuguese keeps Manga Livre Blog first and MangaDex last');
check((pt.providers || []).find(x => x.id === 'taiyo')?.name === 'Taiy\u014d', 'Taiyo display name preserves its intended UTF-8 text');
check((fr.providers || []).map(x => x.id).join(',') === 'mangaskai,sushiscan-fr,lelscan-vf,lelmanga,mangamoins,mangadex',
  'French keeps the existing providers between MangaSkai and MangaDex');

function loadScript(file) {
  const sandbox = { module: { exports: {} }, exports: {}, globalThis: {} };
  const src = fs.readFileSync(`${root}/${file}`, 'utf8');
  vm.runInNewContext(src, sandbox, { filename: file });
  return typeof sandbox.module.exports === 'function' || Object.keys(sandbox.module.exports).length
    ? sandbox.module.exports
    : sandbox.globalThis.TankoyomiProvider || sandbox.globalThis.Tankoyomi;
}

for (const language of languages) {
  for (const declared of language.providers || []) {
    check(fs.existsSync(`${root}/${declared.entry}`), `${declared.id} provider script exists`);
    if (!fs.existsSync(`${root}/${declared.entry}`)) continue;
    const script = loadScript(declared.entry);
    const provider = typeof script === 'function' ? script(language.code) : script;
    check(provider.id === declared.id, `${declared.id} id matches manifest`);
    check(provider.language === language.code, `${declared.id} stays inside ${language.code}`);
    for (const fn of ['searchSeries', 'getChapters', 'getPages']) {
      check(typeof provider[fn] === 'function', `${declared.id} exposes ${fn}()`);
    }
  }
}

if (fs.existsSync(`${root}/tankoyomi.js`)) {
  const router = loadScript('tankoyomi.js');
  check(typeof router.providersForLanguage === 'function', 'router exposes providersForLanguage()');
  check(typeof router.resolveLanguage === 'function', 'router exposes resolveLanguage()');
  check(router.resolveLanguage(manifest, 'es') === 'es', 'router accepts installed Spanish');
  check(router.normalizeLanguage('PT_br') === 'pt-br', 'router normalization preserves the complete regional tag');
  check(router.resolveLanguage(manifest, 'pt-BR') === 'pt', 'pt-BR resolves through the manifest alias to stable pt');
  check(router.resolveLanguage(manifest, 'fr-FR') === 'fr', 'fr-FR resolves through unique base-language matching');
  check(router.providersForLanguage(manifest, 'fr').map(x => x.id).join(',') === 'mangaskai,sushiscan-fr,lelscan-vf,lelmanga,mangamoins,mangadex',
    'router preserves French provider priority');
  check(router.resolveLanguage(manifest, 'de') === null, 'explicit unsupported language resolves to nothing');
  check(router.resolveLanguage(manifest, 'xx-XX') === null, 'unknown regional language resolves to nothing');
  check(router.providersForLanguage(manifest, 'de').length === 0, 'unsupported language never crosses to English providers');
  check(router.providersForLanguage(manifest, 'es').map(x => x.id).join(',') === 'zonatmo,mangaoni,niadd,mangadex',
    'normal Spanish ladder preserves enabled-provider priority');
  check(router.providerEntry(manifest, 'es', 'mangasin') === null,
    'disabled MangaSin does not enter the normal provider ladder before user opt-in');
  check(router.providersForLanguage(manifest, 'pt-BR').map(x => x.id).join(',') === 'manga-livre-blog,taiyo,manga-online,manga-night,mangadex',
    'router preserves Portuguese provider priority');
}

if (failures) process.exit(1);
console.log('\nPASS â€” Tankoyomi language/provider contract');
