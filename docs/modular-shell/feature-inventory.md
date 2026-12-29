# Grand Line feature inventory

This is the list of every feature Grand Line has, and where each one lives in the modular workspace shell.
It exists for one rule the captain set for the migration: no feature may be lost.

The migration replaces the floating bar, the space pills, the drill header, the quick-access squares and the ⌘⇧D map with a sidebar, a window toolbar and an inspector.
It also drew a status strip under every page until the captain had it taken out after stage 6 (see "Decisions taken").
It regroups 29 destinations into 18 sidebar items: Home, then 17 modules in four groups.
The plan is section 4 and section 5.8 of the full review, and the captain's modular workspace prototype (Version 2) is the visual reference.
`native/Sources/GrandLine/ModuleTable.swift` is the destination-level half of the same plan.

## How this file is checked

`FM_RUN_FEATURE_INVENTORY_TESTS=1 .build/debug/GrandLine` runs `FeatureInventorySelfTest`, which is a pure-logic suite in CI's blocking lane.
It fails in five situations:

- **A feature the code has has no row.** Most sections below are code-backed: the suite enumerates them from the live enums, from the real main menu, from the shortcut catalog, or from a source scan, and compares that list with the rows here in both directions.
- **A row names something the code no longer has.** In a code-backed section that is a stale id. In the hand-written sections at the end, every row carries an Evidence cell (a file and a token), and the row fails when that token is gone from that file outside a comment.
- **A row has no real home.** The New shell cell must start with a sidebar module or one of the shell places (Sidebar, Toolbar, Inspector, Main menu, Window, Menu bar extra, System, Navigator, Every module). A `Module › Child` reference must name a child that module declares in `WorkspaceModule.children`.
- **A row says a feature is dropped.** The New shell cell may say what replaces a piece of chrome, but never that the feature itself is removed.
- **A local store names no clean-up path.** Every row in "Local stores" cites where the store is declared and then the code that removes or caps what it keeps (FR5-P-04 of full review 5, after GL-35).

When the suite fails on a missing row, it prints the row to add.
When a later stage moves a feature, update its New shell cell and, for an evidence row, point the Evidence cell at the new code.
Deleting the old bar in step 5 is meant to fail every chrome row until each one names the new shell's code.

Stage 3 built the sidebar shell (`MainSplitShellController`) beside the floating bar, behind Settings › Appearance › Window layout, and the sidebar became the default.

**The floating bar is removed (P-03 of the 2026-11-25 full review, the captain's decision).**
R5-UX-11 of review #5 had kept both layouts permanently.
The captain reversed that: the floating bar, its space pills, drill header, quick-access squares, ⌘⇧D map, session strip and classic notifications panel are gone, and the sidebar is the only layout.
Settings › Appearance has no Window layout row.
A stored `fm.workspaceLayout` (and the bar's `fm.quickAccess`) is removed once at launch (`AppSettings.retireFloatingBarLayout`), so an install that had chosen the floating bar opens on the sidebar.
The chrome rows below name the sidebar shell's code only, and the rows for menu items, page actions and preferences that existed only for the floating bar were removed with it.
Home's own floating-bar parts went in P-03's second part: the hand-placed dashboard, the space filter over the card grid, the Needs Attention column with its Refresh, and the first-run hero copy, so their rows are gone too.
The Needs Attention card itself, which nothing drew after that, was deleted in the sweep that followed, and its row with it.
So did the Hosts page's: its nav column (the Workspace and Tools rows, the keychain card and the user row), its Workspace panel and shortcut hints, its detail column and its accent-row lists, so the rows for that column, those hints and those lists' controls are gone.
Poneglyph's went too: its plain Vault, Kinds and Collections column (the hero column holds those rows) and its grouped credential list with that list's Reveal, Copy, 2FA code, menu and drag reorder (the credential table has every one of them), so the rows for that column and that list are gone.
So did Automic Vault's: its attention banner with View Fix (S-1's split card says it and has View Fix), and its Secrets and Verified Launchers accent-row cards.
Tasks' went too: its page column (the Workspace, Projects and Smart views groups, the Follow-ups row and the Settings and Shortcuts footer), the view switcher, sort pop-up and Colour by pop-up row under the band, and the flat My Tasks and Follow-ups lists with their row controls.
The band's figures, Smart views pills and project and sort menus, the calendar head's menus, the toolbar's tabs and the List and Follow-ups tables carry all of it, so the rows for that column, that row and those lists are gone, and the scope rows say where each scope is picked now.

Stage 4 consolidates the sidebar shell's 29 page rows into Home and the seventeen modules, in the module table only: a module's children are its tabs in the window toolbar, and every route still lands on its own page.
Where a module's tabs are one page's own tabs (Tasks' views, Crew's In flight and Log, Connections' Hosts, Keys and Snippets, Kubernetes' Cluster and Log Tail), the toolbar drives the page through `ModuleTabHosting`.
A `Module › Child` cell for one of those names a real tab in the toolbar now, not only a plan.

The later page work redesigns four pages for the sidebar layout, and only there: Connections' Hosts, Keys and Snippets as tables whose selected row's details are in the shell's inspector, Secrets' credential tables, Knowledge's one tree, and Crew › Needs you.
A row whose feature moved says where it lives in the sidebar layout now.

Stage 7 is the captain's second list from using the sidebar layout.
It draws the sidebar at the Large source-list size, makes Quick Connect a caption and two icons, takes the Knowledge tree out again, and lays out Setup's four tabs and Tasks' four as the prototype draws them, again in the sidebar layout only.

## Columns

- **ID** is the stable key the suite matches on. The prefix is the family.
- **Feature** says what the captain can do.
- **Today** says where it is now and how it is reached. For page actions it lists the selectors, and the suite checks that list exactly.
- **New shell** says where it lives after the migration. "Unchanged" means the feature itself does not move; it is hosted inside the module named first.
- **Evidence** is only for the hand-written sections: `File.swift` `token`, several separated by `;`.

## What the inventory does not see

A page action wired through a closure rather than a selector (a `HoverHighlightView.onClick`, a card's tap handler) has no stable name to enumerate.
Those are covered by their page's destination row, its surface rows and its Home card row rather than one by one.
Dialog Return and Escape buttons are part of the dialog they belong to and are not listed separately.

## Decisions taken

- The prototype's Snippets caption that mentioned ⌘; reads "run in any terminal tab" when Connections › Snippets is built, because the real app has no ⌘; shortcut. The real Snippets empty state already says "send it to any terminal tab".
- The big page title is dropped on Connections and Console only. Home and the other modules keep their subtitles.
- There is no Today page and no calendar integration anywhere, and neither comes back.
- Honest state stays: a number that is not known yet is a dash with "scanning", never 0, and a failed read keeps the last good value and says when.
- **The bell stays, as a toolbar button.** The prototype removed it together with the Inbox row, but the real Notification Center holds lasting reports that have no other home (backup and persistence failures, crew decisions, failing checks). A notifications button sits in the toolbar's trailing cluster, where the review's plan puts it, and there is no Inbox row in the sidebar. The captain kept this default.
- **The light/dark toggle stays, in the toolbar.** The prototype follows the system appearance and has no toggle, but the toggle is a real feature with a real preference behind it, so it sits in the toolbar's trailing cluster. The captain kept this default.
- **A module's tabs are real views.** The prototype's Crew › Merge queue and Connections › Sessions have no view of their own in the app: a ready PR carries its Merge button on Review, and the live sessions are Console's. They are not tabs, and the rows that named them say where the feature is. Crew › Needs you is a tab since the later page work: one list of the parked tasks and their open decisions, from the Fleet page's own data.
- **Stage 4 is the shell, not the pages.** The captain's call during stage 4: the prototype's structure and chrome ship on today's pages, and the page redesigns (the host table and inspector, the credential table, Knowledge's one tree, a unified Needs you), motion, sidebar badges and the rest of the status line come in later stages. A New shell cell that names an inspector, a table or a page's own list as sidebar children is that later plan; until then the feature is where its page has it, inside the module named first.
- **The polish stage built the motion, the sidebar badges and the rest of the status line**, from signals the real controllers already hold (`WorkspaceSignals`). Logs has no signal of its own, so it has no badge.
- **The later page work built the four page redesigns.** It built only what the real controllers do: no latency column on Hosts (nothing records one) and, at the time, no last-connected column (X2 of the Termius-style plan later recorded `Host.lastConnectedAt` on connect, and the column and cards show it), no SRE Lead button on a host, no follow-ups on Needs you. Where the prototype lacked a real feature, the feature kept a place - the snippet expansion switch is a strip over the Snippets table, and a credential row keeps Reveal, Copy and its live 2FA code. Motion, sidebar badges and the rest of the status line are still to come.
- **Stage 6 is the captain's list from using the sidebar layout.** The sidebar draws no Pinned section and offers no Pin or Unpin (the floating bar keeps its pins), the account menu is Log Out only, a rule sets the account header apart from Home, and the status line is not drawn under Console, whose session strip already lists the live sessions - it still shows on every other module. Connections, Logs and Health are laid out as the prototype draws them, from real data only: no latency, last-connected, sessions, sparkline, duration or uptime figures, and no Sessions tab (the live sessions are Console's). A page's primary action is the toolbar's far-right item, after Search.
- **No status strip, on any module (after stage 6).** The captain's call: "Yes have this removed everywhere". The sidebar layout draws no strip under any page, and the content runs to the foot of the window. The floating bar never had one and is unchanged. Every readout the strip carried already had a home, so none moved except the focus timer chip:
  - the crew, Tasks due, Poneglyph's lock and a failing service are their sidebar rows' badges, whose tooltips say what the strip said in words,
  - the live sessions are Console's badge, its sidebar children and its session strip,
  - Claude usage is Home's Claude card and Console's usage popover,
  - Tasks sync is the Tasks page's own sync pill,
  - and the focus timer chip moved into the window toolbar, just before the trailing cluster, where it now shows on Console too.
  The strip's "Crew all clear" and "Poneglyph unlocked" words have no badge, because a badge draws nothing for a real zero; Crew › Needs you and Poneglyph's own page say both.
- **Stage 7: Knowledge has no tree column.** The captain suggested removing it and the evaluation agreed: the toolbar's tabs already switch Notebook, Runbooks, Postmortems, Docs and Reading list, each tab lists its own items, Notebook keeps its own Pages column, and ⌘K finds notebook pages, runbooks and postmortems the way the tree's search did. The tree had nothing else of its own, so the content takes its width back.
- **R5-UX-05: Knowledge split.** Knowledge was five products in one tab bar, three of them for an SRE. Runbooks and Postmortems are a module of their own in Observe, after Logs, with those two tabs. Knowledge keeps Notebook, Docs and Reading list. Notebook and Reading list are also door rows in Work: a Personal sidebar lists them where Knowledge would be, and an Operator's lists Knowledge and hides the two rows, which would only repeat its tabs. A door row to a page of its own is its own place: its crumb, header and (empty) tab bar are its own, and ⌘K keeps the page while any row reaches it.
- **Stage 7: Quick Connect is a caption and two icons on Console.** The Hosts icon is what Quick Connect always did: Connections › Hosts with its quick-connect field focused. The Console icon focuses the session Console already has and opens one only when there is none, the captain's Option B. In the toolbar's overflow menu the caption is the old single Quick Connect item. U-02 of the second full review took the caption out and puts the two icons on every module.
- **Stage 7: Tasks' page column is the filter row.** In the sidebar layout the column's Workspace and Smart views are one scope control (with the Workspace counts), Follow-ups is a button with its count, and Projects is a menu that filters to one project, beside the sort and the Done window. Settings is the sidebar's own row and Shortcuts is the toolbar's Search. The floating bar keeps the column. Later, Tf-2 and Cf-4 of the five-screen redesign moved the row's controls into the Tasks band and the calendar's month head, and the row itself went.
- **Stage 7 draws only real figures.** Weekly review's Focus time and its comparison with last week come from the focus log and the completion history. The prototype's review checklist has no data behind it in the app, so Pushed back repeatedly sits beside Time on tasks instead. GitHub sync's forks table says when each fork was last checked, because nothing records when a fork last synced. Setup's summary cards show a dash, with the reason in their tooltip, until their reading has been taken this session.

## Destinations

One row per `RailDestination`. The route id stays the deep-link id after the consolidation, and the New shell cell must agree with `ModuleTable`.

