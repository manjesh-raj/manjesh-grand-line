// Grand Line - native macOS app.
//
// The Sticky Board's canvas + note card views. Real AppKit event handling for
// drag-to-reposition and drag-to-resize - no web content, no gesture
// recognizer, matching the
// "no `NSClickGestureRecognizer` on an ancestor competing with a real
// control inside it" hazard AGENTS.md's AppKit gotcha catalogue calls out
// repeatedly. See `StickyBoardMetrics` for why plain `frame` positioning (not
// Auto Layout) is the right shape for a freeform, draggable surface, and this
// file's own drag-mechanics note below for why the drag handle is scoped to
// the note's header row rather than the whole card.

import AppKit

enum StickyBoardMetrics {
    /// A fixed, generous canvas - large enough to drag notes around and to
    /// scroll, without the "how big is an infinite canvas" question an
    /// Excalidraw-style surface has to answer. New notes cascade within this;
    /// a dragged note is clamped to stay inside it (see
    /// `StickyBoardCanvasView.clamp(_:)`).
    static let canvasSize = CGSize(width: 2200, height: 1500)
    /// The size a brand-new note starts at. No longer the size every note
    /// *is*: a note carries its own persisted `width`/`height` since
    /// `fm/grandline-sticky-code-preview-polish`, and the resize handle in
    /// the bottom-right corner is what changes them.
    static let noteSize = CGSize(width: 200, height: 196)
    static let noteMargin: CGFloat = 28
    static let noteCascadeStep: CGFloat = 26

    /// How far down the canvas the first row of notes starts, so a
    /// freshly-cascaded note clears the "CASE: MY THOUGHTS" header that floats
    /// over the board's top-left corner.
    ///
    /// Review #3's B12: the first note started at `noteMargin` (28) on a
    /// **flipped** canvas, i.e. 28pt from the top, while the header occupies
    /// the band from `HelmMetrics.s3` (12) to 12 + its own ~56pt height - so
    /// the note's whole title line sat underneath it.
    ///
    /// Measured against the real header rather than guessed, and
    /// `StickyBoardViewSelfTest` re-measures it: a board with one note must
    /// have that note's top below the header's bottom. Kept here rather than
    /// asked of the view because `cascadeOrigin` is a pure function two
    /// callers reach with no board mounted at all (`StrawHatProposalExecutor`
    /// places a crew-proposed note before this page has ever been built).
    ///
    /// Sk-1: the header is the case tag now, a little taller than the old
    /// one-line title, so the first row starts a little lower.
    static let headerClearance: CGFloat = 112

    /// Resize bounds. The minimum is what still fits the title line, the pin,
    /// the overflow button and one line of body text without clipping; the
    /// maximum keeps one note from becoming the whole board (and keeps
    /// `clamp(_:)`'s arithmetic meaningful).
    static let minNoteSize = CGSize(width: 150, height: 130)
    static let maxNoteSize = CGSize(width: 620, height: 560)

    static func clampSize(_ size: CGSize) -> CGSize {
        CGSize(width: min(max(minNoteSize.width, size.width), maxNoteSize.width),
               height: min(max(minNoteSize.height, size.height), maxNoteSize.height))
    }

    /// Keeps an origin fully inside the fixed canvas.
    ///
    /// Extracted out of `StickyBoardCanvasView.clamp(_:size:)`, which now
    /// delegates here: the arithmetic is a pure function of this enum's own
    /// constants and never needed a view, and a second caller now genuinely
    /// has no view to ask - `StrawHatProposalExecutor` places a crew-proposed
    /// note before the board has ever been mounted.
    static func clampOrigin(_ point: CGPoint, size: CGSize = noteSize) -> CGPoint {
        let maxX = max(0, canvasSize.width - size.width)
        let maxY = max(0, canvasSize.height - size.height)
        return CGPoint(x: min(max(0, point.x), maxX), y: min(max(0, point.y), maxY))
    }

    /// Where the `index`-th note goes: a simple grid that wraps diagonally
    /// once a full grid's worth exist.
    ///
    /// Lifted out of `StickyBoardController.nextPosition()` for the same
    /// reason as `clampOrigin` above, and load-bearing for phase 3's
    /// `add_sticky`: a note the crew proposed has to land where a "New Note"
    /// click would have put it, not stacked at the origin under an existing
    /// one. One definition is what keeps those two the same.
    /// FA-UX-09's Tidy: every note on a grid, grouped by colour.
    ///
    /// The notes are put in swatch order, the oldest of each colour first,
    /// and flowed left to right in rows that wrap at `width` (the board's
    /// visible width, so a tidied board reads without scrolling sideways),
    /// so each colour's notes sit side by side. A row is as tall as its
    /// tallest note. Sizes are never changed: a note the captain made large
    /// stays large. (A row per colour was tried first and measured badly: a
    /// board of four notes in four colours became one tall column.)
    static func tidyOrigins(_ notes: [StickyNote], width: CGFloat) -> [String: CGPoint] {
        let right = min(canvasSize.width, max(width, noteSize.width + 2 * noteMargin))
        let order = Dictionary(StickyNoteColor.allCases.enumerated().map { ($1, $0) }, uniquingKeysWith: { a, _ in a })
        let sorted = notes.sorted {
            (order[$0.color] ?? 0, $0.createdAt, $0.id) < (order[$1.color] ?? 0, $1.createdAt, $1.id)
        }
        var origins: [String: CGPoint] = [:]
        var x = noteMargin
        var y = headerClearance
        var rowHeight: CGFloat = 0
        for note in sorted {
            let size = clampSize(CGSize(width: note.width, height: note.height))
            if x > noteMargin, x + size.width > right - noteMargin {
                x = noteMargin
                y += rowHeight + noteMargin
                rowHeight = 0
            }
            origins[note.id] = clampOrigin(CGPoint(x: x, y: y), size: size)
            x += size.width + noteMargin
            rowHeight = max(rowHeight, size.height)
        }
        return origins
    }

    static func cascadeOrigin(index: Int) -> CGPoint {
        let stepX = noteSize.width + noteMargin
        let stepY = noteSize.height + noteMargin
        let usableWidth = canvasSize.width - noteSize.width - noteMargin
        let usableHeight = canvasSize.height - noteSize.height - headerClearance
        let columns = max(1, Int(usableWidth / stepX))
        let rows = max(1, Int(usableHeight / stepY))
        let slot = max(0, index) % (columns * rows)
        let col = slot % columns
        let row = slot / columns
        let cascade = CGFloat(max(0, index) / (columns * rows)) * noteCascadeStep
        // B12: `headerClearance`, not `noteMargin`, for the first row's own
        // y - the header floats over the canvas's top-left rather than
        // sitting above it, so the top band is genuinely unavailable.
        return clampOrigin(CGPoint(x: noteMargin + CGFloat(col) * stepX + cascade,
                                   y: headerClearance + CGFloat(row) * stepY + cascade))
    }
}

/// The board's document view - a fixed-size, non-Auto-Layout canvas holding
/// every `StickyNoteView` at a plain `frame` position (not a constraint), for
/// the same reason `StickyNoteView` itself is frame-positioned: freeform
/// drag-anywhere positioning and Auto Layout constraints do not mix (this
/// codebase has shipped real window-size-cap bugs from exactly that
/// combination - AGENTS.md's AppKit gotcha catalogue, items (11)/(13)).
///
/// A flipped view (y grows downward, matching every persisted `StickyNote.y`
/// and the reference mockup's own top/left CSS positioning model, same idea
/// as this app's own `FlippedView` - which is `final`, so this repeats its
/// one-line override rather than subclassing it).
///
/// **The surface is drawn cork, not a photo and not a flat fill**
/// (`fm/grandline-sticky-code-preview-polish`). The captain's reference is a
/// real corkboard, and a flat brown rectangle does not read as one - the
/// grain is what sells it. The technique is a small, tiled, procedurally
/// drawn `NSImage` used as a pattern colour, which the brief explicitly
/// sanctions and which is the only shape that stays cheap here: filling a
/// 2200x1500 canvas by drawing several thousand individual specks on every
/// `draw(_:)` would put real work on the main thread every time a note is
/// dragged over the board, whereas a pattern fill is one `NSRectFill`
/// regardless of canvas size. The tile is built at most once per light/dark
/// mode and cached.
///
/// The speck layout is **seeded, not random**: a fresh `Int.random` per tile
/// would give the board a different grain on every relaunch and, worse, make
/// an off-screen render impossible to compare against a baseline. A tiny
/// deterministic PRNG (see `seededSpecks`) gives the same grain forever.
final class StickyBoardCanvasView: NSView {
    override var isFlipped: Bool { true }

