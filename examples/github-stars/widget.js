defineWidget({
  render(context) {
    const repository = context.data.repository;
    const available = repository && typeof repository.stargazers_count === 'number';
    const stale = Boolean(context.errors.repository);
    const updated = context.dataUpdatedAt?.repository;
    const details = available ? [
      { label: '仓库', value: repository.full_name },
      { label: 'Fork', value: String(repository.forks_count) },
      { label: 'Issue', value: String(repository.open_issues_count) }
    ] : [];
    if (updated) details.push({ label: '数据更新', value: new Date(updated).toLocaleString() });
    if (stale || !available) details.push({ label: '状态', value: context.errors.repository || '等待数据' });
    return {
      title: 'GitHub 仓库',
      value: available ? String(repository.stargazers_count) : '—',
      subtitle: available ? `${context.settings.repository}${stale ? ' · 缓存' : ''}` : '数据暂不可用',
      symbol: 'star',
      details,
      actions: [{ id: 'open', title: '打开仓库', usesCachedData: true }]
    };
  },
  onAction(action, context) {
    if (action !== 'open') return {};
    const owner = encodeURIComponent(context.settings.owner);
    const repository = encodeURIComponent(context.settings.repository);
    return { effects: [{ type: 'openURL', value: `https://github.com/${owner}/${repository}` }] };
  }
});
