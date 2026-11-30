import { readFile, realpath, stat } from 'node:fs/promises';
import { createHash } from 'node:crypto';
import { execFileSync } from 'node:child_process';
import path from 'node:path';
import { assert } from './contract.mjs';
import { applicationMethodCapabilities } from './contract.mjs';

const sdkCatalog = new URL('./capabilities.json', import.meta.url);
const hash = bytes => createHash('sha256').update(bytes).digest('hex');
const identifier = value => typeof value === 'string' && /^[A-Za-z][A-Za-z0-9_]*$/.test(value);
const object = value => value != null && typeof value === 'object' && !Array.isArray(value);
const unknownStates = { support: 'unknown', declaration: 'unknown', authorization: 'unknown', availability: 'unknown' };

/** Metadata validation only. Bindings and references are never evaluated as code. */
export function validateCapabilityCatalog(value) {
  assert(object(value) && value.schemaVersion === 1, 'Unsupported capability catalog schema');
  assert(value.coverage === 'listed-only', 'Unsupported capability catalog coverage');
  assert(object(value.widgetAPI) && Number.isInteger(value.widgetAPI.minimum) && value.widgetAPI.minimum >= 1
    && Number.isInteger(value.widgetAPI.maximum) && value.widgetAPI.maximum >= value.widgetAPI.minimum, 'Invalid catalog Widget API range');
  assert(Array.isArray(value.capabilities) && value.capabilities.length <= 1000, 'Invalid capability list');
  const ids = new Set();
  const typeRef = ref => assert(object(ref) && identifier(ref.symbol)
    && (ref.member == null || Array.isArray(ref.member) && ref.member.length > 0 && ref.member.every(identifier))
    && (ref.pick == null || Array.isArray(ref.pick) && ref.pick.length > 0 && ref.pick.every(identifier)), 'Invalid capability typeRef');
  for (const descriptor of value.capabilities) {
    assert(object(descriptor) && typeof descriptor.id === 'string' && /^[A-Za-z][A-Za-z0-9_.-]{0,119}$/.test(descriptor.id)
      && !ids.has(descriptor.id), 'Invalid or duplicate capability ID');
    ids.add(descriptor.id);
    assert(Number.isInteger(descriptor.revision) && descriptor.revision >= 1, 'Invalid capability revision');
    assert(['render', 'state', 'snapshot', 'effect'].includes(descriptor.kind), 'Invalid capability kind');
    assert(Number.isInteger(descriptor.minimumManifestAPI) && descriptor.minimumManifestAPI >= 1
      && descriptor.minimumManifestAPI <= value.widgetAPI.maximum, 'Invalid capability manifest API');
    assert(Array.isArray(descriptor.permissionRefs) && descriptor.permissionRefs.every(identifier), 'Invalid capability permission references');
    assert(descriptor.requires == null || Array.isArray(descriptor.requires)
      && descriptor.requires.every(id => typeof id === 'string'), 'Invalid capability dependencies');
    assert(Array.isArray(descriptor.validatorRefs) && descriptor.validatorRefs.length > 0, 'Missing capability validator references');
    for (const ref of descriptor.validatorRefs) assert(object(ref) && ref.module === 'contract' && identifier(ref.export), 'Invalid capability validatorRef');
    for (const binding of [descriptor.input, descriptor.output, descriptor.sourceChoices].filter(Boolean)) {
      assert(object(binding) && typeof binding.binding === 'string', 'Invalid capability binding');
      typeRef(binding.typeRef);
      if (binding.valueTypeRef) typeRef(binding.valueTypeRef);
    }
    assert(typeof descriptor.docs === 'string' && !path.isAbsolute(descriptor.docs)
      && !descriptor.docs.split('/').includes('..'), 'Invalid capability documentation reference');
  }
  // A listed-only catalog may omit a dependency descriptor; omission remains unknown.
  return value;
}

async function boundedRead(file) {
  assert((await stat(file)).size <= 1048576, 'Capability metadata exceeds 1 MiB');
  const bytes = await readFile(file);
  assert(bytes.length <= 1048576, 'Capability metadata exceeds 1 MiB');
  return bytes;
}

