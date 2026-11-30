# API18 通用小应用

API18 让包同时交付入口卡片与完整小应用。native 使用既有 Surface；web 使用随包 HTML/JS/CSS/SVG/JSON。两者调用同一组宿主 state、records、attachments、network、timers、events、navigation、resources 服务。安装者必须额外启用当前实例的应用能力；声明、目录支持与已授权/动态可用不能互相替代。

本轮只执行编译、契约与离线打包检查。没有启动 App/helper、实例化 WebView、安装组件、真实请求网络/模型/程序或进行原生体验验收。手测清单在本文末尾，交给安装者在主负责人准备的测试构建中执行。

## 包格式与开发目录

```json
{
  "apiVersion": 18,
  "presentation": { "card": "standard", "workspace": "app" },
  "permissions": { "network": ["example.com"] },
  "application": {
    "runtime": "web",
    "entry": "index.html",
    "capabilities": ["state", "records", "attachments", "network", "timers", "events", "navigation", "resources"]
  }
}
```

以上是 manifest 的新增部分。application 只允许 API18 标准 app 工作区。native 不需要 entry，仍由 widget.js 返回 Surface；web 必须指定一个随包 HTML 入口。capabilities 是上述能力加可选 location、background、notifications 的闭集、不得重复，不包含 shell 或 model。API1–17 不写新字段，保持原有格式与行为；旧 API 写入 application/webFiles（包括 null）会被拒绝。

组件包仍为 formatVersion:1，保留非空 widget.js/script 来渲染卡片，新增可选 `webFiles: Record<relativePath, UTF8Text>`。Web 文件最多 64 个、每个 512 KiB、文本合计 2 MiB；仅允许 html/js/css/svg/json。路径相对、最多 240 UTF-8 字节，拒绝绝对路径、空段、点段、.. 段、反斜线、百分号、冒号、query/fragment/control 字符。entry 必须存在。源码拒绝无效 UTF-8 和 NUL；不通过 webFiles 夹带二进制文件。

只有 API18 包的总编码限额提高到 6 MiB；API1–17 仍为 2 MiB。卡片脚本仍限 128 KiB，已有 assets 配额不变。大文件附件走实例附件服务，不进入 webFiles。

```text
my-app/
  manifest.json
  widget.js             # 卡片；native 时也可返回 Surface
  web/
    index.html
    app.js
    styles.css
    icon.svg
```

SDK 将 web/ 的相对路径去掉此前缀后写入包。如果没有 web/，可提供等价 webFiles.json；web/ 存在时优先，便于直接在 Development 下开发而不误读上一次生成的 JSON 快照。符号链接不作为 Web 源文件读取。dev 将文本映射写成 webFiles.json，源码 request hash 顺序为 manifest、NUL、script、可选 NUL+assets 原始字节、可选 NUL+webFiles 原始字节。没有 Web 文件时旧 hash 流程不变。主项目 Development watcher 也优先读取 web/，直接编辑其中 HTML/JS 会自动刷新；获取新的可核对 dev 回执时仍运行 dev 生成当前 snapshot，宿主会拒绝 snapshot 与当前文本树不一致的请求。

```bash
node bin/widget.mjs create ../native-demo --template native-app
node bin/widget.mjs create ../web-demo --template web-app
node bin/widget.mjs check ../web-demo --app /绝对路径/CliperX.app
node bin/widget.mjs pack ../web-demo --out /tmp/application-packages
```

check/pack 校验卡片、声明、资源和包额度，不运行浏览器代码、不验证画面。Web 示例的 app.js 只做语法解析检查。API18 不用猜测的 minAppVersion；目标支持以目录和真实构建为准。

## 桥与隔离

WebView 在主 frame 的 documentStart 先注入只读 `window.__cliperxHost={sessionID,epoch}`，再注入 SDK 的 `lib/application.js`。主项目资源 WorkshopApplicationClient.js 与该文件逐字节一致。作者代码直接使用 `window.cliperx`，无需自建 WK bootstrap。

```js
const app = window.cliperx;
await app.state.set({ draft: '保存的草稿' });
const record = await app.records.create({ collection: 'notes', value: { title: '第一条', done: false } });
await app.navigation.push('/notes');
const off = app.on('navigation', data => console.log(data.path, data.depth));
off();
```