| ID | Feature | Today | New shell | Evidence |
|---|---|---|---|---|
| `dest.automation` | Automation page | Engineering space card; Go menu item, ⌘K "Switch to", Recents, the ⌘⇧D map | Setup › Automation |  |
| `dest.bootstrap` | Bootstrap page | Engineering space card; Updates' not-installed rows; Go menu item, ⌘K "Switch to", Recents, the ⌘⇧D map | Setup › Setup steps |  |
| `dest.calendar` | Calendar page | The toolbar's calendar button; ⌘N there makes a task dated to the day on screen; Go menu item, ⌘K "Switch to", Recents, the ⌘⇧D map | Tasks › Calendar (tasks-calendar plan PR 4: Tasks' third view, with the Calendar sidebar row in Work as its door, lit while the view shows; Month, Week, Day and Agenda are the calendar card's pills) |  |
| `dest.codePreview` | Code Preview page | Stores space card; quick-access square (default pin); File > Run Snippet ⌘R and Hide Snippet List ⌘B; ⌘K snippets; Go menu item, ⌘K "Switch to", Recents, the ⌘⇧D map | Code (Workbench group) |  |
| `dest.commandLibrary` | DevOps Commands page | Command space card; ⌘K commands; Go menu item, ⌘K "Switch to", Recents, the ⌘⇧D map | Connections › Commands |  |
| `dest.console` | Console page | Command space card and Home's Claude card; quick-access square (default pin); ⌃⌘1-9 and Next/Previous Session; Hosts' Connect; ⌘K sessions and hosts; Find in Terminal; Go menu item, ⌘K "Switch to", Recents, the ⌘⇧D map | Console (its own sidebar item in Work; live sessions are its sidebar children; no page title, per the captain) |  |
| `dest.dictation` | Dictation page | Stores space card; the dictation hotkey; Go menu item, ⌘K "Switch to", Recents, the ⌘⇧D map | Dictation (Workbench group) |  |
| `dest.docs` | Docs page | Stores space card; Go menu item, ⌘K "Switch to", Recents, the ⌘⇧D map | Knowledge › Docs |  |
| `dest.githubSync` | GitHub Sync page | Engineering space card; Go menu item, ⌘K "Switch to", Recents, the ⌘⇧D map | Setup › GitHub sync |  |
| `dest.health` | Health page | Home's Health card; Operations space card; Go menu item, ⌘K "Switch to", Recents, the ⌘⇧D map | Health (Observe group; a failing service also shows as a red dot on its sidebar row) |  |
| `dest.homeCanvas` | Home page | Launch landing; the Home space pill and Go > Home (⌘1); every drill page's back button; the bar's logo | Home (top of the sidebar, above the four groups; the launch landing) |  |
| `dest.hosts` | Hosts page | Operations space card; quick-access square (default pin); Hosts menu (Show Hosts ⌃⌘S, Quick Connect, Manage SSH Keys ⇧⌘K, Manage Snippets ⌥⌘P); ⌘K hosts; Go menu item, ⌘K "Switch to", Recents, the ⌘⇧D map | Connections › Hosts (a table, with SSH Keys and Snippets as the next two tabs and the selected row's details in the inspector; no page title, per the captain) |  |
| `dest.kubernetes` | Kubernetes page | Operations space card; Console's Tail Logs button; Go menu item, ⌘K "Switch to", Recents, the ⌘⇧D map | Kubernetes (Observe group) |  |
| `dest.logAnalyzer` | Log Analyzer page | Operations space card; Log Analyzer menu (Open ⇧⌘L, Analyze Clipboard); Console's Analyze Logs button; Go menu item, ⌘K "Switch to", Recents, the ⌘⇧D map | Logs (Observe group) |  |
| `dest.notebook` | Notebook page | Stores space card; ⌘K notebook pages; the New Note App Intent appends to today's daily note; Go menu item, ⌘K "Switch to", Recents, the ⌘⇧D map | Knowledge › Notebook |  |
| `dest.overview` | Fleet page | Home's Fleet and Morning briefing cards; the fleet-task notification's Show in app; Go menu item, ⌘K "Switch to", Recents, the ⌘⇧D map | Crew › In flight (its Needs your call list is Crew › Needs you in the sidebar layout, and its Log tab is Crew › Log, whose filter sits on the Crew band there - CR-1) |  |
| `dest.poneglyph` | Poneglyph page | Stores space card; quick-access square (default pin); ⌘K Lock Poneglyph; the Poneglyph menu bar extra; the Copy Credential App Intent; Go menu item, ⌘K "Switch to", Recents, the ⌘⇧D map | Secrets › Secrets (a table, with the credential inspector in the shell's inspector; the lock state also shows on the sidebar item) |  |
| `dest.postmortems` | Postmortems page | Stores space card; ⌘K postmortems; Go menu item, ⌘K "Switch to", Recents, the ⌘⇧D map | Runbooks › Postmortems |  |
| `dest.readingList` | Reading List page | Stores space card; ⌘K saved links; ⌥Space quick capture files links here; Go menu item, ⌘K "Switch to", Recents, the ⌘⇧D map | Knowledge › Reading list |  |
| `dest.review` | Review page | Home's Merge queue card; the pr-ready notification's Show in app; Go menu item, ⌘K "Switch to", Recents, the ⌘⇧D map | Crew › Review (a ready PR carries its Merge button there) |  |
| `dest.runbooks` | Runbooks page | Stores space card; ⌘K runbooks; Go menu item, ⌘K "Switch to", Recents, the ⌘⇧D map | Runbooks › Runbooks |  |
| `dest.schedules` | Schedules page | Operations space card; Go menu item, ⌘K "Switch to", Recents, the ⌘⇧D map | Schedules (Observe group) |  |
| `dest.settings` | Settings page | App menu Settings… ⌘,; Engineering space card; the avatar menu; ⌘K Settings; Go menu item, ⌘K "Switch to", Recents, the ⌘⇧D map | Settings (Machine group; its categories stay in its own page column, as the prototype draws them) |  |
| `dest.devopsHub` | DevOps Hub page | The DevOps Hub sidebar row (a click while a project shows goes back to the cards); ⌘K Start, Stop and Open in Browser per project; Go menu item, ⌘K "Switch to", Recents, the ⌘⇧D map | DevOps Hub (Work group, Operator-only; one row with no children, carrying the projects' badge. The page is the project cards beside a hero column, and a project opens inside it with a Projects button back) |  |
| `dest.shift` | Tasks page | Command space card; quick-access square (default pin); Tasks menu; ⌘N fallback; task and follow-up notifications; the Tasks widget; the New Task App Intent; the Tasks menu bar extra; ⌘K tasks; Go menu item, ⌘K "Switch to", Recents, the ⌘⇧D map | Tasks (Work group; its views are the toolbar's tabs, and in the sidebar layout the band's figures and pills, and the calendar head's menus, carry what the page column held - stage 7, then Tf-2 and Cf-4) |  |
| `dest.stickyBoard` | Sticky Board page | Stores space card; quick-access square (default pin); ⌘K sticky notes; the Sticky note widget; Go menu item, ⌘K "Switch to", Recents, the ⌘⇧D map | Sticky Board (Workbench group) |  |
| `dest.strawHat` | Straw Hat Pirates page | Command space card; quick-access square (default pin); ⌘K Ask the Crew; the Ask the Crew App Intent; the Straw Hat menu bar extra; Go menu item, ⌘K "Switch to", Recents, the ⌘⇧D map | Crew › Ask the crew |  |
| `dest.tools` | Tools page | Stores space card; Go menu item, ⌘K "Switch to", Recents, the ⌘⇧D map | Tools (Workbench group) |  |
| `dest.updates` | Updates page | Engineering space card; Go menu item, ⌘K "Switch to", Recents, the ⌘⇧D map | Setup › Updates |  |
| `dest.vault` | Vault page | Stores space card; Go menu item, ⌘K "Switch to", Recents, the ⌘⇧D map | Secrets › Automic Vault |  |
| `dest.vegapunk` | Vegapunk page | The Vegapunk sidebar row, with its badge counting the calls waiting on the captain; Go menu item, ⌘K "Switch to", Recents | Vegapunk (Work group, directly above Crew, Operator-only; one row with no children. The page is the sea edge to edge: the Decisions and Tasks cards on its left, and a picked row's card over the island) |  |
| `dest.whiteboard` | Whiteboard page | Stores space card; File > Copy Board as Image; Go menu item, ⌘K "Switch to", Recents, the ⌘⇧D map | Whiteboard (Workbench group) |  |

## Space pills

The five pills that filtered Home's card grid in the floating bar.
A space still names a destination's area in its Recents kicker.

| ID | Feature | Today | New shell | Evidence |
|---|---|---|---|---|
| `space.command` | Command space | Command space pill (⌘2): Console, Tasks, Merge queue, DevOps Commands, Straw Hat cards | Sidebar (Work group: Tasks, Crew, Connections, Console) |  |
| `space.engineering` | Engineering space | Engineering space pill (⌘5): the four Setup cards and Settings | Sidebar (Machine group: Setup and Settings) |  |
| `space.operations` | Operations space | Operations space pill (⌘3): Hosts, Logs, Kubernetes, Health, Schedules cards | Sidebar (Observe group: Kubernetes, Logs, Health, Schedules; Hosts moves to Connections) |  |
| `space.overview` | Home space | Home space pill (⌘1): Home's five-card canvas | Home (its five default cards are this space's cards) |  |
| `space.stores` | Stores space | Stores space pill (⌘4): the reference shelf's cards | Sidebar (Workbench group, plus Knowledge and Secrets in Work) |  |

## Home canvas cards

One row per `DaylightModule`. Every card stays available in Home's configurable set.

| ID | Feature | Today | New shell | Evidence |
|---|---|---|---|---|
| `home.automation` | Automation card | Engineering canvas | Home (a card in the configurable set, available in Customize, off by default) |  |
| `home.bootstrap` | Bootstrap card | Engineering canvas | Home (a card in the configurable set, available in Customize, off by default) |  |
| `home.briefing` | Morning briefing card | Home canvas only | Home (a card in the configurable set, on by default) |  |
| `home.calendar` | Calendar card: what is dated next, from the calendar's own entries (R5-UX-07) | Command canvas | Home (a card in the configurable set; on by default for the Personal profile) |  |
| `home.claudeStatus` | Claude card | Home canvas only | Home (a card in the configurable set, on by default) |  |
| `home.codePreview` | Code Preview card | Stores canvas | Home (a card in the configurable set, available in Customize, off by default) |  |
| `home.commandLibrary` | DevOps Commands card | Command canvas | Home (a card in the configurable set, available in Customize, off by default) |  |
| `home.console` | Console card | Command canvas | Home (a card in the configurable set, available in Customize, off by default) |  |
| `home.dictation` | Dictation card | Stores canvas | Home (a card in the configurable set, available in Customize, off by default) |  |
| `home.docs` | Docs card | Stores canvas | Home (a card in the configurable set, available in Customize, off by default) |  |
| `home.fleet` | Fleet card | Home canvas only | Home (a card in the configurable set, on by default) |  |
| `home.focusTimer` | Focus timer card: the running session and when it ends, or today's focused minutes (R5-UX-07) | Command canvas | Home (a card in the configurable set; on by default for the Personal profile) |  |
| `home.githubSync` | GitHub Sync card | Engineering canvas | Home (a card in the configurable set, available in Customize, off by default) |  |
| `home.health` | Health card | Home canvas and the Operations canvas | Home (a card in the configurable set, on by default) |  |
| `home.hosts` | Hosts card | Operations canvas | Home (a card in the configurable set, available in Customize, off by default; a hero card with the live-session verdict, the ring of hosts online and the three recent hosts with Switch or Connect, sized and coloured from its palette menu like Claude usage and Fleet) |  |
| `home.kubernetes` | Kubernetes card | Operations canvas | Home (a card in the configurable set, available in Customize, off by default) |  |
| `home.logAnalyzer` | Log Analyzer card | Operations canvas | Home (a card in the configurable set, available in Customize, off by default) |  |
| `home.mergeQueue` | Merge queue card | Home canvas and the Command canvas | Home (a card in the configurable set, on by default) |  |
| `home.notebook` | Notebook card | Stores canvas | Home (a card in the configurable set, available in Customize, off by default) |  |
| `home.poneglyph` | Poneglyph card | Stores canvas | Home (a card in the configurable set, available in Customize, off by default) |  |
| `home.postmortems` | Postmortems card | Stores canvas | Home (a card in the configurable set, available in Customize, off by default) |  |
| `home.readingList` | Reading List card | Stores canvas | Home (a card in the configurable set, available in Customize, off by default) |  |
| `home.runbooks` | Runbooks card | Stores canvas | Home (a card in the configurable set, available in Customize, off by default) |  |
| `home.schedules` | Schedules card | Operations canvas | Home (a card in the configurable set, available in Customize, off by default) |  |
| `home.settings` | Settings card | Engineering canvas | Home (a card in the configurable set, available in Customize, off by default) |  |
| `home.stickyBoard` | Sticky Board card | Stores canvas | Home (a card in the configurable set, available in Customize, off by default) |  |
| `home.strawHat` | Straw Hat Pirates card | Command canvas | Home (a card in the configurable set, available in Customize, off by default) |  |
| `home.tasks` | Tasks card | Command canvas | Home (a card in the configurable set, available in Customize, off by default) |  |
| `home.tools` | Tools card | Stores canvas | Home (a card in the configurable set, available in Customize, off by default) |  |
| `home.updates` | Updates card | Engineering canvas | Home (a card in the configurable set, available in Customize, off by default) |  |
| `home.vault` | Vault card | Stores canvas | Home (a card in the configurable set, available in Customize, off by default) |  |
| `home.vegapunk` | Vegapunk card | Command canvas | Home (Vegapunk Phase 6: a card in the configurable set, available in Customize, off by default. It shows how many calls wait on the captain and the first few, from the same fleet read as the page, and only reads while the card is on screen; a failed read says the count is not known rather than showing none) |  |
| `home.whiteboard` | Whiteboard card | Stores canvas | Home (a card in the configurable set, available in Customize, off by default) |  |

## Main menu items

Every actionable item in the real menu bar, read from `AppDelegate.buildMenu(installing: false)`.

| ID | Feature | Today | New shell | Evidence |
|---|---|---|---|---|
| `menu.App/About Grand Line` | App > About Grand Line | no shortcut | Main menu › App (unchanged) |  |
| `menu.App/Hide Grand Line` | App > Hide Grand Line | shortcut ⌘H | Main menu › App (unchanged) |  |
| `menu.App/Hide Others` | App > Hide Others | shortcut ⌥⌘H | Main menu › App (unchanged) |  |
| `menu.App/Quit Grand Line` | App > Quit Grand Line | shortcut ⌘Q | Main menu › App (unchanged) |  |
| `menu.App/Services` | App > Services | no shortcut | Main menu › App (unchanged) |  |
| `menu.App/Settings…` | App > Settings… | shortcut ⌘, | Main menu › App (unchanged; selects the Settings module) |  |
| `menu.App/Show All` | App > Show All | no shortcut | Main menu › App (unchanged) |  |
| `menu.Edit/Clipboard History…` | Edit > Clipboard History… | shortcut ⇧⌘V | Main menu › Edit (unchanged; hidden while Settings > Capture's clipboard history is off, the default) |  |
| `menu.Edit/Copy` | Edit > Copy | shortcut ⌘C | Main menu › Edit (FA-UX-10: on Secrets with a row selected and no field editing, the row's password; greyed out there for a secure note) |  |
| `menu.Edit/Copy User Name` | Edit > Copy User Name | shortcut ⌥⌘C | Main menu › Edit (FA-UX-10: the selected Secrets row's user name; greyed out on every other page) |  |
| `menu.Edit/Cut` | Edit > Cut | shortcut ⌘X | Main menu › Edit (unchanged) |  |
| `menu.Edit/Find in Terminal` | Edit > Find in Terminal | no shortcut | Main menu › Edit (unchanged) |  |
| `menu.Edit/Find…` | Edit > Find… | shortcut ⌘F | Main menu › Edit (unchanged) |  |
| `menu.Edit/Paste` | Edit > Paste | shortcut ⌘V | Main menu › Edit (unchanged) |  |
| `menu.Edit/Redo` | Edit > Redo | shortcut ⇧⌘Z | Main menu › Edit (FA-UX-06: sends `redo:` down the responder chain, so a text field's editor answers first and the window's undo stack after that) |  |
| `menu.Edit/Search…` | Edit > Search… | shortcut ⌘K | Main menu › Edit (unchanged; opens the toolbar search's ⌘K palette) |  |
| `menu.Edit/Select All` | Edit > Select All | shortcut ⌘A | Main menu › Edit (unchanged) |  |
| `menu.Edit/Undo` | Edit > Undo | shortcut ⌘Z | Main menu › Edit (FA-UX-06: sends `undo:` down the responder chain; outside a text field it brings back the last thing moved to the Trash, from any page) |  |
| `menu.File/Capture Screen Region…` | File > Capture Screen Region… | shortcut ⇧⌘S | Main menu › File (unchanged) |  |
| `menu.File/Copy Board as Image` | File > Copy Board as Image | no shortcut | Main menu › File (unchanged) |  |
| `menu.File/Hide Snippet List` | File > Hide Snippet List | shortcut ⌘B | Main menu › File (unchanged) |  |
| `menu.File/New Task…` | File > New Task… | shortcut ⌘N | Main menu › File (unchanged) |  |
| `menu.File/Run Snippet` | File > Run Snippet | shortcut ⌘R | Main menu › File (unchanged) |  |
| `menu.Go/All Destinations…` | Go > All Destinations… | shortcut ⇧⌘D | Main menu › Go (reveals and focuses the sidebar, which is the whole map) |  |
| `menu.Go/Automation` | Go > Automation | no shortcut | Main menu › Go (lists the sidebar modules; this item opens Setup › Automation) |  |
| `menu.Go/Console` | Go > Console | no shortcut | Main menu › Go (lists the sidebar modules; this item opens Console) |  |
| `menu.Go/Dictation` | Go > Dictation | no shortcut | Main menu › Go (lists the sidebar modules; this item opens Dictation) |  |
| `menu.Go/Docs` | Go > Docs | no shortcut | Main menu › Go (lists the sidebar modules; this item opens Knowledge › Docs) |  |
| `menu.Go/Health` | Go > Health | no shortcut | Main menu › Go (lists the sidebar modules; this item opens Health) |  |
| `menu.Go/Home` | Go > Home | shortcut ⌘1 | Main menu › Go (⌘1-⌘6 select the first six sidebar items - Home, Tasks, Crew, Connections, Console, Knowledge - and the space names become sidebar sections) |  |
| `menu.Go/Hosts` | Go > Hosts | no shortcut | Main menu › Go (lists the sidebar modules; this item opens Connections › Hosts) |  |
| `menu.Go/Kubernetes` | Go > Kubernetes | no shortcut | Main menu › Go (lists the sidebar modules; this item opens Kubernetes) |  |
| `menu.Go/Notebook` | Go > Notebook | no shortcut | Main menu › Go (lists the sidebar modules; this item opens Knowledge › Notebook) |  |
| `menu.Go/Postmortems` | Go > Postmortems | no shortcut | Main menu › Go (lists the sidebar modules; this item opens Runbooks › Postmortems) |  |
| `menu.Go/Review` | Go > Review | no shortcut | Main menu › Go (lists the sidebar modules; this item opens Crew › Review) |  |
| `menu.Go/Runbooks` | Go > Runbooks | no shortcut | Main menu › Go (lists the sidebar modules; this item opens Runbooks › Runbooks) |  |
| `menu.Go/Schedules` | Go > Schedules | no shortcut | Main menu › Go (lists the sidebar modules; this item opens Schedules) |  |
| `menu.Go/Settings` | Go > Settings | no shortcut | Main menu › Go (lists the sidebar modules; this item opens Settings) |  |
| `menu.Go/Sticky Board` | Go > Sticky Board | no shortcut | Main menu › Go (lists the sidebar modules; this item opens Sticky Board) |  |
| `menu.Go/Tasks` | Go > Tasks | no shortcut | Main menu › Go (lists the sidebar modules; this item opens Tasks) |  |
| `menu.Go/Toggle Sidebar` | Go > Toggle Sidebar | shortcut ⌥⌘S | Main menu › Go (toggles the workspace sidebar on every page - R2-UX-09; a page's own column is Toggle Page Column) |  |
| `menu.Go/Toggle Inspector` | Go > Toggle Inspector | shortcut ⌥⌘I | Main menu › Go (R5-UX-09: the platform's inspector chord, sidebar layout only, for the toolbar's inspector button) |  |
| `menu.Go/Switch Between Terminal and SRE Lead` | Go > Switch Between Terminal and SRE Lead | shortcut ⌘J | Main menu › Go (`fm/grandline-sre-lead-redesign`: moves the keyboard between a host page's terminal and its SRE Lead composer, opening the pane on the way) |  |
| `menu.Go/Tools` | Go > Tools | no shortcut | Main menu › Go (lists the sidebar modules; this item opens Tools) |  |
| `menu.Go/Updates` | Go > Updates | no shortcut | Main menu › Go (lists the sidebar modules; this item opens Setup › Updates) |  |
| `menu.Go/Whiteboard` | Go > Whiteboard | no shortcut | Main menu › Go (lists the sidebar modules; this item opens Whiteboard) |  |
| `menu.Go/Ask the crew` | Go > Ask the crew | no shortcut | Main menu › Go (R2-UX-02: the sidebar layout's Go menu row for Crew › Ask the crew, indented under Crew) |  |
| `menu.Go/Automic Vault` | Go > Automic Vault | no shortcut | Main menu › Go (R2-UX-02: the sidebar layout's Go menu row for Secrets › Automic Vault, indented under Secrets) |  |
| `menu.Go/Board` | Go > Board | no shortcut | Main menu › Go (R2-UX-02: the sidebar layout's Go menu row for Tasks › Board, indented under Tasks) |  |
| `menu.Go/Calendar` | Go > Calendar | shortcut ⌘0 | Main menu › Go (R2-UX-02: the sidebar layout's Go menu row for the Calendar row, which opens Tasks › Calendar as the row does; R4-UX-01 gives it ⌘0, and Tasks' own Calendar tab is left to this item rather than listed twice) |  |
| `menu.Go/Cluster` | Go > Cluster | no shortcut | Main menu › Go (R2-UX-02: the sidebar layout's Go menu row for Kubernetes › Cluster, indented under Kubernetes) |  |
| `menu.Go/Code` | Go > Code | no shortcut | Main menu › Go (R2-UX-02: the sidebar layout's Go menu row for the Code module, which opens it as its sidebar row does) |  |
| `menu.Go/Commands` | Go > Commands | no shortcut | Main menu › Go (R2-UX-02: the sidebar layout's Go menu row for Connections › Commands, indented under Connections) |  |
| `menu.Go/Connections` | Go > Connections | no shortcut | Main menu › Go (R2-UX-02: the sidebar layout's Go menu row for the Connections module, which opens it as its sidebar row does) |  |
| `menu.Go/Crew` | Go > Crew | no shortcut | Main menu › Go (R2-UX-02: the sidebar layout's Go menu row for the Crew module, which opens it as its sidebar row does) |  |
| `menu.Go/GitHub sync` | Go > GitHub sync | no shortcut | Main menu › Go (R2-UX-02: the sidebar layout's Go menu row for Setup › GitHub sync, indented under Setup) |  |
| `menu.Go/In flight` | Go > In flight | no shortcut | Main menu › Go (R2-UX-02: the sidebar layout's Go menu row for Crew › In flight, indented under Crew) |  |
| `menu.Go/Keys` | Go > Keys | no shortcut | Main menu › Go (R2-UX-02: the sidebar layout's Go menu row for Connections › Keys, indented under Connections) |  |
| `menu.Go/Knowledge` | Go > Knowledge | no shortcut | Main menu › Go (R2-UX-02: the sidebar layout's Go menu row for the Knowledge module, which opens it as its sidebar row does) |  |
| `menu.Go/List` | Go > List | no shortcut | Main menu › Go (R2-UX-02: the sidebar layout's Go menu row for Tasks › List, indented under Tasks) |  |
| `menu.Go/Log Tail` | Go > Log Tail | no shortcut | Main menu › Go (R2-UX-02: the sidebar layout's Go menu row for Kubernetes › Log Tail, indented under Kubernetes) |  |
| `menu.Go/Log` | Go > Log | no shortcut | Main menu › Go (R2-UX-02: the sidebar layout's Go menu row for Crew › Log, indented under Crew) |  |
| `menu.Go/Logs` | Go > Logs | no shortcut | Main menu › Go (R2-UX-02: the sidebar layout's Go menu row for the Logs module, which opens it as its sidebar row does) |  |
| `menu.Go/Needs you` | Go > Needs you | no shortcut | Main menu › Go (R2-UX-02: the sidebar layout's Go menu row for Crew › Needs you, indented under Crew) |  |
| `menu.Go/Reading list` | Go > Reading list | no shortcut | Main menu › Go (R2-UX-02: the sidebar layout's Go menu row for Knowledge › Reading list, indented under Knowledge) |  |
| `menu.Go/Secrets` | Go > Secrets | no shortcut | Main menu › Go (R2-UX-02: the sidebar layout's Go menu row for the Secrets module, which opens it as its sidebar row does) |  |
| `menu.Go/DevOps Hub` | Go > DevOps Hub | no shortcut | Main menu › Go (the sidebar layout's Go menu row for the DevOps Hub module; it takes no ⌘ number, so Kubernetes keeps ⌘8 and Logs ⌘9) |  |
| `menu.Go/Setup steps` | Go > Setup steps | no shortcut | Main menu › Go (R2-UX-02: the sidebar layout's Go menu row for Setup › Setup steps, indented under Setup) |  |
| `menu.Go/Setup` | Go > Setup | no shortcut | Main menu › Go (R2-UX-02: the sidebar layout's Go menu row for the Setup module, which opens it as its sidebar row does) |  |
| `menu.Go/Snippets` | Go > Snippets | no shortcut | Main menu › Go (R2-UX-02: the sidebar layout's Go menu row for Connections › Snippets, indented under Connections) |  |
| `menu.Go/Weekly review` | Go > Weekly review | no shortcut | Main menu › Go (R2-UX-02: the sidebar layout's Go menu row for Tasks › Weekly review, indented under Tasks) |  |
| `menu.Go/Next Tab` | Go > Next Tab | shortcut ⇧⌘] | Main menu › Go (R2-UX-03, the sidebar layout's: the showing module's next tab) |  |
| `menu.Go/Previous Tab` | Go > Previous Tab | shortcut ⇧⌘[ | Main menu › Go (R2-UX-03, the sidebar layout's: the showing module's previous tab) |  |
| `menu.Go/Tab 1` | Go > Tab 1 | shortcut ⌃1 | Main menu › Go (S21, a hidden row: the showing module's tab 1, in both window layouts) |  |
| `menu.Go/Tab 2` | Go > Tab 2 | shortcut ⌃2 | Main menu › Go (S21, a hidden row: the showing module's tab 2, in both window layouts) |  |
| `menu.Go/Tab 3` | Go > Tab 3 | shortcut ⌃3 | Main menu › Go (S21, a hidden row: the showing module's tab 3, in both window layouts) |  |
| `menu.Go/Tab 4` | Go > Tab 4 | shortcut ⌃4 | Main menu › Go (S21, a hidden row: the showing module's tab 4, in both window layouts) |  |
| `menu.Go/Tab 5` | Go > Tab 5 | shortcut ⌃5 | Main menu › Go (S21, a hidden row: the showing module's tab 5, in both window layouts) |  |
| `menu.Go/Tab 6` | Go > Tab 6 | shortcut ⌃6 | Main menu › Go (S21, a hidden row: the showing module's tab 6, in both window layouts) |  |
| `menu.Go/Tab 7` | Go > Tab 7 | shortcut ⌃7 | Main menu › Go (S21, a hidden row: the showing module's tab 7, in both window layouts) |  |
| `menu.Go/Tab 8` | Go > Tab 8 | shortcut ⌃8 | Main menu › Go (S21, a hidden row: the showing module's tab 8, in both window layouts) |  |
| `menu.Go/Tab 9` | Go > Tab 9 | shortcut ⌃9 | Main menu › Go (S21, a hidden row: the showing module's tab 9, in both window layouts) |  |
| `menu.Go/Toggle Page Column` | Go > Toggle Page Column | shortcut ⌥⇧⌘S | Main menu › Go (R2-UX-09, the sidebar layout's: the showing page's own column - Notebook's Pages, Settings' categories, Schedules' list) |  |
| `menu.Go/Vegapunk` | Go > Vegapunk | no shortcut | Main menu › Go (the sidebar layout's Go menu row for the Vegapunk module; it takes no ⌘ number, so Crew keeps ⌘3) |  |
| `menu.Help/Keyboard Shortcuts…` | Help > Keyboard Shortcuts… | shortcut ⇧⌘/ | Main menu › Help (unchanged) |  |
| `menu.Help/Shortcuts for This Page` | Help > Shortcuts for This Page | shortcut ⌘/ | Main menu › Help (R5-UX-03: the chords for the page on screen and the few that work everywhere, with a button to the full list) |  |
| `menu.Help/Manual Checks` | Help > Manual Checks | no shortcut | Main menu › Help (unchanged) |  |
| `menu.Hosts/Manage Snippets…` | Hosts > Manage Snippets… | shortcut ⌥⌘P | Main menu › Hosts (unchanged; its items target Connections and Console) |  |
| `menu.Hosts/Manage SSH Keys…` | Hosts > Manage SSH Keys… | shortcut ⇧⌘K | Main menu › Hosts (unchanged; its items target Connections and Console) |  |
| `menu.Hosts/New Host…` | Hosts > New Host… | shortcut ⌃⌘N | Main menu › Hosts (unchanged; its items target Connections and Console) |  |
| `menu.Hosts/New Snippet…` | Hosts > New Snippet… | shortcut ⌥⌘N | Main menu › Hosts (unchanged; its items target Connections and Console) |  |
| `menu.Hosts/New SSH Key…` | Hosts > New SSH Key… | shortcut ⇧⌘N | Main menu › Hosts (unchanged; its items target Connections and Console) |  |
| `menu.Hosts/Next Session` | Hosts > Next Session | shortcut ⌘] | Main menu › Hosts (unchanged; its items target Connections and Console) |  |
| `menu.Hosts/Previous Session` | Hosts > Previous Session | shortcut ⌘[ | Main menu › Hosts (unchanged; its items target Connections and Console) |  |
| `menu.Hosts/Quick Connect` | Hosts > Quick Connect | no shortcut | Main menu › Hosts (unchanged; its items target Connections and Console) |  |
| `menu.Hosts/Session 1` | Hosts > Session 1 | shortcut ⌃⌘1 | Main menu › Hosts (unchanged; its items target Connections and Console) |  |
| `menu.Hosts/Session 2` | Hosts > Session 2 | shortcut ⌃⌘2 | Main menu › Hosts (unchanged; its items target Connections and Console) |  |
| `menu.Hosts/Session 3` | Hosts > Session 3 | shortcut ⌃⌘3 | Main menu › Hosts (unchanged; its items target Connections and Console) |  |
| `menu.Hosts/Session 4` | Hosts > Session 4 | shortcut ⌃⌘4 | Main menu › Hosts (unchanged; its items target Connections and Console) |  |
| `menu.Hosts/Session 5` | Hosts > Session 5 | shortcut ⌃⌘5 | Main menu › Hosts (unchanged; its items target Connections and Console) |  |
| `menu.Hosts/Session 6` | Hosts > Session 6 | shortcut ⌃⌘6 | Main menu › Hosts (unchanged; its items target Connections and Console) |  |
| `menu.Hosts/Session 7` | Hosts > Session 7 | shortcut ⌃⌘7 | Main menu › Hosts (unchanged; its items target Connections and Console) |  |
| `menu.Hosts/Session 8` | Hosts > Session 8 | shortcut ⌃⌘8 | Main menu › Hosts (unchanged; its items target Connections and Console) |  |
| `menu.Hosts/Session 9` | Hosts > Session 9 | shortcut ⌃⌘9 | Main menu › Hosts (unchanged; its items target Connections and Console) |  |
| `menu.Hosts/Show Hosts` | Hosts > Show Hosts | shortcut ⌃⌘S | Main menu › Hosts (unchanged; its items target Connections and Console) |  |
| `menu.Log Analyzer/Analyze Clipboard` | Log Analyzer > Analyze Clipboard | no shortcut | Main menu › Log Analyzer (unchanged; targets Logs) |  |
| `menu.Log Analyzer/Copy Analysis` | Log Analyzer > Copy Analysis | shortcut ⇧⌘C | Main menu › Log Analyzer (unchanged; targets Logs) |  |
| `menu.Log Analyzer/Create RCA` | Log Analyzer > Create RCA | shortcut ⇧⌘A | Main menu › Log Analyzer (unchanged; targets Logs) |  |
| `menu.Log Analyzer/Investigate Further` | Log Analyzer > Investigate Further | shortcut ⇧⌘I | Main menu › Log Analyzer (unchanged; targets Logs) |  |
| `menu.Log Analyzer/Open Log Analyzer` | Log Analyzer > Open Log Analyzer | shortcut ⇧⌘L | Main menu › Log Analyzer (unchanged; targets Logs) |  |
| `menu.Log Analyzer/Send Top Command to Terminal` | Log Analyzer > Send Top Command to Terminal | shortcut ⇧⌘T | Main menu › Log Analyzer (unchanged; targets Logs) |  |
| `menu.Tasks/Capture…` | Tasks > Capture… | shortcut ⌥Space | Main menu › Tasks (unchanged) |  |
| `menu.Tasks/New Follow-up…` | Tasks > New Follow-up… | shortcut ⇧⌘F | Main menu › Tasks (unchanged) |  |
| `menu.Tasks/New Project…` | Tasks > New Project… | no shortcut | Main menu › Tasks (unchanged) |  |
| `menu.Tasks/New Task…` | Tasks > New Task… | no shortcut | Main menu › Tasks (unchanged) |  |
| `menu.Tasks/Weekly Review` | Tasks > Weekly Review | no shortcut | Main menu › Tasks (unchanged) |  |
| `menu.Tasks/Grab Text from Screen` | Tasks > Grab Text from Screen | shortcut ⌥⌘7 | Main menu › Tasks (F-06 of full review 4: ScreenRegionCapture plus Vision, also the capture panel's ⌘7 tile) |  |
| `menu.Window/Bring All to Front` | Window > Bring All to Front | no shortcut | Main menu › Window (unchanged) |  |
| `menu.Window/Customize Toolbar…` | Window > Customize Toolbar… | no shortcut | Main menu › Window, in the sidebar layout only (R2-ARCH-06: the system's toolbar customisation sheet, saved to `AppDefaults` rather than autosaved; a right click on the toolbar offers it too) |  |
| `menu.Window/Show Toolbar Names` | Window > Show Toolbar Names | no shortcut | Main menu › Window, beside Customize Toolbar (the shortcut icons' names under their glyphs, drawn by the toolbar itself; replaced the system's Icon and Text / Icon Only choice, which reserved a label row under every item) |  |
| `menu.Window/Minimize` | Window > Minimize | shortcut ⌘M | Main menu › Window (unchanged) |  |
| `menu.Window/Zoom` | Window > Zoom | no shortcut | Main menu › Window (unchanged) |  |
| `menu.Window/Focus Timer in Its Own Window` | Window > Focus Timer in Its Own Window | no shortcut | Main menu › Window (F-15 of full review 4: the timer chip's ring panel in a floating window) |  |
| `menu.Window/Open Page in New Window` | Window > Open Page in New Window | shortcut ⌥⌘O | Main menu › Window (F-15 of full review 4: Notebook, Sticky Board or Console; also on those sidebar rows' menus) |  |

## Keyboard shortcuts

The Help menu's shortcut catalog: every menu chord, plus the configurable terminal and dictation bindings.

| ID | Feature | Today | New shell | Evidence |
|---|---|---|---|---|
| `key.dictation` | Dictation hotkey | system-wide; configurable on the Dictation page | System (global hotkey, unchanged; configured on Dictation, and in Settings › Shortcuts since T5) |  |
| `key.terminal.closePane` | Terminal shortcut: Close pane | Console tabs and panes; configurable in Settings > Terminal | Console (unchanged chord; recorded in Settings › Shortcuts since T7, which checks it for clashes - Settings › Terminal links there) |  |
| `key.terminal.focusNextPane` | Terminal shortcut: Focus next pane | Console tabs and panes; configurable in Settings > Terminal | Console (unchanged chord; recorded in Settings › Shortcuts since T7, which checks it for clashes - Settings › Terminal links there) |  |
| `key.terminal.focusPreviousPane` | Terminal shortcut: Focus previous pane | Console tabs and panes; configurable in Settings > Terminal | Console (unchanged chord; recorded in Settings › Shortcuts since T7, which checks it for clashes - Settings › Terminal links there) |  |
| `key.terminal.nextTab` | Terminal shortcut: Next tab | Console tabs and panes; configurable in Settings > Terminal | Console (unchanged chord; recorded in Settings › Shortcuts since T7, which checks it for clashes - Settings › Terminal links there) |  |
| `key.terminal.previousTab` | Terminal shortcut: Previous tab | Console tabs and panes; configurable in Settings > Terminal | Console (unchanged chord; recorded in Settings › Shortcuts since T7, which checks it for clashes - Settings › Terminal links there) |  |
| `key.terminal.splitDown` | Terminal shortcut: Split down | Console tabs and panes; configurable in Settings > Terminal | Console (unchanged chord; recorded in Settings › Shortcuts since T7, which checks it for clashes - Settings › Terminal links there) |  |
| `key.terminal.splitLeft` | Terminal shortcut: Split left | Console tabs and panes; configurable in Settings > Terminal | Console (unchanged chord; recorded in Settings › Shortcuts since T7, which checks it for clashes - Settings › Terminal links there) |  |
| `key.terminal.splitRight` | Terminal shortcut: Split right | Console tabs and panes; configurable in Settings > Terminal | Console (unchanged chord; recorded in Settings › Shortcuts since T7, which checks it for clashes - Settings › Terminal links there) |  |
| `key.terminal.zoomPane` | Terminal shortcut: Zoom pane | Console tabs and panes; configurable in Settings > Terminal | Console (unchanged chord; recorded in Settings › Shortcuts since T7, which checks it for clashes - Settings › Terminal links there) |  |
| `key.⇧⌘/` | ⇧⌘/ - Keyboard Shortcuts… | Help menu | Main menu › Help (unchanged chord) |  |
| `key.⌘/` | ⌘/ - Help: Shortcuts for This Page | Not in the app | Main menu › Help (R5-UX-03, both layouts) |  |
| `key.⇧⌘A` | ⇧⌘A - Create RCA | Log Analyzer menu | Main menu › Log Analyzer (unchanged chord) |  |
| `key.⇧⌘C` | ⇧⌘C - Copy Analysis | Log Analyzer menu | Main menu › Log Analyzer (unchanged chord) |  |
| `key.⇧⌘D` | ⇧⌘D - All Destinations… | Go menu | Sidebar (reveals and focuses the sidebar, which is the whole map) |  |
| `key.⇧⌘F` | ⇧⌘F - New Follow-up… | Tasks menu | Main menu › Tasks (unchanged chord) |  |
| `key.⇧⌘I` | ⇧⌘I - Investigate Further | Log Analyzer menu | Main menu › Log Analyzer (unchanged chord) |  |
| `key.⇧⌘K` | ⇧⌘K - Manage SSH Keys… | Hosts menu | Main menu › Hosts (unchanged chord) |  |
| `key.⇧⌘L` | ⇧⌘L - Open Log Analyzer | Log Analyzer menu | Main menu › Log Analyzer (unchanged chord) |  |
| `key.⇧⌘N` | ⇧⌘N - New SSH Key… | Hosts menu | Main menu › Hosts (unchanged chord) |  |
| `key.⇧⌘S` | ⇧⌘S - Capture Screen Region… | File menu | Main menu › File (unchanged chord) |  |
| `key.⇧⌘T` | ⇧⌘T - Send Top Command to Terminal | Log Analyzer menu | Main menu › Log Analyzer (unchanged chord) |  |
| `key.⇧⌘V` | ⇧⌘V - Clipboard History… | Edit menu | Main menu › Edit (unchanged chord; hidden while Settings > Capture's clipboard history is off, the default) |  |
| `key.⌃⌘1` | ⌃⌘1 - Session 1 | Hosts menu | Main menu › Hosts (unchanged chord) |  |
| `key.⌃⌘2` | ⌃⌘2 - Session 2 | Hosts menu | Main menu › Hosts (unchanged chord) |  |
| `key.⌃⌘3` | ⌃⌘3 - Session 3 | Hosts menu | Main menu › Hosts (unchanged chord) |  |
| `key.⌃1` | Go: Tab 1 | Go menu (hidden row) | Main menu › Go (S21, the showing module's tab 1; listed on the page's ⌘/ sheet) |  |
| `key.⌃2` | Go: Tab 2 | Go menu (hidden row) | Main menu › Go (S21, the showing module's tab 2; listed on the page's ⌘/ sheet) |  |
| `key.⌃3` | Go: Tab 3 | Go menu (hidden row) | Main menu › Go (S21, the showing module's tab 3; listed on the page's ⌘/ sheet) |  |
| `key.⌃4` | Go: Tab 4 | Go menu (hidden row) | Main menu › Go (S21, the showing module's tab 4; listed on the page's ⌘/ sheet) |  |
| `key.⌃5` | Go: Tab 5 | Go menu (hidden row) | Main menu › Go (S21, the showing module's tab 5; listed on the page's ⌘/ sheet) |  |
| `key.⌃6` | Go: Tab 6 | Go menu (hidden row) | Main menu › Go (S21, the showing module's tab 6; listed on the page's ⌘/ sheet) |  |
| `key.⌃7` | Go: Tab 7 | Go menu (hidden row) | Main menu › Go (S21, the showing module's tab 7; listed on the page's ⌘/ sheet) |  |
| `key.⌃8` | Go: Tab 8 | Go menu (hidden row) | Main menu › Go (S21, the showing module's tab 8; listed on the page's ⌘/ sheet) |  |
| `key.⌃9` | Go: Tab 9 | Go menu (hidden row) | Main menu › Go (S21, the showing module's tab 9; listed on the page's ⌘/ sheet) |  |
| `key.⌃⌘4` | ⌃⌘4 - Session 4 | Hosts menu | Main menu › Hosts (unchanged chord) |  |
| `key.⌃⌘5` | ⌃⌘5 - Session 5 | Hosts menu | Main menu › Hosts (unchanged chord) |  |
| `key.⌃⌘6` | ⌃⌘6 - Session 6 | Hosts menu | Main menu › Hosts (unchanged chord) |  |
| `key.⌃⌘7` | ⌃⌘7 - Session 7 | Hosts menu | Main menu › Hosts (unchanged chord) |  |
| `key.⌃⌘8` | ⌃⌘8 - Session 8 | Hosts menu | Main menu › Hosts (unchanged chord) |  |
| `key.⌃⌘9` | ⌃⌘9 - Session 9 | Hosts menu | Main menu › Hosts (unchanged chord) |  |
| `key.⌃⌘N` | ⌃⌘N - New Host… | Hosts menu | Main menu › Hosts (unchanged chord) |  |
| `key.⌃⌘S` | ⌃⌘S - Show Hosts | Hosts menu | Main menu › Hosts (unchanged chord) |  |
| `key.⌘,` | ⌘, - Settings… | Grand Line menu | Main menu › App (unchanged chord) |  |
| `key.⌘1` | ⌘1 - Home | Go menu | Main menu › Go (R2-UX-03: the sidebar layout's ⌘1-⌘9 open the first nine sidebar items - ⌘1 is Home on Operator; on Console, a host page and Tools the chords pick that page's own tab)  |  |
| `key.⌘2` | ⌘2 - Command | Go menu | Main menu › Go (R2-UX-03: the sidebar layout's ⌘1-⌘9 open the first nine sidebar items - ⌘2 is Tasks on Operator; on Console, a host page and Tools the chords pick that page's own tab)  |  |
| `key.⌘3` | ⌘3 - Operations | Go menu | Main menu › Go (R2-UX-03: the sidebar layout's ⌘1-⌘9 open the first nine sidebar items - ⌘3 is Crew on Operator; on Console, a host page and Tools the chords pick that page's own tab)  |  |
| `key.⌘4` | ⌘4 - Stores | Go menu | Main menu › Go (R2-UX-03: the sidebar layout's ⌘1-⌘9 open the first nine sidebar items - ⌘4 is Connections on Operator; on Console, a host page and Tools the chords pick that page's own tab)  |  |
| `key.⌘5` | ⌘5 - Engineering | Go menu | Main menu › Go (R2-UX-03: the sidebar layout's ⌘1-⌘9 open the first nine sidebar items - ⌘5 is Console on Operator; on Console, a host page and Tools the chords pick that page's own tab)  |  |
| `key.⌘6` | ⌘6 - the sixth sidebar item | Go menu (sidebar layout) | Main menu › Go (R2-UX-03: ⌘1-⌘9 open the first nine sidebar items in its order; a hidden module gives its number to the next one down) |  |
| `key.⌘7` | ⌘7 - the seventh sidebar item | Go menu (sidebar layout) | Main menu › Go (R2-UX-03: ⌘1-⌘9 open the first nine sidebar items in its order; a hidden module gives its number to the next one down) |  |
| `key.⌘8` | ⌘8 - the eighth sidebar item | Go menu (sidebar layout) | Main menu › Go (R2-UX-03: ⌘1-⌘9 open the first nine sidebar items in its order; a hidden module gives its number to the next one down) |  |
| `key.⌘9` | ⌘9 - the ninth sidebar item | Go menu (sidebar layout) | Main menu › Go (R2-UX-03: ⌘1-⌘9 open the first nine sidebar items in its order; a hidden module gives its number to the next one down) |  |
| `key.⌘0` | ⌘0 - Calendar | Go menu (sidebar layout) | Main menu › Go (R4-UX-01: the Calendar takes the digit after ⌘9, so ⌘1-⌘9 stay where they were; nothing on Console, a host page or Tools claims it) |  |
| `key.⌘{` | ⇧⌘[ - Previous Tab | Go menu (sidebar layout) | Main menu › Go (R2-UX-03: the showing module's previous tab; Console's and Tools' own tabs keep the chord while they show) |  |
| `key.⌘}` | ⇧⌘] - Next Tab | Go menu (sidebar layout) | Main menu › Go (R2-UX-03: the showing module's next tab; Console's and Tools' own tabs keep the chord while they show) |  |
| `key.⌥⇧⌘S` | ⌥⇧⌘S - Toggle Page Column | Go menu (sidebar layout) | Main menu › Go (R2-UX-09: a page's own column, now that ⌥⌘S is always the sidebar) |  |
| `key.⌘[` | ⌘[ - Previous Session | Hosts menu | Main menu › Hosts (unchanged chord) |  |
| `key.⌘]` | ⌘] - Next Session | Hosts menu | Main menu › Hosts (unchanged chord) |  |
| `key.⌘A` | ⌘A - Select All | Edit menu | Main menu › Edit (unchanged chord) |  |
| `key.⌘B` | ⌘B - Hide Snippet List | File menu | Main menu › File (unchanged chord) |  |
| `key.⌘C` | ⌘C - Copy | Edit menu | Main menu › Edit (unchanged chord; FA-UX-10: on Secrets, the selected row's password) |  |
| `key.⌘F` | ⌘F - Find… | Edit menu | Main menu › Edit (unchanged chord) |  |
| `key.⌘H` | ⌘H - Hide Grand Line | Grand Line menu | Main menu › App (unchanged chord) |  |
| `key.⌘J` | ⌘J - Go: Switch Between Terminal and SRE Lead | Go menu | Main menu › Go (`fm/grandline-sre-lead-redesign`, host pages) |  |
| `key.⌘K` | ⌘K - Search… | Edit menu | Main menu › Edit (unchanged chord) |  |
| `key.⌘M` | ⌘M - Minimize | Window menu | Main menu › Window (unchanged chord) |  |
| `key.⌘N` | ⌘N - New Task… | File menu | Main menu › File (unchanged chord) |  |
| `key.⌘Q` | ⌘Q - Quit Grand Line | Grand Line menu | Main menu › App (unchanged chord) |  |
| `key.⌘R` | ⌘R - Run Snippet | File menu | Main menu › File (unchanged chord) |  |
| `key.⌘V` | ⌘V - Paste | Edit menu | Main menu › Edit (unchanged chord) |  |
| `key.⌘Z` | ⌘Z - Undo | Edit menu | Main menu › Edit (FA-UX-06) |  |
| `key.⇧⌘Z` | ⇧⌘Z - Redo | Edit menu | Main menu › Edit (FA-UX-06) |  |
| `key.⌘X` | ⌘X - Cut | Edit menu | Main menu › Edit (unchanged chord) |  |
| `key.⌥Space` | ⌥Space - Capture… | Tasks menu | Main menu › Tasks (unchanged chord) |  |
| `key.⌥⌘C` | ⌥⌘C - Copy User Name | Edit menu | Main menu › Edit (FA-UX-10: the selected Secrets row's user name; ⇧⌘C was already Log Analyzer > Copy Analysis) |  |
| `key.⌥⌘H` | ⌥⌘H - Hide Others | Grand Line menu | Main menu › App (unchanged chord) |  |
| `key.⌥⌘N` | ⌥⌘N - New Snippet… | Hosts menu | Main menu › Hosts (unchanged chord) |  |
| `key.⌥⌘P` | ⌥⌘P - Manage Snippets… | Hosts menu | Main menu › Hosts (unchanged chord) |  |
| `key.⌥⌘S` | ⌥⌘S - Toggle Sidebar | Go menu | Main menu › Go (in the sidebar layout the workspace sidebar on every page - R2-UX-09, with a page's own column on ⌥⇧⌘S) |  |
| `key.⌥⌘I` | ⌥⌘I - Go: Toggle Inspector | Not in the app | Main menu › Go (R5-UX-09, sidebar layout) |  |
| `key.⌥⌘7` | ⌥⌘7 - Grab Text from Screen | Tasks menu | Main menu › Tasks (F-06 of full review 4) |  |
| `key.⌥⌘O` | ⌥⌘O - Open Page in New Window | Window menu | Main menu › Window (F-15 of full review 4) |  |

## Command palette

The ⌘K providers registered in `AppComposition.swift` (the app delegate, `main.swift` until R2-ARCH-02) and the action provider's verbs. "Switch to X" exists for every destination and is covered by the destination rows.

| ID | Feature | Today | New shell | Evidence |
|---|---|---|---|---|
| `palette.action.All Destinations…` | ⌘K verb: All Destinations… | ⌘K palette, Actions group | Toolbar (⌘K palette verb; now reveals the sidebar map) |  |
| `palette.action.Analyze Clipboard` | ⌘K verb: Analyze Clipboard | ⌘K palette, Actions group | Toolbar (⌘K palette verb, unchanged) |  |
| `palette.action.Ask the Crew` | ⌘K verb: Ask the Crew | ⌘K palette, Actions group | Toolbar (⌘K palette verb, unchanged) |  |
| `palette.action.Start \(project.name)` | ⌘K verb: Start a DevOps Hub project | ⌘K palette, Actions group, one per project | DevOps Hub (opens the project's page and starts its server) |  |
| `palette.action.Stop \(project.name)` | ⌘K verb: Stop a DevOps Hub project | ⌘K palette, Actions group, one per project | DevOps Hub (stops the project's server from any page) |  |
| `palette.action.Open \(project.name) in Browser` | ⌘K verb: open a DevOps Hub project in the default browser | ⌘K palette, Actions group, one per project | DevOps Hub (the same address the page shows) |  |
| `palette.action.Find in Terminal` | ⌘K verb: Find in Terminal | ⌘K palette, Actions group | Toolbar (⌘K palette verb, unchanged) |  |
| `palette.action.Lock Poneglyph` | ⌘K verb: Lock Poneglyph | ⌘K palette, Actions group | Toolbar (⌘K palette verb, unchanged) |  |
| `palette.action.Manage Snippets` | ⌘K verb: Manage Snippets | ⌘K palette, Actions group | Toolbar (⌘K palette verb, unchanged) |  |
| `palette.action.Manage SSH Keys` | ⌘K verb: Manage SSH Keys | ⌘K palette, Actions group | Toolbar (⌘K palette verb, unchanged) |  |
| `palette.action.New Code Snippet` | ⌘K verb: New Code Snippet | ⌘K palette, Actions group | Toolbar (⌘K palette verb, unchanged) |  |
| `palette.action.New Credential…` | ⌘K verb: New Credential… | ⌘K palette, Actions group | Toolbar (⌘K palette verb, unchanged) |  |
| `palette.action.New Follow-up…` | ⌘K verb: New Follow-up… | ⌘K palette, Actions group | Toolbar (⌘K palette verb, unchanged) |  |
| `palette.action.New Host…` | ⌘K verb: New Host… | ⌘K palette, Actions group | Toolbar (⌘K palette verb, unchanged) |  |
| `palette.action.New Project…` | ⌘K verb: New Project… | ⌘K palette, Actions group | Toolbar (⌘K palette verb, unchanged) |  |
| `palette.action.New Schedule…` | ⌘K verb: New Schedule… | ⌘K palette, Actions group | Toolbar (⌘K palette verb, unchanged) |  |
| `palette.action.New Snippet…` | ⌘K verb: New Snippet… | ⌘K palette, Actions group | Toolbar (⌘K palette verb, unchanged) |  |
| `palette.action.New SSH Key…` | ⌘K verb: New SSH Key… | ⌘K palette, Actions group | Toolbar (⌘K palette verb, unchanged) |  |
| `palette.action.New Sticky Note` | ⌘K verb: New Sticky Note | ⌘K palette, Actions group | Toolbar (⌘K palette verb, unchanged) |  |
| `palette.action.New Task…` | ⌘K verb: New Task… | ⌘K palette, Actions group | Toolbar (⌘K palette verb, unchanged) |  |
| `palette.action.Open Log Analyzer` | ⌘K verb: Open Log Analyzer | ⌘K palette, Actions group | Toolbar (⌘K palette verb, unchanged) |  |
| `palette.action.Quick Connect` | ⌘K verb: Quick Connect | ⌘K palette, Actions group | Toolbar (⌘K palette verb, unchanged) |  |
| `palette.action.Settings` | ⌘K verb: Settings | ⌘K palette, Actions group | Toolbar (⌘K palette verb, unchanged) |  |
| `palette.action.Weekly Review` | ⌘K verb: Weekly Review | ⌘K palette, Actions group | Toolbar (⌘K palette verb, unchanged) |  |
| `palette.provider.UnifiedSearchActionProvider` | ⌘K searches app verbs and Switch to every destination | ⌘K palette (Edit > Search…, the bar's search pill) | Toolbar (the search field opens the same ⌘K palette; this provider is unchanged) |  |
| `palette.provider.UnifiedSearchCommandProvider` | ⌘K searches saved DevOps commands (send to the terminal) | ⌘K palette (Edit > Search…, the bar's search pill) | Toolbar (the search field opens the same ⌘K palette; this provider is unchanged) |  |
| `palette.provider.UnifiedSearchDocsProvider` | ⌘K searches runbooks and postmortems | ⌘K palette (Edit > Search…, the bar's search pill) | Toolbar (the search field opens the same ⌘K palette; this provider is unchanged) |  |
| `palette.provider.UnifiedSearchHostProvider` | ⌘K searches saved hosts (connect) | ⌘K palette (Edit > Search…, the bar's search pill) | Toolbar (the search field opens the same ⌘K palette; this provider is unchanged) |  |
| `palette.provider.UnifiedSearchNotebookProvider` | ⌘K searches notebook pages | ⌘K palette (Edit > Search…, the bar's search pill) | Toolbar (the search field opens the same ⌘K palette; this provider is unchanged) |  |
| `palette.provider.UnifiedSearchReadingListProvider` | ⌘K searches saved links | ⌘K palette (Edit > Search…, the bar's search pill) | Toolbar (the search field opens the same ⌘K palette; this provider is unchanged) |  |
| `palette.provider.UnifiedSearchSessionProvider` | ⌘K searches live sessions (switch into one) | ⌘K palette (Edit > Search…, the bar's search pill) | Toolbar (the search field opens the same ⌘K palette; this provider is unchanged) |  |
| `palette.provider.UnifiedSearchShiftProvider` | ⌘K searches tasks, follow-ups and projects | ⌘K palette (Edit > Search…, the bar's search pill) | Toolbar (the search field opens the same ⌘K palette; this provider is unchanged) |  |
| `palette.provider.UnifiedSearchSnippetProvider` | ⌘K searches code snippets | ⌘K palette (Edit > Search…, the bar's search pill) | Toolbar (the search field opens the same ⌘K palette; this provider is unchanged) |  |
| `palette.provider.UnifiedSearchStickyNoteProvider` | ⌘K searches sticky notes | ⌘K palette (Edit > Search…, the bar's search pill) | Toolbar (the search field opens the same ⌘K palette; this provider is unchanged) |  |

## Deep links

The shell's public routes, the notification categories and buttons, the App Intents and the widgets.

| ID | Feature | Today | New shell | Evidence |
|---|---|---|---|---|
| `link.intent.GrandLineAskCrewIntent` | App Intent: Ask the Crew | Shortcuts, Spotlight, Siri | System (Shortcuts, unchanged) |  |
| `link.intent.GrandLineCopyCredentialIntent` | App Intent: Copy Credential | Shortcuts, Spotlight, Siri | System (Shortcuts, unchanged) |  |
| `link.intent.GrandLineNewNoteIntent` | App Intent: New Note (appends to a Notebook page) | Shortcuts, Spotlight, Siri | System (Shortcuts, unchanged) |  |
| `link.intent.GrandLineNewTaskIntent` | App Intent: New Task | Shortcuts, Spotlight, Siri | System (Shortcuts, unchanged) |  |
| `link.intent.GrandLineStartFocusTimerIntent` | App Intent: Start Focus Timer | Shortcuts, Spotlight, Siri | System (Shortcuts, unchanged) |  |
| `link.notification-action.fm.action.merge` | Notification button "Merge" | Notification Center banner action | System (Notification Center, unchanged; an opening button routes through the Navigator) |  |
| `link.notification-action.fm.action.open-fleet-task` | Notification button "Open task" | Notification Center banner action | System (Notification Center; a decision banner titles it "Answer" since the Bridge banners, and it routes through the Navigator either way) |  |
| `link.notification-action.fm.action.open-pr` | Notification button "Open PR" | Notification Center banner action | System (Notification Center, unchanged; an opening button routes through the Navigator) |  |
| `link.notification-action.fm.action.open-shift-follow-up` | Notification button "Open follow-up" | Notification Center banner action | System (Notification Center, unchanged; an opening button routes through the Navigator) |  |
| `link.notification-action.fm.action.open-shift-task` | Notification button "Open task" | Notification Center banner action | System (Notification Center, unchanged; an opening button routes through the Navigator) |  |
| `link.notification-action.fm.action.show-in-app` | Notification button "Show in app" | Notification Center banner action | System (Notification Center; since the Bridge banners the button is named for where it goes - Review, Open plus the Fleet page's place name, or Open Tasks - and still routes through the Navigator) |  |
| `link.notification-action.fm.action.snooze-follow-up-1h` | Notification button "Snooze 1h" | Notification Center banner action | System (Notification Center; titled "Snooze 1 hour" since the Bridge banners, the panel's own preset name) |  |
| `link.notification.fm.category.fleet-decision` | Notification category fm.category.fleet-decision | new (Bridge banners) - before it a decision posted under fm.category.fleet-task | System (Notification Center: a decision banner's buttons read Answer and Open plus the Fleet page's place name, the Bridge panel's own words; Answer routes as Open task does, through the Navigator) |  |
| `link.notification.fm.category.fleet-task` | Notification category fm.category.fleet-task | posted by FleetNotifier, ShiftDuePush and the PR scan | System (Notification Center, unchanged; routes through the Navigator) |  |
| `link.notification.fm.category.pr-ready` | Notification category fm.category.pr-ready | posted by FleetNotifier, ShiftDuePush and the PR scan | System (Notification Center, unchanged; routes through the Navigator) |  |
| `link.notification.fm.category.shift-follow-up` | Notification category fm.category.shift-follow-up | posted by FleetNotifier, ShiftDuePush and the PR scan | System (Notification Center, unchanged; routes through the Navigator) |  |
| `link.notification.fm.category.shift-task` | Notification category fm.category.shift-task | posted by FleetNotifier, ShiftDuePush and the PR scan | System (Notification Center, unchanged; routes through the Navigator) |  |
| `link.route.newCodeSnippetFromMenu` | Route `newCodeSnippetFromMenu` | AppShellController - called by menus, ⌘K, notifications, App Intents, menu bar extras or Home | Navigator (moved there in stage 2; since R2-ARCH-05 its callers reach it on `workspace.navigator` directly, with no shell forward) |  |
| `link.route.newCommandFromMenu` | Route `newCommandFromMenu` | AppShellController - called by menus, ⌘K, notifications, App Intents, menu bar extras or Home | Navigator (moved there in stage 2; since R2-ARCH-05 its callers reach it on `workspace.navigator` directly, with no shell forward) |  |
| `link.route.newContextualItem` | Route `newContextualItem` | AppShellController - called by menus, ⌘K, notifications, App Intents, menu bar extras or Home | Navigator (moved there in stage 2; since R2-ARCH-05 its callers reach it on `workspace.navigator` directly, with no shell forward) |  |
| `link.route.newCredentialFromMenu` | Route `newCredentialFromMenu` | AppShellController - called by menus, ⌘K, notifications, App Intents, menu bar extras or Home | Navigator (moved there in stage 2; since R2-ARCH-05 its callers reach it on `workspace.navigator` directly, with no shell forward) |  |
| `link.route.newHostFromMenu` | Route `newHostFromMenu` | AppShellController - called by menus, ⌘K, notifications, App Intents, menu bar extras or Home | Navigator (moved there in stage 2; since R2-ARCH-05 its callers reach it on `workspace.navigator` directly, with no shell forward) |  |
| `link.route.newKeyFromMenu` | Route `newKeyFromMenu` | AppShellController - called by menus, ⌘K, notifications, App Intents, menu bar extras or Home | Navigator (moved there in stage 2; since R2-ARCH-05 its callers reach it on `workspace.navigator` directly, with no shell forward) |  |
| `link.route.newNotebookPageFromMenu` | Route `newNotebookPageFromMenu` | AppShellController - called by menus, ⌘K, notifications, App Intents, menu bar extras or Home | Navigator (moved there in stage 2; since R2-ARCH-05 its callers reach it on `workspace.navigator` directly, with no shell forward) |  |
| `link.route.newRunbookFromMenu` | Route `newRunbookFromMenu` | AppShellController - called by menus, ⌘K, notifications, App Intents, menu bar extras or Home | Navigator (moved there in stage 2; since R2-ARCH-05 its callers reach it on `workspace.navigator` directly, with no shell forward) |  |
| `link.route.newSavedLinkFromMenu` | Route `newSavedLinkFromMenu` | AppShellController - called by menus, ⌘K, notifications, App Intents, menu bar extras or Home | Navigator (moved there in stage 2; since R2-ARCH-05 its callers reach it on `workspace.navigator` directly, with no shell forward) |  |
| `link.route.newWhiteboardBoardFromMenu` | Route `newWhiteboardBoardFromMenu` | AppShellController - called by menus, ⌘K, notifications, App Intents, menu bar extras or Home | Navigator (moved there in stage 2; since R2-ARCH-05 its callers reach it on `workspace.navigator` directly, with no shell forward) |  |
| `link.route.newScheduleFromMenu` | Route `newScheduleFromMenu` | AppShellController - called by menus, ⌘K, notifications, App Intents, menu bar extras or Home | Navigator (moved there in stage 2; since R2-ARCH-05 its callers reach it on `workspace.navigator` directly, with no shell forward) |  |
| `link.route.newShiftFollowUpFromMenu` | Route `newShiftFollowUpFromMenu` | AppShellController - called by menus, ⌘K, notifications, App Intents, menu bar extras or Home | Navigator (moved there in stage 2; since R2-ARCH-05 its callers reach it on `workspace.navigator` directly, with no shell forward) |  |
| `link.route.newShiftProjectFromMenu` | Route `newShiftProjectFromMenu` | AppShellController - called by menus, ⌘K, notifications, App Intents, menu bar extras or Home | Navigator (moved there in stage 2; since R2-ARCH-05 its callers reach it on `workspace.navigator` directly, with no shell forward) |  |
| `link.route.newShiftTaskFromMenu` | Route `newShiftTaskFromMenu` | AppShellController - called by menus, ⌘K, notifications, App Intents, menu bar extras or Home | Navigator (moved there in stage 2; since R2-ARCH-05 its callers reach it on `workspace.navigator` directly, with no shell forward) |  |
| `link.route.newSnippetFromMenu` | Route `newSnippetFromMenu` | AppShellController - called by menus, ⌘K, notifications, App Intents, menu bar extras or Home | Navigator (moved there in stage 2; since R2-ARCH-05 its callers reach it on `workspace.navigator` directly, with no shell forward) |  |
| `link.route.newStickyNoteFromMenu` | Route `newStickyNoteFromMenu` | AppShellController - called by menus, ⌘K, notifications, App Intents, menu bar extras or Home | Navigator (moved there in stage 2; since R2-ARCH-05 its callers reach it on `workspace.navigator` directly, with no shell forward) |  |
| `link.route.openCodeSnippet` | Route `openCodeSnippet` | AppShellController - called by menus, ⌘K, notifications, App Intents, menu bar extras or Home | Navigator (moved there in stage 2; since R2-ARCH-05 its callers reach it on `workspace.navigator` directly, with no shell forward) |  |
| `link.route.openCommandLibraryCommand` | Route `openCommandLibraryCommand` | AppShellController - called by menus, ⌘K, notifications, App Intents, menu bar extras or Home | Navigator (moved there in stage 2; since R2-ARCH-05 its callers reach it on `workspace.navigator` directly, with no shell forward) |  |
| `link.route.openDestinationForCrew` | Route `openDestinationForCrew` | AppShellController - called by menus, ⌘K, notifications, App Intents, menu bar extras or Home | Navigator (moved there in stage 2; since R2-ARCH-05 its callers reach it on `workspace.navigator` directly, with no shell forward) |  |
| `link.route.openFleetLog` | Route `openFleetLog` | AppShellController - called by menus, ⌘K, notifications, App Intents, menu bar extras or Home | Navigator (moved there in stage 2; since R2-ARCH-05 its callers reach it on `workspace.navigator` directly, with no shell forward) |  |
| `link.route.openKubernetes` | Route `openKubernetes` | AppShellController - called by menus, ⌘K, notifications, App Intents, menu bar extras or Home | Navigator (moved there in stage 2; since R2-ARCH-05 its callers reach it on `workspace.navigator` directly, with no shell forward) |  |
| `link.route.openLogAnalyzer` | Route `openLogAnalyzer` | AppShellController - called by menus, ⌘K, notifications, App Intents, menu bar extras or Home | Navigator (moved there in stage 2; since R2-ARCH-05 its callers reach it on `workspace.navigator` directly, with no shell forward) |  |
| `link.route.openNotebookPage` | Route `openNotebookPage` | AppShellController - called by menus, ⌘K, notifications, App Intents, menu bar extras or Home | Navigator (moved there in stage 2; since R2-ARCH-05 its callers reach it on `workspace.navigator` directly, with no shell forward) |  |
| `link.route.openPostmortem` | Route `openPostmortem` | AppShellController - called by menus, ⌘K, notifications, App Intents, menu bar extras or Home | Navigator (moved there in stage 2; since R2-ARCH-05 its callers reach it on `workspace.navigator` directly, with no shell forward) |  |
| `link.route.openReadingListLink` | Route `openReadingListLink` | AppShellController - called by menus, ⌘K, notifications, App Intents, menu bar extras or Home | Navigator (moved there in stage 2; since R2-ARCH-05 its callers reach it on `workspace.navigator` directly, with no shell forward) |  |
| `link.route.openRunbook` | Route `openRunbook` | AppShellController - called by menus, ⌘K, notifications, App Intents, menu bar extras or Home | Navigator (moved there in stage 2; since R2-ARCH-05 its callers reach it on `workspace.navigator` directly, with no shell forward) |  |
| `link.route.openSavedInvestigation` | Route `openSavedInvestigation` | Navigator - the incident card's Evidence tab reopening a saved Log Analyzer investigation | Navigator (split out of `connectHost`'s closure in stage 2) |  |
| `link.route.openShiftFollowUp` | Route `openShiftFollowUp` | AppShellController - called by menus, ⌘K, notifications, App Intents, menu bar extras or Home | Navigator (moved there in stage 2; since R2-ARCH-05 its callers reach it on `workspace.navigator` directly, with no shell forward) |  |
| `link.route.openShiftProject` | Route `openShiftProject` | AppShellController - called by menus, ⌘K, notifications, App Intents, menu bar extras or Home | Navigator (moved there in stage 2; since R2-ARCH-05 its callers reach it on `workspace.navigator` directly, with no shell forward) |  |
| `link.route.openShiftTask` | Route `openShiftTask` | AppShellController - called by menus, ⌘K, notifications, App Intents, menu bar extras or Home | Navigator (moved there in stage 2; since R2-ARCH-05 its callers reach it on `workspace.navigator` directly, with no shell forward) |  |
| `link.route.openSRELeadForCrew` | Route `openSRELeadForCrew` | AppShellController - called by menus, ⌘K, notifications, App Intents, menu bar extras or Home | Window (the host's own page; the route is HostSessionCoordinator's, `workspace.hosts`, which callers reach directly since R2-ARCH-05) |  |
| `link.route.openStickyNote` | Route `openStickyNote` | AppShellController - called by menus, ⌘K, notifications, App Intents, menu bar extras or Home | Navigator (moved there in stage 2; since R2-ARCH-05 its callers reach it on `workspace.navigator` directly, with no shell forward) |  |
| `link.route.revealDestinationMap` | Route `revealDestinationMap` | the shell - ⌘⇧D and ⌘K's All Destinations reach it through the app delegate's `showAllDestinations`| Sidebar (the sidebar shell reveals and focuses its sidebar, which is the whole map) |  |
| `link.route.revealHost` | Route `revealHost` | AppShellController - called by menus, ⌘K, notifications, App Intents, menu bar extras or Home | Window (the host's own page; the route is HostSessionCoordinator's, `workspace.hosts`, which callers reach directly since R2-ARCH-05) |  |
| `link.route.revealHostsQuickConnect` | Route `revealHostsQuickConnect` | AppShellController - called by menus, ⌘K, notifications, App Intents, menu bar extras or Home | Navigator (moved there in stage 2; since R2-ARCH-05 its callers reach it on `workspace.navigator` directly, with no shell forward) |  |
| `link.route.revealHostPage` | Route `revealHostPage` | Navigator - the one definition of "this host's page is now on screen", reached by connect, switch, the strip, Recents and ⌘⌃1-9 | Navigator (moved there in stage 2 as `revealHostConsole`'s new name) |  |
| `link.route.selectHosts` | Route `selectHosts` | AppShellController - called by menus, ⌘K, notifications, App Intents, menu bar extras or Home | Navigator (moved there in stage 2; since R2-ARCH-05 its callers reach it on `workspace.navigator` directly, with no shell forward) |  |
| `link.route.selectKeys` | Route `selectKeys` | AppShellController - called by menus, ⌘K, notifications, App Intents, menu bar extras or Home | Navigator (moved there in stage 2; since R2-ARCH-05 its callers reach it on `workspace.navigator` directly, with no shell forward) |  |
| `link.route.selectSession` | Route `selectSession` | HostSessionCoordinator - ⌘⌃1-9, through the navigator's `selectSessionByShortcut` | Window (the live session at that position; read off `workspace.hosts` since R2-ARCH-05, where the route has always lived) |  |
| `link.route.selectSessionByShortcut` | Route `selectSessionByShortcut` | AppShellController - called by menus, ⌘K, notifications, App Intents, menu bar extras or Home | Navigator (moved there in stage 2; since R2-ARCH-05 its callers reach it on `workspace.navigator` directly, with no shell forward) |  |
| `link.route.selectSettings` | Route `selectSettings` | AppShellController - called by menus, ⌘K, notifications, App Intents, menu bar extras or Home | Navigator (moved there in stage 2; since R2-ARCH-05 its callers reach it on `workspace.navigator` directly, with no shell forward) |  |
| `link.route.selectSnippets` | Route `selectSnippets` | AppShellController - called by menus, ⌘K, notifications, App Intents, menu bar extras or Home | Navigator (moved there in stage 2; since R2-ARCH-05 its callers reach it on `workspace.navigator` directly, with no shell forward) |  |
| `link.route.show` | Route `show` | AppShellController - called by menus, ⌘K, notifications, App Intents, menu bar extras or Home | Navigator (show(route) for every destination; stage 2 extracts it) |  |
| `link.route.openModule` | Route `openModule` | WorkspaceShellController - the Go menu's module rows (R2-UX-02); the sidebar layout reopens the module's last tab | Sidebar (the same as the module's sidebar row) |  |
| `link.route.openModuleTab` | Route `openModuleTab` | WorkspaceShellController - the Go menu's tab rows (R2-UX-02) | Toolbar (the same as clicking the module's tab) |  |
| `link.route.selectModuleFromMenu` | Route `selectModuleFromMenu` | the sidebar layout's Go menu module rows (R2-UX-02) | Main menu › Go |  |
| `link.route.selectModuleTabFromMenu` | Route `selectModuleTabFromMenu` | the sidebar layout's Go menu tab rows (R2-UX-02) | Main menu › Go |  |
| `link.route.selectNextModuleTab` | Route `selectNextModuleTab` | the Go menu's Next Tab (⇧⌘], R2-UX-03) | Toolbar (the module's next tab) |  |
| `link.route.selectModuleTab` | Route `selectModuleTab` | a module's tab by index (S21) | Toolbar (the module's tab, as ⌃1 to ⌃9 pick it) |  |
| `link.route.selectModuleTabByNumber` | Route `selectModuleTabByNumber` | the Go menu's hidden Tab 1 to Tab 9 rows (⌃1 to ⌃9, S21) | Toolbar (the module's tab by number) |  |
| `link.route.selectPreviousModuleTab` | Route `selectPreviousModuleTab` | the Go menu's Previous Tab (⇧⌘[, R2-UX-03) | Toolbar (the module's previous tab) |  |
| `link.route.openWithoutLock` | Route `openWithoutLock` | the app delegate, at launch, when the app lock is off (R2-UX-01) | Window (the app opens with no lock overlay; LockPresenter, `workspace.lock`, reached directly since R2-ARCH-05) |  |
| `link.route.showLock` | Route `showLock` | AppShellController - called by menus, ⌘K, notifications, App Intents, menu bar extras or Home | Window (the lock overlay over sidebar, toolbar and content; drawn by LockPresenter, `workspace.lock`, which callers reach directly since R2-ARCH-05) |  |
| `link.route.showLogAnalyzer` | Route `showLogAnalyzer` | AppShellController - called by menus, ⌘K, notifications, App Intents, menu bar extras or Home | Navigator (moved there in stage 2; since R2-ARCH-05 its callers reach it on `workspace.navigator` directly, with no shell forward) |  |
| `link.route.showShiftDestination` | Route `showShiftDestination` | AppShellController - called by menus, ⌘K, notifications, App Intents, menu bar extras or Home | Navigator (moved there in stage 2; since R2-ARCH-05 its callers reach it on `workspace.navigator` directly, with no shell forward) |  |
| `link.route.showShiftWeeklyReview` | Route `showShiftWeeklyReview` | AppShellController - called by menus, ⌘K, notifications, App Intents, menu bar extras or Home | Navigator (moved there in stage 2; since R2-ARCH-05 its callers reach it on `workspace.navigator` directly, with no shell forward) |  |
| `link.route.showToast` | Route `showToast` | AppShellController - called by menus, ⌘K, notifications, App Intents, menu bar extras or Home | Window (the toast host, bottom centre) |  |
| `link.route.switchToSession` | Route `switchToSession` | AppShellController - called by menus, ⌘K, notifications, App Intents, menu bar extras or Home | Window (the host's own page; the route is HostSessionCoordinator's, `workspace.hosts`, which callers reach directly since R2-ARCH-05) |  |
| `link.route.showPinFlow` | Route `showPinFlow` | Settings > Security, Pin with Google… and Change… (`fm/grandline-google-signin-lock`) | Window (the lighthouse in its first-run form over an unlocked app; LockPresenter, `workspace.lock`, reached directly; nothing is pinned until Pin this account) |  |
| `link.route.showPendingOpen` | Route `showPendingOpen` | LockPresenter - a Spotlight result opened while the app was locked | System (F-04 of full review 4: a Spotlight result opened while locked is shown once the captain unlocks, never behind the lock) |  |
| `link.widget.com.manjesh.grandline.native.widget.sticky-note` | Sticky note widget | WidgetKit extension (blocked on Developer ID); tap opens the app | System (widget, unchanged; a tap opens the app) |  |
| `link.widget.com.manjesh.grandline.native.widget.tasks-due` | Tasks due widget | WidgetKit extension (blocked on Developer ID); tap opens the app | System (widget, unchanged; a tap opens the app) |  |

## Settings

The eight categories and every row whose title is a literal. Rows built in a loop are covered by their own families (terminal shortcuts, App Intents, backup sections).

| ID | Feature | Today | New shell | Evidence |
|---|---|---|---|---|
| `settings.category.appearance` | Settings category: Appearance | Settings page's own sidebar | Settings › Appearance (a sidebar child of Settings; the page's private column becomes these children) |  |
| `settings.category.backup` | Settings category: Backup & Restore | Settings page's own sidebar | Settings › Backup & Restore (a sidebar child of Settings; the page's private column becomes these children) |  |
| `settings.category.briefings` | Settings category: Briefings | Settings page's own sidebar | Settings › Briefings (a sidebar child of Settings; the page's private column becomes these children) |  |
| `settings.category.capture` | Settings category: Capture | Settings page's own sidebar | Settings › Capture (a sidebar child of Settings; the page's private column becomes these children) |  |
| `settings.category.intents` | Settings category: App Intents & Shortcuts | Settings page's own sidebar | Settings › App Intents & Shortcuts (a sidebar child of Settings; the page's private column becomes these children) |  |
| `settings.category.menuBar` | Settings category: Menu Bar | Settings page's own sidebar | Settings › Menu Bar (a sidebar child of Settings; the page's private column becomes these children) |  |
| `settings.category.security` | Settings category: Security | Settings page's own sidebar | Settings › Security (a sidebar child of Settings; the page's private column becomes these children) |  |
| `settings.category.shortcuts` | Settings category: Shortcuts | new (T5 of the Termius-style plan) - before it the chords were spread over Settings > Terminal, Settings > Capture, the Dictation page and the Help menu's sheet | Settings › Shortcuts (a sidebar child of Settings: every chord in one table read from the live menu walk, with search and the Changed and Conflicts filters; ⌘1-⌘9 is one fixed row; the terminal, capture and dictation chords are recorded here) |  |
| `settings.category.terminal` | Settings category: Terminal | Settings page's own sidebar | Settings › Terminal (a sidebar child of Settings; the page's private column becomes these children) |  |
| `settings.row.Accessibility permission` | Settings row: Accessibility permission | Settings > Capture | Settings › Capture (unchanged row) |  |
| `settings.row.Currently saved` | Settings row: Currently saved | Settings > Backup & Restore | Settings › Backup & Restore (unchanged row) |  |
| `settings.row.Sync whiteboards to GitHub` | Settings row: Sync whiteboards to GitHub | new - before it the Whiteboard's boards stayed on one Mac | Settings › Backup & Restore (on by default; off, the boards stay on this Mac and the Whiteboard footer says sync is off) |  |
| `settings.row.Default font size` | Settings row: Default font size | Settings > Terminal | Settings › Terminal (unchanged row) |  |
| `settings.row.Appearance` | Settings row: Appearance - Light, Dark or Match macOS | Settings > Appearance, as the Follow system appearance switch and its light and dark pair | Settings › Appearance (the theme split: Match macOS is the old Follow system appearance, and each app theme family carries its own light and dark register, with the seven classic families first and the six two-colour palettes - Chart, Porcelain, Midnight, Powder, Pearl and Forest - under their own Palettes heading; the terminal's own light and dark pair lives in Settings › Terminal's Terminal colours, as Change with appearance) |  |
| `settings.row.Hide the Dock icon` | Settings row: Hide the Dock icon | Settings > Menu Bar | Settings › Menu Bar (unchanged row) |  |
| `settings.row.Interface text size` | Settings row: Interface text size | Settings > Appearance | Settings › Appearance (unchanged row) |  |
| `settings.row.Never sleep, even with the lid closed` | Settings row: Never sleep, even with the lid closed | new - before it the only way was `sudo pmset -a disablesleep 1` in a terminal | Settings › Security › Power (a switch that runs `pmset -a disablesleep 1` or `0` through the macOS administrator prompt and always shows what `pmset -g` reports) |  |
| `settings.row.Live in the menu bar` | Settings row: Live in the menu bar | Settings > Menu Bar | Settings › Menu Bar (unchanged row) |  |
| `settings.row.Lock after a full session` | Settings row: Lock after a full session | Settings > Security | Settings › Security (unchanged row) |  |
| `settings.row.Let Vegapunk answer captain calls` | Settings row: Let Vegapunk answer captain calls | new - before it a captain call was answered only through firstmate | Settings › Security › Vegapunk (Phase 1: off by default; on, a held call's card in Vegapunk answers it or puts it aside through `fm-captain-hold.sh`, and the card shows the command first) |  |
| `settings.row.Dictation in the message box` | Settings row: Dictation in the message box | new - before it Grand Line's dictation only pasted into the frontmost app | Settings › Security › Vegapunk (Phase 3: no setting of its own; it says the box follows the Dictation page's engine and key, and Open Dictation goes there) |  |
| `settings.row.Metal Toolchain` | Settings row: Metal Toolchain | new - before it the only way was `xcodebuild -downloadComponent MetalToolchain` in a terminal, or Xcode > Settings > Components | Settings › Security › Xcode (a switch that runs `xcodebuild -downloadComponent MetalToolchain` with progress, or `-deleteComponent` after a confirm, and always shows what `xcodebuild -showComponent` reports) |  |
| `settings.row.Profile` | Settings row: Profile - Personal, Operator or Custom, with a switch per module that can be hidden (R2-UX-01) | Settings > Appearance > Sidebar | Settings › Appearance |  |
| `settings.row.Require a password to open Grand Line` | Settings row: Require a password to open Grand Line (the app lock's opt-in, R2-UX-01) | Settings > Security | Settings › Security (dimmed and inert while Google sign-in is on, `fm/grandline-google-signin-lock`) |  |
| `settings.row.Require Google sign-in to open Grand Line` | Settings row: Require Google sign-in to open Grand Line | Settings > Security | Settings › Security (`fm/grandline-google-signin-lock`: inert until an account is pinned; on, the Automic Vault password stops opening the app, and off brings it back) |  |
| `settings.row.Google client ID` | Settings row: Google client ID | Settings > Security | Settings › Security (`fm/grandline-google-signin-lock`: the captain's Desktop OAuth client) |  |
| `settings.row.Client secret` | Settings row: Client secret | Settings > Security | Settings › Security (`fm/grandline-google-signin-lock`: written to the Keychain, never read back into the page) |  |
| `settings.row.Pinned account` | Settings row: Pinned account | Settings > Security | Settings › Security (`fm/grandline-google-signin-lock`: Pin with Google… or Change…, which opens `link.route.showPinFlow`) |  |
| `settings.row.Lock when idle` | Settings row: Lock when idle | Settings > Security | Settings › Security (unchanged row) |  |
| `settings.row.Find a shortcut` | Settings row: Find a shortcut | new (Set-2) - before it the search field sat in a bar over the list | Settings › Shortcuts (the split card's row holding the page's own search field, sidebar layout only) |  |
| `settings.row.Notify when the crew needs you` | Settings row: Notify when the crew needs you | Settings > Terminal | Settings › Terminal (unchanged row) |  |
| `settings.row.Open Grand Line from anywhere` | Settings row: Open Grand Line from anywhere | Settings > Menu Bar | Settings › Menu Bar (unchanged row) |  |
| `settings.row.Open the capture panel` | Settings row: Open the capture panel | Settings > Capture | Settings › Capture (unchanged row) |  |
| `settings.row.Keep a clipboard history` | Settings row: Keep a clipboard history | Settings > Capture | Settings › Capture (off by default; while off, nothing watches the clipboard and Edit > Clipboard History… is hidden) |  |
| `settings.row.Reconnect automatically` | Settings row: Reconnect automatically | Settings > Terminal | Settings › Terminal (unchanged row) |  |
| `settings.row.Scrollback` | Settings row: Scrollback | new (T4 of the Termius-style plan) - before it the depth was a fixed 10,000 rows | Settings › Terminal › History (a typed depth, 1,000 to 100,000 with 0 meaning 100,000, applied to every open pane at once; lowering it under an open pane's history asks first) |  |
| `settings.row.Separate icons for Tasks, the vault and the crew` | Settings row: Separate icons for Tasks, the vault and the crew | Settings > Menu Bar | Settings › Menu Bar (unchanged row) |  |
| `settings.row.Show` | Settings row: Show | new (Set-2) - before it the All, Changed and Conflicts filter sat in a bar over the list | Settings › Shortcuts (the split card's row holding the page's own filter, sidebar layout only) |  |
| `settings.row.Show a morning briefing` | Settings row: Show a morning briefing | Settings > Briefings | Settings › Briefings (the same row; its title no longer names the Fleet page, and its description names where the briefing shows for the running layout, R2-BUG-06) |  |
| `settings.row.Show the overdue count on the icon` | Settings row: Show the overdue count on the icon | Settings > Menu Bar | Settings › Menu Bar (unchanged row) |  |
| `settings.row.Show the waiting calls on the icon` | Settings row: Show the waiting calls on the icon | new - before it Vegapunk's calls showed only on its own page | Settings › Menu Bar (Vegapunk Phase 6: on by default. The merged icon carries the count of calls waiting on the captain, or a question mark when the fleet could not be read. The switch is for the count only: the Crew tab lists the first few calls either way, and separate icons show neither. Nothing shows while the app is locked or with Vegapunk hidden) |  |
| `settings.row.Tab, split and pane shortcuts` | Settings row: Tab, split and pane shortcuts | new (T7) - before it Settings > Terminal drew the nine recorders itself, in three cards | Settings › Terminal › Keyboard shortcuts (a link that opens Settings › Shortcuts, where the nine are recorded and checked for clashes) |  |
| `settings.row.Trim tabs left in the background` | Settings row: Trim tabs left in the background | new (T4) - before it PERF-07's background trim was always on | Settings › Terminal › History (PERF-07's trim of a tab left out of sight to 2,000 rows, on by default) |  |
| `settings.row.Touch ID for sudo` | Settings row: Touch ID for sudo | Settings > Security | Settings › Security (unchanged row) |  |
| `settings.row.Vault settings live in the vault` | Settings row: Vault settings live in the vault | Settings > Security | Settings › Security (unchanged row) |  |
| `settings.row.Secrets` | Settings row: Secrets | Settings > Security > Spotlight - listed as never indexed, with no control | Settings › Security (F-04 of full review 4) |  |
| `settings.row.Show in Spotlight` | Settings row: Show in Spotlight | Settings > Security > Spotlight - the master switch, and one switch per kind | Settings › Security (F-04 of full review 4) |  |
| `settings.row.While Grand Line is locked` | Settings row: While Grand Line is locked | Settings > Security > Spotlight - what a result shows while the app is locked | Settings › Security (F-04 of full review 4) |  |
| `settings.row.Density` | Settings row: Density | Settings > Appearance - Comfortable or Compact rows, applied at once (the feel pass, item 6) | Settings › Appearance (Compact takes every list, table and sidebar row to 30/36 of its height; Comfortable is the height they always had) |  |
| `settings.row.Toolbar names` | Settings row: Toolbar names | Settings > Appearance > Window - names under the toolbar's shortcut icons, the same switch as Window > Show Toolbar Names | Settings › Appearance (on by default for a new install's first week, UX-25) |  |
| `settings.row.Working directory` | Settings row: Working directory | Settings > Terminal | Settings › Terminal (unchanged row) |  |

## In-page tabs

Every `HelmSegmentedTabs` built from literal titles, plus the Hosts column, the Tools tabs and the compact popover's tabs.

| ID | Feature | Today | New shell | Evidence |
|---|---|---|---|---|
| `tab.CompactModeTab.crew` | Compact popover tab: crew | menu-bar compact mode popover | Menu bar extra (compact mode popover, unchanged) |  |
| `tab.CompactModeTab.notes` | Compact popover tab: notes | menu-bar compact mode popover | Menu bar extra (compact mode popover, unchanged) |  |
| `tab.CompactModeTab.today` | Compact popover tab: today | menu-bar compact mode popover | Menu bar extra (compact mode popover; the Today tab is the Tasks popover in the Bridge shape - Now card, Up next with follow-ups, backlog to claim - with the focus and follow-up chips kept, and done today and the streak in MB-1's hero head over the tabs, with a ring) |  |
| `tab.CompactModeTab.vault` | Compact popover tab: vault | menu-bar compact mode popover | Menu bar extra (compact mode popover, unchanged) |  |
| `tab.HostsTab.hosts` | Hosts page column: Hosts | Hosts page's own sidebar column | Connections › Hosts |  |
| `tab.HostsTab.keys` | Hosts page column: SSH Keys | Hosts page's own sidebar column | Connections › Keys |  |
| `tab.HostsTab.snippets` | Hosts page column: Snippets | Hosts page's own sidebar column | Connections › Snippets |  |
| `tab.HostsController.All` | Hosts filter: All | the sidebar layout's Hosts filter row | Connections › Hosts (All / Online over the hosts table, with each count) |  |
| `tab.HostsController.Online` | Hosts filter: Online | the sidebar layout's Hosts filter row | Connections › Hosts (All / Online over the hosts table, with each count) |  |
| `tab.HostsController+Cards.Grid` | Hosts and Keys as cards | the sidebar layout's Hosts filter row and Keys row | Connections › Hosts and Keys (C4: the default view; H1 and K1's card grid) |  |
| `tab.DevOpsHubCardsController.Grid` | DevOps Hub projects as cards | the project cards' filter row | DevOps Hub (the default view: the host card's roomy card per project) |  |
| `tab.DevOpsHubCardsController.List` | DevOps Hub projects as a list | the project cards' filter row | DevOps Hub (the table, one click away; the choice is stored as `fm.devopsHub.viewMode`) |  |
| `tab.HostsController+Cards.List` | Hosts and Keys as a list | the sidebar layout's Hosts filter row and Keys row | Connections › Hosts and Keys (the table, one click away; the choice is stored as `fm.connections.viewMode`) |  |
| `tab.HostsController.Any tag` | Hosts tag filter: match any selected tag | the sidebar layout's Hosts filter row, with two or more tags selected | Connections › Hosts (X4: the default, how the tag chips have always matched) |  |
| `tab.HostsController.All tags` | Hosts tag filter: match all selected tags | the sidebar layout's Hosts filter row, with two or more tags selected | Connections › Hosts (X4: only hosts carrying every selected tag) |  |
| `tab.HostsController+SnippetsHero.Off` | Snippet triggers: Off | the hero column on the Snippets tab, under Expand while I type | Connections › Snippets (UI-10: the trigger switch, which the strip over the table carries while the column is put away) |  |
| `tab.HostsController+SnippetsHero.On` | Snippet triggers: On | the hero column on the Snippets tab, under Expand while I type | Connections › Snippets (UI-10: the trigger switch, which the strip over the table carries while the column is put away) |  |
| `tab.KeyEditorController.Generate` | SSH key editor mode: Generate | New SSH Key sheet | Connections › Keys (key editor sheet, unchanged) |  |
| `tab.KeyEditorController.Import` | SSH key editor mode: Import | New SSH Key sheet | Connections › Keys (key editor sheet, unchanged) |  |
| `tab.KeyEditorController.From ~/.ssh` | SSH key editor mode: a key pair already in ~/.ssh | New SSH Key sheet | Connections › Keys (key editor sheet: the third way in, restored to the sheet by Option A of the New Key dialog study; the side panel asks it with `KeyPathChoices`) |  |
| `tab.KubernetesController.Cluster` | Kubernetes tab: Cluster | Kubernetes page tab | Kubernetes › Cluster |  |
| `tab.KubernetesController.Deployments` | Kubernetes cluster sub-tab: Deployments | Kubernetes > Cluster | Kubernetes › Cluster (sub-tab, unchanged) |  |
| `tab.KubernetesController.Events` | Kubernetes cluster sub-tab: Events | Kubernetes > Cluster | Kubernetes › Cluster (sub-tab, unchanged) |  |
| `tab.KubernetesController.Log Tail` | Kubernetes tab: Log Tail | Kubernetes page tab | Kubernetes › Log Tail |  |
| `tab.KubernetesController.Pods` | Kubernetes cluster sub-tab: Pods | Kubernetes > Cluster | Kubernetes › Cluster (sub-tab, unchanged) |  |
| `tab.KubernetesController.Services` | Kubernetes cluster sub-tab: Services | Kubernetes > Cluster | Kubernetes › Cluster (sub-tab, unchanged) |  |
| `tab.LogAnalyzerController.Analysis` | Log Analyzer result tab: Analysis | Log Analyzer results | Logs (result tab, unchanged) |  |
| `tab.LogAnalyzerController.Compare` | Log Analyzer result tab: Compare | Log Analyzer results | Logs (result tab, unchanged) |  |
| `tab.LogAnalyzerController.Correlation` | Log Analyzer result tab: Correlation | Log Analyzer results | Logs (result tab, unchanged) |  |
| `tab.LogAnalyzerController.Error Groups` | Log Analyzer result tab: Error Groups | Log Analyzer results | Logs (result tab, unchanged) |  |
| `tab.LogAnalyzerController.Evidence` | Log Analyzer result tab: Evidence | Log Analyzer results | Logs (result tab, unchanged) |  |
| `tab.LogAnalyzerController.Timeline` | Log Analyzer result tab: Timeline | Log Analyzer results | Logs (result tab, unchanged) |  |
| `tab.SettingsController+Appearance.Custom` | Sidebar profile: Custom (a hidden set neither profile starts with, R2-UX-01) | Settings > Appearance > Sidebar | Settings › Appearance |  |
| `tab.SettingsController+Appearance.Dark` | Appearance: Dark | Settings > Appearance, as the theme grid's Dark filter | Settings › Appearance (the theme split: the app's dark register; the 26-palette filter moved to the terminal's scheme grid) |  |
| `tab.SettingsController+Appearance.Light` | Appearance: Light | Settings > Appearance, as the theme grid's Light filter | Settings › Appearance (the theme split: the app's light register) |  |
| `tab.SettingsController+Appearance.Match macOS` | Appearance: Match macOS | Settings > Appearance's Follow system appearance switch | Settings › Appearance (the theme split: follows macOS, sunrise and sunset included) |  |
| `tab.SettingsTerminalColors.All` | Terminal scheme filter: All | Settings > Appearance's theme grid filter, which listed the same 26 palettes | Settings › Terminal (Terminal colours › Schemes) |  |
| `tab.SettingsTerminalColors.Dark` | Terminal scheme filter: Dark | Settings > Appearance's theme grid filter | Settings › Terminal (Terminal colours › Schemes) |  |
| `tab.SettingsTerminalColors.Light` | Terminal scheme filter: Light | Settings > Appearance's theme grid filter | Settings › Terminal (Terminal colours › Schemes) |  |
| `tab.TerminalHighlightSettings.Pattern` | Custom rule editor: match a pattern | Settings › Terminal's Custom rules card, while a rule is being edited | Settings › Terminal (T3: the rule editor inside the Custom rules card) |  |
| `tab.TerminalHighlightSettings.Words` | Custom rule editor: match words | Settings › Terminal's Custom rules card, while a rule is being edited | Settings › Terminal (T3: the rule editor inside the Custom rules card) |  |
| `tab.ToolKind.base64` | Tool: base64 | Tools page tab | Tools (tool tab, unchanged) |  |
| `tab.ToolKind.cert` | Tool: cert | Tools page tab | Tools (tool tab, unchanged) |  |
| `tab.ToolKind.cron` | Tool: cron | Tools page tab | Tools (tool tab, unchanged) |  |
| `tab.ToolKind.diff` | Tool: diff | Tools page tab | Tools (tool tab, unchanged) |  |
| `tab.ToolKind.json` | Tool: json | Tools page tab | Tools (tool tab, unchanged) |  |
| `tab.ToolKind.jwt` | Tool: jwt | Tools page tab | Tools (tool tab, unchanged) |  |
| `tab.ToolKind.resource` | Tool: resource | Tools page tab | Tools (tool tab, unchanged) |  |
| `tab.ToolKind.scratchpad` | Tool: scratchpad | Tools page tab | Tools (tool tab, unchanged) |  |
| `tab.ToolKind.stackLookout` | Tool: Stack Lookout | Tools page tab (new: a separate project's page, loaded from a local checkout) | Tools (tool tab) |  |
| `tab.ToolKind.timestamp` | Tool: timestamp | Tools page tab | Tools (tool tab, unchanged) |  |
| `tab.ToolKind.yaml` | Tool: yaml | Tools page tab | Tools (tool tab, unchanged) |  |
| `tab.UpdatesController.All` | Updates filter: All | Updates page | Setup › Updates (filter, unchanged) |  |
| `tab.UpdatesController.Needs Attention` | Updates filter: Needs Attention | Updates page | Setup › Updates (filter, unchanged) |  |
| `tab.DayPlanSheets.Tomorrow` | Close the day: move to Tomorrow | Close the day sheet, per unfinished task | Home (F-02 of full review 4) |  |
| `tab.DayPlanSheets.Pick a day` | Close the day: move to a chosen day | Close the day sheet, per unfinished task | Home (F-02 of full review 4) |  |
| `tab.DayPlanSheets.Backlog` | Close the day: back to the backlog | Close the day sheet, per unfinished task | Home (F-02 of full review 4) |  |
| `tab.DevOpsHubSettingsSheet.Static folder` | Add a project: a static folder | DevOps Hub's Add project sheet | DevOps Hub (D-02 of full review 4: the kind of a new project) |  |
| `tab.DevOpsHubSettingsSheet.Dev server` | Add a project: a managed dev server | DevOps Hub's Add project sheet | DevOps Hub (D-02 of full review 4: a command Grand Line starts, logs and stops) |  |

## Page sidebar rows

The rows and headers of every page's own column (`HelmPageSidebar`): literal ones by title, enum-driven ones by case. A project, a notebook page or a tag is the captain's data rather than a feature, and has no row.

| ID | Feature | Today | New shell | Evidence |
|---|---|---|---|---|
| `nav.CredentialCategory.apiKey` | Poneglyph column: API keys | Poneglyph column | Secrets › Secrets (a row of the vault's hero column, S-3) |  |
| `nav.CredentialCategory.cloud` | Poneglyph column: Cloud & AWS | Poneglyph column | Secrets › Secrets (a row of the vault's hero column, S-3) |  |
| `nav.CredentialCategory.email` | Poneglyph column: Email | Poneglyph column | Secrets › Secrets (a row of the vault's hero column, S-3) |  |
| `nav.CredentialCategory.other` | Poneglyph column: Other | Poneglyph column | Secrets › Secrets (a row of the vault's hero column, S-3) |  |
| `nav.NotebookController.Pages` | Notebook column: Pages | Notebook column | Knowledge › Notebook (the page's own Pages column, in both layouts) |  |
| `nav.ReadingListController.Added today` | Reading List column: Added today | Reading List column | Knowledge › Reading list (the tab's own filter column, unchanged) |  |
| `nav.ReadingListController.Everything` | Reading List column: Everything | Reading List column | Knowledge › Reading list (the tab's own filter column, unchanged) |  |
| `nav.ReadingListController.Inbox` | Reading List column: Inbox | Reading List column | Knowledge › Reading list (the tab's own filter column, unchanged) |  |
| `nav.ReadingListController.Read` | Reading List column: Read | Reading List column | Knowledge › Reading list (the tab's own filter column, unchanged) |  |
| `nav.ReadingListController.Summarised` | Reading List column: Summarised | Reading List column | Knowledge › Reading list (the tab's own filter column, unchanged) |  |
| `nav.ReadingListController.Tags` | Reading List column: Tags | Reading List column | Knowledge › Reading list (the tab's own filter column, unchanged) |  |
| `nav.ReadingListController.Unread` | Reading List column: Unread | Reading List column | Knowledge › Reading list (the tab's own filter column, unchanged) |  |
| `nav.ReadingListController.Highlights` | Reading List column: Highlights | Reading List column | Knowledge › Reading list (F-03 of full review 4: every highlight, with its source) |  |
| `nav.SchedulesController.Manage` | Schedules page column: Manage | Schedules page column | Schedules (the module's own filter column, unchanged) |  |
| `nav.SchedulesController.Run history` | Schedules page column: Run history | Schedules page column | Schedules (the module's own filter column, unchanged) |  |
| `nav.SchedulesController.Workspace` | Schedules page column: Workspace | Schedules page column | Schedules (the module's own filter column, unchanged) |  |
| `nav.ScheduleStatusFilter.active` | Schedules page column: Active | Schedules page column | Schedules (the module's own filter column, unchanged) |  |
| `nav.ScheduleStatusFilter.all` | Schedules page column: All schedules | Schedules page column | Schedules (the module's own filter column, unchanged) |  |
| `nav.ScheduleStatusFilter.needsYou` | Schedules page column: Needs you | Schedules page column | Schedules (the module's own filter column, unchanged) |  |
| `nav.ScheduleStatusFilter.paused` | Schedules page column: Paused | Schedules page column | Schedules (the module's own filter column, unchanged) |  |
| `nav.ScheduleStatusFilter.worthALook` | Schedules page column: Worth a look | Schedules page column | Schedules (the module's own filter column, unchanged) |  |
| `nav.ShiftTaskScope.all` | Tasks page column: All tasks | Tasks page column | Tasks (a figure on the Tasks band with its count since Tf-2, and an item of the calendar head's scope menu since Cf-4) |  |
| `nav.ShiftTaskScope.due_today` | Tasks page column: Due today | Tasks page column | Tasks (a figure on the Tasks band with its count since Tf-2, and an item of the calendar head's scope menu since Cf-4) |  |
| `nav.ShiftTaskScope.my_priorities` | Tasks page column: My priorities | Tasks page column | Tasks (a Smart views pill on the Tasks band since Tf-2, and an item of the calendar head's scope menu since Cf-4) |  |
| `nav.ShiftTaskScope.overdue` | Tasks page column: Overdue | Tasks page column | Tasks (a figure on the Tasks band with its count since Tf-2, and an item of the calendar head's scope menu since Cf-4) |  |
| `nav.ShiftTaskScope.recently_updated` | Tasks page column: Recently updated | Tasks page column | Tasks (a Smart views pill on the Tasks band since Tf-2, and an item of the calendar head's scope menu since Cf-4) |  |

## Toolbar actions

The buttons a page hands the floating bar's drill header (`drillHeaderActions`, by property) and every `HelmPageToolbar` button (by selector).

| ID | Feature | Today | New shell | Evidence |
|---|---|---|---|---|
| `toolbar.FleetController.bandDismissTapped()` | Dismiss the Morning briefing until tomorrow | Crew › In flight, the briefing card's X | Crew › In flight (CR-1: a ghost icon on the briefing's line on the Crew band in the sidebar layout) |  |
| `toolbar.FleetController.bandRegenerateTapped()` | Regenerate the Morning briefing | Crew › In flight, the briefing card's clock | Crew › In flight (CR-1: a ghost icon on the briefing's line on the Crew band in the sidebar layout) |  |
| `toolbar.FleetController.refreshButton` | Crew's Refresh (re-read the fleet) | Crew › In flight, beside the greeting | Crew › In flight (a page action in the window toolbar in the sidebar layout, R2-UX-04) |  |
| `toolbar.FleetController.stopButton` | Crew's Stop (end a refresh in flight) | Crew › In flight, beside Refresh while a pass runs | Crew › In flight (R4-UX-08: a page action in the window toolbar in the sidebar layout while a pass is in flight) |  |
| `toolbar.AutomationController.refreshButton` | AutomationController header action `refreshButton` | the floating bar's drill header, right side | Setup › Automation (moves into the window toolbar as a module action) |  |
| `toolbar.CodePreviewController.formatTapped()` | Format | CodePreviewController page toolbar (`formatTapped()`) | Code (in the sidebar layout the page's toolbar card, beside the language picker; the window toolbar carries none of the page's tools since the Workbench redesign) |  |
| `toolbar.CodePreviewController.newSnippetTapped()` | New snippet | CodePreviewController page toolbar (`newSnippetTapped()`) | Code (in the sidebar layout the tab row's + and the Quick actions card's New snippet, ⌘N) |  |
| `toolbar.CodePreviewController.runnersTapped()` | Which runners and formatters this machine has | CodePreviewController page toolbar (`runnersTapped()`) | Code (in the sidebar layout the editor card's More menu, "Runners and formatters…") |  |
| `toolbar.CodePreviewController.runTapped()` | Run | CodePreviewController page toolbar (`runTapped()`) | Code (in the sidebar layout the toolbar card's primary Run script button, with ⌘R unchanged) |  |
| `toolbar.CodePreviewController.showFind()` | Find in this snippet (⌘F) | CodePreviewController page toolbar (`showFind()`) | Code (in the sidebar layout the editor card's More menu, "Find in snippet", with ⌘F unchanged) |  |
| `toolbar.CodePreviewController.redoTapped()` | Redo (⇧⌘Z) | CodePreviewController toolbar card (`redoTapped()`), sidebar layout only | Code (the toolbar card, beside Undo; ⇧⌘Z in the editor is Monaco's own) |  |
| `toolbar.CodePreviewController.toggleExpandTapped()` | Expand the editor - hide the snippet list and the side cards | CodePreviewController editor card title row (`toggleExpandTapped()`), sidebar layout only | Code (the editor card's title row) |  |
| `toolbar.CodePreviewController.toggleSidebarTapped()` | Hide the snippet list (⌘B) | CodePreviewController page toolbar (`toggleSidebarTapped()`) | Code (in the sidebar layout the toolbar card's first button; ⌘B unchanged) |  |
| `toolbar.CodePreviewController.undoTapped()` | Undo (⌘Z) | CodePreviewController toolbar card (`undoTapped()`), sidebar layout only | Code (the toolbar card, beside Format; ⌘Z in the editor is Monaco's own) |  |
| `toolbar.CodePreviewController.toggleWrapTapped()` | Toggle soft wrap | CodePreviewController page toolbar (`toggleWrapTapped()`) | Code (in the sidebar layout the editor card's More menu, "Turn word wrap on/off") |  |
| `toolbar.CodeRunOutputPane.clearTapped()` | Clear | CodeRunOutputPane page toolbar (`clearTapped()`) | Code |  |
| `toolbar.CodeRunOutputPane.copyTapped()` | Copy | CodeRunOutputPane page toolbar (`copyTapped()`) | Code |  |
| `toolbar.CodeRunOutputPane.stopTapped()` | Stop | CodeRunOutputPane page toolbar (`stopTapped()`) | Code |  |
| `toolbar.ConsoleController+Toolbar.analyzeLogsTapped()` | Analyze Logs | ConsoleController+Toolbar page toolbar (`analyzeLogsTapped()`) | Console (in the sidebar layout the window toolbar's page actions, with an overflow menu form - R2-UX-06) |  |
| `toolbar.ConsoleController+Toolbar.herdrRestartButtonClicked()` | Herdr | ConsoleController+Toolbar page toolbar (`herdrRestartButtonClicked()`) | Console (in the sidebar layout the window toolbar's page actions, with an overflow menu form - R2-UX-06) |  |
| `toolbar.ConsoleController+Toolbar.incidentButtonClicked()` | Start Incident | ConsoleController+Toolbar page toolbar (`incidentButtonClicked()`) | Console (in the sidebar layout the window toolbar's page actions, with an overflow menu form - R2-UX-06) |  |
| `toolbar.ConsoleController+Toolbar.newShellTab()` | New Shell Tab | ConsoleController+Toolbar page toolbar (`newShellTab()`) | Console (the toolbar above the terminal, unchanged) |  |
| `toolbar.ConsoleController+Toolbar.refreshBlockView()` | Refresh Blocks | ConsoleController+Toolbar page toolbar (`refreshBlockView()`) | Console (in the sidebar layout the window toolbar's page actions, with an overflow menu form - R2-UX-06) |  |
| `toolbar.ConsoleController+Toolbar.showFind()` | Find | ConsoleController+Toolbar page toolbar (`showFind()`) | Console (in the sidebar layout the window toolbar's page actions, with an overflow menu form - R2-UX-06) |  |
| `toolbar.ConsoleController+Toolbar.tailLogsTapped()` | Tail Logs | ConsoleController+Toolbar page toolbar (`tailLogsTapped()`) | Console (in the sidebar layout the window toolbar's page actions, with an overflow menu form - R2-UX-06) |  |
| `toolbar.ConsoleController+Toolbar.toggleBlockView()` | Blocks | ConsoleController+Toolbar page toolbar (`toggleBlockView()`) | Console (in the sidebar layout the window toolbar's page actions, with an overflow menu form - R2-UX-06) |  |
| `toolbar.ConsoleController+Toolbar.toggleComposer()` | Compose | ConsoleController+Toolbar page toolbar (`toggleComposer()`) | Console (in the sidebar layout the window toolbar's page actions, with an overflow menu form - R2-UX-06) |  |
| `toolbar.ConsoleController+Toolbar.toggleDragForwarding()` | App Selection (forward drags into the terminal app) | ConsoleController+Toolbar page toolbar (`toggleDragForwarding()`) | Console (in the sidebar layout the window toolbar's page actions, with an overflow menu form - R2-UX-06) |  |
| `toolbar.ConsoleController+Toolbar.toggleKubeContextBadge()` | Check Context (the Kubernetes context badge) | ConsoleController+Toolbar page toolbar (`toggleKubeContextBadge()`) | Console (in the sidebar layout the window toolbar's page actions, with an overflow menu form - R2-UX-06) |  |
| `toolbar.ConsoleController+Toolbar.toggleQuotaUsage()` | Claude usage | ConsoleController+Toolbar page toolbar (`toggleQuotaUsage()`) | Console (in the sidebar layout the window toolbar's page actions, with an overflow menu form - R2-UX-06) |  |
| `toolbar.ConsoleController+Toolbar.toggleSRELead()` | Toggle the SRE Lead investigation pane | ConsoleController+Toolbar page toolbar (`toggleSRELead()`) | Console (in the sidebar layout the window toolbar's page actions, with an overflow menu form - R2-UX-06) |  |
| `toolbar.CredentialVaultController.addButton` | CredentialVaultController header action `addButton` | the floating bar's drill header, right side | Secrets › Secrets (moves into the window toolbar as a module action) |  |
| `toolbar.CredentialVaultController.lockButton` | CredentialVaultController header action `lockButton` | the floating bar's drill header, right side | Secrets › Secrets (moves into the window toolbar as a module action) |  |
| `toolbar.CredentialVaultController.recoveryButton` | CredentialVaultController header action `recoveryButton` | the floating bar's drill header, right side | Secrets › Secrets (moves into the window toolbar as a module action) |  |
| `toolbar.CredentialVaultController.settingsButton` | CredentialVaultController header action `settingsButton` | the floating bar's drill header, right side | Secrets › Secrets (moves into the window toolbar as a module action) |  |
| `toolbar.DictationController.refreshButton` | DictationController header action `refreshButton` | the floating bar's drill header, right side | Dictation (moves into the window toolbar as a module action) |  |
| `toolbar.DocsController.backTapped()` | Back | DocsController page toolbar (`backTapped()`) | Knowledge › Docs |  |
| `toolbar.DocsController.forwardTapped()` | Forward | DocsController page toolbar (`forwardTapped()`) | Knowledge › Docs |  |
| `toolbar.DocsController.openLiveButton` | DocsController header action `openLiveButton` | the floating bar's drill header, right side | Knowledge › Docs (moves into the window toolbar as a module action) |  |
| `toolbar.DocsController.reloadTapped()` | Reload (local copy only) | DocsController page toolbar (`reloadTapped()`) | Knowledge › Docs |  |
| `toolbar.GitHubSyncController.refreshButton` | GitHubSyncController header action `refreshButton` | the sidebar layout's window toolbar | Setup › GitHub sync (Refresh in the window toolbar, sidebar layout only: checks every fork against its upstream again, as the floating bar's refresh pill does; Sync all is the far-right primary action) |  |
| `toolbar.HealthController.healthCard.diagnosticsButton` | HealthController header action `healthCard.diagnosticsButton` | the floating bar's drill header, right side | Health (the window toolbar's far-right primary action, after Search) |  |
| `toolbar.HealthController.refreshButton` | HealthController header action `refreshButton` | the sidebar layout's window toolbar | Health (Refresh in the window toolbar, sidebar layout only: reads every service's latest report again) |  |
| `toolbar.HelmKit.open()` | open | HelmKit page toolbar (`open()`) | Every module (a shared component; it travels with each page that uses it) |  |
| `toolbar.KubernetesController.refreshButton` | KubernetesController header action `refreshButton` | the floating bar's drill header, right side | Kubernetes (moves into the window toolbar as a module action) |  |
| `toolbar.LogAnalyzerController.historyToggleButton` | LogAnalyzerController header action `historyToggleButton` | the floating bar's drill header, right side | Logs (moves into the window toolbar as a module action) |  |
| `toolbar.LogAnalyzerController.newInvestigationButton` | LogAnalyzerController header action `newInvestigationButton` | the floating bar's drill header, right side | Logs (moves into the window toolbar as a module action) |  |
| `toolbar.NotebookController.toolbarMoreMenu.button` | Notebook's More menu: find, page details, delete (R2-UX-06) | Not in the app | Knowledge › Notebook (the window toolbar, sidebar layout) |  |
| `toolbar.NotebookController.newPageButton` | NotebookController header action `newPageButton` | the floating bar's drill header, right side | Knowledge › Notebook (moves into the window toolbar as a module action) |  |
| `toolbar.NotebookController.todayButton` | NotebookController header action `todayButton` | the floating bar's drill header, right side | Knowledge › Notebook (moves into the window toolbar as a module action) |  |
| `toolbar.ReadingListController.closeReaderTapped()` | Back to the reading list | ReadingListController page toolbar (`closeReaderTapped()`) | Knowledge › Reading list |  |
| `toolbar.ReadingListController.pasteButton` | ReadingListController header action `pasteButton` | the floating bar's drill header, right side | Knowledge › Reading list (moves into the window toolbar as a module action) |  |
| `toolbar.ReadingListController.refreshButton` | ReadingListController header action `refreshButton` | the floating bar's drill header, right side | Knowledge › Reading list (the window toolbar's page actions, beside Paste link) |  |
| `toolbar.ReadingListController.readerBackTapped()` | Back | ReadingListController page toolbar (`readerBackTapped()`) | Knowledge › Reading list |  |
| `toolbar.ReadingListController.readerOpenExternallyTapped()` | Open in the system browser | ReadingListController page toolbar (`readerOpenExternallyTapped()`) | Knowledge › Reading list |  |
| `toolbar.ReadingListController.readerReloadTapped()` | Reload | ReadingListController page toolbar (`readerReloadTapped()`) | Knowledge › Reading list |  |
| `toolbar.ReadingListController.refreshMetadataTapped()` | Re-read titles for everything still waiting | ReadingListController page toolbar (`refreshMetadataTapped()`) | Knowledge › Reading list |  |
| `toolbar.ReviewController.refreshButton` | ReviewController header action `refreshButton` | the floating bar's drill header, right side | Crew › Review (moves into the window toolbar as a module action) |  |
| `toolbar.RunbooksController.newRunbookButton` | RunbooksController header action `newRunbookButton` | the floating bar's drill header, right side | Runbooks › Runbooks (moves into the window toolbar as a module action) |  |
| `toolbar.SchedulesController.refreshButton` | SchedulesController header action `refreshButton` | the floating bar's drill header, right side | Schedules (moves into the window toolbar as a module action) |  |
| `toolbar.SchedulesController.schedulesCard.addButton` | SchedulesController header action `schedulesCard.addButton` | the floating bar's drill header, right side | Schedules (moves into the window toolbar as a module action) |  |
| `toolbar.ShiftController.newTaskButton` | ShiftController header action `newTaskButton` | the floating bar's drill header, right side | Tasks (the window toolbar's far-right primary action, after Search - stage 7) |  |
| `toolbar.StickyBoardController.archiveButton` | StickyBoardController header action `archiveButton` | the floating bar's drill header, right side | Sticky Board (moves into the window toolbar as a module action) |  |
| `toolbar.StickyBoardController.archiveToggleTapped()` | Archive | StickyBoardController page toolbar (`archiveToggleTapped()`) | Sticky Board |  |
| `toolbar.StickyBoardController.newNoteButton` | StickyBoardController header action `newNoteButton` | the floating bar's drill header, right side | Sticky Board (moves into the window toolbar as a module action) |  |
| `toolbar.StackLookoutPanel.settingsClicked()` | Stack Lookout Settings | StackLookoutPanel's toolbar row, the gear (`settingsClicked()`) | Tools (the Stack Lookout tab) |  |
| `toolbar.StickyBoardController.newNoteTapped()` | New Note | StickyBoardController page toolbar (`newNoteTapped()`) | Sticky Board |  |
| `toolbar.StrawHatController.newButton` | StrawHatController header action `newButton` | the floating bar's drill header, right side | Crew › Ask the crew (moves into the window toolbar as a module action) |  |
| `toolbar.StrawHatController.rosterButton` | StrawHatController header action `rosterButton` | the floating bar's drill header, right side | Crew › Ask the crew (moves into the window toolbar as a module action) |  |
| `toolbar.StrawHatController.rosterTapped()` | Crew roster - who does what | StrawHatController page toolbar (`rosterTapped()`) | Crew › Ask the crew |  |
| `toolbar.ToolsController.newShellTab()` | New Tool Tab | ToolsController page toolbar (`newShellTab()`) | Tools |  |
| `toolbar.VaultController.refreshButton` | VaultController header action `refreshButton` | the floating bar's drill header, right side | Secrets › Automic Vault (moves into the window toolbar as a module action) |  |
| `toolbar.VegapunkController.refreshButton` | VegapunkController header action `refreshButton` | the sidebar layout's window toolbar | Vegapunk (Refresh in the window toolbar: reads the fleet from firstmate again) |  |
| `toolbar.VegapunkController.motionButton` | VegapunkController header action `motionButton` | the sidebar layout's window toolbar | Vegapunk (Phase 2: Pause motion in the window toolbar holds every ship, light and loop on the sea still, and Resume motion lets it move; kept across launches) |  |
| `toolbar.VegapunkController.viewButton` | VegapunkController header action `viewButton` | the sidebar layout's window toolbar | Vegapunk (Phase 6: switches the picture over the desk between the orbit and the sea chart, a still map of the fleet by project; kept across launches, and the chart has no motion to pause) |  |
| `toolbar.WhiteboardController.boardListButton` | WhiteboardController header action `boardListButton` | the page bar, first, in the Boards capsule with New board | Whiteboard (moves into the window toolbar as a module action) |  |
| `toolbar.WhiteboardController.boardListTapped()` | Show or hide the board list | WhiteboardController page toolbar (`boardListTapped()`); Go > Toggle Page Column (⌥⌘⇧S) on this page; remembered in `fm.whiteboard.boardListVisible` | Whiteboard |  |
| `toolbar.WhiteboardController.dslButton` | WhiteboardController header action `dslButton` | the floating bar's drill header, right side | Whiteboard (moves into the window toolbar as a module action) |  |
| `toolbar.WhiteboardController.dslTapped()` | From text | WhiteboardController page toolbar (`dslTapped()`) | Whiteboard |  |
| `toolbar.WhiteboardController.generateButton` | WhiteboardController header action `generateButton` | the floating bar's drill header, right side | Whiteboard (moves into the window toolbar as a module action) |  |
| `toolbar.WhiteboardController.generateTapped()` | Generate | WhiteboardController page toolbar (`generateTapped()`) | Whiteboard |  |
| `toolbar.WhiteboardController.imageButton` | WhiteboardController header action `imageButton` | the floating bar's drill header, right side, between From text and Generate | Whiteboard (moves into the window toolbar as a module action) |  |
| `toolbar.WhiteboardController.imageTapped()` | From image | WhiteboardController page toolbar (`imageTapped()`); a screenshot dropped on the button opens it too | Whiteboard |  |
| `toolbar.WhiteboardController.moreMenu.button` | WhiteboardController header action `moreMenu.button` | the floating bar's drill header, right side | Whiteboard (moves into the window toolbar as a module action) |  |
| `toolbar.WhiteboardController.newBoardButton` | WhiteboardController header action `newBoardButton` | the page bar, in the Boards capsule after the board-list toggle | Whiteboard (moves into the window toolbar as a module action) |  |
| `toolbar.WhiteboardController.newBoardTapped()` | New board | WhiteboardController page toolbar (`newBoardTapped()`); ⌘N on this page (File > New Board) | Whiteboard |  |
| `toolbar.WorkspacePageTabs.capsuleSegmentClicked()` | Setup's tabs as one segmented capsule (Updates, Setup steps, Automation, GitHub sync) | the page bar's capsule segments (`capsuleSegmentClicked()`) | Setup (the page bar's tabs, drawn as Console's icon-plus-label capsule) |  |

## Page actions

Every selector a control targets, one row per file, with the selectors listed in the Today cell. The suite checks that list exactly, so a button added or removed in a file is caught.

| ID | Feature | Today | New shell | Evidence |
|---|---|---|---|---|
| `action.AutomationController` | AutomationController controls | `openSchedulesClicked`, `refreshTapped`, `restoreConfigChooseFileClicked`, `restoreConfigSkipClicked`, `runAutomationClicked` | Setup › Automation (in the sidebar layout Run Automation is the toolbar's far-right primary action, and Manage Schedules opens Schedules from the Automation card) |  |
| `action.BlockView` | BlockView controls | `chevronClicked` | Console (block view) |  |
| `action.BootstrapController` | BootstrapController controls | `browseClicked`, `cloneAndBootstrapClicked`, `createLinkClicked`, `driftRecheckClicked`, `hardenAwsClicked`, `hardenCodexClicked`, `hardenGhClicked`, `hardenHomebrewClicked`, `homebrewDisruptionToggled`, `importRestoreConfigClicked`, `installAllMissingClicked`, `installSoftwareClicked`, `refreshAllTapped`, `restartClicked`, `runFullSetupClicked`, `runRebuildClicked`, `saveClicked`, `saveUsernameClicked`, `stepActionClicked`, `syncDotfilesNowClicked`, `toggleStepDetails` | Setup › Setup steps (in the sidebar layout each step's controls open under its Details button, the current step carries its own action, and Run full setup is the toolbar's far-right primary action) |  |
| `action.CodePreviewController` | CodePreviewController controls | `formatTapped`, `languagePicked`, `newSnippetTapped`, `pasteIntoNewSnippet`, `redoTapped`, `runnersTapped`, `runTapped`, `sandboxChipTapped`, `showFind`, `starterTapped`, `toggleExpandTapped`, `toggleSidebarTapped`, `toggleWrapTapped`, `undoTapped` | Code (in the sidebar layout the toolbar card, the editor card's title row and its More menu. FA-UX-08: with nothing open, the start state's Paste code, its five starters and Blank, and Edit > Paste, which starts a snippet) |  |
| `action.CodePreviewFileSidebar` | CodePreviewFileSidebar controls | `closeClicked`, `rowClicked` | Code (in the sidebar layout the Snippets card) |  |
| `action.CodePreviewWorkbench` | CodePreviewWorkbench controls | `clicked` | Code (the sidebar layout's Quick actions card: New snippet and Import file…, which opens files through the drop path) |  |
| `action.CodeRunOutputPane` | CodeRunOutputPane controls | `clearTapped`, `copyTapped`, `stopTapped` | Code (the run output pane) |  |
| `action.CodeRunResultsDock` | CodeRunResultsDock controls | `clearTapped`, `clicked`, `copyTapped`, `stopTapped` | Code (the sidebar layout's Run results dock: Stop, Copy output, Clear, and the Standard output and Errors tabs) |  |
| `action.CommandEditorController` | CommandEditorController controls | `addParameterClicked`, `removeParameterClicked` | Connections › Commands |  |
| `action.CommandLibraryAIPopover` | CommandLibraryAIPopover controls | `askClicked`, `copyClicked`, `saveTemplateClicked` | Connections › Commands |  |
| `action.CommandLibraryViews` | CommandLibraryViews controls | `addCommandClicked`, `aiActionPicked`, `aiClicked`, `appendToExistingRunbook`, `categoryCommandRowClicked`, `categoryRowClicked`, `chipClicked`, `copyClicked`, `createNewWorkflowRunbook`, `duplicateClicked`, `editClicked`, `favoriteClicked`, `paramValueChanged`, `recentRowClicked`, `searchResultRowClicked`, `sendToHostsClicked`, `sendToTerminalClicked`, `workflowClicked` | Connections › Commands |  |
| `action.CompactMode` | CompactMode controls | `iconClicked` | Menu bar extra (compact mode, unchanged) |  |
| `action.CompactModePopover` | CompactModePopover controls | `cancelSignInTapped`, `captureSubmitted`, `clicked`, `openBoardTapped`, `openWindowTapped`, `settingsTapped`, `signInTapped`, `submitTapped` | Menu bar extra (compact mode; the Today tab's Open Tasks moved into the Bridge-shaped Tasks pane, `action.TasksBridgeView`; MB-1 moved the gear and the tabs into the hero head, unchanged; `signInTapped` and `cancelSignInTapped` are the locked pane's Continue with Google and Cancel while Google sign-in is on) |  |
| `action.CompactModeStatusMenu` | CompactModeStatusMenu controls | `fire` | Menu bar extra (compact mode, unchanged) |  |
| `action.ConsoleComposerPopover` | ConsoleComposerPopover controls | `copyClicked`, `exampleClicked`, `generateClicked`, `retryClicked`, `runClicked` | Console (Compose popover) |  |
| `action.ConsoleController+SRELead` | ConsoleController+SRELead controls | `generatePostmortemClicked`, `startSRELeadForCurrentTabClicked` | Console (SRE Lead) |  |
| `action.ConsoleController+SRELeadPane` | ConsoleController+SRELeadPane controls | `collapseSRELeadClicked` | Console (SRE Lead: fold the pane to its rail) |  |
| `action.ConsoleController+Toolbar` | ConsoleController+Toolbar controls | `analyzeLogsTapped`, `herdrRestartButtonClicked`, `incidentButtonClicked`, `newShellTab`, `refreshBlockView`, `showFind`, `tailLogsTapped`, `toggleBlockView`, `toggleComposer`, `toggleDragForwarding`, `toggleKubeContextBadge`, `toggleQuotaUsage`, `toggleSRELead` | Console (the toolbar above the terminal, unchanged) |  |
| `action.ConsoleStartPage` | ConsoleStartPage controls | `snippetTapped`, `tileClicked` | Console (UX-11: the start page in an empty Console) |  |
| `action.CredentialVaultController` | CredentialVaultController controls | `addTapped`, `clearClipboardNow`, `lockTapped`, `recoveryTapped`, `settingsTapped` | Secrets › Secrets |  |
| `action.CredentialVaultEditorController` | CredentialVaultEditorController controls | `deleteTapped`, `pasteTOTPFromClipboard`, `toggleGenerator` | Secrets › Secrets |  |
| `action.CredentialVaultInspector` | CredentialVaultInspector controls | `copyAccountClicked`, `copyClicked`, `deleteClicked`, `editClicked`, `revealClicked` | Inspector (the credential inspector, hosted in the shell's pane, whose own close button closes it) |  |
| `action.CredentialVaultRecoverySheet` | CredentialVaultRecoverySheet controls | `chooseFile`, `copyCode`, `printCard`, `printNewKey`, `removeKey`, `runImport`, `savePDF` | Secrets › Secrets |  |
| `action.CredentialVaultSettingsController` | CredentialVaultSettingsController controls | `changePasswordClicked`, `syncNowClicked` | Secrets › Secrets |  |
| `action.CredentialVaultTable` | CredentialVaultTable controls | `copyClicked`, `revealClicked` | Secrets › Secrets (a credential row's Reveal, Copy and 2FA code, in the sidebar layout's table; FA-UX-10: on the hovered or selected row Copy reads "Copy password", in the category's word, when the table has room) |  |
| `action.CredentialVaultUnlockView` | CredentialVaultUnlockView controls | `primaryClicked`, `recoveryLinkClicked`, `touchIDClicked` | Secrets › Secrets |  |
| `action.DictationController` | DictationController controls | `cleanupToggled`, `localWhisperToggled`, `modelActionTapped`, `modelDeleteTapped`, `modelMoreTapped`, `refreshTapped`, `resetShortcutTapped`, `statusActionTapped` | Dictation |  |
| `action.DevOpsHubCardsController` | DevOps Hub project cards controls | `heroRowTapped` (the column's Running or Recent row: Open, Start, Retry or Choose Folder), `addTapped` (the column's Add); each card's Start or Stop, Open and Edit icons, its menu (Start, Stop, Restart, Open, Open in Browser, Copy Address, Project Settings…, Show in Finder, Remove from DevOps Hub…) and the table's row actions run through closures | DevOps Hub (the project cards) |  |
| `action.DevOpsHubProjectController` | DevOps Hub project view controls | `backClicked` (Projects, over the hero card), `heroButtonClicked` (Start, Cancel, Retry, Stop, Show It Here, Open in Browser, Project Settings, Change Port, Choose Folder, Show in Finder, Open Privacy Settings, Copy Clone Command, and Reload on "This site keeps crashing"), `buttonClicked` (the running strip: Projects, Copy Address, Reload, Open in Browser, Restart, Stop), `logToggleClicked` | DevOps Hub (a project opened from its card) |  |
| `action.DevOpsHubSettingsSheet` | DevOps Hub Project settings and Add Project sheet | `chooseFolder` (Folder's Choose…), with Save or Add Project and Cancel through the shared form footer | DevOps Hub (a card's Edit, its menu's Project Settings…, the project view's Project Settings…, and the column's Add) |  |
| `action.DictationHistoryAndVocabularyViews` | DictationHistoryAndVocabularyViews controls | `deleteClicked`, `removeTapped` | Dictation |  |
| `action.DiffResultView` | DiffResultView controls | `clicked` | Tools (Diff tool) |  |
| `action.DocsController` | DocsController controls | `backTapped`, `forwardTapped`, `openLiveTapped`, `reloadTapped`, `syncNowTapped` | Knowledge › Docs |  |
| `action.FleetController` | FleetController controls | `bandDismissTapped`, `bandRegenerateTapped`, `crewTapped`, `needsYouSetupTapped`, `openNeedsYouTapped`, `openSetupTapped`, `refreshTapped`, `stopTapped` | Crew › In flight (and the Crew band's Open Setup on Needs you and In flight, when no firstmate home is set; CR-1's band carries the Morning briefing's Regenerate and Dismiss until tomorrow as ghost icons) |  |
| `action.FleetController+Reply` | FleetController+Reply controls | `replyTapped` | Crew › Needs you (the Needs your call list) |  |
| `action.FleetLogListView` | FleetLogListView controls | `toggled` | Crew › Log (UX-07: a run's Show all / Hide) |  |
| `action.FleetMessageComposer` | FleetMessageComposer controls | `cancelTapped`, `sendTapped` | Crew › Needs you, as RP-2's `FleetReplyCard` |  |
| `action.FleetReplyCard` | FleetReplyCard controls | `cancelTapped`, `sendTapped` | Crew › Needs you (RP-2's reply card: the question on a hero head over the prompt well, in the decision row's place) |  |
| `action.FocusTimerViews` | FocusTimerViews controls | `extendTapped`, `finishTapped`, `pauseTapped` | Toolbar (the focus timer chip's ring popover - Pause, +5 min, Finish - opened from the window toolbar's chip) |  |
| `action.GitHubSyncController` | GitHubSyncController controls | `checkConfigRepoAgain`, `openConfigRepoSettings`, `refreshTapped`, `syncAllTapped` | Setup › GitHub sync (the paused-push card's Check again and Open on GitHub, sidebar layout only) |  |
| `action.HelmHeroColumn` | HelmHeroColumn controls | `clicked` | Secrets › Secrets (S-3: the hero column's Kinds and Collections rows, a `HelmHeroNavRow` each; a shared component, it travels with each page that uses it) |  |
| `action.HelmHeroCard` | HelmHeroCard controls | `clicked` | Home (the Morning briefing hero's sentence tiles and its services tile, a `HelmHeroTile` each; each opens the page its fact came from) |  |
| `action.RunbookRun` | RunbookRun controls | `ClosureSleeve.invoke`, `editTapped`, `runTapped` | Runbooks › Runbooks (UX-17: Run, Stop, Edit, a step's check and Send to terminal) |  |
| `action.SetupHeroRow` | SetupHeroRow controls | `pillPressed` | Setup (Sup-1: the hero's pills on all four tabs, each running the tab's own control - Check for updates, Run full setup, Run Automation, Sync All and Refresh) |  |
| `action.ShiftController+Inspector` | ShiftController+Inspector controls | `inspectorPriorityPicked`, `inspectorProjectPicked` | Tasks › Board and List (UX-04: the inspector's project and priority menus) |  |
| `action.ShiftController+Review` | ShiftController+Review controls | `reviewPickDate`, `reviewPushPicked` | Tasks › Weekly review (UX-05: Reschedule's menu) |  |
| `action.ShiftTaskInspector` | ShiftTaskInspector controls | `checkClicked`, `deleteClicked`, `openEditorClicked`, `pressed`, `removeClicked` | Tasks › Board and List (UX-04: the task in the inspector) |  |
| `action.ShiftWeeklyReviewWalk` | ShiftWeeklyReviewWalk controls | `doneTapped`, `dropTapped`, `rescheduleTapped`, `saveTapped`, `skipTapped`, `startTapped`, `stopTapped` | Tasks › Weekly review (UX-05: Start review and the walk) |  |
| `action.VaultHeroSplit` | VaultHeroSplit controls | `fixTapped`, `panelFixTapped` | Secrets › Automic Vault (S-1's split card: View Fix on the gradient and on a launcher's row) |  |
| `action.HealthController` | HealthController controls | `refreshTapped` | Health (the toolbar's Refresh, sidebar layout only) |  |
| `action.HealthCardView` | HealthCardView controls | `copyDiagnostics`, `HealthCopyErrorTarget.run`, `heroRetryTapped`, `openSchedulesTapped` | Health (H-4: the hero column's Retry and Diagnostics pills, beside the toolbar's Copy diagnostics and each row's Retry) |  |
| `action.HelmDataTable` | HelmDataTable controls | `actionClicked`, `menuItemPicked`, `overflowClicked`, `primaryClicked` | Every module (the sidebar layout's one table: a row's headline action, its ⋯ and context menu, and the empty state's action) |  |
| `action.HelmConfirm` | HelmConfirm controls | `cancelClicked`, `confirmClicked`, `extraClicked` | Every module (a shared component; it travels with each page that uses it) |  |
| `action.HelmCommandBlock` | HelmCommandBlock controls | `copyClicked`, `sendClicked` | Console › SRE Lead (phase 2: each command in an answer, with Copy and Send to terminal; a shared component, it travels with each page that uses it) |  |
| `action.HelmDateField` | HelmDateField controls | `cardClicked`, `pickerChanged` | Every module (a shared component; it travels with each page that uses it) |  |
| `action.HelmAccentRow` | HelmAccentRow controls | `rowClicked` | Every module (a shared component; it travels with each page that uses it. Listed under `HelmDesignSystem` until FA-P-07 split that file) |  |
| `action.HelmSegmentedTabs` | HelmSegmentedTabs controls | `pillClicked` | Every module (a shared component; it travels with each page that uses it. Listed under `HelmDesignSystem` until FA-P-07 split that file) |  |
| `action.HelmChoiceCard` | HelmChoiceCard controls | `clicked` | Window (the welcome sheet's profile step, S25) |  |
| `action.HelmFilterBar` | HelmFilterBar controls | `filterTapped` | Every module with a filter row (the "Filter · n" button that opens the folded controls, S16) |  |
| `action.HelmNotice` | HelmNotice controls | `dismissTapped` | Home (the tips notice's Hide tips, S17) |  |
| `action.HelmForm` | HelmForm controls | `choicePicked`, `clicked`, `closeSquareClicked`, `extraPicked`, `fallbackSwitchChanged`, `pillClicked` | Every module (a shared component; it travels with each page that uses it) |  |
| `action.HelmKit` | HelmKit controls | `open`, `picked`, `pressed` | Every module (a shared component; it travels with each page that uses it) |  |
| `action.HelmModuleCard` | HelmModuleCard controls | `PeekRowClick.fire`, `cardClicked`, `footerActionTapped`, `headerActionTapped`, `headerMenuTapped`, `heroListActionTapped` | Every module (a shared component; it travels with each page that uses it) |  |
| `action.HelmPageSidebar` | HelmPageSidebar controls | `emptyStateActionClicked`, `footerLinkClicked`, `rowClicked` | Every module (a shared component; it travels with each page that uses it) |  |
| `action.HelmPlateCard` | HelmPlateCard controls | `deleteClicked`, `openClicked` | Every module (a shared component; it travels with each page that uses it) |  |
| `action.HelmRevealableSecretField` | HelmRevealableSecretField controls | `toggleReveal` | Every module (a shared component; it travels with each page that uses it) |  |
| `action.HelmZoomStepper` | HelmZoomStepper controls | `larger`, `reset`, `smaller` | Every module (a shared component; it travels with each page that uses it) |  |
| `action.HomeCardLayout` | HomeCardLayout controls | `WorkspaceSidebarMenuItem.fire`, `addClicked`, `doneClicked`, `earlierClicked`, `hideClicked`, `laterClicked`, `resetClicked`, `resetSizeClicked` | Home (Customize: the tray's Add a Card, Reset Layout and Done, and each card's Reset Size, earlier, later and hide; the size itself is dragged from the card's edges) |  |
| `action.HomeCardStyle` | HomeCardStyle controls | `Dispatcher.pick` | Home (the palette button on the Claude usage and Fleet hero cards: Size - Narrow, Default, Full width - on Home's own arranged cards, Colour - the theme accent (the theme's hero colour, which a palette may pin), seven presets or a custom colour that stay as picked in every theme - wherever the card is drawn, and Hide from Home on Home's own arranged cards) |  |
| `action.HostEditorController` | HostEditorController controls | `advancedToggled`, `deleteHost`, `editPortForwarding`, `panelCancelClicked`, `panelMenuClicked`, `panelMenuItemPicked`, `panelPrimaryClicked`, `panelSaveClicked`, `panelTestClicked`, `pickColor`, `pickIcon`, `pillClicked` | Connections › Hosts (host editor) |  |
| `action.HelmCardGrid` | HelmCardGrid controls | `HelmGridCardMenuBox.fire`, `actionClicked`, `emptyActionClicked` | Connections › Hosts and Keys (H1, K1: a card's bolt and pencil, its context menu and the empty state's action) |  |
| `action.PortForwardInlineEditor` | PortForwardInlineEditor controls | `addClicked`, `kindChanged`, `removeClicked` | Connections › Hosts (H6: a host's port forwards, edited inline in the side panel's form) |  |
| `action.SSHConfigImportPanel` | SSHConfigImportPanel controls | `cancelClicked`, `importClicked` | Connections › Hosts (X1: Add Host's Import from SSH Config previews the hosts `~/.ssh/config` names in the side panel, each ticked or not, and saves exactly the ticked ones) |  |
| `action.HelmSplitButton` | HelmSplitButton controls | `HelmSplitButtonItemBox.fire`, `mainClicked`, `menuClicked` | Connections › Hosts and Keys (H8 and K2: Add Host and New Key at the page bar's far right since Hs-5, each an action and a menu of the other ways in) |  |
| `action.HelmSegmentGroup` | HelmSegmentGroup controls | `fire`, `openMenu` | Every module with page tools (Hs-5: a page's tools as one segmented capsule in the page bar under the toolbar; when the row runs short the group folds to one menu button, whose rows run each segment's own action; a shared component, it travels with each page that uses it) |  |
| `action.HostEditorParts` | HostEditorParts controls | `importClicked`, `newKeyClicked`, `rowClicked` | Inspector (Host-1: the host form's SSH key list - a row chooses a key, New Key and Import open the key form - and the key form's ~/.ssh list) |  |
| `action.HostsController` | HostsController controls | `groupPicked`, `newSnippet`, `findOrConnectClicked`, `self.tagChipClicked`, `tagOverflowClicked`, `tagOverflowItemPicked`, `expiryRemindersTapped` | Connections › Hosts |  |
| `action.HostsController+HeroColumn` | HostsController+HeroColumn controls | `heroRecentTapped` | Connections › Hosts and Snippets (C-4: the hero column's Recent pills, Switch for a live session and Connect otherwise; sidebar layout only) |  |
| `action.HostsController+SnippetsHero` | HostsController+SnippetsHero controls | `heroRecentTapped` | Connections › Snippets (UI-10: Grant access… beside the trigger switch in the hero column, the same Accessibility prompt the strip's button opens; sidebar layout only) |  |
| `action.HostsController+KeysHero` | HostsController+KeysHero controls | `heroRecentTapped` | Connections › Keys (the hero column on the Keys tab: a Recent key's Copy pill, and Add a key's Generate and Import, which open K2's new-key form; sidebar layout only) |  |
| `action.IncidentCardView` | IncidentCardView controls | `addNoteClicked`, `endIncidentClicked`, `openEvidenceClicked`, `exportClicked` | Console (incident card) |  |
| `action.KeyboardShortcutsSheetController` | KeyboardShortcutsSheetController controls | `closeSheet`, `customizeShortcuts` | Main menu › Help (Keyboard Shortcuts sheet; T7 added Customize…, which opens Settings › Shortcuts) |  |
| `action.KeyEditorParts` | KeyEditorParts controls | `rowClicked` | Inspector (Key-1: how a new key is added - generate, import, or a key pair in ~/.ssh) |  |
| `action.KeyEditorController` | KeyEditorController controls | `clicked`, `copyFingerprint`, `copyPublicKey`, `deleteKey`, `generateKey`, `hostLinkClicked`, `panelCancelClicked`, `panelMenuClicked`, `panelMenuItemPicked`, `panelSaveClicked`, `showCertificate`, `useExistingKey`, `verifyImport` | Inspector (K6, K7, K8: in the sidebar layout a key is edited, and a new one made, in the side panel - Copy Public Key at its foot until something changes, then Cancel and Save Key, and the hosts using it as links to them). New Key's sheet: the Import drop zone opens the file chooser when clicked (`clicked`), and "Add a certificate (optional)" shows the certificate field (`showCertificate`) |  |
| `action.KubernetesController` | KubernetesController controls | `clearTailTapped`, `closeDescribeTapped`, `copyDescribeTapped`, `duplicateFeedTapped`, `feedTabPicked`, `namespaceCommitted`, `namespacePicked`, `openHostsTapped`, `refreshTapped`, `retryFeedTapped`, `retryStuckClusterRefreshTapped`, `revealHostTapped`, `toggleErrorsOnlyTapped`, `togglePauseTapped` | Kubernetes |  |
| `action.KubernetesController+Render` | KubernetesController+Render controls | `togglePodSelection` | Kubernetes |  |
| `action.KubernetesSetupSteps` | KubernetesSetupSteps controls | `actionTapped` | Kubernetes (UI-11: Open in Console on the next setup step, which reveals the scoped host's page as the feed card's own Open in Console does) |  |
| `action.WorkspaceGoMenu` | WorkspaceGoMenu controls | `WorkspaceShellController.selectModuleFromMenu`, `WorkspaceShellController.selectModuleTabFromMenu` | Main menu › Go (the sidebar layout's map of modules and tabs, R2-UX-02) |  |
| `action.LockScreenController` | LockScreenController controls | `anotherTapped`, `cancelSignInTapped`, `checkAgainTapped`, `continueTapped`, `copySetupCommandTapped`, `googleNoteLinkTapped`, `localAuthTapped`, `pasteSubmitted`, `pinTapped`, `submitTapped` | Window (the lock overlay; since R2-SEC-06 Automic Vault's install is the Homebrew command in the copyable setup well, which Copy copies, rather than a button that ran it; `fm/grandline-google-signin-lock` added the Google mode's Continue with Google, Cancel, the client paste, Pin this account, Use another account and the note's link, none of which exists in a password state) |  |
| `action.LogAnalyzerController` | LogAnalyzerController controls | `addClipboardAsEvidence`, `addCurrentInputAsEvidence`, `addFileTapped`, `analyzeClipboard`, `analyzeTapped`, `clearTapped`, `comparePickerChanged`, `copyCommandTapped`, `copyComparison`, `copyEvidence`, `copyNextSteps`, `copyRootCause`, `createIncident`, `focusInput`, `goToConsole`, `investigateFurther`, `modeChanged`, `newInvestigation`, `overrideChanged`, `runCompare`, `sendCommandTapped`, `showAllTapped`, `sourceChanged`, `storageRowClicked`, `toggleHistory`, `toggleRedactions`, `wrapLinesTapped` | Logs (in the sidebar layout Analyze is the toolbar's far-right primary action, Clear and Wrap lines are on the Input card, and Investigate Further, Create Incident and ⋯ are under the likely cause; in the floating bar Wrap lines is on the Provided output card, R2-BUG-16) |  |
| `action.LogAnalyzerViews` | LogAnalyzerViews controls | `rowClicked` | Logs |  |
| `action.main` | main controls | `AppDelegate.grabTextFromScreen`, `AppDelegate.openFocusTimerWindow`, `AppDelegate.openPageInNewWindow`, `AppDelegate.showAllDestinations`, `AppDelegate.showKeyboardShortcuts`, `AppDelegate.showManualChecks`, `AppDelegate.showPageShortcuts`, `AppDelegate.showShiftQuickCapture`, `AppDelegate.showUnifiedSearch`, `ConsoleController.showFind`, `ConsoleController.toggleSRELeadFocus`, `CredentialVaultController.copyUserName`, `NSApplication.arrangeInFront`, `NSApplication.hide`, `NSApplication.hideOtherApplications`, `NSApplication.orderFrontStandardAboutPanel`, `NSApplication.terminate`, `NSApplication.unhideAllApplications`, `NSText.copy`, `NSText.cut`, `NSText.paste`, `NSText.selectAll`, `NSWindow.performMiniaturize`, `NSWindow.performZoom`, `NSWindow.runToolbarCustomizationPalette`, `Navigator.activateConsoleFind`, `Navigator.analyzeClipboardInLogAnalyzer`, `Navigator.captureScreenRegionFromMenu`, `Navigator.copyWhiteboardImageFromMenu`, `Navigator.logAnalyzerCopyAnalysis`, `Navigator.logAnalyzerCreateRCA`, `Navigator.logAnalyzerInvestigateFurther`, `Navigator.logAnalyzerSendToTerminal`, `Navigator.newContextualItem`, `Navigator.newHostFromMenu`, `Navigator.newKeyFromMenu`, `Navigator.newShiftFollowUpFromMenu`, `Navigator.newShiftProjectFromMenu`, `Navigator.newShiftTaskFromMenu`, `Navigator.newSnippetFromMenu`, `Navigator.nextSession`, `Navigator.previousSession`, `Navigator.revealHostsQuickConnect`, `Navigator.runCodeSnippetFromMenu`, `Navigator.selectHosts`, `Navigator.selectKeys`, `Navigator.selectSessionByShortcut`, `Navigator.selectSettings`, `Navigator.selectSnippets`, `Navigator.showLogAnalyzer`, `Navigator.showShiftWeeklyReview`, `Navigator.toggleCodePreviewSidebarFromMenu`, `WorkspaceShellController.selectModuleTabByNumber`, `WorkspaceShellController.selectNextModuleTab`, `WorkspaceShellController.selectPreviousModuleTab`, `WorkspaceShellController.toggleClipboardHistory`, `WorkspaceShellController.toggleInspectorFromMenu`, `WorkspaceShellController.togglePageColumnFromMenu`, `WorkspaceShellController.toggleSidebarFromMenu` | Main menu (these are the menu items' targets - see the menu rows) |  |
| `action.MorningBriefingCard` | MorningBriefingCard controls | `dismissClicked`, `refreshClicked` | Home (Morning briefing card) |  |
| `action.MultiHostSendPicker` | MultiHostSendPicker controls | `checkClicked`, `pillClicked` | Connections › Hosts (send to many hosts) |  |
| `action.NotebookController` | NotebookController controls | `ClosureSleeve.invoke`, `newPageTapped`, `todayTapped`, `toolbarModePicked` | Knowledge › Notebook (in the sidebar layout every one of them is in the window toolbar - R2-UX-06) |  |
| `action.NotebookWriteView` | NotebookWriteView controls | `slashPicked` | Notebook (FA-UX-05: a `/` on an empty line in Write offers headings, lists, a to-do, a quote, a code block and a divider) |  |
| `action.NotificationBridgePanel` | NotificationBridgePanel controls (the hero head's Inbox, Snoozed and Mark all read pills, the triage cards' footer buttons, Hide, and the Snoozed list's Unsnooze) | `expandClicked`, `hideClicked`, `markAllReadClicked`, `primaryClicked`, `segmentPillClicked`, `snoozeClicked`, `unsnoozeClicked` | Toolbar (in the sidebar layout the notifications button opens the triage-card panel: a hero head with the verdict, a ring of unread items, and Inbox, Snoozed and Mark all read as pills; then one card per item with its action, Show N and a Snooze menu in the card's footer, and Hide on informational cards) |  |
| `action.NotificationCenterPopover` | NotificationCenterPopover controls | `actionClicked` | Toolbar (the notifications button opens the same Notification Center) |  |
| `action.PasswordGeneratorPanel` | PasswordGeneratorPanel controls | `copyTapped`, `lengthChanged`, `regenerate`, `useTapped` | Secrets › Secrets (password generator) |  |
| `action.PoneglyphMenuBar` | PoneglyphMenuBar controls | `copyTapped`, `iconClicked`, `openVault` | Menu bar extra (Poneglyph, unchanged) |  |
| `action.PortForwardingController` | PortForwardingController controls | `addRuleClicked`, `cancel`, `kindChanged`, `removeClicked`, `save` | Connections › Hosts (host editor) |  |
| `action.PostmortemsController` | PostmortemsController controls | `openLogAnalyzerTapped`, `seedExamplePostmortemTapped` | Runbooks › Postmortems |  |
| `action.QuotaUsagePopover` | QuotaUsagePopover controls | `copyClicked`, `refreshClicked` | Console (Claude usage popover) |  |
| `action.ReadingListCardView` | ReadingListCardView controls | `copyLinkTapped`, `deleteTapped`, `editTagsTapped`, `openExternallyTapped`, `openTapped`, `summariseTapped`, `toggleReadTapped` | Knowledge › Reading list |  |
| `action.ReadingListController` | ReadingListController controls | `addExampleLinkTapped`, `closeReaderTapped`, `pasteTapped`, `readerBackTapped`, `readerOpenExternallyTapped`, `readerReloadTapped`, `refreshMetadataTapped`, `saveTapped`, `notebookPagePicked`, `readerModeTapped` | Knowledge › Reading list |  |
| `action.ReviewController` | ReviewController controls | `refreshTapped`, `toggleFailureDetail` | Crew › Review (CR-1: in the sidebar layout Show folder path is a ghost pill on the Crew band, which shows the path on the band) |  |
| `action.RunbooksController` | RunbooksController controls | `ClosureSleeve.invoke`, `newRunbookTapped`, `rowClicked`, `seedExampleRunbookTapped`, `attachMenuPicked` | Runbooks › Runbooks |  |
| `action.ScheduleEditorController` | ScheduleEditorController controls | `deleteSchedule` | Schedules |  |
| `action.ScheduleHistoryController` | ScheduleHistoryController controls | `closeClicked`, `viewLogClicked` | Schedules |  |
| `action.ScheduleRunLogController` | ScheduleRunLogController controls | `closeClicked`, `copyLogClicked`, `copyReportClicked`, `toggleRawClicked` | Schedules |  |
| `action.SchedulesCardView` | SchedulesCardView controls | `deletePicked`, `editPicked`, `newScheduleClicked`, `openDestinationPicked`, `overflowClicked`, `reviewClicked`, `runNowPicked`, `stopClicked`, `stopPicked`, `viewHistoryPicked` | Schedules |  |
| `action.SchedulesController` | SchedulesController controls | `addExampleScheduleTapped`, `refreshTapped` | Schedules |  |
| `action.ConsoleSessionBand` | ConsoleSessionBand controls | `chipClicked`, `closeClicked` | Console (Con-1's session band: a session chip switches to it, its close ends it after a confirm, This Mac and Connect; sidebar layout only) |  |
| `action.SettingsForm` | SettingsRow controls | `moreTapped` | Settings, every page (FA-UX-12: a row's More, which opens the rest of what the row has to say and reads Less once open) |  |
| `action.SettingsShortcutsPage` | SettingsShortcutsPage controls | `resetRowClicked`, `restoreAllDefaults` | Settings › Shortcuts (T6: a configurable row's own reset to its default, and Restore All Defaults, which asks first) |  |
| `action.SettingsController` | SettingsController controls | `goBack`, `goForward`, `matchMacOSTapped`, `openOverviewTapped`, `textFieldChanged` | Settings (R2-UX-08: `goBack` and `goForward` are the floating bar's header arrows; in the sidebar layout the window's Back and Forward walk the categories instead. Set-2: `matchMacOSTapped` is Appearance's split-card pill and `openOverviewTapped` is Briefings'. FR5-P-06 of full review 5 moved each page's own controls to its `SettingsController+*` file, listed in the rows below) |  |
| `action.SettingsController+Appearance` | Appearance page controls | `uiScaleClicked` | Settings › Appearance (FR5-P-06: the Interface text size buttons) |  |
| `action.SettingsController+Backup` | Backup & Restore page controls | `exportBackupClicked`, `importBackupClicked` | Settings › Backup & Restore (FR5-P-06; in the sidebar layout Export and Import are the split card's pills) |  |
| `action.SettingsController+Storage` | Storage row controls | `clearArticleTextClicked` | Settings › Backup & Restore (FR5-O-02 of full review 5: Clear Saved Article Text…, after a confirm) |  |
| `action.SettingsController+Capture` | Capture page controls | `openAccessibilitySettings`, `resetQuickCaptureShortcut` | Settings › Capture (FR5-P-06; in the sidebar layout Restore Default is the split card's pill) |  |
| `action.SettingsController+Intents` | App Intents & Shortcuts page controls | `openShortcutsApp` | Settings › App Intents & Shortcuts (FR5-P-06) |  |
| `action.SettingsController+Security` | Security page controls | `disableSudoTouchIDClicked`, `enableSudoTouchIDClicked`, `lockThresholdPicked`, `openDictationPage`, `openVault`, `pinWithGoogleTapped`, `recheckSudoTouchIDClicked`, `relaunchTapped` | Settings › Security (FR5-P-06; `relaunchTapped` is the Relaunch Grand Line button beside the lock thresholds; `pinWithGoogleTapped` is Pin with Google… and Change…; `openDictationPage` is Open Dictation on Vegapunk's dictation row) |  |
| `action.SettingsController+Terminal` | Terminal page controls | `chooseShellCwd`, `fontPresetClicked`, `openShortcutsPage` | Settings › Terminal (FR5-P-06) |  |
| `action.SettingsTerminalColors` | Settings › Terminal's Terminal colours choices | `clicked` | Settings › Terminal (the theme split: Match app theme and Choose a scheme, each a selectable card; the scheme cards and the light and dark pair use the shared theme card and field card) |  |
| `action.TerminalHighlightSettings` | Settings › Terminal's keyword highlighting cards | `addRule`, `cancelRule`, `colorPicked`, `deleteRule`, `editRule`, `restoreDefaults`, `ruleColorPicked`, `saveRule` | Settings › Terminal (T2: a colour per highlight class and Restore Defaults, beside the card's switches; T3: Add Rule, and each custom rule's Edit and Delete, with Save, Cancel and the colour in the rule editor inside the Custom rules card) |  |
| `action.HomeGetStarted` | Home's Get started card | `footPrimaryTapped`, `footSecondaryTapped`, `hideTapped`, `tapped` | Home (FA-UX-04: a Personal Home's three steps, each opening its page, the sample workspace's Load and Start empty, then Clear the sample and Keep it, and Hide) |  |
| `action.TrashPanelController` | The Trash panel | `deleteNowTapped`, `emptyTapped`, `restoreTapped` | Sidebar (FA-UX-06: the foot's Trash row opens it - Restore on a row, Delete Now in a row's menu, and Empty Trash, both of which ask) |  |
| `action.SettingsThemeCard` | SettingsThemeCard controls | `cardClicked` | Settings › Appearance |  |
| `action.ShiftBoardViews` | ShiftBoardViews controls | `addTapped`, `cardClicked`, `chipClicked`, `clearFilterTapped`, `fire`, `menuDelete`, `menuFocus`, `menuMove`, `menuOpen`, `menuPush`, `quickActionTapped` | Tasks › Board |  |
| `action.ShiftConflictController` | ShiftConflictController controls | `applyClicked`, `cancelClicked`, `choiceClicked` | Tasks (sync conflict sheet) |  |
| `action.ShiftController` | ShiftController controls | `addExampleTaskTapped`, `colourMenuPicked`, `detailBackClicked`, `detailSaveClicked`, `followUpTableCheckClicked`, `newTaskClicked`, `openFailedFile`, `projectMenuPicked`, `scopeMenuPicked`, `sortMenuPicked`, `tableCheckClicked` | Tasks (the scope, project, sort and Colour by menus the band and the calendar's month head open - Tf-2 and Cf-4 - and the List table's check and the Follow-ups table's check are the sidebar layout's) |  |
| `action.ShiftProjectHuePicker` | ShiftProjectHuePicker controls | `picked` | Tasks (the project sheet's and project detail's colour row, S13) |  |
| `action.ShiftFollowUpEditorController` | ShiftFollowUpEditorController controls | `deleteFollowUp` | Tasks (follow-up editor; also opened from Calendar) |  |
| `action.ShiftImageAttachmentWell` | ShiftImageAttachmentWell controls | `removeClicked` | Tasks (task editor attachments) |  |
| `action.ShiftMenuBar` | ShiftMenuBar controls | `iconClicked`, `quickAddSubmitted` | Menu bar extra (Tasks: the icon and the quick-add field are unchanged; the popover's own actions are `action.TasksBridgeView`) |  |
| `action.ShiftProjectDetailView` | ShiftProjectDetailView controls | `checkboxClicked`, `chevronClicked` | Tasks (the project page, unchanged) |  |
| `action.ShiftCalendarHero` | ShiftCalendarHero controls | `colourMenuTapped`, `nextTapped`, `previousTapped`, `projectMenuTapped`, `scopeMenuTapped`, `todayTapped`, `toggleTapped`, `calendarsMenuTapped`, `filtersMenuTapped` | Calendar (Cal-8, sidebar layout: the month head's previous, next and Today pills, its Cf-4 scope, project and Colour by menus, the Filters menu that holds those menus when the head is too narrow for them (FA-UI-04), and the Unscheduled head's fold and expand buttons) |  |
| `action.ShiftHeroBand` | ShiftHeroBand controls | `clicked`, `prioritiesTapped`, `projectTapped`, `recentTapped`, `sortTapped` | Tasks (Tf-2, sidebar layout: the band's figure buttons, its Smart views pills and its project and sort menus) |  |
| `action.TaskCalendarController` | TaskCalendarController controls | `openClicked`, `restoreClicked`, `skipClicked` | Tasks › Calendar (a repeating task's chip menu: Skip This Occurrence on its chip or a projection, Restore This Occurrence on a skipped date, and Open Task…) |  |
| `action.ShiftProjectViews` | ShiftProjectViews controls | `openClicked`, `statusButtonClicked`, `statusItemSelected` | Tasks (the projects panel under the view, unchanged) |  |
| `action.ShiftQuickCapture` | ShiftQuickCapture controls | `askTheCrew`, `clicked` | System (⌥Space quick capture panel, unchanged) |  |
| `action.ShiftScheduleEditor` | ShiftScheduleEditor controls | `countDownClicked`, `countUpClicked`, `doneClicked`, `endChosen`, `estimateChosen`, `intervalDownClicked`, `intervalUpClicked`, `monthlyChosen`, `openClicked`, `quickClicked`, `reminderChosen`, `repeatChosen`, `unitChosen`, `weekdayClicked` | Tasks (the When panel: in the task editor sheet, and as the Calendar's popover from a chip or a tray row's Pick…) |  |
| `action.ShiftSnoozeCustomController` | ShiftSnoozeCustomController controls | `cancel`, `confirm` | Tasks (snooze sheet) |  |
| `action.ShiftTaskEditorController` | ShiftTaskEditorController controls | `chooseImageClicked`, `deleteTask`, `dismissDetected`, `priorityItemSelected`, `projectItemSelected` | Tasks (task editor; also the inspector's fields) |  |
| `action.SnippetEditorController` | SnippetEditorController controls | `deleteSnippet` | Connections › Snippets (snippet editor) |  |
| `action.SnippetExpansionPanel` | SnippetExpansionPanel controls | `requestPermission` | Connections › Snippets (the expansion switch: a plain row over the table) |  |
| `action.SRELeadChatView` | SRELeadChatView controls | `chipClicked`, `copyClicked`, `expandClicked`, `retryClicked`, `sendOrStop` | Console (SRE Lead pane) |  |
| `action.SRELeadChatView+Evidence` | SRE Lead evidence rows | `backClicked`, `contextClicked`, `showClicked` | Console › SRE Lead (phase 3: each claim's checked quote, with Show in terminal, 5 / 15 / 50 lines of context and Back to answer) |  |
| `action.SRELeadChatView+Incident` | SRE Lead incident card | `backClicked`, `foldClicked`, `showClicked` | Console › SRE Lead (phase 4: the folds past four claims or steps, the timeline of what SRE Lead ran, and its Show output and Back to answer) |  |
| `action.SRELeadPaneChrome` | SRELeadPaneChrome controls | `expandClicked` | Console (SRE Lead: the rail opens the pane back out) |  |
| `action.StackLookoutPanel` | Stack Lookout tab controls | `addProjectClicked`, `cancelClicked`, `dismissHintClicked`, `refreshClicked`, `settingsClicked` (the toolbar row and the hint), with the covers' Choose Folder, Check Again, Try Again, Collect Now and Back through the same panel | Tools (the Stack Lookout tab) |  |
| `action.StackLookoutSettingsSheet` | Stack Lookout Settings sheet controls | `addProject`, `removeClicked` (a project row), with each path's Choose… and Save or Cancel through the shared form footer | Tools (the Stack Lookout tab's gear) |  |
| `action.StickyBoardController` | StickyBoardController controls | `archiveToggleTapped`, `newNoteTapped`, `seedExampleNoteTapped` | Sticky Board |  |
| `action.StickyBoardViews` | StickyBoardViews controls | `addClicked`, `archiveClicked`, `boxClicked`, `colorClicked`, `deleteClicked`, `makeTaskClicked`, `newTapped`, `overflowClicked`, `swatchClicked`, `tidyTapped`, `toggleChecklistClicked`, `typePicked`, `typeTapped`, `unarchiveClicked` | Sticky Board (Sk-1's floating pill adds a note and filters the board by colour; FA-UX-09 adds search, Tidy and the face and size menu) |  |
| `action.SyncPanelController` | The toolbar sync item's panel | `copiesTapped`, `setUpTapped`, `syncNowTapped`, `tasksTapped` | Toolbar (FA-UX-02: the sync item's panel - Sync Now, Show in Finder for the conflict copies, Open Tasks for a held choice, and Set Up Sync where Setup has not been done) |  |
| `action.SyncStatusChip` | The sync chip on a page's header line | `clicked` | Every module (FA-UX-03: Notebook, Sticky Board, Reading list, Code, Whiteboard, Secrets and Tasks show one chip saying where their things are kept, which opens the toolbar's sync panel) |  |
| `action.StrawHatChatView` | StrawHatChatView controls | `cardClicked`, `submit` | Crew › Ask the crew |  |
| `action.StrawHatController` | StrawHatController controls | `newConversationTapped`, `rosterTapped` | Crew › Ask the crew |  |
| `action.StrawHatCrewViews` | StrawHatCrewViews controls | `activate`, `confirmTapped`, `projectPicked` | Crew › Ask the crew |  |
| `action.StrawHatMenuBar` | StrawHatMenuBar controls | `iconClicked`, `openFullChatTapped`, `submit` | Menu bar extra (Straw Hat, unchanged) |  |
| `action.StrawHatRosterView` | StrawHatRosterView controls | `closeClicked` | Crew › Ask the crew |  |
| `action.TabChipView` | TabChipView controls | `closeClicked`, `duplicateFromMenu`, `reconnectFromMenu`, `renameFromMenu`, `toggleForwardDragsFromMenu` | Console (tab strip) |  |
| `action.TasksBridgeView` | The Tasks popover in the Bridge shape: Now card, Up next, backlog and footer | `checkTapped`, `claimTapped`, `openTapped`, `openTasksTapped`, `pinTapped`, `settingsTapped` | Menu bar extra (the compact popover's Today tab and the Tasks menu bar item: Check off, Start focus and Open on the Now card, a check on each Up next row, Claim on a backlog row, the header's pin, and the footer's Open Tasks and Settings) |  |
| `action.Toast` | Toast controls | `UndoSlot.undoClicked` | Window (toast) |  |
| `action.ToolInstance` | ToolInstance controls | `base64CopyClicked`, `base64DecodeClicked`, `base64EncodeClicked`, `certCopyClicked`, `certInspectClicked`, `cpuCoresCopyClicked`, `cpuMillicoresCopyClicked`, `cpuToCoresClicked`, `cpuToMillicoresClicked`, `cronCopyClicked`, `cronExplainClicked`, `cronRandomClicked`, `diffCompareClicked`, `diffShowOnlyDifferencesToggled`, `epochToHumanClicked`, `humanToEpochClicked`, `jsonBeautifyClicked`, `jsonCopyClicked`, `jsonValidateClicked`, `jwtCopyHeaderClicked`, `jwtCopyPayloadClicked`, `jwtDecodeClicked`, `memoryConvertClicked`, `memoryCopyClicked`, `nowClicked`, `scratchpadCopyAllClicked`, `tsCopyEpochClicked`, `tsCopyHumanClicked`, `yamlBeautifyClicked`, `yamlCopyClicked`, `yamlValidateClicked` | Tools |  |
| `action.ToolsController` | ToolsController controls | `newShellTab`, `toolCardClicked` | Tools |  |
| `action.UnifiedSearch` | UnifiedSearch controls | `clicked` | Toolbar (the search field and its ⌘K palette) |  |
| `action.UpdatesController` | UpdatesController controls | `checkAllTapped`, `UpdatesGroupCardTarget.act`, `UpdatesGroupCardTarget.fold` | Setup › Updates |  |
| `action.VaultController` | VaultController controls | `addSecretTapped`, `cancel`, `checkBackupTapped`, `closeTapped`, `confirm`, `exportRecipeTapped`, `refreshTapped` | Secrets › Automic Vault |  |
| `action.VaultLauncherIssueSheet` | VaultLauncherIssueSheet controls | `closeTapped`, `copyTapped`, `recheckTapped` | Secrets › Automic Vault (a launcher's fix steps) |  |
| `action.VegapunkCardView` | VegapunkCardView controls | `answeringChipPressed` (FA-UX-13: the card's one-line “Answering is off · Open Settings”, once the page's notice has been put away with Got it), `buttonPressed` (a card's footer buttons, the same presses as ⌘1 to ⌘4 while the card has focus; a merge card's have no keys), `chatPressed` (Chat, after the footer's buttons, which opens the card's thread as Return on the card does), `menuPressed` and `menuItemChosen` (the header's ⋯ menu: copy the card as text, its task id or its main link, show the task folder in Finder, and Quick Look the brief or the report), `previousPressed` and `nextPressed` (the header's chevrons, the same steps as K and J through the waiting cards) | Vegapunk (the selected row's card over the island: a captain call's Approve, Critique, Abandon and Save and defer, Answer in Crew, Read it again, Open in Crew, Got it, and Phase 4's Read the checks again and Merge the pull request, which only a click presses) |  |
| `action.VegapunkCardParts` | VegapunkCardParts controls | `toggleCommands` | Vegapunk (the held-call card's Show the commands and Hide the commands, under the legend of keys, which shows or hides the firstmate command each button runs (FA-UI-06)) |  |
| `action.VegapunkController` | VegapunkController controls | `motionTapped`, `openSettingsTapped`, `refreshTapped`, `viewTapped` | Vegapunk (the toolbar's Pause motion, Refresh and Phase 6's Chart or Orbit switch, Try again on a first read that failed, and Open Settings on the notice over a card while answering is off) |  |
| `action.VegapunkHoverCard` | VegapunkHoverCard controls | `openCallTapped` | Vegapunk (a ship's card: Open the call, on a ship whose crewmate waits on the captain, opens that call over the island) |  |
| `action.VegapunkGlanceView` | VegapunkGlanceView controls | `openTapped` | Menu bar extra › Crew tab (Vegapunk Phase 6: the "Waiting on you" section's Open Vegapunk; a row opens the page on that call. It reads only, so nothing here reaches a crewmate) |  |
| `action.VegapunkMergeSection` | VegapunkMergeSection controls | `toggle` | Vegapunk (Phase 4: a merge card's How it was checked and Not done folds. Its pull request and branch are chips, whose Open and Copy are `action.VegapunkChip`'s) |  |
| `action.VegapunkChip` | VegapunkChip controls | `copyPressed`, `mainPressed` | Vegapunk (the card enhancements: a link, path, pull request, commit, branch, task or key in a card's words is a chip. Copy copies its whole value, and its main button opens a link in the browser, shows a path in Finder, or opens a task's card; a code block's Copy copies its code) |  |
| `action.VersionHistory` | A notebook page's Version History sheet | `closeTapped`, `restoreTapped` | Knowledge › Notebook (FA-UX-02: the More menu's Version History…, which lists the page's commits and restores one as a new version) |  |
| `action.VegapunkDetailView` | VegapunkDetailView controls | `copyPressed` | Vegapunk (the card enhancements: Copy at the end of each row of a card's Details, shown while the row is pointed at or has the focus; ⌘C on a focused row copies the same) |  |
| `action.VegapunkRichText` | VegapunkRichText controls | `foldPressed` | Vegapunk (the card enhancements: Show all and Show less under a long body, a long Details value and a long You asked) |  |
| `action.VegapunkStatusEntry` | VegapunkStatusEntry controls | `copyLinePressed`, `toggle` | Vegapunk (the card enhancements: Copy line on a status line shown as an entry, and the fold that keeps what a script said when a write was refused or failed) |  |
| `action.VegapunkPreviewSection` | VegapunkPreviewSection controls | `playAgain`, `reveal` | Vegapunk (Phase 5: a decision card's preview. Play again loads the page from the start, and Show in Finder selects a preview over the cap and opens nothing) |  |
| `action.VegapunkLineView` | VegapunkLineView controls | `openTapped`, `retryTapped`, `sendTapped`, `talkTapped` | Vegapunk (Phase 3: the message box's Send and microphone, Wake again on a note firstmate saved but was not woken for, and Answer or Open on a note whose reply opens as a card; Return sends too) |  |
| `action.VegapunkRailView` | VegapunkRailView controls | `headerClicked` | Vegapunk (the Decisions and Tasks cards on the sea: a click on a card's one line opens its list or closes it, and Return, Space and VoiceOver's press do the same) |  |
| `action.VegapunkThreadView` | VegapunkThreadView controls | `collapseTapped`, `sendTapped` | Vegapunk (Phase 3: a card's thread, its Send and its close button; Return on the card opens it and Return in its field sends) |  |
| `action.WelcomeSheetController` | WelcomeSheetController controls | `backTapped`, `copyCommandTapped`, `nextTapped`, `skipTapped` | Window (first-run welcome sheet; the profile step is the sidebar layout's, R2-UX-01, and its choices are `HelmChoiceCard`s and the look step's are theme tiles since S25) |  |
| `action.WhiteboardComposerPopover` | WhiteboardComposerPopover controls | `appendToggled`, `exampleClicked`, `generateClicked`, `startOverClicked` | Whiteboard |  |
| `action.WhiteboardBoardRow` | WhiteboardBoardRow controls | `deleteFromMenu`, `menuButtonClicked`, `rowClicked` (the row's ⋯ button and right-click menu also reach Rename, Pin to top or Unpin, and Duplicate) | Whiteboard (the board list) |  |
| `action.WhiteboardBoardSidebar` | WhiteboardBoardSidebar controls | `sortClicked`, `sortPicked` | Whiteboard (the board list's sort button: last edited or name) |  |
| `action.WhiteboardController` | WhiteboardController controls | `boardListTapped`, `dslTapped`, `generateTapped`, `imageTapped`, `newBoardTapped` | Whiteboard |  |
| `action.WhiteboardDSLPopover` | WhiteboardDSLPopover controls | `appendToggled`, `componentMenuPicked`, `componentsButtonClicked`, `insertClicked` | Whiteboard |  |
| `action.WhiteboardImagePopover` | WhiteboardImagePopover controls | `cancelClicked`, `chooseClicked`, `clicked`, `drawClicked`, `pasteClicked` | Whiteboard (From image) |  |
| `action.WorkspaceInspector` | WorkspaceInspector controls | `closeClicked` | Inspector (its own close button; the toolbar's inspector button opens it) |  |
| `action.WorkspaceInspectorCrewPanel` | WorkspaceInspectorCrewPanel controls | `suggestedAskTapped` | Inspector (the crew panel's suggested asks, Operator only, S27) |  |
| `action.WorkspaceDetailView` | WorkspaceDetailView controls | `actionClicked` | Inspector (a selected host's, key's or snippet's actions) |  |
| `action.WorkspaceSidebar` | WorkspaceSidebar controls | `WorkspaceSidebarMenuItem.fire`, `clicked`, `rowClicked` (a click on the row already lit: DevOps Hub's goes back to its cards), `trashClicked` | Sidebar (a row's context menu - Open, End Session, Connect to a Host - and the account header's menu, which is Log Out; FA-UX-06: the foot's Trash row, above Settings, opens the Trash panel) |  |
| `action.WorkspaceToolbar` | WorkspaceToolbar controls | `calendarClicked`, `focusChipClicked`, `focusChipFromOverflow`, `inspectorClicked`, `navigationClicked`, `notificationsClicked`, `quickConnectConsoleClicked`, `quickConnectHostsClicked`, `recentsClicked`, `recentsFromOverflow`, `searchClicked`, `showLocationFromOverflow`, `sidebarClicked`, `themeClicked`, `syncClicked`, `syncFromOverflow`, `toggleToolbarNames`, `WorkspaceSidebarMenuItem.fire` | Toolbar (the sidebar shell's window toolbar: the sync item before Search, which opens the sync panel, and its overflow menu item when a narrow window has no room for it (FA-UX-02), the sidebar button, Back and Forward, Recents, the crumb, whose overflow menu item shows the place in the sidebar when a laptop-width window beside the sidebar has no room for it (R2-UX-10), Search, the small field just before the shortcuts that opens the ⌘K palette and is its glyph alone in the compact toolbar (Hs-5: the module's tabs moved to the page bar), Console's Quick Connect icons, a running focus timer's chip and its overflow menu item, the light/dark toggle, notifications, the calendar button, which opens the Calendar from any page, and the inspector button) |  |
| `action.WorkspacePageTabs` | WorkspacePageTabs controls | `capsuleSegmentClicked`, `popupPicked` | Every module with tabs (Hs-5: in the page bar, the module's tabs at the start of the page bar; when the row is still short after every tool has folded, the strip folds to one popup naming the lit tab, and a pick from it opens that tab as a pill click does; Setup's tabs draw as Console's segmented capsule instead of the strip, and a segment click opens its tab the same way) |  |
| `action.MainSplitShellController` | MainSplitShellController controls | `moduleActionTapped` | Every module (the page bar, Hs-5: the module's one action, Home's Customize and Connections' Activity, as a one-segment group at the end of the page bar, before the primary action) |  |
| `action.DayPlanSheets` | Plan my day and Close the day controls | `toggle` (a task's tick) | Home (F-02 of full review 4) |  |
| `action.GrandLineServicesMenu` | Send to Grand Line controls | `cancelTapped`, `saveTapped`, `unlockTapped` | System (F-10 of full review 4: the Services menu's panel) |  |
| `action.HostsController+Expiry` | Expiry reminders popover controls | `changed`, `checkNowTapped` | Connections › Keys (D-03 of full review 4: the Reminders popover) |  |
| `action.IncidentPostmortemExport` | Postmortem export panel controls | `cancelTapped`, `createTapped` | Console (incident card, D-05 of full review 4) |  |
| `action.MacCalendar` | Meeting card controls | `openCalendar`, `prepTapped` | Calendar (F-01 of full review 4: a meeting's card) |  |
| `action.PageWindows` | Page window controls | `backTapped`, `showTapped`, `toggle` | Window (F-15 of full review 4: the placeholder's Show it and Bring it back here, and the titlebar's On top) |  |
| `action.ReadingListReaderView` | Reader mode controls | `originalTapped`, `tryAgainTapped` | Knowledge › Reading list (F-03 of full review 4) |  |
| `action.RunbookRunMode` | Runbook run mode controls | `tapped` (the step panel's Run, Mark done, Skip and Retry) | Runbooks › Runbooks (D-01 of full review 4) |  |
| `action.ScreenTextGrab` | Grab text result controls | `buttonTapped`, `closeTapped` | Main menu › Tasks (F-06 of full review 4: the result panel) |  |
| `action.SettingsController+Spotlight` | Spotlight settings controls | `removeAllFromSpotlight` | Settings › Security (F-04 of full review 4) |  |
| `action.ShiftCalendarViews` | Calendar view controls | `ClosureSleeve.invoke` (the Mac calendars menu's items) | Calendar (F-01 of full review 4) |  |
| `action.VoiceMemoViews` | Voice memo controls | `cancelTapped`, `copyTapped`, `linePicked`, `playTapped`, `scrubbed`, `tapped`, `taskPicked`, `taskTapped` | Knowledge › Notebook (F-05 of full review 4: the memo strip and the HUD) |  |

## Lock-gated surfaces

`AppLockedSurface`: every surface that asks the app lock before showing the captain's data.

| ID | Feature | Today | New shell | Evidence |
|---|---|---|---|---|
| `lock.allDestinations` | App-lock gate: allDestinations | AppLockGate consults this before showing the captain's data off the main window | Sidebar (it sits inside the locked window, so the window's lock overlay covers it) |  |
| `lock.appIntentAskCrew` | App-lock gate: appIntentAskCrew | AppLockGate consults this before showing the captain's data off the main window | System (App Intent, unchanged gate) |  |
| `lock.appIntentCopyCredential` | App-lock gate: appIntentCopyCredential | AppLockGate consults this before showing the captain's data off the main window | System (App Intent, unchanged gate) |  |
| `lock.appIntentNewNote` | App-lock gate: appIntentNewNote | AppLockGate consults this before showing the captain's data off the main window | System (App Intent, unchanged gate) |  |
| `lock.appIntentNewTask` | App-lock gate: appIntentNewTask | AppLockGate consults this before showing the captain's data off the main window | System (App Intent, unchanged gate) |  |
| `lock.appIntentStartTimer` | App-lock gate: appIntentStartTimer | AppLockGate consults this before showing the captain's data off the main window | System (App Intent, unchanged gate) |  |
| `lock.clipboardHistory` | App-lock gate: clipboardHistory | AppLockGate consults this before showing the captain's data off the main window | Window (clipboard history panel, unchanged gate) |  |
| `lock.compactModeMenu` | App-lock gate: compactModeMenu | AppLockGate consults this before showing the captain's data off the main window | Menu bar extra (unchanged gate) |  |
| `lock.compactModePopover` | App-lock gate: compactModePopover | AppLockGate consults this before showing the captain's data off the main window | Menu bar extra (unchanged gate) |  |
| `lock.crewReply` | App-lock gate: crewReply | AppLockGate consults this before showing the captain's data off the main window | Crew › In flight (unchanged gate) |  |
| `lock.devopsHubSiteDialog` | App-lock gate: devopsHubSiteDialog | AppLockGate consults this before a DevOps Hub site's own alert, confirm, prompt or file panel can show (B-04) | DevOps Hub (a project's site) |  |
| `lock.dictation` | App-lock gate: dictation | AppLockGate consults this before showing the captain's data off the main window | Dictation (unchanged gate) |  |
| `lock.incidentCard` | App-lock gate: incidentCard | AppLockGate consults this before showing the captain's data off the main window | Console (unchanged gate) |  |
| `lock.menuBarContent` | App-lock gate: menuBarContent | AppLockGate consults this before showing the captain's data off the main window | Menu bar extra (unchanged gate) |  |
| `lock.menuBarPopover` | App-lock gate: menuBarPopover | AppLockGate consults this before showing the captain's data off the main window | Menu bar extra (unchanged gate) |  |
| `lock.notificationAction` | App-lock gate: notificationAction | AppLockGate consults this before showing the captain's data off the main window | System (notification buttons, unchanged gate) |  |
| `lock.poneglyphMenuBarPopover` | App-lock gate: poneglyphMenuBarPopover | AppLockGate consults this before showing the captain's data off the main window | Menu bar extra (unchanged gate) |  |
| `lock.quickCapture` | App-lock gate: quickCapture | AppLockGate consults this before showing the captain's data off the main window | System (⌥Space, unchanged gate) |  |
| `lock.screenCapture` | App-lock gate: screenCapture | AppLockGate consults this before showing the captain's data off the main window | Whiteboard (screen capture, unchanged gate) |  |
| `lock.snippetExpansion` | App-lock gate: snippetExpansion | AppLockGate consults this before showing the captain's data off the main window | System (snippet expansion, unchanged gate) |  |
| `lock.strawHatChat` | App-lock gate: strawHatChat | AppLockGate consults this before showing the captain's data off the main window | Crew › Ask the crew (unchanged gate) |  |
| `lock.strawHatMenuBarPopover` | App-lock gate: strawHatMenuBarPopover | AppLockGate consults this before showing the captain's data off the main window | Menu bar extra (unchanged gate) |  |
| `lock.tabShortcuts` | App-lock gate: tabShortcuts | AppLockGate consults this before showing the captain's data off the main window | Console (tab shortcuts, unchanged gate) |  |
| `lock.terminalAutoReconnect` | App-lock gate: terminalAutoReconnect | AppLockGate consults this before showing the captain's data off the main window | Console (unchanged gate) |  |
| `lock.terminalFocus` | App-lock gate: terminalFocus | AppLockGate consults this before showing the captain's data off the main window | Console (unchanged gate) |  |
| `lock.terminalSession` | App-lock gate: terminalSession | AppLockGate consults this before showing the captain's data off the main window | Console (unchanged gate) |  |
| `lock.unifiedSearch` | App-lock gate: unifiedSearch | AppLockGate consults this before showing the captain's data off the main window | Toolbar (⌘K palette, unchanged gate) |  |
| `lock.whiteboardCopy` | App-lock gate: whiteboardCopy | AppLockGate consults this before showing the captain's data off the main window | Whiteboard (unchanged gate) |  |
| `lock.widgetSnapshot` | App-lock gate: widgetSnapshot | AppLockGate consults this before showing the captain's data off the main window | System (widgets, unchanged gate) |  |
| `lock.grabText` | App-lock gate: grabText | AppLockGate consults this before showing the captain's data off the main window | Main menu › Tasks (F-06 of full review 4) |  |
| `lock.pageWindow` | App-lock gate: pageWindow | AppLockGate consults this before showing the captain's data off the main window | Window (F-15 of full review 4) |  |
| `lock.servicesMenu` | App-lock gate: servicesMenu | AppLockGate consults this before showing the captain's data off the main window | System (F-10 of full review 4: the Services menu files nothing while locked) |  |
| `lock.spotlightResult` | App-lock gate: spotlightResult | AppLockGate consults this before showing the captain's data off the main window | System (F-04 of full review 4: a Spotlight result opens after unlock) |  |
| `lock.vegapunkAnswer` | App-lock gate: vegapunkAnswer | AppLockGate consults this before a Vegapunk card answers a captain call or puts it aside | Vegapunk (Phase 1: a locked app refuses a card's writes through `fm-captain-hold.sh`, by key and by click alike; reading a task's state again writes nothing and is not gated) |  |
| `lock.vegapunkCrewReply` | App-lock gate: vegapunkCrewReply | AppLockGate consults this before a Vegapunk crew question's card sends an answer into the crewmate's session | Vegapunk (the card enhancements: a locked app refuses Send to crewmate, by key and by click alike, with nothing sent; Crew's own Reply keeps its own case) |  |
| `lock.vegapunkMenuBar` | App-lock gate: vegapunkMenuBar | AppLockGate consults this before the menu-bar icon shows the calls count or the Crew tab lists the calls waiting on the captain | Menu bar extra (Vegapunk Phase 6: a locked app shows no count and no section, and stops reading the fleet for them) |  |
| `lock.vegapunkMerge` | App-lock gate: vegapunkMerge | AppLockGate consults this before a Vegapunk merge card runs `fm-pr-merge.sh` | Vegapunk (Phase 4: a locked app refuses the Merge button, with nothing run; the answering setting does not gate a merge, and reading a pull request's checks writes nothing and is not gated) |  |
| `lock.vegapunkNote` | App-lock gate: vegapunkNote | AppLockGate consults this before Vegapunk files a note to the first mate | Vegapunk (Phase 3: a locked app refuses the message box's and a thread's notes through `fm-inbox.sh note`; the answering setting does not gate a note, because a note answers nothing) |  |
| `lock.vegapunkQuickLook` | App-lock gate: vegapunkQuickLook | AppLockGate consults this before a Vegapunk card's ⋯ menu shows a task's brief or report in Quick Look | Vegapunk (the card enhancements: a locked app shows no file, and Quick Look only shows one, it never runs it) |  |
| `lock.voiceMemo` | App-lock gate: voiceMemo | AppLockGate consults this before showing the captain's data off the main window | Knowledge › Notebook (F-05 of full review 4: the memo key records nothing while locked) |  |

## Drag and drop targets

Every view that registers for dragged types.

| ID | Feature | Today | New shell | Evidence |
|---|---|---|---|---|
| `drop.CodePreviewController` | Drop a file onto Code Preview to open it | CodePreviewController | Code |  |
| `drop.DevOpsHubCardsController` | Drop a project folder on the Add card to add it | DevOpsHubCardsController | DevOps Hub (UX-15) |  |
| `drop.HelmDataTable` | Drag table rows to reorder them | HelmDataTable | Secrets › Secrets (the credential table, within a category) |  |
| `drop.HelmButton+DropTarget` | Drop a screenshot onto a toolbar button that takes one | HelmButton+DropTarget | Whiteboard (From image) |  |
| `drop.KeyEditorController` | Drop a private key file into the SSH key editor | KeyEditorController | Connections › Keys (key editor) |  |
| `drop.LogAnalyzerController` | Drop a log file onto the Log Analyzer | LogAnalyzerController | Logs |  |
| `drop.ReadingListController` | Drop a URL or text onto the Reading List to save it | ReadingListController | Knowledge › Reading list |  |
| `drop.ShiftBoardViews` | Drag task cards between board lanes | ShiftBoardViews | Tasks › Board |  |
| `drop.ShiftImageAttachmentWell` | Drop an image onto a task's attachment well | ShiftImageAttachmentWell | Tasks (task editor attachments) |  |
| `drop.WhiteboardImagePopover` | Drop a screenshot onto From image's well | WhiteboardImagePopover | Whiteboard (From image) |  |
| `drop.NotebookController` | Drop an audio file onto the Notebook to make a voice memo page | NotebookController | Knowledge › Notebook (F-05 of full review 4) |  |

## Saved state

Every preference key declared as an `fm.` constant.

| ID | Feature | Today | New shell | Evidence |
|---|---|---|---|---|
| `state.fm.appLockEnabled` | Saved preference `fm.appLockEnabled` | declared in AppSettings | Settings › Security (the app lock's opt-in; unset on an install from before it, until the lock screen's check settles it) |  |
| `state.fm.appLockGoogleEnabled` | Saved preference `fm.appLockGoogleEnabled` | declared in AppSettings | Settings › Security › Require Google sign-in (`fm/grandline-google-signin-lock`; applies only with an account pinned, and `defaults write ... -bool false` is the way back to the password lock) |  |
| `state.fm.appLockGoogleClientID` | Saved preference `fm.appLockGoogleClientID` | declared in AppSettings | Settings › Security › Google client ID (the secret is in the Keychain, not here) |  |
| `state.fm.appLockGoogleAccountID` | Saved preference `fm.appLockGoogleAccountID` | declared in AppSettings | Settings › Security › Pinned account (legacy since FA-S-02: the account ID lives in the Keychain now, and the first read moves a pin from here and clears it) |  |
| `state.fm.appLockGoogleEmail` | Saved preference `fm.appLockGoogleEmail` | declared in AppSettings | Settings › Security › Pinned account (the address shown and pre-filled in Google's chooser) |  |
| `state.fm.autoReconnect` | Saved preference `fm.autoReconnect` | declared in AppSettings | Settings › Terminal |  |
| `state.fm.codePreview.sidebarVisible` | Saved preference `fm.codePreview.sidebarVisible` | declared in CodePreviewFileSidebar | Code |  |
| `state.fm.whiteboard.boardListVisible` | Saved preference `fm.whiteboard.boardListVisible` | declared in WhiteboardController | Whiteboard |  |
| `state.fm.sreLead.paneWidth` | Saved preference `fm.sreLead.paneWidth` | new (`fm/grandline-sre-lead-redesign`) | Console › SRE Lead (the width the captain dragged the pane to; unset is 380pt) |  |
| `state.fm.whiteboard.boardSort` | Saved preference `fm.whiteboard.boardSort` | declared in WhiteboardBoardSidebar; the board list's order, last edited (grouped Pinned, Today, Yesterday, Previous 7 days, Earlier) or name | Whiteboard |  |
| `state.fm.codePreview.sidebarWidth` | Saved preference `fm.codePreview.sidebarWidth` | declared in CodePreviewFileSidebar | Code |  |
| `state.fm.compactModeBadgesOverdueCount` | Saved preference `fm.compactModeBadgesOverdueCount` | declared in AppSettings | Settings › Menu Bar |  |
| `state.fm.compactModeEnabled` | Saved preference `fm.compactModeEnabled` | declared in AppSettings | Settings › Menu Bar |  |
| `state.fm.compactModeHidesDockIcon` | Saved preference `fm.compactModeHidesDockIcon` | declared in AppSettings | Settings › Menu Bar |  |
| `state.fm.defaultShellCwd` | Saved preference `fm.defaultShellCwd` | declared in AppSettings | Settings › Terminal |  |
| `state.fm.dictationCleanupEnabled` | Saved preference `fm.dictationCleanupEnabled` | declared in AppSettings | Dictation |  |
| `state.fm.dictationLocalWhisperEnabled` | Saved preference `fm.dictationLocalWhisperEnabled` | declared in AppSettings | Dictation |  |
| `state.fm.dictationShortcut` | Saved preference `fm.dictationShortcut` | declared in AppSettings | Dictation |  |
| `state.fm.didSeedDailyGitHubSyncSchedule` | Saved preference `fm.didSeedDailyGitHubSyncSchedule` | declared in AppSettings | Schedules (one-time seeding marker) |  |
| `state.fm.didSeedManualChecksSchedule` | Saved preference `fm.didSeedManualChecksSchedule` | declared in AppSettings | Schedules (one-time seeding marker) |  |
| `state.fm.dotfilesAutoCommitEnabled` | Saved preference `fm.dotfilesAutoCommitEnabled` | declared in AppSettings | Setup › Setup steps |  |
| `state.fm.fmHome` | Saved preference `fm.fmHome` | declared in AppSettings | Crew (the firstmate home the crew pages read) |  |
| `state.fm.followSystemAppearance` | Saved preference `fm.followSystemAppearance` | declared in AppSettings | Settings › Appearance |  |
| `state.fm.fontSize` | Saved preference `fm.fontSize` | declared in AppSettings | Settings › Terminal |  |
| `state.fm.hasSeenWelcome` | Saved preference `fm.hasSeenWelcome` | declared in AppSettings | Window (welcome sheet) |  |
| `state.fm.hiddenModules` | Saved preference `fm.hiddenModules` | declared in AppSettings | Settings › Appearance (the modules the sidebar, the Go menu, ⌘K and Home's default cards leave out, R2-UX-01) |  |
| `state.fm.hiddenModules.knowledgeSplit` | Saved preference `fm.hiddenModules.knowledgeSplit` | declared in AppSettings | System (R5-UX-05's one-time settling of a hidden set stored before Knowledge split; never shown) |  |
| `state.fm.hiddenModules.devopsHub` | Saved preference `fm.hiddenModules.devopsHub` | declared in AppSettings | System (the one-time settling that hides DevOps Hub on a Personal install whose hidden set was stored before it existed; never shown) |  |
| `state.fm.hiddenModules.vegapunk` | Saved preference `fm.hiddenModules.vegapunk` | declared in AppSettings | System (the one-time settling that hides Vegapunk on a Personal install whose hidden set was stored before it existed; never shown) |  |
| `state.fm.devopsHub.lastProject` | Saved preference `fm.devopsHub.lastProject` | declared in LocalProjectRunner | DevOps Hub (replaced by the page keeping its project cards or its project view for the session, and the stored value is cleared once the window is up) |  |
| `state.fm.devopsHub.viewMode` | Saved preference `fm.devopsHub.viewMode` | declared in AppSettings | DevOps Hub (the projects as cards or as the table, cards by default) |  |
| `state.fm.homeCardLayout` | Saved preference `fm.homeCardLayout` | declared in AppSettings | Home (the cards Customize arranges on Home's own space) |  |
| `state.fm.homeCardColors` | Saved preference `fm.homeCardColors` | declared in AppSettings | Home (the colour of each hero card - Claude usage and Fleet - chosen from its palette button; read on every space and in both layouts) |  |
| `state.fm.homeGetStarted.closed` | Saved preference `fm.homeGetStarted.closed` | declared in AppSettings | Home (FA-UX-04: the Get started card was hidden, kept a sample, or had every step done - it stays closed) |  |
| `state.fm.homeGetStarted.sampleAnswered` | Saved preference `fm.homeGetStarted.sampleAnswered` | declared in AppSettings | Home (FA-UX-04: the sample workspace was loaded or Start empty was pressed - it is offered once) |  |
| `state.fm.homeGetStarted.sampleItems` | Saved preference `fm.homeGetStarted.sampleItems` | declared in AppSettings | Home (FA-UX-04: what the sample workspace added, so Clear the sample removes exactly that) |  |
| `state.fm.homeTips.dismissed` | Saved preference `fm.homeTips.dismissed` | declared in AppSettings | Home (R5-UX-03: the captain hid the first-week tips) |  |
| `state.fm.homeTips.firstShown` | Saved preference `fm.homeTips.firstShown` | declared in AppSettings | Home (R5-UX-03: the day the first-week tips started) |  |
| `state.fm.sync.lastArrival` | Saved preference `fm.sync.lastArrival` | declared in SyncActivity | Toolbar (FA-UX-02: what the last pull brought from the other Mac, for the sync panel) |  |
| `state.fm.sync.lastSynced` | Saved preference `fm.sync.lastSynced` | declared in SyncActivity | Toolbar (FA-UX-02: when the shared sync last finished, for the sync item and its panel) |  |
| `state.fm.dictation.accessibilityAsked` | Saved preference `fm.dictation.accessibilityAsked` | declared in AppSettings | Dictation (R5-UX-09: the dictation key's one-time Accessibility question was asked) |  |
| `state.fm.keychainMigratedFromFirstmateCockpit` | Saved preference `fm.keychainMigratedFromFirstmateCockpit` | declared in LegacyNameMigration | System (launch migration marker, unchanged) |  |
| `state.fm.keychainMigratedItems` | Saved preference `fm.keychainMigratedItems` | declared in LegacyNameMigration | System (launch migration marker, unchanged) |  |
| `state.fm.keychainMigrationFailedAttempts` | Saved preference `fm.keychainMigrationFailedAttempts` | declared in LegacyNameMigration | System (launch migration marker, unchanged) |  |
| `state.fm.keychainMigrationGaveUpReasons` | Saved preference `fm.keychainMigrationGaveUpReasons` | declared in LegacyNameMigration | System (launch migration marker, unchanged) |  |
| `state.fm.menuBarSeparateItems` | Saved preference `fm.menuBarSeparateItems` | declared in AppSettings | Settings › Menu Bar |  |
| `state.fm.morningBriefingEnabled` | Saved preference `fm.morningBriefingEnabled` | declared in AppSettings | Settings › Briefings |  |
| `state.fm.whiteboardSyncDisabled` | Saved preference `fm.whiteboardSyncDisabled` | declared in AppSettings; stored inverted so a missing key means the Whiteboard's git sync is on | Settings › Backup & Restore |  |
| `state.fm.clipboardHistoryEnabled` | Saved preference `fm.clipboardHistoryEnabled` | declared in AppSettings | Settings › Capture |  |
| `state.fm.morningBriefingRecord` | Saved preference `fm.morningBriefingRecord` | declared in AppSettings | Home (Morning briefing card's cache) |  |
| `state.fm.calendar.trayCollapsed` | Saved preference `fm.calendar.trayCollapsed` | new (calendar plan PR 2) | Tasks › Calendar (the Unscheduled tray folded to a strip; unset is open) |  |
| `state.fm.calendar.colourBy` | Saved preference `fm.calendar.colourBy` | new (tasks-calendar plan PR 4) | Tasks › Calendar (Colour by Priority or Project; unset is Priority) |  |
| `state.fm.notebook.inspectorVisible` | Saved preference `fm.notebook.inspectorVisible` | declared in NotebookController | Knowledge › Notebook |  |
| `state.fm.notifications.mutedSources` | Saved preference `fm.notifications.mutedSources` | new (Bridge extras) - before it a mute lasted for the session only | Toolbar (the notifications panel's row menu, Mute <source>; kept across relaunch) |  |
| `state.fm.notifications.quietWhileFocusing` | Saved preference `fm.notifications.quietWhileFocusing` | new (Bridge extras) | Toolbar (the notifications panel holds informational entries while a focus session runs; unset is on) |  |
| `state.fm.notifications.readDetail` | Saved preference `fm.notifications.readDetail` | new (triage cards) - before it read state lasted for the session only | Toolbar (the notifications panel's unread dots, kept across relaunch and pruned after 30 days) |  |
| `state.fm.notifications.snoozedUntil` | Saved preference `fm.notifications.snoozedUntil` | new (triage cards) - before it a snooze lasted only until the app quit | Toolbar (the notifications panel's Snooze menu and its Snoozed list; kept across relaunch) |  |
| `state.fm.notifyOnNeedsDecision` | Saved preference `fm.notifyOnNeedsDecision` | declared in AppSettings | Settings › Terminal |  |
| `state.fm.quickCaptureShortcut` | Saved preference `fm.quickCaptureShortcut` | declared in AppSettings | Settings › Capture |  |
| `state.fm.renamedFromFirstmateCockpit` | Saved preference `fm.renamedFromFirstmateCockpit` | declared in LegacyNameMigration | System (launch migration marker, unchanged) |  |
| `state.fm.runbooks.lastRuns` | Saved preference `fm.runbooks.lastRuns` | declared in RunbookRun | Runbooks › Runbooks (UX-17: each runbook's last run on this machine) |  |
| `state.fm.sessionRestoreState` | Saved preference `fm.sessionRestoreState` | declared in SessionRestoreStore | Navigator (session restore reopens the same route; legacy key, migrated to a file) |  |
| `state.fm.shift.taskSort` | Saved preference `fm.shift.taskSort` | declared in ShiftController | Tasks |  |
| `state.fm.stickyBoard.caseTitle` | Saved preference `fm.stickyBoard.caseTitle` | declared in StickyBoardController | Sticky Board (the case tag's name, renamed in place - Sk-1) |  |
| `state.fm.stickyBoard.face` | Saved preference `fm.stickyBoard.face` | declared in StickyBoardModels | Sticky Board (Handwriting or Plain, on this Mac - FA-UX-09) |  |
| `state.fm.stickyBoard.textSize` | Saved preference `fm.stickyBoard.textSize` | declared in StickyBoardModels | Sticky Board (Small, Medium or Large text, on this Mac - FA-UX-09) |  |
| `state.fm.appLockIdleSeconds` | Saved preference `fm.appLockIdleSeconds` | declared in AppSettings | Settings › Security › Lock when idle (R2-UX-08: chosen from 5 minutes to 4 hours, one hour until then; `FM_APP_LOCK_IDLE_SECONDS` still wins) |  |
| `state.fm.appLockSessionSeconds` | Saved preference `fm.appLockSessionSeconds` | declared in AppSettings | Settings › Security › Lock after a full session (R2-UX-08: chosen from 1 to 24 hours, 12 hours until then; `FM_APP_LOCK_SESSION_SECONDS` still wins) |  |
| `state.fm.connections.tagMatchAll` | Saved preference `fm.connections.tagMatchAll` | declared in AppSettings | Connections › Hosts (X4: the tag filter's Any tag / All tags choice) |  |
| `state.fm.connections.viewMode` | Saved preference `fm.connections.viewMode` | declared in AppSettings | Connections › Hosts (C4: Hosts and Keys as cards or as the table, cards by default) |  |
| `state.fm.connections.hostsGrouped` | Saved preference `fm.connections.hostsGrouped` | declared in AppSettings | Connections › Hosts (the host cards in one section per group - Grouped, at the foot of the All groups menu; off by default, so the cards are one flat grid) |  |
| `state.fm.sidebarWidth` | Saved preference `fm.sidebarWidth` | declared in AppSettings | Sidebar (the width the captain last dragged it to, 200-360pt, opening at 264 until then - U-03) |  |
| `state.fm.snippetExpansionEnabled` | Saved preference `fm.snippetExpansionEnabled` | declared in AppSettings | Settings › Capture |  |
| `state.fm.systemDarkThemeID` | Saved preference `fm.systemDarkThemeID` | declared in AppSettings | Settings › Appearance |  |
| `state.fm.systemLightThemeID` | Saved preference `fm.systemLightThemeID` | declared in AppSettings | Settings › Appearance |  |
| `state.fm.terminal.scrollbackRows` | Saved preference `fm.terminal.scrollbackRows` | declared in AppSettings (T4) | Settings › Terminal › History (unset is the shipped 10,000) |  |
| `state.fm.terminal.trimBackgroundScrollback` | Saved preference `fm.terminal.trimBackgroundScrollback` | declared in AppSettings (T4) | Settings › Terminal › History (unset is on) |  |
| `state.fm.terminalHighlighting` | Saved preference `fm.terminalHighlighting` (keyword highlighting's switch, classes and rules) | declared in AppSettings | Settings › Terminal |  |
| `state.fm.terminalShortcuts` | Saved preference `fm.terminalShortcuts` | declared in AppSettings | Settings › Terminal |  |
| `state.fm.updatesLastChecks` | Saved record `fm.updatesLastChecks` - the last real check of each tool, with when it was taken | declared in DependencyCheckCache | Setup › Updates (a visit shows a kept answer under 12 hours old, "checked 2h ago", R2-PERF-05) |  |
| `state.fm.workspaceProfile` | Saved preference `fm.workspaceProfile` | declared in AppSettings | Settings › Appearance (the profile the sidebar started from - Personal on a fresh install, Operator on an existing one, R2-UX-01) |  |
| `state.fm.workspaceToolbar.items` | Saved preference `fm.workspaceToolbar.items` | declared in AppSettings | Window toolbar (R2-ARCH-06: the customised toolbar's items in order, saved to `AppDefaults` instead of AppKit's autosave; unset is the shipped default) |  |
| `state.fm.workspaceToolbar.displayMode` | Saved preference `fm.workspaceToolbar.displayMode` | declared in AppSettings | Window toolbar (R2-ARCH-06: the display mode an older build's customisation sheet chose; read only as the fallback for `fm.workspaceToolbar.showsNames`, and cleared when that is set) |  |
| `state.fm.workspaceToolbar.showsNames` | Saved preference `fm.workspaceToolbar.showsNames` | declared in AppSettings | Window toolbar (the shortcut names the captain chose from the Window menu or Settings; unset leaves UX-25's first-week default) |  |
| `state.fm.terminalColors` | Saved preference `fm.terminalColors` (Match app theme, or a chosen scheme and its optional light and dark pair) | new (the theme split) | Settings › Terminal |  |
| `state.fm.themeID` | Saved preference `fm.themeID` | declared in ThemeManager | Settings › Appearance (the theme split: names one of the fourteen app registers; a saved terminal-scheme id is moved once, keeping the terminal as it looked) |  |
| `state.fm.themeModel` | Saved preference `fm.themeModel` (which theme model the stored keys are in) | new (the theme split) | System (read once at launch to run the move) |  |
| `state.fm.themeMode` | Saved preference `fm.themeMode` | declared in ThemeManager | Settings › Appearance (legacy key, migrated) |  |
| `state.fm.todayCalendarRetired` | Saved preference `fm.todayCalendarRetired` | declared in TodayCalendarRetirement | System (one-time cleanup of the retired Today page's keys, unchanged) |  |
| `state.fm.uiTextScale` | Saved preference `fm.uiTextScale` | declared in AppSettings | Settings › Appearance |  |
| `state.fm.lastBackupExport` | Saved preference `fm.lastBackupExport` | declared in AppSettings | Settings › Backup & Restore (Set-2: when the last export from this Mac happened, its size and where it went, for the split card's panel; missing until the first export, which the panel says in words) |  |
| `state.fm.backup.includesVoiceMemos` | Saved preference `fm.backup.includesVoiceMemos` | declared in AppSettings | Settings › Backup & Restore (FR5-O-01 of full review 5: whether a backup carries voice memo audio, off by default, set by the switch on the list's voice memo row) |  |
| `state.fm.density` | Saved preference `fm.density` | declared in AppSettings | Settings › Appearance (Density; a missing or unknown value is Comfortable, and a change re-fires the theme so every list re-reads its row height) |  |
| `state.fm.workspaceToolbar.labelsFirstShown` | Saved preference `fm.workspaceToolbar.labelsFirstShown` | declared in AppSettings | Toolbar (UX-25: names show for the first week) |  |
| `state.fm.expiry.checksTLS` | Saved preference `fm.expiry.checksTLS` | declared in AppSettings | Connections › Keys (D-03 of full review 4: TLS probes on saved hosts, on by default) |  |
| `state.fm.expiry.leadDays` | Saved preference `fm.expiry.leadDays` | declared in AppSettings | Connections › Keys (D-03 of full review 4: how far ahead a task is filed, 14 days by default) |  |
| `state.fm.expiry.projectID` | Saved preference `fm.expiry.projectID` | declared in AppSettings | Connections › Keys (D-03 of full review 4: which project the filed tasks go to) |  |
| `state.fm.expiry.requiresVPN` | Saved preference `fm.expiry.requiresVPN` | declared in AppSettings | Connections › Keys (FR5-S-05 of full review 5: the TLS check runs only while a VPN is connected, off by default) |  |
| `state.fm.macCalendars.hidden` | Saved preference `fm.macCalendars.hidden` | declared in AppSettings | Calendar (F-01 of full review 4: the Mac calendars left out) |  |
| `state.fm.macCalendars.shown` | Saved preference `fm.macCalendars.shown` | declared in AppSettings | Calendar (F-01 of full review 4: whether the Mac's calendars are drawn) |  |
| `state.fm.reader.keepsArticleText` | Saved preference `fm.reader.keepsArticleText` | declared in AppSettings | Settings › Security › Reading list (FR5-S-04 of full review 5: keep article text when a link is saved, on by default) |  |
| `state.fm.vegapunk.answersCalls` | Saved preference `fm.vegapunk.answersCalls` | declared in AppSettings | Settings › Security › Vegapunk (Phase 1: whether a Vegapunk card may answer a captain call or put it aside; off by default) |  |
| `state.fm.vegapunk.answeringNoticeSeen` | Saved preference `fm.vegapunk.answeringNoticeSeen` | declared in AppSettings | Vegapunk (FA-UX-13: the captain pressed Got it on the “Answering from Grand Line is off” notice, so a card says it with a one-line lock instead) |  |
| `state.fm.vegapunk.menuBarCount` | Saved preference `fm.vegapunk.menuBarCount` | declared in AppSettings | Settings › Menu Bar (Vegapunk Phase 6: whether the merged icon shows the calls waiting on the captain; on by default) |  |
| `state.fm.vegapunk.motionPaused` | Saved preference `fm.vegapunk.motionPaused` | declared in AppSettings | Vegapunk (Phase 2: the toolbar's Pause motion, which holds the sea still until Resume motion; off by default) |  |
| `state.fm.vegapunk.view` | Saved preference `fm.vegapunk.view` | declared in AppSettings | Vegapunk (Phase 6: the orbit or the sea chart, from the toolbar's switch; the orbit by default, and a value this build does not know reads as the orbit) |  |
| `state.fm.readingList.lastHighlightPage` | Saved preference `fm.readingList.lastHighlightPage` | declared in ReadingListController | Knowledge › Reading list (F-03 of full review 4: the Notebook page a highlight was last sent to) |  |
| `state.fm.spotlight.disabledKinds` | Saved preference `fm.spotlight.disabledKinds` | declared in AppSettings | Settings › Security (F-04 of full review 4) |  |
| `state.fm.spotlight.enabled` | Saved preference `fm.spotlight.enabled` | declared in AppSettings | Settings › Security (F-04 of full review 4) |  |
| `state.fm.spotlight.lockedMode` | Saved preference `fm.spotlight.lockedMode` | declared in AppSettings | Settings › Security (F-04 of full review 4: titles only while locked) |  |
| `state.fm.stackLookout.checkoutPath` | Saved preference `fm.stackLookout.checkoutPath` | declared in StackLookoutSettings | Tools (the Stack Lookout tab: the checkout folder, set in its settings sheet) |  |
| `state.fm.stackLookout.hintDismissed` | Saved preference `fm.stackLookout.hintDismissed` | declared in StackLookoutSettings | Tools (the Stack Lookout tab: the first-run hint's close) |  |
| `state.fm.stackLookout.lastEntry` | Saved preference `fm.stackLookout.lastEntry` | declared in StackLookoutSettings | Tools (the Stack Lookout tab: the last project shown) |  |
| `state.fm.stackLookout.lastSnapshot` | Saved preference `fm.stackLookout.lastSnapshot` | declared in StackLookoutSettings | Tools (the Stack Lookout tab: the last emulator shown) |  |
| `state.fm.stackLookout.nodePath` | Saved preference `fm.stackLookout.nodePath` | declared in StackLookoutSettings | Tools (the Stack Lookout tab: Node's path, set in its settings sheet) |  |
| `state.fm.stackLookout.projects` | Saved preference `fm.stackLookout.projects` | declared in StackLookoutSettings | Tools (the Stack Lookout tab: the captain's projects: names, profile paths and the remote switch) |  |
| `state.fm.stackLookout.terraformPath` | Saved preference `fm.stackLookout.terraformPath` | declared in StackLookoutSettings | Tools (the Stack Lookout tab: Terraform's path, set in its settings sheet) |  |

## Local stores

Every local store that names its location override as `static let directoryVariable` or `fileVariable`, which is how the stores from full review 4 on are written.
GL-35 says nothing is unbounded, and FR5-O-02 of full review 5 found two of these with no removal when their owner went.
So a row here carries two or more Evidence pairs: the first is where the store is declared, and each one after it is the code that removes or caps what it keeps.
A row with only the first fails by name, and so does a clean-up call that is later deleted.

| ID | Feature | Today | New shell | Evidence |
|---|---|---|---|---|
| `store.FM_READER_ARTICLES_DIR` | Reader mode's saved article text and highlights, one file per saved link | `reading-list-articles/` under the data folder; removed when its link is deleted (FR5-B-03) | Knowledge › Reading list | `ReadingListReader.swift` `static let directoryVariable = "FM_READER_ARTICLES_DIR"`; `ReadingListController.swift` `articles.store.remove(id: id)` |
| `store.FM_VOICE_MEMO_DIR` | A voice memo's recording | `voice-memos/` under the data folder; removed with its Notebook page unless another page still points at it (FR5-B-03) | Knowledge › Notebook | `VoiceMemo.swift` `static let directoryVariable = "FM_VOICE_MEMO_DIR"`; `NotebookController.swift` `VoiceMemoFiles.removeAudio(ofMemo:` |
| `store.FM_LOCAL_PROJECTS_FILE` | DevOps Hub's project registry, dev servers included | `local-projects.json` under the data folder; a removed project leaves it, and a dev server's log is kept in memory and capped | DevOps Hub | `LocalProject.swift` `static let fileVariable = "FM_LOCAL_PROJECTS_FILE"`; `DevOpsHubController.swift` `registry.remove(id)`; `DevServerProcess.swift` `static let logLineLimit = 2_000` |
| `store.FM_VEGAPUNK_DIR` | Vegapunk's drafts: the picks and words on a card not yet sent, and the message box's and each thread's unsent words with the request id they were last sent under; and the desk's own view state: the cursor of the first mate's replies already seen | `vegapunk/drafts.json` and `vegapunk/desk.json` under the data folder; a draft goes when its call or note is sent, after 30 days untouched, or past the newest 200; the desk file is one small record, rewritten in place | Vegapunk | `VegapunkDraftStore.swift` `static let directoryVariable = "FM_VEGAPUNK_DIR"`; `VegapunkController.swift` `drafts.remove(draftKey)`; `VegapunkDeskStore.swift` `static let fileName = "desk.json"` |
| `store.FM_TRASH_DIR` | The Trash: a copy of each deleted task, follow-up, notebook page, sticky note, link, snippet and board, with any file that goes with it | `Trash/` under the data folder, this Mac's only; an item goes when it is restored, after 30 days, past the newest 500, or on Empty Trash (FA-UX-06) | Sidebar | `Trash.swift` `nonisolated static let directoryVariable = "FM_TRASH_DIR"`; `Trash.swift` `static let retentionDays = 30`; `Trash.swift` `func empty()` |
| `store.FM_DAY_PLAN_DIR` | Plan my day's plans | `day-plan/plans.json` under the data folder; the last 31 plans are kept | Home | `DayPlan.swift` `static let directoryVariable = "FM_DAY_PLAN_DIR"`; `DayPlan.swift` `state.plans.removeFirst(state.plans.count - Self.keptPlans)` |
| `store.FM_WHITEBOARD_DIR` | The Whiteboard's saved boards | `whiteboards/` under the data folder: one `.excalidraw` file per board and `index.json` (with each board's pin); each board's light and dark picture in `thumbs/`, left out of backups; a deleted board and its pictures wait in `trash/` for Undo; the git sync's per-Mac record in `sync-state.json`, left out of backups, with its delete tombstones pruned after 180 days | Whiteboard | `WhiteboardBoardStore.swift` `static let directoryVariable = "FM_WHITEBOARD_DIR"`; `WhiteboardBoardStore.swift` `try fm.removeItem(at: trashDirectory.appendingPathComponent(name))` |
| `store.FM_EXPIRY_DIR` | Expiry reminders' last check and the tasks it filed | `expiry-reminders/state.json` under the data folder; each check replaces the items, and a renewed item's filed task is closed and forgotten | Connections › Keys | `ExpiryReminders.swift` `static let directoryVariable = "FM_EXPIRY_DIR"`; `ExpiryReminders.swift` `filed[itemID] = nil` |

## Shell chrome

The floating bar and the other window-level surfaces. These are what the migration replaces, so every row names what takes its job.
Step 5 deletes the bar; until each row's Evidence names the new shell's code, these rows fail.

| ID | Feature | Today | New shell | Evidence |
|---|---|---|---|---|
| `chrome.wordmark` | The app's logo tile and "Grand Line" wordmark | Bar, leading edge, on Home | Sidebar (the workspace header at the top of the sidebar: Grand Line, this Mac, in the gradient's ink with a translucent glyph tile since Sb-4) | `WorkspaceSidebar.swift` `final class WorkspaceSidebarHeader` |
| `chrome.sidebarHeaderRule` | A divider and room between the account header and Home | Not in the app | Sidebar (stage 6 drew a 1pt rule here; the feel pass put a search pill here; since the captain's change the toolbar's Search and ⌘K, on every page, are the way in, and an 8pt gap separates the header from Home) | `WorkspaceSidebar.swift` `static let headerGap` |
| `chrome.spacePills` | Five space pills that filter Home's card grid | Bar, centre, on Home | Sidebar (the modules are the map; R2-UX-02 retired Home's spaces in the sidebar layout, and since P-03 Home is its own arranged cards and Customize adds any other space's card) | `WorkspaceSidebar.swift` `final class WorkspaceSidebarController` |
| `chrome.spaceFilter` | Home's canvas shows one space's cards at a time | Home canvas, picked by a pill | Home (Customize adds any card to Home; the module pages are one sidebar click away) | `HomeCardLayout.swift` `final class HomeCustomizeTray` |
| `chrome.drillBack` | Back to Home from any page | Bar's drill header back chevron | Toolbar (back and forward buttons at the leading edge) | `WorkspaceToolbar.swift` `@objc private func navigationClicked`; `NavigationHistory.swift` `struct NavigationHistory` |
| `chrome.drillTitle` | The page's tile and title | Bar's drill header | Toolbar (the crumb names the module and its group - R2-UX-05 made it the one place that does: the content column carries the page's live line under it, and in the sidebar layout Crew's greeting and Settings' hero are that line) | `WorkspaceToolbar.swift` `func setCrumb(group: String?, module: String)`; `WorkspaceModuleHeader.swift` `final class WorkspaceModuleHeader` |
| `chrome.drillSubtitle` | A page's live subtitle (counts, sync state) | Bar's drill header, from each page's `drillHeaderSubtitle` | Every module (the line at the top of the content column, the same live text, and the only thing there since R2-UX-05; Home's is the date, Crew's In flight is its live counts, Settings' is the category's description, and Connections and Console have none) | `DestinationRegistry.swift` `var drillHeaderSubtitle: String? { get }`; `MainSplitShellController.swift` `override func workspaceSubtitleMayHaveChanged()`; `MainSplitShellController.swift` `static func homeSubtitle(` |
| `chrome.drillActions` | A page's own action cluster | Bar's drill header, right side, from `drillHeaderActions` | Every module (the page bar, Hs-5: the header line under the toolbar holds the page's actions as segmented groups, which fold to icons and then to one menu per group when the row runs short; Console's tab chips share the row) | `MainSplitShellController.swift` `private func applyPageActions(`; `WorkspaceModuleHeader.swift` `func setTools(_ newTools: [WorkspacePageTool])` |
| `chrome.primaryAction` | A page's one primary action at the page bar's far right (Add Host, New Key, New Snippet, Analyze, Copy diagnostics) | Bar's drill header, among the page's actions | Every module (the page bar's last tool, filled; it was the toolbar's far-right item from stage 6 until Hs-5) | `MainSplitShellController.swift` `private weak var shownPrimaryAction: NSView?`; `WorkspacePagePresentation.swift` `protocol WorkspacePrimaryActionProviding` |
| `chrome.searchPill` | Search pill with its ⌘K badge | Bar, trailing | Toolbar (search field with the ⌘K hint) | `WorkspaceToolbar.swift` `@objc private func searchClicked()` |
| `chrome.recents` | Recents dropdown: recently visited pages and hosts | Bar, trailing, after search | Toolbar (a Recents button beside Back and Forward opens the same panel, with the same rows) | `RecentDestinationsPopover.swift` `final class RecentDestinationsController`; `RecentDestinationsPopover.swift` `func togglePanel(under anchor: NSView)`; `WorkspaceToolbar.swift` `@objc private func recentsClicked()` |
| `chrome.quickAccess` | Captain-configured quick-access squares (default: Sticky Board, Code Preview, Tasks, Straw Hat, Poneglyph, Console, Hosts) | Bar, trailing | Sidebar (every page is one click on its module's row and one on its tab - stage 6, the captain's call, which is why there is no Pinned section) | `WorkspaceSidebar.swift` `static func roots(sessions: [HostSession], hidden: Set<WorkspaceModule> = [])` |
| `chrome.quickAccessOverflow` | "More destinations" overflow when the squares do not fit | Bar, below 1300pt | Sidebar (with no pins nothing overflows) | `WorkspaceSidebar.swift` `static func roots(sessions: [HostSession], hidden: Set<WorkspaceModule> = [])` |
| `chrome.quickAccessPin` | Pin or unpin a page to the quick-access row | Right-click a page in the ⌘⇧D map | Sidebar (no Pin or Unpin since stage 6, the captain's call: every page is a module row and a tab) | `WorkspaceSidebar.swift` `static func roots(sessions: [HostSession], hidden: Set<WorkspaceModule> = [])` |
| `chrome.allDestinations` | The ⌘⇧D map of every page | Floating panel over the window | Sidebar (the sidebar is the whole map; ⌘⇧D reveals and focuses it) | `MainSplitShellController.swift` `override func revealDestinationMap() -> Bool` |
| `chrome.themeToggle` | Light and dark quick toggle | Bar, trailing | Toolbar (trailing cluster; the captain kept it, see the header) | `AppearanceToggle.swift` `enum AppearanceToggle`; `WorkspaceToolbar.swift` `@objc private func themeClicked()` |
| `chrome.notificationCenter` | The bell and the Notification Center popover (crew decisions, failing checks, lasting reports) | Bar, trailing | Toolbar (a notifications button in the trailing cluster; the captain kept it, see the header) | `NotificationCenterPopover.swift` `final class NotificationCenterController`; `NotificationCenterPopover.swift` `func togglePanel(under anchor: NSView)`; `WorkspaceToolbar.swift` `func setNotificationCount(_ count: Int)` |
| `chrome.avatar` | Avatar menu: Settings and Log out | Bar, trailing edge | Sidebar (the workspace header's menu: Log out. Settings is its own sidebar row, and ⌘, and the app menu, so the header's menu offers only Log out since stage 6, the captain's call) | `WorkspaceSidebar.swift` `private func showAccountMenu()`; `HelmConfirm.swift` `static func confirmLogout() -> Bool` |
| `chrome.focusChip` | Running focus timer chip and its ring popover | Bar, before the search pill, while a timer runs | Toolbar (the focus timer chip and its ring popover, just before the trailing cluster while a timer runs, on every module including Console; it rode the layout's status strip until the captain had the strip taken out everywhere; Tasks shows the timer too) | `FocusTimerViews.swift` `final class FocusTimerChip`; `WorkspaceToolbar.swift` `func setFocusChip(`; `MainSplitShellController.swift` `private func toggleFocusPopover(under anchor: NSView)` |
| `chrome.scrollEdge` | The bar deepens its shadow once the page scrolls | Bar | Toolbar (the system toolbar's own scroll-edge effect) | `MainSplitShellController.swift` `window.toolbarStyle = .unified` |
| `chrome.windowChrome` | Traffic lights set into the bar, no title bar | Window | Window (a standard unified title bar and toolbar; traffic lights over the sidebar) | `WindowChromeFusion.swift` `enum WindowChromeFusion`; `MainSplitShellController.swift` `window.toolbarStyle = .unified` |
| `chrome.fullScreenFill` | Fills the menu-bar strip in full screen | Window | Window (unchanged) | `FullScreenMenuBarFill.swift` `final class FullScreenMenuBarFill` |
| `chrome.pageCrossfade` | Crossfade between pages | Body area | Window (the content transition between modules) | `PageCrossfade.swift` `final class PageCrossfade` |
| `chrome.statusLine` | One row of live indicators: crew needs, sessions, a failing service, vault lock, Claude usage, sync | Not in the app today; the same signals are spread over Home cards and the bell | Sidebar (the layout draws no status strip on any module, the captain's call after stage 6, and the content runs to the foot of the window; each indicator it carried is where its module already shows it: the crew, Tasks, Poneglyph's lock and a failing service as badges on their sidebar rows, the live sessions on Console's row and in its session band, Claude usage on Home's Claude card, Tasks sync in the Tasks page's sync pill, and the focus timer chip in the toolbar - row by row below) | `WorkspaceSignals.swift` `func badge(for module: WorkspaceModule`; `MainSplitShellController.swift` `body.bottomAnchor.constraint(equalTo: root.bottomAnchor)`; `MainSplitShellController.swift` `refreshSessionBands()` |
| `chrome.statusLine.crew` | How many tasks are waiting on the captain, or "Crew all clear" | The bell's decision entry and the Fleet page | Crew (the attention pill on Crew's sidebar row, from Crew › Needs you's own read, with the count in its accessibility label and tooltip; Crew › Needs you lists the tasks, and the bell's decision entry opens it) | `WorkspaceSignals.swift` `private func crewBadge(`; `FleetController.swift` `var needsYouReading: FleetNeedsYouReading` |
| `chrome.statusLine.health` | A background service that keeps failing, by name | The Health page and the bell | Health (a red dot on Health's sidebar row, whose tooltip and accessibility label name the failing service; the Health page lists every service) | `WorkspaceSignals.swift` `private func healthBadge(`; `WorkspaceSignalsMonitor.swift` `ServiceHealthRegistry.shared.observe` |
| `chrome.statusLine.vault` | Whether Poneglyph is locked | Poneglyph's own page | Secrets (a lock on Secrets' sidebar row while Poneglyph is locked, and an alarm when its file cannot be read; Secrets › Secrets shows locked or unlocked) | `WorkspaceSignals.swift` `private var vaultBadge:`; `CredentialVaultStore.swift` `func observeLock(` |
| `chrome.statusLine.claude` | Claude usage in the five-hour window | Home's Claude card and Console's usage popover | Home (the Claude card, on Home in the standard card layout, from the Fleet page's quota reading, keeping the last reading through a failed one; Console's usage popover shows it too) | `HomeCanvasController+Claude.swift` `func fillClaudeStatus`; `Workspace.swift` `self?.homeCanvas.applyQuota(result)`; `QuotaUsagePopover.swift` `final class QuotaUsageController` |
| `chrome.statusLine.sync` | When Tasks last synced, or why it did not | The Tasks page's sync pill | Tasks (FA-UX-03: the one sync chip on the page's header line, in the toolbar sync item's words, the same chip every synced page shows; a click opens the sync panel, which says why) | `SyncStatusChip.swift` `final class SyncStatusChip`; `ShiftController.swift` `extension ShiftController: WorkspaceSyncStatusProviding` |
| `chrome.sidebarBadges` | A module's count, dot or lock on its sidebar row: Crew's waiting tasks, Tasks due, Poneglyph locked, a failing service on Health, Setup's updates, Console's live sessions | Not in the app; the floating bar has no per-module badges | Sidebar (each module row's trailing badge, from `WorkspaceSignals`; nothing while unknown, a dash while first reading, the last value with its time after a failed read; each carries an accessibility label) | `WorkspaceSignals.swift` `func badge(for module: WorkspaceModule`; `WorkspaceSidebar.swift` `final class WorkspaceSidebarBadgeView`; `WorkspaceSignalsMonitor.swift` `final class WorkspaceSignalsMonitor` |
| `chrome.paneMotion` | The sidebar and the inspector ease open and closed, and the inspector's panel slides in | Not in the floating bar | Window (the motion table's move row, off under Reduce Motion) | `WorkspaceMotion.swift` `static func setCollapsed(`; `WorkspaceMotion.swift` `static func slideIn(`; `WorkspaceInspector.swift` `func playEntrance()` |
| `chrome.tabMotion` | A page's own tab or a Home space arrives like a page change | The floating bar's page change only | Toolbar (a module tab or space switch takes the page change's entrance, off under Reduce Motion) | `MainSplitShellController.swift` `private func playTabEntrance(` |
| `chrome.rowMotion` | A sidebar or table row eases its hover and selection | Drawn in one frame | Sidebar (and the redesigned tables; the motion table's state row, off under Reduce Motion) | `HelmListMotion.swift` `final class HelmRowWash`; `WorkspaceSidebar.swift` `final class WorkspaceSidebarRowView` |
| `chrome.toast` | Toasts for transient confirmations | Under the bar | Window (bottom centre, under the content, as TO-1's hero capsule with the kind's glyph) | `Toast.swift` `enum Toast`; `Toast.swift` `final class ToastPill`; `MainSplitShellController.swift` `Toast.show(in: contentPane.view, message: message, kind: kind)` |
| `chrome.feedback` | One router between toast, bell entry and modal | Every page | Every module (unchanged) | `Feedback.swift` `enum Feedback` |
| `chrome.clipboardHistory` | ⌘⇧V clipboard history panel | Drops from the bar beside Recents | Window (the same panel, anchored under the toolbar) | `ClipboardHistoryPicker.swift` `final class ClipboardHistoryController`; `WorkspaceToolbar.swift` `let clipboardAnchor = NSView()` |
| `chrome.shortcutsSheet` | Keyboard Shortcuts sheet, generated from the menu | Help menu, ⇧⌘/ | Main menu › Help (unchanged) | `KeyboardShortcutsSheetController.swift` `final class KeyboardShortcutsSheetController` |
| `chrome.manualChecks` | Manual checks list | Help menu | Main menu › Help (unchanged) | `AppComposition.swift` `func showManualChecks` |
| `chrome.welcome` | First-run welcome sheet and tour | First launch | Window (unchanged first-run sheet) | `WelcomeSheetController.swift` `final class WelcomeSheetController` |
| `chrome.lockScreen` | App lock screen | Covers the window | Window (the lock overlay covers sidebar, toolbar, content and inspector) | `LockScreenController.swift` `final class LockScreenController`; `LockPresenter.swift` `func install(in parent: NSViewController, over root: NSView)`; `MainSplitShellController.swift` `window.toolbar?.isVisible = !lockOverlayIsShown` |
| `chrome.inspector` | The selected item's details beside the page | Each page's own detail column (Hosts' Selected panel, Poneglyph's inspector) | Inspector (the shell's pane shows the selected host, key, snippet or credential, opens on a selection without growing the window, and closes from its button or the toolbar's) | `WorkspacePagePresentation.swift` `protocol WorkspaceInspectorSource`; `MainSplitShellController.swift` `private func reconcileInspector()`; `WorkspaceInspector.swift` `func setContent(` |
| `chrome.theme` | 26 palettes, the Daylight and Dusk pair, follow system appearance | Settings > Appearance and the bar toggle | Settings › Appearance (unchanged) | `ThemeManager.swift` `final class ThemeManager` |
| `chrome.splitSidebars` | Seven pages with a real split-view sidebar and ⌥⌘S to toggle it | Pages' own columns | Every module (a page column stays inside its module and ⌥⌘S still toggles it; Connections' column is put away because the toolbar draws its tabs, and Tasks' because its filter row carries the column's scopes, Follow-ups and projects (stage 7), and there, as on a page without one, ⌥⌘S toggles the workspace sidebar. Notebook keeps its Pages column) | `HelmSplitPage.swift` `final class HelmSplitPage`; `MainSplitShellController.swift` `override func toggleSidebarFromMenu()` |
| `chrome.sidebarSize` | The sidebar at the Large source-list size: 32pt rows, 15pt names, 24pt icons and larger group headings | Not in the app; the sidebar layout drew the Medium size (28pt rows, 13pt names) | Sidebar (stage 7, the captain's call: the HIG's Large sidebar size, every name and badge in the column with nothing truncated, in every theme; Sb-4 keeps the size and sets the names at a medium weight on its gradient; the floating bar is unchanged) | `WorkspaceSidebar.swift` `enum WorkspaceSidebarMetrics`; `WorkspaceSidebar.swift` `HelmType.scaledRowHeight(M.moduleRowHeight)` |
| `chrome.sidebarHero` | The whole sidebar as a hero column (Sb-4): the pane in the hero's gradient on the theme's accent, every word, count and mark in its ink, the lit row a pill in the ink, group titles in small caps with their row counts, and rules between rows | Not in the app; the sidebar drew the system's sidebar material (Liquid Glass on macOS 26) with a 20% accent wash on the lit row | Sidebar (the captain's Sb-4 pick on the sidebar board: the pane is a plain split item painting the gradient edge to edge under the title bar, still the same outline view for disclosure, keys, context menus and VoiceOver, with no strip of figures at its foot; the floating bar is unchanged) | `WorkspaceSidebar.swift` `enum WorkspaceSidebarInk`; `MainSplitShellController.swift` `sidebarItem = NSSplitViewItem(viewController: sidebar)`; `HelmHeroColumn.swift` `struct NavInk` |
| `chrome.quickConnect` | Quick Connect: two icons, Console and Hosts | The Console module's one Quick Connect button in the window toolbar; the Hosts menu and ⌘K | Toolbar (on every module since U-02, the captain's call: two separate icons with no caption, in a capsule of their own at the head of the trailing cluster, each labelled "Quick Connect to Console" and "Quick Connect to a Host" for VoiceOver, its tooltip and the overflow menu, which keeps them after the module's action and the focus chip and before the page's actions. Console focuses the session Console already has and opens one only when there is none, the captain's Option B; Hosts opens Connections › Hosts with its quick-connect field focused. A profile that hides Console or Connections leaves out that icon) | `WorkspaceToolbar.swift` `enum QuickConnectIcon`; `ConsoleController+Sessions.swift` `func focusOrOpenSession()`; `MainSplitShellController.swift` `toolbar.setQuickConnect(console: !hidden.contains(.console), hosts: !hidden.contains(.connections))` |
| `chrome.moduleTabs` | A module's pages, and a page's own tabs, as one row of tabs | Separate destinations, and each page's own tab control (Shift, Fleet, Hosts, Kubernetes) | Every module with tabs (Hs-5's app bar: the module's tabs start the page bar under the toolbar, and fold to one popup when every tool on the row has folded; the four pages whose own tabs are the module's hide their control in this layout and follow the page bar, and the Fleet page also draws Crew's Needs you) | `ModuleTable.swift` `var tabs: [ModuleTab]`; `ModuleTabHosting.swift` `protocol ModuleTabHosting`; `WorkspacePageTabs.swift` `func setTabs(` |
| `chrome.tabCounts` | Each Connections tab counts its records (Hosts 7, Keys 2, Snippets 3) | The Hosts page's stat strip | Connections (in the page bar since Hs-5, the count beside the tab's name, stage 6) | `WorkspacePageTabs.swift` `static func tabLabel(_ name: String, count: Int?) -> String`; `HostsController.swift` `var moduleTabCounts: [String: Int]` |
| `chrome.homeCustomize` | Arrange Home: show, hide, add, move and resize its cards | Not in the app; each Home space shows a fixed set | Home (Customize in the toolbar) | `HomeCardLayout.swift` `struct HomeCardLayout`; `HomeCanvasController+Customize.swift` `func setCustomizing(_ customizing: Bool)`; `MainSplitShellController.swift` `func setHomeCustomizing(_ customizing: Bool)` |
| `chrome.singleInstance` | One running copy of the app | Launch | System (unchanged) | `SingleInstanceGuard.swift` `SingleInstanceGuard` |
| `chrome.quitGuard` | Quit is guarded while work is in flight | Quit | System (unchanged) | `QuitGuard.swift` `final class QuitGuard` |

## Home

| ID | Feature | Today | New shell | Evidence |
|---|---|---|---|---|
| `surface.home.greeting` | Time-of-day greeting with the fleet verdict | Home hero | Home (the page heading and its subtitle) | `HomeCanvasController+Briefing.swift` `func renderFeelPass` |
| `surface.home.briefing` | Morning briefing paragraph, Regenerate and Dismiss until tomorrow | Home card | Home (Morning briefing card) | `MorningBriefingCard.swift` `final class MorningBriefingCard` |
| `surface.home.claudeUsage` | Claude's five quota figures as a usage report | Home card | Home (Claude card) | `HomeCanvasController+Claude.swift` `func fillClaudeStatus` |
| `surface.home.mergeQueue` | Merge queue with Merge on the ready PRs | Home card | Home (Merge queue card) | `HomeCanvasController+MergeQueue.swift` `func fillMergeQueue` |
| `surface.home.customize` | Customize Home: reorder, size, hide and restore cards | Not in the app today | Home (new: the configurable card set from the prototype) | `HomeCanvasController+Customize.swift` `func setCustomizing` |

## Crew

| ID | Feature | Today | New shell | Evidence |
|---|---|---|---|---|
| `surface.fleet.dashboard` | Fleet dashboard: KPI tiles, in-flight crewmates, setup banner | Fleet page, Dashboard tab | Crew › In flight (its Needs your call list is on Crew › Needs you in the sidebar layout, where CR-1's Crew band carries the verdict, the watcher, the briefing's tiles and the six figures in place of the banner, the briefing card and the boxed tiles) | `FleetController.swift` `case overview, log` |
| `surface.fleet.log` | The fleet log with its filters | Fleet page, Log tab | Crew › Log | `FleetLogListView.swift` `final class FleetLogListView` |
| `surface.fleet.reply` | Reply to a crewmate's decision | Fleet rows and Home's Needs you | Crew › Needs you (the Needs your call list and its Reply, which RP-2 opens as one card with the question on a hero head in the row's place) | `FleetController+Reply.swift` `extension FleetController`; `FleetController.swift` `func revealNeedsYou()` |
| `surface.crew.needsYou` | Needs you: every task waiting on the captain, with its open decisions and Reply | Not in the app; the decisions are the Fleet dashboard's Needs your call list | Crew › Needs you (the sidebar layout's first Crew tab, opening on CR-1's Crew band, which is also its empty state and its failed read; the bell's decision entry and Home's fleet row land on it) | `FleetController.swift` `func revealNeedsYou()`; `ModuleTable.swift` `children: ["Needs you", "In flight"`; `HomeCanvasController.swift` `var onOpenCrewDecisions` |
| `surface.fleet.notifier` | Notifications when the crew needs a decision or finishes | Notification Center | System (unchanged) | `FleetNotifier.swift` `final class FleetNotifier` |
| `surface.review.prList` | Open PRs with checks, Merge and Open | Review page | Crew › Review (a ready one carries Merge, and in the sidebar layout the forge cards sit under CR-1's Crew band, which counts them, rings ready over open and is the empty state) | `ReviewPRListView.swift` `final class ReviewPRListView` |
| `surface.strawHat.chat` | Straw Hat crew chat with confirm-before-write proposals | Straw Hat Pirates page | Crew › Ask the crew | `StrawHatChatView.swift` `final class StrawHatChatView` |
| `surface.strawHat.proposals` | A crew proposal executes only after the captain confirms | Straw Hat chat | Crew › Ask the crew (unchanged gate) | `StrawHatProposalExecutor.swift` `enum StrawHatProposalExecutor` |
| `surface.strawHat.roster` | The crew roster | Straw Hat toolbar | Crew › Ask the crew (roster button) | `StrawHatRosterView.swift` `final class StrawHatRosterController` |

## Vegapunk

| ID | Feature | Today | New shell | Evidence |
|---|---|---|---|---|
| `surface.vegapunk.waitingOnYou` | Decisions, which was Waiting on you: the captain holds that are live, the questions crew left open, and the tasks whose state asks for a look | Not in the app before Phase 0. A held call was hidden, because the Fleet page follows firstmate's own fold, which closes a decision on `captain-held` | Vegapunk (the Decisions card on the sea, one line with its count until it is opened, counted by the sidebar badge) | `VegapunkDeskModel.swift` `static func heldCalls`; `VegapunkDeskModel.swift` `static func crewQuestions` |
| `surface.vegapunk.taskList` | The fleet's tasks in firstmate's words: In flight, Queued, and Landed in the last 7 days | Not in the app | Vegapunk (the Tasks card on the sea, under Decisions, one line with its count until it is opened) | `VegapunkDeskModel.swift` `static func landedRecords` |
| `surface.vegapunk.detail` | The selected row's facts in full: the crew state, the backlog line, the hold's kind and dates, read only | Not in the app | Vegapunk (under the row's card over the island, or alone there for a row with no card) | `VegapunkDetailView.swift` `func renderFacts` |
| `surface.vegapunk.cards` | A card for the selected row: a Decision, a Note or an Attention by what it carries, with its stamp, the call's own words, lettered options where the reason has them, a reply field, the day to put it aside until, the exact commands its keys run, and ⌘1 to ⌘4 while it has focus | Not in the app. A captain call was answered only through firstmate | Vegapunk (over the island with the sea dimmed behind it, closed by Escape or a click on the dimmed sea with what was typed kept; answering is off until Settings › Security › Vegapunk turns it on) | `VegapunkCard.swift` `static func kind(author:` |
| `surface.vegapunk.snapshot` | One reader of firstmate's fleet snapshot, only while the page is on screen, never on a timer | Not in the app | Vegapunk (the shell's one source, which the page and the badge share) | `VegapunkSnapshotSource.swift` `static let scriptPath` |
| `surface.vegapunk.sea` | The sea: the Egghead dome island with the first mate's eyes and six shore lights for the calls waiting (all six past six, with no number written on the island), and a ship for each live crewmate on two lanes around it, spread evenly and kept on its lane, its sails for effort (read from the task's meta file when the snapshot lacks it), its lamp and marks for its state and its model on its label; a paused crewmate a faded outline, one torn down not drawn, an outline for a state that is not known, and a note when the read failed | Not in the app | Vegapunk (the whole page, edge to edge under the toolbar, with the orbit kept clear of the message box's band at its foot; still while off screen, paused or under Reduce Motion, and in Low Power Mode only the ships sail) | `VegapunkSceneModel.swift` `static func sea(from reading:`; `VegapunkSceneModel.swift` `static func isTornDown(`; `VegapunkSceneView.swift` `func render(_ sea: VegapunkSea` |
| `surface.vegapunk.messageBox` | The message box: the line to the first mate, floating over the sea at the foot of the page with the rounds still open above it, at most two: a note on its way to the first mate, or a reply the captain has not pressed Got it on or answered. An earlier session's conversation is not shown. Return sends a note through `fm-inbox.sh note`, a note saved but not woken offers Wake again, and a note's reply says whether it asks something and offers Answer or Open, which brings its card back | Not in the app. A note to the first mate was written in a terminal | Vegapunk (Phase 3: I puts the cursor in it from anywhere on the page, and Escape gives the keyboard back) | `VegapunkLineView.swift` `final class VegapunkLineView`; `VegapunkActions.swift` `static func noteOutcome(of` |
| `surface.vegapunk.thread` | A card's thread: the notes about that one call and the first mate's replies, beside the card or under it when the column is narrow; a reply is a note and decides nothing | Not in the app | Vegapunk (Phase 3: Return on a card opens it, and a thread with notes opens by itself unless the captain closed it) | `VegapunkThreadView.swift` `final class VegapunkCardRow`; `VegapunkLineModel.swift` `static func thread(for` |
| `surface.vegapunk.replyCard` | The first mate's reply to a note from the message box, as the study's card: a reply that asks something is a Decision with You asked and when, the reply, lettered options as picks, an answer field, and Not now and Send the answer on ⌘2 and ⌘1. A reply asks something when one of its lines starts with `Question:`, or when a sentence of it ends in a question mark. A reply that asks nothing is a Note with Got it. Send the answer files a new note through `fm-inbox.sh note` whose request id and first line name the note it answers and quote its question. Got it or a sent answer takes the reply out of the box and keeps it as seen. Gated by the app lock, never by the answering setting | Not in the app. A reply showed only as words under the sent note, and could not be answered from the page | Vegapunk (over the island like a call's card. The newest reply opens by itself once, while the page is on screen with nothing else open and the box empty and not recording) | `VegapunkReplyCard.swift` `static func card(noteID:`; `VegapunkController.swift` `private func sendAnswer(` |
| `surface.vegapunk.inboxLine` | One reader of firstmate's inbox receipts, only while the page is on screen, which brings the first mate's replies back and tells the island whether a note is waiting | Not in the app | Vegapunk (Phase 3: the first mate listens while the box records, works while a note waits, and is drawn as not known while the inbox cannot be read) | `VegapunkInboxLine.swift` `final class VegapunkInboxLine`; `VegapunkLineModel.swift` `static func firstMate(` |
| `surface.vegapunk.boxDictation` | Dictation in the message box: Grand Line's own engine, tap to toggle while the box has the keyboard, and a long talk written down in pieces cut at a pause; the words go into the box and are never pasted | Not in the app. Dictation only pasted into the frontmost app | Vegapunk (Phase 3: the Dictation page's engine and key, with no setting of its own) | `VegapunkLineDictation.swift` `static func shouldCut(`; `DictationEngine.swift` `func startRecording(deliveringTo` |
| `surface.vegapunk.hoverCard` | A ship's card: its task, project, last words, route, model and effort, read only, and Open the call on a ship whose crewmate waits on the captain; the pointer shows it and a click pins it | Not in the app | Vegapunk (beside its ship, or along the foot of the orbit's room in a narrow sea, clear of the cards and the message box; Escape or a click on open sea lets it go) | `VegapunkHoverCard.swift` `func show(_ card: VegapunkShip.Card, call:` |

## Connections and Console

| ID | Feature | Today | New shell | Evidence |
|---|---|---|---|---|
| `surface.hosts.list` | Saved hosts with search, online filter and Connect | Hosts page | Connections › Hosts (cards by default - H1: one flat grid like the Keys grid, Firstmate first, then by group, then by name, each card naming its group in a chip, with one section per group behind Grouped at the foot of the All groups menu; a double click or the bolt connects, the pencil edits, and X2's recent row - with the table one click away on Grid / List; the same search and filters, and the selected host's details and every action are in the inspector) | `HostsController.swift` `private func renderHostsTable`; `HelmDataTable.swift` `final class HelmDataTable`; `HostsController+Cards.swift` `func renderHostsGrid`; `HelmCardGrid.swift` `final class HelmCardGrid` |
| `surface.hosts.workspace` | Workspace panel: at-a-glance inventory and live sessions | Hosts side panel | Connections › Hosts (no stat strip since stage 6: the hosts, keys and snippets counts are on the toolbar's tabs, the live-session count on the All / Online filter, and Touch ID's reading as a chip in the Keys row (K6); the panel went with the floating bar's page in P-03) | `HostsController.swift` `var moduleTabCounts: [String: Int]`; `HostsController.swift` `fileprivate func refreshKeysTouchID()` |
| `surface.hosts.shortcutLine` | The Hosts page's shortcuts, one line of key hints under the list | Hosts page, under the list | Main menu (every chord on the line is a Hosts menu item or ⌘K; no hint line since stage 6, and the floating bar's line went with its page in P-03) | `MainMenuBuilder.swift` `let hostsMenu = NSMenu(title: "Hosts")` |
| `surface.hosts.editor` | Host editor with jump hosts and port forwarding | Hosts sheet | Inspector (H6, H10, H11: in the sidebar layout a host is edited in the side panel - selecting it shows its form, the pencil and ⌘E put the keyboard in it, Add Host opens an empty one; Connect at its foot until something changes, then Cancel and Save Changes, Return saves and Esc cancels; port forwards inline; leaving unsaved changes asks first) | `HostEditorController.swift` `final class HostEditorController`; `HostsController+Panel.swift` `func syncHostPanel()`; `HelmForm.swift` `func setPanelFooter` |
| `surface.hosts.quickConnect` | Quick connect to user@host | Hosts menu and ⌘K | Connections › Hosts (H3: the find-or-connect bar - "Find a host or ssh user@hostname", with a Connect button that lights up for one host or a typed user@host; Return keeps its rules - and ⌘K `ssh user@host`, and Quick Connect's Hosts icon on Console's toolbar) | `Navigator.swift` `func revealHostsQuickConnect`; `MainSplitShellController.swift` `toolbar.onQuickConnectHosts` |
| `surface.hosts.multiSend` | Send one command to many hosts | Hosts page | Connections › Hosts (send to many hosts) | `MultiHostSend.swift` `enum MultiHostSend` |
| `surface.hosts.keyGen` | Generate or import an SSH key into the Keychain | SSH Keys column | Connections › Keys (cards by default - K1, with the table on Grid / List; K3's search by name, type or fingerprint; K4: each card says its type, a short fingerprint, how many hosts use it, a lock, a certificate seal and when it was last used; a key's fingerprint, hosts and actions are in the inspector) | `SSHKeyGenerator.swift` `SSHKeyGenerator` |
| `surface.console.firstmate` | The shared Firstmate shell, opened at launch | Console page | Console (the Firstmate session, which cannot be ended) | `ConsoleController+Sessions.swift` `func openFirstmateHost` |
| `surface.console.ssh` | Dedicated host pages that connect over ssh | Console, one page per host | Console (one sidebar child per live session) | `ConsoleController+Sessions.swift` `func connectSSH` |
| `surface.console.tabs` | Terminal tabs with rename, duplicate, reconnect and close | Console tab strip | Console (tab strip, unchanged) | `TabChipView.swift` `final class TabChipView` |
| `surface.console.splits` | Split panes right, left and down, focus and zoom | Console | Console (unchanged) | `ConsoleController+Splits.swift` `func splitFocusedPane` |
| `surface.console.reconnect` | Auto-reconnect with backoff and a fast-failure stop | Console tabs | Console (the reconnect band, unchanged) | `TabModel.swift` `enum ConsoleReconnectPolicy` |
| `surface.console.startupSnippet` | A host's startup command waits at the prompt | Console on connect | Console (unchanged) | `StartupSnippetGate.swift` `enum StartupSnippetGate` |
| `surface.console.sreLead` | SRE Lead investigation pane per tab | Console toolbar or ⌘J; the pane sits beside the terminal, takes its width from it, drags wider or narrower and folds to a rail | Console (the same pane beside the terminal; it stays Console's own pane rather than becoming an inspector item) | `SRELeadChatView.swift` `final class SRELeadChatView` |
| `surface.console.compose` | Compose a command with AI and insert it at the prompt | Console toolbar popover | Console (Compose popover, unchanged) | `ConsoleCommandComposer.swift` `enum ConsoleCommandComposer` |
| `surface.console.claudeUsage` | Claude usage ring popover | Console toolbar | Console (Claude usage popover, unchanged) | `QuotaUsagePopover.swift` `final class QuotaUsageController` |
| `surface.console.blocks` | Block view of parsed commands | Console toolbar, host pages | Console (unchanged) | `TerminalBlockTracker.swift` `final class TerminalBlockTracker` |
| `surface.console.incident` | Incident mode with its card and postmortem | Console toolbar, host pages | Console (incident band and card, unchanged) | `IncidentCardView.swift` `final class IncidentCardView` |
| `surface.console.kubeBadge` | Kubernetes context and namespace badge | Console toolbar, host pages | Console (unchanged) | `KubeContextBadgeStatus.swift` `KubeContextBadgeStatus` |
| `surface.console.dragForwarding` | Forward drags into the terminal app | Console toolbar, shell tabs | Console (App Selection button, unchanged) | `DragForwardingIndicator.swift` `enum DragForwardingIndicator` |
| `surface.console.herdr` | Restart herdr from the Firstmate console | Console toolbar, Firstmate only | Console (unchanged) | `ConsoleController+Herdr.swift` `herdrRestartButtonClicked` |
| `surface.console.logCapture` | Analyze Logs sends a tab's output to the Log Analyzer | Console toolbar | Console (Analyze Logs, unchanged) | `ConsoleController+LogCapture.swift` `func analyzeLogsTapped` |
| `surface.console.scrollback` | Background tabs shrink their scrollback and restore it | Console | Console (unchanged) | `ConsoleController+Scrollback.swift` `func shrinkScrollbackForBackground` |
| `surface.console.theme` | The terminal follows the app's light and dark theme | Console | Console (unchanged; the prototype asks for this too) | `HerdrThemeSync.swift` `HerdrThemeSync` |
| `surface.commands.library` | DevOps command library with parameters, risk levels and AI | DevOps Commands page | Connections › Commands | `CommandLibraryViews.swift` `enum CommandRiskConfirmation` |
| `surface.commands.workflow` | Multi-step command workflows | DevOps Commands page | Connections › Commands (unchanged) | `CommandLibraryWorkflow.swift` `enum CommandLibraryWorkflow` |

## Tasks

| ID | Feature | Today | New shell | Evidence |
|---|---|---|---|---|
| `surface.tasks.board` | Kanban board with lanes and drag between them | Tasks, Board view | Tasks › Board (in the sidebar layout the prototype's lanes, each hugging its own cards, and cards with a project tag, priority and due line; drag between lanes and every card action unchanged) | `ShiftBoardViews.swift` `ShiftBoardPasteboard`; `ShiftBoardViews.swift` `final class ShiftWorkspaceTaskCard` |
| `surface.tasks.followUps` | Follow-ups with snooze | Tasks page | Tasks (the follow-ups panel under the view, unchanged; the filter row's Follow-ups button scrolls to it in the sidebar layout) | `ShiftFollowUpEditorController.swift` `ShiftFollowUpEditorController`; `ShiftController.swift` `@objc fileprivate func followUpsJumpClicked()` |
| `surface.tasks.projects` | Projects with a detail page | Tasks page | Tasks (the projects panel under the view and each project's detail page, unchanged, with progress and status; the band's project menu filters the views to one project in the sidebar layout) | `ShiftProjectDetailView.swift` `final class ShiftProjectTaskListView`; `ShiftController.swift` `@objc fileprivate func projectMenuPicked(_ sender: NSMenuItem)` |
| `surface.tasks.editor` | Task editor: project, due, priority, repeat, remind, notes, attachments | Tasks sheet | Tasks (editor sheet; its fields also fill the inspector) | `ShiftTaskEditorController.swift` `ShiftTaskEditorController` |
| `surface.tasks.filterRow` | Filter the views by scope, by project and to follow-ups, beside the sort and the Done window | The Tasks page column and the view tab row | Tasks (the band's figures, Smart views pills and project and sort menus on Board and List, and the month head's menus on Calendar - Tf-2 and Cf-4, sidebar layout only; Weekly review has none, as before) | `ShiftController.swift` `private func wireFilters()`; `ShiftController.swift` `fileprivate func renderWorkspaceChrome()`; `ShiftCalendarHero.swift` `func setFilters(_ filters: Filters?)` |
| `surface.tasks.calendar` | Calendar of due tasks and follow-ups: month, week, day and agenda views, today highlighted, a repeat rule's later dates drawn as projections, Today and the period arrows, a colour per priority with a legend, and a caption counting the visible period | Tasks, Calendar view (a hand-drawn month and week grid) | Tasks › Calendar (Tasks' third view since the tasks-calendar plan's PR 4, with the Calendar sidebar row as its door; the Tasks page's filters apply to it and its chips colour by priority or by project; a Schedule-X page in a web view, offline and themed from the app theme: the raised card, a raised cell per day, dimmed days outside the month, today as a pill and chips with an accent edge; Agenda is Schedule-X's open-source list view) | `ShiftCalendarViews.swift` `final class ShiftCalendarView`; `ShiftCalendarViews.swift` `enum ShiftCalendarCategory`; `ShiftCalendarWebView.swift` `final class ShiftCalendarWebView`; `ShiftCalendarAssets.swift` `static let bundleDirectoryName = "ScheduleXWeb"`; `TaskCalendarController.swift` `final class TaskCalendarController` |
| `surface.tasks.calendarActions` | Click a task or a follow-up to open it, double-click a day or a time slot (or New task) to add a task there, and drag a task or a follow-up to a new day or time to move its date, with Undo. Drag an Unscheduled row onto a day or a time slot to date it, drag a chip onto the tray to clear its date, and type into a day's quick add (its +) to add a task there, with repeat phrases read by the title parser | Tasks, Calendar view (click and double-click; there was no drag) | Tasks › Calendar (open and add as before, through the same editor sheets the Tasks page opens; drag refuses a projection or a finished record, and offers Undo; the tray drag, the chip-to-tray drag and the quick add are tasks-calendar plan PR 7) | `TaskCalendarController.swift` `func rescheduleTask(id: String, to day: String, time: String?, adoptsTime: Bool = false)`; `TaskCalendarController.swift` `func rescheduleFollowUp(id: String, to day: String, time: String?, adoptsTime: Bool = false)`; `TaskCalendarController.swift` `func placeFromTray(id: String, kind: ShiftCalendarEntry.Kind, day: String, time: String?)`; `TaskCalendarController.swift` `func unschedule(id: String, kind: ShiftCalendarEntry.Kind)`; `TaskCalendarController.swift` `func quickAdd(on day: String, text: String, details: Bool, now: Date = Date())`; `ShiftCalendarViews.swift` `enum ShiftCalendarQuickAdd`; `ShiftRecordSheets.swift` `enum ShiftRecordSheets`; `ShiftCalendarViews.swift` `enum ShiftCalendarReschedule` |
| `surface.tasks.listTable` | Every task in one table: a check that completes and reopens, project, status, priority and due, and a focus action | Tasks, List view (the floating bar's list rows) | Tasks › List (one table in the sidebar layout, with the board's menu on each row - stage 7) | `ShiftController.swift` `fileprivate func taskTableRows()`; `ShiftController.swift` `tableCheckClicked` |
| `surface.tasks.recurrence` | Recurring tasks and reminder offsets | Task editor | Tasks (unchanged) | `ShiftRecurrence.swift` `struct ShiftRecurrence` |
| `surface.tasks.weeklyReview` | Weekly review with time on tasks | Tasks, Review view | Tasks › Weekly review (in the sidebar layout five cards - completed this week against last week, focus time, overdue, follow-ups open, coming up next week - over Time on tasks beside Pushed back repeatedly, whose count is the strip's "pushed back 2+ times") | `ShiftController.swift` `static let reviewViewID`; `ShiftController.swift` `fileprivate func renderWorkspaceReview(`; `ShiftController.swift` `private let reviewPushedBackCount = HelmCountBadge()` |
| `surface.tasks.sync` | Git sync of the task store, with conflict resolution | Tasks sync pill | Tasks (sync state in the toolbar's sync pill) | `ShiftGitSync.swift` `final class ShiftGitSync` |
| `surface.tasks.duePush` | Due and overdue task notifications | Notification Center | System (unchanged) | `ShiftDuePush.swift` `enum ShiftDuePush` |
| `surface.capture.router` | ⌥Space capture routes to a task, a note, a link or a sticky | Quick capture panel | System (unchanged) | `CaptureRouter.swift` `enum CaptureRouter`; `CaptureFilingService.swift` `func file(_ destination: CaptureDestination` |
| `surface.focusTimer` | Task-bound focus timer | Tasks and the bar chip | Toolbar (the focus timer chip while a timer runs; and Tasks, unchanged controller) | `FocusTimer.swift` `final class FocusTimerController` |

## Knowledge

| ID | Feature | Today | New shell | Evidence |
|---|---|---|---|---|
| `surface.notebook.tree` | Notebook page tree, daily notes and Today | Notebook page | Knowledge › Notebook (the page's own Pages column, in both layouts) | `NotebookController.swift` `todayButton`; `NotebookController.swift` `private let sidebar = HelmPageSidebar()` |
| `surface.notebook.links` | Wiki-links and backlinks | Notebook | Knowledge › Notebook (the page's own Backlinks and page rail) | `NotebookLinks.swift` `struct NotebookBacklinkIndex` |
| `surface.notebook.modes` | Write, Split and Source modes (UX-12: Write is the default, Preview retired) | Notebook | Knowledge › Notebook | `NotebookController.swift` `case write, split, edit` |
| `surface.runbooks.grid` | Runbooks with an editor and a run in the terminal | Runbooks page | Runbooks › Runbooks (the page lists every runbook and opens one in its editor; ⌘K finds them too) | `RunbooksController.swift` `newRunbookButton` |
| `surface.postmortems.list` | Postmortems, including SRE Lead's generated ones | Postmortems page | Runbooks › Postmortems (the page lists every postmortem; ⌘K finds them too) | `SRELeadPostmortem.swift` `enum SRELeadPostmortem` |
| `surface.docs.playbook` | The DevOps Playbook viewer with back, forward and reload | Docs page | Knowledge › Docs (the page's own subtitle says whether a copy is synced) | `DocsController.swift` `openLiveButton`; `DocsController.swift` `var drillHeaderSubtitle: String?` |
| `surface.readingList.cards` | Saved links with titles, tags, read state and an opt-in summary | Reading List page | Knowledge › Reading list | `ReadingListAI.swift` `enum ReadingListAI` |
| `surface.knowledge.tree` | Find any notebook page, runbook or postmortem from one place | Not in the app; each page lists its own | Toolbar (⌘K finds notebook pages, runbooks and postmortems and opens each on its page, and Knowledge's tabs each list their own. The sidebar layout's tree column that repeated them was taken out in stage 7, the captain's call) | `UnifiedSearchProviders.swift` `struct UnifiedSearchNotebookProvider`; `UnifiedSearchProviders.swift` `struct UnifiedSearchDocsProvider` |

## Secrets

| ID | Feature | Today | New shell | Evidence |
|---|---|---|---|---|
| `surface.poneglyph.unlock` | Unlock the vault with the password or Touch ID | Poneglyph page | Secrets › Secrets (lock state also on the sidebar item) | `CredentialVaultStore.swift` `func unlockWithTouchID` |
| `surface.poneglyph.list` | Credential list, inspector, copy, reveal and TOTP ring | Poneglyph page | Secrets › Secrets (a table whose rows keep Reveal, Copy and the live 2FA code; the credential inspector is the shell's inspector) | `PoneglyphTOTPViews.swift` `final class TOTPRingView`; `CredentialVaultController.swift` `private func renderTable()`; `CredentialVaultTable.swift` `final class CredentialTOTPCell` |
| `surface.poneglyph.kinds` | Filter credentials by kind: logins, 2FA codes, secure notes | Poneglyph column | Secrets › Secrets (the Kinds rows of the vault's hero column, S-3) | `CredentialVaultController.swift` `case .twoFactor: return "2FA codes"` |
| `surface.poneglyph.import` | Import credentials from a CSV export | Poneglyph page | Secrets › Secrets (unchanged) | `CredentialVaultImport.swift` `enum CredentialVaultImport` |
| `surface.poneglyph.recovery` | Recovery key enrolment and a printable recovery kit | Poneglyph page | Secrets › Secrets (unchanged) | `CredentialVaultRecovery.swift` `enum CredentialVaultRecovery` |
| `surface.poneglyph.generator` | Password generator | Poneglyph editor | Secrets › Secrets (unchanged) | `PasswordGeneratorPanel.swift` `PasswordGeneratorPanel` |
| `surface.vault.panel` | Automic Vault secret names, hardeners and recipes | Vault page | Secrets › Automic Vault (S-1's split card with the verified launchers, then the secret names as a table under their card; the recipe card is unchanged) | `VaultRecipe.swift` `struct VaultRecipe`; `VaultController.swift` `func buildSidebarPresentation()` |

## Observe and Workbench

| ID | Feature | Today | New shell | Evidence |
|---|---|---|---|---|
| `surface.logs.analyzer` | Paste or capture output, analyse, redact, explain, create an RCA | Log Analyzer page | Logs (in the sidebar layout an analysis opens on the input, the critical, warning and pattern counts, the patterns table and the likely cause, with Analyze at the toolbar's far right; the floating bar's page is unchanged) | `LogRedactor.swift` `enum LogRedactor`; `LogAnalyzerController.swift` `fileprivate func renderSidebarSummary()` |
| `surface.logs.shortcutHints` | The Log Analyzer's shortcut line under the input | Log Analyzer page, input card | Main menu (the Log Analyzer menu lists each chord; ⌘↵ is in Analyze's tooltip and Esc clears; the sidebar layout draws no hint line since stage 6) | `LogAnalyzerController.swift` `inputHintLabel.stringValue` |
| `surface.kubernetes.logTail` | Multi-pod log tail | Kubernetes, Log Tail tab | Kubernetes › Log Tail | `KubeLogTail.swift` `final class KubeLogMerger` |
| `surface.health.services` | Background service health and copied diagnostics | Health page | Health (summary cards over a service table in the sidebar layout, since stage 6; a failing service is a dot on Health's sidebar row) | `ServiceHealth.swift` `final class ServiceHealthRegistry`; `HealthCardView.swift` `func adoptTableLayout() -> NSView` |
| `surface.health.retry` | Run a failing service again from Health | Not in the app; each service's own page (Setup steps' Sync now, the poller's check) | Health (Retry on a failing row whose service can run again - the background signals and the dotfiles sync - sidebar layout only) | `HealthCardView.swift` `var retryActions: [HealthService: () -> Void]`; `Workspace.swift` `DotfilesAutoSync.shared.syncNowFromUI()` |
| `surface.schedules.runner` | Scheduled runs with history, logs and insights | Schedules page | Schedules (unchanged) | `ScheduleRunner.swift` `final class ScheduleRunner` |
| `surface.tools.scratchpad` | Scratchpad calculator with units, currency and dates | Tools, Scratchpad tab | Tools (unchanged) | `ScratchpadEngine.swift` `enum ScratchpadEngine` |
| `surface.whiteboard.sync` | Git sync of the saved boards to `GrandLineDocs/whiteboards` in the config repository: deletes as tombstones, both edits kept as a conflict copy, boards over 10 MB named and kept on this Mac | new - before it the boards stayed on one Mac | Whiteboard (sync state on the board list's footer; the switch in Settings › Backup & Restore) | `WhiteboardGitSync.swift` `final class WhiteboardGitSync`; `WhiteboardSyncPlan.swift` `enum WhiteboardSyncPlanner`; `WhiteboardGitSync.swift` `enum WhiteboardSyncFooter` |
| `surface.whiteboard.canvas` | Excalidraw canvas with AI diagrams, the DSL, capture and copy | Whiteboard page | Whiteboard (unchanged) | `WhiteboardController.swift` `dslButton` |
| `surface.stickyBoard.notes` | Sticky notes with colours, archive and promote to a task | Sticky Board page | Sticky Board (unchanged) | `StickyBoardController.swift` `newNoteButton` |
| `surface.code.run` | Code preview with sandboxed Run and Format | Code Preview page | Code (in the sidebar layout the toolbar card's Run script and status, and the editor card's Run results dock with stdout and stderr on separate tabs) | `CodeRunner.swift` `final class CodeRunner`; `CodeRunResultsDock.swift` `final class CodeRunResultsDock` |
| `surface.code.inspector` | Run configuration, script checks (a real parse-only syntax check) and editor preferences for the open snippet | Not in the app | Code (the sidebar layout's right column, hidden below the breakpoint and by Expand) | `CodePreviewInspector.swift` `enum CodePreviewInspectorModel`; `CodeRunner.swift` `func checkSyntax(` |
| `surface.dictation.hud` | Dictation with a HUD, history, vocabulary, clean-up and local Whisper | Dictation page and hotkey | Dictation (unchanged) | `DictationHUD.swift` `final class DictationHUDController` |

## Setup and Settings

| ID | Feature | Today | New shell | Evidence |
|---|---|---|---|---|
| `surface.setup.steps` | Setup step checks shared by Bootstrap and Automation | Bootstrap and Automation pages | Setup › Setup steps (one status model for the whole module; in the sidebar layout a list of steps with their status marks, each step's controls under its Details button, and the current step's own action) | `SetupStepChecks.swift` `enum SetupStepChecks`; `BootstrapController.swift` `@objc fileprivate func toggleStepDetails(`; `BootstrapController.swift` `@objc fileprivate func stepActionClicked(` |
| `surface.setup.dotfiles` | Dotfiles auto-sync | Bootstrap page | Setup › Setup steps (unchanged) | `DotfilesAutoSync.swift` `final class DotfilesAutoSync` |
| `surface.setup.dotfiles.ignore` | Dotfiles auto-sync ignores runtime churn under home/ (herdr's session snapshots): never committed, pushed or listed as a change, and snapshots an earlier build committed are untracked once with the files kept on disk | Not in the app; every snapshot was committed and listed | Setup › Setup steps (the Dotfiles card's changed-files list) | `DotfilesAutoSync.swift` `static let ignoredRuntimePaths`; `DotfilesAutoSync.swift` `private func untrackIgnoredFiles(` |
| `surface.setup.summary` | Setup at a glance: tools up to date, updates, setup steps done, dotfiles and GitHub sync | Not in the app; each Setup page counted its own | Setup (Sup-1: a full hero over all four tabs in the sidebar layout, with the tab's own verdict, its actions as pills, the same five figures as inset tiles and a ring of the setup steps done; a figure not read yet this session is a dash with the reason in its tooltip, and the hero dims while the tab's own reading is not taken) | `SetupSummary.swift` `enum SetupSummary`; `SetupHeroRow.swift` `final class SetupHeroRow`; `SetupHeroRow.swift` `enum SetupHeroWords` |
| `surface.updates.table` | Every tool in one table: installed, available or Up to date, source, and Update only where the updater supports it | Updates page, one card per category | Setup › Updates (one table grouped by category in the sidebar layout, with the All and Needs Attention filter and the tool filter; Check for updates is the toolbar's far-right primary action and a tool's details and output are in the inspector) | `UpdatesController.swift` `fileprivate func renderToolsTable()` |
| `surface.automation.switches` | Automation's switches: each schedule, the dotfiles auto-commit and reconnecting dropped sessions | The Schedules page and Settings | Setup › Automation (one card of switches in the sidebar layout, writing the same schedules and settings, with Manage Schedules - stage 7) | `AutomationController.swift` `private var automationGroup: SettingsGroup?`; `AutomationController.swift` `@objc fileprivate func openSchedulesClicked()` |
| `surface.github.forks` | Each fork, how many commits it is behind its upstream, and when it was last checked | GitHub sync page, Repos card | Setup › GitHub sync (one table in the sidebar layout, Sync on a fork that is behind, a fork's upstream and last output in the inspector) | `GitHubSyncController.swift` `fileprivate func renderForksTable()` |
| `surface.github.pausedPush` | Pushing is paused while the config repo is public | Not in the app; a refused push said so in its own error (GL-22) | Setup › GitHub sync (a critical card with Open on GitHub and Check again, shown only for a confirmed public repo, and the GitHub sync summary card reads Paused - sidebar layout only) | `GitHubSyncController.swift` `private lazy var pausedCard = HelmNotice`; `GitHubSyncController.swift` `fileprivate func applyPausedCard()` |
| `surface.settings.search` | Search Settings by keyword | The Settings page's own search field | Toolbar (the search field and ⌘K find Settings categories and rows by the same keywords) | `SettingsController.swift` `func buildSidebarSections(filter: String` |
| `surface.settings.backup` | Export and import a .glbackup bundle | Settings > Backup & Restore | Settings › Backup & Restore (unchanged) | `BackupUI.swift` `enum BackupUI` |
| `surface.settings.backupCoverage` | What's in a backup: one row per module (hosts and keys, snippets and dictation, every file section, the vault, the git-synced and the left-out stores), each Included, Optional, Sealed, Kept by git sync or Not included | Settings > Backup & Restore, as the bundle's sections plus two excluded rows | Settings › Backup & Restore (FR5-O-01 of full review 5: the split card's list is read from `BackupCoverage`, which the review-5 guard holds to every store under the data root; the voice memo row carries the switch that adds their audio to a backup) | `BackupCoverage.swift` `static let modules` |
| `surface.settings.storage` | Storage on this Mac: the size of saved article text and of voice memo recordings, with Clear Saved Article Text… | new (FR5-O-02 of full review 5) - before it the two sizes were a line in the backup list and article text could only go with its link | Settings › Backup & Restore (a row under the split card; clearing asks first and keeps the links and the highlights) | `SettingsController+Storage.swift` `static let storageRowTitle` |
| `surface.settings.sudoTouchID` | Touch ID for sudo | Settings > Security | Settings › Security (unchanged) | `SudoTouchIDData.swift` `enum SudoTouchIDStatus` |

## Gates

The checks that stand between the captain and an irreversible or secret-revealing action. None of them is shell code, and each one travels with its surface.

| ID | Feature | Today | New shell | Evidence |
|---|---|---|---|---|
| `gate.appLock` | App lock: idle and session timers and the lock screen | Whole app | Window (the lock overlay; every module sits under it) | `AppLockGate.swift` `enum AppLockedSurface` |
| `gate.poneglyphReveal` | Touch ID before revealing a protected credential | Poneglyph | Secrets › Secrets (unchanged) | `CredentialVaultController.swift` `requiresTouchIDToReveal` |
| `gate.avApproval` | Nothing unattended calls `av list` | Vault and its poller | Secrets › Automic Vault (unchanged) | `VaultData.swift` `func loadToolStatus` |
| `gate.commandRisk` | Risk confirmation before a destructive command runs | DevOps Commands and ⌘K | Connections › Commands (unchanged) | `CommandLibraryViews.swift` `enum CommandRiskConfirmation` |
| `gate.aiAuthored` | An AI-authored command always asks first | Command library | Connections › Commands (unchanged) | `CommandLibraryViews.swift` `func confirmAIAuthored` |
| `gate.configPrivacy` | The config repo must be private before any push | Every git sync | System (unchanged) | `ConfigRepoPrivacy.swift` `enum ConfigRepoPrivacy` |
| `gate.destructive` | One confirmation for an irreversible delete | Every delete | Every module (unchanged) | `DestructiveConfirm.swift` `enum DestructiveConfirm` |
| `gate.sandbox` | Captain-authored code runs only under sandbox-exec | Code Preview's Run | Code (unchanged) | `CodeRunner.swift` `sandbox-exec` |

## Global hotkeys, menu bar extras and the system

| ID | Feature | Today | New shell | Evidence |
|---|---|---|---|---|
| `hotkey.quickCapture` | ⌥Space quick capture from anywhere | System-wide, configurable in Settings > Capture | System (global hotkey, unchanged; recorded in Settings › Capture and, since T5, Settings › Shortcuts) | `ShiftQuickCapture.swift` `final class ShiftGlobalHotkey` |
| `hotkey.dictation` | Dictation hotkey from anywhere | System-wide, configurable on Dictation | System (global hotkey, unchanged; recorded on Dictation and, since T5, Settings › Shortcuts) | `DictationHotkey.swift` `final class DictationHotkey` |
| `hotkey.openApp` | Open Grand Line from anywhere | System-wide, Settings > Menu Bar | System (global hotkey, unchanged) | `CompactMode.swift` `globalMonitor` |
| `hotkey.snippetExpander` | ;abbrev snippet expansion in any app | System-wide, Settings > Capture | System (unchanged) | `SnippetExpander.swift` `final class SnippetExpander` |
| `tabkey.newTab` | ⌘T opens a new shell tab | Console and Tools, while showing | Console (unchanged; the key monitor still checks the showing module) | `TabKeyboardShortcuts.swift` `case "t": return .newTab` |
| `tabkey.duplicate` | ⌘D duplicates the tab | Console and Tools | Console (unchanged) | `TabKeyboardShortcuts.swift` `case "d": return .duplicate` |
| `tabkey.close` | ⌘W closes the tab | Console and Tools | Console (unchanged) | `TabKeyboardShortcuts.swift` `case "w": return .close` |
| `tabkey.reconnect` | ⌘R reconnects the tab | Console | Console (unchanged) | `TabKeyboardShortcuts.swift` `case "r": return .reconnect` |
| `tabkey.rename` | Rename the tab from the keyboard | Console and Tools | Console (unchanged) | `TabKeyboardShortcuts.swift` `case .rename: target.renameCurrentTab()` |
| `tabkey.select` | ⌘1-⌘9 select a tab while a tab-bearing page shows | Console and Tools | Console (unchanged; elsewhere ⌘1-⌘6 select sidebar modules) | `TabKeyboardShortcuts.swift` `case .select(let index): target.selectTab(atIndex: index)` |
| `extra.tasks` | Tasks menu bar extra | Menu bar | Menu bar extra (the popover is the Tasks popover in the Bridge shape: Today with done today and the streak, a pin, the Now card, Up next with follow-ups, the backlog to claim, the quick-add field, and Open Tasks and Settings) | `ShiftMenuBar.swift` `final class ShiftMenuBarController` |
| `extra.poneglyph` | Poneglyph menu bar extra with copy and TOTP | Menu bar | Menu bar extra (unchanged) | `PoneglyphMenuBar.swift` `final class PoneglyphMenuBarController` |
| `extra.strawHat` | Straw Hat menu bar extra | Menu bar | Menu bar extra (unchanged) | `StrawHatMenuBar.swift` `final class StrawHatMenuBarController` |
| `extra.compactMode` | Compact mode: the app lives in the menu bar with a four-tab popover | Menu bar | Menu bar extra (unchanged) | `CompactMode.swift` `final class CompactModeController` |
| `system.notificationCenter` | The app's notification store and its sources | Bell, Home, the poller | System (unchanged; read by the toolbar's notifications button) | `GrandLineNotificationCenter.swift` `GrandLineNotificationCenter` |
| `system.widgetSnapshot` | Publishes the widget snapshot and drains queued widget taps | App | System (unchanged) | `WidgetSnapshotPublisher.swift` `final class WidgetSnapshotPublisher` |
| `system.widgetComplete` | Complete a task from the Tasks widget | Widget | System (widget button, unchanged) | `CompleteTaskIntent.swift` `struct CompleteTaskIntent` |
| `system.clipboardStore` | Encrypted clipboard history that refuses concealed items | App | System (unchanged) | `ClipboardHistoryStore.swift` `final class ClipboardHistoryStore` |
| `system.appearanceFollower` | Follows the system's light and dark setting | App | System (unchanged) | `SystemAppearanceFollower.swift` `final class SystemAppearanceFollower` |

## Live sessions and recents

| ID | Feature | Today | New shell | Evidence |
|---|---|---|---|---|
| `session.registry` | Live session registry: state per host, used by the switcher and ⌘K | App | Console (the sidebar's session children read it) | `HostSessionRegistry.swift` `final class HostSessionRegistry` |
| `session.strip` | Session strip of live sessions with a status dot | Under the bar | Console (Con-1's session band above the tabs: one chip per live session with switch and end, and Connect; also sidebar children) | `ConsoleSessionBand.swift` `final class ConsoleSessionBand`; `MainSplitShellController.swift` `refreshSessionBands()` |
| `session.restore` | Reopens the last page and the host sessions at launch | Launch | Navigator (restores the same route and sessions) | `SessionRestore.swift` `struct SessionRestoreState` |
| `session.recents` | Recently visited pages and hosts | Recents dropdown | Navigator (feeds the toolbar's back and forward menus) | `RecentDestinations.swift` `final class RecentDestinations` |
