// Grand Line - native macOS app.
//
// FR5-O-05 of full review 5: Plan my day's timeline without a mouse.
//
// The timeline's blocks could be moved and resized only by dragging, and the
// whole timeline was one accessibility group labelled "Today's timeline", so
// VoiceOver could neither find a block nor act on one. This file adds both
// halves, on the same rules the drag uses (`DayPlanRules.moved` and
// `resized`, which snap to the quarter hour and keep a block inside the day):
//
//   - **Keyboard.** The timeline takes focus. Tab and Shift-Tab step through
//     the blocks and leave the timeline past either end. Up and Down move the
//     selected block by 15 minutes. With Shift they change its length by 15
//     minutes. The selected block draws the system focus ring.
//   - **VoiceOver.** Each block is its own element, labelled with its task,
//     its span and its length, with four actions: move 15 minutes earlier or
//     later, and make it 15 minutes longer or shorter. Each meeting is an
//     element too, so the fixed blocks are read in order with the picks.
//     After a move VoiceOver announces the new span.

import AppKit

extension DayPlanTimelineView {

    static let keyStep = DayPlanRules.snapMinutes

    enum KeyMove {
        case earlier, later, longer, shorter

        var actionName: String {
            switch self {
            case .earlier: return "Move 15 minutes earlier"
            case .later: return "Move 15 minutes later"
            case .longer: return "Make 15 minutes longer"
            case .shorter: return "Make 15 minutes shorter"
            }
        }
    }

    // MARK: Keyboard

    override var acceptsFirstResponder: Bool { !items.isEmpty }
    override var canBecomeKeyView: Bool { !items.isEmpty }

    override func becomeFirstResponder() -> Bool {
        if selectedIndex == nil, !items.isEmpty {
            // Shift-Tab into the timeline lands on the last block.
            let backwards = NSApp?.currentEvent?.modifierFlags.contains(.shift) == true
                && NSApp?.currentEvent?.keyCode == KeyCode.tab
            selectedIndex = backwards ? items.count - 1 : 0
        }
        needsDisplay = true
        return true
    }

    override func resignFirstResponder() -> Bool {
        needsDisplay = true
        return true
    }

    private enum KeyCode {
        static let tab: UInt16 = 48
        static let down: UInt16 = 125
        static let up: UInt16 = 126
    }

    override func keyDown(with event: NSEvent) {
        let shift = event.modifierFlags.contains(.shift)
        switch event.keyCode {
        case KeyCode.up:
            apply(shift ? .shorter : .earlier, to: selectedIndex ?? 0)
        case KeyCode.down:
            apply(shift ? .longer : .later, to: selectedIndex ?? 0)
        case KeyCode.tab:
            let next = (selectedIndex ?? (shift ? items.count : -1)) + (shift ? -1 : 1)
            if items.indices.contains(next) {
                selectedIndex = next
                announce(next)
            } else if shift {
                window?.selectPreviousKeyView(self)
            } else {
                window?.selectNextKeyView(self)
            }
        default:
            super.keyDown(with: event)
        }
    }

    /// One step for the block at `index`, through the drag's own rules.
    /// Answers whether the block changed: a block already at the edge of the
    /// day, or at its shortest, stays put.
    @discardableResult
    func apply(_ move: KeyMove, to index: Int) -> Bool {
        guard items.indices.contains(index) else { return false }
        selectedIndex = index
        let item = items[index]
        let changed: DayPlan.Item
        switch move {
        case .earlier: changed = DayPlanRules.moved(item, toStart: item.startMinute - Self.keyStep)
        case .later: changed = DayPlanRules.moved(item, toStart: item.startMinute + Self.keyStep)
        case .longer: changed = DayPlanRules.resized(item, toEnd: item.endMinute + Self.keyStep)
        case .shorter: changed = DayPlanRules.resized(item, toEnd: item.endMinute - Self.keyStep)
        }
        guard changed != item else { return false }
        items[index] = changed
        window?.invalidateCursorRects(for: self)
        onChange?(items)
        announce(index)
        return true
    }

    private func announce(_ index: Int) {
        guard items.indices.contains(index) else { return }
        NSAccessibility.post(element: self, notification: .announcementRequested,
                             userInfo: [.announcement: span(of: items[index]), .priority: NSAccessibilityPriorityLevel.high.rawValue])
    }

    // MARK: The focus ring on the selected block

    override var focusRingMaskBounds: NSRect {
        guard let index = selectedIndex, items.indices.contains(index) else { return bounds }
        return rect(for: items[index])
    }

    override func drawFocusRingMask() {
        guard let index = selectedIndex, items.indices.contains(index) else {
            bounds.fill()
            return
        }
        NSBezierPath(roundedRect: rect(for: items[index]), xRadius: 6, yRadius: 6).fill()
    }

    // MARK: VoiceOver

    /// "9:45 AM to 10:30 AM, 45 min".
    func span(of item: DayPlan.Item) -> String {
        "\(DayPlanRules.clock(minute: item.startMinute)) to \(DayPlanRules.clock(minute: item.endMinute)), "
            + DayPlanRules.length(item.minutes)
    }

    override func accessibilityChildren() -> [Any]? {
        if pickElements.count != items.count || meetingElements.isEmpty && !meetingSpans().isEmpty {
            makeElements()
        }
        // Meetings and picks in the order they happen, as the eye reads them.
        let meetingStarts = meetingBlocks().map(\.1)
        let timed = zip(meetingStarts, meetingElements).map { ($0, $1) }
            + zip(items.map(\.startMinute), pickElements).map { ($0, $1) }
        return timed.sorted { $0.0 < $1.0 }.map(\.1)
    }

    private func makeElements() {
        meetingElements = meetingBlocks().map { _ in
            let element = NSAccessibilityElement()
            element.setAccessibilityParent(self)
            element.setAccessibilityRole(.staticText)
            return element
        }
        pickElements = items.indices.map { index in
            let element = NSAccessibilityElement()
            element.setAccessibilityParent(self)
            element.setAccessibilityRole(.button)
            element.setAccessibilityHelp("Up and down arrows move it by 15 minutes. With Shift, they change its length.")
            element.setAccessibilityCustomActions([KeyMove.earlier, .later, .longer, .shorter].map { move in
                NSAccessibilityCustomAction(name: move.actionName) { [weak self] in
                    MainActor.assumeIsolated { self?.apply(move, to: index) ?? false }
                }
            })
            return element
        }
        itemsDidChange()
    }

    /// Called whenever the items change: each element's words and frame
    /// follow its block, and a different number of picks builds them anew.
    func itemsDidChange() {
        guard pickElements.count == items.count else {
            pickElements = []
            meetingElements = []
            return
        }
        for (element, item) in zip(pickElements, items) {
            element.setAccessibilityLabel("\(item.title), \(span(of: item))")
            element.setAccessibilityFrameInParentSpace(rect(for: item))
        }
        for (element, (meeting, start, rect)) in zip(meetingElements, meetingBlocks()) {
            element.setAccessibilityLabel("\(meeting.title), meeting, \(DayPlanRules.clock(minute: start))")
            element.setAccessibilityFrameInParentSpace(rect)
        }
    }

    #if FM_SELFTESTS
    /// The pick elements alone, in item order, for FR5-O-05's check.
    var debugBlockElements: [NSAccessibilityElement] {
        _ = accessibilityChildren()
        return pickElements
    }
    #endif
}
