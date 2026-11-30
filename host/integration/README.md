# API 2 宿主集成

这些 Swift 文件为灵剪 macOS 原生 AI 组件实现快照，使用仓库 MIT 许可。

- `WorkshopAICore.swift` 提供上下文整理、预算、文本变换和会话数据结构。
- `IslandAIWorkspace.swift` 管理选材、实例草稿、当前会话、流式回答及逐条文本处理。
- `WorkshopAIViews.swift` 提供岛内问答、文字与图片附件和历史对话选择。
- `WorkshopTextProcessing.swift` 提供翻译语言、请求缓存指纹和流式响应解析，`WorkshopTextProcessingView.swift` 提供单卡即时处理与来源设置。
- `WorkshopAnswerView.swift` 渲染 Markdown，`WorkshopConversationContent.swift` 保存材料信息和来源映射。
- `WorkshopCodexConversation.swift` 通过 Codex App Server 创建和续接真实会话，分页读取历史，接收回答增量。
- `WorkshopContextRuntime.swift` 准备图片附件，并创建本次调用使用的只读灵剪 MCP 凭据。
- `WorkshopCodexClient.swift` 为文本处理提供 Codex CLI 适配。
- `WorkshopAI.swift` 提供组件入口、模型请求、Keychain 和用量读取。

## 宿主接线

宿主需要现有的 `ClipboardLibrary`、隐私过滤、`ClipboardMCPServer`、`ClipboardMCPConfiguration`、`PasteQueueService`、岛内布局及应用服务。将原生文件加入应用 target，并在退出时调用 `IslandAIWorkspace.shared.flushDrafts()`。

API 2 组件使用 `contextPreparation`、`textProcessing`、`aiUsage`、`collectionBasket` 权限。脚本仅读取标准化计数和状态，用户点击后由宿主执行原生操作。声明相应权限并以 `prepare`、`process` 或 `open` 作为卡片主操作的组件，在权限检查后即时切换原生任务区；上下文和文本任务按实例保存，收集篮是全局共享队列。单格任务与信息卡的宿主样式见灵剪 `WorkshopViews.swift`。

收集篮由 `PasteQueueService` 保存有序条目 ID。自动收集只处理本机新捕获且通过隐私过滤的内容；脚本获得条数、收集开关、展开和粘贴状态，不获得条目正文。用户在原生界面加入、排序、移除与粘贴，关闭任务区或自动收集后队列仍保留。

`ClipboardLibrary.widgetContextMaterial(id:includeImages:)` 在手动选材和发送时重新检查来源与隐私。上下文问答允许图片，文本处理使用文字。剪贴板卡片在上下文模式中单击选择，支持 Command 点选、空格预览和 Esc 先关闭弹层。问答按钮使用 Command Return。

## Codex 问答

用户在灵动岛中选择新建 Codex 对话，或搜索并续接真实的历史对话。文字与图片随问题发送，回答和后续追问在岛内展示。历史消息按需分页加载。已发送附件随消息保留，输入栏可继续准备下一轮材料。

图片经 ImageIO 处理为 PNG，长边最多 2560 像素，文件保存在私有媒体目录，权限为 0600。Codex 通过 `localImage` 接收图片。持久化图片路径供历史会话续问时使用。

灵剪 MCP 为每次调用的可选能力。开启时，宿主创建只读连接，并通过本次 App Server 会话配置提供 `search`、`read_item`、`list_pinboards`。用户手动选择的附件始终随问题发送。调用结束或取消后撤销该连接凭据。配置通过本次执行进程传递。

MCP 状态查询按 `cliperx_island` 服务名检查本次连接，初始化期间等待该连接就绪，授权和连接错误分别反馈。会话列表、历史阅读与输入草稿由各自的取消和恢复逻辑管理。

## 紧凑问答界面

官方上下文组件使用单格尺寸。附件、问题输入、会话选择、MCP 开关和发送操作集中在底部输入卡，默认显示两个附件，其余材料通过数量入口管理。回答区域随实际内容增长，最多 420 点，并受当前屏幕和窗口可用高度约束，长回答在区域内滚动。SwiftUI 高度测量合并更新，输入卡在屏幕可用高度内优先展示。错误与重试使用输入卡内的反馈行。

