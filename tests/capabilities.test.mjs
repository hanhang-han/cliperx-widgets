import test from 'node:test';
import assert from 'node:assert/strict';
import { mkdtemp, mkdir, readFile, writeFile, rm, access, symlink, realpath } from 'node:fs/promises';
import { execFileSync, spawnSync } from 'node:child_process';
import { createHash } from 'node:crypto';
import os from 'node:os';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import * as contract from '../lib/contract.mjs';
import { checkProject } from '../lib/development.mjs';
import { compareCapabilities, queryCapabilities, readAppCapabilities, readSDKCapabilities, validateCapabilityCatalog, verifyDevelopmentReceipt } from '../lib/capabilities.mjs';

const sdk = fileURLToPath(new URL('../', import.meta.url));
const cli = path.join(sdk, 'bin/widget.mjs');
const catalogBytes = await readFile(new URL('../lib/capabilities.json', import.meta.url));
const catalog = JSON.parse(catalogBytes);
const reference = await readSDKCapabilities();
const clone = () => structuredClone(catalog);
const digest = value => createHash('sha256').update(value).digest('hex');
const project = name => path.join(sdk, 'examples', name);
const temporary = async run => {
  const root = await mkdtemp(path.join(os.tmpdir(), 'cliperx-capabilities-'));
  try { return await run(root); }
  finally { await rm(root, { recursive: true, force: true }); }
};
const xml = value => value.replaceAll('&', '&amp;').replaceAll('<', '&lt;');
async function appBundle(root, name, value = catalog, build = '101') {
  const app = path.join(root, name + '.app');
  await mkdir(path.join(app, 'Contents/Resources'), { recursive: true });
  await writeFile(path.join(app, 'Contents/Info.plist'), `<?xml version="1.0"?><!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd"><plist version="1.0"><dict>
    <key>CFBundleIdentifier</key><string>com.cliperx.catalog-test</string>
    <key>CFBundleShortVersionString</key><string>4.0.16</string>
    <key>CFBundleVersion</key><string>${xml(build)}</string>
    <key>Nested</key><dict><key>CFBundleVersion</key><string>wrong</string></dict>
    <key>Array</key><array><string>ignored</string><true/></array>
  </dict></plist>`);
  if (value != null) await writeFile(path.join(app, 'Contents/Resources/capabilities.json'), typeof value === 'string' ? value : JSON.stringify(value));
  return app;
}
const requirement = (report, id) => report.requirements.find(item => item.id === id);
const baseManifest = { id: 'com.test.capability', name: 'Capability test', version: '1.0.0', apiVersion: 1,
  author: 'Test', description: 'Offline capability testing', license: 'MIT', symbol: 'cube', sizes: ['small'], refreshSeconds: 3600, permissions: {} };
async function widget(root, manifest, script) {
  const source = path.join(root, manifest.id);
  await mkdir(source);
  await writeFile(path.join(source, 'manifest.json'), JSON.stringify(manifest));
  await writeFile(path.join(source, 'widget.js'), script);
  return source;
}

test('the catalog is valid, references real validators and docs, and matches the canonical bytes', async t => {
  validateCapabilityCatalog(catalog);
  assert(catalog.capabilities.length >= 8);
  for (const item of catalog.capabilities) {
    for (const ref of item.validatorRefs) assert.equal(typeof contract[ref.export], 'function', ref.export);
    await access(path.join(sdk, item.docs));
  }
  const canonical = path.join(sdk, '../clipnote/workshop-contract/capabilities.json');
  try { assert.deepEqual(await readFile(canonical), catalogBytes); }
  catch (error) { if (error.code === 'ENOENT') t.diagnostic('Canonical source is in the separate app repository; standalone SDK checkout validated locally.'); else throw error; }
  const duplicate = clone();
  duplicate.capabilities.push(duplicate.capabilities[0]);
  assert.throws(() => validateCapabilityCatalog(duplicate), /duplicate/);
  const executable = clone();
  executable.capabilities[0].input.typeRef.symbol = '(() => process.exit())()';
  assert.throws(() => validateCapabilityCatalog(executable), /typeRef/);
});

