# API 12: scoped files and data lists

The native host must acknowledge API 12. Widgets remain standalone JavaScript packages; file operations execute in the signed host after an explicit action and native confirmation. No shell bridge is exposed.

Declare `fileAccess` and subscribe to `files`. Add `fileManagement` for trash/restore, `filePermanentDelete` for removal, `processControl` for process signals, and `notifications` for an opt-in job completion reminder. Declaring a capability does not grant a directory. `files.authorize` uses the system directory picker and stores an instance-owned bookmark.

Effects take a JSON string matching `WidgetFilesRequest` in `lib/sdk.d.ts`:

| Effect | Behavior |
| --- | --- |
| `files.authorize` | Directory picker, optional `suggestedPath`, label and `scanAfter` |
| `files.revoke` | Revoke `rootID` and stop further access |
| `files.scan` / `files.cancel` | Durable job result, cancellation, optional photo signatures and bounded directory fingerprints |
| `files.query` | Metadata page; kind, authorized roots, exact parent, relative depth, path prefix, text, minimum bytes, modification date, sort and offset |
| `files.inspect` | Explicit occupancy/Git-status check and bounded MD/TXT preview for a captured entry ID |
| `files.reveal` | Reveal a captured entry in Finder |
| `files.apply` | Apply `ids` plus mode, or a mixed `plan` of `{id,mode,sourceID?}` |
| `files.restore` | Restore a successful trash/link record by `operationID`, without overwriting conflicts |
| `files.system` | On-demand process metadata refresh, with no argument/environment export |
| `files.terminate` | Native-confirmed SIGTERM, rechecking PID/start identity, orphan status, script and working-directory grants |

Modes are `trash`, `remove`, and `link`. Link requires freshly verified identical contents, backs up the duplicate to Trash, and rolls back if linking fails. Modified Git trees require `allowModifiedRepository` and explicit review in the package. Mutation rules must not rely solely on a root label.

Limits: 16 roots; 30,000 entries and depth 20 per scan; 200 metadata rows per query; 1,000 operations per request. Interrupted, unreadable or truncated directory totals stay unknown. Scans and mutations survive closing the widget UI. Pending operation journals remain visible after interruption and are never automatically replayed. Photos use local bounded dHash and instance-owned thumbnails; similarity is not proof of duplication.

`context.files` contains roots, current entries, job, recent operations, optional inspection, system/process metadata, and at most 1,000 top-level `topEntries` for package-defined overview calculations. `overviewPartial` marks incomplete overviews. Query state, grants and records survive host restarts. Entries and operations expose stable captured identities through IDs; arbitrary script paths cannot be supplied to mutations. Sensitive credentials, user containers themselves, system data, symlink-parent escapes and the host app are protected.

`checklist` and `imageGrid` are virtualized surface controls. `items` support selection, disabled state, group and badge. The primary `event` receives an item ID; `secondaryEvent` opens details. They retain the existing 80 layout-node and 1,000 list-item limits. The top card can declare exactly two bounded `readings: [{label,value},{label,value}]`. A `progress` island activity uses a host-managed run ID, optional normalized progress, and an explicit inline stop action without a fake deadline.

Moving files to Trash on the same volume does not free disk space. Report logical removed bytes, trashed bytes and system-reported availability separately. Do not promise recovery after permanent removal or an emptied/changed Trash item.

## Bundled native engines / 原生业务引擎

支持此扩展的宿主允许包声明 `permissions.nativeEngines: ["cleanzo"]`，通过显式操作返回 `files.engine` 效果，值为 JSON `{engine, method, arguments}`，其中 arguments 是 JSON 对象字符串。仍需 fileAccess，修改文件另需 fileManagement，永久清理需 filePermanentDelete，退出进程需 processControl。此能力属于 API 12 的可选原生模块扩展；普通 API 12 宿主不必含引擎。先检查 `context.files.engine.available` 和实际执行结果，不能只凭版本号。

`context.files.engine` 含 busy、method、error、version、completedAt 与 results（按 method 保存最近返回）；`files` 订阅在任务完成后刷新。引擎注册表只允许宿主随构建打包、签名的固定可执行程序与方法，包不能指定 shell 或可执行文件路径。调用是异步任务，关闭工作区不中断业务；显式 cancel 或移除实例会终止进程。修改操作必须由宿主原生确认。运行数据与记录按组件实例隔离。

Cleanzo 模块使用主项目 `ThirdParty/Cleanzo` 的 MIT Go 源码和 JSON adapter，构建脚本将它放入 App 的 `Contents/Helpers/CliperXCleanzoEngine` 并签名。它是可选原生运行依赖，脚本包不能将它带到尚未提供该模块的宿主。SDK 集成快照本身不含 Go 引擎；集成者需同时构建该模块并保留上游与依赖许可。模块扫描本机用户/应用目录，不限于 files.authorize 的选择器目录，权限说明必须披露这个范围。没有权限的项目保留原引擎错误，不绕过系统授权。

Read methods: overview, junk, space, large, photos, apps, orphans, appDetail, ai, skills, status, processes, history. Mutations: cleanJunk, cleanPaths, uninstall, cleanAI, trashSkills, linkSkill, restore, quit. 各参数及返回数据对应 Cleanzo v0.6.2 原始模型，布局与事件由组件包适配。不得将真实文件路径用作 surface row id，应使用稳定且符合协议的标识。
