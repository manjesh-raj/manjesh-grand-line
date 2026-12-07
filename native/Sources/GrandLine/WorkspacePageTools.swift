// Grand Line - native macOS app.
//
// Hs-5 of the header redesign: what sits on the right of the page bar.
//
// The window toolbar used to hold the showing page's actions as one item, a
// stack of bordered pills that AppKit could only move into its overflow menu
// whole. Hs-5 gives them to the page bar under the toolbar (the header line,
// `WorkspaceModuleHeader`), where each run of ordinary buttons is one
// `HelmSegmentGroup` capsule and everything else keeps its own shape:
//
//   - a group: the page's plain buttons, as segments of one capsule,
//   - an exception: a button that carries a state of its own and must keep
//     reading as one (Console's cluster badge, Start Incident),
//   - the text-size stepper, which is its own tan capsule,
//   - any other view the page hands over (a popup, a "More" button with its
//     own menu, the page's filled primary action).
//
// A page that knows its tools better says so (`WorkspacePageToolGrouping`).
// Every other page's `drillHeaderActions` are grouped by `defaultLayout`.

import AppKit

enum WorkspacePageTool {
    case group(HelmSegmentGroup)
    case exception(HelmButton)
    case stepper(HelmZoomStepper)
    case view(NSView)

    var view: NSView {
        switch self {
        case .group(let group): return group
        case .exception(let button): return button
        case .stepper(let stepper): return stepper
        case .view(let view): return view
        }
    }
}

/// A page that lays out its own tools in the page bar.
protocol WorkspacePageToolGrouping: AnyObject {
    var pageToolLayout: [WorkspacePageTool] { get }
}

/// A page whose own tab strip belongs at the start of the page bar (Console's
/// tab chips), so its tabs and its tools share one row under the toolbar.
protocol WorkspacePageBarLeadingProviding: AnyObject {
    var pageBarLeadingContent: NSView? { get }
}

enum WorkspacePageTools {

    /// `views` grouped the default way: every run of plain `HelmButton`s is
    /// one capsule named `groupName`. A destructive button and a button that
    /// opens its own menu (a page's "More") keep their own shape, the stepper
    /// is the stepper, and any other control stays as it is.
    static func defaultLayout(_ views: [NSView], groupName: String) -> [WorkspacePageTool] {
        var tools: [WorkspacePageTool] = []
        var run: [HelmButton] = []
        func flush() {
            guard !run.isEmpty else { return }
            tools.append(.group(HelmSegmentGroup(name: groupName, buttons: run)))
            run = []
        }
        for view in views {
            if let button = view as? HelmButton, button.variant != .destructive, !(button.target is HelmOverflowMenu) {
                run.append(button)
                continue
            }
            flush()
            if let stepper = view as? HelmZoomStepper {
                tools.append(.stepper(stepper))
            } else {
                tools.append(.view(view))
            }
        }
        flush()
        return tools
    }
}