test('every catalog typeRef is represented by a real TypeScript reference', async t => {
  const refs = new Set();
  for (const descriptor of catalog.capabilities) for (const binding of [descriptor.input, descriptor.output, descriptor.sourceChoices].filter(Boolean)) {
    for (const ref of [binding.typeRef, binding.valueTypeRef].filter(Boolean)) {
      let type = ref.symbol;
      for (const key of ref.member ?? []) type = `NonNullable<${type}>[${JSON.stringify(key)}]`;
      if (ref.pick) type = `Pick<NonNullable<${type}>, ${ref.pick.map(key => JSON.stringify(key)).join(' | ')}>`;
      refs.add(type);
    }
  }
  const expected = `/// <reference path="../lib/sdk.d.ts" />\n// Every distinct typeRef in lib/capabilities.json, checked without adding runtime APIs.\ntype CapabilityTypeRefs = [\n${[...refs].map(ref => '  ' + ref).join(',\n')}\n];\n`;
  assert.equal(await readFile(new URL('./capability-types.ts', import.meta.url), 'utf8'), expected);
  // SDK users do not need TypeScript installed to run the CLI.
  const compiler = process.env.CLIPERX_TYPESCRIPT;
  const command = compiler ? process.execPath : 'tsc';
  const args = [...(compiler ? [compiler] : []), '--strict', '--noEmit', '--lib', 'es2020', path.join(sdk, 'tests/capability-types.ts')];
  const result = spawnSync(command, args, { encoding: 'utf8' });
  if (result.error?.code === 'ENOENT') { t.skip('Run with tsc on PATH or CLIPERX_TYPESCRIPT pointing to tsc.js for compiler validation.'); return; }
  assert.equal(result.status, 0, result.stdout + result.stderr);
});

test('offline discovery reports a reference and never invents a target, grant, or availability', async () => {
  const output = await queryCapabilities({ offline: true });
  assert.equal(output.source, 'sdk-reference');
  assert.equal(output.targetHost, null);
  assert.equal(output.catalog.sha256, digest(catalogBytes));
  for (const item of output.capabilities) {
    assert.equal(item.support, 'unknown');
    assert.equal(item.declaration, 'unknown');
    assert.equal(item.authorization, 'unknown');
    assert.equal(item.availability, 'unknown');
  }
  assert.deepEqual(JSON.parse(execFileSync(process.execPath, [cli, 'capabilities', '--offline'])), output);
  await assert.rejects(queryCapabilities({ offline: true, app: 'unused' }), /Choose/);
});

test('two API16 bundles have distinct feature evidence; a listed-only omission stays unknown', async () => temporary(async root => {
  const api16 = clone();
  api16.widgetAPI.maximum = 16;
  api16.capabilities = api16.capabilities.filter(item => item.minimumManifestAPI <= 16);
  const full = await appBundle(root, 'Full', api16);
  const partial = structuredClone(api16);
  partial.capabilities = partial.capabilities.filter(item => item.id !== 'ui.surface.background');
  const old = await appBundle(root, 'Partial', partial, '102');
  const fullReport = await readAppCapabilities(full);
  const partialReport = await readAppCapabilities(old);
  assert.equal(fullReport.targetHost.apiVersion, 16);
  assert.equal(partialReport.targetHost.apiVersion, 16);
  assert.notEqual(fullReport.catalog.sha256, partialReport.catalog.sha256);
  const checked = await checkProject(project('foundation-gallery'));
  const supported = compareCapabilities(checked, reference, fullReport);
  const unknown = compareCapabilities(checked, reference, partialReport);
  assert.equal(supported.compatibility.status, 'compatible');
  assert.equal(requirement(supported, 'ui.surface.background').support, 'supported');
  assert.equal(unknown.compatibility.status, 'unknown');
  assert.equal(requirement(unknown, 'ui.surface.background').support, 'unknown');
  assert.equal(requirement(unknown, 'ui.surface.background').reason, 'capability-not-listed');
  assert.equal(requirement(supported, 'ui.surface.background').authorization, 'unknown');
  const cliOutput = JSON.parse(execFileSync(process.execPath, [cli, 'check', project('foundation-gallery'), '--app', old]));
  assert.equal(cliOutput.valid, true);
  assert.equal(cliOutput.capabilities.coverage, 'declared-and-observed');
  assert.equal(cliOutput.capabilities.compatibility.status, 'unknown');
}));

