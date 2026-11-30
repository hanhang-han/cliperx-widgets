# API 9 本地照片与自适应分栏

需要实际支持 API 9 的宿主；用 dev 回执确认。App 版本号相同不代表早期开发构建已经具有这些能力。继续复用 SDK 下方工作区或小弹窗，照片功能不引入第三种主窗口。

## 选择、保存与引用

`permissions.imageImport: true` 允许用户点击后通过系统文件选择器导入一张 JPG/PNG。不是读取照片图库或任意文件的权限。使用明确按钮动作返回：

```js
{type:'image.open', value:JSON.stringify({event:'attachPhoto',context:'draft_123'})}
```

context 可选、最多 120 字，可标记发起选择的草稿。用户取消不改变记录。成功后收到 origin 为 file 的事件，value 是 JSON：

```json
{"ref":"media:5A35C83D-4D4B-450D-8412-0D440156628B","name":"旅行.jpg","width":1400,"height":933,"context":"draft_123"}
```

回执只包含当前实例自己的资源 ID、文件名和缩图尺寸；没有源路径或原始数据。脚本在对应草稿中存引用，并在用户保存记录时关联照片。文件事件不能再自动触发外部效果。文件回执在状态提交前进入宿主恢复日志；保存失败可重试，关闭仍由宿主直接执行。

源文件上限 20 MB；宿主在后台解码，处理方向，最长边缩至 1400px，另建最长边 160px 的卡片缩略图。每张压缩后最多 2 MB，每实例照片文件上限 100 MB。原文件不修改，图片元数据不会传入脚本。状态中保存引用，不保存 base64。解码缓存上限 32 项、约 12 MB；缓存不等于整个 App 的内存占用。

数据存于 WidgetWorkshop/images/实例ID/。资源按实例隔离。清理依据最新状态、文件恢复日志和当前输出中的引用，延迟回收不再使用的照片。组件更新应保留引用；删除记录时先提交移除引用，再由宿主清理副本。

## 展示

```js
// 正文
{id:'cover',kind:'image',image:record.photo.ref,imageFit:'cover',height:226,cornerRadius:8,label:'纪念照片'}
// 小卡片：随脚本所选记录变化
{title:record.name,value:'10天后',image:record.photo.ref}
// 无照片时的通用文字封面
{title:record.name,value:'10天后',coverText:{caption:'12月',value:'03'}}
```

imageFit 为 cover（默认）或 contain，分别填满区域、完整显示。卡片缩略图统一填满小封面。正文和卡片也能引用随包资源 `asset:ID`，沿用 assets.json 的 PNG/JPEG 和大小限制；随包资源不需要 imageImport 权限。封面文字 caption/value 各最多 16 字。

不接受 file 路径、http URL、data URL 或跨实例路径。资源缺失显示可读占位，保留记录并提供组件内更换入口。

## 配套布局

- `presentation.workspaceHeight`：app 工作区理想高度 300–600，实际可用尺寸和收起仍由宿主布局引擎控制。
- `kind:'flow'`：恰好两个子节点。宽度达到 collapseWidth（240–1200，默认480）时横向排列，否则纵向排列；不需要因 resize 重跑脚本。width 可作为首栏宽度，省略则两栏平分。
- row/flow 的 `rowAlignment:'top'|'center'|'bottom'` 控制横向排列时的纵轴对齐，默认center。
- list 的 `metaPlacement:'trailing'|'below'` 选择条目附属信息的位置，默认below，保留旧组件行为。
- scroll 声明 grow:true 时让内容至少填满当前内容区，同时允许长内容滚动。完整表单在窄幅要使用它，不截断底部操作。

这些扩展需要 API 9，不给旧 API 静默降级。窗口标题、关闭、收起和动画继续由宿主提供，组件只声明内容。

## API 14：有界图片序列与像素插值

实际支持 API 14 的宿主可为 `image` 节点声明随包 PNG/JPEG 图集的播放顺序；这不是任意场景、音频或游戏引擎。无需逐帧运行脚本，布局与业务仍在包内。

```js
{id:'scene',kind:'image',image:'asset:scene',height:186,pixelated:true,
 imageSequence:{columns:4,rows:14,frames:[0,1,2,3],frameMilliseconds:600,loop:true},
 transitionKey:String(state.interactionSerial),label:'当前场景'}
```

- `columns` / `rows` 各为 1–16，帧编号从左到右、从上到下，从零开始；每次最多 12 帧，编号必须在网格中。
- `frameMilliseconds` 为整数 100–2000，`loop` 默认 true；false 播到末帧停止。减少动态效果时显示首帧；离开视图取消播放。不要每秒修改 `transitionKey`；明确互动时可用它重播有限序列。
- 图集只接受 `asset:`，最长边不超过 1400 像素，宽高应能被网格整除。原有八个资源、512KB/张、1MB 合计及 2MB 包大小限制继续适用。原生后台解码和裁切一次，播放只更新局部图片，不执行业务脚本。
- `pixelated:true` 关闭平滑插值，适用于像素素材；普通照片不机械启用。
- `imageSequence` 或 `pixelated` 都需要声明 API 14。核对目标 App 的真实回执；旧版必须拒绝，不能静默只显示整张图集。静态图片和原有组件继续沿用旧能力。

验证具体序列、有限/循环播放、减少动态效果、关闭与重开；PNG 只证明所捕获的一帧，不证明整段播放或资源消耗。
