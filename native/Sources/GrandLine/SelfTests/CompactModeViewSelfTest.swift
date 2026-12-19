// Grand Line - native macOS app.
//
// F22's **window-backed** half: the real `CompactModePopoverController`
// mounted in a real `NSWindow`, laid out at its real 330pt, with its tabs
// clicked, its capture line submitted and its colours read back out of a real
// render.
//
// **This suite is in `NEEDS_SESSION`**, and per AGENTS.md that classification
// is operative rather than decorative. What is here needs a window: a
// `HelmSegmentedTabs` pill's real click path, whether exactly one of four
// panes is actually laid out, whether the card really holds one fixed size
// across all four tabs, and whether an overdue row's checkbox is painted a
// different colour from a later one. Everything that is a *rule* - the
// policy, the chord, the derivation - is `CompactModeSelfTest` and guards
// CI's blocking lane.
//
// ## The two cases this file exists for
//
//   * `checkExactlyOnePaneIsEverLaidOut`. All four tabs are arranged
//     subviews from the start and exactly one is unhidden, which is the
//     mechanism AGENTS.md gotcha (11) names as the *one* exception to "a
//     hidden view still participates in layout". If that ever regresses to
//     four plain hidden `NSView`s, all four tabs' content stacks up inside
//     the body region at once and nothing else in the app would notice.
//   * `checkThePopoverIsOneFixedSizeOnEveryTab`. The card used to report the
//     active tab's own fitting height, so it changed shape under the
//     captain's hand on every tab switch. See `docs/history/40-menu-bar-mode.md`.
//   * `checkTheEmbeddedPanesAreTheRealControllers`. The Vault and Crew tabs
//     host `PoneglyphMenuBarPopoverController` and
//     `StrawHatMenuBarPopoverController` themselves - the whole point of the
//     reviewed mockup's four tabs - and a future "simplification" into
//     lookalike panes would pass every other check in both suites.
//
// MB-1's hero head (Helm 10.4.0) adds the `checkTheHead...` cases: the head's
// words per tab and the Today ring, the tabs in the hero's ink with ← → and
// their radio roles, the Today pane without its own header (the Tasks item
// keeps it, `TasksMenuBarSelfTest`), the head's contrast on every palette,
// the lock state, and no width floor (gotcha (13)). The last check of the
// run asserts that no window this process opened is on a display.
//
// Vegapunk's Phase 6 adds `checkTheCrewTabListsWhatIsWaitingOnYou`: Waiting
// on you, cut short, above the crew pane. It is only on the Crew tab, it asks
// the desk to read only while it is on screen, a failed read counts "?", and
// a real click on a row opens the page on that row and closes the popover.
// `checkTheMenuBarCountFollowsTheDesk` drives the count on the merged item
// through the controller's own observers: the lock, the screens, the sidebar
// and the switch each reach the title and the desk's demand.
//
// Hermeticity: the suite changes the theme, so it saves and restores
// `ThemeManager.shared.theme` (AGENTS.md's most-repeated operational lesson,
// and `Phase3PolishSelfTest.checkSuitesRestoreTheTheme` fails the run without
// the capture). It builds no store - every pane is handed a snapshot.
//
// `FM_RUN_COMPACT_MODE_VIEW_TESTS=1 .build/debug/GrandLine`.

// GL-27: compiled into debug builds only. Do not remove this guard -
// `Phase3PolishSelfTest` asserts that every file in this directory carries it.
#if FM_SELFTESTS

import AppKit
import Foundation

enum CompactModeViewSelfTest {

    /// `NSApplication.shared`, never `NSApp`.
    ///
    /// AGENTS.md's own trap, hit while writing this file: `NSApp` is nil in a
    /// headless suite *and* is an implicitly-unwrapped `NSApplication!`, so
    /// touching it crashes rather than failing - which reads as a broken
    /// suite rather than a broken assertion. `NSApplication.shared` is what
    /// brings the instance into existence, which is why every other
    /// window-backed suite here spells it that way.
    private static func prepareApp() {
        NSApplication.shared.setActivationPolicy(.accessory)
    }

    private static let todayFixture = CompactTodayDigest(
        rows: [
            CompactTaskRow(id: "overdue", title: "Renew wildcard TLS certificate",
                           detail: "overdue \u{00B7} 16 Sep", urgency: .overdue),
            CompactTaskRow(id: "today", title: "Rotate the prod bastion SSH keys",
                           detail: "due today \u{00B7} High", urgency: .today),
            CompactTaskRow(id: "later", title: "Review OTel collector Helm values",
                           detail: "tomorrow", urgency: .later),
        ],
        overdueCount: 1,
        focusChip: "17:24 focus",
        followUpChip: "2 follow-ups")

    /// The Today tab's Bridge shape: a late Now card, an overdue row, a row
    /// due today, a follow-up and one due later, and a backlog with one row
    /// still to claim and one already claimed.
    private static let bridgeFixture = TasksBridgeDigest(
        dateText: "Mon 26 Oct",
        progress: .init(done: 2, total: 6),
        streakDays: 4,
        now: .init(id: "now", title: "Rotate the staging certificate",
                   whenText: "11:00 \u{00B7} 25m late", isLate: true,
                   checklistText: "3 of 5 checked", detail: "3 of 5 checked \u{00B7} Infra"),
        nothingDueCaption: TasksBridge.nothingScheduledCaption,
        upNext: [
            .init(id: "overdue", kind: .task, timeText: "16 Sep", title: "Renew wildcard TLS certificate",
                  detail: "Overdue", urgency: .overdue),
            .init(id: "today", kind: .task, timeText: "13:00", title: "Rotate the prod bastion SSH keys",
                  detail: "Ops \u{00B7} High", urgency: .today),
            .init(id: "vendor", kind: .followUp, timeText: "15:30", title: "Vendor SSO ticket",
                  detail: "Follow-up", urgency: .today),
            .init(id: "later", kind: .task, timeText: "Tmrw", title: "Review OTel collector Helm values",
                  detail: "", urgency: .later),
        ],
        backlog: [
            .init(id: "b1", title: "Clean up stale kube contexts", detail: "No due date", isClaimed: false),
            .init(id: "b2", title: "Migrate the docs site", detail: "No due date", isClaimed: true),
        ],
        focusChip: "17:24 focus",
        followUpChip: "2 follow-ups")

    private static let notesFixture = [
        CompactNoteRow(id: "n1", title: "Ask about the invoice fee", detail: "call the bank",
                       color: .yellow),
        CompactNoteRow(id: "n2", title: "Trip", detail: "2 of 3 done", color: .pink),
    ]

    static func run() -> Bool {
        var ok = true
        func check(_ condition: Bool, _ message: String) {
            SelfTestAssertions.record(condition, message, &ok)
        }

        prepareApp()
        // Saved and restored around the whole run - persisting a theme
        // selection is correct behaviour for the app, so the fix belongs at
        // the test rather than at the write site.
        let savedTheme = ThemeManager.shared.theme
        defer { ThemeManager.shared.setTheme(savedTheme) }

        checkTheChromeIsTheMockupsChrome(check)
        checkExactlyOnePaneIsEverLaidOut(check)
        checkClickingATabReallySwitchesIt(check)
        checkTheEmbeddedPanesAreTheRealControllers(check)
        checkTheCaptureLineOnlyExistsWhereItCanWrite(check)
        checkAFiledCaptureClearsAndARefusalDoesNot(check)
        checkThePopoverIsOneFixedSizeOnEveryTab(check)
        checkTheChromeDoesNotMoveBetweenTabs(check)
        checkATallTabScrollsRatherThanGrows(check)
        checkUrgencyIsPaintedNotJustStated(check)
        checkTheChipsClearTheContrastFloor(check)
        checkEmptyStatesAppearRatherThanBlankRows(check)
        checkClickingARowReachesTheStore(check)
        checkTheSettingsCardCarriesAllThreeToggles(check)
        checkTheModeTransitionDoesTheFourThings(check)
        checkTheWindowIsHiddenOnlyOnTheWayIn(check)
        checkAWindowIsHiddenWhenTheModeIsAlreadyOnAtLaunch(check)
        checkTheMainWindowIsNotReleasedWhenClosed(check)
        checkLeavingTheModeTurnsItOff(check)
        checkTheLockRefusesThePopover(check)
        checkLockedShowsAnUnlockFormInsteadOfTabs(check)
        checkIconClickedShowsTheLockFormRatherThanRefusing(check)
        checkTheHeadFollowsTheTab(check)
        checkTheHeadTabsKeepTheirKeysAndRoles(check)
        checkTheTodayPaneLeavesItsHeaderToTheHead(check)
        checkTheHeadClearsTheFloorOnEveryPalette(check)
        checkTheHeadHoldsNoWidthFloor(check)
        checkTheCrewTabListsWhatIsWaitingOnYou(check)
        checkTheMenuBarCountFollowsTheDesk(check)
        checkNothingThisSuiteOpenedIsOnADisplay(check)

        print(ok ? "CompactModeViewSelfTest: OK" : "CompactModeViewSelfTest: FAILURES")
        return ok
    }

    // MARK: Harness

    /// One popover content controller, in a real window, laid out at its own
    /// 330pt.
    ///
    /// `autoreleasepool` is mandatory around AppKit construct/teardown in a
    /// headless suite - nothing turns the run loop, so removed views are never
    /// drained and a healthy view reads as a leak.
    private static func mounted(theme: HelmTheme? = nil,
                                filer: CaptureFiler = .unwired,
                                backingScale: CGFloat? = nil,
                                body: (CompactModePopoverController, NSWindow) -> Void) {
        autoreleasepool {
            if let theme { ThemeManager.shared.setTheme(theme) }
            let current = ThemeManager.shared.theme
            let controller = CompactModePopoverController()
            controller.todayProvider = { todayFixture }
            controller.bridgeProvider = { bridgeFixture }
            controller.notesProvider = { notesFixture }
            controller.noteCountProvider = { notesFixture.count }
            controller.vaultCodesProvider = { [] }
            controller.vaultUnlockedProvider = { false }
            controller.captureFiler = filer

            // `OffScreenProbe.window(...)`, never a hand-rolled `NSWindow` - a
            // hand-rolled one is *not* off-screen whatever origin it is given,
            // and these were caught live on the captain's own display.
            let window = OffScreenProbe.window(width: CompactModePopoverController.width + 40,
                                               height: 620, backingScale: backingScale)
            window.contentViewController = controller
            controller.applyTheme(current)
            controller.prepareToShow()
            controller.view.layoutSubtreeIfNeeded()
            body(controller, window)
            window.contentViewController = nil
            window.close()
        }
    }

    private static func lightTheme() -> HelmTheme {
        HelmTheme.allThemes.first { $0.mode == .light } ?? ThemeManager.shared.theme
    }

    private static func darkTheme() -> HelmTheme {
        // Dusk is the app's own default, so it is the register the captain
        // actually sees.
        HelmTheme.allThemes.first { $0.id == "dusk" }
            ?? HelmTheme.allThemes.first { $0.mode == .dark }
            ?? ThemeManager.shared.theme
    }

    /// A filer that records what it was asked to file and answers however the
    /// case needs - the seam `CaptureFiler` exists for.
    private final class RecordingFiler {
        private(set) var filed: [(CaptureDestination, CaptureDraft)] = []
        var outcome: (CaptureDestination) -> CaptureFilingOutcome = { .filed($0) }

        var filer: CaptureFiler {
            CaptureFiler { [self] destination, draft in
                filed.append((destination, draft))
                return outcome(destination)
            }
        }
    }

    // MARK: Cases

