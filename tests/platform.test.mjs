import test from 'node:test';
import assert from 'node:assert/strict';
import { readFile, mkdtemp, rm } from 'node:fs/promises';
import { execFileSync } from 'node:child_process';
import os from 'node:os';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { validateManifest, validatePlatformRecord, validateResult, validateExecRequest } from '../lib/contract.mjs';
import { loadProject, defaultContext, preview, pack } from '../lib/protocol.mjs';
const fixtures = JSON.parse(await readFile(new URL('./contract-fixtures.json', import.meta.url)));
for (const fixture of fixtures.platformRecords) test('API17 record: ' + fixture.name, () => {
  if (fixture.valid) validatePlatformRecord(fixture.schema, fixture.record);
  else assert.throws(() => validatePlatformRecord(fixture.schema, fixture.record));
});
for (const fixture of fixtures.platformInvocations) test('API17 invocation: ' + fixture.name, () => {
  const result = { view: { title: 'Operation', value: 'test' }, state: {}, effects: fixture.effects };
  const run = () => validateResult(result, validateManifest(fixture.manifest), fixture.userAction ? fixture.event.id : null, fixture.event);
  if (fixture.jsValid) run(); else assert.throws(run);
});
test('API17 records are bounded by bytes and Unicode codepoints without coercion', () => {
  const schema = { type: 'object', properties: { text: { type: 'string', maxLength: 2 } }, additionalProperties: false };
  validatePlatformRecord(schema, { text: '🐱猫' });
  assert.throws(() => validatePlatformRecord(schema, { text: '🐱猫猫' }));
  const wide = { ...schema, properties: { text: { type: 'string', maxLength: 32768 } } };
  assert.throws(() => validatePlatformRecord(wide, { text: '猫'.repeat(32768) }), /64 KiB/);
  assert.throws(() => validatePlatformRecord(schema, { text: 2 }));
});
test('exec request contains identities only', () => {
  assert.deepEqual(validateExecRequest('{"requestID":"r1","taskID":"report"}'), { requestID: 'r1', taskID: 'report' });
  for (const key of ['arguments','program','path','env','grant']) assert.throws(() => validateExecRequest(JSON.stringify({ requestID: 'r1', taskID: 'report', [key]: 'private' })));
});
for (const name of ['daily-summary','external-summary','local-report']) test('API17 example/template stays offline and preserves the platform manifest: ' + name, async () => {
  const source = fileURLToPath(new URL('../examples/' + name, import.meta.url));
  const pkg = await loadProject(source);
  assert.equal(pkg.manifest.apiVersion, 17);
  const rendered = preview(pkg, defaultContext(pkg.manifest));
  assert.deepEqual(rendered.effects, []);
  const root = await mkdtemp(path.join(os.tmpdir(), 'cliperx-platform-example-'));
  try {
    const output = await pack(source, root);
    assert.deepEqual(JSON.parse(await readFile(output.file)).manifest.platform, pkg.manifest.platform);
    execFileSync(process.execPath, [fileURLToPath(new URL('../bin/widget.mjs', import.meta.url)), 'create', path.join(root, 'created'), '--template', name, '--id', 'com.test.platform-template']);
    const created = await loadProject(path.join(root, 'created'));
    assert.equal(created.manifest.id, 'com.test.platform-template');
    assert.deepEqual(created.manifest.platform, pkg.manifest.platform);
  } finally { await rm(root, { recursive: true, force: true }); }
});
test('platform job callbacks accept terminal succeeded results and never chain effects', async () => {
  for (const [name, operationID, eventID, textKey] of [['daily-summary','summarize','dailySummary','summary'], ['local-report','report','runReport','output']]) {
    const pkg = await loadProject(fileURLToPath(new URL('../examples/' + name, import.meta.url)));
    const event = { id: eventID, operationID, origin: 'job', value: JSON.stringify({ status: 'succeeded', result: { text: 'Completed offline' } }) };
    const result = preview(pkg, defaultContext(pkg.manifest), null, event);
    assert.equal(result.state[textKey], 'Completed offline');
    assert.deepEqual(result.effects, []);
  }
});
test('the daily, external and local examples consume real platform envelopes without executing services', async () => {
  const daily = await loadProject(fileURLToPath(new URL('../examples/daily-summary', import.meta.url)));
  const result = preview(daily, defaultContext(daily.manifest, { state: { material: 'Saved user material' }, model: { sources: [{ id: 'bound-source', name: 'Test', execution: 'local' }] } }), null,
    { id: 'dailySummary', operationID: 'summarize', origin: 'schedule', value: '{}' });
  assert.equal(result.effects[0].type, 'model.request');
  assert.equal(JSON.parse(result.effects[0].value).sourceID, 'bound-source');
  const external = await loadProject(fileURLToPath(new URL('../examples/external-summary', import.meta.url)));
  const snapshot = preview(external, defaultContext(external.manifest, { datasets: { summaries: { records: [{ messageID: 'summary-1', receivedAt: '2026-11-29T00:00:00Z', record: { date: '2026-11-29', summary: 'External summary' } }], totalCount: 201, truncated: true } } }));
  assert.equal(snapshot.view.value, '201 条');
  assert.match(snapshot.view.subtitle, /快照/);
  assert.equal(snapshot.view.surface.children.find(node => node.id === 'body').text, 'External summary');
  const local = await loadProject(fileURLToPath(new URL('../examples/local-report', import.meta.url)));
  const request = preview(local, defaultContext(local.manifest), null, { id: 'runReport', origin: 'action', operationID: 'report', value: '' });
  assert.equal(request.effects[0].type, 'exec.request');
  assert.deepEqual(Object.keys(JSON.parse(request.effects[0].value)).sort(), ['requestID', 'taskID']);
});
