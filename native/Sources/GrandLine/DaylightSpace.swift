// Grand Line - native macOS app.
//
// `DaylightSpace` - the five areas the floating bar's space pills offered,
// and the module-to-space table behind them (Daylight migration §5.3, §5.4).
//
// P-03 of the 2026-11-25 full review removed the floating bar, and with it
// the pills and Home's filter over its module grid. What still reads a space
// is a destination's Recents kicker (`RecentDestinations`, through
// `DaylightModule.space(forDestination:)` and `ModuleTable`).
//
// (A sixth pill, "Today", opened a page of its own for a while. It was
// removed with that page in `fm/grandline-remove-today-calendar-1792553365`,
// and the seam that let a pill be a page went with it -
// `docs/history/39-daily-review.md` has the account.)
//
// **The one rule this file exists to keep true: a space is presentation
// state and nothing else.** No store, poller, registry or notification
// source knows spaces exist. That is deliberate - it means a space can be
// renamed, reordered or dropped without touching a single line of data
// code, and it means nothing in the
// app can develop a second, drifting opinion about which area a page belongs
// to.
//
// The five spaces and their exact membership are a **locked captain
// decision** (the migration spec's own decisions block, items 3-5), restated
// here as code and asserted by `DaylightModuleSelfTest.checkSpaceTable`
// against that same list. Do not re-litigate the membership; if it ever
// genuinely changes, change it here and in that test together so the two
// cannot disagree.

import Foundation

/// One of the five areas the floating bar's space pills offered.
///
/// Declaration order was pill order, left to right, and what `⌘1`…`⌘5`
/// indexed into - `allCases` was the single source for both.
enum DaylightSpace: String, CaseIterable {
    case overview
    case command
    case operations
    case stores
    case engineering

    /// The space's name, which a Recents row shows as its kicker.
    ///
    /// **`.overview`'s label is "Home", not "Overview"** (review #3 §7). The
    /// app had three user-facing names - "Home", "Overview" and "Fleet" - for
    /// two things: the canvas hub, and the fleet dashboard drill page. "Home"
    /// already won the canvas everywhere that matters (`RailDestination
    /// .homeCanvas.title`, the File menu's Cmd-0 item, `HomeCanvasController`
    /// itself), and "Fleet" already won the drill page (`RailDestination
    /// .overview.title`, `DaylightModule.fleet.title`). This pill was the last
    /// surface still calling the canvas's default state "Overview", which read
    /// as a third thing. The **case name** deliberately stays `.overview`: it
    /// is the persisted raw value behind the space selection, and this file's
    /// own header is explicit that a space is presentation state that can be
    /// renamed without touching data code.
    var title: String {
        switch self {
        case .overview: return "Home"
        case .command: return "Command"
        case .operations: return "Operations"
        case .stores: return "Stores"
        case .engineering: return "Engineering"
        }
    }
}

