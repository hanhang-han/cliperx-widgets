defineWidget({
  render(context) {
    const total = context.metrics?.diskTotal;
    const available = context.metrics?.diskAvailable;
    const ready = typeof total === 'number' && Number.isFinite(total) && total > 0
      && typeof available === 'number' && Number.isFinite(available) && available >= 0;
    const gib = bytes => (bytes / (1024 ** 3)).toFixed(1) + ' GiB';
    return {
      title: '磁盘容量',
      value: ready ? gib(available) + ' 可用' : '暂不可用',
      subtitle: '主目录所在卷 · home-volume',
      symbol: 'internaldrive',
      details: [
        { label: '范围', value: '当前用户主目录所在卷（home-volume）' },
        { label: '总容量', value: ready ? gib(total) : '暂不可用' },
        { label: '可用口径', value: '重要使用可用容量（important-usage），由系统提供' },
        { label: '更新时间', value: context.now },
        { label: '状态', value: ready ? '只读容量快照' : '目标宿主尚未提供完整容量字段，请稍后刷新或检查能力目录' }
      ]
    };
  }
});