底层 `invoke(method,params={})` 发送 `{id,method,params,sessionID?,epoch?}` 到 `window.webkit.messageHandlers.cliperx.postMessage`。id 必须字母开头、最多 120 个 ASCII 字母/数字/下划线/点/横线；SDK 自动生成。sessionID、epoch 都是宿主提供的字符串，不是权限凭据。Web 宿主另验主 frame、origin、当前文档、session/epoch 和实际实例摘要；不信任作者传入的身份。

宿主调用 `__cliperxReceive({id,result})` 或 `{id,error:{code,message}}`，二者必须有且只有一个；事件为 `__cliperxEvent({type,data})`。请求/响应各最多 1 MiB，客户端最多 64 个 pending，服务还可能有更低并发额度；读 resources.usage 获取实际计数。客户端页面关闭时拒绝 pending，忽略已失效请求的晚到回执。on 仅管理本地 listeners，不隐式申请订阅。

原生模式通过用户操作返回 `{type:'application.request',value:JSON.stringify({id,method,params})}`。宿主回投 `origin:'application'`、id 为 applicationResult 或 applicationEvent、value 为相应 JSON。原生回调可以继续产生 **application.request** 来完成 CRUD 后刷新等流程；不得产生 model、exec 或其他 effects，也不伪造 userAction。每次继续调用仍由宿主重验启用、摘要、可见/暂停状态和速率。Web 不返回原生 effects。model/job/ingress 回调的旧限制保持不变。

宿主强制 CSP 和隐私 guard：允许随包/内联作者代码，所有直连网络默认禁止。动态请求只走桥，不能用页面 fetch/WebSocket/EventSource、资源 URL 或跳转绕过域名边界。Web 文件不获得任意文件、系统剪贴板、Shell、进程或直接模型权限；用户选入文件成为当前实例附件，外部输入不直接写 widget state。

## 方法与数据

所有 params 都是 JSON object。窗口全局的高级接口与底层字段对应如下；完整类型见 lib/sdk.d.ts。

| 接口 | 输入与结果 |
| --- | --- |
| state.get() / state.set(value) | 读/替换实例应用 state object。与 widget.js 的 context.state 分开；上限 1044480 编码字节，为回执留余量。 |
| records.create({collection,id?,value}) | 创建 object 记录，返回 {id,value,createdAt,updatedAt}；id 不给时宿主生成。 |
| records.get({collection,id}) | 返回记录或 null。 |
| records.update({collection,id,value}) / {patch} | 完整替换或顶层浅合并，value/patch 二选一。 |
| records.remove({collection,id}) | 返回 {removed}；不存在时 false。 |
| records.list({collection,offset?,limit?,where?,sort?}) | where 为最多 16 个 primitive 等值条件；sort 为 {field,direction:'asc'/'desc'}，field 为字面顶层字段或 id/createdAt/updatedAt。返回 {items,total,offset,limit,nextOffset,hasMore}。 |
| attachments.list({offset?,limit?}) | 当前实例 metadata 分页，返回相同页信息；items 为 {ref,name,mimeType,size}。 |
| attachments.choose() / attachments.export({ref}) | 显式系统选择/导出对话框；取消按失败回执处理，不创建假成功。 |
| attachments.write({name?,mimeType?,base64,ref?}) | 写入/覆盖本实例附件；覆盖引用必须已属于此实例。返回 metadata。 |
| attachments.read({ref,offset?,length?}) | 分段返回 metadata+base64/offset/total/hasMore；size/total 为总 bytes，base64 仅本段。offset==total 返回空段。 |
| attachments.remove({ref}) | 返回 {removed}。ref 是 opaque attachment:UUID，不是任意路径。 |
| network.fetch(params) | 返回 {requestID,status,headers,body:string}，不自动 JSON decode；HTTP 非 2xx 仍显示实际 status。 |
| network.openStream(params) | SSE/NDJSON/WebSocket，返回 {id,state:'connecting'}；真实打开/数据/关闭/错误通过 network.* 事件。 |
| network.closeStream({id}) / network.cancel({id}) | 关闭连接或取消对应 fetch；sendStream({id,data}) 仅发 WebSocket text。 |
| timers.set({id,milliseconds,repeats?}) / clear({id}) | 100ms–24h，重复至少 1000ms，最多 16 个；事件 type timer，data {id,now}。 |
| events.subscribe(name) / unsubscribe(name) / emit(name,data) | 作者自定义事件必须 app. 前缀；订阅最多 32，type 是事件名；on 接收。 |
| navigation.push(path) / replace(path) / back() / get() | 返回 {path,depth}，改变时推 navigation 事件。只维护实例 route stack，页面展示由作者实现；无 state 参数。 |
| resources.usage() / suspend() | 返回实际存储/网络/请求/定时等计数；suspend 返回 {suspended:true}，只由宿主按钮恢复，页面不能自恢复。 |

