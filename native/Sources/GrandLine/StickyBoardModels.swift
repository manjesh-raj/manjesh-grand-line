// Grand Line - native macOS app.
//
// The Sticky Board's data model - a freeform corkboard of draggable, colored
// sticky notes for quick thoughts (captain's own request; a Lavish-reviewed
// interaction reference lives at
// `data/grandline-sticky-board/reference-cleaner-mockup.html`, inspiration
// only, never embedded - see `StickyBoardController.swift`'s header for what
// that means in practice).
//
// **Note colors are a deliberate exception to this app's "everything is a
// theme token" rule.** Every other surface in this app resolves its colors
// through `HelmTheme`/`HelmTint` so it looks right in every theme. A real
// sticky note does not re-tint itself when the room's lighting changes - the
// captain's own instruction was explicit that the six paper hues below stay
// literal, fixed values. What DOES follow the active theme is the board's own
// background/chrome (`StickyBoardController.applyTheme`), never the notes
// sitting on it.
//
// **The board underneath them is a THIRD category, and the distinction is
// the whole point of `fm/grandline-sticky-code-preview-polish`.** The
// captain's own correction was that the board itself is a real cork board
// (see `StickyBoardCork` below): cork is cork, so its hue is literal in the
// same way a note's paper is - but a cork board photographed in a dark room
// is a *darker* cork, so its tone genuinely follows the app's light/dark
// mode. So there are three rules in this feature, not two:
//
//   - Board/toolbar/header chrome: full theme tokens (`HelmTheme`), like
//     every other page in the app.
//   - The cork surface and its wood frame: literal cork/wood hues, chosen
//     per `theme.mode` - never per palette, so every light theme shows
//     the same cork and every dark one the same darker cork.
//   - A note's own paper: one literal value, identical in every theme.
//
// Every (paper, ink) pair below clears WCAG AA's 4.5:1 text floor with real
// margin (8.75-10.25:1, computed with the exact formula `HelmContrast.ratio`
// uses) - verified in `StickyBoardSelfTest.checkColorContrast`, not just
// eyeballed. Both light and dark chrome around the note reads fine because
// the ink is dark-on-light in every case, independent of the app's own
// light/dark state - a real physical sticky note doesn't get harder to read
// because the room went dark either.

import AppKit

/// One of the six fixed paper colors a note can be. Declaration order is the
/// order `StickyBoardController`'s "+ New Note" picks from, and the order the
/// (rare, manual) color-swap menu on a note offers them in.
enum StickyNoteColor: String, CaseIterable, Codable {
    case yellow, pink, blue, green, orange, purple

    /// How the colour is named in F6's `Colour \u{25B8}` submenu. Capitalised
    /// here rather than at the call site so the menu never has to know that
    /// the raw value happens to be a lowercase English colour word.
    var displayName: String {
        rawValue.prefix(1).uppercased() + rawValue.dropFirst()
    }

    /// The note's paper fill.
    var paperHex: String {
        switch self {
        case .yellow: return "FFE066"
        case .pink: return "FFB3C6"
        case .blue: return "9BD3F5"
        case .green: return "A8E6A1"
        case .orange: return "FFC98A"
        case .purple: return "D3B3F5"
        }
    }

    /// The one ink color used for every label on this note - header kicker
    /// and body text alike. A single opaque value per color (not an
    /// alpha-reduced "muted" variant) is what keeps every text element on the
    /// note provably above the 4.5:1 floor without a second contrast check.
    var inkHex: String {
        switch self {
        case .yellow: return "3A2E00"
        case .pink: return "4A0E24"
        case .blue: return "0A2E45"
        case .green: return "0F3010"
        case .orange: return "4A2600"
        case .purple: return "2E1045"
        }
    }

    /// A touch darker than `paperHex` - the note's own border/fold-corner
    /// shading, drawn at low alpha over the paper so it works for all six
    /// colors without a seventh hardcoded value.
    static let edgeShadeAlpha: Double = 0.18
}

