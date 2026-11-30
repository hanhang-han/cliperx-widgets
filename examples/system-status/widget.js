const GB = 1024 ** 3;

function gbNumber(bytes) {
  return typeof bytes === 'number' && bytes > 0 ? (bytes / GB).toFixed(1) : '—';
}

function gb(bytes) {
  const value = gbNumber(bytes);
  return value === '—' ? value : value + ' GB';
}

function share(part, total) {
  if (typeof part !== 'number' || !total) return null;
  return Math.max(0, Math.min(1, part / total));
}

function percentOf(part, total) {
  const value = share(part, total);
  return value == null ? null : Math.round(value * 100);
}

function pressure(used, total) {
  const value = percentOf(used, total);
  if (value == null) return 'normal';
  return value > 85 ? 'high' : value > 70 ? 'elevated' : 'normal';
}

const PRESSURE_SYMBOL = {
  normal: 'memorychip',
  elevated: 'memorychip.fill',
  high: 'exclamationmark.triangle.fill'
};

function sectionLabel(id, text) {
  return { id, kind: 'text', text, style: 'caption', foreground: 'secondary', fontSize: 11, weight: 'semibold' };
}

function meterRow(id, label, fraction, text, warn) {
  return {
    id, kind: 'row', spacing: 10, rowAlignment: 'center',
    children: [
      { id: id + 'Label', kind: 'text', text: label, style: 'caption', foreground: 'secondary', width: 34, fontSize: 11 },
      { id: id + 'Meter', kind: 'progress', progress: fraction == null ? 0 : fraction, tint: warn ? 'orange' : 'blue', height: 5, transitionKey: text },
      { id: id + 'Value', kind: 'text', text, style: 'caption', foreground: 'secondary', width: 70, alignment: 'trailing', fontSize: 11 }
    ]
  };
}

function statColumn(id, label, value) {
  return {
    id, kind: 'column', spacing: 2, grow: false,
    children: [
      { id: id + 'Label', kind: 'text', text: label, style: 'caption', foreground: 'secondary', fontSize: 10 },
      { id: id + 'Value', kind: 'text', text: value, style: 'body', fontSize: 14, weight: 'medium' }
    ]
  };
}

function detailRow(id, label, value) {
  return {
    id, kind: 'row', rowAlignment: 'center', spacing: 8,
    children: [
      { id: id + 'Label', kind: 'text', text: label, style: 'caption', foreground: 'secondary', fontSize: 11 },
      { id: id + 'Spacer', kind: 'spacer' },
      { id: id + 'Value', kind: 'text', text: value, style: 'caption', fontSize: 11, alignment: 'trailing' }
    ]
  };
}

function diskNodes(metrics) {
  const total = metrics.diskTotal;
  const free = metrics.diskAvailable;
  const used = typeof total === 'number' && typeof free === 'number' ? total - free : null;
  const usedPercent = percentOf(used, total);
  return [
    sectionLabel('diskHeading', '磁盘'),
    {
      id: 'diskStats', kind: 'row', spacing: 12, rowAlignment: 'top',
      children: [
        statColumn('diskTotal', '总量', gb(total)),
        statColumn('diskFree', '可用', gb(free)),
        statColumn('diskUsed', '已用', usedPercent == null ? '—' : usedPercent + '%')
      ]
    }
  ];
}

function processNodes(processSummary) {
  const rows = processSummary && Array.isArray(processSummary.memory) ? processSummary.memory.slice(0, 4) : [];
  if (rows.length === 0) {
    return [sectionLabel('procHeading', '内存占用'), { id: 'procEmpty', kind: 'text', text: '暂无进程数据', style: 'caption', foreground: 'secondary', fontSize: 11 }];
  }
  const peak = rows.reduce((max, item) => Math.max(max, item.memoryBytes || 0), 0);
  return [
    sectionLabel('procHeading', '内存占用'),
    {
      id: 'procRanking', kind: 'ranking',
      label: '内存占用排行', event: 'process',
      height: rows.length * 27 + 8,
      items: rows.map((item, index) => ({
        id: 'proc' + index,
        title: item.name,
        meta: gb(item.memoryBytes),
        progress: peak > 0 && typeof item.memoryBytes === 'number' ? Math.max(0.04, item.memoryBytes / peak) : 0
      }))
    }
  ];
}

