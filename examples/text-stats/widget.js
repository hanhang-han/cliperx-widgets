function transformed(context) {
  let text = context.settings.text || '';
  if (context.settings.trim === 'true') text = text.trim();
  if (context.settings.letterCase === 'upper') text = text.toUpperCase();
  if (context.settings.letterCase === 'lower') text = text.toLowerCase();
  const limit = Math.max(1, Math.min(500, Number(context.settings.limit) || 500));
  return Array.from(text).slice(0, limit).join('');
}
defineWidget({
  render(context) {
    const text = transformed(context);
    const count = Array.from(text).length;
    return {
      title: '文字工作台', compactTitle: '文字', value: count + ' 字', subtitle: '清理与转换', symbol: 'text.alignleft',
      blocks: [{ type: 'text', title: '处理结果', text }],
      details: [
        { label: '字符', value: String(count) },
        { label: '行', value: String(text ? text.split('\n').length : 0) },
        { label: '英文单词', value: String((text.match(/[A-Za-z]+/g) || []).length) }
      ],
      actions: text ? [{ id: 'copy', title: '复制结果', usesCachedData: true }] : []
    };
  },
  onAction(action, context) {
    return action === 'copy' && transformed(context) ? { effects: [{ type: 'clipboard.write', value: transformed(context) }] } : {};
  }
});
