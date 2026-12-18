// Grand Line - native macOS app.
//
// Phase 3 of the SRE Lead redesign (`fm/grandline-sre-lead-phase3`): what
// the evidence trail paints, read back from a real terminal draw, at 1x (a
// GitHub runner) and at 2x (every dev Mac here). Run by
// `FM_RUN_PAGE_REDESIGNS_TESTS`, so no new window-backed suite.
//
// The headless cases in `SRELeadPerTabSelfTest+Evidence.swift` prove the row
// arithmetic. Only a draw can prove the arithmetic matches where SwiftTerm
// really puts a row, and that a marker row really paints nothing:
//
// - the two marker rows draw no ink, while a decoy row of the same shape
//   (one hex digit short, so not a marker) does;
// - the typed command line still draws;
// - the pin sits on its marker row, and a real click through the window
//   (`NSWindow.sendEvent`, gotcha (20)) reaches it;
// - after Show in terminal, the quote's ink lies inside the focus band and
//   nowhere just outside it.
//
// "Ink" is a pixel far from its own pixel row's commonest colour, so a dim
// or a focus tint behind the text does not read as text.

#if FM_SELFTESTS
import AppKit
import SwiftTerm

enum SRELeadEvidenceWindowChecks {

    static func checkEvidence(_ shell: MainSplitShellController, _ window: NSWindow, _ scratch: URL, _ ok: inout Bool) {
        print("\n-- SRE Lead: the evidence trail paints where the rows are, at 1x and 2x --")
        for scale in [CGFloat(1), 2] {
            checkEvidence(atScale: scale, scratch: scratch, &ok)
        }
    }

    private static let decoy = "SRE_LEAD_START_" + String(repeating: "A", count: 31)

    private static func checkEvidence(atScale scale: CGFloat, scratch: URL, _ ok: inout Bool) {
        let wasLocked = AppLockGate.shared.isLocked
        AppLockGate.shared.setLocked(false)
        let previousAutoReconnect = AppSettings.shared.autoReconnect
        AppSettings.shared.autoReconnect = false
        let dir = scratch.appendingPathComponent("evidence-\(Int(scale))x", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let quote = SRELeadPerTabSelfTest.evidenceQuote
        let reply = "Found it.\n\n```sre-evidence\n# The driver refuses the setting\n[1] \(quote)\n```"
        guard let claude = SRELeadPerTabSelfTest.writeEvidenceClaude(reply: reply, in: dir) else {
            return fail("\(Int(scale))x: could not write the fake claude", &ok)
        }
        SRELead.claudePathOverrideForTests = claude.path
        let window = PageRedesignsSelfTest.probeWindow(width: 1100, height: 640, backingScale: scale)
        window.orderFront(nil)
        let controller = ConsoleController(keyStore: SSHKeyStore(), snippetStore: SnippetStore(), isFirstmateConsole: false)
        defer {
            for id in controller.debugAllTabIDs() {
                controller.debugTearDownSRELead(forTabID: id)
                controller.debugCloseTab(id: id)
            }
            controller.view.removeFromSuperview()
            window.orderOut(nil)
            window.close()
            SRELead.claudePathOverrideForTests = nil
            try? FileManager.default.removeItem(at: dir)
            AppSettings.shared.autoReconnect = previousAutoReconnect
            AppLockGate.shared.setLocked(wasLocked)
        }
        guard let host = window.contentView, window.backingScaleFactor == scale else {
            return fail("fixture: the probe window is not at \(scale)x (\(window.backingScaleFactor))", &ok)
        }
        controller.view.translatesAutoresizingMaskIntoConstraints = true
        controller.view.frame = host.bounds
        host.addSubview(controller.view)
        controller.openSSH(label: "Evidence Test Host", args: ["-o", "ConnectTimeout=1", "-o", "BatchMode=yes", "127.0.0.1"],
                           accentHex: nil, keyID: nil, startupSnippetID: nil)
        controller.viewDidAppear()
        controller.view.layoutSubtreeIfNeeded()
        let label = "\(Int(scale))x"
        guard let tab = controller.debugAllTabIDs().first else { return fail("\(label): no tab", &ok) }
        controller.debugSelectTab(tab)
        controller.debugStartSRELead(forTabID: tab)
        guard SRELeadPerTabSelfTest.waitUntil({ controller.debugSRELeadPhase(forTabID: tab) == .ready }),
              let chat = controller.debugSRELeadChat(forTabID: tab),
              let bridge = controller.debugSRELeadBridge(forTabID: tab),
              let bridgeDir = controller.debugSRELeadBridgeDir(forTabID: tab),
              let view = controller.debugTerminal(forTabID: tab), let terminal = view.terminal else {
            return fail("\(label): SRE Lead never reached .ready", &ok)
        }
        _ = SRELeadPerTabSelfTest.waitUntil(timeout: 5) {
            controller.debugCurrentTerminalOutput()?.contains("[process ended") == true
        }
        view.feed(text: decoy + "\r\n")
        let command = "kubectl logs deploy/payments-api -n payments --previous"
        let output = ["starting payments-api 2.14.0", "", quote, "", "exiting with status 1"]
        let ran = SRELeadPerTabSelfTest.runThroughBridge(command: command, output: output, bridge: bridge,
                                                         bridgeDir: bridgeDir, view: view)
        guard case .success(let run) = ran else {
            if case .failure(let why) = ran { return fail("\(label): \(why.message)", &ok) }
            return
        }
        controller.view.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.15))
        guard let trail = view.evidenceTrail else { return fail("\(label): the terminal has no evidence trail", &ok) }
        trail.refresh()