records/attachments 分页默认 50、limit 最大 100。记录页也受字节额度限制，因此下一页必须使用 nextOffset 或实际 items.length，不能机械 offset+limit。单记录 object 64 KiB、集合/记录总额由实际 usage.limits 给出。标识允许 1–120 个 ASCII 字母/数字/点/下划线/横线，集合/记录可数字开头。

附件单份原始 bytes、choose/write/读段最多 512 KiB。read 默认 offset0、length512KiB。附件总额/数量和 I/O 速率由宿主管理。base64 只是传输编码，不是加密。写入失败保留旧值；已提交写入后若刷新失败，应说明写入已完成，不能错误地让用户重复提交。

卡片的 `widget.js` 可选读取 `context.application.state`：它是同实例已持久化的应用 state 快照，与 `context.state` 分开。只有清单声明 `application.capabilities: ['state', ...]`、当前包摘要对应实例仍获授权且未禁用时提供；Web 页面关闭或应用暂停不阻止卡片读取。旧 API18 宿主、未声明或未授权时字段缺省，作者应显示设置/启用提示，不能假定存在。`state.set` 成功后宿主按实例合并排队一次只更新卡片的 render，不请求 HTTP、读取私人能力、调用模型/程序、发送 applicationEvent 或打开界面；刷新不重写 `context.state`。回执仅表示 state 已保存，卡片更新最终一致；读取/大小/渲染失败保留已有卡片，不把成功写入变成可重试失败。快照仍受 state 1044480 编码字节和 helper 总输入 6 MiB 限制。

动态网络 fetch params 为 `{url,method?,headers?,body?,timeoutSeconds?,requestID?}`，method 允许 GET/POST/PUT/PATCH/DELETE；stream 为 `{id,url,format:'sse'|'ndjson'|'websocket',method?:'GET'|'POST',headers?,body?,timeoutSeconds?}`。HTTPS/WSS 必须精确匹配清单和安装者授权域。body/fetch 正文最多 512 KiB；最终 JSON 回执超过 1 MiB 时明确失败，大结果使用 stream。单消息/连接/会话、超时和并发配额由实际 usage 给出，连接隐藏、暂停或关闭时取消，不自动重连。

显式 Authorization / X-API-Key 可以由应用提供；宿主只对 headers 展开清单 http.secrets 已声明的 `{{secret.KEY}}`，不在 URL/body 展开、不继承系统 cookie/credential。params 不能额外夹带 secret/keychain 等接口字段；Cookie/Host/Origin/Referer/代理和协议控制 headers 被拒，重定向不跟随。没有读出宿主密钥的桥方法。

导航 path 以 / 开头、不 //，最多 512 UTF-8 bytes，禁 URL scheme、反斜线、control 与 .. 段。内建 navigation/timer/lifecycle/network.* 事件不需要 events.subscribe；自定义 app.* 需要显式订阅。lifecycle 包括 shown/hidden/reload/disposed 等，作者应停止无用重绘；宿主同时停止后台连接/定时任务并限制事件速率。资源额度是当前实例计数，不能当作整机 CPU/内存监控。

## 成对示例与手动验收

[native-app](../examples/native-app/) 只声明 state/records/navigation，通过 widget.js 调用桥、回调后一次刷新，不使用 Web 全局。 [web-app](../examples/web-app/) 声明基础八项，页面含导航、CRUD、附件分页/分段、动态请求/三种流、定时事件、画布与手势及资源状态。网络地址全部为空，必须用户输入；默认只声明 example.com，真实服务需要修改清单域、重新打包并授权，不内置假成功。

