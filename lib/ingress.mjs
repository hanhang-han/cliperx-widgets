import { readFile, stat } from 'node:fs/promises';
import { assert } from './contract.mjs';

export function validateIngressInput(value) {
  assert(value && typeof value === 'object' && !Array.isArray(value)
    && Object.keys(value).length === 4 && ['instanceID','datasetID','messageID','record'].every(key => Object.hasOwn(value, key)), 'Ingress requires instanceID, datasetID, messageID and record');
  assert(typeof value.instanceID === 'string' && /^[a-f0-9]{8}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{12}$/i.test(value.instanceID), 'Invalid ingress instance UUID');
  for (const key of ['datasetID','messageID']) assert(typeof value[key] === 'string' && /^[A-Za-z][A-Za-z0-9_.-]{0,119}$/.test(value[key]), 'Invalid ingress ' + key);
  const record = value.record;
  assert(record && typeof record === 'object' && !Array.isArray(record) && Object.keys(record).length <= 32
    && Object.keys(record).every(key => /^[A-Za-z][A-Za-z0-9_]{0,39}$/.test(key))
    && Object.values(record).every(item => typeof item === 'string' || typeof item === 'boolean' || typeof item === 'number' && Number.isFinite(item))
    && Buffer.byteLength(JSON.stringify(record)) <= 65536, 'Ingress record must be a primitive object under 64 KiB');
  return value;
}

export async function prepareIngress(flags) {
  assert(flags.file && (await stat(flags.file)).size <= 65536, 'Pass --file with a record JSON under 64 KiB');
  const bytes = await readFile(flags.file);
  assert(bytes.length <= 65536, 'Ingress record file exceeds 64 KiB');
  return validateIngressInput({ instanceID: flags.instance, datasetID: flags.dataset, messageID: flags['message-id'], record: JSON.parse(bytes.toString('utf8')) });
}

export function ingressEndpoint(value = 'http://127.0.0.1:39727/v1/append') {
  const url = new URL(value);
  assert(url.protocol === 'http:' && ['127.0.0.1','[::1]'].includes(url.hostname)
    && !url.username && !url.password && !url.search && !url.hash && url.pathname === '/v1/append', 'Ingress endpoint must be an HTTP loopback /v1/append URL');
  return url.href;
}

/** Only explicit CLI append calls this function. Discovery/check never sends requests. */
export async function appendIngress(input, flags, { env = process.env, transport = globalThis.fetch } = {}) {
  const body = JSON.stringify(validateIngressInput(input));
  const endpoint = ingressEndpoint(flags.endpoint);
  assert(typeof flags['token-env'] === 'string' && /^[A-Za-z_][A-Za-z0-9_]*$/.test(flags['token-env']), 'Pass --token-env with the environment variable name');
  const token = env[flags['token-env']];
  assert(typeof token === 'string' && token.length >= 16 && token.length <= 512 && !/\s/.test(token), 'The ingress token environment variable is missing or invalid');
  let response;
  try { response = await transport(endpoint, { method: 'POST', redirect: 'manual', signal: AbortSignal.timeout(5000),
    headers: { 'Content-Type': 'application/json', Authorization: 'Bearer ' + token }, body }); }
  catch { throw new Error('Cannot reach the local ingress service'); }
  try {
    assert(response.status < 300 || response.status >= 400, 'Ingress redirects are forbidden');
    const length = response.headers.get('content-length');
    assert(length == null || /^\d+$/.test(length) && Number(length) <= 65536, 'Ingress response exceeds 64 KiB');
  } catch (error) { await response.body?.cancel().catch(() => {}); throw error; }
  const reader = response.body?.getReader();
  let size = 0;
  const chunks = [];
  if (reader) try {
    while (true) {
      const { done, value } = await reader.read();
      if (done) break;
      size += value.byteLength;
      assert(size <= 65536, 'Ingress response exceeds 64 KiB');
      chunks.push(Buffer.from(value));
    }
  } finally { await reader.cancel().catch(() => {}); }
  assert(response.ok, 'Local ingress rejected the request (HTTP ' + response.status + ')');
  try { return JSON.parse(Buffer.concat(chunks).toString('utf8')); }
  catch { throw new Error('Local ingress returned invalid JSON'); }
}
