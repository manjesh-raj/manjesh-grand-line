// Grand Line - native macOS app.
//
// The Settings page, rebuilt to the captain's own reference
// (`fm/grandline-settings-page-redesign`).
//
// He hand-built a complete, runnable HTML/CSS/JS mock of the page he wanted
// and asked for the real one to match it. It is a macOS System-Settings-shaped
// window, and four things about it are structural rather than cosmetic:
//
//   1. **A searchable, grouped sidebar.** Eight pages under three headings -
//      Personalize, Your day, System - with a live search field above them
//      and a persistent identity row. The page this replaces already had a
//      category column (`fm/grandline-settings-page-sidebar-redesign`), but
//      one flat, unsearchable list of eight.
//   2. **Back/forward history, with the page's title in a toolbar.** A page
//      you cannot come back from is a dead end, and the reference draws both
//      buttons beside the title.
//   3. **Grouped cards of rows, not one card per topic.** A page is a hero
//      header then N sections; a section is a small heading above one group;
//      a group is hairline-separated rows of label-plus-control. That
//      vocabulary is `SettingsForm.swift`, and it is what makes sixty rows
//      read as one page instead of eight cards of loosely-related content.
//   4. **Dependent rows.** The reference's `data-dep`: a sub-row is indented,
//      and dimmed *and inert* while the switch it depends on is off.
//
// **Everything is wired to what this app really stores.** The reference's own
// data is illustrative - 26 named colours, five App Intents, a backup
// inventory - and every one of those is read here from the real source
// instead: `HelmTheme.allThemes`, `GrandLineIntentCatalog.entries`, the
// measured `BackupStoreSection` walk. Where the
// reference draws a control this app has no setting behind (a "Reduce
// transparency" switch, a per-intent enable toggle, a Spotlight switch), the
// control is **absent** rather than faked: a switch that changes nothing is
// worse than a missing one, and GL-14's spirit applies to controls as much as
// to numbers.
//
// The one place the reference asked for behaviour this app did not have is
// "Follow system appearance" and its light/dark pair, which is a real feature
// now - `SystemAppearanceFollower.swift`.

import AppKit

final class SettingsController: NSViewController, DaylightDrillActions, HelmSplitPageHosting {

    // MARK: - Structure

    /// The sidebar's three headings, in the reference's own order. The
    /// grouping is by *when* a captain comes here.
    enum NavGroup: String, CaseIterable {
        case personalize
        case yourDay
        case system

        var title: String {
            switch self {
            case .personalize: return "Personalize"
            case .yourDay: return "Your day"
            case .system: return "System"
            }
        }
    }

    /// One page of the settings window.
    ///
    /// `allCases` order is the sidebar's reading order, and the groups run in
    /// `NavGroup.allCases` order - so the two can never disagree about where
    /// a page belongs, and adding one is a case here plus a `buildPage`
    /// branch.
    enum Category: String, CaseIterable {
        case appearance
        case terminal
        case shortcuts
        case capture
        case menuBar
        case briefings
        case intents
        case security
        case backup

        var navGroup: NavGroup {
            switch self {
            case .appearance, .terminal, .shortcuts, .capture, .menuBar: return .personalize
            case .briefings: return .yourDay
            case .intents, .security, .backup: return .system
            }
        }

        /// The sidebar row's label, the toolbar title, and the drill header's
        /// subtitle - one string, so they cannot drift.
        var title: String {
            switch self {
            case .appearance: return "Appearance"
            case .terminal: return "Terminal"
            case .shortcuts: return "Shortcuts"
            case .capture: return "Capture"
            case .menuBar: return "Menu Bar"
            case .briefings: return "Briefings"
            case .intents: return "App Intents & Shortcuts"
            case .security: return "Security"
            case .backup: return "Backup & Restore"
            }
        }

        /// The row's leading glyph and the hero's tile - the same symbol, so
        /// the nav row and the page it opens are visibly one thing.
        var symbol: String {
            switch self {
            case .appearance: return "paintpalette"
            case .terminal: return "terminal"
            case .shortcuts: return "keyboard"
            case .capture: return "square.and.pencil"
            case .menuBar: return "menubar.rectangle"
            case .briefings: return "sparkles"
            case .intents: return "sparkle"
            case .security: return "lock.shield"
            case .backup: return "tray.and.arrow.up.fill"
            }
        }

        /// The hue this page carries - the hero tile's, and (since
        /// `fm/grandline-settings-sidebar-differentiation-fix`) its sidebar
        /// row's tile too, so a row and the page it opens are one colour as
        /// well as one symbol.
        ///
        /// A `HelmTint`, never one of the reference's literal hexes - those
        /// are illustrative, and a hardcoded colour would be off-palette in
        /// twenty-five of the twenty-six themes.
        ///
        /// **Nine pages, six tints, so hues repeat - and what matters is
        /// *where*.** A count of distinct colours is not the goal; a column
        /// you can scan is, and that only breaks when two rows the eye takes
        /// in together are the same colour. So every repeat is placed across
        /// a group boundary, with rows in between:
        ///
        ///   - `.violet` is Appearance (first row of Personalize) and
        ///     Security (second row of System), three rows and two headers
        ///     apart.
        ///   - `.accent` and `.info` are **the same hue in some palettes**
        ///     (measured: Dusk resolves both to `182/207/290`, its accent
        ///     being its own ANSI blue), so the two pages carrying them - Menu
        ///     Bar and App Intents - are likewise in different groups with
        ///     Briefings between them. This is why
        ///     Terminal is not `.accent`: Terminal sits directly under Menu
        ///     Bar, and in Dusk the two tiles would have been identical.
        ///
        /// `checkEveryRowCarriesItsOwnColouredTile` asserts the placement
        /// rule (no two *adjacent* rows paint the same tile) rather than a
        /// distinct count, because the placement rule is the real
        /// requirement.
        ///
        /// A `HelmTint`, never one of the reference's literal hexes - those
        /// are illustrative, and a hardcoded colour would be off-palette in
        /// twenty-five of the twenty-six themes. The rest map onto the
        /// reference's own identity: Menu Bar blue, Briefings orange, Backup
        /// teal-green, Terminal slate.
        ///
        /// **`.terminal` is deliberately `.neutral`**, which AGENTS.md's
        /// colour rules otherwise warn off: washed as a tinted surface
        /// `.neutral` resolves to `chromeInkHex` and so lands a few percent
        /// off full ink rather than off the surface, which renders heavy.
        /// That warning is about `.neutral` as the *identity-less default* -
        /// the commonest chip on a page becoming its heaviest. Here it is one
        /// deliberate row of nine, drawing the reference's own dark slate
        /// Terminal tile, and `IconTileView` still corrects the glyph on it to
        /// the 3:1 icon floor.
        var tint: HelmTint {
            switch self {
            case .appearance: return .violet
            case .terminal: return .neutral
            // T5. Between Terminal's slate and Capture's green, and its only
            // other use is Briefings, two rows and a group header away.
            case .shortcuts: return .warn
            // Between Terminal's slate and Menu Bar's blue, and not repeated
            // until Backup at the far end of the System group - the placement
            // rule `checkEveryRowCarriesItsOwnColouredTile` actually asserts.
            case .capture: return .good
            case .menuBar: return .info
            case .briefings: return .warn
            case .intents: return .accent
            case .security: return .violet
            case .backup: return .good
            }
        }

        /// The one sentence under the hero title.
        var heroDescription: String {
            switch self {
            case .appearance:
                return "How Grand Line itself looks. Terminal colours live on the Terminal page."
            case .terminal:
                return "Where new tabs open, how their text looks, and the colours the terminal paints in."
            case .shortcuts:
                return "Every keyboard shortcut in one place. Terminal, capture and dictation shortcuts can be changed here."
            case .capture:
                return "One chord, from any app, for anything you want to write down before it is gone. It files to tasks, notes, stickies, snippets or the vault. The clipboard history lives here too."
            case .menuBar:
                return "Run Grand Line from the status item with no main window. Nothing gets turned off."
            case .briefings:
                return "A generated morning summary at the top of Fleet."
            case .intents:
                return "Actions Siri, Shortcuts, Spotlight and Raycast can run without bringing the window forward. Find them under \u{201C}Grand Line\u{201D}."
            case .security:
                return "Locking the app, the Poneglyph vault, and system-level conveniences."
            case .backup:
                return "Write everything Grand Line knows to one file, or merge one in from another Mac. A restore always previews and never deletes."
            }
        }

        /// Extra words the sidebar's search matches, beyond the title.
        ///
        /// The reference carries the same list, and it exists because a
        /// captain searches for the *setting* ("sudo", "font", "oauth"), not
        /// for the page that happens to hold it.
        var searchKeywords: String {
            switch self {
            case .appearance: return "theme dark light colour color palette palettes font text size system pair sidebar module profile personal operator hide show density compact comfortable "
                + AppThemeRegister.searchTerms
            case .terminal: return "shell working directory font size shortcut split pane tab ssh reconnect notification bell scrollback history rows memory"
            case .shortcuts: return "keyboard shortcut hotkey chord key binding rebind record conflict menu split pane tab dictation capture"
            case .capture: return "capture quick capture hotkey shortcut global option space accessibility permission note task sticky clipboard history copy paste pasteboard"
            case .menuBar: return "compact dock status item hotkey shortcut overdue badge menubar"
            case .briefings: return "morning briefing claude summary"
            case .intents: return "siri spotlight raycast shortcuts automation app intents"
            case .security: return "touch id sudo pam lock vault poneglyph password credential lid closed sleep awake power battery pmset xcode metal toolchain shader compiler build"
            case .backup: return "export import restore glbackup archive move machine"
            }
        }

        /// The reference's `.page.wide`: the one page laid out in two columns.
        var isWide: Bool { self == .intents }
    }

    /// Set-2: in the sidebar layout every page opens with a split card, whose
    /// panel (400pt) and rows sit side by side from 840pt, so the column is
    /// allowed the prototype's width. A cap, never a floor (gotcha (13)): on a
    /// narrower window the card stacks. One column on every page, App Intents
    /// included, since its second column is under the card now.
    static let splitPageMaxWidth: CGFloat = 900

    private func maxWidth(_ category: Category) -> CGFloat {
        Self.splitPageMaxWidth
    }

    /// One assembled page: what gets mounted, plus the pieces the controller
    /// has to reach afterwards (re-theme them, re-wrap their descriptions).
    private struct Page {
        let category: Category
        let container: NSView
        let hero: SettingsHero
        private let builtSections: [SettingsSection]
        /// T5: a page whose sections are rebuilt as the captain searches
        /// (Settings > Shortcuts) hands over the ones on screen now, so every
        /// card on it is themed, re-wrapped and counted like any other page's.
        private let liveSections: (() -> [SettingsSection])?
        var sections: [SettingsSection] { liveSections?() ?? builtSections }
        /// Set-2: the page's split card, in the sidebar layout only.
        let split: SettingsHeroSplitView?

        init(category: Category, container: NSView, hero: SettingsHero, sections: [SettingsSection],
             liveSections: (() -> [SettingsSection])? = nil, split: SettingsHeroSplitView? = nil,
             sideBySide: [NSLayoutConstraint] = [], stacked: [NSLayoutConstraint] = [], isSideBySide: Bool? = nil) {
            self.category = category
            self.container = container
            self.hero = hero
            self.builtSections = sections
            self.liveSections = liveSections
            self.split = split
            self.sideBySide = sideBySide
            self.stacked = stacked
            self.isSideBySide = isSideBySide
        }
        /// The wide page's two-column stack and the constraint that splits
        /// it, so the page can collapse to one column when it is too narrow
        /// to hold two. `nil` for every ordinary page.
        /// The wide page's two-column arrangement, as two complete sets of
        /// constraints - exactly one active at a time. Held rather than
        /// rebuilt on each change: a collapse that built constraints each
        /// time would leave the previous set active, and once the page
        /// widened again those stale ties would fight the new ones - a real
        /// conflict, and one that only appears after a resize back and forth.
        var sideBySide: [NSLayoutConstraint] = []
        var stacked: [NSLayoutConstraint] = []
        /// Whether the page is currently laid out side by side. `nil` for
        /// every ordinary page.
        var isSideBySide: Bool?
    }

    // MARK: - Injected dependencies

    /// The four stores Backup & Restore exports from / imports into
    /// (`BackupUI.swift`) - injected so this controller needs no persistence
    /// logic of its own.
    private let hostStore: HostStore
    private let keyStore: SSHKeyStore
    private let snippetStore: SnippetStore
    private let dictationStore: DictationStore

    /// Security > Power's "Never sleep, even with the lid closed" switch. The
    /// system side is injectable so a suite can drive the row with no
    /// administrator prompt (`LidClosedKeepAwake.swift`).
    private let lidKeepAwake: LidClosedKeepAwakeModel
    /// Security > Xcode's "Metal Toolchain" switch, injectable the same way so
    /// a suite never downloads or deletes anything (`MetalToolchain.swift`).
    private let metalToolchain: MetalToolchainModel

