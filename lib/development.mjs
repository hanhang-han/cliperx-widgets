import { readFile, writeFile, mkdir, rename, lstat, symlink, readlink, realpath, unlink } from 'node:fs/promises';
import { randomUUID } from 'node:crypto';
import { spawnSync } from 'node:child_process';
import os from 'node:os';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { assert, digest, loadProject, defaultContext, preview } from './protocol.mjs';
import { compareCapabilities, readAppCapabilities, readSDKCapabilities, verifyDevelopmentReceipt } from './capabilities.mjs';

export const workshopDirectory = () => path.join(os.homedir(), 'Library/Application Support/com.clipnote.app/WidgetWorkshop');
async function realDirectory(directory) {
  await mkdir(directory, { recursive: true });
  const info = await lstat(directory);
  assert(info.isDirectory() && !info.isSymbolicLink(), `Use a real directory: ${directory}`);
}
async function atomicWrite(file, data) {
  const temporary = `${file}.${randomUUID()}.tmp`;
  await writeFile(temporary, data, { mode: 0o600, flag: 'wx' });
  await rename(temporary, file);
}
function visualWarnings(pkg, view) {
  const manifest = pkg.manifest;
  if (manifest.presentation?.card && manifest.presentation.card !== 'standard') return [];
  const hasAppearance = manifest.appearance && Object.keys(manifest.appearance).length > 0;
  const hasImage = !!view.image || !!view.coverText;
  const hasActivity = !!view.activity;
  const visualKinds = new Set(['progress', 'heatmap', 'image', 'imageGrid', 'ranking']);
  let visualNodes = 0;
  const visit = node => {
    if (!node || typeof node !== 'object') return;
    if (visualKinds.has(node.kind)) visualNodes += 1;
    for (const child of node.children ?? []) visit(child);
  };
  visit(view.surface);
  if (!hasAppearance && !hasImage && !hasActivity && visualNodes === 0) {
    return ['视觉底线：当前组件没有 appearance、图片/刘海活动，也没有 progress/heatmap/image 等图形节点；纯文字方案容易像系统工具。见 references/visual-ambition.md。'];
  }
  return [];
}