test('an old App without a catalog remains inspectable without guessed API support', async () => temporary(async root => {
  const app = await appBundle(root, 'Old', null, '12 & old');
  const alias = path.join(root, 'Alias.app');
  await symlink(app, alias);
  const output = await readAppCapabilities(alias);
  assert.equal(output.targetHost.bundlePath, await realpath(app));
  assert.equal(output.targetHost.hostBuild, '12 & old');
  assert.equal(output.targetHost.apiVersion, null);
  assert.equal(output.catalog.status, 'missing');
  assert.deepEqual(output.capabilities, []);
  const checked = await checkProject(project('foundation-list'), {}, { app });
  assert.equal(checked.capabilities.compatibility.status, 'unknown');
  assert(checked.capabilities.requirements.every(item => item.support === 'unknown'));
}));

test('new catalog schemas and malformed catalogs retain a digest but cannot assert support', async () => temporary(async root => {
  for (const [name, contents, status] of [['Future', { schemaVersion: 2 }, 'unsupported-schema'], ['Broken', '{bad', 'invalid']]) {
    const app = await appBundle(root, name, contents);
    const report = await readAppCapabilities(app);
    assert.equal(report.catalog.status, status);
    assert.match(report.catalog.sha256, /^[a-f0-9]{64}$/);
    assert.equal(report.targetHost.apiVersion, null);
    assert.deepEqual(report.capabilities, []);
  }
}));

test('a known manifest API boundary is incompatible rather than an unknown missing feature', async () => temporary(async root => {
  const limited = clone();
  limited.widgetAPI.maximum = 14;
  limited.capabilities = limited.capabilities.filter(item => item.minimumManifestAPI <= 14);
  const app = await appBundle(root, 'API14', limited);
  const checked = await checkProject(project('foundation-list'), {}, { app });
  assert.equal(checked.capabilities.compatibility.status, 'incompatible');
  assert.equal(requirement(checked.capabilities, 'ui.surface.input.submit').support, 'unsupported');
  assert.equal(requirement(checked.capabilities, 'ui.surface.input.submit').reason, 'capability-api-out-of-range');
  assert.equal(requirement(checked.capabilities, 'data.state').support, 'supported');
  assert.equal(checked.capabilities.compatibility.reason, 'manifest-api-out-of-range');
}));

test('the three foundation examples identify their actual API16 fields, atlas, and state', async () => {
  const gallery = (await checkProject(project('foundation-gallery'))).capabilities;
  const pet = (await checkProject(project('foundation-pet'))).capabilities;
  const list = (await checkProject(project('foundation-list'))).capabilities;
  for (const output of [gallery, pet, list]) {
    assert(requirement(output, 'ui.surface'));
    assert.equal(requirement(output, 'data.state').declaration, 'implicit');
    assert.equal(output.compatibility.status, 'unknown');
  }
  assert(requirement(gallery, 'ui.surface.background'));
  assert(requirement(gallery, 'ui.surface.fontDesign'));
  assert(requirement(pet, 'ui.imageSequence'));
  assert(requirement(list, 'ui.surface.input.submit'));
  assert(!requirement(list, 'ui.imageSequence'));
});

test('capacity access is a declared candidate; throughput is a separate permission', async () => temporary(async root => {
  const script = "defineWidget({render(c) { return { title: 'Disk', value: String(c.metrics?.diskAvailable ?? 'unknown') }; }});";
  const capacity = await widget(root, { ...baseManifest, permissions: { systemMetrics: true } }, script);
  const checked = (await checkProject(capacity)).capabilities;
  const storage = requirement(checked, 'system.storage.capacity');
  assert.equal(storage.declaration, 'declared');
  assert.equal(storage.required, false);
  assert.equal(storage.availability, 'unknown');
  const throughput = await widget(root, { ...baseManifest, id: 'com.test.throughput', apiVersion: 13, permissions: { metrics: ['disk'] } }, script);
  const other = (await checkProject(throughput)).capabilities;
  assert(!requirement(other, 'system.storage.capacity'));
  assert(requirement(other, 'system.metrics'));
}));

