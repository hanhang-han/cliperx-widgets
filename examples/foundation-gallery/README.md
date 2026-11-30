# 图文与外观技术样例

用于 G1A 基础引擎验收，不是已发布的市场产品或用户已确认的视觉设计。

- API 16；没有网络、个人资料或外部副作用。
- 包内渐变、随包原创图片背景、字体设计与分段选择。
- 顶部卡片有作者默认 appearance；个人外观由宿主独立保存，不隐式改变工作区。
- `state.schemaVersion = 1`，首次操作后保存。旧 `theme: "forest"` 状态按相同配色读取；来访次数只在显式点击后增加。
- 图片由相邻 foundation-pet/generate-reference-assets.py 生成，属于 MIT 技术样例资源。

在 SDK 根目录运行：

```sh
node bin/widget.mjs check examples/foundation-gallery
node bin/widget.mjs dev examples/foundation-gallery --app /绝对路径/目标宿主.app
node bin/widget.mjs pack examples/foundation-gallery --out /任务产物目录
```

必须核对实际回执 API 16。check/pack 只验证协议与脚本；原生背景、字体、顶部卡片覆盖、保存重开及更新仍需实际宿主验收。支持 SDK 弹窗和灵动岛工作区，不创建独立窗口。