export async function checkProject(directory, fixture = {}, { app } = {}) {
  const pkg = await loadProject(directory);
  const context = defaultContext(pkg.manifest, fixture);
  const result = preview(pkg, context);
  const actions = [];
  if (pkg.script) for (const action of result.view.actions ?? []) {
    const output = preview(pkg, { ...context, state: result.state }, action.id);
    actions.push({ id: action.id, effects: output.effects, view: output.view });
  }
  const checked = { pkg, result, actions, warnings: visualWarnings(pkg, result.view) };
  checked.capabilities = compareCapabilities(checked, await readSDKCapabilities(), app ? await readAppCapabilities(app) : null);
  return checked;
}
export async function stageDevelopment(directory, { root = workshopDirectory() } = {}) {
  const checked = await checkProject(directory);
  const pkg = checked.pkg;
  const development = path.join(root, 'Development');
  await realDirectory(development);
  const target = path.join(development, pkg.manifest.id);
  await realDirectory(target);
  const manifest = Buffer.from(`${JSON.stringify(pkg.manifest, null, 2)}\n`);
  const script = Buffer.from(pkg.script);
  const assetData = pkg.assets ? Buffer.from(JSON.stringify(pkg.assets) + '\n') : null;
  const webData = pkg.webFiles ? Buffer.from(JSON.stringify(pkg.webFiles) + '\n') : null;
  if (path.resolve(directory) !== target) {
    // Publish the manifest last. The host retains the last good revision during saves.
    await atomicWrite(path.join(target, 'widget.js'), script);
    if (assetData) await atomicWrite(path.join(target, 'assets.json'), assetData);
    else await unlink(path.join(target, 'assets.json')).catch(error => { if (error.code !== 'ENOENT') throw error; });
    if (webData) await atomicWrite(path.join(target, 'webFiles.json'), webData);
    else await unlink(path.join(target, 'webFiles.json')).catch(error => { if (error.code !== 'ENOENT') throw error; });
    await atomicWrite(path.join(target, 'manifest.json'), manifest);
  }
  const actualManifest = await readFile(path.join(target, 'manifest.json'));
  const actualScript = pkg.script ? await readFile(path.join(target, 'widget.js')) : Buffer.alloc(0);
  const requestID = randomUUID();
  const requests = path.join(development, '.requests');
  const receipts = path.join(development, '.receipts');
  await realDirectory(requests);
  await realDirectory(receipts);
  // When authoring directly in Development, publish the current web/ tree as the host snapshot too.
  if (path.resolve(directory) === target && webData) await atomicWrite(path.join(target, 'webFiles.json'), webData);
  const request = { requestID, id: pkg.manifest.id, sha256: digest(Buffer.concat([actualManifest, Buffer.from([0]), actualScript,
    ...(assetData ? [Buffer.from([0]), await readFile(path.join(target, 'assets.json'))] : []),
    ...(webData ? [Buffer.from([0]), await readFile(path.join(target, 'webFiles.json'))] : [])])), createdAt: new Date().toISOString() };
  await atomicWrite(path.join(requests, `${requestID}.json`), `${JSON.stringify(request)}\n`);
  return { status: 'staged', requiredAPI: pkg.manifest.apiVersion, id: request.id, requestID, source: target,
    receipt: path.join(receipts, `${requestID}.json`), url: `cliperx://workshop/develop?request=${requestID}`,
    ...(checked.warnings?.length ? { warnings: checked.warnings } : {}) };
}
export async function develop(directory, flags, print) {
  assert(process.platform === 'darwin', 'Local installation requires macOS. Use check/preview/pack on this platform.');
  const target = flags.app ? await readAppCapabilities(flags.app) : null;
  const staged = await stageDevelopment(directory);
  for (const warning of staged.warnings ?? []) console.warn(`Warning: ${warning}`);
  if (flags['no-open']) { print(staged); return; }
  const launch = spawnSync('/usr/bin/open', flags.app ? ['-a', path.resolve(flags.app), staged.url] : [staged.url], { encoding: 'utf8' });
  assert(launch.status === 0, `Cannot open CliperX. Install or launch CliperX first. ${launch.stderr ?? ''}`);
  const seconds = Number(flags.timeout ?? 30);
  assert(Number.isFinite(seconds) && seconds >= 1 && seconds <= 120, 'timeout must be 1...120 seconds');
  const deadline = Date.now() + seconds * 1000;
  while (Date.now() < deadline) {
    try {
      const receipt = JSON.parse(await readFile(staged.receipt, 'utf8'));
      assert(receipt.requestID === staged.requestID && receipt.id === staged.id, 'Host receipt does not match this widget');
      if (receipt.status === 'ready') {
        const hostVerification = await verifyDevelopmentReceipt(receipt, staged, target);
        print({ ...staged, ...receipt, hostVerification }); return;
      }
      if (receipt.status === 'failed') throw new Error(receipt.message || 'The widget did not run successfully in CliperX');
    } catch (error) { if (error.code !== 'ENOENT') throw error; }
    await new Promise(resolve => setTimeout(resolve, 200));
  }
  throw new Error(`CliperX has not confirmed readiness. On first use, allow local widget development in CliperX. A host supporting the component API is required. Source: ${staged.source}. Receipt: ${staged.receipt}`);
}
export async function setupSkill(agent = 'codex', { home = os.homedir() } = {}) {
  assert(['codex', 'claude', 'all'].includes(agent), 'agent must be codex, claude or all');
  const source = await realpath(fileURLToPath(new URL('../skills/cliperx-widget-development', import.meta.url)));
  const installed = [];
  for (const name of agent === 'all' ? ['codex', 'claude'] : [agent]) {
    const parent = path.join(home, `.${name}`, 'skills');
    const target = path.join(parent, 'cliperx-widget-development');
    await mkdir(parent, { recursive: true });
    try {
      const info = await lstat(target);
      assert(info.isSymbolicLink() && await realpath(target) === source, `An existing Skill uses ${target}; keep it or choose its SDK clone.`);
    } catch (error) {
      if (error.code !== 'ENOENT') throw error;
      await symlink(source, target, 'dir');
    }
    installed.push(target);
  }
  return { installed, instruction: '使用 $cliperx-widget-development，由产品经理逐阶段展示成果并征询我的意见，确认后交给设计师和相应工程角色，最后按约定本地交付。' };
}