## 即时文本处理

文本处理默认翻译，点选一张文字卡片即开始执行。语言、来源和默认动作由原生宿主保存，翻译源包含灵剪后端、Codex、自定义 OpenAI 兼容接口，并保留可用的 Apple Intelligence。切换卡片或设置会取消旧任务，按原文、动作、语言、来源和接口配置复用最近 20 个成功结果。原文与结果可切换查看。

灵剪后端复用带设备鉴权的 `/api/ai/chat`，兼容接口读取 OpenAI SSE 或 JSON，Codex 使用临时 App Server 会话流式回传。结果区按内容自适应，最多 420 点，并服从屏幕和窗口高度限制。密钥按接口地址保存在系统钥匙串，脚本仅获得 `appleAvailable`、`actionTitle` 和 `busy` 元数据。


## API 3 组件宿主

当前 App 使用 WidgetPluginRegistry 统一注册卡片与工作区渲染器，并管理组件实例、脚本刷新、事件订阅和宿主服务。内置原生组件由独立声明包提供，主 App 继续提供音乐、指标、Agent、剪贴板与模型接口。

原生声明和开发方法见 `skills/cliperx-widget-development/references/base-components.md`。包协议与运行器使用上一级目录中的 WorkshopContract.swift，原生渲染器和生命周期集成以主 App 的 IslandWorkspace/WidgetPluginRegistry.swift 为准。

## API 5 工具与任务

WorkshopViews.swift 提供通用原生表单、文字/列表/表格区块和工具工作区。工具复用 IslandTaskSurface.swift 的任务容器、图标与控件：顶部放处理选项，原文和结果按宽度使用双栏或上下排列，底部固定摘要与操作。第一个 multiline 字段为原文，第一块内容为主要结果，details 为简短统计。

dev 会生成真实卡片及完整工具工作区的深浅主题 PNG，工作区覆盖 760/420 点宽度。工作区使用 NSHostingView 截图以包含 NSTextView 编辑器，视觉验收不能只检查顶部卡片。

主 App 的 WidgetPluginRegistry 注册 tool 工作区并分配高度，IslandWorkspaceState 统一管理路由与关闭。IslandTaskSurface 依赖宿主的 IslandSkin、IslandLayoutSpacing、IslandWidgetPreferences 和应用服务；这些文件是集成快照，不是独立 Swift 包。任务参数与组件设置共用 WorkshopSetting。model 执行端复用宿主模型配置，文字材料及来源保持原生管理；图片使用 Codex 执行端。

## API 6 外观

WorkshopAppearanceViews.swift 提供原生卡片样式、实时预览和独立外观编辑窗口。图片选择器以附属表单打开，避免关闭灵动岛瞬态弹层后丢失草稿。WorkshopContract 校验作者外观及随包 assets；WidgetInstance 另存个人覆盖。具体协议见 references/appearance.md。

## API 7 包内交互界面（本机开发构建）

WorkshopSurfaceViews.swift 提供通用控件树、输入防抖与按实例隔离的编辑会话。它是与主 App 一致的集成快照，依赖宿主 WorkshopStore 的事件串行队列、保存及退出恢复接口；不能把单个文件当作独立 Swift 包接入。宿主需要注册通用 `app` 工作区、按实例调用 `sendSurfaceEvent`、退出时调用 `persistSurfaceDrafts`，并在通用效果执行处处理用户选择文件的导入导出。完整接线以主 App 的 WidgetWorkshop/WorkshopStore.swift、IslandWorkspace/WidgetPluginRegistry.swift 与 App/AppDelegate.swift 为准。

清单、运行器与 SDK 校验均需支持 API 7；只有渲染器快照不代表完整接入。组件专属布局和业务放在包的 `surface` / `onEvent`，宿主不增加组件 ID 分支。见 skills/cliperx-widget-development/references/surface.md。当前代码未公开发布为稳定客户端。

## API 8 弹窗容器快照

组件内容只使用 SDK 弹窗或岛内工作区。`WorkshopViews.swift` 将 `presentation.popover` 路由到 `WorkshopSurfacePopover`；`WorkshopSurfaceCharts.swift` 复用 `IslandPopoverHeader` 和 `islandPopoverSurface`，窗口关闭直接由宿主执行，包只声明内容。`surface.close` 的兼容请求由 WorkshopStore 发布 `surfaceDismissal`，不能替代宿主关闭入口。