/// The cork board's own surface and frame - literal cork/wood hues chosen by
/// the app's light/dark **mode**, never by palette. See this file's header for
/// why this is a deliberate third colour category rather than either a theme
/// token or a fixed literal.
///
/// The captain's authoritative reference is a photo of a real corkboard in a
/// wooden picture frame: tan/brown flecked cork inside a wood-toned border.
/// (An earlier "detective corkboard" mockup showed a green felt board; the
/// captain's own later correction explicitly overrides it - "NOT the green
/// felt board", "use the plain cork-photo reference as the authoritative
/// colour/material direction". Where a spec's summary line and the captain's
/// own explicit description disagree, AGENTS.md's standing rule is that the
/// description wins.)
enum StickyBoardCork {
    /// The cork's base fill. The flecks in `StickyBoardCanvasView`'s tile are
    /// drawn as lighter/darker variants of exactly this.
    static func baseHex(dark: Bool) -> String { dark ? "5A4130" : "C9A87C" }

    /// The darker speck. Cork's own pits read as shadow, so this is the base
    /// pushed toward black rather than a separate hue.
    static func fleckDarkHex(dark: Bool) -> String { dark ? "42301F" : "A8834F" }

    /// The lighter speck - the raised, catching-the-light half of the grain.
    static func fleckLightHex(dark: Bool) -> String { dark ? "6E5340" : "DCC099" }

    /// The picture-frame band around the board. Drawn as the board card's own
    /// fill with the scroll view inset inside it (see
    /// `StickyBoardController`), which is what makes it read as a frame the
    /// cork sits inside rather than a border stroked on top of it.
    static func frameHex(dark: Bool) -> String { dark ? "3B2A1B" : "8B5E3C" }

    /// How wide that band is.
    ///
    /// Sk-1 thinned it from 7pt to 4pt: the frame reads as an edge round the
    /// cork rather than a second brown block beside it.
    static let frameWidth: CGFloat = 4
}

/// The Sticky Board's own font roles.
///
/// Named-font wrapping goes through a small feature-scoped accessor rather
/// than an inline `NSFont(name:)` at each call site - `ShiftFont` (Shift's
/// Georgia serif) is the established precedent for exactly this shape. Two
/// things this buys that a literal would not:
///
///   - **A ranked fallback chain.** `NSFont(name:size:)` returns `nil` for a
///     name macOS does not have, and the usual `?? .systemFont` then fails
///     *silently* - a typo ships as "the handwriting font didn't apply" with
///     no error anywhere (`NSFont(name: "Chalkboard-Regular", ...)` is a real
///     example: `Chalkboard` resolves, `Chalkboard-Regular` does not).
///     `resolve(_:size:)` walks a list and only falls back to the system font
///     when every candidate is genuinely absent.
///   - **One place for a self-test to assert the resolution actually
///     happened**, which `StickyBoardSelfTest.checkFonts` does by checking the
///     resolved face is not the system font.
///
/// Every name below was verified to resolve on macOS before shipping.
enum StickyFont {
    /// The note body: a real handwriting face, per the captain's reference
    /// photo of index cards. Noteworthy leads because it stays legible at
    /// small sizes across several lines, which a marker face does not.
    static func hand(_ size: CGFloat) -> NSFont {
        resolve(["Noteworthy-Light", "BradleyHandITCTT-Bold", "MarkerFelt-Thin", "Chalkboard"], size: size)
    }

    /// The note's own title line - the reference photo's "IDEA #01" /
    /// "QUESTION" / "CLUE" header. Same family as the body where possible, so
    /// a note reads as one hand.
    static func handBold(_ size: CGFloat) -> NSFont {
        resolve(["Noteworthy-Bold", "BradleyHandITCTT-Bold", "MarkerFelt-Wide", "ChalkboardSE-Bold"], size: size)
    }

    /// FA-UX-09's Plain face: the system face, regular for a body.
    static func plain(_ size: CGFloat) -> NSFont { .systemFont(ofSize: size, weight: .regular) }

    /// FA-UX-09's Plain face for a title.
    static func plainBold(_ size: CGFloat) -> NSFont { .systemFont(ofSize: size, weight: .semibold) }

    /// The board's own case-file header - the reference's typewriter voice.
    static func typewriter(_ size: CGFloat) -> NSFont {
        resolve(["AmericanTypewriter-Bold", "CourierNewPS-BoldMT"], size: size)
    }

