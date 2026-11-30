# 可选视觉模式

按 [主要任务](visual-ambition.md) 选用，不要求每个组件包含这些模式。A–F 偏读数与监控，G–H 用于内容与快捷操作；例子的字号、图表和提醒不是通用交付清单。先核对本次 SDK 支持，没有可靠数据不画历史或预测。

## A. 大主值卡片（appearance value）

适用：一个核心数字，例如剩余额度、今日专注、待处理数。

```json
{
  "apiVersion": 12,
  "appearance": {
    "icon": "gauge.medium",
    "iconSource": "symbol",
    "background": "theme",
    "foreground": "automatic",
    "font": "rounded",
    "textSize": "large",
    "weight": "semibold",
    "layout": "value",
    "animation": "numeric"
  }
}
```

```js
render(context) {
  return {
    title: 'Codex · 周额度',
    value: '剩余 22%',
    subtitle: '预计 16h3m 用尽',
    symbol: 'gauge.medium',
    // 不要再返回 readings，否则宿主优先渲染双读数模板，appearance 不生效
  };
}
```

- 需要突出一个主值时使用此模式；确有双读数比较需求时保留合适的双读数布局，不为 appearance 强行删掉必要信息。
- `numeric` 只做数字过渡，不常驻；`pulse` 更适合文字状态。

## B. 双分段仪表

适用：用量 vs 时间、完成 vs 目标、当前 vs 预算。

```js
function meterRow(id, label, fraction, text, tint) {
  return {
    id, kind: 'row', spacing: 8, rowAlignment: 'center',
    children: [
      { id: `${id}Label`, kind: 'text', text: label, style: 'caption',
        foreground: 'secondary', width: 26, fontSize: 10 },
      { id: `${id}Meter`, kind: 'progress', segments: 12,
        progress: Math.max(0, Math.min(1, fraction)), tint, height: 5,
        transitionKey: text },
      { id: `${id}Value`, kind: 'text', text, style: 'caption',
        foreground: 'secondary', width: 32, alignment: 'trailing', fontSize: 10 }
    ]
  };
}
```

- `segments` 上限是 12；不要写 16 或 20。
- `progress` 需要 API 10；`transitionKey` 也需 API 10。
- 两条仪表最好用不同 tint（例如用量橙、时间蓝），但整页只保留一个真正的“警告色”。

## C. 预测柱状图（heatmap）

适用：有可靠采样窗口和变化速率、且用户确实需要外推趋势。只拿到一次余量或累计使用量时不采用此模式；没有历史不意味着必然可以预测。

```js
function projectionPoints(main) {
  if (!main || main.rate == null || main.used <= 0 || main.used >= 100) return [];
  const points = [];
  for (let i = 0; i < 12; i++) {
    points.push(Math.max(0, Math.min(100, 100 - (main.used + main.rate * i * 3600000))));
  }
  return points[0] - points[points.length - 1] < 0.5 ? [] : points;
}

const points = projectionPoints(main);
const max = Math.max(...points, 1);
const node = {
  id: 'chart', kind: 'heatmap',
  label: '未来 12 小时额度预测', event: 'chart',
  canvasWidth: 12, canvasHeight: 100, showValues: false, height: 66,
  tint: warn ? 'orange' : 'blue',
  cells: points.map((point, index) => {
    const height = Math.max(3, (point / max) * 100);
    return {
      id: `bar${index}`, label: `${index}小时后预计剩余${Math.round(point)}%`,
      x: index + 0.14, y: 100 - height,
      width: 0.72, height, value: point
    };
  })
};
```

- `heatmap` 是通用矩形数据图，不是坐标轴图表；用柱高和颜色表达数值。
- 每个 cell 的 `label` 必填（1–40 字符），保留可读名称。标签影响构图时核对宿主支持的展示方式或换合适表达，不用不可见字符绕过语义要求。
- 这是**预测**，不是历史；标题必须写“按当前节奏”。没有速率或下降小于 0.5 时不要画。
- 最多 256 个 cell；越界、负数坐标会被拒绝。

## D. 低额度刘海活动

