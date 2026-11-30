#!/usr/bin/env node
// Public archives come from one committed SDK and a matching, inspectable host.
import { readFile, writeFile, mkdir, stat } from 'node:fs/promises';
import { createHash } from 'node:crypto';
import { execFileSync } from 'node:child_process';
import path from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';
import { assert } from '../lib/contract.mjs';
import { readSDKCapabilities, readAppCapabilities } from '../lib/capabilities.mjs';

const root = fileURLToPath(new URL('..', import.meta.url));
const sha256 = bytes => createHash('sha256').update(bytes).digest('hex');

export function validateDelivery(release, packageVersion, sdk, host) {
  assert(release.schemaVersion === 1 && ['preview', 'stable'].includes(release.channel), 'Invalid SDK release metadata');
  assert(release.sdkVersion === packageVersion, 'SDK package version differs from release metadata');
  assert(sdk.catalog.status === 'available' && host.catalog.status === 'available', 'Both SDK and host need a capability catalog');
  assert(release.widgetAPI.minimum === sdk.catalog.widgetAPI.minimum
    && release.widgetAPI.maximum === sdk.catalog.widgetAPI.maximum, 'SDK API range differs from release metadata');
  assert(sdk.catalog.sha256 === host.catalog.sha256, 'SDK and host capability catalogs differ');
  assert(host.targetHost.appVersion === release.host.version && host.targetHost.hostBuild === release.host.build
    && host.targetHost.bundleID === release.host.bundleID, 'Host version, build or bundle ID differs from release metadata');
  for (const url of [release.archiveURL, release.host.downloadURL]) {
    const parsed = new URL(url);
    assert(parsed.protocol === 'https:' && !parsed.username && !parsed.password, 'Release downloads require HTTPS');
  }
}

async function main() {
  const flags = Object.fromEntries(process.argv.slice(2).reduce((pairs, value, index, args) => {
    if (value.startsWith('--')) pairs.push([value.slice(2), args[index + 1]]);
    return pairs;
  }, []));
  assert(flags.app && flags.dmg && flags.out, 'Usage: node bin/package-sdk.mjs --app APP --dmg DMG --out DIRECTORY');
  const release = JSON.parse(await readFile(path.join(root, 'release.json'), 'utf8'));
  const pkg = JSON.parse(await readFile(path.join(root, 'package.json'), 'utf8'));
  const sdk = await readSDKCapabilities();
  const host = await readAppCapabilities(flags.app);
  validateDelivery(release, pkg.version, sdk, host);
  const git = (...args) => execFileSync('git', args, { cwd: root, encoding: 'utf8' }).trim();
  assert(!git('status', '--porcelain', '--untracked-files=no'), 'Commit SDK changes before creating the public archive');
  const sourceRevision = git('rev-parse', 'HEAD');
  const out = path.resolve(flags.out);
  await mkdir(out, { recursive: true });
  const archivePath = path.join(out, path.basename(new URL(release.archiveURL).pathname));
  execFileSync('git', ['archive', '--format=zip', '--prefix=cliperx-widgets/', '--output', archivePath, sourceRevision], { cwd: root });
  const archive = await readFile(archivePath);
  const dmg = await readFile(path.resolve(flags.dmg));
  const metadata = {
    ...release, sourceRepository: 'https://github.com/hanhang-han/cliperx-widgets', sourceRevision,
    archiveSHA256: sha256(archive), archiveBytes: archive.length,
    capabilityCatalogSHA256: sdk.catalog.sha256,
    host: { ...release.host, sha256: sha256(dmg), bytes: (await stat(path.resolve(flags.dmg))).size }
  };
  await writeFile(path.join(out, 'cliperx-widgets-release.json'), JSON.stringify(metadata, null, 2) + '\n');
  console.log(JSON.stringify({ archivePath, ...metadata }, null, 2));
}

if (process.argv[1] && import.meta.url === pathToFileURL(path.resolve(process.argv[1])).href) {
  main().catch(error => { console.error(error.message); process.exitCode = 1; });
}
