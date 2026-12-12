// Grand Line - native macOS app.
//
// `HelmModuleCard.Content.layoutSignature` (PERF-03), split out of
// `HelmModuleCard.swift` along its `// MARK:` seam (GL-36) when that file
// passed the line budget (FR5-P-06). Unchanged by the move.

import AppKit

// MARK: - The content's layout signature (PERF-03)

extension HelmModuleCard.Content {

    /// Everything in this content that can change how the card lays out,
    /// as one string - so two contents with the same signature produce the
    /// same card at the same width.
    ///
    /// **Why a string and not `Equatable`.** `Content` carries closures (a
    /// header action's handler, a footer's), which have no equality, and an
    /// `NSImage`. Neither moves the layout - a handler is behaviour, and the
    /// artwork tile is a fixed size - so the signature records whether each
    /// is present and leaves the rest out. The body is every payload it
    /// carries, all value types, through `String(describing:)`.
    ///
    /// Two readers: the Home canvas's probe-height memo, and
    /// `HelmModuleCard.configureIfChanged`. A field that changes a card's
    /// height and is left out of this would make both of them wrong, so a new
    /// `Content` field belongs here in the same change.
    var layoutSignature: String {
        var parts: [String] = [
            title, subtitle, symbol, String(describing: hue),
            String(describing: chip),
            String(describing: body),
            artwork == nil ? "-" : "artwork",
            toolTip ?? "-",
            headerCaption ?? "-",
            peekRowLimit.map(String.init) ?? "-",
        ]
        if let headerAction {
            parts.append("action:\(headerAction.symbol):\(headerAction.tooltip):\(headerAction.isBusy)")
        }
        if let footer {
            parts.append("footer:\(footer.caption):\(footer.actionTitle ?? "-"):\(footer.handler == nil)")
        }
        // 1.3.0. The tone does not move the layout, but a card configured in
        // place must repaint when only its colour changed.
        if let hero { parts.append("hero:\(String(describing: hero))") }
        if let headerMenu { parts.append("menu:\(headerMenu.symbol):\(headerMenu.tooltip)") }
        return parts.joined(separator: "\u{1F}")
    }
}
