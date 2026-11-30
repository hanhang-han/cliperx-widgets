# 磁盘容量开发样例

仅使用既有 systemMetrics 的 diskTotal/diskAvailable，只读当前用户主目录所在卷；diskAvailable 为系统 important-usage 可用容量，单位 GiB，更新时间来自 context.now。缺失或无效字段显示暂不可用，真实 0 可用容量仍显示 0.0 GiB。

不使用 Shell、AI、网络或新协议字段。API1 是当前接受的声明下限，不能据此推断历史 API1 构建提供容量。查询目标的 system.storage.capacity 目录，并容忍运行时字段缺失。

本例仅做离线 check/pack，未安装、原生验收或发布。四份开发样例的统一用途、配置和失效处理见 docs/widget-platform-pilots.md。