function deviceNodes(metrics) {
  const available = Array.isArray(metrics.available) ? metrics.available : null;
  const shown = (key) => available == null || available.includes(key);
  const rows = [];
  if (shown('temperature') && typeof metrics.temperatureC === 'number') {
    rows.push(detailRow('devTemp', '温度', Math.round(metrics.temperatureC) + '°C'));
  }
  if (shown('batteryHealth') && typeof metrics.batteryHealthPercent === 'number') {
    rows.push(detailRow('devBattery', '电池健康', Math.round(metrics.batteryHealthPercent) + '%'));
  }
  if (shown('gpu') && typeof metrics.gpuUsagePercent === 'number') {
    rows.push(detailRow('devGpu', 'GPU', Math.round(metrics.gpuUsagePercent) + '%'));
  }
  if (metrics.thermalPressure && metrics.thermalPressure !== 'unknown') {
    const labels = { nominal: '正常', fair: '偏高', serious: '较严重', critical: '严重' };
    rows.push(detailRow('devThermal', '热压', labels[metrics.thermalPressure] || metrics.thermalPressure));
  }
  if (rows.length === 0) return [];
  return [sectionLabel('devHeading', '设备'), { id: 'devRows', kind: 'column', spacing: 6, grow: false, children: rows }];
}

function buildSurface(metrics, processSummary) {
  const memoryUsed = metrics.memoryUsedBytes;
  const memoryTotal = metrics.memoryTotalBytes;
  const diskUsed = typeof metrics.diskTotal === 'number' && typeof metrics.diskAvailable === 'number'
    ? metrics.diskTotal - metrics.diskAvailable : null;

  const children = [
    {
      id: 'meters', kind: 'column', spacing: 8, grow: false,
      children: [
        meterRow('meterMemory', '内存', share(memoryUsed, memoryTotal),
          percentOf(memoryUsed, memoryTotal) == null ? '—' : percentOf(memoryUsed, memoryTotal) + '%',
          pressure(memoryUsed, memoryTotal) === 'high'),
        meterRow('meterDisk', '磁盘', share(diskUsed, metrics.diskTotal),
          percentOf(diskUsed, metrics.diskTotal) == null ? '—' : percentOf(diskUsed, metrics.diskTotal) + '%',
          percentOf(diskUsed, metrics.diskTotal) > 85),
        meterRow('meterCpu', 'CPU', share(metrics.cpuPercent, 100),
          typeof metrics.cpuPercent === 'number' ? Math.round(metrics.cpuPercent) + '%' : '—',
          false)
      ]
    },
    { id: 'dividerDisk', kind: 'divider' },
    ...diskNodes(metrics),
    { id: 'dividerProc', kind: 'divider' },
    ...processNodes(processSummary)
  ];

  const devices = deviceNodes(metrics);
  if (devices.length > 0) {
    children.push({ id: 'dividerDev', kind: 'divider' }, ...devices);
  }

  children.push({ id: 'tail', kind: 'spacer' });

  return { id: 'root', kind: 'column', padding: 16, spacing: 11, grow: false, children };
}

defineWidget({
  render(context) {
    const metrics = context.metrics || {};
    const memoryUsed = metrics.memoryUsedBytes;
    const memoryTotal = metrics.memoryTotalBytes;
    const usedPercent = percentOf(memoryUsed, memoryTotal);

    return {
      title: '内存',
      value: usedPercent == null ? '—' : usedPercent + '%',
      subtitle: gbNumber(memoryUsed) + ' / ' + gbNumber(memoryTotal) + ' GB',
      symbol: PRESSURE_SYMBOL[pressure(memoryUsed, memoryTotal)],
      surface: buildSurface(metrics, context.processSummary)
    };
  }
});