        let found = TerminalEvidenceAnchors.resolve([run.start, run.end, decoy], in: terminal)
        guard let startRow = found[run.start], let endRow = found[run.end], let decoyRow = found[decoy] else {
            return fail("\(label): the fixture rows were not found: \(found)", &ok)
        }
        let geometry = TerminalEvidenceTrail.geometry(of: view, terminal: terminal)
        guard let startRect = geometry.rect(for: startRow..<(startRow + 1)),
              let endRect = geometry.rect(for: endRow..<(endRow + 1)),
              let decoyRect = geometry.rect(for: decoyRow..<(decoyRow + 1)),
              let commandRect = geometry.rect(for: (startRow - 1)..<startRow),
              let pin = trail.debugPinFrames[1] else {
            return fail("\(label): a fixture row is off screen, or the pin is missing", &ok)
        }
        guard let rep = capture(view) else { return fail("\(label): the terminal did not render", &ok) }
        let textX = (pin.maxX + 4)..<(view.bounds.width * 0.6)
        // The fixture's own discriminating power first.
        guard inkRows(rep, view: view, rect: decoyRect, x: textX) > 0, inkRows(rep, view: view, rect: commandRect, x: textX) > 0
        else { return fail("\(label): fixture - the decoy or the typed command draws no ink, so a blank marker row proves nothing", &ok) }
        check(inkRows(rep, view: view, rect: startRect, x: textX) == 0,
              "\(label): the start marker row draws ink - the marker is visible", &ok)
        check(inkRows(rep, view: view, rect: endRect, x: 0..<(view.bounds.width * 0.6)) == 0,
              "\(label): the end marker row draws ink - the marker is visible", &ok)

        // The pin sits on its own (blank) marker row.
        check(pin.minY >= startRect.minY - 0.5 && pin.maxY <= startRect.maxY + 0.5,
              "\(label): the pin \(pin) is not inside its marker row \(startRect)", &ok)
        check(inkRows(rep, view: view, rect: startRect, x: pin.minX..<pin.maxX) > 0,
              "\(label): the pin draws nothing", &ok)

