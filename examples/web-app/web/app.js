(function applicationLab() {
  'use strict';
  const api = window.cliperx;
  const $ = id => document.getElementById(id);
  if (!api) { $('status').textContent = '此页面需要支持 API18 的灵剪宿主。'; $('connection').textContent = '未连接宿主'; return; }
  const pages = { '/': '记录与状态', '/attachments': '附件', '/network': '请求与流', '/canvas': '画布与手势', '/resources': '事件与资源' };
  const model = { route: '/', offset: 0, nextOffset: 0, hasMore: false, previous: [], attachmentHasMore: false, fetchID: '', streamID: 'demo-stream', timerCount: 0,
    attachment: null, chunks: [], readOffset: 0, attachmentOffset: 0, attachmentNextOffset: 0, attachmentPrevious: [], attachmentListHasMore: false,
    logs: [], eventLogs: [], strokes: [], zoom: 1, pan: { x: 0, y: 0 }, paused: false };
  function status(message, error = false) { $('status').textContent = message; $('status').dataset.error = String(error); }
  function json(value) { return JSON.stringify(value, null, 2); }
  function action(id, work) {
    $(id).addEventListener('click', async () => {
      const button = $(id); button.disabled = true; status('处理中…');
      try { const result = await work(); if (result) status(typeof result === 'string' ? result : result.message, !!result.error); }
      catch (error) { status(error.message || '请求未完成，已有数据保留。', true); }
      finally { button.disabled = id === 'records-next' ? !model.hasMore : id === 'records-previous' ? model.previous.length === 0 : id === 'attachment-next' ? !model.attachmentHasMore : id === 'attachment-list-next' ? !model.attachmentListHasMore : id === 'attachment-list-previous' ? !model.attachmentPrevious.length : false; }
    });
  }
  function empty(container, text) { const p = document.createElement('p'); p.className = 'muted'; p.textContent = text; container.replaceChildren(p); }
  function button(label, onClick) {
    const node = document.createElement('button'); node.textContent = label;
    node.addEventListener('click', async () => { node.disabled = true; try { const message = await onClick(); if (message) status(typeof message === 'string' ? message : message.message, !!message.error); } catch (error) { status(error.message, true); } finally { node.disabled = false; } });
    return node;
  }
  function route(data) {
    model.route = data.path;
    const path = pages[data.path] ? data.path : '/';
    document.querySelectorAll('[data-page]').forEach(node => { node.hidden = node.dataset.page !== path; });
    document.querySelectorAll('[data-route]').forEach(node => { if (node.dataset.route === path) node.setAttribute('aria-current', 'page'); else node.removeAttribute('aria-current'); });
    $('page-title').textContent = pages[path]; $('route-label').textContent = data.path + ' · 深度 ' + data.depth;
    if (path === '/canvas') schedulePaint();
  }
  document.querySelectorAll('[data-route]').forEach(node => node.addEventListener('click', async () => {
    try { route(await api.navigation.push(node.dataset.route)); status('页面已切换。'); } catch (error) { status(error.message, true); }
  }));
  action('nav-back', async () => { route(await api.navigation.back()); return '已返回。'; });
  action('nav-replace', async () => { route(await api.navigation.replace('/')); return '当前路由已替换。'; });
  action('state-save', async () => { await api.state.set({ draft: $('draft').value }); return '草稿已保存。'; });
  action('state-load', async () => { const state = await api.state.get(); $('draft').value = typeof state.draft === 'string' ? state.draft : ''; return '已读取应用草稿。'; });
  async function loadRecords(offset = 0) {
    const page = await api.records.list({ collection: 'notes', offset, limit: 10, where: $('filter-done').checked ? { done: true } : {},
      sort: { field: $('record-sort').value, direction: $('record-sort').value === 'title' ? 'asc' : 'desc' } });
    model.offset = page.offset; model.nextOffset = page.nextOffset; model.hasMore = page.hasMore;
    $('record-page').textContent = '共 ' + page.total + ' 条 · 本页 ' + page.items.length + ' 条';
    $('records-next').disabled = !page.hasMore; $('records-previous').disabled = model.previous.length === 0;
    const rows = $('records'); rows.replaceChildren();
    for (const item of page.items) {
      const row = document.createElement('div'); row.className = 'record-row';
      const body = document.createElement('div'); body.className = 'row-body';
      body.append(button(String(item.value.title || '无标题记录'), async () => {
        const current = await api.records.get({ collection: 'notes', id: item.id });
        if (!current) return { message: '记录已被移除，请刷新。', error: true };
        $('draft').value = String(current.value.title || ''); return '已读取记录 ' + current.id;
      }));
      const meta = document.createElement('small'); meta.textContent = (item.value.done ? '已完成 · ' : '待完成 · ') + item.updatedAt; body.append(meta);
      row.append(body, button('用草稿更新', async () => { await api.records.update({ collection: 'notes', id: item.id, patch: { title: $('draft').value } }); return refreshAfterWrite('记录已更新。'); }),
        button(item.value.done ? '恢复待办' : '完成', async () => { await api.records.update({ collection: 'notes', id: item.id, patch: { done: !item.value.done } }); return refreshAfterWrite('完成状态已更新。'); }),
        button('删除', async () => { const result = await api.records.remove({ collection: 'notes', id: item.id }); return refreshAfterWrite(result.removed ? '记录已删除。' : '记录已经不存在。'); }));
      rows.append(row);
    }
    if (!page.items.length) empty(rows, '这里还没有记录。输入草稿后创建一条。');
    return page;
  }
  async function refreshAfterWrite(message) {
    try { model.previous = []; await loadRecords(0); return message; }
    catch (error) { return { message: message + ' 列表刷新失败：' + error.message, error: true }; }
  }
  action('record-create', async () => {
    const title = $('draft').value.trim(); if (!title) throw new Error('先输入一条草稿。');
    await api.records.create({ collection: 'notes', value: { title, done: false } }); return refreshAfterWrite('记录已创建。');
  });
  action('records-refresh', async () => { model.previous = []; await loadRecords(0); return '记录已刷新。'; });
  $('filter-done').addEventListener('change', () => $('records-refresh').click());
  $('record-sort').addEventListener('change', () => $('records-refresh').click());
  action('records-next', async () => { const previous = model.offset; await loadRecords(model.nextOffset); model.previous.push(previous); $('records-previous').disabled = false; return '已读取下一页。'; });
  action('records-previous', async () => { const target = model.previous[model.previous.length - 1]; if (target === undefined) return; await loadRecords(target); model.previous.pop(); $('records-previous').disabled = !model.previous.length; return '已读取上一页。'; });
  function base64(bytes) { let value = ''; for (let index = 0; index < bytes.length; index += 8192) value += String.fromCharCode(...bytes.subarray(index, index + 8192)); return btoa(value); }
  function decoded(value) { const binary = atob(value); return Uint8Array.from(binary, char => char.charCodeAt(0)); }
  async function attachments(offset = 0) {
    const page = await api.attachments.list({ offset, limit: 20 }); const entries = page.items;
    model.attachmentOffset = page.offset; model.attachmentNextOffset = page.nextOffset; model.attachmentListHasMore = page.hasMore;
    $('attachment-page').textContent = '共 ' + page.total + ' 份 · 本页 ' + entries.length + ' 份';
    $('attachment-list-next').disabled = !page.hasMore; $('attachment-list-previous').disabled = !model.attachmentPrevious.length;
    const rows = $('attachments'); rows.replaceChildren();
    for (const item of entries) {
      const row = document.createElement('div'); row.className = 'attachment-row';
      const body = document.createElement('div'); body.className = 'row-body';
      const title = document.createElement('strong'); title.textContent = item.name;
      const meta = document.createElement('small'); meta.textContent = item.mimeType + ' · ' + item.size + ' bytes'; body.append(title, meta);
      row.append(body, button('读取', async () => { model.attachment = item; model.chunks = []; model.readOffset = 0; await readAttachment(); return '已读取附件片段。'; }),
        button('导出…', async () => { await api.attachments.export({ ref: item.ref }); return '附件已导出。'; }),
        button('删除', async () => { const result = await api.attachments.remove({ ref: item.ref }); await attachments(); return result.removed ? '附件已删除。' : '附件已经不存在。'; }));
      rows.append(row);
    }
    if (!entries.length) empty(rows, '当前实例没有附件。');
  }
  action('attachment-list-next', async () => { const previous = model.attachmentOffset; await attachments(model.attachmentNextOffset); model.attachmentPrevious.push(previous); $('attachment-list-previous').disabled = false; return '已读取下一页附件。'; });
  action('attachment-list-previous', async () => { const previous = model.attachmentPrevious[model.attachmentPrevious.length - 1]; if (previous === undefined) return; await attachments(previous); model.attachmentPrevious.pop(); return '已读取上一页附件。'; });
  async function readAttachment() {
    const part = await api.attachments.read({ ref: model.attachment.ref, offset: model.readOffset, length: 262144 });
    const bytes = decoded(part.base64); model.chunks.push(bytes); model.readOffset = part.offset + bytes.length;
    const all = new Uint8Array(model.chunks.reduce((count, chunk) => count + chunk.length, 0)); let offset = 0;
    for (const chunk of model.chunks) { all.set(chunk, offset); offset += chunk.length; }
    $('attachment-info').textContent = part.name + ' · 已读取 ' + model.readOffset + '/' + part.total + ' bytes';
    $('attachment-preview').textContent = /^text\//.test(part.mimeType) || /json|xml|svg/.test(part.mimeType)
      ? new TextDecoder().decode(all).slice(0, 16000) : '二进制附件 · base64 预览：\n' + base64(all).slice(0, 500);
    model.attachmentHasMore = part.hasMore; $('attachment-next').disabled = !part.hasMore;
  }
  action('attachment-next', async () => { await readAttachment(); return '已追加下一段。'; });
  action('attachments-refresh', async () => { await attachments(); return '附件列表已刷新。'; });
  action('attachment-choose', async () => { const item = await api.attachments.choose(); await attachments(); return '已保存附件：' + item.name; });
  action('attachment-write', async () => {
    const bytes = new TextEncoder().encode($('attachment-text').value);
    const item = await api.attachments.write({ name: '应用笔记.txt', mimeType: 'text/plain', base64: base64(bytes) });
    await attachments(); return '已写入 ' + item.name;
  });
  function headers() {
    const text = $('fetch-headers').value.trim(); if (!text) return {};
    const value = JSON.parse(text); if (!value || typeof value !== 'object' || Array.isArray(value) || Object.values(value).some(item => typeof item !== 'string')) throw new Error('Headers 必须是字符串值的 JSON 对象。');
    return value;
  }
  action('fetch-send', async () => {
    const url = $('fetch-url').value.trim(); if (!url) throw new Error('先输入已声明域的 HTTPS 地址。');
    model.fetchID = 'fetch-' + Date.now();
    const response = await api.network.fetch({ url, method: $('fetch-method').value, headers: headers(), body: $('fetch-body').value, timeoutSeconds: 20, requestID: model.fetchID });
    $('fetch-result').textContent = json(response); return '请求已完成，HTTP ' + response.status + '。';
  });
  action('fetch-cancel', async () => { if (!model.fetchID) throw new Error('当前没有已提交的请求。'); await api.network.cancel({ id: model.fetchID }); return '已提交取消请求。'; });
  let logFrame = 0;
  function log(type, data, list = model.logs) {
    list.push(type + '\n' + json(data).slice(0, 2000)); if (list.length > 60) list.shift();
    if (!logFrame && !model.paused) logFrame = requestAnimationFrame(() => { logFrame = 0; $('stream-log').textContent = model.logs.join('\n\n') || '尚未连接'; $('event-log').textContent = model.eventLogs.join('\n\n') || '等待事件'; });
  }
  for (const type of ['network.open', 'network.message', 'network.close', 'network.error']) api.on(type, data => log(type, data));
  action('stream-open', async () => {
    const url = $('stream-url').value.trim(); if (!url) throw new Error('先输入已声明域的 HTTPS 或 WSS 流地址。');
    const response = await api.network.openStream({ id: model.streamID, url, format: $('stream-format').value, timeoutSeconds: 60 });
    log('连接已提交', response); return '等待真实连接事件。';
  });
  action('stream-close', async () => { await api.network.closeStream({ id: model.streamID }); return '连接已关闭。'; });
  action('stream-send', async () => { await api.network.sendStream({ id: model.streamID, data: $('stream-text').value }); return 'WebSocket 文字已发送。'; });
  action('timer-start', async () => { model.timerCount = 0; await api.timers.set({ id: 'demo-timer', milliseconds: 1000, repeats: true }); return '定时器已启动，等待宿主事件。'; });
  action('timer-stop', async () => { await api.timers.clear({ id: 'demo-timer' }); return '定时器已停止。'; });
  api.on('timer', data => { if (data.id === 'demo-timer') $('timer-count').textContent = '已收到 ' + (++model.timerCount) + ' 次 · ' + data.now; });
  api.on('app.demo', data => log('app.demo', data, model.eventLogs));
  action('event-subscribe', async () => { await api.events.subscribe('app.demo'); return '已订阅 app.demo。'; });
  action('event-unsubscribe', async () => { await api.events.unsubscribe('app.demo'); return '已取消订阅。'; });
  action('event-emit', async () => { await api.events.emit('app.demo', { message: $('draft').value || '来自当前实例', at: new Date().toISOString() }); return '事件已发出；仅已订阅实例会收到。'; });
  action('usage-refresh', async () => { $('usage').textContent = json(await api.resources.usage()); return '已读取宿主资源状态。'; });
  action('suspend', async () => { await api.resources.suspend(); model.paused = true; return '应用已暂停，请通过宿主恢复。'; });
  api.on('navigation', route);
  const canvas = $('canvas'), context = canvas.getContext('2d'); let paintFrame = 0, gesture = null;
  function schedulePaint() {
    if (paintFrame || model.paused) return;
    paintFrame = requestAnimationFrame(() => {
      paintFrame = 0; context.setTransform(1, 0, 0, 1, 0, 0); context.clearRect(0, 0, canvas.width, canvas.height);
      context.setTransform(model.zoom, 0, 0, model.zoom, model.pan.x, model.pan.y); context.lineWidth = 2 / model.zoom; context.lineCap = 'round';
      for (const stroke of model.strokes) { context.strokeStyle = stroke.color; context.beginPath(); stroke.points.forEach((point, index) => index ? context.lineTo(point.x, point.y) : context.moveTo(point.x, point.y)); context.stroke(); }
      $('canvas-info').textContent = model.strokes.length + ' 条笔迹 · ' + Math.round(model.zoom * 100) + '%';
    });
  }
  function point(event) { const bounds = canvas.getBoundingClientRect(); return { x: (event.clientX - bounds.left) * canvas.width / bounds.width, y: (event.clientY - bounds.top) * canvas.height / bounds.height }; }
  canvas.addEventListener('pointerdown', event => {
    const p = point(event); canvas.setPointerCapture(event.pointerId);
    if (event.shiftKey) gesture = { pan: true, start: p, previous: { ...model.pan } };
    else { const stroke = { color: $('paint-color').value, points: [{ x: (p.x - model.pan.x) / model.zoom, y: (p.y - model.pan.y) / model.zoom }] }; model.strokes.push(stroke); if (model.strokes.length > 50) model.strokes.shift(); gesture = { stroke }; }
    schedulePaint();
  });
  canvas.addEventListener('pointermove', event => {
    if (!gesture) return; const p = point(event);
    if (gesture.pan) model.pan = { x: gesture.previous.x + p.x - gesture.start.x, y: gesture.previous.y + p.y - gesture.start.y };
    else if (gesture.stroke.points.length < 1000) gesture.stroke.points.push({ x: (p.x - model.pan.x) / model.zoom, y: (p.y - model.pan.y) / model.zoom });
    schedulePaint();
  });
  for (const type of ['pointerup', 'pointercancel', 'lostpointercapture']) canvas.addEventListener(type, () => { gesture = null; });
  canvas.addEventListener('wheel', event => { if (!event.ctrlKey) return; event.preventDefault(); model.zoom = Math.min(4, Math.max(.25, model.zoom * (event.deltaY < 0 ? 1.1 : .9))); schedulePaint(); }, { passive: false });
  $('canvas-clear').addEventListener('click', () => { model.strokes = []; schedulePaint(); });
  $('canvas-reset').addEventListener('click', () => { model.zoom = 1; model.pan = { x: 0, y: 0 }; schedulePaint(); });
  api.on('lifecycle', data => {
    const paused = ['hidden', 'suspended', 'disposed', 'reload'].includes(data.phase); model.paused = paused;
    if (paused) { if (paintFrame) cancelAnimationFrame(paintFrame); if (logFrame) cancelAnimationFrame(logFrame); paintFrame = logFrame = 0; gesture = null; }
    else schedulePaint();
    log('lifecycle', data, model.eventLogs);
  });
  async function connect() {
    const state = await api.state.get(); if (typeof state.draft === 'string') $('draft').value = state.draft;
    route(await api.navigation.get()); await loadRecords(0); await attachments();
    $('usage').textContent = json(await api.resources.usage()); $('connection').textContent = '已连接宿主';
    return '应用已连接；网络请求始终由你手动发起。';
  }
  action('retry', connect);
  connect().then(message => status(message)).catch(error => { $('connection').textContent = '尚未取得宿主能力'; status(error.message, true); });
})();
