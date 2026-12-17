// Grand Line - native macOS app.
//
// GL-37 (production review section 6): the destination table, and
// lazy-mount-with-permanent-retention for everything that does not own a
// live process.
//
// **What this replaces.** Adding a body destination used to mean editing six
// hand-maintained sites in lockstep: the `RailDestination` case, a stored
// property on `AppShellController`, an `addChild` line, the `embed(...)`
// array, a `case` in `show(_:)`, and a line in `hideAllDestinations()`.
// Missing any one of them fails in a different, non-obvious way (a
// destination that never appears, one that never hides, one whose title is
// wrong). Now it is the `RailDestination` case plus one `register(...)` line
// here. (That enum's declaration order used to be the icon rail's own
// top-to-bottom order; Daylight Phase 2 removed the rail, so the order is
// free - see `RailDestination.swift`'s own Phase 2 note.)
//
// **Why lazy.** Every fixed destination used to run `loadView` during app
// launch and then stay mounted forever with only `isHidden` toggled. Two
// separate costs came out of that. The launch cost is real work for pages
// the captain may never open in a session (Docs spawns a `WKWebView`
// unconditionally; Tools, Log Analyzer and the four Setup pages each build a
// full page of chrome). The layout cost is subtler and has caused three
// production incidents already: an ordinary hidden `NSView`'s constraints
// still participate fully in the window's Auto Layout, so a hidden
// destination can and did cap the whole window's width (AGENTS.md gotchas
// (11) and (13) are both write-ups of exactly that). A destination that was
// never opened now contributes nothing to either.
//
// **Why retention, not teardown.** Once mounted, a slot stays mounted for
// the process's life. Tearing a destination down on navigate-away would
// throw away in-progress state a captain expects to find again (a half-typed
// Log Analyzer paste, an expanded Docs runbook, a Tools tab) and would
// reintroduce the exact failure mode the permanent-mount model was chosen to
// avoid. Host pages already work this way - built on first connect, kept
// until the host is deleted - so this makes the fixed destinations match a
// model this app already relies on rather than inventing a second one.
//
// **What stays eager, and why.** `mountsEagerly` is not a performance
// escape hatch; each of the three uses is a real invariant:
//
//   - `.console` owns live PTYs. The shared Firstmate console opens its own
//     Shell tab at launch (`ConsoleController.openFirstmateHost`), and a
//     running child process must never be waiting on a view that does not
//     exist yet.
//   - `.overview` and `.review` seed the "needs you" counts at launch
//     (`refreshIfNeeded()`), and both controllers render that count *through
//     their own views* - their view properties are implicitly-unwrapped
//     optionals built in `loadView`, so their render path cannot run against
//     an unloaded controller. Decoupling their data fetch from their render
//     is a real refactor of both pages and is deliberately not folded into
//     this change; until then, seeding the count requires the view. (Those
//     counts fed the rail's badges when this was written; since Daylight
//     Phase 2 they feed the Notification Center and the canvas's Fleet /
//     Merge-queue chips instead - same counts, same trigger.)
//   - `.homeCanvas` is the launch landing and the target of every drill
//     page's back button, so it can never wait for a first visit.
//
// Everything else - Hosts, Tasks, DevOps Commands, Log Analyzer, Tools,
// Vault, Dictation, Docs, the four Engineering setup pages (Updates,
// Bootstrap, Automation, GitHub Sync) and Settings - is lazy.
//
// **And lazy means constructed, not only mounted** (PERF-01 of the 2026-10
// end-to-end review). A slot holds a closure that reaches its controller, and
// `AppShellController` declares every non-eager page as a `lazy var`, so the
// first `show(_:)` is what builds the page as well as what mounts it. Until
// that change every controller was built in the shell's `init`, before the
// window existed - see `AppShellController`'s "Lazy destinations" note.

import AppKit

// MARK: - DaylightDrillActions

