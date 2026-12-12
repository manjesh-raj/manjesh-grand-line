// Grand Line - native macOS app.
//
// FR5-UI-06 of full review 5: the tour lab's `ux truncated` verb. Lists every
// label on screen whose text is cut - a single line wider than its frame, or
// a wrapping label taller than its frame at its own width - so a review round
// finds them by search rather than by eye. Lab tooling only.

// GL-27: compiled into debug builds only. Do not remove this guard -
// `Phase3PolishSelfTest` asserts every file in this directory carries it.
#if FM_SELFTESTS

import AppKit

enum TruncatedLabels {

    struct Cut {
        let owner: String
        let text: String
        let why: String
    }

    /// The visible labels under `root` whose text does not fit.
    static func find(in root: NSView) -> [Cut] {
        var found: [Cut] = []
        func walk(_ view: NSView) {
            guard !view.isHidden, view.alphaValue > 0.01 else { return }
            if let field = view as? NSTextField, !field.isEditable, let cut = check(field) { found.append(cut) }
            for child in view.subviews { walk(child) }
        }
        walk(root)
        return found
    }

    static func check(_ field: NSTextField) -> Cut? {
        let text = field.stringValue
        guard !text.isEmpty, field.bounds.width > 4, field.bounds.height > 4, field.window != nil,
              let cell = field.cell else { return nil }
        // Only a label that is visible inside every ancestor's bounds counts:
        // a scrolled-away row is not cut.
        guard !field.visibleRect.isEmpty else { return nil }
        // A middle cut is a design (a fingerprint, an address, a path): the
        // end of the text is the part that has to stay.
        guard field.lineBreakMode != .byTruncatingMiddle else { return nil }
        let owner = owners(of: field)
        // The whole text's size, not the cell's: a cell with a line cap
        // reports the capped height, which is exactly what hides a cut.
        let string = field.attributedStringValue
        let padding: CGFloat = field.isBezeled || field.isBordered ? 8 : 4
        let wraps = cell.wraps || field.maximumNumberOfLines != 1
        if wraps {
            let room = max(1, field.bounds.width - padding)
            let needed = ceil(string.boundingRect(with: NSSize(width: room, height: .greatestFiniteMagnitude),
                                                  options: [.usesLineFragmentOrigin, .usesFontLeading]).height)
            if needed > field.bounds.height + 1 {
                return Cut(owner: owner, text: text,
                           why: "needs \(Int(needed))pt of height, has \(Int(field.bounds.height)) "
                            + "at \(Int(field.bounds.width))pt, wraps at \(Int(field.preferredMaxLayoutWidth))")
            }
            return nil
        }
        let needed = ceil(string.size().width) + padding
        guard needed > field.bounds.width + 1 else { return nil }
        return Cut(owner: owner, text: text,
                   why: "needs \(Int(needed))pt of width, has \(Int(field.bounds.width))")
    }

    /// The nearest two named ancestors, for finding the label in source.
    private static func owners(of view: NSView) -> String {
        var names: [String] = []
        var current = view.superview
        while let parent = current, names.count < 2 {
            let name = String(describing: type(of: parent))
            if !name.hasPrefix("NS"), !names.contains(name) { names.append(name) }
            current = parent.superview
        }
        return names.isEmpty ? "?" : names.joined(separator: " < ")
    }
}

#endif