/// Every module the canvas can render.
///
/// A module is *not* a destination: `.briefing` and `.fleet` have no page of
/// their own on the canvas's own terms (they open Overview), and the per-host
/// console pages deliberately have no module at all. The mapping to a
/// `RailDestination` is `opens` below, which is what a card's click calls
/// `show(_:)` with.
///
/// **Every module is one column wide and every card is the same height,
/// except the Morning briefing, which is two columns wide and the same
/// height.** That reads as three decisions and is really the captain's own
/// two, arrived at over three passes:
///
///   1. §6.1 gave the briefing a "wide variant" spanning two grid columns.
///      Phase 2 shipped it.
///   2. PR #259 read a captain instruction about uniform sizing as covering
///      the briefing too and removed the wide variant entirely - `span` and
///      `HelmModuleCard.Content.isWide` were deleted.
///   3. That was a misreading. The briefing genuinely needs the extra width
///      for its generated paragraph, so `gridSpan` below restores it; what
///      the instruction was actually asking for is that *every other* card
///      match, in **height** as well as width - which PR #259 never
///      addressed, since each body kind still rendered at its own natural
///      height and left the rows ragged.
///
/// So: `gridSpan` is 2 for exactly one module and 1 for the rest, and
/// `HelmModuleCard.standardHeight` applies to all of them. Any *other* module
/// asking for span 2 is per-card sizing creeping back;
/// `DaylightModuleSelfTest.checkUniformCardSizing` fails the build if the set
/// of wide modules changes or if a row ever renders cards of differing height.
///
/// **The four Setup sub-pages each get their own card** (`.updates`,
/// `.bootstrap`, `.automation`, `.githubSync`) rather than one aggregate
/// "Setup" card, also on the captain's direct instruction. Each reads the
/// signal its own page owns out of `BackgroundSignalsPoller.lastCounts` -
/// already computed for the Notification Center, never a fresh check from the
/// canvas. They keep the Setup flyout's own glyphs so a captain used to that
/// flyout recognises them here, and they all resolve to §2.2's amber through
/// `opens.domainHue` because the hue belongs to the *area*, not the page.
enum DaylightModule: String, CaseIterable {
    case briefing
    // `fm/grandline-claude-status-card-implement`: the captain's picked
    // "Status strip" readout of Claude's five quota figures. Declared here,
    // directly after `.briefing`, because `canvasOrder` is `allCases`
    // (declaration order) and this is a status line the captain wants at the
    // top of the launch landing - the same reasoning `.poneglyph` and
    // `.commandLibrary` record for their own placements below.
    case claudeStatus
    case fleet
    case tasks
    case mergeQueue
    case console
    // `fm/grandline-devops-space-and-diagram-tool`: declared here, at the end
    // of the Command-space group, because `canvasOrder` below is `allCases`
    // (declaration order) - so a space reassignment ALONE would have left this
    // card rendering first on the Command canvas, ahead of Tasks/Merge queue/
    // Console. `.poneglyph`'s own note below records the same lesson, learned
    // the hard way. Appended to the group rather than slotted in by topic,
    // matching how a new quick-access bar icon is added: the group reads in the
    // order the captain asked for each entry, and appending is what stops a
    // move shuffling a card he already knows the position of.
    case commandLibrary
    // R5-UX-07: the two cards a Personal Home leads with that had no card -
    // what the calendar has next, and the focus timer. Appended to the
    // Command group, after every card the captain already knows the place
    // of, for the same reason as `.commandLibrary` above.
    case calendar
    case focusTimer
    // `fm/grandline-home-card-reorg`: the captain's third placement ask for
    // this card, and the first one that gives it a space of its own. Its two
    // earlier positions were both Overview-only orderings -
    // `fm/polish-straw-hat-overview-card-and-voice-c8d3` declared it right
    // after `.fleet` so the crew sat "beside the briefing and the fleet board
    // at the top of Overview", and `fm/straw-hat-voice-order-composer-polish-8dd2`
    // moved it to the very end of the enum so it rendered LAST on Overview
    // instead. The captain has now asked for it on the **Command** page
    // rather than on Home, so its `space` is `.command` below.
    //
    // The declaration moves here with it, appended to the end of the
    // Command-space group, for exactly the reason `.commandLibrary` above and
    // `.poneglyph` below both record: `canvasOrder` is `allCases`
    // (declaration order), so a group's members render in the order they are
    // declared. Leaving the case at the very end of the enum would have
    // rendered the same way *today* - it is last either way - but only by
    // accident, and the next module appended after it would have silently
    // pushed the crew card ahead of its own. Appending to the group rather
    // than slotting it in by topic keeps the Command canvas reading
    // Tasks / Merge queue / Console / DevOps Commands / Straw Hat Pirates,
    // which is the existing order plus one card at the end.
    case strawHat
    // Vegapunk, Phase 6 ("Reach"): the calls waiting on the captain, cut
    // short. Appended to the Command group after the crew, beside the page
    // it opens (which sits above Crew in the sidebar's Work group), for the
    // reason `.commandLibrary` records: `canvasOrder` is `allCases`, and
    // appending keeps every card the captain already knows where it was.
    case vegapunk
    case health
    case hosts
    case updates
    case bootstrap
    case automation
    case githubSync
    case schedules
    case logAnalyzer
    case kubernetes
    case vault
    // `fm/move-poneglyph-to-stores-space-282a` moved `.poneglyph` here, right
    // after `.vault`, when its `space` moved from `.engineering` to `.stores`
    // below - `DaylightModule.canvasOrder` is `allCases` (declaration order),
    // so leaving the case where it sat beside the other Setup cases would
    // have made its card render first on the Stores canvas, ahead of Vault/
    // Docs/etc., rather than beside the destination it is most often
    // discussed alongside (see `VaultController.swift`'s header for the
    // Vault/Poneglyph naming history).
    case poneglyph
    case docs
    // `fm/grandline-feature-f1-notebook`: appended beside the two markdown
    // destinations it generalises, so the Stores canvas reads Docs, Notebook,
    // Runbooks, Postmortems. `canvasOrder` is `allCases`, so declaration order
    // is the only thing that places a card.
    case notebook
    // `fm/grandline-feature-f4-reading-list`: appended beside the markdown
    // destinations it sits with on the Stores shelf. `canvasOrder` is
    // `allCases`, so declaration order is the only thing that places a card.
    case readingList
    case runbooks
    case postmortems
    case dictation
    case tools
    case whiteboard
    case stickyBoard
    case codePreview
    case settings

