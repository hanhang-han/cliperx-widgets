# 灵剪组件工坊

为灵剪的灵动岛开发社区小组件。组件使用 JavaScript 返回卡片数据，由灵剪原生渲染，支持深浅两种主题和单格、双格布局。

本仓库提供 Widget API 1–18、命令行工具、示例、公共组件目录，以及 Codex / Claude Code Skill。API 7–18 目前需要本机开发构建，不表示已发布客户端支持。API 13 新增温度/风扇/功耗、日历提醒、剪贴板摘要、本地数据源、认证 HTTP、系统动作和快捷指令，见 [API 13 能力目录](docs/api13-capabilities.md)；API 14 提供有界图片序列和像素插值，见 [图片能力](skills/cliperx-widget-development/references/images.md#api-14有界图片序列与像素插值)；API 15 提供由显式用户动作发起、结果回到同实例的 [包内模型请求](skills/cliperx-widget-development/references/models.md)；API 16 增加 [包内背景、字体设计与单行提交](docs/api16-surface-foundation.md)。工坊网站支持账号登录、包上传和审核。已有 GitHub Release 与目录 PR 发布工具继续可用。

API17 增加[数据集、命名操作、每日计划与固定本地任务](docs/api17-platform.md)，附 daily-summary / external-summary / local-report 模板及定向 ingress CLI。宿主绑定与授权决定能否实际运行；此轮只做编译和契约验证。

API18 提供[通用小应用与共用桥](docs/api18-applications.md)：[原生模式](examples/native-app/)和[精简 Web 起点](examples/web-starter/)；[Web 能力实验室](examples/web-app/)作为按需参考，共用 state/records/attachments/network/timers/events/navigation/resources。代码已开发，原生体验与全部能力手测由用户执行；清单、目录和离线 valid 不能代替授权或手测。

G1A 基础引擎技术样例：[图文与个性化外观](examples/foundation-gallery/)、[互动小猫咪](examples/foundation-pet/)、[可编辑列表](examples/foundation-list/)。三者采用同一包格式与原生容器，运行 API 16；它们用于开发验收，尚未作为市场产品发布或经过用户视觉确认。已公开的控件、容器、限制和实例数据边界见[基础引擎范围](docs/foundation-support-matrix.md)。

开发前可用 `node bin/widget.mjs capabilities --offline` 查 SDK 参考目录，用 `capabilities --app /绝对路径/CliperX.app` 只读目标构建，再运行 `check DIR --app ...` 比较声明和本次观察到的需求。支持、声明、授权与当前可用状态分别报告；目录缺项为未知。见[能力发现与证据边界](docs/capabilities.md)。

## 运行条件

- 开发工具使用 Node.js 20 或更高版本。
- 工坊投稿使用已有灵剪账号，GitHub Release 发布与目录 PR 使用已登录的 GitHub CLI。
- 在 App 中安装需要支持组件所声明 Widget API 的灵剪 macOS 版本，macOS 14 或更高。本仓库的宿主协议与运行器源码位于 `host/`，灵剪宿主已接入开发构建。

## 一句话发起组件开发

公开开发基线为 **SDK 0.5.0 / Widget API 1–18 / 灵剪 4.0.18（57）开发者预览**。配套客户端下载和校验值见 [发行元数据](https://cliperx.com/downloads/cliperx-widgets-release.json)，开发指南见 [官网](https://cliperx.com/workshop/develop)。普通更新频道与开发者预览分开；仅有相同显示版本号不足以证明兼容。

首次安装 SDK 和 Skill（Node.js 20+，配套灵剪宿主）：

```bash
git clone https://github.com/hanhang-han/cliperx-widgets.git
cd cliperx-widgets
node bin/widget.mjs setup
```

安装配套客户端后，先读取其实际能力：

```bash
node bin/widget.mjs capabilities --app /Applications/灵剪.app
```

目录应包含 API 18 及 `application.web`；目录缺失时支持情况为 unknown。组件按需要选择较低 API，原有 API 1–6 工程仍可使用。原生交互界面用 `app` / `native-app`，复杂 DOM/CSS/Canvas 用 `web-app`；完整示例分别见 `examples/foundation-list`、`examples/native-app` 和 `examples/web-starter`。安装、应用能力授权和业务验收分别核对，`ready` 只确认组件加载。

然后对 Codex 说：“使用 $cliperx-widget-development，帮我做一个能输入文字、统计字符数并复制结果的组件，先一步步讨论方案和设计，确认后开发并装到灵剪使用。”Claude Code 可运行 `setup --agent claude` 后使用同名 Skill。

Skill 由产品经理主导 [阶段与角色协作](skills/cliperx-widget-development/references/role-collaboration.md)：每阶段交付具体成果并征询用户意见，确认后交给对应设计师、前端及所需工程角色。基于 [产品蓝图](skills/cliperx-widget-development/references/product-blueprint.md) 贯通完整用户故事及原生对照，适用于不同领域的工具和包内应用，不强加多页面、后端服务或额外功能。

用户无需操作开发工具或列出全部功能。产品经理提出有理由的推荐，维护实际意见及成果版本，已有有效确认直接复用；“开始做”“重新生成”不能批准尚未展示的设计。代码细节在已确认阶段内由专业角色处理；用户只要讨论或设计时停在对应阶段。新建或整体重设计的需求澄清按 [访谈协议](skills/cliperx-widget-development/references/interview-protocol.md) 逐轮打分，歧义度降到 20% 以下才进入方案阶段。具体见 [需求访谈](skills/cliperx-widget-development/references/requirements.md)、[跨类型方案示例](skills/cliperx-widget-development/references/product-examples.md)。

首次运行需要在灵剪允许本地组件开发一次，之后保存开发目录中的源码即可更新；在工程目录修改时，Skill 会再次运行 dev 同步。无需工坊账号或公开上传。

开发工具也可单独使用：

```bash
node bin/widget.mjs create ../my-widget --name 我的工具 --template tool
node bin/widget.mjs check ../my-widget
node bin/widget.mjs dev ../my-widget
node bin/widget.mjs pack ../my-widget --out dist
```

`dev` 返回真实宿主执行回执和原生预览 PNG。`ready` 表示已运行并加入组件栏；`--no-open` 只放置源码。卡片模板为 info，原生表单工具为 tool，包内完整交互工作区为 app，自定义 AI 任务为 task-ai。协议及类型见 [协议](skills/cliperx-widget-development/references/protocol.md)、[类型](lib/sdk.d.ts)，视觉约定见 [外观与验收](skills/cliperx-widget-development/references/visual.md)。

AI 任务的执行端由安装者提供：Codex 支持文字和图片；API 5 的 model 任务支持文字，可使用灵剪账户、自己的兼容接口/Ollama 或可用的 Apple Intelligence。脚本不接收账号凭据。

## 示例

| 组件 | 功能 | 网络权限 |
|---|---|---|
| [专注计时](examples/focus-timer) | 开始、暂停、重置、原生倒计时、可配置时长 | 本地运行 |
| [Bug 单整理](examples/bug-report) | 作者定义输入、表单和指令，使用本机 Codex 整理证据与 Bug 单 | API 4 上下文任务 |
| [上下文准备](examples/context-preparation) | 岛内多选、任务输入、真实 Codex 对话和来源预览 | API 2 原生能力 |
| [文本处理](examples/text-processing) | 改写、总结、翻译、本机清理 | API 2 原生能力 |
| [AI 用量](examples/ai-usage) | Codex / Claude 剩余额度、重置天数和缓存状态 | API 2，本机 CodexBar |
| 收集篮基础模板 | `create --template task-basket`，共用原生收集篮任务区 | API 2 原生能力 |
| [GitHub 仓库](examples/github-stars) | Star、Fork、Issue、点击打开仓库、可配置仓库 | api.github.com |

```bash
node bin/widget.mjs preview examples/focus-timer --action toggle
node bin/widget.mjs preview examples/github-stars --live
node bin/widget.mjs pack examples/focus-timer
```

开发预览在 Node 中执行自己的脚本。App 使用独立、带 App Sandbox 的 JavaScriptCore 运行器。可在 macOS 使用相同运行器验收。

```bash
bash host/build-runner.sh
node bin/widget.mjs preview examples/focus-timer --action toggle --runner dist/CliperXWidgetRunner
```

## 上传到工坊

使用浏览器登录已有灵剪账号，再上传本地组件包。macOS 的工坊令牌保存在系统钥匙串，其他开发系统保存在仅当前用户可读的配置文件。

```bash
node bin/widget.mjs login
node bin/widget.mjs upload ../my-widget --source https://github.com/yourname/my-widget
node bin/widget.mjs status
node bin/widget.mjs status SUBMISSION_ID
```

`upload` 执行打包、建立草稿、上传和提交审核，打印真实投稿 ID、版本、SHA256 与状态。使用 `--draft` 可以只保存草稿，再通过 `submit --submission ID` 提交。待审稿可用 `withdraw ID` 撤回后修改。公开版本的内容需要递增版本号再上传。

组件工程可提供 `workshop.json`，填写 `category`、`tags`、`readme`、`changelog`、`minAppVersion` 和 `feedbackURL`，也可以用 `--metadata FILE` 指定。分类口径见 [工坊分类](docs/categories.md)。截图在网页投稿页上传。使用 `--api URL` 对接明确的本地开发服务，默认地址为 `https://api.cliperx.com/api/workshop`。

已有 GitHub Release 条目可以导入同一审核流程。

```bash
node bin/widget.mjs publish ../my-widget --repo yourname/your-repository
node bin/widget.mjs import --entry dist/com.yourname.my-widget.entry.json
```

已有目录 PR 流程仍可使用 `submit --entry FILE --catalog owner/catalog`。完整说明见 [发布文档](skills/cliperx-widget-development/references/publishing.md)。

## 安装 Codex / Claude Code Skill

克隆本仓库后，按使用的工具创建目录链接。

```bash
mkdir -p ~/.codex/skills
ln -s "$PWD/skills/cliperx-widget-development" ~/.codex/skills/cliperx-widget-development

mkdir -p ~/.claude/skills
ln -s "$PWD/skills/cliperx-widget-development" ~/.claude/skills/cliperx-widget-development
```

可以告诉 Codex「使用 `$cliperx-widget-development` 开发一个显示 GitHub Star 的灵剪组件并上传到工坊」，或在 Claude Code 中使用 `/cliperx-widget-development`。链接已存在时沿用现有安装位置。

## 宿主和目录维护

- `host/WorkshopContract.swift` 是包、清单和输出校验协议，`host/WorkshopRunner.swift` 是运行器。
- `registry/index.json` 保留旧 GitHub 目录；当前 App 从官方工坊 API 读取已审核目录，包下载时由 App 校验 SHA256 和完整清单。
- 更新发布应递增组件版本，用户更新时会重新看到权限声明。
- `lib/contract.mjs` 与主项目 `workshop-contract/protocol.mjs` 同步，两端共用 JS 校验；共享样例验证 Swift 一致性。
- 组件实例分别保存配置和状态，组件卸载后布局保留，重新安装可以恢复。
- `npm test` 验证打包、配置替换、输出限制和示例交互。

## 许可

SDK、开发工具、示例和 Skill 使用 [MIT](LICENSE) 许可。社区作者在组件清单中声明各自许可证，并负责所提交代码和资源的授权。

## 官方 AI 组件

已有上下文与文本处理组件继续兼容 Widget API 2。API 4/5 自定义 AI 任务可声明原生执行端；文字 model 任务复用宿主模型配置，Codex 任务支持图片。AI 用量读取用户本机 CodexBar 的已登录账户。

核心逻辑与 SwiftUI 集成源码位于 [host/integration](host/integration)。待开发方向记录在 [BACKLOG.md](BACKLOG.md)。


## 统一可拔插宿主

API 3 将内置原生组件和外部脚本组件接入同一注册、安装和生命周期管理。`examples/native-*` 提供官方原生声明，可独立打包更新。创建、配置和开发方法见 [基础组件文档](skills/cliperx-widget-development/references/base-components.md)。

原生模板可使用 `native-music`、`native-agent`、`native-metric`、`native-basket`。原生声明包提供 manifest，标准脚本包提供 manifest 和 widget.js。CLI 预览原生包时输出声明，实际原生界面由 App 提供。

## 开发自定义 AI 组件

使用 `task-ai` 模板定义接受的材料、参数、指令和 Markdown 结果，宿主提供选材、表单、任务进度、取消、重试和结果复制。

```bash
node bin/widget.mjs create ../my-ai --id com.yourname.bug-report --name 我的Bug单 --author yourname --template task-ai
node bin/widget.mjs validate ../my-ai
node bin/widget.mjs preview examples/bug-report --fixture examples/bug-report/preview.json
node bin/widget.mjs pack ../my-ai
```

`manifest.task.prompt` 可引用 `{{question}}` 和 `{{parameters.KEY}}`。参数内的内容按原文填入，未知变量会在打包时报告错误。`preview --fixture FILE` 从 fixture 的 parameters 与 question 展示实际任务指令，缺少必填值时显示具体参数错误。真实 AI 执行需要支持 Widget API 4 的灵剪及本机已登录的 Codex。

## 外观自定义（API 6）

支持自定义图片图标、纯色/渐变/图片背景、字体、三种布局和基础动效。作者默认样式随包分发，使用者可在组件详情的“外观…”中设置自己的实例。需要灵剪 4.0.17 / API 6 开发构建。

```sh
node bin/widget.mjs create ../my-styled-widget --template info --styled --name 我的组件
node bin/widget.mjs asset ../my-styled-widget --file /absolute/logo.png --name logo
```

完整配置、资源打包与验收见 [外观定制](skills/cliperx-widget-development/references/appearance.md)。

## 独立交互组件（API 7，本机开发构建）

`app` 模板把专属工作区布局与业务事件放在组件包中：`render` 返回通用原生控件树，`onEvent` 处理输入和操作，实例状态由宿主保存。适合备忘录等带列表和长文本编辑器的组件。无需在宿主按组件 ID 增加专属界面；共享运行环境仍需明确支持 API 7。

```sh
node bin/widget.mjs create ../my-app --template app --id com.yourname.notes --name 我的记录 --author yourname
node bin/widget.mjs check ../my-app
node bin/widget.mjs preview ../my-app --event '{"id":"edit","value":"真实输入","source":"draft","origin":"input"}'
node bin/widget.mjs dev ../my-app --app /absolute/path/ClipNote.app
```

API 7 支持列表、分栏、输入、长文本、按钮与状态反馈，实例状态上限为 1 MB，输入防抖且按序处理。声明 `fileRead` / `fileWrite` 后，可以由明确点击打开系统文件选择器导入或导出 UTF-8 文本；没有任意路径读写。输入及文件返回事件不能触发外部操作。完整字段、大小限制与行为见 [包内界面协议](skills/cliperx-widget-development/references/surface.md)。

使用 `dev` 回执核对宿主实际 API，不能只看 4.0.17 显示版本。固定兼容宿主后，再验证仅更新组件、数据保留和从分发包安装；详细交付标准见 [独立交付、设计与验收](skills/cliperx-widget-development/references/product-delivery.md)。

[四份平台开发样例：用途、配置与失效处理](docs/widget-platform-pilots.md)。
