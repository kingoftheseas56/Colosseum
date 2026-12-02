
const fs = require('node:fs');
const path = require('node:path');
const { createHash } = require('node:crypto');
const { documents, readModule } = require('./export_universe_content.cjs');

const root = path.resolve(__dirname, '..');
const universeRoot = 'assets/universes';
const imageExtension = /\.(avif|bmp|gif|ico|jpe?g|png|svg|webp)$/i;
const catalogueKeys = ['id', 'provider', 'ratingSource', 'malId', 'appleId', 'seriesId',
  'requestedSeason', 'requestedVolumeNumber', 'workId', 'recordingId', 'browseId',
  'videoId', 'youtubeMusicBrowseId', 'youtubeVideoId', 'gcdId', 'catalogueUrl'];
const imageFields = new Set(['cover', 'coverUrl', 'shelfCover', 'art', 'poster', 'spine',
  'thumb', 'wallpaper', 'backdrop', 'portrait', 'posterSource', 'fallbackSource',
  'badgeSource', 'image', 'mark', 'firstFront', 'lastFront', 'firstBack', 'lastBack',
  'banner', 'logo', 'wordmark', 'emblem', 'env', 'badge', 'creditsBackdrop']);

function filesUnder(directory) {
  const files = [];
  for (const entry of fs.readdirSync(directory, { withFileTypes: true })) {
    const name = path.join(directory, entry.name);
    if (entry.isDirectory()) files.push(...filesUnder(name));
    else if (entry.isFile()) files.push(name);
  }
  return files;
}

function sha256(bytes) {
  return createHash('sha256').update(bytes).digest('hex');
}

function sourceUrl(value) {
  if (typeof value !== 'string') return '';
  try {
    const url = new URL(value);
    if (url.protocol !== 'https:' || url.username || url.password) return '';
    if ([...url.searchParams.keys()].some(key => /^(?:token|key|auth|signature|sig)$/i.test(key))) return '';
    return url.href;
  } catch {
    return '';
  }
}