/// Daylight §6.4: a destination's own "primary + quiet actions", hoisted into
/// the shell's drill header.
///
/// **Why a protocol rather than a switch in `AppShellController`.** GL-37's
/// whole point was that adding or migrating a destination should not mean
/// editing the shell in lockstep with the page - so the shell *asks* the
/// mounted controller what its actions are, and a destination Phase 4 has not
/// reached yet simply does not conform. That also means the migration order is
/// visible in the code: the set of conformers is exactly the set of restyled
/// drill pages.
///
/// The views are caller-owned. A page keeps its Refresh button, its sync pill,
/// and whatever enabled/spinner state it already manages on them - the header
/// only positions them.
protocol DaylightDrillActions: AnyObject {
    var drillHeaderActions: [NSView] { get }

    /// §6.4's "`caption()` subtitle with live numbers". `nil` falls back to
    /// `RailDestination.drillSubtitle`, the static line about the *area* that
    /// every unmigrated destination still shows.
    ///
    /// A page whose numbers change after the header was configured tells the
    /// shell by calling the closure it was handed (`onDrillSubtitleChanged`),
    /// rather than reaching into the header itself - the header belongs to the
    /// shell, and a page writing to it directly is how two owners of one view
    /// start disagreeing.
    var drillHeaderSubtitle: String? { get }
}

extension DaylightDrillActions {
    var drillHeaderSubtitle: String? { nil }
}

/// One mountable body view.
///
/// **One-to-one with `RailDestination` but for one door, and deliberately
/// still its own type.** `.calendar` shows on `.shift`'s slot, because the
/// Calendar is Tasks' view behind a sidebar row of its own (tasks-calendar
/// plan PR 4). It was not always one-to-one before that either: `.updates`/`.bootstrap`/
/// `.automation`/`.githubSync` shared a single `SetupContainerController`
/// slot until `fm/grandline-separate-setup-destinations` un-merged them (see
/// `RailDestination.slot` below for the captain's own reasoning), and
/// `.poneglyph` was a fifth tab of that same container before it. Keeping the
/// separate type is what let both of those be a table edit rather than a
/// refactor of everything keyed on it - a body view and a place you can
/// navigate to are genuinely different concepts, and this app has now moved
/// the line between them twice.
enum DestinationSlotID: String, CaseIterable {
    /// Daylight Phase 2's home canvas - eagerly mounted, because it is the
    /// launch landing and the target of every drill page's back button.
    case homeCanvas
    case overview, strawHat, console, hosts, shift, review, logAnalyzer, kubernetes
    case tools, whiteboard, codePreview, stickyBoard, commandLibrary, vault, dictation, schedules, health, docs, notebook, readingList, runbooks, postmortems, poneglyph, settings
    /// The four Engineering setup pages. One slot each since
    /// `fm/grandline-separate-setup-destinations`; they shared a single
    /// `setup` slot before that.
    case updates, bootstrap, automation, githubSync
    case devopsHub
    case vegapunk
}

