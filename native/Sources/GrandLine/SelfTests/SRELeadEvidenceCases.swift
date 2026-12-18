// Grand Line - native macOS app.
//
// Phase 3 of the SRE Lead redesign (`fm/grandline-sre-lead-phase3`): the
// evidence trail's headless cases, run as part of
// `FM_RUN_SRE_LEAD_MARKDOWN_TESTS` (CI's blocking lane). Everything here is a
// pure function or a real SwiftTerm `Terminal` with no view: the citation
// grammar, the quote check, the store's caps, what a row says, the marker
// hiding, finding an anchor again after trimming and a reflow, and the
// overlay's row arithmetic.

#if FM_SELFTESTS
import AppKit
import SwiftTerm

extension SRELeadMarkdownSelfTest {

    static let evidenceCases: [(String, () -> String?)] = [
        ("citationsParseIntoClaimsAndQuotes", test_citationsParseIntoClaimsAndQuotes),
        ("quotesAreCheckedAgainstWhatTheCommandPrinted", test_quotesAreCheckedAgainstWhatTheCommandPrinted),
        ("theStoreKeepsItsCapsAndDropsTheOldestFirst", test_theStoreKeepsItsCapsAndDropsTheOldestFirst),
        ("onlyAFoundQuoteReadsAsGoodNews", test_onlyAFoundQuoteReadsAsGoodNews),
        ("markerRowsAreHiddenAndTheWrapperFaded", test_markerRowsAreHiddenAndTheWrapperFaded),
        ("theHighlighterHidesMarkersOnceAskedAndKeepsKeywordsOff", test_theHighlighterHidesMarkers),
        ("anchorsAreFoundAgainAfterAReflowAndLostAfterTrimming", test_anchorsSurviveReflowNotTrimming),
        ("theOverlayMapsRowsToTheRightRectangles", test_theOverlayMapsRowsToTheRightRectangles),
        ("theExcerptKeepsTheChosenContext", test_theExcerptKeepsTheChosenContext),
        ("thePersonasEvidenceExampleParsesAndCites", test_thePersonasEvidenceExampleParsesAndCites),
    ]

    // MARK: Parsing

    private static func test_citationsParseIntoClaimsAndQuotes() -> String? {
        let block = """
        # payments-api crash-loops on sslmode=prefer
        [2] FATAL: unsupported sslmode "prefer"
          [12]   `Back-off restarting failed container`
        # A claim with nothing cited
        just prose, ignored
        # The upgrade moved the driver
        [3] "pg-driver 9.0.2"
        [0] not a number SRE Lead issues
        [x] not a number at all
        [4]
        """
        let claims = SRELeadEvidence.claims(in: block)
        guard claims.count == 2 else { return "want 2 claims (the uncited one dropped), got \(claims)" }
        guard claims[0].text == "payments-api crash-loops on sslmode=prefer",
              claims[0].citations == [SRELeadCitation(number: 2, quote: "FATAL: unsupported sslmode \"prefer\""),
                                      SRELeadCitation(number: 12, quote: "Back-off restarting failed container")]
        else { return "first claim parsed as \(claims[0])" }
        guard claims[1].citations == [SRELeadCitation(number: 3, quote: "pg-driver 9.0.2")] else {
            return "the second claim kept a bad citation or lost its unwrapped quote: \(claims[1])"
        }
        return nil
    }

    // MARK: Checking

    private static func store(_ outputs: [(command: String, output: String)]) -> SRELeadEvidenceStore {
        let store = SRELeadEvidenceStore()
        for (index, item) in outputs.enumerated() {
            store.record(command: item.command, output: item.output,
                         startMarker: "SRE_LEAD_START_\(index)", endMarker: "SRE_LEAD_END_\(index)")
        }
        return store
    }

