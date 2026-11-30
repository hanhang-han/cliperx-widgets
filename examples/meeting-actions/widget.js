defineWidget({
  render(context) {
    const count = context.contextPack?.count || 0;
    return { title: '会议行动项', value: count ? '已选 ' + count + ' 条' : '选择会议文字',
      symbol: 'checklist', primaryAction: 'prepare', actions: [{ id: 'prepare', title: '整理行动项' }] };
  },
  onAction(action) { return action === 'prepare' ? { effects: [{ type: 'context.prepare', value: '' }] } : {}; }
});