    private static func checkTheChromeIsTheMockupsChrome(_ check: (Bool, String) -> Void) {
        mounted { controller, _ in
            check(abs(controller.view.frame.width - CompactModePopoverController.width) < 0.5,
                  "the popover lays out at the reviewed mockup's 330pt - got "
                      + "\(controller.view.frame.width)")
            // MB-1: the plain "Grand Line · compact mode" title is the hero
            // head now, and it leads with the day rather than the app's name.
            let head = controller.debugHead
            check(head.titleLabel.stringValue == "2 of 6 done today"
                      && head.subtitleLabel.stringValue == "4-day streak \u{00B7} 1 overdue",
                  "the head opens on the day's progress and the streak - got "
                      + "\(head.titleLabel.stringValue) / \(head.subtitleLabel.stringValue)")
            check(controller.debugTabs.isDescendant(of: head),
                  "the tab strip is in the hero head, not under it")
            let headFrame = head.convert(head.bounds, to: controller.view)
            check(abs(headFrame.maxY - controller.view.bounds.maxY) < 0.5 && abs(headFrame.minX) < 0.5
                      && abs(headFrame.width - CompactModePopoverController.width) < 0.5,
                  "and the head runs edge to edge from the popover's top - got \(headFrame) in "
                      + "\(controller.view.bounds)")
            check(controller.debugSelectedTab == .today,
                  "Today is the tab the popover opens on")
            let titles = allSubviews(of: controller.debugTabs).compactMap { $0 as? NSTextField }
                .map { $0.stringValue }
            for tab in CompactModeTab.allCases {
                check(titles.contains(tab.title),
                      "the segmented header carries a real \(tab.title) pill - the mockup's "
                          + "judgment call is four tabs, not a menu")
            }
            // The mockup's four equal full-width segments. Measured rather
            // than assumed, because getting this by pinning both edges of a
            // `.gravityAreas` stack is gotcha (10) - leftover width resolved
            // by Auto Layout's tie-breaking, which drifts with no code
            // change. `HelmSegmentedTabs(equalWidths:)` is the explicit
            // distribution that makes it deterministic.
            let pills = controller.debugTabs.debugPillsForAccessibilityTests()
            check(pills.count == CompactModeTab.allCases.count,
                  "four pills - got \(pills.count)")
            let widths = pills.map { $0.frame.width }
            check(widths.allSatisfy { $0 > 1 },
                  "every pill has a real laid-out width, or the equality below is vacuous - got "
                      + "\(widths)")
            if let first = widths.first {
                check(widths.allSatisfy { abs($0 - first) < 1 },
                      "and all four are equal, which is what `equalWidths` buys - got \(widths)")
            }
            let strip = controller.debugTabs.frame.width
            check(strip > CompactModePopoverController.width * 0.85,
                  "and the strip spans the popover rather than sitting narrow and left-aligned - "
                      + "got \(strip) of \(CompactModePopoverController.width)")

            check(controller.debugOpenWindowButton.title == "Open full window",
                  "the footer's way out of the mode is a real button - got "
                      + "\(controller.debugOpenWindowButton.title)")
            // The key hint is its keys and its caption, not the row's slack:
            // without its own hug, "toggle" sat about 70pt from the keys.
            let hint = controller.debugHotkeyHint
            check(hint.frame.width > 1 && hint.frame.width <= hint.fittingSize.width + 1,
                  "the ⌃⌥G hint is as wide as what it says - got \(hint.frame.width) for "
                      + "\(hint.fittingSize.width)")
        }
    }

    private static func checkExactlyOnePaneIsEverLaidOut(_ check: (Bool, String) -> Void) {
        mounted { controller, _ in
            for tab in CompactModeTab.allCases {
                controller.select(tab)
                controller.view.layoutSubtreeIfNeeded()
                check(controller.debugVisiblePaneCount == 1,
                      "on \(tab.title), exactly one of the four panes is unhidden - got "
                          + "\(controller.debugVisiblePaneCount). All four are arranged subviews "
                          + "from the start, and a hidden arranged subview of an `NSStackView` is "
                          + "gotcha (11)'s one named exception to \"a hidden view still "
                          + "participates in layout\"")
            }
        }
    }

    private static func checkClickingATabReallySwitchesIt(_ check: (Bool, String) -> Void) {
        mounted { controller, _ in
            // The real click path through the real component, not
            // `select(_:)` - a pill whose gesture recogniser was never wired
            // would pass a `select` test perfectly.
            controller.debugTabs.debugClickTab(id: CompactModeTab.notes.rawValue)
            controller.view.layoutSubtreeIfNeeded()
            check(controller.debugSelectedTab == .notes,
                  "clicking the Notes pill switches the tab - got \(controller.debugSelectedTab)")
            check(controller.debugNotesPane.debugRowTitles == notesFixture.map { $0.title },
                  "and the Notes pane rendered the rows it was handed - got "
                      + "\(controller.debugNotesPane.debugRowTitles)")
            controller.debugTabs.debugClickTab(id: CompactModeTab.today.rawValue)
            controller.view.layoutSubtreeIfNeeded()
            check(controller.debugSelectedTab == .today,
                  "and back again")
        }
    }

    private static func checkTheEmbeddedPanesAreTheRealControllers(_ check: (Bool, String) -> Void) {
        mounted { controller, _ in
            // **The type itself is the guarantee, and it is enforced at
            // compile time**: `vaultPane` is declared
            // `PoneglyphMenuBarPopoverController` and `crewPane`
            // `StrawHatMenuBarPopoverController`, so swapping either for a
            // lookalike is a change that stops this file compiling. A runtime
            // `is` check here would be exactly the vacuous assertion
            // AGENTS.md warns about - the compiler says so out loud ("'is'
            // test is always true"), and CI fails the build on any warning.
            // So what is asserted below is the *observable* half a lookalike
            // could get wrong: the real controller's own locked-state copy,
            // its child-controller hosting, its suppressed header and its
            // width.
            check(controller.children.contains(controller.vaultPane)
                      && controller.children.contains(controller.crewPane),
                  "and both are hosted as real child view controllers, so AppKit drives their "
                      + "lifecycle rather than the popover having to imitate it")
            // Their own headers are suppressed, or the popover shows three
            // titles at once.
            controller.select(.vault)
            controller.view.layoutSubtreeIfNeeded()
            let vaultLabels = allSubviews(of: controller.vaultPane.view)
                .compactMap { $0 as? NSTextField }
                .filter { !$0.isHiddenOrHasHiddenAncestor }
                .map { $0.stringValue }
            // The real controller's own GL-14 wording for a locked vault. A
            // lookalike pane would have to reproduce this string to pass,
            // which is the point.
            check(vaultLabels.contains(where: { $0.hasPrefix("Poneglyph is locked.") }),
                  "the Vault tab renders `PoneglyphMenuBarPopoverController`'s own locked-vault "
                      + "state - the countdown rings, the copy flash and this copy are that "
                      + "file's, not a reimplementation. Visible labels: \(vaultLabels)")
            check(!vaultLabels.contains("Poneglyph"),
                  "the embedded vault pane hides its own header - the popover's head already says "
                      + "what the tab is, and two titles is the thing merging these was meant to "
                      + "avoid. Visible labels: \(vaultLabels)")
            check(abs(controller.vaultPane.view.frame.width - CompactModePopoverController.width) < 0.5,
                  "the embedded pane lays out at the popover's width rather than its own 300 - a "
                      + "required 300 inside a 330pt popover is a constraint conflict, and per "
                      + "gotcha (13) a required content width over priority 500 is a window-size "
                      + "cap. Got \(controller.vaultPane.view.frame.width)")
        }
    }

    private static func checkTheCaptureLineOnlyExistsWhereItCanWrite(_ check: (Bool, String) -> Void) {
        mounted { controller, _ in
            for tab in CompactModeTab.allCases {
                controller.select(tab)
                controller.view.layoutSubtreeIfNeeded()
                let expectHidden = tab.captureDestination == nil
                check(controller.debugCaptureRowIsHidden == expectHidden,
                      "on \(tab.title) the capture line should be "
                          + (expectHidden ? "hidden" : "showing")
                          + " - the Vault takes no typed credential material and the Crew pane "
                          + "already owns an ask field")
                if !expectHidden {
                    check(controller.debugCaptureField.placeholderString == tab.capturePlaceholder,
                          "and its placeholder names what return will actually do on \(tab.title) - "
                              + "got \(controller.debugCaptureField.placeholderString ?? "nil")")
                }
            }
        }
    }

    private static func checkAFiledCaptureClearsAndARefusalDoesNot(_ check: (Bool, String) -> Void) {
        let recorder = RecordingFiler()
        mounted(filer: recorder.filer) { controller, _ in
            controller.select(.notes)
            controller.debugCaptureField.stringValue = "call the bank about the fee"
            controller.debugSubmitCapture()
            check(recorder.filed.count == 1 && recorder.filed.first?.0 == .sticky,
                  "a capture typed on the Notes tab files a sticky note through the same "
                      + "`CaptureFiler` \u{2325}Space uses - got \(recorder.filed.map { $0.0 })")
            check(recorder.filed.first?.1.title == "call the bank about the fee",
                  "and the draft carries what was typed - got \(recorder.filed.first?.1.title ?? "nil")")
            check(controller.debugCaptureField.stringValue.isEmpty,
                  "a filed capture clears the field, so a second one does not append to the first")
            check(controller.debugCaptureNotice == nil,
                  "and says nothing - the row appearing is the confirmation")

            controller.select(.today)
            check(controller.debugCaptureField.stringValue.isEmpty,
                  "switching tabs clears the field, so text meant for a note is never filed as a task")

            recorder.outcome = { _ in .refused("Capture isn\u{2019}t wired to the app yet.") }
            controller.debugCaptureField.stringValue = "renew the cert tomorrow"
            controller.debugSubmitCapture()
            check(controller.debugCaptureField.stringValue == "renew the cert tomorrow",
                  "a refused capture keeps the typed text - losing a capture to a failure is the "
                      + "one outcome \u{2325}Space's own panel refuses to allow, and this is the "
                      + "same rule. Got \(controller.debugCaptureField.stringValue)")
            check(controller.debugCaptureNotice?.isEmpty == false,
                  "and the reason is shown rather than swallowed - `CaptureFilingOutcome.refused` "
                      + "carries it precisely so nothing drops it")

            let before = recorder.filed.count
            controller.debugCaptureField.stringValue = "   \n  "
            controller.debugSubmitCapture()
            check(recorder.filed.count == before,
                  "whitespace alone files nothing")
        }
    }

    /// **The regression this branch exists for.**
    ///
    /// The popover used to report `view.fittingSize.height`, so its frame was
    /// whatever the active tab's content happened to want - four different
    /// cards for one surface, which is what the captain reported. Both
    /// themes, because a Daylight restyle changes row metrics and a fix that
    /// only holds in Dusk is not a fix.
    ///
    /// The first check is the one that stops this passing vacuously: the four
    /// tabs' *content* has to really differ in natural height, or "the outer
    /// frame is the same on all four" is a statement about nothing.
    private static func checkThePopoverIsOneFixedSizeOnEveryTab(_ check: (Bool, String) -> Void) {
        for theme in [lightTheme(), darkTheme()] {
            mounted(theme: theme) { controller, _ in
                var reported: [CompactModeTab: NSSize] = [:]
                var outer: [CompactModeTab: NSSize] = [:]
                var content: [CompactModeTab: CGFloat] = [:]
                for tab in CompactModeTab.allCases {
                    var size = NSSize.zero
                    controller.onSizeChanged = { size = $0 }
                    controller.select(tab)
                    controller.debugRenderPane()
                    controller.view.layoutSubtreeIfNeeded()
                    reported[tab] = size
                    outer[tab] = controller.view.frame.size
                    content[tab] = controller.debugBodyScroll.documentView?.fittingSize.height ?? 0
                }
                controller.onSizeChanged = nil

                let naturalHeights = Set(content.values.map { ($0 * 2).rounded() })
                check(naturalHeights.count > 1,
                      "\(theme.name): the four tabs' own content really is different heights, or "
                          + "the equality below asserts nothing - got \(content)")
                check(content.values.allSatisfy { $0 > 1 },
                      "\(theme.name): and every tab lays out real content - a zero would make the "
                          + "fixed frame trivially true. Got \(content)")

                let expected = CompactModePopoverController.contentSize
                for tab in CompactModeTab.allCases {
                    let got = reported[tab] ?? .zero
                    check(abs(got.width - expected.width) < 0.5
                              && abs(got.height - expected.height) < 0.5,
                          "\(theme.name): the \(tab.title) tab reports the popover's one fixed "
                              + "content size \(expected) - got \(got)")
                    let laid = outer[tab] ?? .zero
                    check(abs(laid.width - expected.width) < 0.5
                              && abs(laid.height - expected.height) < 0.5,
                          "\(theme.name): and really lays out at it - got \(laid)")
                }
            }
        }
    }