async function catalogReport(file, source, targetHost) {
  const report = { source, targetHost, catalog: { status: 'missing', schemaVersion: null, sha256: null, coverage: null }, capabilities: [], warnings: [] };
  let bytes;
  try { bytes = await boundedRead(file); }
  catch (error) {
    if (error.code !== 'ENOENT') throw error;
    report.warnings.push('The target has no capability catalog; feature support is unknown.');
    return report;
  }
  report.catalog.sha256 = hash(bytes);
  try {
    const catalog = JSON.parse(bytes.toString('utf8'));
    report.catalog.schemaVersion = catalog?.schemaVersion ?? null;
    if (catalog?.schemaVersion !== 1) {
      report.catalog.status = 'unsupported-schema';
      report.warnings.push('This SDK cannot interpret the target catalog schema; feature support is unknown.');
      return report;
    }
    validateCapabilityCatalog(catalog);
    report.catalog = { status: 'available', schemaVersion: catalog.schemaVersion, sha256: hash(bytes), coverage: catalog.coverage, widgetAPI: catalog.widgetAPI };
    if (targetHost) targetHost.apiVersion = catalog.widgetAPI.maximum;
    report.capabilities = catalog.capabilities.map(descriptor => ({ ...descriptor, ...unknownStates,
      support: targetHost ? 'supported' : 'unknown', evidence: source }));
  } catch (error) {
    report.catalog.status = 'invalid';
    report.warnings.push(`Invalid capability catalog: ${error.message}. Feature support is unknown.`);
  }
  return report;
}

export async function readSDKCapabilities() {
  const report = await catalogReport(sdkCatalog, 'sdk-reference', null);
  assert(report.catalog.status === 'available', 'The SDK capability reference is missing or invalid');
  return report;
}

// XML plist reading keeps bundle inspection usable in cross-platform SDK checks.
// Binary plists use macOS plutil solely as a read-only decoder, never open/launch.
function parseXMLPlist(xml) {
  const tokens = xml.replace(/<\?[\s\S]*?\?>|<!--[\s\S]*?-->|<!DOCTYPE[^>]*>/g, '').match(/<[^>]*>|[^<]+/g) ?? [];
  let cursor = 0;
  let nodes = 0;
  const whitespace = () => { while (cursor < tokens.length && /^\s*$/.test(tokens[cursor])) cursor++; };
  const decode = value => value.replace(/&(#x[0-9a-f]+|#\d+|amp|lt|gt|quot|apos);/gi, (_, entity) => {
    if (entity[0] === '#') return String.fromCodePoint(parseInt(entity.slice(entity[1].toLowerCase() === 'x' ? 2 : 1), entity[1].toLowerCase() === 'x' ? 16 : 10));
    return { amp: '&', lt: '<', gt: '>', quot: '"', apos: "'" }[entity];
  });
  const read = (depth = 0) => {
    whitespace();
    assert(depth <= 32 && ++nodes <= 10000, 'Info.plist is too complex');
    const opening = tokens[cursor++] ?? '';
    const match = /^<(dict|array|string|key|integer|real|data|date|true|false)\s*(\/)?>$/.exec(opening);
    assert(match, 'Invalid XML Info.plist');
    const tag = match[1];
    if (tag === 'true' || tag === 'false') { assert(match[2], 'Invalid plist boolean'); return tag === 'true'; }
    if (match[2]) return tag === 'dict' ? Object.create(null) : tag === 'array' ? [] : '';
    if (tag === 'dict' || tag === 'array') {
      const value = tag === 'dict' ? Object.create(null) : [];
      while (true) {
        whitespace();
        if (tokens[cursor] === `</${tag}>`) { cursor++; return value; }
        if (tag === 'array') value.push(read(depth + 1));
        else {
          assert(tokens[cursor] === '<key>' || tokens[cursor] === '<key/>', 'Invalid plist dictionary key');
          const key = read(depth + 1);
          assert(!Object.hasOwn(value, key), 'Duplicate Info.plist key');
          value[key] = read(depth + 1);
        }
      }
    }
    const text = tokens[cursor] === `</${tag}>` ? '' : tokens[cursor++];
    assert(typeof text === 'string' && !text.includes('<') && tokens[cursor++] === `</${tag}>`, 'Invalid plist value');
    return tag === 'integer' || tag === 'real' ? Number(text) : decode(text);
  };
  whitespace();
  assert(/^<plist(?:\s[^>]*)?>$/.test(tokens[cursor++] ?? ''), 'Invalid Info.plist root');
  const value = read();
  whitespace();
  assert(tokens[cursor++] === '</plist>' && object(value), 'Invalid Info.plist dictionary');
  whitespace();
  assert(cursor === tokens.length, 'Unexpected Info.plist content');
  return value;
}

export async function readAppCapabilities(app) {
  const bundlePath = await realpath(path.resolve(app));
  assert((await stat(bundlePath)).isDirectory(), 'Pass an App bundle directory');
  const bytes = await boundedRead(path.join(bundlePath, 'Contents/Info.plist'));
  let info;
  if (bytes.subarray(0, 8).toString() === 'bplist00') {
    assert(process.platform === 'darwin', 'Binary Info.plist inspection requires macOS');
    info = JSON.parse(execFileSync('/usr/bin/plutil', ['-convert', 'json', '-o', '-', '--', '-'], { input: bytes, maxBuffer: 1048576, timeout: 3000 }).toString());
  } else info = parseXMLPlist(bytes.toString('utf8'));
  const string = key => typeof info[key] === 'string' ? info[key] : null;
  const targetHost = { bundlePath, bundleID: string('CFBundleIdentifier'), appVersion: string('CFBundleShortVersionString'),
    hostBuild: typeof info.CFBundleVersion === 'number' ? String(info.CFBundleVersion) : string('CFBundleVersion'), apiVersion: null };
  return catalogReport(path.join(bundlePath, 'Contents/Resources/capabilities.json'), 'app-bundle', targetHost);
}

