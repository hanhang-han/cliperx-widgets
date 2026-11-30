# API18 双运行方式与应用桥

用于选择应用运行方式，以及实现多页面、CRUD、附件、动态请求、流、计时、事件和自由绘制。先定位本次使用的 SDK（当前克隆或 CLIPERX_WIDGETS_HOME），读取其 `docs/api18-applications.md`、`lib/sdk.d.ts` 和对应示例，参数与额度以当前实际服务为准。本参考保留开发决策与易混边界，不把本地实现范围当作线上发布状态。

## 选择运行方式

| 需求 | 选择 |
| --- | --- |
| 原生信息卡、标准表单/列表、简单交互 | 沿用适用的低版本模板或 `app`，不为采用新 API 增加无关声明 |
| 原生界面需要通用应用数据和服务 | API18 `native-app`，`application.runtime: native`，仍由 widget.js 返回 Surface |
| DOM/CSS、多页面、自定义绘制、Pointer Events、复杂交互 | API18 `web-app`，`application.runtime: web`，宿主在已有弹层/工作区嵌入 Web 文档 |

两种 API18 模式共用新增应用桥。原生卡片始终由 widget.js 提供；`native-app` 不是省略脚本的 `native-music` 等原生声明包。不要把 Web 小应用降级为静态 HTML 展示，也不要用作者业务专属的宿主分支代替随包交付。

只有确认目标支持 API18 才使用此声明。不凭 App 显示版本号或 SDK 类型断定已安装客户端可用；目录支持、实例授权和实际可用分别判断。未知范围明确报告，不自动修改用户的目标构建。

## 工程与包

```text
my-app/
  manifest.json
  widget.js
  web/                 # web 模式的文本资源
    index.html
    app.js
    styles.css
```

manifest 新增部分：

```json
{
  "apiVersion": 18,
  "presentation": { "card": "standard", "workspace": "app" },
  "permissions": { "network": ["example.com"] },
  "application": {
    "runtime": "web",
    "entry": "index.html",
    "capabilities": ["state", "records", "attachments", "network", "navigation", "timers", "events", "resources"]
  }
}
```

只声明用到的能力；上述能力之外，新宿主还可声明可选`location`、`background`、`notifications`，必须查询真实目录。native 无需 entry。SDK 将 web/ 打包成 `package.webFiles`，没有 web/ 时可使用等价 webFiles.json。允许 HTML/JS/CSS/SVG/JSON，最多64文件、单512KiB、文本总2MiB；路径必须相对，不能有点段、百分号、反斜线、URL或符号链接。API18包编码最多6MiB，旧API仍2MiB，卡片脚本仍128KiB。框架依赖在开发期编译进包内文件，不依赖CDN或远程脚本；二进制附件不放进webFiles。

## 同一组服务，两种调用方式

Web 使用宿主注入的 `window.cliperx`，无需手动安装另一套桥或复制注入脚本：

```javascript
const created = await cliperx.records.create({
  collection: 'notes', value: { title: '第一条', done: false }
});
const page = await cliperx.records.list({ collection: 'notes', limit: 20 });
cliperx.on('navigation', ({ path }) => renderPage(path));
```

原生模式的按钮返回 effect：

```javascript
return { effects: [{
  type: 'application.request',
  value: JSON.stringify({ id: 'load_notes', method: 'records.list', params: { collection: 'notes', limit: 20 } })
}] };
```

原生通过 `onEvent` 接收 `origin: application`，id 为 applicationResult（value 中有请求id、result或error）或 applicationEvent（type/data）。不要把它们当作真实用户点击。成功回执可继续 **application.request** 完成“写入后刷新”，但每次仍由宿主验证授权、摘要、可见性及频率，不能继续 model/exec/其他effects；失败要停止错误自循环。model/job/ingress 的旧回调限制不变。参照 SDK examples/native-app 的完整相关ID管理，不用按钮先行显示假成功。

