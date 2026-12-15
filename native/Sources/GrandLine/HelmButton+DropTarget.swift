// Grand Line - native macOS app.
//
// An opt-in drop target on a `HelmButton`: drag something onto the button
// and the page decides what that means.
//
// Added for the Whiteboard's From image, where a screenshot dropped on the
// button opens the popover with that picture loaded. Three constraints shaped
// it:
//
//  - **The button has to stay a plain `HelmButton`.** The page bar folds each
//    run of plain buttons into one `HelmSegmentGroup` capsule, which turns to
//    icons and then to a menu on a narrow window
//    (`WorkspacePageTools.defaultLayout`). A wrapper view would drop the
//    button out of that capsule and out of the folding.
//  - **`HelmButton` is `final`**, so the dragging methods are overridden in
//    this extension. They are inert on every other button: AppKit only sends
//    a dragging message to a view registered for the drag's types, and only a
//    button handed a `dropHandler` registers.
//  - **`HelmDesignSystem.swift` is over the line budget** and may only
//    shrink, which is the other reason this lives in a file of its own.

import AppKit

/// What a button does with a drag. `canAccept` must only inspect the
/// pasteboard's types, never read its contents: it runs on every mouse move
/// of a drag.
final class HelmButtonDropHandler {
    let canAccept: (NSPasteboard) -> Bool
    let onDrop: (NSPasteboard) -> Bool

    init(canAccept: @escaping (NSPasteboard) -> Bool, onDrop: @escaping (NSPasteboard) -> Bool) {
        self.canAccept = canAccept
        self.onDrop = onDrop
    }
}

private enum HelmButtonDropKeys {
    nonisolated(unsafe) static var handler: UInt8 = 0
}

extension HelmButton {

    /// Setting a handler registers the button for files and images; clearing
    /// it unregisters, so the button stops being a drop target at all.
    var dropHandler: HelmButtonDropHandler? {
        get { objc_getAssociatedObject(self, &HelmButtonDropKeys.handler) as? HelmButtonDropHandler }
        set {
            objc_setAssociatedObject(self, &HelmButtonDropKeys.handler, newValue, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
            if newValue == nil {
                unregisterDraggedTypes()
            } else {
                registerForDraggedTypes([.fileURL] + NSImage.imageTypes.map { NSPasteboard.PasteboardType($0) })
            }
        }
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        dropOperation(for: sender)
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        dropOperation(for: sender)
    }

    override func draggingExited(_ sender: NSDraggingInfo?) {
        highlight(false)
    }

    override func prepareForDragOperation(_ sender: NSDraggingInfo) -> Bool {
        dropHandler?.canAccept(sender.draggingPasteboard) ?? false
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        highlight(false)
        return dropHandler?.onDrop(sender.draggingPasteboard) ?? false
    }

    /// The pressed look while something droppable is over the button - the
    /// same feedback a click gives, so it reads as "this button takes it".
    private func dropOperation(for sender: NSDraggingInfo) -> NSDragOperation {
        guard isEnabled, let handler = dropHandler, handler.canAccept(sender.draggingPasteboard) else {
            highlight(false)
            return []
        }
        highlight(true)
        return .copy
    }
}