    /// The half the captain actually sees: the tab strip and the footer at
    /// the same coordinates on every tab. An outer frame that matched while
    /// the chrome inside it slid around would still read as the same bug.
    private static func checkTheChromeDoesNotMoveBetweenTabs(_ check: (Bool, String) -> Void) {
        mounted { controller, _ in
            var frames: [CompactModeTab: [String: NSRect]] = [:]
            for tab in CompactModeTab.allCases {
                controller.select(tab)
                controller.debugRenderPane()
                controller.view.layoutSubtreeIfNeeded()
                frames[tab] = controller.debugChromeFrames
            }
            guard let reference = frames[.today] else { return }
            check(reference.values.allSatisfy { $0.width > 1 && $0.height > 1 },
                  "every piece of chrome is really laid out, or the comparison below is vacuous - "
                      + "got \(reference)")
            // The body region itself is allowed to change - Vault and Crew
            // take no capture line, so it grows into that row's space. The
            // header, the tab strip and the footer are not.
            for key in ["header", "tabs", "footer"] {
                for tab in CompactModeTab.allCases where tab != .today {
                    let a = reference[key] ?? .zero
                    let b = frames[tab]?[key] ?? .zero
                    check(abs(a.minX - b.minX) < 0.5 && abs(a.minY - b.minY) < 0.5
                              && abs(a.width - b.width) < 0.5 && abs(a.height - b.height) < 0.5,
                          "the \(key) sits at the same place on Today and on \(tab.title) - "
                              + "got \(a) and \(b)")
                }
            }
        }
    }

    /// A tab taller than the fixed region scrolls inside it. This is the case
    /// the old "size to the content" shape handled by growing the card, so it
    /// is the one a fixed size could have broken by clipping instead.
    private static func checkATallTabScrollsRatherThanGrows(_ check: (Bool, String) -> Void) {
        let crowded = TasksBridgeDigest(
            dateText: bridgeFixture.dateText, progress: bridgeFixture.progress, streakDays: 4,
            now: bridgeFixture.now, nothingDueCaption: bridgeFixture.nothingDueCaption,
            upNext: (0..<TasksBridge.upNextMaxRows).map {
                .init(id: "t\($0)", kind: .task, timeText: "16 Sep",
                      title: "A task with a title long enough to wrap onto a second line "
                          + "in a 330pt popover, number \($0)",
                      detail: "Overdue", urgency: .overdue)
            },
            backlog: bridgeFixture.backlog,
            focusChip: "17:24 focus",
            followUpChip: "2 follow-ups")

        mounted { controller, _ in
            controller.bridgeProvider = { crowded }
            controller.select(.notes)
            controller.select(.today)
            controller.debugRenderPane()
            controller.view.layoutSubtreeIfNeeded()

            let scroll = controller.debugBodyScroll
            let documentHeight = scroll.documentView?.fittingSize.height ?? 0
            let viewport = scroll.contentView.bounds.height
            check(documentHeight > viewport,
                  "the crowded fixture really does overflow the fixed body region, or this case "
                      + "proves nothing - document \(documentHeight) against viewport \(viewport)")
            check(abs(controller.view.frame.height - CompactModePopoverController.height) < 0.5,
                  "and the popover is still its one fixed height rather than having grown to fit - "
                      + "got \(controller.view.frame.height)")
            check(scroll.contentView.bounds.origin.y < 0.5,
                  "and the overflowing tab opens at its top rather than mid-content - got "
                      + "\(scroll.contentView.bounds.origin.y)")
        }
    }

    /// The Bridge shape keeps the old Today tab's rule: overdue is painted
    /// differently from due today and from later, and also said in words.
    /// It now lives in the Up next row's time column and the Now card's pill.
    private static func checkUrgencyIsPaintedNotJustStated(_ check: (Bool, String) -> Void) {
        for theme in [lightTheme(), darkTheme()] {
            mounted(theme: theme) { controller, _ in
                controller.select(.today)
                controller.view.layoutSubtreeIfNeeded()
                let rows = controller.debugTodayPane.debugBridge.debugTimelineRows
                check(rows.count == bridgeFixture.upNext.count,
                      "\(theme.name): Up next renders one row per entry - got \(rows.count)")
                guard rows.count == 4 else { return }
                let overdue = rows[0]
                let dueToday = rows[1]
                check(overdue.model.urgency == .overdue && dueToday.model.urgency == .today,
                      "\(theme.name): the fixture must really carry different urgencies, or the "
                          + "colour comparison below cannot fail")

                // Element-wise components, never `HelmContrast.ratio(a, b) <
                // 1.01` - that compares relative *luminance* (AGENTS.md).
                let a = HelmContrast.components(overdue.debugTimeColor)
                let b = HelmContrast.components(dueToday.debugTimeColor)
                check(!componentsMatch(a, b),
                      "\(theme.name): an overdue row's time must not be painted the same colour as "
                          + "one due today - got \(a) vs \(b)")
                check(overdue.debugDetail.contains("Overdue"),
                      "\(theme.name): and the overdue row says so in words (GL-16) - got "
                          + "\(overdue.debugDetail)")
                let ground = HelmTheme.nsColor(theme.chromeBackgroundHex)
                for row in rows {
                    let ratio = HelmContrast.ratio(HelmContrast.components(row.debugTimeColor),
                                                   HelmContrast.components(ground))
                    check(ratio >= HelmContrast.textTarget - 0.01,
                          "\(theme.name): the time \"\(row.debugTimeText)\" is text in a hue, so it "
                              + "clears \(HelmContrast.textTarget):1 - got " + String(format: "%.2f", ratio))
                }

                let card = controller.debugTodayPane.debugBridge.debugNowCard
                check(card.debugPillText == bridgeFixture.now?.whenText,
                      "\(theme.name): the Now card's pill says how late, in words - got "
                          + "\(card.debugPillText ?? "nil")")
                let late = HelmContrast.components(card.debugPill.debugTextColor)
                let calm = HelmContrast.components(dueToday.debugTimeColor)
                check(!componentsMatch(late, calm),
                      "\(theme.name): a late pill is painted in the late hue, not the calm accent")
            }
        }
    }

    private static func checkTheChipsClearTheContrastFloor(_ check: (Bool, String) -> Void) {
        for theme in [lightTheme(), darkTheme()] {
            mounted(theme: theme) { controller, _ in
                controller.select(.today)
                controller.view.layoutSubtreeIfNeeded()
                let pane = controller.debugTodayPane
                check(!pane.debugChipsAreHidden,
                      "\(theme.name): the fixture supplies both chips, so they must be showing - "
                          + "otherwise the contrast check below is vacuous")
                check(pane.debugChipTexts == ["17:24 focus", "2 follow-ups"],
                      "\(theme.name): both chips render what they were handed - got "
                          + "\(pane.debugChipTexts)")
                // MB-1: done today and the streak are the head's words here,
                // and the pane's own header (with its two chips) is not drawn.
                check(!pane.debugBridge.debugShowsHeader,
                      "\(theme.name): the Today pane draws no header of its own under the hero head")
                let chips = pane.debugBridge.debugChips + [pane.debugBridge.debugNowCard.debugPill]
                check(chips.count == 3,
                      "\(theme.name): two chips under the list and the Now card's pill - got "
                          + "\(chips.count)")
                for chip in chips {
                    let ratio = HelmContrast.ratio(HelmContrast.components(chip.debugTextColor),
                                                   HelmContrast.components(chip.debugFillColor))
                    check(ratio >= HelmContrast.textTarget - 0.01,
                          "\(theme.name): \"\(chip.debugText)\" is text on a tinted fill, so it has "
                              + "to clear \(HelmContrast.textTarget):1 - a `HelmTint` hue is safe "
                              + "as a fill and is NOT automatically safe as text. Got "
                              + String(format: "%.2f", ratio))
                }
                let card = pane.debugBridge.debugNowCard
                for (name, color) in [("title", card.debugTitleColor), ("caption", card.debugDetailColor)] {
                    let ratio = HelmContrast.ratio(HelmContrast.components(color),
                                                   HelmContrast.components(card.debugFillColor))
                    check(ratio >= HelmContrast.textTarget - 0.01,
                          "\(theme.name): the Now card's \(name) sits on an accent wash and still "
                              + "clears \(HelmContrast.textTarget):1 - got " + String(format: "%.2f", ratio))
                }
            }
        }
    }

    private static func checkEmptyStatesAppearRatherThanBlankRows(_ check: (Bool, String) -> Void) {
        autoreleasepool {
            let controller = CompactModePopoverController()
            controller.todayProvider = { .empty }
            controller.bridgeProvider = { .empty }
            controller.notesProvider = { [] }
            controller.vaultCodesProvider = { [] }
            controller.vaultUnlockedProvider = { false }
            let window = OffScreenProbe.window(width: CompactModePopoverController.width + 40,
                                               height: 480)
            window.contentViewController = controller
            controller.applyTheme(ThemeManager.shared.theme)
            controller.prepareToShow()
            controller.view.layoutSubtreeIfNeeded()

            let card = controller.debugTodayPane.debugBridge.debugNowCard
            check(card.debugTitle == "Nothing due right now"
                      && card.debugDetail == TasksBridge.nothingScheduledCaption,
                  "nothing due shows a real empty state in the Now card, not a blank card - got "
                      + "\(card.debugTitle) / \(card.debugDetail)")
            check(card.debugActionsAreHidden,
                  "and offers no Check off for a task that does not exist")
            check(controller.debugTodayPane.debugRowTitles.isEmpty
                      && controller.debugTodayPane.debugBridge.debugUpNextIsHidden
                      && controller.debugTodayPane.debugBridge.debugBacklogIsHidden,
                  "and no rows, and no section headers over nothing")
            check(controller.debugTodayPane.debugChipsAreHidden,
                  "and no chips - the divider under them would otherwise be a rule under nothing")

            controller.select(.notes)
            controller.view.layoutSubtreeIfNeeded()
            check(!controller.debugNotesPane.debugEmptyStateIsHidden,
                  "an empty Sticky Board shows an empty state too")

            window.contentViewController = nil
            window.close()
        }
    }