test('explicit model effects are observed offline without executing them or probing calendar permissions', async () => temporary(async root => {
  const originalFetch = globalThis.fetch;
  let requests = 0;
  globalThis.fetch = () => { requests++; throw new Error('No network is allowed'); };
  try {
    const source = await widget(root, { ...baseManifest, apiVersion: 15, presentation: { card: 'standard', workspace: 'app' },
      permissions: { modelGeneration: true, calendar: ['todayEvents'], reminders: ['due'], network: ['example.com'] },
      sources: { sample: { url: 'https://example.com/data' } } }, `defineWidget({
      render() { return { title: 'Model', value: 'Offline', actions: [{ id: 'generate', title: 'Generate' }] }; },
      onAction() { return { effects: [{ type: 'model.request', value: JSON.stringify({ requestID: 'request', sourceID: 'selected-source', sourceFingerprint: 'input:1', input: 'Example', instruction: 'Summarize', event: 'done' }) }] }; }
    });`);
    const checked = (await checkProject(source)).capabilities;
    const model = requirement(checked, 'ai.model.request');
    assert.equal(model.declaration, 'declared');
    assert(model.evidence.includes('observed:effect.model.request'));
    assert.equal(model.authorization, 'unknown');
    assert.equal(model.availability, 'unknown');
    assert.equal(requests, 0);
    assert(requirement(checked, 'system.calendar'));
    assert(requirement(checked, 'system.reminders'));
    const app = await appBundle(root, 'No Launch');
    const sentinel = path.join(root, 'launched');
    await mkdir(path.join(app, 'Contents/MacOS'));
    await writeFile(path.join(app, 'Contents/MacOS/CliperX'), 'This is an inert sentinel; discovery must never execute this file.');
    await queryCapabilities({ app });
    await assert.rejects(access(sentinel), { code: 'ENOENT' });
    assert.equal(requests, 0);
  } finally { globalThis.fetch = originalFetch; }
}));

test('old dev receipts remain compatible while optional identity and catalog mismatches fail precisely', async () => temporary(async root => {
  const app = await appBundle(root, 'Receipt');
  const target = await readAppCapabilities(app);
  const expected = { id: baseManifest.id, requestID: 'test-request', requiredAPI: 16 };
  const old = { ...expected, status: 'ready', appVersion: '4.0.16', apiVersion: 16 };
  assert.deepEqual(await verifyDevelopmentReceipt(old, expected, target), { bundle: 'unknown', catalog: 'unknown' });
  const current = { ...old, hostBuild: '101', bundleID: target.targetHost.bundleID, bundlePath: app,
    catalogSchemaVersion: 1, catalogSHA256: target.catalog.sha256 };
  assert.deepEqual(await verifyDevelopmentReceipt(current, expected, target), { bundle: 'matched', catalog: 'matched' });
  await assert.rejects(verifyDevelopmentReceipt({ ...current, catalogSHA256: '0'.repeat(64) }, expected, target), /catalog digest does not match/);
  await assert.rejects(verifyDevelopmentReceipt({ ...current, catalogSchemaVersion: 2 }, expected, target), /catalog schema does not match/);
  await assert.rejects(verifyDevelopmentReceipt({ ...current, hostBuild: '102' }, expected, target), /hostBuild does not match/);
  const other = await appBundle(root, 'Other');
  await assert.rejects(verifyDevelopmentReceipt({ ...current, bundlePath: other }, expected, target), /different App bundle/);
}));

test('catalog limits describe the existing state and surface validation boundaries', () => {
  const surface = catalog.capabilities.find(item => item.id === 'ui.surface');
  const tree = { id: 'root', kind: 'column', children: Array.from({ length: surface.limits.nodes - 1 }, (_, i) => ({ id: 'n' + i, kind: 'text', text: 'ok' })) };
  contract.validateSurface(tree, 16);
  assert.throws(() => contract.validateSurface({ ...tree, children: [...tree.children, { id: 'extra', kind: 'text' }] }, 16), /surface node/);
  const state = catalog.capabilities.find(item => item.id === 'data.state');
  for (const profile of state.limits.encodedBytesByMinimumManifestAPI) {
    const manifest = contract.validateManifest({ ...baseManifest, apiVersion: profile.api });
    const overhead = Buffer.byteLength(JSON.stringify({ text: '' }));
    const output = { view: { title: 'State', value: 'test' }, effects: [], state: { text: 'x'.repeat(profile.maximum - overhead) } };
    contract.validateResult(output, manifest, null);
    output.state.text += 'x';
    assert.throws(() => contract.validateResult(output, manifest, null), /State/);
  }
});

test('binary Info.plist decoding is read-only on macOS', { skip: process.platform !== 'darwin' }, async () => temporary(async root => {
  const app = await appBundle(root, 'Binary');
  execFileSync('/usr/bin/plutil', ['-convert', 'binary1', path.join(app, 'Contents/Info.plist')]);
  const info = await readAppCapabilities(app);
  assert.equal(info.targetHost.hostBuild, '101');
  assert.equal(info.catalog.status, 'available');
}));
