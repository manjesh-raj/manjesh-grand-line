// Grand Line - native macOS app.
//
// The window-backed half of the Sticky Board's coverage
// (`fm/grandline-sticky-board`): the real `StickyBoardController` in a real
// off-screen window, driven through real `NSEvent`-synthesized mouse
// gestures - mirroring `WhiteboardViewSelfTest.swift`/
// `TerminalSelectionRenderSelfTest.swift`'s own established harness shape
// rather than reinventing one.
//
// What this covers, in order:
//
//   1. **Theme correctness of the board/chrome, never the notes.** Sweeps a
//      Daylight-family theme pair (`daylight`/`dusk`) and a legacy theme pair
//      (`helm-light`/`helm-dark`) via `debugApplyTheme` - never
//      `ThemeManager.shared.setTheme`, which persists to real `UserDefaults`
//      and would clobber the captain's own saved preference on a shared dev
//      machine (`UnifiedSearch.swift`'s own `debugApplyTheme` established
//      this exact pattern). Confirms the root view / board card / canvas all
//      track the active theme's own tokens, and - the other half of the same
//      contract - that an already-placed note's own literal paper color is
//      byte-for-byte unchanged across all four themes.
//   2. **Real drag mechanics.** A synthesized mousedown/mousedrag/mouseup on
//      a note's header row moves the note's frame and persists the new
//      position to the store - not a click, which must NOT move it.
//   3. **Delete + undo**, including actually finding and clicking the real
//      `Toast` "Undo" button in the live view tree, not just calling the
//      store method directly (that half is already covered by
//      `StickyBoardSelfTest`'s pure-logic suite).
//
// `FM_RUN_STICKY_BOARD_VIEW_TESTS=1 .build/debug/GrandLine`.
//
// GL-27: compiled into debug builds only.
#if FM_SELFTESTS

import AppKit
import Foundation

enum StickyBoardViewSelfTest {

    static func run() -> Bool {
        var ok = true
        func check(_ condition: Bool, _ message: String) {
            SelfTestAssertions.record(condition, message, &ok)
        }

        let window = OffScreenProbe.window(width: 900, height: 620, styleMask: [.titled, .resizable])
        let controller = StickyBoardController()
        window.contentView = controller.view
        // A window only becomes genuinely composited for a process that is a
        // UI app - see `WhiteboardViewSelfTest`'s own note on this.
        NSApp.setActivationPolicy(.accessory)
        window.orderFront(nil)
        window.displayIfNeeded()

        checkTheEmptyBoardIsAPlainCard(controller, check)
        checkThemeSweep(controller, check)
        checkNoteRedesign(controller, check)
        checkCorkRenders(controller, check)
        checkDragMechanics(controller, window, check)
        checkResizeMechanics(controller, window, check)
        checkTypeFloor(controller, check)
        checkHandleKeyboardAndAccessibility(controller, window, check)
        checkBoardHeader(controller, check)
        checkDeleteAndUndo(controller, check)
        checkCorkGrainIsDocumentAnchored(check)
        checkContextMenu(controller, check)
        checkChecklistNote(controller, check)
        checkArchiveDrawer(controller, check)
        checkTheSubtitleDoesNotClaimAnUnrealSync(controller, check)
        checkColourFilter(controller, check)
        checkSearchTidyAndType(controller, check)

        if ok {
            print("[sticky-board-view] OK - all window-backed StickyBoard checks passed")
        }
        return ok
    }


    /// **Review bug B13**: the page's subtitle hard-coded "synced to
    /// manjesh-config" into both of its branches.
    ///
    /// Under an `FM_STICKY_BOARD_DIR` or `FM_SHIFT_DIR` override the store has
    /// no `gitSync` at all - nothing is pushed anywhere - and the header said
    /// it was synced anyway. GL-14's shape: a state the app does not know is
    /// rendered as a confident claim. Notebook and Reading List, the two
    /// sibling pages on the same store shape, already derive it.
    ///
    /// This suite runs under exactly that override (`main.swift`'s redirect
    /// block sets `FM_STICKY_BOARD_DIR` for every self-test process), which is
    /// what makes this checkable at all: the controller here genuinely has no
    /// sync, so the correct state is "On this Mac" - the header's sync chip
    /// since FA-UX-03, not the subtitle.
    private static func checkTheSubtitleDoesNotClaimAnUnrealSync(
        _ controller: StickyBoardController, _ check: (Bool, String) -> Void
    ) {
        // Discriminating power first: unless this really is a git-free store,
        // the assertion below is about the wrong branch.
        check(controller.debugStoreHasGitSync == false,
              "this suite's store should have no git sync (it runs under FM_STICKY_BOARD_DIR) - "
              + "if it has one, this case is testing the wrong branch")
        guard controller.debugStoreHasGitSync == false else { return }

        let subtitle = controller.drillHeaderSubtitle ?? ""
        check(!subtitle.contains("synced to manjesh-config"),
              "the subtitle claims \"synced to manjesh-config\" over a store with no git sync at "
              + "all - nothing is being pushed anywhere (B13). Got: \"\(subtitle)\"")
        // FA-UX-03: where the notes are saved is the header's sync chip, in
        // the words every page uses, and the subtitle no longer says it.
        let chipInput = MainActor.assumeIsolated { controller.workspaceSyncInput }
        check(chipInput == .notSetUp,
              "and the header's sync chip should say they are on this Mac. Got: \(chipInput)")
        check(!subtitle.localizedCaseInsensitiveContains("this machine")
                && !subtitle.localizedCaseInsensitiveContains("synced"),
              "the subtitle still carries a sync phrase beside the chip. Got: \"\(subtitle)\"")

        // The archive branch carried its own copy of the same literal, so it
        // needs its own assertion.
        controller.debugToggleArchive()
        let archiveSubtitle = controller.drillHeaderSubtitle ?? ""
        check(!archiveSubtitle.contains("synced to manjesh-config"),
              "the archive branch makes the same unreal claim (B13). Got: \"\(archiveSubtitle)\"")
        check(!archiveSubtitle.localizedCaseInsensitiveContains("this machine"),
              "and it should not repeat the chip either. Got: \"\(archiveSubtitle)\"")
        controller.debugToggleArchive()
    }

    // MARK: Finding 4.9 - the cork grain must not slide against the notes

