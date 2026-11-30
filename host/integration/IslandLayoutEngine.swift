import Foundation
import CoreGraphics

/// A single height constraint for initial placement, live resize and task reflow.
enum IslandPanelLimits {
    static let maximumHeight: CGFloat = 900
    static let screenTopClearance: CGFloat = 90

    static func heightLimit(screenHeight: CGFloat, panelMaximumHeight: CGFloat = maximumHeight) -> CGFloat {
        max(0, min(screenHeight - screenTopClearance, panelMaximumHeight))
    }
}

/// Geometry shared by the panel, its content and the island silhouette.
/// Values are panel coordinates, with the origin at the top leading corner.
enum IslandLayoutSpacing {
    static let contentRail: CGFloat = 28
    static let primarySurfaceInset: CGFloat = 10
    static let widgetTopInset: CGFloat = 6
    static let widgetHeight: CGFloat = 48
    static let widgetControlsHeight: CGFloat = 28
    static let widgetControlsGap: CGFloat = 4
    static let widgetBottomInset: CGFloat = 4
    static let cardHeight: CGFloat = 140
    static let cardMinimumWidth = cardHeight
    static let taskCardHeight = cardHeight
    static let agentCardHeight: CGFloat = 156
    static let agentToolbarHeight: CGFloat = 32
    static let toolbarHeight: CGFloat = 40
    static let cardGap: CGFloat = 8
    static let clipboardTopInset: CGFloat = 4
    static let clipboardBottomInset: CGFloat = 12
    static let taskGap: CGFloat = 12
    static let taskTopInset: CGFloat = 8
    static let panelBottomInset: CGFloat = 8
    static let shellSideInset: CGFloat = 4
    static let shellBottomTrim: CGFloat = 6
    // The host extends below the task. Include that space when matching the shell's top and bottom insets.
    static let taskBottomInset = taskTopInset - (panelBottomInset - shellBottomTrim)
    static let taskContentInset: CGFloat = 18
    static let iconButtonSize: CGFloat = 32
    static let rowButtonSize: CGFloat = 28
    static let compactButtonSize: CGFloat = 24
    static let actionGap: CGFloat = 4
    static let minimumAnswerHeight: CGFloat = 120

    static func clipboardHeight(rows: Int, cardHeight: CGFloat = IslandLayoutSpacing.cardHeight) -> CGFloat {
        toolbarHeight + clipboardTopInset + CGFloat(rows) * cardHeight + CGFloat(max(0, rows - 1)) * cardGap
            + clipboardBottomInset
    }

    static func clipboardColumns(availableWidth: CGFloat, cardWidth: CGFloat = cardMinimumWidth) -> Int {
        max(1, Int((max(0, availableWidth) + cardGap) / (cardWidth + cardGap)))
    }

    static func agentCardWidth(availableWidth: CGFloat) -> CGFloat {
        let width = max(1, availableWidth)
        let columns = clipboardColumns(availableWidth: width, cardWidth: 200)
        return floor(max(1, (width - CGFloat(columns - 1) * cardGap) / CGFloat(columns)))
    }

    static func clipboardRows(itemCount: Int, availableWidth: CGFloat, expanded: Bool, cardWidth: CGFloat = cardMinimumWidth) -> Int {
        guard expanded else { return 1 }
        let columns = clipboardColumns(availableWidth: availableWidth, cardWidth: cardWidth)
        return max(1, min(3, Int(ceil(Double(max(0, itemCount)) / Double(columns)))))
    }
}

enum IslandLayoutTaskKind: Equatable {
    case ai, agent, basket, file
    case plugin(String)
}

struct IslandLayoutTaskDemand {
    var kind: IslandLayoutTaskKind
    var idealHeight: CGFloat
    var minimumHeight: CGFloat
}

struct IslandLayoutInput {
    var width: CGFloat
    var heightLimit: CGFloat
    var deckHeight: CGFloat
    var primaryIdealHeight: CGFloat
    var primaryMinimumHeight: CGFloat
    var task: IslandLayoutTaskDemand?
    var cameraGap: CGFloat
    var cameraOffsetX: CGFloat
    /// A clipboard region grows only by complete rows. Other pages use continuous heights.
    var primaryHeightStep: CGFloat = 0
    var primaryNoticeHeight: CGFloat = 0
}

struct IslandLayoutSnapshot: Equatable {
    var panelSize: CGSize
    var widgetDeck: CGRect
    var widgetRow: CGRect
    var primarySurface: CGRect
    var clipboardViewport: CGRect
    var taskOuter: CGRect?
    var taskSurface: CGRect?
    var upperShell: CGRect
    var lowerShell: CGRect?
    var taskKind: IslandLayoutTaskKind?
    var cameraGap: CGFloat
    var cameraOffsetX: CGFloat

