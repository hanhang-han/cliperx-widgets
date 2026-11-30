# 互动小猫咪技术样例

用于 G1A 验证原生图集、像素插值、点击和状态恢复，不是已发布市场产品或用户已确认的宠物设计。

- API 16；使用既有 API 14 imageSequence。没有网络、AI、文件或全局输入权限。
- 四帧原创像素小猫随包交付，原生播放器负责播放；脚本只在业务事件发生时运行。
- 点小猫增加互动次数并唤醒；睡眠使用单帧非循环序列。
- `state.schemaVersion = 1`，首次操作后保存；兼容旧 `petCount` 计数。组件配置中的名字与实例状态相互独立。
- 减少动态效果和不可见停止纯视觉播放由宿主处理，必须在真实构建验证。

资源通过本目录 generate-reference-assets.py 程序生成，源码和输出遵循仓库 MIT 许可。没有引用第三方图片。重新生成会同时更新相邻 foundation-gallery 的原创参考背景。

```sh
python3 examples/foundation-pet/generate-reference-assets.py
node bin/widget.mjs check examples/foundation-pet
node bin/widget.mjs dev examples/foundation-pet --app /绝对路径/目标宿主.app
node bin/widget.mjs pack examples/foundation-pet --out /任务产物目录
```

核对实际回执 API 16。脚本测试和 pack 不代表原生动画、焦点或资源开销已经验收。只使用 SDK 弹窗与灵动岛工作区。