    private static func test_quotesAreCheckedAgainstWhatTheCommandPrinted() -> String? {
        let output = """
        NAME                READY   STATUS             RESTARTS
        payments-api-7c9    0/1     CrashLoopBackOff   14
        FATAL: unsupported sslmode "prefer" (pg-driver 9.0.2 removed it in favour of sslmode=requi
        re)
        """
        let kept = store([("kubectl get pods -n payments", output)])
        let cases: [(SRELeadCitation, SRELeadQuoteCheck)] = [
            (SRELeadCitation(number: 1, quote: "payments-api-7c9 0/1 CrashLoopBackOff"), .found(line: 1, span: 1)),
            (SRELeadCitation(number: 1, quote: "FATAL: unsupported sslmode \"prefer\""), .found(line: 2, span: 1)),
            // The terminal wrapped this line, so it spans two rows.
            (SRELeadCitation(number: 1, quote: "in favour of sslmode=require)"), .found(line: 2, span: 2)),
            (SRELeadCitation(number: 1, quote: "crashloopbackoff"), .notFound),
            (SRELeadCitation(number: 1, quote: "OOMKilled by the kernel"), .notFound),
            (SRELeadCitation(number: 1, quote: "14"), .tooShort),
            (SRELeadCitation(number: 2, quote: "anything at all"), .unknownCommand),
        ]
        for (citation, want) in cases {
            let got = SRELeadEvidence.check(citation, in: kept)
            guard got == want else { return "\"\(citation.quote)\" in [\(citation.number)] checked as \(got), want \(want)" }
        }
        guard SRELeadEvidence.check(SRELeadCitation(number: 1, quote: "abcd"), in: nil) == .unknownCommand else {
            return "a conversation with no store still found a command"
        }
        return nil
    }

    private static func test_theStoreKeepsItsCapsAndDropsTheOldestFirst() -> String? {
        let long = (1...500).map { "row \($0)" }.joined(separator: "\n")
        let capped = SRELeadEvidenceStore.capped(long)
        guard capped.lines.count == SRELeadEvidenceStore.lineCap, capped.truncated, capped.lines.first == "row 1" else {
            return "a 500-row output kept \(capped.lines.count) rows, truncated \(capped.truncated)"
        }
        let wide = String(repeating: "x", count: SRELeadEvidenceStore.byteCap * 2)
        let bytes = SRELeadEvidenceStore.capped("header\n" + wide)
        let kept = bytes.lines.reduce(0) { $0 + $1.utf8.count + 1 }
        guard bytes.truncated, kept <= SRELeadEvidenceStore.byteCap, bytes.lines.count == 2 else {
            return "a 128KB line kept \(kept) bytes in \(bytes.lines.count) rows, truncated \(bytes.truncated)"
        }
        guard !SRELeadEvidenceStore.capped("a\nb").truncated else { return "a small output read as truncated" }

        let truncatedStore = store([("kubectl logs x", long)])
        guard SRELeadEvidence.check(SRELeadCitation(number: 1, quote: "row 499"), in: truncatedStore)
                == .notInKeptPart else { return "a quote past the kept rows read as not found rather than unknown" }

        // Forty commands of ~64KB each is ~2.5MB: the oldest go, the newest stay.
        let big = (1...300).map { _ in String(repeating: "y", count: 200) }.joined(separator: "\n")
        let many = SRELeadEvidenceStore()
        for index in 1...40 {
            let number = many.record(command: "kubectl get pods \(index)", output: big,
                                     startMarker: "S\(index)", endMarker: "E\(index)")
            guard number == index else { return "command \(index) was numbered \(number)" }
        }
        guard many.totalBytes <= SRELeadEvidenceStore.totalByteCap else { return "the store holds \(many.totalBytes) bytes" }
        guard case .kept = many.lookup(40), case .dropped = many.lookup(1), case .unknown = many.lookup(41) else {
            return "after eviction: 40 \(many.lookup(40)), 1 \(many.lookup(1)), 41 \(many.lookup(41))"
        }
        guard many.records.map(\.number) == Array(many.records.first!.number...40) else {
            return "eviction was not oldest-first: \(many.records.map(\.number))"
        }
        guard SRELeadEvidence.check(SRELeadCitation(number: 1, quote: "yyyy"), in: many) == .dropped else {
            return "a dropped command's quote did not say so"
        }
        // The newest is kept even when it alone is over the cap.
        let huge = SRELeadEvidenceStore()
        huge.record(command: "a", output: big, startMarker: "S", endMarker: "E")
        guard huge.records.count == 1 else { return "the only command was dropped" }
        return nil
    }