`IslandTaskSurface.swift` 的弹窗部分已同步共用 `IslandPopoverPanel`、动画及关闭环境，不再使用旧 `.popover` 快照。`IslandPopoverState.swift` 对应主 App `WidgetLayout.swift` 中的定位与展示状态；接入时二选一，避免重复声明。还依赖当前宿主 `DynamicIslandPanel.consumePopoverEscape()`、V3DesignIcon、IslandSkin 的 popoverSurface/edgeHover 等、IslandAIWorkspace 弹层路由及 WorkshopStore 的 API 8 接线。它们仍是集成快照，不是可单文件导入的独立框架；完整权限和计数服务以实际 App 构建为准。

注入弹窗关闭环境时，局部 `islandDismissPopover` 必须在 inherited EnvironmentValues 的内部生效，避免整份旧环境把回调覆盖为空。所有关闭路径通过绑定走共用退场动画和清理。约束与原生验收见 `skills/cliperx-widget-development/references/window-containers.md`。

原生主面板的 Escape 入口还须配合 `IslandPopoverEscapeGuard`：`consumePopoverEscape()` 标记当前按键归弹窗，keyUp 或自动重复在调用 `cancelOperation` 前通过 `consumePopoverEscapeKeyEvent` 消费。仅依赖 150ms 时间窗口会把稍长按住后的释放当成第二次关闭。实际接线见主 App 的 AppDelegate.swift 与 IslandExpandedView.swift；不把这段窗口键盘处理放进组件脚本。

## API 10 计时与同实例路由（本机开发构建）

`WorkshopTimers.swift` 提供截止事件调度和本地通知适配，需加入应用 target。`WorkshopStore.swift` 在实例状态提交后更新截止调度；关闭容器保留计时，停用或卸载时取消。到点事件仍走实例串行队列，通知只允许来自已核对的运行 ID，授权只由使用者显式操作触发。

`WorkshopSurfaceViews.swift` 以原生读数渲染 countdown，提供有界分段进度、列表小图与一次性状态反馈，并复用宿主 `IslandControlStyle`。`WorkshopViews.swift` 和 `WorkshopSurfaceCharts.swift` 通过既有弹窗、工作区及动画完成 `surface.open` 路由；两个容器共用实例状态。顶部卡片须尊重 manifest 或个人覆盖声明的背景，不能叠加宿主旧的装饰图片；明暗外观跟随渲染环境。

协议、运行器、SDK 类型和实际 App 需同时支持 API 10。这里只固定本地兼容基线，未发布为稳定客户端；完整字段与恢复边界见 `skills/cliperx-widget-development/references/timers.md`。

## API 11 刘海活动（本地开发构建）

协议、运行器与 SDK 类型同步至 API 11。新增 IslandActivityArbiter、IslandActivityController 和 IslandActivityViews，接在灵剪已有根面板与 WidgetPluginRegistry；AppDelegate 把 Agent／AI／旧倒计时／音乐／系统活动输入统一调度。SDK 弹窗由根部持有，不依赖 CommunityWidgetCard 是否可见。完整规则及完全隐藏条件见 skills/cliperx-widget-development/references/island-activities.md。集成快照仍依赖真实宿主的原生服务，不是可单独运行的第三方窗口框架；源码快照不代表已发布客户端能力。

同一调度器负责 6 秒跨实例轮转，Agent 多会话共用外层位置；主刘海的 AgentIslandStatusView 必须传 allowsCycling:false，避免再启动内层轮播。普通打开只查看，明确固定才暂停自动轮转；完成及旧包 waiting + completed attention 在有限提醒后退出自动展示，结果入口保留。悬停及现有操作保护暂停轮转，无多个有效候选时取消轮转唤醒。


## API 12 目录与文件能力（本地开发构建）

