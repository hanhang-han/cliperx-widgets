# API 8：按键用量与包内弹窗

需要先核对实际宿主回执支持 API 8。显示版本号 4.0.17 不能代表已有这些能力；旧构建会拒绝 API 8 包。

## 按键汇总

清单声明 `permissions.keyboardUsage: true`；`subscriptions: ["keyboard"]` 接收节流后的汇总更新。宿主统一维护一个按键计数服务，内置和外接键盘合并，不为每个组件另起监听。

`context.keyboard` 包括 `status`、`today`（本机日期 YYYY-MM-DD）、`startedAt`、`days`、`enabled`、`paused` 和 `error`。`days` 是日期到 macOS 虚拟键码及其次数的字典，例如 `{ "2026-11-23": { "0": 3, "49": 10 } }`。键码映射、查看周期、排序、选择和界面状态由包实现；不要假定键码等于字符或浏览器 KeyboardEvent.code。

状态为 `permission`、`off`、`running`、`paused`、`limited`、`unavailable`、`error`。无授权与真实零记录要区分。只提供汇总，不提供文字、按键先后顺序、应用名称或设备名称。启用后统计，无法补算过去。长按自动重复不累计；系统安全输入、Fn、Touch ID、电源键与媒体模式有支持边界，不能把不可读取伪装成零次。

用户显式操作可返回以下效果：

- `{type:"keyboard.authorize",value:""}`：请求输入监控并打开对应系统设置，由用户开启权限。
- `{type:"keyboard.setPaused",value:"true"}` 或 `"false"`：暂停或开启/恢复，不清空历史。
- `{type:"keyboard.retry",value:""}`：重试持久化或重新建立监听。

后台 render、输入事件和文件回调不能触发这些效果。组件移除、停用或没有使用者时停止监听；灵动岛收起时仍可累计，但不刷新隐藏的展示界面。普通退出刷新到磁盘；意外退出时最近约五秒增量可能尚未保存。损坏的历史文件保持原样并报告错误。

## 完整统计使用工作区

完整键盘热力图、按键排行、历史周期和搜索属于较大统计页面，使用下方工作区：`presentation: {card:"standard",workspace:"app"}`，不启用 `popover`。由 SDK 的 `IslandTaskSurface` 提供标题、收起/展开、关闭和工作区生命周期，surface 只声明统计内容和业务操作。

## 快捷操作使用小弹窗

只有少量信息、暂停/恢复或少量设置等快捷操作使用小弹窗。例如 `presentation: {card:"standard",workspace:"app",popover:true,popoverWidth:432,popoverHeight:280}`，尺寸仍须结合实际内容和 SDK 标题栏检查。不要用 1120×665 一类的大弹窗承载上述完整统计页。

SDK 当前的弹窗宽度校验范围为 380–1200、高度为 240–800，宿主还会按屏幕可用区域限制实际尺寸；这些是技术兼容范围，不是设计推荐。弹窗的 `context.viewport` 提供对应尺寸，包据此安排快捷内容。

声明弹窗只选择 SDK 容器，不授予自行创建窗口的能力。宿主使用共用 `islandPopover` / `islandPopoverSurface`，提供标题、关闭按钮和完整弹出/收起动画；surface 不再绘制窗口标题栏或关闭按钮。尺寸为弹窗外部尺寸，内容还须容纳宿主内边距和标题栏。

`{type:"surface.close",value:""}` 仍可由明确用户动作请求关闭弹窗，但不能作为唯一关闭入口，也不修改当前主工作区。关闭必须在脚本失败或保存队列阻塞时仍可由宿主直接完成。完整约束与验收见 [窗口容器与关闭](window-containers.md)。无需新增组件 ID 专属原生渲染器。

## 原生展示节点

在原有 surface 结构中增加：

- `segmented`：`items:[{id,title}]`、`value`、`label`、`event`，最多 12 项。
- `toggle`：`value` 为 `"true"` / `"false"`，具有 `label`、`event`。
- `ranking`：使用原有 `items`；`meta` 在右侧显示，`progress` 是 0–1 的相对条形长度。
- `scroll`：只有一个子节点的滚动容器。
- `heatmap`：通用矩形数据图，不限定键盘。`canvasWidth` / `canvasHeight` 定义坐标范围，`cells` 最多 256 个，内容为 `{id,label,detail?,x,y,width,height,value?,selected?}`，`showValues` 决定是否显示数值。点击返回单元格 ID。所有坐标必须有限、非负且在画布内；未知 value 使用 null。

这些节点仍计入 80 节点上限，每个矩形属于一个数据图中的数据项。原生绘制与辅助功能由宿主负责，布局和业务来自包。增加 `tint`（green/blue/orange）、`foreground`（primary/secondary/accent/warning/error）、`cornerRadius`（0–24），以及 chrome/field/warning/error/keycap 表面样式。正常文字继续使用系统语义色。

发布前按协议验证数据边界、权限和用户动作限制，在固定兼容宿主核对实际界面、更新保留历史及相对基础宿主的资源增量。HTML 和 CLI 的通过不能证明实际按键监听已获授权。