    private static func test_onlyAFoundQuoteReadsAsGoodNews() -> String? {
        let all: [SRELeadQuoteCheck] = [.found(line: 0, span: 1), .notFound, .notInKeptPart, .tooShort, .dropped,
                                        .unknownCommand]
        for check in all {
            let status = SRELeadEvidence.status(for: check, number: 2)
            guard (status.tint == .good) == check.isFound else {
                return "\(check) is tinted \(status.tint) - only a found quote may read as good"
            }
            guard status.text.contains("[2]") || check == .tooShort else { return "\(check) does not name the command" }
        }
        guard SRELeadEvidence.status(for: .notFound, number: 2).tint == .critical,
              SRELeadEvidence.status(for: .unknownCommand, number: 2).tint == .critical else {
            return "an invented quote or command is not marked critical"
        }
        guard !SRELeadEvidence.canShow(.dropped), !SRELeadEvidence.canShow(.unknownCommand),
              SRELeadEvidence.canShow(.notFound) else { return "Show in terminal is offered for the wrong states" }
        return nil
    }

    // MARK: Markers

    private static let markerID = "0123456789ABCDEF0123456789ABCDEF"

    private static func test_markerRowsAreHiddenAndTheWrapperFaded() -> String? {
        let start = SRELeadMarkerText.startPrefix + markerID
        let end = SRELeadMarkerText.endPrefix + markerID
        let row = Array((start + "                ").utf16)
        let hidden = SRELeadMarkerText.ranges(in: row)
        guard hidden.hidden == [0..<start.utf16.count], hidden.faded.isEmpty else {
            return "a marker row hid \(hidden.hidden) and faded \(hidden.faded)"
        }
        let typed = "$ echo \(start); kubectl get pods -n payments; echo \(end)"
        let ranges = SRELeadMarkerText.ranges(in: Array(typed.utf16))
        let faded = ranges.faded.map { String(typed.utf16[typed.utf16.index(typed.utf16.startIndex, offsetBy: $0.lowerBound)..<typed.utf16.index(typed.utf16.startIndex, offsetBy: $0.upperBound)]) ?? "" }
        guard ranges.hidden.isEmpty, faded == ["echo \(start); ", "; echo \(end)"] else {
            return "the typed line faded \(faded)"
        }
        for plain in ["kubectl get pods", "SRE_LEAD_START_123", "echo SRE_LEAD_START_\(markerID)x; ls", ""] {
            let found = SRELeadMarkerText.ranges(in: Array(plain.utf16))
            guard found.hidden.isEmpty, plain.hasPrefix("echo") || found.faded.isEmpty else {
                return "\"\(plain)\" was treated as a marker: \(found)"
            }
        }
        guard SRELeadMarkerText.isMarker("  \(end) "), !SRELeadMarkerText.isMarker("x\(end)") else {
            return "isMarker disagrees with the bridge's marker shape"
        }
        return nil
    }

    private static func test_theHighlighterHidesMarkers() -> String? {
        let theme = HelmTheme.dark
        var settings = KeywordHighlightSettings()
        settings.enabled = false
        let highlighter = TerminalKeywordHighlighter(settings: settings, theme: theme)
        guard !highlighter.highlightsEnabled else { return "the highlighter was on before SRE Lead asked" }
        let versionBefore = highlighter.highlightVersion
        highlighter.hideSRELeadMarkers()
        guard highlighter.highlightsEnabled, highlighter.highlightVersion != versionBefore else {
            return "hiding markers did not turn the hook on or repaint the cached rows"
        }
        let start = SRELeadMarkerText.startPrefix + markerID
        let marks = highlighter.highlights(forRow: Array((start + "   ").utf16))
        let background = TerminalKeywordHighlighter.terminalBackground(theme)
        guard marks.count == 1, marks[0].range == 0..<start.utf16.count,
              HelmContrast.components(marks[0].color) == HelmContrast.components(background) else {
            return "the marker row was painted \(marks) rather than in the terminal's background"
        }
        guard highlighter.highlights(forRow: Array("error: connection refused".utf16)).isEmpty else {
            return "keywords switched off in Settings came back once the markers were hidden"
        }
        let faded = highlighter.debugMarkerColors.faded
        guard HelmContrast.ratio(faded, background) > 1.2,
              HelmContrast.ratio(faded, background) < HelmContrast.ratio(HelmTheme.nsColor(theme.foregroundHex), background)
        else { return "the faded wrapper is invisible or as loud as the command" }
        return nil
    }

    // MARK: Anchors