    /// The cork tone follows the app's light/dark **mode**, never the
    /// individual palette - see `StickyBoardModels.swift`'s header for why
    /// this is a deliberate third colour category.
    private var isDarkMode = false
    private var corkBase: NSColor = .brown
    private static var tileCache: [Bool: NSImage] = [:]

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) not supported") }

    func applyTheme(_ theme: HelmTheme) {
        let dark = theme.mode == .dark
        // A theme switch inside the same mode (helm-light -> gruvbox-light)
        // legitimately changes nothing here, so redraw only on a real change.
        let changed = dark != isDarkMode || layer?.backgroundColor == nil
        isDarkMode = dark
        corkBase = HelmTheme.nsColor(StickyBoardCork.baseHex(dark: dark))
        // The layer fill is what shows through anywhere the pattern has not
        // painted yet (the first frame, and the moment a resize outruns a
        // redraw), so it is the cork base rather than a theme token - a flash
        // of page-background grey in the middle of a corkboard reads as a
        // rendering bug.
        layer?.backgroundColor = corkBase.cgColor
        if changed { needsDisplay = true }
    }

    /// The cork itself: a base fill plus a tiled speck pattern.
    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        corkBase.setFill()
        dirtyRect.fill()
        NSColor(patternImage: Self.tile(dark: isDarkMode)).setFill()
        dirtyRect.fill()
    }

    /// One tile of cork grain, drawn once per mode and cached. Transparent
    /// apart from the specks, so it composites straight over the base fill.
    static func tile(dark: Bool) -> NSImage {
        if let cached = tileCache[dark] { return cached }
        let side: CGFloat = 84
        let image = NSImage(size: NSSize(width: side, height: side))
        image.lockFocus()
        let darkFleck = HelmTheme.nsColor(StickyBoardCork.fleckDarkHex(dark: dark))
        let lightFleck = HelmTheme.nsColor(StickyBoardCork.fleckLightHex(dark: dark))
        for speck in seededSpecks(side: side) {
            (speck.isDark ? darkFleck : lightFleck).withAlphaComponent(speck.alpha).setFill()
            // Cork's grain is granular rather than circular, so a squashed,
            // rotated oval reads far closer than a dot at the same cost.
            let path = NSBezierPath(ovalIn: NSRect(x: 0, y: 0, width: speck.length, height: speck.thickness))
            var transform = AffineTransform(translationByX: speck.x, byY: speck.y)
            transform.rotate(byDegrees: speck.angle)
            path.transform(using: transform)
            path.fill()
        }
        image.unlockFocus()
        tileCache[dark] = image
        return image
    }

    struct Speck {
        let x, y, length, thickness, angle, alpha: CGFloat
        let isDark: Bool
    }

    /// A deterministic speck layout. The generator is a plain 64-bit LCG
    /// seeded with a fixed constant - it needs to be reproducible and
    /// uniform-ish, not cryptographic, and `Int.random` is explicitly the
    /// wrong tool here (`AGENTS.md` records the same reasoning for a note's
    /// own rotation, which is rolled once and then persisted).
    static func seededSpecks(side: CGFloat) -> [Speck] {
        var state: UInt64 = 0x5DEECE66D
        func next() -> CGFloat {
            state = state &* 6364136223846793005 &+ 1442695040888963407
            return CGFloat((state >> 33) % 100_000) / 100_000
        }
        // Sk-1: a finer grain - more specks, each about half the size - so
        // the cork reads as a surface rather than as a pattern.
        return (0..<300).map { i in
            Speck(x: next() * side,
                  y: next() * side,
                  length: 1.0 + next() * 2.4,
                  thickness: 0.7 + next() * 0.9,
                  angle: next() * 180,
                  alpha: 0.14 + next() * 0.26,
                  isDark: i % 3 != 0)
        }
    }

    /// Keeps a dragged or resized note fully inside the fixed canvas. Takes
    /// the note's own size rather than assuming one: since notes are
    /// resizable, a single shared constant would let a grown note's
    /// bottom-right corner fall off the board.
    func clamp(_ point: CGPoint, size: CGSize = StickyBoardMetrics.noteSize) -> CGPoint {
        StickyBoardMetrics.clampOrigin(point, size: size)
    }

    /// The resize counterpart of `clamp(_:size:)`: bounds a proposed size to
    /// the metric limits *and* to whatever room is left between the note's
    /// own origin and the canvas edge.
    func clampSize(_ size: CGSize, at origin: CGPoint) -> CGSize {
        let bounded = StickyBoardMetrics.clampSize(size)
        return CGSize(width: min(bounded.width, max(StickyBoardMetrics.minNoteSize.width,
                                                   StickyBoardMetrics.canvasSize.width - origin.x)),
                      height: min(bounded.height, max(StickyBoardMetrics.minNoteSize.height,
                                                      StickyBoardMetrics.canvasSize.height - origin.y)))
    }
}

/// Shared scaffolding for a sticky note's two handles - the header (move) and
/// the bottom-right grip (resize).
///
/// **Why this exists at all.** Both handles shipped as plain `NSView`s with
/// nothing but raw mouse event handlers: no accessibility markup, no role, no
/// label, and no keyboard path. Everything else about a note was already
/// mouse-free (the title and body are real text controls, and delete is a
/// real menu item on a real `NSButton`), so position and size were the one
/// complete VoiceOver dead end on this page - a captain using the keyboard
/// could write a note and never place it.
///
/// The fix is the two halves AppKit wants for a control like this, and this
/// app's own GL-16 accessibility pass already established both on
/// `HoverHighlightView`:
///
///   - **Keyboard**: the handle takes focus (`acceptsFirstResponder` +
///     `canBecomeKeyView`), shows a real system focus ring rather than
///     `focusRingType = .none` (a view that is a control by role has to show
///     where the keyboard is), and arrow keys nudge it. Shift+arrow takes the
///     larger step, matching how every canvas app treats a nudge.
///   - **VoiceOver**: the handle is a real accessibility element with the
///     `.handle` role, a label naming *which* note it belongs to (a board of
///     eight notes reading "handle" eight times is not an improvement), and
///     four `NSAccessibilityCustomAction`s so the four directions are
///     reachable straight from the rotor without knowing the arrow-key
///     binding exists.
///
/// **Nudges are coalesced before they are persisted**, deliberately, because
/// this file's own rule for the mouse is that only a drag's *end* is written
/// (see `StickyNoteView`'s wiring comment). A held arrow key repeats at
/// roughly 25Hz, and persisting each repeat would turn one gesture into
/// dozens of YAML writes for exactly the reason the mouse path avoids. The
/// visual move happens on every keypress; the write happens once the keypress
/// run stops.
class StickyNoteHandleView: NSView {
    /// The note this handle belongs to, in the words a captain would use -
    /// its title, or a fallback when the note has none yet. Kept current by
    /// `StickyNoteView`, which owns the title field.
    var noteDescription: String = ""

    /// One arrow press. Small enough to place a note precisely, large enough
    /// that crossing the board does not take a hundred presses - which is
    /// what Shift is for.
    static let nudgeStep: CGFloat = 8
    static let coarseNudgeStep: CGFloat = 40

    /// How long a run of keypresses has to stop for before the result is
    /// written. Comfortably longer than the ~40ms key-repeat interval, and
    /// short enough that a captain who nudges once and tabs away has already
    /// been saved by the time they get anywhere.
    static let commitDelay: TimeInterval = 0.35

    private var commitWorkItem: DispatchWorkItem?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        // GL-16: a real system focus ring, drawn from this view's own bounds
        // (`drawFocusRingMask`). Without it a keyboard captain can focus a
        // handle and have no idea they have.
        focusRingType = .exterior
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) not supported") }

    // MARK: Subclass hooks

    /// Apply one step. `dx`/`dy` are in arrow-key direction terms - right and
    /// **down** positive - which is also the canvas's own flipped coordinate
    /// sense, so no sign flip is needed here (unlike the mouse paths, which
    /// receive unflipped window coordinates).
    /// Returns whether anything actually changed, so a nudge into a wall does
    /// not schedule a pointless write or report success to VoiceOver.
    @discardableResult
    func applyNudge(dx: CGFloat, dy: CGFloat) -> Bool { false }

    /// Persist whatever `applyNudge` has been moving. Called once, after a
    /// run of nudges settles.
    func commitNudges() {}

    /// "Move" / "Resize" - the verb this handle's label and custom actions
    /// are built from.
    var handleVerb: String { "" }

    /// The four rotor actions, in the order VoiceOver will read them.
    var directionalActionNames: [(name: String, dx: CGFloat, dy: CGFloat)] { [] }

    // MARK: Keyboard

    override var acceptsFirstResponder: Bool { true }
    override var canBecomeKeyView: Bool { !isHiddenOrHasHiddenAncestor }

    override func becomeFirstResponder() -> Bool {
        noteFocusRingMaskChanged()
        return super.becomeFirstResponder()
    }

    override func resignFirstResponder() -> Bool {
        // A run of nudges that ends because focus left is still a finished
        // run - never leave the last one unwritten.
        flushPendingCommit()
        noteFocusRingMaskChanged()
        return super.resignFirstResponder()
    }

    override var focusRingMaskBounds: NSRect { bounds }

    override func drawFocusRingMask() {
        NSBezierPath(roundedRect: bounds, xRadius: 3, yRadius: 3).fill()
    }

    override func keyDown(with event: NSEvent) {
        let step = event.modifierFlags.contains(.shift) ? Self.coarseNudgeStep : Self.nudgeStep
        // 123/124/126/125 = left/right/up/down, the four `kVK_*Arrow` codes.
        let delta: (CGFloat, CGFloat)?
        switch event.keyCode {
        case 123: delta = (-step, 0)
        case 124: delta = (step, 0)
        case 126: delta = (0, -step)
        case 125: delta = (0, step)
        default: delta = nil
        }
        guard let delta else {
            super.keyDown(with: event)
            return
        }
        nudgeAndScheduleCommit(dx: delta.0, dy: delta.1)
    }

    /// The one path both the keyboard and the rotor actions go through.
    @discardableResult
    func nudgeAndScheduleCommit(dx: CGFloat, dy: CGFloat) -> Bool {
        let moved = applyNudge(dx: dx, dy: dy)
        guard moved else { return false }
        commitWorkItem?.cancel()
        let work = DispatchWorkItem { [weak self] in
            self?.commitWorkItem = nil
            self?.commitNudges()
        }
        commitWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.commitDelay, execute: work)
        return true
    }

    /// Write immediately rather than waiting out the coalescing delay.
    func flushPendingCommit() {
        guard let pending = commitWorkItem else { return }
        pending.cancel()
        commitWorkItem = nil
        commitNudges()
    }

    // MARK: Accessibility (GL-16)

    override func isAccessibilityElement() -> Bool { true }

    override func accessibilityRole() -> NSAccessibility.Role? { .handle }

    override func accessibilityLabel() -> String? {
        noteDescription.isEmpty ? handleVerb : "\(handleVerb) note: \(noteDescription)"
    }

    override func accessibilityHelp() -> String? {
        "Use the arrow keys to \(handleVerb.lowercased()) this note. Hold Shift for a bigger step."
    }

    override func accessibilityCustomActions() -> [NSAccessibilityCustomAction]? {
        directionalActionNames.map { entry in
            NSAccessibilityCustomAction(name: entry.name) { [weak self] in
                guard let self else { return false }
                let moved = self.nudgeAndScheduleCommit(dx: entry.dx, dy: entry.dy)
                // A rotor action is a discrete, deliberate act rather than one
                // repeat of a held key, so there is nothing to coalesce with -
                // write it straight away.
                if moved { self.flushPendingCommit() }
                return moved
            }
        }
    }

    /// Focus follows a real click too, so the keyboard path is discoverable
    /// the moment a captain has dragged a note once - and so a VoiceOver
    /// cursor landing here matches where the keyboard is.
    func takeFocus() {
        window?.makeFirstResponder(self)
    }
}