    /// Walks `names` in order, returning the first face macOS actually has.
    /// Falls back to a bold system font only when none of them resolve.
    static func resolve(_ names: [String], size: CGFloat) -> NSFont {
        for name in names {
            if let font = NSFont(name: name, size: size) { return font }
        }
        return .systemFont(ofSize: size, weight: .semibold)
    }
}

/// FA-UX-09: the board's face. Handwriting is the captain's own choice and
/// stays the default; Plain is the system face, for a board read at a
/// glance or at a small size, where a thin hand is hard to read.
enum StickyBoardFace: String, CaseIterable {
    case handwriting
    case plain

    var title: String { self == .handwriting ? "Handwriting" : "Plain" }
}

/// FA-UX-09: the board's text size, as a step on the sizes a note was
/// designed at (title 14, body 14, checklist 13).
enum StickyBoardTextSize: String, CaseIterable {
    case small
    case medium
    case large

    var title: String { rawValue.prefix(1).uppercased() + rawValue.dropFirst() }
    var scale: CGFloat {
        switch self {
        case .small: return 0.86
        case .medium: return 1
        case .large: return 1.22
        }
    }
}

/// The board's face and size together - what a note's fonts come from.
///
/// A display choice, so it is kept on this Mac (`AppDefaults`) and not in
/// `notes.yaml`: a second Mac reading the same notes may want them larger,
/// and nothing about a note's content depends on it. There is one board,
/// so "per board" is this pair.
struct StickyBoardType: Equatable {
    var face: StickyBoardFace = .handwriting
    var size: StickyBoardTextSize = .medium

    static let faceKey = "fm.stickyBoard.face"
    static let sizeKey = "fm.stickyBoard.textSize"

    static var saved: StickyBoardType {
        let store = AppDefaults.store
        return StickyBoardType(
            face: store.string(forKey: faceKey).flatMap(StickyBoardFace.init(rawValue:)) ?? .handwriting,
            size: store.string(forKey: sizeKey).flatMap(StickyBoardTextSize.init(rawValue:)) ?? .medium)
    }

    func save() {
        let store = AppDefaults.store
        // The defaults are not written, so a Mac that never chose follows
        // any future change of default.
        if face == .handwriting { store.removeObject(forKey: Self.faceKey) } else { store.set(face.rawValue, forKey: Self.faceKey) }
        if size == .medium { store.removeObject(forKey: Self.sizeKey) } else { store.set(size.rawValue, forKey: Self.sizeKey) }
    }

    /// A note's body (and its title's placeholder) at `designed` points.
    func body(_ designed: CGFloat) -> NSFont {
        let points = HelmType.scaled(designed * size.scale)
        return face == .handwriting ? StickyFont.hand(points) : StickyFont.plain(points)
    }

    /// A note's title.
    func title(_ designed: CGFloat) -> NSFont {
        let points = HelmType.scaled(designed * size.scale)
        return face == .handwriting ? StickyFont.handBold(points) : StickyFont.plainBold(points)
    }
}

/// One sticky note. `id` is the on-disk identity (never regenerated from
/// content, matching `DocsRunbook`'s own convention) so an edit never orphans
/// the record.
struct StickyNote: Identifiable, Equatable {
    let id: String
    /// The captain's own short label for this note, rendered as its own bold
    /// header line above the body - the reference photo's index-card headers.
    /// Empty is a legitimate value (a note with nothing but body text), which
    /// is why it is not optional: the view renders a placeholder rather than
    /// collapsing the row, so the field stays discoverable.
    var title: String
    var text: String
    var color: StickyNoteColor
    /// Top-left position on the board, in the board's own (flipped, y grows
    /// downward) coordinate space - the same convention this app's other
    /// document views (`FlippedView`) already use, and the natural reading of
    /// a "top"/"left" position the reference mockup itself uses.
    var x: Double
    var y: Double
    /// A small, fixed tilt for the casual paper-note look (roughly -4...4
    /// degrees) - computed once, at creation, and never re-randomized on a
    /// later load. Persisting it (rather than re-rolling it every launch) is
    /// what makes the board look the same note to note across a relaunch,
    /// which is the whole point of a physical corkboard metaphor.
    /// The note's own size. Persisted per note (like `x`/`y`) so a note the
    /// captain grew to hold a longer thought is still that size next launch.
    /// Clamped to `StickyBoardMetrics.minNoteSize...maxNoteSize` on the way in
    /// and out - see `StickyBoardMetrics.clampSize(_:)`.
    var width: Double
    var height: Double
    var rotationDegrees: Double
    var createdAt: Date
    /// When this note was archived, or `nil` while it is on the board -
    /// review #3's UX10 ("no archive/done […] it is beautiful and currently a
    /// dead end after ~12 notes").
    ///
    /// A date rather than a `Bool`, for the same reason
    /// `VaultCredential.lastUsedAt` is: "archived" and "archived on Tuesday"
    /// cost the same to store, and the second one can be sorted and read back.
    /// The archive drawer lists newest-first off this.
    ///
    /// Defaulted so every existing call site that builds a `StickyNote`
    /// compiles unchanged; the *decoder* has its own fallback, which is the
    /// half GL-01 is actually about - see `StickyBoardStore.note(from:)`.
    var archivedAt: Date?

