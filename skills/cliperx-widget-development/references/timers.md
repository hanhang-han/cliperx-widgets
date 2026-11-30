# API 10：计时、提醒与同实例容器切换

先核对实际宿主回执支持 API 10。计时业务、周期和记录保留在包内；SDK 提供原生读数、一个实例的截止事件、系统提醒及既有两种容器的路由。原有 API 1–9 不获得这些能力。

## 原生读数与截止事件

`surface` 可使用 `{id:"clock",kind:"countdown",countdownTo:ISO时间,fontSize:40}`。宿主原生绘制剩余时间，不每秒运行组件脚本。暂停时由包返回普通 text 与固定读数。

运行时在快照声明 `deadline: {id:"run_1",at:ISO时间,event:"deadline"}`。id 标识本次运行；暂停、取消或结束后移除此字段。宿主按截止时间唤醒，界面关闭和灵动岛收起不取消；停用/卸载实例会取消。重启后重新渲染声明可恢复同一截止事件。失败有有限重试，包仍应按运行 id 幂等结算。

到点事件为 `{id:"deadline",value:"run_1",source:"deadline",origin:"timer"}`。onEvent 核对本次运行 id、状态和时间，再原子更新记录。不能把每次 render 或重复事件当成新一轮，也不能补跑离线期间的后续阶段。

`context.timeZone` 为本机时区标识，用于自然日归属；不要按 UTC 日期直接切分本地每日记录。

## 本地系统提醒

清单声明 `permissions.notifications:true`。`context.notifications.authorization` 返回 notDetermined/authorized/denied。显式用户操作可返回 `{type:"notification.authorize",value:""}`；授权由系统处理，不从 render、输入或截止事件自动请求。

确认截止事件并提交状态后，可返回 `{type:"notification.post",value:JSON.stringify({id:"run_1",title:"计时完成",body:"准备好后手动继续。"})}`。id 必须匹配当前宿主截止事件；普通后台刷新和任意按钮不能伪造该通知。未授权时仍由组件提供可见完成状态；退出 App 后不承诺准时提醒。

## 同一实例组合两种容器

声明 `workspace:"app",popover:true`，卡片默认打开快捷弹窗。`context.surface.container` 为 popover/workspace。按钮可返回 `{type:"surface.open",value:"workspace"}` 或 popover；宿主重新渲染对应内容后走已有路由和动画，状态与草稿继续属于同一实例。不创建第三种窗口，不复制计时实例。

## 有界进度与状态反馈

- `kind:"progress",progress:0.75,segments:4`：0–1 进度，1–12 个分段。用于真实进度或轮次，按实际尺寸给 height。
- 节点可设置 `transitionKey` 表示一次有意义的结果变更；宿主提供有限反馈，减少动态效果及离开界面时清理。不要每秒更换该值或将它当作常驻动画。
- list 的 item 可带 `image:"asset:fruit"`；原生列表绘制有界小图，素材与包一起交付。media 引用仍需 imageImport 权限。

检查截止去重、取消、重启后过期、时区、数据保存失败和未授权场景。CLI、原生运行器与真实宿主分别提供各自证据；参考 focus 组件的独立业务实现。

需要在刘海展示计时时，再使用 [API 11 活动投影](island-activities.md)，复用当前 deadline；不要另建一份计时或逐秒执行脚本。业务 runId 在暂停／继续间保持稳定，与可更新的截止声明 ID 区分。关闭、收起或隐藏展示不移除仍有效的截止任务；仅因业务暂停／结束或实例停用／卸载才取消。