extension RailDestination {
    /// Which body view this destination shows.
    var slot: DestinationSlotID {
        switch self {
        case .homeCanvas: return .homeCanvas
        case .overview: return .overview
        case .strawHat: return .strawHat
        case .console: return .console
        case .hosts: return .hosts
        case .shift: return .shift
        // Tasks' Calendar view, behind the Calendar sidebar row (tasks-calendar
        // plan PR 4). `Navigator.show` lands the route on the Tasks page's
        // tab (`ModuleTable.landing(for:)`), so this slot is the page it
        // shows on rather than a body of its own.
        case .calendar: return .shift
        case .review: return .review
        case .logAnalyzer: return .logAnalyzer
        case .kubernetes: return .kubernetes
        case .tools: return .tools
        case .whiteboard: return .whiteboard
        case .stickyBoard: return .stickyBoard
        case .codePreview: return .codePreview
        case .commandLibrary: return .commandLibrary
        case .vault: return .vault
        case .dictation: return .dictation
        case .schedules: return .schedules
        case .health: return .health
        case .docs: return .docs
        case .notebook: return .notebook
        case .readingList: return .readingList
        case .runbooks: return .runbooks
        case .postmortems: return .postmortems
        // `fm/grandline-separate-setup-destinations`: these four shared one
        // `.setup` slot - a `SetupContainerController` with a
        // `HelmSegmentedTabs` strip across the top - until the captain used
        // the Engineering canvas and objected: "we have 4 cards, however when
        // we go inside it says setup and everything is lumped up." The
        // container's original justification was sibling navigation (the old
        // icon rail's Setup flyout was their only entry point, so picking one
        // stranded you from the other three), and the canvas retired that
        // premise - each of the four has its own always-visible card now, so
        // the tab strip only produced the lumping. A deliberate reversal of
        // `fm/grandline-design-fidelity-fixes`, not a regression of it.
        case .updates: return .updates
        case .bootstrap: return .bootstrap
        case .automation: return .automation
        case .githubSync: return .githubSync
        // `fm/poneglyph-own-destination-and-strawhat-toolbar-shortcut` made
        // the same move one release earlier, for the same reason: Poneglyph
        // was a fifth sub-page of that shared container, and opening the
        // captain's own credential vault from its Stores card showed a page
        // titled "Setup" with a setup-pipeline tab strip above it.
        case .poneglyph: return .poneglyph
        case .settings: return .settings
        case .devopsHub: return .devopsHub
        case .vegapunk: return .vegapunk
        }
    }

    /// The line under a drill page's title (Daylight §6.4). Deliberately
    /// short, static, and about the *area* rather than about live data - live
    /// numbers belong on that page's own header, which Phase 4 builds.
    var drillSubtitle: String {
        // R2-ARCH-03: read from `ModuleTable.rows`; why each line says what it
        // says is beside its row there.
        ModuleTable.descriptor(for: self)?.subtitle ?? ""
    }
}

/// A single registered destination: how to reach its controller, its
/// top-bar title, and whether it has been mounted into the body container yet.
///
/// **PERF-01 (the 2026-10 end-to-end review).** A slot used to hold the
/// controller itself, which meant every controller had been constructed
/// before the table could be built - GL-37's laziness covered `loadView` and
/// nothing before it. It holds a closure now, and the first `controller` read
/// (which `DestinationMounter` makes on the slot's first mount) is what
/// builds the page.
final class DestinationSlot {
    let id: DestinationSlotID
    let title: String
    let mountsEagerly: Bool

    private let makeController: () -> NSViewController
    private var builtController: NSViewController?

    /// The slot's controller, built on the first read and the same instance
    /// on every read after it.
    var controller: NSViewController {
        if let builtController { return builtController }
        let controller = makeController()
        builtController = controller
        return controller
    }

    /// Whether `controller` has been read yet. Asking never builds it.
    var isControllerBuilt: Bool { builtController != nil }

    /// `true` once the controller has been added as a child and its view
    /// embedded - i.e. once `loadView` has actually run. Never goes back to
    /// `false`: mounting is permanent by design (see the file header).
    fileprivate(set) var isMounted = false

    init(id: DestinationSlotID, title: String, mountsEagerly: Bool,
         makeController: @escaping () -> NSViewController) {
        self.id = id
        self.title = title
        self.mountsEagerly = mountsEagerly
        self.makeController = makeController
    }

    /// An already-built controller - for a suite driving the mounter with
    /// stub controllers, where there is no construction cost to defer.
    convenience init(id: DestinationSlotID, title: String, mountsEagerly: Bool, controller: NSViewController) {
        self.init(id: id, title: title, mountsEagerly: mountsEagerly, makeController: { controller })
    }
}

