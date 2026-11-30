# API 13 宿主能力目录

本页主要描述API13的声明式上下文与原生动作。API17后台任务/本机执行读[平台能力](platform.md)，API18动态网络/CRUD/附件/流读[应用桥](applications.md)。这些接口不等价：Web页面不能直接读取所有context或调用所有旧effects。

API 13 把原先必须写进宿主的系统读取能力开放为声明式权限。组件仍然不能直接访问文件系统、shell、IOKit 或网络；所有数据由宿主代理，并在 `context` 中出现。

先核对真实宿主回执的 `apiVersion >= 13`，再使用这些字段。未声明或未授权的字段不会出现在 `context` 里，组件必须自己处理缺失。

## 权限与 context 对照

| 权限 | context | 说明 |
| --- | --- | --- |
| `metrics: ["thermal","load","temperature","gpuTemperature","fan","power","batteryHealth","gpu",...]` | `context.metrics` | 原有的 cpu/memory/network/disk/battery 继续可用；新增字段见下。声明的 `systemMetrics` 已提供 `diskTotal`/`diskAvailable`（当前用户主卷，字节） |
| `processSummary: true` | `context.processSummary` | 前 6 个 CPU/内存进程，仅名称、pid、占用 |
| `networkInfo: true` | `context.networkInfo` | 本机 IPv4、接口列表、是否存在 VPN 接口 |
| `deviceInfo: true` | `context.deviceInfo` | 显示器与音频输出设备列表 |
| `frontmostApp: true` | `context.frontmostApp` | 当前前台 App 名称与 bundle id |
| `clipboardRead: ["summary","lastItem"]` | `context.clipboard` | 总数、类型分布、今日数量；`lastItem` 额外提供一条文本 |
| `calendar: ["nextEvent","todayEvents"]` | `context.calendar` | 首次触发系统日历授权；未授权时 `authorized: false` |
| `reminders: ["due"]` | `context.reminders` | 未来 7 天未完成提醒，首次触发系统授权 |
| `localData: true` + `localSources` | `context.localData[sourceID]` | 用户通过系统面板选择的本地文件，见下 |
| `actions: ["volume","mute","darkMode","brightness","openApp"]` | — | 只能由 effect 触发，见下 |
| `shortcuts: true` | — | `shortcut.run` effect |
| `http: { methods, secrets }` | `context.data` / `context.errors` | 认证数据源，见下 |

### metrics 新增字段

```ts
temperatureC?: number;        // SMC，Intel/Apple Silicon 常见键自动探测
gpuTemperatureC?: number;
fanRPM?: number; fanMaxRPM?: number;   // 无风扇机型不出现
powerW?: number;              // SMC PSTR/PDTR
thermalPressure?: 'nominal'|'fair'|'serious'|'critical'|'unknown';
loadAverage1?: number; loadAverage5?: number; loadAverage15?: number;
batteryHealthPercent?: number; batteryCycleCount?: number;
gpuUsagePercent?: number;
available?: string[];   // 本次成功读取的指标名
unavailable?: string[]; // 平台不支持的指标名
```

UI 必须同时处理 `unavailable`：不要显示 “0 °C” 或 “0 rpm” 冒充有效值。

## 本地数据源

```json
{
  "localSources": [
    { "id": "notes", "label": "本地备注", "types": ["text", "json"], "maxBytes": 131072 }
  ],
  "permissions": { "localData": true }
}
```

- `localData` 与 `localSources` 必须同时出现，最多 8 个源；`maxBytes` 范围 1KB–1MB（默认 256KB）。
- 用户在组件配置里逐个选择文件；路径不会进入脚本。
- context：

```ts
context.localData.notes = {
  name: string; bytes: number; modifiedAt: string;
  type: 'json' | 'csv' | 'text';
  json?: any;          // 已解析 JSON
  rows?: string[][];   // 已解析 CSV（含表头行，最多 500 行）
  text?: string;       // 截断到 64KB
  error?: string;      // 未选择、不可读或超限
}
```

- 没有选择文件时是 `{ error: "尚未选择本地文件" }`，必须有空态 UI。
- 本地内容会进入脚本沙箱；不要在 UI 里承诺“数据不出本机”以外的安全属性，也不要把路径写进状态。

## 认证 HTTP

```json
{
  "permissions": {
    "network": ["api.example.com"],
    "http": { "methods": ["GET", "POST"], "secrets": ["API_KEY"] }
  },
  "settings": [
    { "key": "API_KEY", "title": "API 密钥", "type": "secret", "default": "" }
  ],
  "sources": {
    "usage": {
      "url": "https://api.example.com/v1/usage?key={{secret.API_KEY}}",
      "method": "GET",
      "headers": { "Authorization": "Bearer {{secret.API_KEY}}" }
    }
  }
}
```

- `type: "secret"` 的字段值存 Keychain，不写入组件配置或状态；界面上留空表示保留已有密钥。
- 模板变量只有 `{{配置键}}` 和 `{{secret.密钥名}}`；URL 中的值会百分号编码，header/body 不编码。
- `method` 必须在 `http.methods` 中；header 最多 8 个，body 最多 2KB。只允许 HTTPS 443 和已声明的域名。
- 拉取结果进入 `context.data[源名]`；失败进入 `context.errors[源名]`，旧数据保留为缓存。
- 不要在脚本里拼接密钥或把密钥写进 `state`。

## 系统动作与快捷指令

只能在用户显式操作（action 或 event）中返回：

```js
return {
  effects: [
    { type: 'system.volume', value: '35' },      // 0–100
    { type: 'system.mute', value: 'toggle' },    // on/off/toggle
    { type: 'system.darkMode', value: 'toggle' },
    { type: 'system.brightness', value: '80' },  // 内置显示器
    { type: 'system.openApp', value: 'com.apple.finder' },
    { type: 'shortcut.run', value: '开始专注' }
  ]
}
```

- 需要 `permissions.actions` 中对应项，或 `permissions.shortcuts: true`。
- 深色模式首次使用会触发系统自动化授权；亮度仅对支持的内建显示器生效；打开 App 支持 bundle id 或 `/Applications` 下的名称。
- 不能用后台刷新触发这些动作；宿主会拒绝。

## 设计建议

- 温度/风扇/功耗适合“设备健康”卡片：温度做主值，GPU/功耗做副读数，风扇缺失时不要留空占位。
- 进程与网络摘要适合诊断类弹窗，不要放到主卡片挤占核心指标。
- 日历与提醒要先设计未授权空态和“去授权”的说明；不要反复弹系统授权框。
- 本地数据源适合配置驱动的组件（书单、订阅清单、词表）；演示数据不能写死在脚本里。

## 验证清单

1. `node bin/widget.mjs validate DIR` 通过。
2. `dev` 回执 `apiVersion` 为 13。
3. 弹窗里能看到 `available`/`unavailable`、未授权空态、未选择文件空态。
4. 动作只在点击后触发，后台刷新不产生动作。
5. 断开网络时 `context.errors` 有可读信息，旧数据不清空。
