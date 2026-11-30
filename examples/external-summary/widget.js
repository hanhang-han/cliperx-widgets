const title = "外部总结开发样例";
defineWidget({
  render(c) {
    const snapshot = c.datasets?.summaries; const records = snapshot?.records || []; const selected = records[Number(c.state.selected || 0)];
    return { title, value: String(snapshot?.totalCount || 0) + ' 条', subtitle: snapshot?.truncated ? '显示近期有界快照，完整记录仍在宿主数据集中。' : '等待你授权的本机程序写入总结。', surface: { id: 'root', kind: 'column', padding: 20, spacing: 12, children: [
      { id: 'heading', kind: 'text', text: title, style: 'heading' },
      { id: 'records', kind: 'list', label: '总结记录', event: 'selectSummary', height: 200, items: records.map((entry, index) => ({ id: 'record_' + index, title: String(entry.record.date || '').slice(0, 100), subtitle: String(entry.record.summary || '').slice(0, 240), meta: entry.receivedAt })) },
      { id: 'body', kind: 'text', text: String(selected?.record.summary || '安装者授权后，外部程序可以按实例和数据集定向提交记录。') }
    ] } };
  },
  onEvent(event, c) {
    if (event.origin === 'ingress' || event.origin === 'job') return { effects: [] };
    if (event.id === 'selectSummary') return { state: { ...c.state, selected: Number(event.value.replace('record_', '')) || 0 } };
    return {};
  }
});
