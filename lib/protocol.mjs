import vm from 'node:vm';
import { createHash } from 'node:crypto';
import { readFile, mkdir, writeFile, readdir, lstat } from 'node:fs/promises';
import path from 'node:path';

export const bootstrap = 'var __widgetDefinition; function defineWidget(definition) { __widgetDefinition = definition; }';
export const evaluate = `(function () {
  if (!__widgetDefinition || typeof __widgetDefinition.render !== 'function') throw new Error('Missing defineWidget/render');
  var effects = [];
  if (typeof __event !== 'undefined' && __event !== null) {
    if (typeof __widgetDefinition.onEvent !== 'function') throw new Error('Missing onEvent');
    const update = __widgetDefinition.onEvent(__event, __context) || {};
    if (update.state !== undefined) __context.state = update.state;
    effects = update.effects || [];
  } else if (__action !== null) {
    if (typeof __widgetDefinition.onAction !== 'function') throw new Error('Missing onAction');
    var update = __widgetDefinition.onAction(__action, __context) || {};
    if (update.state !== undefined) __context.state = update.state;
    effects = update.effects || [];
  }
  return JSON.stringify({ view: __widgetDefinition.render(__context), state: __context.state, effects: effects });
})()`;

export { assert, validHost, sourceURL, validateManifest, validateTask, renderTask, validateResult, validateMetadata, validateEntry, validateField, validateFieldValue, validateBlocks, validateAppearance, validateImage, validateAssets, validateSurface, validateFileRequest, validateModelRequest, validateModelResponse, validatePlatform, validatePlatformRecordSchema, validatePlatformRecord, validatePlatformEvent, validateExecRequest, validateApplication, validateWebFiles, validWebFilePath, validateApplicationRequest, validatePackage } from './contract.mjs';
import { assert, sourceURL, validateManifest, validateResult, validateAssets, validateWebFiles, validWebFilePath, validatePackage } from './contract.mjs';
export const digest = data => createHash('sha256').update(data).digest('hex');

async function projectWebFiles(directory) {
  const web = path.join(directory, 'web');
  let folder;
  try { folder = await lstat(web); } catch (error) { if (error.code !== 'ENOENT') throw error; }
  if (!folder) {
    const file = path.join(directory, 'webFiles.json');
    let info;
    try { info = await lstat(file); } catch (error) { if (error.code === 'ENOENT') return undefined; throw error; }
    assert(info.isFile() && !info.isSymbolicLink() && info.size <= 6291456, 'Use a real, bounded webFiles.json');
    return JSON.parse(new TextDecoder('utf-8', { fatal: true }).decode(await readFile(file)));
  }
  assert(folder.isDirectory() && !folder.isSymbolicLink(), 'Use a real web/ directory');
  const files = Object.create(null);
  let entries = 0;
  let total = 0;
  async function visit(root, prefix = '') {
    for (const name of (await readdir(root)).sort()) {
      assert(++entries <= 256, 'Web source tree has too many entries');
      const relative = prefix + name;
      const file = path.join(root, name);
      const info = await lstat(file);
      assert(!info.isSymbolicLink(), 'Web files cannot use symbolic links');
      if (info.isDirectory()) {
        assert(Buffer.byteLength(relative) <= 240, 'Web directory path is too long');
        await visit(file, relative + '/');
      } else {
        assert(info.isFile() && validWebFilePath(relative) && info.size <= 524288 && Object.keys(files).length < 64, 'Invalid or oversized Web source file');
        const bytes = await readFile(file);
        total += bytes.length;
        assert(bytes.length <= 524288 && total <= 2097152, 'Web sources exceed the byte quota');
        files[relative] = new TextDecoder('utf-8', { fatal: true }).decode(bytes);
      }
    }
  }
  await visit(web);
  return files;
}

export async function loadProject(directory) {
  const manifest = validateManifest(JSON.parse(await readFile(path.join(directory, 'manifest.json'), 'utf8')));
  const native = manifest.presentation != null && manifest.presentation.card !== 'standard';
  let script = '';
  try { script = await readFile(path.join(directory, 'widget.js'), 'utf8'); }
  catch (error) { if (!native || error.code !== 'ENOENT') throw error; }
  assert(native ? script.length === 0 : Buffer.byteLength(script) > 0, 'Native cards use a manifest, standard cards require widget.js');
  assert(Buffer.byteLength(script) <= 131072, 'Script must fit in 128 KB');
  if (!native) preview({ manifest, script }, defaultContext(manifest));
  let assets;
  try { assets = JSON.parse(await readFile(path.join(directory, 'assets.json'), 'utf8')); }
  catch (error) { if (error.code !== 'ENOENT') throw error; }
  validateAssets(manifest, assets);
  const webFiles = manifest.apiVersion >= 18 ? await projectWebFiles(directory) : undefined;
  validateWebFiles(manifest, webFiles);
  const pkg = { formatVersion: 1, manifest, script, ...(assets ? { assets } : {}), ...(webFiles === undefined ? {} : { webFiles }) };
  validatePackage(pkg);
  return pkg;
}

export function preview(pkg, context, action = null, event = null) {
  if (pkg.manifest.presentation != null && pkg.manifest.presentation.card !== 'standard') {
    assert(action == null, 'Native controls are exercised in the App');
    return { view: { title: pkg.manifest.name, value: '由原生宿主渲染' }, state: {}, effects: [],
      presentation: pkg.manifest.presentation, previewKind: 'declaration' };
  }
  assert(event == null || pkg.manifest.apiVersion >= 7 && pkg.manifest.presentation?.workspace === 'app', 'Events require API 7 app workspace');
  const sandbox = Object.create(null);
  // Local developer preview. The application uses its signed, sandboxed JavaScriptCore helper.
  sandbox.__context = structuredClone(context);
  sandbox.__action = action;
  sandbox.__event = event;
  const script = new vm.Script(`${bootstrap}\n${pkg.script}\n${evaluate}`, { filename: 'widget.js' });
  const output = script.runInNewContext(sandbox, { timeout: 500 });
  return validateResult(JSON.parse(output), pkg.manifest, action ?? (['input', 'file', 'timer', 'navigation', 'model', 'application'].includes(event?.origin) ? null : event?.id), event);
}

export async function pack(directory, outputDirectory) {
  const pkg = await loadProject(directory);
  const data = Buffer.from(`${JSON.stringify(pkg, null, 2)}\n`);
  assert(data.length <= (pkg.manifest.apiVersion >= 18 ? 6291456 : 2097152), 'Package exceeds the API size limit');
  await mkdir(outputDirectory, { recursive: true });
  const filename = `${pkg.manifest.id}-${pkg.manifest.version}.cliperxwidget`;
  const file = path.resolve(outputDirectory, filename);
  await writeFile(file, data);
  return { pkg, file, filename, sha256: digest(data) };
}


export function defaultContext(manifest, overrides = {}) {
  return { now: new Date().toISOString(), settings: Object.fromEntries((manifest.settings ?? []).map(field => [field.key, field.default])),
    state: {}, data: {}, errors: {}, ...overrides };
}
