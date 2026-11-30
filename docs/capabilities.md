# 能力发现与目标构建检查

目录是现有协议的机器可读索引，供 CLI 和 AI 编写组件时查阅。它不增加组件 API、调用入口、权限或执行路径。组件继续使用 `sdk.d.ts` 的字段、事件和 effect；Swift 与 `lib/contract.mjs` 继续校验真实执行。

```bash
node bin/widget.mjs capabilities --offline
node bin/widget.mjs capabilities --app /绝对路径/CliperX.app
node bin/widget.mjs check examples/foundation-list --app /绝对路径/CliperX.app
```

`capabilities` 只读文件，不启动 App、不安装组件、不执行组件脚本、不调用 context 服务、不联网、不申请系统权限、不请求模型。XML Info.plist 可跨平台读取；二进制 Info.plist 在 macOS 使用系统 `plutil` 只读解码。`check` 仍按既有流程离线执行作者脚本的首屏与顶层 actions，用已有契约校验输出；声明的 HTTP、日历或模型能力不会因此实际执行。

## 三种证据

| 来源 | 能证明什么 | 无法证明什么 |
| --- | --- | --- |
| `--offline`，`source: sdk-reference` | 此 SDK 文档化的能力、类型、契约与限制 | 某个 App 支持、用户授权、当前能运行 |
| `--app`，`source: app-bundle` | 该真实 bundle 路径中的构建信息、目录内容及 SHA-256 | 进程正在运行、权限已授予、资源或模型现在可用 |
| 真实 `dev` 回执 | 该请求实际达到的状态；可选构建、bundle 与目录身份 | 未运行的事件分支、所有业务流程或原生视觉均通过 |

新回执可以附带 `hostBuild`、`bundleID`、`bundlePath`、`catalogSchemaVersion`、`catalogSHA256`。`dev --app` 对存在的元数据与只读目标进行核对；路径、构建或目录 digest 矛盾会明确失败。旧回执仍沿用 `requestID` / 组件 ID / API 校验；缺少新字段时 `hostVerification` 对应项为 `unknown`，不能声称已匹配真实进程身份。

`capabilities --app` 没有把目录 hash 与外部信任来源比较，也不验证 App 签名。目录 hash 标识读到的字节；与真实回执核对后才报告这两份证据是否一致。

## 四个独立状态

```json
{
  "id": "ai.model.request",
  "support": "supported",
  "declaration": "declared",
  "authorization": "unknown",
  "availability": "unknown"
}
```

- `support`：目标目录是否列出所需 ID 和 revision。`supported` 是构建的静态支持声明。没有目标、旧 App 无目录、不认识目录 schema、目录不合法或目录缺项时为 `unknown`。只有已知 API 范围或明确 revision 不满足时才为 `unsupported`。
- `declaration`：检查组件时，`declared` 表示相应 manifest 前提或访问范围已声明；内置 state 为 `implicit`。只查目录、没有组件时为 `unknown`。它不等于用户已授权。
- `authorization`：此轮不读取用户授权状态，始终为 `unknown`。
- `availability`：此轮不采集动态上下文，始终为 `unknown`；不将存在的模型来源或文件资源推断成可用。

目录固定 `coverage: listed-only`。缺少描述项表示未报告；不能借此推断没有实现。相同 Widget API16 的两个构建也可以有不同目录和能力支持。

## 检查覆盖与首批八项

`check` 的 `capabilities.coverage` 为 `declared-and-observed`，记录 manifest 声明和这次离线输出看到的字段。它不会穷举 Surface 事件、所有输入状态或任意 JavaScript 条件分支。`valid: true` 仅保留既有离线契约校验含义；目标兼容性另外放在 `capabilities.compatibility`。

| ID | 现有字段或契约 | 最低接受声明 |
| --- | --- | --- |
| `ui.surface` | `view.surface` / `WidgetSurfaceNode` | API7 |
| `ui.surface.background` | 节点 `background` / `WidgetSurfaceBackground` | API16 |
| `ui.surface.fontDesign` | 节点 `fontDesign` | API16 |
| `ui.surface.input.submit` | 单行 `input.submitEvent` | API16 |
| `data.state` | `context.state`、`result.state`，按安装实例保存 | API1；API7 起 1 MiB |
| `ui.imageSequence` | `imageSequence`、`pixelated`、随包 `asset:` 图集 | API14 |
| `system.storage.capacity` | `systemMetrics` 下 `metrics.diskTotal` / `diskAvailable` | 当前契约接受 API1；不代表历史 API1 支持 |
| `ai.model.request` | `model.request`、`WidgetModelRequest` / `WidgetModelResponse` | API15，显式动作 |

`systemMetrics` 是包含 CPU、内存、网络及容量的宽声明。检查会报告磁盘容量的访问候选，标记 `required: false`，因为仅看该声明不能证明脚本依赖容量字段。`permissions.metrics: ["disk"]` 是磁盘读写吞吐量，不能替代容量权限。容量的 `diskAvailable` 使用 home volume 的 important-usage 可用容量语义；字段缺失应按不可用处理。

模型描述项只索引已存在的显式 `model.request`。目录查询不会枚举或调用模型。模型回调仍必须返回空 effects；API17 的计划模型、同机接入与固定任务另见 api17-platform.md；它们仍需宿主授权，目录查询不会执行。

`compatibility.status` 的 `compatible` 仅针对 `scope: listed-requirements` 中本次可识别的必需项；`incompatible` 表示存在已知冲突；`unknown` 表示证据不够。尚未纳入目录的有效权限列在 `unmappedPermissions`，整体结果保留 `unknown`。任何结果都不替代真实 dev、关键事件与原生验收。

## 单源维护和版本

- 唯一手工维护源在主项目 `clipnote/workshop-contract/capabilities.json`。
- 本仓 `lib/capabilities.json` 是机械副本，必须逐字节一致。两仓相邻时 `npm test` 自动核对；独立 SDK checkout 校验自身目录、真实 validator 导出、类型引用和文档位置。
- App 构建将 canonical 文件复制为 `Contents/Resources/capabilities.json`。构建接线由主项目负责；CLI 不会替 App 生成支持声明。
- `typeRef` 的 symbol/member/pick 只引用现有 `sdk.d.ts`；`validatorRefs` 只引用已有 `contract` 导出。binding 是描述性名称，不作为代码或可执行路径解析。
- Widget API、目录 `schemaVersion`、每项能力 `revision`、目录字节 hash、组件版本及组件自有 `state.schemaVersion` 各自独立。增加查询工具和回执元数据不需要升级 Widget API。

```bash
# 有 TypeScript 编译器时校验所有真实 typeRef；CLI 本身无 TypeScript 依赖。
tsc --strict --noEmit --lib es2020 tests/capability-types.ts
# 或把 CLIPERX_TYPESCRIPT 指向已有 typescript/lib/tsc.js 后运行目录测试。
node --test tests/capabilities.test.mjs
```

目录测试覆盖同 API 不同目录、部分目录缺项、旧 App、未知 schema、回执 hash 矛盾、三份基础样例、容量访问候选和离线模型 effect 识别。当前目录工具交付不意味着 G1A 原生验收或整个 G1B 已完成。

API17 目录另外覆盖已有 HTTP、文件/图片导入、系统快照及 platform.datasets/platform.operations/jobs.daily。目录仍为 listed-only，动态授权与可用状态始终不由纯查询推断。
