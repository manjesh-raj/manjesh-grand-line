# The Helm design system

> Feature history, relocated out of `AGENTS.md` by P1 of full review #3.
> **This file is not imported into an agent session.** Read it when you are
> about to touch this area; the standing rules that apply everywhere live in
> the repository root `AGENTS.md`.
>
> Content below is verbatim from the `AGENTS.md` this was split out of. It is a
> record of what shipped, what was tried, and what replaced it - entries are in
> the order they were written, so a later one can correct an earlier one.

- **`HelmDesignSystem.swift` is the app's design system: `HelmMetrics` / `HelmType` tokens plus `HelmCard`, the one card container (`fm/grandline-design-system-phase1`, Phase 1 of the full-app UI audit - read §3.2, §6.2 and §6.3 component 1 of `data/grandline-full-ui-audit/report.md` before touching any of it).** Before this there were **five** card recipes visible side by side (radius 10 / 12 / 13 / 14, two fill opacities), `card(icon:title:content:)` copied byte-for-byte into four controllers, its theming loop copied verbatim into six, three page gutters (18 / 20 / 28pt), and 18 distinct `systemFont` sizes with three of them all doing "card title". None of that encoded a product decision. What to know now:
  - **`HelmCard` is `ShiftPanelView` renamed and widened - that class no longer exists.** Its chrome is recipe C's (opaque `chromeBackgroundHex`, `chromeLineHex @ 0.6` border, radius `HelmMetrics.rCard`, a real 1pt header divider at `@ 0.5`), the model the audit chose, plus `SettingsController.card`'s icon-tile + title + subtitle header. **A `HelmCard` themes itself** - its own icon tile, title and subtitle included - so a page's `ThemeManager.shared.observe` closure calls `card.applyTheme(theme)` and nothing else. Do not add another `cardBackgrounds`-style registry, and do not hand-roll a rounded background view for a page section.
  - **Two ways to give it a header.** `setHeader(symbol:tint:title:subtitle:actions:)` is the structured one (`actions` land at the card's trailing edge - that is where Bootstrap's "Run full setup" progress track and button live); `setHeader(symbol:tint:titleLabel:subtitleLabel:actions:)` is the same thing reusing **caller-owned** labels, for text the page rewrites live ("GitHub (3)", "In flight (2)"); `setHeader(_ view:insets:)` is the arbitrary-view escape hatch for a header carrying its own count badge / filter row / buttons (Shift, Vault, Dictation use it). `setBody(_:insets:)` defaults to **flush**, which is what a scroll view or a list stack whose rows carry their own inset wants; real content passes `HelmCard.contentInsets`.
  - **`HelmCard.applyCardSurface(to:theme:cornerRadius:)` is the single definition of the card fill/border.** A surface that genuinely shares that chrome without being a card yet - `HelmStatTile` (Phase 4), which is where Updates' own stat tiles ended up - calls it rather than re-deriving the colours, so a page still has exactly one fill opacity. **The border carries real load, it is not decoration:** `chromeBackgroundHex == backgroundHex` in `gruvbox-light` / `tokyo-night-dark` / `tokyo-night-light`, so in those three the border is the only thing separating a card from the page (unchanged from before - the old `surface @ 0.6` fill composited to the same colour in exactly those themes).
  - **`HelmMetrics`** holds the spacing scale (`s1`-`s6`), radii by role (`rChip` / `rControl` / `rCard` / `rPanel`), the one `pageGutter` (24pt - every card-bearing destination now measures exactly this), and the three icon-tile sizes. **`HelmType`** holds the type scale by role - `pageTitle(_:)` / `sectionTitle()` / `rowTitle()` / `body()` / `caption()` / `kicker()` / `metric(_:)`. Reach for a token, not a literal. `HelmType.Voice` exists so the registered captain decision `grandline-full-ui-audit-decision-page-title-voice` (promote `ShiftFont.serif` app-wide, or retire it) has somewhere to land - it is **not** settled, and Shift's own serif headers were deliberately left alone.
  - **Out of scope when Phase 1 shipped, each its own later phase:** `HelmAccentRow` (component 2, shipped in Phase 3), `HelmStatTile` / `HelmEmptyState` / `HelmSegmentedTabs` (components 4-6, shipped in Phase 4), and recipe E - Bootstrap/Automation's `line @ 0.08` step-content boxes, which belong with the stepper component. Verified live for all 12 `HelmTheme.allThemes` with a temporary env-gated probe (reverted before commit, per the "Verifying native UI bugs" convention below) that walked each destination's real view tree after a real layout pass: 39 cards across 11 destinations, one radius / one fill / one border / one 1pt border width / one 24pt gutter per theme, plus real off-screen PNG renders of all 14 destinations confirming every page's content still renders inside its new card.
