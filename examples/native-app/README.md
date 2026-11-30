# 原生应用桥样例

API18 native，复用标准卡片和 Surface。只声明 state/records/navigation。用户操作发 application.request，applicationResult/applicationEvent 回调更新界面；创建、修改或删除成功后只续调一次 records.list，错误即停止。不使用 window.cliperx，也不访问 Web runtime。

需要安装者在宿主额外启用当前实例应用能力。离线 check/pack 不发送桥请求，不启动 App；本例尚待用户原生手测。完整接口和成对手测清单见 [API18 文档](../../docs/api18-applications.md)。
