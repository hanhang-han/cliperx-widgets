# API 16：包内背景、字体设计与单行提交

API 16 为包内 Surface 增加可选的原生背景、字体设计和单行输入提交事件。它使用现有布局、资源和事件机制，不增加网络、文件或 Shell 权限。

需要目标宿主的真实开发回执支持 `apiVersion >= 16`。源码、SDK 类型或 App 显示版本不能单独证明当前进程已经支持。使用新字段时将组件清单设为 API 16；API 1–15 的原有组件继续沿用原规则。

## 包内背景

任意 Surface 节点可以声明 `background`。背景跟随节点范围和已有圆角，不修改宿主外壳、窗口或材质。它与顶部卡片的 `manifest.appearance` 及使用者实例外观分别管理；卡片外观不会自动覆盖工作区。

```js
{
  id: 'reading', kind: 'column', padding: 20, spacing: 12,
  background: {
    kind: 'gradient', color: '#F3EAD9', secondaryColor: '#C7DBCC',
    opacity: 1, foreground: 'dark'
  },
  children: [
    { id: 'title', kind: 'text', text: '今日片段', fontDesign: 'serif', fontSize: 22 },
    { id: 'body', kind: 'text', text: '组件自己的内容与布局。', fontDesign: 'system' }
  ]
}
```

背景字段按类型互斥：

| kind | 必需字段 | 可选字段 |
| --- | --- | --- |
| solid | color：`#RRGGBB` | opacity、foreground |
| gradient | color、secondaryColor：`#RRGGBB` | opacity、foreground |
| image | image：`asset:ID` 或已授权 `media:ID` | imageFit：cover/contain、opacity、foreground |

- opacity 为 0–1 的数值，省略时为 1。
- foreground 为 automatic/light/dark，表示区域内语义文字采用的明暗模式。文字继续使用 `.primary` 等系统语义色；它与节点既有的 foreground 层级字段不同。
- automatic 使用宿主定义的可读性处理；图片区域附带对比处理，不依赖壁纸采样。
- 图片只引用现有随包资源或用户已导入的实例资源，不接受远程 URL。`media:` 背景与正文图片一样需要 imageImport 或 fileAccess 及真实资源授权。
- 不接受 CSS、渐变脚本、任意文件路径或未知背景字段。图片缺失和资源加载失败仍应在真实原生预览中检查。

## 字体设计

节点可设置 `fontDesign: 'system' | 'rounded' | 'serif' | 'monospaced'`，与现有 fontSize、weight 配合。字体设计由当前节点传递给后代；子节点可以显式设置自己的 fontDesign 覆盖，包括设为 system 恢复系统字形。不支持上传字体文件。

## 单行输入提交

`input` 保持现有 `event` 作为编辑事件，并可增加 `submitEvent`。`editor` 不接受此字段，Enter 继续输入换行。

```js
defineWidget({
  render(context) {
    return {
      title: '随手记', value: String((context.state.items || []).length) + ' 条',
      surface: { id: 'root', kind: 'column', spacing: 12, children: [
        { id: 'draft', kind: 'input', label: '新事项', event: 'editDraft',
          submitEvent: 'addItem', value: context.state.draft || '', maxLength: 200,
          fontDesign: 'rounded', placeholder: '输入后按 Enter 添加' },
        { id: 'items', kind: 'text', text: (context.state.items || []).join('\n') }
      ] }
    };
  },
  onEvent(event, context) {
    const state = context.state;
    if (event.id === 'editDraft') return { state: { ...state, draft: event.value } };
    if (event.id === 'addItem' && event.origin === 'action') {
      const title = (state.draft || '').trim();
      if (!title) return {};
      return { state: { ...state, draft: '', items: [...(state.items || []), title].slice(-100) } };
    }
    return {};
  }
});
```

宿主先成功提交尚未保存的编辑，再发送 `submitEvent` 的 action。保存失败时保留草稿并阻止提交动作。业务逻辑应读取已提交的 state；Enter 不会额外授予其他权限，外部效果仍经过原有用户动作与能力校验。

## 验证

使用现有 `check`、`preview`、`dev`、`pack`；不需要另一套创作流程。检查至少覆盖：

1. API 16 正常接受新字段，API 15 或更早明确拒绝，而非静默忽略。
2. 背景类型字段互斥，资源引用有效，字体和事件名可用。
3. 单行 Enter 在编辑保存之后执行；快速连续操作、失败恢复与重开保持正确。
4. 原生显示中的背景、深浅主题、图片对比和字体，以及卡片/弹窗/工作区各自范围。

SDK 校验通过只证明协议与脚本结果有效；实际视觉、焦点、保存和运行体验应在目标构建中验证。