新增 WorkshopFileCore、WorkshopFiles 与 WorkshopFileSurfaceViews，供任意声明权限的独立组件使用。目录由系统选择器授权；元数据分页、后台任务、事务记录、废纸篓恢复、实例缩略图、受保护路径和人工核对的进程操作由宿主管理。checklist/imageGrid、双读数卡和 progress 活动继续使用 SDK 外壳及既有岛内路由；没有组件专属窗口或 ID 分支。完整用法见 `docs/files-api12.md` 与 `lib/sdk.d.ts`。支持版本以真实宿主 API 回执为准，版本号本身不代表官方已发布。

## API17 本地平台集成（2026-11-29）

新增 WorkshopPlatformRuntime/SettingsView、WorkshopInvocation、WorkshopJobs、WorkshopIngress、WorkshopExecution、WorkshopModelBindings、WorkshopStateDocument。与宿主 Store/Preferences/MCP/AppDelegate 一同接线，不能仅复制一个 View 就视为功能可用。App 正常启动时调用 platform.start，最终退出先调用 platform.stop 的同步执行关闭闸门；stop 只用于本进程退出。

权限与凭据由宿主私有配置管理，包只声明需求。调用身份包含精确包摘要、实例、来源、操作及资源，回调不能扩大权限。context.invocation 仅为元数据（无操作时 operationID 为空字符串），不能作为授权凭据。任务和 ingress 的消费标记与业务 state 同次原子保存，内部 envelope v2 不暴露给作者。

同机 ingress 默认关闭；每日计划仅在 App 运行时执行；高级程序执行具有用户级访问权限，没有目录/网络沙箱保证。SDK tests 为纯逻辑/契约检查，未完成原生体验验收，未发布。完整声明与配置见 ../../docs/api17-platform.md。

## API18 双运行方式

新增应用Session/Views、Storage/Resources/Network、WebApplicationView/Policy与WorkshopApplicationClient.js（主App资源）。native沿用Surface并通过application.request，web从webFiles加载；都使用同一实例能力桥与摘要绑定授权。Store的开发扫描、替换/撤销/回滚、回调取消队列和PlatformSettingsView必须一起接线。原生/网页容器共用挂载owner，窗口隐藏会取消临时工作；不要仅凭全局isActive让两个renderer同时运行。

这些是实际主App实现快照，不是独立可编译SDK工程。依赖原宿主WidgetInstance/Preferences/Store/Secrets等；请对照主工程source list与Resources配置。方法/额度/恢复边界见 ../../docs/api18-applications.md。源码编译与离线检查已完成，原生验收由用户负责，未部署。

### 可选应用状态投影与定位

`context.application.state` 是已授权实例的持久应用state只读投影；state.set后纯卡片刷新异步合并，失败保留原读数，不改变写入回执。`WorkshopApplicationLocation.swift`提供可选location.current，必须一并配置主App顶层NSLocationUsageDescription与定位entitlement，且应用显式声明location能力。浏览器定位仍禁用。只在使用时创建CoreLocation，返回约公里级位置，无详细地址，不持续追踪。真实系统授权/定位未代验。

### 嵌入式应用呈现（2026-11-29）

同步 `WorkshopApplicationViews.swift`、`WorkshopSurfaceCharts.swift` 与 `IslandTaskSurface.swift`：Web 弹窗内容使用零内边距、无独立标题栏，宿主关闭/运行工具浮在右上角；工具菜单保留暂停、恢复、刷新及按需诊断。工作区保持原有宿主标题与收起。`islandPopoverSurface(width:contentInset:)` 的新参数默认12，旧调用布局不变。不要删除 `WorkshopApplicationControls` 的可见性与消失回调来隐藏工具栏，它仍负责会话激活和取消。

无权限、未准备和加载失败时关闭入口仍由宿主管理，不等待包内脚本。模板和作者文档需预留右上控制安全区域，避免重复绘制窗口控件。

### API18后台观察与通知/summary

新后台服务需连同Session/Store/Invocation/Timers及启动生命周期同步，后台任务不依赖Web renderer；应用撤权、卸载、摘要变化必须停止旧任务。不要把`.applicationRefresh`改成有副作用的入口，独立的`.applicationBackground`只可发送受权限限制的通知。summary/active与information attention需同步Contract及宿主arbiter/controller/renderer，Kind与Attention末尾追加保持已存记忆编码。接口及额度见docs/api18-applications.md；只拷JS client或提高最高API不能证明宿主支持这些能力。