    /// Every inline action on the Today tab reaches the store through the
    /// real button's target/action (`performClick`), never the handler alone.
    private static func checkClickingARowReachesTheStore(_ check: (Bool, String) -> Void) {
        mounted { controller, _ in
            var completed: [(String, Bool)] = []
            var followUpsDone: [String] = []
            var claimed: [String] = []
            var focused: [String] = []
            var openedTasks: [String] = []
            var revealed: [String] = []
            var dismissals = 0
            controller.onSetTaskCompleted = { completed.append(($0, $1)) }
            controller.onSetFollowUpDone = { followUpsDone.append($0) }
            controller.onClaimTask = { claimed.append($0) }
            controller.onStartFocus = { focused.append($0) }
            controller.onOpenTask = { openedTasks.append($0) }
            controller.onRevealNote = { revealed.append($0) }
            controller.onDismiss = { dismissals += 1 }

            controller.select(.today)
            controller.view.layoutSubtreeIfNeeded()
            let pane = controller.debugTodayPane.debugBridge
            let card = pane.debugNowCard
            check(!card.debugFocusButton.isHidden,
                  "Start focus shows once a focus timer is wired")
            card.debugCheckOffButton.performClick(nil)
            check(completed.count == 1 && completed.first?.0 == "now" && completed.first?.1 == true,
                  "the Now card's Check off completes that task through the shared store - got \(completed)")
            card.debugFocusButton.performClick(nil)
            check(focused == ["now"], "Start focus starts the timer on the Now task - got \(focused)")

            let rows = pane.debugTimelineRows
            rows.first { $0.model.id == "today" }?.debugCheckButton.performClick(nil)
            check(completed.last?.0 == "today",
                  "an Up next task row's check completes that task - got \(completed)")
            rows.first { $0.model.id == "vendor" }?.debugCheckButton.performClick(nil)
            check(followUpsDone == ["vendor"],
                  "an Up next follow-up row's check marks the follow-up done, not a task - got "
                      + "\(followUpsDone)")

            let backlog = pane.debugBacklogRows
            check(backlog.count == 2 && !backlog[0].debugClaimButton.isHidden
                      && backlog[1].debugClaimButton.isHidden && backlog[1].debugClaimedIsShowing,
                  "an unclaimed backlog row offers Claim and a claimed one says In progress instead")
            backlog.first?.debugClaimButton.performClick(nil)
            check(claimed == ["b1"], "Claim claims that backlog task - got \(claimed)")

            let before = dismissals
            rows.first?.debugClick()
            check(openedTasks == ["overdue"] && dismissals == before + 1,
                  "clicking an Up next row opens its task in the window and closes the popover - got "
                      + "\(openedTasks)")

            controller.select(.notes)
            controller.view.layoutSubtreeIfNeeded()
            controller.debugNotesPane.debugRows.first?.debugClick()
            check(revealed == ["n1"],
                  "clicking a note row opens the board on that note rather than just on the board - "
                      + "got \(revealed)")

            // GL-16: every row is a `HoverHighlightView`, so the role, label,
            // focus ring and keyboard press all come from that one component.
            let all: [HoverHighlightView] = controller.debugNotesPane.debugRows + rows + backlog
            check(all.allSatisfy { $0.isActivatable },
                  "every row announces itself as activatable, which is what gives it a focus ring "
                      + "and a keyboard press")
            check(all.allSatisfy { ($0.accessibilityLabel() ?? "").isEmpty == false },
                  "and carries a real accessibility label")
            check(rows.allSatisfy { ($0.debugCheckButton.accessibilityLabel() ?? "").contains($0.model.title) },
                  "and each check button names the task it checks off for VoiceOver")
        }
    }

    private static func checkTheSettingsCardCarriesAllThreeToggles(_ check: (Bool, String) -> Void) {
        // The mode's discoverable home. Mounted rather than grepped: a card
        // that is built but never added to `cardsInOrder` renders nowhere,
        // and a source guard would not notice.
        autoreleasepool {
            let saved = (AppSettings.shared.compactModeEnabled,
                         AppSettings.shared.compactModeHidesDockIcon,
                         AppSettings.shared.compactModeBadgesOverdueCount)
            defer {
                AppSettings.shared.compactModeEnabled = saved.0
                AppSettings.shared.compactModeHidesDockIcon = saved.1
                AppSettings.shared.compactModeBadgesOverdueCount = saved.2
            }

            let settings = SettingsController(hostStore: HostStore(), keyStore: SSHKeyStore(),
                                              snippetStore: SnippetStore(),
                                              dictationStore: DictationStore())
            let window = OffScreenProbe.window(width: 1000, height: 800)
            window.contentViewController = settings
            settings.view.layoutSubtreeIfNeeded()
            // `fm/grandline-settings-page-sidebar-redesign` made Settings a
            // master/detail page, and compact mode's discoverable home is now
            // the "Menu bar" category rather than a card somewhere down one
            // long scroll. Driven through the sidebar's own row handler, so
            // this also asserts the row exists and reaches the pane - a
            // stronger claim than the tree walk alone made.
            settings.debugSidebar.debugClickRow(id: SettingsController.Category.menuBar.rawValue)
            settings.view.layoutSubtreeIfNeeded()
            check(settings.debugSelectedCategory == .menuBar,
                  "the \"Menu bar\" sidebar row reaches compact mode's own pane")

            let labels = allSubviews(of: settings.view).compactMap { $0 as? NSTextField }
                .map { $0.stringValue }
            // The copy is the captain's own reference's now
            // (`fm/grandline-settings-page-redesign`), which renamed two of
            // these three rows. Set-2's split card holds them, under the
            // page's own name, so there is no separate "Compact mode" heading.
            check(labels.contains("Live in the menu bar"),
                  "with the master switch's own row")
            check(labels.contains("Hide the Dock icon"),
                  "the Dock-icon row")
            check(labels.contains("Show the overdue count on the icon"),
                  "and the badge row - the reference's own three")
            check(settings.debugToggles.count >= 6,
                  "and three more `HelmToggle`s than the page had before - got "
                      + "\(settings.debugToggles.count)")

            // The toggles really write, rather than only looking like they do.
            var callbacks = 0
            settings.onCompactModeSettingsChanged = { callbacks += 1 }
            AppSettings.shared.compactModeEnabled = false
            // The real activation path, the way `DaylightDrillPageSlice6SelfTest`
            // already drives this control - `HelmToggle` renders a pill on
            // Daylight and a stock `NSSwitch` elsewhere, and the accessibility
            // press is the one entry point both branches share.
            _ = settings.debugCompactModeSwitch.accessibilityPerformPress()
            check(settings.debugCompactModeSwitch.isOn,
                  "pressing the master switch turns it on")
            check(AppSettings.shared.compactModeEnabled == settings.debugCompactModeSwitch.isOn,
                  "and persists it, or the mode would not survive a relaunch - switch is "
                      + "\(settings.debugCompactModeSwitch.isOn), setting is "
                      + "\(AppSettings.shared.compactModeEnabled)")
            check(callbacks == 1,
                  "and tells the app exactly once, so `CompactModeController.refresh()` applies all "
                      + "three settings together rather than three partial times - got \(callbacks)")

            window.contentViewController = nil
            window.close()
        }
    }

    // MARK: The mode transition, against the real controller

    /// One real `CompactModeController`, with the three real settings and the
    /// process's own activation policy saved and restored around it.
    ///
    /// The controller reads `AppSettings.shared` (not an injected store) on
    /// every `refresh()`, because that is the behaviour being asserted - the
    /// settings are the input to the transition. So this saves and restores
    /// the captain's real three rather than pretending otherwise, which is
    /// the same honest choice every suite here makes around
    /// `AppSettings.uiTextScale`.
    private static func withController(
        _ body: (CompactModeController, _ setMode: (Bool, Bool) -> Void) -> Void
    ) {
        autoreleasepool {
            let saved = (AppSettings.shared.compactModeEnabled,
                         AppSettings.shared.compactModeHidesDockIcon,
                         AppSettings.shared.compactModeBadgesOverdueCount)
            let savedPolicy = NSApplication.shared.activationPolicy()
            defer {
                AppSettings.shared.compactModeEnabled = saved.0
                AppSettings.shared.compactModeHidesDockIcon = saved.1
                AppSettings.shared.compactModeBadgesOverdueCount = saved.2
                NSApplication.shared.setActivationPolicy(savedPolicy)
            }
            AppSettings.shared.compactModeEnabled = false
            AppSettings.shared.compactModeHidesDockIcon = false
            AppSettings.shared.compactModeBadgesOverdueCount = false
            // **UX issue X2.** The merged item is the default now, so a case
            // that wants to watch it appear *with* the mode has to start
            // from the state where it is absent - which is the
            // separate-icons switch on. Set here rather than in each case,
            // and restored by `withController`'s own scratch domain.
            AppSettings.shared.menuBarSeparateItems = true

            let content = CompactModePopoverController()
            content.todayProvider = { todayFixture }
            content.notesProvider = { notesFixture }
            content.vaultCodesProvider = { [] }
            content.vaultUnlockedProvider = { false }
            let controller = CompactModeController(content: content)
            controller.overdueCountProvider = { todayFixture.overdueCount }
            body(controller) { enabled, hidesDock in
                AppSettings.shared.compactModeEnabled = enabled
                AppSettings.shared.compactModeHidesDockIcon = hidesDock
                controller.refresh()
            }
        }
    }

    private static func checkTheModeTransitionDoesTheFourThings(_ check: (Bool, String) -> Void) {
        withController { controller, setMode in
            var perFeatureVisible: [Bool] = []
            controller.perFeatureStatusItemVisibility = { perFeatureVisible.append($0) }

            setMode(false, false)
            check(!controller.debugStatusItemIsVisible,
                  "with the mode off and the separate-icons switch on, the merged status item is "
                      + "not in the menu bar")
            check(perFeatureVisible.last == true,
                  "and the three items it merges are - got \(String(describing: perFeatureVisible.last))")
            check(!controller.debugHotkeyIsInstalled,
                  "\u{2303}\u{2325}G is not installed while there is no popover for it to open - a "
                      + "monitor nothing can reach is exactly what `snippetExpansionEnabled`'s own "
                      + "note refuses to leave installed and ignored")
            check(NSApplication.shared.activationPolicy() == .regular,
                  "and the app is a regular, Dock-visible app")

            setMode(true, true)
            check(controller.debugStatusItemIsVisible,
                  "with the mode on, the merged status item appears")
            check(perFeatureVisible.last == false,
                  "the three it merges are hidden - four items where one contains the other three "
                      + "is the state the mockup rules out")
            check(controller.debugHotkeyIsInstalled,
                  "the hotkey is installed")
            check(NSApplication.shared.activationPolicy() == .accessory,
                  "and with the Dock switch on too, the app runs as a menu-bar accessory")

            setMode(false, true)
            check(!controller.debugStatusItemIsVisible && perFeatureVisible.last == true,
                  "turning the mode off puts the three items back and hides the merged one - with "
                      + "the separate-icons switch on, which is what this fixture sets")
            check(!controller.debugHotkeyIsInstalled,
                  "and tears the hotkey monitor down rather than leaving it installed")
            check(NSApplication.shared.activationPolicy() == .regular,
                  "and restores the Dock icon even though the Dock switch is still on - which is "
                      + "the thing that stops the captain being left with no way back to the window")

            // X2's default, driven through the same real `refresh()`: with
            // the separate-icons switch off and the mode off, the menu bar
            // carries the merged item and nothing else. This is what a fresh
            // install looks like, and it is the state the review found three
            // icons in.
            AppSettings.shared.menuBarSeparateItems = false
            controller.refresh()
            check(controller.debugStatusItemIsVisible,
                  "by default the merged status item is in the menu bar with the mode off (X2)")
            check(perFeatureVisible.last == false,
                  "and the three per-feature items are not - got "
                      + "\(String(describing: perFeatureVisible.last))")
        }
    }

    private static func checkTheWindowIsHiddenOnlyOnTheWayIn(_ check: (Bool, String) -> Void) {
        withController { controller, setMode in
            var hides = 0
            controller.onHideMainWindow = { hides += 1 }

            setMode(false, false)
            check(hides == 0, "a refresh with the mode off never hides the window")

            setMode(true, false)
            check(hides == 1, "switching the mode on hides the main window once - got \(hides)")

            // The badge toggle is the realistic case: it calls `refresh()`
            // with the mode already on, and must not re-hide a window the
            // captain has deliberately brought back with "Open full window"
            // (which leaves the mode on).
            AppSettings.shared.compactModeBadgesOverdueCount = true
            controller.refresh()
            controller.refresh()
            check(hides == 1,
                  "and a later refresh while already in the mode does NOT hide it again - got "
                      + "\(hides). Otherwise flipping the badge switch would close a window the "
                      + "captain had just reopened")
        }
    }