    /// The checklist note variant (review #3's F6), or `nil` for an ordinary
    /// free-text note.
    ///
    /// **Optional, not an empty array**, and the distinction carries real
    /// meaning: `nil` is "this is a text note", `[]` is "this is a checklist
    /// the captain has emptied", and those two render differently (a text
    /// note shows its body field, an empty checklist shows its "+ item"
    /// affordance and an honest "No items yet"). Collapsing them would make
    /// deleting a checklist's last item silently turn the note back into a
    /// text note under the captain's cursor.
    ///
    /// `text` remains the authoritative plain-text rendering whenever this is
    /// non-nil - see `StickyChecklist`'s own doc comment for why, and
    /// `StickyBoardStore.setChecklist` for the one place that keeps the two
    /// in step.
    var checklist: [StickyChecklistItem]?

    var isArchived: Bool { archivedAt != nil }

    var isChecklist: Bool { checklist != nil }

    var size: CGSize { CGSize(width: width, height: height) }
}

// MARK: - Promotion to a task (review #3's UX10)

/// Turning a sticky note into a real task.
///
/// The finding names the mapping exactly - "title→title, text→description,
/// colour→priority mapping" - and this is that mapping, kept as pure logic so
/// `StickyBoardSelfTest` can assert it without a store, a board or a window.
///
/// **The colour mapping is a convention this app is inventing**, so it is
/// written down rather than left implicit: red-family notes (pink, orange) are
/// the ones a captain reaches for when something is urgent, so they become
/// `.high`; blue and green read as calm on a corkboard and become `.low`; the
/// default yellow and purple are `.normal`. It is a guess at intent, and it is
/// a *starting* value the task editor can change, which is why the promotion
/// opens the editor rather than silently filing a task.
enum StickyNotePromotion {
    static func priority(for color: StickyNoteColor) -> ShiftPriority {
        switch color {
        case .pink, .orange: return .high
        case .blue, .green: return .low
        case .yellow, .purple: return .normal
        }
    }

    /// The task a note becomes, before the captain edits it.
    ///
    /// A note's title is optional by design (the board renders a placeholder),
    /// so an untitled note falls back to its first non-empty line - the same
    /// `displayTitle` rule ⌘K's sticky rows and the hub's peek already use, so
    /// one note is named the same way wherever this app names it. The body
    /// then becomes the description *minus* nothing: the whole text is carried
    /// across even when its first line was borrowed for the title, because
    /// silently dropping a line from the captain's own note would be the worst
    /// possible failure mode for a promotion.
    static func task(from note: StickyNote, now: Date = Date()) -> ShiftTask {
        var task = ShiftTask.fresh(now: now)
        task.title = UnifiedSearchStickyNoteProvider.displayTitle(for: note)
        // A checklist note's `text` is already its markdown rendering (see
        // `StickyChecklist`), so a promoted checklist arrives in the task's
        // description as `- [x] …` lines rather than as nothing - no special
        // case needed here, which is the whole point of keeping `text` in
        // sync rather than storing the body in two rival places.
        task.description = note.text
        task.priority = priority(for: note.color)
        return task
    }
}

// MARK: - The checklist note (review #3's F6)