    private static func feed(_ terminal: Terminal, _ lines: [String]) {
        terminal.feed(text: lines.joined(separator: "\r\n") + "\r\n")
    }

    private static func test_anchorsSurviveReflowNotTrimming() -> String? {
        // Wide enough that the typed line (about 140 columns) sits on one row.
        let terminal = TerminalResizeReflowSelfTest.makeTerminal(cols: 150, rows: 10, scrollback: 200)
        let start = SRELeadMarkerText.startPrefix + markerID
        let end = SRELeadMarkerText.endPrefix + markerID
        // 192 columns, so it wraps at 150: 113 dashes on its first row, 37 on its second.
        let wide = "FATAL: unsupported sslmode \"prefer\" " + String(repeating: "-", count: 150) + " tail"
        feed(terminal, (1...20).map { "earlier line \($0)" })
        feed(terminal, ["$ echo \(start); kubectl logs deploy/payments-api; echo \(end)", start,
                        "starting payments-api 2.14.0", wide, "exiting", end, "$"])
        let found = TerminalEvidenceAnchors.resolve([start, end], in: terminal)
        guard let startRow = found[start], let endRow = found[end], startRow < endRow else {
            return "the markers were not found: \(found)"
        }
        guard TerminalEvidenceAnchors.text(terminal, row: startRow - 1)?.contains("kubectl logs") == true,
              TerminalEvidenceAnchors.commandRow(above: startRow, marker: start, in: terminal) == startRow - 1 else {
            return "the typed command line was not found above the start marker"
        }
        guard let quote = TerminalEvidenceAnchors.locate(quote: "unsupported sslmode \"prefer\"", in: terminal,
                                                         between: startRow, and: endRow),
              quote == (startRow + 2)..<(startRow + 3) else { return "the quote was not located inside the command" }
        // 120 dashes are in neither row alone, only across the wrap.
        let acrossQuote = String(repeating: "-", count: 120) + " tail"
        guard let across = TerminalEvidenceAnchors.locate(quote: acrossQuote, in: terminal, between: startRow, and: endRow),
              across == (startRow + 2)..<(startRow + 4) else { return "a quote across the wrap was not found over two rows" }
        guard TerminalEvidenceAnchors.locate(quote: "not printed", in: terminal, between: startRow, and: endRow) == nil
        else { return "a quote that is not there was located" }

        // A reflow renumbers rows (the wide line takes three at 80); the text
        // finds them again.
        terminal.resize(cols: 80, rows: 10)
        let reflowed = TerminalEvidenceAnchors.resolve([start, end], in: terminal)
        guard let newStart = reflowed[start], let newEnd = reflowed[end], newEnd - newStart > endRow - startRow else {
            return "after a reflow to 80 columns the markers were \(reflowed), before \(startRow)..\(endRow)"
        }
        guard TerminalEvidenceAnchors.holds(start, at: newStart, in: terminal),
              !TerminalEvidenceAnchors.holds(start, at: newStart + 1, in: terminal) else {
            return "holds(_:at:) does not tell the marker row from its neighbour"
        }

        // Enough output to push the command out of a 200-row history.
        feed(terminal, (1...400).map { "later line \($0)" })
        guard TerminalEvidenceAnchors.resolve([start, end], in: terminal).isEmpty else {
            return "markers trimmed out of the history were still found"
        }
        guard terminal.buffer.totalLinesTrimmed > 0 else { return "the fixture never trimmed - the check is vacuous" }

        // The alternate screen is not the history.
        terminal.feed(text: "\u{1b}[?1049h")
        guard TerminalEvidenceAnchors.rows(of: terminal) == nil else { return "the alternate screen read as history" }
        terminal.feed(text: "\u{1b}[?1049l")
        return nil
    }

