import test from 'node:test';
import assert from 'node:assert/strict';
import { mkdtemp, writeFile, rm } from 'node:fs/promises';
import os from 'node:os';
import path from 'node:path';
import { execFileSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';
import { validateIngressInput, ingressEndpoint, appendIngress } from '../lib/ingress.mjs';
const input = { instanceID: '37e94cdc-e6dc-4fbd-a88c-70809db2b77a', datasetID: 'summaries', messageID: 'summary-2026-11-29', record: { date: '2026-11-29', summary: 'Offline test' } };
test('prepare emits the exact local envelope without reading credentials or sending requests', async () => {
  const root = await mkdtemp(path.join(os.tmpdir(), 'cliperx-ingress-'));
  try {
    const file = path.join(root, 'record.json');
    await writeFile(file, JSON.stringify(input.record));
    const output = execFileSync(process.execPath, [fileURLToPath(new URL('../bin/widget.mjs', import.meta.url)), 'ingress', '--prepare', '--instance', input.instanceID, '--dataset', input.datasetID, '--message-id', input.messageID, '--file', file]);
    assert.deepEqual(JSON.parse(output), input);
  } finally { await rm(root, { recursive: true, force: true }); }
});
test('ingress rejects non-loopback routes, redirects, nested records and private envelope fields', async () => {
  for (const endpoint of ['https://127.0.0.1/v1/append','http://example.com/v1/append','http://localhost/v1/append','http://127.0.0.1/other','http://user:secret@127.0.0.1/v1/append','http://127.0.0.1/v1/append?token=secret']) assert.throws(() => ingressEndpoint(endpoint));
  assert.equal(ingressEndpoint(), 'http://127.0.0.1:39727/v1/append');
  assert.throws(() => validateIngressInput({ ...input, record: { nested: {} } }));
  assert.throws(() => validateIngressInput({ ...input, token: 'private' }));
  const env = { TEST_TOKEN: 'opaque-test-token-123456' };
  await assert.rejects(appendIngress(input, { 'token-env': 'TEST_TOKEN' }, { env, transport: async () => new Response('', { status: 302, headers: { Location: 'http://example.com' } }) }), /redirects/);
});
test('explicit append bounds request/response and keeps environment tokens out of results', async () => {
  const token = 'opaque-test-token-123456';
  let calls = 0;
  const result = await appendIngress(input, { 'token-env': 'TEST_TOKEN' }, { env: { TEST_TOKEN: token }, transport: async (url, options) => {
    calls++;
    assert.equal(url, 'http://127.0.0.1:39727/v1/append');
    assert.equal(options.redirect, 'manual');
    assert.equal(options.headers.Authorization, 'Bearer ' + token);
    assert(!Object.hasOwn(options.headers, 'Origin'));
    assert.deepEqual(JSON.parse(options.body), input);
    return new Response(JSON.stringify({ sequence: 1, duplicate: false }));
  } });
  assert.equal(calls, 1);
  assert.deepEqual(result, { sequence: 1, duplicate: false });
  assert(!JSON.stringify(result).includes(token));
  await assert.rejects(appendIngress(input, { 'token-env': 'TEST_TOKEN' }, { env: { TEST_TOKEN: token }, transport: async () => new Response('x'.repeat(65537)) }), /64 KiB/);
  await assert.rejects(appendIngress(input, { 'token-env': 'TEST_TOKEN' }, { env: { TEST_TOKEN: token }, transport: async () => new Response('{}', { status: 401 }) }), /HTTP 401/);
});
