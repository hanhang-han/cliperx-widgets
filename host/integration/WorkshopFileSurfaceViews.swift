import SwiftUI

/// API 12 data rows keep large selections out of the 80-node layout tree.
struct WorkshopChecklist: View {
    let node: WorkshopSurfaceNode
    let session: WorkshopSurfaceSession
    let tint: Color

    private func detail(_ item: WorkshopSurfaceItem) {
        var action = node; action.event = node.secondaryEvent ?? node.event
        session.act(action, value: item.id)
    }
    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(Array((node.items ?? []).enumerated()), id: \.element.id) { index, item in
                    if let group = item.group, index == 0 || node.items?[index - 1].group != group {
                        Text(group).font(.system(size: 10, weight: .medium)).foregroundStyle(.secondary)
                            .padding(.top, index == 0 ? 3 : 14).padding(.bottom, 7)
                    }
                    HStack(spacing: 9) {
                        Button { session.act(node, value: item.id) } label: {
                            Image(systemName: item.selected == true ? "checkmark.square.fill" : "square")
                                .font(.system(size: 13)).foregroundStyle(item.selected == true ? tint : Color.primary.opacity(0.4))
                        }.buttonStyle(.plain).disabled(item.disabled == true)
                            .accessibilityLabel("选择 " + item.title).accessibilityValue(item.selected == true ? "已选择" : "未选择")
                        if let symbol = item.symbol {
                            Image(systemName: symbol).font(.system(size: 13)).foregroundStyle(.secondary).frame(width: 20)
                        }
                        Button { detail(item) } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(item.title).font(.system(size: 12, weight: .medium)).foregroundStyle(.primary).lineLimit(1)
                                if let subtitle = item.subtitle {
                                    Text(subtitle).font(.system(size: 10)).foregroundStyle(.secondary).lineLimit(2)
                                }
                            }.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                        }.buttonStyle(.plain).help(item.title + "\n" + (item.subtitle ?? ""))
                        if let badge = item.badge {
                            Text(badge).font(.system(size: 9)).foregroundStyle(.secondary).padding(.horizontal, 5).padding(.vertical, 3)
                                .background(.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 4))
                        }
                        if let meta = item.meta { Text(meta).font(.system(size: 11)).monospacedDigit().foregroundStyle(.primary).lineLimit(1) }
                        if node.secondaryEvent != nil {
                            Button { detail(item) } label: { Image(systemName: "chevron.right").font(.system(size: 9)).foregroundStyle(.secondary) }
                                .buttonStyle(.plain).accessibilityLabel("查看 " + item.title + " 详情")
                        }
                    }.padding(.vertical, 10).opacity(item.disabled == true ? 0.6 : 1)
                    Divider().opacity(0.6)
                }
                if (node.items ?? []).isEmpty {
                    Text(node.placeholder ?? "没有匹配的项目").font(.system(size: 11)).foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, minHeight: 120)
                }
            }.padding(.horizontal, 2)
        }.accessibilityLabel(node.label ?? "文件列表")
    }
}

struct WorkshopImageGrid: View {
    let node: WorkshopSurfaceNode
    let session: WorkshopSurfaceSession
    let tint: Color
    private var groups: [String] {
        var result: [String] = []
        for item in node.items ?? [] { let key = item.group ?? ""; if !result.contains(key) { result.append(key) } }
        return result
    }
    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 14) {
                ForEach(groups, id: \.self) { group in
                    VStack(alignment: .leading, spacing: 8) {
                        if !group.isEmpty { Text(group).font(.system(size: 10, weight: .medium)).foregroundStyle(.secondary) }
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 130), spacing: 9)], spacing: 10) {
                            ForEach((node.items ?? []).filter { ($0.group ?? "") == group }) { item in
                                VStack(alignment: .leading, spacing: 5) {
                                    Button { session.act(node, value: item.id) } label: {
                                        ZStack(alignment: .topLeading) {
                                            if let image = item.image {
                                                WorkshopResourceImage(reference: image, instance: session.instance.id, library: session.images,
                                                    fit: "cover", label: item.title, embedded: session.embeddedImage(image))
                                            } else {
                                                Rectangle().fill(.primary.opacity(0.04)).overlay { Image(systemName: "photo").foregroundStyle(.secondary) }
                                            }
                                            Image(systemName: item.selected == true ? "checkmark.square.fill" : "square")
                                                .font(.system(size: 13)).foregroundStyle(item.selected == true ? tint : Color.primary.opacity(0.65))
                                                .padding(4).background(.background.opacity(0.92), in: RoundedRectangle(cornerRadius: 4)).padding(5)
                                        }.frame(height: 95).clipped().clipShape(RoundedRectangle(cornerRadius: 6))
                                    }.buttonStyle(.plain).disabled(item.disabled == true).accessibilityLabel("选择 " + item.title)
                                    HStack(alignment: .top, spacing: 4) {
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(item.title).font(.system(size: 9)).lineLimit(1).foregroundStyle(.primary)
                                            Text(item.meta ?? "").font(.system(size: 9)).foregroundStyle(.secondary)
                                        }.frame(maxWidth: .infinity, alignment: .leading)
                                        if let badge = item.badge { Text(badge).font(.system(size: 9)).foregroundStyle(tint) }
                                        else if let event = node.secondaryEvent {
                                            Button(node.placeholder ?? "查看") { var action = node; action.event = event; session.act(action, value: item.id) }
                                                .font(.system(size: 9)).buttonStyle(.plain).foregroundStyle(tint)
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
                if groups.isEmpty { Text("没有可显示的图片").font(.system(size: 11)).foregroundStyle(.secondary).frame(maxWidth: .infinity, minHeight: 120) }
            }.padding(.horizontal, 2).padding(.top, 4)
        }.accessibilityLabel(node.label ?? "图片列表")
    }
}