/// One line of a checklist note.
///
/// `id` is stable and persisted for exactly the reason `StickyNote.id` is:
/// the view toggles and renames items by id, and an id re-derived from the
/// item's own text would change the moment the captain edits that text -
/// which is precisely when the view is holding a reference to it.
struct StickyChecklistItem: Identifiable, Equatable {
    let id: String
    var text: String
    var isDone: Bool

    static func fresh(text: String = "", isDone: Bool = false) -> StickyChecklistItem {
        StickyChecklistItem(id: UUID().uuidString, text: text, isDone: isDone)
    }
}

/// The pure logic behind the checklist note variant - parsing, rendering,
/// toggling and counting - with no store, no view and no window, so
/// `StickyBoardSelfTest` can assert all of it in CI's blocking lane.
///
/// **`StickyNote.text` stays the authoritative plain-text rendering of a
/// checklist**, kept in sync by the store on every checklist change. That is
/// a deliberate design choice rather than an implementation detail, and it
/// buys four things at the cost of one derived field:
///
///   - `⌘K`'s sticky provider, the hub's peek and
///     `UnifiedSearchStickyNoteProvider.displayTitle` keep working over a
///     checklist note with no changes at all - they read `text`.
///   - `StickyNotePromotion` carries a checklist into a task's description
///     as readable markdown, again with no special case.
///   - "Turn back into text" is lossless and needs no second stored copy of
///     the body: dropping the checklist leaves exactly the markdown the
///     captain was already looking at.
///   - A build that does not know what `checklist:` is still renders the
///     note's content, because the content is in `text` where it has always
///     been. (It would lose the *done* flags on a rewrite were it not for
///     `StickyBoardStore`'s unknown-key passthrough - see that file.)
enum StickyChecklist {
    /// `- [x] ` / `- [ ] `, plus the plain `- ` / `* ` bullets a captain is
    /// as likely to have typed by hand, and a bare line (which becomes an
    /// unchecked item). Everything after the marker is the item's text.
    static func items(fromText text: String) -> [StickyChecklistItem] {
        text.components(separatedBy: .newlines)
            .compactMap { line in
                let trimmed = line.trimmingCharacters(in: .whitespaces)
                guard !trimmed.isEmpty else { return nil }
                return StickyChecklistItem.fresh(text: itemText(trimmed), isDone: isDoneMarker(trimmed))
            }
    }

    /// The inverse: the markdown a checklist renders to, one item per line.
    static func text(fromItems items: [StickyChecklistItem]) -> String {
        items.map { "- [\($0.isDone ? "x" : " ")] \($0.text)" }.joined(separator: "\n")
    }

    /// "2 of 4" - the footer the mockup prints under a checklist note. An
    /// empty checklist says so rather than reading "0 of 0", which looks
    /// like a bug rather than like an empty list.
    static func summary(_ items: [StickyChecklistItem]) -> String {
        guard !items.isEmpty else { return "No items yet" }
        return "\(items.filter(\.isDone).count) of \(items.count)"
    }

    /// Flips one item, returning a whole new array - the store writes the
    /// result, so the toggle itself stays a pure function a test can assert
    /// without a store. Unknown ids are a no-op, not a crash.
    static func toggling(_ items: [StickyChecklistItem], id: String) -> [StickyChecklistItem] {
        items.map { $0.id == id ? StickyChecklistItem(id: $0.id, text: $0.text, isDone: !$0.isDone) : $0 }
    }

    // MARK: Parsing helpers

    private static func isDoneMarker(_ trimmed: String) -> Bool {
        let lowered = trimmed.lowercased()
        return lowered.hasPrefix("- [x]") || lowered.hasPrefix("* [x]")
    }

    /// Strips whichever marker the line carries. Deliberately ordered
    /// longest-first: `- [ ] ` starts with `- `, so testing the bare bullet
    /// first would leave `[ ] ` in the item's own text.
    private static func itemText(_ trimmed: String) -> String {
        for marker in ["- [x]", "- [X]", "- [ ]", "* [x]", "* [X]", "* [ ]", "- ", "* "] {
            if trimmed.lowercased().hasPrefix(marker.lowercased()) {
                return String(trimmed.dropFirst(marker.count)).trimmingCharacters(in: .whitespaces)
            }
        }
        return trimmed
    }
}