    /// **Review bug B8**, the stale window at launch.
    ///
    /// `refresh()` hides the window only on the transition `!previous.isEnabled`,
    /// and `policy` was seeded with `.current()` - so on a session that starts
    /// with compact mode already on, `previous` and `policy` were identical on
    /// the very first refresh and the transition never happened. Every other
    /// part of the mode came up correctly (the merged status item, the hotkey,
    /// the activation policy); only the one thing the mode is *for* did not.
    ///
    /// Deliberately constructs its own controller rather than using
    /// `withController`, because that harness forces the settings off before
    /// constructing one - which is the launch this bug does **not** affect.
    /// The setting has to already be on when the controller is born.
    private static func checkAWindowIsHiddenWhenTheModeIsAlreadyOnAtLaunch(_ check: (Bool, String) -> Void) {
        autoreleasepool {
            let saved = (AppSettings.shared.compactModeEnabled,
                         AppSettings.shared.compactModeHidesDockIcon,
                         AppSettings.shared.compactModeBadgesOverdueCount)
            let savedPolicy = NSApplication.shared.activationPolicy()
            defer {
                AppSettings.shared.compactModeEnabled = saved.0
                AppSettings.shared.compactModeHidesDockIcon = saved.1
                AppSettings.shared.compactModeBadgesOverdueCount = saved.2
                NSApplication.shared.setActivationPolicy(savedPolicy)
            }

            // The captain left the mode on last session. This is what launch
            // reads, before any controller exists.
            AppSettings.shared.compactModeEnabled = true
            AppSettings.shared.compactModeHidesDockIcon = false
            AppSettings.shared.compactModeBadgesOverdueCount = false

            let content = CompactModePopoverController()
            content.todayProvider = { todayFixture }
            content.notesProvider = { notesFixture }
            content.vaultCodesProvider = { [] }
            content.vaultUnlockedProvider = { false }
            let controller = CompactModeController(content: content)
            var hides = 0
            controller.onHideMainWindow = { hides += 1 }

            // `main.swift`'s launch order: build the window, order it front,
            // then one `refresh()`.
            controller.refresh()
            check(hides == 1,
                  "a session that starts with compact mode already on must hide the main window on "
                  + "its first refresh - it hid \(hides) time(s), so the captain gets a full window "
                  + "with the mode otherwise fully engaged (B8)")
            check(controller.policy.isEnabled,
                  "and the policy really is enabled, or the check above is vacuous")
            check(controller.debugStatusItemIsVisible,
                  "and the rest of the mode came up too, which is what made this easy to miss")

            // The gate it must not break: a second refresh while already in
            // the mode does not re-hide a window brought back with "Open full
            // window".
            controller.refresh()
            check(hides == 1,
                  "and a later refresh while already in the mode does not hide it again - got \(hides)")
        }
    }

    /// B8's second half: the main window must refuse to be released when
    /// closed.
    ///
    /// In compact mode `applicationShouldTerminateAfterLastWindowClosed` is
    /// `false`, so the red button closes the main window while the process
    /// keeps running - and with the AppKit default (`true` for a window built
    /// with `init(contentRect:)`) that *releases* a window `AppDelegate.window`,
    /// the resize observers, `FullScreenMenuBarFill` and
    /// `WindowChromeFusion`'s cluster cache all still hold. Reproduced live on
    /// this branch with an env-gated probe: the unfixed binary exited 139
    /// (SIGSEGV) on the first access to `self.window` after `performClose`.
    ///
    /// A source guard, because the crash is a use-after-free in `main.swift`'s
    /// own window and `AppDelegate` cannot be constructed headlessly (`NSApp`
    /// is nil - AGENTS.md's own rule). Scoped to the window's construction so
    /// the host editor's identical line two hundred lines below cannot satisfy
    /// it.
    private static func checkTheMainWindowIsNotReleasedWhenClosed(_ check: (Bool, String) -> Void) {
        guard let text = SelfTestSources.appDelegateSource()
        else {
            check(false, "the app delegate could not be read, so this guard checked nothing")
            return
        }
        guard let start = text.range(of: "window = NSWindow(") else {
            check(false, "main.swift no longer builds its window the way this guard expects")
            return
        }
        guard let end = text.range(of: "window.contentViewController = appShell", range: start.upperBound..<text.endIndex) else {
            check(false, "could not find the end of the window's construction")
            return
        }
        let construction = String(text[start.upperBound..<end.lowerBound])
        // Discriminating power: the extracted region has to be the real one.
        check(construction.contains("window.contentMinSize") || construction.contains("FullScreenMenuBarFill(window: window)"),
              "the extracted window construction does not look like the real one")
        check(construction.contains("window.isReleasedWhenClosed = false"),
              "the main window must set isReleasedWhenClosed = false. In compact mode the red "
              + "button closes it without quitting, and AppDelegate.window still points at it (B8)")
    }

    private static func checkLeavingTheModeTurnsItOff(_ check: (Bool, String) -> Void) {
        withController { controller, setMode in
            setMode(true, true)
            check(AppSettings.shared.compactModeEnabled,
                  "in the mode, before leaving it")
            controller.exitCompactMode()
            check(!AppSettings.shared.compactModeEnabled,
                  "\"Open full window\" writes the setting off rather than only raising the "
                      + "window - a mode you can leave but which is still on next launch is not a "
                      + "mode anyone can get out of")
            check(NSApplication.shared.activationPolicy() == .regular,
                  "and the activation policy is back to `.regular` BEFORE the caller raises the "
                      + "window - a `.accessory` app cannot show a regular window, so raising it "
                      + "first would silently do nothing")
            check(!controller.debugStatusItemIsVisible,
                  "and the merged status item is gone")
        }
    }

    private static func checkTheLockRefusesThePopover(_ check: (Bool, String) -> Void) {
        withController { controller, setMode in
            let wasLocked = AppLockGate.shared.isLocked
            defer { AppLockGate.shared.setLocked(wasLocked) }
            AppLockGate.shared.setLocked(false)
            AppSettings.shared.compactModeBadgesOverdueCount = true
            // Through `refresh()`, because that is what re-reads the settings
            // into the controller's cached policy - setting the key alone
            // leaves it stale, which is correct behaviour (Settings calls
            // `refresh()` on every one of its three toggles) and was worth
            // finding out here rather than in the app.
            setMode(true, false)
            controller.debugRefreshStatusItemTitle()

            // The badge half needs a real status-bar button, which a headless
            // process that never runs `NSApp.run()` is not guaranteed - so it
            // is asserted when there is one and SKIPPED LOUDLY when there is
            // not, rather than quietly passing. `CompactModePolicy`'s own
            // `statusItemTitle` (including its locked case) is asserted
            // unconditionally in `CompactModeSelfTest`; what is proven here is
            // the *wiring* - that the lock observer really re-derives it.
            if controller.debugHasStatusButton {
                let unlockedTitle = controller.debugStatusItemTitle
                check(unlockedTitle == " 1",
                      "unlocked and badging, the status item reports the one overdue task in the "
                          + "fixture - got \"\(unlockedTitle)\". Without this the locked check "
                          + "below would be vacuous")
                AppLockGate.shared.setLocked(true)
                check(controller.debugStatusItemTitle.isEmpty,
                      "and the badge clears immediately on the lock transition rather than on the "
                          + "next open - got \"\(controller.debugStatusItemTitle)\"")
            } else {
                SelfTestAssertions.reportPass(
                    "skipped the status-item badge assertions: this process got no status-bar "
                        + "button (no `NSApp.run()`), so they would be vacuous. "
                        + "`CompactModeSelfTest` asserts the title function itself")
                AppLockGate.shared.setLocked(true)
            }

            check(!AppLockGate.shared.allows(.compactModePopover),
                  "GL-09: locked, the gate refuses the compact popover - which in this mode is the "
                      + "whole of the app, since there is no window for the lock overlay to cover")
            check(!controller.debugPopover.isShown,
                  "and no popover is left on screen above the overlay")
        }
    }

    /// The compact-mode lock deadlock's content half: `prepareToShowLocked()`
    /// must show `lockPane` and touch no data-bearing pane or provider, and a
    /// successful `onAttempt` must transition the popover to the real tabs.
    ///
    /// This is the regression test for the captain's own report - before this
    /// fix, a locked compact-mode app had no in-popover path back to unlocked
    /// at all. Reverting `CompactModePopoverController.prepareToShowLocked()`
    /// to a no-op (leaving `renderPane()`'s ordinary unlocked content in
    /// place) makes `debugIsLocked`/`debugTabsRowIsHidden` below fail - the
    /// case actually caught the regression, confirmed by reverting and
    /// restoring it in the same working session (see this PR's description
    /// for the transcript).
    private static func checkLockedShowsAnUnlockFormInsteadOfTabs(_ check: (Bool, String) -> Void) {
        mounted { controller, _ in
            var providerCalls = 0
            controller.todayProvider = { providerCalls += 1; return todayFixture }
            controller.notesProvider = { providerCalls += 1; return notesFixture }
            // Reset after `mounted`'s own unlocked `prepareToShow()` already
            // read the fixtures once for the initial render.
            providerCalls = 0

            controller.prepareToShowLocked()
            controller.view.layoutSubtreeIfNeeded()

            check(controller.debugIsLocked, "the content must know it is showing the lock form")
            check(controller.debugTabsRowIsHidden,
                  "the tab strip must be hidden - there is nothing to switch between while locked")
            check(controller.debugCaptureRowIsHidden,
                  "the capture line must be hidden - nothing may be filed while locked")
            check(!controller.debugLockPane.isHidden, "the lock pane itself must be showing")
            check(controller.debugTodayPane.isHidden && controller.debugNotesPane.isHidden,
                  "neither data pane may be visible while locked - GL-09's whole point")
            check(providerCalls == 0,
                  "prepareToShowLocked() must read no data provider at all - a captain's tasks or "
                      + "notes must never be touched before the password check below succeeds, got "
                      + "\(providerCalls) provider calls")
            // MB-1: the head says it is locked, under a padlock, with no tabs,
            // no ring and no gear, and closes up under its words.
            let head = controller.debugHead
            check(controller.heroWords == .locked && head.debugSymbol == CompactHeroWords.lockedSymbol,
                  "locked, the head is the lock's words under a padlock - got "
                      + "\(head.titleLabel.stringValue), \(head.debugSymbol)")
            check(controller.debugRing.isHidden && controller.debugSettingsButton.isHidden,
                  "and shows neither the Today ring nor the settings gear")
            let headHeight = head.frame.height
            let tabsBottom = controller.debugTabs.frame.height
            check(tabsBottom > 1 && headHeight < 100,
                  "and the head closes up under its words rather than keeping the tabs' room - "
                      + "got a \(headHeight)pt head")
            let column = controller.debugLockPane.debugColumn
            let pane = controller.debugLockPane.bounds
            check(column.frame.width > 1 && column.frame.width <= CompactLockPane.columnWidth + 0.5
                      && abs(column.frame.midX - pane.midX) < 1,
                  "and the form is a centred column at most \(CompactLockPane.columnWidth)pt wide - got "
                      + "\(column.frame) in \(pane)")
            let paneLabels = allSubviews(of: controller.debugLockPane).compactMap { $0 as? NSTextField }
                .filter { !$0.isHiddenOrHasHiddenAncestor }.map { $0.stringValue }
            check(!paneLabels.contains("Grand Line is locked"),
                  "and the lock pane does not say it a second time - got \(paneLabels)")

            var attempts: [String] = []
            var lastCompletion: ((Bool) -> Void)?
            controller.onAttemptUnlock = { password, completion in
                attempts.append(password)
                lastCompletion = completion
            }

            controller.debugLockPane.debugSubmit("wrong")
            check(attempts == ["wrong"], "submitting calls the wired unlock closure with the typed "
                      + "password - got \(attempts)")
            lastCompletion?(false)
            check(controller.debugLockPane.debugErrorLabelText != nil,
                  "a rejected password must say so, mirroring the real lock screen's own error label")
            controller.view.layoutSubtreeIfNeeded()
            let errorFrame = controller.debugLockPane.debugErrorLabel.frame
            let lockColumn = controller.debugLockPane.debugColumn.bounds
            check(errorFrame.width > 1 && errorFrame.width <= lockColumn.width + 0.5
                      && abs(errorFrame.midX - lockColumn.midX) < 1,
                  "and says it centred inside the lock form - got \(errorFrame) in \(lockColumn)")
            check(controller.debugIsLocked,
                  "a rejected password must not leave the locked content - got debugIsLocked == false")

            controller.debugLockPane.debugSubmit("correct")
            check(attempts == ["wrong", "correct"], "and a second attempt is a second real call - got \(attempts)")
            lastCompletion?(true)
            controller.view.layoutSubtreeIfNeeded()

            check(!controller.debugIsLocked,
                  "a successful unlock must transition the popover out of the locked content")
            check(!controller.debugTabsRowIsHidden,
                  "...and back to the real tab strip")
            check(controller.debugLockPane.isHidden,
                  "...with the lock pane itself now hidden")
            check(!controller.debugTodayPane.isHidden,
                  "...showing the tab the popover was already on (Today) - not a second, blank open")
            check(controller.debugHead.titleLabel.stringValue == "2 of 6 done today"
                      && controller.debugHead.debugSymbol == CompactHeroWords.appSymbol
                      && !controller.debugRing.isHidden,
                  "...with the head back on Today's words, the sailboat and the ring - got "
                      + "\(controller.debugHead.titleLabel.stringValue)")
        }
    }

