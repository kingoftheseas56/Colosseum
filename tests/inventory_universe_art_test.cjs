
const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { createHash } = require('node:crypto');
const { test } = require('node:test');
const { artworkCoverage, inventory, localKey } = require('../scripts/inventory_universe_art.cjs');

function hash(bytes) {
  return createHash('sha256').update(bytes).digest('hex');
}

test('normalizes artwork paths without accepting traversal or remote URLs', () => {
  assert.equal(localKey('../assets/universes/story/atlas.png'), 'assets/universes/story/atlas.png');
  assert.equal(localKey('literary/story/volume.jpg'), 'assets/universes/literary/story/volume.jpg');
  assert.equal(localKey('cover.jpg', 'assets/universes/story'), 'assets/universes/story/cover.jpg');
  assert.equal(localKey('../assets/universes/../cover.jpg'), '');
  assert.equal(localKey('https://example.test/cover.jpg'), '');
});

test('verifies source and delivery bytes and identifies missing exact-volume artwork', t => {
  const root = fs.mkdtempSync(path.join(os.tmpdir(), 'universe-art-'));
  t.after(() => fs.rmSync(root, { recursive: true, force: true }));
  const stage = path.join(root, 'publication');
  const baseline = path.join(root, 'baseline');
  const asset = 'assets/universes/literary/story/vol-1.jpg';
  const external = 'https://example.test/documentary.png';
  const volumeTwo = 'assets/universes/catalogue/mal/651/volume-2.jpg';
  const original = Buffer.from('test original');
  const delivered = Buffer.from('test delivery');
  const route = '/assets/content/' + hash(delivered) + '.webp';
  const routeOnDisk = path.join(stage, route);
  const mapping = { path: route, sha256: hash(delivered), bytes: delivered.length,
    sourceSha256: hash(original), sourceBytes: original.length };
  for (const dir of ['qml', 'assets/universes/literary/story', 'publication/internal/content',
    'publication/assets/content', 'baseline/assets/content'])
    fs.mkdirSync(path.join(root, dir), { recursive: true });
  fs.writeFileSync(path.join(root, asset), original);
  fs.writeFileSync(path.join(root, 'qml/Test.qml'), 'Image { source: "../assets/universes/literary/story/vol-1.jpg" }');
  fs.writeFileSync(path.join(root, 'assets/universes/literary/story/art-sources.json'), JSON.stringify({
    'vol-1.jpg': { url: 'https://example.test/exact-1.jpg', sha256: hash(original) }
  }));
  fs.writeFileSync(path.join(stage, 'internal/content/manifest.json'), JSON.stringify({
    assets: { [asset]: mapping }
  }));
  fs.writeFileSync(path.join(baseline, 'assets/content/already-published.webp'), 'old delivery');
  fs.writeFileSync(routeOnDisk, delivered);

  const data = [{ source: 'Profile', value: [
    { medium: 'manga', malId: 651, volumeCount: 2, cover: 'literary/story/vol-1.jpg' },
    { medium: 'screen', id: 'tt1828167', banner: external },
    { medium: 'comics', id: 'gc:posts:123', cover: '' },
    { medium: 'comics', id: 'gcd:456', catalogueUrl: 'https://www.comics.org/series/456/', cover: '' },
    { medium: 'comics', id: 'gcd:789', gcdId: 456, catalogueUrl: 'https://www.comics.org/issue/789/', cover: '' }
  ]}];
  const check = () => inventory(stage, root, data, baseline);
  const report = check();
  assert.deepEqual(report.summary.hostedStatus, { verified: 1 });
  assert.equal(report.summary.publicationDelta.combinedFileFloor, 2);
  assert.equal(report.assets[asset].referencedBy.length, 2);
  assert.deepEqual(report.assets[asset].provenance.urls, ['https://example.test/exact-1.jpg']);
  assert.deepEqual(report.blankCoverFields[0].identity, { malId: 651, requestedVolumeNumber: 2 });
  assert.equal(report.externalReferences[0].role, 'banner');
  const manifest = path.join(stage, 'manifest.json');
  const index = { schemaVersion: 1, assets: { [asset]: mapping },
    external: { [external]: mapping }, groups: { Story: [asset, external] } };
  fs.writeFileSync(manifest, JSON.stringify(index));
  assert.equal(artworkCoverage(report, stage).unresolvedBlank.length, 4);
  for (const key of [volumeTwo, 'assets/universes/catalogue/getcomics/posts-123.jpg',
    'assets/universes/catalogue/gcd/series-456.jpg']) {
    index.assets[key] = mapping;
    index.groups.Story.push(key);
  }
  fs.writeFileSync(manifest, JSON.stringify(index));
  const coverage = artworkCoverage(report, stage);
  assert.deepEqual(coverage.unresolvedPackage, []);
  assert.deepEqual(coverage.unresolvedBlank.map(row => row.identity.id), ['gcd:789']);
  assert.deepEqual(coverage.unresolvedExternal, []);
  fs.writeFileSync(routeOnDisk, Buffer.alloc(delivered.length));
  assert.deepEqual(artworkCoverage(report, stage).unresolvedPackage, [asset]);
  assert.deepEqual(check().summary.hostedStatus, { 'delivery-mismatch': 1 });
  fs.writeFileSync(path.join(root, asset), Buffer.alloc(original.length));
  assert.deepEqual(check().summary.hostedStatus, { 'source-mismatch': 1 });
});
