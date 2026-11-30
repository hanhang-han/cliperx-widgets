const title = "本地报告开发样例";
function resultText(event) {
  try { const p = JSON.parse(event.value || '{}'); const r = p.result;
    return { status: p.status === 'succeeded' ? 'success' : p.status, text: String(typeof r === 'string' ? r : r?.text ?? r?.stdout ?? p.text ?? ''), error: typeof p.error === 'string' ? p.error : p.error?.message };
  } catch { return { status: 'error', error: '任务回执格式无效' }; }
}
function requestID(c) { return 'request-' + c.now.replace(/[^A-Za-z0-9]/g, ''); }
defineWidget({
  render(c) { return { title, value: c.state.output ? '已有报告' : '等待配置', subtitle: c.state.error || '先在宿主选择并授权你信任的报告程序。包中没有程序路径或凭据。', surface: { id: 'root', kind: 'column', padding: 20, spacing: 12, children: [
    { id: 'heading', kind: 'text', text: title, style: 'heading' },
    { id: 'run', kind: 'button', label: '运行已授权报告', event: 'runReport', variant: 'primary' },
    { id: 'output', kind: 'text', text: c.state.output || '固定参数为 -h；本例由安装者绑定适合的磁盘报告程序。' }
  ] } }; },
  onEvent(event, c) {
    if (event.origin === 'job') { const p = resultText(event); return { state: { ...c.state, output: p.status === 'success' ? p.text.slice(0, 30000) : c.state.output || '', error: p.status === 'success' ? '' : p.error || '报告未完成' }, effects: [] }; }
    if (event.id !== 'runReport' || event.origin !== 'action') return {};
    if (event.operationID !== 'report') return { state: { ...c.state, error: '请从宿主已授权的操作入口运行。' } };
    return { effects: [{ type: 'exec.request', value: JSON.stringify({ requestID: requestID(c), taskID: 'disk-report' }) }] };
  }
});
