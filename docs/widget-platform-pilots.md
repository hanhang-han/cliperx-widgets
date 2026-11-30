# 平台开发样例入口

此页是四份 SDK 开发样例的用途、配置和失效处理入口。只记录离线契约/check/pack；均未安装、原生体验验收或发布。主项目总体进度由主负责人开发计划维护。

| 样例 | 用途与读取范围 | 安装者配置 | 失效处理 |
| --- | --- | --- | --- |
| [disk-capacity](../examples/disk-capacity/) | 既有 systemMetrics 的主目录所在卷容量；GiB、important-usage 可用口径、ctx.now 更新时间 | 检查目标 system.storage.capacity 支持；无 AI、Shell、网络权限 | 字段缺失/无效显示暂不可用，真实零容量显示 0.0 GiB；不从 API1 推断历史宿主支持 |
| [daily-summary](../examples/daily-summary/) | 保存用户材料，经绑定模型生成总结；job/model 回调只更新实例 state | 绑定模型来源；每日计划必须手动启用，确认 hour/minute/timeZone 与授权范围 | 没有材料或来源时提示配置；失败保留已有总结；job 不继续 effects |
| [external-summary](../examples/external-summary/) | 外部程序定向追加 records，组件读取 host-owned datasets 快照 | 为目标实例/数据集生成 token，调用 ingress CLI；凭据不入市场包 | schema/额度/权限失败拒绝提交；重复 messageID 由宿主处理；truncated 提醒完整数据仍在宿主 |
| [local-report](../examples/local-report/) | 固定 task ID、-h 参数和输出/超时额度，显示任务回执 | 安装者选择适合的程序并明确授权，程序身份不随包分发 | 未绑定/未授权/服务不可用明确失败；非法临时 argv/env 被拒；失败保留已有报告 |

```bash
node bin/widget.mjs capabilities --app /绝对路径/CliperX.app
node bin/widget.mjs check examples/disk-capacity
node bin/widget.mjs check examples/daily-summary
node bin/widget.mjs check examples/external-summary
node bin/widget.mjs check examples/local-report
node bin/widget.mjs pack examples/disk-capacity --out /tmp/widget-pilots
```

API17 三例可通过同名 `create --template` 生成。disk-capacity 故意只使用已有 API 和只读快照，不需要新协议字段。

同机接入先用 `ingress --prepare --instance UUID --dataset summaries --message-id summary-2026-11-29 --file record.json` 只校验 envelope。实际追加把 prepare 换成 token-env 环境变量名；服务不运行时失败，不自动打开 App。详见 [API17 字段、来源与接入契约](api17-platform.md)及[能力发现边界](capabilities.md)。

模型来源的 sourceID/名称可以进入组件上下文，endpoint/model 配置与 Keychain 凭据由宿主管理。每实例自有模型绑定、凭据轮换与 grant 失效由宿主执行；SDK 样例不包含安装者账户。目录 supported 仅是目标构建的静态声明，不能推断授权、模型连通性或原生体验已经通过。