以下项目 **待用户手测**，不能由离线 valid/check/pack 代替：

| 范围 | 操作与预期 |
| --- | --- |
| 安装/授权 | 在测试构建加载两个包；未启用能力时显示真实错误。分别启用后正常使用，修改摘要/撤销后旧会话不能继续。 |
| 双容器 | 两例分别在工作区、小弹窗打开/关闭/再打开；只有既有容器，焦点与布局可用，没有额外窗口。 |
| Native state | 输入草稿，保存/读取；输入动作本身不发 RPC。失败保留草稿。 |
| Native CRUD/续调 | 创建后成功回执再列出；读取、修改、删除后刷新。错误回执不自循环；回调不能触发模型/程序。 |
| Native navigation | push/replace/back/get，applicationEvent 更新当前 path；同实例状态可见。 |
| Web state/隔离 | 保存草稿、关闭/重开读取；第二个实例不读取第一实例 state。 |
| Web records | 创建/读取/patch/删除，where/sort、上下页。大页使用 nextOffset，不漏记录；额度失败不覆盖旧数据。 |
| Web attachments | 选择小文件、创建文字、列表分页、分段读取、导出、删除；取消无假成功，超 512KiB/越实例 ref 被拒，旧附件保留。 |
| Web fetch | 手填已声明 HTTPS 地址，查看实际 status/body；非法域、控制头、错误地址、取消、重定向、大响应均如实显示；没有自动请求。 |
| Web stream | 在声明域服务分别测 SSE/NDJSON/WSS，观察 network.open/message/close/error；WS text send、主动关闭和取消；隐藏后停止，不自动重连。 |
| Web timers/events | 启动/停止 1 秒定时；订阅/发出/取消 app.demo；看实际计数，非法名称/重复过快有边界。 |
| Web canvas/gesture | 拖动画笔、Shift 平移、Ctrl+滚轮缩放、清空/重置；无输入时不持续重绘，隐藏后停止调度。 |
| Web resources | 刷新真实 usage，暂停后通过宿主恢复；暂停/隐藏/重载清理连接、pending 与事件，不把页面视为已授权续命。 |
| 安全/错误 | 直连网络、外部跳转、路径逃逸、iframe 非主 frame、旧 epoch、跨实例数据/附件、未知方法与超额 payload 都被拒；用户输入/网络内容按文本显示。 |

编译/纯逻辑证据由对应主项目报告记录；本页不宣布以上手测已经通过。

## 可选单次近似定位

新增 `application.capabilities: ["location"]` 与 `cliperx.location.current()`（无参数）。它需要实际宿主目录列出application.location、实例应用授权以及macOS定位许可；浏览器navigator.geolocation仍禁止。应提供明确“使用当前位置”按钮与拒绝/超时后的搜索或输入回退，不在首次渲染或初始化时自动请求位置。

宿主仅在调用时创建Core Location，使用一次性requestLocation，结束/超时/隐藏时停止。返回latitude/longitude（两位小数）、accuracyMeters（至少1000）、timestamp（epoch毫秒）、coarse:true；city/region/country/countryCode/timezone可为null，不返回详细地址，也不把系统时区当作定位结果。当前未反查城市名，可用“当前位置”及坐标查询天气。30秒内可复用该实例的短期结果，不是持续追踪。

未授权不会因能力查询或卡片渲染触发OS许可弹窗。原生构建需在顶层Info.plist提供NSLocationUsageDescription；本轮实现只做fake-provider与编译检查，真实定位授权及设备可用性由用户手测。

## 嵌入内容与宿主控制边界

新宿主的 Web 弹窗不再常驻应用标题、路径、暂停或诊断栏，页面直接延伸到容器边缘，由宿主统一裁切外层圆角。右上角由宿主提供关闭及运行工具菜单，暂停后提供直接恢复入口；返回仅在存在上一页时显示。网络隔离、授权、取消与生命周期不随工具栏隐藏而改变。工作区继续保留宿主工作区标题、收起和关闭，不另加第二条运行工具栏。旧宿主仍可能显示旧外壳，交付时核对实际构建。

