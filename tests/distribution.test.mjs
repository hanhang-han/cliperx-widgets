import test from 'node:test';
import assert from 'node:assert/strict';
import { validateDelivery } from '../bin/package-sdk.mjs';

const release = {
  schemaVersion: 1, sdkVersion: '0.5.0', channel: 'preview', widgetAPI: { minimum: 1, maximum: 18 },
  archiveURL: 'https://cliperx.com/downloads/cliperx-widgets-api18.zip',
  host: { version: '4.0.18', build: '57', bundleID: 'com.clipnote.mac', downloadURL: 'https://update.cliperx.com/CliperX-4.0.18.dmg' }
};
const sdk = { catalog: { status: 'available', sha256: 'catalog18', widgetAPI: { minimum: 1, maximum: 18 } } };
const host = { catalog: { status: 'available', sha256: 'catalog18' },
  targetHost: { appVersion: '4.0.18', hostBuild: '57', bundleID: 'com.clipnote.mac' } };

test('public delivery requires the actual SDK and host baseline to match', () => {
  assert.doesNotThrow(() => validateDelivery(release, '0.5.0', sdk, host));
  assert.throws(() => validateDelivery(release, '0.4.0', sdk, host), /package version/);
  assert.throws(() => validateDelivery(release, '0.5.0', sdk, { ...host, targetHost: { ...host.targetHost, hostBuild: '56' } }), /Host version/);
});

test('identical display versions cannot hide a missing or different capability catalog', () => {
  assert.throws(() => validateDelivery(release, '0.5.0', sdk, { ...host, catalog: { status: 'missing' } }), /capability catalog/);
  assert.throws(() => validateDelivery(release, '0.5.0', sdk, { ...host, catalog: { status: 'available', sha256: 'catalog6' } }), /catalogs differ/);
  assert.throws(() => validateDelivery({ ...release, widgetAPI: { minimum: 1, maximum: 6 } }, '0.5.0', sdk, host), /API range/);
});
