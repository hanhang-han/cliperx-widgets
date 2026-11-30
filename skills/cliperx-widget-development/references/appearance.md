# Widget API 6 外观定制

API 6 标准脚本卡片支持作者默认外观，以及使用者在本机保存的实例外观。需要灵剪 4.0.17 / API 6 开发构建；通过 dev 回执的 apiVersion 核对，旧宿主会跳过 API 6 包。现有 API 1–5 包继续使用原有样式，也可在新宿主中设置个人外观。

## 产品需求先问清

外观访谈围绕用户希望看到的效果：是否有自己的图标或照片、主信息应该如何排列、喜欢什么字体风格、是否需要数值变化时的反馈。每轮选择会影响方案的关键问题；圆角和点击区域等基础规范由宿主管理。

默认提供灵剪原生风格。用户明确选择自定义时，将需求映射到下列字段；超出这些能力的布局、动画或字体文件，需要先确认宿主扩展范围。

## 开始一个带样式的组件

```sh
node bin/widget.mjs create ../my-widget --template info --styled --name 我的组件
node bin/widget.mjs asset ../my-widget --file /absolute/logo.png --name logo
```

`--styled` 使用 API 6，生成渐变、圆角字体和标准布局的初始样式，同时将 workshop.json 的最低版本设为 4.0.17。asset 命令将图片嵌入工程的 assets.json，打印 `asset:logo` 引用；源码中不依赖开发机的绝对路径。

修改 manifest.json 的 appearance，例如：

```json
{
  "apiVersion": 6,
  "appearance": {
    "iconImage": "asset:logo",
    "background": "gradient",
    "color": "#263548",
    "secondaryColor": "#7594A4",
    "backgroundOpacity": "0.95",
    "foreground": "automatic",
    "font": "rounded",
    "textSize": "medium",
    "weight": "semibold",
    "layout": "standard",
    "animation": "numeric"
  }
}
```

以上片段合并进完整清单。不要删除 id、name、version、permissions 等必需字段。这里的文字内容仍由 widget.js 的 title、value、subtitle 提供。

## 字段

appearance 是可选的字符串字典；省略字段使用宿主默认值。未知字段会被拒绝。

| 字段 | 可选值或格式 | 用途 |
|---|---|---|
| icon | SF Symbol 名称 | 覆盖卡片图标 |
| iconSource | symbol / image | 显式使用系统图标或图片，便于个人设置覆盖作者图片 |
| iconImage | asset:资源名 | 使用自己的 PNG/JPEG 图标 |
| background | theme / solid / gradient / image | 跟随主题、纯色、渐变或图片 |
| color / secondaryColor | #RRGGBB | 纯色、渐变起点与终点；默认 #34445A / #677D92 |
| backgroundImage | asset:资源名 | 图片背景；background 为 image 时必填 |
| backgroundOpacity | 0 到 1 的十进制字符串 | 背景不透明度，例如 "0.85" |
| foreground | automatic / light / dark | 自动选择、浅色文字或深色文字 |
| font | system / rounded / serif / monospaced | 系统、圆角、衬线、等宽字体 |
| textSize | small / medium / large | 有界的文字大小档位 |
| weight | regular / medium / semibold / bold | 常规、中等、半粗、粗体 |
| layout | standard / centered / value | 图标在左、居中排列、突出主值 |
| animation | none / numeric / pulse | 无动效、数字过渡、主值变化时轻弹 |

图标图片优先于系统图标；iconSource 为 symbol 时使用系统图标。图片背景附带对比遮罩，文字继续使用系统语义色。automatic 会结合背景选择文字模式，也可以显式设置 foreground。背景透明时应核对宿主深浅主题中的可读性。

布局限定在单格或双格内部，保持宿主的尺寸、点击区域与圆角。标题和副标题可按空间收缩，主值优先显示。当前支持这三种布局，不包含任意 HTML/CSS、逐像素自由布局、SVG 或字体文件。

动效在主值变化时触发，不常驻循环；系统“减少动态效果”会关闭这些动画。数字类组件建议 numeric，文字类状态可以使用 pulse 或 none。

## 图片和分发

- 工程可以有一个 assets.json，内容为 `{ "资源名": "data:image/png;base64,..." }`。优先用 asset 命令生成。
- 资源名以字母开头，只含字母、数字和下划线，最多 40 个字符。最多八个资源。
- 仅接受 PNG/JPEG，每张原始资源最多 512 KB，合计最多 1 MB。组件包连同脚本、清单和资源最多 2 MB；脚本上限仍为 128 KB。
- 作者的图片字段使用 asset:ID；pack、check 与宿主会核对引用是否存在。资源进入 .cliperxwidget 的 assets 字段，安装后不需要访问原图路径或网络。
- dev 同步 assets.json，并将其内容加入开发请求校验；图片改动也会触发热更新。暂时无效的更新保留上次有效组件。
- 渲染时生成有界缩略图，避免将原图全尺寸放进小卡片。

```sh
node bin/widget.mjs check ../my-widget
node bin/widget.mjs dev ../my-widget --app /Applications/灵剪.app
node bin/widget.mjs pack ../my-widget --out dist
```

## 使用者自己的外观

点击信息卡打开详情，或右键“详情与配置”，选择“外观…”。工具卡从右键进入。可以实时预览单格和双格，选择自己的图片、字体、布局和动效，然后点击“保存外观”。

个人改动只保存在当前实例，覆盖对应作者字段；没有改动的字段继续跟随作者默认值。更新或热重载组件时保留个人设置；恢复作者默认并保存后重新跟随作者样式。不同实例分别保存。

本机导入支持 PNG/JPEG 原图，最多 20 MB；图标缩至最多 256 像素，背景最多 1024 像素，再检查资源大小。个人图片不自动写入作者工程或分发包。

## 验收

先确认 dev 返回 ready 与 apiVersion 6，再检查实际图标、背景资源、字体、布局、动效和设置保存。图片和字体不能只看 JSON。

至少核对单格/双格、深浅主题、长标题与主值、图片缺失或类型错误，以及保存后重新打开、组件更新后个人样式保留、恢复默认。工具工作区仍需按 visual.md 检查整个工作区；appearance 当前定制的是顶部卡片，工具正文沿用原生任务区。
