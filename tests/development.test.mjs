import test from 'node:test';
import assert from 'node:assert/strict';
import { mkdtemp, readFile, writeFile, rm, symlink, mkdir } from 'node:fs/promises';
import os from 'node:os';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { execFileSync } from 'node:child_process';
import { loadProject, pack, validateManifest, validateMetadata, preview, defaultContext } from '../lib/protocol.mjs';
import { stageDevelopment, checkProject, setupSkill } from '../lib/development.mjs';
const cli = fileURLToPath(new URL('../bin/widget.mjs', import.meta.url));
const fixtures = JSON.parse(await readFile(new URL('./contract-fixtures.json', import.meta.url)));
for (const fixture of fixtures.manifests) test(`manifest parity: ${fixture.name}`, () => {
  if (fixture.valid) validateManifest(fixture.manifest);
  else assert.throws(() => validateManifest(fixture.manifest));
});
for (const fixture of fixtures.metadata) test(`metadata parity: ${fixture.name}`, () => {
  if (fixture.valid) validateMetadata(fixture.value);
  else assert.throws(() => validateMetadata(fixture.value));
});
test('a local tool is checked, staged atomically and identified by a verifiable request', async () => {
  const root = await mkdtemp(path.join(os.tmpdir(), 'cliperx-dev-test-'));
  try {
    const source = path.join(root, 'source');
    execFileSync(process.execPath, [cli, 'create', source, '--template', 'tool', '--id', 'com.author.text-tool']);
    const checked = await checkProject(source, { settings: { text: 'hello', uppercase: 'true' } });
    assert.equal(checked.result.view.blocks[0].text, 'HELLO');
    assert.equal(checked.actions[0].effects[0].value, 'HELLO');
    const staged = await stageDevelopment(source, { root });
    assert.equal(staged.status, 'staged');
    const request = JSON.parse(await readFile(path.join(root, 'Development/.requests', staged.requestID + '.json')));
    assert.equal(request.id, 'com.author.text-tool');
    assert.match(request.sha256, /^[a-f0-9]{64}$/);
    assert.equal((await loadProject(staged.source)).manifest.id, request.id);
    await writeFile(path.join(source, 'widget.js'), 'const unused = 1;');
    await assert.rejects(loadProject(source), /Missing defineWidget/);
    await assert.rejects(pack(source, path.join(root, 'dist')), /Missing defineWidget/);
  } finally { await rm(root, { recursive: true, force: true }); }
});
test('native declarations stage without a JavaScript file; skill setup is repeatable', async () => {
  const root = await mkdtemp(path.join(os.tmpdir(), 'cliperx-native-dev-'));
  try {
    const source = path.join(root, 'native');
    execFileSync(process.execPath, [cli, 'create', source, '--template', 'native-metric', '--id', 'com.author.clock']);
    const staged = await stageDevelopment(source, { root });
    assert.equal((await loadProject(staged.source)).script, '');
    assert.equal((await setupSkill('all', { home: root })).installed.length, 2);
    assert.equal((await setupSkill('all', { home: root })).installed.length, 2);
  } finally { await rm(root, { recursive: true, force: true }); }
});
test('standardized blocks and action groups enforce API and shape limits', () => {
  const manifest = validateManifest(fixtures.manifests[0].manifest);
  const context = defaultContext(manifest);
  const script = `defineWidget({ render() { return { title:'Tool',value:'Ready',blocks:[{type:'table',columns:['A','B'],rows:[['1','2']]}],actions:[{id:'reset',title:'Reset',group:'Controls'}] }; } });`;
  assert.equal(preview({manifest,script},context).view.blocks.length,1);
  assert.throws(() => preview({manifest:{...manifest,apiVersion:4},script},context), /API 5/);
  assert.throws(() => preview({manifest,script:script.replace("['1','2']", "['1']")},context), /table/);
});

test('text-only standard cards receive a visual warning; appearance cards do not', async () => {
  const root = await mkdtemp(path.join(os.tmpdir(), 'cliperx-visual-test-'));
  try {
    const textSource = path.join(root, 'text-only');
    await mkdir(textSource);
    await writeFile(path.join(textSource, 'manifest.json'), JSON.stringify({
      id: 'com.test.text-only', name: 'Text Only', version: '1.0.0', apiVersion: 1,
      author: 'test', description: 'text only', license: 'MIT', symbol: 'text',
      sizes: ['small'], refreshSeconds: 60, permissions: {}
    }));
    await writeFile(path.join(textSource, 'widget.js'), "defineWidget({ render() { return { title: 'T', value: '1' }; } });");
    const text = await checkProject(textSource);
    assert.equal(text.warnings.length, 1);
    assert.match(text.warnings[0], /视觉底线/);

    const visualSource = path.join(root, 'visual');
    await mkdir(visualSource);
    await writeFile(path.join(visualSource, 'manifest.json'), JSON.stringify({
      id: 'com.test.visual', name: 'Visual', version: '1.0.0', apiVersion: 6,
      author: 'test', description: 'appearance card', license: 'MIT', symbol: 'gauge.medium',
      sizes: ['small'], refreshSeconds: 60, permissions: {},
      appearance: { layout: 'value', animation: 'numeric' }
    }));
    await writeFile(path.join(visualSource, 'widget.js'), "defineWidget({ render() { return { title: 'V', value: '1' }; } });");
    const visual = await checkProject(visualSource);
    assert.deepEqual(visual.warnings, []);
  } finally { await rm(root, { recursive: true, force: true }); }
});