export async function queryCapabilities({ app, offline = false } = {}) {
  assert(!(app && offline), 'Choose --offline or --app, not both');
  return app ? readAppCapabilities(app) : readSDKCapabilities();
}

/** Describe declarations and already-observed offline output, without running extra code. */
export function compareCapabilities(checked, reference, target = null) {
  const { pkg, result, actions } = checked;
  const manifest = pkg.manifest;
  const found = new Map();
  const record = (id, evidence, required = true) => {
    const item = found.get(id) ?? { evidence: [], required: false };
    if (!item.evidence.includes(evidence)) item.evidence.push(evidence);
    item.required ||= required;
    found.set(id, item);
  };
  if (pkg.script) record('data.state', 'observed:result.state');
  if (manifest.permissions.systemMetrics) record('system.storage.capacity', 'declared:permissions.systemMetrics', false);
  if (manifest.permissions.modelGeneration) record('ai.model.request', 'declared:permissions.modelGeneration');
  if (manifest.application) {
    record('application.' + manifest.application.runtime, 'declared:application.runtime');
    record('application.bridge', 'declared:application');
    if (manifest.application.capabilities.includes('navigation') && manifest.permissions.openURL) record('application.externalNavigation', 'declared:application.navigation-and-openURL', false);
    for (const capability of manifest.application.capabilities) record('application.' + capability, 'declared:application.capabilities');
  }
  const permissionCapabilities = { network: 'network.http', fileAccess: 'files.access', fileRead: 'file.read', fileWrite: 'file.write',
    imageImport: 'image.import', systemMetrics: 'system.metrics', metrics: 'system.metrics', calendar: 'system.calendar', reminders: 'system.reminders',
    clipboardRead: 'clipboard.read', localData: 'local.data', processSummary: 'system.processes', networkInfo: 'system.network',
    deviceInfo: 'system.device', frontmostApp: 'system.frontmost', keyboardUsage: 'keyboard.usage' };
  for (const [key, id] of Object.entries(permissionCapabilities)) {
    const value = manifest.permissions[key];
    if (Array.isArray(value) ? value.length : value === true) record(id, 'declared:permissions.' + key, key !== 'network' || Object.keys(manifest.sources ?? {}).length > 0);
  }
  const platformCapabilities = { datasets: 'platform.datasets', operations: 'platform.operations', schedules: 'jobs.daily', localExecution: 'local.execution' };
  const unmappedPlatform = [];
  for (const [key, id] of Object.entries(platformCapabilities)) if (manifest.platform?.[key]?.length) {
    record(id, 'declared:platform.' + key);
    if (!reference.capabilities.some(item => item.id === id)) unmappedPlatform.push(key);
  }
  const visit = (node, source) => {
    if (!node) return;
    record('ui.surface', source);
    if (node.background != null) record('ui.surface.background', source + '.background');
    if (node.fontDesign != null) record('ui.surface.fontDesign', source + '.fontDesign');
    if (node.submitEvent != null) record('ui.surface.input.submit', source + '.submitEvent');
    if (node.imageSequence != null) record('ui.imageSequence', source + '.imageSequence');
    for (const child of node.children ?? []) visit(child, source);
  };
  for (const [index, output] of [result, ...actions].entries()) {
    if (output.view?.activity?.template === 'summary') record('ui.islandSummary', 'observed:view.activity.summary');
    visit(output.view?.surface, index === 0 ? 'observed:render.surface' : 'observed:action.' + actions[index - 1].id + '.surface');
    if (output.effects?.some(effect => effect.type === 'model.request')) record('ai.model.request', 'observed:effect.model.request');
    for (const effect of output.effects ?? []) if (effect.type === 'application.request') {
      record('application.bridge', 'observed:effect.application.request');
      const method = JSON.parse(effect.value).method;
      if (method === 'navigation.openExternal') record('application.externalNavigation', 'observed:effect.' + method);
      if (applicationMethodCapabilities[method]) record('application.' + applicationMethodCapabilities[method], 'observed:effect.' + method);
    }
  }
  const hostAPI = target?.catalog.status === 'available' ? target.catalog.widgetAPI : null;
  const apiUnsupported = hostAPI && (manifest.apiVersion < hostAPI.minimum || manifest.apiVersion > hostAPI.maximum);
  const requirements = reference.capabilities.filter(descriptor => found.has(descriptor.id)).map(descriptor => {
    const detection = found.get(descriptor.id);
    const implemented = target?.catalog.status === 'available' && target.capabilities.find(item => item.id === descriptor.id);
    let support = 'unknown';
    let reason = target ? 'capability-not-listed' : 'no-target-host';
    if (target && target.catalog.status !== 'available') reason = 'target-catalog-' + target.catalog.status;
    if (hostAPI && descriptor.minimumManifestAPI > hostAPI.maximum) { support = 'unsupported'; reason = 'capability-api-out-of-range'; }
    else if (implemented) {
      support = implemented.revision >= descriptor.revision ? 'supported' : 'unsupported';
      reason = support === 'supported' ? 'listed-in-target-catalog' : 'capability-revision-too-old';
    }
    return { id: descriptor.id, revision: descriptor.revision, required: detection.required, support,
      declaration: descriptor.id === 'data.state' ? 'implicit' : 'declared', authorization: 'unknown', availability: 'unknown',
      reason, evidence: detection.evidence };
  });
  const active = value => Array.isArray(value) ? value.length > 0 : object(value) ? Object.values(value).some(active) : value === true;
  const unmappedPermissions = Object.entries(manifest.permissions).filter(([key, value]) => active(value)
    && !['systemMetrics', 'modelGeneration', ...Object.keys(permissionCapabilities)].includes(key)).map(([key]) => key);
  const required = requirements.filter(item => item.required);
  const status = apiUnsupported || required.some(item => item.support === 'unsupported') ? 'incompatible'
    : !hostAPI || unmappedPermissions.length || unmappedPlatform.length || required.some(item => item.support === 'unknown') ? 'unknown' : 'compatible';
  return { source: target?.source ?? 'sdk-reference', targetHost: target?.targetHost ?? null,
    catalog: target?.catalog ?? reference.catalog, coverage: 'declared-and-observed', unmappedPermissions, unmappedPlatform,
    compatibility: { status, scope: 'listed-requirements', requiredAPI: manifest.apiVersion,
      ...(apiUnsupported ? { reason: 'manifest-api-out-of-range' } : {}) }, requirements,
    warnings: [...(target?.warnings ?? []), ...(unmappedPermissions.length ? ['Some declared permissions are outside this listed-only catalog.'] : [])],
    limitations: ['Conditional events and arbitrary JavaScript branches are not exhaustively inspected.',
      'systemMetrics declares access to a broad snapshot; it does not prove that disk capacity is required.',
      'Authorization and current availability have not been probed.'] };
}