    private static func test_theOverlayMapsRowsToTheRightRectangles() -> String? {
        // A fractional cell height, as real fonts give, at two window heights.
        for (cell, height) in [(CGFloat(15.234375), CGFloat(400)), (CGFloat(17), CGFloat(393.5))] {
            let geometry = TerminalEvidenceGeometry(cellHeight: cell, boundsHeight: height, width: 500,
                                                    firstVisibleRow: 100, visibleRows: Int(height / cell))
            guard let top = geometry.rect(for: 100..<101),
                  abs(top.maxY - height) < 0.001, abs(top.height - cell) < 0.001 else {
                return "the first visible row is not against the top edge at \(cell)pt cells"
            }
            guard let third = geometry.rect(for: 102..<104), abs(third.maxY - (height - 2 * cell)) < 0.001,
                  abs(third.height - 2 * cell) < 0.001 else { return "rows 102-103 landed at \(String(describing: geometry.rect(for: 102..<104)))" }
            guard geometry.rect(for: 0..<100) == nil, geometry.rect(for: 1000..<1001) == nil else {
                return "an off-screen row produced a rectangle"
            }
            // Clipped to the screen.
            guard let clipped = geometry.rect(for: 90..<102), abs(clipped.height - 2 * cell) < 0.001 else {
                return "a run starting above the screen was not clipped"
            }
            let paint = geometry.layout(band: 103..<106, focus: 104..<105)
            guard paint.dim.count == 2, let focus = paint.focus, abs(focus.maxY - (height - 4 * cell)) < 0.001 else {
                return "the dim and focus layout is \(paint)"
            }
            // A band that starts above the screen or ends below it, or misses
            // it entirely, must not trap and must dim only what is on screen.
            let tall = geometry.layout(band: 50..<103, focus: 99..<100)
            guard tall.dim.count == 1, tall.focus == nil else { return "a band from above the screen painted \(tall)" }
            let below = geometry.layout(band: 2000..<2010, focus: 2005..<2006)
            guard below.dim.count == 1, abs(below.dim[0].height - CGFloat(geometry.visibleRows) * cell) < 0.001 else {
                return "a band below the screen did not dim the whole screen: \(below)"
            }
            let covered = paint.dim.reduce(0) { $0 + $1.height } + 3 * cell
            guard abs(covered - CGFloat(geometry.visibleRows) * cell) < 0.001 else {
                return "dimmed plus bright rows cover \(covered)pt of \(CGFloat(geometry.visibleRows) * cell)"
            }
        }
        let band = TerminalEvidenceAnchors.band(command: 50..<70, focus: 60..<61, context: 5)
        guard band == 55..<66 else { return "a 5-line band around row 60 is \(band)" }
        guard TerminalEvidenceAnchors.band(command: 50..<70, focus: 60..<61, context: 50) == 50..<70 else {
            return "a 50-line band was not clipped to the command's own rows"
        }
        return nil
    }

    private static func test_theExcerptKeepsTheChosenContext() -> String? {
        guard SRELeadEvidence.excerptRange(lineCount: 100, focus: (50, 1), context: 5) == 45..<56,
              SRELeadEvidence.excerptRange(lineCount: 100, focus: (2, 2), context: 5) == 0..<9,
              SRELeadEvidence.excerptRange(lineCount: 100, focus: (98, 1), context: 15) == 83..<100,
              SRELeadEvidence.excerptRange(lineCount: 100, focus: nil, context: 5) == 0..<11,
              SRELeadEvidence.excerptRange(lineCount: 0, focus: nil, context: 5) == 0..<0 else {
            return "the excerpt ranges are wrong"
        }
        guard SRELeadEvidenceContext.allCases.map(\.rawValue) == [5, 15, 50] else { return "the context choices moved" }
        return nil
    }

    private static func test_thePersonasEvidenceExampleParsesAndCites() -> String? {
        let fence = "```" + SRELeadEvidence.blockLanguage
        guard let start = SRELead.persona.range(of: fence) else { return "the persona has no sre-evidence example" }
        guard let close = SRELead.persona.range(of: "```", range: start.upperBound..<SRELead.persona.endIndex) else {
            return "the persona's example fence is never closed"
        }
        let blocks = SRELeadMarkdown.parse(String(SRELead.persona[start.lowerBound..<close.upperBound]))
        guard blocks.count == 1, case .codeBlock(let code, let language) = blocks[0],
              language == SRELeadEvidence.blockLanguage else { return "the example did not parse as one evidence block" }
        let claims = SRELeadEvidence.claims(in: code)
        guard claims.count == 2, claims.allSatisfy({ !$0.citations.isEmpty && !$0.text.isEmpty }) else {
            return "the persona's example teaches \(claims)"
        }
        guard SRELead.persona.contains("cite_as"), SRELeadEvidence.minimumQuoteLength <= claims[1].citations[0].quote.count
        else { return "the persona does not name cite_as, or its example quote is too short to check" }
        return nil
    }
}
#endif