    /// Which space this module belongs to, or `nil` for the three that appear
    /// **only** on Overview (locked decision 5: "The Morning briefing and
    /// Fleet cards appear ONLY on Overview", plus `.claudeStatus`, which has
    /// the same "no other home" property).
    ///
    /// `ModuleTableSelfTest` checks that every card with a space sits on its
    /// destination's space in `ModuleTable`.
    var space: DaylightSpace? {
        switch self {
        // `.claudeStatus` joins the same "no other home" set: Claude's quota
        // is not a Command surface, an Operations one, a Store or a Setup
        // page, and the captain asked for this card on the launch landing
        // specifically. `DaylightModuleSelfTest.overviewOnly` is updated with
        // it, per this file's own "change it here and in that test together"
        // rule.
        //
        // `.strawHat` used to be a fourth member of this set
        // (`fm/polish-straw-hat-overview-card-and-voice-c8d3` filed the crew
        // chat here on the reading that it had no natural space of its own).
        // `fm/grandline-home-card-reorg` is the captain's own correction after
        // using the shipped page: the crew is something he *commands*, so the
        // card belongs on Command beside the Console and the task queue rather
        // than on Home. It has a real space now, so it is in the `.command`
        // line below and out of this one.
        case .briefing, .claudeStatus, .fleet: return nil
        // `fm/grandline-devops-space-and-diagram-tool` moved `.commandLibrary`
        // here out of `.stores` below. `fm/grandline-tasks-kanban-devops-split`
        // had promoted it out of `ShiftController`'s own tab switcher into its
        // own destination and filed it under Stores on the reading that a
        // library of saved commands is reference material; the captain used the
        // shipped page and corrected that - a saved shell command is something
        // he *runs*, so it belongs beside the Console he runs it in, not on the
        // shelf beside the docs. Its `domainHue` was already `.teal` (the
        // "running systems" hue Console/Hosts/Log Analyzer/Kubernetes share)
        // and needed no change - that choice reads as more obviously right
        // here than it did in Stores. See `DaylightModuleSelfTest`'s
        // `lockedMembership`, updated alongside this per this file's own
        // "change it here and in that test together" rule.
        //
        // `fm/grandline-home-card-reorg` added `.strawHat` here, out of the
        // Overview-only set above - the captain's own ask after using the
        // shipped Home page. See `DaylightModuleSelfTest`'s `lockedMembership`
        // and `overviewOnly`, both updated alongside this per this file's own
        // "change it here and in that test together" rule.
        case .console, .tasks, .mergeQueue, .commandLibrary, .strawHat, .vegapunk, .calendar, .focusTimer:
            return .command
        case .hosts, .logAnalyzer, .kubernetes, .health, .schedules: return .operations
        // `fm/grandline-docs-split-runbooks-postmortems` added Runbooks and
        // Postmortems here, promoted out of `DocsController`'s own tabs into
        // their own destinations - see `DaylightModuleSelfTest.checkSpaceTable`,
        // updated alongside this per this file's own "change it here and in
        // that test together" rule.
        //
        // Poneglyph's own history: `fm/implement-grand-line-secrets-vault-poneg-ad`
        // moved it (then Automic Vault's hardening panel) out of `.vault` into
        // Setup/Engineering; `fm/swap-vault-poneglyph-naming-in-grand-lin-1f`
        // swapped which feature each of `.vault`/`.poneglyph` shows (Automic
        // Vault's panel reclaimed `.vault`, the credential vault took
        // `.poneglyph`) with no space-table change, since a destination's
        // *slot* is independent of which controller populates it - see
        // `VaultController.swift`'s header for that history. The captain then
        // asked for Poneglyph to move out of Engineering into Stores
        // (`fm/move-poneglyph-to-stores-space-282a`), so it sits here now
        // rather than beside the other four Setup pages.
        case .vault, .poneglyph, .docs, .notebook, .readingList, .runbooks, .postmortems, .tools, .dictation, .whiteboard, .stickyBoard, .codePreview: return .stores
        case .updates, .bootstrap, .automation, .githubSync, .settings: return .engineering
        }
    }