适用：持续状态或需要入口的警告。普通静态信息不要常驻刘海。

```js
function buildActivity(view, context) {
  const enabled = String(context.settings?.lowQuotaAlert ?? 'true') !== 'false';
  if (!enabled || !view.main) return undefined;
  const main = view.main;
  const low = main.remain <= 20 || (main.exhaustsBeforeReset && main.used > 0);
  if (!low) return undefined;
  return {
    id: `quota-${view.provider}`,
    runId: `quota-${view.provider}-${main.resetAt ?? 0}`,
    template: 'progress',
    progress: Math.max(0, Math.min(1, main.remain / 100)),
    state: 'running',
    title: `${view.name} 额度偏低`,
    value: `剩余 ${main.remain}%`,
    icon: 'gauge.medium',
    open: { container: 'popover' }
  };
}
```

- `progress` 模板需要 API 12；`title`/`value` 各 20 字以内；`open` 的容器必须已在清单声明。
- 提供用户可关闭的设置（toggle），阈值写清；不要在正常状态占用刘海。
- 进度条表示“剩余比例”还是“已用比例”要固定并在文案里一致。

## E. 无序号列表

适用：窗口、记录、来源列表。

```js
{
  id: 'windows', kind: 'list', label: '额度窗口', event: 'window',
  metaPlacement: 'trailing',
  height: Math.min(120, 12 + items.length * 44),
  items: items.map((item) => ({
    id: item.id,
    title: item.title,
    subtitle: item.subtitle,
    meta: item.meta
  }))
}
```

- `list` 不自动编号；`ranking` 会加“01”并带进度条。需要平滑条时用 `ranking`，其余优先 `list`。
- 紧凑弹窗中的摘要列表要有高度预算；完整记录、搜索和长列表进入工作区，不把此处示例高度作为所有列表的固定尺寸。

## F. 数值变化反馈

```js
{ id: 'heroValue', kind: 'text', text: value, style: 'title',
  fontSize: 30, weight: 'semibold', transitionKey: value }
```

- `transitionKey` 在值变化时触发宿主轻弹；不可见时不持续运行。
- 减少动态效果由宿主处理；作者不要自建循环动画。

## G. 记录与编辑

适用：笔记、待办、收藏与正文管理。

- 主要内容直接进入列表或编辑区；只有一个对象时不保留无用侧栏，多对象需要浏览/详情关系时再分栏。
- 当前对象、选中态、编辑焦点与保存反馈清楚；新增空态提供直接入口，不在正文上方添加无关统计首页。
- 保持条目与编辑器 ID 稳定，切换对象不串草稿，保存失败可重试。文字与标准列表本身可以完成设计，无需补仪表或图片。

## H. 快捷状态与动作

适用：播放、计时、来源切换与快捷添加。

- 卡片展示当前状态，点击进入能直接操作的小弹窗；主要控制不再藏一层详情页。
- 状态和按钮含义对应，提交/失败有明确反馈，重复点击不启动重复任务。
- 确有完整记录管理时，再从明确入口进入同实例工作区。关闭弹窗不结束业务，计时与草稿连续保留。

## 案例：需要窗口对比的额度组件

仅在任务需要比较额度窗口、并已有可靠速率时，下面是一个可选方向；若用户只要“剩余量和重置时间”，清楚的数字卡即可，不扩展预测或刘海提醒。

| | 需要解决的问题 | 可选改法 |
| --- | --- | --- |
| 卡片 | 用户难以区分剩余量和补充说明 | 剩余量为主，重置时间为辅，控制实际字号与截断 |
| 详情 | 不同窗口的额度/时间关系难比较 | 同尺度成对仪表及明确单位；只在需要时加可靠预测 |
| 动效 | 刷新后重要变化不易发现 | 需要时用有限数字过渡，避免每次刷新都轻弹 |
| 刘海 | 用户明确需要低额度提醒 | 设阈值和可关闭入口，正常状态不占位 |
| 结果 | 界面有数据，但判断与操作费力 | 用户更快找到余量、重置时间及所需操作 |

改进应对应实际问题；没有上述问题时，不照表增加控件或功能。
