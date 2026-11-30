# 小应用实验室

API18 web，随包 HTML/JS/CSS/SVG。卡片由 widget.js 提供，完整页面由 web/index.html 提供。依赖宿主 documentStart 注入的 window.cliperx，不自行创建 WK bootstrap。

示范导航、应用 state、记录 CRUD/filter/sort/分页、附件列表/分段读取/写入/选择/导出/删除、动态请求与 SSE/NDJSON/WebSocket、定时/自定义事件、画布手势和资源控制。没有浏览器直连网络或 Shell/直接模型方法。

网络 URL 初始为空，只有按钮操作后发送用户输入的地址。默认域仅 example.com；实际测试服务需修改 manifest.permissions.network、重新打包并授予此摘要。失败显示真实错误，没有演示假数据或模拟成功。

本例仅做契约、作者 JS 语法和离线 check/pack，未启动 App/WebView 或真实网络。安装者配置、实际接口和逐项手测见 [API18 文档](../../docs/api18-applications.md)。
