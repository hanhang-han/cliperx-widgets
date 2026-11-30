# API17 平台开发协议

API17 增加数据集、命名操作、每日计划和固定本地任务声明。先用 `capabilities --app PATH` 检查目标构建；目录支持、安装者授权及当前可用状态分别报告。此轮只做编译和契约检查，没有启动 App、真实模型/程序调用、原生体验验收或公开发布。

## 声明

完整示例见 `examples/daily-summary`、`examples/external-summary`、`examples/local-report`。`manifest.platform` 只允许 API17 标准 app 工作区：

```ts
{
  datasets?: { id, title?, recordSchema, maxRecords }[];
  operations: { id, title?, eventID, origins, effects, localExecutionTaskID? }[];
  schedules?: { id, title?, operationID, hour, minute, timeZone }[];
  localExecution?: { id, title?, arguments, stdin?, timeoutSeconds, maxOutputBytes }[];
}
```

最多 8 个 datasets、32 个 operations、16 个 schedules、8 个 localExecution，operations 必须非空；整个 platform 编码后不超过 64 KiB。旧 API 携带 platform（包括 null）会拒绝。ID 以字母开头，余下为字母/数字/点/下划线/横线，最多 120 字符；eventID 沿用事件 key，最多 40 字符。标题可选，非空、最多 80 字符。未支持的字段会被拒绝；包里没有程序路径、密钥、grants 或 enabled。

recordSchema 是封闭的 primitive object 子集：

```json
{
  "type": "object",
  "properties": {
    "date": { "type": "string", "maxLength": 10 },
    "summary": { "type": "string", "maxLength": 30000 }
  },
  "required": ["date", "summary"],
  "additionalProperties": false
}
```

properties 为 1–32 个字段，仅支持 string/number/integer/boolean；可选 required 与有限、顺序正确的 minimum/maximum。不支持嵌套、数组、null、类型强转或其他 JSON Schema 关键字。string maxLength 默认 32768，显式范围 1–32768，按 Unicode codepoint 计数；integer 为安全整数。每条 JSON 最多 64 KiB，maxRecords 为 1–10000；宿主另执行每数据集 4 MiB 总额、原子提交和去重。

## 事件和授权

operations.origins 仅为 user/schedule/agent/ingress，effects 是作者允许范围。model.request 仍需 permissions.modelGeneration；exec.request 需 localExecutionTaskID 指向固定任务。

原生 action 的 operationID 由宿主在验证真实 Surface 节点和 eventID 后补入；不能信任外部提供的 operationID 来授予权限。schedule/agent/ingress/job 是 API17 新事件来源，必须关联声明的 operation.eventID。后台操作不会伪造 userAction。

JS 离线契约只校验声明；Swift 放行 schedule/agent 的模型 effect 还需调用方显式传 `authorizedPlatformOperation: true`，由宿主 Invocation policy 先核对身份、包版本/digest、实例、操作、来源及 grant。目录和 manifest 不能替代安装者授权。

model、job、ingress 回调的 effects 必须为空。ingress 提交后刷新快照；job 回投已持久化终态，其 value JSON 包含 requestID/operationID/status/result/error/periodID 等。job 成功状态为 succeeded，旧 model 回调仍为 success，样例兼容两者。

每日 schedules 只有 hour(0–23)、minute(0–59)、IANA timeZone 默认值；必须由安装者启用。模型来源、取消、失败和额度由宿主管理，不因安装或离线校验而启动。

`context.datasets` 按 datasetID 返回 `{records:[{messageID,receivedAt,record}],totalCount,truncated}`。receivedAt 为 ISO8601；record 的值仅为 primitive。每数据集最多近期 100 条，跨数据集总 JSON 预算 256 KiB；truncated 表示快照有省略，完整数据保留在宿主数据集。不要将全量快照复制进组件 state。

## 固定执行

localExecution 只含固定参数与额度，不含安装者选择的程序。最多 32 个 arguments，每项最多 1024 UTF-8 字节；stdin 最多 64 KiB；禁止 NUL；timeoutSeconds 为 1–60，maxOutputBytes 为 1024–1048576。

exec.request 的 value 固定为 JSON `{requestID,taskID}`，不接受临时 executable/program/path/arguments/env。程序选择、身份绑定和授权由宿主管理；实际进程服务不可用时明确失败，task 声明本身不保证可运行。

## 同机定向追加

record.json 只放一条业务记录：

```bash
node bin/widget.mjs ingress --prepare \
  --instance 37e94cdc-e6dc-4fbd-a88c-70809db2b77a \
  --dataset summaries --message-id summary-2026-11-29 --file record.json
```

prepare 仅输出严格的 `{instanceID,datasetID,messageID,record}` envelope，不读取凭据、不发请求。messageID 使用稳定平台 ID，便于宿主处理幂等与冲突。

显式追加时，把 `--prepare` 换成 `--token-env CLIPERX_INGRESS_TOKEN`。token 从既有环境变量读取，不写文件、不打印、不放命令参数值。默认 POST `http://127.0.0.1:39727/v1/append`；可用 endpoint 指定数值 loopback HTTP 地址。仅接受 127.0.0.1 / [::1]、固定 /v1/append，无 URL 凭据/查询/片段，不跟随重定向、不附带 Origin。超时 5 秒、响应最多 64 KiB。服务、token 或授权不可用时失败，不自动启动 App。

外部程序不能直接写内部 state 文件。check、pack 与能力查询从不调用 ingress。此轮客户端发送逻辑仅用 mock transport 契约检查，未请求真实宿主服务。

## 开发样例

```bash
node bin/widget.mjs create ../daily --template daily-summary
node bin/widget.mjs create ../external --template external-summary
node bin/widget.mjs create ../report --template local-report
node bin/widget.mjs check examples/daily-summary
node bin/widget.mjs pack examples/external-summary --out /tmp/widget-packages
```

daily-summary 使用用户保存的材料和绑定模型；external-summary 读取数据集快照；local-report 仅声明固定 -h 参数，由安装者选择适合的程序。均为开发样例，未安装或发布。共享 manifest/record/invocation fixtures 验证 Swift/JS，TS、目录和 check/pack 另行检查；真实运行结果、原生体验与发布分别验收。

[四份平台开发样例统一入口](widget-platform-pilots.md)。