    init(hostStore: HostStore, keyStore: SSHKeyStore, snippetStore: SnippetStore, dictationStore: DictationStore,
         keepAwakeSystem: KeepAwakeSystem = PmsetKeepAwakeSystem(),
         metalToolchainSystem: MetalToolchainSystem = XcodebuildMetalToolchainSystem()) {
        self.hostStore = hostStore
        self.keyStore = keyStore
        self.snippetStore = snippetStore
        self.dictationStore = dictationStore
        self.lidKeepAwake = LidClosedKeepAwakeModel(system: keepAwakeSystem)
        self.metalToolchain = MetalToolchainModel(system: metalToolchainSystem)
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    /// Wired by the app delegate to `ConsoleController.stepFontSize`, since
    /// this page never holds a direct reference to the console.
    var onFontSizeStep: ((CGFloat) -> Void)?

    /// The Security page's sudo actions, run through the same Console tab
    /// Bootstrap's provisioning uses - never a silent background process.
    var onRunCommand: ((String, String) -> Void)?
    /// Same, with a completion callback so the row can re-check status when
    /// the command actually exits rather than on a fixed timer.
    var onRunCommandTracked: ((String, String, @escaping (Bool) -> Void) -> Void)?

    /// "A terminal binding changed, tell the live monitor." Forwarded rather
    /// than reached for: this page knows nothing about `TabKeyboardShortcuts`,
    /// and a recorder the captain just used takes effect on the next keypress
    /// rather than the next launch.
    var onTerminalShortcutsChanged: ((TerminalShortcutSet) -> Void)?

    /// "The capture chord changed, tell the live monitor and the menu."
    /// Forwarded for the same reason as the line above - this page owns no
    /// `ShiftGlobalHotkey`, and a chord the captain just recorded has to take
    /// effect on the next keypress rather than the next launch.
    var onQuickCaptureShortcutChanged: ((KeyChord) -> Void)?

    /// "The dictation trigger changed" (T5) - Settings > Shortcuts can rebind
    /// it now, so the live `DictationHotkey` has to hear about it the way the
    /// Dictation page's own recorder already reports.
    var onDictationShortcutChanged: ((KeyChord) -> Void)?

    /// What compact mode is wired to. `nil` in every self-test that mounts
    /// this page without an app delegate, and in that case the toggles still
    /// persist - they simply have nothing to tell.
    var onCompactModeSettingsChanged: (() -> Void)?

    /// Set by `AppShellController` - "re-read my subtitle". The drill header
    /// belongs to the shell; a page writing into it directly is how two
    /// owners of one view start disagreeing.
    var onDrillSubtitleChanged: (() -> Void)?

    /// R2-UX-08: set by the sidebar layout's shell, which records each
    /// category in the window's Back and Forward (`WorkspaceHistoryPlace`).
    var onHistoryPlaceChanged: (() -> Void)?

    /// Lets a row (Security's "Open \(PlaceName.of(.poneglyph))") jump to another destination.
    /// `nil` in a suite.
    var onNavigate: ((RailDestination) -> Void)?

    // MARK: - Drill header (Daylight §6.4)

    /// Nothing. Every action on this page belongs to one row, and none of
    /// them is the *page's* primary action - hoisting one into the header
    /// would promote it over its siblings for no reason.
    var drillHeaderActions: [NSView] { [] }

    var drillHeaderSubtitle: String? {
        selectedCategory.heroDescription
    }

    // MARK: - State

    private var theme: HelmTheme = ThemeManager.shared.theme

    private var selectedCategory: Category = .appearance

    /// The reference's back/forward stack. `historyIndex` points at the
    /// current entry, so Back is `index > 0` and Forward is
    /// `index < history.count - 1` - exactly the disabled conditions the
    /// reference's own two buttons carry.
    private var history: [Category] = [.appearance]
    private var historyIndex = 0

    private var pages: [Category: Page] = [:]
    private var mountedCategory: Category?

    private var sudoTouchIDStatus: SudoTouchIDStatus = .checking
    private var isHardeningSudo = false
    private var isDisablingSudo = false
    private var hasCheckedSudoTouchIDOnce = false

    // MARK: - Chrome

    /// The nav column: a search field, an identity row, the grouped page list
    /// and a footer - the reference's sidebar, in that order.
    /// The toned band behind the nav column, and the hairline closing it.
    ///
    /// `fm/grandline-settings-sidebar-differentiation-fix`: the captain's
    /// report was that the column and the content read as "literally nothing,
    /// no proper blocks at all which differentiate". They did:
    /// `HelmPageSidebar` is `.plain` here, which paints no fill of its own, so
    /// both regions were the page ground and the boundary was whatever the
    /// rows' own left edges implied.
    ///
    /// **Why this is the page's view and not `HelmPageSidebar.Surface.panel`.**
    /// That case exists and would have been one word, but it paints the *nav
    /// list* as a card - and the region the reference tones is the whole
    /// column, the search field and the identity row above the list and the
    /// version footer below it included. A `.panel` sidebar would have drawn a
    /// card around the middle third of the band and left the rest on the page
    /// ground, which is a different (and worse) shape than the one being
    /// asked for. The band is the page's own composition, so the page owns it.
    private let sidebarPanel = NSView()
    private let sidebarEdge = HelmHitTransparentView()
    private let sidebarColumn = NSStackView()
    private let searchField = HelmSearchField(placeholder: "Search settings")
    private let sidebar = HelmPageSidebar()
    private let identityName = NSTextField(labelWithString: "")
    private let identityCaption = NSTextField(labelWithString: "Grand Line on this Mac")
    private let identityAvatar = NSView()
    private let identityInitial = NSTextField(labelWithString: "")
    private let sidebarFooter = NSTextField(labelWithString: "")
    /// Shown in place of the rows when the search matches nothing, which is
    /// the reference's own empty state - a filter that silently empties a
    /// list reads as a broken list.
    private let noMatchLabel = NSTextField(wrappingLabelWithString: "")

    private let toolbar = NSStackView()
    private let backButton = HelmButton(symbol: "chevron.left", variant: .quiet, target: nil, action: nil)
    private let forwardButton = HelmButton(symbol: "chevron.right", variant: .quiet, target: nil, action: nil)
    /// R2-UX-08: the header row is taken out in the sidebar layout, where the
    /// window's own Back and Forward walk this page's categories, and the
    /// scroll area moves up into its place.
    private var scrollTopUnderToolbar: NSLayoutConstraint!
    private var scrollTopAtRoot: NSLayoutConstraint!

    /// The detail pane's own column, holding exactly the selected page.
    private let pageContainer = LayoutReportingStack()
    private var pageWidthCap: NSLayoutConstraint!
    /// The toolbar's own copy of `pageWidthCap`, so the page header and the
    /// content column it heads share one right edge at every window width and
    /// on every category. Updated in the same place, for the same reason.
    private var toolbarWidthCap: NSLayoutConstraint!
    private var scrollView: NSScrollView!

    /// P9: the page's split view. Its sidebar pane holds the band and the
    /// nav column; its divider sits under `sidebarEdge`.
    private(set) var splitPage: HelmSplitPage?

    /// S05: the content column and its header sit beside the nav.
    static let contentAlignment: HelmSplitPage.ContentAlignment = .leading

    // There used to be a `visibleCentreNudge` here: the scroll area began at
    // the nav column's trailing edge, so its first `pageGutter + 1` points
    // sat under the band and its edge, and a centred column had to be pushed
    // half that overlap right to be centred in what the captain could see.
    // Since P9 the scroll area starts at the split's content pane - the
    // visible edge - so the clip view's own centre is the visible centre and
    // the column lands on exactly the points the nudge used to put it on.

    /// The container width the page's wrapping labels were last laid out
    /// against, so a resize that did not move it costs a float compare
    /// (GL-20).
    private var lastPageWidth: CGFloat = 0

    // MARK: - Controls (built once, reparented never rebuilt)

    private let shellCwdField = HelmTextField(placeholder: "~ (Home)")

    /// The theme split's Appearance control: Light, Dark or Match macOS.
    /// Light and Dark pick the family's register; Match macOS is
    /// `AppSettings.followSystemAppearance`.
    private var appearanceModeTabs: HelmSegmentedTabs!
    /// The feel pass's Comfortable / Compact switch.
    private(set) var densityTabs: HelmSegmentedTabs!
    private let appearanceContainer = LayoutReportingStack()
    /// Under the family grid: which register is showing, and what the
    /// terminal is painting in - the one line that says the two are related.
    private let appearanceNote = NSTextField(wrappingLabelWithString: "")
    /// Settings > Terminal > Terminal colours.
    private let terminalColors = TerminalColorsSettingsSections()

    private var fontPresetButtons: [Int: HelmButton] = [:]
    /// Keyed by index into `ChromeTextScale.steps` (GL-32).
    private var uiScaleButtons: [Int: HelmButton] = [:]
    private let autoReconnectSwitch = HelmToggle()
    /// The toolbar's shortcut names, the same switch as Window > Show
    /// Toolbar Names (`ToolbarNamesMenuItem`).
    private let toolbarNamesSwitch = HelmToggle()
    private var toolbarNamesObserver: NSObjectProtocol?
    /// T4: the scrollback depth, typed, and PERF-07's background trim.
    private let scrollbackField = HelmTextField(placeholder: "10,000")
    private var scrollbackRow: SettingsRow?
    private let trimBackgroundSwitch = HelmToggle()
    /// How many open panes would lose history at a lower depth. Injected so
    /// a suite can drive the warning without a live console; the default
    /// asks every console that is alive.
    var scrollbackTrimCount: (Int) -> Int = { ConsoleController.panesThatWouldLoseHistory(below: $0) }
    /// R2-UX-01 (b): the sidebar's profile and one switch per module that
    /// can be hidden, in sidebar order.
    private var profileTabs: HelmSegmentedTabs!
    private var moduleSwitches: [(module: WorkspaceModule, toggle: HelmToggle)] = []
    /// R2-UX-01: the app lock, an opt-in now.
    private let appLockSwitch = HelmToggle()
    private var appLockCheckInFlight = false
    /// R2-UX-08: the lock's two thresholds, chosen from a fixed list.
    private let lockIdlePopUp = HelmPopUpButton()
    private let lockSessionPopUp = HelmPopUpButton()
    /// R2-UX-08: one "Relaunch Grand Line" beside each row that waits for the
    /// next launch, shown while that row has a change still waiting.
    private lazy var textSizeRelaunchButton = makeRelaunchButton()
    private let notifySwitch = HelmToggle()

    /// T5: Settings > Shortcuts. Built with the other pages in `loadView`.
    /// What it changes is forwarded the same way this page's own recorders
    /// forward, and the Capture page's recorder is refreshed in place.
    private lazy var shortcutsPage: SettingsShortcutsPage = {
        let page = SettingsShortcutsPage(mainMenu: shortcutsMainMenu)
        page.onTerminalShortcutsChanged = { [weak self] set in self?.onTerminalShortcutsChanged?(set) }
        page.onQuickCaptureShortcutChanged = { [weak self] chord in
            self?.onQuickCaptureShortcutChanged?(chord)
            self?.refreshCaptureControls()
        }
        page.onDictationShortcutChanged = { [weak self] chord in self?.onDictationShortcutChanged?(chord) }
        return page
    }()

    /// The menu bar the Shortcuts page reads. Set before the view loads; a
    /// suite hands it a menu built without installing it.
    var shortcutsMainMenu: () -> NSMenu? = { NSApp?.mainMenu }
    /// T2/T3: Settings > Terminal's keyword highlighting card, which owns its
    /// own rows and state (`TerminalHighlightSettings.swift`).
    private let keywordHighlighting = TerminalHighlightSettingsSections()
    private var captureShortcutRecorder: KeyChordRecorderView?
    private var resetCaptureShortcutButton: HelmButton?
    private var captureAccessibilityButton: HelmButton?
    private var captureAccessibilityStatus: NSTextField?
    /// F3's clipboard history, off by default (`AppSettings.clipboardHistoryEnabled`).
    private let clipboardHistorySwitch = HelmToggle()

    /// How this page asks whether the capture hotkey's global half is armed.
    ///
    /// Injected rather than read directly so a suite can drive both answers
    /// without a real Accessibility grant - `AXIsProcessTrusted()` is a
    /// property of the *process*, and a headless runner's answer is whatever
    /// the machine happens to say. Defaults to the real call.
    var quickCaptureAccessibilityTrusted: (() -> Bool)?

    private let morningBriefingSwitch = HelmToggle()

    private let compactModeSwitch = HelmToggle()
    private let compactDockSwitch = HelmToggle()
    private let compactBadgeSwitch = HelmToggle()
    /// X2: the way back to three separate menu-bar icons.
    private let separateMenuBarItemsSwitch = HelmToggle()

    private let backupContentsStack = NSStackView()
    private var backupSummaryRow: SettingsRow?
    /// Set-2: Backup's two buttons, which are its split card's pills in the
    /// sidebar layout.
    private var backupExportButton: HelmButton?
    private var backupImportButton: HelmButton?

    /// Set-2: Appearance's Profile row, which its split card holds.
    private var profileRow: SettingsRow?
    /// Set-2: what each page's split card takes from the page as built.
    private var splitPlans: [Category: SplitPlan] = [:]
    /// Set-2: the two pills the panels add. Every other pill is a button the
    /// page already had.
    private lazy var matchMacOSPill = HelmButton(title: "Match macOS", variant: .secondary, size: .small,
                                                 symbol: "circle.lefthalf.filled",
                                                 target: self, action: #selector(matchMacOSTapped))
    private lazy var openOverviewPill = HelmButton(title: "Open \(PlaceName.of(.overview))", variant: .secondary,
                                                   size: .small, symbol: "arrow.right",
                                                   target: self, action: #selector(openOverviewTapped))
    /// Set-2: Shortcuts' Restore All Defaults, once its bar has handed it over.
    private var shortcutsRestoreAll: HelmButton?

    private let securityStackHost = NSStackView()
    private var sudoRowHost: SettingsRow?

    /// Security > Power. The switch, the status beside it and the row are
    /// built once and re-rendered in place, since the row's height must not
    /// jump while the administrator prompt is up.
    private let lidClosedSwitch = HelmToggle()
    private let lidClosedPill = HelmStatusPill(style: .pill)
    private let lidClosedStatusLabel = NSTextField(labelWithString: "")
    private var lidClosedRow: SettingsRow?

    /// Security > Xcode. Built once and re-rendered in place for the same
    /// reason: the row must not jump while a download reports progress.
    private let metalToolchainSwitch = HelmToggle()
    private let metalToolchainStatusLabel = NSTextField(labelWithString: "")
    private var metalToolchainRow: SettingsRow?

    // MARK: - Dependent rows (the reference's `data-dep`)

    /// A dependency key, so a sub-row says which switch it follows rather
    /// than the switch having to hold a list of views.
    private enum Dependency: String {
        case morningBriefing
        case compactMode
    }

    private var dependentRows: [Dependency: [SettingsRow]] = [:]

    private func register(_ row: SettingsRow, dependingOn key: Dependency) -> SettingsRow {
        dependentRows[key, default: []].append(row)
        return row
    }

    /// Push every switch's state into the rows that depend on it.
    ///
    /// One function rather than four, called from the toggles' own actions
    /// and from `refreshFromSettings` - so a dependency can never be right
    /// after a click and wrong after a relaunch.
    private func syncDependentRows() {
        let states: [Dependency: Bool] = [
            .morningBriefing: morningBriefingSwitch.isOn,
            .compactMode: compactModeSwitch.isOn,
        ]
        for (key, rows) in dependentRows {
            let enabled = states[key] ?? true
            for row in rows { row.isRowEnabled = enabled }
        }
    }

    // MARK: - Theming registries

    private var mutedLabels: [NSTextField] = []
    private var themeCards: [SettingsThemeCard] = []
    /// The Palettes group's heading in the theme grid, rebuilt with it.
    private var paletteGroupHeading: NSTextField?

    @discardableResult
    private func muted(_ label: NSTextField) -> NSTextField {
        mutedLabels.append(label)
        label.textColor = HelmTheme.mutedInk(theme)
        return label
    }

    // MARK: - Load

    override func loadView() {
        let root = NSView(frame: NSRect(x: 0, y: 0, width: 900, height: 720))
        root.wantsLayer = true
        view = root
        // GL-24: a theme observer repaints - it never fetches.
        ThemeManager.shared.observe { [weak root, weak self] theme in
            root?.appearance = NSAppearance(named: theme.mode == .dark ? .darkAqua : .aqua)
            root?.layer?.backgroundColor = HelmTheme.nsColor(theme.backgroundHex).cgColor
            self?.theme = theme
            self?.repaintForTheme()
        }
        // A terminal colours change repaints the three things on this page
        // that show the terminal, and nothing else.
        ThemeManager.shared.observeTerminalScheme { [weak self] scheme in
            guard let self, self.isViewLoaded else { return }
            self.keywordHighlighting.applyTerminalScheme(scheme)
            self.terminalColors.refresh()
            self.refreshAppearanceNote()
            self.refreshSplitCard(.terminal)
        }

        buildSidebarColumn()
        buildToolbar()

        pageContainer.orientation = .vertical
        pageContainer.alignment = .leading
        pageContainer.spacing = 0
        pageContainer.translatesAutoresizingMaskIntoConstraints = false
        pageContainer.onLayout = { [weak self] in self?.pageWidthMayHaveChanged() }

        for category in Category.allCases { pages[category] = buildPage(category) }

        let content = FlippedView()
        content.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(pageContainer)
        // **Capped, and beside the nav** (S05 of the 2026-11-17 UI/UX
        // proposals, the captain's call). The cap is what stops a 1500pt
        // window rendering a 1400pt-wide settings row. Where the column sits
        // is `HelmSplitPage.alignCappedColumn`'s: `.leading` puts it a
        // `leadingContentGutter` past the band's edge with the slack on the
        // right, the way System Settings and Mail sit a detail against its
        // list. It was centred (`.centered`), which at 1512 left 155pt of
        // ground between the nav and the page it selects.
        //
        // History worth keeping: an earlier left pin was read by the captain
        // as "touching the sidebar" - that was a required `leading ==
        // content.leading + pageGutter` measured from the *scroll area*, which
        // then began under the band, so the column sat one point inside the
        // band's visible edge. Since P9 the scroll area starts at the split's
        // content pane, so the gutter is measured from the edge the captain
        // sees.
        //
        // Gotcha (13) still holds: the only required constraints here are a
        // position and maxima, none of which can be a window-width *floor*,
        // and the one equality that could grow the column sits below
        // `NSLayoutPriorityWindowSizeStayPut` (500).
        pageWidthCap = pageContainer.widthAnchor
            .constraint(lessThanOrEqualToConstant: maxWidth(selectedCategory))
        NSLayoutConstraint.activate(HelmSplitPage.alignCappedColumn(pageContainer, in: content,
                                                                    alignment: Self.contentAlignment) + [
            // S03: the page frame's first-content line (the scroll view
            // starts at the page's top in the sidebar layout).
            pageContainer.topAnchor.constraint(equalTo: content.topAnchor, constant: HelmMetrics.pageContentInset),
            pageContainer.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -HelmMetrics.s6),
            pageWidthCap,
        ])
        // "And otherwise be as wide as you are allowed to be." Stated as a
        // *width* rather than as a trailing pin, because with the centering
        // tie above a trailing pin is a statement about position as well as
        // size. Below `NSLayoutPriorityWindowSizeStayPut` (500) so it can
        // never widen the window (gotcha (13)); above the stack's own content,
        // so the column fills the pane rather than shrink-wrapping onto its
        // widest group.
        let widthGrow = pageContainer.widthAnchor
            .constraint(equalTo: content.widthAnchor,
                        constant: -HelmSplitPage.horizontalMargins(for: Self.contentAlignment))
        // Under the split's sidebar holding priority, or a capped column's
        // unmet grow tie moves the divider instead (P9, `HelmSplitPage`).
        widthGrow.priority = HelmSplitPage.contentGrowPriority
        widthGrow.isActive = true

        let scroll = NSScrollView()
        scroll.documentView = content
        scroll.hasVerticalScroller = true
        scroll.drawsBackground = false
        scroll.translatesAutoresizingMaskIntoConstraints = false
        scrollView = scroll

        // Added first, so they sit under the column rather than over it.
        // Gotcha (11): both are bare `NSView()`s given manual constraints, so
        // both have to clear `translatesAutoresizingMaskIntoConstraints`
        // before those constraints go on - an omission here synthesises a
        // required 0x0 frame and fights the fills below.
        sidebarPanel.wantsLayer = true
        sidebarPanel.translatesAutoresizingMaskIntoConstraints = false
        sidebarEdge.wantsLayer = true
        sidebarEdge.translatesAutoresizingMaskIntoConstraints = false
        // P9: the band is a real split-view sidebar - draggable, collapsible
        // and answering Toggle Sidebar. The split sits under the page's own
        // toolbar and scroll area; the band and the nav column fill its
        // sidebar pane, so the column widens with the divider.
        // S04: the band's numbers are `HelmPageSidebar`'s now, so every page
        // wearing the band is this width and keeps this padding.
        let split = HelmSplitPage(sidebarWidth: HelmPageSidebar.bandPaneWidth,
                                  minimum: HelmPageSidebar.bandPaneWidth - HelmPageSidebar.width * 0.2,
                                  maximum: HelmPageSidebar.bandPaneWidth + HelmPageSidebar.width * 0.6,
                                  surface: .pageGround)
        addChild(split)
        root.addSubview(split.view)
        HelmSplitPage.pin(sidebarPanel, in: split.sidebarPane, insets: NSEdgeInsets())
        // **The nav column sits outside the scroll view**, so scrolling a
        // long page (Terminal is nine recorders) never carries the page list
        // off the top with it. Its bottom is an equality, not `<=`: the column
        // has a footer, and `HelmPageSidebar.setFooter` pins that footer to
        // the column's own bottom edge - which only reaches the page's bottom
        // if the page says so (see that method's own note).
        HelmSplitPage.pin(sidebarColumn, in: split.sidebarPane, insets: HelmPageSidebar.bandInsets)
        splitPage = split
        // The edge rule is painted over the divider rather than by it, and
        // lets every click through, so the divider underneath still drags.
        root.addSubview(sidebarEdge)
        root.addSubview(toolbar)
        root.addSubview(scroll)

        NSLayoutConstraint.activate([
            // The band runs the page's full height and from its very edge, so
            // it reads as a region of the window rather than as a card that
            // happens to be tall. Its trailing edge lands a `pageGutter` past
            // the column, which is exactly where the content's own cards and
            // toolbar begin (both are inset `pageGutter + width + s5`) - so
            // the divider sits on the content's visual left edge and the
            // column keeps symmetric 24pt padding inside the band.
            //
            // Nothing here is a width floor: every constraint ties to `root`
            // or to the column's own already-fixed width, so gotcha (13)'s
            // "a required content constraint over priority 500 resizes the
            // window" does not apply.
            split.view.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            split.view.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            split.view.topAnchor.constraint(equalTo: root.topAnchor),
            split.view.bottomAnchor.constraint(equalTo: root.bottomAnchor),
            sidebarEdge.leadingAnchor.constraint(equalTo: split.sidebarPane.trailingAnchor),
            sidebarEdge.widthAnchor.constraint(equalToConstant: 1),
            sidebarEdge.topAnchor.constraint(equalTo: root.topAnchor),
            sidebarEdge.bottomAnchor.constraint(equalTo: root.bottomAnchor),

            // The header takes the same alignment as the content column (see
            // `pageWidthCap` and `alignCappedColumn` just below), expressed
            // against the clip view, so the header and the column it heads
            // share *both* edges rather than only their right one.
            // **The toolbar ends where the content column ends, not where
            // the page does.** The toolbar is this page's header - the
            // breadcrumb on its left, "Saved on this Mac" on its right - and
            // the thing it heads is the capped content column below it, not
            // the window. Pinned to `root.trailingAnchor` it spanned the
            // whole page while the column stopped at its cap, so on a wide
            // window the trailing item sat hundreds of points right of
            // everything it labels: measured 1488 against the column's own
            // 936 at a 1512pt window, a 552pt overhang. The captain's
            // reference puts the two on one right edge, which is also what
            // System Settings itself does.
            //
            // The shape is deliberately the *same* one `pageContainer` uses a
            // few lines up, so the two edges cannot drift: a required `<=`
            // against the clip view, a required width cap that moves with the
            // category, and a `contentTie` (499) equality that takes up any
            // remaining slack. Gotcha (13) does not apply - both required
            // constraints are maxima, which can never be a window-width
            // floor, and the only equality sits below
            // `NSLayoutPriorityWindowSizeStayPut`.
            //
            // Measured against the *clip* view rather than `root` (gotcha
            // (4)): with "Show scroll bars: Always" a non-overlay scroller
            // reserves a real ~15pt track that narrows the clip without
            // narrowing `scroll`, and the column is laid out inside that
            // narrower width. At a window narrow enough that the cap does not
            // bind, pinning the toolbar to `root` instead would leave it
            // exactly that track's width past the column.
            toolbar.topAnchor.constraint(equalTo: root.topAnchor, constant: HelmMetrics.s3),
            toolbar.heightAnchor.constraint(equalToConstant: 30),

            // The visible edge: the split's content pane, past the band and
            // its rule - see the note where `visibleCentreNudge` used to be.
            scroll.leadingAnchor.constraint(equalTo: split.contentPane.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            scroll.bottomAnchor.constraint(equalTo: root.bottomAnchor),
            // Gotcha (4): pin the document to the *clip* view, never the
            // outer scroll view - a non-overlay scroller reserves a real
            // ~15pt track that narrows the clip view without narrowing
            // `scroll`'s own frame.
            content.widthAnchor.constraint(equalTo: scroll.contentView.widthAnchor),
        ])

        // See the toolbar's trailing constraint above: the same three-part
        // shape as the content column, so the header cannot drift off the
        // column it heads.
        toolbarWidthCap = toolbar.widthAnchor
            .constraint(lessThanOrEqualToConstant: maxWidth(selectedCategory))
        toolbarWidthCap.isActive = true
        // S05: the header's anchor and margins, the column's own.
        NSLayoutConstraint.activate(HelmSplitPage.alignCappedColumn(toolbar, in: scroll.contentView,
                                                                    alignment: Self.contentAlignment))
        // Stated as a width, for the same reason the column's own grow tie is:
        // with the centering tie above, a trailing pin would be a statement
        // about position as well as size.
        let toolbarWidthGrow = toolbar.widthAnchor
            .constraint(equalTo: scroll.contentView.widthAnchor,
                        constant: -HelmSplitPage.horizontalMargins(for: Self.contentAlignment))
        toolbarWidthGrow.priority = HelmSplitPage.contentGrowPriority
        toolbarWidthGrow.isActive = true
        scrollTopUnderToolbar = scroll.topAnchor.constraint(equalTo: toolbar.bottomAnchor, constant: HelmMetrics.s2)
        scrollTopAtRoot = scroll.topAnchor.constraint(equalTo: root.topAnchor)
        applyHeaderRow()

        mountPage(selectedCategory)

        // The theme grid's column count comes from `appearanceContainer`'s
        // real width, so it has to be recomputed when that width changes.
        // Same hook and same reasoning as `ToolsController.
        // containerWidthMayHaveChanged`: a live window resize does not
        // reliably re-invoke a child view controller's own `viewDidLayout()`.
        NotificationCenter.default.addObserver(self,
                                              selector: #selector(containerWidthMayHaveChanged),
                                              name: NSWindow.didResizeNotification,
                                              object: nil)
        // Set-2: Backup's panel says when the last export happened.
        NotificationCenter.default.addObserver(self,
                                              selector: #selector(backupExportDidChange),
                                              name: AppSettings.backupExportDidChange,
                                              object: nil)

        refreshFromSettings()

        // P-03 of the 2026-11-25 review: the sidebar is the only layout, so
        // the page builds its sidebar presentation as part of loading.
        buildSidebarPresentation()
    }

    // MARK: - The sidebar column

    private func buildSidebarColumn() {
        searchField.onTextChanged = { [weak self] text in self?.applySearchFilter(text) }

        identityAvatar.wantsLayer = true
        identityAvatar.translatesAutoresizingMaskIntoConstraints = false
        identityInitial.font = .systemFont(ofSize: HelmType.scaled(13), weight: .semibold)
        identityInitial.translatesAutoresizingMaskIntoConstraints = false
        identityAvatar.addSubview(identityInitial)

        // The captain's own account name, never a literal. `NSFullUserName()`
        // is the display name macOS itself shows; the short name is the
        // fallback for an account with no full name set.
        let fullName = NSFullUserName().trimmingCharacters(in: .whitespaces)
        let displayName = fullName.isEmpty ? NSUserName() : fullName
        identityName.stringValue = displayName
        identityName.font = .systemFont(ofSize: HelmType.scaled(12.5), weight: .semibold)
        identityName.lineBreakMode = .byTruncatingTail
        identityInitial.stringValue = String(displayName.prefix(1)).uppercased()
        identityCaption.font = HelmType.caption()
        identityCaption.lineBreakMode = .byTruncatingTail
        muted(identityCaption)

        let identityText = NSStackView(views: [identityName, identityCaption])
        identityText.orientation = .vertical
        identityText.alignment = .leading
        identityText.spacing = 0
        identityText.translatesAutoresizingMaskIntoConstraints = false
        identityText.setHuggingPriority(.defaultLow, for: .horizontal)
        identityText.setClippingResistancePriority(.defaultLow, for: .horizontal)

        let identityRow = NSStackView(views: [identityAvatar, identityText])
        identityRow.orientation = .horizontal
        identityRow.alignment = .centerY
        identityRow.spacing = HelmMetrics.s2 + 2
        identityRow.distribution = .fill
        identityRow.translatesAutoresizingMaskIntoConstraints = false

        noMatchLabel.font = HelmType.caption()
        noMatchLabel.isHidden = true
        noMatchLabel.translatesAutoresizingMaskIntoConstraints = false
        noMatchLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        muted(noMatchLabel)

        sidebarFooter.stringValue = Self.storageFootnote()
        sidebarFooter.font = HelmType.caption()
        sidebarFooter.lineBreakMode = .byTruncatingTail
        muted(sidebarFooter)
        sidebar.setFooter(sidebarFooter)

        buildSidebarSections()
        sidebar.select(selectedCategory.rawValue)
        sidebar.onSelect = { [weak self] id in
            guard let self, let category = Category(rawValue: id) else { return }
            self.select(category)
        }

        sidebarColumn.orientation = .vertical
        sidebarColumn.alignment = .leading
        sidebarColumn.spacing = HelmMetrics.s2
        sidebarColumn.translatesAutoresizingMaskIntoConstraints = false
        for view in [searchField, identityRow, noMatchLabel, sidebar] as [NSView] {
            sidebarColumn.addArrangedSubview(view)
            view.widthAnchor.constraint(equalTo: sidebarColumn.widthAnchor).isActive = true
        }
        // The identity row sat 8pt above the first section header, so the
        // avatar's caption read as the header's own subtitle. A section gap
        // separates the two, the same `s4` the column's sections use.
        sidebarColumn.setCustomSpacing(HelmMetrics.s4, after: identityRow)
        sidebarColumn.setCustomSpacing(HelmMetrics.s4, after: noMatchLabel)

        NSLayoutConstraint.activate([
            identityAvatar.widthAnchor.constraint(equalToConstant: HelmMetrics.tileBase),
            identityAvatar.heightAnchor.constraint(equalToConstant: HelmMetrics.tileBase),
            identityInitial.centerXAnchor.constraint(equalTo: identityAvatar.centerXAnchor),
            identityInitial.centerYAnchor.constraint(equalTo: identityAvatar.centerYAnchor),
        ])
    }

    /// Rebuild the page list, keeping only the categories whose title or
    /// keywords match `filter`.
    ///
    /// Declarative (`setSections`) rather than the append API, because the
    /// component's declarative path is the one that carries a selection
    /// across a rebuild - which is what keeps the current page selected while
    /// the captain types.
    private func buildSidebarSections(filter: String = "") {
        let needle = filter.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        var sections: [HelmPageSidebar.Section] = []
        for group in NavGroup.allCases {
            let matches = Category.allCases.filter { category in
                guard category.navGroup == group else { return false }
                guard !needle.isEmpty else { return true }
                return "\(category.title) \(category.searchKeywords)".lowercased().contains(needle)
            }
            guard !matches.isEmpty else { continue }
            sections.append(HelmPageSidebar.Section(header: group.title, rows: matches.map {
                // `.tile`, not `.symbol`: eight monochrome glyphs in one muted
                // ink are a list you have to read, and a column you can scan
                // is the reference's whole point. The hue is the page's own
                // `tint`, so a row and the hero it opens match.
                HelmPageSidebar.Row(id: $0.rawValue,
                                    indicator: .tile(symbol: $0.symbol, tint: $0.tint),
                                    title: $0.title, showsCount: false)
            }))
        }
        sidebar.setSections(sections)
        sidebar.select(selectedCategory.rawValue)

        let empty = sections.isEmpty
        sidebar.isHidden = empty
        noMatchLabel.isHidden = !empty
        if empty {
            noMatchLabel.stringValue = "No settings match \u{201C}\(filter)\u{201D}."
        }
        sidebar.applyTheme(theme)
    }

    private func applySearchFilter(_ text: String) {
        buildSidebarSections(filter: text)
    }

    /// The sidebar's footer line.
    ///
    /// GL-18: the version is whatever the bundle carries (written from
    /// `git describe` by `build_native_app.sh`), never a constant - and a
    /// plain `swift build` binary has no `Info.plist` at all, so it says so
    /// rather than inventing a number.
    static func storageFootnote() -> String {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String
        guard let version, !version.trimmingCharacters(in: .whitespaces).isEmpty else {
            return "Stored locally \u{00B7} development build"
        }
        return "Stored locally \u{00B7} Grand Line \(version)"
    }

    // MARK: - The toolbar

    private func buildToolbar() {
        backButton.target = self
        backButton.action = #selector(goBack)
        backButton.toolTip = "Back"
        backButton.setAccessibilityLabel("Back")
        forwardButton.target = self
        forwardButton.action = #selector(goForward)
        forwardButton.toolTip = "Forward"
        forwardButton.setAccessibilityLabel("Forward")

        let spacer = NSView()
        spacer.translatesAutoresizingMaskIntoConstraints = false
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)

        toolbar.orientation = .horizontal
        toolbar.alignment = .centerY
        toolbar.spacing = HelmMetrics.s1 + 2
        // Gotcha (10): without an explicit distribution the trailing caption
        // drifts with whatever the title happens to say.
        toolbar.distribution = .fill
        toolbar.translatesAutoresizingMaskIntoConstraints = false
        // UXP-17: no title beside the arrows. The pane's name was here, in
        // the hero a row below, and in the drill header's subtitle - three
        // copies of one word. The hero names the pane, and the drill subtitle
        // (which never scrolls) says where you are once the hero has
        // scrolled away.
        //
        // R2-UX-08: and no "Saved on this Mac" either. That fact was on this
        // screen three times (here, the subtitle and the column's footer);
        // the footer keeps it, with the version beside it.
        for view in [backButton, forwardButton, spacer] as [NSView] {
            toolbar.addArrangedSubview(view)
        }
    }

    /// The window has its own Back and Forward, which walk this page's
    /// categories too (`WorkspaceHistoryPlace`), so the page's own header
    /// row with its arrows is hidden and the scroll area starts at the top.
    private func applyHeaderRow() {
        guard let scrollTopUnderToolbar, let scrollTopAtRoot else { return }
        toolbar.isHidden = true
        scrollTopUnderToolbar.isActive = false
        scrollTopAtRoot.isActive = true
    }

    private func refreshToolbar() {
        backButton.isEnabled = historyIndex > 0
        forwardButton.isEnabled = historyIndex < history.count - 1
    }

    @objc private func goBack() {
        guard historyIndex > 0 else { return }
        historyIndex -= 1
        show(history[historyIndex])
    }

    @objc private func goForward() {
        guard historyIndex < history.count - 1 else { return }
        historyIndex += 1
        show(history[historyIndex])
    }

    // MARK: - Navigation

    /// Move to `category` and record it in the history.
    ///
    /// The sidebar has already moved its own selection by the time its
    /// `onSelect` reaches here (a `.filter` row does that itself), so this is
    /// also the path a programmatic selection takes, and `sidebar.select` is
    /// idempotent on the row that is already selected.
    func select(_ category: Category) {
        guard selectedCategory != category else { return }
        // Truncate the forward stack, exactly as a browser does: navigating
        // somewhere new from the middle of the history discards what was
        // ahead of you rather than leaving a Forward button pointing at a
        // branch you left.
        history = Array(history.prefix(historyIndex + 1))
        history.append(category)
        historyIndex = history.count - 1
        show(category)
    }

    /// Put `category` on screen without touching the history - the path both
    /// `select(_:)` and the two history buttons funnel through, so there is
    /// exactly one place that knows how a page is mounted.
    private func show(_ category: Category) {
        selectedCategory = category
        sidebar.select(category.rawValue)
        mountPage(category)
        refreshSystemStateIfShown()
        refreshToolbar()
        // The shell owns the drill header; this page only says "re-read me".
        onDrillSubtitleChanged?()
        onHistoryPlaceChanged?()
        view.layoutSubtreeIfNeeded()
        scrollToTop()
    }

    /// Put exactly one page in the detail pane.
    ///
    /// **Reparenting, never rebuilding.** Every page and every control on it
    /// is constructed once in `loadView` and lives for the controller's
    /// lifetime, so a toggle keeps its state, its action and its place in
    /// `refreshFromSettings`'s sync whether or not its page is on screen.
    ///
    /// Leaving the other seven pages *out of the view tree* is what makes
    /// this cheap: gotcha (15) measured that a hidden view is still solved by
    /// the window's full-screen minimum-size derivation, so `isHidden` would
    /// have kept all eight pages' constraint chains live. A detached page has
    /// no path to the window at all.
    private func mountPage(_ category: Category) {
        guard mountedCategory != category, let page = pages[category] else { return }
        mountedCategory = category

        for view in pageContainer.arrangedSubviews {
            pageContainer.removeArrangedSubview(view)
            view.removeFromSuperview()
        }
        // A page is moving between parents, and the width tie its previous
        // mount gave it is held by *that* parent. `removeFromSuperview()` is
        // documented to drop any constraint referring to the view being
        // removed, so detaching is what actually clears the old tie.
        for other in pages.values { other.container.removeFromSuperview() }

        pageContainer.addArrangedSubview(page.container)
        page.container.widthAnchor.constraint(equalTo: pageContainer.widthAnchor).isActive = true
        pageWidthCap.constant = maxWidth(category)
        toolbarWidthCap.constant = maxWidth(category)
        // A cap that moved changes what the descriptions have to wrap
        // against, and the staleness check below would otherwise skip the
        // re-wrap because the *container* width did not move.
        lastPageWidth = 0
        applyTheme()
    }

    @objc private func containerWidthMayHaveChanged() {
        // Only while this destination is the visible one - every destination
        // is a permanently mounted, `isHidden`-toggled child of
        // `AppShellController`, so an un-gated handler would re-lay this page
        // out on every resize no matter what the captain is looking at.
        guard !view.isHidden else { return }
        view.window?.contentView?.layoutSubtreeIfNeeded()
        pageWidthMayHaveChanged()
        appearanceGridWidthMayHaveChanged()
    }

    override func viewDidLayout() {
        super.viewDidLayout()
        pageWidthMayHaveChanged()
    }

    /// Re-wrap the mounted page's descriptions against the width it actually
    /// has, if - and only if - that width has moved.
    ///
    /// A `preferredMaxLayoutWidth` guessed once is an *over*-estimate the
    /// moment the column is narrower than the guess, which is the dangerous
    /// direction: AppKit sizes a label's height for one line at the estimate,
    /// the text then wraps narrower, and the extra line draws outside the
    /// label's own bounds. The staleness check is GL-20's "cheap check first,
    /// then pay", and it is also what stops the re-wrap (which changes the
    /// subtree, and so schedules another layout pass) from looping.
    private func pageWidthMayHaveChanged() {
        let width = min(contentColumnWidth(), maxWidth(selectedCategory))
        guard width > 0, abs(width - lastPageWidth) > 0.5 else { return }
        lastPageWidth = width
        guard let page = pages[selectedCategory] else { return }
        applyWideLayout(to: page, width: width)
        page.hero.relayoutDescription(pageWidth: width)
        page.split?.relayout(cardWidth: width)
        // A wide page that is still two columns gives each section only about
        // 60% of the page; collapsed, it gives them all of it.
        let twoColumns = page.isSideBySide != nil && width >= Self.wideColumnBreakpoint
        let sectionWidth = twoColumns ? (width - HelmMetrics.s5) * 0.6 : width
        for section in page.sections { section.relayoutDescriptions(cardWidth: sectionWidth) }
        // Two groups build their rows outside a `SettingsSection`'s own list
        // (Backup's measured inventory and Security's status row are both
        // rebuilt as data arrives), so `section.relayoutDescriptions` cannot
        // see them. Without this they are the only wrapping labels on the
        // page with no `preferredMaxLayoutWidth` at all.
        // In the sidebar layout Backup's rows are its split card's.
        let backupWidth = page.split != nil && selectedCategory == .backup
            ? SettingsHeroSplitView.rowListWidth(cardWidth: width) : sectionWidth
        for row in backupRows { row.relayoutDescription(cardWidth: backupWidth) }
        sudoRowHost?.relayoutDescription(cardWidth: sectionWidth)
        if selectedCategory == .shortcuts { shortcutsPage.relayoutDescriptions(cardWidth: sectionWidth) }
    }

    private func contentColumnWidth() -> CGFloat {
        guard let scrollView else { return HelmResponsiveGrid.fallbackContainerWidth }
        let usable = scrollView.contentView.bounds.width - HelmMetrics.pageGutter * 2
        return usable > 0 ? usable : HelmResponsiveGrid.fallbackContainerWidth
    }

    private let scrollMemory = HelmScrollMemory()

    override func viewWillDisappear() {
        super.viewWillDisappear()
        scrollMemory.remember(scrollView)
    }

    override func viewWillAppear() {
        super.viewWillAppear()
        refreshFromSettings()
        if !hasCheckedSudoTouchIDOnce {
            hasCheckedSudoTouchIDOnce = true
            checkSudoTouchID()
        }
        refreshSystemStateIfShown()
        // P3: keep the captain's place unless the page changed (`HelmScrollMemory`).
        scrollMemory.restore(scrollView) { scrollToTop() }
    }

    /// The document view (`content`, a `FlippedView`) puts y=0 at its top,
    /// but a freshly laid-out `NSScrollView` can still leave the clip view's
    /// bounds wherever the last pass settled - so force it back explicitly.
    private func scrollToTop() {
        guard let scroll = scrollView else { return }
        scroll.contentView.scroll(to: .zero)
        scroll.reflectScrolledClipView(scroll.contentView)
    }

    // MARK: - Page assembly

    private func buildPage(_ category: Category) -> Page {
        let hero = SettingsHero(symbol: category.symbol, tint: category.tint,
                                title: category.title, description: category.heroDescription)
        hero.isHidden = true
        let sections: [SettingsSection]
        switch category {
        case .appearance: sections = buildAppearanceSections()
        case .terminal: sections = buildTerminalSections()
        // T5: the one page whose rows are rebuilt as the captain searches, so
        // it owns them (`SettingsShortcutsPage`) and this page holds its view.
        case .shortcuts:
            return Page(category: category,
                        container: Self.singleColumn(views: [hero, shortcutsPage.view]),
                        hero: hero, sections: [],
                        liveSections: { [weak self] in self?.shortcutsPage.sections ?? [] })
        case .capture: sections = buildCaptureSections()
        case .menuBar: sections = buildMenuBarSections()
        case .briefings: sections = buildBriefingsSections()
        case .intents: sections = buildIntentsSections()
        case .security: sections = buildSecuritySections()
        case .backup: sections = buildBackupSections()
        }

        guard category.isWide, sections.count > 1 else {
            return Page(category: category,
                        container: Self.singleColumn(sections: sections, hero: hero),
                        hero: hero, sections: sections)
        }
        let wide = Self.wideColumns(sections: sections, hero: hero)
        return Page(category: category, container: wide.container, hero: hero, sections: sections,
                    sideBySide: wide.sideBySide, stacked: wide.stacked, isSideBySide: true)
    }

    /// The ordinary page: hero, then every section stacked.
    private static func singleColumn(sections: [SettingsSection], hero: SettingsHero) -> NSView {
        singleColumn(views: [hero] + sections)
    }

    private static func singleColumn(views: [NSView]) -> NSView {
        let stack = NSStackView(views: views)
        stack.orientation = .vertical
        stack.alignment = .leading
        // `.hero { padding: 6px 0 18px }` plus `.section { margin-bottom: 22 }`
        // collapse into one gap here, since the stack owns the spacing.
        stack.spacing = 20
        stack.translatesAutoresizingMaskIntoConstraints = false
        for view in views {
            view.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        }
        return stack
    }

    /// The reference's `.page.wide` two-column grid: every section but the
    /// last on the left, the last one in a narrower right-hand column.
    ///
    /// **A plain container with explicit constraints, not a horizontal
    /// `NSStackView`** - and that is review #3's B9, which regressed here and
    /// was caught by CI rather than locally.
    ///
    /// B9 is "a detail pane does not stretch a card past its own content". A
    /// horizontal stack holding two columns of unequal height has to decide
    /// how tall the short one is, and `alignment = .top` only says where it
    /// sits, not that it keeps its own height. On a GitHub runner the solver
    /// took the other option: the App Intents page's right-hand card resolved
    /// to **271pt against 134pt of content**, matching the left column. It
    /// did not reproduce on this machine at any width or across any resize
    /// sequence, so the fix is to remove the choice rather than re-tune an
    /// alignment that happened to work here.
    ///
    /// Two things were tried first and are recorded because both look
    /// plausible and neither works. A `.required` **stack** hugging priority
    /// (gotcha (12)'s correct API for a view with no intrinsic size) is not
    /// honoured by `NSStackView` - with it set, the section column still
    /// measured 342pt against 203pt of content, and on an *unpressured* page
    /// it introduced a stretch that had not been there. Making the card's own
    /// bottom pin an inequality moved the problem rather than fixing it,
    /// because a `HelmCard`'s body is pinned to all four of its edges and the
    /// body is itself a stack with the same weakness.
    ///
    /// So: each column's height is its own content's, each is pinned to the
    /// container's top and only *capped* at its bottom, and the container
    /// hugs the taller of the two through one low-priority zero height. No
    /// constraint anywhere says the columns are the same height, so none can
    /// be resolved into saying it.
    private static func wideColumns(sections: [SettingsSection],
                                    hero: SettingsHero) -> (container: NSView,
                                                            columns: NSView,
                                                            sideBySide: [NSLayoutConstraint],
                                                            stacked: [NSLayoutConstraint]) {
        let trailing = sections[sections.count - 1]
        let leading = Array(sections.dropLast())

        let leftColumn = NSStackView(views: leading)
        leftColumn.orientation = .vertical
        leftColumn.alignment = .leading
        leftColumn.spacing = 20
        leftColumn.translatesAutoresizingMaskIntoConstraints = false
        for view in leading { view.widthAnchor.constraint(equalTo: leftColumn.widthAnchor).isActive = true }

        let rightColumn = NSStackView(views: [trailing])
        rightColumn.orientation = .vertical
        rightColumn.alignment = .leading
        rightColumn.spacing = 20
        rightColumn.translatesAutoresizingMaskIntoConstraints = false
        trailing.widthAnchor.constraint(equalTo: rightColumn.widthAnchor).isActive = true

        let columns = NSView()
        columns.translatesAutoresizingMaskIntoConstraints = false
        columns.addSubview(leftColumn)
        columns.addSubview(rightColumn)

        // True in both arrangements: each column starts at the container's
        // leading edge or is capped by its bottom, and the container collapses
        // onto whatever is tallest.
        let hug = columns.heightAnchor.constraint(equalToConstant: 0)
        hug.priority = .defaultLow
        NSLayoutConstraint.activate([
            leftColumn.bottomAnchor.constraint(lessThanOrEqualTo: columns.bottomAnchor),
            rightColumn.bottomAnchor.constraint(lessThanOrEqualTo: columns.bottomAnchor),
            hug,
        ])

        // 0.6 of the row, below `NSLayoutPriorityWindowSizeStayPut` (500) so a
        // page that narrows past what two columns can hold never becomes a
        // floor on the window's own width (gotcha (13)). The page collapses
        // below `wideColumnBreakpoint` rather than leaning on this.
        let split = leftColumn.widthAnchor.constraint(equalTo: columns.widthAnchor, multiplier: 0.6,
                                                      constant: -HelmMetrics.s5 / 2)
        split.priority = HelmDaylightPriority.contentTie

        let sideBySide = [
            leftColumn.leadingAnchor.constraint(equalTo: columns.leadingAnchor),
            leftColumn.topAnchor.constraint(equalTo: columns.topAnchor),
            rightColumn.leadingAnchor.constraint(equalTo: leftColumn.trailingAnchor,
                                                 constant: HelmMetrics.s5),
            rightColumn.trailingAnchor.constraint(equalTo: columns.trailingAnchor),
            rightColumn.topAnchor.constraint(equalTo: columns.topAnchor),
            split,
        ]

        let stacked = [
            leftColumn.leadingAnchor.constraint(equalTo: columns.leadingAnchor),
            leftColumn.trailingAnchor.constraint(equalTo: columns.trailingAnchor),
            leftColumn.topAnchor.constraint(equalTo: columns.topAnchor),
            rightColumn.leadingAnchor.constraint(equalTo: columns.leadingAnchor),
            rightColumn.trailingAnchor.constraint(equalTo: columns.trailingAnchor),
            rightColumn.topAnchor.constraint(equalTo: leftColumn.bottomAnchor, constant: 20),
        ]
        NSLayoutConstraint.activate(sideBySide)

        let stack = NSStackView(views: [hero, columns])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 20
        stack.translatesAutoresizingMaskIntoConstraints = false
        for view in [hero, columns] as [NSView] {
            view.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        }
        return (stack, columns, sideBySide, stacked)
    }

    /// The width below which the wide page stops being two columns.
    ///
    /// The reference's own breakpoint is `@media (max-width: 980px)` on a
    /// 980pt page, i.e. "collapse as soon as the page is not at full width".
    /// 720 here is measured rather than copied: below it the right-hand
    /// column is narrower than the buttons and pills it carries, which is the
    /// state whose overflow the note on `split` above describes.
    private static let wideColumnBreakpoint: CGFloat = 720

    /// One column or two, decided by the width the page actually has.
    ///
    /// Exactly one constraint set is active at a time, and the swap
    /// deactivates before it activates - two sets that overlap for even one
    /// pass are a conflict, and the page would resolve it by breaking
    /// something.
    private func applyWideLayout(to page: Page, width: CGFloat) {
        guard let isSideBySide = page.isSideBySide else { return }
        let wantsTwo = width >= Self.wideColumnBreakpoint
        guard wantsTwo != isSideBySide else { return }
        NSLayoutConstraint.deactivate(wantsTwo ? page.stacked : page.sideBySide)
        NSLayoutConstraint.activate(wantsTwo ? page.sideBySide : page.stacked)
        pages[page.category]?.isSideBySide = wantsTwo
    }

    // MARK: - Appearance

    /// The Appearance control's three choices.
    private enum AppearanceMode: String {
        case light, dark, auto
    }

    private func buildAppearanceSections() -> [SettingsSection] {
        appearanceModeTabs = HelmSegmentedTabs(items: [
            .init(id: AppearanceMode.light.rawValue, title: "Light"),
            .init(id: AppearanceMode.dark.rawValue, title: "Dark"),
            .init(id: AppearanceMode.auto.rawValue, title: "Match macOS"),
        ], selected: currentAppearanceMode.rawValue, size: .compact)
        appearanceModeTabs.setAccessibilityLabel("Appearance")
        appearanceModeTabs.onSelect = { [weak self] id in
            guard let mode = AppearanceMode(rawValue: id) else { return }
            self?.appearanceModeChosen(mode)
        }
        let modeRow = SettingsRow(
            title: "Appearance",
            description: "Light, dark, or follow macOS (including its sunrise and sunset schedule).",
            control: appearanceModeTabs)

        appearanceNote.font = HelmType.caption()
        muted(appearanceNote)

        appearanceContainer.onLayout = { [weak self] in self?.appearanceGridWidthMayHaveChanged() }
        appearanceContainer.orientation = .vertical
        appearanceContainer.alignment = .leading
        appearanceContainer.spacing = HelmMetrics.s3
        appearanceContainer.translatesAutoresizingMaskIntoConstraints = false

        let scaleButtons = ChromeTextScale.steps.enumerated().map { index, step -> HelmButton in
            let button = HelmButton(title: step.title, variant: .secondary,
                                    target: self, action: #selector(uiScaleClicked(_:)))
            button.tag = index
            uiScaleButtons[index] = button
            return button
        }
        let scaleRow = NSStackView(views: scaleButtons)
        scaleRow.orientation = .horizontal
        scaleRow.spacing = HelmMetrics.s1 + 2

        // P-03 of the 2026-11-25 review removed the floating bar, so the
        // sidebar is the only window layout and this card has no layout row.
        // `SettingsLayoutChoiceSelfTest` guards that it stays gone.

        // The feel pass's density. It applies at once: the setter re-fires
        // the theme, and every list re-reads its row height there.
        densityTabs = HelmSegmentedTabs(
            items: HelmDensity.allCases.map { .init(id: $0.rawValue, title: $0.title) },
            selected: AppSettings.shared.density.rawValue, size: .compact)
        densityTabs.setAccessibilityLabel("Density")
        densityTabs.onSelect = { [weak self] id in
            guard let density = HelmDensity(rawValue: id) else { return }
            AppSettings.shared.density = density
            self?.refreshSplitCard(.appearance)
        }
        let densityRow = SettingsRow(
            title: "Density",
            description: "How tall the rows in lists, tables and the sidebar are. Compact fits more on screen.",
            control: densityTabs)

        toolbarNamesSwitch.setAccessibilityLabel(ToolbarNamesMenuItem.title)
        toolbarNamesSwitch.isOn = WorkspaceToolbar.showsNamesNow()
        toolbarNamesSwitch.onToggle = { [weak self] in
            guard let self else { return }
            AppSettings.shared.workspaceToolbarShowsNames = self.toolbarNamesSwitch.isOn
        }
        if toolbarNamesObserver == nil {
            toolbarNamesObserver = NotificationCenter.default.addObserver(
                forName: AppSettings.workspaceToolbarNamesDidChange, object: nil, queue: .main
            ) { [weak self] _ in self?.toolbarNamesSwitch.isOn = WorkspaceToolbar.showsNamesNow() }
        }
        let toolbarNamesRow = SettingsRow(
            title: "Toolbar names",
            description: "Names under the toolbar's shortcut icons, such as Console and Connections. A new install shows them for its first week.",
            control: toolbarNamesSwitch)

        let familyAside = muted(NSTextField(labelWithString: "Each family has a light and a dark register"))
        familyAside.font = HelmType.caption()
        let sidebarSection = buildSidebarModulesSection()
        // Set-2: the four most-changed choices are the split card's.
        splitPlans[.appearance] = SplitPlan(rows: [modeRow, densityRow] + [profileRow].compactMap { $0 })
        return [
            SettingsSection(group: SettingsGroup(rows: [modeRow])),
            SettingsSection(heading: "App theme", aside: familyAside,
                            group: SettingsGroup(custom: appearanceContainer)),
            SettingsSection(heading: "Window", group: SettingsGroup(rows: [densityRow, toolbarNamesRow])),
            sidebarSection,
            SettingsSection(heading: "Text", group: SettingsGroup(rows: [
                SettingsRow(title: "Interface text size",
                            description: "Scales the app's own labels, captions and titles. Pages that set their fonts once pick this up after a relaunch.",
                            control: Self.controlWithRelaunch(scaleRow, textSizeRelaunchButton)),
            ])),
        ]
    }

    // MARK: - The sidebar's modules (R2-UX-01 (b))

    /// The profile a first run chose, and a switch for every module that can
    /// be hidden. The sidebar, the Go menu, ⌘K and Home's default cards all
    /// read the one stored set (`AppSettings.hiddenModules`), so a change here
    /// reaches them at once. The floating bar has no modules and ignores it.
    private func buildSidebarModulesSection() -> SettingsSection {
        profileTabs = HelmSegmentedTabs(
            items: WorkspaceProfile.allCases.map { .init(id: $0.rawValue, title: $0.title) }
                + [.init(id: Self.customProfileID, title: "Custom")],
            selected: Self.profileID(for: AppSettings.shared.hiddenModules), size: .compact)
        profileTabs.setAccessibilityLabel("Sidebar profile")
        profileTabs.onSelect = { [weak self] id in
            guard let self, let profile = WorkspaceProfile(rawValue: id) else {
                // Custom is what the switches below make; choosing it
                // changes nothing.
                self?.refreshModuleSwitches()
                return
            }
            AppSettings.shared.setProfile(profile)
            self.refreshModuleSwitches()
        }
        let profileRow = SettingsRow(
            title: "Profile",
            description: "Personal shows the modules anyone can use, with Notebook and Reading list as their own rows. "
                + "Operator adds the crew, hosts, the console and the operations modules, with Knowledge's tabs and Runbooks in Observe.",
            control: profileTabs)
        self.profileRow = profileRow
        var rows = [profileRow]
        moduleSwitches = WorkspaceSidebarModel.listedModules().filter(\.canBeHidden).map { module in
            let toggle = HelmToggle()
            toggle.setAccessibilityLabel("Show \(module.title) in the sidebar")
            toggle.onToggle = { [weak self, weak toggle] in
                guard let toggle else { return }
                var hidden = AppSettings.shared.hiddenModules
                if toggle.isOn { hidden.remove(module) } else { hidden.insert(module) }
                AppSettings.shared.hiddenModules = hidden
                self?.refreshModuleSwitches()
            }
            rows.append(SettingsRow(title: module.title, control: toggle, isSubRow: true))
            return (module, toggle)
        }
        refreshModuleSwitches()
        return SettingsSection(heading: "Sidebar", group: SettingsGroup(rows: rows),
                               foot: "Home and Settings are always in the sidebar. A hidden module's pages still open from a link or a notification, and nothing in them is deleted. The switches apply to the sidebar layout; the profile also sets Home's cards and the Console's toolbar in both layouts.")
    }

    private static let customProfileID = "custom"

    private static func profileID(for hidden: Set<WorkspaceModule>) -> String {
        WorkspaceProfile.matching(hidden)?.rawValue ?? customProfileID
    }

    private func refreshModuleSwitches() {
        let hidden = AppSettings.shared.hiddenModules
        for (module, toggle) in moduleSwitches { toggle.isOn = !hidden.contains(module) }
        profileTabs?.select(Self.profileID(for: hidden))
        refreshSplitCard(.appearance)
    }

    /// The width one theme card will not go below.
    ///
    /// 150 rather than a smaller number, and measured rather than picked: at
    /// 108 the longest names ("Catppuccin Mocha", "Tokyo Night Light") do not
    /// fit beside the active checkmark, and a real render showed one card in
    /// a row resolving to 130pt while its siblings sat at 107 - its own
    /// label's compression resistance winning over `.fillEqually`.
    private static let themeCardMinWidth: CGFloat = 152

    /// The container width the grid was last laid out against.
    private var lastAppearanceGridWidth: CGFloat = 0

    private func appearanceGridWidthMayHaveChanged() {
        let width = appearanceContainer.frame.width
        guard width > 0, abs(width - lastAppearanceGridWidth) > 0.5 else { return }
        lastAppearanceGridWidth = width
        rebuildAppearanceGrid()
    }

    private func rebuildAppearanceGrid() {
        themeCards.removeAll()
        paletteGroupHeading = nil
        for view in appearanceContainer.arrangedSubviews {
            appearanceContainer.removeArrangedSubview(view)
            view.removeFromSuperview()
        }
        lastAppearanceGridWidth = appearanceContainer.frame.width
        let current = ThemeManager.shared.theme
        let activeFamily = current.app?.family

        // The theme split: every family, each drawn in the register the app
        // is in now (the prototype's `appCard`), so the grid previews what a
        // click would show rather than a register the app is not in.
        // The seven classics come first with no heading, exactly as before;
        // the palettes follow under a small heading of their own, so the two
        // sets read as separate.
        for group in AppThemeFamily.Group.allCases {
            if group == .palette, let last = appearanceContainer.arrangedSubviews.last {
                appearanceContainer.setCustomSpacing(HelmMetrics.s5, after: last)
                let heading = Self.themeGroupHeading(group.title, theme: theme)
                appearanceContainer.addArrangedSubview(heading)
                appearanceContainer.setCustomSpacing(HelmMetrics.s2, after: heading)
                paletteGroupHeading = heading
            }
            let rows = HelmResponsiveGrid.rows(AppThemeFamily.members(of: group),
                                               containerWidth: appearanceContainer.frame.width,
                                               minItemWidth: Self.themeCardMinWidth,
                                               spacing: HelmMetrics.s3) { family, _ in
                let card = SettingsThemeCard.family(family, mode: current.mode, isActive: family == activeFamily)
                card.onSelect = { [weak self] in self?.familyChosen(family) }
                card.applyTheme(self.theme)
                self.themeCards.append(card)
                return card
            }
            for row in rows {
                appearanceContainer.addArrangedSubview(row)
                row.widthAnchor.constraint(equalTo: appearanceContainer.widthAnchor).isActive = true
            }
        }
        appearanceContainer.addArrangedSubview(appearanceNote)
        appearanceNote.widthAnchor.constraint(equalTo: appearanceContainer.widthAnchor).isActive = true
        refreshAppearanceNote()
    }

    /// A theme group's heading over its tiles: a kicker in the muted ink.
    /// Rebuilt with the grid, so a theme change repaints it.
    private static func themeGroupHeading(_ title: String, theme: HelmTheme) -> NSTextField {
        let label = NSTextField(labelWithString: "")
        label.attributedStringValue = NSAttributedString(
            string: title.uppercased(), attributes: HelmType.kickerAttributes(color: HelmTheme.mutedInk(theme)))
        label.setAccessibilityRole(.staticText)
        label.setAccessibilityLabel(title)
        label.translatesAutoresizingMaskIntoConstraints = false
        return label
    }

    /// "Ink is showing. Terminal: matches the app (Tokyo Night)." - the
    /// prototype's note, and the one place this page says what the terminal
    /// is doing.
    private func refreshAppearanceNote() {
        let app = ThemeManager.shared.theme
        appearanceNote.stringValue = "\(app.name) is showing. Terminal: \(terminalPaintNote)."
        refreshSplitCard(.appearance)
    }

    /// What the terminal paints in, as the note and Appearance's panel say it.
    private var terminalPaintNote: String {
        let scheme = ThemeManager.shared.terminalScheme
        return ThemeManager.shared.terminalColors.mode == .matchApp
            ? "matches the app (\(scheme.name))"
            : "\(scheme.name), chosen on the Terminal page"
    }

    private var currentAppearanceMode: AppearanceMode {
        if AppSettings.shared.followSystemAppearance { return .auto }
        return ThemeManager.shared.theme.mode == .dark ? .dark : .light
    }

    /// A family card: that family's register for the appearance the app is
    /// in, which under Match macOS is whatever macOS is in.
    private func familyChosen(_ family: AppThemeFamily) {
        let register = AppSettings.shared.followSystemAppearance
            ? SystemAppearanceFollower.resolvedAppTheme(isSystemDark: SystemAppearanceFollower.readSystemIsDark(),
                                                        current: family.register(.dark))
            : family.register(ThemeManager.shared.theme.mode)
        ThemeManager.shared.setTheme(register)
    }

    private func appearanceModeChosen(_ mode: AppearanceMode) {
        switch mode {
        case .auto:
            AppSettings.shared.followSystemAppearance = true
            // Take effect now rather than on the next system-wide switch,
            // which could be hours away.
            SystemAppearanceFollower.shared.start()
        case .light, .dark:
            AppSettings.shared.followSystemAppearance = false
            let family = ThemeManager.shared.theme.app?.family ?? .daylight
            let register = family.register(mode == .light ? .light : .dark)
            if register.id != ThemeManager.shared.theme.id { ThemeManager.shared.setTheme(register) }
        }
        appearanceModeTabs?.select(currentAppearanceMode.rawValue)
        refreshSplitCard(.appearance)
    }

    // MARK: - Terminal

    private func buildTerminalSections() -> [SettingsSection] {
        configure(shellCwdField)
        shellCwdField.setContentHuggingPriority(.defaultLow, for: .horizontal)
        let chooseCwd = HelmButton(title: "Choose\u{2026}", variant: .secondary,
                                   target: self, action: #selector(chooseShellCwd))
        let cwdControls = NSStackView(views: [shellCwdField, chooseCwd])
        cwdControls.orientation = .horizontal
        cwdControls.spacing = HelmMetrics.s2
        // A control, not text: a required width would be a window floor
        // (gotcha (13)), so this is a cap.
        cwdControls.widthAnchor.constraint(lessThanOrEqualToConstant: 320).isActive = true
        // UI-06: and a preference, so the row's slack goes to the words. An
        // editable field has no intrinsic width, so its low hugging above
        // says nothing (gotcha (12)), and the field and the description tied
        // for the slack: measured on the split card, the field took 320pt
        // and cut "Where new Shell and Firstmate tabs start." to its first
        // four words. Above the description's 250 hug, inside gotcha (13)'s
        // 251-499 band.
        let cwdPreferred = shellCwdField.widthAnchor.constraint(equalToConstant: 150)
        cwdPreferred.priority = NSLayoutConstraint.Priority(260)
        cwdPreferred.isActive = true

        let sizes = [12, 13, 14, 16]
        let presetButtons = sizes.map { size -> HelmButton in
            let button = HelmButton(title: "\(size)", variant: .secondary,
                                    target: self, action: #selector(fontPresetClicked(_:)))
            button.tag = size
            fontPresetButtons[size] = button
            return button
        }
        let presetRow = NSStackView(views: presetButtons)
        presetRow.orientation = .horizontal
        presetRow.spacing = HelmMetrics.s1 + 2

        autoReconnectSwitch.onToggle = { [weak self] in self?.autoReconnectToggled() }
        notifySwitch.onToggle = { [weak self] in self?.notifyToggled() }

        // T4. A typed number rather than a popup of presets: the range is two
        // orders of magnitude wide, and the captain's number is the setting.
        configure(scrollbackField)
        scrollbackField.alignment = .right
        scrollbackField.setAccessibilityLabel("Scrollback rows")
        scrollbackField.widthAnchor.constraint(equalToConstant: 96).isActive = true
        let rowsSuffix = muted(NSTextField(labelWithString: "rows"))
        rowsSuffix.font = HelmType.caption()
        let scrollbackControls = NSStackView(views: [scrollbackField, rowsSuffix])
        scrollbackControls.orientation = .horizontal
        scrollbackControls.spacing = HelmMetrics.s2
        let scrollback = SettingsRow(title: "Scrollback",
                                     description: TerminalScrollback.memoryNote(rows: TerminalScrollback.shared.rows),
                                     control: scrollbackControls)
        scrollbackRow = scrollback
        trimBackgroundSwitch.setAccessibilityLabel("Trim tabs left in the background")
        trimBackgroundSwitch.onToggle = { [weak self] in self?.trimBackgroundToggled() }

        // The theme split: the terminal's own colours lead the page, since
        // they are the setting someone opening Terminal is likeliest to want.
        let cwdRow = SettingsRow(title: "Working directory",
                                 description: "Where new Shell and Firstmate tabs start.",
                                 control: cwdControls)
        let reconnectRow = SettingsRow(title: "Reconnect automatically",
                                       description: "If a tab's connection drops, restore it silently rather than waiting for \u{2318}R.",
                                       control: autoReconnectSwitch)
        let fontRow = SettingsRow(title: "Default font size",
                                  description: "Also adjustable live in any tab with \u{2318}+ and \u{2318}\u{2212}.",
                                  control: presetRow)
        let notifyRow = SettingsRow(title: "Notify when the crew needs you",
                                    description: "Surface a desktop notification the moment a crewmate is waiting on your decision.",
                                    control: notifySwitch)
        // Set-2: Connection and Text are the split card's.
        splitPlans[.terminal] = SplitPlan(rows: [cwdRow, reconnectRow, fontRow, notifyRow])

        var sections: [SettingsSection] = terminalColors.sections()
        sections += [
            SettingsSection(heading: "Connection", group: SettingsGroup(rows: [cwdRow, reconnectRow])),
            SettingsSection(heading: "Text", group: SettingsGroup(rows: [fontRow, notifyRow])),
            SettingsSection(heading: "History", group: SettingsGroup(rows: [
                scrollback,
                SettingsRow(title: "Trim tabs left in the background",
                            description: "After five minutes out of sight a tab keeps its most recent \(NumberFormatter.localizedString(from: NSNumber(value: ConsoleController.backgroundScrollbackLines), number: .decimal)) rows, and gets its full depth back when you select it. Turn this off to keep every tab's whole history, at the memory cost above.",
                            control: trimBackgroundSwitch),
            ]), foot: "A new depth applies to every open tab at once. Lowering it drops the oldest lines of any pane holding more, so you are asked first."),
        ]
        sections.append(contentsOf: keywordHighlighting.sections())

        // T7: the nine tab, split and pane chords are recorded on Settings >
        // Shortcuts now, beside every other chord the app has, where a new
        // one is checked against all of them. This page links there rather
        // than keeping a second set of recorders that would check nothing.
        let openShortcuts = HelmButton(title: "Open Shortcuts", variant: .secondary,
                                       target: self, action: #selector(openShortcutsPage))
        openShortcuts.setAccessibilityLabel("Open \(PlaceName.of(.settings)), Shortcuts")
        sections.append(SettingsSection(heading: "Keyboard shortcuts", group: SettingsGroup(rows: [
            SettingsRow(title: "Tab, split and pane shortcuts",
                        description: "Moving between tabs, splitting a terminal and moving between its panes. Change them, see what else uses the same keys, or restore the defaults on the Shortcuts page.",
                        control: openShortcuts),
        ])))
        return sections
    }

    /// T4: commit the typed depth - on Return and on focus loss, through
    /// `configure(_:)`'s three wirings (gotcha (19)).
    ///
    /// Lowering the depth asks first whenever an open pane holds more than
    /// the new limit, because `changeScrollback` trims for real and nothing
    /// brings those lines back. Raising it, or lowering it while nothing
    /// would be lost, applies at once.
    private func commitScrollbackField() {
        let current = TerminalScrollback.shared.rows
        let digits = scrollbackField.stringValue.filter(\.isNumber)
        guard let typed = Int(digits) else {
            showScrollback(current)
            return
        }
        let target = TerminalScrollback.normalised(typed)
        if target < current {
            let affected = scrollbackTrimCount(target)
            if affected > 0 {
                let rows = NumberFormatter.localizedString(from: NSNumber(value: target), number: .decimal)
                let panes = affected == 1 ? "1 open pane holds" : "\(affected) open panes hold"
                let confirmed = HelmConfirm.confirm(
                    title: "Trim history in open tabs?",
                    body: "\(panes) more than \(rows) rows. Lowering the limit drops their oldest lines now, and they cannot be brought back.",
                    confirmTitle: "Trim History", destructive: true, confirmIsDefault: false,
                    symbol: "scissors", hue: .amber)
                guard confirmed else {
                    showScrollback(current)
                    return
                }
            }
        }
        TerminalScrollback.shared.setRows(target)
        showScrollback(target)
        refreshSplitCard(.terminal)
    }

    /// Put `rows` in the field and its cost in the note under it.
    private func showScrollback(_ rows: Int) {
        scrollbackField.stringValue = NumberFormatter.localizedString(from: NSNumber(value: rows), number: .decimal)
        scrollbackRow?.descriptionLabel?.stringValue = TerminalScrollback.memoryNote(rows: rows)
    }

    /// The live half of the note: what the number being typed would cost,
    /// before it is committed. A value that does not parse leaves the note on
    /// the committed depth rather than guessing.
    fileprivate func scrollbackFieldDidChange() {
        guard let typed = Int(scrollbackField.stringValue.filter(\.isNumber)) else { return }
        scrollbackRow?.descriptionLabel?.stringValue =
            TerminalScrollback.memoryNote(rows: TerminalScrollback.normalised(typed))
    }

    private func trimBackgroundToggled() {
        TerminalScrollback.shared.setTrimsBackgroundTabs(trimBackgroundSwitch.isOn)
        refreshSplitCard(.terminal)
    }

    @objc private func chooseShellCwd() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.message = "Choose the default working directory for new Shell/Firstmate tabs."
        if let current = AppSettings.shared.defaultShellCwd {
            panel.directoryURL = URL(fileURLWithPath: (current as NSString).expandingTildeInPath)
        }
        guard panel.runModal() == .OK, let url = panel.url else { return }
        shellCwdField.stringValue = url.path
        AppSettings.shared.defaultShellCwd = url.path
        refreshSplitCard(.terminal)
    }

    /// T7: Settings > Terminal's link to the page that records its chords.
    @objc private func openShortcutsPage() {
        select(.shortcuts)
    }

    // MARK: - Capture (fm/grandline-capture-global-hotkey-configurable)

    /// Settings > Capture.
    ///
    /// Two rows, and the second one exists because of how this page came to
    /// be written. The captain reported ⌥Space working only while Grand Line
    /// was frontmost, and diagnosing that took a live `lldb` read of the
    /// running app to establish something the app could have said out loud:
    /// whether the global half of the hotkey is actually armed. A chord that
    /// silently works in one app and not the rest is exactly the failure a
    /// settings page should be able to explain, so the trust state is a real
    /// row here rather than a comment in `ShiftGlobalHotkey`.
    private func buildCaptureSections() -> [SettingsSection] {
        // `.command`: a capture trigger has to be a real key carrying a
        // modifier. A bare `Space` recorded here would open the panel every
        // time the captain pressed the space bar in any app on the machine,
        // and a modifier on its own would fire while they reached for ⌘ - see
        // `KeyChordRecorderView.Mode`.
        let recorder = KeyChordRecorderView(shortcut: AppSettings.shared.quickCaptureShortcut, mode: .command)
        recorder.widthAnchor.constraint(equalToConstant: 168).isActive = true
        recorder.onChange = { [weak self] chord in self?.quickCaptureShortcutChanged(chord) }
        captureShortcutRecorder = recorder

        let reset = HelmButton(title: "Restore Default", variant: .secondary,
                               target: self, action: #selector(resetQuickCaptureShortcut))
        resetCaptureShortcutButton = reset

        let grant = HelmButton(title: "Open Accessibility Settings", variant: .secondary,
                               target: self, action: #selector(openAccessibilitySettings))
        captureAccessibilityButton = grant

        let status = muted(NSTextField(labelWithString: ""))
        status.font = .systemFont(ofSize: HelmType.scaled(12))
        captureAccessibilityStatus = status

        let trustColumn = NSStackView(views: [status, grant])
        trustColumn.orientation = .vertical
        trustColumn.alignment = .trailing
        trustColumn.spacing = HelmMetrics.s1

        clipboardHistorySwitch.onToggle = { [weak self] in self?.clipboardHistoryToggled() }

        let recorderRow = SettingsRow(title: "Open the capture panel",
                                      description: "Works from any app once Accessibility is granted, and from Grand Line itself either way. The Shift menu\u{2019}s Capture item follows whatever you record here.",
                                      control: recorder)
        let accessibilityRow = SettingsRow(title: "Accessibility permission",
                                           description: "macOS only delivers keystrokes from other apps to a trusted Accessibility client. Without it the chord still works while Grand Line is frontmost, which is why a missing grant reads as \u{201C}it only sometimes works\u{201D} rather than as an error.",
                                           control: trustColumn)
        let clipboardRow = SettingsRow(title: "Keep a clipboard history",
                                       description: "Remembers the last 200 things you copy in any app, encrypted on this Mac, and brings them back with \u{21E7}\u{2318}V from the Edit menu. Anything copied from \(PlaceName.of(.poneglyph)) is never recorded.",
                                       control: clipboardHistorySwitch)
        // Set-2: all three rows are the split card's, and Restore Default is
        // its pill.
        splitPlans[.capture] = SplitPlan(rows: [recorderRow, accessibilityRow, clipboardRow])

        refreshCaptureControls()

        return [
            SettingsSection(heading: "Shortcut", aside: reset, group: SettingsGroup(rows: [recorderRow]),
                            foot: "Click the shortcut, then press the new keys. Esc cancels."),

            SettingsSection(heading: "System-wide access", group: SettingsGroup(rows: [accessibilityRow]),
                            foot: "Granting it while Grand Line is already running is enough - the monitors are reinstalled the next time you switch back to this app. No relaunch needed."),

            SettingsSection(heading: "Clipboard history", group: SettingsGroup(rows: [clipboardRow]), foot: "Off by default. While it is off nothing watches or reads the clipboard, and \u{21E7}\u{2318}V is not in the Edit menu. A history recorded before it was turned off stays encrypted on disk and comes back when you turn it on again."),
        ]
    }

    @objc private func clipboardHistoryToggled() {
        AppSettings.shared.clipboardHistoryEnabled = clipboardHistorySwitch.isOn
        // The Edit menu's item has just been shown or hidden, and the
        // Shortcuts page lists menu chords.
        shortcutsPage.reload()
    }

    private func refreshCaptureControls() {
        captureShortcutRecorder?.shortcut = AppSettings.shared.quickCaptureShortcut
        clipboardHistorySwitch.isOn = AppSettings.shared.clipboardHistoryEnabled
        resetCaptureShortcutButton?.isEnabled =
            AppSettings.shared.quickCaptureShortcut != .quickCaptureDefault
        let trusted = quickCaptureAccessibilityTrusted?() ?? AXIsProcessTrusted()
        captureAccessibilityStatus?.stringValue = trusted ? "Granted" : "Not granted"
        captureAccessibilityButton?.isHidden = trusted
        refreshSplitCard(.capture)
    }

    private func quickCaptureShortcutChanged(_ chord: KeyChord) {
        AppSettings.shared.quickCaptureShortcut = chord
        onQuickCaptureShortcutChanged?(chord)
        refreshCaptureControls()
        shortcutsPage.reload()
    }

    @objc private func resetQuickCaptureShortcut() {
        quickCaptureShortcutChanged(.quickCaptureDefault)
    }

    /// Opens the exact pane the captain needs rather than "System Settings".
    /// The same URL `DictationController`'s own status action uses.
    @objc private func openAccessibilitySettings() {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") else { return }
        NSWorkspace.shared.open(url)
    }

    // MARK: - Menu Bar (F22)

    private func buildMenuBarSections() -> [SettingsSection] {
        for toggle in [compactModeSwitch, compactDockSwitch, compactBadgeSwitch,
                       separateMenuBarItemsSwitch] {
            toggle.onToggle = { [weak self] in self?.compactModeToggled() }
        }

        let separateRow = SettingsRow(title: "Separate icons for Tasks, the vault and the crew",
                                      description: "Off by default: Grand Line keeps one menu-bar icon, and those three are its Today, Vault and Crew tabs. Turn this on for one icon each, the way it used to be. Compact mode always uses the single icon - with the window hidden it is the only surface there is.",
                                      control: separateMenuBarItemsSwitch)
        let compactRow = SettingsRow(title: "Live in the menu bar",
                                     description: "The main window stays closed. Tasks, notes, the vault and the crew are all reachable from the status item, which also takes a capture line.",
                                     control: compactModeSwitch)
        let dockRow = register(SettingsRow(
            title: "Hide the Dock icon",
            description: "Runs as a menu-bar accessory (`LSUIElement`), applied immediately with no relaunch and reversed the moment compact mode goes off - so this can never leave you with no way back to the window.",
            control: compactDockSwitch, isSubRow: true), dependingOn: .compactMode)
        let badgeRow = register(SettingsRow(
            title: "Show the overdue count on the icon",
            description: "Off by default - a permanent red number is a bad neighbour in a menu bar. The count is one click away either way.",
            control: compactBadgeSwitch, isSubRow: true), dependingOn: .compactMode)
        // Set-2: the icons and compact mode are the split card's.
        splitPlans[.menuBar] = SplitPlan(rows: [compactRow, dockRow, badgeRow, separateRow])

        return [
            // **UX issue X2.** Four features each owned a status item, and
            // the merged one existed only inside compact mode - so the menu
            // bar carried three icons for one app unless the captain also
            // accepted a windowless one. The merge is the default now, and
            // this is the row the review asked for: "a Settings row to
            // re-add individual icons for anyone who wants them back".
            SettingsSection(heading: "Menu bar", group: SettingsGroup(rows: [separateRow]), foot: "Whichever you pick, the same popovers do the work - the vault's countdown rings and the crew's reply states are one implementation, hosted in both places."),

            SettingsSection(heading: "Compact mode", group: SettingsGroup(rows: [compactRow, dockRow, badgeRow]), foot: "Compact mode does not disable anything. The app lock, the dictation hotkey, Schedules and every background poller keep running in either mode."),

            // The reference's "Global shortcut" section. It is a *stated*
            // chord rather than a recorder, because this one really is fixed:
            // `CompactModeHotkey` matches one chord by construction and there
            // is no setting behind it. A recorder here would be a control
            // that either does nothing or silently disagrees with what the
            // app listens for - the same reason the App Intents page draws no
            // enable switches.
            SettingsSection(heading: "Global shortcut", group: SettingsGroup(rows: [
                SettingsRow(title: "Open Grand Line from anywhere",
                            description: "Shows the status item's popover in compact mode, or brings the window forward when it is off. Fixed, and not configurable.",
                            control: keyCapLabel(CompactModeHotkey.displayChord)),
            ])),
        ]
    }

    /// A chord printed the way a menu prints one - a key cap rather than a
    /// recorder, for a shortcut that has no setting behind it.
    private func keyCapLabel(_ chord: String) -> NSTextField {
        let label = NSTextField(labelWithString: chord)
        label.font = .monospacedSystemFont(ofSize: HelmType.scaled(12), weight: .medium)
        muted(label)
        return label
    }

    @objc private func compactModeToggled() {
        AppSettings.shared.compactModeEnabled = compactModeSwitch.isOn
        AppSettings.shared.compactModeHidesDockIcon = compactDockSwitch.isOn
        AppSettings.shared.compactModeBadgesOverdueCount = compactBadgeSwitch.isOn
        AppSettings.shared.menuBarSeparateItems = separateMenuBarItemsSwitch.isOn
        syncDependentRows()
        refreshSplitCard(.menuBar)
        // One callback for all three rather than three: everything that
        // follows is `CompactModeController.refresh()`, which re-reads all of
        // them and is idempotent.
        onCompactModeSettingsChanged?()
    }

    // MARK: - Briefings (F12 and F20)

    private func buildBriefingsSections() -> [SettingsSection] {
        morningBriefingSwitch.onToggle = { [weak self] in self?.morningBriefingToggled() }

        let briefingRow = SettingsRow(title: "Show a morning briefing",
                                      description: "On the first visit to \(PlaceName.of(.overview)) each day, one short generated paragraph over your fleet, PR queue, due tasks and drift - each clause linking to the page it came from.",
                                      control: morningBriefingSwitch)
        splitPlans[.briefings] = SplitPlan(rows: [briefingRow])

        return [
            SettingsSection(heading: "Morning briefing", group: SettingsGroup(rows: [briefingRow]), foot: "Uses your own `claude` login for one call per day. Only counts and titles already shown elsewhere in the app are sent - never terminal output or logs. With `claude` unavailable the card still appears as a plain, locally-computed stat line with no AI call at all."),
        ]
    }

    @objc private func morningBriefingToggled() {
        AppSettings.shared.morningBriefingEnabled = morningBriefingSwitch.isOn
        syncDependentRows()
        refreshSplitCard(.briefings)
    }

    // MARK: - App Intents & Shortcuts (F21)

    /// The reference's wide page: the real intent catalogue on the left, and
    /// an example shortcut built from that same catalogue on the right.
    ///
    /// **No per-intent enable switches**, unlike the reference's five. There
    /// is nothing to enable: an App Intent is published by the app bundle's
    /// metadata, and a switch here would be a control that either does
    /// nothing or - worse - reads as a security boundary while the real ones
    /// (the app lock, the vault's own lock, the per-credential Touch ID gate)
    /// sit elsewhere.
    private func buildIntentsSections() -> [SettingsSection] {
        var rows: [SettingsRow] = []
        for entry in GrandLineIntentCatalog.entries {
            let tile = IconTileView(size: HelmMetrics.tileSmall, cornerRadius: HelmMetrics.rChip)
            tile.configure(symbol: entry.symbol, tint: entry.tint)
            let trailing: NSView
            if let note = entry.guardNote {
                // Amber, and the one row on this page carrying a chip at all.
                // It is the single thing about this list a captain has to
                // read before wiring any of it into a shortcut.
                trailing = pillView(text: note, tint: .warn)
            } else {
                trailing = rowLabel("action")
            }
            rows.append(SettingsRow(title: entry.title, description: entry.parameters,
                                    control: trailing, lead: tile))
        }

        let intentCountLabel = NSTextField(
            labelWithString: "\(GrandLineIntentCatalog.entries.count) actions")
        intentCountLabel.font = HelmType.caption()
        muted(intentCountLabel)

        // The reference's "Try it" card. Its own flow is illustrative; this
        // one is built from the real catalogue's own titles, and it says so -
        // an example a captain can copy into Shortcuts, not a thing this page
        // can run. There is no "Run" button for the same reason: nothing here
        // can invoke an App Intent on the captain's behalf, and a button that
        // pretended to would be exactly the control this page refuses to draw.
        let flowRows = GrandLineIntentCatalog.entries.prefix(3).enumerated().map { index, entry in
            SettingsRow(title: "\(index + 1). \(entry.title)",
                        description: nil,
                        control: rowLabel("Grand Line"))
        }
        let openShortcuts = HelmButton(title: "Open Shortcuts", variant: .secondary,
                                       target: self, action: #selector(openShortcutsApp))
        // Set-2: the actions are the split card's, and its panel says whether
        // this copy publishes them, so the section's registration foot is
        // not repeated under the card.
        splitPlans[.intents] = SplitPlan(rows: rows, keepsFeet: false)

        return [
            SettingsSection(heading: "Actions exposed to the system", aside: intentCountLabel,
                            group: SettingsGroup(rows: rows),
                            foot: Self.intentRegistrationStatusText()),
            SettingsSection(heading: "Build a shortcut",
                            aside: openShortcuts,
                            group: SettingsGroup(rows: Array(flowRows)),
                            foot: "An example: three of these actions in a row make a morning shortcut. Shortcuts is where you assemble one - Grand Line publishes the actions and does not run them for you."),
        ]
    }

    @objc private func openShortcutsApp() {
        // The system app, by its own bundle identifier rather than by a path
        // - `/System/Applications` is not where it lives on every macOS
        // version, and a missing path would open nothing silently.
        guard let url = NSWorkspace.shared
            .urlForApplication(withBundleIdentifier: "com.apple.shortcuts") else {
            Feedback.report("Shortcuts is not available on this Mac.",
                            kind: .warning, persistence: .transient, in: view)
            return
        }
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
    }

    /// Whether *this* copy of the app publishes its intents to the system.
    ///
    /// A real check against the running bundle rather than a constant: the
    /// same source builds an unbundled `swift build` binary (no bundle at
    /// all, so nothing is registered) and a packaged `.app` that may or may
    /// not have had the metadata step run. GL-14: a page listing five actions
    /// while this copy publishes none would be "unknown rendered as
    /// available".
    static func intentRegistrationStatusText() -> String {
        switch intentRegistration() {
        case .unbundled:
            return "This copy is running unbundled (swift build / swift run), so nothing is registered with Shortcuts. The packaged app is what publishes these."
        case .registered:
            return "Registered with the system - these appear in Shortcuts, Spotlight and Siri."
        case .noMetadata:
            return "Not registered on this copy: the app bundle carries no Metadata.appintents. native/build_native_app.sh writes it only when Xcode's appintentsmetadataprocessor is present - rebuild the app on a Mac with Xcode installed to publish them."
        }
    }

    /// The check behind `intentRegistrationStatusText`, which Set-2's panel
    /// also reads.
    static func intentRegistration() -> SettingsHeroWords.IntentRegistration {
        guard let resources = Bundle.main.resourceURL, Bundle.main.bundleIdentifier != nil else { return .unbundled }
        let metadata = resources.appendingPathComponent("Metadata.appintents")
        return FileManager.default.fileExists(atPath: metadata.path) ? .registered : .noMetadata
    }

    // MARK: - Security

    private func buildSecuritySections() -> [SettingsSection] {
        securityStackHost.orientation = .vertical
        securityStackHost.alignment = .leading
        securityStackHost.spacing = 0
        securityStackHost.translatesAutoresizingMaskIntoConstraints = false

        let (idle, session) = AppLockController.configuredThresholds()
        appLockSwitch.onToggle = { [weak self] in self?.appLockToggled() }
        appLockSwitch.isOn = AppSettings.shared.appLockEnabled != false
        appLockSwitch.setAccessibilityLabel("Require a password to open Grand Line")
        let lockRows = [
            SettingsRow(title: "Require a password to open Grand Line",
                        description: "Off by default. When it is on, Grand Line asks for the password saved in Automic Vault as \(VaultSource.appPasswordSecretName) when it opens, after the idle time below, and after a full session.",
                        control: appLockSwitch),
            SettingsRow(title: "Lock when idle",
                        description: Self.thresholdDescription(
                            "The lock screen appears after this long with no keyboard or mouse anywhere on the Mac.",
                            overrideKey: AppLockController.idleOverrideKey),
                        control: configureThresholdPopUp(lockIdlePopUp, choices: AppLockController.idleChoices,
                                                         value: idle, overrideKey: AppLockController.idleOverrideKey,
                                                         label: "Lock when idle")),
            SettingsRow(title: "Lock after a full session",
                        description: Self.thresholdDescription(
                            "A hard ceiling, counted from the last unlock, regardless of activity.",
                            overrideKey: AppLockController.sessionOverrideKey),
                        control: configureThresholdPopUp(lockSessionPopUp, choices: AppLockController.sessionChoices,
                                                         value: session, overrideKey: AppLockController.sessionOverrideKey,
                                                         label: "Lock after a full session")),
        ]

        // The vault's own settings (auto-lock, clipboard clear, Touch ID
        // unlock) are sealed **inside** the encrypted vault file, so this
        // page genuinely cannot read them without unlocking it - and
        // AGENTS.md is explicit that anything reaching the vault from outside
        // the vault page goes through the vault's own unlock. So this row
        // states what is true from here and sends the captain to the one
        // place that can change it, rather than drawing controls that would
        // need a Touch ID prompt to populate.
        let openVault = HelmButton(title: "Open \(PlaceName.of(.poneglyph))", variant: .secondary,
                                   target: self, action: #selector(openVault))
        let vaultRows = [
            SettingsRow(title: "Vault settings live in the vault",
                        description: "Auto-lock, the clipboard-clear delay and Touch ID unlock are stored encrypted inside the vault file itself, so they are changed from \(PlaceName.of(.poneglyph)) after it is unlocked - never from here.",
                        control: openVault),
        ]
        // Set-2: the lock and the vault's pointer are the split card's.
        splitPlans[.security] = SplitPlan(rows: lockRows + vaultRows)

        return [
            SettingsSection(heading: "App lock", group: SettingsGroup(rows: lockRows),
                            foot: "Anything that runs while the main window is not frontmost and shows or writes your data consults the same lock (GL-09)."),
            SettingsSection(heading: "Poneglyph vault", group: SettingsGroup(rows: vaultRows)),
            // F-04: what Spotlight may index and show.
            buildSpotlightSection(),
            SettingsSection(heading: "System", group: SettingsGroup(custom: securityStackHost,
                                                                    insets: NSEdgeInsets())),
            SettingsSection(heading: "Power", group: SettingsGroup(rows: [buildLidClosedRow()]),
                            foot: "This is a macOS setting (pmset disablesleep), not a Grand Line one. Changing it asks for an administrator through macOS's own prompt - Grand Line never sees your password."),
            SettingsSection(heading: "Xcode", group: SettingsGroup(rows: [buildMetalToolchainRow()]),
                            foot: Self.metalToolchainFoot),
        ]
    }

    // MARK: - Power (lid closed)

    static let lidClosedHelp = "Turns off all sleep on this Mac, with the lid open or closed and on battery as well as on power, so agents keep running. A closed Mac in a bag gets hot and drains its battery quickly, so turn this off when you no longer need it."

    /// Every time the Security page comes on screen, not once: both the lid
    /// setting and the Metal Toolchain are the system's, they outlive this
    /// app, and they can change from a terminal behind the page's back.
    private func refreshSystemStateIfShown() {
        guard selectedCategory == .security else { return }
        lidKeepAwake.refresh()
        metalToolchain.refresh()
    }

    private func buildLidClosedRow() -> SettingsRow {
        lidClosedSwitch.setAccessibilityLabel("Never sleep, even with the lid closed")
        lidClosedSwitch.onToggle = { [weak self] in
            guard let self else { return }
            self.lidKeepAwake.requestChange(to: self.lidClosedSwitch.isOn)
        }
        lidClosedStatusLabel.font = HelmType.caption()
        lidClosedStatusLabel.textColor = HelmTheme.mutedInk(theme)
        let trailing = NSStackView(views: [lidClosedStatusLabel, lidClosedPill, lidClosedSwitch])
        trailing.orientation = .horizontal
        trailing.alignment = .centerY
        trailing.spacing = HelmMetrics.s2
        let row = SettingsRow(title: "Never sleep, even with the lid closed",
                              description: Self.lidClosedHelp, control: trailing)
        lidClosedRow = row
        lidKeepAwake.onChange = { [weak self] in self?.renderLidClosedRow() }
        renderLidClosedRow()
        return row
    }

    /// Paints the row from the model, and only from the model - the switch
    /// is set here after every click, which is what snaps it back to the
    /// real state while the prompt is up or after a cancel.
    private func renderLidClosedRow() {
        let state = lidKeepAwake.state
        let changing = lidKeepAwake.isChanging
        lidClosedSwitch.isOn = state.isOn
        var known = false
        if case .known = state { known = true }
        lidClosedSwitch.isEnabled = known && !changing

        let status: String?
        switch state {
        case _ where changing: status = "Waiting for approval\u{2026}"
        case .checking: status = "Checking\u{2026}"
        case .unknown: status = "Unknown"
        case .known: status = nil
        }
        lidClosedStatusLabel.stringValue = status ?? ""
        lidClosedStatusLabel.isHidden = status == nil
        // A non-default, system-wide state, so a capsule rather than a dot
        // and a word, and a warning tint because of the heat and the battery.
        lidClosedPill.configure(text: "On", tint: .warn, theme: theme)
        lidClosedPill.isHidden = !state.isOn || changing

        var description = Self.lidClosedHelp
        switch state {
        case .known(true):
            description += " On now - it stays on, even after Grand Line quits, until you turn it off here."
        case .unknown(let reason):
            description += " Could not read the current setting - \(reason)."
        case .known(false), .checking:
            break
        }
        if let message = lidKeepAwake.message { description += " " + message }
        lidClosedRow?.descriptionLabel?.stringValue = description
        // The status text beside the switch comes and goes, which moves the
        // control column - and the page only re-wraps on a *page* width
        // change. Without this, "Waiting for approval" clips the description
        // to the line count it had before (gotcha (22)). Security is never
        // the wide page, so the section width is the page width.
        if lastPageWidth > 0 { lidClosedRow?.relayoutDescription(cardWidth: lastPageWidth) }
    }

    // MARK: - Xcode (Metal Toolchain)

    static let metalToolchainHelp = "Xcode's compiler for Metal shaders. Since Xcode 26 it is a separate download rather than part of Xcode, and Grand Line's release build (build_native_app.sh) fails without it."

    static let metalToolchainFoot = "This is an Xcode component, not a Grand Line setting, and every project on this Mac shares it. The switch runs Xcode's own xcodebuild -downloadComponent and -deleteComponent, the same as Xcode > Settings > Components. Neither asks for a password."

    private func buildMetalToolchainRow() -> SettingsRow {
        metalToolchainSwitch.setAccessibilityLabel("Metal Toolchain")
        metalToolchainSwitch.onToggle = { [weak self] in self?.metalToolchainToggled() }
        metalToolchainStatusLabel.font = HelmType.caption()
        metalToolchainStatusLabel.textColor = HelmTheme.mutedInk(theme)
        let trailing = NSStackView(views: [metalToolchainStatusLabel, metalToolchainSwitch])
        trailing.orientation = .horizontal
        trailing.alignment = .centerY
        trailing.spacing = HelmMetrics.s2
        let row = SettingsRow(title: "Metal Toolchain", description: Self.metalToolchainHelp, control: trailing)
        metalToolchainRow = row
        metalToolchain.onChange = { [weak self] in self?.renderMetalToolchainRow() }
        renderMetalToolchainRow()
        return row
    }

    /// Turning it on is a download the captain can repeat at no cost. Turning
    /// it off deletes it and breaks the next release build, and nothing from
    /// macOS asks first - unlike the lid switch, whose administrator prompt
    /// is its own confirmation - so this page asks.
    private func metalToolchainToggled() {
        let wantOn = metalToolchainSwitch.isOn
        if !wantOn, metalToolchain.state.isOn, !metalToolchain.isChanging {
            let confirmed = HelmConfirm.confirm(
                title: "Remove the Metal Toolchain?",
                body: "Xcode deletes its copy of the Metal shader compiler. Grand Line's release build, and any other project with Metal shaders, fails until you turn this back on and it downloads again.",
                confirmTitle: "Remove", destructive: true, symbol: "hammer", hue: .amber)
            guard confirmed else {
                renderMetalToolchainRow()
                return
            }
        }
        metalToolchain.requestChange(to: wantOn)
    }

    /// Paints the row from the model and only from the model, so the switch
    /// snaps back to the real state after every click until a re-read moves it.
    private func renderMetalToolchainRow() {
        let state = metalToolchain.state
        metalToolchainSwitch.isOn = state.isOn
        metalToolchainSwitch.isEnabled = state.isKnown && !metalToolchain.isChanging

        let status: String?
        switch (metalToolchain.change, state) {
        case (.installing?, _): status = metalToolchain.progress ?? "Starting download\u{2026}"
        case (.removing?, _): status = "Removing\u{2026}"
        case (nil, .checking): status = "Checking\u{2026}"
        case (nil, .unavailable): status = "Needs Xcode"
        case (nil, .unknown): status = "Unknown"
        case (nil, .known): status = nil
        }
        metalToolchainStatusLabel.stringValue = status ?? ""
        metalToolchainStatusLabel.isHidden = status == nil

        var description = Self.metalToolchainHelp
        switch state {
        case _ where metalToolchain.change == .installing:
            description += " Downloading from Apple now. It can take several minutes, and it carries on if you leave this page."
        case .known(true, let build):
            description += build.map { " Installed now (build \($0))." } ?? " Installed now."
        case .known(false, _):
            description += " Not installed now. Turn it on to download it."
        case .unavailable(let reason):
            description += " Unavailable on this Mac - \(reason)."
        case .unknown(let reason):
            description += " Could not read the current state - \(reason)."
        case .checking:
            break
        }
        if let message = metalToolchain.message { description += " " + message }
        metalToolchainRow?.descriptionLabel?.stringValue = description
        // The status text beside the switch comes, goes and changes width as
        // the download reports progress, which moves the control column - and
        // the page only re-wraps on a page width change (gotcha (22)).
        if lastPageWidth > 0 { metalToolchainRow?.relayoutDescription(cardWidth: lastPageWidth) }
    }

    /// Rebuilt (not only re-themed) on every status change, since the
    /// trailing control differs by status - a pill, a button, or plain text.
    private func rebuildSecuritySection() {
        for view in securityStackHost.arrangedSubviews {
            securityStackHost.removeArrangedSubview(view)
            view.removeFromSuperview()
        }
        let row = sudoTouchIDRow()
        securityStackHost.addArrangedSubview(row)
        row.widthAnchor.constraint(equalTo: securityStackHost.widthAnchor).isActive = true
        sudoRowHost = row
        refreshSplitCard(.security)
        applyTheme()
    }

    private func sudoTouchIDRow() -> SettingsRow {
        var desc = "Use your fingerprint instead of typing your password at a terminal prompt."
        let statusView: NSView
        switch sudoTouchIDStatus {
        case .checking:
            statusView = rowLabel("Checking\u{2026}")
        case .enabled:
            // The one enabled state with an action: the `pam_tid.so` line is
            // in a real `/etc/pam.d/sudo_local` this app can edit. The pill
            // stays - it states what is true - and the button sits beside it.
            let disable = HelmButton(title: isDisablingSudo ? "Disabling\u{2026}" : "Disable",
                                     variant: .secondary, target: self,
                                     action: #selector(disableSudoTouchIDClicked))
            disable.isEnabled = !isDisablingSudo
            disable.toolTip = "Remove the Touch ID line from /etc/pam.d/sudo_local (asks for your password)"
            let pair = NSStackView(views: [pillView(text: "On", tint: .good, style: .dotWord), disable])
            pair.orientation = .horizontal
            pair.alignment = .centerY
            pair.spacing = HelmMetrics.s2
            statusView = pair
        case .enabledNixDarwin:
            // Enabled, and the same symlink-into-the-store wall the
            // not-enabled nix-darwin case hits - so the same answer, pointed
            // the other way. Deliberately no Disable button: the store is
            // read-only, and an edit that did land would be regenerated away
            // by the next rebuild.
            desc += " It is on, but this Mac is managed by nix-darwin, where /etc/pam.d/sudo_local is regenerated from your flake on every rebuild - set `security.pam.services.sudo_local.touchIdAuth = false;` in your dotfiles' configuration.nix, then run rebuild.sh."
            statusView = pillView(text: "On", tint: .good, style: .dotWord)
        case .enabledInSudoFile:
            // Turning this off means editing /etc/pam.d/sudo, the file Apple
            // ships and replaces on a system update. This app edits
            // sudo_local and nothing else, so it says where the line is
            // rather than offering a button that would press cleanly and
            // change nothing.
            desc += " It is on via a pam_tid.so line in /etc/pam.d/sudo itself, not /etc/pam.d/sudo_local - this app only ever edits sudo_local, so remove that line by hand to turn it off."
            statusView = pillView(text: "On", tint: .good, style: .dotWord)
        case .notEnabled:
            let button = HelmButton(title: isHardeningSudo ? "Enabling\u{2026}" : "Enable",
                                    variant: .primary, target: self,
                                    action: #selector(enableSudoTouchIDClicked))
            button.isEnabled = !isHardeningSudo
            statusView = button
        case .notEnabledNixDarwin:
            desc += " This Mac is managed by nix-darwin, where /etc/pam.d/sudo_local is regenerated from your flake on every rebuild - add `security.pam.services.sudo_local.touchIdAuth = true;` to your dotfiles' configuration.nix, then run rebuild.sh."
            statusView = rowLabel("Needs dotfiles change")
        case .pamNotConfigured:
            desc += " Not available on this Mac - /etc/pam.d/sudo doesn't include sudo_local."
            statusView = rowLabel("Unavailable")
        case .checkFailed(let reason):
            desc += " Could not check status: \(reason)."
            statusView = rowLabel("Unknown")
        }

        // A manual recheck for this one row: the automatic check runs once
        // per app launch (`hasCheckedSudoTouchIDOnce`), so a fix made outside
        // the app - editing dotfiles, running `rebuild.sh` in another
        // terminal - would otherwise leave this row stale until a relaunch.
        // Hidden while a check is in flight, since re-triggering one
        // mid-check would only race itself.
        let trailing: NSView
        if sudoTouchIDStatus == .checking {
            trailing = statusView
        } else {
            let refreshButton = HelmButton(symbol: "arrow.clockwise", variant: .quiet,
                                           target: self, action: #selector(recheckSudoTouchIDClicked))
            refreshButton.toolTip = "Recheck Touch ID for sudo status"
            let combined = NSStackView(views: [statusView, refreshButton])
            combined.orientation = .horizontal
            combined.alignment = .centerY
            combined.spacing = HelmMetrics.s1 + 2
            trailing = combined
        }
        let row = SettingsRow(title: "Touch ID for sudo", description: desc, control: trailing)
        row.applyTheme(theme)
        return row
    }

    @objc private func recheckSudoTouchIDClicked() { checkSudoTouchID() }

    private func checkSudoTouchID() {
        sudoTouchIDStatus = .checking
        rebuildSecuritySection()
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let status = SudoTouchIDSource.checkStatus()
            DispatchQueue.main.async {
                guard let self else { return }
                self.sudoTouchIDStatus = status
                self.rebuildSecuritySection()
            }
        }
    }

    @objc private func enableSudoTouchIDClicked() {
        guard !isHardeningSudo, let onRunCommandTracked else {
            onRunCommand?("av harden sudo", "sudo av harden sudo")
            return
        }
        isHardeningSudo = true
        rebuildSecuritySection()
        onRunCommandTracked("av harden sudo", "sudo av harden sudo") { [weak self] _ in
            guard let self else { return }
            self.isHardeningSudo = false
            self.checkSudoTouchID()
        }
    }

    /// The reverse of `enableSudoTouchIDClicked`, and deliberately its twin:
    /// the same tracked Console tab (so macOS's own `sudo` prompt
    /// authenticates it), the same in-flight flag, and the same re-check on
    /// exit - which is what flips the row back with no second code path
    /// deciding that.
    @objc private func disableSudoTouchIDClicked() {
        let command = SudoTouchIDSource.disableCommand()
        guard !isDisablingSudo, let onRunCommandTracked else {
            onRunCommand?("Disable Touch ID", command)
            return
        }
        isDisablingSudo = true
        rebuildSecuritySection()
        onRunCommandTracked("Disable Touch ID", command) { [weak self] _ in
            guard let self else { return }
            self.isDisablingSudo = false
            self.checkSudoTouchID()
        }
    }

    @objc private func openVault() {
        onNavigate?(.poneglyph)
    }

    /// "1 hour", "5 minutes", "30 seconds" - a threshold a captain can read.
    ///
    /// Static and pure so a suite can assert the rounding without mounting
    /// the page.
    static func durationText(_ seconds: TimeInterval) -> String {
        let whole = Int(seconds.rounded())
        guard whole > 0 else { return "never" }
        if whole % 3600 == 0 {
            let hours = whole / 3600
            return "\(hours) hour\(hours == 1 ? "" : "s")"
        }
        if whole % 60 == 0 {
            let minutes = whole / 60
            return "\(minutes) minute\(minutes == 1 ? "" : "s")"
        }
        return "\(whole) second\(whole == 1 ? "" : "s")"
    }

    // MARK: - Backup & Restore

    private var backupMeasurements: [BackupStoreSection: (files: Int, bytes: Int, unreadable: Bool)] = [:]
    private var backupVaultMeasurement: (exists: Bool, credentials: Int, bytes: Int)?
    private var isMeasuringBackup = false
    /// FR5-B-03: the two folders that live on this Mac only and are in no
    /// backup - saved article text, and voice memo recordings.
    private var localOnlyMeasurement: (articles: (files: Int, bytes: Int, unreadable: Bool),
                                       memos: (files: Int, bytes: Int, unreadable: Bool))?

    /// Export/Import share one implementation (`BackupUI.swift`) with the
    /// Bootstrap page's "Restore Grand Line config" step - this page holds no
    /// logic of its own, only the two buttons and an honest inventory of what
    /// they would move.
    ///
    /// F24 turned that inventory from one counts line into a real per-store
    /// list, for the reason the reference's own note gives: a one-file move
    /// is only trustworthy if you can see what it leaves behind. So the two
    /// deliberate exclusions are rows on the list rather than an omission.
    private func buildBackupSections() -> [SettingsSection] {
        let exportButton = HelmButton(title: "Export\u{2026}", variant: .primary,
                                      target: self, action: #selector(exportBackupClicked))
        let importButton = HelmButton(title: "Import\u{2026}", variant: .secondary,
                                      target: self, action: #selector(importBackupClicked))
        let buttonRow = NSStackView(views: [importButton, exportButton])
        buttonRow.orientation = .horizontal
        buttonRow.spacing = HelmMetrics.s2

        let summary = SettingsRow(title: "Currently saved",
                                  description: "Measuring\u{2026}",
                                  control: buttonRow)
        backupSummaryRow = summary

        backupContentsStack.orientation = .vertical
        backupContentsStack.alignment = .leading
        backupContentsStack.spacing = 0
        backupContentsStack.translatesAutoresizingMaskIntoConstraints = false

        let contentsGroup = SettingsGroup(custom: backupContentsStack, insets: NSEdgeInsets())
        backupExportButton = exportButton
        backupImportButton = importButton

        let sections = [
            SettingsSection(group: SettingsGroup(rows: [summary])),
            SettingsSection(heading: "What's in a backup", group: contentsGroup,
                            foot: "Private SSH key material never leaves the Keychain; only the metadata that points to it is exported. A restore is a merge with a preview, never a silent overwrite - nothing on this Mac is deleted by one."),
        ]
        // Set-2: the inventory is the split card's half, Export and Import
        // are its pills, and "Currently saved" is its panel.
        splitPlans[.backup] = SplitPlan(detail: (backupContentsStack, "What's in a backup"), dropSections: sections)
        return sections
    }

    private func refreshBackupStatus() {
        let hosts = hostStore.hosts.count
        let snippets = snippetStore.snippets.count
        backupSummaryRow?.descriptionLabel?.stringValue =
            "\(hosts) host\(hosts == 1 ? "" : "s"), \(snippets) snippet\(snippets == 1 ? "" : "s"), "
            + "and everything listed below."
        rebuildBackupContents()
        measureBackupContents()
        refreshSplitCard(.backup)
    }

    /// Walks the store roots for a file count and a size, off the main
    /// thread.
    ///
    /// Metadata only (`BackupFileArchiveBuilder.measure`), so this is a
    /// stat-per-file rather than a read - but a notebook is up to 2000 files
    /// and this runs on every visit to Settings, and "cheap enough" is
    /// exactly the reasoning behind the main-thread `gh auth token` call that
    /// used to beachball the Export button (GL-12).
    private func measureBackupContents() {
        guard !isMeasuringBackup, let roots = GrandLineServices.shared.backupRoots else { return }
        isMeasuringBackup = true
        DispatchQueue.global(qos: .utility).async { [weak self] in
            var measured: [BackupStoreSection: (files: Int, bytes: Int, unreadable: Bool)] = [:]
            for section in BackupStoreSection.allCases {
                measured[section] = BackupFileArchiveBuilder.measure(root: roots.root(for: section))
            }
            // The vault is one file, and the count comes out of its plaintext
            // envelope - nothing here unlocks or decrypts anything.
            let vaultArchive = BackupVaultArchive.build(vaultFileURL: roots.vaultFile)
            let vault = (exists: vaultArchive != nil,
                         credentials: vaultArchive?.credentialCount ?? 0,
                         bytes: vaultArchive?.sealedData?.count ?? 0)
            let localOnly = (articles: BackupFileArchiveBuilder.measure(root: ReaderArticleStore().directory),
                             memos: BackupFileArchiveBuilder.measure(root: VoiceMemoFiles.directory()))
            DispatchQueue.main.async {
                guard let self else { return }
                self.isMeasuringBackup = false
                self.backupMeasurements = measured
                self.backupVaultMeasurement = vault
                self.localOnlyMeasurement = localOnly
                self.rebuildBackupContents()
            }
        }
    }

    private func rebuildBackupContents() {
        for view in backupContentsStack.arrangedSubviews {
            backupContentsStack.removeArrangedSubview(view)
            view.removeFromSuperview()
        }

        var rows: [SettingsRow] = []
        rows.append(SettingsRow(
            title: "Hosts, SSH keys, jump hosts",
            description: "\(hostStore.hosts.count) host(s) and the metadata for the keys they reference. Private key material never leaves the Keychain.",
            control: statusColumn(pillView(text: "Included", tint: .good, style: .dotWord))))
        rows.append(SettingsRow(
            title: "Command snippets & dictation",
            description: "\(snippetStore.snippets.count) snippet(s), the dictation vocabulary and shortcut, and the preferences on these pages.",
            control: statusColumn(pillView(text: "Included", tint: .good, style: .dotWord))))

        for section in BackupStoreSection.allCases {
            rows.append(SettingsRow(title: section.title,
                                    description: "\(section.detail). \(backupMeasurementText(for: section))",
                                    control: statusColumn(pillView(text: "Included", tint: .good, style: .dotWord))))
        }

        rows.append(SettingsRow(
            title: "Poneglyph vault",
            description: backupVaultText(),
            // Amber, not green: "sealed" is a real caveat (the master
            // password does not travel with it), and painting it the same as
            // the rest would say there is nothing to know.
            control: statusColumn(pillView(text: "Sealed", tint: .warn))))

        rows.append(SettingsRow(
            title: Self.localOnlyStorageTitle,
            description: localOnlyStorageText(),
            control: statusColumn(rowLabel("Excluded"))))

        rows.append(SettingsRow(
            title: "Terminal scrollback & session state",
            description: "Deliberately left out. Scrollback is machine-specific, and what was on a terminal is not configuration - a restore should not reopen someone else's session.",
            // A muted label rather than a pill, deliberately. Every pill here
            // goes through `HelmContrast.tintedSurface`, and AGENTS.md's
            // colour rules are explicit that washing a no-identity ink hue
            // that way produces a near-black chip - the heaviest thing on the
            // page would then be the one row that is *not* in the bundle.
            control: statusColumn(rowLabel("Excluded"))))

        // The separators belong to the group, and this stack is the group's
        // whole body - so they are drawn here rather than by `SettingsGroup`,
        // which never saw these rows.
        for (index, row) in rows.enumerated() {
            if index > 0 { backupContentsStack.addArrangedSubview(hairline(inset: row.separatorInset)) }
            backupContentsStack.addArrangedSubview(row)
            row.widthAnchor.constraint(equalTo: backupContentsStack.widthAnchor).isActive = true
            row.applyTheme(theme)
        }
        backupRows = rows
        lastPageWidth = 0
        pageWidthMayHaveChanged()
    }

    /// The rows inside `backupContentsStack`, which `SettingsGroup` does not
    /// own - kept so a re-theme and a re-wrap can still reach them.
    private var backupRows: [SettingsRow] = []
    private var hairlines: [NSView] = []

    private func hairline(inset: CGFloat) -> NSView {
        let host = NSView()
        host.translatesAutoresizingMaskIntoConstraints = false
        let line = NSView()
        line.wantsLayer = true
        line.translatesAutoresizingMaskIntoConstraints = false
        host.addSubview(line)
        NSLayoutConstraint.activate([
            host.heightAnchor.constraint(equalToConstant: 1),
            line.leadingAnchor.constraint(equalTo: host.leadingAnchor, constant: inset),
            line.trailingAnchor.constraint(equalTo: host.trailingAnchor),
            line.topAnchor.constraint(equalTo: host.topAnchor),
            line.bottomAnchor.constraint(equalTo: host.bottomAnchor),
        ])
        hairlines.append(line)
        return host
    }

    /// `nil` measurement reads as "Measuring…"; an unreadable root says so
    /// (GL-21 - "could not be enumerated" is not "empty"); everything else is
    /// the real count.
    private func backupMeasurementText(for section: BackupStoreSection) -> String {
        guard GrandLineServices.shared.backupRoots != nil else {
            return "Not available until the app has finished starting up."
        }
        guard let measurement = backupMeasurements[section] else { return "Measuring\u{2026}" }
        if measurement.unreadable { return "\u{26A0} This folder could not be read, so its size is unknown." }
        if measurement.files == 0 { return "Nothing here yet." }
        return "\(measurement.files) file(s), \(SettingsController.byteText(measurement.bytes))."
    }

    static let localOnlyStorageTitle = "Saved articles & voice memos"

    /// FR5-B-03: what the two this-Mac-only folders hold, so their size is
    /// never a surprise.
    private func localOnlyStorageText() -> String {
        guard let local = localOnlyMeasurement else { return "Measuring\u{2026}" }
        func part(_ m: (files: Int, bytes: Int, unreadable: Bool), _ what: String) -> String {
            if m.unreadable { return "\(what): \u{26A0} the folder could not be read" }
            if m.files == 0 { return "\(what): none" }
            return "\(what): \(m.files) file(s), \(SettingsController.byteText(m.bytes))"
        }
        return "Kept on this Mac only. \(part(local.articles, "Reader-mode article text and highlights")). "
            + "\(part(local.memos, "Voice memo recordings")). Each goes when its link or memo page is deleted."
    }

    private func backupVaultText() -> String {
        guard GrandLineServices.shared.backupRoots != nil else {
            return "Not available until the app has finished starting up."
        }
        guard let vault = backupVaultMeasurement else { return "Measuring\u{2026}" }
        guard vault.exists else { return "No vault on this Mac yet." }
        let count = vault.credentials < 0 ? "an unknown number of credentials" : "\(vault.credentials) credential(s)"
        return "\(count), \(SettingsController.byteText(vault.bytes)). Carried still encrypted - never re-wrapped, never readable by the export. "
            + "Restoring it needs the master password it had on the machine it came from; Touch ID does not travel."
    }

    static func byteText(_ bytes: Int) -> String {
        let formatter = ByteCountFormatter()
        formatter.allowedUnits = [.useKB, .useMB, .useGB]
        formatter.countStyle = .file
        return formatter.string(fromByteCount: Int64(bytes))
    }

    @objc private func backupExportDidChange() {
        refreshSplitCard(.backup)
    }

    @objc private func exportBackupClicked() {
        BackupUI.exportFlow(from: self, hostStore: hostStore, keyStore: keyStore,
                            snippetStore: snippetStore, dictationStore: dictationStore)
    }

    @objc private func importBackupClicked() {
        BackupUI.importFlow(from: self, hostStore: hostStore, keyStore: keyStore,
                            snippetStore: snippetStore, dictationStore: dictationStore) { [weak self] in
            self?.refreshFromSettings()
        }
    }

    // MARK: - Split cards (Set-2)

    /// What one page's split card takes from the page as it was built.
    ///
    /// The rows are the page's own: they leave their sections and the card
    /// holds them, with their actions, their dimming and their place in
    /// `refreshFromSettings`. A section left with no rows leaves the page, and
    /// its foot follows the card as a note unless the panel says it.
    private struct SplitPlan {
        var rows: [SettingsRow] = []
        /// A view of the page's own in the card's half instead of rows,
        /// under a small title - Backup's inventory.
        var detail: (view: NSView, title: String)?
        /// Sections that leave the page whatever rows they hold.
        var dropSections: [SettingsSection] = []
        var keepsFeet = true
    }

    /// Give every page its split card, once, when the sidebar layout first
    /// shows this page. Every page and control was built by `loadView`, so
    /// this moves them; it builds no second copy of anything.
    private func buildSplitCards() {
        // Shortcuts' card holds the bar that sat over its list.
        let bar = shortcutsPage.takeBarControls()
        // A field in a row's control column keeps its own width, so it is
        // given one (a small fixed width, nowhere near a window floor).
        bar.search.widthAnchor.constraint(equalToConstant: Self.shortcutsSearchWidth).isActive = true
        splitPlans[.shortcuts] = SplitPlan(rows: [
            SettingsRow(title: "Find a shortcut", description: "By what it does, where it works or its keys.",
                        control: bar.search),
            SettingsRow(title: "Show", description: "Every shortcut, the ones you changed, or the ones that clash.",
                        control: bar.filter),
        ])
        shortcutsRestoreAll = bar.restoreAll
        shortcutsPage.onReload = { [weak self] in self?.refreshSplitCard(.shortcuts) }

        for category in Category.allCases {
            guard let page = pages[category] else { continue }
            let plan = splitPlans[category] ?? SplitPlan()
            var notes: [String] = []
            var kept: [SettingsSection] = []
            for section in category == .shortcuts ? [] : page.sections {
                let taken = section.group.rows.filter { row in plan.rows.contains { $0 === row } }
                if !taken.isEmpty { section.group.removeRows(taken) }
                section.removeFromSuperview()
                let leaves = plan.dropSections.contains { $0 === section }
                    || (!taken.isEmpty && section.group.rows.isEmpty)
                guard leaves else {
                    kept.append(section)
                    continue
                }
                if plan.keepsFeet, let foot = section.footLabel?.stringValue, !foot.isEmpty { notes.append(foot) }
            }
            let kicker = SettingsHeroWords.kicker(category.title)
            let split = plan.detail.map {
                SettingsHeroSplitView(symbol: category.symbol, kicker: kicker, detail: $0.view, title: $0.title,
                                      notes: notes)
            } ?? SettingsHeroSplitView(symbol: category.symbol, kicker: kicker, rows: plan.rows, notes: notes)
            page.container.removeFromSuperview()
            if category == .shortcuts {
                shortcutsPage.view.removeFromSuperview()
                pages[category] = Page(category: category,
                                       container: Self.singleColumn(views: [split, shortcutsPage.view]),
                                       hero: page.hero, sections: [],
                                       liveSections: { [weak self] in self?.shortcutsPage.sections ?? [] },
                                       split: split)
            } else {
                pages[category] = Page(category: category, container: Self.singleColumn(views: [split] + kept),
                                       hero: page.hero, sections: kept, split: split)
            }
        }
        mountedCategory = nil
        mountPage(selectedCategory)
        refreshSplitCards()
    }

    /// The search field's width on Shortcuts' card.
    static let shortcutsSearchWidth: CGFloat = 240

    private func refreshSplitCards() {
        for category in Category.allCases { refreshSplitCard(category) }
    }

    /// Put `category`'s words on its panel, from what the page holds now.
    private func refreshSplitCard(_ category: Category) {
        guard let split = pages[category]?.split else { return }
        let settings = AppSettings.shared
        switch category {
        case .appearance:
            let current = ThemeManager.shared.theme
            let words = SettingsHeroWords.appearance(
                themeName: current.name, isDark: current.mode == .dark, followsSystem: settings.followSystemAppearance,
                density: settings.density, profile: WorkspaceProfile.matching(settings.hiddenModules),
                terminal: terminalPaintNote)
            split.configure(words, pills: settings.followSystemAppearance ? [] : [matchMacOSPill],
                            preview: themePreview(current), theme: theme)
        case .terminal:
            let cwd = settings.defaultShellCwd.map { ($0 as NSString).abbreviatingWithTildeInPath }
            split.configure(SettingsHeroWords.terminal(
                scheme: ThemeManager.shared.terminalScheme.name, fontSize: Int(settings.fontSize),
                scrollbackRows: TerminalScrollback.shared.rows, workingDirectory: cwd,
                reconnects: settings.autoReconnect, trimsBackground: TerminalScrollback.shared.trimsBackgroundTabs,
                backgroundRows: ConsoleController.backgroundScrollbackLines), pills: [], theme: theme)
        case .shortcuts:
            let rows = shortcutsPage.rows
            split.configure(SettingsHeroWords.shortcuts(total: rows.count, changed: rows.filter(\.isChanged).count,
                                                        conflicts: rows.filter { !$0.conflicts.isEmpty }.count),
                            pills: [shortcutsRestoreAll].compactMap { $0 }, theme: theme)
        case .capture:
            split.configure(SettingsHeroWords.capture(
                chord: settings.quickCaptureShortcut.displayString,
                accessibilityGranted: quickCaptureAccessibilityTrusted?() ?? AXIsProcessTrusted(),
                clipboardHistory: settings.clipboardHistoryEnabled),
                            pills: [resetCaptureShortcutButton].compactMap { $0 }, theme: theme)
        case .menuBar:
            split.configure(SettingsHeroWords.menuBar(
                compactMode: settings.compactModeEnabled, hidesDockIcon: settings.compactModeHidesDockIcon,
                separateIcons: settings.menuBarSeparateItems, globalChord: CompactModeHotkey.displayChord),
                            pills: [], theme: theme)
        case .briefings:
            split.configure(SettingsHeroWords.briefings(enabled: settings.morningBriefingEnabled,
                                                        place: PlaceName.of(.overview)),
                            pills: [openOverviewPill], theme: theme)
        case .intents:
            split.configure(SettingsHeroWords.intents(titles: GrandLineIntentCatalog.entries.map(\.title),
                                                      registration: Self.intentRegistration(),
                                                      statusText: Self.intentRegistrationStatusText()),
                            pills: [], theme: theme)
        case .security:
            let (idle, session) = AppLockController.configuredThresholds()
            split.configure(SettingsHeroWords.security(
                lockEnabled: settings.appLockEnabled != false, idle: Self.durationText(idle),
                session: Self.durationText(session), sudo: sudoTouchIDStatus, vaultPlace: PlaceName.of(.poneglyph)),
                            pills: [], theme: theme)
        case .backup:
            split.configure(SettingsHeroWords.backup(lastExport: settings.lastBackupExport,
                                                     hosts: hostStore.hosts.count,
                                                     snippets: snippetStore.snippets.count),
                            pills: [backupExportButton, backupImportButton].compactMap { $0 }, theme: theme)
        }
    }

    /// Appearance's preview: the showing family's two registers.
    private func themePreview(_ current: HelmTheme) -> SettingsThemePreviewTile.Content? {
        guard let family = current.app?.family else { return nil }
        let light = family.register(.light), dark = family.register(.dark)
        return SettingsThemePreviewTile.Content(
            light: light, dark: dark, showingDark: current.mode == .dark,
            caption: SettingsThemeCard.pairCaption(light: light.name, dark: dark.name),
            spoken: "\(family.title): \(current.name) is showing")
    }

    @objc private func matchMacOSTapped() {
        appearanceModeChosen(.auto)
    }

    @objc private func openOverviewTapped() {
        onNavigate?(.overview)
    }

    // MARK: - Small shared pieces

    /// §6.7: the app's one chip. `ToolRowLayout.pill` corrects the label
    /// against whichever surface the chip lands on and makes it a capsule
    /// under Daylight.
    /// UI-32 / UI-43: the kit's status pill - a dot and a word for a state
    /// that is the default ("On", "Included"), a pill for one that is not.
    private func pillView(text: String, tint: HelmTint, style: HelmStatusPill.Style = .pill) -> NSView {
        let pill = HelmStatusPill(style: style)
        pill.configure(text: text, tint: tint, theme: theme)
        return pill
    }

    /// The reference's `.status-col { width: 92px }`: a fixed-width,
    /// right-aligned column for a row whose trailing content is a *status*
    /// rather than a control.
    ///
    /// Without it the Backup page's one excluded row lands its plain
    /// "Excluded" label at a different x from the seven pills above it,
    /// because a label is narrower than a chip - visible in a real render.
    ///
    /// A required fixed width is safe at this size specifically: gotcha (13)
    /// is about a content constraint becoming a *floor* on the window, and 84
    /// is two orders of magnitude under the 680 this page's own column is
    /// already capped at.
    private func statusColumn(_ view: NSView) -> NSView {
        let host = NSView()
        host.translatesAutoresizingMaskIntoConstraints = false
        view.translatesAutoresizingMaskIntoConstraints = false
        host.addSubview(view)
        NSLayoutConstraint.activate([
            host.widthAnchor.constraint(equalToConstant: 84),
            view.trailingAnchor.constraint(equalTo: host.trailingAnchor),
            view.leadingAnchor.constraint(greaterThanOrEqualTo: host.leadingAnchor),
            view.topAnchor.constraint(equalTo: host.topAnchor),
            view.bottomAnchor.constraint(equalTo: host.bottomAnchor),
        ])
        return host
    }

    // MARK: - Lock thresholds and relaunch (R2-UX-08)

    /// A threshold row's description, and the one case it is not the
    /// captain's to change: an `FM_APP_LOCK_*` override for this run.
    static func thresholdDescription(_ base: String, overrideKey: String,
                                     environment: [String: String] = ProcessInfo.processInfo.environment) -> String {
        guard AppLockController.environmentOverride(overrideKey, in: environment) != nil else { return base }
        return base + " Set by \(overrideKey) for this run."
    }

    /// Fill `popUp` with `choices`, select `value`, and wire it. A value the
    /// list does not hold (an environment override) is listed too, so the
    /// control never claims a choice that is not in force.
    private func configureThresholdPopUp(_ popUp: HelmPopUpButton, choices: [TimeInterval], value: TimeInterval,
                                         overrideKey: String, label: String) -> HelmPopUpButton {
        popUp.removeAllItems()
        var values = choices
        if !values.contains(value) { values.append(value); values.sort() }
        for seconds in values {
            popUp.addItem(withTitle: Self.durationText(seconds))
            popUp.lastItem?.representedObject = seconds
        }
        if let index = values.firstIndex(of: value) { popUp.selectItem(at: index) }
        popUp.target = self
        popUp.action = #selector(lockThresholdPicked(_:))
        popUp.isEnabled = AppLockController.environmentOverride(overrideKey) == nil
        popUp.setAccessibilityLabel(label)
        return popUp
    }

    @objc private func lockThresholdPicked(_ sender: NSPopUpButton) {
        guard let seconds = sender.selectedItem?.representedObject as? TimeInterval else { return }
        if sender === lockIdlePopUp {
            AppSettings.shared.appLockIdleSeconds = seconds
        } else if sender === lockSessionPopUp {
            AppSettings.shared.appLockSessionSeconds = seconds
        }
        refreshSplitCard(.security)
    }

    private func makeRelaunchButton() -> HelmButton {
        let button = HelmButton(title: "Relaunch Grand Line", variant: .secondary, symbol: "arrow.clockwise",
                                target: self, action: #selector(relaunchTapped))
        button.isHidden = true
        return button
    }

    /// A row's own control with its relaunch button after it.
    private static func controlWithRelaunch(_ control: NSView, _ relaunch: HelmButton) -> NSStackView {
        let stack = NSStackView(views: [control, relaunch])
        stack.orientation = .horizontal
        stack.alignment = .centerY
        stack.spacing = HelmMetrics.s2
        stack.translatesAutoresizingMaskIntoConstraints = false
        return stack
    }

    /// Show each relaunch button while its row has a change waiting.
    private func refreshRelaunchButtons() {
        textSizeRelaunchButton.isHidden = abs(ChromeTextScale.shared.scale - ChromeTextScale.shared.launchScale) < 0.001
        for button in [textSizeRelaunchButton] {
            button.isEnabled = AppRelaunch.canRelaunch
            button.toolTip = AppRelaunch.canRelaunch ? "Quit and open Grand Line again"
                : "This copy is not an app bundle, so it cannot reopen itself. Quit and start it again."
        }
    }

    @objc private func relaunchTapped() {
        AppRelaunch.perform()
    }

    private func rowLabel(_ text: String) -> NSTextField {
        let label = NSTextField(labelWithString: text)
        label.font = HelmType.caption()
        muted(label)
        return label
    }

    // MARK: - Actions

    @objc private func uiScaleClicked(_ sender: NSButton) {
        guard ChromeTextScale.steps.indices.contains(sender.tag) else { return }
        ChromeTextScale.shared.setScale(ChromeTextScale.steps[sender.tag].scale)
        refreshFromSettings()
    }

    @objc private func fontPresetClicked(_ sender: NSButton) {
        let target = CGFloat(sender.tag)
        onFontSizeStep?(target - AppSettings.shared.fontSize)
        refreshFromSettings()
    }

    /// R2-UX-01: the lock is turned on only once the password it would ask
    /// for is confirmed to exist - a lock with no password is a window
    /// nobody can open on the next launch. The check is `av list`, which may
    /// raise Automic Vault's approval prompt, and that is right here: the
    /// captain just asked for it. Turning it off asks first, because it
    /// removes a protection.
    private func appLockToggled() {
        if appLockSwitch.isOn {
            guard !appLockCheckInFlight else { return }
            appLockCheckInFlight = true
            let check = Self.appPasswordCheck
            DispatchQueue.global(qos: .userInitiated).async { [weak self] in
                let availability = check()
                DispatchQueue.main.async {
                    guard let self else { return }
                    self.appLockCheckInFlight = false
                    self.applyAppLockCheck(availability)
                }
            }
        } else {
            let confirmed = HelmConfirm.confirm(
                title: "Turn off the app lock?",
                body: "Grand Line will open without asking for its password, and it will no longer lock when you are idle.",
                confirmTitle: "Turn Off", destructive: true, symbol: "lock.open", hue: .violet)
            if confirmed {
                AppSettings.shared.appLockEnabled = false
            } else {
                appLockSwitch.isOn = true
            }
            refreshSplitCard(.security)
        }
    }

    private func applyAppLockCheck(_ availability: VaultSource.AppPasswordAvailability) {
        guard availability == .configured else {
            appLockSwitch.isOn = false
            let reason: String
            switch availability {
            case .notConfigured:
                reason = "Save a password first: run \u{201c}\(VaultSource.appPasswordSetupCommand)\u{201d} in a terminal, then turn the lock on."
            case .avUnavailable:
                reason = "The app lock keeps its password in Automic Vault, which is not installed on this Mac."
            default:
                reason = "Automic Vault did not answer, so the password could not be checked. Try again in a moment."
            }
            Feedback.report(reason, kind: .warning, persistence: .transient, in: view)
            return
        }
        AppSettings.shared.appLockEnabled = true
        refreshSplitCard(.security)
        Feedback.report("The app lock is on.", kind: .done, persistence: .transient, in: view)
    }

    /// The check behind turning the lock on. A seam for the suites, which
    /// must never run `av`.
    static var appPasswordCheck: () -> VaultSource.AppPasswordAvailability = { VaultSource.checkAppPasswordConfigured() }

    @objc private func autoReconnectToggled() {
        AppSettings.shared.autoReconnect = autoReconnectSwitch.isOn
        refreshSplitCard(.terminal)
    }

    @objc private func notifyToggled() {
        let on = notifySwitch.isOn
        AppSettings.shared.notifyOnNeedsDecision = on
        FleetNotifier.shared.setEnabled(on)
    }

    // MARK: - Shared field plumbing

    /// Placeholder and chrome are `HelmTextField`'s own - this only wires the
    /// value back to `AppSettings`, and wires all three of `target`, `action`
    /// and `delegate` (gotcha (19)).
    private func configure(_ field: NSTextField) {
        field.target = self
        field.action = #selector(textFieldChanged(_:))
        field.delegate = self
    }

    @objc private func textFieldChanged(_ sender: NSTextField) {
        let value = sender.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        switch sender {
        case shellCwdField:
            AppSettings.shared.defaultShellCwd = value.isEmpty ? nil : value
            refreshSplitCard(.terminal)
        case scrollbackField:
            commitScrollbackField()
        default:
            break
        }
    }

    // MARK: - Sync

    private func refreshFromSettings() {
        guard isViewLoaded else { return }
        shellCwdField.stringValue = AppSettings.shared.defaultShellCwd ?? ""
        for (index, step) in ChromeTextScale.steps.enumerated() {
            uiScaleButtons[index]?.variant =
                abs(ChromeTextScale.shared.scale - step.scale) < 0.001 ? .primary : .secondary
        }
        for size in [12, 13, 14, 16] {
            fontPresetButtons[size]?.variant =
                Int(AppSettings.shared.fontSize) == size ? .primary : .secondary
        }
        autoReconnectSwitch.isOn = AppSettings.shared.autoReconnect
        showScrollback(TerminalScrollback.shared.rows)
        trimBackgroundSwitch.isOn = TerminalScrollback.shared.trimsBackgroundTabs
        refreshRelaunchButtons()
        if !appLockCheckInFlight { appLockSwitch.isOn = AppSettings.shared.appLockEnabled != false }
        refreshModuleSwitches()
        notifySwitch.isOn = AppSettings.shared.notifyOnNeedsDecision
        morningBriefingSwitch.isOn = AppSettings.shared.morningBriefingEnabled
        compactModeSwitch.isOn = AppSettings.shared.compactModeEnabled
        compactDockSwitch.isOn = AppSettings.shared.compactModeHidesDockIcon
        compactBadgeSwitch.isOn = AppSettings.shared.compactModeBadgesOverdueCount
        separateMenuBarItemsSwitch.isOn = AppSettings.shared.menuBarSeparateItems
        appearanceModeTabs?.select(currentAppearanceMode.rawValue)
        terminalColors.refresh()
        refreshCaptureControls()
        shortcutsPage.reload()
        keywordHighlighting.refresh()
        syncDependentRows()

        rebuildAppearanceGrid()
        rebuildSecuritySection()
        refreshBackupStatus()
        refreshSplitCards()
        refreshToolbar()
        applyTheme()
    }

    /// The repaint-only half of `refreshFromSettings` (GL-24). Re-reads
    /// nothing off disk, shells out to nothing, and rebuilds only what
    /// genuinely carries theme-derived colour it cannot re-derive itself -
    /// the theme grid's own cards, which draw every palette.
    private func repaintForTheme() {
        guard isViewLoaded else { return }
        rebuildAppearanceGrid()
        // Set-2: the panels' colour is the theme's (amber is the theme's own
        // amber), and Appearance's says which theme is showing. Words from
        // what is already held - nothing is fetched.
        refreshSplitCards()
        applyTheme()
    }

    private func applyTheme() {
        let muted = HelmTheme.mutedInk(theme)
        let ink = HelmTheme.nsColor(theme.chromeInkHex)
        let line = HelmTheme.nsColor(theme.chromeLineHex)

        // The band and its edge. `sidePanelFill` is derived from the page
        // ground rather than blended out of the card, because
        // `chromeBackgroundHex == backgroundHex` in several palettes and a
        // card/ground blend is the ground in those - see that method's own
        // note. Fill only: nothing here is drawn as text.
        sidebarPanel.layer?.backgroundColor = HelmTheme.sidePanelFill(theme).cgColor
        sidebarEdge.layer?.backgroundColor = HelmTheme.sidePanelEdge(theme).cgColor

        sidebar.applyTheme(theme)
        searchField.applyTheme(theme)
        identityAvatar.layer?.cornerRadius = HelmMetrics.tileBase / 2
        identityAvatar.layer?.backgroundColor = HelmTheme.nsColor(theme.accentHex).cgColor
        identityInitial.textColor = HelmContrast.legibleOn(fill: HelmTheme.nsColor(theme.accentHex),
                                                   preferring: .white)
        identityName.textColor = ink

        for page in pages.values {
            page.hero.applyTheme(theme)
            page.split?.applyTheme(theme)
            for section in page.sections { section.applyTheme(theme) }
        }
        for row in backupRows { row.applyTheme(theme) }
        sudoRowHost?.applyTheme(theme)
        lidClosedPill.configure(text: "On", tint: .warn, theme: theme)
        // Not in `mutedLabels`: the stack detaches it while hidden, and that
        // list drops a label whose superview is gone.
        lidClosedStatusLabel.textColor = muted
        metalToolchainStatusLabel.textColor = muted
        shortcutsPage.applyTheme(theme)
        for card in themeCards { card.applyTheme(theme) }
        appearanceModeTabs?.select(currentAppearanceMode.rawValue)
        terminalColors.applyTheme(theme)
        // Every recorder on this page - Capture's here, and the Shortcuts
        // page's through `shortcutsPage.applyTheme` above. A
        // `KeyChordRecorderView` paints its own fill, border and ink from the
        // theme and renders as an unfilled rectangle with default ink until
        // this runs. Missed once while Capture's page was being added, and
        // nothing failed: the control worked perfectly and looked wrong.
        captureShortcutRecorder?.applyTheme(theme)
        for toggle in [autoReconnectSwitch, trimBackgroundSwitch, appLockSwitch, notifySwitch, morningBriefingSwitch,
                       compactModeSwitch, compactDockSwitch, compactBadgeSwitch, separateMenuBarItemsSwitch,
                       clipboardHistorySwitch, lidClosedSwitch, metalToolchainSwitch] + moduleSwitches.map(\.toggle) {
            toggle.applyTheme(theme)
        }
        profileTabs?.applyTheme(theme)
        appearanceModeTabs?.applyTheme(theme)
        keywordHighlighting.applyTheme(theme)
        // The two popups are not in that loop: `HelmPopUpButton` observes the
        // theme itself, so a second push from here would be a duplicate.

        // Labels this file created outside a `SettingsRow` - every muted
        // caption on the page. Sections that rebuild rather than re-theme
        // register a fresh one each time, so the ones whose view is gone are
        // dropped; `muted(_:)` tints at creation too, so anything dropped
        // early is still correct.
        mutedLabels.removeAll { $0.superview == nil && $0 !== noMatchLabel }
        for label in mutedLabels { label.textColor = muted }

        for hairlineView in hairlines {
            hairlineView.layer?.backgroundColor = (theme.isDaylight
                ? HelmTheme.nsColor(theme.daylightTokens.hairRow)
                : line.withAlphaComponent(0.5)).cgColor
        }
    }

    // MARK: - Self-test hooks (GL-27)

    #if FM_SELFTESTS
    /// The left navigation column, so a suite can read its selection and
    /// drive a real row press rather than only calling `select(_:)`.
    var debugSidebar: HelmPageSidebar { sidebar }
    /// The toned band behind the nav column and the hairline closing it, so a
    /// suite can find where to sample a real render rather than guessing at
    /// the page's own geometry.
    var debugSidebarPanel: NSView { sidebarPanel }
    /// The detail column's own content stack, in the page root's coordinates -
    /// what a render probe needs in order to sample page ground that is
    /// genuinely outside every card.
    var debugPageContainerFrameInRoot: NSRect {
        pageContainer.convert(pageContainer.bounds, to: view)
    }
    /// The page header (the breadcrumb row and "Saved on this Mac"), in the
    /// page root's coordinates. Paired with `debugPageContainerFrameInRoot`
    /// this is the alignment `fm/grandline-settings-alignment-regression-fix`
    /// exists to hold: the header ends where the column it heads ends.
    var debugToolbarFrameInRoot: NSRect {
        toolbar.convert(toolbar.bounds, to: view)
    }
    var debugSidebarEdge: NSView { sidebarEdge }
    var debugKeywordHighlighting: TerminalHighlightSettingsSections { keywordHighlighting }
    var debugSearchField: HelmSearchField { searchField }
    var debugSelectedCategory: Category { selectedCategory }
    /// Which categories the sidebar currently offers, in its own order -
    /// what the search filter actually did.
    var debugVisibleCategories: [Category] {
        sidebar.debugRowIDs.compactMap { Category(rawValue: $0) }
    }
    var debugNoMatchVisible: Bool { !noMatchLabel.isHidden }
    /// Filter the page list the way typing in the field does, without a real
    /// field editor - the search *behaviour*, which is what a headless-safe
    /// half of the suite asserts.
    func debugSetSearchText(_ text: String) {
        searchField.stringValue = text
        applySearchFilter(text)
    }
    /// UXP-17: every label in the page header row, so a suite can assert the
    /// pane's name is not one of them.
    var debugToolbarTexts: [String] { toolbar.arrangedSubviews.compactMap { ($0 as? NSTextField)?.stringValue } }
    var debugFooterText: String { sidebarFooter.stringValue }
    var debugTextSizeRelaunchButton: HelmButton { textSizeRelaunchButton }
    var debugUIScaleButtons: [Int: HelmButton] { uiScaleButtons }
    var debugLockIdlePopUp: HelmPopUpButton { lockIdlePopUp }
    var debugLockSessionPopUp: HelmPopUpButton { lockSessionPopUp }
    /// R2-UX-08: whether the page's own header row (the floating bar's
    /// arrows) is drawn.
    var debugHeaderRowShown: Bool { !toolbar.isHidden }
    var debugCanGoBack: Bool { backButton.isEnabled }
    var debugCanGoForward: Bool { forwardButton.isEnabled }
    func debugGoBack() { goBack() }
    func debugGoForward() { goForward() }
    var debugHistory: [Category] { history }

    /// Every section on every page, not only the mounted one.
    var debugSections: [SettingsSection] {
        Category.allCases.flatMap { pages[$0]?.sections ?? [] }
    }
    func debugSections(in category: Category) -> [SettingsSection] { pages[category]?.sections ?? [] }
    /// Every row on every page, which is what "no setting became
    /// unreachable" is asserted against.
    var debugRows: [SettingsRow] {
        debugSections.flatMap { $0.group.rows } + backupRows
            + Category.allCases.flatMap { pages[$0]?.split?.list?.rows ?? [] }
    }
    func debugRefreshFromSettings() { refreshFromSettings() }
    /// Set-2: a page's split card, in the sidebar layout.
    func debugSplitCard(_ category: Category) -> SettingsHeroSplitView? { pages[category]?.split }
    var debugMatchMacOSPill: HelmButton { matchMacOSPill }
    var debugOpenOverviewPill: HelmButton { openOverviewPill }
    var debugBackupButtons: (export: HelmButton?, import: HelmButton?) { (backupExportButton, backupImportButton) }
    var debugResetCaptureShortcutButton: HelmButton? { resetCaptureShortcutButton }
    /// The mounted page's own view, in the order the column stacks it.
    var debugMountedPageViews: [NSView] {
        (pages[selectedCategory]?.container as? NSStackView)?.arrangedSubviews ?? []
    }
    /// How many pages actually reached the detail pane's view tree - one,
    /// always, and the other seven deliberately detached (gotcha (15)).
    var debugPagesInTree: Int {
        pages.values.filter { $0.container.isDescendant(of: pageContainer) }.count
    }

    /// Every section's own `HelmCard`, across all eight pages.
    ///
    /// The page's structural unit used to be "a card per topic" and is now
    /// "a section per idea, each holding one card of rows" - so the suites
    /// that assert reach, partitioning and one-column geometry ask for these
    /// rather than for the old card list. Exactly one card per section, so
    /// the count is the section count.
    var debugGroupCards: [HelmCard] { debugSections.map { $0.group.card } }
    func debugGroupCards(in category: Category) -> [HelmCard] {
        debugSections(in: category).map { $0.group.card }
    }
    /// The cards currently in the detail pane, in the order it stacks them.
    var debugMountedGroupCards: [HelmCard] {
        guard let page = pages[selectedCategory] else { return [] }
        return page.sections.map { $0.group.card }
    }
    /// How many of the selected page's cards actually reached the view tree.
    /// Guards the "every card exists and none of them is on screen"
    /// regression the detail-pane rebuild could reintroduce.
    var debugGroupCardsInTree: Int {
        debugMountedGroupCards.filter { $0.isDescendant(of: pageContainer) }.count
    }
    var debugMountedCategory: Category? { mountedCategory }
    /// The page's Set-2 split card, which holds the rows the split plan took
    /// out of its sections.
    func debugSplitCard(in category: Category) -> NSView? { pages[category]?.split }
    /// The rows the split card took, in its own order.
    func debugSplitRows(in category: Category) -> [SettingsRow] { pages[category]?.split?.list?.rows ?? [] }

    /// The theme grid's cards, in grid order.
    var debugThemeCards: [SettingsThemeCard] { themeCards }
    var debugPaletteGroupHeading: NSTextField? { paletteGroupHeading }
    var debugAppearanceModeTabs: HelmSegmentedTabs { appearanceModeTabs }
    var debugAppearanceNote: NSTextField { appearanceNote }
    var debugTerminalColors: TerminalColorsSettingsSections { terminalColors }
    /// One entry per grid row, giving the column count `.fillEqually`
    /// actually divided that row into - so a suite can assert the grid's
    /// density is a pure function of layout width and never of which theme
    /// happens to be selected.
    var debugAppearanceGridColumnCounts: [Int] {
        appearanceContainer.arrangedSubviews.compactMap { ($0 as? NSStackView)?.arrangedSubviews.count }
    }
    var debugThemeNameLabels: [NSTextField] {
        themeCards.map(\.nameLabel).filter { $0.window != nil || $0.superview != nil }
    }

    /// The rows that follow a given switch, so a suite can assert the
    /// reference's `data-dep` dimming against the real registry rather than
    /// re-deriving which rows ought to be in it.
    /// Every row title on `category`'s page, its split card included, read
    /// off the real views - what a captain could find on that page.
    func debugRowTitles(in category: Category) -> [String] {
        _ = view
        guard let page = pages[category] else { return [] }
        var titles: [String] = []
        func walk(_ v: NSView) {
            if let row = v as? SettingsRow { titles.append(row.titleLabel.stringValue) }
            for sub in v.subviews { walk(sub) }
        }
        walk(page.container)
        if let split = page.split { walk(split) }
        return titles
    }

    func debugDependentRows(of key: String) -> [SettingsRow] {
        guard let dependency = Dependency(rawValue: key) else { return [] }
        return dependentRows[dependency] ?? []
    }

    var debugAutoReconnectSwitch: HelmToggle { autoReconnectSwitch }
    var debugAppLockSwitch: HelmToggle { appLockSwitch }
    /// R2-UX-05: whether any category's hero draws.
    var debugAnyHeroIsShown: Bool { pages.values.contains { !$0.hero.isHidden } }
    /// R2-UX-01 (b): the sidebar's profile control and module switches.
    var debugProfileTabs: HelmSegmentedTabs? { profileTabs }
    var debugModuleSwitches: [(module: WorkspaceModule, toggle: HelmToggle)] { moduleSwitches }
    var debugNotifySwitch: HelmToggle { notifySwitch }
    var debugMorningBriefingSwitch: HelmToggle { morningBriefingSwitch }
    var debugCompactModeSwitch: HelmToggle { compactModeSwitch }
    var debugCompactDockSwitch: HelmToggle { compactDockSwitch }
    var debugCompactBadgeSwitch: HelmToggle { compactBadgeSwitch }
    var debugClipboardHistorySwitch: HelmToggle { clipboardHistorySwitch }
    /// Every toggle on the page, in page order. A suite asserts the count, so
    /// a toggle added without coming here fails by name.
    var debugToggles: [HelmToggle] {
        [terminalColors.changeSwitch, autoReconnectSwitch, trimBackgroundSwitch, appLockSwitch, notifySwitch,
         morningBriefingSwitch, compactModeSwitch, compactDockSwitch, compactBadgeSwitch,
         separateMenuBarItemsSwitch, clipboardHistorySwitch, lidClosedSwitch, metalToolchainSwitch]
    }
    var debugLidClosedSwitch: HelmToggle { lidClosedSwitch }
    var debugLidClosedRow: SettingsRow? { lidClosedRow }
    var debugLidClosedPillShown: Bool { !lidClosedPill.isHidden }
    var debugLidClosedStatusText: String? { lidClosedStatusLabel.isHidden ? nil : lidClosedStatusLabel.stringValue }
    var debugMetalToolchainSwitch: HelmToggle { metalToolchainSwitch }
    var debugMetalToolchainRow: SettingsRow? { metalToolchainRow }
    var debugMetalToolchainStatusText: String? {
        metalToolchainStatusLabel.isHidden ? nil : metalToolchainStatusLabel.stringValue
    }
    /// T4's two controls. The suite types into the real field and sends its
    /// real action, so these hand out the controls rather than a commit.
    var debugScrollbackField: HelmTextField { scrollbackField }
    var debugScrollbackRow: SettingsRow? { scrollbackRow }
    var debugTrimBackgroundSwitch: HelmToggle { trimBackgroundSwitch }
    var debugShortcutsPage: SettingsShortcutsPage { shortcutsPage }
    #endif
}

extension SettingsController: NSTextFieldDelegate {
    func controlTextDidEndEditing(_ obj: Notification) {
        guard let field = obj.object as? NSTextField else { return }
        textFieldChanged(field)
    }

    func controlTextDidChange(_ obj: Notification) {
        guard (obj.object as? NSTextField) === scrollbackField else { return }
        scrollbackFieldDidChange()
    }
}

/// A plain `NSView` used as a scroll view's document view puts y=0 at the
/// *bottom* (AppKit's default, unflipped coordinate space), so a fresh layout
/// can present as scrolled to the end. Flipping it is the standard fix - y=0
/// becomes the top, matching how the content's own constraints are written.
///
/// Not file-private: `HostEditorController`'s scroll view hits the same issue
/// and shares this type rather than keeping a second copy.
final class FlippedView: NSView {
    override var isFlipped: Bool { true }
}

extension Array {
    /// Split into fixed-size groups, last group possibly shorter. Used by
    /// `HelmResponsiveGrid` to wrap items into bounded-width rows.
    func chunked(into size: Int) -> [[Element]] {
        stride(from: 0, to: count, by: size).map { Array(self[$0..<Swift.min($0 + size, count)]) }
    }
}

/// An `NSStackView` that tells its owner when it has been laid out.
///
/// A view whose *content* depends on its own width has to hear about its own
/// layout pass, and a view controller's `viewDidLayout` is not that signal
/// for a child controller (see `SettingsController.containerWidthMayHaveChanged`,
/// and `ToolsController`'s note before it) - while the window resize
/// notification only fires on a resize, never on a first visit at whatever
/// size the window was already at.
///
/// Deliberately a closure rather than a delegate protocol: there is one
/// listener, it is the view's own controller, and a protocol for one call
/// would be more ceremony than the thing it describes.
final class LayoutReportingStack: NSStackView {

    var onLayout: (() -> Void)?

    override func layout() {
        super.layout()
        onLayout?()
    }
}

// R2-UX-05: the category is named by the page's own column, and its
// description is the module line (`drillHeaderSubtitle`), so the hero would
// be a fourth name for one place.
extension SettingsController {
    func buildSidebarPresentation() {
        // Set-2's split cards are made from the pages `loadView` built.
        buildSplitCards()
        applyHeaderRow()
        onDrillSubtitleChanged?()
    }
}

// R2-UX-08: the window's Back and Forward walk the categories, so the page's
// own arrows step aside in this layout (`applyHeaderRow`).
extension SettingsController: WorkspaceHistoryPlace {
    var historyPlace: String { selectedCategory.rawValue }

    func showHistoryPlace(_ place: String) {
        guard let category = Category(rawValue: place) else { return }
        select(category)
    }
}
