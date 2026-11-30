# API 7 包内交互界面

本页是原生Surface规则。API18原生应用仍遵循这些节点/短运行脚本限制；Web小应用的DOM/Canvas和应用服务见[双运行方式](applications.md)，不要把80节点或两秒脚本预算套到Web文档。

API 16 的可选包内背景、字体设计和单行提交事件见 [基础表达扩展](../../../docs/api16-surface-foundation.md)。这些字段需要真实宿主回执支持 API 16；下列原有布局与事件规则保持兼容。

使用 `create DIR --template app` 创建标准脚本组件，清单为 `apiVersion: 7`、`presentation: { card: "standard", workspace: "app" }`。先验证宿主 ready 回执支持 API 7；旧宿主不能加载。API 7 当前在支持此接口的灵剪开发构建中可用，不能仅凭显示版本号判断。

## 界面与事件

`render(context)` 返回普通卡片字段和 `surface` 树。`onEvent(event, context)` 返回 `{ state, effects }`，随后宿主再调用 render。组件负责数据结构、选择、搜索、编辑、排序、恢复和迁移，宿主不按组件 ID 实现业务。

surface 仅表示 SDK 弹窗或岛内工作区的内容。窗口标题、关闭/收起和动画由宿主管理，不能在树内重复造窗口控件或改用独立窗口。见 [窗口容器与关闭](window-containers.md)。

同一组件可按任务组合快捷弹窗与完整工作区，但需先核对同实例路由和容器上下文。现有 `surface` 不是两套页面的自动路由器，`surface.close` 也不负责打开工作区；缺口应在设计中列明，按授权补通用能力后再使用，不能让两个容器靠各自复制一份业务状态运行。

```js
defineWidget({
  render(context) {
    return { title: '随手写', value: '打开', surface: {
      id: 'root', kind: 'column', padding: 20, children: [
        { id: 'heading', kind: 'text', text: '随手写', style: 'heading' },
        { id: 'body', kind: 'editor', label: '正文', placeholder: '开始输入…',
          event: 'edit', value: context.state.text || '', maxLength: 100000, focus: true }
      ]
    }};
  },
  onEvent(event, context) {
    return { state: event.id === 'edit' ? { ...context.state, text: event.value } : context.state };
  }
});
```

节点可用类型：column、row、split（两个子节点）、text、icon、input、editor、list、button、menu、spacer、divider。节点用稳定且唯一的 id；切换不同记录的编辑器时，应将记录 ID 纳入编辑器 id，避免草稿串到另一条记录。

常用字段见 `lib/sdk.d.ts` 的 WidgetSurfaceNode。交互节点需要可读的 label 和 event。button 的 value 作为事件值；list 的 items 含 id/title/subtitle/meta/symbol/selected，选择时传递条目 id。输入控件以 value 提供当前值；事件含 id、value、source（控件 id）和宿主提供的 origin。

布局参数 width/height、padding/spacing 有界。split.width 表示左栏宽度，会在窄容器内调整。style 提供 title/heading/body/caption/secondary/sidebar/surface 原生层级；button.variant 支持 primary/quiet/icon/destructive，confirmation 可为破坏性操作显示确认。focus 只在输入控件首次出现时请求焦点，普通保存不抢焦点。

本次视觉完善后的 API 7 开发基线还提供：alignment（leading/center/trailing）、maxWidth（24–1200pt）、grow（column 默认填充高度，false 为内容高度）、fontSize（9–40pt）及 weight（regular/medium/semibold/bold）。用于空态居中、受控阅读宽度及明确字体层级。`sidebar` 与 `surface` 分别使用系统窗口/文字背景色；`badge` 提供克制的强调色图标底，不叠玻璃材质。

`icon` 需要 symbol，可提供 label；装饰图标省略 label。`menu` 需要 label 和由 button/divider 组成的 children，操作仍由按钮的 event/value 定义；破坏性按钮的 confirmation 由持久工作区呈现，菜单关闭后仍能确认。列表为空时可用 placeholder 和 symbol 定义列表空态。以上能力需要本次完善后的实际宿主构建，不能仅依据同为 API 7 就假定早期开发构建具有全部样式能力。

宿主将输入防抖约 280ms，点击动作前先提交待保存的输入，按实例串行执行事件。输入 origin 为 input，文件返回为 file，均不允许触发外部效果；只有显式 action 可触发已声明的效果。不能用 render 自动弹文件窗口。

## 数据与资源边界

- 每实例 state 是独立 JSON，API 7 上限 1 MB，原有 API 保持 16 KB。组件应为实际内容设置合理容量并处理保存失败，不以扩大配额替代无限记录库。
- state 原子保存。输入控件本地持有尚未确认的草稿；普通退出会记录未提交输入，下次打开在禁止外部效果的情况下恢复。
- 控件内容最多 200000 字，组件可以用 maxLength 设置更小上限。节点最多 80、深度 10，每列表最多 1000 行。脚本仍最多 128 KB，API1–17包最多2MiB，API18包最多6MiB，Web文本资源另有限额。
- 脚本单次仍最多两秒，API 7 请求最多 6 MB、输出最多 4 MB。避免在每次输入里处理巨大数据或无限计算；按需运行，空闲没有持续脚本进程。
- state 需包含自己的 schemaVersion，升级兼容旧记录；导入不可信文件先完整验证，失败保留原数据。热更新保留实例与 state，业务迁移由组件完成。

## 文件操作

声明 `permissions.fileWrite` 后，显式按钮事件可返回：

```js
{ type: 'file.save', value: JSON.stringify({ name: 'backup.json', content: JSON.stringify(backup) }) }
```

声明 `permissions.fileRead` 后，可返回：

```js
{ type: 'file.open', value: JSON.stringify({ types: ['json'], event: 'importBackup' }) }
```

宿主打开系统文件对话框。导入仅接受用户选择的 UTF-8 json/txt/md、最多 1 MB，随后将内容以 `onEvent({ id: 'importBackup', value: 文本, source: 'file', origin: 'file' }, context)` 返回。导出内容最多 1 MB；组件不能指定任意绝对路径。取消不改变组件数据。剪贴板写入仍需 clipboardWrite。

## 开发验证

用 `preview DIR --event '{"id":"edit","value":"测试","source":"body","origin":"input"}'` 验证事件；指定 `--runner` 时同样提供 API 7 和事件给真实沙箱运行器。Node 测试可调用 `preview(pkg, context, null, event)` 连续传递返回的 state。

为自己的业务写具体断言，覆盖记录增删改查、连续编辑/切换、约定的恢复及迁移，不只验证树能解析。完成后按正常 dev/pack 流程取得真实宿主回执和完整工作区 PNG，再从包验证安装与仅更新组件后的运行。

## API 8 扩展

通用矩形热力图、分段选择、开关、紧凑排行、滚动容器和包内弹窗见 [按键汇总与弹窗](keyboard-usage.md)。这些能力需要 API 8，原有 API 7 组件继续沿用其协议。
