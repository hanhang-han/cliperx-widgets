import Foundation
import CoreGraphics

/// Screen coordinates, where increasing y points upward. Keep the clicked
/// widget's trailing edge aligned with the card and flip above when needed.
enum IslandPopoverLayout {
    struct Placement: Equatable {
        var frame: CGRect
        var isAbove: Bool
    }
    static func place(anchor: CGRect, size: CGSize, screen: CGRect) -> Placement {
        let safe = screen.insetBy(dx: 12, dy: 12)
        let width = min(max(1, size.width), max(1, safe.width))
        let height = min(max(1, size.height), max(1, safe.height))
        let below = anchor.minY - 8 - height
        let isAbove = below < safe.minY && safe.maxY - anchor.maxY > anchor.minY - safe.minY
        let y = isAbove ? anchor.maxY + 8 : below
        return Placement(frame: CGRect(x: min(max(safe.minX, anchor.maxX - width), safe.maxX - width),
                                       y: min(max(safe.minY, y), safe.maxY - height),
                                       width: width, height: height), isAbove: isAbove)
    }
}

/// The host owns dismissal until its final frame. A stale completion must never close a reopened panel.
struct IslandPopoverPresentation: Equatable {
    private(set) var isPresented = false
    private(set) var isRevealed = false
    private(set) var generation: UInt64 = 0

    mutating func open() {
        generation &+= 1
        isPresented = true
    }

    mutating func reveal() {
        guard isPresented else { return }
        isRevealed = true
    }

    @discardableResult mutating func beginDismissal() -> UInt64 {
        generation &+= 1
        isRevealed = false
        return generation
    }

    @discardableResult mutating func finishDismissal(_ token: UInt64) -> Bool {
        guard generation == token, !isRevealed else { return false }
        isPresented = false
        return true
    }

    mutating func reset() {
        generation &+= 1
        isPresented = false
        isRevealed = false
    }
}

/// One physical Escape may deliver repeats and a key-up long after dismissal.
/// Keep those events with the popup instead of closing its owner a second time.
struct IslandPopoverEscapeGuard {
    private var awaitingRelease = false
    mutating func consumePress() { awaitingRelease = true }
    mutating func shouldConsume(isRelease: Bool, isRepeat: Bool) -> Bool {
        guard awaitingRelease else { return false }
        if isRelease { awaitingRelease = false; return true }
        return isRepeat
    }
}

