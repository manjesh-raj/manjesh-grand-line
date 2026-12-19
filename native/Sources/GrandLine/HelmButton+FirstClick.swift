// Grand Line - native macOS app.
//
// An opt-in on a `HelmButton`: decline the click that brings a window in the
// background forward, so that click only raises the window.
//
// Added for Vegapunk's Merge, whose press cannot be taken back
// (`fm/grandline-vegapunk-phase4`). AppKit's buttons take the first click on
// a window in the background (`acceptsFirstMouse(for:)` answers true,
// measured), so the click meant to bring Grand Line forward could also have
// merged a pull request.
//
// It lives in a file of its own for the reasons `HelmButton+DropTarget.swift`
// does:
//
//  - **`HelmButton` is `final`**, so `acceptsFirstMouse(for:)` is overridden
//    in this extension. Every other button keeps AppKit's answer, because the
//    option is on until a page turns it off.
//  - **`HelmDesignSystem.swift` is over the line budget** and may only shrink
//    (FR5-P-06), so the option cannot go in the class body. Its value is an
//    associated object, because an extension cannot add a stored property.
//
// No kit version moves with it. The version table ties `HelmButton` to the
// file it is declared in, and that file is unchanged.

import AppKit

private enum HelmButtonFirstClickKeys {
    nonisolated(unsafe) static var declines: UInt8 = 0
}

extension HelmButton {

    /// Whether the click that brings a window in the background forward also
    /// presses this button. On by default, as AppKit has it. A button whose
    /// press cannot be taken back turns it off, so the click that raises Grand
    /// Line only raises it, and the press takes a second, deliberate click.
    var takesFirstClick: Bool {
        get { objc_getAssociatedObject(self, &HelmButtonFirstClickKeys.declines) == nil }
        set {
            let declines: NSNumber? = newValue ? nil : NSNumber(value: true)
            objc_setAssociatedObject(self, &HelmButtonFirstClickKeys.declines, declines,
                                     .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
        }
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        takesFirstClick && super.acceptsFirstMouse(for: event)
    }
}