    /// How many grid columns this module's card consumes (§6.1's "wide
    /// variant").
    ///
    /// Two for the Morning briefing and one for everything else - see the
    /// three-pass history in this enum's own doc comment for why that is the
    /// shape rather than "all one" or "whichever card feels important". The
    /// briefing is the only module whose body is prose, and prose needs
    /// measure: at one column its paragraph wrapped so tightly that it had to
    /// be cut to three clauses to fit.
    ///
    /// `HelmResponsiveGrid.packRows` degrades a span-2 card to span 1 in a
    /// single-column grid rather than overflowing, so a very narrow window
    /// needs no special case here.
    var gridSpan: Int {
        switch self {
        case .briefing: return 2
        // Two for the strip as well, and for a reason of the same kind as the
        // briefing's: five columns need measure. At one column (255pt) the
        // five keys truncate to initials; at a real span-2 width (526pt) each
        // column gets ~85pt, which is enough for "EXTRA USAGE" over "$137.62"
        // - measured by `ClaudeStatusCardSelfTest`, not assumed.
        //
        // `HelmResponsiveGrid.packRows` degrades a span-2 card to span 1 in a
        // single-column grid, so `HomeCanvasController.claudeStripColumnCap`
        // splits the strip's columns to match rather than letting them
        // truncate - the same shape as `briefingClauseCap`.
        case .claudeStatus: return 2
        default: return 1
        }
    }

    /// The destination a click on this module's card opens.
    var opens: RailDestination {
        switch self {
        case .briefing, .fleet: return .overview
        // The Claude-usage control lives on Console - the same destination
        // `HomeCanvasController.follow` already resolves a `.quota` briefing
        // clause to, and for the same stated reason: open the page that owns
        // the thing the card is about rather than invent a destination.
        case .claudeStatus: return .console
        case .strawHat: return .strawHat
        case .vegapunk: return .vegapunk
        case .tasks: return .shift
        case .mergeQueue: return .review
        case .console: return .console
        case .health: return .health
        case .hosts: return .hosts
        case .updates: return .updates
        case .bootstrap: return .bootstrap
        case .automation: return .automation
        case .githubSync: return .githubSync
        case .poneglyph: return .poneglyph
        case .schedules: return .schedules
        case .logAnalyzer: return .logAnalyzer
        case .kubernetes: return .kubernetes
        case .vault: return .vault
        case .docs: return .docs
        case .notebook: return .notebook
        case .readingList: return .readingList
        case .runbooks: return .runbooks
        case .postmortems: return .postmortems
        case .dictation: return .dictation
        case .tools: return .tools
        case .whiteboard: return .whiteboard
        case .stickyBoard: return .stickyBoard
        case .codePreview: return .codePreview
        case .commandLibrary: return .commandLibrary
        case .calendar: return .calendar
        case .focusTimer: return .shift
        case .settings: return .settings
        }
    }

    /// The space a given destination belongs to, which a Recents row's
    /// kicker reads.
    ///
    /// R2-ARCH-03: read from `ModuleTable.rows`, the one place a destination's
    /// identity is written down. It was derived from this enum's own card
    /// table before (B5), preferring the module that lives on a space over an
    /// Overview-only card that merely deep-links there; `ModuleTableSelfTest`
    /// now checks the other way round - that every card with a space sits on
    /// its destination's space.
    ///
    /// `nil` for `.overview` and `.homeCanvas`, which belong to no space.
    static func space(forDestination dest: RailDestination) -> DaylightSpace? {
        ModuleTable.descriptor(for: dest)?.space
    }

