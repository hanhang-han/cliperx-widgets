import test from 'node:test';
import assert from 'node:assert/strict';
import { mkdtemp, readFile, writeFile, rm } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import path from 'node:path';
import { execFileSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';
import { loadProject, pack, validateAppearance, validateAssets, validateImage } from '../lib/protocol.mjs';
import { stageDevelopment } from '../lib/development.mjs';
const cli = fileURLToPath(new URL('../bin/widget.mjs', import.meta.url));
const png = 'data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+jRZkAAAAASUVORK5CYII=';

test('appearance rejects unsupported rendering and remote or malformed images', () => {
  assert.throws(() => validateAppearance({ css: 'body{}' }));
  assert.throws(() => validateAppearance({ layout: 'html' }));
  assert.throws(() => validateAppearance({ color: 'red' }));
  assert.throws(() => validateAppearance({ background: 'image' }));
  assert.throws(() => validateImage('https://example.com/picture.png'));
  assert.throws(() => validateImage('data:image/png;base64,' + Buffer.from('<script>alert(1)</script>').toString('base64')));
  assert.throws(() => validateImage(png + '\n'));
  assert(validateImage(png).length > 0);
});

test('asset references must resolve and cannot escape the package namespace', () => {
  const manifest = { apiVersion: 6, appearance: { iconImage: 'asset:logo' } };
  validateAssets(manifest, { logo: png });
  assert.throws(() => validateAssets(manifest, {}), /Missing/);
  assert.throws(() => validateAssets(manifest, { '../logo': png }));
  assert.throws(() => validateAssets({ apiVersion: 5 }, { logo: png }));
  const jpeg = 'data:image/jpeg;base64,' + Buffer.concat([Buffer.from([255,216,255]), Buffer.alloc(524280)]).toString('base64');
  assert.throws(() => validateAssets({ apiVersion: 6 }, { a: jpeg, b: jpeg, c: jpeg }), /Combined/);
});

test('image assets survive packaging and development; updates replace stale assets', async () => {
  const root = await mkdtemp(path.join(tmpdir(), 'cliperx-appearance-'));
  try {
    const source = path.join(root, 'source');
    execFileSync(process.execPath, [cli, 'create', source, '--template', 'info', '--styled', '--id', 'com.tests.appearance']);
    const pngFile = path.join(root, 'logo.png');
    await writeFile(pngFile, validateImage(png));
    execFileSync(process.execPath, [cli, 'asset', source, '--file', pngFile, '--name', 'logo']);
    const file = path.join(source, 'manifest.json');
    const manifest = JSON.parse(await readFile(file));
    manifest.appearance.iconImage = 'asset:logo';
    await writeFile(file, JSON.stringify(manifest));
    const built = await pack(source, path.join(root, 'dist'));
    assert.equal(JSON.parse(await readFile(built.file)).assets.logo, png);
    const first = await stageDevelopment(source, { root });
    assert.equal((await loadProject(first.source)).assets.logo, png);
    const before = JSON.parse(await readFile(path.join(root, 'Development/.requests', first.requestID + '.json'))).sha256;
    manifest.appearance = { font: 'serif', layout: 'centered' };
    await writeFile(file, JSON.stringify(manifest));
    await rm(path.join(source, 'assets.json'));
    const next = await stageDevelopment(source, { root });
    assert.equal((await loadProject(next.source)).assets, undefined);
    const after = JSON.parse(await readFile(path.join(root, 'Development/.requests', next.requestID + '.json'))).sha256;
    assert.notEqual(before, after);
    assert.equal(next.id, first.id);
    assert.equal(JSON.parse(await readFile(path.join(source, 'workshop.json'))).minAppVersion, '4.0.17');
  } finally { await rm(root, { recursive: true, force: true }); }
});
