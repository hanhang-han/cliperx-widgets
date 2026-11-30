import test from 'node:test';
import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import { defaultContext, preview, validateManifest, validateModelRequest, validateModelResponse, validateResult } from '../lib/protocol.mjs';

const fixtures = JSON.parse(await readFile(new URL('./model-request-fixtures.json', import.meta.url)));
const manifest = validateManifest(fixtures.manifest);
const request = fixtures.request;
const effect = value => ({ type: 'model.request', value: JSON.stringify(value) });
const result = effects => ({ view: { title: 'Model', value: 'Ready' }, state: {}, effects });

for (const fixture of fixtures.requests) test(`model request contract: ${fixture.name}`, () => {
  const value = JSON.stringify({ ...request, ...fixture.patch });
  if (fixture.valid) assert.deepEqual(validateModelRequest(value), JSON.parse(value));
  else assert.throws(() => validateModelRequest(value));
});

for (const fixture of fixtures.responses) test(`model callback contract: ${fixture.name}`, () => {
  const response = { ...fixtures.response, ...fixture.patch };
  for (const key of fixture.omit ?? []) delete response[key];
  const value = JSON.stringify(response);
  if (fixture.valid) assert.deepEqual(validateModelResponse(value), response);
  else assert.throws(() => validateModelResponse(value));
});

test('API 15 model permission requires a standard app workspace and preserves older APIs', () => {
  assert.equal(manifest.permissions.modelGeneration, true);
  assert.equal(validateManifest({ ...fixtures.manifest, permissions: {} }).permissions.modelGeneration, false);
  for (const apiVersion of Array.from({ length: 14 }, (_, index) => index + 1)) {
    assert.throws(() => validateManifest({ ...fixtures.manifest, apiVersion, presentation: undefined }), /API 15/);
    const legacy = { ...fixtures.manifest, apiVersion, permissions: {}, presentation: undefined };
    assert.equal(validateManifest(legacy).apiVersion, apiVersion);
  }
  for (const presentation of [undefined, { card: 'standard', workspace: 'context' }, { card: 'metric', metric: 'clock' }]) {
    assert.throws(() => validateManifest({ ...fixtures.manifest, presentation }), /standard app/);
  }
  assert.throws(() => validateManifest({ ...fixtures.manifest, permissions: { modelGeneration: 'true' } }), /Invalid modelGeneration/);
  assert.equal(validateManifest({ ...fixtures.manifest, apiVersion: 16 }).apiVersion, 16);
  assert.throws(() => validateManifest({ ...fixtures.manifest, apiVersion: 19 }), /apiVersion/);
});

test('model request fields use UTF-8 byte limits, strict identities and no extra transport options', () => {
  for (const key of ['requestID', 'sourceID', 'sourceFingerprint', 'input', 'instruction', 'event']) {
    const incomplete = { ...request }; delete incomplete[key];
    assert.throws(() => validateModelRequest(JSON.stringify(incomplete)));
    assert.throws(() => validateModelRequest(JSON.stringify({ ...request, [key]: null })));
  }
  for (const [key, maximum] of [['input', 32768], ['instruction', 4096], ['metadata', 1024]]) {
    const value = '文'.repeat(Math.floor(maximum / 3)) + 'x'.repeat(maximum % 3);
    validateModelRequest(JSON.stringify({ ...request, [key]: value }));
    assert.throws(() => validateModelRequest(JSON.stringify({ ...request, [key]: value + 'x' })));
  }
  validateModelRequest(JSON.stringify({ ...request, requestID: 'r'.repeat(120), sourceID: 's'.repeat(120), sourceFingerprint: 'f'.repeat(128), event: 'e'.repeat(40) }));
  for (const [key, value] of [['requestID', 'r'.repeat(121)], ['sourceID', 's'.repeat(121)], ['sourceFingerprint', 'f'.repeat(129)], ['event', 'e'.repeat(41)]]) {
    assert.throws(() => validateModelRequest(JSON.stringify({ ...request, [key]: value })));
  }
  const escaped = { ...request, input: '\u0000'.repeat(32768), instruction: '\u0000'.repeat(4096) };
  assert.ok(Buffer.byteLength(JSON.stringify(escaped)) > 131072);
  assert.throws(() => validateModelRequest(JSON.stringify(escaped)), /128 KiB/);
  for (const value of ['null', '[]', 'not JSON']) assert.throws(() => validateModelRequest(value));
});

test('only explicit user actions may request a model, including when an action argument is supplied', () => {
  const output = result([effect(request)]);
  validateResult(output, manifest, 'generate');
  validateResult(output, manifest, 'generate', { id: 'generate', value: '', origin: 'action' });
  assert.throws(() => validateResult(output, manifest, null), /Effects require/);
  for (const origin of ['input', 'file', 'timer', 'navigation', 'model', undefined]) {
    assert.throws(() => validateResult(output, manifest, 'generate', { id: 'generate', value: '', origin }));
  }
  assert.throws(() => validateResult(output, { ...manifest, apiVersion: 14 }, 'generate'), /API 15/);
  assert.throws(() => validateResult(output, { ...manifest, permissions: {} }, 'generate'), /modelGeneration/);
});