| 能力 | 真实服务与开发要点 |
| --- | --- |
| state | get/set；应用私有state与`context.state`卡片状态分开。新宿主可向已授权的原生render提供只读`context.application.state`，set后异步刷新卡片，旧宿主可能缺省该字段 |
| records | create/get/update/remove/list；value替换或patch顶层合并；where primitive等值、sort、分页，下一页用nextOffset，不能机械offset+limit |
| attachments | choose/write/list/read/remove/export；ref是本实例opaque引用，不是磁盘路径；读取分段、枚举只返回metadata |
| network | fetch、openStream/closeStream/sendStream/cancel；HTTPS/WSS精确域，GET/POST/PUT/PATCH/DELETE，SSE/NDJSON/WebSocket |
| navigation | push/replace/back/get；应用内部路径栈，不是打开外部网页；host返回按钮与页面事件应一致 |
| timers | set/clear；一次最少100ms、重复最少1秒，最多16个；不是退出后常驻调度 |
| events | on监听宿主事件；subscribe/unsubscribe/emit管理本实例app.*自定义事件；内建timer/navigation/lifecycle/network.*无需订阅 |
| location | 可选current()；macOS授权后单次近似位置，显式按钮触发、拒绝/超时回退搜索；不调用浏览器geolocation |
| resources | usage/suspend；数据为宿主桥/存储/IO/连接计数，恢复由用户在宿主操作 |

应用能力需要安装者按实例额外启用，授权绑定完整代码摘要。安装不等于授权；更新资源、能力或代码后需要重评。新桥不直接提供宿主模型、Shell、私人记忆或所有旧effects；确需相关功能时另查已有API15/17入口，不虚构Web方法。

## 网络、凭据与文件

- 浏览器直连fetch/WebSocket、远程导航/iframe/新窗口等受宿主阻断，网络走cliperx桥。作者不能改变CSP来扩大权限。
- 只有声明的HTTPS/WSS域名可用，不继承系统Cookie或账户。显式Authorization/X-API-Key可提供；优先用清单http.secrets中声明的`{{secret.KEY}}`，宿主只向核对后的目标header展开，不在URL/body展开，也不把密钥交给脚本读取。
- fetch请求/响应正文各最多512KiB、流消息64KiB；桥请求/响应各1MiB。大结果用有界流或分页，不能通过客户端切片掩盖宿主超限错误。连接数、流量、超时以usage和实际错误为准，不假设无限连接或自动重连。
- 单附件及读段最多512KiB；choose/export需要用户确认原生对话框。取消不等于成功；后台不新开文件面板。引用跨实例不可复用，不索取绝对路径作为持久引用。

## 生命周期与资源

应用导航不需要重建整个宿主。切弹层/工作区复用同一实例数据与路由；容器、焦点和关闭由宿主管理。

当前为 **前台活动应用**：隐藏、最小化、暂停、关闭或代码失效会取消临时请求/计时/连接，并销毁Web文档。恢复创建新document，作者从已保存state/records恢复，并按需重新建立监听、计时器和连接。及时保存编辑，不依赖关闭时JS最后执行一次；已完成的原子提交不会因为关闭而回滚。区分API10截止计时、API17每日任务与API18前台计时器，不互相套用后台保证。

Canvas/Pointer Events/DOM由Web内容实现，动画遵守减少动态效果与可见性。资源限制涵盖存储/IO/请求/事件/流量/并发，以及宿主暂停和无响应恢复；没有硬CPU/RSS配额，也不统计浏览器里所有原生JS定时器。应用不具备云同步、OAuth、音视频设备或退出后常驻能力，除非后续真实宿主另行提供。

## 开发与交付

在SDK目录中按需求创建：

```bash
node bin/widget.mjs create ../my-web --id com.author.my-web --name 我的应用 --author 作者名 --template web-app
node bin/widget.mjs create ../my-native --id com.author.my-native --name 原生应用 --author 作者名 --template native-app
node bin/widget.mjs check ../my-web --app /绝对路径/ClipNote.app
node bin/widget.mjs pack ../my-web --out ../dist
```

check/pack验证声明、卡片脚本和离线资源，不运行浏览器或证明实际交互。用户自行测试时交付包、SHA256、精确目标与手测清单；不自动执行dev/install或启动App/helper/WK，已有明确授权另行遵循。获准dev时，外部源码修改后重新dev同步；直接在Development/web编辑可热加载。dev源码hash包括webFiles.json原始快照字节，旧回执不能证明变化后的Web源码。

手测覆盖双容器切换、CRUD/附件与实例隔离、请求/三类流、计时/事件、Canvas/手势、隐藏恢复、授权变化、失败提示及数据保存。真实TLS/流/WebSocket和WebKit拦截结果必须区分于mock/编译检查；没有实际测过就保留待验。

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