/// The note card's header row - the drag handle. Deliberately the ONLY
/// draggable region of a note: scoping the drag to this narrow strip (rather
/// than the whole card, or hijacking the body `NSTextView`'s own
/// `mouseDown`) is what lets a click inside the text body still place a
/// caret and start editing normally, with no ambiguity about which gesture
/// the captain meant. A minimum-movement threshold (mirroring
/// `CockpitTerminalView.localSelectionDragThreshold`'s own documented fix for
/// exactly this class of bug - AGENTS.md's "no minimum-movement threshold"
/// gotcha) is what stops an ordinary click-to-select-this-note from being
/// read as a drag on the first sub-pixel of trackpad jitter.
final class StickyNoteHeaderView: StickyNoteHandleView {
    /// Called with the new top-left origin (already clamped by the canvas)
    /// on every drag update past the threshold.
    var onDragUpdate: ((CGPoint) -> Void)?
    /// Called once, when a genuine drag (past the threshold) ends.
    var onDragEnd: (() -> Void)?

    private static let dragThreshold: CGFloat = 3
    private var pressLocation: CGPoint = .zero
    private var originAtPress: CGPoint = .zero
    private var isDragging = false

    // MARK: Keyboard / VoiceOver (see `StickyNoteHandleView`)

    override var handleVerb: String { "Move" }

    override var directionalActionNames: [(name: String, dx: CGFloat, dy: CGFloat)] {
        let step = Self.nudgeStep
        return [("Move Left", -step, 0), ("Move Right", step, 0),
                ("Move Up", 0, -step), ("Move Down", 0, step)]
    }

    override func applyNudge(dx: CGFloat, dy: CGFloat) -> Bool {
        guard let note = superview else { return false }
        let proposed = CGPoint(x: note.frame.origin.x + dx, y: note.frame.origin.y + dy)
        let clamped = (note.superview as? StickyBoardCanvasView)?
            .clamp(proposed, size: note.frame.size) ?? proposed
        guard clamped != note.frame.origin else { return false }
        note.setFrameOrigin(clamped)
        onDragUpdate?(clamped)
        return true
    }

    override func commitNudges() { onDragEnd?() }

    override func mouseDown(with event: NSEvent) {
        takeFocus()
        pressLocation = event.locationInWindow
        originAtPress = superview?.frame.origin ?? .zero
        isDragging = false
    }

    override func mouseDragged(with event: NSEvent) {
        guard let note = superview else { return }
        let now = event.locationInWindow
        let dx = now.x - pressLocation.x
        // AppKit's window coordinate space has y growing upward; the canvas
        // (and every persisted position) is flipped, y growing downward - so
        // a positive on-screen upward drag (positive window dy) must SUBTRACT
        // from the note's flipped y, not add.
        let dy = now.y - pressLocation.y
        if !isDragging {
            guard abs(dx) > Self.dragThreshold || abs(dy) > Self.dragThreshold else { return }
            isDragging = true
        }
        let proposed = CGPoint(x: originAtPress.x + dx, y: originAtPress.y - dy)
        // Clamp against this note's OWN size: notes are resizable now, so a
        // shared constant would let a grown note's bottom-right corner be
        // dragged off the board.
        let clamped = (note.superview as? StickyBoardCanvasView)?
            .clamp(proposed, size: note.frame.size) ?? proposed
        note.setFrameOrigin(clamped)
        onDragUpdate?(clamped)
    }

    override func mouseUp(with event: NSEvent) {
        if isDragging { onDragEnd?() }
        isDragging = false
    }
}

/// The note's bottom-right resize grip.
///
/// Deliberately its own tiny view rather than a hit-test region inside
/// `StickyNoteView`, for the same reason the drag handle is its own view: a
/// note's body is a live `NSTextView`, and any "was this mousedown near the
/// corner?" test done on the card itself has to reason about which subview
/// would otherwise have taken the event. A real 16x16 view in the corner
/// takes its own mouse events and nothing else changes.
///
/// It carries the same minimum-movement threshold the drag handle does, so a
/// click that merely lands on the corner never writes a (identical) size to
/// the store and never wakes the git debounce.
final class StickyNoteResizeHandleView: StickyNoteHandleView {
    var onResizeUpdate: ((CGSize) -> Void)?
    var onResizeEnd: (() -> Void)?

    static let side: CGFloat = 16
    private static let threshold: CGFloat = 3

    private var pressLocation: CGPoint = .zero
    private var sizeAtPress: CGSize = .zero
    private var isResizing = false
    private var gripColor: NSColor = .darkGray

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) not supported") }

    // MARK: Keyboard / VoiceOver (see `StickyNoteHandleView`)

    override var handleVerb: String { "Resize" }

    override var directionalActionNames: [(name: String, dx: CGFloat, dy: CGFloat)] {
        let step = Self.nudgeStep
        return [("Increase Width", step, 0), ("Decrease Width", -step, 0),
                ("Increase Height", 0, step), ("Decrease Height", 0, -step)]
    }

    /// Right/down grow, matching where the grip sits and which way a mouse
    /// drag on it moves.
    override func applyNudge(dx: CGFloat, dy: CGFloat) -> Bool {
        guard let note = superview else { return false }
        let proposed = CGSize(width: note.frame.size.width + dx, height: note.frame.size.height + dy)
        let clamped = (note.superview as? StickyBoardCanvasView)?
            .clampSize(proposed, at: note.frame.origin) ?? StickyBoardMetrics.clampSize(proposed)
        guard clamped != note.frame.size else { return false }
        note.setFrameSize(clamped)
        onResizeUpdate?(clamped)
        return true
    }

    override func commitNudges() { onResizeEnd?() }

    func applyInk(_ ink: NSColor) {
        gripColor = ink.withAlphaComponent(0.45)
        needsDisplay = true
    }

    /// Three short diagonal strokes - the platform's own visual shorthand for
    /// "drag me to resize", drawn rather than an SF Symbol so it inherits the
    /// note's ink and stays legible on all six paper colours.
    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        gripColor.setStroke()
        let path = NSBezierPath()
        path.lineWidth = 1.4
        path.lineCapStyle = .round
        for inset in [CGFloat(3), 7, 11] {
            path.move(to: NSPoint(x: bounds.maxX - 3, y: bounds.minY + inset))
            path.line(to: NSPoint(x: bounds.maxX - inset, y: bounds.minY + 3))
        }
        path.stroke()
    }

    override func resetCursorRects() {
        // A real cursor change is most of what makes the affordance
        // discoverable at this size. `.crosshair` rather than a diagonal
        // resize arrow because AppKit exposes no public NW-SE resize cursor -
        // the one macOS itself uses on a window corner is private, and this
        // app's own standing rule is that a private API stays unused however
        // convenient (the same call `HelmButton` records for `NSSwitch`'s
        // private `trackColor`).
        addCursorRect(bounds, cursor: .crosshair)
    }

    override func mouseDown(with event: NSEvent) {
        takeFocus()
        pressLocation = event.locationInWindow
        sizeAtPress = superview?.frame.size ?? .zero
        isResizing = false
    }

    override func mouseDragged(with event: NSEvent) {
        guard let note = superview else { return }
        let now = event.locationInWindow
        let dx = now.x - pressLocation.x
        // The canvas is flipped and the window is not, so growing the note
        // downward on screen is a NEGATIVE window dy - the same sign flip the
        // drag handle documents.
        let dy = pressLocation.y - now.y
        if !isResizing {
            guard abs(dx) > Self.threshold || abs(dy) > Self.threshold else { return }
            isResizing = true
        }
        let proposed = CGSize(width: sizeAtPress.width + dx, height: sizeAtPress.height + dy)
        let clamped = (note.superview as? StickyBoardCanvasView)?
            .clampSize(proposed, at: note.frame.origin) ?? StickyBoardMetrics.clampSize(proposed)
        note.setFrameSize(clamped)
        onResizeUpdate?(clamped)
    }

    override func mouseUp(with event: NSEvent) {
        if isResizing { onResizeEnd?() }
        isResizing = false
    }
}