test('model callback text, errors, metadata and full payload remain byte bounded', () => {
  const { response } = fixtures;
  const text = '文'.repeat(21845) + 'x';
  validateModelResponse(JSON.stringify({ ...response, text }));
  assert.throws(() => validateModelResponse(JSON.stringify({ ...response, text: text + 'x' })));
  const failed = { ...response, status: 'error', error: { code: 'failed', message: '文'.repeat(166) + 'xx' } }; delete failed.text;
  validateModelResponse(JSON.stringify(failed));
  assert.throws(() => validateModelResponse(JSON.stringify({ ...failed, error: { ...failed.error, message: failed.error.message + 'x' } })));
  validateModelResponse(JSON.stringify({ ...response, metadata: 'x'.repeat(1024) }));
  assert.throws(() => validateModelResponse(JSON.stringify({ ...response, metadata: 'x'.repeat(1025) })));
  assert.throws(() => validateModelResponse(' '.repeat(524289)), /512 KiB/);
  for (const patch of [{ completedAt: '2026-02-30T00:00:00Z' }, { requestID: null }, { sourceFingerprint: '' }]) {
    assert.throws(() => validateModelResponse(JSON.stringify({ ...response, ...patch })));
  }
});

test('model callbacks cannot chain effects, even with a supplied action or another capability', () => {
  const allowed = { ...manifest, permissions: { ...manifest.permissions, clipboardWrite: true, fileWrite: true, fileAccess: true } };
  const event = { id: request.event, source: 'model.' + request.requestID, origin: 'model', value: JSON.stringify(fixtures.response) };
  validateResult(result([]), allowed, null, event);
  assert.throws(() => validateResult(result([]), allowed, null, { ...event, source: 'another-instance' }), /callback event/);
  for (const chained of [effect(request), { type: 'clipboard.write', value: 'result' },
    { type: 'file.save', value: JSON.stringify({ name: 'result.txt', content: 'result' }) },
    { type: 'files.query', value: '{}' }, { type: 'surface.close', value: '' }]) {
    assert.throws(() => validateResult(result([chained]), allowed, 'generate', event), /Model callbacks cannot/);
  }
  assert.throws(() => validateResult(result([]), { ...manifest, apiVersion: 14 }, null, event), /API 15/);
});

test('offline preview emits a request and accepts only the matching input snapshot callback', () => {
  const script = `defineWidget({
    render(context) { return {title:'Draft',value:context.state.text || 'Ready'}; },
    onEvent(event, context) {
      if (event.origin === 'model') {
        const payload = JSON.parse(event.value), pending = context.state.pending;
        if (!pending || payload.requestID !== pending.requestID || payload.sourceFingerprint !== pending.sourceFingerprint
          || payload.sourceID !== pending.sourceID || payload.metadata !== pending.metadata) return {state:context.state,effects:[]};
        return {state:{...context.state,pending:null,text:payload.status === 'success' ? payload.text : ''},effects:[]};
      }
      if (event.id === 'generate' && event.origin === 'action') {
        const source = context.model && context.model.sources.find(item => item.id === context.state.sourceID);
        if (!source) return {state:context.state,effects:[]};
        const request = ${JSON.stringify(request)};
        request.sourceID = source.id;
        const pending = {requestID:request.requestID,sourceID:request.sourceID,sourceFingerprint:request.sourceFingerprint,metadata:request.metadata};
        return {state:{...context.state,pending},effects:[{type:'model.request',value:JSON.stringify(request)}]};
      }
      return {state:context.state,effects:[]};
    }
  });`;
  const pkg = { manifest, script };
  const context = defaultContext(manifest, { state: { sourceID: 'lingjian' }, model: { sources: [{ id: 'lingjian', name: '灵剪', execution: 'network' }] } });
  assert.deepEqual(preview(pkg, context).effects, []);
  assert.deepEqual(preview(pkg, defaultContext(manifest), null, { id: 'generate', value: '', origin: 'action' }).effects, []);
  assert.deepEqual(preview(pkg, { ...context, model: { sources: [] } }, null, { id: 'generate', value: '', origin: 'action' }).effects, []);
  const started = preview(pkg, context, null, { id: 'generate', value: '', origin: 'action' });
  assert.deepEqual(started.effects, [effect(request)]);
  const pendingContext = { ...context, state: started.state };
  const callback = payload => ({ id: request.event, source: 'model.' + payload.requestID, origin: 'model', value: JSON.stringify(payload) });
  for (const patch of [{ requestID: 'stale.1' }, { sourceFingerprint: 'records:revision-0' }, { sourceID: 'apple' }, { metadata: '2026-11-26' }]) {
    assert.deepEqual(preview(pkg, pendingContext, null, callback({ ...fixtures.response, ...patch })).state, started.state);
  }
  const completed = preview(pkg, pendingContext, null, callback(fixtures.response));
  assert.equal(completed.state.text, fixtures.response.text);
  assert.equal(completed.state.pending, null);
  assert.deepEqual(completed.effects, []);
  assert.deepEqual(preview(pkg, { ...context, state: completed.state }, null, callback(fixtures.response)).state, completed.state);
});

test('preview never promotes a model callback into a user action', () => {
  const pkg = { manifest, script: `defineWidget({render(){return {title:'Model',value:'Ready'}},onEvent(){return {effects:[{type:'model.request',value:${JSON.stringify(JSON.stringify(request))}}]}}});` };
  const event = { id: request.event, source: 'model.' + request.requestID, origin: 'model', value: JSON.stringify(fixtures.response) };
  assert.throws(() => preview(pkg, defaultContext(manifest), null, event), /Model callbacks cannot/);
  assert.throws(() => preview(pkg, defaultContext(manifest), 'generate', event), /Model callbacks cannot/);
});