    var contentRail: CGFloat { IslandLayoutSpacing.contentRail }
    var primaryContentInset: CGFloat { contentRail - IslandLayoutSpacing.primarySurfaceInset }
    var taskGap: CGFloat { taskOuter == nil ? 0 : IslandLayoutSpacing.taskGap }
}

enum IslandLayoutEngine {
    static func resolve(_ input: IslandLayoutInput) -> IslandLayoutSnapshot {
        let spacing = IslandLayoutSpacing.self
        let width = max(1, input.width)
        let deckHeight = max(0, input.deckHeight)
        let heightLimit = max(deckHeight, input.heightLimit)
        let primaryIdeal = max(0, input.primaryIdealHeight)
        let taskDemand = input.task.map {
            IslandLayoutTaskDemand(kind: $0.kind, idealHeight: max(0, $0.idealHeight),
                                   minimumHeight: min(max(0, $0.minimumHeight), max(0, $0.idealHeight)))
        }
        let gap = taskDemand == nil ? 0 : spacing.taskGap
        let budget = max(0, heightLimit - deckHeight - spacing.panelBottomInset - gap)
        let primaryMinimum = min(primaryIdeal, max(0, input.primaryMinimumHeight), budget)

        // Keep the task's preferred viewport before adding complete clipboard rows.
        let reservedTask = min(taskDemand?.idealHeight ?? 0, max(0, budget - primaryMinimum))
        let availablePrimary = min(primaryIdeal, max(0, budget - reservedTask))
        let primaryHeight: CGFloat
        if input.primaryHeightStep > 0, availablePrimary >= primaryMinimum {
            let rows = floor((availablePrimary - primaryMinimum) / input.primaryHeightStep)
            primaryHeight = primaryMinimum + rows * input.primaryHeightStep
        } else {
            primaryHeight = availablePrimary
        }
        let taskHeight = min(taskDemand?.idealHeight ?? 0, max(0, budget - primaryHeight))

        let panelHeight = deckHeight + primaryHeight + gap + taskHeight + spacing.panelBottomInset
        let deck = CGRect(x: 0, y: 0, width: width, height: deckHeight)
        let widgetRow = CGRect(x: spacing.contentRail, y: spacing.widgetTopInset,
                               width: max(0, width - 2 * spacing.contentRail), height: spacing.widgetHeight)
        let primary = CGRect(x: spacing.primarySurfaceInset, y: deckHeight,
                             width: max(0, width - 2 * spacing.primarySurfaceInset), height: primaryHeight)
        let viewport = CGRect(x: spacing.contentRail, y: primary.minY + input.primaryNoticeHeight + spacing.toolbarHeight,
                              width: max(0, width - 2 * spacing.contentRail),
                              height: max(0, primaryHeight - input.primaryNoticeHeight - spacing.toolbarHeight))
        let taskOuter: CGRect? = taskDemand.map { _ in
            CGRect(x: 0, y: primary.maxY + gap, width: width, height: taskHeight)
        }
        let taskSurface: CGRect? = taskOuter.map {
            CGRect(x: spacing.contentRail, y: $0.minY + spacing.taskTopInset,
                   width: max(0, width - 2 * spacing.contentRail),
                   height: max(0, $0.height - spacing.taskTopInset - spacing.taskBottomInset))
        }
        let shellX = spacing.shellSideInset
        let shellWidth = max(0, width - 2 * shellX)
        let shellBottom = max(0, panelHeight - spacing.shellBottomTrim)
        let upper = CGRect(x: shellX, y: 0, width: shellWidth,
                           height: taskOuter == nil ? shellBottom : primary.maxY)
        let lower: CGRect? = taskOuter.map {
            CGRect(x: shellX, y: $0.minY, width: shellWidth,
                   height: max(0, shellBottom - $0.minY))
        }
        return IslandLayoutSnapshot(panelSize: CGSize(width: width, height: panelHeight),
                                    widgetDeck: deck, widgetRow: widgetRow,
                                    primarySurface: primary, clipboardViewport: viewport,
                                    taskOuter: taskOuter, taskSurface: taskSurface,
                                    upperShell: upper, lowerShell: lower,
                                    taskKind: taskDemand?.kind,
                                    cameraGap: input.cameraGap, cameraOffsetX: input.cameraOffsetX)
    }
}