/// One sticky note card, redesigned in `fm/grandline-sticky-code-preview-polish`
/// against the captain's own reference photo of pinned index cards:
///
///   - a small red **pin** at the top (decorative - the note is dragged by its
///     header row, not by the pin, so making the pin the handle would move
///     the affordance somewhere smaller and less discoverable),
///   - an editable **title** line in a bold hand ("IDEA #01", "QUESTION",
///     "CLUE"),
///   - a **handwriting** body face rather than the system font,
///   - and a **resize grip** in the bottom-right corner.
///
/// The header row (timestamp + overflow menu) is still the drag handle, and
/// still the only draggable region - see `StickyNoteHeaderView`.
final class StickyNoteView: NSView {
    let noteID: String
    private var color: StickyNoteColor

    private let pin = NSView()
    private let header = StickyNoteHeaderView()
    private let timestampLabel = NSTextField(labelWithString: "")
    private let menuButton = NSButton(title: "\u{2022}\u{2022}\u{2022}", target: nil, action: nil)
    private let titleField = NSTextField(string: "")
    private let textView: NSTextView
    private let textScroll = NSScrollView()
    /// The checklist note's body (F6), shown in place of `textScroll` when
    /// this note has a checklist. Both are built and constrained up front
    /// and swapped by `isHidden`, so becoming a checklist and going back is
    /// a visibility change rather than a rebuild of the note's layout.
    private let checklistView = StickyChecklistView()
    private let resizeHandle = StickyNoteResizeHandleView()

    var onTitleChanged: ((String) -> Void)?
    var onTextChanged: ((String) -> Void)?
    var onMoved: ((CGPoint) -> Void)?
    var onResized: ((CGSize) -> Void)?
    var onDeleteRequested: (() -> Void)?
    /// Fired when the title field or the body text view gives up focus - the
    /// store's debounced write flushes on it. See `StickyBoardStore.
    /// persistDebounce`.
    var onEditingEnded: (() -> Void)?

    /// The reference photo's cards are labelled; an unlabelled note should
    /// still say where the label goes rather than hiding the field.
    ///
    /// Review #3's B12: this was the single word "Title", drawn in the note's
    /// own bold hand font at 42% - which on a hand-lettered card reads as a
    /// note somebody actually titled "Title" rather than as an empty field.
    /// An imperative reads as an invitation, and the styling below drops it to
    /// the regular weight and a fainter ink so it cannot be mistaken for the
    /// captain's own writing.
    static let titlePlaceholder = "Add a title\u{2026}"
    /// Fainter than the 0.42 the bold version used - a placeholder is a hint,
    /// and this one sits on paper stock rather than in a sunken field, so it
    /// has no well to mark it out as an input.
    static let titlePlaceholderAlpha: CGFloat = 0.30

