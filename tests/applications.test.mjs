import test from 'node:test';
import assert from 'node:assert/strict';
import vm from 'node:vm';
import { readFile, writeFile, mkdir, mkdtemp, rm, cp, symlink } from 'node:fs/promises';
import { execFileSync } from 'node:child_process';
import os from 'node:os';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { validateManifest, validatePackage, validateWebFiles, validateApplicationRequest, validateResult, applicationMethodCapabilities } from '../lib/contract.mjs';
import { loadProject, pack, defaultContext, preview, digest } from '../lib/protocol.mjs';
import { stageDevelopment } from '../lib/development.mjs';

const sdk = fileURLToPath(new URL('../', import.meta.url));
const cli = path.join(sdk, 'bin/widget.mjs');
const fixtures = JSON.parse(await readFile(new URL('./contract-fixtures.json', import.meta.url)));
const client = await readFile(new URL('../lib/application.js', import.meta.url), 'utf8');
const manifest = fixtures.manifests.find(item => item.name === 'api18-native').manifest;
for (const fixture of fixtures.applicationPackages) test('API18 package: ' + fixture.name, () => {
  if (fixture.valid) validatePackage(fixture.package); else assert.throws(() => validatePackage(fixture.package));
});
for (const fixture of fixtures.applicationRequests) test('API18 request: ' + fixture.name, () => {
  if (fixture.valid) validateApplicationRequest(fixture.request, fixture.manifest);
  else assert.throws(() => validateApplicationRequest(fixture.request, fixture.manifest));
});
for (const fixture of fixtures.applicationInvocations) test('API18 native invocation: ' + fixture.name, () => {
  const output = { view: { title: 'App', value: 'test' }, state: {}, effects: fixture.effects };
  const check = () => validateResult(output, validateManifest(fixture.manifest), fixture.userAction ? 'action' : null, fixture.event);
  if (fixture.valid) check(); else assert.throws(check);
});
test('Web text quotas count UTF-8 and retain a distinct API18 package limit', () => {
  validateApplicationRequest({ id: 'slash-case', method: 'state.set', params: { value: { text: '/'.repeat(600000) } } }, manifest);
  const m = { ...manifest, application: { runtime: 'web', entry: 'index.html', capabilities: [] } };
  const source = 'x'.repeat(524288);
  validateWebFiles(m, { 'index.html': source, 'a.js': source, 'b.css': source, 'c.svg': source });
  assert.throws(() => validateWebFiles(m, { 'index.html': source + 'x' }), /512 KiB/);
  assert.throws(() => validateWebFiles(m, { 'index.html': source, 'a.js': source, 'b.css': source, 'c.svg': source, 'd.json': 'x' }), /2 MiB/);
  assert.throws(() => validateWebFiles(m, { 'index.html': '猫'.repeat(200000) }), /512 KiB/);
  assert.throws(() => validateWebFiles(m, { 'index.html': '\ud800' }), /UTF-8/);
  const pkg = { formatVersion: 1, manifest, script: 'defineWidget({render(){return {title:"App",value:"test"}}});', futureField: 'x'.repeat(2200000) };
  validatePackage(pkg);
  assert.throws(() => validatePackage({ ...pkg, manifest: { ...manifest, apiVersion: 17, application: undefined } }));
  assert.throws(() => validatePackage({ ...pkg, futureField: 'x'.repeat(6291456) }), /size/);
});

