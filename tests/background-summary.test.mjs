import test from 'node:test';
import assert from 'node:assert/strict';
import vm from 'node:vm';
import { readFile } from 'node:fs/promises';
import { validateManifest, validateResult, validateApplicationRequest } from '../lib/contract.mjs';

const manifest = {
  id: 'com.test.summary-background', name: 'Observer', version: '0.1.0', apiVersion: 18, author: 'Test',
  description: 'Offline test', license: 'MIT', symbol: 'cloud', sizes: ['small'], refreshSeconds: 1800,
  permissions: { network: ['example.com'], notifications: true },
  presentation: { card: 'standard', workspace: 'app', popover: true, islandActivity: true },
  application: { runtime: 'web', entry: 'index.html', capabilities: ['state','network','background','notifications','navigation'] }
};
const activity = { id: 'observer', runId: 'city.one', template: 'summary', state: 'active', title: '6°', value: '北京',
  icon: 'sun.max.fill', summaryVisible: false, validUntil: '2026-11-29T15:00:00Z', open: { container: 'popover' },
  attention: { key: 'rain.one', reason: 'information', title: '北京', value: '未来一小时可能降雨', icon: 'umbrella.fill' } };
const result = a => ({ view: { title: 'Weather', value: '6°', activity: a }, state: {}, effects: [] });

test('summary is clockless and its finite information message can differ from its passive reading', () => {
  validateManifest(manifest);
  validateResult(result(activity), manifest);
  for (const patch of [{ validUntil: 'not-a-date' }, { state: 'running' }, { clock: { durationSeconds: 30 } }, { progress: 0 },
    { actions: [{ id: 'pause', label: 'Pause', placement: 'inline', symbol: 'pause.fill' }] },
    { attention: { ...activity.attention, value: 'x'.repeat(41) } }]) {
    assert.throws(() => validateResult(result({ ...activity, ...patch }), manifest));
  }
  assert.throws(() => validateResult(result(activity), { ...manifest, apiVersion: 17 }));
  assert.throws(() => validateResult(result({ ...activity, template: 'timer' }), manifest));
});

test('background and notifications require their own declared bridge capabilities', () => {
  for (const method of ['background.configure','background.remove','background.status','notifications.status','notifications.authorize']) {
    const request = { id: 'call', method, params: {} };
    validateApplicationRequest(request, manifest);
    assert.throws(() => validateApplicationRequest(request, { ...manifest, application: { ...manifest.application, capabilities: ['state'] } }));
  }
  assert.throws(() => validateApplicationRequest({ id: 'call', method: 'background.configure', params: { shell: 'echo bad' } }, manifest));
  assert.throws(() => validateApplicationRequest({ id: 'call', method: 'notifications.authorize', params: { granted: true } }, manifest));
});

test('background result validation never permits shell, model, navigation or authorization effects', () => {
  const event = { id: 'background.updated', origin: 'applicationBackground', source: 'observer', value: '{"id":"observer","key":"city.one"}' };
  const notification = { type: 'notification.post', value: JSON.stringify({ id: 'rain.one', title: 'Weather', body: 'Rain possible' }) };
  validateResult({ ...result(activity), effects: [notification] }, manifest, null, event);
  for (const effect of [{ type: 'notification.authorize', value: '' }, { type: 'openURL', value: 'https://example.com' },
    { type: 'surface.open', value: 'popover' }, { type: 'exec.request', value: '{}' }, { type: 'model.request', value: '{}' }]) {
    assert.throws(() => validateResult({ ...result(activity), effects: [effect] }, manifest, 'pretend-user', event));
  }
  assert.throws(() => validateResult({ ...result(activity), effects: [notification] }, { ...manifest, permissions: { ...manifest.permissions, notifications: false } }, null, event));
  assert.throws(() => validateResult({ ...result(activity), effects: [notification] }, manifest, null, { ...event, id: 'forged' }));
});

test('actual injected client sends bounded background configuration and notification bridge methods', async () => {
  const posts = [];
  const context = { TextEncoder, Uint32Array, Math, Object, Map, Set, Promise, Error, Number, JSON,
    setTimeout: () => 1, clearTimeout: () => {},
    webkit: { messageHandlers: { cliperx: { postMessage: message => posts.push(message) } } } };
  context.window = context;
  vm.runInNewContext(await readFile(new URL('../lib/application.js', import.meta.url), 'utf8'), context);
  const params = { id: 'observer', key: 'city.one', intervalSeconds: 1800, request: { url: 'https://example.com/weather', method: 'GET' } };
  for (const [call, expected] of [[() => context.cliperx.background.configure(params), 'background.configure'],
    [() => context.cliperx.background.status({ id: 'observer' }), 'background.status'],
    [() => context.cliperx.background.remove({ id: 'observer' }), 'background.remove'],
    [() => context.cliperx.notifications.status(), 'notifications.status'],
    [() => context.cliperx.notifications.authorize(), 'notifications.authorize'],
    [() => context.cliperx.navigation.openExternal({url:'https://open-meteo.com/'}), 'navigation.openExternal']]) {
    const promise = call(), message = posts.at(-1);
    assert.equal(message.method, expected);
    validateApplicationRequest(message, manifest);
    context.__cliperxReceive({ id: message.id, result: null });
    assert.equal(await promise, null);
  }
});