    /// `CompactModeController.prepareContentToShow()` - the decision
    /// `iconClicked()` makes before ever touching `popover.show()` (which a
    /// headless process cannot safely drive through a status item that may
    /// have no real window - `debugPrepareContentToShow()`'s own header).
    ///
    /// This is the controller-side half of the same regression: the old
    /// `iconClicked()` refused outright while locked and never touched
    /// `content` at all, so `content.debugIsLocked` stayed `false` and the
    /// captain got a beep. Reverting `prepareContentToShow()` to that old
    /// shape makes the `debugIsLocked` check below fail.
    private static func checkIconClickedShowsTheLockFormRatherThanRefusing(_ check: (Bool, String) -> Void) {
        withController { controller, setMode in
            let wasLocked = AppLockGate.shared.isLocked
            defer { AppLockGate.shared.setLocked(wasLocked) }
            setMode(true, false)

            AppLockGate.shared.setLocked(true)
            let unlockedWhileLocked = controller.debugPrepareContentToShow()
            check(!unlockedWhileLocked,
                  "locked, the decision must report that it did NOT prepare the real content")
            check(controller.debugContent.debugIsLocked,
                  "...and the content must actually be showing its own lock form - this is the "
                      + "captain's exact report: before this fix, a locked click touched `content` "
                      + "not at all and only played a system beep")

            AppLockGate.shared.setLocked(false)
            let unlockedWhileUnlocked = controller.debugPrepareContentToShow()
            check(unlockedWhileUnlocked,
                  "unlocked, the decision must report that it DID prepare the real content")
            check(!controller.debugContent.debugIsLocked,
                  "...and the content must be back to its ordinary tabs")
        }
    }

    // MARK: MB-1's hero head

    /// Three codes for the Vault head, so "3 codes ready" is drawn over three
    /// real rows rather than asserted over an empty vault.
    private static let codesFixture = ["GitHub", "AWS root", "Okta"].map {
        PoneglyphQuickCode(id: $0, title: $0, account: "captain", totp: VaultTOTP(secret: "JBSWY3DPEHPK3PXP"))
    }

    /// Lavender and Powder, the two registers the board draws.
    private static func boardThemes() -> [HelmTheme] {
        ["lavender", "powder"].compactMap { id in HelmTheme.appThemes.first { $0.id == id } }
    }

    /// The head's words follow the tab, read from the same values the pane
    /// under it renders, and the ring is Today's alone.
    private static func checkTheHeadFollowsTheTab(_ check: (Bool, String) -> Void) {
        let themes = boardThemes()
        check(themes.count == 2, "both board themes exist - got \(themes.map { $0.id })")
        for theme in themes {
            mounted(theme: theme) { controller, _ in
                controller.vaultCodesProvider = { codesFixture }
                controller.vaultUnlockedProvider = { true }
                let head = controller.debugHead
                let expected: [CompactModeTab: CompactHeroWords] = [
                    .today: .today(bridgeFixture, overdue: todayFixture.overdueCount),
                    .notes: .notes(onBoard: notesFixture.count, shown: notesFixture.count),
                    .vault: .vault(codes: codesFixture.count, unlocked: true),
                    .crew: .crew,
                ]
                for tab in CompactModeTab.allCases {
                    controller.debugTabs.debugClickTab(id: tab.rawValue)
                    controller.view.layoutSubtreeIfNeeded()
                    guard let want = expected[tab] else { continue }
                    check(controller.heroWords == want,
                          "\(theme.id) \(tab.title): the head says \(want.headline) - got "
                              + "\(controller.heroWords?.headline ?? "nil")")
                    check(head.titleLabel.stringValue == want.headline
                              && head.subtitleLabel.stringValue == want.detail
                              && head.kickerLabel.stringValue == want.kicker.uppercased(),
                          "\(theme.id) \(tab.title): and paints those words - got "
                              + "\(head.kickerLabel.stringValue) / \(head.titleLabel.stringValue) / "
                              + "\(head.subtitleLabel.stringValue)")
                    check((head.accessibilityLabel() ?? "") == want.spoken,
                          "\(theme.id) \(tab.title): VoiceOver reads the three lines in their own case - got "
                              + "\(head.accessibilityLabel() ?? "nil")")
                    check(controller.debugRing.isHidden == (tab != .today),
                          "\(theme.id) \(tab.title): the ring shows on Today alone")
                    check(head.debugSymbol == CompactHeroWords.appSymbol && !controller.debugSettingsButton.isHidden,
                          "\(theme.id) \(tab.title): the sailboat and the gear stay on every tab")
                }
                check(expected[.vault]?.headline == "3 codes ready"
                          && expected[.notes]?.headline == "2 notes on the board",
                      "\(theme.id): the fixtures really carry counts, so the words above are not empty states")
                controller.debugTabs.debugClickTab(id: CompactModeTab.today.rawValue)
                controller.view.layoutSubtreeIfNeeded()
                check(controller.debugRing.debugLabel == "2/6",
                      "\(theme.id): the Today ring's centre is done over total - got \(controller.debugRing.debugLabel)")
                let ink = head.ink
                let arc = controller.debugRing.debugArcColor.flatMap { NSColor(cgColor: $0) }
                let centre = ringLabel(controller.debugRing)?.textColor
                for (name, color) in [("arc", arc), ("centre", centre)] {
                    let got = color.map { HelmContrast.components($0) } ?? (0, 0, 0)
                    check(componentsMatch(got, HelmContrast.components(ink)),
                          "\(theme.id): the ring's \(name) is painted in the head's ink - got \(got)")
                }
                check(controller.debugSettingsButton.heroInk == ink,
                      "\(theme.id): the gear is a ghost pill in the head's ink")
                // The vault pane ticks its codes while it has some to show.
                controller.popoverDidClose()
            }
        }
    }

