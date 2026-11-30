import SwiftUI

struct WorkshopResourceImage: View {
    let reference: String
    let instance: UUID
    let library: WorkshopImageLibrary
    var fit = "cover"
    var thumbnail = false
    var label = "照片"
    var embedded: String? = nil
    var sequence: WorkshopImageSequence? = nil
    var pixelated = false
    var playbackKey = ""
    @State private var bitmap: WorkshopImageBitmap?
    @State private var sequenceFrames: [WorkshopImageBitmap] = []
    @State private var frameIndex = 0
    @State private var loading = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.workshopContentVisible) private var contentVisible

    var body: some View {
        GeometryReader { geometry in
            ZStack {
                Color.primary.opacity(0.035)
                if let visible = sequenceFrames.isEmpty ? bitmap : sequenceFrames[min(frameIndex, sequenceFrames.count - 1)] {
                    Image(decorative: visible.image, scale: 1).resizable().interpolation(pixelated ? .none : .high)
                        .aspectRatio(contentMode: fit == "contain" ? .fit : .fill)
                        .frame(width: geometry.size.width, height: geometry.size.height).clipped()
                } else {
                    VStack(spacing: 6) {
                        Image(systemName: "photo").font(.system(size: thumbnail ? 14 : 22, weight: .light))
                        if !thumbnail { Text(loading ? "正在载入照片…" : "照片暂时不可用，可在编辑中重新选择").font(.system(size: 10)).multilineTextAlignment(.center) }
                    }.foregroundStyle(.secondary).padding(thumbnail ? 0 : 12)
                }
            }
        }
        .accessibilityElement(children: .ignore).accessibilityLabel(label)
        .task(id: instance.uuidString + reference + (thumbnail ? ":thumb" : ":detail") + String(embedded?.hashValue ?? 0)
              + String(describing: sequence) + playbackKey + String(reduceMotion) + String(pixelated) + String(contentVisible)) {
            loading = true
            if let sequence {
                let frames = await library.sequenceFrames(reference, instance: instance, embedded: embedded, sequence: sequence)
                guard !Task.isCancelled else { return }
                sequenceFrames = frames; bitmap = nil; frameIndex = 0; loading = false
                await WorkshopImagePlayback.run(frameCount: frames.count, sequence: sequence, visible: contentVisible, reduceMotion: reduceMotion) {
                    frameIndex = $0
                }
                return
            }
            bitmap = nil; sequenceFrames = []; frameIndex = 0
            let image: WorkshopImageBitmap?
            if pixelated { image = await library.exactImage(reference, instance: instance, embedded: embedded) }
            else { image = await library.load(reference, instance: instance, pixels: thumbnail ? 160 : 1024, embedded: embedded) }
            guard !Task.isCancelled else { return }
            sequenceFrames = []; bitmap = image; loading = false
        }
    }
}

/// Component containers supply actual visibility even when SwiftUI keeps the
/// content mounted behind opacity. It only controls rendering, never business state.
private struct WorkshopContentVisibleKey: EnvironmentKey { static let defaultValue = true }
extension EnvironmentValues {
    var workshopContentVisible: Bool {
        get { self[WorkshopContentVisibleKey.self] }
        set { self[WorkshopContentVisibleKey.self] = newValue }
    }
}

/// API 9 photo cards use the same cell and click routing as every community card.
struct WorkshopImageCard: View {
    let reference: String?
    let instance: UUID
    let library: WorkshopImageLibrary
    let title: String
    let value: String
    let subtitle: String?
    var embedded: String? = nil
    var coverText: WorkshopCoverText? = nil
    var style: [String: String] = [:]
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private var appearance: WorkshopCardAppearanceStyle { WorkshopCardAppearanceStyle(style) }

    var body: some View {
        HStack(spacing: 8) {
            Group {
                if let reference {
                    WorkshopResourceImage(reference: reference, instance: instance, library: library, thumbnail: true, label: "照片封面", embedded: embedded)
                } else if let coverText {
                    VStack(spacing: 3) {
                        Text(coverText.caption).font(.system(size: 8 * appearance.scale, design: appearance.design))
                        Text(coverText.value).font(.system(size: 17 * appearance.scale, weight: .regular, design: appearance.design)).monospacedDigit()
                    }.frame(maxWidth: .infinity, maxHeight: .infinity).background(.primary.opacity(0.04))
                }
            }.frame(width: 39, height: 44).clipShape(RoundedRectangle(cornerRadius: 4))
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 9 * appearance.scale, design: appearance.design)).foregroundStyle(.primary.opacity(0.6)).lineLimit(1)
                Text(value).font(.system(size: 19 * appearance.scale, weight: appearance.weight, design: appearance.design)).monospacedDigit()
                    .foregroundStyle(.primary).lineLimit(1).minimumScaleFactor(0.65)
                    .contentTransition(reduceMotion ? .identity : appearance.numericTransition)
                if let subtitle { Text(subtitle).font(.system(size: 8 * appearance.scale, design: appearance.design)).foregroundStyle(.primary.opacity(0.45)).lineLimit(1) }
            }.frame(maxWidth: .infinity, alignment: .leading)
        }.padding(8).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }
}