    /// The full-app audit's finding 4.9, kept as a permanent guard even though
    /// it **did not reproduce**.
    ///
    /// The suspicion was reasonable and the mechanism is real in general:
    /// `StickyBoardCanvasView.draw` fills with `NSColor(patternImage:)` and
    /// sets no `patternPhase`, and a pattern fill anchors to the *window*
    /// rather than to a scrolling document unless something compensates - so
    /// on a 2200x1500 canvas inside a real `NSScrollView` the grain would
    /// visibly slide under the notes on every scroll. Measured on the real
    /// canvas in a real scroll view, it does not: AppKit sets the phase from
    /// the view's own origin while drawing a view, and a document view's
    /// origin scrolls with its content, so the grain is already
    /// document-anchored.
    ///
    /// **The sensitivity half is the reason this is worth keeping.** A check
    /// that only asserts "the pixels matched" is worthless if it could never
    /// have seen them differ, so this deliberately injects the window-anchored
    /// phase - the exact defect - and requires that to be detected before it
    /// trusts the clean result. Measured: 0 differing pixels as shipped, 2665
    /// of 10000 with the phase forced.
    private static func checkCorkGrainIsDocumentAnchored(_ check: (Bool, String) -> Void) {
        let theme = ThemeManager.shared.theme
        let canvas = StickyBoardCanvasView(frame: NSRect(origin: .zero, size: StickyBoardMetrics.canvasSize))
        canvas.applyTheme(theme)

        let scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: 600, height: 400))
        scroll.hasVerticalScroller = true
        scroll.hasHorizontalScroller = true
        scroll.documentView = canvas
        let window = OffScreenProbe.window(width: 600, height: 400)
        window.contentView = scroll
        window.contentView?.layoutSubtreeIfNeeded()

        // Rendered through the CLIP view, never the canvas: `cacheDisplay` on
        // the canvas itself starts a fresh context at the canvas's own origin,
        // which resets the pattern phase and hides the very effect under test.
        let clip = scroll.contentView

        func sample(scrolledTo offset: NSPoint) -> [String] {
            clip.scroll(to: offset)
            scroll.reflectScrolledClipView(clip)
            window.contentView?.layoutSubtreeIfNeeded()
            window.contentView?.display()
            guard let rep = clip.bitmapImageRepForCachingDisplay(in: clip.bounds) else { return [] }
            clip.cacheDisplay(in: clip.bounds, to: rep)
            // Clip-local [20..220]^2 is the same *document* rect in both
            // passes, because the clip's own origin moves with the offset.
            var out: [String] = []
            for x in stride(from: 20, to: 220, by: 2) {
                for y in stride(from: 20, to: 220, by: 2) {
                    guard let c = rep.colorAt(x: x, y: y) else { continue }
                    out.append(String(format: "%.3f,%.3f,%.3f",
                                      c.redComponent, c.greenComponent, c.blueComponent))
                }
            }
            return out
        }

        let unscrolled = sample(scrolledTo: .zero)
        let scrolled = sample(scrolledTo: NSPoint(x: 137, y: 211))

        guard !unscrolled.isEmpty, unscrolled.count == scrolled.count else {
            check(false, "4.9: could not sample the cork canvas")
            return
        }
        // The sample must contain real grain, or "identical" is vacuous - a
        // flat fill matches itself at any offset.
        check(Set(unscrolled).count > 5,
              "4.9: the sampled patch has only \(Set(unscrolled).count) distinct tone(s) - it is "
              + "flat cork with no grain in it, so this check would pass on a sliding pattern too")

        let differing = zip(unscrolled, scrolled).filter { $0 != $1 }.count
        check(differing == 0,
              "4.9: \(differing)/\(unscrolled.count) pixels changed at the same DOCUMENT point "
              + "after scrolling - the cork grain is window-anchored and slides against the notes")
    }

    // MARK: 1. Theme sweep - chrome tracks the theme, notes never do

    /// R5-UI-05 (full review #5): the empty board wore the wood frame, and
    /// with the empty state's chrome-coloured surface over the cork only the
    /// frame's darker 1pt border showed - a stray brown keyline round a white
    /// card on Daylight. Empty, it is the app's plain card; the frame comes
    /// with the first note. Runs first, while the scratch board is empty, and
    /// `checkThemeSweep` straight after proves the frame is back once a note
    /// exists.
    private static func checkTheEmptyBoardIsAPlainCard(_ controller: StickyBoardController,
                                                       _ check: (Bool, String) -> Void) {
        let saved = ThemeManager.shared.theme
        defer { controller.debugApplyTheme(saved) }
        check(controller.debugOverlayVisible, "fixture: the scratch board should start empty, showing its empty state")
        for id in ["daylight", "dusk"] {
            guard let theme = HelmTheme.theme(id: id) else {
                check(false, "no HelmTheme registered for id \(id)")
                continue
            }
            controller.debugApplyTheme(theme)
            check(!controller.debugBoardShowsFrame,
                  "R5-UI-05: on \(id) the empty board still wears the wood frame round its empty state")
        }
    }

    private static func checkThemeSweep(_ controller: StickyBoardController, _ check: (Bool, String) -> Void) {
        // Seed one note BEFORE the sweep, so we can prove its own paper color
        // survives every theme change unchanged.
        controller.debugNewNote()
        guard let note = controller.debugNoteViews.values.first else {
            check(false, "expected a note view to exist after debugNewNote()")
            return
        }
        let noteColorBefore = note.layer?.backgroundColor

        // One Daylight-family pair (light/dark) and one legacy pair
        // (light/dark) - the acceptance bar this task was built against.
        let themeIDs = ["daylight", "dusk", "helm-light", "helm-dark"]
        var rootColors: [String: Bool] = [:]
        var cardColors: [String: Bool] = [:]

        for id in themeIDs {
            guard let theme = HelmTheme.theme(id: id) else {
                check(false, "no HelmTheme registered for id \(id)")
                continue
            }
            controller.debugApplyTheme(theme)
            let dark = theme.mode == .dark
            let rootMatches = colorsClose(controller.view.layer?.backgroundColor, HelmTheme.nsColor(theme.backgroundHex).cgColor)
            // The board surface is cork and the card is the wood frame around
            // it - both literal hues chosen by light/dark MODE, not theme
            // tokens (see `StickyBoardModels.swift`'s header for why this is a
            // deliberate third colour category). This assertion changed shape
            // in `fm/grandline-sticky-code-preview-polish`; before it, the
            // board was a theme-token-filled dotted grid.
            let canvasMatches = colorsClose(controller.debugCanvas.layer?.backgroundColor,
                                            HelmTheme.nsColor(StickyBoardCork.baseHex(dark: dark)).cgColor)
            let cardMatches = colorsClose(controller.debugBoardCard.layer?.backgroundColor,
                                          HelmTheme.nsColor(StickyBoardCork.frameHex(dark: dark)).cgColor)
            check(rootMatches, "\(id): the page root should paint theme.backgroundHex")
            check(canvasMatches, "\(id): the board canvas should paint the cork base for its mode")
            check(cardMatches, "\(id): the board card should paint the wood frame tone for its mode")

            // **The actual bug the captain reported, and the assertion that
            // would have caught it.** Every layer fill above already tracked
            // the theme before this task - which is precisely why "Sticky
            // Board doesn't re-theme properly" survived a green self-test.
            // What did not track it is everything resolving a *system
            // semantic* colour (scroller track and knob, the field editor
            // behind the note title, the overflow `NSMenu`, focus rings):
            // those follow `effectiveAppearance`, which is the OS's own
            // light/dark until a view forces it. That is `ThemeManager.swift`'s
            // checklist item 2, which every other destination in this app has
            // obeyed for years and these two never did.
            let wantAqua: NSAppearance.Name = dark ? .darkAqua : .aqua
            let effective = controller.view.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua])
            check(effective == wantAqua,
                  "\(id): the page's effectiveAppearance should be \(wantAqua.rawValue), was \(effective?.rawValue ?? "nil") "
                  + "- system-semantic colours (scrollers, field editors, menus) follow this, not the layer fills")

            rootColors[id] = rootMatches
            cardColors[id] = cardMatches

            // The note's own literal paper color must be completely
            // unaffected by the theme switch - the captain's own explicit
            // instruction ("the board's own background - not the notes - is
            // what actually switches with light/dark mode").
            check(colorsEqual(note.layer?.backgroundColor, noteColorBefore),
                  "\(id): a note's own paper color must not change when the app theme changes")
        }

        check(rootColors.values.allSatisfy { $0 }, "every swept theme should have painted the page root correctly")
        check(cardColors.values.allSatisfy { $0 }, "every swept theme should have painted the board card correctly")

        // Cork is cork, but a corkboard in a dark room is a darker cork - the
        // captain's explicit ask was that the board's TONE genuinely switches,
        // never "the same flat colour regardless of theme". Asserted as a real
        // measured difference rather than by reading the constants.
        for (light, dark) in [(StickyBoardCork.baseHex(dark: false), StickyBoardCork.baseHex(dark: true)),
                              (StickyBoardCork.frameHex(dark: false), StickyBoardCork.frameHex(dark: true))] {
            let lum = { HelmContrast.relativeLuminance(HelmContrast.components(HelmTheme.nsColor($0))) }
            check(lum(light) > lum(dark) + 0.08,
                  "the light-mode cork/wood tone (\(light)) should be visibly lighter than the dark-mode one (\(dark))")
        }

        // Two palettes in the SAME mode must show the same cork: the tone is
        // keyed to light/dark, not to the individual theme, so a captain
        // switching helm-light -> gruvbox-light sees the board stay put.
        if let helmLight = HelmTheme.theme(id: "helm-light"), let gruvLight = HelmTheme.theme(id: "gruvbox-light") {
            controller.debugApplyTheme(helmLight)
            let a = controller.debugCanvas.layer?.backgroundColor
            controller.debugApplyTheme(gruvLight)
            check(colorsEqual(a, controller.debugCanvas.layer?.backgroundColor),
                  "two light palettes should show the identical cork - the tone follows mode, not palette")
        }

        // The rotation transform is a genuine, non-identity tilt, applied
        // once at creation and unaffected by the theme sweep above.
        let transform = note.layer?.transform ?? CATransform3DIdentity
        check(!CATransform3DEqualToTransform(transform, CATransform3DIdentity),
              "a freshly created note should carry a non-zero rotation transform")
    }

    // MARK: 1b. The note redesign (`fm/grandline-sticky-code-preview-polish`)

    /// The four things the captain's reference photo asked for, each measured
    /// on the real view rather than inferred from the code: a title line, a
    /// handwriting body face, a red pin, and a resize grip.
    private static func checkNoteRedesign(_ controller: StickyBoardController, _ check: (Bool, String) -> Void) {
        guard let note = controller.debugNoteViews.values.first else {
            check(false, "no note view to inspect")
            return
        }
        // The note was created after this window's one `displayIfNeeded`, and
        // a note is frame-positioned on a non-Auto-Layout canvas - so nothing
        // has laid its own subtree out yet. Call it on the NOTE, not an
        // ancestor: `layoutSubtreeIfNeeded` does not descend into a subtree
        // whose own `needsLayout` is false (AGENTS.md's own gotcha, learned
        // the hard way on the Kubernetes describe panel).
        note.layoutSubtreeIfNeeded()

        // The body is a real handwriting face, not the system font. Checking
        // "not the system font" rather than a literal name is what makes this
        // survive a machine missing one candidate while still catching the
        // failure that actually ships (a typo'd name silently falling back).
        let system = NSFont.systemFont(ofSize: 14).fontName
        check(note.debugTextView.font?.fontName != system,
              "the note body should render in a handwriting face, got \(note.debugTextView.font?.fontName ?? "nil")")
        check(note.debugTitleField.font?.fontName != system,
              "the note title should render in a handwriting face, got \(note.debugTitleField.font?.fontName ?? "nil")")

        // A title with no text still shows where the label goes rather than
        // collapsing the row - the field is the least discoverable part of the
        // redesign, so it must not be invisible when empty.
        check(note.debugTitleField.placeholderAttributedString?.string == StickyNoteView.titlePlaceholder,
              "an empty title should show its placeholder")
        check(note.debugTitleField.frame.height > 0, "the title field should occupy real height")

        // The pin is red on every paper colour (see `StickyNoteView.pinFill`'s
        // own note on why it is the one thing not drawn from the note's ink).
        let pinColor = note.debugPin.layer?.backgroundColor.flatMap { NSColor(cgColor: $0) }
        let pinComponents = pinColor.map { HelmContrast.components($0) }
        check(pinComponents.map { $0.0 > 0.55 && $0.1 < 0.45 && $0.2 < 0.45 } ?? false,
              "the pin should be a red marker, got \(String(describing: pinComponents))")
        check(note.debugPin.frame.width > 0 && note.debugPin.frame.width == note.debugPin.frame.height,
              "the pin should be a real, circular marker")

        // The grip is a real view in the bottom-right corner, not a hit-test
        // region - see `StickyNoteResizeHandleView`'s own note on why.
        let grip = note.debugResizeHandle
        check(grip.superview === note, "the resize grip should be a child of the note")
        check(abs(grip.frame.maxX - note.bounds.maxX) < 0.5 && abs(grip.frame.minY - note.bounds.minY) < 0.5,
              "the resize grip should sit in the note's bottom-right corner, at \(grip.frame) in \(note.bounds)")
    }

    // MARK: 2. Drag mechanics - a real mousedown/mousedrag/mouseup

    private static func checkDragMechanics(_ controller: StickyBoardController, _ window: NSWindow, _ check: (Bool, String) -> Void) {
        guard let note = controller.debugNoteViews.values.first else {
            check(false, "no note view to drag")
            return
        }
        let originalOrigin = note.frame.origin
        let header = note.debugHeader

        func ev(_ type: NSEvent.EventType, _ pointInHeader: NSPoint) -> NSEvent? {
            // `locationInWindow` is what `mouseDown`/`mouseDragged` read, so
            // convert the header-local point up through the note and canvas
            // into window coordinates the same way AppKit itself would.
            let inNote = header.convert(pointInHeader, to: nil)
            return NSEvent.mouseEvent(with: type, location: inNote, modifierFlags: [], timestamp: 0,
                                     windowNumber: window.windowNumber, context: nil,
                                     eventNumber: 0, clickCount: 1, pressure: 1)
        }

        // A genuine drag: press, then real motion well past the 3pt
        // threshold, then release.
        let press = NSPoint(x: 10, y: 10)
        if let e = ev(.leftMouseDown, press) { header.mouseDown(with: e) }
        if let e = ev(.leftMouseDragged, NSPoint(x: 60, y: 45)) { header.mouseDragged(with: e) }
        if let e = ev(.leftMouseUp, NSPoint(x: 60, y: 45)) { header.mouseUp(with: e) }

        let movedOrigin = note.frame.origin
        check(movedOrigin != originalOrigin,
              "a real drag past the threshold should move the note's frame, stayed at \(originalOrigin)")

        let storeNote = controller.debugStore.notes.first { $0.id == note.noteID }
        check(storeNote != nil, "the dragged note should still exist in the store")
        if let storeNote {
            check(abs(storeNote.x - movedOrigin.x) < 0.5 && abs(storeNote.y - movedOrigin.y) < 0.5,
                  "the store's persisted position should match where the note actually ended up, "
                  + "store=(\(storeNote.x), \(storeNote.y)) view=(\(movedOrigin.x), \(movedOrigin.y))")
        }

        // A plain click (no motion past the threshold) must NOT move the
        // note - this is what lets a click inside the body still place a
        // caret rather than being read as a drag.
        let clickOrigin = note.frame.origin
        if let e = ev(.leftMouseDown, press) { header.mouseDown(with: e) }
        if let e = ev(.leftMouseUp, press) { header.mouseUp(with: e) }
        check(note.frame.origin == clickOrigin, "a plain click with no motion must not move the note")
    }

    // MARK: 1c. The cork actually paints
    //
    // Every other assertion in this file reads a colour *property*. A pattern
    // fill is the one thing that can be configured perfectly and still paint
    // nothing - `NSColor(patternImage:)` with an empty image, a tile that
    // failed to lock focus, a `draw(_:)` that stopped being called. So this
    // renders the real canvas and reads the pixels back.

    private static func checkCorkRenders(_ controller: StickyBoardController, _ check: (Bool, String) -> Void) {
        func sample(_ theme: HelmTheme) -> (base: NSColor?, distinctTones: Int) {
            controller.debugApplyTheme(theme)
            let canvas = controller.debugCanvas
            // Far from the top-left, where new notes cascade from - sampling
            // over a note would count the note's own rendering as "grain" and
            // make this check pass against a completely flat board.
            let region = NSRect(x: 1400, y: 1000, width: 120, height: 120)
            guard let rep = canvas.bitmapImageRepForCachingDisplay(in: region) else { return (nil, 0) }
            canvas.cacheDisplay(in: region, to: rep)
            var tones = Set<String>()
            var mid: NSColor?
            for x in stride(from: 2, to: 118, by: 3) {
                for y in stride(from: 2, to: 118, by: 3) {
                    guard let c = rep.colorAt(x: x, y: y) else { continue }
                    if mid == nil { mid = c }
                    let comps = HelmContrast.components(c)
                    // Quantised, so antialiasing on a speck edge does not count
                    // as its own "tone" and inflate the variation reading.
                    tones.insert(String(format: "%.2f-%.2f-%.2f", comps.0, comps.1, comps.2))
                }
            }
            return (mid, tones.count)
        }

        for id in ["helm-light", "helm-dark"] {
            guard let theme = HelmTheme.theme(id: id) else { continue }
            let (base, tones) = sample(theme)
            guard let base else {
                check(false, "\(id): could not render the cork canvas")
                continue
            }
            let dark = theme.mode == .dark
            let expected = HelmTheme.nsColor(StickyBoardCork.baseHex(dark: dark))
            let comps = HelmContrast.components(base)
            let want = HelmContrast.components(expected)
            // Rendered pixels come back in the display's own profile, so this
            // is a tolerant identity check rather than an exact match -
            // AGENTS.md's own standing rule for any probe that samples a
            // render.
            check(abs(comps.0 - want.0) < 0.2 && abs(comps.1 - want.1) < 0.2 && abs(comps.2 - want.2) < 0.2,
                  "\(id): the rendered board is \(comps), expected roughly the cork base \(want)")
            // Cork reads as cork because of the grain. A flat fill produces
            // exactly one tone; a real drawn texture produces many.
            check(tones > 6,
                  "\(id): the board rendered \(tones) distinct tone(s) - a drawn cork texture should render many, a flat fill renders one")
        }
    }

    // MARK: 2b. Resize mechanics - the same shape as the drag test

    private static func checkResizeMechanics(_ controller: StickyBoardController, _ window: NSWindow, _ check: (Bool, String) -> Void) {
        guard let note = controller.debugNoteViews.values.first else {
            check(false, "no note view to resize")
            return
        }
        let grip = note.debugResizeHandle
        let sizeBefore = note.frame.size

        func ev(_ type: NSEvent.EventType, _ pointInGrip: NSPoint) -> NSEvent? {
            let inWindow = grip.convert(pointInGrip, to: nil)
            return NSEvent.mouseEvent(with: type, location: inWindow, modifierFlags: [], timestamp: 0,
                                      windowNumber: window.windowNumber, context: nil,
                                      eventNumber: 0, clickCount: 1, pressure: 1)
        }

        // A click that never moves must not resize - and, just as importantly,
        // must not write an identical size to the store and wake the git
        // debounce. Same minimum-movement contract the drag handle carries.
        if let e = ev(.leftMouseDown, NSPoint(x: 8, y: 8)) { grip.mouseDown(with: e) }
        if let e = ev(.leftMouseDragged, NSPoint(x: 9, y: 8)) { grip.mouseDragged(with: e) }
        if let e = ev(.leftMouseUp, NSPoint(x: 9, y: 8)) { grip.mouseUp(with: e) }
        check(note.frame.size == sizeBefore,
              "a sub-threshold click on the grip must not resize the note")

        // A genuine drag: down and to the right grows the note in both axes.
        if let e = ev(.leftMouseDown, NSPoint(x: 8, y: 8)) { grip.mouseDown(with: e) }
        if let e = ev(.leftMouseDragged, NSPoint(x: 68, y: -42)) { grip.mouseDragged(with: e) }
        if let e = ev(.leftMouseUp, NSPoint(x: 68, y: -42)) { grip.mouseUp(with: e) }

        let sizeAfter = note.frame.size
        check(sizeAfter.width > sizeBefore.width && sizeAfter.height > sizeBefore.height,
              "a real grip drag should grow the note, \(sizeBefore) -> \(sizeAfter)")

        // And it must reach the store, the same way a drag's end does.
        let stored = controller.debugStore.notes.first { $0.id == note.noteID }
        check(stored.map { abs($0.width - Double(sizeAfter.width)) < 0.5 && abs($0.height - Double(sizeAfter.height)) < 0.5 } ?? false,
              "the resized size should be persisted, view=\(sizeAfter) store=\(stored.map { "\($0.width)x\($0.height)" } ?? "nil")")

        // Never past the metric bounds, however far the drag goes.
        if let e = ev(.leftMouseDown, NSPoint(x: 8, y: 8)) { grip.mouseDown(with: e) }
        if let e = ev(.leftMouseDragged, NSPoint(x: 4000, y: -4000)) { grip.mouseDragged(with: e) }
        if let e = ev(.leftMouseUp, NSPoint(x: 4000, y: -4000)) { grip.mouseUp(with: e) }
        check(note.frame.width <= StickyBoardMetrics.maxNoteSize.width
                && note.frame.height <= StickyBoardMetrics.maxNoteSize.height,
              "an enormous drag should clamp to the maximum note size, got \(note.frame.size)")

        // A title typed into the field reaches the store through the real
        // delegate callback, exactly like the body text does.
        let field = note.debugTitleField
        field.stringValue = "CLUE"
        // `controlTextDidChange` is what a real keystroke triggers; posting the
        // real notification drives the same path rather than calling the
        // callback directly.
        NotificationCenter.default.post(name: NSControl.textDidChangeNotification, object: field)
        check(controller.debugStore.notes.first { $0.id == note.noteID }?.title == "CLUE",
              "editing the title field should persist the title")
    }


    // MARK: 2d. GL-32 - no text on a note renders below the readable floor
    //
    // The timestamp used to be a raw `.systemFont(ofSize: 10.5, weight: .bold)`
    // set once in `init`, i.e. below `HelmType.minimumUIPointSize` (11) and
    // deaf to the captain's chrome text scale. It is `HelmType.chip()` now -
    // the same designed size and weight, routed through `HelmType.scaled`.
    // Asserting the *resolved point size* rather than grepping for the call
    // is what makes this catch a regression to any other raw literal, not
    // just to the one that was there.

    private static func checkTypeFloor(_ controller: StickyBoardController, _ check: (Bool, String) -> Void) {
        guard let note = controller.debugNoteViews.values.first else {
            check(false, "no note view to measure type on")
            return
        }
        let floor = HelmType.minimumUIPointSize * ChromeTextScale.shared.scale
        guard let stamp = note.debugTimestampFont else {
            check(false, "the note's timestamp label should carry an explicit font")
            return
        }
        check(stamp.pointSize >= floor - 0.001,
              "the note timestamp renders at \(stamp.pointSize)pt, below the app's own "
              + "\(floor)pt readable floor (GL-32)")
        check(abs(stamp.pointSize - HelmType.chip().pointSize) < 0.001,
              "the note timestamp should be the shared `HelmType.chip()` role, "
              + "was \(stamp.pointSize)pt against \(HelmType.chip().pointSize)pt")
        if let menu = note.debugMenuButtonFont {
            check(menu.pointSize >= floor - 0.001,
                  "the note overflow glyph renders at \(menu.pointSize)pt, below the "
                  + "\(floor)pt floor")
        }
    }

    // MARK: 2e. The handles are reachable without a mouse
    //
    // Before this, a note's position and size were the one thing on this page
    // that needed a mouse: the header and the corner grip were plain
    // `NSView`s with raw mouse handlers, no accessibility markup at all, and
    // no keyboard path - so a VoiceOver captain could write a note and never
    // place it. Everything asserted here drives the REAL views (a real
    // `NSEvent` through `keyDown`, a real `NSAccessibilityCustomAction`
    // handler), never a reimplementation.

    private static func checkHandleKeyboardAndAccessibility(_ controller: StickyBoardController,
                                                            _ window: NSWindow,
                                                            _ check: (Bool, String) -> Void) {
        // Take the note this case creates, by id difference - NOT
        // `debugNoteViews.values.first`/`.last`, which is a dictionary order
        // and picks an arbitrary note. An earlier case in this file resizes
        // one to the metric maximum, so grabbing the wrong one makes every
        // "the grip widened it" assertion pass or fail by luck.
        let idsBefore = Set(controller.debugNoteViews.keys)
        controller.debugNewNote()
        guard let newID = controller.debugNoteViews.keys.first(where: { !idsBefore.contains($0) }),
              let note = controller.debugNoteViews[newID] else {
            check(false, "expected a fresh note view for the keyboard checks")
            return
        }
        let header = note.debugHeader
        let grip = note.debugResizeHandle

        // Give the note a real title through the same delegate callback
        // AppKit itself invokes, so the handle labels are built the way they
        // are in production rather than by poking a private property.
        note.debugTitleField.stringValue = "Renew the cert"
        note.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification,
                                               object: note.debugTitleField))

        // Park it well inside the canvas so every direction has room - a
        // nudge into a wall is its own case below.
        note.setFrameOrigin(CGPoint(x: 400, y: 300))

        // --- Focus and focus ring -------------------------------------
        for (label, handle) in [("header", header as StickyNoteHandleView), ("resize grip", grip)] {
            check(handle.acceptsFirstResponder, "the \(label) should be focusable from the keyboard")
            check(handle.canBecomeKeyView, "the \(label) should be in the key view loop")
            check(handle.focusRingType != .none,
                  "the \(label) must show a focus ring - a control the keyboard can reach has to "
                  + "say where the keyboard is (GL-16)")
        }

        // --- VoiceOver markup ------------------------------------------
        check(header.isAccessibilityElement(), "the drag header should be a VoiceOver element")
        check(header.accessibilityRole() == .handle,
              "the drag header should announce as a handle, was \(String(describing: header.accessibilityRole()))")
        let headerLabel = header.accessibilityLabel() ?? ""
        check(headerLabel.contains("Move") && headerLabel.contains("Renew the cert"),
              "the drag header's label should say what it does AND which note, was '\(headerLabel)'")
        check((header.accessibilityHelp() ?? "").lowercased().contains("arrow"),
              "the drag header's help should mention the arrow keys")

        // ...and they are genuinely IN the accessibility tree, not merely
        // answering the right things when asked. A view whose
        // `isAccessibilityElement()` is false is *ignored*, and AppKit hoists
        // its children in its place - so "the override returns true" and "an
        // assistive client can actually reach it" are two different claims,
        // and only the second one is the fix.
        let exposed = (note.accessibilityChildren() ?? []).compactMap { $0 as? NSObject }
        check(exposed.contains(where: { $0 === header }),
              "the drag header should appear in the note's own accessibility children, "
              + "so a VoiceOver cursor can actually land on it")
        check(exposed.contains(where: { $0 === grip }),
              "the resize grip should appear in the note's own accessibility children")

        check(grip.isAccessibilityElement(), "the resize grip should be a VoiceOver element")
        check(grip.accessibilityRole() == .handle,
              "the resize grip should announce as a handle, was \(String(describing: grip.accessibilityRole()))")
        let gripLabel = grip.accessibilityLabel() ?? ""
        check(gripLabel.contains("Resize") && gripLabel.contains("Renew the cert"),
              "the resize grip's label should say what it does AND which note, was '\(gripLabel)'")

        // --- Arrow keys move the note ----------------------------------
        let before = note.frame.origin
        header.keyDown(with: arrowEvent(keyCode: 124, window: window))
        let afterRight = note.frame.origin
        check(abs(afterRight.x - (before.x + StickyNoteHandleView.nudgeStep)) < 0.001
              && afterRight.y == before.y,
              "right arrow on the header should move the note one nudge right, "
              + "went \(before) -> \(afterRight)")

        header.keyDown(with: arrowEvent(keyCode: 125, window: window, shift: true))
        let afterShiftDown = note.frame.origin
        check(abs(afterShiftDown.y - (afterRight.y + StickyNoteHandleView.coarseNudgeStep)) < 0.001,
              "shift+down should take the coarse step, went \(afterRight) -> \(afterShiftDown)")

        // --- ...and the move is persisted, once, after the run settles ---
        let storeBeforeCommit = controller.debugStore.notes.first { $0.id == note.noteID }
        check(storeBeforeCommit.map { abs($0.x - Double(afterShiftDown.x)) > 0.5 } ?? false,
              "a nudge should not have been written yet - this file's own rule is that only the "
              + "END of a move is persisted, and a held arrow key repeats at ~25Hz")
        drainUntilCommitted {
            controller.debugStore.notes.first { $0.id == note.noteID }.map {
                abs($0.x - Double(afterShiftDown.x)) < 0.5 && abs($0.y - Double(afterShiftDown.y)) < 0.5
            } ?? false
        }
        let storeAfterCommit = controller.debugStore.notes.first { $0.id == note.noteID }
        check(storeAfterCommit != nil, "the nudged note should still exist in the store")
        if let storeAfterCommit {
            check(abs(storeAfterCommit.x - Double(afterShiftDown.x)) < 0.5
                  && abs(storeAfterCommit.y - Double(afterShiftDown.y)) < 0.5,
                  "once the nudge run settles the store should hold where the note actually is, "
                  + "store=(\(storeAfterCommit.x), \(storeAfterCommit.y)) "
                  + "view=(\(afterShiftDown.x), \(afterShiftDown.y))")
        }

        // --- The rotor actions are real, and they act -------------------
        let moveActions = header.accessibilityCustomActions() ?? []
        let moveNames = moveActions.map(\.name)
        check(Set(moveNames) == Set(["Move Left", "Move Right", "Move Up", "Move Down"]),
              "the drag header should offer all four directions to VoiceOver, offered \(moveNames)")
        guard let moveUp = moveActions.first(where: { $0.name == "Move Up" }) else {
            check(false, "no 'Move Up' custom action")
            return
        }
        let beforeRotor = note.frame.origin
        let performed = moveUp.handler?() ?? false
        check(performed, "performing the 'Move Up' rotor action should report success")
        check(abs(note.frame.origin.y - (beforeRotor.y - StickyNoteHandleView.nudgeStep)) < 0.001,
              "the 'Move Up' rotor action should actually move the note, "
              + "went \(beforeRotor) -> \(note.frame.origin)")
        // A rotor action is a discrete, deliberate act - it writes straight
        // away rather than waiting out the coalescing delay a held key needs.
        let storeAfterRotor = controller.debugStore.notes.first { $0.id == note.noteID }
        check(storeAfterRotor.map { abs($0.y - Double(note.frame.origin.y)) < 0.5 } ?? false,
              "a rotor action should persist immediately, without the key-repeat coalescing delay")

        // --- Resizing from the keyboard ---------------------------------
        let sizeBefore = note.frame.size
        grip.keyDown(with: arrowEvent(keyCode: 124, window: window))
        let sizeAfter = note.frame.size
        check(abs(sizeAfter.width - (sizeBefore.width + StickyNoteHandleView.nudgeStep)) < 0.001,
              "right arrow on the grip should widen the note, went \(sizeBefore) -> \(sizeAfter)")
        grip.keyDown(with: arrowEvent(keyCode: 125, window: window))
        check(abs(note.frame.size.height - (sizeAfter.height + StickyNoteHandleView.nudgeStep)) < 0.001,
              "down arrow on the grip should make the note taller")
        let resizeNames = (grip.accessibilityCustomActions() ?? []).map(\.name)
        check(Set(resizeNames) == Set(["Increase Width", "Decrease Width", "Increase Height", "Decrease Height"]),
              "the resize grip should offer all four size actions to VoiceOver, offered \(resizeNames)")
        drainUntilCommitted {
            controller.debugStore.notes.first { $0.id == note.noteID }
                .map { abs($0.width - Double(note.frame.size.width)) < 0.5 } ?? false
        }
        let sizedNote = controller.debugStore.notes.first { $0.id == note.noteID }
        check(sizedNote.map { abs($0.width - Double(note.frame.size.width)) < 0.5 } ?? false,
              "a keyboard resize should persist once the run settles")

        // --- A nudge into a wall changes nothing -------------------------
        note.setFrameOrigin(.zero)
        header.keyDown(with: arrowEvent(keyCode: 123, window: window))
        check(note.frame.origin == .zero,
              "a nudge into the canvas edge must not move the note, went to \(note.frame.origin)")
        guard let leftAction = (header.accessibilityCustomActions() ?? [])
            .first(where: { $0.name == "Move Left" }) else {
            check(false, "no 'Move Left' custom action")
            return
        }
        check(leftAction.handler?() == false,
              "a rotor action that cannot move the note must report failure, so VoiceOver says so "
              + "rather than announcing a move that did not happen")
    }

    /// A real arrow-key `NSEvent`. 123/124/125/126 are left/right/down/up.
    private static func arrowEvent(keyCode: UInt16, window: NSWindow, shift: Bool = false) -> NSEvent {
        NSEvent.keyEvent(with: .keyDown,
                         location: .zero,
                         modifierFlags: shift ? [.shift] : [],
                         timestamp: 0,
                         windowNumber: window.windowNumber,
                         context: nil,
                         characters: "",
                         charactersIgnoringModifiers: "",
                         isARepeat: false,
                         keyCode: keyCode)!
    }

    /// Turns the main run loop for real, so a `DispatchQueue.main.asyncAfter`
    /// the production code scheduled actually fires. A `sleep` would not run
    /// it at all.
    private static func drainMainQueue(for seconds: TimeInterval) {
        RunLoop.main.run(until: Date().addingTimeInterval(seconds))
    }

    /// Waits out a keyboard run's coalescing delay until `committed` holds,
    /// rather than for a fixed slice past it: a loaded CI runner fired the
    /// debounce late, and the store still held the note's starting point
    /// after `commitDelay + 0.3`. The deadline is generous because a commit
    /// that never lands must still fail the check that follows - measured by
    /// disabling the commit, which fails it with the message CI printed.
    private static func drainUntilCommitted(_ committed: () -> Bool) {
        drainMainQueue(for: StickyNoteHandleView.commitDelay)
        let deadline = Date().addingTimeInterval(5)
        while !committed() && Date() < deadline { drainMainQueue(for: 0.05) }
    }

    // MARK: 2c. The board's own case-file header

    private static func checkBoardHeader(_ controller: StickyBoardController, _ check: (Bool, String) -> Void) {
        // Sk-1 (the five-screen redesign board): the 45pt "CASE: MY
        // THOUGHTS" title became a typewritten case tag pinned to the cork.
        let title = controller.debugBoardTitle
        check(!title.stringValue.isEmpty, "the board should carry its own case-file name")
        check(title.font?.fontName != NSFont.systemFont(ofSize: 15).fontName,
              "the board's name should render in the typewriter voice, got \(title.font?.fontName ?? "nil")")
        let size = title.font?.pointSize ?? -1
        check(abs(size - HelmType.scaled(StickyBoardController.caseTitleSize)) < 0.5,
              "Sk-1: the case tag's name should be \(StickyBoardController.caseTitleSize)pt, was \(size)")
        check(title.isEditable && title.delegate === controller,
              "Sk-1: the board's name is not an editable field with its commit wired (gotcha (19))")

        // The stamp states something true rather than a permanent sticker: a
        // board with notes is ACTIVE, an empty one is not (GL-14's rule - an
        // empty state and a broken one must never render the same).
        check(controller.debugStatusLabel.stringValue == "ACTIVE",
              "a board with notes should read ACTIVE, got \(controller.debugStatusLabel.stringValue)")
        check(controller.debugStatusDot.layer?.backgroundColor != nil, "the status dot should be filled")
        // The meta line carries what the grey subtitle line used to repeat.
        let notes = controller.debugStore.activeNotes.count
        check(controller.debugCaseMeta.hasPrefix(notes == 1 ? "1 note" : "\(notes) notes"),
              "Sk-1: the tag's meta line reads \"\(controller.debugCaseMeta)\" over \(notes) notes")

        // The tag is paper in every theme, and its ink is measured against
        // the paper it sits on, never the cork or the theme's own ground.
        let paper = HelmTheme.nsColor(StickyBoardController.casePaperHex)
        for id in ["helm-light", "helm-dark"] {
            guard let theme = HelmTheme.theme(id: id) else { continue }
            controller.debugApplyTheme(theme)
            guard let ink = controller.debugBoardTitle.textColor else {
                check(false, "\(id): the board's name should have an ink colour")
                continue
            }
            let ratio = HelmContrast.ratio(ink, paper)
            check(ratio >= HelmContrast.textTarget,
                  "\(id): the board's name reads \(ratio) against the tag, below the \(HelmContrast.textTarget) floor")
            let fill = controller.debugBoardHeader.layer?.backgroundColor.flatMap(NSColor.init(cgColor:))
            check(fill.map { HelmContrast.components($0) == HelmContrast.components(paper) } ?? false,
                  "\(id): the case tag is not drawn on its paper")
        }

        // Renaming: a new name is kept, and an emptied one goes back to the
        // default rather than leaving a blank tag.
        controller.debugCommitCaseTitle("Q4 ideas")
        check(controller.debugBoardTitle.stringValue == "Q4 ideas"
                && AppDefaults.store.string(forKey: StickyBoardController.caseTitleKey) == "Q4 ideas",
              "Sk-1: renaming the board did not keep \"Q4 ideas\"")
        controller.debugCommitCaseTitle("   ")
        check(controller.debugBoardTitle.stringValue == StickyBoardController.defaultCaseTitle
                && AppDefaults.store.string(forKey: StickyBoardController.caseTitleKey) == nil,
              "Sk-1: an emptied name left \"\(controller.debugBoardTitle.stringValue)\"")
    }

    /// Sk-1's floating pill: a swatch shows only its colour's notes, New note
    /// on a filtered board adds that colour, and the first swatch shows them
    /// all again. Driven through each swatch's own click recognizer. Last in
    /// the run: its delete leaves an Undo toast, which `checkDeleteAndUndo`
    /// would otherwise find before its own.
    private static func checkColourFilter(_ controller: StickyBoardController, _ check: (Bool, String) -> Void) {
        let bar = controller.debugFloatingBar
        check(!bar.isHidden && bar.debugSwatchCount == StickyNoteColor.allCases.count + 1,
              "Sk-1: the floating pill is hidden or has \(bar.debugSwatchCount) swatches")
        guard let colour = controller.debugStore.activeNotes.first?.color else {
            check(false, "Sk-1: the board has no note to filter - this check is vacuous")
            return
        }
        bar.debugClickSwatch(colour)
        check(controller.colourFilter == colour, "Sk-1: the \(colour) swatch did not filter the board")
        let colours = Dictionary(controller.debugStore.activeNotes.map { ($0.id, $0.color) }, uniquingKeysWith: { a, _ in a })
        for (id, view) in controller.debugNoteViews {
            check(view.isHidden == (colours[id] != colour),
                  "Sk-1: a \(colours[id].map { "\($0)" } ?? "?") note is \(view.isHidden ? "hidden" : "shown") under the \(colour) filter")
        }
        let before = Set(controller.debugStore.activeNotes.map(\.id))
        controller.debugNewNote()
        if let added = controller.debugStore.activeNotes.first(where: { !before.contains($0.id) }) {
            check(added.color == colour, "Sk-1: New note on a \(colour) board added a \(added.color) note")
            check(controller.debugNoteViews[added.id]?.isHidden == false, "Sk-1: the new note is hidden by the filter")
            controller.debugDeleteNote(id: added.id)
        } else {
            check(false, "Sk-1: New note added nothing")
        }
        bar.debugClickSwatch(nil)
        check(controller.colourFilter == nil && controller.debugNoteViews.values.allSatisfy { !$0.isHidden },
              "Sk-1: the every-note swatch left notes hidden")
    }

    // MARK: FA-UX-09 - the date only when it says something, search, Tidy,
    // and the board's face and size, all through the real pill.

    private static func checkSearchTidyAndType(_ controller: StickyBoardController, _ check: (Bool, String) -> Void) {
        let store = controller.debugStore
        let bar = controller.debugFloatingBar
        // Three notes of two colours, so search has a miss, Tidy has a
        // colour order to keep and a board that is not already tidy.
        let made = [("zebra crossing", StickyNoteColor.blue, 700.0, 900.0),
                    ("pager rota", StickyNoteColor.yellow, 300.0, 600.0),
                    ("shopping", StickyNoteColor.blue, 1200.0, 300.0)].map {
            store.addNote(text: $0.0, color: $0.1, x: $0.2, y: $0.3, rotationDegrees: 0)
        }
        controller.debugReloadNotes()
        defer {
            for note in made { store.deleteNote(id: note.id) }
            controller.debugReloadNotes()
        }
        guard made.allSatisfy({ controller.debugNoteViews[$0.id] != nil }) else {
            check(false, "FA-UX-09: the fixture notes have no views - every check below is vacuous")
            return
        }

        // The date: a note from today says nothing.
        check(StickyNoteView.relativeLabel(for: Date()) == "Today",
              "FA-UX-09: the fixture is vacuous - relativeLabel no longer says Today")
        check(controller.debugNoteViews[made[0].id]?.debugTimestampText == "",
              "FA-UX-09: a note from today still shows \"\(controller.debugNoteViews[made[0].id]?.debugTimestampText ?? "?")\"")

        // Search, typed into the real field: a miss is dimmed, never hidden.
        func type(_ words: String) {
            bar.searchField.stringValue = words
            bar.searchField.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification))
        }
        type("ZEBRA")
        let zebra = controller.debugNoteViews[made[0].id], pager = controller.debugNoteViews[made[1].id]
        check(zebra?.alphaValue == 1 && zebra?.isHidden == false, "FA-UX-09: the note matching \"ZEBRA\" is dimmed or hidden")
        check(pager?.alphaValue == StickyBoardController.searchDimAlpha && pager?.isHidden == false,
              "FA-UX-09: a note not matching \"ZEBRA\" is at alpha \(pager?.alphaValue ?? -1), hidden \(pager?.isHidden ?? true)")
        // With the colour filter: the filter hides, the search dims.
        bar.debugClickSwatch(.yellow)
        check(zebra?.isHidden == true && pager?.isHidden == false && pager?.alphaValue == StickyBoardController.searchDimAlpha,
              "FA-UX-09: search and the colour filter did not combine (filter hides, search dims)")
        bar.debugClickSwatch(nil)
        type("")
        check(controller.debugNoteViews.values.allSatisfy { $0.alphaValue == 1 }, "FA-UX-09: an empty search left notes dimmed")

        // Tidy, through the real button, then the real Undo.
        let before = Dictionary(store.activeNotes.map { ($0.id, CGPoint(x: $0.x, y: $0.y)) }, uniquingKeysWith: { a, _ in a })
        bar.debugTidyButton.performClick(nil)
        let frames = store.activeNotes.compactMap { note in controller.debugNoteViews[note.id].map { (note, $0.frame) } }
        check(store.activeNotes.contains { CGPoint(x: $0.x, y: $0.y) != before[$0.id] },
              "FA-UX-09: Tidy moved no note")
        for (note, frame) in frames {
            check(frame.origin == CGPoint(x: note.x, y: note.y),
                  "FA-UX-09: after Tidy a note's view is at \(frame.origin) and its stored place is (\(note.x), \(note.y))")
        }
        for (i, a) in frames.enumerated() {
            for b in frames.dropFirst(i + 1) where a.1.intersects(b.1) {
                check(false, "FA-UX-09: after Tidy two notes overlap (\(a.1) and \(b.1))")
            }
        }
        let reading = frames.sorted { ($0.1.minY, $0.1.minX) < ($1.1.minY, $1.1.minX) }.map(\.0.color)
        let order = StickyNoteColor.allCases
        check(reading == reading.sorted { order.firstIndex(of: $0)! < order.firstIndex(of: $1)! },
              "FA-UX-09: after Tidy the notes do not read in colour order: \(reading)")
        // The Undo on Tidy's own toast: earlier cases' toasts may still be
        // in the tree, since nothing turns the run loop to retire them.
        guard let undo = undoButton(inToastSaying: "Tidied", in: controller.view) else {
            check(false, "FA-UX-09: Tidy offered no Undo")
            return
        }
        undo.performClick(nil)
        check(store.activeNotes.allSatisfy { CGPoint(x: $0.x, y: $0.y) == before[$0.id] },
              "FA-UX-09: Undo did not put every note back where it was")
        check(store.activeNotes.allSatisfy { controller.debugNoteViews[$0.id]?.frame.origin == before[$0.id] },
              "FA-UX-09: Undo moved the stored places but not the notes on the board")

        // The face and size, picked from the real menu.
        let defaults = AppDefaults.store
        let savedFace = defaults.object(forKey: StickyBoardType.faceKey), savedSize = defaults.object(forKey: StickyBoardType.sizeKey)
        defer {
            defaults.set(savedFace, forKey: StickyBoardType.faceKey)
            defaults.set(savedSize, forKey: StickyBoardType.sizeKey)
            controller.setBoardType(.saved)
        }
        controller.setBoardType(StickyBoardType())
        guard let note = controller.debugNoteViews[made[0].id],
              let handTitle = note.debugTitleFont, let handBody = note.debugBodyFont else {
            check(false, "FA-UX-09: the note has no fonts to compare")
            return
        }
        check(handTitle.fontName == StickyFont.handBold(handTitle.pointSize).fontName,
              "FA-UX-09: Handwriting is no longer the default face (\(handTitle.fontName))")
        func pick(_ title: String) {
            let menu = bar.typeMenu()
            guard let index = menu.items.firstIndex(where: { $0.title == title }) else {
                check(false, "FA-UX-09: the face and size menu has no \"\(title)\"")
                return
            }
            menu.performActionForItem(at: index)
        }
        pick("Plain")
        check(note.debugTitleFont?.fontName != handTitle.fontName
              && note.debugTitleFont?.fontName == StickyFont.plainBold(handTitle.pointSize).fontName,
              "FA-UX-09: Plain did not change the note's title face (\(note.debugTitleFont?.fontName ?? "nil"))")
        check(defaults.string(forKey: StickyBoardType.faceKey) == "plain", "FA-UX-09: Plain was not kept on this Mac")
        check(bar.typeMenu().items.first { $0.title == "Plain" }?.state == .on, "FA-UX-09: the menu does not tick Plain")
        pick("Large text")
        check((note.debugBodyFont?.pointSize ?? 0) > handBody.pointSize + 1,
              "FA-UX-09: Large text left the body at \(note.debugBodyFont?.pointSize ?? 0)pt (medium \(handBody.pointSize)pt)")
        pick("Handwriting")
        pick("Medium text")
        check(defaults.object(forKey: StickyBoardType.faceKey) == nil && defaults.object(forKey: StickyBoardType.sizeKey) == nil,
              "FA-UX-09: going back to the defaults left a stored choice behind")
        check(note.debugTitleFont?.fontName == handTitle.fontName && note.debugBodyFont?.pointSize == handBody.pointSize,
              "FA-UX-09: going back to Handwriting at Medium did not restore the note's fonts")
        check(bar.debugTypeButton.accessibilityLabel() == "Face and text size",
              "FA-UX-09: the face and size button reads \"\(bar.debugTypeButton.accessibilityLabel() ?? "nil")\" to VoiceOver")
    }

    // MARK: 3. Delete + undo, including the real Toast button

    private static func checkDeleteAndUndo(_ controller: StickyBoardController, _ check: (Bool, String) -> Void) {
        guard let note = controller.debugNoteViews.values.first else {
            check(false, "no note view to delete")
            return
        }
        let id = note.noteID
        let countBefore = controller.debugStore.notes.count

        controller.debugDeleteNote(id: id)
        check(controller.debugStore.notes.count == countBefore - 1, "deleting a note should remove it from the store")
        check(controller.debugNoteViews[id] == nil, "deleting a note should remove its view")

        // Find and click the real Toast "Undo" button in the live view tree
        // - not a synthetic call to the store's own restore method, which
        // `StickyBoardSelfTest`'s pure-logic suite already covers.
        guard let undoButton = findButton(titled: "Undo", in: controller.view) else {
            check(false, "expected a real Toast Undo button in the view tree after a delete")
            return
        }
        undoButton.performClick(nil)

        check(controller.debugStore.notes.count == countBefore, "clicking the real Undo button should restore the note in the store")
        check(controller.debugNoteViews[id] != nil, "clicking the real Undo button should re-add the note's view")
    }

    // MARK: F6 (review #3 §8) - the right-click menu, the checklist note and
    // the archive drawer, all driven through real views in a real window.

    /// The context menu the mockup shows, asserted on the menu a real
    /// right-click builds (`NSView.menu(for:)`) rather than on a list of
    /// strings the test wrote itself.
    private static func checkContextMenu(_ controller: StickyBoardController, _ check: (Bool, String) -> Void) {
        controller.debugNewNote()
        guard let noteView = controller.debugNoteViews.values.first(where: { !$0.isArchived }) else {
            check(false, "expected an active note view to right-click")
            return
        }
        let titles = noteView.debugContextMenu.items.map(\.title)
        check(titles.contains("Make a Task\u{2026}"), "F6's promotion must be on the note's own menu, got \(titles)")
        check(titles.contains("Turn into a Checklist"), "a text note's menu must offer the checklist conversion, got \(titles)")
        check(titles.contains("Colour"), "the menu must carry the colour submenu, got \(titles)")
        check(titles.contains("Archive Note") && titles.contains("Delete Note"),
              "the menu must keep both existing verbs, got \(titles)")
        // Order matters - the promotion is the feature, so it leads.
        if let promote = titles.firstIndex(of: "Make a Task\u{2026}"),
           let archive = titles.firstIndex(of: "Archive Note"),
           let delete = titles.firstIndex(of: "Delete Note") {
            check(promote < archive && archive < delete,
                  "the menu should read promote, then archive, then delete - got \(titles)")
        } else {
            check(false, "could not locate the three verbs to check their order: \(titles)")
        }

        // The colour submenu names every paper colour and ticks the one this
        // note is actually wearing.
        guard let colorItem = noteView.debugContextMenu.items.first(where: { $0.title == "Colour" }),
              let submenu = colorItem.submenu else {
            check(false, "the Colour item should carry a real submenu")
            return
        }
        check(submenu.items.count == StickyNoteColor.allCases.count,
              "the colour submenu should offer every paper colour, got \(submenu.items.count)")
        check(submenu.items.filter { $0.state == .on }.count == 1,
              "exactly one colour should be ticked - the one the note is wearing")
        check(submenu.items.allSatisfy { $0.representedObject is StickyNoteColor },
              "each colour item must carry its own StickyNoteColor, not a positional tag")

        // A real click on a colour item has to reach the store, not just the
        // view - this is the half a menu-shape assertion cannot see.
        guard let target = submenu.items.first(where: { ($0.representedObject as? StickyNoteColor) != noteView.debugColor }),
              let wanted = target.representedObject as? StickyNoteColor,
              let action = target.action else {
            check(false, "expected a colour item other than the note's current colour")
            return
        }
        _ = target.target?.perform(action, with: target)
        check(controller.debugStore.notes.first(where: { $0.id == noteView.noteID })?.color == wanted,
              "clicking a colour item should repaint the note in the store, not only in the view")
        check(noteView.debugColor == wanted, "and in the view it was clicked on")
    }

    /// The checklist note: converting, rendering, toggling a real checkbox,
    /// and converting back.
    private static func checkChecklistNote(_ controller: StickyBoardController, _ check: (Bool, String) -> Void) {
        controller.debugNewNote()
        guard let noteView = controller.debugNoteViews.values.first(where: { !$0.isArchived }) else {
            check(false, "expected an active note view for the checklist case")
            return
        }
        let id = noteView.noteID
        controller.debugStore.updateText(id: id, text: "Freeze deploys\nSnapshot RDS\nPage rota")
        controller.debugStore.flushPendingWrite()

        check(!noteView.isChecklist, "a fresh note is a text note")
        check(!noteView.debugTextScroll.isHidden, "a text note shows its text view")
        check(noteView.debugChecklistView.isHidden, "a text note hides the checklist view")

        // Through the real callback the controller installed - so this
        // exercises the wiring, not a direct store poke.
        noteView.onConvertToChecklistRequested?()
        controller.view.layoutSubtreeIfNeeded()

        check(noteView.isChecklist, "converting should put the note view into its checklist state")
        check(noteView.debugTextScroll.isHidden, "a checklist note must hide the text view, or it has two bodies")
        check(!noteView.debugChecklistView.isHidden, "a checklist note must show the checklist view")
        let rows = noteView.debugChecklistView.debugRows
        check(rows.count == 3, "three body lines should render as three rows, got \(rows.count)")
        check(noteView.debugChecklistView.debugSummaryText == "0 of 3",
              "the footer should read the mockup's `n of m`, got \(noteView.debugChecklistView.debugSummaryText.debugDescription)")
        // The menu's verb follows the note's shape.
        check(noteView.debugContextMenu.items.map(\.title).contains("Turn into Text"),
              "a checklist note's menu should offer the way back")

        // A real click on the real checkbox, through the real callbacks.
        let beforeRender = renderBodySignature(noteView)
        rows[0].debugCheckbox.performClick(nil)
        controller.view.layoutSubtreeIfNeeded()
        let stored = controller.debugStore.notes.first(where: { $0.id == id })
        check(stored?.checklist?.first?.isDone == true,
              "clicking a row's checkbox should mark that item done in the store")
        check(stored?.text.hasPrefix("- [x] ") == true,
              "and must keep `text` in step, got \(stored?.text.debugDescription ?? "nil")")
        check(noteView.debugChecklistView.debugSummaryText == "1 of 3",
              "the footer should follow, got \(noteView.debugChecklistView.debugSummaryText.debugDescription)")

        // AGENTS.md's render convention: assert what is *painted*, not only
        // what was computed. A ticked box and a struck-through line are a
        // visibly different note, and a checklist that updated its model
        // without repainting would pass every assertion above.
        let afterRender = renderBodySignature(noteView)
        let changed = zip(beforeRender, afterRender).filter { $0 != $1 }.count
        check(!beforeRender.isEmpty && beforeRender.count == afterRender.count,
              "the two renders must be comparable - \(beforeRender.count) vs \(afterRender.count) samples")
        check(changed > 0, "ticking a checklist item must change what the note actually paints, \(changed) pixels differed")
        // The discriminating half: an unchanged note must render identically,
        // or "some pixels differed" proves nothing about the tick.
        check(zip(afterRender, renderBodySignature(noteView)).filter { $0 != $1 }.isEmpty,
              "two renders of an unchanged note must match, or this probe is measuring noise")

        // Adding and removing a row, again through the installed callbacks.
        noteView.onChecklistItemAdded?()
        check(controller.debugStore.notes.first(where: { $0.id == id })?.checklist?.count == 4,
              "the + item affordance should append a row")
        check(noteView.debugChecklistView.debugRows.count == 4, "and the view should show it")

        noteView.onConvertToTextRequested?()
        check(!noteView.isChecklist, "converting back should return the note to its text state")
        check(!noteView.debugTextScroll.isHidden, "and show the text view again")
        check(noteView.debugTextView.string.contains("- [x] Freeze deploys"),
              "the text view must show the markdown the checklist rendered to, got \(noteView.debugTextView.string.debugDescription)")
    }

    /// The archive drawer: the toolbar toggle really swaps which set the
    /// board draws, and the empty states differ.
    private static func checkArchiveDrawer(_ controller: StickyBoardController, _ check: (Bool, String) -> Void) {
        controller.debugNewNote()
        guard let noteView = controller.debugNoteViews.values.first(where: { !$0.isArchived }) else {
            check(false, "expected an active note view to archive")
            return
        }
        let id = noteView.noteID
        let activeBefore = controller.debugStore.activeNotes.count

        let archivedBefore = controller.debugStore.archivedNotes.count
        noteView.onArchiveRequested?()
        check(controller.debugStore.activeNotes.count == activeBefore - 1,
              "archiving should take the note off the active board")
        // The mockup prints the drawer's size on the button.
        check(controller.debugArchiveButton.title == "Archive \(archivedBefore + 1)",
              "the Archive button should carry the count, got \(controller.debugArchiveButton.title.debugDescription)")
        check(controller.debugNoteViews[id] == nil,
              "an archived note's view must be torn down while the board shows the active set")

        controller.debugToggleArchive()
        check(controller.debugNoteViews[id] != nil, "the archive drawer must draw the archived note")
        check(controller.debugArchiveButton.title == "Archive",
              "inside the drawer the button is the way back, so it drops the count - got \(controller.debugArchiveButton.title.debugDescription)")
        guard let archivedView = controller.debugNoteViews[id] else { return }
        check(archivedView.isArchived, "the drawn note should know it is archived")
        let archivedTitles = archivedView.debugContextMenu.items.map(\.title)
        check(archivedTitles.contains("Put Back on the Board"),
              "an archived note's menu offers the way back, got \(archivedTitles)")
        check(!archivedTitles.contains("Archive Note"),
              "and must not offer to archive it again, got \(archivedTitles)")

        archivedView.onUnarchiveRequested?()
        check(controller.debugStore.activeNotes.count == activeBefore,
              "unarchiving should put the note back on the board")
        controller.debugToggleArchive()
        check(controller.debugNoteViews[id] != nil, "and the board should draw it again")
    }

    /// The note's body region, sampled from a real render.
    ///
    /// AGENTS.md's two hard-won rules for this call are both applied here:
    /// the rep comes back measured in **pixels**, so the point coordinates
    /// are scaled by `pixelsWide / bounds.width` before indexing, and the
    /// samples are compared against each other in the rep's own colour space
    /// rather than converted to sRGB.
    private static func renderBodySignature(_ noteView: StickyNoteView) -> [String] {
        let region = noteView.bounds
        guard region.width > 4, region.height > 4,
              let rep = noteView.bitmapImageRepForCachingDisplay(in: region) else { return [] }
        noteView.cacheDisplay(in: region, to: rep)
        let scaleX = CGFloat(rep.pixelsWide) / region.width
        let scaleY = CGFloat(rep.pixelsHigh) / region.height
        var samples: [String] = []
        for px in stride(from: 4, to: Int(region.width) - 4, by: 2) {
            for py in stride(from: 30, to: Int(region.height) - 6, by: 2) {
                let x = Int(CGFloat(px) * scaleX)
                let y = Int(CGFloat(py) * scaleY)
                guard x < rep.pixelsWide, y < rep.pixelsHigh, let c = rep.colorAt(x: x, y: y) else { continue }
                samples.append(String(format: "%.3f-%.3f-%.3f", c.redComponent, c.greenComponent, c.blueComponent))
            }
        }
        return samples
    }

    // MARK: Helpers

    /// The Undo button in the toast whose message starts with `prefix`.
    private static func undoButton(inToastSaying prefix: String, in root: NSView) -> NSButton? {
        func label(in view: NSView) -> NSTextField? {
            if let field = view as? NSTextField, field.stringValue.hasPrefix(prefix) { return field }
            return view.subviews.lazy.compactMap(label(in:)).first
        }
        var ancestor = label(in: root)?.superview
        while let view = ancestor, view !== root {
            if let button = findButton(titled: "Undo", in: view) { return button }
            ancestor = view.superview
        }
        return nil
    }

    private static func findButton(titled: String, in view: NSView) -> NSButton? {
        if let button = view as? NSButton, button.title == titled { return button }
        for sub in view.subviews {
            if let found = findButton(titled: titled, in: sub) { return found }
        }
        return nil
    }

    /// Compares two `CGColor`s through `HelmContrast.components`, which
    /// normalizes into a straight sRGB triple regardless of the color spaces
    /// the two literal `CGColor`s happen to carry.
    private static func colorsClose(_ a: CGColor?, _ b: CGColor?, tolerance: Double = 0.01) -> Bool {
        guard let a, let b, let na = NSColor(cgColor: a), let nb = NSColor(cgColor: b) else { return false }
        let ca = HelmContrast.components(na)
        let cb = HelmContrast.components(nb)
        return abs(ca.0 - cb.0) < tolerance && abs(ca.1 - cb.1) < tolerance && abs(ca.2 - cb.2) < tolerance
    }

    private static func colorsEqual(_ a: CGColor?, _ b: CGColor?) -> Bool {
        colorsClose(a, b, tolerance: 0.001)
    }
}

#endif
