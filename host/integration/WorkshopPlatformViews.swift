import SwiftUI

/// Embedded by the host's existing component settings/detail surface. It does
/// not own a window, trigger execution on appearance, or read model credentials.
struct WorkshopJobListView: View {
    let receipts: [WorkshopJobReceipt]
    var pendingCommitIDs: Set<String> = []
    let onCancel: @MainActor (WorkshopJobReceipt) -> Void
    let onRetry: @MainActor (WorkshopJobReceipt) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("任务记录").font(.headline)
            Text("任务仅在 App 运行时执行。重试投递只恢复结果通知，不会重新调用模型或执行操作。")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            if receipts.isEmpty {
                Text("还没有任务记录。启用每日计划或运行组件操作后，会在这里显示进度。")
                    .font(.caption).foregroundStyle(.secondary).padding(.vertical, 12)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 12) {
                        ForEach(Array(receipts.sorted { $0.createdAt > $1.createdAt }.prefix(50))) { receipt in
                            VStack(alignment: .leading, spacing: 5) {
                                HStack(spacing: 8) {
                                    Text(receipt.operationID).font(.system(size: 12, weight: .medium)).lineLimit(1)
                                    Spacer(minLength: 8)
                                    Text(pendingCommitIDs.contains(receipt.id) ? "等待保存回执" : label(receipt.status))
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                                HStack(spacing: 8) {
                                    Text(receipt.createdAt, style: .date)
                                    Text(receipt.createdAt, style: .time)
                                    if receipt.origin == .schedule { Text("每日计划") }
                                }.font(.caption2).foregroundStyle(.secondary)
                                if let error = receipt.error {
                                    Text(error).font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
                                }
                                if let result = receipt.result { WorkshopJobResultPreview(result: result) }
                                HStack {
                                    if receipt.status.isTerminal {
                                        Text(receipt.deliveredAt == nil ? "结果通知尚未确认" : "结果通知已确认")
                                            .font(.caption2).foregroundStyle(.secondary)
                                    }
                                    Spacer(minLength: 8)
                                    if pendingCommitIDs.contains(receipt.id) {
                                        Button("重试投递") { onRetry(receipt) }.controlSize(.small)
                                    } else if !receipt.status.isTerminal {
                                        Button("取消") { onCancel(receipt) }.controlSize(.small)
                                    } else if receipt.deliveredAt == nil {
                                        Button("重试投递") { onRetry(receipt) }.controlSize(.small)
                                    }
                                }
                            }
                            .padding(10)
                            .background(.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 8))
                            .help(receipt.requestID)
                        }
                    }
                }.frame(maxHeight: 300)
                if receipts.count > 50 {
                    Text("显示最近 50 条，历史回执继续保留用于请求去重。")
                        .font(.caption2).foregroundStyle(.secondary)
                }
            }
        }
        .foregroundStyle(.primary)
    }

    private func label(_ status: WorkshopJobStatus) -> String {
        switch status {
        case .queued: "排队中"
        case .running: "执行中"
        case .succeeded: "已完成"
        case .failed: "执行失败"
        case .cancelled: "已取消"
        case .interrupted: "已中断"
        }
    }
}

private struct WorkshopJobResultPreview: View {
    let result: Data
    @State private var expanded = false
    var body: some View {
        DisclosureGroup("查看结果与输出", isExpanded: $expanded) {
            if expanded {
                ScrollView {
                    Text(preview).font(.system(size: 10, design: .monospaced))
                        .textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
                }.frame(maxHeight: 140)
            }
        }.font(.caption)
    }
    private var preview: String {
        if let object = try? JSONSerialization.jsonObject(with: result) as? [String: Any],
           object["stdout"] is String || object["stderr"] is String {
            var sections: [String] = []
            if let code = object["exitCode"] as? NSNumber { sections.append("退出码：\(code)") }
            if let stdout = object["stdout"] as? String, !stdout.isEmpty { sections.append("stdout\n" + String(stdout.prefix(4_000))) }
            if let stderr = object["stderr"] as? String, !stderr.isEmpty { sections.append("stderr\n" + String(stderr.prefix(4_000))) }
            if (object["stdout"] as? String)?.count ?? 0 > 4_000 || (object["stderr"] as? String)?.count ?? 0 > 4_000 {
                sections.append("仅预览前 4,000 字，完整有界输出保留在任务回执中。")
            }
            return sections.joined(separator: "\n\n")
        }
        let text = String(decoding: result.prefix(8_192), as: UTF8.self)
        return text + (result.count > 8_192 ? "\n…仅显示结果预览" : "")
    }
}