/** Additive receipt metadata strengthens evidence; old receipts remain accepted. */
export async function verifyDevelopmentReceipt(receipt, expected, target = null) {
  assert(receipt.requestID === expected.requestID && receipt.id === expected.id, 'Host receipt does not match this widget');
  assert(Number.isInteger(receipt.apiVersion) && receipt.apiVersion >= expected.requiredAPI, 'Host API does not support this component');
  for (const key of ['hostBuild', 'bundleID', 'bundlePath']) if (receipt[key] != null) assert(typeof receipt[key] === 'string', `Invalid host receipt ${key}`);
  if (receipt.catalogSchemaVersion != null) assert(Number.isInteger(receipt.catalogSchemaVersion) && receipt.catalogSchemaVersion >= 1, 'Invalid host receipt catalog schema');
  if (receipt.catalogSHA256 != null) assert(typeof receipt.catalogSHA256 === 'string' && /^[a-f0-9]{64}$/.test(receipt.catalogSHA256), 'Invalid host receipt catalog digest');
  let bundle = 'unknown';
  let catalog = 'unknown';
  if (target?.targetHost && receipt.bundlePath) {
    assert(await realpath(receipt.bundlePath) === target.targetHost.bundlePath, 'Host receipt came from a different App bundle');
    bundle = 'matched';
  }
  if (target?.targetHost) for (const key of ['bundleID', 'hostBuild', 'appVersion']) {
    if (receipt[key] != null && target.targetHost[key] != null) assert(receipt[key] === target.targetHost[key], `Host receipt ${key} does not match the requested App bundle`);
  }
  if (target?.catalog.sha256 && receipt.catalogSHA256) {
    assert(receipt.catalogSHA256 === target.catalog.sha256, 'Host catalog digest does not match the requested App bundle');
    if (receipt.catalogSchemaVersion != null && target.catalog.schemaVersion != null) assert(receipt.catalogSchemaVersion === target.catalog.schemaVersion, 'Host catalog schema does not match the requested App bundle');
    catalog = 'matched';
  }
  return { bundle, catalog };
}