- **`HelmButton` is the app's one button, and the stock `NSButton` bezel is now a self-test failure (`fm/grandline-design-system-phase2`, Phase 2 of the full-app UI audit - read §3.2's "Buttons" section and §6.3 component 3 of `data/grandline-full-ui-audit/report.md` before touching it).** Before this the app had **124 stock `bezelStyle` buttons across 29 files** and **18 `keyEquivalent = "\r"` default buttons across 15** (both counts re-verified against `main`, not taken from the report), plus 13 `NSPopUpButton`s - all of which paint macOS's own grey bezel and system blue (`#0a84ff`) regardless of which of the 12 Helm accents is active. That is what made a fully-themed app still read as generic macOS. Now: **1** `bezelStyle` site remains and it is not a button (`TabChipView`'s inline-rename `NSTextField`), 128 call sites are `HelmButton`, and 13 are `HelmPopUpButton`. What to know:
  - **Four variants, picked per site from what the button already did**, not assigned mechanically: `.primary` (opaque `accentHex` fill + `selectionTextHex` label - at most one per sheet footer / card header), `.secondary` (bordered, theme-derived - the default that replaced the stock bezel), `.quiet` (borderless, muted, hover-only background - toolbar and link weight), `.destructive` (a contrast-corrected wash of the theme's own red). The recipe is `UpdatesController`'s Refresh pill - the one correctly-themed action that already existed - promoted into a real control.
  - **How it stops being a bezel:** `isBordered = false` means AppKit draws no bezel *at all* (verified by rendering a real default button both ways - the stock one composites its bezel material, the unbordered one captures fully transparent), so `keyEquivalent = "\r"` keeps the Return shortcut while the blue look has nothing left to paint. Confirmed against the strongest form of the old behaviour: with `window.defaultButtonCell` explicitly set, the button still pixel-samples as the theme accent. Chrome comes from the view's own layer; the label comes from `attributedTitle`, because **`contentTintColor` does not colour a string title, only an image** - three pages had each hand-rolled that workaround before it was shared (`UpdatesController`'s "Install in Bootstrap", `CommandLibraryViews`' Copy and Favorite; all three are now just a variant plus an optional `tint`).
  - **It themes itself** (like `HelmCard`): its own `ThemeManager.observe`, unregistered in `deinit`. Deliberately not a per-page button registry - that is exactly the shape of `ThemeManager.swift`'s checklist item 4, this codebase's most-repeated bug class. **Consequence: a page must not set `font` / `attributedTitle` / `contentTintColor` / `isBordered` on a `HelmButton`** - `restyle()` owns all four and will overwrite them on the next theme change.
  - **Migrating a site is a type change only.** `title`, `target`, `action`, `keyEquivalent`, `isEnabled`, `isHidden`, `identifier`, `tag` and `setButtonType(.pushOnPushOff)`'s `state` all keep working, and `controlSize` is overridden to map onto `Size` so an existing `controlSize = .small` line needs no edit. One real gotcha it exposes: **a control that signalled selection through `NSButton.state` was relying on the stock bezel's on-state, which no longer exists** - Settings' font-size presets and Hosts' tag chips now carry that state as `variant = selected ? .primary : .secondary` instead.
  - **`NSPopUpButton` needed no reimplementation** (§6.5 put that out of scope): it *is* an `NSButton` subclass, so `HelmPopUpButton` de-bezels it the same way and keeps the menu, `selectItem…`, `titleOfSelectedItem` and `indexOfSelectedItem` intact - verified live before it was written. Its label and chevron do follow `contentTintColor` (unlike `HelmButton`'s string title), since a popup draws its title from the selected menu item.
  - **`NSSwitch` is the one control that genuinely cannot be themed** - measured, not assumed: its header declares only `state`, and it answers `false` to `setTintColor:`/`setContentTintColor:`/`setAccentColor:`/`setFillColor:`/`setBezelColor:`. Its runtime property list does expose a `trackColor`, but that is private API and deliberately unused here. So the 6 switches still render in system chrome; whether to build a bespoke toggle is registered as a captain decision (`grandline-full-ui-audit-decision-nsswitch-theming`), not silently built.
  - **Deliberately untouched, with reasons:** Console's and Tools' tab-bar toolbar glyphs (already borderless, never part of the bezel count, and their per-state tinting - Block View's accent while showing - would need per-site rework; the report files that restyle under §6.4's "notable rework", and `HelmButton`'s `tint` is the seam it will use), and `LockScreenController`'s unlock pill (already a hand-rolled bespoke filled button, and §6.4 assigns the lock screen only `HelmType`/`HelmField`).
  - **Later phases:** `HelmStatTile` / `HelmEmptyState` / `HelmSegmentedTabs` (components 4-6, shipped in Phase 4) and `HelmField` (Phase 6, still open) - which is why a migrated page's `NSTextField`s, `NSSearchField`s and `NSProgressIndicator`s still read as system chrome next to its now-themed buttons.
- **`HelmAccentRow` is the app's one accent-carrying row, and the checklist row's status column is now a real column (`fm/grandline-design-system-phase3`, Phase 3 of the full-app UI audit - read §3.2's "Accent-bar card with an uppercase kicker" table, §4.14, §5.4 and §6.3 component 2 of `data/grandline-full-ui-audit/report.md` before touching it).** Before this, one idea had **four independent implementations** plus a fifth surface that had half of it: all agreed on a 3pt bar at radius 1.5 and a radius-10 card, and disagreed on everything else - three separate kicker constructions at three kern values (0.9 / 0.7 / 0.6), two badge treatments, and one outlier (`SRELeadChatView.accentCard`) with no border at all whose kicker was coloured from the raw tint hue. Row-rendering code across the five surfaces went from 530 lines to 171 (thin data->`Content` adapters), against a 378-line shared component of which 217 are code. What to know:
  - **`HelmAccentRow` is `NotificationRowView` promoted, not a redesign.** That class is gone; the notification panel is now a caller (`NotificationPanelViewController.makeRow`) of the component it donated, which is exactly what the audit asked for (§6.4: "becomes a *caller* of the component it donated"). Its geometry, `HoverHighlightView` card, `tint @ 0.4` border, 26pt circular `IconTileView` badge and `ToolRowLayout.pill` chip are unchanged.
  - **The rule that matters when extending it: the kicker is `HelmTheme.mutedInk`, never the tint hue.** A `HelmTint` is safe as a fill or a bar and is *not* automatically safe as text (`HelmContrast`'s doc comment, audit §5.7). The tint reaches the bar, the badge and the chip and never the kicker. `HelmContrastSelfTest.checkAccentRowRecipe` asserts that plus one bar weight / badge size / radius / kicker font+kern across all 12 themes, and `checkNoHandRolledKickers` fails the build on any `.kern:` outside `HelmType` - **both confirmed to catch a real regression, not just to pass** (colouring the kicker with `tintColor` and planting one hand-rolled `.kern: 0.7` each reproduced the exact failure).
  - **Structure is fixed at `init`, content at `configure`** - so a reused `NSTableView` cell just gets re-pointed. `chipPlacement` is `.trailing` for a wide list row and `.belowBody` for the 340pt notification panel; `leadingControl` swaps the badge for a caller-owned control (Shift's `ShiftTaskCheckBadge`, so click-to-toggle is unchanged); `contentView` swaps the title/meta labels for a caller-owned body (SRE Lead's rendered-markdown stack) while keeping the kicker, bar, badge and card. `hover: false` for a row that is not interactive - a hover highlight on something that does nothing is a lie (SRE Lead's transcript cards and Overview's read-only rows pass it).
  - **§5.4's status-column jitter is fixed in `ToolRowLayout`, which affects all five of its callers** (Updates, Bootstrap's software checklist + drift card, Automation, GitHub Sync, Vault). The row is now a real three-column table: a fixed name column, the status column (`statusViews` - the pill by default, plus the spinner/label that replaces it while a check runs), flexible space, then the actions (`trailingViews`) and the chevron pinned trailing. Measured live: 64pt of pill-x spread across five real rows (50pt across the real page's thirteen) -> **0pt**, with the chevron still pinned. **This bullet used to claim "a fixed name column is the only formulation that works, because measuring back from the trailing edge cannot pin the pill when one row's actions are 'Check' and another's are 'Check' + 'Install in Bootstrap ->'". That is only true of measuring back from the actions themselves, and the fixed leading column caused two live defects of its own** - see `fm/grandline-visual-polish-round2` below, which replaced it with a reserved trailing slot. `build`'s `trailingViews` now means *actions only*; a caller that just wants a pill passes neither argument.
  - **Why `HelmAccentRow` and `ToolRowLayout` were deliberately *not* merged**, despite both now being "a row with a tint": one is an alert/task card (bar, badge, kicker, body, chip) and the other a dense checklist row (fixed columns, action buttons, a disclosure chevron and an expandable log). They share the primitives that carry the visual language - `ToolRowLayout.pill`, `IconTileView`, the accent-bar idiom, `HelmType` - and nothing else, because their layouts genuinely differ. Merging them would have produced one type with two disjoint halves.
  - **Two real defects the migration surfaced, both fixed here:** `FleetController`'s own `pillLabelView` was a *second* copy of the §5.7 "hue as its own label" bug (Overview's rows now go through the contrast-corrected `ToolRowLayout.pill`), and the two Shift lists' 74pt `rowHeight` clipped the meta line's descenders once the rows moved onto the shared type scale - now 78pt, set from a measured 75pt fitting height plus the row view's 2pt insets rather than a guess.
  - **Verified** with real off-screen renders (`bitmapImageRepForCachingDisplay`/`cacheDisplay`, this repo's screenshot substitute) of all five surfaces across `helm-dark`/`helm-light`/`catppuccin-mocha`/`gruvbox-light`/`tokyo-night-dark`/`solarized-light`, driving the **real** `NotificationPanelViewController`, the **real** `ShiftController` page (seeded through a real `ShiftStore` against a scratch `FM_SHIFT_DIR`), the real `SRELeadChatView` with a real Finding + Recommendation exchange, and `FleetController`'s own row builder - plus the geometry probe above against the real `UpdatesController`. A lesson from that pass worth keeping: **a hand-hosted `NSTableView` in a probe sizes its rows to their own content, not the column**, so ragged card widths in a probe render are the probe's artefact - mount the real page before believing a width bug.
- **`HelmStatTile`, `HelmEmptyState` and `HelmSegmentedTabs` are the app's one stat tile, one empty state and one sub-navigation control (`fm/grandline-design-system-phase4`, Phase 4 of the full-app UI audit - read §3.2's "Stat tile", "Empty state" and "Sub-navigation" tables, §5.5, §6.3 components 4/5/6 and §6.4's adoption map of `data/grandline-full-ui-audit/report.md` before touching any of them).** Three independent components shipped together because each is small; they are separable and were built as three separate concerns. Call-site code across 15 files went from 1219 lines to 830 (**-389**), against 610 lines of shared component of which **363 are code**, plus 172 lines of new self-test. What to know:
  - **`HelmStatTile`** replaced **four** copies, not the three the audit counted: Overview (mono 15 semibold, 10/8 padding, 50pt), Shift (`ShiftFont.mono(19)`, 12/10, 56pt), Updates (mono 19 **bold**, 15/13, `surface @ 0.60`, 67pt), and `ShiftController.reviewStatTile` - a byte-identical duplicate of Shift's own `statTile` whose doc comment said it existed *only* because the two rows shared one theming array, so "whichever rebuilds last wins the next `applyTheme()` pass for both". A tile that themes itself deletes that reason. Shift's proportions won (§6.3's named model); the fill is `HelmCard.applyCardSurface`, which Phase 1 made public for exactly this, so a page can no longer have a tile surface and a card surface that disagree. Click support is Overview's, now a closure rather than a `Selector`.
  - **`HelmEmptyState` supersedes `ShiftEmptyStateView` - that class no longer exists**, the same rename-not-wrap call Phase 1 made for `ShiftPanelView`->`HelmCard`. Its `.compact` size *is* `ShiftEmptyStateView` (22pt glyph, body copy, the `preferredMaxLayoutWidth` fix that stopped "No saved secrets yet…" rendering as "No / sa"); `.standard` is `DocsController`'s Playbook state (40pt glyph, real title, room for an action), which §3.2 called the most complete one. `boxed: true` adds `HelmCard`'s fill/border for a state sitting straight on the page background (Overview, Review). **The action slot is a caller-owned `accessory: NSView?`, deliberately not a `(title, closure)` pair** - the app's one empty state with an action already owns a `HelmButton` *and* a spinner it enables/disables around its own async sync, so a component-owned button would have taken behaviour away rather than shared it. Four bare-label sites (Docs' runbook grid + postmortems, the rail's hosts flyout, Block View's table, the notification panel) gained the full treatment; each judged individually, and none was left a bare label, because every one of them is the whole content area of its container rather than a caption beside something else.
  - **`HelmSegmentedTabs`** is `ShiftController.buildTabRow` promoted. The audit's real finding here was that Shift's capsule and Docs' bare pills were **already byte-identical code** for the pill itself (12pt medium label, radius 7, 10/6 insets, accent wash) and differed only in the wrapper, so one recipe rendered as two different-looking controls a rail click apart; Updates' filter was a third near-copy at radius 6 in a radius-8 container. Docs' pills gained the capsule (§6.4's own recommended direction) and Updates' filter uses the new `.compact` size, for a control that sits in a toolbar beside a search field rather than under a page title. It deals in **caller-owned string ids**, not indices, so each page keeps its own enum (`ShiftTopLevelView`, `DocsTab`, `ToolFilterMode` all gained `String` raw values) and its own switch logic - the component switches nothing itself. `select(_:)` moves the pill without firing `onSelect`, which is what keeps it right when a view is reached from a menu item or the ⌘K palette rather than a click.
  - **`TabChipView` was deliberately left alone.** Console's and Tools' strips are closable, user-created, dynamic chips - "manage a set of tabs", not "switch between a fixed few views". Per the audit's own framing those are different concepts, and folding them together would have produced one type with two disjoint halves (the same reason §6.3 keeps `HelmAccentRow` and `ToolRowLayout` apart).
  - **A real §5.7 defect fixed in all three, and it is the reason `HelmContrast.legibleTintedText` now exists.** Two of the stat-tile copies painted a tinted metric with `HelmTheme.nsColor(tint.hex(in: theme))` directly, and *both* segmented-tab copies painted the active pill's label `= accent` - a hue used as text with no correction. Measured: the tinted metric reached **2.12:1** (gruvbox-dark red) and the active tab label **2.27:1** (solarized-light). `legibleTintedText` (promoted out of `HelmButton`'s own private copy, `HelmUIComponents.swift`) blends the hue toward the theme's own ink by the smallest step that clears 4.5, and has an `overAnyOf:` form for a component that cannot know which fill its label lands on. **The tabs case needed one more thing worth remembering: composite with `HelmContrast.mix`, not `NSColor.blended(withFraction:of:)`.** `blended` converts both operands into a *calibrated* RGB space before mixing, so its result drifts from the straight-sRGB composite alpha blending actually performs and `HelmContrast.ratio` then measures - small but real, and it left the active label at 4.39 in gruvbox-light while the correction believed it had cleared the floor.
  - **`FM_RUN_CONTRAST_TESTS` gained three checks** (one recipe per component per theme, plus both hue-as-text floors and §5.5's collapsed-empty-state shape), and **all three were confirmed to catch a real regression, not just to pass**: reintroducing the raw-hue metric, the raw-accent tab label, the `surface @ 0.6` tile fill and the removed `preferredMaxLayoutWidth` fix each reproduced the exact original failure by theme and by measured ratio.
  - **Verified** with real off-screen PNG renders (`bitmapImageRepForCachingDisplay`/`cacheDisplay`) of the **real** mounted `FleetController`, `ReviewController`, `UpdatesController`, `DocsController`, `VaultController`, `ShiftController`, `IconRailController`, `BlockContainerView` and the real `NotificationCenterController`'s real popover, across `helm-dark`/`helm-light`/`catppuccin-mocha`/`gruvbox-light`/`tokyo-night-dark`/`solarized-light` - plus real handler drives: the one clickable Overview tile fired `onNavigateToReview` (and a plain tile fired nothing), each page's tabs were switched through their **real `NSClickGestureRecognizer` target/action** rather than by calling `onSelect`, and Docs' "Sync Now" was `performClick`ed and confirmed to disable itself and show its spinner. Overview's, Review's and Vault's empty states only exist when their data is genuinely empty (this machine has real PRs, tasks and Vault secrets), so their own real factories were called directly and rendered - each measuring a real non-zero height and body width, which is §5.5's `bodyH=0` failure checked rather than eyeballed. **Two probe artefacts worth knowing before writing the next one:** a bare `wantsLayer` probe root paints *nothing*, so a standalone component grid renders on white and every muted/translucent colour looks wrong; and a standalone component has no page observer, so it needs the same `applyTheme` call a real page makes from its `observe` closure or it keeps the previous theme's colours through a switch. Both looked exactly like real theming bugs.
- **`HostsController` is the Hosts destination, and it owns SSH Keys and Snippets as segmented tabs - the two floating windows they used to live in no longer exist (`fm/grandline-design-system-phase5`, Phase 5 of the full-app UI audit - read §4.4, §4.5, §5.2, §6.3 components 1/2/3/5/6 and §6.4's Hosts and "SSH Keys / Snippets" rows of `data/grandline-full-ui-audit/report.md` before touching any of it).** The one phase of the rollout with a real *structural* change, correctly sequenced last because it depends on components 1, 2, 3, 5 and 6 all existing; the captain approved the navigation change (registered decision `grandline-full-ui-audit-decision-hosts-keys-snippets-merge`). `HostsSidebarController.swift`, `KeysSidebarController.swift` and `SnippetsController.swift` are **gone**, replaced by `HostsController.swift` + `HostsListSection.swift`. Nothing about connecting changed: the rail entry, the pinned Firstmate row's connect, per-host dedicated pages, quick-connect, the host editor window, and both editor sheets all behave exactly as before. What to know:
  - **What was actually wrong.** Hosts was still laid out as the 220-260pt Termius sidebar it had been before `fm/cockpit-native-ui-fixes2` promoted it to a full-size destination: at 1136pt it rendered Connect / Edit / Delete as three ~370pt `.fillEqually` buttons pinned to the bottom edge, with one 78pt row above ~800pt of dead space. Keys and Snippets were "near-identical twins" (same `footerButton` helper, same table setup, same `selectedX`/`clickedX`/`updateButtons` plumbing) in two floating windows. None of the three row views had an `applyTheme` at all.
  - **The page.** A `HelmSegmentedTabs` row over a **capped, centred content column** - an `NSLayoutGuide` with `leading >=` / `trailing <=` / `centerX ==` / `width <= 940` plus a **`.defaultHigh`** `width == 940`, never a required `==` tie (AGENTS.md's host-editor gotcha (3)). One `HelmCard` per tab, whose header carries the count, the explanatory subtitle (Keys' and Snippets' old page captions) and that tab's **add** action. The in-page "Hosts" title is gone - it duplicated the top bar's, which is what §4.4 flagged.
  - **`HostsListSection` is the one list behind all three tabs**, fed a `[Item]` array: an `NSTableView` (never an `NSStackView` of permanent rows - `DiffResultView.swift`'s header has the measured reason) whose `.record` rows are `HelmAccentRow` cards, with group headers and a `HelmEmptyState` rendered as rows of the same table. The empty row grows to fill whatever the other rows leave, so "nothing here yet" is centred in the card body rather than pinned to its top 180pt.
  - **The footer strip is gone; actions live in the row.** Each row's primary action (Connect / Edit / Run) plus a `⋯` overflow menu sit in `HelmAccentRow`'s new `trailingAccessory` slot, and the same array builds both that menu and the row's right-click `menu`, so the two cannot drift apart. **The pinned Firstmate row keeps an invisible `overflowSpacer` in that stack** rather than hiding the `⋯` button, because an `NSStackView` drops a hidden arranged subview out of layout entirely and the action column would go ragged - measured: 112pt wide starting at one x for every row.
  - **Three additions to `HelmAccentRow`**, each mirroring a slot it already had: `trailingAccessory` (caller-owned trailing controls, like `leadingControl`), `Content.tintHex` (a literal hue for a record carrying a **user-chosen** colour - a saved `Host`'s own `accentHex`; everything else still passes a `HelmTint`), and `isRowSelected` (see the selection bullet above). Plus `Content.metaIsCode` / `HelmType.code()` for a meta line that is literally a command or a fingerprint. Its click recognizer now sets `delaysPrimaryMouseButtonEvents = false`, without which the recognizer swallows the mouse-down and an enclosing `NSTableView` never sees the click that should select the row.
  - **`SSHKeyType.accentHex` became `SSHKeyType.tint`.** Those were four fixed hexes lifted from `HostCatalog.accents`, so they were picked against `helm-dark` and knew nothing about the other eleven palettes; once Phase 5 put that hue on a real accent bar the Ed25519 cyan measurably washed out against Gruvbox Light's cream page, seen in a real render. A `HelmTint` resolves per theme and keeps the per-algorithm differentiation.
  - **Menu items are unchanged in title and shortcut** - "Manage Keys…" (⌘⇧K), "New Key…" (⌘⇧N), "Manage Snippets…" (⌘⌥P), "New Snippet…" (⌘⌥N) - but now target `AppShellController.selectKeys` / `newKeyFromMenu` / `selectSnippets` / `newSnippetFromMenu`, which select the Hosts destination and the right tab instead of opening a window.
  - **Two real defects the migration surfaced, both found in a render rather than by reading the code**, and both the same AGENTS.md gotcha (12): a 90pt "Connect" button rendering ~900pt wide, because `setContentHuggingPriority` is a **no-op on an `NSStackView`** (the stack-level `setHuggingPriority` is the one that bites) *and* because the `HelmButton`s inside it needed `.required` content hugging of their own; and the `alphaValue = 0` first attempt at reserving the overflow slot, which `cacheDisplay` renders **visibly** (this repo's screenshot substitute ignores `alphaValue`), hence the real spacer view.
  - **Line-count delta** (code lines, excluding comments/blanks): the three list surfaces 945 -> 815 (**-130**, and 3 files -> 2), `main.swift` 502 -> 454 (**-48**, the two window methods gone), `HelmUIComponents.swift` 482 -> 462 (**-20**, `HelmTableRowView` deleted), against `HelmDesignSystem.swift` +44, `AppShellController.swift` +21 and `KeyEditorController.swift` +8 - **net -125**.
  - **`KeyEditorController`'s last two stock controls are gone**: both `NSSegmentedControl`s (Generate/Import, Ed25519/RSA) are `HelmSegmentedTabs` now, and its status line's `.systemRed`/`.systemGreen` go through `HelmContrast.legibleTintedText` off the active theme. Its fields, text-view borders and form scaffold are deliberately untouched - that is Phase 6 (`HelmField` + one shared form scaffold), still open, along with Phase 7's polish pass.
  - **Verified** with real off-screen PNG renders (`bitmapImageRepForCachingDisplay`/`cacheDisplay`) of the **real** mounted destination at its real 1136pt body geometry - all three tabs, populated and empty, across `helm-dark`/`helm-light`/`catppuccin-mocha`/`gruvbox-light`/`tokyo-night-dark`/`solarized-light` - plus 47 live assertions driving the **real** handlers: add/edit/delete end to end for a snippet (real editor sheet, real Save button), a key (real `ssh-keygen` generate, a real Keychain write, then deleted again) and a host (real editor window, real store write, real confirm alert answered while `runModal()` blocked), Copy Public Key onto the real pasteboard, Duplicate, the tag-chip filter, ad-hoc quick connect, the pinned row's connect-only menu, and a real Connect click opening that host's dedicated page. All probe instrumentation was reverted before commit, per this file's "Verifying native UI bugs" convention.
- **`HelmForm.swift` is the app's one form language - `HelmField` (the sunken-field recipe plus the controls built on it), `HelmFieldCard` / `HelmToggleRow`, and `HelmFormSheet`, the scaffold all six editor sheets are now built from (`fm/grandline-design-system-phase6`, Phase 6 of the full-app UI audit - read §4.7, §3.2's "Sunken form field" entry, §6.3's `HelmField` supporting extraction and §6.4's "All 6 editor sheets" row of `data/grandline-full-ui-audit/report.md` before touching any of it).** Before this, six sheets that are all "create or edit one record" - Task, Follow-up, Project, Snippet, Command, Host - measured 180 / 261 / 302 / 357 / 520 / 640 wide, with four separate `NSGridView` label columns, six footer constructions, and Priority rendering as a clickable field card in the task editor and a stock `NSPopUpButton` in the very next sheet (the audit's own illustration of the split). Call-site code across the six went **1614 -> 1038 lines** (-576); everything this phase touched except the shared component and the self-test went **3989 -> 3361** (-628), against 803 code lines of shared component. What to know:
  - **The scaffold is the controller's root view**, not something dropped inside one (`view = form`). That is what lets it own the sheet background, the forced appearance and the single `ThemeManager` observation the whole sheet needs - three things all six editors hand-rolled and three of six got wrong (a plain `NSView` with no explicit fill paints nothing, AGENTS.md gotcha #8). A controller with chrome the scaffold knows nothing about hooks **`onApplyTheme`** rather than registering a second observer.
  - **Every editor ends `loadView` with `form.refreshTheme()`.** `ThemeManager.observe` fires synchronously at registration, which for a scaffold is before the caller has added a single row - so the first firing always finds empty registries. This is the general form of the fix for audit §5.1 (the task editor's kickers rendering in the system `.labelColor`, i.e. *brighter* than the body text they label), and the fourth confirmed instance of that trap here.
  - **`HelmField.fill(_:)` is the one sunken fill, and the three copies are gone** - `ConsoleComposerPopover.fieldFillColor`, `ShiftController.detailFieldFillColor` and `ShiftTaskEditorController.shiftEditorFieldFillColor`, each of which carried a doc comment pointing at the others. Phase 2 had landed the definition as `HelmButton.controlFill`; it lives on `HelmField` now.
  - **A field's text is not the page's ink.** The fill is `chromeBackgroundHex` nudged 8% toward ink, which is measurably closer to the ink than the surface the palette's contrast was pinned against - enough to drop `solarized-dark` from 4.55:1 to **4.20:1**, caught by the new self-test rather than by eye. `HelmField.ink(_:)` / `.mutedInk(_:)` run Phase 0's correction one level in; `HelmContrast.legible` moved off `HelmButton` for this (its third caller).
  - **`NSTextField.backgroundColor` paints over the layer fill.** With `drawsBackground = true` the *cell* paints its own `backgroundColor` - default the system `.textBackgroundColor` - on top of whatever the layer holds, so setting only `layer.backgroundColor` (what all three hand-rolled copies did) leaves a near-black/near-white system box over the theme fill. Found in a real render: the Host editor's fields came out visibly darker than the field card beside them while both layers reported the identical colour. `HelmField` sets both.
  - **Card for a form field, popup for a table cell.** Every form-level enum-like choice across the six sheets is a `HelmFieldCard` (label inside, chevron, pops an `NSMenu`) - `configureChoices(_:selectedIndex:extra:onSelect:)` covers the whole popup boilerplate, and `extra:` is how the Host editor's "+ New Key…" sentinel survives. `HelmPopUpButton` stays for a dense inline choice (the Command editor's per-parameter kind picker), where a 50pt card in a six-control row would be absurd. `HelmField.controlHeight` (32) is chosen so a *labelled* field lands within a point of `HelmFieldCard.height` (50), which is what lets one row mix the two shapes.
  - **`sizeToFitContent()`** is `ShiftTaskEditorController.resizeToFitContent` generalised: `presentAsSheet` reads the root view's frame verbatim, so a hardcoded height leaves slack that `.gravityAreas` injects into an arbitrary, sibling-dependent row. Four of the six shipped a literal height (320 / 400 / 420 / 620) and none matched its content. Non-scrolling sheets only; the two long forms (Command, Host) use `scrolls: true`, which pins the heading and the footer and scrolls the field column between them.
  - **The Host editor is still a window, and its capping is still inequalities.** `HelmFormSheet.cappedColumn` uses `>=` / `<=` / `centerX` plus a `.defaultHigh` preferred width, never a required `==` tie - AGENTS.md's host-editor gotcha (3). `closeEditor()` still closes the window directly (`dismiss(self)` is a documented no-op there). The other five are `presentAsSheet` and still `dismiss(self)`.
  - **Two adjacent `.bezelBorder` scroll views were fixed because the new source guard flags them**, not proactively: `PortForwardingController`'s rules list (a nested sheet on the now-fully-themed Host editor) and `BackupUI`'s import preview. Settings and the Lock screen remain out of scope, as the brief scoped them.
  - **`FM_RUN_CONTRAST_TESTS` gained two checks** - one measured (all six field shapes resolve to one radius / border / fill per theme, the fill is distinguishable from *both* page surfaces, and field ink + muted both clear 4.5:1) and one source guard (no re-derived `fieldFillColor`/`styleSunkenField`/`0.08`-blend copy, no `borderType = .bezelBorder`). **Both were confirmed to catch a real regression, not just to pass**: reverting the field ink to the raw `chromeInkHex` reproduced solarized-dark at 4.20:1, a wrong field-card radius failed in all 12 themes, and a planted private `fieldFillColor` was reported by file:line.
  - **Verified** with real off-screen PNG renders of all six sheets, populated, across `helm-dark`/`helm-light`/`catppuccin-mocha`/`gruvbox-light`/`tokyo-night-dark`/`solarized-dark`, plus 21 live assertions driving the **real** handlers - save writing the right record for each of the six, validation refusing an empty required field, Delete firing, Cancel not saving, Esc/Return key equivalents present, the task editor's ⌘Return firing through a real `NSWindow.performKeyEquivalent`, and its natural-language date detection filling the due controls. Probe instrumentation was reverted before commit, per this file's "Verifying native UI bugs" convention. Three real defects the renders caught (the `backgroundColor` overpaint above, a too-tight lead-to-section gap, and a placeholder wrapping into two clipped half-lines in a narrow column) were fixed before shipping.
  - **Phase 7 closed the rollout** (see the next bullet). Settings and the Lock screen adopt `HelmField` in §6.4's map but were deliberately left alone here.
- **`fm/grandline-hosts-keys-form-redesign` gave the Host editor and the SSH Key editor a real visual pass against a captain-approved mockup (`data/grandline-hosts-keys-mockup/mockup.html` + `report.md`) and, along the way, finally moved `KeyEditorController` onto `HelmFormSheet` - it was the one editor sheet Phase 6 above never migrated, and had been carrying its own `NSGridView`, plain bezeled `NSTextField`/`NSTextView`s, and a second hand-rolled `ThemeManager` observer ever since.** Presentation only - every save/cancel/delete/generate/import/verify/validation behaviour in both files is unchanged.
  - **`HelmFormSheet.addSection(_:number:actions:)` gained an optional `number` param** - a small accent-tinted numbered chip (`"01"`, `"02"`, ...) preceding the kicker label, re-tinted with the theme's own accent via a new `sectionNumberChips` registry (parallel to `mutedLabels`, since a kicker takes `mutedInk` but this chip takes `accentHex`). Defaults to `nil`, so the other four editors' `addSection` calls are byte-for-byte unaffected. `HelmFormSheet.addInfoCard(symbol:text:)` is the second addition - an accent-washed icon-plus-wrapping-text card (the mockup's `.info-card`), replacing a plain `addCaption` for the Keychain-security notes in both editors; also its own re-tint registry (`infoCards`), same reasoning.
  - **The mockup's DEV/UAT/PROD environment picker binds onto the existing free-text `Host.group` field - it is not a new persisted field.** `HostEnvironmentPicker` (declared alongside `HostEditorController` in `HostEditorController.swift`) is a 3-pill row tinted `.info`/`.warn`/`.critical`; clicking a pill writes that title straight into `groupField`, and typing directly into `groupField` (still present, still free text, in the Organization section) re-syncs the picker's highlight via `controlTextDidChange` - matching any of the three case-insensitively highlights that pill, anything else (or empty) highlights none. Before inventing this, `Host.swift` and `HostStore` were checked for an existing environment-shaped field - there isn't one, `group`/`tags` are the closest concepts, and `group` is what the mockup's own sample data (`group: "DEV"`) already implied.
  - **Tags moved from a comma-separated `HelmTextField` to a real chip-flow input**, reusing `ChipFlowView`/`VocabularyChipView` (`DictationHistoryAndVocabularyViews.swift`) and the exact Enter-to-commit/trailing-comma-commits `NSTextFieldDelegate` pattern `ShiftTaskEditorController`'s own tag chips already established - not a third chip component.
  - **The mockup's "Test Connection" footer button has no backing capability anywhere in this app** (no connection-test code exists to call) and was deliberately left out of the Host editor's footer rather than invented - flagged in this task's own PR description rather than silently built.
  - **A fifth section, "Appearance" (icon/colour pickers), was kept even though the mockup only shows four** - `Host.iconSymbol`/`accentHex` are real, already-shipped fields with no equivalent anywhere in the mockup, and dropping them would have been a functionality regression, not a restyle.
  - **`KeyEditorController`'s hero header (icon tile + editable label, plus a real "Used by N hosts" subtitle in edit mode) is built from `addLead` + `addLeadHint`, not a new hero component** - `addLeadHint`'s own doc comment already covers exactly this "one wrapping line under the lead field" job. `usedByHostCount` is a real caller-computed value (`HostsController.presentKeyEditor` filters `hostStore.hosts` by `keyID`), passed in as an `Int` param; there is no "Added today" half of the mockup's subtitle, because `SSHKey` carries no creation timestamp - shown data is only ever real data, never fabricated to match a mockup.
  - **Two distinct copy actions survive on the Key editor, not one repurposed** - the public-key preview keeps its own pre-existing "Copy" button (copies the public key, unchanged from before this task), and a separate small icon-button copy action was added next to the new read-only fingerprint field (the mockup's own explicit ask) - conflating the two into one button would have silently changed what the original "Copy" action does.
  - **Verified via `swift build` only** (repeated clean `rm -rf .build && swift build` passes, zero new warnings) - per this task's own instruction, this app has no process isolation between a worktree's build and the captain's real running instance, so no build was launched.
- **`HelmPageToolbar` and `HelmResponsiveGrid` are the app's one page-toolbar strip and one wrapping card grid, the serif is now the app-wide page-title voice, and the rollout is finished (`fm/grandline-design-system-phase7`, Phase 7 - the polish phase - of the full-app UI audit; read §3.2's "Typography - no scale" and "Page toolbars" sections, §4.2, §4.6, §4.8, §4.10, §4.12, §6.2 and §6.4's Console/Review/Settings/Tools rows of `data/grandline-full-ui-audit/report.md` before touching any of it).** Five independent fixes, no new product behaviour. What to know:
  - **The page-title voice decision is settled, and it is enforced rather than documented.** The registered captain decision `grandline-full-ui-audit-decision-page-title-voice` went the way §6.2 recommended: **promote** `ShiftFont.serif` to the app-wide page-title voice at exactly one size (22), rather than retire it. So `HelmType.pageTitle(.serif)` is now the **only** caller of `ShiftFont.serif` anywhere in the app - `HelmContrastSelfTest.checkPageTitleVoice` greps `Sources/` and fails the build on a direct call, which is what stops a fifth size appearing (the audit measured four: 15 / 17 / 19 / 22 / 23). A hero title is for a page whose title carries **information** - a greeting, or the name of the record being viewed - never for restating the destination's own name, which the top bar already shows. Consequences worth knowing: Shift's section headers and `ShiftConflictController`'s headings moved to the sans `HelmType.sectionTitle()` (serif at 14/15 was one of those four sizes), and **the six editor sheets stay sans on purpose** - `HelmFormSheet` sets its heading at `sectionTitle()`, and `HelmTextField(.lead)` is an *input* the captain types into, not display type.
  - **Review's in-page hero title is gone** - it read literally "Review" under a top bar already reading "Review" (audit §4.6). Its lead line is the live PR count instead, seeded at construction rather than left blank (`render` only fills it in when the background fetch returns, and with no title above it an empty string left the header as a lone refresh glyph). Docs' equivalents - a "DevOps Playbook" toolbar label plus "Runbooks"/"Postmortems" headings each restating the active tab pill directly above them - went with the toolbar rework below. **Hosts needed no change: Phase 5 already removed its duplicate title**, so the brief's Hosts item was already done; its per-tab `HelmCard` header (e.g. "Hosts (2)") is a card header carrying a count, a different level of the hierarchy, and was deliberately left alone.
  - **`HelmPageToolbar` is the horizontal chrome strip a destination puts under the app top bar** - one height (44), one `chromeBackgroundHex` fill, one `chromeLineHex` hairline, one leading/trailing inset, a leading slot (a tab strip / sub-nav) and a trailing slot (that page's actions, with the clearance inequality that keeps a long tab strip truncating rather than running under them). Console (42pt), Tools (42pt, its own comment said it was a hand copy of Console's) and Docs (44pt) each built their own; Docs additionally stacked a **second** 40pt bar inside its Playbook tab, which is now gone - those controls moved into the one toolbar's trailing slot, shown per active tab (`DocsController.updateToolbarActions`, which also hides the Runbooks actions while the runbook editor owns the page).
  - **`HelmPageToolbar.iconButton` is the one toolbar-glyph recipe: a bordered icon square, i.e. `HelmButton(.secondary)`.** This is the fix for the audit's "two icon-button languages, 40pt apart" - the top bar renders bordered 34x34 squares while Console's toolbar, one bar below, rendered up to eleven chrome-less glyphs. Console's two **state-coloured** glyphs (record-red while logging, accent while Block View is showing) now set `HelmButton.tint` / `symbolName`, never `contentTintColor` / `image` - `HelmButton.restyle()`/`rebuildImage()` own those two properties and overwrite them on the next theme change. This is the seam Phase 2 said it was leaving for exactly this.
  - **A real, generalisable AppKit finding, measured not reasoned: Auto Layout constrains an `NSButton`'s *alignment rect*, not its frame, and `NSButton.alignmentRectInsets` is not zero** - `(top: 3, left: 0, bottom: 2.5, right: 0)` at `.regular`, `(2.5, 0, 2.5, 0)` at `.small`. A `HelmButton` paints its chrome in its own layer, which fills the **frame**, so a plain `heightAnchor == 28` renders a visibly **33.5pt** tall box: not square, and 5.5pt taller than the 28pt `TabChipView` beside it. Measured in a real window (28 -> 33.5, 34 -> 39.5, a fixed +5.5). `iconButton` subtracts the button's own insets - read from the button, never hardcoded - so the frame lands on exactly the shared side length. **This is also the mechanism behind this file's long-standing rail note that "every row resolves several points taller than its explicit heightAnchor constant, an unrelated `NSButtonCell` quirk"** - it is not a quirk, it is the alignment rect, and any future code that needs an `NSButton`'s *visible* box to be an exact size has to compensate the same way.
  - **`HelmResponsiveGrid` is `ToolsController.rebuildGrid`'s math, lifted out of it** - column count from the container's real width, and a partial last row padded with invisible spacers so `.fillEqually` divides by the same count and a lone leftover card never stretches. The audit called Tools' grid "the best card grid in the app", which is precisely why it should not have been a private copy: `DocsController.layoutDocGrid` had already hand-ported it (its own comment said so) and **Settings' theme grid had not** - a fixed `columnsPerRow = 4` of fixed 108pt cards, which is what left the audit's ragged 4/2/4/2 last row and never responded to window width. All three call one definition now. Settings also gained the `NSWindow.didResizeNotification` hook Tools already had (gated on `!view.isHidden` for the same measured reason - see the Tools-page resize regression note above) and its card's own minimum grew 108 -> 150, measured: at 108 the longest theme names do not fit beside the active checkmark, and a real render showed one card resolving to 130pt while its siblings sat at 107, its label's compression resistance beating `.fillEqually` (fixed with `.defaultLow` on that label). **Known remaining behaviour, not a defect:** at a very wide window a 6-theme group is one row with trailing empty slots, exactly as Tools' own grid behaves with a partial row - filling the row instead would stretch a theme card to ~250pt, so it was left matching the reference pattern.
  - **Tools' tab strip is hidden entirely with zero tabs open** (audit §4.8: a 76pt strip of dead chrome whose only content was a "+" that opens the picker already filling the page). `HelmPageToolbar.setCollapsed(_:)` owns both halves - `isHidden` **and** the height to 0, because an ordinary hidden `NSView`'s constraints still participate fully in layout (gotcha (11)) - and the component owns that height constraint so a page cannot end up with two required ones fighting. Clicking a card on the still-visible landing-grid picker opens a tab regardless, and the strip reappears with it.
  - **The rail's two flyout rows now say so.** "Hosts" and "Setup" are the only rows that pop a flyout instead of navigating, and nothing signalled it; each carries a small trailing `chevron.right` (`IconRailController.attachFlyoutIndicator`), tinted with that row's own resolved colour so it brightens to the accent along with the icon and label when the row is active. It sits vertically centred on the icon and pinned to the row's trailing edge, deliberately **not** overlapping the icon - see `attachBadge`'s own comment for the three live-rendered attempts that proved no corner-overlap amount clears every glyph's ink.
  - **`FM_RUN_CONTRAST_TESTS` gained three checks** - the toolbar recipe (one height / fill / hairline per theme, plus the glyph really being a bordered `.secondary` square of the shared side), the grid math (columns monotonic in width, rows filling the container exactly, every row padded to a full column count), and the page-title voice (both voices at 22, distinct faces, and the source guard above). **All four failure modes were confirmed to reproduce**, not just to pass: a `.quiet` glyph, the alignment-inset compensation reverted (reported the exact 33.5), the spacer padding removed, and a planted `ShiftFont.serif(19)` plus a 20pt `pageTitle` - each failed by name and line, then restored to PASS.
  - **Verified** with 75 real off-screen PNG renders (`bitmapImageRepForCachingDisplay`/`cacheDisplay`) of the **real** mounted `ConsoleController`, `ToolsController`, `DocsController` (all three tabs), `FleetController`, `ReviewController`, `ShiftController`, `SettingsController` and `IconRailController` across `helm-dark`/`helm-light`/`catppuccin-mocha`/`gruvbox-light`/`tokyo-night-dark`/`solarized-light`, with zero AutoLayout break warnings - plus real measurements rather than eyeballing: the glyph's frame in a real window, the three pages' toolbar geometry per theme, the theme grid re-flowing 3 -> 5 -> 6 -> 7 -> 9 columns across a real `NSWindow.setFrame` sweep with every card equal width, Tools' strip at 0 -> 1 -> 2 -> 0 tabs, and each rail row's chevron frame and tint. Probe instrumentation was reverted before commit, per this file's "Verifying native UI bugs" convention. **The full 7-phase rollout of `data/grandline-full-ui-audit/report.md` is now complete**; anything further is a new, separately-scoped task. (A follow-up **visual fidelity pass** against the audit's own prototype shipped as `fm/grandline-design-fidelity-fixes` - see the next bullet.)
- **`fm/grandline-design-fidelity-fixes` is the visual fidelity pass over the finished 7-phase rollout - the captain compared the live app against the audit's own interactive prototype (`data/grandline-full-ui-audit/prototype.html`, plus 15 paired screenshots in `data/grandline-design-fidelity-fixes/captain-screenshots/`) and found it did not match.** Nine fixes; the two that matter most were real bugs, not restyling. Read the prototype before changing any of this - it is more authoritative than any single screenshot because its real DOM/CSS can be inspected.
  - **The app window could not fill the screen, and the cause was a constraint - not the default frame.** Two independent faults, and either one alone still left black bars. (1) `AppDelegate` opened at a hardcoded 1220x720 and `center()`ed it; it now opens at `NSScreen.visibleFrame` (`AppDelegate.defaultWindowFrame`) with `setFrameAutosaveName` so the captain's own later resize wins, and **`contentViewController` is assigned *before* `setFrame`** - the other way round, AppKit re-derives the frame from the content's fitting size and silently undoes it (measured: 1512x950 -> 960x652, i.e. `contentMinSize` + the title bar). (2) **`ToolRowLayout`'s fixed-name-column constraint sat at `.defaultHigh + 1` (751), above `NSLayoutPriorityWindowSizeStayPut` (500) - so it could resize the whole window.** A window only holds its own size at priority 500; paired with the required `<= nameColumnMaxWidth`, that constraint capped the entire app at `520 / 0.42` plus the row/card/page insets = **1410pt wide**, on every page carrying these rows (Updates, Bootstrap, Automation, GitHub Sync, Vault). Measured on a real 1512x982 screen: the window refused to grow past 1410, `isZoomed` reported `true` there, and **genuine macOS full screen rendered 1410x949 centred with a black bar down each side** - which is exactly `01-live-window-not-fullscreen.png`. Now 499. **The general rule: no content constraint may exceed priority 500 unless you genuinely intend it to drive the window's size.** `FM_RUN_CONTRAST_TESTS` gained `checkRowDoesNotResizeWindow`, which asserts both the priority and that a real window carrying one of these rows actually holds a width past the old cap - confirmed to catch the regression (reverting to 751 reproduced the exact 751 constraint and a window shrinking to 1246pt).
  - **`SetupContainerController.swift` is new, and is the only real behaviour change in the pass** (the captain asked for it explicitly). `.updates`/`.bootstrap`/`.automation`/`.githubSync` are still four independent `RailDestination` cases and four independent controllers - the container only re-parents them under one `HelmSegmentedTabs` row so the captain can move between them without going back out to the rail's Setup flyout. `AppShellController` embeds `setup.view` in place of the four, and `show(.bootstrap)` etc. now route through `SetupTab(destination:)` + `select(tab:)`. The top bar says **"Setup"** for all four - the tab row below names the sub-page, matching the prototype and how Hosts already works.
  - **`ToolRowLayout`'s detail line used to render straight across the status column.** `textStack.setClippingResistancePriority(.defaultLow, ...)` is exactly the priority of a stack's own "I am at least as wide as my widest arranged subview" constraint, so with the required `<= nameColumnMaxWidth` winning, the stack was allowed to be narrower than its own content - and an `NSStackView` does not clip. The labels' `.byTruncatingTail` never fired because nothing had ever made their *frames* narrower than their text. Measured: Updates' `firstmate` row reached x=751 while its "Update Available" pill started at x=598, a real 153pt overlap (`02-live-updates-overlap-bug.png`). Fixed with a required `label.width <= textStack.width` on both labels, plus the full string on each label's tooltip (set in `applyTheme`, the one place every caller already calls after changing a row's text).
  - **Hosts is left-aligned, not centred.** Phase 5's capped column used `leading >= / trailing <= / centerX ==`, which floats the page in the middle of a wide window with a mirrored dead gutter either side. The `centerX` tie is gone (`leading ==` the page gutter, cap raised 940 -> 1120), matching the prototype and every sibling destination. (That 1120pt cap is gone too as of `fm/grandline-visual-polish-round2` - it still left a large dead gutter on a laptop-width window, and Hosts is now gutter-to-gutter like every other card-bearing page.) Each host row's kicker is its own role now - `HostsController.roleKicker(for:)` returns the host's first tag, else its group, else "SSH" - instead of "SSH" four times down the list; the accent bar was already the captain's own per-host `accentHex`, so the two together are the prototype's PREPROD / PROD / CI rows.
  - **Overview** matches the prototype's differentiation rather than reading as one uniform slab: the answer banner is a `HelmAccentRow` (accent bar, round badge, "ALL CLEAR"/"NEEDS YOU" kicker) instead of a hand-rolled tinted box with a text glyph; the stat tiles that carry a signal are tinted (`ready to merge` accent, `done today` good, watcher by its own health - the rest stay ink, because a colour with nothing to say is noise); "In flight" is a plain section heading (round glyph + title + count chip) rather than a `HelmCard`, since its rows are already cards; and Refresh is a labelled `HelmButton(.quiet)` at the page's trailing edge.
  - **Console's toolbar labels its named features** - Find, Compose, Claude usage, Blocks - via the new `HelmPageToolbar.labeledButton` (same bordered `.secondary` chrome and same alignment-inset height compensation as `iconButton`). Zoom in/out, theme and log stay icon squares: they have no prototype counterpart and labelling five more controls would leave a long tab strip nowhere to go. `updateComposeControls`/`updateUtilizationControls` no longer set `contentTintColor` - a `HelmButton` owns that (Phase 2), and it was only ever a no-op while those controls were image-only.
  - **Docs cards say something.** `DocsRunbookMetadata` (`DocsRunbookData.swift`) derives "Kubernetes · 3 steps" / "Root cause: …" from the document's **own markdown** - no new field and nothing written to disk: steps are the command lines inside fenced blocks (the same lines `native/Scripts/sre_kubectl_mcp.py`'s `_extract_command_lines` counts, so the card and SRE Lead can never disagree), the category is the dominant leading executable across them, and a postmortem's is the first sentence of its own `## Root Cause`. "Updated N ago" is the fallback and stays on the card's tooltip either way. Covered in `DocsRunbookDataSelfTest` (confirmed to catch a regression).
  - **A real pre-existing clipping bug on those same cards, found in a render:** "Debugging High CPU Usage" displayed as a bare "Debugging High", no ellipsis. Two causes, both worth knowing. The delete glyph was a default-size `HelmButton`, which carries a regular button's horizontal padding even with an empty title - measured **87pt** on a 265pt card, squeezing the title column to 104pt; it now has an explicit `docCardDeleteButtonSide` box like a toolbar icon. And `preferredMaxLayoutWidth` was an **over-estimate** of the real column, which is the dangerous direction: AppKit computes a one-line `intrinsicContentSize` at the estimate, lays the label out one line tall, and the text then wraps to two lines *inside* that one-line frame and draws the second outside its own bounds. The formula now subtracts the delete column and the gap in front of it.
  - **DevOps Commands** keeps its Categories overview (name + count, selected highlighted) permanently visible above the selected category's command list, instead of the drill-down that replaced the whole column with a "‹ Kubernetes" back row - so Favorites and Recently used never disappear either, and the back row is gone because there is nowhere to go back from (clicking the open category closes it). The action row has a hierarchy: primary "Send to Terminal", secondary Copy and "Add to Runbook", then a spacer, then quiet Edit / Duplicate / Favorite / Explain. Its two-pane `columns` stack also needed `distribution = .fill` (gotcha (10) again) - at `.gravityAreas` the detail card stopped at ~60% of the page.
  - **Deliberately NOT built: the prototype's "Compare with what ships today" toggle** on Hosts and Updates. That is the prototype's own audit-annotation device (its `ba()` builder), the same category as the "Change:"/"Proposal:" captions the brief says to ignore - it renders the *old* design for comparison and has no place in the shipped app.
  - **Verified** with real off-screen PNG renders of the real mounted `HostsController` (all three tabs), `FleetController`, `SetupContainerController` (all four tabs), `DocsController`, `CommandLibraryPageView` and `ConsoleController` across `helm-dark`/`helm-light`/`catppuccin-mocha`/`gruvbox-light`/`tokyo-night-dark`, plus **27 live assertions driving the real handlers** (Hosts tab switching, the pinned and a saved host's Connect, Add Host; all four Setup tabs both via `select(tab:)` and through the tab control's own gesture target/action, with each page's own actions still present; the command library's category/command row clicks, Copy onto the real pasteboard, Send to Terminal, and the favourite toggle; Overview's stat-tile tints and its ready-to-merge tile firing `onNavigateToReview`) and a real launch of the real app measuring the window in normal and genuine full-screen mode. Probe instrumentation was reverted before commit, per this file's "Verifying native UI bugs" convention.
- **`fm/grandline-visual-polish-round2` is the second round of live-use visual fixes on top of the finished audit rollout (captain screenshots in `data/grandline-visual-polish-round2/captain-screenshots/`).** Five defects, one of which was two pages reporting the same root cause. Read `ToolRowLayout.nameColumnMinWidth` and `statusColumnTrailingReserve`'s own doc comments before touching a checklist row.
  - **`ToolRowLayout`'s status column is now measured from the row's *trailing* edge, and that one change is items 4 and 5 both.** §5.4 had made it a fixed 42%-of-the-row name column clamped to [200, 520], which pinned the pill (its actual goal, and it worked) but pinned it *at 42% from the leading edge*. Two live consequences, measured on the real pages before the fix: GitHub Sync's rows all carry short details ("In sync with kunchenguid/<repo>"), so every pill sat with **729.5pt** of dead row between it and the right-anchored chevron ("let us have the status to the right side"), and Updates' real `firstmate` row carries a detail longer than the column, so it truncated **6.0pt** short of the pill with ~670pt of unused row to its right ("the context and the upgrade available is conflicting... it's blocking the context"). Now: `statusColumn.trailing <= chevron.leading - statusColumnTrailingReserve` (160, sized from the real button widths - "Check" 59, "Check" + "Update" 131, "Sync now" 77, GitHub Sync's in-sync rows 0 because a hidden arranged subview leaves an `NSStackView`'s layout entirely - plus the row's own 24pt of inter-column spacing). Measured after: **174.0pt** trailing inset on all 13 real Updates rows and all 8 real GitHub Sync rows, i.e. **0.0pt** spread, with the `firstmate` detail line now 327pt clear of the pill. The 42% multiplier and the `nameColumnMaxWidth` cap are gone; `nameColumnMinWidth` survives as a 499-priority floor only.
  - **What that costs, on purpose:** a row whose action column is genuinely wider than the reserve (Updates' rare `.notInstalled` row, "Check" + "Install in Bootstrap ->" at 208pt, and Vault's two-button rows) shifts left together to its own constant inset. Reserving for *those* would put every ordinary row's pill 250pt from the row's end, which is re-creating the dead gap the reserve exists to close. The row also gained a real 16pt `statusColumnLeadingGap` spacer, because with the column right-anchored a long detail on a narrow window collapses the text-to-pill gap back to the stack's own 8pt spacing (measured at 6pt of visible gap on a 1026pt row).
  - **Two mechanisms this needed that are worth knowing.** (a) A bare `NSView()` spacer has no intrinsic content size, so `setContentHuggingPriority` on it is a **no-op** - see gotcha (12), which this generalises. Holding a spacer collapsed needs a real `width == 0` constraint at 499 (above `textStack`'s 250 stack-level hugging, below `NSLayoutPriorityWindowSizeStayPut`). The first attempt used content hugging and rendered byte-identically to the bug. (b) Removing the required `textStack.width <= 520` cap handed the row's minimum width to the *labels*: an `NSTextField` defaults to 750 horizontal compression resistance, above stay-put, so Updates' real `firstmate` string became a floor - a window asked for 1064pt came back 1103, with the row at 1055 inside a 1016pt container. Both labels are now `.defaultLow`, which is what lets `.byTruncatingTail` fire. `FM_RUN_CONTRAST_TESTS`' `checkStatusColumnAligned` was rewritten to assert what the new shape actually guarantees (constant pill **trailing** inset - the pills are right-aligned now and their own widths differ legitimately, so `minX` would report that as a failure - plus "is it actually on the right side" and a hard 12pt text-to-pill floor), and `checkRowDoesNotResizeWindow` gained the long-detail floor case. **All five failure modes were confirmed to reproduce, not just to pass:** the pre-fix leading-edge column (131pt trailing spread), a reserve sized for the widest action set in the app (pill 914pt from a 1400pt row's end), the leading gap zeroed, and the label compression resistance left at the default (window grew to exactly 1055pt).
  - **The SRE Lead pane's "large black empty area" was the transcript painting itself in the terminal's token, not a broken separator.** The brief suspected the accent separator did not run the pane's full height, and said not to trust the two prior fixes that claim to have fixed that. Re-derived independently, and **the separator is genuinely fine**: real pixel sampling down a real off-screen render of the real mounted pane found `accentHex` at every y, and the geometry probe read 3.0x616.0 against a 616pt pane - 100.0% - both before *and* after this task's changes. The actual defect: `fm/grandline-sre-lead-polish` moved `sreLeadPane`/`sreLeadEmptyStateView` onto `chromeBackgroundHex` and missed `SRELeadChatView`, which is what fills the pane once a tab has a chat, so a started-but-unasked pane rendered in `backgroundHex` - the *terminal's* token - and read as a continuation of the terminal beside it. Measured before: `chatFill #05090E` vs `paneFill #111820` in helm-dark, and mismatched in every theme where those two tokens differ (they are identical in `gruvbox-light`/`tokyo-night-dark`/`tokyo-night-light`, so no fill change can be what proves this - compare the resolved colours per theme). The pane's input field also had no fill of its own, so its *cell* painted the system `.textBackgroundColor` over the layer - AGENTS.md's documented `NSTextField` overpaint trap - and now goes through `HelmField.makeSunkenTextField`/`applySunken`, with a new 1pt divider above the input row since the transcript and the row share one surface.
  - **The SRE Lead toolbar control is a `HelmButton` now, and `SRELeadStatusPill` no longer exists** (the file is `SRELeadPhase.swift`, holding just the phase enum plus its label/glyph/tint). It was a bespoke dot-plus-label `NSView` that Phase 7 never migrated, even though `HelmPageToolbar.labeledButton`'s own doc comment names "SRE Lead" as one of the four controls the prototype shows that way - so the toolbar shipped three labelled icon buttons and, first in the same row, a grey dot at 90x24 next to Find's 63x28. Now 89.5x28, same recipe, same baseline. State moved from the dot to `HelmButton.tint` **plus the glyph**: `.notStarted` is deliberately untinted (that is the state the captain's proposed screenshot shows, and tinting it even `.neutral` would make the control's own name quieter than its siblings'), and `.ready` is `shield.fill` rather than relying on hue, because `HelmContrast.legibleTintedText` blends a tint toward the theme's ink until it clears 4.5:1 and gruvbox-light's corrected green sat close to plain ink in a real render. The whole shield family was confirmed to resolve before use - `NSImage(systemSymbolName:)` returns nil silently, and this app has shipped an invisible icon that way before.
  - **Hosts has no content-width cap at all now.** 1120pt still left 368pt empty on a 1512pt window and 756pt on 1900pt; it is `leading == +pageGutter` / `trailing == -pageGutter` like `FleetController`, `ReviewController`, `UpdatesController`, `GitHubSyncController` and `VaultController`, all of which were already uncapped. The old comment's worry ("a very wide window still doesn't stretch a host row's two short strings") was already handled a level down - a host row is a `HelmAccentRow` whose Connect / `...` controls sit in its own right-anchored `trailingAccessory`, so extra width lands *between* the strings and the actions. Measured after: 24pt right gap at 1200 / 1512 / 1900.
  - **Verified** with real off-screen PNG renders and real geometry, before *and* after, from a genuine HEAD baseline (the working tree was stashed, a before-probe built against `main`, then restored) rather than from reasoning about the diff: the real mounted `UpdatesController`, `GitHubSyncController`, `VaultController`, `BootstrapController`, `AutomationController`, `HostsController` and a real multi-tab `ConsoleController` with a real per-tab SRE Lead session driven through the existing fake-`claude` seam (`SRELead.claudePathOverrideForTests`). Row geometry swept 1064 / 1400 / 1512pt and six palettes. Probe instrumentation was reverted before commit, per this file's "Verifying native UI bugs" convention. No regression across `FM_RUN_SRE_LEAD_PER_TAB_TESTS`, `FM_RUN_SRE_LEAD_BRIDGE_TESTS`, `FM_RUN_SRE_LEAD_MARKDOWN_TESTS`, `FM_RUN_SRE_LEAD_POSTMORTEM_TESTS`, `FM_RUN_NOTIFICATION_CENTER_SRE_LEAD_TESTS`, `FM_RUN_CONTRAST_TESTS` or the other 13 suites run.

- **`HelmInput.swift` is the app's input *mechanism* layer - `HelmFocusSensing`, `HelmSelection`, `HelmInputSurface` - and a raw `NSTextField()`/`NSSearchField()` is now a self-test failure (`fm/grandline-daylight-migration-phase0`, Phase 0 of the 7-phase Daylight UI migration; the spec is `data/grandline-ui-modernization-review/daylight-ui-design.md` §6.9/§8 and the audit behind it `ui-report.md` §3-§5 - read both before touching any of it).** Phase 0 is the migration's mechanism-fix slice and shipped ahead of any restyle; **Phase 1 (the `daylight` theme's tokens) was deliberately not started here and has since shipped - see the next bullet** - the focus recipe below paints the *active* theme's accent so the app stays coherent today and Phase 1 re-tokenized one file rather than every call site. Five things to know:
  - **Focus is keyed to the window's first responder, never to `textDidBeginEditing` (defect D1).** That notification is documented as firing when the user begins *changing* the text, so all three composer surfaces lit their glow on the first keystroke - a captain clicking into Compose saw nothing and concluded the click had missed. `HelmComposerCard.senseFocus(on:)` is the one call the composers make now (`setFocused` is private); every well-bearing component (`HelmTextField`, `HelmSecureTextField`, `HelmTextView`, `HelmSearchField`) registers itself.
  - **A real, measured AppKit finding that this fix initially got wrong, and the reason `HelmFocusSensing.isFocused` tests two things.** For an `NSTextField` the window's first responder is never the field - AppKit installs the window's shared *field editor* (`NSTextView`, `isFieldEditor == true`) and points its `delegate` at the field. But at the instant the `firstResponder` KVO notification fires, that `delegate` is **still nil**, while `field.currentEditor()` already returns the editor; the delegate is set by the time `makeFirstResponder` returns. A delegate-only predicate therefore reads the transition as "focus left" and leaves every text field in the app dark - which is exactly what shipped in this task's first draft and what `InputSurfaceSelfTest` caught (6 named failures), not a code read. `currentEditor()` alone is not sufficient either: it reads stale-true for one more notification after focus leaves, which the `isFieldEditor` guard rejects. KVO on `NSWindow.firstResponder` is undocumented but was measured to fire on every transition; a miss degrades to "no focus ring", never to anything incorrect, and `refresh()` stays callable.
  - **Themed selection (D4) has to be re-applied per editing session, not set once.** The field editor is one shared object across every field in a window (measured: the same instance served two different fields) and AppKit resets its `selectedTextAttributes` back to the system value on each new session - so a one-time call paints the first field and leaves the second system-blue. `HelmSelection.applyToLiveFieldEditors()` therefore runs from `HelmFocusSensing.refresh()`, which is what makes it cover *every* field in the app - including one nothing has migrated yet - with no per-site work. Owned `NSTextView`s (`HelmTextView`, the composers) get `HelmSelection.apply(to:)` from their own `applyTheme`.
  - **The glow needs an un-clipped host, so `HelmInputSurface.apply` takes two views.** A sunken well must clip (`masksToBounds`, or its fill ignores the corner radius) and a clipped layer casts no shadow outside its bounds, so a bare `HelmTextField` gets the thicker accent border only, while a component owning a wrapper (`HelmTextView`, `HelmSearchField`, `HelmComposerCard`) passes it as `shadowHost` and gets the glow too - the two-layer arrangement `HelmComposerCard` documented first, with `layout()` resyncing `shadowPath`. `HelmField.hairlineBorderWidth` exists because `applySunken` only *recolours*: without restoring the width explicitly, a well that had been focused once kept the thicker border forever.
  - **`checkNoRawTextInputs` (in `FM_RUN_CONTRAST_TESTS`) is the item that stops this review being needed a third time.** Buttons got a source guard in Phase 2 and stock bezels stayed at ~zero; inputs got the component in Phase 6 and no guard, and had drifted to **27 bare `NSTextField()` sites across 16 files plus 2 `NSSearchField()`s** by the time Daylight's audit swept the tree - every one either built after Phase 6 or outside its "six editor sheets" scope (search, filter, quick-add, inline parameter and settings fields). All of them are migrated onto `HelmTextField`/`HelmTextView`/the new `HelmSearchField`; the guard bans the bare *input* initializers only (`NSTextField(labelWithString:)`/`(wrappingLabelWithString:)` are label initializers and stay), exempts `HelmForm.swift` (where `HelmSearchField`'s one chromeless editor lives inside a well the component paints), and allows exactly one documented site: `TabChipView`'s inline-rename field, the audit's own bespoke one-off (`ui-report.md` §3.1 row 10, not part of row 7's migration list) and already the single exception in `checkNoStockBezels` for the same control. **Confirmed to catch a reintroduced raw field by file:line.**
  - **`HelmTextField.Style.prominent` / `HelmSearchField.Size.prominent` (40pt, 15pt text) exist for the one shape where an input *is* the surface** - the ⌘K palette's query line and ⌥Space quick capture, both a small panel whose entire content is one field. Not a fourth input language: same well, one step up. `ShiftQuickCapture`'s panel grew 64 -> 80pt to match, rather than leaving a fixed `contentRect` fighting the constraints.
  - **Health's own three defects are fixed with it** (D3/D5/D6): its private pill - a re-implementation painting the **raw** tint hue as its own label, the §5.7 defect the shared `ToolRowLayout.pill` had already fixed and which rode in when the card was moved verbatim out of `SettingsController` - is gone in favour of the shared component; its raw `.systemFont(ofSize:)` sizes are `HelmType` roles, which also restores GL-32's chrome-text-scale setting on that page; its 360pt `preferredMaxLayoutWidth` cap (the audit's screenshot-4 "text column adrift in dead space") is derived from the card's real width via `HealthCardView.layoutDidChange()`, called from `HealthController.viewDidLayout`; and the destination name is stated **once** - the page's own subtitle is deleted and the card header names what the card lists ("Background services") rather than repeating "Health" under a top bar already saying it.
  - **Verified by `swift build` (clean debug and release, zero warnings in this app's sources), the release binary carrying no `FM_RUN_*` strings, and all 65 runnable suites - deliberately without launching the app**, per the README's worktree rule. `FM_RUN_INPUT_SURFACE_TESTS` is window-backed (focus has no meaning without a window) so it sits in `run-all-tests.sh`'s `NEEDS_SESSION` list, and its own focus check never types a character - that is the whole point, since the pre-Phase-0 behaviour passes an "is the border thicker after typing" check. **Four injected regressions each reproduced by name**: the delegate-only focus predicate (6 failures), Health's private raw-hue pill (worst ratio 1.00 - the defect's signature, since the label and its wash are then the same colour with only an alpha between them), a reintroduced raw `NSTextField()`, and selection applied once instead of per focus change.

- **Colour contrast is now enforced by a self-test, not by convention (`fm/grandline-design-audit-phase0`, Phase 0 of the full-app UI audit at `data/grandline-full-ui-audit/report.md` - read §5 there before touching any of this).** `FM_RUN_CONTRAST_TESTS=1 .build/debug/GrandLine` sweeps every `HelmTheme.allThemes` entry (12 when this shipped, 13 since Daylight) x every tint hue and fails the build's own check if a pill, an icon tile or `HelmTheme.mutedInk` drops below its floor - run it after adding a theme, a `HelmTint` case, or any new tinted component. Phase 2 added two more checks to the same file (every `HelmButton` variant's label against its own fill, and a source guard that fails on any reintroduced stock `bezelStyle`); **both halves were confirmed to catch a real regression, not just to pass** - reverting `.destructive` to the raw hue as its own label reproduced §5.7's exact failure shape (2.71:1 in solarized-dark), and reintroducing one `bezelStyle` line was reported by file:line. Six things it locks down:
  - **`HelmContrast` (`HelmUIComponents.swift`) holds the one rule worth remembering: a `HelmTint` hue is safe as a *fill* or a *bar*, and is NOT automatically safe as *text*.** `ToolRowLayout.pill` used to set the label and the 15% wash to the same hue, which measured below 4.5:1 in **44 of 72** real theme/hue pairs (worst 1.93:1, Rosé Pine Dawn amber) - and it is the app's one shared pill, so that covered nearly every status indicator. `HelmContrast.tintedSurface` keeps the hue for the wash and bisects the label toward the theme's own `chromeInkHex` only as far as the floor needs, stepping the wash fainter (0.15 -> 0.04) when the label alone cannot get there - the same technique as the vendored `Dimming.contrastFixBlendFraction`, with a coarse bracketing scan first because contrast against a fixed fill is V-shaped, not monotonic, in the blend fraction. Its guarantee holds against *both* surfaces a chip can land on (`chromeBackgroundHex` and `backgroundHex`), since the shared pill cannot know which. **Any new component that puts a tint hue on a wash of itself must route through it** - `ToolRowLayout.pill`, `IconTileView.applyTheme` (3:1 icon floor, not 4.5) and `SRELeadChatView.sectionLabel` all do; `NotificationRowView` sidesteps it by colouring its kicker `mutedInk`, never the tint.
  - **`HelmTheme.mutedInk` is no longer a flat 0.7.** That constant was only ever measured against the original 8 palettes and genuinely fails five of the ten sourced-family themes (solarized-dark 3.14, catppuccin-latte 3.47, tokyo-night-light 3.75, rose-pine-dawn 4.04, gruvbox-light 4.37). It now starts at `baseMutedAlpha` (0.7, unchanged for the seven themes that clear it) and bisects *up* per theme only where needed - raising it globally would have washed out helm-dark, which measures 8.36. Cached per theme id; `HelmTheme.mutedAlpha(for:)` exposes the resolved value.
  - **No system semantic greys for text.** `.tertiaryLabelColor` fails 4.5:1 in **every** theme (as low as 1.83:1) and `.secondaryLabelColor` fails in every light one; forcing `root.appearance` only picks the right *side* of light/dark, it cannot make a fixed system grey theme-aware. All 33 such sites across 10 files are gone. `MutedInkLabels` (`HelmUIComponents.swift`) is the registry for a window whose theme observer has no other per-label repaint path (it tints on `add`, so a label is correct before the first theme change); pages that already had a registry (`SettingsController.subtitleViews` via its new `mutedLabel(_:)`, `BootstrapController.dynamicLabels`) use theirs. The self-test greps `Sources/` and fails if either token comes back.
  - **Selected-row rendering for the Hosts / Keys / Snippets lists is theme-derived, not the system accent.** `table.style = .sourceList` + `selectionHighlightStyle = .regular` hands selection to AppKit's private `NSTableRowSidebarSelectionView`, which draws from the **system accent**, not `HelmTheme` - so a selected row was macOS blue on every palette, and `.appearance` cannot fix it because the wrong thing being resolved is the accent, not light-vs-dark. Phase 0 fixed that with `selectionHighlightStyle = .none` plus a `HelmTableRowView` that painted a wash of the theme's own accent *behind* the row. **Phase 5 moved it onto the row itself and deleted that class**: those lists are `HelmAccentRow` cards now, and a card is opaque, so a wash painted behind it is invisible - the same accent-wash + accent-stroke recipe lives on `HelmAccentRow.isRowSelected` (`selectionWash` / `selectionBorderAlpha`). Those three lists were `HelmTableRowView`'s only callers, so it is gone rather than left as dead code; `HelmUIComponents.swift` keeps a note where it was. The tables are also `.fullWidth` rather than `.sourceList` now, so the private selection material is never installed at all. **Consequence to remember, unchanged: those lists' cell views carry `HelmTheme`-derived colours that do not re-derive themselves, so each list's theme observer calls `table.reloadData()`** - a new theme-coloured cell view needs that or it goes stale. Verified live across helm-dark/gruvbox-light/catppuccin-mocha, by measuring the selected card's resolved fill and border against the theme accent *and* against `controlAccentColor`/`selectedContentBackgroundColor` (they must not match).
- **Two smaller live-found defects fixed in the same pass, both worth knowing.** (1) `ShiftEmptyStateView` (`ShiftTypography.swift` - now `HelmEmptyState`, see the Phase 4 bullet) collapses a long single-line string to a few characters per line and then truncates - its label sits in a centre-aligned stack whose leading/trailing constraints are *inequalities*, so nothing obliges Auto Layout to give it a width. Every pre-existing caller happened to pass short or explicitly `\n`-broken copy, which hid it; it now hands the label the real available width in `layout()`. (2) `NSImage(systemSymbolName: "anchor", ...)` returns **nil** on macOS - it is not an SF Symbol - so the Hosts list's pinned Firstmate row rendered with no icon at all since it shipped (visible in the audit's own `helm-dark-hosts.png`). It uses `sailboat` now, the glyph this app already uses for itself. Confirm a symbol actually resolves before shipping it; a nil image fails silently.
- **Historical note on the bullet above:** `mutedInk` shipped as a flat 0.7 in fixes4 Fix 8 after several destinations had each picked their own 0.4-0.65 alpha ad hoc and gone near-invisible in the light palettes. That flat constant is what `fm/grandline-design-audit-phase0` replaced; the "route new muted text through `mutedInk` rather than picking an alpha yourself" instruction it established still stands, and is now enforced by `FM_RUN_CONTRAST_TESTS`. The related rule about forcing a view's `.appearance` to match the theme mode inside its `ThemeManager.shared.observe` callback also still stands for any *remaining* system-semantic colour (`.windowBackgroundColor`, `.labelColor`, control chrome) - it is just no longer load-bearing for muted text, which is now theme-derived outright.
- **Toast.swift is the one save-confirmation pattern (fixes4 Fix 5).** `Toast.show(in:message:)` drops a small auto-dismissing pill at the top of any view. Host saves show it on `AppShellController.view` (not the host editor's own view, since that window closes immediately on Save); key saves show it directly on `HostsController.view` (the Keys tab stays on screen, and its sheet-presented editor closes on top of it).
- **`HelmTheme.swift` holds 12 palettes as concrete sRGB hex**: `helm-dark`/`helm-light`, hand-pinned originals, plus 10 more from cockpit-theme-overhaul (see the dedicated bullet below). **`ThemeManager.swift` is the single source of truth for which theme is active**, persisted by `HelmTheme.id` (migrates a pre-nav-redesign "fm.themeMode" dark/light pref once) - `ConsoleController` and every other theme-aware window/view (`HostsController`, `IconRailController`, `TopBarController`, `SettingsController`, `ReviewController`, `FleetController`, and every sheet editor) call `ThemeManager.shared.observe { ... }` rather than tracking their own copy - see the checklist at the top of `ThemeManager.swift` and `NSWindow.followHelmTheme()` (for a window's own title-bar chrome, which has no view to hook) for the full convention this task established after finding and fixing the same class of bug three separate times. `observe` returns a discardable `ThemeObservation` token (cockpit-native-host-pages) - every one of those call sites is an app-lifetime singleton and can ignore it, but `ConsoleController` keeps its token and passes it to `ThemeManager.shared.unobserve` inside `shutdown()`, since Fix 1 made it the first view controller in this app that can be deallocated mid-session (a deleted host's dedicated page) - skipping that would leak a dead closure into `ThemeManager.observers` on every delete. A window/view using `NSVisualEffectView` (or plain semantic system colors) needs its `appearance` forced to `.darkAqua`/`.aqua` in that observer for its colors to resolve against the Helm mode instead of macOS's own light/dark setting - `SettingsController` needed this added when it moved from its own floating window into the shared, always-themed body area (nav-redesign task). `ThemeMenu.swift` builds the shared DARK/LIGHT-grouped, swatch + checkmark `NSMenu` used by both the topbar's theme button and Settings' Appearance row.
- **`fm/cockpit-theme-overhaul` replaced the 6 formula-generated palettes (Midnight/Graphite/Nocturne/Paper/Frost/Linen) with 10 real, independently-sourced themes across 5 families, each contributing a light+dark pair: Solarized, Catppuccin, Gruvbox, Tokyo Night, Rosé Pine** (`solarized-dark`/`-light`, `catppuccin-mocha`/`-latte`, `gruvbox-dark`/`-light`, `tokyo-night-dark`/`-light`, `rose-pine-main`/`-dawn`). Every value is either lifted verbatim from that family's own canonical repo or a deliberate, documented deviation (inline code comments on each theme cover the specific hex and why) - see `data/cockpit-theme-research/report.md` for the full source URLs, per-family contrast tables, and the reasoning behind every deviation, rather than re-deriving it from the code comments alone. `HelmTheme.pairId` names each theme's light/dark counterpart within its own family; `ThemeManager.toggle()` (the quick dark/light flip, ⌘⌥T) looks that up and flips within the family instead of always landing on `helm-dark`/`helm-light` (those two still pair with each other, unchanged). The Settings Appearance grid (`SettingsController.rebuildAppearanceGrid`) wraps theme cards into fixed-width chunks (`Array.chunked(into:)`) rather than one ever-widening row per mode, so it doesn't need updating again the next time a theme family is added. **`fm/cockpit-fix-docs-audit` fixed the Appearance card's subtitle, which a QA audit (`data/cockpit-audit-docs-updates/report.md`) caught still hardcoded at "8 Helm themes" from before this task added the 10 family themes (12 total)** - it now reads `\(HelmTheme.allThemes.count) Helm themes, light and dark` so it can't drift out of sync again the next time a theme is added.
- **`fm/grand-line-legacy-terminal-canvas-chrome-match` matched every legacy (pre-Daylight) palette's `backgroundHex` (the terminal canvas token, `// --term-bg`) to that same palette's own `chromeBackgroundHex` (the general "surface" token), so the terminal pane is now pixel-identical to the surrounding app chrome in all 12 legacy palettes - closing a captain-reported visible seam.** Scout report: `data/grand-line-terminal-pane-theme-match-scout/report.md`. This is a **structural** change to a fact several other files' comments still describe as "three of the twelve" - `HelmDesignSystem.swift`, `ConsoleCardChrome.swift`, `HelmForm.swift` and `HelmContrastSelfTest.swift` all say `chromeBackgroundHex == backgroundHex` held only for `gruvbox-light`/`tokyo-night-dark`/`tokyo-night-light` before this task; it now holds for **all twelve** legacy palettes (those three were already equal and were left untouched). Those comments were deliberately not rewritten - they still correctly explain *why* the border/fill mechanisms they describe exist (the border carries real load when chrome and page share one token), and that reasoning only got MORE broadly applicable, not wrong. **`daylight`/`dusk`/`HelmTerminalCard` in `HelmDaylight.swift` are deliberately untouched** - their real, captain-approved dark-terminal-card design (K2, §6.13) is a different, larger, intentional visual distinction and stays exactly as it was.
  - **The one non-obvious trap this uncovered, worth remembering before touching any theme's `backgroundHex`/`foregroundHex` pair again: a theme's default terminal text colour is sometimes tuned specifically against the OLD `backgroundHex` value, not against `chromeBackgroundHex` - moving the background can silently drop that pairing below the WCAG floor.** `FM_RUN_CONTRAST_TESTS`' text-selection check caught exactly this for `solarized-dark` (foreground `839496`/Solarized `base0`, tuned to 4.75:1 against the old `002b36`/`base03`, only 4.11:1 against the new `073642`/`base02`) and `solarized-light` (foreground `586e75`/`base01`, tuned to 4.99:1 against the old `fdf6e3`/`base3`, only 4.39:1 against the new `eee8d5`/`base2`) - the other 7 changed legacy palettes needed no correction. Fixed by moving each theme's `foregroundHex` one step further along Solarized's own monotone ramp (`base1`/`base03` respectively) - not a hand-mixed colour - which happens to land exactly on that theme's own `chromeInkHex` in both cases (not a coincidence: once a terminal's background literally equals the chrome's background, the terminal's own default text matching the chrome's own ink token is the natural, zero-hue-drift consequence). **Always re-run `FM_RUN_CONTRAST_TESTS` after touching any theme's `backgroundHex`/`chromeBackgroundHex` and read every `FAIL` line in the full log, not just the first one** - it is the one self-test that actually measures foreground-vs-background legibility per theme, and this class of regression produces no compile error and no other test failure.
  - **A second downstream break, in a totally different subsystem: `HerdrThemeSyncSelfTest.swift` had a "spot-check" (`panel_bg and sidebar_bg should be distinct tokens`) hardcoding the assumption that `HerdrThemeColors.derive(from:)`'s `panelBg` (`backgroundHex`) and `sidebarBg` (`chromeBackgroundHex`) must differ for `.dark`/`.light`.** They now correctly resolve to the same value for those two (and every other legacy theme) - `HerdrThemeSync.swift`'s own mapping comment already frames these as "Grand Line's own established 'content vs. chrome' pair", so a herdr panel that now shows one flat colour instead of two is herdr's sync **faithfully mirroring** what Grand Line itself displays, not a regression. Fixed by re-pointing that spot-check at a cross-theme comparison (`.dark`'s `panelBg` vs `.light`'s) instead, which proves the derivation is genuinely theme-sensitive without assuming panel/sidebar must differ within one theme - `daylight`/`dusk` still genuinely differ (their `paper`/`card` tokens are a separate, untouched distinction), but this test file never exercises those two ids.
  - **A third, narrower break in `CodePreviewSelfTest.swift`: a hardcoded "already-legible, must pass through the `legibleOn` correction uncorrected" example used `helm-dark`'s ANSI slot 8** (`747c86`, historically tuned to 4.68:1 against the old, darker `backgroundHex`) - it now measures 4.23:1 against the new, lighter one and correctly receives a small, working auto-correction (`#79818B`, 4.53:1). The self-test's *intent* (prove the correction mechanism is a no-op where nothing needs correcting) is still true and still worth asserting - just needed a different, still-genuinely-uncorrected example theme (`helm-light`'s own slot 8, `4e5661`, still 7.34:1 with no documented tuning history of its own).
  - **How this was verified visually without ever using `screencapture` or any physical-display interaction: this sandbox's display is NOT isolated from the captain's real desktop** (confirmed the hard way - a test `screencapture -x` call captured the captain's actual live Slack window with real private conversation content, immediately deleted). The safe, correct technique - and the one every prior theme/rendering verification in this file's history already used - is a temporary, `#if FM_SELFTESTS`-gated probe file (reverted before commit, never left in the diff) that builds a real chrome-panel-next-to-real-`CockpitTerminalView` composite in a window positioned far outside every screen's bounds (`x: -20_000`, never `activate`/`makeKeyAndOrderFront`), `cacheDisplay`s it, and either samples pixel `NSColor` components directly (remembering the pixel-vs-point backing-scale-factor trap: `rep.pixelsWide / view.bounds.width`, or a point-space sample silently lands in the wrong region on a Retina display) or saves a PNG to the session scratchpad directory for inspection via the `Read` tool - which is a plain local file read, not a screen capture, and therefore carries none of the shared-desktop risk.

- **`fm/grandline-topnav-clicked-state-visibility-fix` closed the "reasonable next step" #281 flagged above, and found a related-but-distinct mechanism: `HoverHighlightView` had a real state-transition gap even for a caller that always correctly set `normalColor`/`hoverColor` (never bypassing them onto the raw layer).** Captain-reported: clicking a top-nav space pill (`DaylightBarController`, Overview/Command/Operations/Stores/Engineering) and leaving the cursor in place left that pill's label nearly invisible, blended into a stale background - moving the mouse away restored it, in both light and dark mode, on every real `HelmTheme`. **Root cause**: `normalColor`'s own `didSet` already knew to repaint immediately when it changes while the view is *not* currently hovering (`if !isHovering { setBackground(...) }`); `hoverColor` had no `didSet` at all. `DaylightBarController.applyTheme()` recomputes every pill's colors on every selection change: a newly-selected pill gets both `normalColor` **and** `hoverColor` set to the same opaque `selectedFill`, and its label's `textColor` set to `selectedInk` (chosen for legibility against `selectedFill`) - all correct, individually. But a click only ever happens while the cursor is already resting on the pill (`isHovering == true`, since `mouseEntered` fired before the click could register), so the `hoverColor` reassignment landed on a property with no repaint path, and the layer kept showing whichever color a *prior* `mouseEntered` had painted it with - the stale, pre-selection `hoverFill` (a faint muted wash). The label's `textColor`, having no such gate, updated immediately to `selectedInk` - legible against the *intended* `selectedFill`, not against the stale `hoverFill` still actually on screen. Two independently-correct colors, computed for the same end state, painted one hover-cycle apart. This is why it only ever showed up transiently (a captain's very next `mouseExited` repaints unconditionally from the by-then-settled `normalColor`/`hoverColor`, "fixing" it) and why it was theme-mode-independent (the mechanism never inspects a color's value, only whether it changed while `isHovering`). **Fix**: `hoverColor` (`HelmUIComponents.swift`) gained the mirror-image `didSet` - `if isHovering { setBackground(hoverColor, animated: false) } }` - closing the one asymmetry between the two properties. This is a shared-component fix, not a `DaylightBarController`-only patch: any other `HoverHighlightView` caller that reassigns `hoverColor` in response to a state change (a click, a keyboard activation, an external selection change) while the cursor may already be resting on the view was exposed to the identical latent defect - this task fixed the mechanism and confirmed it closes the one reported symptom, but did not attempt a second codebase-wide caller audit. **`TopNavPillPressedStateSelfTest.swift`** (`FM_RUN_TOPNAV_PILL_PRESSED_STATE_TESTS=1`) is the permanent regression guard: drives a real `mouseEntered` then a real click-recognizer dispatch (the literal repro sequence) across every pill x every real `HelmTheme` (light and dark) and asserts the label's `textColor` against the layer's *actually-painted* background (never the `normalColor`/`hoverColor` properties, since the whole bug is that those can disagree with what's painted) clears the WCAG AA text floor; a second case drives the same sequence through arrow-key pill navigation (`DaylightBarController.handleArrowKeyForTests`, a new test-only accessor mirroring `debugPills()`'s convention); a third confirms `mouseExited` still restores the settled fill correctly, unchanged. **Confirmed to catch the regression by name across all 14 themes** (not just the one dark-mode screenshot that first surfaced it) by reverting the `hoverColor` `didSet` and re-running - every theme failed with either a sub-4.5:1 ratio or an outright non-opaque stale background, then passed cleanly again once restored. (See "Never `git stash` in a task worktree" above for the cross-worktree stash collision hit while verifying this - no data was lost from either task.)

- **A real pre-existing defect in the app's one sunken field, found by measuring this screen rather than eyeballing it: `NSTextFieldCell` does not vertically centre its text in a frame taller than its own line height - it sits flush with the top.** A `HelmField` well is `controlHeight` (32) around a ~15pt line, so **every** sunken field in the app - all six editor sheets included - rendered its text and placeholder hard against the top edge. Measured on a real render: in a well spanning rows 711-770 (centre 740.5) the placeholder glyphs occupied 715-732 (centre 723.5) - **8.5pt high**, with the whole lower half empty; after the fix, **0.5pt**. `HelmFieldCentering` + `HelmCenteredTextFieldCell`/`HelmCenteredSecureTextFieldCell` (`HelmForm.swift`) is the fix, applied inside `makeSunkenTextField` so every well gets it at once. **Two near-identical cell subclasses rather than one on purpose**: a secure field needs an `NSSecureTextFieldCell`, and swapping in a plain `NSTextFieldCell` silently stops it masking what is typed - which on the lock screen would be a real disclosure, not a layout nit. `LockScreenSelfTest.checkPasswordWellCentringAndMasking` asserts both, and the masking half was confirmed to catch exactly that regression. This file's own predecessor hit the same AppKit behaviour and worked around it by letting the field keep its natural height inside a taller pill; a well pins its own height, so it needed the real fix.

- **`fm/grandline-settings-layout-theme-dependent-fix` fixed a real, captain-reported structural bug: Settings' whole page LAYOUT - not just its colours - changed depending on which of the 14 themes was selected.** Two screenshots at the same window size, "Daylight" selected vs. "Helm Light" selected, showed a materially different page: Daylight rendered a two-column layout (Connection/Terminal/Security left, Appearance/Morning briefing/Backup & Restore right) with the Appearance card's own theme-picker grid at roughly half page width (small swatches, a partial third row); Helm Light rendered Appearance as a full-width card directly under Connection, with the same 14 themes laid out as a much larger 4-wide grid, and Morning briefing/Backup & Restore reflowed elsewhere. **Root cause**: `SettingsController.rebuildCardLayout()`'s two-column decision was `theme.isDaylight && contentColumnWidth() >= twoColumnMinWidth` - gated on the active theme's *family*, not on width alone (a self-inflicted instance of this file's own repeatedly-documented "is this theme Daylight-family or legacy" pattern). That one condition drove both halves of the symptom: the column count itself, and - downstream of it - `rebuildAppearanceGrid()`'s own grid density, since `HelmResponsiveGrid.columns(containerWidth:...)` derives its column count from `appearanceContainer.frame.width`, which is half the page in two-column mode and the whole page in one. The gate dated to the original Daylight migration (Phase 4 slice 6) on the reasoning that a "half-migrated" look on a legacy palette would be worse than none at all - reasoning that does not survive a captain comparing the two side by side at the same window size, since a page that restructures when only the colour scheme changes reads as broken. **Fix**: the `theme.isDaylight` condition was dropped entirely from `rebuildCardLayout()` - the two-column threshold is now a pure function of the container's real width, applied identically to all 14 themes; the Appearance grid needed no code change, since its density was already purely width-derived and just inherited the fix once that width stopped depending on the active theme. **A second, genuinely separate, and deliberately UNCHANGED source of a few points of vertical noise was found and diagnosed while building the regression test**: `HelmCard.applyTheme` (`HelmDesignSystem.swift`) sets `headerTitle?.font = theme.isDaylight ? HelmType.cardTitle() : HelmType.sectionTitle()` (13.5pt vs. 15pt) - a pre-existing, deliberate, app-wide typographic decision from the original Daylight migration, applied to every `HelmCard` in the entire app, not something this bug introduced or something specific to Settings. It nudges a card's header row height by a point or two, which can shift a card's Y-origin within its column by up to ~2pt once accumulated down a column - confirmed by swapping the order two `SettingsController` instances were constructed in and seeing the exact same per-theme offset reproduce regardless of order, ruling out an AppKit warm-up/race artifact. That is not what either screenshot showed and fixing it would mean re-deriving `HelmCard`'s shared typography across dozens of unrelated pages - correctly left alone as out of scope for a "pure layout-consistency fix". **`SettingsThemeLayoutParitySelfTest.swift`** (`FM_RUN_SETTINGS_THEME_LAYOUT_PARITY_TESTS=1`) is the permanent regression guard: it builds a `SettingsController` per theme and compares a structural "layout fingerprint" (card count, one-vs-two-column state, every card's exact width and X-position/column assignment, and the Appearance grid's own per-row column counts) for exact equality, while tolerating up to 10pt of Y drift for the one sanctioned, measured, and documented `HelmCard` header-font difference above - at a width above the two-column threshold, one below it, and swept across all 14 themes. Confirmed live that reverting the fix reproduces the reported bug exactly (Daylight two-column/5-wide-grid vs. legacy one-column/wider-grid) and fails the new suite; reapplying it passes. **`DaylightDrillPageSlice6SelfTest.checkSettingsTwoColumnLayout` was also updated in the same task**, since its old assertion ("the twelve [legacy palettes] must be untouched [by two columns]") *encoded the bug itself* as expected behaviour - it now asserts the opposite, that a legacy theme crosses to two columns at the same width a Daylight theme does. **Any future per-theme "is this Daylight or legacy" branch that decides card count, column placement, or a shared grid's column density (as opposed to a colour, corner radius, or border weight) should be treated as a likely repeat of this exact bug class** - this codebase has an established, sanctioned convention of branching colour/corner-radius/shadow recipes on `theme.isDaylight` throughout the whole design system, and that convention is fine; branching *structure* (what exists, how many columns, how dense a grid is) on it is not, per this captain-confirmed correction.

## Refresh buttons are `HelmButton(.primary)` app-wide

**`fm/grandline-refresh-button-consistency` restyled every page's own labeled "Refresh" action from `HelmButton(.quiet)` to `HelmButton(.primary)`** - `FleetController` (the Overview drill page), `HomeCanvasController` (the Overview canvas hub), `KubernetesController`, `ReviewController` and `VaultController` all had a `HelmButton(title: "Refresh", variant: .quiet, symbol: "arrow.clockwise")` in their own header/drill-action-cluster, which the captain flagged as reading like quiet secondary text next to Setup > Updates' own "Refresh" - a filled, accent-colored pill. Setup's own pill is **not** a `HelmButton` at all (`UpdatesController.checkAllPill`, a hand-rolled `HoverHighlightView` with `normalColor = theme.accentHex` and icon/label tinted `theme.selectionTextHex` - its own doc comment explains why: `HoverHighlightView` purely to inherit accessibility press/focus-ring/Return-Space handling, not because it needed a bespoke look). `HelmButton(.primary)` with no `tint`/`domainHue` set resolves to exactly that same fill/label pair on every non-Daylight theme (`HelmButton.palette`'s `.primary` case: `fill = theme.accentHex`, `label = theme.selectionTextHex`) - confirmed live via a temporary probe comparing the two - so it is the one real shared definition to reuse rather than copying Setup's bespoke recipe a sixth time. Under Daylight, `.primary`'s label is instead the theme-family's own contrast-corrected tone (`DaylightPalette.primaryButtonFill`/its label correction, not the literal `selectionTextHex`) - which is *more* correct than Setup's hard-coded pairing would be there, and is already what `HelmContrastSelfTest.checkButtonVariants` asserts clears the WCAG floor across all 14 themes. **Deliberately left untouched**: Setup's own pill (the reference, unchanged), every icon-only/bare-glyph refresh control (Console's toolbar `blockViewRefreshButton`, Docs' `reloadButton`, Settings' Touch-ID-row and Dictation's page-action refresh icons) - those follow this app's separate, established "toolbar icon stays `.quiet`/bordered square, never filled" convention (see the "Console's toolbar labels its named features" bullet above), and turning a small bare glyph into a solid accent square would look wrong, not consistent. None of the five sites had a second `.primary` in the same header/cluster, so this doesn't collide with the "`.primary`: at most one per sheet footer / card header" rule.

## The canvas, the lists and the controls (UI modernization audit C, D, E)

**`fm/grandline-canvas-lists-controls-modernization` implemented C1-C3, D1-D5 and E1-E7 of the same audit (`data/grandline-ui-modernization-audit/report.md` §3C/§3D/§3E), the third and largest rollout batch after A1-A3 (#374) and B1-B5 (#375).** Fifteen findings; D2 was gated on a fresh captain decision and he chose option (2), "cap rows, not pages". Read §3C/§3D/§3E and §6 before extending any of it, and the captain-approved visual (`grand-line-modern-pass.html`) for the numbers - it is more specific than the report on several of them ("120ms eased state changes, a 2% press compression", "two curves total - one spring, one ease-out").

- **`HelmMotion` gained the batch's two shared primitives, and `fade` exists because of a real bug.** `spring()`/`springDuration` are the audit's own curve (`cubic-bezier(.3, 1.4, .45, 1)`, overshooting on purpose). `fade(_:to:duration:animated:)` is the one definition of "fade a view", and its header carries the finding that cost the most time here: **`view.animator().alphaValue` outside an animation context does not apply immediately.** D1's first draft used the proxy on both branches of its fade; it passed every component-level test and did **nothing at all** in a real list. Only the branch that genuinely animates may touch the proxy.
  - **The lesson generalises past that one bug: a component test whose view never had a window can pass while every real page fails.** The `HelmAccentRow` cases flipped the reveal before the row was in a window, and the proxy resolves differently there. Two cases were added specifically to close it - one drives the *real* `ReviewPRListView` and reads its rows' alphas, one asserts the mechanism on its own - and only those two reproduce the shipped bug. **Prefer driving the real page when a finding is about behaviour rather than about a colour.**

- **C1 - the canvas composes its space.** (Its *vertical* half was overturned by the captain after live use - see "The canvas is top-anchored" below - so the centring this paragraph describes is history; everything else here still stands.) The hero renders `FleetGreeting.Answer` (the same three-state decision and copy Overview's own banner computes - never a second one), and the content column centres both ways: vertically by inequality plus a 499 tie, horizontally by using only as many columns as a space has cards to fill (`HomeCanvasController.composedContentWidth`, derived from the grid's own arithmetic, never a literal). **The captain's uniform card height is untouched, as the finding requires** - what changed is the layout around it. A space with no verdict to report gets a `.neutral` badge, deliberately not a domain hue's `fallbackTint` (which resolves rose to `.critical` and would paint an alert on a page that measured nothing).
- **C2 - `HoverHighlightView.pressScale`/`baseTransform`.** The press composes with `HelmModuleCard`'s 3pt hover lift instead of fighting it: that card hands its lift to `baseTransform` rather than writing `layer.transform` directly, so there is **one owner** of that property. Opt-in per call site, because this class backs ~40 controls and a compression is right for a card you activate and wrong for a pill that is only a highlight.
  - **The mechanism matters more than the effect, and this shipped wrong twice: `HoverHighlightView` must NOT override `mouseDown` or `mouseUp`.** Either override - *even one that dutifully calls `super`* - stops a real `NSButton` nested inside the view from firing its action. The session strip's per-pill ✕ went dead, and `SessionSwitcherSelfTest` did not merely fail, it **hung** (which is what a "timed out" line for that suite in a full run means - do not write it off as the known CI flake). Bisected to `mouseDown` over three clean runs each way. The press is driven by a **local `NSEvent` monitor** instead, installed on `mouseEntered` and removed on `mouseExited`, which observes the stream and returns every event untouched - it cannot change which view AppKit delivers to. `CanvasListsControlsSelfTest.test_c2NestedButtonStillFires` is the cheap local guard so the next person to reach for a responder override here finds out at once.
- **C3 - the ribbon rests at 2pt/55% and blooms on hover.** The hue is untouched, so the domain-hue identity still reads. **The finding's own carve-out is kept and is asserted**: a card whose chip is `.bad` keeps its full edge, because quieting the ribbons is about stopping seven equal hues competing, not about hiding the one card that needs the captain.

- **D1 - `HelmAccentRow.ActionReveal` / `ToolRowLayout.ActionReveal`.** Actions appear on hover and on focus-within; the status pill stays. **`alphaValue`, never `isHidden`**, for three reasons all worth keeping: `accessibilityChildren()` on a row *is* its trailing accessory, so hiding would cost VoiceOver the actions; `isHidden` re-flows the row's columns on every hover; and the invisible-but-clickable window is negligible because the only way to reach the buttons with a mouse is to be inside the row, which is what reveals them. `HelmFocusSensing.register(_:includesDescendants:)` is the focus-within half - a **mode on the existing single window observation**, not a second mechanism. The discoverability mitigation (`ReviewPRListView.actionReveal(row:of:)`, `HelmAccentRow.alwaysRevealRowCount` = 3) is the finding's own and is shared by every list that hides its actions. **That mitigation was later retired on the Updates page after a captain report - see "The Updates page shows every row's Check button" below; `ToolRowLayout.ActionReveal.onAim` has no caller now, while `HelmAccentRow`'s mirror still backs Review and Hosts.**
  - **A render cannot check this**: `cacheDisplay` draws an `alphaValue = 0` view visibly (AGENTS.md already records this from `HostsListSection`'s history). Read the alpha.
- **D2 - `HelmAccentRow(maxContentWidth:)`, opt-in, `recordContentWidth` = 900.** The captain's own reframe after being shown the tradeoff: the page and the card stay gutter-to-gutter (he removed a page-level cap from Hosts once because it left ~370pt of dead gutter), and only a *record* row's text-and-actions pair is held to a readable column. Four lists opt in - Hosts/Keys/Snippets, Credential Vault, Schedules, Vault. Every other row type is byte-for-byte unchanged. Review is deliberately **not** capped: D2 names Hosts/Schedules/Vault, and a PR row carries a kicker, title, chip and two buttons rather than one label and one button.
  - **A capped row still has to *fill* its card up to the cap**, which the first draft missed: with only a `<=` trailing pin the row hugs its own content, so every row in a list ends up a different width - which pulled Schedules' mono time column out of its column (`DaylightDrillPageSlice3SelfTest` caught it). The fill is a `trailing ==` at `contentTie - 1`, one below the cap, so a card wider than the cap resolves to the cap and a narrower one resolves to the card.
  - Worth knowing if this is ever re-tested: capping the *card* instead of the row is a **no-op**, not a regression - the card is required-pinned to the row view, so a 499 cap loses. The reachable regression is "no cap at all", which is what the suite injects.
- **D3 - `HelmSkeletonRow`/`HelmSkeletonList`.** Redacted, layout-shaped placeholders with a slow shimmer, on Review, Overview and in Updates'/GitHub Sync's status columns. **The finding's scope limit is kept**: a spinner inside a button the captain just pressed is feedback for their own action and stays; what changed is where a spinner stood in for content that had not arrived. The shimmer stops when the view has no window (GL-13) and never runs under Reduce Motion.
- **D4 - `HelmEmptyState(artwork:)`** renders the destination's own icon as a 26% watermark (the base64 icons already existed, via `RailDestination.drillHeaderArtwork`) plus a 250ms fade+rise on first appearance, once per instance - these are reused as table cells, so replaying on every `setText` would make a list flicker.
- **D5 - `ScrollEdgeObserver.observe(scrollView:)` and `HelmListMotion.swift`.** (a) reuses A3's observer with a single-target mode rather than adding a second one, which is what the finding asks for by name; (b) `HelmRowEntrance` is capped at `maxStaggeredRows` (8) so a 50-row list does not spend a second and a half introducing itself, and is first-load only - a table re-renders on every refresh, theme change and dequeue; (c) scrollbars deliberately untouched.

- **E1 - `HelmButton.restyle(animated:)`.** Only a *state* change eases (120ms); a theme change, a title change and the first paint stay instant, or a theme switch would cross-fade every button on the page at once. Plus a 2% press compression and - the scope change worth noting - **`gradientFill` now defaults to `true`**, so `.primary` carries Daylight's gradient by default. `showsGradient` still requires `.primary` *and* `theme.isDaylight`, which is what keeps every other variant and all twelve legacy palettes byte-identical.
- **E2 - `HelmPopUpButton` draws one `chevron.down`.** `(cell as? NSPopUpButtonCell)?.arrowPosition = .noArrow` plus an own chevron, rather than converting the ~14 call sites to `HelmFieldCard`: every one depends on this being an `NSPopUpButton`, and a 50pt field card is absurd in a toolbar or a dense parameter row. **`arrowPosition` must be re-asserted in `layout()`** - measured, a real popup has the cell's own arrows back by the time its items have been added. `intrinsicContentSize` also has to add back the width the cell reserved for its stepper, or a long title runs under the chevron.
- **E3 - one sliding thumb under `HelmSegmentedTabs`' labels.** The pills stopped painting their own selected fill; the thumb carries it, in both recipes, with the colour unchanged. **`layout()` must lay the pill row out before measuring it** (`capsule.layoutSubtreeIfNeeded()`): `layout()` runs top-down, so a view's descendants still carry last pass's frames when its own runs - without that the thumb sits at `.zero` forever, because nothing re-runs it. `HelmContrastSelfTest`'s own probe had to follow the fill onto the thumb; the question it asks ("what does the active label sit on?") is unchanged.
- **E4 - the selected tab chip is a surface, not an accent wash.** `card` fill + hairline, the accent as a leading dot (which is what still carries a host page's own `accentHex`), and a hover-only ×. **This fixes a real contrast defect**, not only a dated look: the old wash put a corrected-accent label on a wash of that same accent. **Deliberately not built: the finding's "150ms width animation on open/close"** - the strip is rebuilt wholesale, so animating it needs per-chip insert/remove tracking, which is real work for the least of E4's four parts.
- **E5 settles the recorded captain decision `grandline-full-app-audit-decision-nsswitch-theming`: `HelmToggle` on all fourteen palettes.** The `NSSwitch` stays built and never shown (it still carries `state` for an `NSSwitch`-wired caller). `HelmToggleRow` - the one toggle surface that never adopted it, by its own doc comment - is a `HelmToggle` now. `DaylightDrillPageSlice6SelfTest`'s "helm-dark keeps the real NSSwitch" assertion was **inverted rather than deleted**, since it recorded the decision this settles.
  - **Its self-test earns its keep only because the row is built ONCE, outside the theme loop - and that generalises to any self-theming component.** `HelmToggle.build()` ends with `applyTheme(theme)`, so a toggle constructed inside the sweep renders correctly whether or not its owner forwards anything; "does it show the pill" cannot see a row holding a toggle it never themes, which is a real defect class this file already records (an unthemed toggle keeps the previous theme's colours). The check therefore keeps one long-lived row across all fourteen palettes and compares its pill against a freshly themed control **component-wise** - `HelmContrast.ratio` is a *luminance* comparison, so two different hues of similar brightness pass it. Confirmed by injecting the dropped forward.
  - **The first version of that check was `row.toggle is HelmToggle`, which is a tautology once the property is declared `HelmToggle` - and the compilers disagree about saying so.** Swift 5.10 (CI) warns `'is' test is always true` and the build gate fails on any warning in `Sources/GrandLine`; this sandbox's 6.4 is silent, so it passed locally and broke CI. **The second instance of the divergence this file records, and the lesson is the same in both directions: a warning-clean local build says nothing about CI.** Worth adding from this one: the honest fix for a tautological assertion is to assert *behaviour*, never to silence the warning - silencing leaves a check that can never fail.
- **E6 - `HelmDateField` replaces `HelmDatePicker`, which is deleted.** A themed card reading the value in words ("Tomorrow, 3:00 PM") that pops `NSDatePicker.clockAndCalendar` in a themed popover - the finding sanctions exactly that as the first step, and a hand-drawn month grid can replace the popover's inside later without touching a call site. **Compact (`HelmField.controlHeight`), not `HelmFieldCard`'s 50pt**, because the task editor's due date lives in a `HelmToggleRow`'s trailing slot. Four sites moved, including the two raw `NSDatePicker`s.
- **E7 - `HelmZoomStepper`**, one "− 13pt +" capsule on Console and Code Preview. The readout is the feature (two bare glyphs never said what the size was) and clicking it is the reset, which `zoomReset` previously had no on-screen affordance for at all. Excalidraw's own island is left alone, as the finding says.

- **`FM_RUN_CANVAS_LISTS_CONTROLS_TESTS`** is the suite (window-backed - hover, press, focus-within and a real scroll offset each need a window; in `run-all-tests.sh`'s `NEEDS_SESSION` list). It spends its assertions on state machines that can get stuck, claims a rendering cannot make for itself, and invariants the rest of the app relies on - **never on an animation's duration**, which is taste and only ever fails for the wrong reason. Injected regressions reproduced by name for C1/C2/C3, D1 (twice), D2, D3 and E's own cases.
- **Three of this codebase's own guards caught real defects in this batch, and each was fixed rather than exempted**: Daylight Phase 6's implicit-animation rule (the skeleton's `shimmer.colors` write was unwrapped, so a theme change would have cross-faded every placeholder), `DaylightDrillPageSlice3SelfTest`'s time-column alignment (the capped-row fill above), and `LockGateCoverageSelfTest`'s popover rule (`HelmDateField`'s calendar popover would have floated above the lock screen). The one exemption added is the press monitor's, with its reason stated in `monitorExemptions` - it observes input to scale a view 2% and reaches none of the captain's data, the same class as `CockpitTerminalView`'s.
- **Three assertions elsewhere were inverted rather than deleted**, each having become a record of the old behaviour: `DaylightModuleSelfTest`'s greeting shape (C1), `DaylightDrillPageSlice6SelfTest`'s toggle decision (E5), and `HelmContrastSelfTest`'s segmented-tab fill probe (E3).

## The theme, the terminal card and the web islands (UI modernization audit K, L, M)

**`fm/grandline-theme-motion-web-islands-modernization` closed the last three findings of `data/grandline-ui-modernization-audit/report.md` (§3K, §3L, §3M), after A1-A3 (#374), B1-B5 (#375), C/D/E (#376), F (#377), G (#378, #379), H (#380) and I/J (#381) - the rollout is now complete.** Five items: Dusk as the daily theme, the dark terminal card, the theme crossfade, L's one remaining gap, and the two web-island seam-hiders.

- **K1 is a captain decision, and the half worth defending is what it does NOT do.** §3K offered two ways out of the fourteen-palette fork - promote Dusk, or extend the Daylight recipes to the twelve legacy palettes - and flagged the choice as his; he chose the first. `ThemeManager.fallbackTheme` is `.dusk` now, reached **only** when `fm.themeID` is absent *and* the legacy `fm.themeMode` key is absent too. **A stored preference must keep winning**: overriding one to push a new default would silently discard a decision the captain already made, which is a defect rather than a default. Consequence, stated rather than treated as a gap: an existing install (his own included) still opens on whatever it had, and has to switch once in Settings > Appearance. Nothing was retired - all fourteen palettes are still registered and still contrast-verified.
- **K2's ANSI set was the real work, and the derivation is why it is not invented.** §2.1 gives Daylight's terminal card the fill `23242B` **and** makes that exact value Dusk's `card` - the Dusk derivation says so in as many words. So a contrast-verified palette for a dark card in this design language already existed: the dark register's. `DaylightPalette.darkRegisterAnsi` is Dusk's own sixteen slots, named and shared rather than copied, and `daylightTerminalCard`/`duskTerminalCard` both use it. **Daylight's terminal card is Dusk's register appearing inside a light app**, which is what "a dark terminal card" means and why no new hue had to be chosen. Measured on `23242B`: ink 12.14, slots 1-15 **4.87-12.37** (worst cyan), slot 0 exempt by nature at 1.10 exactly as every dark palette here already is. On Dusk's `131418` everything improves (worst 5.79).
  - **One field genuinely had to move: the caret.** Daylight's page cursor (the light-corrected `linkBlue`) measures **3.07:1** on the card against the dark register's blue at 4.89 - which is the whole reason `HelmTerminalCard` carries a cursor at all rather than inheriting `cursorHex`.
  - **`HelmTerminalCard` is one optional struct on `HelmTheme`, not four optional fields, and that is the safety property**: a background set without a matching ANSI set is light-corrected glyphs on a dark fill, so "either this theme's terminal has its own palette or it does not" has to be one decision. `nil` for the twelve legacy palettes, enumerated explicitly per this file's house style.
  - **Selection is deliberately absent from the override.** `selectionHex`/`selectionTextHex` is an opaque fill plus ink on it (see `apply(to:)`'s own note on why it is not alpha-blended), so that pair's 5.04:1 does not depend on what is behind it. What it does need is to stay *visible* against the card, which is a separation floor (`HelmSelection.minimumSurfaceSeparation`) and not a text one - `checkTerminalCard` measures that instead.
  - **Two things this fixed for free.** The vendored SwiftTerm dim/truecolor patches correct a foreground against `nativeBackgroundColor` (`mapColor`'s default-background branch), so SGR-2 faint text and hard-coded 24-bit greys - the exact case those patches exist for - start correcting against the dark card the moment it is installed. And the card *chrome* needed no change at all: `ConsoleCardChrome` has drawn permanently on a Daylight-family host page since `fm/grandline-sre-lead-app-feel`, painting the floor from `backgroundHex` and leaving the card's interior to the terminal - so the interior simply went dark underneath it.
  - **`apply(to:)` was on the migration's "must NOT change" list, and that was a *phase* scope, not a permanent one.** Phase 1 recorded `termBackground`/`termInk` unused and said why; K2 is the phase that owns §6.13, so the deferral is closed rather than worked around. `backgroundHex`'s two jobs stopped fighting by splitting the terminal half into its own field, never by moving `backgroundHex`.
  - **`TerminalSelectionRenderSelfTest` needed one honest update**: its histogram identifies unselected rows by "the terminal's background", which it read from `theme.backgroundHex`. Same token for twelve palettes, a different one for the Daylight family - so it reads `terminalCard?.backgroundHex ?? backgroundHex` now. The premise is unchanged; only where that colour lives moved. **That suite is also what proves the card reaches real pixels** - reverting `apply(to:)` fails it, not just the source guard.
- **K3 snapshots, and the alternative was rejected for a measurable reason.** Running the observer fan-out inside `HelmMotion.animateLayers` looks cheaper and is a *partial* crossfade that reads worse than none: `NSTextField.textColor` is not animatable, so every label would snap while the surfaces behind it faded - the "half-themed" reading this app has been corrected for twice. A snapshot covers text, glyphs, gradients and terminal cells alike.
  - **`ThemeManager.transitionCoordinator` is injected, never reached for.** The audit is right that `ThemeManager` is the choke point, and it is a model object with no window; `nil` (every self-test process, and all of launch before the window exists) means the change applies instantly, which is the pre-K3 behaviour byte for byte. **Installed from `applicationDidFinishLaunching`, deliberately not from `AppShellController`** - several window-backed suites mount a real shell and re-theme it, and a transient snapshot over the view they are about to measure would be a hazard for every one of them.
  - **The overlay must be hit-test transparent**, and that is `ConsoleCardChrome`'s lesson at a different scale: it covers the whole content view for 200ms, so without `hitTest` returning `nil` every click, drag and scroll in that window lands on a picture and the app goes briefly dead. `isEnabled = false` is not something to rely on - AppKit routes mouse and scroll events by `hitTest`.
  - **The one honest hole is a guard, not a caveat.** `cacheDisplay` does not capture `WKWebView` content, so on the three web islands a snapshot would fade a blank rectangle in over the real canvas - worse than the instant switch. The coordinator skips when it finds a **visible** web view, and hidden subtrees are skipped: every destination is mounted once and then only hidden (GL-37), so vetoing on mere presence would disable the crossfade app-wide after one visit to the Whiteboard.
  - **`reapplyCurrentTheme` stays instant.** That path is GL-32's text-scale change, which re-derives every font and re-lays out; fading a frozen picture over text that is simultaneously resizing reads as a glitch.
- **L was complete except for its own headline sentence.** Every item §3L enumerates shipped with its own finding (B4 navigation, E3 thumb, F2/H1 sheet and palette, G1 toast, D5 stagger, E1 button, C2 press) and K3 closed the list. But that section opens "No springs anywhere. **No timing curves set (default ease).**" - and while earlier rounds answered the springs and set a curve at each *new* call site, `HelmMotion.fade` and `.animate` still took AppKit's default ease-in-ease-out, and those two are what most of this app's motion actually runs through. Both take the spec's one ease-out now. **Two curves, three durations** (`springDuration` 0.25, `stateDuration` 0.12, and §3K's stated 200ms crossfade) - the spec constrains curves, not durations.
  - **Not done, and flagged rather than silently changed:** the remaining `.easeInEaseOut`/`.easeIn` uses are the lock scene and the dictation HUD (both on the migration's own must-NOT-change list and both named out of scope by §3L itself), plus `HelmModuleCard`'s slide and the notification popover's bounce - deliberate choices earlier rounds shipped. Enforcing "exactly two curves" would mean reopening those.
- **M1: Excalidraw's island tokens are exposed, so this needed no patch to the vendored bundle.** `.Island` reads `--island-bg-color`, `--border-radius-lg` and `--shadow-island` off the document root, and `setTheme` writes all three from `WhiteboardController.islandTokens(for:)`. Three calls worth knowing: the fill is `chromeBackgroundHex` (this app's own card token, resolved per theme in all fourteen palettes - §6 forbids a literal hex); the radius is **`rCard` (12), not `dSurface` (16)**, because `--border-radius-lg` has 47 usages inside that bundle including small controls and 16 would visibly bloat them, while 12 *is* this app's card radius and a modest step up from Excalidraw's own 8; and Excalidraw's `--border-radius-md` is left alone, because a third-party widget's small-control radius is its business. The shadow is `HelmCard.elevation`'s resting level re-expressed as CSS, where the one real conversion is that **an `NSShadow` blur is roughly twice a CSS blur**.
- **M2: Monaco has no `NSScrollView`, so the page reports the one bit `ScrollEdgeObserver` would otherwise derive.** `editor.onDidScrollChange` posts `{ type: "scroll", top }` **only when the boolean flips** (a long flick is two messages, not hundreds), and Swift re-derives the answer through `ScrollEdgeObserver.offsetThreshold` so native and web-hosted pages cannot disagree about "away from the top". `HelmScrollEdgeHairline` gained an `init(atTopOf:in:)` + `setScrolled(_:)` pair beside its own observer-driven initializer - one hairline recipe, two sources.
  - **The hairline goes at the editor card's top edge, not on the shell's floating bar**, and that is what "the same treatment as native pages" actually means here: A3's shell-level edge is deliberately withheld from a page whose own top is a static strip (`ScrollEdgeObserver`'s header names Console, Tools and Docs for exactly this), and this page's top is a `HelmPageToolbar` that never moves. What scrolls is the editor, so the boundary is the card's own edge - which is the treatment D5(a) already gives a card-hosted list (`HostsListSection` is the reference).
- **A vendored-bundle finding worth not re-deriving: the Monaco bundle is byte-deterministic and the Excalidraw bundle is not.** Rebuilding both from *pristine* src reproduced `web/code-preview.js` byte for byte and produced ~546 changed lines in `web/whiteboard.js` - all of it esbuild's minified **identifier allocation** (`Wte` -> `zte`, `lre` -> `gre`), semantically identical. So an Excalidraw rebuild always carries churn unrelated to the src edit, and a reviewer should not read it as a content change; a `--check`-style guard on that bundle would be flaky, which is consistent with CI's `generated` job excluding both npm rebuilds. Either way **the committed artifact is what the app loads** - a src edit with no `bash Scripts/build-*-web.sh` is invisible until runtime, so both halves of §3M are pinned against the *built* file.
- **A hermeticity trap this task hit, and it is a new one: an injected regression that breaks `ThemeManager.init`'s preference *read* defeats every suite's own save/restore.** This file already records that a suite must save and restore `fm.themeID`. That protection assumes "the theme I found at startup" is the captain's stored theme - so an injection making `init` ignore `fm.themeID` had it resolve to the new fallback, and the suite's own `defer { setTheme(restoreTheme) }` then dutifully **persisted Dusk as the real preference**. The symptom is the documented one (unrelated `FM_RUN_CONTRAST_TESTS` pill/radii failures on a clean tree), the cause is not. Re-read `defaults read GrandLine fm.themeID` after any injection that touches theme *resolution*, not just after ones that call `setTheme`.
- **A runner that cannot make a window visible cannot test a snapshot.** `ThemeMotionWebIslandsSelfTest` needs `window.isVisible` for K3's half, so it prints a NOTE and holds to the assertions that do not need one (the theme still applies; the wiring source guards; the web-content predicate) rather than failing for the environment - `WhiteboardViewSelfTest`'s own convention. Also relevant on a runner: **Reduce Motion is ON there**, so every animated assertion pins `HelmMotion.reducedOverrideForTests` explicitly instead of inheriting the host's setting.
- **K1's biggest consequence is not visual: it changes which register the test suite measures, and that surfaced three real Daylight-register defects nobody had seen.** Every self-test process resolves the theme through `ThemeManager.init`, and CI runners have no stored `fm.themeID` - so before K1 a fresh run measured `helm-dark`, and after it measures Dusk. Three metrics that had been sized on a legacy palette and left with **zero headroom** therefore failed on the first CI run, and all three are genuine clipping/alignment bugs in the Daylight family rather than test artefacts:
  - **`ShiftBoardView.cardRowHeight` 81 -> 82.** J2 (#381) set it to exactly its own measured need, measured on a legacy palette; a Daylight-family theme renders the same row 1pt taller, so a board card clipped by a point on Daylight and Dusk. Its own AGENTS.md entry had even written the warning down ("one point of shrinkage trips the check").
  - **`ToolRowLayout.statusColumnTrailingReserve` 160 -> 170.** Its doc comment's measurements ("Check" 59, "Check" + "Update" 131) were all legacy-palette; a Daylight-family `HelmButton(.secondary, .small)` is ~5pt wider, so that pair needs **165** and the status column was 5pt out of column on Daylight and Dusk across all five pages that use these rows. Bisected rather than guessed (164 -> 1pt spread, 165 -> exact), then given the same 5pt of air the original carried.
  - **`HelmSegmentedTabs.layout()` read the *global* theme rather than the one `applyTheme(_:)` was given**, so a control told `helm-dark` had its pills reset to Daylight capsules on the next layout pass whenever the ambient theme was a Daylight-family one. Harmless in the running app (the two always agree, because every page forwards the global theme) and a real latent bug anyway: **a control with an `applyTheme(_:)` parameter has to honour that parameter or the parameter is a lie.** It stores `appliedTheme` now. This is also what made `FM_RUN_DAYLIGHT_DRILL_SLICE2_TESTS` ambient-dependent.
  - **Two of those were the exact pair this file already documented as the "ambient theme" artefact** (`FM_RUN_CONTRAST_TESTS` + `FM_RUN_DAYLIGHT_DRILL_SLICE2_TESTS`, "not this feature's to fix"). That note was half right - the *mechanism* was ambient dependence, but the underlying differences were real, and the honest fix was the app rather than the suites. **With K1 they are no longer suppressible by pinning a theme**, so the pair should now stay green in every register; a recurrence is a real finding.
  - **The pre-flight worth running for any change that moves the default register:** `defaults write GrandLine fm.themeID -string dusk`, run the full suite, then write the real value back. It is what caught all three locally rather than one per CI round trip.
- **A hermeticity wrinkle specific to injecting a regression near theme *resolution*.** This file already says a suite must save and restore `fm.themeID`. That protection assumes "the theme I found at startup" is the captain's stored theme - so an injection making `ThemeManager.init` ignore `fm.themeID` had it resolve to the new fallback, and the suite's own `defer { setTheme(restoreTheme) }` then dutifully **persisted Dusk as the real preference**. The symptom is the documented one (unrelated `FM_RUN_CONTRAST_TESTS` pill/radii failures on a clean tree); the cause is not. Re-read `defaults read GrandLine fm.themeID` after any injection that touches theme *resolution*, not just after one that calls `setTheme`.
- **Verified** by `swift build` (clean debug and release, zero warnings in this app's sources), the release binary confirmed to carry no `FM_RUN_*` strings and none of the new probe hooks, and the full `./Scripts/run-all-tests.sh` run (143 passed / 0 failed / 1 documented skip, `fm.themeID` and `fm.fontSize` unchanged) - **without launching the app**, per the README's worktree rule. **Sixteen injected regressions each reproduced by name** (scripted file copies, never `git stash` - see this file's own warning about the shared stash stack), including the pre-K2 light-corrected palette on the dark card, which reported the real numbers: ink at **1.10:1** and every hue at ~3.0. Re-verified green under **both** `dusk` (what CI resolves to now) and `helm-dark` (the captain's own), after the three K1-exposed fixes above.

## The confirm dialog's own size, and the component library's drawers

**`fm/grandline-updates-sync-components` fixed a captain-reported "the Updates sync UI is not clean" and rebuilt the Whiteboard's component palette as a two-level picker.** Two unrelated items in one PR, per the captain's own bundling call.

- **`HelmConfirm.runModal` measured its panel at width 0, and every confirm in the app was mis-sized because of it.** The body is a wrapping label, so its height is entirely a function of `preferredMaxLayoutWidth` - and until the view is in a window `bounds.width` is 0, so both places that derive that width fell back to their 200pt floor. `runModal` read `content.fittingSize` there, sized the panel for a body wrapped at 200pt, mounted it at 380, and `layout()` re-wrapped the body several lines shorter with the frame already fixed and never re-derived. **Measured on the Updates page's firstmate sync dialog (the app's longest confirm body): 308pt of panel for 244pt of content - 64pt, a quarter of the dialog, of dead space below the buttons, in every theme.** That is what the captain saw. `HelmConfirmView.measuredSize()` is the fix: settle the width first (an accessory can be wider than `HelmConfirmView.width`), set the body's wrap width from it, then measure the height. Slack is 0.0pt in every theme afterwards.
  - **`bodyWidth(forPanelWidth:)` is the one definition of that arithmetic**, read by `applyTheme`, `layout()` and `measuredSize()` alike - three copies is how the measurement and the render came to disagree. It also reads the *visible* tile's side rather than a constant: exactly one of the two tiles is shown and they are different sizes (30pt gradient tile on the Daylight family, `tileBase` on the twelve), so the old hardcoded `tileBase` over-reserved 4pt on Daylight - the safe direction, but still two answers to one question.
  - **The regression needs a behavioural check AND a source guard, and only together.** `ConfirmMigrationSelfTest.checkThePanelIsSizedForItsRealWrapWidth` calls `measuredSize()` itself, so it proves that method is right and is blind to `runModal` no longer calling it - confirmed by injection: putting `let size = content.fittingSize` back passed the whole suite. The source guard is what catches that, and the behavioural half reports the real 64pt. This is the same "a harness that constructs the thing under test the way production does cannot see production's own wiring go missing" lesson this file already records for `.fullSizeContentView`.
  - **Only firstmate's Updates row shows a confirm at all** (`UpdatesController.confirmAndUpdate` guards on `case .firstmate`), which is why that dialog is where a component-wide defect surfaced; every other row updates with no dialog, and GitHub Sync is a separate destination with its own flow.
- **`HelmButton.symbolTrailing`** is opt-in and exists for one shape: a button that opens a menu carries its disclosure chevron on the trailing edge. Leading stays right for every other use (the glyph is an icon for the action), which is why it is not a new default. `rebuildImage()` is the only consumer.
- **The Whiteboard component library is 62 components in 9 `DiagramComponentCategory` drawers, reached through a Components drop-down.** It shipped as seven generic shapes in one flat `ChipFlowView` row - enough for a three-box sketch, not enough for the captain's own AWS/SRE/DevOps work, and a flat row does not scale past about seven chips anyway. The control is a `HelmButton` popping an `NSMenu` whose items carry real submenus, which is both the captain's literal ask ("a component drop down which can have sub drop down") and the idiom this app already pops from a button in half a dozen places.
  - **Colour is by role, never by vendor** (`DiagramComponentRole`). A database is green whether it is RDS or a Postgres box; a queue is amber whether it is SQS or RabbitMQ. Hue-by-vendor would render an all-AWS diagram monochrome and tell the reader nothing. The role mapping was chosen so the **original seven resolve to the exact hexes they always had**, so promoting them to roles is a refactor with no visual change - and every hex is still one of Excalidraw's own default swatches, verified present in `Vendor/Excalidraw/web/whiteboard.js`.
  - **One `Spec` table, not six parallel `switch`es.** Seven components could carry six switches; 62 cannot - one line per component is the difference between a reviewable diff and a place where a case gets added to five of the six by accident. `keyword`/`aliases`/`title`/`emoji`/`role` all read from it, so the public API every existing caller and self-test uses is byte-identical.
  - **A component may appear in more than one drawer, on purpose** - EKS is genuinely both an AWS service and a Kubernetes thing, and in a *picker* being findable in two plausible places is a feature. `Common` re-lists the original seven so the fastest path to a generic box stays one hop away. The palette self-test asserts every component appears in at least one category: one reachable only by typing its keyword is one the captain cannot discover.
  - **Every alias across the whole library must be unique** (already asserted), and growing it forced one real decision: `ingress` belonged to `loadBalancer` and now names the Kubernetes `Ingress` component. Same routing hue, so `ingress(x)` draws the identical purple box - only a bare `ingress` is labelled "Ingress" rather than "Load balancer", which is the more specific answer. The collision check is what made that an explicit choice rather than a silent one.
  - **The unknown-keyword error names near-misses, not all 62.** `DiagramComponent.suggestions(for:)` prefix-matches both ways (so `lamda`/`dynamo`/`postgre` land somewhere useful) and falls back to the `Common` drawer plus a pointer at the drop-down.
  - **The palette test drives the real menu**, walking categories into submenus and performing each leaf's own target/action - so an item wired to nothing fails rather than rendering perfectly and doing nothing. Note the inserted label is `"<emoji> <title>"`, so a reached-set check has to match on the title rather than test set membership.

## A page-scoped nav column is `HelmPageSidebar`, and D2's row cap is sized for a page that already has one

**`fm/grand-line-schedules-sidebar-fullwidth-fix` is the captain's correction after using the Schedules redesign (#406): its reference's left navigation column was missing, and the page did not use its width.** Both halves had the same underlying cause - a single gutter-to-gutter column wearing a cap that was measured against pages which are not one.

- **`HelmPageSidebar` is the app's one page-scoped nav column**, extracted from `CredentialVaultSidebar` (which is now a thin adapter over it, so Poneglyph's column and this one cannot drift). Every visual decision is that file's, unchanged; what generalised is only that rows are keyed by a caller-supplied `String` id rather than `CredentialCategory`. **It is not the rail coming back** - Daylight Phase 2 deleted the app-wide `IconRailController` and made `bodyContainer` span the window; this is a column *inside* one destination's body, which is a different question. `RowKind` is the one addition: a `.filter` latches selected and announces as a radio button, an `.action` fires and leaves the selection alone. Conflating them would let a "Run History" row claim the list below it had been filtered to something.
- **PR #406 scoped the sidebar out by reading it as mockup chrome, and that read was half right.** Its description says "Reference 1 mocks up the surrounding app chrome (traffic lights, workspace nav, avatar). This app has its own." The reference's `header` genuinely is chrome; its `aside.sidebar` sits *inside* the page's own `.layout` grid (`190px + minmax(0, 1fr)`) and is real page content carrying live per-collection counts. **Check which element of a mockup a scoped-out decision was actually about before re-deriving it.**
- **`HelmAccentRow.recordContentWidth` (D2, 900) is only right for a page whose list column is already about that wide.** Its own doc comment reasons that "the captain's own 1512pt window is essentially unaffected" - true of Poneglyph's three-column page and Hosts' capped column, and false here: measured on the real page, the cap left the trailing cluster at x=1265 inside a row running to x=1943, i.e. **~680pt of dead space in every row**, which is more than the ~370pt of dead gutter the captain had a page-level cap removed from Hosts over. Schedules' rows carry no cap now; the sidebar is what keeps the line length honest, by taking `HelmPageSidebar.width` plus a column gap out of the content before a row sees it. **Before opting a list into that cap, check whether its page is a single full-width column.**
- **A fixed nav column's own width constraint must sit below `NSLayoutPriorityWindowSizeStayPut`, and `CredentialVaultSidebar`'s old comment claiming "required is safe at this size" was wrong.** Size was never the question - the question is whether the constraint's chain reaches `bodyContainer`, and a page-scoped column's does, through its own page. Measured: required, it stuck `bodyContainer` at 1220pt against a 1100pt window, and because every destination shares that container it took **all twenty-six others down with it** in the same run (`AppShellBodyWidthSelfTest.bodyContainerTracksWindowAcrossAllDestinations` reports the first failing destination and then every one after it). At `HelmDaylightPriority.contentTie` (499) the column still measures exactly its full 208pt at every width these pages are used at - confirmed by the card beside it measuring `window - gutter - 208 - gap - gutter` to the point - it simply yields before the window has to. **This is the fifth route to that symptom recorded here, and the first through a shared component**, so it now costs every page that adopts one rather than just the page that introduced it.
- **The nav column sits outside the page's `NSScrollView`, and that was found in a render rather than reasoned about.** With it inside the document view, "Run History" - which scrolls the content to the activity panel this page already renders - scrolled the filters themselves off the top. `CredentialVaultController` pins its own sidebar to the page for the same reason.
- **"Preferences" is deliberately absent.** The reference lists it and this app has no schedule-settings surface at all - the only schedule-shaped setting anywhere is `AppSettings.didSeedDailyGitHubSyncSchedule`, a one-time seed guard rather than anything a captain sets. A nav row that opens nothing is a control that lies about what it does; `CredentialVaultSidebar` already made the same call about the reference's own `Favorites`/`Recently deleted` rows. The MANAGE section stays, so a real preferences surface has an obvious place to land.
- **A sidebar filter is not the filter dropdown #406 turned down.** That decision stands on its own terms (a dropdown asks for an interaction to reveal what a section header already states). A sidebar is always visible and carries each collection's live count, which is the thing a dropdown could not say. `StatusFilter` is deliberately a separate type from `Group`: `.active` spans two groups, and collapsing them would make "Active" mean "healthy".
- **Counts are "what matches under the current search", so typing has to move them** - the same contract `CredentialVaultSidebar.setCounts` already carries. They are counted off the very array the rows render, so a count and its list cannot disagree within a frame.
- **Verified** by real off-screen renders of the real mounted page at 1180/1512/1900 and on `dusk`/`helm-light`, driving each filter through its **real** row click. **Five injected regressions each reproduced by name** (scripted file copies, never `git stash`): the row re-capped (which reported the captain's own symptom - 377pt stranded at 1512, 765pt at 1900), the filter made a no-op, Run History latching as a filter, an inert Preferences row, and counts read from the store rather than the search.
- **A probe that calls `ThemeManager.setTheme` must save and restore `fm.themeID`** - this one did not on its first run and left the self-test domain on `helm-light`, the exact poisoning this file already documents. The captain's real domain is `com.manjesh.grandline.native`; the self-test domain is `GrandLine`.

## Forms, feedback, overlays, icons and type (UI modernization audit F, G, H, I, J)

**Fifteen findings of `data/grandline-ui-modernization-audit/report.md` §3F-§3J, shipped as five stacked PRs** (#377 F, #378 G1/G2/G4, #379 G3, #380 H, plus this one for I and J) - the fourth rollout batch after A1-A3 (#374), B1-B5 (#375) and C/D/E (#376). Read §3F-§3J and §6 before extending any of it. What is worth carrying forward:

- **G3's keep/migrate line is a rule, not a list, and the rule is where the safety lives.** Thirty `NSAlert` sites; **22 became `HelmConfirm`, 8 kept the system alert** - the four `CommandRiskConfirmation` gates, the herdr restart, the app self-update, and the two `beginSheetModal` sites. The test is "a command or a binary is about to execute outside this app's control, where the app cannot undo the consequence" - those keep the OS's own voice, because a themed dialog is this app *speaking*, and for those it is the OS that is about to act. Every migrated site keeps its exact Return/Escape mapping through `confirmIsDefault`. **A pre-existing cross-site inconsistency was found and deliberately not fixed**: ten sites let Return complete an irreversible action. Changing that is a captain decision about risk posture, not something to slip into a restyle.
  - **An `NSButton` holds exactly one `keyEquivalent`, and that broke Escape.** Giving Cancel the Return key on a `confirmIsDefault: false` dialog silently overwrote its Escape, so the whole class of "the safe answer is the default" dialogs could not be dismissed. `HelmConfirmView` carries a hidden zero-sized escape button instead. Caught by the new suite before shipping, which is the entire reason a migration this size needed one.
  - **`_ = HelmConfirm.confirm(…)` defeats a "the result is consumed" guard**, because it contains `" = "`. The guard rejects a `_ =` prefix explicitly.
  - Behavioural coverage is split honestly: `.cancel` is driven at every reachable site; `.confirm` only where the effect is safe headlessly (a `DestructiveConfirm`, a schedule delete, a runbook delete, a logout). Never for a real git push, a PR merge, a 547MB deletion or a store overwrite.
- **A view's `animator()` proxy does not apply immediately outside an animation context.** `HelmMotion.fade`'s header records it; G1's toast stacking hit it again - `restack` used `entry.bottom.animator().constant` on *both* branches, so the un-animated branch silently did nothing and toasts piled on one spot. Only the branch that genuinely animates may touch the proxy. The same shape broke `UnifiedSearchLayoutSelfTest` (a deferred `window.animator().setFrame` read back as the old height), fixed by tracking the pending frame - which also stopped the palette creeping down the screen on successive keystrokes.
- **I1 and H1 genuinely contradict, and the policy wins.** H1 asks for "destinations use their real artwork/hue" in the ⌘K palette; I1 - the report's own statement of *where each icon language lives* - says "raster app-icons only as page identity ... palette rows use symbol + hue". Both cannot be implemented literally. A palette row is not page identity, and a list of full-colour app squares beside tinted symbol rows is the "five apps" mix I1 exists to end, so the palette takes the hue and not the raster. H1's actual complaint (every action row wearing the same square) is fixed either way. `OverlaysModernizationSelfTest`'s assertion was inverted deliberately.
- **The raster policy is guarded by *use shape*, never by a list of allowed files.** `RailDestination.drillHeaderArtwork` is the one door to the raster set, so the rule is what a reader may do with it: hand it to a component as `artwork:` (the drill header, the canvas card's gradient tile, D4's empty-state watermark - the page's own identity filling its own empty area). Handing it straight to an `NSButton` or a row's image view is the violation, and it is the one that actually happened twice. A filename allowlist would need editing every time a page adds an empty state, and every edit is a chance to wave a real violation through.
- **I2: there are three equally valid ways to state a symbol's weight** - build it with a `SymbolConfiguration`, chain `withSymbolConfiguration`, or set `NSImageView.symbolConfiguration` on the view. The guard accepts all three and fails only on a symbol that states none, because that one renders at the view's default and looks like a deliberate light glyph rather than an oversight. `HelmSymbol.weight(for:)` caps at `.bold` - SF Symbols has no `.heavy`.
- **J1 retires the Georgia serif outright.** `HelmType.Voice.serif` is `.display` on the rounded face (same 22pt, so no call site reflows), Fleet's greeting moved to `heroTitle()` - the finding's own named site, and the literal "same words, two voices" defect against the canvas greeting one click away - and **`ShiftFont.serif` is deleted rather than left unreferenced**. `checkPageTitleVoice` was inverted: it used to assert the serif was reachable *only* through `pageTitle(.serif)` and now asserts it is reachable from nowhere at all. The lock screen, the one place the finding would have kept a serif, never had one.
- **J2's row-height sweep needed the fit check widened, because its scope was narrower than the finding's blast radius.** `TextScaleRowHeightSelfTest` measured one maximal `HelmAccentRow` shape and asserted it only against the four lists that share a 78pt base - so a Review PR row (64, no meta line), a Fleet log row (60, no chip) and a board card (81, chip *below* the body) had no fit coverage at all. Each is measured in its own shape now; asserting all seven against one number would be either vacuous or wrong.
  - **Measure a row in the shape its list actually renders, read off the cell's own `configure`.** The first Fleet-log fixture handed it a `meta:` line it never renders and reported the list 17pt short - a fixture bug wearing a layout bug's clothes. Checking against the pre-bump tokens is what exposed it (76 vs 60 *before* J2, so the "regression" pre-dated the change).
  - **A board card now needs exactly 81.0pt and is given exactly 81.0** - one point of shrinkage trips the check. J2 consumed that row's headroom; a further type bump clips it.
  - `LogErrorGroupListView`'s documented pre-existing shortfall went 18pt -> 19pt at Default. Still NOTE'd, still not fixable by a constant (its sibling correlation row wraps).
- **Four failures on CI's window-backed lane that every developer machine passes, and each has a transferable cause.** `main`'s windowed lane was 61/0, so all four were this rollout's - but only two were app defects.
  - **A GitHub runner has Reduce Motion ON.** H4's parallax check read `driftDurations` off the two wave layers with the setting untouched, so on a runner it measured GL-16 *working* - `startAnimationsIfNeeded` deliberately attaches neither drift there - and called it "no parallax". Any check that measures an animation must pin `HelmMotion.reducedOverrideForTests` rather than inherit the host's setting; pinning it also makes the *reduced* half assertable, which is coverage such a check usually lacks.
  - **Bucketing a coordinate has edges; cluster instead.** F3's swatch-grid check rounded each y centre into a 4pt bucket and reported "3 row(s), want 2" for a real two-row grid - two swatches on one row split whenever they straddle a bucket edge, and `NSButton.alignmentRectInsets` guarantees they sit a fraction apart. No bucket size fixes it. Group centres that are *near each other*, which has no edge and is what "distinct rows" means.
  - **`Expression N unable to find variable … in engine 0x0` means you forced layout on a view with no window.** `ConsoleController.setSRELeadPaneOpen` ran `NSAnimationContext.runAnimationGroup { view.layoutSubtreeIfNeeded() }` unconditionally, and it is reached from `applyTheme` via `ThemeManager.observe`'s **synchronous fire at registration** - i.e. inside `loadView`, before the view is in a window. It crashed a whole suite (SIGABRT) on a slower host and never reproduced locally. **Guard a forced layout pass on `view.window != nil`**: with no window the constraint constant alone reaches the same geometry, and an animation nobody can see is not worth a crash. This generalises to every `layoutSubtreeIfNeeded` reachable from a theme observer.
  - **A frame already scheduled when visibility flips still runs.** The Whiteboard's display-gating check demanded exactly 0 frames while hidden; that feature's own notes record 1 as correct. `<= 1` keeps the assertion real (an ungated page ticks ~30fps).
- **`grep -c` exits 1 when the count is zero**, which short-circuits a `cmd | grep -c error: && run-the-test` harness and reports an injected regression as "did not reproduce". Use `grep -q error: ||`. One R8 injection was written off as slack before this was spotted; the check was actually pinning the value to the point.

---

## UX15 - the two theme families: measured, and deliberately not closed

Full review #3's UX15: "Segmented tabs, module cards, icon rows and hover
states differ between the Daylight family and the 12 legacy palettes (UI13,
B7). A captain who switches between `catppuccin-latte` and `dusk` gets two
apps. Either finish extending the Daylight recipes to the legacy palettes (the
§3K option not taken) or retire the legacy palettes to a 'classic' setting."

The `fm/grandline-audit3-ux-fixes` batch (UX1-UX15) **measured this and did not
attempt it**, on the brief's own instruction not to leave the app in a third,
inconsistent state. This section is the measurement, so the follow-up does not
have to re-derive it.

### The size of the gap

`theme.isDaylight` is the branch. Every occurrence is a place where the two
Daylight palettes get one recipe and the twelve legacy palettes get another.

**143 branches across 36 files.** By file:

| Branches | File |
|---|---|
| 25 | `HelmDesignSystem.swift` |
| 15 | `HelmForm.swift` |
| 11 | `UnifiedSearch.swift` |
| 10 | `DaylightBarController.swift` |
| 8 | `HelmDaylight.swift` |
| 7 | `SettingsController.swift` |
| 7 | `LogAnalyzerViews.swift` |
| 4 | `ShiftImageAttachmentWell.swift`, `HelmUIComponents.swift`, `HelmModuleCard.swift` |
| 3 | `ToolsController.swift`, `SRELeadChatView.swift`, `KubernetesViews.swift`, `HelmInput.swift`, `HelmDrillHeader.swift`, `HelmConfirm.swift` |
| 2 | ten files |
| 1 | nine files |

### The two options, priced

**Extending the Daylight recipes to the legacy palettes** is not 143 edits. It
is 143 *design decisions*, each of which then has to hold across twelve
palettes in both light and dark registers, and each of which
`FM_RUN_CONTRAST_TESTS` will sweep. The Daylight recipes are built on
`DaylightTokens` - a token layer the twelve palettes do not have - so most of
these are not "apply the same colour", they are "decide what this token means
for a palette that was never designed around it".

It is, however, **strongly front-loaded**, which is the useful finding here:
the top five files are 69 of the 143 branches (48%), and four of those five are
shared components rather than pages. Closing `HelmDesignSystem`, `HelmForm`,
`UnifiedSearch` and `HelmDaylight` would close roughly half the gap and would
do it in the components every page already renders through - which is where a
captain would *notice* it. That is a plausible first slice for a dedicated
task, and it is a much better shape than working down the list by page.

**Retiring the twelve to a "classic" setting** is cheaper in code and is not
this task's call to make. It removes twelve themes the captain may be using,
and the selection is persisted per-captain (`fm.themeID`) - so it is a product
decision about what the app offers, not a refactor. It also interacts with
`FM_RUN_CONTRAST_TESTS`, which currently sweeps every theme × every tint and is
one of this repo's better guards; shrinking the theme set shrinks what that
sweep proves.

### The recommendation

**A dedicated task, taking the extend option, in component-first slices** -
starting with the five files above rather than with any page. The retire option
should not be taken without the captain saying so, because it is a decision
about the product rather than about the code.

Two things that are *not* blockers and are worth knowing:

- Nothing here is broken. Both families render, both clear the contrast floor,
  and `FM_RUN_CONTRAST_TESTS` sweeps both. The finding is about coherence, not
  correctness - which is exactly why it is safe to defer and wrong to rush.
- The branch count is a fair proxy for the gap but not a perfect one. Some of
  the 143 are a single colour; a few (`DaylightBarController`'s, `HelmForm`'s)
  are whole alternate layouts. A slice should be scoped by reading the
  branches, not by counting them.

## One card may leave its row's height tie, and only that card

`fm/grand-line-home-canvas-claude-height-isolate`.

#478 redesigned the Claude usage card as a sectioned usage report, which made
it taller.
`HelmResponsiveGrid`'s `equalHeights` then pulled Morning briefing and Fleet up
to match it, so two cards whose design had not changed rendered the same content
in a taller box.
The captain's decision: there is no standard card size here.
Some cards legitimately need more room than their neighbours, and only the card
whose design changed should change size.

`DaylightModule.sizesToOwnContent` is the opt-out - `true` for `.claudeStatus`
and `false` for every other module - threaded into
`HelmResponsiveGrid.spanningRows` as an `exemptsHeightTie` closure.
The tie itself is unchanged for every ordinary row, which is the point: the
`>=` required plus `==` at 499 pair is what stops a shorter neighbour squashing
a taller card's body, and that behaviour was never the problem.

### What the exemption actually removes, and the two things that surprised

The first attempt simply left the exempt card out of `tieHeights`. That is not
enough, twice over, and both halves were measured rather than reasoned.

**An untied card is still stretched by the row.**
Measured on the real home canvas at 1512x950: with Claude left out of the tie,
Fleet still rendered 171pt in a 171pt row.
An `NSStackView` stretches an arranged subview whose own height preference is
weak, and a card's is priority 1 (`HelmModuleCard`'s `bodyHug`).
So the remaining cards need a reference the exempt card cannot inflate - a
zero-width `NSLayoutGuide` pinned to the row's top-leading, carrying the same
`>=`/`==` pair plus a `columnHug` (251) collapse that pulls it down onto the
tallest *tied* card's own content.
Without the collapse the guide floats up to the row again.

**An untied card loses the row's anti-squash protection.**
This is the one worth remembering.
A row stack resists clipping its content at 750 and hugs it at 250, and it is
the card's own `== row` tie at 499 that transfers that protection to the card.
Drop the tie and a card body whose vertical resistance is below 250 - which
`bodyHug`'s comment already records - gets squashed.
Measured in the suite fixture: a peek-list card rendered its 86pt body into a
68pt area, clipped, the exact numbers from `bodyHug`'s own note.
So the exempt card keeps the tie's required `>=` (the row still grows to it)
and gains a required floor at its own `fittingSize.height` in place of the 499
`==` it loses.
It does not get the `==` back, because that is the half that would drag it to a
neighbour's height.

The asymmetry that follows is deliberate and stated at the call site.
A floor is not a ceiling, and the stack stretches an arranged subview at 250, so
an exempt card that is *shorter* than a tied neighbour is still stretched to the
row.
That is the harmless direction (the row is already that tall, so nothing clips),
and the case the exemption exists for is the opposite one.

### Measured

Real home canvas, 1512x950, before and after, card heights in points:

| card | before | after |
|---|---|---|
| Morning briefing | 124 | 124 |
| Claude usage | 171 | 171 |
| Fleet | 171 | **124** |
| Merge queue | 141 | 141 |
| Health | 141 | 141 |

Nothing clipped at any card: every body's content height equals or is below its
area. Merge queue and Health share a row with no exemption and are still tied to
each other at 141, which is Health's own content.

`DaylightModuleSelfTest.checkAnExemptCardSizesToItsOwnContent` is the guard, and
it was confirmed against three separate injections - removing the exemption from
`.claudeStatus` (fails by name, and reproduces Fleet at 171 on the real canvas),
making `spanningRows` ignore `exemptsHeightTie` (fails on the stretched
neighbour), and dropping the exempt card's own floor (fails on the clipped
body).
Its fixture's discriminating-power guard is measured on the two rows that carry
no exempt card, so it stays a statement about the fixture even when the fix is
broken.

## `HelmModuleCard`'s header status column (`fm/grandline-claude-widget-refresh-shift`)

The captain reported that the Home page's Claude widget moved its "Near spend
cap" chip and its "Updated just now" caption sideways every time he pressed the
card's own Refresh.
He sent two screenshots taken seconds apart: in one the chip sat well clear of
the Refresh button, in the other it was almost touching it.
He described it as the status "getting toggled off between left and right".

### What it actually was

Not the Claude card's content, and not the refresh path.
It was the shared component's header, and the mechanism is one this file's
gotcha catalogue already describes in another form.

The header row is `[tile, textStack, statusColumn, actionButton]` at
`distribution = .fill`.
The status column was a **vertical** `NSStackView` holding the chip and the
caption, and it declared `setHuggingPriority(.required, for: .horizontal)` with
a comment saying that was what stopped it absorbing the header's slack.

It is not.
A vertical stack's *width* is a cross-axis size, and a vertical stack does not
give itself a required width from its arranged subviews - it expresses "as wide
as my content" as a **preference** in both directions.
Measured three ways in an off-screen probe on a real hub:

- The required cross-axis hug did not stop the column absorbing **670pt** of a
  849.5pt card's header.
- A `width == 0` ceiling at `HelmDaylightPriority.columnHug` (251) collapsed the
  column to **0pt**, with the chip hanging 95pt past the Refresh button - so the
  stack's own trailing-alignment constraints are not required-strength either.
- Adding `leading >=` floors from the chip and the caption to the stack changed
  nothing, because the alignment those floors were meant to back is the part
  that yields.

So the status column and the text column beside it were both yielding at
`.defaultLow`, and the header's leftover width landed on whichever one Auto
Layout's own tie-breaking picked.
That is gotcha (10)'s "can differ between rows and between runs with no code
change", and `HomeCanvasController.render` rebuilds every card on every render,
so the tie was re-rolled on every refresh.

### Measured, on the captain's own page

A real `HomeCanvasController` in an `OffScreenProbe` window at 1512x1000, the
Claude widget's own Refresh driven five times, frames read in the card's space:

| state | text column | status column | chip x | gap to Refresh |
|---|---|---|---|---|
| broken (most rebuilds) | 53.5 | **670.0** | 123.5 | **575.0** |
| correct (the rest) | 616.5 | 107.0 | 686.5 | 12.0 |

12.0pt is `HelmMetrics.s3`, the header row's own spacing.
The broken state also left the chip and the caption pinned to the *leading* edge
of that 670pt column, which is why the captain saw the chip on the left with a
wide gap before the button.

A second, quieter defect fell out of the same measurement: in the *correct*
state the caption's right edge was 13pt short of the chip's, so the column was
never actually right-aligned, whichever way the tie went.

### The fix

The status column is a plain `NSView` with its own constraints now.
Every visible member is pinned to its trailing edge and floored against its
leading edge at `.required`, and the column itself prefers `width == 0` at
`columnHug` (251).
That makes it exactly as wide as its widest visible member and makes the text
column the one thing in the header that absorbs slack.
The ceiling is deliberately under 500: a width ceiling above it is a window
floor (gotcha (13)).

The vertical arrangement the stack did for free - including taking a hidden
caption out of the layout - is spelled out in `applyStatusColumnLayout`, which
picks one of four pin combinations from what the content carries and hides the
column when it carries neither a chip nor a caption.

### Which change introduced it, and which one exposed it

The ambiguous shape arrived with the Claude usage card's redesign (#478), which
is also what added `Content.headerCaption`; the stack's six lines are
byte-identical between #478 and the fix.
#492's 12-column dashboard did not touch it - it widened the Claude card to
~850pt, which is what turned a small drift into a 575pt jump.
The new suite's direct-card case reproduces the defect at 420pt, 602pt and
849.5pt alike, so this predates #492 in every sense.

### Verified

`FM_RUN_MODULE_CARD_HEADER_TESTS` is the guard, in two deliberately different
shapes: the component swept over four card widths and both caption states, and
the captain's own page driven through four real refresh cycles plus two passive
renders.

Confirmed to catch the regression by injection - the old vertical stack put back
with the test surface left in place, which fails both cases by name at every
width on every run ("the status column should be exactly as wide as its widest
member (107.0pt), got 573.0pt", "the chip should sit 12.0pt before Refresh, got
575.0pt").
The fixed build passes 3/3 runs.

What was verified by a real geometry probe rather than only by the suite: the
root cause itself, all three failed fixes above, and the before/after table.
`screencapture` does not work from this shell, so there is no screenshot of the
captain's own instance - the evidence is resolved `NSView.frame`s out of a real
layout pass in a real window, which is this repository's documented substitute.

## Hover, press and entrances that really ease, and one motion table (polish report P1, P8, P10)

The Grand Line vs Automic Vault polish report (2026-10-16) found that the app's hover and press feedback was written to ease over 120ms and never did.
Its own probe predicted the cause and the fix: the layer properties were written inside a plain `runAnimationGroup` (or a `CATransaction` duration), which a view-backed layer ignores, and `HelmMotion.animateLayers` sets `allowsImplicitAnimation`, which would make them animate.

### What it actually was

The first half was right and the second half was not.
Measured on macOS 26.7 in a real window: inside a context with `allowsImplicitAnimation = true`, AppKit's view-backed layer delegate answers no action at all for `backgroundColor`, `borderColor`, `borderWidth`, `shadowOpacity` or `transform`.
It supplies one only for `opacity`, `cornerRadius`, `shadowRadius`, `shadowColor`, `bounds` and `position`.
So routing the sites through the old `animateLayers` left eleven of the sixteen failing checks still failing, and the field focus glow (F1, the primitive's first caller) had been popping all along: it animated the glow's radius and colour but not its opacity, which is the property that makes it appear.

The same flag was behind every layer travel the app has.
The page change's 10pt slide, the ⌘K palette's and All Destinations' scale, the toast's rise and dismiss, the dictation HUD's pop, the form sheet's entrance and the bar's scroll-edge shadow each ran only their fade.
`BarNavigationModernizationSelfTest` asserted "an animation exists on the incoming page" and was green because the fade alone satisfied it - measured, the page's keys were `["opacity"]`.

One more thing the comments had wrong: a view-backed layer anchors at `(0, 0)`, its bottom-left corner, not at its centre.
`HelmForm`'s sheet entrance said so in a comment and relied on the opposite.
Every press compression shrank the control towards that corner - 10pt off-centre for a 200pt view at 0.9 - which nobody could see while it snapped.

### The fix

`animateLayers(on:)` now takes the layers it covers.
It snapshots their animatable properties, runs the body with actions disabled, and adds an explicit ease-out `CABasicAnimation` for each property whose model value changed, starting from the presentation value when an earlier one on the same key is still running.
That needs no delegate, no window and no run-loop turn, which is also what lets a suite read the animation keys straight after the call.
`HelmMotion.centredScale` composes a scale about the layer's real centre, and every press and every entrance scale uses it.
`HelmButton` gained the `highlight(_:)` entry `DaylightBarIconButton` already had, so Space and Return on a focused button show the press as well.

`allowsImplicitAnimation` stays in three places, by name, because there it animates a layout pass (frames, which do have actions): the Kubernetes describe drawer, the SRE Lead pane and the toggle knob.

### The motion table

The report counted nine UI durations in use, two of them tokens.
There are three now, in `HelmMotion.swift`'s header with the rules for which primitive to use:

- `stateDuration`, 0.12s - a control changing state where it stands.
- `moveDuration`, 0.18s - something travelling, or one surface changing over to another.
- `springDuration`, 0.25s - an arrival on the spring, or a first-appearance rise.

Retimed by the migration, each within 0.06s of what it was: the press (0.09 to 0.12), the module card lift (0.14 to 0.12), the scroll-edge hairline (0.14 to 0.12), the bar's scroll-edge shadow (0.16 to 0.12), the toggle knob (0.16 to 0.18), the palette and All Destinations entrances (0.15 to 0.18), the HUD hide (0.2 to 0.18) and the row entrance (0.22 to 0.25).
The theme crossfade keeps K3's 200ms, and the ambient loops and a toast's dwell time keep their own numbers, each as a named exception.

The report suggested putting the table in AGENTS.md.
It lives in `HelmMotion.swift` instead, because this task's brief keeps AGENTS.md to corrections, and the source file is where a person reaching for a duration is already looking.

### Verified

- `FM_RUN_HOVER_PRESS_EASING_TESTS` (window-backed) reads `layer.animationKeys()` after each real entry point - `mouseEntered`, `highlight(_:)`, the press path, `HelmInputSurface.apply` - in both Reduce Motion states, and asserts the end state and the centring.
  On `9871bcd` it failed 16 checks.
- `FM_RUN_MOTION_TABLE_TESTS` (pure logic, the blocking lane) asserts the table, fails on a literal UI duration or a stray `allowsImplicitAnimation`, fails on an exception that no longer matches anything, and drives `animateLayers` on a plain `CALayer`.
- Confirmed by injection: the old implicit `animateLayers` fails 13 easing checks, 6 primitive checks and F1's check in `FM_RUN_FORMS_MODERNIZATION_TESTS`; a bare scale fails the centring check; a stray `ctx.duration = 0.3` and a stray flag each fail the table suite by file and line; the old page slide fails B4 with keys `["opacity"]`.
- Tour-lab renders of Home, Settings and the bar at 960x620, 1100x720 and 1512x950 in Daylight and Dusk are pixel-identical before and after, so no resting layout moved.

Not verified: the motion itself on a real display.
An off-screen render cannot show an animation, and this shell has no Screen Recording grant, so the evidence is the animation objects on real layers in a real window, not a recording.

### P10 - the process rule this report asked for

For any visible UI change, compare two or three variants on a review board before building, then attach tour-lab renders at three window sizes (the minimum 960x620, 1100x720 and 1512x950) in both theme families to the pull request.
Automic Vault's own design habit is the source: variants on the same illustrative data, a direction picked, then a native build checked at three sizes.

## Panels and pages that move both ways, and keep the captain's place (polish report P3)

The polish report found that the bar's dropdowns, `HelmConfirm` and Quick Capture appeared and vanished in a single frame, that a page change faded the incoming page in but hid the outgoing one at once, and that fourteen pages scrolled back to the top on every visit.

### What changed

- `HelmMotion.fadeIn(window:)` and `fadeOut(window:stillClosed:orderOut:)` fade a panel window on the motion table's move duration, instantly under Reduce Motion.
  A leaving window stops taking clicks the moment it starts fading, and is ordered out only once the fade lands - unless the owner reopened it, which `stillClosed` reports.
- `HelmBarPanel.isShown` is now the panel's logical state and flips the moment `show` or `close` is called, while the pixels fade.
  It also requires the window to be on screen, because `AppLockGate` orders a secondary window out behind its owner's back.
- `HelmConfirm` runs a modal session, where a window `animator()` is not promised to advance, so its entrance fades the content layer through `HelmMotion.fadeInContent(of:)`, an explicit Core Animation animation.
  Its exit uses the window fade once the session has ended.
- Quick Capture's three exits go through one `dismiss()`.
- `PageCrossfade` lays a hit-transparent picture of the outgoing page over the body and fades it out - `ThemeTransitionCoordinator`'s technique, and the snapshot view is now shared (`HitTransparentSnapshotView`).
  It is skipped for a navigation to the page already showing, under Reduce Motion, and over a visible `WKWebView`.
  Like the theme crossfade it is installed by `applicationDidFinishLaunching` only, so suites that mount a shell keep measuring a plain cut.
- `HelmScrollMemory` keeps a page's scroll position across a visit elsewhere.
  "Unless its data changed" is one signal for every page: the scroll document's height when the page was left.
  Same height, same offset; otherwise the page scrolls to the top as before.
  AppKit sends `viewWillDisappear` when the shell hides a page (measured), which is where the offset is recorded.

### Verified

`FM_RUN_PANEL_AND_PAGE_MOTION_TESTS` (window-backed) drives the fades on real windows, the bar panel's synchronous state in both Reduce Motion states, the crossfade on a real shell, and Settings keeping y 120 across a visit to Updates.
Quick Capture and `HelmConfirm` are covered as primitives plus source guards, because Quick Capture positions itself on the real main screen and `HelmConfirm` is modal, and neither belongs in a window-backed suite.
Confirmed by injection: the old instant close, a page with an unconditional `scrollToTop()`, and a `show(_:)` with no crossfade call each fail by name.

Not verified: how the fades look on a real display.

## Refresh in place instead of rebuilding (polish report P2)

The polish report found that most of this app's lists were an `NSStackView` emptied and refilled on every refresh.
Home rebuilt its whole grid on every render and every visit, Fleet rebuilt its stat tiles and task rows, and the Tasks board, the notification list and the compact popover rebuilt their rows.
A rebuilt row loses its hover, its keyboard focus and anything typed into it, re-solves its constraints, and makes the list flash.

### What changed

- `HelmKeyedRows` is the one reconciler for that shape.
  Rows are keyed by a stable id.
  A key still in the list keeps its row and is updated in place, only a new key builds a row, and only a key that left removes one.
  Rows are moved only when their order changed.
  After the first fill, a new row fades in on the motion table's state duration (instant under Reduce Motion).
  A row that leaves goes at once, so the stack's arranged subviews always match the data synchronously, which is what suites and the key view loop read.
- The `update` closure must configure a row completely from its item, because it runs for new and kept rows alike.
  That is what makes "updated in place" and "built fresh" render the same.
  So each row type that lacked one gained a `configure`: `NotificationRowView`, `CompactTaskRowView` and `CompactNoteRowView`.
  `HelmStatTile` gained `setSymbol`.
- A kept row under the pointer has to keep its hover-dependent state, so `HoverHighlightView.isHovering` is now readable (`private(set)`).
  `NotificationRowView.configure` uses it to keep its hover action showing.
- Handlers on a kept row must not capture a stale item.
  The board and the compact rows capture only the id, which is their key.
  The notification row's handlers are reset in `configure`, and an expanded children block looks its child up by id at click time.
- Home is not a list, so it does not use the reconciler.
  `HomeCanvasController.rebuildGrid` records a `GridLayoutKey` (space, modules, dashboard or shelf, width, the hub's height, and the shelf's height-exempt cards' own heights).
  A render with the same key reconfigures the existing cards and moves the hub's own-height constants with the content.
  Anything else rebuilds as before.
  The hub's data-dependent decisions (Fleet's note, Health's service list, the Merge queue's row count) moved into one `dashboardPlan`, measured from probe cards, so a build and an in-place refresh agree on every number.

### Measured

Median wall time of one refresh, 30 refreshes each, debug build, off-screen windows:

| Surface | Before | After |
| --- | --- | --- |
| Home (a fleet refresh, demo data) | 146ms | 122ms |
| Fleet (12 in-flight tasks, one changes) | 51ms | 16ms |
| Notifications (20 entries, one changes) | 70ms | 29ms |
| Tasks board (3 lanes of 8 cards, one changes) | 71ms | 10ms |

Home's in-place refresh still spends about 70ms in the plan's probe-card measurements.
Reusing one measuring card for all of them was tried and was slower (about 105ms), because reconfiguring a card that already has a body costs more than building a new one.

### Verified

`FM_RUN_KEYED_REFRESH_TESTS` (window-backed) asserts identity, not timing: the same card and row objects survive a real refresh, show the new data, and a new or removed item gets or loses its own row.
Home's case also asserts that its in-place grid lays out exactly like a fresh build, card by card.
`NotificationCenterRedesignSelfTest`'s PF3 check used to assert that a real change rebuilds the list, and now asserts that the new entry gets its own row and the rows already listed are kept.

Confirmed by injection:

- Home's own-height constants left unchanged on an in-place refresh: two cards' frames differ from a fresh build (469 vs 164pt, 429 vs 124pt tall).
- A fresh reconciler per refresh (the old rebuild), in Fleet's needs-you list, the notification list, the board and the compact panes: each fails its identity checks by name.
- The notification row resetting its hover in `configure`, the needs-you button not flipping to Cancel, and a compact row not taking its new model: each fails by name.

Tour-lab renders of Home, Home after `demo refresh`, Fleet with an open reply, and the Tasks board, at 960x620, 1100x720 and 1512x950 in Daylight and Dusk, are pixel-identical before and after, and so is every `measurewindow` reading.
Not verified: how a new row's fade looks on a real display, and the notification and compact popovers in a real `NSPopover`.

`NotificationRowInteractionSelfTest` was already flaky before this change: it failed 1 time in 25 under CPU load on `1e75b79`.
On this branch, under the same load, it failed 9 times in 25.
Instrumenting its click helper showed why.
The helper stopped pumping events after the first quiet 50ms, so under load a posted click could still be queued when the case read its result.
That click then landed in the next case and failed whatever that case checked.
A new row's fade adds main-thread work, which made a quiet 50ms come round sooner.
The helper now pumps until its own click has been dispatched, with the deadline only as an upper bound: 0 failures in 25 under the same load.
The assertions are unchanged, and a row whose click does nothing still fails "a real click on the row body marks it read".

### Found by CI: Home did not follow its clip view

The first CI run of this branch failed `KeyedRefreshSelfTest`'s fresh-build comparison.
The in-place cards were 380pt wide and a fresh build's were 375pt, in every column.
The runner's scroller became a legacy scroller after Home had rendered, which narrowed the clip view by a scroller's width (1172pt to 1155pt of grid) without resizing the window.
Home only re-laid its grid on a window resize, so the grid stayed too wide, under the scroller track, until the next render.
That was already true on `main`, and the comparison exposed it.

Locally the same thing was hidden by luck.
Home's resize observer is registered for every window, and a bar panel resizing elsewhere in the process happened to re-lay Home's grid.

The fix has two parts.
Home's resize handler now acts only on its own window's resize.
Home also observes its clip view's frame and re-lays the grid on the next main-queue turn, through the same staleness check.
`KeyedRefreshSelfTest.checkHomeFollowsAClipWidthChange` switches Home's scroller to legacy after a render and allows one main-queue turn.
Without the clip observer it fails with CI's own numbers, "the grid is still 1172.0pt wide in a 1155.0pt container".
The refresh case pins the legacy style before seeding, so a runner switching style mid-case cannot cause a legitimate rebuild inside the refresh it measures.

`HomeFitSelfTest`'s right-edge check expected "the window less the page gutter".
It failed on `main` as well as here when run with `-AppleShowScrollBars Always` (an argument-domain setting for that one process), off by exactly the 17pt a legacy scroller takes.
It now expects the clip view less the page gutter, and a width-blind in-place path still fails it in both scroller modes.

## Increase Contrast and Reduce Transparency (polish report P7)

The app read Reduce Motion through `HelmMotion.isReduced` and ignored the two other settings in Accessibility > Display.

### What changed

- `HelmDisplayAccessibility` (in `HelmMotion.swift`) reads Increase Contrast and Reduce Transparency, fresh every time, with test overrides.
- Under Increase Contrast, the shared edge tokens go to full strength: `HelmCard.borderAlpha` and `dividerAlpha`, `HelmAccentRow.borderAlpha` and `HelmField.borderAlpha`.
  The shared edge colours also step 40% toward the theme's ink (`strengthenedEdge`): the card outline, the card divider, the flat-row border, the field border and the side-panel edge.
  Daylight's edges were already at full alpha, so alpha alone would have changed nothing there.
- Under Reduce Transparency, the bar drops its material and paints its opaque surface, as it already did on the legacy palettes.
  Every other `NSVisualEffectView` is left to AppKit, which renders a material opaque under this setting by itself.
  The bar is the one place a translucent tint sits over a material, so it has to choose.
- `ThemeManager` re-fires every theme observer when the display options change, through the same `reapplyCurrentTheme` a text-size change uses.

### A dead observer, twice

macOS posts `accessibilityDisplayOptionsDidChangeNotification` to `NSWorkspace`'s own notification center.
The dictation HUD and the lock screen both observed it on `NotificationCenter.default`, where it never arrives.
So toggling Reduce Motion with either one showing did nothing until the next state change.
Both now go through `HelmDisplayAccessibility.observeChanges`, and a source guard fails the run on an observer of this notification on the default center.

### Verified

`FM_RUN_DISPLAY_ACCESSIBILITY_TESTS` (window-backed) asserts what is painted, in both states of each setting:

- 78 edges (card, field and side panel in all 26 palettes) are opaque and measurably stronger against their surface under Increase Contrast;
- the Daylight bar shows its material and a 0.72 fill normally, and hides the material with an opaque fill under Reduce Transparency;
- a mounted module card repaints its edge from the `NSWorkspace` notification alone;
- no source observes the notification on the default center (it found the lock screen's).

Confirmed by injection: no strengthening, a bar that ignores Reduce Transparency, and a `ThemeManager` with no observer each fail by name.
Not verified: the system settings themselves, which no API can set, and how the strengthened edges look on a real display.

## Keyboard parity for hand-built lists, panels and sheets (polish report P5)

### What changed

- `HelmListNavigation` moves the keyboard between a hand-built list's rows on Up and Down, the way a table does.
  A focused `HoverHighlightView` row handles Return and Space itself and passes every other key up the responder chain, so the list that owns the rows sees the arrows.
  It moves to the previous or next row that can take the keyboard: the row itself, or its first focusable descendant.
  At either end the key is consumed and nothing moves, as in a table.
  A modified arrow (Command-Down and so on) is left alone, and the arrows' own Fn and numeric-pad flags are ignored (gotcha (21)).
- `HelmFlatList` uses it, which covers Home's Needs Attention list and Weekly Review's pushed-back list.
  A module card's peek rows sit in a `HelmKeyboardListView`, which covers the Merge queue and every other peek list.
- **Home's attention rows could not take the keyboard at all.**
  `HelmAccentRow.onClick` drove only the row's own click recognizer, so its inner `HoverHighlightView` was never activatable.
  Its only other targets were buttons, which macOS leaves out of the Tab order unless Full Keyboard Access is on.
  `onClick` now also sets the card's `onAccessibilityPress`, so every clickable accent row takes Tab focus, answers Return and Space, and can be pressed by VoiceOver - GL-16's rule for a clickable row.
- Escape on every `HelmBarPanel` and the default and cancel keys on every `HelmFormSheet` already worked.
  They were never asserted through a real key event, so they are now.

### Verified

`FM_RUN_KEYBOARD_PARITY_TESTS` (window-backed) sends real key events through the window's own dispatch:

- a `HelmFlatList`: Down, Down into a nested focusable control, clamped at the end, Up, then Return and Space pressing the focused row, and Command-Down left alone;
- Home with the tour's realistic data: four attention rows and thirteen Merge queue peek rows, in both directions;
- a `HelmBarPanel` closing on Escape, with and without a field focused;
- a form sheet's Save on Return (and on Command-Return where the sheet asks for it) and Cancel on Escape, through `performKeyEquivalent`;
- a source guard that all twelve form sheets take their footer, and so their keys, from `setFooter`.

Confirmed by injection: no arrow handling in `HelmFlatList`, a plain view for the peek list, and an `onClick` that does not set the press each fail by name.
Not verified: VoiceOver itself, and Tab order with Full Keyboard Access on.

## The density rule: bounded summaries (polish report P4)

The report counted 21 Merge queue rows on Home and about 17 controls in the bar.

### What changed

- `HelmModuleCard.Content.setBoundedPeekRows(_:total:limit:)` is the rule in one place.
  A card shows at most its row budget (`maxPeekRows`, or 2 where a card already chose two).
  When it has more than it shows, it says so - "Showing 3 of 12" - with a "View all 12" link.
  The link opens the card's own page: a footer link with no handler of its own now runs the card's `onOpen`.
- Ten of Home's peek cards cut their lists to three or two rows and said nothing: Console, Hosts, Schedules, Notebook, Reading List, Runbooks, Postmortems, Sticky Board, Code Preview and the Command Library.
  All ten now go through the helper.
- The Merge queue already followed the rule.
  On the hub it budgets its rows from the height its column has left and says "Showing 21 of 22" with "All 22 open".
  That height budget is the hub's fit-the-window design (`fm/grandline-home-fit-implement`), and it is also what Automic Vault does ("a row budget computed from the available height").
  A fixed cap there would leave the column's absorber, the Morning briefing, as a tall empty card, so it is unchanged.
- The bar is unchanged, on purpose.
  Its quick-access row is the captain's own configuration (`QuickAccessConfiguration`), capped at six visible tiles with the rest in the overflow menu and ⌘K.
  Review U4 once trimmed it, and the captain had Console, Hosts and Poneglyph restored.
  Moving tiles off it again is the captain's call, not a density default.

### Verified

`FM_RUN_BOUNDED_SUMMARY_TESTS` (pure logic, so it guards CI's blocking lane):

- the helper shows the budget and footers "Showing 3 of 12 / View all 12", draws no footer when nothing is hidden, and honours a two-row budget, read off a real card's painted labels;
- "View all" runs the card's own open through `performClick`;
- a source guard that every peek list on Home goes through the helper or sets its own footer.

Confirmed by injection: a link with no `onOpen` fallback, a helper that sets no footer, and one card reverted to a silent cut each fail by name.

## Real split-view sidebars on seven pages (polish report P9)

Seven pages drew their navigation column as a fixed-width view pinned beside their content: Schedules, Reading List, Notebook, Poneglyph, Hosts, Tasks and Settings.
Automic Vault's `NavigationSplitView` gives the same column a draggable divider, an animated collapse and the Toggle Sidebar command.

### What changed

- `HelmSplitPage` (an `NSSplitViewController`) holds a page's column in its sidebar pane and the page's content in its content pane.
  Each page's column opens exactly where it was pinned, and its content starts where it did: a page whose content sat a fixed distance after the column subtracts the 1pt divider.
- **No sidebar material.** The report suggested `NSSplitViewItem(sidebarWithViewController:)`.
  That item puts the sidebar material behind the pane, which composites against the desktop (gotcha (8)) and drew as a black band in an off-screen render of Schedules, with the column's rows missing.
  So the sidebar is a plain split item, the page paints it (the page ground, or `sidePanelFill` for Settings' band), and `HelmSplitPage` supplies `toggleSidebar(_:)` itself.
- **The divider.** It is clear where the column floats on the page and the gutter separates it, and it is the page's own hairline on Tasks.
  Settings keeps its band and edge views (its suites read both); the edge is hit-transparent so the divider under it still drags.
- **Priorities, measured rather than chosen.**
  The divider moved with the sidebar held at 489 and did not at 495, so the holding priority is 489.
  At the default 250, Settings' two `contentTie` grow ties pushed its column to its 214pt minimum or its 381pt maximum depending on the window width, so those ties sit at `contentGrowPriority` (480).
  `HelmPageSidebar` held its own `208 @ 499`, which pinned the divider against a drag, so inside a pane it yields that preference (`yieldWidthToContainer`).
- **Settings no longer needs `visibleCentreNudge`.** Its scroll area began under the band, so a centred column was nudged half the overlap right.
  The scroll area now starts at the content pane, the clip view's centre is the visible centre, and the column lands on the same points.
- **Tasks' column belongs to its board.** `pageForcesCollapse` puts it away on Weekly Review and brings it back on the board, without forgetting a collapse the captain chose.
- **Toggle Sidebar** is in the Go menu on ⌥⌘S, routed through the shell like Code Preview's ⌘B.
  The system's ⌃⌘S is already Show Hosts here.
- Widths are not saved across launches: `NSSplitView.autosaveName` writes `UserDefaults.standard`, which every suite here must stay out of (`AppDefaults.store`).

### Found on the way, and fixed separately

Two empty states held a one-line sentence at compression resistance 750, and both mattered at the 960pt minimum on `main` as well:

- Schedules' grew the window to 1055pt (`SchedulesRedesignSelfTest` now checks the minimum window holds);
- Notebook's editor overlay squeezed the page tree to 192pt.

Both now wrap to their containers (`letBodyWrapToContainer`).

### Verified

`FM_RUN_SPLIT_SIDEBAR_TESTS` (window-backed) drives the real shell:

- each of the seven pages opens with its column at its old width, and the 960pt window holds on every one;
- the shell's Toggle Sidebar collapses each column, gives the content the room, and reopens it at its width;
- a divider moved to 300pt holds through a window resize and stops at its maximum;
- Tasks puts its column away on Weekly Review, refuses to reopen it there, brings it back on the board, and keeps the captain's own collapse across the trip;
- the command does nothing on a page without a split.

`HostsRedesignSelfTest`'s window-floor sweep now expects two declared 499 columns rather than three, and asserts the nav column's own preference is the yielded one.
Confirmed by injection: the default 250 holding priority, no yield, a dead Toggle Sidebar action and a forced collapse that forgets the captain's choice each fail by name.

Renders of Home and the seven pages at 960x620, 1100x720 and 1512x950 in Daylight and Dusk, against `f3a552f`: all 34 at 1100 and 1512, and Home at 960, are pixel-identical.
The 14 page renders at 960 differ in size because `main`'s Schedules defect leaves the window at 1055pt; on this branch every one is 960pt.
Not verified: dragging the divider with a real mouse, and the collapse animation on a real display.

## The app theme and the terminal's colours split apart (`fm/grandline-theme-split-app-terminal`)

Until this branch Grand Line had one theme setting, and it was a terminal colour scheme.
Picking Catppuccin Mocha painted the terminal and also the sidebar, the cards, the buttons and every status chip.
The captain chose option C of the scout report: linked by default, with an independent terminal override.
He approved a prototype whose `APP` table and `COMPANION` map are reproduced verbatim in `AppTheme.swift`.

### Two catalogues on one struct

`HelmTheme.allThemes` is still the 26 palettes, with their values untouched, and they are now the terminal's schemes.
`HelmTheme.appThemes` is fourteen app registers: seven families (Daylight with Dusk, Graphite, Paper with Ink, Harbor with Night Watch, Grove with Moss, Ember with Cinder, High Contrast), each light and dark.
Daylight and Dusk are in both catalogues and are the same values they always were.
An app theme is still a `HelmTheme`, because roughly six hundred call sites read `ThemeManager.shared.theme` for chrome, ground, cards, accent and `HelmTint`, and all of them keep working.

Three decisions shaped that:

- **Every app theme speaks the Daylight design language.** `isDaylight` is true for all fourteen, each with its own `DaylightTokens`.
  Without that, the twelve new registers would have rendered with the flat, border-only recipes the K1 audit called the legacy half of the app.
  The tokens the prototype does not specify (`hairRow`, `rowHover`, `faint`, `shadowInk`, the terminal well) are derived by rules that reproduce Dusk's hand-picked values, and `AppTheme.swift` states each rule.
- **An app theme's `ansiHex` is not a terminal palette.** Slots 1 to 5 are the app's status vocabulary (critical, good, warn, info, violet), which is what `HelmTint` and the twenty direct readers use.
  Violet is not in the prototype, so it is the Daylight family's own violet for the register.
- **The side value is used verbatim.** `sidePanelFill` returns the prototype's `side` for an app theme.
  Those values sit 1.05 to 1.14 from their ground, below the 1.08 floor `sidePanelSeparation` sets for a *derived* tone, so for them the hairline edge carries the boundary.
  `SettingsSidebarNavigationSelfTest` asserts that split: the floor for derived fills, and for a published side value the value itself plus an edge that stands clear of both regions.
  This is a visible change on Daylight and Dusk (their Settings band is a lighter step than before) and is called out for the captain.

### The terminal's own colours

`TerminalColorsSettings` (stored as JSON under `fm.terminalColors`) is "Match app theme" or a chosen scheme, optionally as a light and dark pair that follows the app's appearance.
`ThemeManager.terminalScheme` is the resolved scheme, and `observeTerminalScheme` fires when it moves and whenever the choice changes.
Only the terminal follows it: the console's cells, cursor and selection, new tabs, the keyword highlighter and its Settings swatches, and `HerdrThemeSync`.
The console draws the terminal as a card whenever the scheme's cells differ from the app's page ground, which is the prototype's rule and the one Daylight already followed.

### Moving a saved theme

`fm.themeModel` records which model the stored keys are in, and the move runs once at launch (`ThemeManager.migrateToSplitThemes`).
Each old id maps to an app register of the same mode (`AppThemeMigration.legacyMap`).
Twelve of the 26 are a family's companion and move with nothing else; the rest get the terminal override as a light and dark pair, so the terminal looks exactly as it did and the light/dark toggle still moves it the way it did.
Following the system, the old pair becomes the terminal's pair unless it is already the family's companions.
The legacy `fm.themeMode` key is read as Helm Light or Helm Dark and moved the same way.
A fresh install has nothing written for it, so `followSystemAppearance` still reads it as fresh.
A `.glbackup` carries the terminal choice as an optional field, and an old bundle's terminal-scheme `themeID` is moved the same way on restore.

### Proof

`FM_RUN_THEME_SPLIT_TESTS` (pure logic, blocking lane) checks the registers against a literal copy of the prototype, their text and status contrast, the move for all 26 ids in both registers, the once-only and fresh-install rules, that an override fires no app observer, and the backup round trip.
`FM_RUN_THEME_SPLIT_CONSOLE_TESTS` (window-backed) reads a real `TerminalView` and the real page layers, and presses the real Settings controls.
Confirmed by injection: painting panes from the app theme, a move that never overrides, a restore that drops the moved override, and a terminal change that re-fires the app observers each fail by name.
`FM_RUN_CONTRAST_TESTS` sweeps the fourteen registers in every chrome check.

Not verified: terminal glyph colours in a render (an off-screen `TerminalView` paints no glyphs; the console suite reads the colours from the live view instead), and the real system appearance switch.

Follow-ups noted rather than done: the sidebar shell's main column is the system sidebar material, so it does not take the `side` value; Block view still paints its ground from the app theme; Code Preview and the Notebook stay on the app theme by design.

## Full review #5's UI polish (R5-UI-05 to R5-UI-08, `fm/grand-line-security-ui-fixes`)

**R5-UI-05: the empty Sticky Board's stray keyline.**
The board card is the wood frame the cork sits in, and the empty state's container is the chrome-coloured surface over the whole card.
A layer's border draws above its sublayers, so the frame's darker 1pt border stayed on top of the empty state, and on Daylight it read as a brown keyline round a white card.
`StickyBoardController.applyBoardFrame` now draws the frame only while there is cork to frame, so the empty board is the app's plain card like every other page's empty state.
`StickyBoardViewSelfTest.checkTheEmptyBoardIsAPlainCard` covers Daylight and Dusk, and the existing theme sweep proves the frame is back once a note exists.

**R5-UI-06: a host card's port was the part that got cut.**
`HelmCardGrid.Card.subtitleTruncation` is new and defaults to the tail, as before.
Host cards ask for the middle, so `ops@bastion.stg.example.test:2222` reads `ops@bastion.stg…ample.test:2222` at 1512 in the four-column grid.
`ConnectionsCardsSelfTest` asserts the fixture really truncates there before asserting the mode.

**R5-UI-07: Health's Recent runs was a glyph string.**
`HelmDataTable.Cell.marks` (one user, Health) is now `.runDots`, a row of 8pt dots in the good and critical tints.
The row reads oldest to newest, left to right, the way the Schedules page's run bar does.
The words `runTicksSpoken` already produced (R2-A11Y-04) are now the tooltip as well as the VoiceOver label.
Health's own row layout draws the same dots instead of its own tinted glyph label.
The data is unchanged: there is still no run series, only the streak the registry records.

**R5-UI-08: Home's Morning briefing card said only that it was off.**
While the briefing is off and nothing is on record, Home leaves the card off, in both layouts.
In the floating bar's dashboard the third column is the Merge queue alone.
In the sidebar layout `HomeCanvasController.shownLayout` is the captain's layout less the briefing, and Customize still draws every card the captain placed, so it can be moved or hidden.
A hidden card used to leave a hole: the default arrangement's Merge queue sat alone at half width.
`HomeCardGrid.rows(fillingShortRows:)` now fills the rows without it, but only when the captain's full arrangement had no short row of its own.
Three suites that measure the five-card Home now switch the briefing on in their own suite domain, and two new checks cover it switched off.

## The UI/UX proposals S01 to S11 (`fm/grand-line-uiux-proposals-s01-s11`)

The captain approved ten of the 2026-11-17 proposals (S01, S02, S04 to S11) for one pull request, each in its own commit.
The proposals, their BEFORE renders and AFTER mocks are in the firstmate task data for `grand-line-uiux-enhancement-proposals`.

**S01: the Helm kit has a version.**
`HelmKitVersion.swift` holds `HelmKit.version`, a table with one semantic version per kit type (every top-level `Helm*` type in a `Helm*.swift` file), and a short list of app-level surfaces the proposals also version.
The kit at `30e26ac3` is Helm 1.0.0, with every component at 1.0.0.
`docs/design-system/helm-kit-versions.md` is the release notes, newest first.
It is not called `CHANGELOG.md` on purpose: the captain's standing rule is that no agent edits a file of that name by hand.
`FM_RUN_HELM_KIT_VERSION_TESTS` (pure logic, blocking lane) hashes every kit file with its comments and blank lines stripped.
A changed file whose components did not move fails the run, and the suite prints the digest to record only once a version has moved.
It also fails on a kit type missing from the table, on a stale entry, on a release-notes line whose written bump kind does not match its numbers, and on a kit version that did not move by the largest bump of its release.
Surfaces carry a version and a release-notes line but are not hashed, because page files change for many reasons that are not design-system releases.
Confirmed by injection: one added line in `HelmPlateCard.swift` failed the digest check by name, and restoring the file passed.
The pull request template gained a "Design system" section for the one-line-per-component summary.

**S11: the Health card says one verdict.**
Home's Health card showed a red "1 failing" pill, a green ring and the title "Healthy" for one fact.
`ServiceHealthSummary.headline` is the worst verdict on record (failing, then a recent failure, then healthy; not run yet only when nothing has a verdict).
The title is that verdict in its colour, the ring takes the same tint through `HelmRingGauge.configure(value:total:tint:)`, and the pill is gone.
`StateWord.tint` writes down the colour each state already wore on Updates, Setup and Health.
`UIUXProposalsSelfTest` (`FM_RUN_UIUX_PROPOSALS_TESTS`, pure logic) is new with this item and reads the painted title and arc in Daylight and Dusk.

**S10: the Morning briefing reads as prose.**
Every clause was a link painted in its target's hue, so the demo paragraph was brown on Daylight and amber on Dusk.
`HelmContrast.quietLink` is the recipe now: ink text, a 6pt dot in the hue as a text attachment, and a dotted hover underline in the faint register.
Only a bad state word ("overdue") keeps its colour.
`ReviewFourUISelfTest`'s hover check caught one real defect on the way: a clause with a coloured word is two attribute runs under one link, and the effective range stopped the underline at the word, so the hover reads the longest range.

**S09 and S08: the Tasks board's lanes.**
"Done · last 7 days" left the filter row (a plain label at control size read as a disabled control) and became the Done lane's count and the List's Done group header.
The Follow-ups lane in the sidebar layout was in the floating bar's classic shape because the page's first render runs from `loadView`, before `adoptSidebarLayout`, and that render made a one-way `adoptClassicStyle()` call.
`ShiftFollowUpLaneView.setClassicStyle(_:)` works both ways and is set on every render.
The lane keeps its amber dot, gains a dashed "Add follow-up" row, and its first card sits 13pt under the header like the status lanes'.

**S07: Runbook and Postmortem cards are the control.**
`HelmPlateCard.Content.actionReveal = .onAim` drops the Open button and the resting trash: the whole card opens, the subtitle is the meta line, and duplicate and delete are 28pt corner glyphs on hover or focus, with ⌫ and ⌘D on a focused card.
A sub-second timestamp read "in 0 sec" from `RelativeDateTimeFormatter`, so the grid says "just now" under a second.
Not fixed: on Daylight a faint grey band sits behind the runbook grid past its last card in the off-screen render, as it did before this branch; a layer dump found no view that paints it, so it may be a `cacheDisplay` artefact.

**S04: one page-sidebar surface.**
`HelmPageSidebar.Surface.band` is the default, with `HelmPageSidebar.Band` and Settings' own band numbers.
Schedules, Reading list and Notebook hold their columns in a `.sidePanel` split pane, Commands' column sits on a band behind its scroll view, and Code's two cards are one band with the quick actions as its footer.
One measured trap: Commands' row width is a required chain up to the window, and widening the column's gap grew a 1218pt window to 1262pt in `MainSplitShellSelfTest`; the column took the band's 208pt and the gap the difference, so the sum is unchanged.
Not done: moving Commands' command list out of the band into the content column, which the proposal also described.

**S02: the toolbar's two groups.**
`WorkspaceToolbar.Group` orders the trailing cluster as Open (Quick Connect, the calendar), a managed space, then Window (the light/dark toggle, the bell, the inspector).
It is not `NSToolbarItemGroup`: the captain's arrangement is saved by item identifier, and the bell's popover hangs off the bell's own item.
A page's own action now goes before the Open group; the first version put Home's Customize between the two groups, caught in a render and then pinned in `ReviewTwoUXSelfTest`.

**S06: cards hug their content.**
`HelmModuleCard.hugsContent` drops the hub's 124pt floor for Tools' plates, and each row still matches its tallest plate.
`HelmResponsiveGrid` already tied heights per row, so the proposal's grid-wide enum was not needed; the padding was the card's own floor.
Home's Tasks card lists the urgent tasks as rows.

**S05: Settings sits beside its nav.**
The captain chose leading alignment over gotcha (13)'s centred column.
`HelmSplitPage.ContentAlignment` (`.centered`, `.leading`) and `alignCappedColumn` own the anchor; the cap and the grow tie at 480 are unchanged.
Settings' column and header sit 32pt past the band's visible edge with the slack on the right, in both layouts.
`SettingsSidebarNavigationSelfTest`'s case 12 asserts that gutter now, and still counts the combinations where the cap binds, so a centred column cannot pass it.

**Not verified on this branch.**
The real macOS 26 toolbar capsules (the off-screen render draws no glass), hover and press states, and motion.
`AppShellBodyWidthSelfTest.theWindowsTopStripIsPaintedByTheTheme` fails on this machine for nord-snow (0.906 against 0.928), and fails the same way on the baseline binary built before any UI change here.


## The UI/UX proposals S12 to S27 (`fm/grand-line-uiux-proposals-s12-s27`)

Fourteen of the 2026-11-17 proposals, one commit each, taking the kit from Helm 1.7.0 to 4.0.0.
S03, S19 and S22 were not part of this branch.
The release notes in `docs/design-system/helm-kit-versions.md` carry every bump; this records what each measured and what changed shape on the way.

**S13, project colours.**
A project's colour is stored on the project (`ShiftProject.hue`) and resolved through `HelmDomainHue.categoricalHex`, never a theme's `warn` or `critical`.
The categorical ramp has seven hues, so the identity set is seven, not the eight the mock drew.
Existing projects keep a hash colour, now from the categorical set, until edited.

**S12, one glyph per meaning.**
`HelmSymbol.Role` is the table.
Today's note keeps the short word "Today" in the compact toolbar, and the toolbar's overflow menu now prefers a button's explicit menu title, so the menu still reads "Today's note".

**S17, HelmNotice.**
The edge rule is code: info has no edge, warn and critical carry the attention edge in their hue.
`SetupPausedPushNotice` and Secrets' filled band are gone.

**S15, card headers.**
`HelmSectionHeader(size: .card)` with `HelmCard.setHeader(_: HelmSectionHeader)`.
The header's row has clipping resistance 495, above its text's 490, after a render showed Dictation's "Request Accessibility Access" clipped by the Status card.
The same render pass found the Status and Cleanup sentences cut off at their cards' bottoms after a live 1512 to 1100 resize (Cleanup already was on `main`).
Env-gated instrumentation showed `viewDidLayout` reading the rows inside the scroll view before they had their new width; it now lays the document out first.
A standalone window-resize case did not reproduce the shell's ordering and did not catch the injection, so it was not kept: that fix is verified in the tour lab only.

**S14, one number recipe.**
`HelmKPIStrip(density: .boxed)` replaced `HelmStatTile` and `HelmMetricCard`, both deleted.
Boxed captions are sentence case, so Crew's "working" became "Working" and the caption-matching suites followed.

**S16, HelmFilterBar.**
Tasks (Board, List, Calendar), Updates, Logs and Secrets use it; Tasks' R4-UI-08 Filter menu became the bar's popover holding the folded controls themselves.
Connections keeps its own row: its search and Online filter are re-slotted when the sidebar layout adopts the page, and its spacer carries the measured 74pt column-collapse fix, so it needs the two layouts' rows unified first.

**S25 and S26, the welcome sheet and the theme tiles.**
`HelmChoiceCard` is new; `SettingsThemeCard.family(_:mode:isActive:)` is the one family tile, now drawing both registers.
A pair whose dark name only adds "Dark" reads "High Contrast · Dark", because the full pair truncated in a tile.
Settings › Profile keeps its three-way switch, which has a Custom state the two cards do not.

**S18, loaders.** `HelmSkeletonList(island:caption:)` with editor, canvas and month-grid shapes; a fading loader counts as gone from the moment the page is ready.

**S23, Kubernetes.** The Pods header over skeleton rows fills the page until a feed tab exists.
Its bottom tie is 490: required, it grew a 760pt window to 790pt in `MainSplitShellSelfTest` (gotcha 13), fixed in a follow-up commit.
The Session card stays a card rather than the proposal's flat row, because it holds three independently shown sections.

**S24, GitHub sync.** gh's failure cases map onto `ScheduleFailureExplanation`; the fallback is short enough that its next step survives the fork column.

**S20, HelmIconButton.** Card actions, the inspector close and the lanes' "+" are 28pt targets.
The session-pill and tab-chip closes are exempt (a 28pt target would overflow them), along with the other glyph-only buttons listed in the release notes, each with its reason on its own line.

**S21, tab chords.** ⌘⇧[ and ⌘⇧] already existed (R2-UX-03; the menu stores "{" and "}"); ⌃1 to ⌃9 and the sheet's row are new.

**S27, the inspector's crew panel.** Operator-only, the page's summary line as visible context, and `StrawHatMenuBarPopoverController` (the narrow crew composer the menu bar and compact mode already host) instead of a new chat, so the ask is `StrawHatController.send`.
Tests stub the ask; nothing reaches `claude` or the network.

**Not verified on this branch.**
The full local suite (targeted suites per change, as the captain prefers; CI runs everything).
Hover and press states, motion (the loaders' cross-fade, the shimmer), the popover's real presentation, and a real crew reply in the inspector.
Anything inside the web islands themselves.

## Layer shadows at §2.5's blur, not twice it (`fm/grand-line-nord-snow-selftest-fix`)

`AppShellBodyWidthSelfTest.theWindowsTopStripIsPaintedByTheTheme` failed locally on `nord-snow` from PR #494 (`f32e5570`) on.
CI stayed green throughout.
Bisected with clean `git archive` builds, because a commit that old no longer builds in place on the Swift Build engine (`#572`'s `.metal` exclude has to be added to the export).
`dcb3ed72` passes and `f32e5570` fails.

The top strip was not unpainted.
It was the floating bar's shadow.
UI-37 in #494 correctly stopped the bar squaring its shadow alpha, so `nord-snow`'s legacy recipe went from an effective 0.058 to 0.24.
That exposed an older fault: `HelmCard.applyElevation` copied `NSShadow.shadowBlurRadius` straight into `CALayer.shadowRadius`.
Those are different units.
An `NSShadow` blur means what a CSS blur means (a Gaussian whose standard deviation is half the radius), and `shadowRadius` is the standard deviation itself.
Measured on one 200pt square in a standalone probe: `shadowRadius` 8 and an `NSShadow` blur of 16 drawn with `set()` rendered identical pixels (sigma about 8), and `shadowRadius` 16 measured sigma about 15.5.
In the real suite the bar's halo fitted sigma 15 for `shadowRadius` 16.

So every layer-backed elevation rendered at twice §2.5's blur (`0 6px 15px` and `0 14px 28px`).
That also made it twice what the same `NSShadow` draws for `ConsoleCardChrome` and the Kanban's drag card.
The bar sits 14pt below the window's top edge, and the doubled halo filled that whole strip.
`applyElevation` now halves the blur.
Afterwards the top row samples as the exact ground across the full width in all four palettes the case covers.

The toast's `blurScale: 0.5` was a local workaround for the same doubling ("the card blur would read as a smudge").
At 0.5 it already rendered the raised spec exactly, so it now calls `applyElevation` plainly and its pixels do not change.
The parameter had no other caller and is gone.
`FM_RUN_CONTRAST_TESTS` asserts the conversion on a bare layer, headless.
That matters because CI's windowed lane never caught this regression.

**Not done here.**
`WhiteboardController.islandTokens` halves the `NSShadow` blur when writing CSS, on the stated belief that an `NSShadow` blur is twice a CSS one.
The probe says they are the same unit, so Excalidraw's islands get half §2.5's blur.
That is a web-island change with its own verification (`WKWebView.takeSnapshot`), and is left for a follow-up.
Every Daylight card's shadow is now tighter than what the captain has seen since #494.
That is the spec's own value, but it is a visible change and worth a look.

## The UI/UX proposals S03 and S22 (`fm/grand-line-uiux-proposals-s03-s22`)

The last two of the 2026-11-17 proposals this round, taking the kit from Helm 5.0.0 to 6.0.0 (S22 is 5.0.1).
S19 stays not started.

**S22, the inspector's pale title.**
The proposal suspected a render artefact of the system glass and asked for a measurement plus a guard.
The measurement found a real defect instead.
In the off-screen split shell, after a switch from Dusk to Daylight, the inspector's "Nothing selected" still held Dusk's ink (E8E6DE) and its body Dusk's muted ink (979283).
`HelmEmptyState` painted the theme once at `init`, and the inspector's own `applyTheme` never repainted it.
The label is not vibrant (`allowsVibrancy` false, a plain Aqua or DarkAqua appearance), so the glass played no part.
The state observes the theme itself now, which covers any host that forgets.

**S03, one page frame.**
The before numbers are the scout's, re-measured on `main` with the scout's pixel tool and with `PageScaffoldProbe` in-process: under the 52pt toolbar the first content started at ten heights, from 76pt to 117pt.
Two causes, in roughly equal parts.
The header line hid on any page without a subtitle and on Connections and Console, so those pages started 32pt higher.
And each page chose its own top constant (8, 12, 16, 18, 24 or 26pt).
The header line is now a fixed 32pt slot on every module, and every page leaves `HelmMetrics.pageContentInset` (12pt) above its first content, which lands it at 96pt.

Two traps found on the way, both measured in the tour lab:

- The header slot's height has to be **required**. Preferred at 490 and then at 750, a page's own height ties out-pulled it, and Notebook's body was pushed to 645pt in a 950pt window.
- With the old collapse constraint gone, the content pane's top stack needs **required vertical hugging** (gotcha (12): the stack-priority API). Without it the same page ties stretched the stack instead.

The Secrets setup card was centred in its page and, at 950pt in Dusk, rose to 86pt, above the line and nearly touching the header.
It is still centred, but its top is held at the line.
The centre sits at 490, below the window's 500: held at 750 it grew a 750pt window to 731pt of content to keep the tall card centred under the floor (`AppShellBodyWidthSelfTest`, gotcha (13)).

Home's hub sizes its rows to fill the viewport less its top and bottom margins.
Moving the top from 8pt to 12pt left the rows 4pt shorter, and at 960x620 a loading card's skeleton no longer fit its row (`LayoutStabilitySelfTest`).
The foot gave back the same 4pt (24pt to 20pt), so the rows' share of the viewport is what it was.

Schedules' first block is a borderless number strip whose frame sits on the line while its large figures' ink starts 9pt lower.
The guard checks that strip's frame rather than its ink, and says so.

**Pre-existing, not fixed here.**
`MainSplitShellSelfTest`'s Home arrangement checks ("4 of 5 cards are on Home": the Morning briefing card missing) failed twice in a row and then passed with no change, on this branch and on a build without it.
The cause was not found in this task.

## Hero columns: Health (H-4) and Connections (C-4), Helm 6.8.0

Task `grand-line-health-connections-hero-pages`, 2026-11-18.
The captain picked H-4 and C-4 on the page-redesign board (`data/grand-line-page-redesign-mockups/`): the page's summary as a 300pt gradient column beside its content.
Health's column carries the verdict, the healthy ring and the four buckets, red while a service fails.
Connections' column carries the session verdict, the online ring, the three recent hosts, Quick connect and the Keys, Snippets and Groups figures, beside C-1's 98pt host cards two to a row.

What shipped in the kit is in `docs/design-system/helm-kit-versions.md` under 6.8.0: `HelmHeroColumn` and `HelmHeroRow` (new), `HelmHeroSurface.palette(accent:quietInk:)`, `HelmButton.heroInk`, `HelmSearchField.heroInk`, `HelmCardGrid`'s card options and action column, and `HelmSplitPage`'s width rule.
The suites are `PageHeroColumnsSelfTest` (headless: the words, the palette sweep, the kit options) and `PageHeroColumnsViewSelfTest` (a real sidebar shell), and `FM_PAGE_HERO_RENDER_DIR` writes the renders.

**Text on the gradient needed a deeper palette.**
The hero palette deepens its stops only until white clears 4.5:1 on the lighter one, so anything that sits on a wash, or is drawn in less than full ink, falls below the floor.
Measured on the plain palette, worst theme Rosé Pine's accent: an 18% white pill fill 3.24:1, a 26% hover 2.82:1, a 14% field well 3.48:1, and 80% white second lines 3.41:1 (Solarized Dark's red).
Deepening the stops until white clears a 28% white wash was tried and dropped: the lighter stop has to reach about #444, which is no longer the accent.
So the ghost pill and the field use a translucent shade of the ink's opposite (black under white ink), which can only add contrast, and the column's palette is deepened only until 80% ink clears the floor.
Every theme's accent and red and every Home preset pass now, and the sweep asserts that the plain palette still fails, so the deeper rule is tested.

**The column must never be what holds the window open.**
With the pane's width required, opening the shell's inspector at 1512 grew the window to 1682pt: the page could not shrink below the column plus the filter row's floor, so the split never saw a narrow width to collapse at (gotcha (13)).
The fix is that the column yields: its trailing pin sits at 490, the pane's minimum is 60, and the content's floor moves the divider rather than the window.
Measured after: the inspector opening at 1512 leaves the window at 1512 and puts the column away.
Removing the 490 pin alone does not fail a check today, because the column's labels compress far enough at this width; it is kept as the safeguard.

**Two ways of reading "too narrow" from frames were measured wrong.**

- Reading the pane's frame in the split's `viewDidLayout`: the pane is still at its squeezed width when the page has already widened, so a closing inspector read as a fresh squeeze (needed width 1316 at a 1247pt page).
- Reading it in `splitViewDidResizeSubviews`: `NSSplitView`'s own proportional resize runs there before Auto Layout corrects it, and the same false squeeze appeared, with the stack trace inside `-[NSSplitView resizeSubviewsWithOldSize:]`.

So the page tells the split its threshold: the column plus `HelmSplitPage.floorWidth(of:)` of the showing tab's top row.
`fittingSize` alone overstated Connections' filter row by about 320pt, because it honours every constraint above 50, including the search field's 460pt preference at 251.
`floorWidth` adds a temporary width-zero constraint at 501, so only what can hold the window open counts.

**Health's column stays only while the table keeps every column.**
A fixed 880pt threshold left a 639pt table at a 1277pt window, below the 780pt where Recent runs hides, and CI's `ReviewTwoA11yPerfSelfTest` found no runs cells.
The board accepted a narrower table that truncates its descriptions sooner, not one that loses a column, so the threshold is now the column plus the table's full-column width (1153pt), and below it the verdict is the band.

**H3's Connect button steps aside beside the column**, whose Quick connect takes a typed user@host; Return in the filter row's field still connects.
It has to step aside before the column reopens, or the reopening column meets the row's wider floor and the window grows by the button's width.
`HelmSplitPage.onNarrowChanged` fires before the divider moves for exactly that.

**What changed in existing suites, and why.**

- `SidebarPageFixesSelfTest` reads the column's bucket figures, where it read the summary cards that H-4 removes.
- `UIUXProposalsSelfTest`'s S14 source guard no longer lists `HealthCardView.swift` among the pages with a boxed summary row.
- `MainSplitShellSelfTest` checks that the nav column is hidden and the hero column showing, where it checked the pane collapsed.
- `ConnectionsCardsSelfTest`: H3 puts the column away before checking the Connect button; the flat grid allows two columns and checks that some row mixes groups; the R5-UI-06 truncation fixture is a host with a long address, because the two-wide card fits the demo bastion's whole; and H7 at 1512 checks that the column gave way to the inspector.

**Not done.** The pages have no colour choice of their own; both columns are the theme's accent (Health's red while failing), the Home hero cards' default.

## Helm 7.0.0 - Home's band and the sidebar's search go; Tasks T-4, Secrets S-3, a Hosts hero card

Branch `fm/grand-line-home-tasks-secrets-hosts`.
Five captain changes in one PR.

**Home loses the band between the briefing hero and the cards** in the sidebar layout: the four KPI tiles (`HomeKPITiles`, deleted with their strip) and the Needs attention card with its Refresh and its closing note.
The attention card stays on the floating bar's hub, where it is column 1 of the hand-placed dashboard, so `renderAttention` hides it only on Home's arranged cards.
The hero, the cards and their figures already said each of those numbers.
`MainSplitShellSelfTest` now checks the band is gone and that the first card sits one grid gap under the hero, so a hidden view that kept its height would fail it.

**The sidebar's "Search or jump to" pill is removed.**
The toolbar's Search and ⌘K are on every page, so the pill was a second way into the same palette.
An 8pt gap (`WorkspaceSidebarController.headerGap`) separates the account header from Home, where the pill and its two 6pt gaps were.

**Home's Hosts card is a hero card** (`.heroList`, `HelmModuleCard` 1.4.0): the live-session verdict, a ring of saved hosts online, and the three hosts connected last with Switch or Connect, in the Connections hero column's words.
It joins `HomeCardStyle.modules`, so it takes the Claude and Fleet cards' palette menu (narrow, default, full width, a colour, Hide from Home) with no code of its own.
Connect goes through Recents' reconnect (`Navigator.onReconnectHost`), which is the app's one `connectToHost`, so a connection from Home is recorded like any other.
Its rows' second lines are 80% ink, so the card paints with the quiet-ink palette rather than the plain one; `HeroCardsViewSelfTest` asserts that palette for this card alone.

**Tasks is T-4.**
`ShiftTasksHeroBand` is the slim band over the filter row on Board and List (the calendar keeps the page's full height), and `ShiftLaneHeroBand` is each lane's header, both on `HelmHeroSurface` with the quiet-ink palette at 85%.
The lane tones are the accent, a fixed slate (`#5B6B82`, since no palette slot is a neutral that reads as a colour), and the theme's own green and amber, so a palette's lanes wear its colours.
The lane becomes a card (`HelmCard.applyCardSurface` at the lane's radius, clipping the band), where it was a 5% ink wash.
The lanes' plain headers stay built and counted, hidden, so the floating bar and the suites that read a lane's count are unchanged.

**Secrets is S-3.**
The vault's split sidebar pane holds a `HelmHeroColumn` in the sidebar layout, with `HelmHeroNavRow`s (new) for Kinds and Collections.
The auto-lock ring reads the page's own idle clock and moves every second on the 2FA ticker that already runs while the page shows, through `HelmHeroColumn.setRing(_:)`, which does not rebuild the column.
At an 1100pt window a 300pt column left the table too narrow for its 2FA column and row controls, and the row menu was cut by the card's edge in the first render.
So the column narrows toward 228pt on a narrow page (`fitHeroColumnWidth`) before the table gives anything up.

**Automic Vault keeps S-1's split card** (`VaultHeroSplit.swift`): the launchers' verdict and a hardened ring on a gradient, amber while one needs attention, beside the launchers as rows with their own View Fix.
It stands in for the attention banner and the Verified Launchers table in the sidebar layout; that table is still built and kept current, and `PageRedesignsSelfTest` checks it is no longer drawn.
The Secrets and Recipe Backup cards stay full width under it, rather than side by side as the board drew them, because the Recipe card's two header buttons would squeeze its title at half width.

**Not done.** The Tasks band and the Secrets column have no colour choice; both are the theme's accent, as the Health and Connections columns are.

## TO-1 Hero capsule: the toast on the hero gradient (Helm 10.4.0, `fm/grandline-notifications-hero-design-scout`)

The captain picked TO-1 for toasts on the hero restyle board (`data/grandline-hero-restyle-designs-scout/`, stage `stage-toasts`).
The capsule is a `ToastPill` now: `HelmHeroSurface` on the quiet-ink palette (`HelmHeroColumn.palette(for:in:)` with the theme's accent), the message in its white ink at `HelmType`'s scaled 12pt semibold, and a 22pt glass circle holding the kind's glyph.
The glyph is a check, a triangle or a cross (`ToastHeroWords.symbol(for:)`), in the kind's `HelmTint` lifted by `HelmHeroSurface.signalColor`, so it clears 3:1 on both stops.
Undo is a `HelmButton.heroInk` ghost pill, and a `CAShapeLayer` ring 3pt around it drains its `strokeEnd` linearly over `Toast.undoDuration`.
Under Reduce Motion the ring is never built.
Timings, the bottom-centre stacking and the single Undo slot (GL-33) are unchanged.
The pill is 36pt tall rather than 34pt, and `Toast.pillHeight` (which `reservedBottomSpace` reads) moved with it.

**Two defects from the board's findings are fixed with it.**
`Toast.show` had no kind and always drew `checkmark.circle.fill` in the good tint, and `Feedback.report(_:kind:persistence:in:)` dropped its kind on the way in.
So "Docs sync failed", "Herdr restart failed" and "Couldn't write the incident record" all looked like successes.
`Toast.show(in:message:kind:)` takes a `Feedback.Kind`, done by default, and `Feedback.report` passes its own through.
Every plain `Toast.show` caller was read and decided by one rule.
An attempt that failed is a failure ("Couldn't", "Could not", "failed", an error's message).
A refusal or a missing prerequisite is a warning ("Nothing to copy yet", "Run an analysis first", a size limit, a calendar move that is not allowed), and so is a partial result.
Everything else stays done.
Sixty-six call sites moved to a warning or a failure, and every save, copy and Undo confirmation stayed done.
Three summaries choose at run time: the Updates sweep (`UpdatesSummary.completionKind`), GitHub Sync's Sync all and Automation's re-check.
`WorkspaceShellController.showToast` gained the same `kind:` for the store-load failure notices that reach it.
Toasts also posted no VoiceOver announcement.
`Toast.announce` posts one `announcementRequested` per toast, with "Undo available" when it has Undo, the same shape as the dictation HUD's.

**Where the design did not hold as drawn.**
- The kit's glow is a 220pt circle sized for a card, and on a 36pt capsule it lay across the pill's right half as a grey wash (`#3d567b` at the right end of a Lavender toast against the board's `#2b4267`).
  `HelmHeroSurface` 1.3.0 adds `glowShape = .capsule`, the board's own radial gradient sized from the surface's bounds, and the right end then sampled `#2f4a71`.
- The board draws an opacity fade for a toast under Reduce Motion.
  The app's rule is the end state, instantly (`HelmMotion`'s header), and the toast already appeared and left at once under Reduce Motion, so it still does.
- The board's capsule shadow is darker than the kit's raised elevation, and the toast keeps the kit's.
- The board's glass circle is 18% ink with a 30% ring, and the kit's glass tile (`PopoverHeroHeader.glassFillAlpha`) is 20%, which the toast reuses.

**Verification.**
`FeedbackRoutingSelfTest` (headless) reads the kind back off the pill `Feedback.report` put on the page, reads `Toast.debugAnnouncements`, which `announce` appends to on the path that posts, and sweeps every app theme for 4.5:1 words and 3:1 glyphs.
`DaylightChromeSelfTest`'s toast case now measures the hero capsule in Lavender and Powder: the gradient against the kit's quiet-ink rule, the capsule glow, the words, the three glyphs and their colours, the ghost Undo and its draining ring, and no ring under Reduce Motion.
`UpdatesFailureSelfTest` asserts `completionKind`.
An off-screen render of four held toasts was compared with the board in both themes, and the colours at the left, middle and right of each pill match the board's within a few steps.

## P-01: the kit stops being a merge point (`fm/grandline-process-fixes-p01-p06`)

The 2026-11-25 full review found that the kit's numbers no longer carried meaning, and that one file made every UI branch conflict.
The kit went from 1.0.0 to 10.4.0 in eight days, so a major bump said nothing about risk.
Every pull request that touched a `Helm*.swift` file edited `HelmKit.version`, re-recorded a digest in `HelmKit.sourceDigests` and added a section at the top of `helm-kit-versions.md`.
The last eight commits to `HelmKitVersion.swift` were eight consecutive UI pull requests, #623 to #631.

What changed:

- `HelmKit.version` is gone.
  The kit's number is the date of its newest release file.
- `HelmKit.sourceDigests` is gone.
  `HelmKitVersionSelfTest` now hashes each kit file at a base revision and in the working tree, and applies the same two rules the committed table did: a changed file must move a version, and a version may only move with a change.
  CI passes the base as `FM_HELM_KIT_BASE` (the pull request's base commit, or `github.event.before` on a push to `main`).
  A base that does not resolve fails the suite, so CI cannot skip the check by accident.
  A local run with no base and no `origin/main` skips that one check and says so.
  The base revision's table is read as text with a regex over its `Component(...)` lines, so the comparison needs no second build.
- Release notes are one file per release in `docs/design-system/helm-kit-releases/`.
  `helm-kit-versions.md` keeps the rules and the history up to 10.4.0, unchanged below its new top section.
- A major bump is reserved for a removed or renamed API, and its bullet has to say which one.
- The release-notes check no longer depends on file order.
  It follows each component's chain of bullets and takes the version no other bullet moves past, so two releases dated the same day agree in either order.

Each new rule runs against a fixture it must fail first: a change with no bump, a bump with no change, a major that names no removal, a heading dated off its file name, a misnamed release file, and a version the notes never reach.

## A split page's divider paints the theme it is in (`HelmSplitPage` 2.0.1, `fm/grandline-vegapunk-phase0`)

The divider beside a side-panel column was painted in the previous theme's colour after every theme switch.
A switch between two palettes of one mode never repainted it at all.
That is every page whose column is a side panel: Notebook, Reading List, Schedules and Vegapunk.
AppKit painted the divider in a subview of its own and read `dividerColor` again only when that subview's appearance changed, which `applyTheme` does before it sets the colour.
`ThemedSplitView` now draws the divider itself in `drawDivider(in:)`.
`SchedulesRedesignSelfTest.checkTheColumnEdgeFollowsTheLiveTheme` reads the edge as painted.
The measurements, the repaints that did not work and the injections are in [`51-vegapunk.md`](51-vegapunk.md), under "The column's edge kept the last theme's colour".

## A change that lands at once (`HelmMotion` 1.1.0, `fm/grandline-vegapunk-phase0`)

A view-based `NSTableView` animates `noteHeightOfRows(withIndexesChanged:)` over about a quarter of a second, and its headings jump while its rows glide.
On the sidebar that drew a heading across the row under it, and a window resized while the change was in flight left the outline un-tiled.
A zero-duration `NSAnimationContext` group lands the change at once, and `HelmMotion.instantly` is that group, so the motion table's guard has no literal zero to allow.
`withoutActions` is not a substitute, because it stops Core Animation's implicit layer actions and this animation is not one of them.
Measured: with the squeeze wrapped in `withoutActions`, `SidebarRedesignsSelfTest` fails the same seven checks as with no wrapper at all.
The measurements are in [`51-vegapunk.md`](51-vegapunk.md), under "The sidebar row exposed the squeeze's animation".

## `HelmDesignSystem.swift` split by component (FA-P-07, `feature/grandline-menubar-strip-and-process-fixes`)

The file had reached 5,693 lines, the largest in the kit, and FA-P-07 of the 2026-12-23 full-app review asked for a GL-36 split.
It was split along its own `// MARK: -` lines and nothing else.
`HelmDesignSystem.swift` keeps the header, `HelmMetrics`, `HelmType` and `HelmFocusRing` (462 lines).
Each component moved into a file named after it: `HelmCard`, `HelmButton`, `HelmPopUpButton`, `HelmAccentRow`, `HelmEmptyState`, `HelmSegmentedTabs`, `HelmPageToolbar`, `HelmResponsiveGrid` and `HelmCountBadge`.
The largest is `HelmAccentRow.swift`, at 1,297 lines.

Two declarations sat after the last section, outside any MARK, and went with the type that uses them.
`private extension String { var nilIfEmpty }` is used only by `HelmAccentRow`.
`extension HelmSegmentedTabs: WorkspaceToolbarMenuRepresentable` went with `HelmSegmentedTabs`.

The split script checked that every non-blank line of the old file is in exactly one new file.
Nothing failed to compile, so no `private` member was shared across a section line.
No version moved, because no component changed.
`HelmKitVersionSelfTest` reads that correctly: a new kit file is skipped, and `HelmDesignSystem.swift` changed together with its stamp.

Four things named the old file and moved with the code.

- The kit table's `file:` for each moved component.
- `HelmKitSourceGuardSelfTest.elevationOwner`, now `HelmCard.swift`, which defines the conversion.
- Its off-scale baseline. The old file was allowed 4 literals and used 2. `HelmAccentRow.swift` and `HelmCard.swift` get 1 each, and the unused 2 are gone.
- `Audit3UIFixesSelfTest`'s UI13 guard, which reads the segmented tabs' Daylight branch, now reads `HelmSegmentedTabs.swift`.

The exemptions in `HelmContrastSelfTest` (kicker kern) and `TextScaleFontSelfTest` (raw font sizes) still name `HelmDesignSystem.swift`.
What they exempt is `HelmType`, which stayed, and both suites pass with nothing in the new files.
The nine new files are in the concurrency gate's `MOVED_FROM_OLDER`, because they hold older code.

The split adds no suite, so it does not touch the window-backed list's ceiling.

## One primary colour per theme (FA-UI-11, `HelmButton` 1.7.0, `feature/grandline-ui-fixes-and-chrome-ci`)

The 2026-12-23 full-app review found three primary button colours on one theme.
Tasks' New task drew the un-hued blue, Add credential drew Poneglyph's amber, and the task sheet's Create Task drew rose.
The rose was `HelmFormSheet`'s default `domainHue`, so every sheet that named no hue confirmed in Tasks' colour, including Plan my day and DevOps Hub.

This reverses the Daylight migration's per-page primary hue ([`05-daylight-migration.md`](05-daylight-migration.md), §6.6, §6.10 and §7).
A `.primary` `HelmButton` now paints the theme's one primary colour whatever `domainHue` it is handed.
A hero surface that should keep its own colour sets `fillsWithDomainHue`, and only the lock screen and the menu-bar lock do.
A sheet's hue stays on its ribbon and on its fields' focus rings, and its Save is the theme's primary.

`DaylightChromeSelfTest.checkOnePrimaryColourPerTheme` paints a plain primary and one primary per hue on Daylight, Lavender, Dusk and a classic palette, and asserts they match.
It also asserts a hued sheet's Save matches, and that a hero with the option set does not (the fixture's own discriminating power).
With `fillHue` back to `domainHue` and `HelmForm`'s footer hue restored, more than twenty of its checks fail.

## Moved from AGENTS.md: the colour and theming rules (P-04, 2026-11-25)

P-04 of the 2026-11-25 full review moved the measured examples out of AGENTS.md's "Colour and theming rules", which keeps one rule for each.
The text below is that list as it stood, unchanged.


- **A `HelmTint` hue is safe as a fill or a bar, and is NOT automatically safe
  as text.** Route any tinted label through `HelmContrast.tintedSurface` /
  `legibleTintedText` / `legibleOn`. `FM_RUN_CONTRAST_TESTS` sweeps every theme
  x every tint and fails the build below the floor.
- **Every theme-aware view follows `ThemeManager.swift`'s own checklist**, and
  its item 2 is the one most often missed: force `view.appearance` to the
  theme's light/dark mode. Without it the layer-backed fills track the theme
  while everything resolving a *system semantic* colour - scroller chrome, the
  shared field editor, an `NSMenu`, a focus ring - follows the OS instead. That
  is the "half-themed" defect, and it shipped four separate times.
- **`ThemeManager.observe`'s closure fires synchronously at registration**, so
  it runs before the rest of `loadView` has built anything. A repaint function
  with an early-return cache guard must not consume that cache on the premature
  call; a component that themes itself must do so *after* it builds its chrome.
- **A theme observer repaints; it never fetches** (GL-24), and it must not
  rebuild a page that is not on screen.
- **`HelmTint.neutral` is page ink, and washing it as a *tinted surface*
  produces a near-black chip.** `HelmContrast.tintedSurface` is correct for
  every real hue and wrong for this one, because `.neutral` resolves to
  `chromeInkHex` - so the wash lands a few percent off full ink rather than a
  few percent off the surface. It matters because `.neutral` is what
  `ShiftProjectPalette` gives a record with **no** project, which is most of
  them: the commonest chip on a surface is then also its heaviest. A no-identity
  chip wants `HelmField.fill` plus ink text, the same treatment the Kanban's
  cards already use. Caught in a real off-screen render
  ([`34-recurrence-and-calendar.md`](docs/history/34-recurrence-and-calendar.md)),
  not from the code.
- `HelmDomainHue.identityHex` is for identity (it resolves to `.neutral` off the
  Daylight family); `fallbackTint` resolves a *semantic* slot and will paint an
  alert bar on a benign row. **The one sanctioned use of `fallbackTint` is a
  destination's own colour *tile***, where `identityHex` alone would wash page
  ink into a near-black chip on 24 of the 26 palettes - `UnifiedSearch`'s
  palette row and `DaylightBarIconButton.tileHex(for:in:)` are the two, and
  they resolve identically. It is safe there and not on a bar because every
  member of those sets carries a tile, so no one hue is the coloured thing
  among neutral siblings.
- **A surface drawing *all seven* `HelmDomainHue`s at once must resolve them
  through `categoricalHex`, not `fallbackTint`.** The seven-hue to seven-
  `HelmTint` map is 1:1, but a *palette* is free to spend one colour on two
  slots - Ayu publishes one amber and uses it as both `accent` and its ANSI
  yellow, Tokyo Night's `accent` **is** its ANSI blue. Swept as a washed tile
  over all 26 palettes, the closest pair of domain hues measured **0.0000** on
  eight of them and under a 0.035 separation floor on fourteen; against the
  raw §2.2 values the worst pair is 0.0568. That shipped as the top bar's
  three-tan icon row (`docs/history/03-navigation-and-chrome.md`). The
  per-palette resolutions stay right for a surface drawing **one** hue among
  neutral siblings, which is why `UnifiedSearch`'s result tile still splits -
  `HelmDomainHue.identityHex`'s comment is the dividing line. And measure such
  a collision as a weighted-RGB **distance**, never `HelmContrast.ratio`:
  that helper compares relative luminance, so two different hues of equal
  brightness score identical - exactly the defect being looked for.
- **An identity colour derived from text must not come from
  `String.hashValue`.** Swift seeds it per *process*, so the same host, tag or
  project gets a different colour on every launch - and the defect is invisible
  within a single session, which is where it would be looked for. Use an
  explicit stable hash over the UTF-8 bytes; `ReadingListHostHue.hue(for:)` and
  `ReadingListTags.stableIndex(of:)` are the worked examples, and both are
  asserted for stability rather than only for range.
- **A page-scoped nav column takes `HelmTheme.sidePanelFill` / `sidePanelEdge`,
  never a blend of the card into the page ground.** `chromeBackgroundHex ==
  backgroundHex` in several palettes, so that blend *is* the ground in those
  and the column renders invisible - which is exactly the defect those two
  exist to fix. The fill steps the ground toward the register's own endpoint,
  bisected to the smallest step clearing `sidePanelSeparation` (1.08:1, which
  is Daylight's own card-over-paper). `SettingsController`'s band is the worked
  example, and note it is the *page's* view: `HelmPageSidebar.Surface.panel`
  paints the nav list as a card, which is a smaller region than the column.
- **A hero's base colour is `theme.heroAccentHex`, never `accentHex`.** The six
  palettes (`AppThemeFamily.Group.palette`) may pin a dark register's heroes
  to the colour the palette is named for, and a hero read from the accent
  paints that register's grey-steel derived hero beside a pinned sidebar.
  Anything that paints a fixed Daylight blue for the classic families gates a
  palette's own colour on `theme.isPaletteTheme`, so the seven classic
  families stay pixel-identical. `ThemePalettesSelfTest` guards both
  ([`44-new-theme-families.md`](docs/history/44-new-theme-families.md)).
- **A new terminal scheme is one surface step, and the step is the family's
  own canonical editor background.** In a scheme `backgroundHex` is the
  terminal background, so a scheme whose card differs from its page reopens
  the seam `fm/grand-line-legacy-terminal-canvas-chrome-match` closed - unless
  it carries a real `terminalCard`, which only the Daylight family does. The
  app's own themes are a separate catalogue (`HelmTheme.appThemes`,
  `AppTheme.swift`): there `backgroundHex` is only the page ground, and the
  terminal paints in `ThemeManager.terminalScheme`.
  `ThemeFamilySelfTest.checkPaletteShape` fails the run on one that does not,
  and also on a `pairId` that is one-way (`ThemeManager.toggle()` *silently*
  falls back to the plain Helm swap, so a broken pair drops the captain out of
  their family on a keystroke and nothing else notices).
  [`44-new-theme-families.md`](docs/history/44-new-theme-families.md).
- A Daylight-family restyle branches on `theme.isDaylight` (true for every app
  theme) and leaves the 24 other terminal schemes byte-identical. Branch **colour and geometry recipes** that
  way - never *structure*: a page whose column count depends on the theme is a
  bug, and shipped as one.

## Where VoiceOver's focus lands (full-app review 2026-12-23, FA-O-04)

The review carried one suspicion from the review before it.
Nobody had run VoiceOver over the Vegapunk sea, the reply card or SRE Lead's evidence pins.
This pass did not run VoiceOver either.
It fixed what the code makes checkable, made those checks permanent, and wrote the rest down as a manual checklist (`native/MANUAL-CHECKS.md`, section 22a).

### How it was found

A temporary walker ran over every page in the off-screen split shell and over Vegapunk with a card open and with the reply card open.
It listed five kinds of thing a VoiceOver user trips on, and the key view loop on Home.
Reading the code found two more: SRE Lead's divider and its evidence pins.

### What was wrong, and what changed

- **A Home card stopped Tab twice.**
  `HelmModuleCard` became the key view in R4-UX-05, and the button inside it (a `HoverHighlightView`) was a key view as well.
  The first stop was the card, which is not an accessibility element.
  Measured, the window then reported itself as VoiceOver's focus, so VoiceOver said nothing.
  The card is now the one key view, and it hands VoiceOver the button as the focus (`accessibilityFocusedUIElement`).
  The window asks the first responder for that, which was measured before relying on it.
  `HoverHighlightView.takesKeyboardFocus` keeps the button out of the loop.
  `HelmModuleCard.swift` is over the line budget and may only shrink, so the card's keyboard section moved, whole, to `HelmModuleCard+Keyboard.swift` (GL-36), and `card` and `cardClick` are internal for it.
- **A card with nothing to open was a button that did nothing.**
  The card's click recognizer was always enabled, so the inner view was always "activatable".
  It is enabled only while `onOpen` is set.
  `test_decorativeModuleIsSilent`, the test named for this, had built a plain `HoverHighlightView` instead of a card, so it could not fail for it.
- **The Vegapunk card and page took the focus and were not elements.**
  Opening a decision moved the keyboard focus to `VegapunkCardView`, and VoiceOver landed on the window.
  The card is a group named by its kind, task and headline ("Decision, lock-fix, ...").
  The page's stage is a group named Vegapunk.
  VoiceOver's Cancel closes the card, as Escape and a click on the dimmed sea do.
- **The popover's scrim and column take clicks VoiceOver cannot find.**
  That is deliberate, and `VoiceOverHasAnotherWay` says so with a reason the audit checks.
  The scrim's click closes the card, and Escape and Cancel do the same.
  The column's click does nothing.
- **Two of the three shortcut recorders had no name.**
  Dictation's and Settings > Capture's `KeyChordRecorderView`s were buttons VoiceOver read with no name.
  The name is now a required init argument, so a new recorder cannot ship without one.
- **The Sticky Board's note count had no role.**
  It was forced to be an element, and an `NSTextField` label forced that way reports `AXUnknown` (measured).
  It is static text now.
- **SRE Lead's divider could only be dragged.**
  It had the splitter role and a name.
  It now reports the pane's width as its value, and an increment or a decrement moves it 40pt through the drag's own path, so it is clamped and saved the same way.
- **An evidence pin was "SRE Lead evidence 3".**
  It now names the command it marks, and its number label is no longer read a second time as a child of its own.
  The first attempt told the label it was not an element, and its cell stayed the pin's child anyway (measured).
  The pin reports no children now, as `HoverHighlightView` does once it is a button.

### What was already right

The sea's ships were buttons with a spoken label (task, state, now, effort, project), a press that pins the card, and a frame that follows the moving ship.
The chart's islands and ships were the same, and so were the risk dots and the Log Pose after FA-UI-12.

### The checks

`AccessibilitySelfTest.trips(in:)` is the shared walker, with five rules:

- a hit target of this app's own with no name
- a nameless button
- a nameless image
- an element with no role
- a focus that lands on nothing

AppKit's own containers (split views, scroll views, text views, web views) are out of its scope.

- `FM_RUN_REVIEW2_A11Y_PERF_TESTS` walks every page, and checks Home's key view loop stops once per card.
  It adds about ten seconds to that suite.
- `FM_RUN_VEGAPUNK_VIEW_TESTS` checks the card and the page are what VoiceOver's focus lands on and what they are called, that Cancel closes the card, and walks the page with a call open and with the reply card open.
- `FM_RUN_DAYLIGHT_HARDENING_TESTS` checks the card is the one key view and hands VoiceOver its button, and that a card with nothing to open is not a button.
- `FM_RUN_SRE_LEAD_PER_TAB_TESTS` resizes the pane through VoiceOver's increment and decrement.
- `FM_RUN_PAGE_REDESIGNS_TESTS` reads an evidence pin's name and finds the pin from the terminal.

Each was shown to fail when its fix was reverted:

- the card's focus hand-off removed: "4 of 4 Home cards hand VoiceOver no element when focused", and the hardening suite's "a focused module hands VoiceOver nil"
- the button put back in the key view loop: "Tab stops on 4 view(s) inside a Home card that already took the stop"
- the click recognizer always enabled: "a module with no open action is announced as a button"
- the Vegapunk card not an element: the focus check, and the walker's "a silent hit target: VegapunkCardView" with a call open and with the reply card open
- the page not an element: "the page itself, focused, is the Vegapunk group" and the walker's "a focus that lands nowhere: VegapunkStage"
- Cancel doing nothing: "VoiceOver's Cancel closes the card"
- the scrim giving no reason: the walker's "a silent hit target: Scrim"
- the note count's role removed: "stickyBoard has 1 thing(s) VoiceOver trips on: an element with no role"
- the Dictation recorder unnamed: "dictation has 1 thing(s) VoiceOver trips on: a silent hit target: KeyChordRecorderView"
- the divider's increment removed: "VoiceOver's increment was refused"
- the pin's command left out: "VoiceOver reads the pin as SRE Lead evidence 1", at 1x and 2x
- the pin's children put back: "the pin's number is read again as a child of its own: NSTextFieldCell", at 1x and 2x

### Not done

- **VoiceOver itself was not run.** What it says, in what order, and whether it keeps up with a sailing ship are section 22a's manual checks.
- **The inner button's focus ring was not measured.**
  No focus ring draws in an off-screen window that is not key, so the choice to keep the card as the key view (whose ring R4-UX-05 shipped) was made to avoid an unmeasured visual change.
- **Sheets, popovers and menus were not walked**, only pages and Vegapunk's own card and reply card.
- **SRE Lead's divider has no keyboard path** without VoiceOver.
  ⌘J folds and opens the pane, and the width keeps whatever was last set.
