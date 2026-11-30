# 工坊分类口径

组件工坊的分类在 `workshop.json` 的 `category` 字段声明，宿主机与工坊后端使用同一份共享契约校验。分类只影响发现与筛选，不会改变组件能力或权限。

## 分类表

| slug | 名称 | 适合的组件 | 常见能力 |
| --- | --- | --- | --- |
| `clipboard` | 剪贴板增强 | 剪贴板历史整理、内容清洗、快速粘贴、收集篮 | clipboardRead / clipboardWrite / context / text |
| `ai` | AI 与自动化 | AI 问答、摘要、翻译、Agent 状态、模型额度 | task / aiUsage / agentConversations / textProcessing |
| `productivity` | 效率工具 | 待办、计时、表单工具、快捷入口、通用工作流 | tool / app / context / notifications |
| `system` | 系统工具 | 电源、合盖、按键统计、系统设置类工具；兼容保留 | powerManagement / keyboardUsage / systemMetrics |
| `monitor` | 系统监控 | CPU/内存/温度/风扇/功耗/GPU、进程与网络仪表盘 | metrics / systemMetrics / processSummary / networkInfo |
| `developer` | 开发工具 | Git/PR、API 调试、日志、服务商配置、开发环境状态 | providerConfiguration / files / http / localData |
| `content` | 信息与内容 | RSS/资讯、订阅数据、日历与日程、外部服务状态 | sources / http / calendar / network |
| `lifestyle` | 生活与趣味 | 纪念日、习惯、倒数日、天气、提醒事项、轻量收藏 | reminders / notifications / localData / countdown |
| `other` | 其他 | 暂不属于以上分类的实验性组件 | 任意 |

`system` 保留给已有组件和系统设置类工具。新做的资源监控仪表盘请使用 `monitor`，不要继续放进 `system`，否则在目录里很难被发现。

## 选择规则

1. 先看组件解决的问题，不看它用了哪个 API。
2. 一个组件只选一个主分类；跨界的用 `tags` 补充，不要拆成多个分类。
3. 监控类（有实时指标、告警、历史趋势）优先 `monitor`；只是读取一次状态的工具仍归 `productivity`。
4. 面向开发者日常工作流的归 `developer`；只是消费某个公开 API 的归 `content`。
5. 没有明确归属时用 `other`，不要用 `ai` 充当默认分类。

## 标签建议

- 分类表达“是什么”，标签表达“给谁/什么场景”：`macos`、`menu-bar`、`coding`、`focus`、`finance`、`rss`、`health`。
- 标签最多 8 个，每个 40 字，不重复分类名。
- 不要在标签里写“最好用”“免费”等营销词。

## 兼容性

- 新增分类不改变旧组件的加载与权限；旧组件仍显示为原有分类。
- 工坊前端需要同步这些 slug 的中文名称；后端按 `category` 精确筛选，未知值会被契约拒绝。
- 修改分类只影响目录展示，不要求递增 `manifest.version`；但已发布组件编辑元数据需要走撤回/重新提交流程。