async function temporary(run) {
  const root = await mkdtemp(path.join(os.tmpdir(), 'cliperx-applications-'));
  try { return await run(root); } finally { await rm(root, { recursive: true, force: true }); }
}
test('the Web template loads text resources, stages their bytes into source identity, and packages deterministically', async () => temporary(async root => {
  const source = path.join(root, 'source');
  execFileSync(process.execPath, [cli, 'create', source, '--template', 'web-app', '--id', 'com.test.web-application', '--name', '便笺']);
  const pkg = await loadProject(source);
  assert.equal(pkg.manifest.application.entry, 'index.html');
  assert(Object.hasOwn(pkg.webFiles, 'app.js'));
  assert.equal(pkg.manifest.id, 'com.test.web-application');
  assert.equal(pkg.manifest.name, '便笺');
  assert.deepEqual(pkg.manifest.application.capabilities, ['state']);
  assert.equal(pkg.manifest.presentation.popoverWidth, 420);
  assert.equal(pkg.manifest.presentation.popoverHeight, 320);
  assert.deepEqual(pkg.manifest.permissions.network, []);
  assert.deepEqual(Object.keys(pkg.webFiles).sort(), ['app.js', 'index.html', 'styles.css']);
  assert(!/<(?:aside|header|nav|h1)\b|class="(?:shell|card)"|id="(?:nav-back|route-label|connection|usage|close)"/.test(pkg.webFiles['index.html']));
  assert(Number(pkg.webFiles['styles.css'].match(/--host-controls-width:\s*(\d+)px/)[1]) >= 100);
  assert(Number(pkg.webFiles['styles.css'].match(/--host-controls-height:\s*(\d+)px/)[1]) >= 44);
  assert.equal(preview(pkg, defaultContext(pkg.manifest)).view.title, '便笺');
  const first = await pack(source, path.join(root, 'packages'));
  const second = await pack(source, path.join(root, 'again'));
  assert.equal(first.sha256, second.sha256);
  assert.deepEqual(JSON.parse(await readFile(first.file)).webFiles, { ...pkg.webFiles });
  const staged = await stageDevelopment(source, { root });
  const request = JSON.parse(await readFile(path.join(root, 'Development/.requests', staged.requestID + '.json')));
  const manifestBytes = await readFile(path.join(staged.source, 'manifest.json'));
  const script = await readFile(path.join(staged.source, 'widget.js'));
  const web = await readFile(path.join(staged.source, 'webFiles.json'));
  assert.equal(request.sha256, digest(Buffer.concat([manifestBytes, Buffer.from([0]), script, Buffer.from([0]), web])));
  const modified = JSON.parse(web); modified['app.js'] += '\n// edited';
  assert.notEqual(request.sha256, digest(Buffer.concat([manifestBytes, Buffer.from([0]), script, Buffer.from([0]), Buffer.from(JSON.stringify(modified))])));
}));