/// Owns the destination table and the mount/show/hide mechanics.
///
/// Deliberately knows nothing about `AppShellController`, the top bar, the
/// rail, or host pages - it is handed a `mount` closure that does the real
/// `addChild` + `embed` work and otherwise only tracks which slots exist and
/// which have been built. That is what makes the laziness itself testable
/// (`DestinationMountingSelfTest` drives it with counting stub controllers)
/// without standing up the whole app shell, its stores and its network-backed
/// launch refreshes.
final class DestinationMounter {

    private var slots: [DestinationSlotID: DestinationSlot] = [:]
    /// Registration order, so `mountEagerSlots` and `hideAll` are
    /// deterministic rather than dictionary-order.
    private var order: [DestinationSlotID] = []

    /// Adds the controller as a child and pins its view into the body area.
    /// Injected rather than implemented here so this type never touches the
    /// shell's own view hierarchy.
    private let mount: (NSViewController) -> Void

    /// Shows or hides one mounted slot. Injected for the same reason `mount`
    /// is: since full review #3's PF1 this is more than `view.isHidden` - the
    /// shell also attaches/detaches the page's pins to `bodyContainer`, which
    /// is its own business and not this type's. See
    /// `AppShellController.setDestinationVisible` for the measurement.
    ///
    /// Defaulted so the existing `DestinationMountingSelfTest` stub
    /// construction keeps working unchanged, and so a caller that genuinely
    /// only wants the laziness gets the obvious behaviour.
    private let setVisible: (NSViewController, Bool) -> Void

    init(mount: @escaping (NSViewController) -> Void,
         setVisible: @escaping (NSViewController, Bool) -> Void = { $0.view.isHidden = !$1 }) {
        self.mount = mount
        self.setVisible = setVisible
    }

    /// Registers one slot. Registering the same id twice is a programmer
    /// error (two controllers claiming one body view), not something to
    /// silently resolve.
    func register(_ slot: DestinationSlot) {
        precondition(slots[slot.id] == nil, "destination slot \(slot.id.rawValue) registered twice")
        slots[slot.id] = slot
        order.append(slot.id)
    }

    func slot(for id: DestinationSlotID) -> DestinationSlot? { slots[id] }

    var registeredSlots: [DestinationSlot] { order.compactMap { slots[$0] } }

    var mountedSlots: [DestinationSlot] { registeredSlots.filter { $0.isMounted } }

    /// Builds the three slots that cannot wait for a first visit (see the
    /// file header's "What stays eager" note). Called once, from
    /// `AppShellController.loadView`, after the top bar exists - `embed`
    /// anchors every destination to the top bar's bottom edge.
    func mountEagerSlots() {
        for slot in registeredSlots where slot.mountsEagerly {
            mountIfNeeded(slot)
            setVisible(slot.controller, false)
        }
    }

    /// Mounts `id` if this is its first visit, then reveals it. Returns the
    /// slot so the caller can read its title, or `nil` for an unregistered
    /// id (which would be a wiring bug, and is logged rather than crashing a
    /// captain's session mid-navigation).
    @discardableResult
    func show(_ id: DestinationSlotID) -> DestinationSlot? {
        guard let slot = slots[id] else {
            AppLog.lifecycle.error("no destination registered for slot \(id.rawValue, privacy: .public)")
            return nil
        }
        mountIfNeeded(slot)
        setVisible(slot.controller, true)
        return slot
    }

    /// Hides every *mounted* slot. An unmounted one has no view to hide, and
    /// asking for `controller.view` here would defeat the whole point by
    /// building it.
    func hideAll() {
        for slot in mountedSlots {
            setVisible(slot.controller, false)
        }
    }

    private func mountIfNeeded(_ slot: DestinationSlot) {
        guard !slot.isMounted else { return }
        AppLog.lifecycle.debug("mounting destination \(slot.id.rawValue, privacy: .public)")
        mount(slot.controller)
        slot.isMounted = true
    }
}
