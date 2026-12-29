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
//
// **FR5-P-06 of full review 5 split this file by page** (GL-36), the way
// `HomeCanvasController` was split by card family. It had reached 3,602 lines,
// over the 3,000-line budget. This file keeps the class, its stored state, the
// controls, load, the sidebar, the toolbar, navigation, page assembly, the
// shared pieces, the actions and the self-test surface. Each page is in
// `SettingsController+*.swift`: `+Appearance`, `+Terminal`, `+Capture`,
// `+MenuBar`, `+Briefings`, `+Intents`, `+Security` (with `+Spotlight`),
// `+Backup`, and `+SplitCards` for the Set-2 split card every page builds.
// The move changed no statement. `private` was dropped where the family
// reaches a member across files, and the pages' stored properties moved into
// the State section below, so treat the whole family as private to itself.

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
                // FR5-O-01: not "everything" - the list says what is in.
                return BackupCoverage.heroSentence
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
            case .security: return "touch id sudo pam lock vault poneglyph password google sign in pinned account client secret credential lid closed sleep awake power battery pmset xcode metal toolchain shader compiler build"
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
    struct Page {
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
    let hostStore: HostStore
    let keyStore: SSHKeyStore
    let snippetStore: SnippetStore
    let dictationStore: DictationStore

    /// Security > Power's "Never sleep, even with the lid closed" switch. The
    /// system side is injectable so a suite can drive the row with no
    /// administrator prompt (`LidClosedKeepAwake.swift`).
    let lidKeepAwake: LidClosedKeepAwakeModel
    /// Security > Xcode's "Metal Toolchain" switch, injectable the same way so
    /// a suite never downloads or deletes anything (`MetalToolchain.swift`).
    let metalToolchain: MetalToolchainModel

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

    var theme: HelmTheme = ThemeManager.shared.theme

    var selectedCategory: Category = .appearance

    /// The reference's back/forward stack. `historyIndex` points at the
    /// current entry, so Back is `index > 0` and Forward is
    /// `index < history.count - 1` - exactly the disabled conditions the
    /// reference's own two buttons carry.
    private var history: [Category] = [.appearance]
    private var historyIndex = 0

    var pages: [Category: Page] = [:]
    var mountedCategory: Category?

    var sudoTouchIDStatus: SudoTouchIDStatus = .checking
    var isHardeningSudo = false
    var isDisablingSudo = false
    private var hasCheckedSudoTouchIDOnce = false

    // The pages' own stored state. An extension cannot hold a stored
    // property, so these stayed here when the pages moved to
    // `SettingsController+*.swift` (FR5-P-06), each still read only by its
    // page's file.

    // Appearance.
    /// The container width the grid was last laid out against.
    var lastAppearanceGridWidth: CGFloat = 0

    // Backup & Restore.
    var backupMeasurements: [BackupStoreSection: (files: Int, bytes: Int, unreadable: Bool)] = [:]
    var backupVaultMeasurement: (exists: Bool, credentials: Int, bytes: Int)?
    var isMeasuringBackup = false
    /// FR5-O-02: the two folders that grow with use - saved article text,
    /// and voice memo recordings - measured whole for the Storage row.
    var localOnlyMeasurement: (articles: LocalStorageUsage, memos: LocalStorageUsage)?
    var storageRow: SettingsRow?
    var clearArticleTextButton: HelmButton?

    /// The rows inside `backupContentsStack`, which `SettingsGroup` does not
    /// own - kept so a re-theme and a re-wrap can still reach them.
    var backupRows: [SettingsRow] = []
    var hairlines: [NSView] = []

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
    var lastPageWidth: CGFloat = 0

    // MARK: - Controls (built once, reparented never rebuilt)

    let shellCwdField = HelmTextField(placeholder: "~ (Home)")

    /// The theme split's Appearance control: Light, Dark or Match macOS.
    /// Light and Dark pick the family's register; Match macOS is
    /// `AppSettings.followSystemAppearance`.
    var appearanceModeTabs: HelmSegmentedTabs!
    /// The feel pass's Comfortable / Compact switch.
    var densityTabs: HelmSegmentedTabs!
    let appearanceContainer = LayoutReportingStack()
    /// Under the family grid: which register is showing, and what the
    /// terminal is painting in - the one line that says the two are related.
    let appearanceNote = NSTextField(wrappingLabelWithString: "")
    /// Settings > Terminal > Terminal colours.
    let terminalColors = TerminalColorsSettingsSections()

    var fontPresetButtons: [Int: HelmButton] = [:]
    /// Keyed by index into `ChromeTextScale.steps` (GL-32).
    var uiScaleButtons: [Int: HelmButton] = [:]
    let autoReconnectSwitch = HelmToggle()
    /// The toolbar's shortcut names, the same switch as Window > Show
    /// Toolbar Names (`ToolbarNamesMenuItem`).
    let toolbarNamesSwitch = HelmToggle()
    var toolbarNamesObserver: NSObjectProtocol?
    /// T4: the scrollback depth, typed, and PERF-07's background trim.
    let scrollbackField = HelmTextField(placeholder: "10,000")
    var scrollbackRow: SettingsRow?
    let trimBackgroundSwitch = HelmToggle()
    /// How many open panes would lose history at a lower depth. Injected so
    /// a suite can drive the warning without a live console; the default
    /// asks every console that is alive.
    var scrollbackTrimCount: (Int) -> Int = { ConsoleController.panesThatWouldLoseHistory(below: $0) }
    /// R2-UX-01 (b): the sidebar's profile and one switch per module that
    /// can be hidden, in sidebar order.
    var profileTabs: HelmSegmentedTabs!
    var moduleSwitches: [(module: WorkspaceModule, toggle: HelmToggle)] = []
    /// R2-UX-01: the app lock, an opt-in now.
    let appLockSwitch = HelmToggle()
    private var appLockCheckInFlight = false
    var appLockRow: SettingsRow?
    /// `fm/grandline-google-signin-lock`: "Require Google sign-in", the
    /// Google client and the pinned account. The switch is inert until an
    /// account is pinned, and while it is on the password row above is too.
    let googleSignInSwitch = HelmToggle()
    var googleSignInRow: SettingsRow?
    let googleClientIDField = HelmTextField(placeholder: "Paste the Desktop client ID")
    let googleSecretField = HelmSecureTextField(placeholder: "Paste the client secret")
    let googleSecretChip = NSTextField(labelWithString: "")
    let pinnedAccountLabel = NSTextField(labelWithString: "")
    let pinButton = HelmButton(title: "Pin with Google\u{2026}", variant: .primary)
    /// Pin with Google… / Change…: the app shows the lighthouse in its
    /// first-run form (`LockPresenter.showPinFlow`).
    var onPinWithGoogle: (() -> Void)?
    /// R2-UX-08: the lock's two thresholds, chosen from a fixed list.
    let lockIdlePopUp = HelmPopUpButton()
    let lockSessionPopUp = HelmPopUpButton()
    /// R2-UX-08: one "Relaunch Grand Line" beside each row that waits for the
    /// next launch, shown while that row has a change still waiting.
    lazy var textSizeRelaunchButton = makeRelaunchButton()
    let notifySwitch = HelmToggle()

    /// T5: Settings > Shortcuts. Built with the other pages in `loadView`.
    /// What it changes is forwarded the same way this page's own recorders
    /// forward, and the Capture page's recorder is refreshed in place.
    lazy var shortcutsPage: SettingsShortcutsPage = {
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
    let keywordHighlighting = TerminalHighlightSettingsSections()
    var captureShortcutRecorder: KeyChordRecorderView?
    var resetCaptureShortcutButton: HelmButton?
    var captureAccessibilityButton: HelmButton?
    var captureAccessibilityStatus: NSTextField?
    /// F3's clipboard history, off by default (`AppSettings.clipboardHistoryEnabled`).
    let clipboardHistorySwitch = HelmToggle()
    /// Backup & Restore's whiteboard sync, on by default
    /// (`AppSettings.whiteboardSyncEnabled`).
    let whiteboardSyncSwitch = HelmToggle()

    /// How this page asks whether the capture hotkey's global half is armed.
    ///
    /// Injected rather than read directly so a suite can drive both answers
    /// without a real Accessibility grant - `AXIsProcessTrusted()` is a
    /// property of the *process*, and a headless runner's answer is whatever
    /// the machine happens to say. Defaults to the real call.
    var quickCaptureAccessibilityTrusted: (() -> Bool)?

    let morningBriefingSwitch = HelmToggle()

    let compactModeSwitch = HelmToggle()
    let compactDockSwitch = HelmToggle()
    let compactBadgeSwitch = HelmToggle()
    /// X2: the way back to three separate menu-bar icons.
    let separateMenuBarItemsSwitch = HelmToggle()
    /// Vegapunk, Phase 6: the count of calls waiting on the merged icon.
    let vegapunkCountSwitch = HelmToggle()

    let backupContentsStack = NSStackView()
    var backupSummaryRow: SettingsRow?
    /// Set-2: Backup's two buttons, which are its split card's pills in the
    /// sidebar layout.
    var backupExportButton: HelmButton?
    var backupImportButton: HelmButton?

    /// Set-2: Appearance's Profile row, which its split card holds.
    var profileRow: SettingsRow?
    /// Set-2: what each page's split card takes from the page as built.
    var splitPlans: [Category: SplitPlan] = [:]
    /// Set-2: the two pills the panels add. Every other pill is a button the
    /// page already had.
    lazy var matchMacOSPill = HelmButton(title: "Match macOS", variant: .secondary, size: .small,
                                                 symbol: "circle.lefthalf.filled",
                                                 target: self, action: #selector(matchMacOSTapped))
    lazy var openOverviewPill = HelmButton(title: "Open \(PlaceName.of(.overview))", variant: .secondary,
                                                   size: .small, symbol: "arrow.right",
                                                   target: self, action: #selector(openOverviewTapped))
    /// Set-2: Shortcuts' Restore All Defaults, once its bar has handed it over.
    var shortcutsRestoreAll: HelmButton?

    let securityStackHost = NSStackView()
    var sudoRowHost: SettingsRow?

    /// Security > Power. The switch, the status beside it and the row are
    /// built once and re-rendered in place, since the row's height must not
    /// jump while the administrator prompt is up.
    let lidClosedSwitch = HelmToggle()
    /// FR5-S-04: Security › Reading list's one switch, kept for the suite.
    var readerKeepsTextToggle: HelmToggle?
    /// Vegapunk, Phase 1: Security › Vegapunk's one switch, kept for the suite.
    var vegapunkAnswerToggle: HelmToggle?
    let lidClosedPill = HelmStatusPill(style: .pill)
    let lidClosedStatusLabel = NSTextField(labelWithString: "")
    var lidClosedRow: SettingsRow?

    /// Security > Xcode. Built once and re-rendered in place for the same
    /// reason: the row must not jump while a download reports progress.
    let metalToolchainSwitch = HelmToggle()
    let metalToolchainStatusLabel = NSTextField(labelWithString: "")
    var metalToolchainRow: SettingsRow?

    // MARK: - Dependent rows (the reference's `data-dep`)

    /// A dependency key, so a sub-row says which switch it follows rather
    /// than the switch having to hold a list of views.
    enum Dependency: String {
        case morningBriefing
        case compactMode
    }

    private var dependentRows: [Dependency: [SettingsRow]] = [:]

    func register(_ row: SettingsRow, dependingOn key: Dependency) -> SettingsRow {
        dependentRows[key, default: []].append(row)
        return row
    }

    /// Push every switch's state into the rows that depend on it.
    ///
    /// One function rather than four, called from the toggles' own actions
    /// and from `refreshFromSettings` - so a dependency can never be right
    /// after a click and wrong after a relaunch.
    func syncDependentRows() {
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
    var themeCards: [SettingsThemeCard] = []
    /// The Palettes group's heading in the theme grid, rebuilt with it.
    var paletteGroupHeading: NSTextField?

    @discardableResult
    func muted(_ label: NSTextField) -> NSTextField {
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
            return "On this Mac \u{00B7} development build"
        }
        // FA-UX-03: the words every page uses for "saved here".
        return "On this Mac \u{00B7} Grand Line \(version)"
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
        // FA-B-02: a page's grid gets its width from the pass above.
        if gridWidthsMayHaveChanged() { view.layoutSubtreeIfNeeded() }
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
    func mountPage(_ category: Category) {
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
        gridWidthsMayHaveChanged()
    }

    /// Rebuild either theme grid whose width moved, and say whether one did.
    ///
    /// FA-B-02: outside any layout pass, always. A resize and a page mount
    /// call this right after their own pass, so a grid is never shown for one
    /// frame at the width it had before; any other width change reaches the
    /// same check through the grid's `afterLayout`, one turn later.
    @discardableResult
    func gridWidthsMayHaveChanged() -> Bool {
        let appearance = appearanceGridWidthMayHaveChanged()
        let terminal = terminalColors.gridWidthMayHaveChanged()
        return appearance || terminal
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
    func pageWidthMayHaveChanged() {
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

    static func singleColumn(views: [NSView]) -> NSView {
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

    // MARK: - Small shared pieces

    /// §6.7: the app's one chip. `ToolRowLayout.pill` corrects the label
    /// against whichever surface the chip lands on and makes it a capsule
    /// under Daylight.
    /// UI-32 / UI-43: the kit's status pill - a dot and a word for a state
    /// that is the default ("On", "Included"), a pill for one that is not.
    func pillView(text: String, tint: HelmTint, style: HelmStatusPill.Style = .pill) -> NSView {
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
    func statusColumn(_ view: NSView, width: CGFloat = 84) -> NSView {
        let host = NSView()
        host.translatesAutoresizingMaskIntoConstraints = false
        view.translatesAutoresizingMaskIntoConstraints = false
        host.addSubview(view)
        NSLayoutConstraint.activate([
            host.widthAnchor.constraint(equalToConstant: width),
            view.trailingAnchor.constraint(equalTo: host.trailingAnchor),
            view.leadingAnchor.constraint(greaterThanOrEqualTo: host.leadingAnchor),
            view.topAnchor.constraint(equalTo: host.topAnchor),
            view.bottomAnchor.constraint(equalTo: host.bottomAnchor),
        ])
        return host
    }

    // MARK: - Actions

    @objc func uiScaleClicked(_ sender: NSButton) {
        guard ChromeTextScale.steps.indices.contains(sender.tag) else { return }
        ChromeTextScale.shared.setScale(ChromeTextScale.steps[sender.tag].scale)
        refreshFromSettings()
    }

    @objc func fontPresetClicked(_ sender: NSButton) {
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
    func appLockToggled() {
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

    @objc func autoReconnectToggled() {
        AppSettings.shared.autoReconnect = autoReconnectSwitch.isOn
        refreshSplitCard(.terminal)
    }

    @objc func notifyToggled() {
        let on = notifySwitch.isOn
        AppSettings.shared.notifyOnNeedsDecision = on
        FleetNotifier.shared.setEnabled(on)
    }

    // MARK: - Shared field plumbing

    /// Placeholder and chrome are `HelmTextField`'s own - this only wires the
    /// value back to `AppSettings`, and wires all three of `target`, `action`
    /// and `delegate` (gotcha (19)).
    func configure(_ field: NSTextField) {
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
        case googleClientIDField:
            commitGoogleClientIDField()
        case googleSecretField:
            commitGoogleSecretField()
        default:
            break
        }
    }

    // MARK: - Sync

    func refreshFromSettings() {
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
        refreshGoogleSignInRows()
        refreshModuleSwitches()
        notifySwitch.isOn = AppSettings.shared.notifyOnNeedsDecision
        morningBriefingSwitch.isOn = AppSettings.shared.morningBriefingEnabled
        compactModeSwitch.isOn = AppSettings.shared.compactModeEnabled
        compactDockSwitch.isOn = AppSettings.shared.compactModeHidesDockIcon
        compactBadgeSwitch.isOn = AppSettings.shared.compactModeBadgesOverdueCount
        separateMenuBarItemsSwitch.isOn = AppSettings.shared.menuBarSeparateItems
        vegapunkCountSwitch.isOn = AppSettings.shared.vegapunkMenuBarCount
        appearanceModeTabs?.select(currentAppearanceMode.rawValue)
        terminalColors.refresh()
        refreshCaptureControls()
        whiteboardSyncSwitch.isOn = AppSettings.shared.whiteboardSyncEnabled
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

    func applyTheme() {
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
        for toggle in [autoReconnectSwitch, trimBackgroundSwitch, appLockSwitch, googleSignInSwitch, notifySwitch, morningBriefingSwitch,
                       compactModeSwitch, compactDockSwitch, compactBadgeSwitch, separateMenuBarItemsSwitch,
                       vegapunkCountSwitch, clipboardHistorySwitch, whiteboardSyncSwitch, lidClosedSwitch,
                       metalToolchainSwitch] + moduleSwitches.map(\.toggle) {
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
    var debugGoogleSignInSwitch: HelmToggle { googleSignInSwitch }
    var debugGoogleSignInRow: SettingsRow? { googleSignInRow }
    var debugAppLockRow: SettingsRow? { appLockRow }
    var debugGoogleClientIDField: HelmTextField { googleClientIDField }
    var debugGoogleSecretField: HelmSecureTextField { googleSecretField }
    var debugPinButton: HelmButton { pinButton }
    var debugPinnedAccountLabel: NSTextField { pinnedAccountLabel }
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
    var debugVegapunkCountSwitch: HelmToggle { vegapunkCountSwitch }
    var debugClipboardHistorySwitch: HelmToggle { clipboardHistorySwitch }
    var debugWhiteboardSyncSwitch: HelmToggle { whiteboardSyncSwitch }
    /// Every toggle on the page, in page order. A suite asserts the count, so
    /// a toggle added without coming here fails by name.
    var debugToggles: [HelmToggle] {
        [terminalColors.changeSwitch, autoReconnectSwitch, trimBackgroundSwitch, appLockSwitch, googleSignInSwitch, notifySwitch,
         morningBriefingSwitch, compactModeSwitch, compactDockSwitch, compactBadgeSwitch,
         vegapunkCountSwitch, separateMenuBarItemsSwitch, clipboardHistorySwitch, lidClosedSwitch,
         metalToolchainSwitch]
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
///
/// **Two hooks, because a layout pass is no place to change the view tree**
/// (FA-B-02 of the 2026-12-23 review). The theme grids used to rebuild from
/// inside `layout()`, removing every row and adding new ones while the window
/// was still in its pass, which AppKit does not support. The crash CI logged
/// against that rebuild, "The reciprocal (inf) for a row coefficient ... is
/// not finite", had a deeper cause: the theme tiles' constraint-built
/// previews, which are drawn now (`ThemeMiniatureView`). It came back from a
/// plain page swap once the rebuild was out of the pass. So:
///
/// - `onLayout` runs inside the pass, and is only for work that adds and
///   removes no view: reading frames, setting `preferredMaxLayoutWidth`.
/// - `afterLayout` runs on the next turn of the main queue, once however many
///   passes ran before it, and is where a rebuild that depends on the width
///   belongs. A path that changes the width on purpose (a resize, a page
///   mount) runs the same check itself right after its own layout pass, so
///   its first frame is already right; this hook catches every other change.
final class LayoutReportingStack: NSStackView {

    /// Inside the pass. Must add and remove no view.
    var onLayout: (() -> Void)?

    /// After the pass, on the next turn of the main queue.
    var afterLayout: (() -> Void)?
    private var afterLayoutScheduled = false

    override func layout() {
        #if FM_SELFTESTS
        debugInLayout = true
        defer { debugInLayout = false }
        debugLayoutPasses += 1
        #endif
        super.layout()
        onLayout?()
        guard afterLayout != nil, !afterLayoutScheduled else { return }
        afterLayoutScheduled = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.afterLayoutScheduled = false
            #if FM_SELFTESTS
            self.debugAfterLayoutRuns += 1
            #endif
            self.afterLayout?()
        }
    }

    #if FM_SELFTESTS
    /// How many subviews any `LayoutReportingStack` gained or lost from
    /// inside its own `layout()`. FA-B-02's check, and zero is the only right
    /// answer: it counts the real additions and removals, whichever hook or
    /// helper made them.
    static var debugTreeChangesDuringLayout = 0
    private var debugInLayout = false
    /// This stack's passes through `layout()`, and its after-layout hooks
    /// that actually ran. FA-B-02's check reports both, so a grid that never
    /// settles says whether its hook was scheduled, ran, or did nothing.
    var debugLayoutPasses = 0
    var debugAfterLayoutRuns = 0

    override func didAddSubview(_ subview: NSView) {
        super.didAddSubview(subview)
        if debugInLayout { Self.debugTreeChangesDuringLayout += 1 }
    }

    override func willRemoveSubview(_ subview: NSView) {
        if debugInLayout { Self.debugTreeChangesDuringLayout += 1 }
        super.willRemoveSubview(subview)
    }
    #endif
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