const starterSource = await readFile(new URL('../examples/web-starter/web/app.js', import.meta.url), 'utf8');
function deferred() {
  let resolve, reject;
  const promise = new Promise((yes, no) => { resolve = yes; reject = no; });
  return { promise, resolve, reject };
}
async function settleStarter() { for (let index = 0; index < 8; index++) await Promise.resolve(); }
function starter({ get, set, available = true }) {
  const events = new Map();
  const nodes = Object.fromEntries(['note-form','draft','status','save','retry'].map(id => [id, {
    value: '', textContent: '', dataset: {}, disabled: false, hidden: false, listeners: new Map(),
    addEventListener(type, handler) { this.listeners.set(type, handler); }
  }]));
  const window = { ...(available ? { cliperx: { state: { get, set } } } : {}), addEventListener(type, handler) { events.set(type, handler); } };
  vm.runInNewContext(starterSource, { window, document: { getElementById(id) { return nodes[id]; } } });
  return { nodes, events,
    input(value) { nodes.draft.value = value; nodes.draft.listeners.get('input')(); },
    submit() { return nodes['note-form'].listeners.get('submit')({ preventDefault() {} }); },
    retry() { return nodes.retry.listeners.get('click')(); }
  };
}
test('the small Web starter keeps typed input when the initial read or a failed-read retry arrives late', async () => {
  const empty = starter({ get: async () => ({}), set: async () => {} });
  await settleStarter(); assert.equal(empty.nodes.status.textContent, '写下后点击保存');
  const initial = deferred();
  const fixture = starter({ get: () => initial.promise, set: async () => {} });
  fixture.input('New input before loading finishes');
  initial.resolve({ draft: 'Previously saved' }); await settleStarter();
  assert.equal(fixture.nodes.draft.value, 'New input before loading finishes');
  assert.equal(fixture.nodes.status.textContent, '尚未保存');
  let fail = true;
  const retrying = starter({ get: async () => { if (fail) throw new Error('Unreadable store'); return { draft: 'Old text' }; }, set: async () => {} });
  await settleStarter(); assert.equal(retrying.nodes.retry.hidden, false);
  retrying.input('Keep my draft'); fail = false;
  await retrying.retry();
  assert.equal(retrying.nodes.draft.value, 'Keep my draft');
  assert.equal(retrying.nodes.retry.hidden, true);
});
test('the small Web starter retries failed storage without replacing input or dropping unrelated state', async () => {
  let stored = { draft: 'Old text', future: { revision: 1 } }, fail = true;
  const writes = [];
  const fixture = starter({ get: async () => structuredClone(stored), set: async value => {
    writes.push(structuredClone(value));
    if (fail) throw new Error('Storage is full');
    stored = structuredClone(value);
  } });
  await settleStarter(); fixture.input('My unsaved text');
  stored.future.revision = 2;
  await fixture.submit();
  assert.equal(fixture.nodes.draft.value, 'My unsaved text');
  assert.equal(stored.draft, 'Old text');
  assert.match(fixture.nodes.status.textContent, /保存失败，输入已保留/);
  assert.equal(fixture.nodes.save.textContent, '重试保存');
  fail = false; await fixture.submit();
  assert.deepEqual(stored, { draft: 'My unsaved text', future: { revision: 2 } });
  assert.equal(fixture.nodes.status.textContent, '已保存');
  assert.equal(writes.length, 2);
});
test('the small Web starter saves its submitted snapshot while retaining edits made during the write', async () => {
  const write = deferred(); let committed;
  const fixture = starter({ get: async () => ({ draft: '', future: true }), set: value => { committed = structuredClone(value); return write.promise; } });
  await settleStarter(); fixture.input('Submitted');
  const saving = fixture.submit(); await settleStarter();
  fixture.input('Typed while saving'); write.resolve(null); await saving;
  assert.deepEqual(committed, { draft: 'Submitted', future: true });
  assert.equal(fixture.nodes.draft.value, 'Typed while saving');
  assert.match(fixture.nodes.status.textContent, /当前输入尚未保存/);
  assert.equal(fixture.nodes.save.disabled, false);
});
test('the small Web starter clears only its own text and refuses to overwrite unreadable state', async () => {
  let stored = { draft: 'Remove me', future: 9 }, broken = false, writes = 0;
  const fixture = starter({ get: async () => broken ? [] : structuredClone(stored), set: async value => { writes++; stored = structuredClone(value); } });
  await settleStarter(); fixture.input(''); await fixture.submit();
  assert.deepEqual(stored, { draft: '', future: 9 });
  broken = true; fixture.input('Keep on failure'); await fixture.submit();
  assert.equal(writes, 1); assert.equal(fixture.nodes.draft.value, 'Keep on failure');
  assert.match(fixture.nodes.status.textContent, /保存失败/);
});
test('the small Web starter ignores closed-page reads and leaves host Escape handling alone', async () => {
  const read = deferred(); let writes = 0;
  const fixture = starter({ get: () => read.promise, set: async () => { writes++; } });
  fixture.input('Leave this alone'); fixture.events.get('pagehide')();
  read.resolve({ draft: 'Late' }); await settleStarter();
  assert.equal(fixture.nodes.draft.value, 'Leave this alone');
  assert.equal(fixture.nodes.save.disabled, true);
  assert.equal(fixture.events.has('keydown'), false);
  await fixture.submit(); assert.equal(writes, 0);
  const missing = starter({ available: false }); await settleStarter();
  assert.equal(missing.nodes.retry.hidden, false);
  assert.match(missing.nodes.status.textContent, /灵剪/);
});
test('Web loading rejects symlinks and invalid UTF-8 instead of silently replacing source bytes', async () => temporary(async root => {
  const source = path.join(root, 'source');
  await cp(path.join(sdk, 'examples/web-app'), source, { recursive: true });
  await symlink(path.join(source, 'widget.js'), path.join(source, 'web/linked.js'));
  await assert.rejects(loadProject(source), /symbolic/);
  await rm(path.join(source, 'web/linked.js'));
  await writeFile(path.join(source, 'web/bad.js'), Buffer.from([0xff]));
  await assert.rejects(loadProject(source), /encoded data|encoding|UTF-8/i);
}));
test('direct Development authoring publishes web/ over its previous JSON snapshot', async () => temporary(async root => {
  const source = path.join(root, 'Development/com.cliperx.example.web-app');
  await mkdir(path.dirname(source), { recursive: true });
  await cp(path.join(sdk, 'examples/web-app'), source, { recursive: true });
  await writeFile(path.join(source, 'webFiles.json'), '{"index.html":"old snapshot"}');
  const staged = await stageDevelopment(source, { root });
  const files = JSON.parse(await readFile(path.join(staged.source, 'webFiles.json')));
  assert(files['index.html'].includes('应用实验室'));
  assert(files['app.js'].includes('applicationLab'));
}));
test('native application callbacks can refresh CRUD through the bridge and stop on errors', async () => {
  const pkg = await loadProject(path.join(sdk, 'examples/native-app'));
  const context = defaultContext(pkg.manifest, { state: { draft: 'A real note' } });
  const created = preview(pkg, context, null, { id: 'createRecord', origin: 'action', value: '' });
  const request = JSON.parse(created.effects[0].value);
  assert.equal(request.method, 'records.create');
  const callback = { id: 'applicationResult', origin: 'application', value: JSON.stringify({ id: request.id, result: { id: 'record-1', value: { title: 'A real note' } } }) };
  const refreshed = preview(pkg, { ...context, state: created.state }, null, callback);
  assert.equal(refreshed.state.recordID, 'record-1');
  assert.equal(JSON.parse(refreshed.effects[0].value).method, 'records.list');
  const failed = preview(pkg, { ...context, state: created.state }, null, { ...callback, value: JSON.stringify({ id: request.id, error: { code: 'quota', message: 'Storage is full' } }) });
  assert.deepEqual(failed.effects, []);
  assert.equal(failed.state.draft, 'A real note');
  assert.equal(failed.state.error, 'Storage is full');
});