    /// The tab strip in the head is the same control in the hero's ink: the
    /// chosen one solid ink, ← → through the pill's own key path move the
    /// tab and the head's words, and the radio roles and values are as before.
    private static func checkTheHeadTabsKeepTheirKeysAndRoles(_ check: (Bool, String) -> Void) {
        let savedOverride = HelmFocusVisibility.overrideForTests
        defer { HelmFocusVisibility.overrideForTests = savedOverride }
        for theme in boardThemes() {
            mounted(theme: theme) { controller, window in
                let tabs = controller.debugTabs
                let head = controller.debugHead
                check(tabs.heroInk == head.ink && tabs.heroSelection == head.deepStop,
                      "\(theme.id): the strip takes the head's ink and its deep stop for the chosen words")
                let g = tabs.debugGeometry()
                if let words = g.activeInk {
                    let r = HelmContrast.ratio(words, head.ink)
                    check(r >= HelmContrast.textTarget - 0.01,
                          "\(theme.id): Today's words clear the floor on the solid ink - got " + String(format: "%.2f", r))
                }
                let pills = tabs.debugPillsForAccessibilityTests()
                check(pills.count == 4 && pills.allSatisfy { $0.accessibilityRole() == .radioButton },
                      "\(theme.id): four radio buttons, as before")
                check(pills.map { ($0.accessibilityValue() as? String) ?? "" }
                          == ["selected", "not selected", "not selected", "not selected"],
                      "\(theme.id): and Today is the selected one")

                HelmFocusVisibility.overrideForTests = true
                window.makeFirstResponder(pills[0])
                func arrow(_ code: UInt16, on pill: HoverHighlightView) {
                    guard let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [],
                                                       timestamp: 0, windowNumber: window.windowNumber,
                                                       context: nil, characters: "",
                                                       charactersIgnoringModifiers: "", isARepeat: false,
                                                       keyCode: code) else { return }
                    pill.keyDown(with: event)
                }
                arrow(124, on: pills[0])
                controller.view.layoutSubtreeIfNeeded()
                check(controller.debugSelectedTab == .notes && window.firstResponder === pills[1],
                      "\(theme.id): → from Today moves the tab and focus to Notes - got \(controller.debugSelectedTab)")
                check(head.titleLabel.stringValue == "2 notes on the board",
                      "\(theme.id): and the head follows it - got \(head.titleLabel.stringValue)")
                let ring = tabs.debugHeroRing
                check(ring.isShowing && !ring.systemRingIsOn,
                      "\(theme.id): a keyed focus draws the ink ring, not the accent one")
                arrow(123, on: pills[1])
                controller.view.layoutSubtreeIfNeeded()
                check(controller.debugSelectedTab == .today && window.firstResponder === pills[0],
                      "\(theme.id): ← goes back to Today - got \(controller.debugSelectedTab)")
                arrow(123, on: pills[0])
                check(controller.debugSelectedTab == .today,
                      "\(theme.id): ← on the first tab stays there, as it always has")
                check(pills.map { ($0.accessibilityValue() as? String) ?? "" }
                          == ["selected", "not selected", "not selected", "not selected"],
                      "\(theme.id): the values follow the selection")
                check(OffScreenProbe.isInvisible(window),
                      "\(theme.id): the popover's window is off every display while focus moves in it")
                window.makeFirstResponder(nil)
            }
        }
    }

    /// The Today pane leaves its header to the head in this host. The Tasks
    /// item's own pane keeps it (the default), asserted against the real
    /// `ShiftMenuBarController` in `TasksMenuBarSelfTest`.
    private static func checkTheTodayPaneLeavesItsHeaderToTheHead(_ check: (Bool, String) -> Void) {
        mounted { controller, _ in
            let bridge = controller.debugTodayPane.debugBridge
            check(!bridge.debugShowsHeader && bridge.header.superview == nil,
                  "the compact popover's Today pane draws no header of its own")
            check(bridge.header.debugProgressText == "2/6",
                  "the header is still configured, so it reads the same wherever it is drawn - got "
                      + "\(bridge.header.debugProgressText ?? "nil")")
            let visible = allSubviews(of: controller.debugTodayPane).compactMap { $0 as? NSTextField }
                .filter { !$0.isHiddenOrHasHiddenAncestor }.map { $0.stringValue }
            check(!visible.contains("Today") && !visible.contains(bridgeFixture.dateText),
                  "and nothing in the pane says Today or the date a second time - got \(visible)")
            let other = TasksBridgePane(showsPin: true)
            check(other.debugShowsHeader,
                  "a pane built the way the Tasks menu-bar item builds it keeps its header")
            let first = controller.debugTodayPane.debugBridge.debugNowCard.convert(
                controller.debugTodayPane.debugBridge.debugNowCard.bounds, to: controller.view)
            let headBottom = controller.debugHead.convert(controller.debugHead.bounds, to: controller.view).minY
            check(headBottom - first.maxY >= 0 && headBottom - first.maxY < 16,
                  "the Now card starts just under the head, where the header used to sit - got a "
                      + "\(headBottom - first.maxY)pt gap")
        }
    }

    /// Everything the head paints, on every chrome palette: the kicker, the
    /// headline and the second line on the lighter stop, the ring's centre,
    /// the chosen tab's words on the ink and the others on their shade.
    private static func checkTheHeadClearsTheFloorOnEveryPalette(_ check: (Bool, String) -> Void) {
        let palettes = HelmContrastSelfTest.everyChromePalette
        var worst = (ratio: Double.greatestFiniteMagnitude, label: "")
        var failures: [String] = []
        mounted { controller, _ in
            let head = controller.debugHead
            for theme in palettes {
                controller.applyTheme(theme)
                guard let palette = head.palette else { failures.append("\(theme.id): no palette"); continue }
                let ground = palette.lighterStop
                func score(_ name: String, _ color: NSColor?, over backdrop: (Double, Double, Double)) {
                    guard let color else { failures.append("\(theme.id) \(name): no colour"); return }
                    let painted = HelmContrast.mix(HelmContrast.components(color), backdrop, Double(color.alphaComponent))
                    let r = HelmContrast.ratio(painted, backdrop)
                    if r < worst.ratio { worst = (r, "\(theme.id) \(name)") }
                    if r < HelmContrast.textTarget - 0.01 {
                        failures.append("\(theme.id) \(name) " + String(format: "%.2f", r))
                    }
                }
                let kickerColor = head.kickerLabel.attributedStringValue.length > 0
                    ? head.kickerLabel.attributedStringValue.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? NSColor
                    : nil
                score("kicker", kickerColor, over: ground)
                score("headline", head.titleLabel.textColor, over: ground)
                score("second line", head.subtitleLabel.textColor, over: ground)
                score("ring", ringLabel(controller.debugRing)?.textColor, over: ground)
                let tabs = controller.debugTabs
                let g = tabs.debugGeometry()
                if let fill = g.activeFill { score("chosen tab", g.activeInk, over: HelmContrast.components(fill)) }
                let fills = tabs.debugPillFills
                let words = tabs.debugPillLabelColors
                for index in 1..<fills.count {
                    let shade = HelmContrast.mix(HelmContrast.components(fills[index]), ground,
                                                 Double(fills[index].alphaComponent))
                    score("tab \(index)", words[index], over: shade)
                }
            }
        }
        check(failures.isEmpty, "every word on the head clears 4.5:1 on every palette - under it: \(failures)")
        check(worst.ratio < 100, "the sweep measured something - worst " + String(format: "%.2f", worst.ratio)
                  + " (\(worst.label)) over \(palettes.count) palettes")
        print("  MB-1 head contrast over \(palettes.count) palettes: weakest " + String(format: "%.2f", worst.ratio)
                  + ":1 (\(worst.label))")
    }

    /// Gotcha (13): nothing in the head holds a width between 500 and
    /// required, and a headline far wider than the popover truncates inside
    /// it rather than pushing it out.
    private static func checkTheHeadHoldsNoWidthFloor(_ check: (Bool, String) -> Void) {
        let long = TasksBridgeDigest(
            dateText: "Wednesday the thirtieth of September in a locale that spells every word out",
            progress: .init(done: 12_345, total: 67_890), streakDays: 1_234, now: nil,
            nothingDueCaption: TasksBridge.nothingScheduledCaption, upNext: [], backlog: [],
            focusChip: nil, followUpChip: nil)
        mounted { controller, window in
            let before = window.frame.width
            controller.bridgeProvider = { long }
            controller.debugRenderPane()
            controller.view.layoutSubtreeIfNeeded()
            let head = controller.debugHead
            check(head.titleLabel.intrinsicContentSize.width + head.kickerLabel.intrinsicContentSize.width
                      > CompactModePopoverController.width,
                  "the long fixture really is wider than the popover, or this proves nothing")
            var offenders: [String] = []
            func scan(_ view: NSView) {
                for constraint in view.constraints where constraint.isActive
                    && constraint.priority.rawValue >= 500 && constraint.priority < .required {
                    switch constraint.firstAttribute {
                    case .width, .leading, .trailing, .left, .right, .centerX:
                        offenders.append("\(type(of: view)) \(constraint.priority.rawValue)")
                    default: break
                    }
                }
                view.subviews.forEach(scan)
            }
            scan(head)
            check(offenders.isEmpty, "the head holds no width between 500 and required - got \(offenders)")
            let floor = HelmSplitPage.floorWidth(of: head)
            print("  MB-1 head floor width \(floor)pt in a \(CompactModePopoverController.width)pt popover")
            check(floor > 0 && floor <= CompactModePopoverController.width,
                  "the head's own floor fits the popover - got \(floor)pt")
            check(abs(head.frame.width - CompactModePopoverController.width) < 0.5
                      && abs(controller.view.frame.width - CompactModePopoverController.width) < 0.5
                      && abs(window.frame.width - before) < 0.5,
                  "and the head, the popover and the window keep their widths - got \(head.frame.width), "
                      + "\(controller.view.frame.width), \(window.frame.width) (was \(before))")
        }
    }

    /// No window this suite opened, the popover's included, is on a display.
    /// The mounted windows are `OffScreenProbe` windows, and the real
    /// `NSPopover` is prepared but never shown (`withController`'s cases).
    ///
    /// The menu bar's own status-item window is left out: the merged status
    /// item is real in `withController`'s cases, as it always has been, and it
    /// lives in the menu bar rather than over the captain's work.
    // MARK: Vegapunk, Phase 6

    /// Waiting on you at the top of the Crew tab: the page's own first rows
    /// and count, drawn only there, asking the desk to read only while it is
    /// on screen, "?" for a read it does not have, and a real click on a row
    /// opens the page on it. Nothing here answers anything.
    private static func checkTheCrewTabListsWhatIsWaitingOnYou(_ check: (Bool, String) -> Void) {
        // The chart suite's fleets, which that suite builds on the main
        // actor, as this one runs.
        let fixtures = MainActor.assumeIsolated {
            (VegapunkSceneSelfTest.mixedSnapshot(), VegapunkSceneSelfTest.chartSnapshot(["grand-line"]))
        }
        guard let fleet = fixtures.0, let quiet = fixtures.1 else {
            check(false, "crew section: the fleet fixtures decode")
            return
        }
        let readAt = Date(timeIntervalSince1970: 1_797_000_000)
        let failedAt = readAt.addingTimeInterval(600)
        let clock: (Date) -> String = { $0 == readAt ? "10:06" : "10:16" }
        func glance(_ reading: VegapunkReading) -> VegapunkReach.Glance {
            VegapunkReach.glance(from: reading, calendar: .current, clock: clock)
        }
        let waiting = VegapunkReach.waitingRows(in: fleet, calendar: .current).map(\.id)
        let first = Array(waiting.prefix(VegapunkReach.glanceRows))
        check(waiting.count > VegapunkReach.glanceRows,
              "crew section: fixture - more calls wait (\(waiting.count)) than the section lists, so it has a "
                  + "\"more\" line")
        check(VegapunkReach.waitingRows(in: quiet, calendar: .current).isEmpty,
              "crew section: fixture - the quiet fleet has nothing waiting")
        // Daylight at a runner's 1x and Dusk at a dev Mac's 2x, so the frames
        // hold wherever the suite runs.
        for (theme, scale) in [(lightTheme(), CGFloat(1)), (darkTheme(), CGFloat(2))] {
            mounted(theme: theme, backingScale: scale) { controller, window in
                check(window.backingScaleFactor == scale,
                      "crew section: fixture - the window lays out at \(window.backingScaleFactor)x, want \(scale)x")
                var shown: VegapunkReach.Glance? = glance(.read(fleet, at: readAt))
                var seen: [Bool] = []
                var opened: [String] = []
                var openedDesk = 0
                var dismissed = 0
                var asked = 0
                controller.waitingGlanceProvider = {
                    asked += 1
                    return shown
                }
                controller.onWaitingSectionSeen = { seen.append($0) }
                controller.onOpenWaitingRow = { opened.append($0) }
                controller.onOpenVegapunk = { openedDesk += 1 }
                controller.onDismiss = { dismissed += 1 }
                let section = controller.waitingSection
                let name = theme.name
                controller.select(.today)
                controller.view.layoutSubtreeIfNeeded()
                check(section.isHiddenOrHasHiddenAncestor && !seen.contains(true),
                      "crew section (\(name)): not on Today, and Today does not ask the desk to read: \(seen)")

                controller.debugTabs.debugClickTab(id: CompactModeTab.crew.rawValue)
                controller.view.layoutSubtreeIfNeeded()
                check(!section.isHiddenOrHasHiddenAncestor && seen.last == true,
                      "crew section (\(name)): a click on the Crew pill shows it and asks the desk to read: \(seen)")
                check(section.debugRowIDs == first,
                      "crew section (\(name)): the page's first rows, in its order: \(section.debugRowIDs)")
                check(section.debugCount == "\(waiting.count)",
                      "crew section (\(name)): the header counts every call: \(section.debugCount)")
                let more = "\(waiting.count - first.count) more in \(PlaceName.of(.vegapunk))"
                check(section.debugNoteText == more + " \u{00B7} Read at 10:06",
                      "crew section (\(name)): the note says how many more and when: "
                          + "\(String(describing: section.debugNoteText))")
                checkTheSectionsFrames(controller, in: window, theme: name, check)

                // A click's own path: the row is what a press at its centre
                // hits, its click recognizer agrees the press is its own
                // (gotcha (20)), and the recognizer's target and action run,
                // as `PageHeroColumnsSelfTest` drives a cell. A down and up
                // sent through this probe window reached no recognizer
                // (measured), so the press is not sent that way.
                if let id = first.first, let row = section.debugRow(id) {
                    let point = ConnectionsCardsSelfTest.centre(of: row)
                    let hit = window.contentView?.superview?.hitTest(point)
                    check(hit === row || hit?.isDescendant(of: row) == true,
                          "crew section (\(name)): fixture - a click on the row hits it "
                              + "(\(hit.map { String(describing: type(of: $0)) } ?? "nothing"))")
                    let click = row.gestureRecognizers.compactMap { $0 as? NSClickGestureRecognizer }.first
                    let press = NSEvent.mouseEvent(
                        with: .leftMouseDown, location: point, modifierFlags: [],
                        timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                        context: nil, eventNumber: 0, clickCount: 1, pressure: 1)
                    var takes = false
                    if let click, let press {
                        takes = click.delegate?.gestureRecognizer?(click, shouldAttemptToRecognizeWith: press) != false
                    }
                    check(takes, "crew section (\(name)): the row's click recognizer takes a press on its body")
                    if let click, let target = click.target as? NSObject, let action = click.action {
                        _ = target.perform(action, with: click)
                    }
                    check(opened == [id] && dismissed == 1,
                          "crew section (\(name)): a click on a row opens the page on it and closes the popover: "
                              + "\(opened), closed \(dismissed)")
                }
                let closedBefore = dismissed
                section.openButton.performClick(nil)
                check(openedDesk == 1 && dismissed == closedBefore + 1,
                      "crew section (\(name)): Open \(PlaceName.of(.vegapunk)) opens the page and closes the popover")

                // GL-14: a read that failed counts "?", with or without an
                // empty list behind it, and a real zero says so.
                shown = glance(.failed(.notJSON, at: failedAt, last: nil, lastReadAt: nil))
                controller.waitingReadingChanged()
                check(section.debugCount == "?" && section.debugRowIDs.isEmpty
                        && section.debugStateText?.hasPrefix("Couldn\u{2019}t read the fleet.") == true,
                      "crew section (\(name)): a failed first read draws \"?\" and says why: \(section.debugCount), "
                          + "\(String(describing: section.debugStateText))")
                shown = glance(.failed(.notJSON, at: failedAt, last: quiet, lastReadAt: readAt))
                controller.waitingReadingChanged()
                check(section.debugCount == "?"
                        && section.debugStateText?.hasPrefix("Couldn\u{2019}t read the fleet.") == true
                        && section.debugNoteText == "Nothing was waiting on you when it was last read, at 10:06.",
                      "crew section (\(name)): a failed refresh over nothing waiting draws \"?\", as the menu bar "
                          + "does, never \"0\": \(section.debugCount), \(String(describing: section.debugStateText))")
                shown = glance(.read(quiet, at: readAt))
                controller.waitingReadingChanged()
                check(section.debugCount == "0" && section.debugStateText == "Nothing is waiting on you.",
                      "crew section (\(name)): a read with nothing waiting says so, with a real zero")

                // Off the Crew tab, a read is not drawn and the desk is told.
                controller.select(.today)
                let before = asked
                controller.waitingReadingChanged()
                check(asked == before && seen.last == false && section.isHiddenOrHasHiddenAncestor,
                      "crew section (\(name)): off the Crew tab a read draws nothing and asks for nothing: \(seen)")
                // No firstmate home, the desk hidden, or the app locked on
                // the section's own case: no section at all.
                shown = glance(.noHome(path: "/x"))
                controller.select(.crew)
                check(section.isHiddenOrHasHiddenAncestor, "crew section (\(name)): no firstmate home, no section")
                shown = nil
                controller.select(.today)
                controller.select(.crew)
                check(section.isHiddenOrHasHiddenAncestor,
                      "crew section (\(name)): a provider that says no (locked, or the desk hidden) draws none")
                shown = glance(.read(fleet, at: readAt))
                controller.select(.today)
                controller.select(.crew)
                check(!section.isHiddenOrHasHiddenAncestor && seen.last == true,
                      "crew section (\(name)): fixture - back on screen before the lock")
                controller.prepareToShowLocked()
                check(section.isHiddenOrHasHiddenAncestor && seen.last == false,
                      "crew section (\(name)): the locked popover hides it and stops the reads: \(seen)")
                let lockedAsks = asked
                controller.waitingReadingChanged()
                check(asked == lockedAsks && section.isHiddenOrHasHiddenAncestor,
                      "crew section (\(name)): locked, a new read draws nothing and asks for nothing")
                controller.prepareToShow()
                controller.select(.crew)
                check(seen.last == true, "crew section (\(name)): fixture - unlocked on the Crew tab again")
                controller.popoverDidClose()
                check(seen.last == false, "crew section (\(name)): closing the popover stops the reads: \(seen)")
            }
        }
    }

    /// Vegapunk, Phase 6: the count of calls on the merged item, through the
    /// controller's own wiring. `CompactModeSelfTest` asserts the policy in
    /// every state, and passes with every observer below deleted. What only
    /// this can see is that the lock, the Mac's screens, the sidebar and the
    /// switch each reach the title and the desk's demand, and that a failed
    /// read is painted "?", never nothing (GL-14).
    private static func checkTheMenuBarCountFollowsTheDesk(_ check: (Bool, String) -> Void) {
        withController { controller, _ in
            let wasLocked = AppLockGate.shared.isLocked
            let savedCount = AppSettings.shared.vegapunkMenuBarCount
            let savedHidden = AppSettings.shared.hiddenModules
            defer {
                controller.debugPostScreens(awake: true)
                AppSettings.shared.vegapunkMenuBarCount = savedCount
                AppSettings.shared.hiddenModules = savedHidden
                AppLockGate.shared.setLocked(wasLocked)
            }
            AppLockGate.shared.setLocked(false)
            AppSettings.shared.vegapunkMenuBarCount = true
            AppSettings.shared.hiddenModules = savedHidden.subtracting([.vegapunk])
            // The merged item without the mode, which is every captain's
            // default (`withController` starts from separate icons).
            AppSettings.shared.menuBarSeparateItems = false
            controller.refresh()

            let readAt = Date(timeIntervalSince1970: 1_800_000_000)
            var count = VegapunkReach.Count.waiting(2, readAt: readAt, failedAt: nil)
            var asked = 0
            var seen: [Bool] = []
            controller.vegapunkCountProvider = {
                asked += 1
                return count
            }
            controller.onWaitingCountSeen = { seen.append($0) }
            check(controller.debugStatusItemIsVisible && seen == [true],
                  "count wiring: the merged item, its count on and the app unlocked, says the count is seen: \(seen)")

            // The title needs a real status-bar button, which a process that
            // never runs `NSApp.run()` is not promised. Skipped loudly, as the
            // overdue badge's own check is, rather than passed quietly.
            let button = controller.debugHasStatusButton
            func title(_ expected: String, _ what: String) {
                guard button else { return }
                controller.refreshBadge()
                let drawn = controller.debugStatusItemTitle
                check(drawn == expected, "count wiring: \(what) - got \"\(drawn)\"")
            }
            if !button {
                SelfTestAssertions.reportPass(
                    "count wiring: skipped the title checks, because this process got no status-bar button "
                        + "(no `NSApp.run()`). `CompactModeSelfTest` asserts the title function itself")
            }
            title(" 2", "two calls waiting are drawn beside the glyph")
            count = .unknown(failedAt: readAt)
            title(" ?", "GL-14: a read that failed with no count to trust is drawn \"?\", never nothing")
            check(!button || controller.debugStatusItemToolTip.contains("not known"),
                  "count wiring: and its tooltip says the count is not known - got "
                      + "\"\(controller.debugStatusItemToolTip)\"")
            count = .clear(readAt: readAt)
            title("", "a read that said nothing waits draws nothing")
            count = .waiting(2, readAt: readAt, failedAt: nil)

            // GL-09, through the gate's own observer.
            let askedUnlocked = asked
            AppLockGate.shared.setLocked(true)
            check(seen.last == false, "count wiring: locked, the count is not seen, so the desk reads nothing for it: \(seen)")
            title("", "locked, no count is drawn")
            check(asked == askedUnlocked,
                  "count wiring: and the count is not even asked for while locked (\(asked - askedUnlocked) times)")
            AppLockGate.shared.setLocked(false)
            check(seen.last == true, "count wiring: unlocked, it is seen again: \(seen)")

            // GL-13: the Mac's screens asleep hide the menu bar.
            controller.debugPostScreens(awake: false)
            check(seen.last == false, "count wiring: with the screens asleep the count is not seen: \(seen)")
            controller.debugPostScreens(awake: true)
            check(seen.last == true, "count wiring: and awake again, it is: \(seen)")

            // The desk hidden from the sidebar has no count, as it has no row.
            AppSettings.shared.hiddenModules = savedHidden.union([.vegapunk])
            check(seen.last == false, "count wiring: with the desk hidden from the sidebar the count is not seen: \(seen)")
            title("", "and none is drawn")
            AppSettings.shared.hiddenModules = savedHidden.subtracting([.vegapunk])
            check(seen.last == true, "count wiring: listed again, it is seen: \(seen)")

            // Settings' switch, through `refresh()` as Settings calls it.
            AppSettings.shared.vegapunkMenuBarCount = false
            controller.refresh()
            check(seen.last == false, "count wiring: switched off, the count is not seen: \(seen)")
            title("", "and none is drawn")
            AppSettings.shared.vegapunkMenuBarCount = true
            controller.refresh()
            check(seen.last == true, "count wiring: switched on again, it is seen: \(seen)")

            // Separate icons: no merged item, so no count.
            AppSettings.shared.menuBarSeparateItems = true
            controller.refresh()
            check(seen.last == false && !controller.debugStatusItemIsVisible,
                  "count wiring: with separate icons there is no merged item, and no count is seen: \(seen)")
        }
    }

    /// The section sits above the crew pane at the popover's width, its rows
    /// whole inside it, and the popover keeps its one size and opens at the
    /// top of the tab, where the section is.
    private static func checkTheSectionsFrames(_ controller: CompactModePopoverController, in window: NSWindow,
                                               theme: String, _ check: (Bool, String) -> Void) {
        // One device pixel: a frame rounds by up to that much at 1x.
        let pixel = 1 / window.backingScaleFactor
        let section = controller.waitingSection
        let crew = controller.crewPane.view
        let above = section.convert(section.bounds, to: nil)
        let below = crew.convert(crew.bounds, to: nil)
        check(above.minY >= below.maxY - pixel && above.height > 1,
              "crew section (\(theme)): above the crew pane: \(above) over \(below)")
        check(abs(section.frame.width - CompactModePopoverController.width) < pixel,
              "crew section (\(theme)): at the popover's width: \(section.frame.width)")
        for id in section.debugRowIDs {
            guard let row = section.debugRow(id) else { continue }
            let frame = row.convert(row.bounds, to: section)
            let inside = section.bounds.insetBy(dx: -pixel, dy: -pixel).contains(frame)
            check(inside && frame.height > 1, "crew section (\(theme)): row \(id) is whole inside it: \(frame)")
        }
        check(abs(controller.view.frame.height - CompactModePopoverController.height) < pixel,
              "crew section (\(theme)): the popover keeps its one height: \(controller.view.frame.height)")
        check(controller.debugBodyScroll.contentView.bounds.origin.y < pixel,
              "crew section (\(theme)): the tab opens at its top, on the section")
    }

    private static func checkNothingThisSuiteOpenedIsOnADisplay(_ check: (Bool, String) -> Void) {
        let shown = NSApplication.shared.windows.filter { window in
            window.isVisible && !OffScreenProbe.isInvisible(window)
                && !String(describing: type(of: window)).contains("StatusBar")
        }
        let described = shown.map { String(describing: type(of: $0)) + " " + NSStringFromRect($0.frame) }
        check(shown.isEmpty, "no window of this suite is visible on a display - got \(described)")
    }

    // MARK: Helpers

    /// The ring's centre label as painted: the gauge's own text field.
    private static func ringLabel(_ ring: HelmRingGauge) -> NSTextField? {
        allSubviews(of: ring).compactMap { $0 as? NSTextField }.first
    }

    private static func allSubviews(of view: NSView) -> [NSView] {
        view.subviews + view.subviews.flatMap { allSubviews(of: $0) }
    }

    /// Element-wise colour equality. Deliberately not a contrast ratio: see
    /// `checkUrgencyIsPaintedNotJustStated` for why that is not a colour
    /// check.
    private static func componentsMatch(_ a: (r: Double, g: Double, b: Double),
                                        _ b: (r: Double, g: Double, b: Double)) -> Bool {
        abs(a.r - b.r) < 0.01 && abs(a.g - b.g) < 0.01 && abs(a.b - b.b) < 0.01
    }
}

#endif