    /// §4's SF Symbol for this module's gradient tile. Every one of these is
    /// verified to resolve by `DaylightModuleSelfTest.checkSymbolsResolve` -
    /// `NSImage(systemSymbolName:)` returns nil silently, and this app has
    /// shipped an invisible icon exactly that way before.
    var symbol: String {
        switch self {
        case .briefing: return "cup.and.saucer.fill"
        case .claudeStatus: return "gauge.with.needle"
        case .fleet: return "sailboat.fill"
        // Only the fallback: `HomeCanvasController.fillStrawHat` gives this
        // card `StrawHatFlag.image`, the crew's own Jolly Roger. Kept in sync
        // with `RailDestination.strawHat.symbol` by hand - a card and the page
        // it opens should not disagree even in their fallback.
        case .strawHat: return "person.3.fill"
        // Kept in sync with the Vegapunk row's own symbol in `ModuleTable` by
        // hand, like `.strawHat` above.
        case .vegapunk: return "brain.head.profile"
        case .tasks: return "checkmark.circle.fill"
        case .mergeQueue: return "arrow.triangle.branch"
        case .console: return "terminal.fill"
        case .health: return "heart.text.square.fill"
        case .hosts: return "desktopcomputer"
        case .updates: return "steeringwheel"
        case .bootstrap: return "hammer.fill"
        case .automation: return "bolt.fill"
        case .githubSync: return "arrow.2.squarepath"
        case .poneglyph: return "doc.text.image"
        case .schedules: return "clock.fill"
        case .logAnalyzer: return "text.magnifyingglass"
        case .kubernetes: return "cube.transparent"
        case .vault: return "lock.fill"
        case .docs: return "book.fill"
        // Kept in sync with `RailDestination.notebook.symbol` by hand, like
        // `.strawHat` and `.commandLibrary` below - a card and the page it
        // opens should not disagree even in their fallback.
        case .notebook: return "book.and.wrench"
        // Kept in sync with `RailDestination.readingList.symbol` by hand, like
        // `.notebook` above - a card and the page it opens should not disagree
        // even in their fallback.
        case .readingList: return "bookmark.fill"
        case .runbooks: return "list.bullet.rectangle"
        case .postmortems: return "doc.text.magnifyingglass"
        case .dictation: return "mic.fill"
        case .tools: return "wrench.and.screwdriver.fill"
        case .whiteboard: return "scribble.variable"
        case .stickyBoard: return "note.text"
        case .codePreview: return "chevron.left.forwardslash.chevron.right"
        // Kept in sync with `RailDestination.commandLibrary.symbol` by hand,
        // like `.strawHat` above - a card and the page it opens should not
        // disagree even in their fallback.
        case .commandLibrary: return "books.vertical"
        case .calendar: return "calendar.badge.checkmark"
        case .focusTimer: return "timer"
        case .settings: return "slider.horizontal.3"
        }
    }

    /// §2.2's hue for this area of the app.
    ///
    /// Read from the destination this module opens wherever that is the same
    /// idea (`RailDestination.domainHue`, Phase 1's own table), so the module
    /// card and the drill page it opens can never disagree about a hue. The
    /// two exceptions are `.briefing`/`.fleet`, which share one destination
    /// (`.overview`) but not a hue: the briefing is amber (§4), Fleet is
    /// blue. `.strawHat` needs no exception - it opens its own destination,
    /// so the `default` below reads that page's own violet.
    var hue: HelmDomainHue {
        switch self {
        case .briefing: return .amber
        case .fleet: return .blue
        // Identity, not a verdict: the card's hue must not move with the
        // reading, or a comfortable week and an exhausted one would be two
        // different cards. The severity lives in the strip's own tracks.
        case .claudeStatus: return .violet
        default: return opens.domainHue
        }
    }

    /// The card's title.
    var title: String {
        switch self {
        case .briefing: return "Morning briefing"
        case .claudeStatus: return "Claude"
        case .fleet: return "Fleet"
        case .strawHat: return "Straw Hat Pirates"
        case .vegapunk: return "Vegapunk"
        case .tasks: return "Tasks"
        case .mergeQueue: return "Merge queue"
        case .console: return "Console"
        case .health: return "Health"
        case .hosts: return "Hosts"
        case .updates: return "Updates"
        case .bootstrap: return "Bootstrap"
        case .automation: return "Automation"
        case .githubSync: return "GitHub Sync"
        case .poneglyph: return "Poneglyph"
        case .schedules: return "Schedules"
        case .logAnalyzer: return "Log Analyzer"
        case .kubernetes: return "Kubernetes"
        case .vault: return "Vault"
        case .docs: return "Docs"
        case .notebook: return "Notebook"
        case .readingList: return "Reading List"
        case .runbooks: return "Runbooks"
        case .postmortems: return "Postmortems"
        case .dictation: return "Dictation"
        case .tools: return "Tools"
        case .whiteboard: return "Whiteboard"
        case .stickyBoard: return "Sticky Board"
        case .codePreview: return "Code Preview"
        case .commandLibrary: return "DevOps Commands"
        case .calendar: return "Calendar"
        case .focusTimer: return "Focus timer"
        case .settings: return "Settings"
        }
    }

    /// Canvas order, top-left to bottom-right. Declaration order is the
    /// order - `allCases` is the only list.
    static var canvasOrder: [DaylightModule] { allCases }
}