function browser({ available = true } = {}) {
  const posts = [], timers = new Map(), events = new Map(); let sequence = 0;
  const context = vm.createContext({ TextEncoder, Uint32Array, console: { error() {} }, crypto: { getRandomValues(array) { array.set([1, 2, 3]); } },
    setTimeout(callback) { const id = ++sequence; timers.set(id, callback); return id; }, clearTimeout(id) { timers.delete(id); },
    addEventListener(type, callback) { events.set(type, callback); },
    __cliperxHost: Object.freeze({ sessionID: 'session-1', epoch: 'epoch-1' }),
    ...(available ? { webkit: { messageHandlers: { cliperx: { postMessage(value) { posts.push(JSON.parse(JSON.stringify(value))); } } } } } : {}) });
  context.window = context;
  vm.runInContext(client, context);
  return { context, api: context.cliperx, posts, timers, events };
}
test('the injected client and shared contract publish the same methods, identity and JSON snapshots', async () => {
  const fixture = browser();
  const allManifest = { ...manifest, application: { ...manifest.application, capabilities: [...new Set(Object.values(applicationMethodCapabilities))] } };
  for (const method of Object.keys(applicationMethodCapabilities)) {
    const promise = fixture.api.invoke(method, {});
    const message = fixture.posts[fixture.posts.length - 1];
    validateApplicationRequest(message, allManifest);
    assert.match(message.id, /^[A-Za-z][A-Za-z0-9_.-]{0,119}$/);
    assert.equal(message.sessionID, 'session-1'); assert.equal(message.epoch, 'epoch-1');
    fixture.context.__cliperxReceive({ id: message.id, result: null });
    assert.equal(await promise, null);
  }
  const value = { draft: 'before' }; const promise = fixture.api.state.set(value); value.draft = 'after';
  const message = fixture.posts[fixture.posts.length - 1]; assert.equal(message.params.value.draft, 'before');
  fixture.context.__cliperxReceive({ id: message.id, result: { draft: 'saved' } });
  assert.equal((await promise).draft, 'saved');
  assert.equal(fixture.timers.size, 0);
  assert.equal(fixture.api.model, undefined); assert.equal(fixture.api.shell, undefined);
  await assert.rejects(fixture.api.invoke('model.request', {}), error => error.code === 'unsupported-method');
});
test('the bridge bounds pending/JSON, handles errors and ignores stale replies', async () => {
  const fixture = browser();
  const pending = Array.from({ length: 64 }, () => fixture.api.state.get().catch(error => error.code));
  await assert.rejects(fixture.api.state.get(), error => error.code === 'busy');
  fixture.events.get('pagehide')();
  assert((await Promise.all(pending)).every(code => code === 'session-ended'));
  assert.equal(fixture.timers.size, 0);
  fixture.context.__cliperxReceive({ id: fixture.posts[0].id, result: 'late' });
  await assert.rejects(fixture.api.state.set({ value: 'x'.repeat(1048576) }), error => error.code === 'too-large');
  const promise = fixture.api.state.get(); const id = fixture.posts[fixture.posts.length - 1].id;
  fixture.context.__cliperxReceive({ id, error: { code: 'denied', message: 'Enable this application first' } });
  await assert.rejects(promise, error => error.code === 'denied');
  const invalid = fixture.api.state.get();
  fixture.context.__cliperxReceive({ id: fixture.posts[fixture.posts.length - 1].id, result: {}, error: {} });
  await assert.rejects(invalid, error => error.code === 'invalid-response');
  await assert.rejects(browser({ available: false }).api.state.get(), error => error.code === 'unavailable');
});
test('on uses local listeners, explicit subscriptions use RPC, and handler failures do not block peers', async () => {
  const fixture = browser(); let count = 0;
  const dispose = fixture.api.on('timer', () => { count++; });
  fixture.api.on('timer', () => { throw new Error('author handler failed'); });
  fixture.api.on('timer', () => { count++; });
  assert.equal(fixture.posts.length, 0);
  fixture.context.__cliperxEvent({ type: 'timer', data: { id: 'tick', now: 'test' } });
  assert.equal(count, 2); dispose();
  fixture.context.__cliperxEvent({ type: 'timer', data: {} }); assert.equal(count, 3);
  const subscribed = fixture.api.events.subscribe('app.demo');
  const message = fixture.posts[0]; assert.equal(message.method, 'events.subscribe'); assert.equal(message.params.name, 'app.demo');
  fixture.context.__cliperxReceive({ id: message.id, result: null }); await subscribed;
});
test('application client is a mechanical App resource copy; author JS parses without executing a browser', async t => {
  try { assert.equal(await readFile(path.join(sdk, '../clipnote/ClipNote/Resources/WorkshopApplicationClient.js'), 'utf8'), client); }
  catch (error) { if (error.code === 'ENOENT') t.diagnostic('Standalone SDK checkout: app resource is in the sibling repository.'); else throw error; }
  const source = await readFile(path.join(sdk, 'examples/web-app/web/app.js'), 'utf8');
  new vm.Script(source);
  assert(!/\b(?:fetch|WebSocket|EventSource)\s*\(/.test(source.replace(/api\.network\.fetch\(/g, 'hostRequest(')));
  assert(source.includes("$('fetch-url').value.trim()"));
});