function localKey(value, defaultDirectory = '') {
  if (typeof value !== 'string' || !imageExtension.test(value) || /^[a-z][a-z\d+.-]*:/i.test(value))
    return '';
  const relative = value.replace(/^(?:\.\.\/|\.\/)+/, '');
  if (relative.includes('\\') || relative.split('/').some(part => !part || part === '.' || part === '..'))
    return '';
  if (relative.startsWith('assets/')) return relative;
  if (/^(?:anime|literary|saga)\//.test(relative)) return universeRoot + '/' + relative;
  return defaultDirectory ? defaultDirectory + '/' + relative : '';
}

function sourceEntries(rootPath, files) {
  const sources = new Map();
  for (const file of files.filter(filename => path.basename(filename) === 'art-sources.json')) {
    const folder = path.relative(rootPath, path.dirname(file)).split(path.sep).join('/');
    const evidence = path.relative(rootPath, file).split(path.sep).join('/');
    const records = JSON.parse(fs.readFileSync(file, 'utf8'));
    for (const [name, record] of Object.entries(records)) {
      let assetPath = localKey(name, folder);
      if (!assetPath) continue;
      const raw = typeof record === 'string' ? { source: record } : record;
      const urls = [...new Set([sourceUrl(raw?.url), sourceUrl(raw?.source)].filter(Boolean))];
      if (!urls.length) continue;
      sources.set(assetPath, { evidence, urls, providerId: raw.providerId ?? undefined, recordedSha256: raw.sha256 });
    }
  }
  return sources;
}

function identityFor(entry, inherited) {
  const identity = {};
  for (const key of catalogueKeys) {
    if (['string', 'number'].includes(typeof entry[key]) && entry[key] !== '') identity[key] = entry[key];
  }
  // A volume row intentionally omits the work identity carried by its manga parent.
  if (Number.isInteger(entry.number) && inherited.malId) {
    identity.malId ??= inherited.malId;
    identity.requestedVolumeNumber ??= entry.number;
  }
  return identity;
}

function collectReferences(documentsBySource) {
  const references = new Map();
  const external = [];
  const blanks = [];

  function add(key, location) {
    if (!references.has(key)) references.set(key, []);
    references.get(key).push(location);
  }

  function walk(value, source, route, directory, inheritedManga = {}, inheritedWorld = '') {
    if (Array.isArray(value)) {
      value.forEach((entry, index) => walk(entry, source, route.concat(index), directory, inheritedManga, inheritedWorld));
      return;
    }
    if (!value || typeof value !== 'object') return;

    const identity = identityFor(value, inheritedManga);
    const title = value.title || value.t || '';
    let world = inheritedWorld;
    if (route.length === 2) {
      if (['profiles', 'worlds', 'shelfOverlays'].includes(route[0])) world = route[1];
      else if (['universes', 'archive'].includes(route[0]) && value.name) world = value.name;
    }
    const location = field => ({ source, fieldPath: route.concat(field).join('.'), title, role: field,
      identity, ...(world ? { world } : {}) });

    for (const [field, entry] of Object.entries(value)) {
      if (typeof entry !== 'string') {
        walk(entry, source, route.concat(field), directory, !identity.requestedVolumeNumber && identity.malId
          ? identity : inheritedManga, world);
        continue;
      }
      const key = localKey(entry, directory);
      if (key) add(key, location(field));
      else if (imageFields.has(field) && sourceUrl(entry))
        external.push({ ...location(field), url: sourceUrl(entry) });
    }

    if (value.medium && value.cover === '' && !value.coverUrl && Object.keys(identity).length)
      blanks.push(location('cover'));

    // The literary template constructs this sequence at runtime from the series count.
    if (value.medium === 'manga' && identity.malId && Number.isInteger(value.volumeCount)
      && !Array.isArray(value.volumes)) {
      for (let number = 2; number <= value.volumeCount; ++number) {
        blanks.push({ ...location('volumeCover'), identity: { ...identity, requestedVolumeNumber: number } });
      }
    }
  }

  for (const { source, value, directory = '', world = '' } of documentsBySource)
    walk(value, source, [], directory, {}, world);

  return { references, external, blanks, add };
}

function installedDocuments() {
  const imports = Object.fromEntries([
    ['Avatar', 'AvatarUniverseData.js'], ['DCAU', 'DCAUStandardData.js'],
    ['StarWars', 'StarWarsStandardData.js'], ['StarTrek', 'StarTrekUniverseData.js'],
    ['Witcher', 'WitcherUniverseData.js']
  ].map(([key, source]) => [key, readModule(source)]));
  const tributeWorld = source => {
    if (source.startsWith('tribute-one-piece-') || source === 'universe-one-piece') return 'One Piece';
    if (source === 'tribute-dcau' || source === 'universe-dcau') return 'DC Animated Universe';
    if (source === 'tribute-star-wars' || source === 'universe-star-wars') return 'Star Wars';
    return '';
  };
  return [
    ...Object.entries(documents()).map(([source, value]) => ({ source, value, world: tributeWorld(source) })),
    { source: 'AnimeUniverseData.js', value: readModule('AnimeUniverseData.js') },
    { source: 'LiteraryUniverseData.js', value: readModule('LiteraryUniverseData.js', imports) },
    { source: 'UniverseInformationData.js', value: readModule('UniverseInformationData.js') },
    { source: 'WizardingWorldData.js', value: readModule('WizardingWorldData.js'),
      directory: universeRoot + '/wizarding-world', world: 'Harry Potter' }
  ];
}

function collectLiteralReferences(rootPath, add) {
  const files = filesUnder(path.join(rootPath, 'qml')).filter(file => /\.(?:qml|js)$/.test(file));
  const pattern = /(["'])(?:(?:\.\.\/)+)?(assets\/universes\/[^"'\\\r\n]+)\1/g;
  for (const file of files) {
    const source = path.relative(rootPath, file).split(path.sep).join('/');
    const code = fs.readFileSync(file, 'utf8');
    for (const entry of code.matchAll(pattern)) {
      const key = localKey(entry[2]);
      if (!key) continue;
      const line = code.slice(0, entry.index).split('\n').length;
      add(key, { source, line, role: 'literal', identity: {} });
    }
  }
}

function verifyMapping(asset, primary, publication, rootPath) {
  if (!publication) return { status: 'unstaged' };
  if (!asset) return { status: 'unmapped' };
  if (!/^\/assets\/content\/[a-f\d]{64}\.[a-z\d]+$/.test(asset.path)
    || !asset.path.includes(asset.sha256))
    return { status: 'invalid-path' };

  const original = fs.readFileSync(path.join(rootPath, primary));
  if (original.length !== asset.sourceBytes || sha256(original) !== asset.sourceSha256)
    return { status: 'source-mismatch' };

  const candidateFile = path.join(publication, asset.path);
  if (!fs.existsSync(candidateFile)) return { status: 'missing-delivery' };
  const candidate = fs.readFileSync(candidateFile);
  if (candidate.length !== asset.bytes || sha256(candidate) !== asset.sha256)
    return { status: 'delivery-mismatch' };
  return { status: 'verified', path: asset.path, bytes: candidate.length };
}

function publicationDelta(publication, baseline) {
  if (!publication || !baseline) return null;
  const keys = folder => filesUnder(folder).map(file => path.relative(folder, file).split(path.sep).join('/'));
  const existing = new Set(keys(baseline));
  const addedArtwork = keys(publication).filter(
    key => key.startsWith('assets/content/') && !existing.has(key));
  return {
    baselineFiles: existing.size,
    addedImmutableArtwork: addedArtwork.length,
    combinedFileFloor: existing.size + addedArtwork.length,
    combinedHeadroomCeiling: 20000 - existing.size - addedArtwork.length
  };
}

function inventory(publication = '', rootPath = root, sourceDocuments = installedDocuments(), baseline = '') {
  const nativeFiles = filesUnder(path.join(rootPath, universeRoot));
  const sources = sourceEntries(rootPath, nativeFiles);
  const data = collectReferences(sourceDocuments);
  collectLiteralReferences(rootPath, data.add);

  const packImages = nativeFiles.filter(file => imageExtension.test(file)).map(file =>
    path.relative(rootPath, file).split(path.sep).join('/'));
  const imageKeys = new Set(packImages.concat([...data.references.keys()].filter(file =>
    file.startsWith(universeRoot + '/'))));
  const manifest = publication
    ? JSON.parse(fs.readFileSync(path.join(publication, 'internal/content/manifest.json'), 'utf8'))
    : null;
  const assets = {};
  for (const file of [...imageKeys].sort()) {
    const filename = path.join(rootPath, file);
    const exists = fs.existsSync(filename) && fs.statSync(filename).isFile();
    assets[file] = {
      referencedBy: data.references.get(file) || [],
      provenance: sources.get(file),
      bytes: exists ? fs.statSync(filename).size : null,
      hosted: exists ? verifyMapping(manifest?.assets[file], file, publication, rootPath) : { status: 'missing-original' }
    };
  }

  const hostedStatus = {};
  for (const item of Object.values(assets))
    hostedStatus[item.hosted.status] = (hostedStatus[item.hosted.status] || 0) + 1;
  const publicationFiles = publication ? filesUnder(publication).length : null;
  return {
    schemaVersion: 1,
    summary: {
      packageImages: packImages.length,
      assets: Object.keys(assets).length,
      provenance: Object.values(assets).filter(item => item.provenance).length,
      externalReferences: data.external.length,
      blankCoverFields: data.blanks.length,
      hostedStatus,
      publicationFiles,
      publicationDelta: publicationDelta(publication, baseline),
      staticAssetHeadroom: publicationFiles === null ? null : 20000 - publicationFiles
    },
    assets,
    externalReferences: data.external,
    blankCoverFields: data.blanks
  };
}

function artworkCoverage(report, stage) {
  const manifest = JSON.parse(fs.readFileSync(path.join(stage, 'manifest.json'), 'utf8'));
  if (manifest.schemaVersion !== 1) throw new Error('Unsupported artwork publication');
  const verified = new Map();
  const check = mapping => {
    if (!mapping || !/^\/assets\/content\/[a-f\d]{64}\.[a-z\d]+$/.test(mapping.path)
      || path.posix.parse(mapping.path).name !== mapping.sha256) return false;
    if (!verified.has(mapping.path)) {
      const filename = path.join(stage, mapping.path);
      const bytes = fs.existsSync(filename) && fs.readFileSync(filename);
      verified.set(mapping.path, bytes ? { bytes: bytes.length, sha256: sha256(bytes) } : {});
    }
    const actual = verified.get(mapping.path);
    return actual.bytes === mapping.bytes && actual.sha256 === mapping.sha256;
  };
  const blankKey = row => {
    const identity = row.identity || {};
    if (identity.malId && identity.requestedVolumeNumber)
      return universeRoot + '/catalogue/mal/' + identity.malId + '/volume-' + identity.requestedVolumeNumber + '.jpg';
    const apple = identity.appleId || (identity.ratingSource === 'Apple Books' ? identity.id : '');
    if (apple) return universeRoot + '/catalogue/apple-books/' + apple + '.jpg';
    if (identity.ratingSource === 'Cinemeta' && !identity.requestedSeason && /^tt\d{7,}$/.test(identity.id))
      return universeRoot + '/catalogue/cinemeta/' + identity.id + '.jpg';
    const post = /^gc:posts:(\d+)$/.exec(identity.id);
    if (post) return universeRoot + '/catalogue/getcomics/posts-' + post[1] + '.jpg';
    const series = /^gcd:(\d+)$/.exec(identity.id);
    if (series && identity.catalogueUrl === 'https://www.comics.org/series/' + series[1] + '/')
      return universeRoot + '/catalogue/gcd/series-' + series[1] + '.jpg';
    return '';
  };
  const grouped = new Set(Object.values(manifest.groups).flat());
  const unresolvedPackage = Object.keys(report.assets).filter(key => !check(manifest.assets[key])
    || report.assets[key].hosted.status !== 'verified'
    || report.assets[key].hosted.path !== manifest.assets[key].path);
  const unresolvedExternal = report.externalReferences.filter(row => !check(manifest.external[row.url]));
  const unresolvedBlank = report.blankCoverFields.filter(row => !check(manifest.assets[blankKey(row)]));
  const ungroupedPackage = Object.keys(report.assets).filter(key => !grouped.has(key));
  const ungroupedReferenced = ungroupedPackage.filter(key => report.assets[key].referencedBy.length);
  const files = filesUnder(stage).length;
  return { revision: manifest.revision, files, staticAssetHeadroom: 20000 - files,
    unresolvedPackage, unresolvedExternal, unresolvedBlank, ungroupedPackage, ungroupedReferenced };
}

if (require.main === module) {
  const args = process.argv.slice(2);
  const baselineIndex = args.indexOf('--baseline');
  const artworkIndex = args.indexOf('--artwork-stage');
  const [publication] = args.filter((arg, index) => !arg.startsWith('--')
    && !(baselineIndex >= 0 && index === baselineIndex + 1)
    && !(artworkIndex >= 0 && index === artworkIndex + 1));
  const baseline = baselineIndex >= 0 ? args[baselineIndex + 1] : '';
  const artworkStage = artworkIndex >= 0 ? args[artworkIndex + 1] : '';
  if (baselineIndex >= 0 && (!publication || !baseline || baseline.startsWith('--')))
    throw new Error('--baseline needs both publication and baseline directories');
  if (artworkIndex >= 0 && (!publication || !artworkStage || artworkStage.startsWith('--')))
    throw new Error('--artwork-stage needs both publication and staged Worker directories');
  const requireComplete = args.includes('--require-complete');
  if (requireComplete && (!publication || !artworkStage))
    throw new Error('--require-complete needs both publication and staged Worker directories');
  const report = inventory(publication, root, installedDocuments(), baseline);
  if (artworkStage) report.artworkCoverage = artworkCoverage(report, artworkStage);
  console.log(JSON.stringify(report, null, 2));
  const coverage = report.artworkCoverage;
  if (requireComplete && (coverage.unresolvedPackage.length || coverage.unresolvedExternal.length
    || coverage.unresolvedBlank.length || coverage.ungroupedReferenced.length || coverage.staticAssetHeadroom < 0))
    process.exitCode = 1;
}

module.exports = { artworkCoverage, collectReferences, inventory, localKey, publicationDelta, verifyMapping };