    init(note: StickyNote) {
        self.noteID = note.id
        self.color = note.color
        let startSize = StickyBoardMetrics.clampSize(note.size)
        let container = NSTextContainer(size: NSSize(width: startSize.width - 16, height: .greatestFiniteMagnitude))
        let layoutManager = NSLayoutManager()
        layoutManager.addTextContainer(container)
        let storage = NSTextStorage()
        storage.addLayoutManager(layoutManager)
        textView = NSTextView(frame: .zero, textContainer: container)
        super.init(frame: NSRect(origin: CGPoint(x: note.x, y: note.y), size: startSize))

        wantsLayer = true
        layer?.cornerRadius = 4
        layer?.shadowOpacity = 0.28
        layer?.shadowRadius = 5
        layer?.shadowOffset = CGSize(width: 0, height: -2)
        layer?.shadowColor = NSColor.black.cgColor

        pin.translatesAutoresizingMaskIntoConstraints = false
        pin.wantsLayer = true
        pin.layer?.cornerRadius = Self.pinSide / 2
        // A real pushpin catches light at the top - one inner highlight layer
        // is the whole 3D effect, and costs nothing.
        pin.layer?.borderWidth = 1
        addSubview(pin)

        header.translatesAutoresizingMaskIntoConstraints = false
        header.wantsLayer = true
        addSubview(header)

        timestampLabel.translatesAutoresizingMaskIntoConstraints = false
        header.addSubview(timestampLabel)

        menuButton.translatesAutoresizingMaskIntoConstraints = false
        menuButton.isBordered = false
        // Overwritten by `applyColor()`'s `attributedTitle`; set here so the
        // button has a sensible intrinsic width before its first colour pass.
        menuButton.font = .systemFont(ofSize: HelmType.scaled(13), weight: .bold)
        menuButton.target = self
        menuButton.action = #selector(overflowClicked(_:))
        header.addSubview(menuButton)

        // The title is a plain, chrome-less `NSTextField` rather than a
        // `HelmTextField`: this sits on a note's own literal paper colour, so
        // the app's sunken-well recipe (a theme-derived fill and border) would
        // be the one piece of the design system that genuinely does not
        // belong here. `HelmContrastSelfTest.checkNoRawTextInputs` bans the
        // bare `NSTextField()` *initializer*; `NSTextField(string:)` is a
        // different one and is what the app's own label-style fields use.
        titleField.translatesAutoresizingMaskIntoConstraints = false
        titleField.isBordered = false
        titleField.drawsBackground = false
        titleField.focusRingType = .none
        titleField.lineBreakMode = .byTruncatingTail
        titleField.cell?.usesSingleLineMode = true
        titleField.delegate = self
        titleField.stringValue = note.title
        addSubview(titleField)

        NSLayoutConstraint.activate([
            pin.centerXAnchor.constraint(equalTo: centerXAnchor),
            pin.topAnchor.constraint(equalTo: topAnchor, constant: 5),
            pin.widthAnchor.constraint(equalToConstant: Self.pinSide),
            pin.heightAnchor.constraint(equalToConstant: Self.pinSide),

            header.leadingAnchor.constraint(equalTo: leadingAnchor),
            header.trailingAnchor.constraint(equalTo: trailingAnchor),
            header.topAnchor.constraint(equalTo: topAnchor),
            header.heightAnchor.constraint(equalToConstant: 26),

            timestampLabel.leadingAnchor.constraint(equalTo: header.leadingAnchor, constant: 10),
            timestampLabel.centerYAnchor.constraint(equalTo: header.centerYAnchor),

            menuButton.trailingAnchor.constraint(equalTo: header.trailingAnchor, constant: -4),
            menuButton.centerYAnchor.constraint(equalTo: header.centerYAnchor),

            titleField.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 10),
            titleField.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -10),
            titleField.topAnchor.constraint(equalTo: header.bottomAnchor, constant: 1),
        ])

        textScroll.translatesAutoresizingMaskIntoConstraints = false
        textScroll.hasVerticalScroller = false
        textScroll.hasHorizontalScroller = false
        textScroll.drawsBackground = false
        textScroll.borderType = .noBorder
        addSubview(textScroll)

        addSubview(checklistView)

        resizeHandle.translatesAutoresizingMaskIntoConstraints = false
        addSubview(resizeHandle)

        NSLayoutConstraint.activate([
            checklistView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 8),
            checklistView.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8),
            checklistView.topAnchor.constraint(equalTo: titleField.bottomAnchor, constant: 2),
            checklistView.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -8),

            textScroll.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 8),
            textScroll.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8),
            textScroll.topAnchor.constraint(equalTo: titleField.bottomAnchor, constant: 2),
            textScroll.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -8),

            resizeHandle.trailingAnchor.constraint(equalTo: trailingAnchor),
            resizeHandle.bottomAnchor.constraint(equalTo: bottomAnchor),
            resizeHandle.widthAnchor.constraint(equalToConstant: StickyNoteResizeHandleView.side),
            resizeHandle.heightAnchor.constraint(equalToConstant: StickyNoteResizeHandleView.side),
        ])

        textView.string = note.text
        textView.isEditable = true
        textView.isSelectable = true
        textView.isRichText = false
        textView.drawsBackground = false
        textView.font = type.body(14)
        textView.textContainerInset = NSSize(width: 0, height: 2)
        textView.delegate = self
        // Every app-owned `NSTextView` paints its own selection through this
        // - left to AppKit, a selection paints the system highlight behind
        // whatever foreground the text already had, which is unbounded
        // (`HelmSelection.apply`'s own doc comment). The pair it sets is
        // self-consistent (background + foreground together), so it stays
        // legible regardless of which literal paper color sits underneath.
        HelmSelection.apply(to: textView)
        textView.autoresizingMask = [.width]
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        container.widthTracksTextView = true
        textScroll.documentView = textView

        // The header already moves this card's own `frame` directly on every
        // drag update (see `StickyNoteHeaderView.mouseDragged`) - that is
        // purely visual and needs no store write. Only the drag's END is
        // persisted, so dragging a note across the board costs one YAML
        // write and one debounced git commit, not dozens. The resize grip
        // follows exactly the same rule.
        header.onDragEnd = { [weak self] in
            guard let self else { return }
            self.onMoved?(self.frame.origin)
        }
        resizeHandle.onResizeEnd = { [weak self] in
            guard let self else { return }
            self.onResized?(self.frame.size)
        }

        checklistView.onToggle = { [weak self] itemID in self?.onChecklistItemToggled?(itemID) }
        checklistView.onItemTextChanged = { [weak self] itemID, text in
            self?.onChecklistItemTextChanged?(itemID, text)
        }
        checklistView.onItemRemoved = { [weak self] itemID in self?.onChecklistItemRemoved?(itemID) }
        checklistView.onAddItem = { [weak self] in self?.onChecklistItemAdded?() }
        checklistView.onEditingEnded = { [weak self] in self?.onEditingEnded?() }

        applyChecklist(note.checklist)
        applyColor()
        applyRotation(note.rotationDegrees)
        applyRelativeTimestamp(note.createdAt)
        refreshHandleDescriptions()
    }

    /// Names *which* note each handle belongs to, so a board of eight notes
    /// does not read as eight identical "handle"s under VoiceOver. The title
    /// is what a captain named the thought; a note that has none yet borrows
    /// the opening of its body rather than announcing nothing.
    private func refreshHandleDescriptions() {
        let title = titleField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        let body = textView.string.trimmingCharacters(in: .whitespacesAndNewlines)
        let description: String
        if !title.isEmpty {
            description = title
        } else if !body.isEmpty {
            description = String(body.prefix(40))
        } else {
            description = "untitled"
        }
        header.noteDescription = description
        resizeHandle.noteDescription = description
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) not supported") }

    static let pinSide: CGFloat = 9

    /// The pin is the one thing on a note that is NOT drawn from the note's
    /// own ink: the reference photo's pushpins are red on every card colour,
    /// and a pin tinted to match its paper would disappear into it. It is
    /// purely decorative (it carries no state and takes no clicks), so it has
    /// no contrast obligation of its own - the note's meaning is entirely in
    /// its title and body text.
    private static let pinFill = "D6453F"
    private static let pinEdge = "8E241F"

    private func applyColor() {
        layer?.backgroundColor = HelmTheme.nsColor(color.paperHex).cgColor
        let ink = HelmTheme.nsColor(color.inkHex)
        timestampLabel.textColor = ink
        // GL-32: a raw `.systemFont(ofSize: 10.5, weight: .bold)` here was
        // the one piece of text on this page below the app's own readable
        // floor - `HelmType.chip()` is that exact designed size and weight,
        // routed through `HelmType.scaled` so it is clamped to
        // `HelmType.minimumUIPointSize` (11) and follows the captain's chrome
        // text scale. Set here rather than in `init` so it sits beside the
        // title's own scaled font: this is the one method that re-derives a
        // note's type and colour, so a future live re-theme of a note has a
        // single place to call.
        timestampLabel.font = HelmType.chip()
        titleField.textColor = ink
        titleField.font = type.title(14)
        titleField.placeholderAttributedString = NSAttributedString(
            string: Self.titlePlaceholder,
            // Regular, not `handBold` - the title itself is bold, so a bold
            // placeholder is indistinguishable from a real one at a glance.
            attributes: [.font: type.body(14),
                         .foregroundColor: ink.withAlphaComponent(Self.titlePlaceholderAlpha)])
        textView.textColor = ink
        textView.insertionPointColor = ink
        resizeHandle.applyInk(ink)
        checklistView.applyInk(ink, font: type.body(13))
        pin.layer?.backgroundColor = HelmTheme.nsColor(Self.pinFill).cgColor
        pin.layer?.borderColor = HelmTheme.nsColor(Self.pinEdge).cgColor
        menuButton.attributedTitle = NSAttributedString(
            string: "\u{2022}\u{2022}\u{2022}",
            attributes: [.foregroundColor: ink,
                         .font: NSFont.systemFont(ofSize: HelmType.scaled(13), weight: .bold)])
    }

    /// A small fixed tilt, applied once at construction from the note's own
    /// persisted rotation (never re-randomized) - `layer.transform` rotates
    /// around the layer's anchor point (0.5, 0.5 by default, i.e. the card's
    /// own center), and does not affect `frame`/`bounds`, so drag math stays
    /// a plain `frame.origin` update regardless.
    private func applyRotation(_ degrees: Double) {
        let radians = degrees * .pi / 180
        layer?.transform = CATransform3DMakeRotation(CGFloat(radians), 0, 0, 1)
    }

    /// FA-UX-09: a note from today says nothing - "Today" on every card of
    /// a board written today was the loudest word on it. An older note says
    /// when it is from.
    private func applyRelativeTimestamp(_ date: Date) {
        timestampLabel.stringValue = Self.shownDateLabel(for: date) ?? ""
    }

    /// `relativeLabel`, or `nil` for a note from today.
    static func shownDateLabel(for date: Date, now: Date = Date(), calendar: Calendar = .current) -> String? {
        calendar.isDate(date, inSameDayAs: now) ? nil : relativeLabel(for: date, now: now, calendar: calendar)
    }

    /// FA-UX-09: the board's face and size. Setting it re-derives every
    /// font on the note; the text and the caret stay where they are.
    var type: StickyBoardType = .saved {
        didSet {
            guard type != oldValue else { return }
            textView.font = type.body(14)
            applyColor()
        }
    }

    /// "Today" / "Yesterday" / a short date - matching the reference
    /// mockup's own header label, computed fresh rather than persisted (a
    /// note created "Today" should read "Yesterday" once the calendar day
    /// rolls over).
    static func relativeLabel(for date: Date, now: Date = Date(), calendar: Calendar = .current) -> String {
        if calendar.isDate(date, inSameDayAs: now) { return "Today" }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: now), calendar.isDate(date, inSameDayAs: yesterday) {
            return "Yesterday"
        }
        return Self.monthDayFormatter.string(from: date)
    }

    // GL-P3: built once. `DateFormatter` construction is measurably
    // expensive and this carries no per-call state - the same treatment
    // `FleetLogFeed`/`HealthCardView` already give theirs.
    private static let monthDayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "MMM d"
        return f
    }()

    /// Review #3's UX10: the two organisation primitives the finding calls
    /// "the obvious gesture for a scratch-thought tool" - somewhere to put a
    /// note that is done with, and a way to turn one into real work.
    ///
    /// Forwarded, never performed here: this view knows what a note looks
    /// like and nothing about a store or a task, exactly as it already knows
    /// nothing about deleting one (`onDeleteRequested`).
    var onArchiveRequested: (() -> Void)?
    var onUnarchiveRequested: (() -> Void)?
    var onMakeTaskRequested: (() -> Void)?

    // F6's own additions - all forwarded, never performed here, under the
    // same rule as the three above.
    var onConvertToChecklistRequested: (() -> Void)?
    var onConvertToTextRequested: (() -> Void)?
    var onColorChangeRequested: ((StickyNoteColor) -> Void)?
    var onChecklistItemToggled: ((String) -> Void)?
    var onChecklistItemTextChanged: ((String, String) -> Void)?
    var onChecklistItemRemoved: ((String) -> Void)?
    var onChecklistItemAdded: (() -> Void)?

    /// Whether this note is currently a checklist, so the menu offers the
    /// right verb - the same shape as `isArchived` below.
    private(set) var isChecklist = false

    /// Swap the note's body between the text view and the checklist. `nil`
    /// is a text note; a non-nil (even empty) array is a checklist.
    func applyChecklist(_ items: [StickyChecklistItem]?) {
        isChecklist = items != nil
        textScroll.isHidden = isChecklist
        checklistView.isHidden = !isChecklist
        guard let items else { return }
        checklistView.apply(items: items, ink: HelmTheme.nsColor(color.inkHex),
                            font: type.body(13))
    }

    /// The note's paper, repainted live (F6's `Colour \u{25B8}`). The board
    /// rebuilds nothing: a recolour is one note's own chrome, and rebuilding
    /// the view would drop the caret out of a field the captain is typing
    /// in.
    func applyColor(_ newColor: StickyNoteColor) {
        color = newColor
        applyColor()
    }

    /// Put the caret in the checklist's last row, after adding one.
    func focusLastChecklistRow() { checklistView.focusLastRow() }

    /// Re-read the body from the store after something other than typing
    /// changed it.
    ///
    /// The one caller is F6's checklist conversion, which rewrites `text`
    /// (see `StickyChecklist`) - so turning a checklist back into text must
    /// show the markdown the checklist rendered to, not the body the note
    /// had before it ever became one. Guarded on inequality so it can never
    /// reset the insertion point for nothing.
    func applyText(_ text: String) {
        guard textView.string != text else { return }
        textView.string = text
        refreshHandleDescriptions()
    }

    /// Whether this note is in the archive, so the menu offers the right verb.
    /// Set by the controller when it builds the view and when it re-renders.
    var isArchived = false

    /// F6's right-click. The finding's own words are "right-click a sticky",
    /// and a corkboard is the one page in this app where that is the
    /// *obvious* gesture - but the \u{22EF} button stays, because a
    /// discoverable affordance and a fast one are different jobs and the
    /// empty state already teaches the button by name.
    ///
    /// Overriding `menu(for:)` rather than assigning `self.menu` is what
    /// keeps the body text view's own editing menu intact: AppKit asks the
    /// deepest view under the cursor first, so a right-click *in the text*
    /// still gets Cut/Copy/Paste and a right-click on the paper, the header
    /// or the title gets this one.
    override func menu(for event: NSEvent) -> NSMenu? { buildContextMenu() }

    /// One menu, two ways in. The order follows the reviewed mockup: the
    /// promotion first (it is the feature), the two shape changes next, and
    /// the two destructive-ish verbs last behind a separator.
    private func buildContextMenu() -> NSMenu {
        let menu = NSMenu()
        if isArchived {
            menu.addItem(withTitle: "Put Back on the Board",
                         action: #selector(unarchiveClicked), keyEquivalent: "")
        } else {
            menu.addItem(withTitle: "Make a Task\u{2026}", action: #selector(makeTaskClicked), keyEquivalent: "")
            menu.addItem(.separator())
            menu.addItem(withTitle: isChecklist ? "Turn into Text" : "Turn into a Checklist",
                         action: #selector(toggleChecklistClicked), keyEquivalent: "")
            menu.addItem(colorMenuItem())
            menu.addItem(.separator())
            menu.addItem(withTitle: "Archive Note", action: #selector(archiveClicked), keyEquivalent: "")
        }
        menu.addItem(.separator())
        menu.addItem(withTitle: "Delete Note", action: #selector(deleteClicked), keyEquivalent: "")
        // Only the top-level items - a submenu's own items are targeted
        // where they are built, and re-targeting them here would point the
        // colour items at the wrong selector.
        menu.items.forEach { if $0.submenu == nil { $0.target = self } }
        return menu
    }

    /// The mockup's "Colour \u{25B8}". `representedObject` carries the
    /// colour rather than a tag, so adding a seventh paper hue to
    /// `StickyNoteColor` needs no parallel integer mapping to stay in step.
    private func colorMenuItem() -> NSMenuItem {
        let parent = NSMenuItem(title: "Colour", action: nil, keyEquivalent: "")
        let submenu = NSMenu()
        for candidate in StickyNoteColor.allCases {
            let item = NSMenuItem(title: candidate.displayName, action: #selector(colorClicked(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = candidate
            item.state = candidate == color ? .on : .off
            submenu.addItem(item)
        }
        parent.submenu = submenu
        return parent
    }

    @objc private func overflowClicked(_ sender: NSButton) {
        let menu = buildContextMenu()
        menu.popUp(positioning: nil, at: NSPoint(x: sender.bounds.width, y: sender.bounds.height), in: sender)
    }

    @objc private func toggleChecklistClicked() {
        isChecklist ? onConvertToTextRequested?() : onConvertToChecklistRequested?()
    }

    @objc private func colorClicked(_ sender: NSMenuItem) {
        guard let candidate = sender.representedObject as? StickyNoteColor else { return }
        onColorChangeRequested?(candidate)
    }

    @objc private func deleteClicked() {
        onDeleteRequested?()
    }

    @objc private func archiveClicked() { onArchiveRequested?() }
    @objc private func unarchiveClicked() { onUnarchiveRequested?() }
    @objc private func makeTaskClicked() { onMakeTaskRequested?() }

    /// So a freshly created note can be focused for immediate typing
    /// (`StickyBoardController.newNoteTapped`). The **title** is what a new
    /// note focuses, matching the reference photo's labelled cards - the
    /// captain names the thought, then writes it.
    var titleFieldForFocus: NSTextField { titleField }
    var textViewForFocus: NSTextView { textView }

    #if FM_SELFTESTS
    var debugHeader: StickyNoteHeaderView { header }
    var debugResizeHandle: StickyNoteResizeHandleView { resizeHandle }
    var debugTextView: NSTextView { textView }
    var debugTitleField: NSTextField { titleField }
    var debugPin: NSView { pin }
    var debugTimestampText: String { timestampLabel.stringValue }
    var debugTitleFont: NSFont? { titleField.font }
    var debugBodyFont: NSFont? { textView.font }
    var debugTimestampFont: NSFont? { timestampLabel.font }
    var debugMenuButtonFont: NSFont? { menuButton.font }
    var debugChecklistView: StickyChecklistView { checklistView }
    var debugColor: StickyNoteColor { color }
    var debugTextScroll: NSScrollView { textScroll }
    /// The exact menu a right-click builds, so a suite can assert its items
    /// without driving a real event through the window server.
    var debugContextMenu: NSMenu { buildContextMenu() }
    #endif
}

extension StickyNoteView: NSTextViewDelegate {
    func textDidChange(_ notification: Notification) {
        onTextChanged?(textView.string)
        refreshHandleDescriptions()
    }

    /// Findings 3.3/4.6: the store's text write is debounced, so giving up
    /// focus is one of its flush points - clicking straight from a note into
    /// another app must not be able to lose the last characters typed.
    func textDidEndEditing(_ notification: Notification) {
        onEditingEnded?()
    }
}

extension StickyNoteView: NSTextFieldDelegate {
    func controlTextDidChange(_ obj: Notification) {
        guard (obj.object as? NSTextField) === titleField else { return }
        onTitleChanged?(titleField.stringValue)
        refreshHandleDescriptions()
    }

    /// The title field's half of the same flush point as `textDidEndEditing`.
    func controlTextDidEndEditing(_ obj: Notification) {
        guard (obj.object as? NSTextField) === titleField else { return }
        onEditingEnded?()
    }
}

// MARK: - The checklist note (review #3's F6)

/// One row of a checklist note: a checkbox and an editable line of text.
///
/// The row owns no state beyond the item id it speaks for - every toggle and
/// every keystroke is forwarded to `StickyChecklistView`, which forwards it
/// to the controller, which writes it to the store. The board has exactly one
/// writer, and it is not a view.
final class StickyChecklistRowView: NSView {
    let itemID: String

    private let box = NSButton()
    private let field = NSTextField(string: "")
    private var isDone: Bool
    private var ink: NSColor = .labelColor

    var onToggle: (() -> Void)?
    var onTextChanged: ((String) -> Void)?
    var onEditingEnded: (() -> Void)?
    /// Return in a row's field: the captain is writing a list, so the next
    /// thing they want is the next row, not a dismissed field.
    var onReturn: (() -> Void)?
    /// A row emptied and left is a row deleted - the same gesture Reminders
    /// and Notes use, and the reason this view needs no per-row delete
    /// button crowding a 186pt-wide note.
    var onEmptied: (() -> Void)?

    static let boxSide: CGFloat = 13

    init(item: StickyChecklistItem) {
        self.itemID = item.id
        self.isDone = item.isDone
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false

        box.translatesAutoresizingMaskIntoConstraints = false
        // No `bezelStyle`: this is a borderless, image-only control, so a
        // stock bezel would never draw - and `HelmContrastSelfTest` bans one
        // outright (AGENTS.md's component index: reach for `HelmButton`,
        // never a stock bezel). The checkbox is hand-drawn from an SF Symbol
        // in `applyInk` for the same reason the note's own chrome is: it
        // sits on literal paper, where a themed control does not belong.
        box.isBordered = false
        box.imagePosition = .imageOnly  // HelmIconButton-exempt: a checklist checkbox inside a sticky note
        box.target = self
        box.action = #selector(boxClicked)
        // GL-16: a real control, so it carries a real label rather than
        // reading as an unnamed button under VoiceOver.
        box.setAccessibilityRole(.checkBox)
        addSubview(box)

        // Plain and chrome-less for the same reason the note's title field
        // is (see `StickyNoteView`'s own note): this sits on a note's literal
        // paper colour, where the app's sunken-well recipe would be the one
        // piece of the design system that does not belong.
        field.translatesAutoresizingMaskIntoConstraints = false
        field.isBordered = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.lineBreakMode = .byTruncatingTail
        field.cell?.usesSingleLineMode = true
        field.delegate = self
        field.stringValue = item.text
        addSubview(field)

        NSLayoutConstraint.activate([
            box.leadingAnchor.constraint(equalTo: leadingAnchor),
            box.centerYAnchor.constraint(equalTo: field.centerYAnchor),
            box.widthAnchor.constraint(equalToConstant: Self.boxSide),
            box.heightAnchor.constraint(equalToConstant: Self.boxSide),

            field.leadingAnchor.constraint(equalTo: box.trailingAnchor, constant: 6),
            field.trailingAnchor.constraint(equalTo: trailingAnchor),
            field.topAnchor.constraint(equalTo: topAnchor, constant: 1),
            field.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -1),
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) not supported") }

    var text: String { field.stringValue }

    func focusField() { field.selectText(nil) }

    /// Repaint against the note's own ink. Called on construction and
    /// whenever the note is recoloured, exactly like `StickyNoteView
    /// .applyColor` - a checklist row is part of the note's paper, so it
    /// follows the paper's ink and not a theme token.
    func applyInk(_ ink: NSColor, font: NSFont) {
        self.ink = ink
        field.font = font
        applyDoneStyling()
        // An SF Symbol tinted by hand: `contentTintColor` on a borderless
        // button is the documented way to recolour a template image, and the
        // note's ink is provably >= 4.5:1 against its own paper
        // (`StickyBoardSelfTest.checkColorContrast`), so the box inherits
        // that margin rather than needing a contrast rule of its own.
        let name = isDone ? "checkmark.square.fill" : "square"
        box.image = NSImage(systemSymbolName: name, accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: Self.boxSide, weight: .regular))
        box.contentTintColor = ink
        box.setAccessibilityValue(isDone ? 1 : 0)
        box.setAccessibilityLabel(field.stringValue.isEmpty ? "Checklist item" : field.stringValue)
        box.toolTip = isDone ? "Mark not done" : "Mark done"
    }

    func setDone(_ done: Bool) {
        guard done != isDone else { return }
        isDone = done
        applyInk(ink, font: field.font ?? .systemFont(ofSize: HelmType.scaled(11)))
    }

    /// A done item is struck through and dimmed, matching the mockup. Both
    /// are applied through `attributedStringValue` rather than by swapping
    /// `textColor`, because the strikethrough has no plain-field equivalent
    /// - and both are re-applied after an edit rather than during one, so a
    /// keystroke never moves the insertion point.
    private func applyDoneStyling() {
        let font = field.font ?? StickyFont.hand(HelmType.scaled(12))
        guard isDone else {
            field.textColor = ink
            field.stringValue = field.stringValue
            return
        }
        field.attributedStringValue = NSAttributedString(
            string: field.stringValue,
            attributes: [
                .font: font,
                .foregroundColor: ink.withAlphaComponent(0.55),
                .strikethroughStyle: NSUnderlineStyle.single.rawValue,
                .strikethroughColor: ink.withAlphaComponent(0.55),
            ])
    }

    @objc private func boxClicked() { onToggle?() }

    #if FM_SELFTESTS
    var debugCheckbox: NSButton { box }
    var debugField: NSTextField { field }
    #endif
}

extension StickyChecklistRowView: NSTextFieldDelegate {
    func controlTextDidChange(_ obj: Notification) {
        onTextChanged?(field.stringValue)
    }

    func controlTextDidEndEditing(_ obj: Notification) {
        if field.stringValue.trimmingCharacters(in: .whitespaces).isEmpty {
            onEmptied?()
            return
        }
        applyDoneStyling()
        onEditingEnded?()
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        guard selector == #selector(NSResponder.insertNewline(_:)) else { return false }
        onReturn?()
        return true
    }
}

/// The body of a checklist note - the rows, the "+ item" affordance and the
/// "2 of 4" footer the mockup prints.
///
/// Swapped in place of the note's text view rather than added beside it: a
/// note is one thing or the other (`StickyNote.checklist`), and rendering
/// both would give the captain two bodies to edit and the store two rival
/// sources for one note's content.
final class StickyChecklistView: NSView {
    private let scroll = NSScrollView()
    private let document = FlippedView()
    private let stack = NSStackView()
    private let addButton = NSButton(title: "+ item", target: nil, action: nil)
    private let summaryLabel = NSTextField(labelWithString: "")

    private var rows: [StickyChecklistRowView] = []
    private var items: [StickyChecklistItem] = []

    var onToggle: ((String) -> Void)?
    var onItemTextChanged: ((String, String) -> Void)?
    var onItemRemoved: ((String) -> Void)?
    var onAddItem: (() -> Void)?
    var onEditingEnded: (() -> Void)?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        // AGENTS.md gotcha (11): a view given manual constraints must clear
        // this *before* they are activated, or AppKit silently pins it to
        // the zero frame it was born with - and a hidden one still fights
        // the window's own fitting size from inside the constraint graph.
        translatesAutoresizingMaskIntoConstraints = false

        scroll.translatesAutoresizingMaskIntoConstraints = false
        scroll.hasVerticalScroller = false
        scroll.hasHorizontalScroller = false
        scroll.drawsBackground = false
        scroll.borderType = .noBorder
        addSubview(scroll)

        // AGENTS.md gotcha (9): a plain `NSView` document view is not
        // flipped, so a checklist shorter than the note would rest against
        // the bottom of the clip view with a gap above it.
        document.translatesAutoresizingMaskIntoConstraints = false
        scroll.documentView = document

        stack.translatesAutoresizingMaskIntoConstraints = false
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 3
        document.addSubview(stack)

        addButton.translatesAutoresizingMaskIntoConstraints = false
        addButton.isBordered = false
        addButton.target = self
        addButton.action = #selector(addClicked)
        addButton.toolTip = "Add a checklist item"
        addSubview(addButton)

        summaryLabel.translatesAutoresizingMaskIntoConstraints = false
        addSubview(summaryLabel)

        NSLayoutConstraint.activate([
            scroll.leadingAnchor.constraint(equalTo: leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: trailingAnchor),
            scroll.topAnchor.constraint(equalTo: topAnchor),
            scroll.bottomAnchor.constraint(equalTo: addButton.topAnchor, constant: -2),

            // AGENTS.md gotcha (4): the document view pins to the **clip**
            // view, never to the scroll view, or an always-visible scroller
            // track draws over its trailing edge.
            document.leadingAnchor.constraint(equalTo: scroll.contentView.leadingAnchor),
            document.widthAnchor.constraint(equalTo: scroll.contentView.widthAnchor),
            document.topAnchor.constraint(equalTo: scroll.contentView.topAnchor),

            stack.leadingAnchor.constraint(equalTo: document.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: document.trailingAnchor),
            stack.topAnchor.constraint(equalTo: document.topAnchor),
            stack.bottomAnchor.constraint(equalTo: document.bottomAnchor),

            addButton.leadingAnchor.constraint(equalTo: leadingAnchor),
            addButton.bottomAnchor.constraint(equalTo: bottomAnchor),

            summaryLabel.trailingAnchor.constraint(equalTo: trailingAnchor),
            summaryLabel.centerYAnchor.constraint(equalTo: addButton.centerYAnchor),
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) not supported") }

    /// Rebuild the rows from a note's checklist.
    ///
    /// Rows are rebuilt wholesale rather than diffed: a note holds a handful
    /// of items, the rebuild happens only on a structural change (a toggle,
    /// an add, a delete - never on a keystroke, which updates the store and
    /// leaves the field alone), and a diffing path would be the third place
    /// in this feature that has to agree about what an item is.
    func apply(items: [StickyChecklistItem], ink: NSColor, font: NSFont) {
        self.items = items
        for row in rows { stack.removeArrangedSubview(row); row.removeFromSuperview() }
        rows = items.map { item in
            let row = StickyChecklistRowView(item: item)
            row.onToggle = { [weak self] in self?.onToggle?(item.id) }
            row.onTextChanged = { [weak self] text in self?.onItemTextChanged?(item.id, text) }
            row.onEmptied = { [weak self] in self?.onItemRemoved?(item.id) }
            row.onReturn = { [weak self] in self?.onAddItem?() }
            row.onEditingEnded = { [weak self] in self?.onEditingEnded?() }
            return row
        }
        for row in rows {
            stack.addArrangedSubview(row)
            row.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        }
        applyInk(ink, font: font)
    }

    func applyInk(_ ink: NSColor, font: NSFont) {
        for row in rows { row.applyInk(ink, font: font) }
        addButton.attributedTitle = NSAttributedString(
            string: "+ item",
            attributes: [.font: font, .foregroundColor: ink.withAlphaComponent(0.55)])
        summaryLabel.attributedStringValue = NSAttributedString(
            string: StickyChecklist.summary(items),
            attributes: [.font: HelmType.chip(), .foregroundColor: ink.withAlphaComponent(0.55)])
    }

    /// Put the caret in the last row - what the captain wants right after
    /// "+ item" or a Return.
    func focusLastRow() { rows.last?.focusField() }

    @objc private func addClicked() { onAddItem?() }

    #if FM_SELFTESTS
    var debugRows: [StickyChecklistRowView] { rows }
    var debugSummaryText: String { summaryLabel.stringValue }
    var debugAddButton: NSButton { addButton }
    #endif
}

// MARK: - Sk-1's floating pill

/// New note and the colour filter, in one pill floating over the cork's foot
/// (Sk-1 on the five-screen redesign board). The first swatch is every note;
/// each of the six after it shows only that colour's notes, and New note then
/// adds a note of that colour.
///
/// A swatch is a `HoverHighlightView` with a click, so it is a real button for
/// VoiceOver and the keyboard (GL-16), and the pill takes no click of its own.
final class StickyBoardFloatingBar: NSView {

    static let swatchSide: CGFloat = 18
    static let height: CGFloat = 40

    var onNewNote: (() -> Void)?
    var onPickColour: ((StickyNoteColor?) -> Void)?
    /// FA-UX-09: the search field's words, on every keystroke.
    var onSearch: ((String) -> Void)?
    var onTidy: (() -> Void)?
    var onPickType: ((StickyBoardType) -> Void)?
    /// The board's face and size, which the type menu ticks.
    var type = StickyBoardType.saved
    /// The colour the board is filtered to; `nil` is every note.
    var selected: StickyNoteColor? {
        didSet { if selected != oldValue { restyleSwatches() } }
    }

    private lazy var newButton = HelmButton(title: "Note", variant: .primary, size: .small, symbol: "plus",
                                            target: self, action: #selector(newTapped))
    private let divider = NSView()
    private let secondDivider = NSView()
    private let row = NSStackView()
    /// FA-UX-09: words that dim every note not holding them.
    let searchField = HelmSearchField(placeholder: "Search notes")
    private lazy var tidyButton = HelmButton(title: "Tidy", variant: .quiet, size: .small, symbol: "square.grid.2x2",
                                             target: self, action: #selector(tidyTapped))
    private lazy var typeButton = HelmButton(title: "", variant: .quiet, size: .small, symbol: "textformat.size",
                                             target: self, action: #selector(typeTapped))
    static let searchWidth: CGFloat = 150
    private var swatches: [(colour: StickyNoteColor?, view: HoverHighlightView)] = []
    private var theme: HelmTheme = ThemeManager.shared.theme

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        translatesAutoresizingMaskIntoConstraints = false
        wantsLayer = true
        layer?.cornerRadius = Self.height / 2
        layer?.borderWidth = 1
        layer?.shadowOpacity = 0.25
        layer?.shadowRadius = 10
        layer?.shadowOffset = CGSize(width: 0, height: -4)
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        setAccessibilityLabel("New note, colour filter, search and board layout")
        newButton.toolTip = "Add a sticky note"
        newButton.setContentHuggingPriority(.required, for: .horizontal)
        divider.wantsLayer = true
        divider.translatesAutoresizingMaskIntoConstraints = false
        row.addArrangedSubview(newButton)
        row.addArrangedSubview(divider)
        for colour in [nil] + StickyNoteColor.allCases.map(Optional.some) {
            let swatch = HoverHighlightView()
            swatch.translatesAutoresizingMaskIntoConstraints = false
            swatch.wantsLayer = true
            swatch.cornerRadius = Self.swatchSide / 2
            swatch.layer?.borderWidth = 1
            swatch.addGestureRecognizer(NSClickGestureRecognizer(target: self, action: #selector(swatchClicked(_:))))
            swatch.accessibilityRoleOverride = .radioButton
            swatch.accessibilityLabelOverride = colour.map { "\(Self.name(of: $0)) notes" } ?? "Every note"
            swatch.toolTip = colour.map { "Show only the \(Self.name(of: $0).lowercased()) notes" } ?? "Show every note"
            NSLayoutConstraint.activate([
                swatch.widthAnchor.constraint(equalToConstant: Self.swatchSide),
                swatch.heightAnchor.constraint(equalToConstant: Self.swatchSide),
            ])
            swatches.append((colour, swatch))
            row.addArrangedSubview(swatch)
        }
        // FA-UX-09: search, Tidy and the board's face and size, after the
        // colours they work alongside.
        secondDivider.wantsLayer = true
        secondDivider.translatesAutoresizingMaskIntoConstraints = false
        row.addArrangedSubview(secondDivider)
        searchField.onTextChanged = { [weak self] words in self?.onSearch?(words) }
        searchField.setAccessibilityLabel("Search notes")
        row.addArrangedSubview(searchField)
        tidyButton.toolTip = "Line the notes up in a grid, grouped by colour"
        typeButton.toolTip = "The board\u{2019}s face and text size"
        typeButton.accessibilityLabelOverride = "Face and text size"
        for view in [tidyButton, typeButton] as [NSView] {
            view.setContentHuggingPriority(.required, for: .horizontal)
            view.setContentCompressionResistancePriority(.required, for: .horizontal)
            row.addArrangedSubview(view)
        }
        row.orientation = .horizontal
        row.alignment = .centerY
        row.spacing = HelmMetrics.s2
        row.setCustomSpacing(HelmMetrics.s3, after: newButton)
        row.setCustomSpacing(HelmMetrics.s3, after: divider)
        if let last = swatches.last?.view { row.setCustomSpacing(HelmMetrics.s3, after: last) }
        row.setCustomSpacing(HelmMetrics.s3, after: secondDivider)
        row.translatesAutoresizingMaskIntoConstraints = false
        addSubview(row)
        NSLayoutConstraint.activate([
            row.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 6),
            row.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -12),
            row.centerYAnchor.constraint(equalTo: centerYAnchor),
            heightAnchor.constraint(equalToConstant: Self.height),
            divider.widthAnchor.constraint(equalToConstant: 1),
            divider.heightAnchor.constraint(equalToConstant: 20),
            secondDivider.widthAnchor.constraint(equalToConstant: 1),
            secondDivider.heightAnchor.constraint(equalToConstant: 20),
            searchField.widthAnchor.constraint(equalToConstant: Self.searchWidth),
        ])
    }

    @objc private func tidyTapped() { onTidy?() }

    /// The face and the size, each a ticked group, in one small menu.
    @objc private func typeTapped() {
        let menu = typeMenu()
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: typeButton.bounds.height + HelmMetrics.s1), in: typeButton)
    }

    func typeMenu() -> NSMenu {
        let menu = NSMenu(title: "Face and text size")
        menu.autoenablesItems = false
        for face in StickyBoardFace.allCases {
            let item = NSMenuItem(title: face.title, action: #selector(typePicked(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = face.rawValue
            item.state = face == type.face ? .on : .off
            menu.addItem(item)
        }
        menu.addItem(.separator())
        for size in StickyBoardTextSize.allCases {
            let item = NSMenuItem(title: "\(size.title) text", action: #selector(typePicked(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = size.rawValue
            item.state = size == type.size ? .on : .off
            menu.addItem(item)
        }
        return menu
    }

    @objc func typePicked(_ item: NSMenuItem) {
        guard let raw = item.representedObject as? String else { return }
        var next = type
        if let face = StickyBoardFace(rawValue: raw) { next.face = face }
        if let size = StickyBoardTextSize(rawValue: raw) { next.size = size }
        type = next
        onPickType?(next)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) not supported") }

    static func name(of colour: StickyNoteColor) -> String {
        colour.rawValue.prefix(1).uppercased() + colour.rawValue.dropFirst()
    }

    func applyTheme(_ theme: HelmTheme) {
        self.theme = theme
        layer?.backgroundColor = HelmTheme.nsColor(theme.chromeBackgroundHex).cgColor
        layer?.borderColor = HelmTheme.nsColor(theme.chromeLineHex).cgColor
        layer?.shadowColor = NSColor.black.cgColor
        divider.layer?.backgroundColor = HelmTheme.nsColor(theme.chromeLineHex).cgColor
        secondDivider.layer?.backgroundColor = HelmTheme.nsColor(theme.chromeLineHex).cgColor
        appearance = NSAppearance(named: theme.mode == .dark ? .darkAqua : .aqua)
        restyleSwatches()
    }

    private func restyleSwatches() {
        let accent = HelmTheme.nsColor(theme.accentHex)
        let edge = NSColor.black.withAlphaComponent(0.18)
        for (colour, swatch) in swatches {
            if let colour {
                swatch.normalColor = HelmTheme.nsColor(colour.paperHex)
            } else {
                // Every note: the six papers as one round mark.
                swatch.normalColor = NSColor(patternImage: Self.allColoursImage(side: Self.swatchSide))
            }
            swatch.hoverColor = swatch.normalColor
            let on = colour == selected
            swatch.layer?.borderWidth = on ? 2.5 : 1
            swatch.layer?.borderColor = (on ? accent : edge).cgColor
            swatch.accessibilityValueOverride = on ? "selected" : nil
        }
    }

    /// The "every note" swatch: the six papers as slices of one disc.
    static func allColoursImage(side: CGFloat) -> NSImage {
        NSImage(size: NSSize(width: side, height: side), flipped: false) { rect in
            let colours = StickyNoteColor.allCases
            let center = NSPoint(x: rect.midX, y: rect.midY)
            for (index, colour) in colours.enumerated() {
                let start = CGFloat(index) / CGFloat(colours.count) * 360
                let end = CGFloat(index + 1) / CGFloat(colours.count) * 360
                let path = NSBezierPath()
                path.move(to: center)
                path.appendArc(withCenter: center, radius: side / 2, startAngle: start, endAngle: end)
                path.close()
                HelmTheme.nsColor(colour.paperHex).setFill()
                path.fill()
            }
            return true
        }
    }

    @objc private func newTapped() { onNewNote?() }

    @objc private func swatchClicked(_ sender: NSClickGestureRecognizer) {
        guard let match = swatches.first(where: { $0.view === sender.view }) else { return }
        onPickColour?(match.colour)
    }

    #if FM_SELFTESTS
    var debugNewButton: HelmButton { newButton }
    /// The swatch for `colour` (`nil`: every note), clicked through its own
    /// recognizer as a real click is.
    func debugClickSwatch(_ colour: StickyNoteColor?) {
        swatches.first { $0.colour == colour }?.view.performPrimaryAction()
    }
    var debugSwatchCount: Int { swatches.count }
    var debugTidyButton: HelmButton { tidyButton }
    var debugTypeButton: HelmButton { typeButton }
    #endif
}

/// FA-UX-09: the board's toast container. It takes no clicks of its own, so
/// the notes under it stay reachable; only a toast inside it is hit.
final class StickyBoardToastHost: NSView {
    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        translatesAutoresizingMaskIntoConstraints = false
        setAccessibilityElement(false)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) not supported") }

    override func hitTest(_ point: NSPoint) -> NSView? {
        let hit = super.hitTest(point)
        return hit === self ? nil : hit
    }
}
