# 基础组件引擎：公开范围与数据边界

核对日期：2026-11-28。对象是本地 API16 开发宿主；分发版本需要实际回执确认。本文是 G1A 的源码和协议目录，不意味着表内每一种控件都在本轮重新做了完整人工验收。三类技术样例及证据由主项目 `WORKSHOP_DEVELOPMENT_PLAN.md` 统一维护。

## 表达范围

| 范围 | 可用表达 | 起始 API / 边界 |
| --- | --- | --- |
| 顶部卡片 | 标题、数值、副标题、符号；图片/文字封面；双读数 | 普通卡片沿用既有 API，图片 API9、双读数 API12；尺寸由宿主管理 |
| 布局 | column、row、split、spacer、divider、scroll、flow | 基础 Surface API7；scroll API8，flow API9；split/flow 恰好两个子节点 |
| 内容 | text、icon、image、countdown、progress | text/icon API7，image API9，countdown/progress API10 |
| 输入与操作 | input、editor、button、list、menu | API7；原生编辑与事件机制，菜单含 button/divider |
| 数据交互 | heatmap、segmented、toggle、ranking、checklist、imageGrid | 前四种 API8，后两种 API12；控件的实际事件值遵循现有协议 |
| 随包动画 | imageSequence、pixelated、transitionKey | 图集 API14、transitionKey API10；不需要逐帧重跑脚本 |
| 内容区个性化 | 节点纯色/渐变/资源图片背景、字体设计、局部语义文字明暗模式 | API16，详见 [新增契约](api16-surface-foundation.md) |
| Enter 提交 | input.submitEvent | API16；先提交当前编辑，成功后发送 action；editor 保持换行 |
| 弹窗与工作区 | 同一实例 Surface；标题、收起、关闭、焦点由宿主提供 | 包内工作区 API7、弹窗 API8；作者不能创建任意原生窗口 |

Surface 最多 80 个节点、深度 10；字体大小 9–40、padding/spacing 0–32、节点宽 24–1200、高 1–800。具体控件还有自己的限制，Swift/JS 校验器和 `lib/sdk.d.ts` 是字段依据。

图集最多 12 个播放帧、网格每方向 1–16、帧间隔 100–2000ms，随包图集最长边 1400px；资源最多 8 个、每张 512KB、合计 1MB，包上限 2MB。参见 [图片与动画](../skills/cliperx-widget-development/references/images.md)。隐藏和系统减少动态效果会停止连续播放；其行为与业务 state 分开。

卡片的 `manifest.appearance` 是作者默认，实例 `appearance` 覆盖它；恢复默认会清除个人覆盖。此范围包括通用文字、图片和双读数卡片，保留各自内容。卡片样式不自动覆盖工作区或弹窗；Surface 在内容节点声明背景和字体，宿主外壳与材质继续由宿主管理。

本轮固定点击、编辑/提交、选择、开关、菜单、确认操作、关闭与重开。没有增加全局快捷键、自由画布、任意拖拽、DOM/CSS、自定义字体文件或 Shell。焦点和键盘行为使用对应原生控件，不承诺一套尚未实现的全局键盘导航协议。

## 包与私人实例

| 对象 | 归属与版本 |
| --- | --- |
| 公开包 | manifest/script/assets 与包版本；不包含使用者 state、个人覆盖或密钥 |
| 安装实例 | 独立 UUID；配置、个人外观、资源和 state 属于安装者；同包多实例不共享私人状态 |
| 数据版本 | G1A 使用包自有 `state.schemaVersion`；作者负责识别旧字段并迁移，成功结果才进入宿主原子提交 |
| 宿主布局版本 | WidgetConfiguration.version 管理宿主布局序列化，不是组件业务数据版本 |
| 更新与回滚 | 沿用已有包和匹配 state/settings 快照；读取旧 state 失败必须中止更新，不能生成缺数据的备份 |

三类样例都使用 `schemaVersion: 1` 并接受旧字段；它们的上限由各自业务规则和现有宿主存储额度共同限制。保存/额度失败保留已提交数据，输入恢复日志保留尚未保存的编辑。迁移抛错或超过额度不会替换旧 state。

当前没有新增统一宿主 `dataVersion` 字段或通用迁移框架；后续数据接入和迁移声明由对应 DATA/SDK 工作包按真实需求扩展。包版本、API 版本、布局版本和数据版本不能混用。

## 工具与兼容

使用原有 `check`、`preview`、`dev`、`pack`。`preview` 验证脚本和协议；实际原生回执、输入、焦点、关闭及重开要在目标宿主验证。API1–15 包不接受 API16 新字段；旧字段沿用原行为。

技术样例：[`foundation-gallery`](../examples/foundation-gallery/)、[`foundation-pet`](../examples/foundation-pet/)、[`foundation-list`](../examples/foundation-list/)。它们用于引擎验收，尚未作为市场产品发布，也不代表用户已经确认视觉方向。
