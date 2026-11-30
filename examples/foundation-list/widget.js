function listState(raw) {
  const value = raw && typeof raw === 'object' ? raw : {};
  const source = Array.isArray(value.items) ? value.items : Array.isArray(value.todos) ? value.todos : [];
  const ids = new Set();
  const items = [];
  for (const [index, entry] of source.slice(0, 100).entries()) {
    const title = typeof entry === 'string' ? entry : entry && typeof entry.title === 'string' ? entry.title : '';
    const requestedID = entry && typeof entry.id === 'string' && /^[A-Za-z][A-Za-z0-9_.-]{0,119}$/.test(entry.id) ? entry.id : 'legacy_' + index;
    const id = ids.has(requestedID) ? 'legacy_' + index : requestedID;
    if (!title.trim() || ids.has(id)) continue;
    ids.add(id);
    items.push({ id, title: title.slice(0, 160), done: entry && entry.done === true });
  }
  return {
    schemaVersion: 1,
    items,
    draft: typeof value.draft === 'string' ? value.draft.slice(0, 160) : '',
    selected: items.some(item => item.id === value.selected) ? value.selected : '',
    nextID: Number.isSafeInteger(value.nextID) && value.nextID > 0 && value.nextID < 1000000000 ? value.nextID : 1,
    error: typeof value.error === 'string' ? value.error.slice(0, 200) : ''
  };
}

defineWidget({
  render(context) {
    const state = listState(context.state);
    const selected = state.items.find(item => item.id === state.selected);
    const remaining = state.items.filter(item => !item.done).length;
    return {
      title: '本机小清单', compactTitle: '清单', value: remaining + ' 项',
      subtitle: state.items.length ? state.items.length + ' 条记录' : '写下一件小事', symbol: 'checklist',
      surface: {
        id: 'listScene', kind: 'column', spacing: 12, padding: 20,
        background: { kind: 'solid', color: '#EEF2EB', foreground: 'dark' },
        children: [
          { id: 'eyebrow', kind: 'text', text: 'FOUNDATION / 03', fontDesign: 'monospaced', fontSize: 10, style: 'secondary' },
          { id: 'heading', kind: 'text', text: '一件一件，慢慢完成', fontSize: 22, fontDesign: 'rounded', weight: 'semibold' },
          { id: 'draft', kind: 'input', label: '新事项', placeholder: '输入后按 Enter 添加',
            event: 'editDraft', submitEvent: 'addItem', value: state.draft, maxLength: 160, fontDesign: 'system' },
          { id: 'add', kind: 'button', label: '添加事项', event: 'addItem', variant: 'primary' },
          { id: 'items', kind: 'list', label: '本机事项', event: 'selectItem', height: 190,
            placeholder: '还没有记录，先输入一件想做的小事。', symbol: 'checklist',
            items: state.items.map(item => ({ id: item.id, title: item.title, selected: item.id === state.selected,
              symbol: item.done ? 'checkmark.circle.fill' : 'circle', meta: item.done ? '已完成' : '待完成' })) },
          { id: 'toggle', kind: 'button', label: selected && selected.done ? '恢复为待完成' : '完成所选事项',
            event: 'toggleSelected', disabled: !selected, variant: 'quiet' },
          { id: 'remove', kind: 'button', label: '删除所选事项', event: 'removeSelected', disabled: !selected,
            variant: 'destructive', confirmation: '删除当前选中的这条本机样例记录？' },
          { id: 'status', kind: 'text', text: state.error || (state.items.length ? remaining + ' 项待完成 · 已保存到当前实例' : '输入、选择与完成都只保存在当前实例。'),
            style: state.error ? 'error' : 'secondary', fontSize: 11 }
        ]
      }
    };
  },
  onEvent(event, context) {
    const state = listState(context.state);
    if (event.id === 'editDraft') return { state: { ...state, draft: event.value.slice(0, 160), error: '' } };
    if (event.origin !== 'action') return {};
    if (event.id === 'addItem') {
      const title = state.draft.trim();
      if (!title) return { state: { ...state, error: '先输入一件小事。' } };
      if (state.items.length >= 100) return { state: { ...state, error: '本样例最多保存 100 条，请先整理已有记录；输入已保留。' } };
      let nextID = state.nextID;
      while (state.items.some(item => item.id === 'task_' + nextID)) nextID += 1;
      const id = 'task_' + nextID;
      return { state: { ...state, items: [...state.items, { id, title, done: false }], draft: '', selected: id, nextID: nextID + 1, error: '' } };
    }
    if (event.id === 'selectItem' && state.items.some(item => item.id === event.value)) return { state: { ...state, selected: event.value, error: '' } };
    if (event.id === 'toggleSelected') return { state: { ...state, items: state.items.map(item => item.id === state.selected ? { ...item, done: !item.done } : item), error: '' } };
    if (event.id === 'removeSelected') return { state: { ...state, items: state.items.filter(item => item.id !== state.selected), selected: '', error: '' } };
    return {};
  }
});