        // The answer, then a real click on the pin through the window.
        controller.debugAskSRELead(forTabID: tab, question: "Why is payments-api down?")
        guard SRELeadPerTabSelfTest.waitUntil({ chat.debugEvidenceViews.count == 1 }),
              let row = chat.debugEvidenceViews.first else {
            return fail("\(label): the answer rendered no citation row", &ok)
        }
        controller.view.layoutSubtreeIfNeeded()
        trail.refresh()
        if let pinNow = trail.debugPinFrames[1] {
            let point = view.convert(NSPoint(x: pinNow.midX, y: pinNow.midY), to: nil)
            for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                if let event = NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: 0,
                                                  windowNumber: window.windowNumber, context: nil, eventNumber: 0,
                                                  clickCount: 1, pressure: type == .leftMouseDown ? 1 : 0) {
                    window.sendEvent(event)
                }
            }
            check(row.isRevealed, "\(label): a real click on the pin did not reach it", &ok)
        } else {
            fail("\(label): the pin went away when the answer arrived", &ok)
        }

        // Show in terminal: the quote's ink lies in the focus band.
        row.showButton.performClick(nil)
        controller.view.layoutSubtreeIfNeeded()
        guard let focus = trail.debugPaint.focus, let shown = capture(view) else {
            return fail("\(label): Show in terminal painted no focus band", &ok)
        }
        let cell = geometry.cellHeight
        // The fixture leaves one blank row either side of the quote, so the
        // band plus one row each way must hold the quote's ink and no other.
        let around = NSRect(x: focus.minX, y: focus.minY - cell, width: focus.width, height: focus.height + cell * 2)
        let pixel = 1 / scale
        let inside = inkRows(shown, view: view, rect: focus.insetBy(dx: 0, dy: -pixel), x: textX)
        let total = inkRows(shown, view: view, rect: around, x: textX)
        check(inside > 0, "\(label): the focus band \(focus) holds no ink - it is not on the quote's row", &ok)
        check(inside == total, "\(label): \(total - inside) rows of ink sit just outside the focus band \(focus)", &ok)
        if let scroller = view.subviews.first(where: { $0 is NSScroller && !$0.isHidden }) {
            check(focus.maxX <= scroller.frame.minX + 0.5,
                  "\(label): the band \(focus) paints over the scroller's track at \(scroller.frame.minX)", &ok)
        }
        row.backButton.performClick(nil)
    }

    // MARK: Pixels

    private static func capture(_ view: NSView) -> NSBitmapImageRep? {
        var result: NSBitmapImageRep?
        autoreleasepool {
            if let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) {
                view.cacheDisplay(in: view.bounds, to: rep)
                result = rep
            }
        }
        return result
    }

    /// How many pixel rows inside `rect` (view points, unflipped) carry ink:
    /// a pixel far from that pixel row's commonest colour, in the rep's raw
    /// components (AGENTS.md: never convert a sample).
    private static func inkRows(_ rep: NSBitmapImageRep, view: NSView, rect: NSRect, x: Range<CGFloat>) -> Int {
        let sx = CGFloat(rep.pixelsWide) / view.bounds.width
        let sy = CGFloat(rep.pixelsHigh) / view.bounds.height
        let flipped = view.isFlipped
        let top = flipped ? rect.minY : view.bounds.height - rect.maxY
        let firstRow = max(0, Int((top * sy).rounded()))
        let lastRow = min(rep.pixelsHigh, Int(((top + rect.height) * sy).rounded()))
        let firstColumn = max(0, Int((x.lowerBound * sx).rounded()))
        let lastColumn = min(rep.pixelsWide, Int((x.upperBound * sx).rounded()))
        guard firstRow < lastRow, firstColumn < lastColumn else { return 0 }
        var count = 0
        for py in firstRow..<lastRow {
            var tally: [UInt32: Int] = [:]
            var samples: [(CGFloat, CGFloat, CGFloat)] = []
            samples.reserveCapacity(lastColumn - firstColumn)
            for px in firstColumn..<lastColumn {
                guard let c = rep.colorAt(x: px, y: py) else { continue }
                let rgb = (c.redComponent, c.greenComponent, c.blueComponent)
                samples.append(rgb)
                let key = UInt32(rgb.0 * 255) << 16 | UInt32(rgb.1 * 255) << 8 | UInt32(rgb.2 * 255)
                tally[key, default: 0] += 1
            }
            guard let mode = tally.max(by: { $0.value < $1.value })?.key else { continue }
            let base = (CGFloat(mode >> 16 & 0xFF) / 255, CGFloat(mode >> 8 & 0xFF) / 255, CGFloat(mode & 0xFF) / 255)
            let inked = samples.contains { abs($0.0 - base.0) + abs($0.1 - base.1) + abs($0.2 - base.2) > 0.25 }
            if inked { count += 1 }
        }
        return count
    }
}
#endif