组件不再造一层窗口、应用标题栏、重复关闭按钮或纯包裹用的圆角卡片。业务分组卡片及有真实页面层级的导航可以保留。为右上浮动控制预留安全区域：通常100×44pt；返回/暂停恢复同时出现时需更宽，勿在此叠加业务操作。背景可以铺满，只有交互与重要文字需要避让。不要监听并吞掉宿主 Escape 关闭。

`create --template web-app` 默认生成 `examples/web-starter` 的精简嵌入式内容，仅声明状态能力；完整 CRUD、文件、网络、流、Canvas 等请按需参考 `examples/web-app` 能力实验室，不复制整个实验室外壳作为产品。

设计须展示带宿主的真实尺寸效果并经用户确认。用户手动测试不等于同意未展示的设计；其他任务的连续开发授权不适用于新组件视觉方案。

## API18 后台观察、通知与只读摘要

新能力需按目标App实际目录核对，并重新启用绑定当前代码摘要的实例授权。`background`、`notifications`均为可选应用能力；后台观察还要求`network`，域名只来自manifest.permissions.network。

```js
await cliperx.background.configure({
  id: 'observer', key: 'selection-version', intervalSeconds: 1800,
  request: { url: 'https://example.com/data.json', method: 'GET' }
});
const job = await cliperx.background.status({ id: 'observer' });
await cliperx.background.remove({ id: 'observer' });
const permission = await cliperx.notifications.authorize(); // foreground only
```

每实例最多一个观察任务，宿主最多32个；间隔900–86400秒，只允许无自定义header/body/密钥的GET JSON。配置和结果独立持久化，`status()`返回`{jobs}`、`status({id})`返回job或null，job含id/key/intervalSeconds/response/fetchedAt/nextRunAt/lastError；response沿network.fetch的status/headers/body结构，时间为epoch毫秒。观察只在App运行时执行，隐藏或关闭Web不停止已开启任务；停用、卸载、撤销授权或代码变化取消。不要用Web计时器冒充关闭后仍运行的检查。暂停整个应用与仅隐藏页面分开处理。

后台响应由宿主触发`onEvent({id:'background.updated',origin:'applicationBackground',source:jobID,value:JSON.stringify({id,key})},context)`。包从`context.application.state`读当前实例业务配置，从`context.application.background.jobs`读取独立结果并校验key/城市身份及数据时间。Web前台可用status读取同一结果。这个可信来源仅可返回已声明的notification.post效果，不允许命令、模型、授权弹窗、开页面或其他系统动作；事件字符串本身不是授权，宿主核验当前实例/摘要/任务。后台结果不盲写用户state。

通知状态用`notifications.status()`读取，仅`authorize()`可由前台明确操作请求系统授权。post仍用widget.js返回的`{type:'notification.post',value:JSON.stringify({id,title,body})}`，需manifest.notifications、应用notifications能力和OS允许，绑定当前实例与包摘要。通知点击只回当前实例页面，不根据旧payload覆盖后来选择；卸载、撤权、包更新等失效通知不恢复旧实例。普通后台刷新不获得任意通知权限。

只读活动使用`template:'summary',state:'active'`，仅API18；不能有clock/deadline/progress/actions。`validUntil`为可选UTC ISO到期时间，仅summary；宿主用单次到期唤醒撤下已过期摘要，不依赖Web前台刷新。`title/value/icon`为简短摘要，`summaryVisible:false`允许只显示有限信息提醒、不自动长期占岛。`attention:{key,reason:'information',title?,value?,icon?}`可在宿主6秒提示期间覆盖摘要内容；title20字、value40字，优先级/时长由宿主决定。信息提醒与真实运行/待授权活动共存时让位，隐藏或mute不补播旧提醒，key应按真实业务事件稳定。系统通知与岛内提醒的渠道、静默与去重由业务选择并持久化，不能靠刷新换key重复提醒。

以上为本地实现接口，目录支持、实例授权、系统可用与真实运行验收分别判断。

来源等外部HTTPS链接通过 `cliperx.navigation.openExternal({url})`，要求可选navigation能力、manifest.permissions.openURL以及前台实例授权；只允许无credentials的合法HTTPS地址。它由宿主打开系统浏览器，不放宽Web内容导航、window.open或直接网络访问。先查询目标目录的application.externalNavigation；仅旧navigation能力存在不证明支持此新增方法。
