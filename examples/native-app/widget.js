const title = "原生应用桥样例";
defineWidget({
  render(c) {
    const button = (id, label, event, disabled = false) => ({ id, kind: 'button', label, event, disabled });
    return { title, value: c.state.recordID ? '已有桥记录' : '打开应用', subtitle: c.state.error || '先在宿主启用此实例的应用能力；数据与其他实例隔离。', surface: {
      id: 'root', kind: 'column', padding: 20, spacing: 10, children: [
        { id: 'heading', kind: 'text', text: title, style: 'heading' },
        { id: 'draft', kind: 'input', label: '记录内容', event: 'editDraft', value: c.state.draft || '', placeholder: '输入一条记录', maxLength: 200 },
        { id: 'stateButtons', kind: 'row', children: [button('loadState', '读取应用状态', 'getState'), button('saveState', '保存应用状态', 'setState')] },
        { id: 'recordButtons', kind: 'row', children: [button('create', '创建', 'createRecord'), button('read', '读取所建记录', 'getRecord', !c.state.recordID), button('update', '修改', 'updateRecord', !c.state.recordID), button('remove', '删除', 'removeRecord', !c.state.recordID)] },
        button('list', '列出 notes 集合', 'listRecords'),
        { id: 'navButtons', kind: 'row', children: [button('push', '进入 /notes', 'pushRoute'), button('replace', '替换为 /archive', 'replaceRoute'), button('back', '返回', 'backRoute'), button('getPath', '读取路由', 'getRoute')] },
        { id: 'route', kind: 'text', text: '当前路由：' + (c.state.path || '/'), style: 'caption' },
        { id: 'result', kind: 'text', text: c.state.lastResult || '每个按钮发送一次 application.request；结果到达前不会展示成功。', style: 'body' }
      ]
    } };
  },
  onEvent(event, c) {
    if (event.origin === 'application') {
      let packet;
      try { packet = JSON.parse(event.value); } catch { return { state: { ...c.state, error: '应用回执不是有效 JSON。' }, effects: [] }; }
      if (event.id === 'applicationEvent') return { state: packet.type === 'navigation' ? { ...c.state, path: packet.data.path } : c.state, effects: [] };
      const pending = { ...(c.state.pending || {}) }; const method = pending[packet.id]; delete pending[packet.id];
      const state = { ...c.state, pending, error: packet.error?.message || '' };
      if (!packet.error) {
        state.lastResult = Array.from(JSON.stringify(packet.result, null, 2)).slice(0, 6000).join('');
        if (method === 'records.create') state.recordID = packet.result.id;
        if (method === 'records.remove' && packet.result.removed) state.recordID = '';
        if (method?.startsWith('navigation.')) state.path = packet.result.path;
        if (method === 'state.get' && typeof packet.result.note === 'string') state.draft = packet.result.note;
      }
      if (!packet.error && ['records.create', 'records.update', 'records.remove'].includes(method)) {
        const sequence = Number(state.sequence || 0) + 1; const id = 'native_' + sequence;
        state.sequence = sequence; state.pending[id] = 'records.list';
        return { state, effects: [{ type: 'application.request', value: JSON.stringify({ id, method: 'records.list', params: { collection: 'notes', limit: 20 } }) }] };
      }
      return { state, effects: [] };
    }
    if (event.id === 'editDraft' && event.origin === 'input') return { state: { ...c.state, draft: event.value } };
    if (event.origin !== 'action') return {};
    const value = { title: c.state.draft || '新记录', done: false };
    const requests = {
      getState: ['state.get', {}], setState: ['state.set', { value: { note: c.state.draft || '', savedAt: c.now } }],
      createRecord: ['records.create', { collection: 'notes', value }],
      getRecord: ['records.get', { collection: 'notes', id: c.state.recordID }],
      updateRecord: ['records.update', { collection: 'notes', id: c.state.recordID, patch: value }],
      removeRecord: ['records.remove', { collection: 'notes', id: c.state.recordID }],
      listRecords: ['records.list', { collection: 'notes', limit: 20 }],
      pushRoute: ['navigation.push', { path: '/notes' }], replaceRoute: ['navigation.replace', { path: '/archive' }],
      backRoute: ['navigation.back', {}], getRoute: ['navigation.get', {}]
    };
    const request = requests[event.id];
    if (!request) return {};
    if (['getRecord', 'updateRecord', 'removeRecord'].includes(event.id) && !c.state.recordID) return { state: { ...c.state, error: '请先创建一条记录。' } };
    const sequence = Number(c.state.sequence || 0) + 1; const id = 'native_' + sequence;
    return { state: { ...c.state, sequence, pending: { ...(c.state.pending || {}), [id]: request[0] }, error: '' }, effects: [{ type: 'application.request', value: JSON.stringify({ id, method: request[0], params: request[1] }) }] };
  }
});
