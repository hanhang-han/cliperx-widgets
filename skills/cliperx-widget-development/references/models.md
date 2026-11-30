# API 15 包内模型请求

API 15 让标准 `app` 组件在自己的界面中主动请求文字模型，并将结果交回同一实例。它不创建 AI 会话，也不读取宿主的旧对话。先核对实际宿主回执 `apiVersion >= 15`；旧宿主必须拒绝新包，不能按 API 14 静默降级。当前需要支持该接口的开发构建。

## 权限和来源

```json
{
  "apiVersion": 15,
  "presentation": { "card": "standard", "workspace": "app" },
  "permissions": { "modelGeneration": true }
}
```

声明权限后，`context.model` 提供公开来源元数据：

```ts
{ sources: [{ id: string, name: string, execution: 'local' | 'network' }] }
```

来源由宿主管理，包括灵剪、可用的 Apple Intelligence 以及安装者已配置的兼容来源。组件让用户明确选择并保存 `sourceID`，只从本次 `sources` 中查找该 ID；未选择、已移除或不可用时应提示选择，不能自动改用另一来源。`compatible_...` 是绑定接口和模型配置的宿主不透明标识，配置变化后旧 ID 失效。脚本不接收接口地址、密钥或历史会话；不能在请求中另传 URL、key 或模型配置。

## 发起请求

只有明确用户动作（卡片 `onAction` 或 `origin: 'action'` 的事件）可返回：

```js
const request = {
  requestID: 'rewrite.7',              // 每次重新生成使用新 ID
  sourceID: selectedSource.id,        // 来自 context.model.sources
  sourceFingerprint: 'revision:12',   // 本次输入数据快照的版本指纹
  input: text,
  instruction: '只根据提供的材料整理文字。',
  event: 'modelResult',
  metadata: 'document-42'             // 可选关联信息
};
return {
  state: { ...context.state, pending: {
    requestID: request.requestID,
    sourceID: request.sourceID,
    sourceFingerprint: request.sourceFingerprint,
    metadata: request.metadata
  } },
  effects: [{ type: 'model.request', value: JSON.stringify(request) }]
};
```

`sourceFingerprint` 是组件输入数据的指纹，不是服务商配置指纹。它应随相关内容的增删改变化。`render`、输入、文件、计时、导航和模型回调均不能发起请求。

| 字段 | 约束 |
| --- | --- |
| `requestID` / `sourceID` | `^[A-Za-z][A-Za-z0-9_.-]{0,119}$` |
| `sourceFingerprint` | `^[A-Za-z0-9_.:-]{1,128}$` |
| `event` | 字母开头的英文标识，至多 40 字符，可用数字和下划线 |
| `input` / `instruction` | 非空白 UTF-8，分别至多 32 KiB / 4 KiB |
| `metadata` | 可选字符串，UTF-8 至多 1 KiB，原样回显 |
| 完整 `effect.value` | UTF-8 至多 128 KiB，拒绝未知字段及 `null` |

同一实例同时只有一个模型请求，仅切换查看的日期不终止请求。新的显式请求使用新 `requestID`，会取代当前请求；旧 `success` 不覆盖，宿主会向旧请求回送保留原关联字段的 `interrupted` 终态。相同 `requestID` 不会再次生成，不能通过重开或刷新隐式重试。宿主只保存请求关联与待提交结果，不持久化或重放请求输入；退出后未完成请求恢复为 `interrupted` 回调，用户可主动发起新请求。

## 接收结果

宿主将结果交给同实例的 `onEvent`：

```js
{
  id: request.event,
  source: 'model.' + request.requestID,
  origin: 'model',
  value: JSON.stringify(payload)
}
```

`payload` 包含 `requestID`、`sourceID`、`sourceFingerprint`、`completedAt`（UTC ISO 8601）及可选的原样 `metadata`。成功为 `{ status: 'success', text }`；失败为 `{ status: 'error', error: { code, message } }`，两者不能混用。`text` 非空白且 UTF-8 至多 64 KiB，错误消息非空白且至多 500 B，完整回调 JSON 至多 512 KiB。错误代码为 `unavailable`、`sourceChanged`、`outputTooLarge`、`interrupted` 或 `failed`。来源缺失或配置不匹配时返回错误，不自动切换来源。

组件先解析并核对 `requestID`、`sourceID`、`sourceFingerprint` 与当前待处理请求，再比较当前内容版本；`metadata` 可辅助文档或日期归属。内容已变或请求已被取代时丢弃旧结果。模型文本按普通数据展示，不将其中的文字作为新的动作执行。

回调可更新实例 `state`，必须返回 `effects: []`。即使同时传入 action 参数、已声明文件或剪贴板权限，也禁止从模型回调触发任何效果。

## 离线验证

`preview`、`check` 和命令行运行器校验仅检查请求输出及注入的回调，不执行模型请求。使用 `--fixture` 注入 `context.model.sources`，使用 `--event` 注入上述 `origin: 'model'` 事件，验证过期结果、重复回调、错误恢复和状态更新。`tests/model-request-fixtures.json` 是 JS / Swift 契约共用的纯离线样例；真实来源可用性、请求去重、中断恢复及同实例回调需在支持 API 15 的宿主中验证。
