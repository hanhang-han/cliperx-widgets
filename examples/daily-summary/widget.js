const title = "每日总结开发样例";
function resultText(event) {
  try { const p = JSON.parse(event.value || '{}'); const r = p.result;
    return { status: p.status === 'succeeded' ? 'success' : p.status, text: String(typeof r === 'string' ? r : r?.text ?? r?.stdout ?? p.text ?? ''), error: typeof p.error === 'string' ? p.error : p.error?.message };
  } catch { return { status: 'error', error: '任务回执格式无效' }; }
}
function requestID(c) { return 'request-' + c.now.replace(/[^A-Za-z0-9]/g, ''); }
defineWidget({
  render(c) { return { title, value: c.state.summary ? '已生成总结' : '等待材料', subtitle: c.state.error || '计划需在宿主启用，并绑定你选择的模型。', surface: { id: 'root', kind: 'column', padding: 20, spacing: 12, children: [
    { id: 'heading', kind: 'text', text: title, style: 'heading' },
    { id: 'material', kind: 'editor', label: '今日材料', event: 'editMaterial', value: c.state.material || '', maxLength: 8000, height: 160, placeholder: '输入要总结的材料；定时任务使用保存的内容。' },
    { id: 'generate', kind: 'button', label: '生成总结', event: 'dailySummary', variant: 'primary' },
    { id: 'summary', kind: 'text', text: c.state.summary || '总结会显示在这里。' }
  ] } }; },
  onEvent(event, c) {
    if (event.origin === 'job' || event.origin === 'model') { const p = resultText(event); return { state: { ...c.state, summary: p.status === 'success' ? p.text.slice(0, 30000) : c.state.summary || '', error: p.status === 'success' ? '' : p.error || '生成未完成' }, effects: [] }; }
    if (event.id === 'editMaterial') return { state: { ...c.state, material: event.value, error: '' } };
    if (event.id !== 'dailySummary' || !['action','schedule','agent'].includes(event.origin)) return {};
    const source = c.model?.sources?.[0]; const input = String(c.state.material || '').trim();
    if (!source || !input) return { state: { ...c.state, error: !source ? '请先在宿主绑定模型来源。' : '请先填写今日材料。' } };
    let fingerprint = 2166136261; for (const char of input) fingerprint = Math.imul(fingerprint ^ char.codePointAt(0), 16777619);
    return { state: { ...c.state, error: '' }, effects: [{ type: 'model.request', value: JSON.stringify({ requestID: requestID(c), sourceID: source.id, sourceFingerprint: 'input:' + (fingerprint >>> 0).toString(16), input, instruction: '根据材料用中文写一份简洁、忠实的每日总结，不编造缺少的事实。', event: 'summaryCompleted' }) }] };
  }
});
