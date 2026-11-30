import test from 'node:test';
import assert from 'node:assert/strict';
import { mkdtemp, readFile, rm } from 'node:fs/promises';
import os from 'node:os';
import path from 'node:path';
import { loadProject, defaultContext, preview, pack } from '../lib/protocol.mjs';

const examples = new URL('../examples/', import.meta.url);
const project = name => new URL(name + '/', examples).pathname;
const gallery = await loadProject(project('foundation-gallery'));
const pet = await loadProject(project('foundation-pet'));
const list = await loadProject(project('foundation-list'));
const event = (pkg, state, id, value = '', origin = 'action') => preview(pkg, defaultContext(pkg.manifest, { state }), null, { id, value, origin });

test('foundation gallery preserves package-owned scenery, appearance and independent state through pack round trips', async () => {
  const first = preview(gallery, defaultContext(gallery.manifest));
  assert.equal(first.view.surface.background.kind, 'gradient');
  assert.equal(first.view.surface.children.find(node => node.id === 'scene').background.image, 'asset:landscape');
  assert.equal(gallery.manifest.appearance.font, 'serif');
  let current = event(gallery, {}, 'choosePalette', 'forest');
  assert.equal(current.state.schemaVersion, 1);
  assert.equal(current.state.palette, 'forest');
  for (let index = 0; index < 3; index += 1) current = event(gallery, current.state, 'visit');
  assert.equal(current.state.visits, 3);
  const legacy = event(gallery, { theme: 'forest', visits: 7 }, 'visit');
  assert.equal(legacy.state.palette, 'forest');
  assert.equal(legacy.state.visits, 8);
  assert.equal(preview(gallery, defaultContext(gallery.manifest)).view.value, '暖沙');
  await roundTrip('foundation-gallery', current.state);
});

test('foundation pet uses an original bounded atlas and persists action-only interaction and sleep state', async () => {
  const atlas = Buffer.from(pet.assets.cat.split(',')[1], 'base64');
  assert.equal(atlas.subarray(1, 4).toString(), 'PNG');
  assert.equal(atlas.readUInt32BE(16), 128);
  assert.equal(atlas.readUInt32BE(20), 32);
  const scene = state => preview(pet, defaultContext(pet.manifest, { state })).view.surface.children.find(node => node.id === 'pet');
  assert.equal(scene({}).imageSequence.loop, true);
  let current = event(pet, { petCount: 2 }, 'pet');
  assert.equal(current.state.schemaVersion, 1);
  assert.equal(current.state.pets, 3);
  current = event(pet, current.state, 'toggleSleep');
  assert.equal(current.state.asleep, true);
  assert.equal(scene(current.state).imageSequence.frames.length, 1);
  assert.equal(scene(current.state).imageSequence.loop, false);
  const asleep = event(pet, current.state, 'pet', '', 'input');
  assert.equal(asleep.state.pets, 3);
  assert.equal(asleep.state.asleep, true);
  current = event(pet, current.state, 'pet');
  assert.equal(current.state.pets, 4);
  assert.equal(current.state.asleep, false);
  assert.equal(preview(pet, defaultContext(pet.manifest)).view.subtitle, '点一下，打个招呼');
  await roundTrip('foundation-pet', current.state);
});

test('foundation list commits edits before submit, keeps stable IDs and preserves input when full', async () => {
  const initial = preview(list, defaultContext(list.manifest));
  const input = initial.view.surface.children.find(node => node.id === 'draft');
  assert.equal(input.submitEvent, 'addItem');
  assert.equal(initial.view.surface.children.find(node => node.id === 'items').items.length, 0);
  let current = event(list, {}, 'editDraft', '  第一件小事  ', 'input');
  assert.equal(current.state.items.length, 0);
  current = event(list, current.state, 'addItem');
  assert.deepEqual(current.state.items, [{ id: 'task_1', title: '第一件小事', done: false }]);
  assert.equal(current.state.draft, '');
  const repeatedSubmit = event(list, current.state, 'addItem');
  assert.equal(repeatedSubmit.state.items.length, 1);
  assert.match(repeatedSubmit.state.error, /先输入/);
  current = event(list, current.state, 'editDraft', '第二件小事', 'input');
  current = event(list, current.state, 'addItem');
  assert.equal(current.state.items[1].id, 'task_2');
  current = event(list, current.state, 'selectItem', 'task_1');
  current = event(list, current.state, 'toggleSelected');
  assert.equal(current.state.items[0].done, true);
  assert.equal(current.view.value, '1 项');
  const legacy = event(list, { todos: ['旧的事项'] }, 'editDraft', '新增', 'input');
  assert.equal(legacy.state.schemaVersion, 1);
  assert.equal(legacy.state.items[0].title, '旧的事项');
  const fullState = { items: Array.from({ length: 100 }, (_, index) => ({ id: 'old_' + index, title: '记录 ' + index, done: false })), draft: '保留我的输入' };
  const full = event(list, fullState, 'addItem');
  assert.equal(full.state.items.length, 100);
  assert.equal(full.state.draft, '保留我的输入');
  assert.match(full.state.error, /输入已保留/);
  await roundTrip('foundation-list', current.state);
});

async function roundTrip(name, state) {
  const folder = await mkdtemp(path.join(os.tmpdir(), 'cliperx-foundation-pack-'));
  try {
    const output = await pack(project(name), folder);
    const saved = JSON.parse(await readFile(output.file, 'utf8'));
    const original = await loadProject(project(name));
    assert.equal(saved.script, original.script);
    assert.deepEqual(saved.assets, original.assets);
    const restoredState = JSON.parse(JSON.stringify(state));
    const restored = preview(saved, defaultContext(saved.manifest, { state: restoredState }));
    assert.deepEqual(restored.state, restoredState);
    assert.deepEqual(restored.view, preview(original, defaultContext(original.manifest, { state })).view);
    assert.deepEqual(restored.effects, []);
  } finally {
    await rm(folder, { recursive: true, force: true });
  }
}
