// Grand Line - native macOS app.
//
// `HelmModuleCard`'s keyboard and VoiceOver focus: R4-UX-05's key view, and
// FA-O-04's hand-off of VoiceOver's focus to the button inside the card.
// Split from `HelmModuleCard.swift` along its `// MARK: Keyboard` seam
// (GL-36), because that file is over the line budget and may only shrink.

import AppKit

extension HelmModuleCard {
    /// R4-UX-05 of the fourth full review: a card that opens something is a
    /// key view, and Return or Space opens it - GL-16's "the keyboard press"
    /// for the one click target the card is. Before this a Home card could
    /// not take the keyboard at all, so Space did nothing a captain could
    /// see, or whatever the responder chain above it did instead.
    override var acceptsFirstResponder: Bool { onOpen != nil }
    override var canBecomeKeyView: Bool { onOpen != nil && !isHiddenOrHasHiddenAncestor }

    /// FA-O-04: the card takes the keyboard focus, but the button VoiceOver
    /// knows is the inner view, which carries the label and the press. So
    /// the card hands VoiceOver that button as the focus. Without this the
    /// window reported itself as focused (measured), and Tab onto a Home
    /// card announced nothing.
    override var accessibilityFocusedUIElement: Any? {
        let button: HoverHighlightView? = MainActor.assumeIsolated {
            onOpen != nil && card.isAccessibilityElement() ? card : nil
        }
        return button ?? super.accessibilityFocusedUIElement
    }

    override func becomeFirstResponder() -> Bool {
        let took = super.becomeFirstResponder()
        if took { noteFocusRingMaskChanged() }
        return took
    }

    override func resignFirstResponder() -> Bool {
        let gave = super.resignFirstResponder()
        if gave { noteFocusRingMaskChanged() }
        return gave
    }

    override var focusRingMaskBounds: NSRect { bounds }

    override func drawFocusRingMask() {
        let radius = Self.cornerRadius(for: ThemeManager.shared.theme)
        NSBezierPath(roundedRect: bounds, xRadius: radius, yRadius: radius).fill()
    }

    override func keyDown(with event: NSEvent) {
        let modifiers = event.modifierFlags.intersection(KeyChord.relevantModifierMask)
        // 36 Return, 76 keypad Enter, 49 Space.
        if modifiers.isEmpty, [36, 76, 49].contains(event.keyCode), let onOpen {
            onOpen()
            return
        }
        super.keyDown(with: event)
    }

    /// FA-O-04: the inner view is a button only while the card opens
    /// something. Before this every card's inner view was a button, so a
    /// card with nothing to open was a button that did nothing to VoiceOver
    /// and a Tab stop that did nothing to the keyboard. And the card itself
    /// is the key view, so the inner view stays out of the key view loop:
    /// Tab stopped on every Home card twice, the first time on a view
    /// VoiceOver could not name (measured on the Home page's key view loop).
    func syncOpening() {
        cardClick.isEnabled = onOpen != nil
        card.takesKeyboardFocus = false
    }
}
