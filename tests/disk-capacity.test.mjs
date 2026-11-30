import test from 'node:test';
import assert from 'node:assert/strict';
import { loadProject, defaultContext, preview } from '../lib/protocol.mjs';
const pkg = await loadProject(new URL('../examples/disk-capacity/', import.meta.url).pathname);
test('capacity distinguishes missing values from real zero and states its volume/time basis', () => {
  const now = '2026-11-29T03:00:00Z';
  const render = metrics => preview(pkg, defaultContext(pkg.manifest, { now, metrics }));
  assert.equal(render(undefined).view.value, '暂不可用');
  assert.equal(render({ diskTotal: 512 * 1024 ** 3 }).view.value, '暂不可用');
  assert.equal(render({ diskTotal: 512 * 1024 ** 3, diskAvailable: 0 }).view.value, '0.0 GiB 可用');
  const output = render({ diskTotal: 512 * 1024 ** 3, diskAvailable: 128 * 1024 ** 3 });
  assert.equal(output.view.value, '128.0 GiB 可用');
  assert.match(output.view.subtitle, /home-volume/);
  assert(output.view.details.some(row => row.value.includes('important-usage')));
  assert.equal(output.view.details.find(row => row.label === '更新时间').value, now);
  assert.deepEqual(output.effects, []);
  assert.equal(pkg.manifest.permissions.systemMetrics, true);
  assert(!pkg.manifest.permissions.modelGeneration);
});
