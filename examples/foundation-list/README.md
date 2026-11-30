# 可编辑列表技术样例

用于 G1A 验证输入、Enter 提交、选择、完成切换和状态恢复，不是已发布的待办产品。

- API 16；没有网络、AI、剪贴板、文件或外部副作用。
- `editDraft` 是输入事件；宿主成功 flush 后发送 `addItem` action。脚本读取已保存的 draft，不把键盘输入自行升级为权限。
- 添加按钮复用同一业务逻辑；保存失败由宿主阻止后续动作并保留草稿。
- 最多 100 条，每条 160 字；超限保留输入和已有记录。删除按钮由原生确认后执行。
- `state.schemaVersion = 1`，首次操作后保存；兼容旧 `todos: string[]` 或旧 items 记录。稳定 ID 不依赖运行时钟，重开不会重新编号。

```sh
node bin/widget.mjs check examples/foundation-list
node bin/widget.mjs dev examples/foundation-list --app /绝对路径/目标宿主.app
node bin/widget.mjs pack examples/foundation-list --out /任务产物目录
```

需要真实回执 API 16。Node 测试证明脚本事件、状态和包契约；原生 Enter 的 flush 顺序、焦点、连续输入和重开必须在目标构建验证。窗口使用 SDK 弹窗与灵动岛工作区。
