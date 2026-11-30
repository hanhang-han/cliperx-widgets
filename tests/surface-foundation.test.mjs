import test from 'node:test';
import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import { validateManifest, validateSurface, validateResult } from '../lib/contract.mjs';

const fixtures = JSON.parse(await readFile(new URL('./contract-fixtures.json', import.meta.url), 'utf8'));
for (const fixture of fixtures.surfaces) {
  test(`API16 shared surface: ${fixture.name}`, () => {
    if (fixture.valid) validateSurface(fixture.surface, fixture.apiVersion);
    else assert.throws(() => validateSurface(fixture.surface, fixture.apiVersion));
  });
}

const manifest = validateManifest({ id: 'com.example.surface-foundation', name: 'Surface Foundation', version: '1.0.0', apiVersion: 16,
  author: 'Example', description: 'Native surface appearance and input submission', license: 'MIT', symbol: 'square',
  sizes: ['wide'], refreshSeconds: 3600, presentation: { card: 'standard', workspace: 'app' }, permissions: {} });

test('background media references require the same explicit image permission as content images', () => {
  const surface = { id: 'root', kind: 'column', children: [
    { id: 'panel', kind: 'column', background: { kind: 'image', image: 'media:00000000-0000-0000-0000-000000000000' } }
  ] };
  const result = { view: { title: 'Surface', value: 'Ready', surface }, state: {}, effects: [] };
  assert.throws(() => validateResult(result, manifest), /imageImport/);
  for (const permission of ['imageImport', 'fileAccess']) validateResult(result, { ...manifest, permissions: { [permission]: true } });
  surface.children[0].background.image = 'asset:scene';
  validateResult(result, manifest);
});

test('background and typography validators reject invalid runtime values before rendering', () => {
  const surface = { id: 'root', kind: 'column', background: { kind: 'solid', color: '#F3EAD9' } };
  for (const background of [
    { ...surface.background, opacity: NaN }, { ...surface.background, opacity: Infinity },
    { ...surface.background, opacity: true }, { ...surface.background, color: '#123' },
    { ...surface.background, foreground: 'white' }, { kind: 'image', image: 'https://example.com/photo.png' }
  ]) assert.throws(() => validateSurface({ ...surface, background }, 16));
  for (const fontDesign of ['custom-font.ttf', 1, true]) assert.throws(() => validateSurface({ ...surface, fontDesign }, 16));
});

test('API15 widgets retain their plain surfaces and cannot silently consume API16 features', () => {
  const plain = { id: 'root', kind: 'column', children: [{ id: 'title', kind: 'text', text: 'Existing surface' }] };
  const result = { view: { title: 'Surface', value: 'Ready', surface: plain }, state: { note: 'preserved' }, effects: [] };
  validateResult(result, { ...manifest, apiVersion: 15 });
  for (const patch of [
    { background: { kind: 'solid', color: '#F3EAD9' } }, { fontDesign: 'rounded' },
    { kind: 'input', label: 'New item', event: 'edit', submitEvent: 'addItem' }
  ]) {
    const surface = { ...plain, children: [{ ...plain.children[0], ...patch }] };
    assert.throws(() => validateResult({ ...result, view: { ...result.view, surface } }, { ...manifest, apiVersion: 15 }), /API 16/);
  }
});
