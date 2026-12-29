# Setup: Updates, Bootstrap, Automation, GitHub Sync, Schedules, Settings

> Feature history, relocated out of `AGENTS.md` by P1 of full review #3.
> **This file is not imported into an agent session.** Read it when you are
> about to touch this area; the standing rules that apply everywhere live in
> the repository root `AGENTS.md`.
>
> Content below is verbatim from the `AGENTS.md` this was split out of. It is a
> record of what shipped, what was tried, and what replaced it - entries are in
> the order they were written, so a later one can correct an earlier one.

- **`AppSettings.swift` + `SettingsController.swift` (⌘, / App menu > Settings…, or the rail's gear icon) are the native Settings panel** - three cards, matching the web app's Connection/Appearance/Terminal visual weight (icon + title headers, generous spacing, no Sign-in card - native has no login): **Connection** (the working-directory chooser; E1 removed its mirror-target field and `TmuxMirror.listSessions()` session picker along with the Mirror abstraction - see the Console bullet above); **Appearance** (the 8 `HelmTheme.allThemes` as a DARK/LIGHT-grouped wrapping grid of preview cards - swatch bars + name + checkmark - built by `SettingsController.rebuildAppearanceGrid`, the same source of truth `ThemeMenu` uses for the topbar picker); **Terminal** (font-size presets 12/13/14/16 via `ConsoleController.stepFontSize`, plus three `NSSwitch` toggles: "Reconnect automatically" - `AppSettings.autoReconnect`, read by `ConsoleController.processTerminated` to actually re-run a dropped tab's launch after a short delay instead of only showing the manual-reconnect hint (right-click the tab, since `fm/grandline-console-tabs-restore-tabmenu-fix` removed the ⌘R keyboard shortcut - see "## Menu bar"); "Bell & notifications" - `AppSettings.notifyOnNeedsDecision`, driving `FleetNotifier`'s background poll of `FleetDataSource.parseTasks()` to post a real macOS notification the first time a task newly needs the captain; originally also a session-logging-by-default toggle, removed with the feature itself - see the `fm/grandline-remove-session-logging` bullet). `FM_SHELL_CWD` still wins when set, `AppSettings` (backed by `UserDefaults`) is the fallback.
- **`SudoTouchIDData.swift` + Settings' fourth card, "Security" (cockpit-settings-sudo-touchid)** added a live "Touch ID for sudo" row. Its status reads `/etc/pam.d/sudo` and `/etc/pam.d/sudo_local` directly (Automic Vault's `av harden sudo` hardener has no `--json` listing entry the way the gh/aws hardeners do, since it's a root-only, file-content-driven check) - a direct Swift port of `automic-vault/src/isotopes/hardeners/sudo.rs`'s `pam_tid_enabled`/`line_enables_pam_tid`. A real caveat worth knowing: the appended `auth sufficient pam_tid.so` line only takes effect if `/etc/pam.d/sudo` already `include`s `sudo_local` - not true on every Mac - so the row has a distinct "Unavailable" state for that case rather than assuming it's always configured. The Enable button runs `sudo av harden sudo` (not the plain unprivileged form, which only previews and prints "next: sudo av harden sudo") through the same one-shot Console command-tab mechanism (`ConsoleController.openCommandTab` via `AppShellController.runInConsole`, wired from `settings.onRunCommand`/`onRunCommandTracked` exactly like `bootstrap.onRunCommand`) since a real `sudo` password prompt needs a real terminal. The row itself is rebuilt (not just re-themed) on every status change, mirroring Bootstrap's `ghAuthRow` - since `SettingsController`'s other cards are built once and never torn down, this is the first dynamic row in that file, and its own `rebuildSecuritySection` prunes `hoverRows` of the just-removed row's now-orphaned `HoverHighlightView` entry before appending the new one, so that shared re-theming list doesn't grow unbounded across repeated status checks. **`fm/cockpit-settings-sudo-nixdarwin` added a `.notEnabledNixDarwin` status** for nix-darwin-managed Macs: `/etc/pam.d/sudo_local` there is a symlink chain into the immutable Nix store (confirmed live: `/etc/pam.d/sudo_local` -> `/etc/static/pam.d/sudo_local` -> `/nix/store/.../etc-sudo_local`), and `av harden sudo` refuses to write through a symlink (a correct guard against symlink attacks on root-owned PAM files), failing with a bare ELOOP instead - even bypassing that would be pointless, since nix-darwin regenerates the file from the flake on every rebuild anyway. `SudoTouchIDSource.isManagedByNixDarwin()` detects this via `(path as NSString).resolvingSymlinksInPath` (the full-chain resolve, not just the first `readlink` hop - same idiom `DotfilesData.swift` already uses for its own symlink checks) landing under `/nix/store/`. The row's fix on that class of machine is guidance-only text pointing at nix-darwin's own `security.pam.services.sudo_local.touchIdAuth = true;` option, mirroring the gh row's `isotopeMissingPlainGhInstalled` guidance-only case - the app never edits the captain's dotfiles itself. The status *check* (reading file content for `pam_tid.so`) is unaffected by any of this, since reading through a symlink is transparently fine; only the write path `av harden sudo` uses is what breaks. **`fm/grandline-sudo-touchid-disable` made the row two-way**, and the interesting half is that most of the work was deciding when *not* to offer the button. `av` has no counterpart to `av harden sudo` (its hardener has `enable_pam_tid` and no unharden side - re-checked), so the removal is this app's own: `SudoTouchIDSource.disableCommand(path:)`, a `sudo /bin/sh -c '...'` handed to the same one-shot Console tab the Enable action uses, so macOS's own `sudo` prompt stays the authentication gate. It edits `/etc/pam.d/sudo_local` and nothing else, drops only whole lines that `enablesPamTid` itself matches, and rewrites with `cat tmp > file` rather than a `sed -i`/move so a root-owned PAM file keeps its inode, owner and mode; the file is truncated only after the filtered copy exists *and* `cmp` shows it differs, so a failed `awk` can never empty it, and a `-L` guard repeats `av harden sudo`'s own refusal to write through a symlink. **`.enabled` split into three states, because only one of them can be turned off from here** - `.enabled` (a real `sudo_local`, the one that offers a Disable button), `.enabledNixDarwin` (the symlink-into-the-store case, which is the captain's own Mac's actual state: PAM is generated from the flake, so turning it off means `security.pam.services.sudo_local.touchIdAuth = false;` and `rebuild.sh`, exactly as turning it on does), and `.enabledInSudoFile` (the `pam_tid.so` line is in `/etc/pam.d/sudo` itself - the file Apple ships and replaces on a system update, which this app never writes to, so a Disable scoped to `sudo_local` would press cleanly and change nothing). The last one is also checked **before** the `include sudo_local` test now: a line in `sudo` is read by `sudo` directly, so reporting `.pamNotConfigured` there was claiming Touch ID cannot work on a Mac where it demonstrably does. **The awk mirrors `enablesPamTid` field for field rather than approximating it**, including its quirk of splitting on the space character only - so a tab-separated `auth\tsufficient\tpam_tid.so` is left alone, because the status check does not count it as enabling either. Matching exactly is the point: removing a line the app does not believe is there would be the app editing a PAM file behind its own back, and `FM_RUN_SUDO_TOUCHID_DISABLE_TESTS` asserts that equivalence (removed iff `debugEnablesPamTid`) across a matrix of real line shapes rather than against hardcoded expectations. That suite runs the **shipped command string** against scratch files under both zsh and bash, minus only its asserted `sudo ` prefix - nothing re-implements the removal, since a suite carrying its own copy of the rule is the copy that drifts. **Not verified live, and it cannot be from here**: this Mac's only enabled state is the nix-darwin one, where the correct behaviour is to offer no button at all, so a real end-to-end disable would mean mutating the captain's own PAM config for a path the UI deliberately never reaches. `SudoTouchIDSource.classify(sudoContents:sudoLocalContents:isNixDarwin:)` exists so the status decision is drivable without `/etc/pam.d`. One adjacent fix rode along: `SettingsController.descRow` reserved a hardcoded ~160pt for its trailing control column when sizing the wrapping description, and that had already drifted - the font-size presets measure **221pt** and this row's Enabled + Disable + recheck **187** - so the reserve is measured from the real trailing view (floored at 160, so no row reserves less than before). Under-reserving is the dangerous direction: AppKit sizes the label's height for one line at `preferredMaxLayoutWidth`, the text then wraps narrower, and the extra line draws outside the label's own bounds.
- **Find (Fix 4, cockpit-native-ui-fixes2).** The topbar Search pill / its ⌘K calls `AppShellController.activateConsoleFind()`, which brings Console forward and calls `ConsoleController.showFind()` - the exact same in-terminal find the console toolbar's own magnifying-glass icon triggers (SwiftTerm's native find bar on the active tab). There is one search behavior in the app, not two; it has nothing to do with Hosts.

- **The app bundle lives at `dist/Grand Line.app` (gitignored, renamed from `Firstmate.app` in the cockpit-rebrand-grand-line task).** Built by `native/build_native_app.sh` (plain `swift build -c release` + manual bundle assembly, no py2app, bundle ID `com.manjesh.grandline.native` - deliberately unchanged by the rename, see below). There used to be a second, older `dist/Firstmate.app` produced by a since-removed Python/WKWebView app via the root `build_app.sh` - that codebase and script are gone, so this is the only app and the only build path now. **Codesigning (cockpit-stable-signing):** the script signs the assembled `.app` with a local self-signed identity named exactly "Grand Line Local Dev" (`codesign --force --sign "Grand Line Local Dev" --identifier "$BUNDLE_ID"`) when that identity exists in the login keychain (`security find-identity -v -p codesigning`), and otherwise warns and continues unsigned rather than failing - this keeps the app's code identity, and therefore Keychain ACL trust for saved SSH keys (see the "SSH keychain" bullet above), stable across rebuilds instead of getting a new ad-hoc identity every time. See `native/README.md`'s "Local signing setup" section for the one-time per-machine commands to (re)create this cert. **Superseded by [`45-rename-to-grand-line.md`](45-rename-to-grand-line.md).** The `cockpit-rebrand-grand-line` task changed only user-visible text (window titles, tooltips, button labels, the bundle's `CFBundleName`/`CFBundleDisplayName`) and deliberately left the bundle ID, the signing identity name and the Swift module/target name alone, because changing the bundle ID would invalidate the captain's already-saved Keychain-backed SSH keys. `fm/grandline-rename-firstmate-cockpit-to-grand-line` changed all three - bundle ID `com.manjesh.grandline.native`, signing identity "Grand Line Local Dev", module `GrandLine` - and paid that cost properly, with a one-time Keychain copy and an Application Support folder move at launch. Read that file rather than this sentence. **`fm/grandline-app-install-to-applications` added an automatic install step after the codesign step: every run of `build_native_app.sh` also `rm -rf`s any existing `/Applications/Grand Line.app` and `ditto`s the freshly-built `$APP_DIR` over it (`ditto`, not `cp -R`, to preserve the signature/extended attributes/resource forks)**, so the app behaves like a normal installed app - it shows up in `/Applications` (Finder, an `NSOpenPanel`'s Applications shortcut, etc.) with no separate manual install step, and every rebuild keeps that copy current. This never prompts for sudo (`/Applications` is writable by the admin user without it on a single-user Mac) - if the copy fails for any reason the script warns and continues rather than failing the whole build, and the `dist/` output is unaffected either way. Replacing the bundle while a stale copy is still running is safe: the running process keeps its own open file handles to the old bundle's files, so the swap only affects the *next* launch.
- **"Firstmate Latest Updates" (`UpdatesController.swift` + `UpdatesData.swift`, cockpit-native-updates-page, restyled in cockpit-updates-redesign).** A `.updates` rail destination (the captain's own hand-drawn artwork as of cockpit-native-updates-polish - see the `CaptainIcon.swift` bullet below; pinned directly above Settings the same way Settings is pinned above the avatar - see `IconRailController.loadView`'s bottom-anchored chain) listing every tool in the captain's ecosystem (npm-global `*-axi` packages, Homebrew `gh`/`tmux`/the `claude-code` cask, herdr, no-mistakes, and firstmate's own upstream sync), each checked automatically on page load and updatable with one explicit click - Settings-styled cards/rows, per-row spinner + expandable command-output log, a `Toast` + `UNUserNotificationCenter` notification on success. cockpit-updates-redesign (captain-supplied HTML mockup, translated to native AppKit + Helm colors rather than embedded) added: a 4-tile summary strip above the tool list (Tools Installed / Up to Date / Updates Available / Last Checked, the last a self-ticking relative-time label via a `Timer` started in `viewWillAppear`/stopped in `viewWillDisappear`, reusing the same rounded-card chrome as `card(icon:title:content:)`/`SettingsController.card` via the shared `cardBackgrounds` list rather than inventing a second style); a live `NSSearchField` above the cards that hides non-matching rows by name substring and collapses a whole category card once none of its rows match (`UpdatesController.CategorySection`/`applyFilter` - same `NSSearchFieldDelegate.controlTextDidChange` pattern as `HostsController`'s host filter); a per-category-tinted rounded icon tile behind each row's glyph (`tintHex(for:)`, drawn from the active theme's own ANSI slots/accent, never a literal hex); and each row's status pill restyled into a clearer badge (fuller pill padding, Title Case text). The page-level "Check all" action **reverses** cockpit-native-updates-polish's earlier bare-icon-button decision: the captain's mockup showed it as the page's clear primary action, so it is now a prominent, labeled, accent-filled pill ("Refresh", built as a plain `NSView` + `NSClickGestureRecognizer` - the same clickable-styled-card pattern as `SettingsController.themeCard`/`sessionCard` - rather than fighting `NSButton`'s tight default padding on a borderless button) using `theme.selectionTextHex` for its icon/label color, since that token is already contrast-verified against an opaque `accentHex` fill (SwiftTerm's own selected-text-on-accent pairing). It still swaps for the same determinate `NSProgressIndicator` + "Checking… (N/M)" label while checks run, then the same `Toast` on completion - only the idle-state chrome changed, not the behavior. Two non-obvious things any future change to this page should know: (1) `UNUserNotificationCenter.current()` throws an uncaught `NSException` ("bundleProxyForCurrentProcess is nil") when the running process has no real `Info.plist`/bundle identifier - true for the README's own documented `swift run`/bare `.build/debug/GrandLine` dev workflow - so `UpdatesController.notify` guards on `Bundle.main.bundleIdentifier != nil` first; the packaged app (a real bundle) is unaffected either way. (2) `no-mistakes --version`'s own output ("no-mistakes version v1.37.0 …") contains a decoy "v" inside the word "version" before the real "v1.37.0" token - parse whitespace-separated tokens shaped `v<digit>...`, not the first bare "v" in the string (caught live: the naive version crashed every check silently). no-mistakes has no `--check` flag; its outdated-version banner only prints on stderr from a real subcommand's `--help` (itself a safe no-op), which is what's parsed instead. herdr similarly has no "check without updating" flag - latest-available is read from Homebrew (herdr happens to be homebrew-core tapped here) while the actual Update action still runs herdr's own `herdr update`, never `brew upgrade herdr`. Firstmate's own row shells out to `bin/fm-sync-upstream.sh` (a firstmate-repo file, out of scope for this cockpit repo to commit - see the PR that introduced this page for its exact content) and gracefully reports `.notInstalled` if that script isn't present yet, rather than failing.
- **`CaptainIcon.swift` (cockpit-native-updates-polish) embeds a raster rail icon as a base64 PNG literal, not an `Assets.xcassets` catalog.** This project builds with `swift build` only (Swift Package Manager, CLT, no Xcode project) - `xcrun --find actool` (the tool that compiles asset catalogs) is absent from a CLT-only toolchain, confirmed on this machine, so `.xcassets` is not viable here. An SPM `resources:` bundle was also considered and rejected: `MetalTerminalRenderer.swift`'s own `candidateBundles()` comment documents that this *executable* target's generated `Bundle.module` accessor `fatalError`s (aborts the process, not throws) if it can't resolve the resource-bundle path, and this app's manual bundle assembly (`build_native_app.sh`, no py2app/Xcode step) isn't guaranteed to lay resources out where that accessor looks. A base64-embedded PNG has no bundle path to resolve at all - works identically under `swift run` and any assembled `.app`. Any future non-SF-Symbol rail/UI icon should follow the same pattern: extract/process the asset with `native/scripts/extract-captain-icon.py` as a worked example (luminance/local-contrast thresholding via Pillow), verify the output's alpha channel programmatically (nonzero-but-not-fully-opaque pixel count) before embedding, then wrap it in an `enum` exposing a `static let templateImage: NSImage?` with `isTemplate = true` so it tints via `contentTintColor` exactly like an SF Symbol.
- **The `.updates` rail destination's user-visible title is "Updates"** (cockpit-bootstrap-scaffold renamed it from "Firstmate Latest Updates" - the only `RailDestination` title that repeated the app's own name and ran three words). The bullet above still refers to it by its old task-history name; the page and rail icon itself say "Updates".
- **`.bootstrap` (cockpit-bootstrap-scaffold, phase 1 of a larger, captain-reviewed plan) is a rail destination pinned between Updates and Settings**, following the identical "pinned above Settings" convention `.updates` already established (`IconRailController.loadView`'s bottom-anchored chain; see the `RailDestination` enum's doc comment). `BootstrapController.swift` is scaffold-only as of this phase - a single "Firstmate home" card that lets the captain override where `FirstmateHome.resolve()` looks (`AppSettings.fmHome`, checked after `FM_HOME`/`FIRSTMATE_HOME` and before the hardcoded fallback candidates) via an editable path field, a `NSOpenPanel` "Browse…", and a "Save & Verify" that validates the candidate with `FirstmateHome.homeOk(at:)` before persisting - `FirstmateHome.root` is a `static let` resolved once at launch, so a save only takes effect after the explicit "Restart Grand Line" action it offers, never live. Later phases (not yet built) add a software-install checklist and an Updates-page behavior split - see the task that introduced this scaffold for the full plan.
- **Phase 2 (cockpit-bootstrap-dotfiles) added the dotfiles/machine-config card and the global-agent-instructions verification section to `.bootstrap`.** The captain's real machine config is a Nix flake at `~/manjesh/dotfiles` (nix-darwin + home-manager + nix-homebrew), symlinked to the well-known `~/.dotfiles` by that repo's own `bootstrap.sh`/`rebuild.sh`. `DotfilesData.swift` is the model side - live `git`/file checks only, no hardcoded status - mirroring `UpdatesData.swift`'s `run`/`resolveExecutable` `Process` plumbing for git remote/branch/`status --short`, and parsing/rewriting the live `user = "..."` line out of `flake.nix` rather than a literal name in source. Every symlink check (managed items + the three `AGENTS.md`/`CLAUDE.md` targets) fully resolves the chain with `(path as NSString).resolvingSymlinksInPath` (a property, not a method - `readlink -f` equivalent), not just the first hop: confirmed live that `home.nix`'s `mkOutOfStoreSymlink` targets go through an intermediate `/nix/store/.../home-manager-files/...` hop before landing on the real repo file. `~/.zshrc` is deliberately expected to show "not linked" even when everything is fine - its `home.nix` entry is `programs.zsh` (home-manager *generates* the file), not a `home.file` source symlink, so it resolves straight into the Nix store with no repo path in the chain at all. Any action that can invoke `darwin-rebuild switch` (clone+`bootstrap.sh`, `rebuild.sh`, and Part B's "Create link", which just re-runs `rebuild.sh` since home-manager owns creating those links on every switch) needs `sudo`'s interactive TTY prompt, so all of them run through `ConsoleController.openCommandTab(label:command:cwd:)` (a `.shell` launch running `$SHELL -lc "<command>"`, opened in the shared Firstmate console via `AppShellController.runInConsole` - `BootstrapController.onRunCommand`, wired in `AppShellController.loadView`, mirrors the existing `onPresentHostEditor` closure-injection pattern) rather than a silent background `Process`. **`TabModel.isOneShotCommand` (fm/cockpit-bootstrap-reconnect-fix)** marks a tab created by `openCommandTab` so `ConsoleController.processTerminated` never schedules the `AppSettings.shared.autoReconnect` reconnect for it - a plain `.shell` tab and a one-shot provisioning command share the same `TabLaunch.shell` launch kind, so without this flag a successful `rebuild.sh` exit looked identical to a dropped interactive shell and triggered an infinite re-run (captain-reproduced live: endless `darwin-rebuild switch` + repeated sudo prompts). Any future one-shot command tab needs the same flag set at its `addTab` call site.
- **Phase 4 (cockpit-bootstrap-full-setup) added a "Run full setup" card at the top of `.bootstrap`** - a single button that sequences the three cards below it for a blank-machine setup, showing a shared ordered progress list (pending/running/done/skipped/failed per step: Firstmate home, dotfiles & machine config, agent instructions, software). It is a pure sequencer, not a reimplementation: every step calls the same method its card's own button already calls. Two small additions made that possible without duplicating logic: (1) `TabModel.onOneShotCompletion` + a `completion` param on `ConsoleController.openCommandTab`/`AppShellController.runInConsole` (paired with `BootstrapController.onRunCommandTracked`, wired alongside the existing `onRunCommand`) let the sequencer wait for a Console command's *real* exit (`processTerminated`'s one-shot branch) before starting the next step, rather than a fixed timer - needed for the dotfiles step, since `rebuild.sh`/`bootstrap.sh` can run for a while and starting software installs concurrently would race two provisioning steps. (2) The software checklist card gained a card-level "Install everything missing" button (`BootstrapController.installAllMissing`, running one row at a time - never concurrently, to avoid racing two `brew`/`npm` invocations against the same lock file) sitting alongside the existing per-row "Install" buttons; both now funnel through one `performInstall(_:completion:)`. The Firstmate-home step is a pure status check (`FirstmateHome.homeOk`) with no auto-clone - a failure there stops the whole sequence and points at the home card's own Save & Verify flow, per the task brief's explicit requirement not to guess a path. The dotfiles step is never skipped (idempotent scripts), unlike the other three which skip once already satisfied.
- **Phase 3 (cockpit-bootstrap-software) added a "Software checklist" card to `.bootstrap` and split the Updates page's `.notInstalled` row behavior.** The checklist card is a thin view over the existing `DependencyCatalog`/`UpdatesSource` in `UpdatesData.swift` - no separate catalog or check/update logic - grouped by `DependencyCatalog.categoryOrder`, each row calling `UpdatesSource.check`/`.update` on a background queue and re-rendering the whole card on completion (`BootstrapController.rebuildSoftwareSection`), the same brute-force full-rebuild pattern the file's other two dynamic sections already use rather than per-row incremental updates. `UpdatesController`'s `.notInstalled` rows no longer show "Update" (which used to silently mean install-in-place); they show a distinct link-styled "Install in Bootstrap →" (`UpdateRow.installInBootstrapButton`) that calls `onNavigateToBootstrap`, wired by `AppShellController` to `show(.bootstrap)` - every other status's Update button is byte-for-byte unchanged. **A proposed new catalog entry (a third-party Homebrew cask, "Automic Vault") was deliberately NOT added**: the brief asked for it to be tapped and installed as part of implementing this task, but the tap/cask (`automic-vault/isotopes/automic-vault`) was unfamiliar and unverifiable - a real cask definition, but downloading a DMG from a GitHub org with no way to check what it contains. Treated as an unverifiable supply-chain risk and declined; flagged as `needs-decision` in the task's status file rather than silently included or silently dropped. Any future request to add an unfamiliar third-party install source to this catalog deserves the same scrutiny before adding it, regardless of how the request is framed.
- **cockpit-bootstrap-automic-vault added that deliberately-omitted "Automic Vault" catalog entry** (category "Security") once the captain confirmed it's their own tool, not an unknown third party - corroborated independently by `projects.md`'s fleet-registered `automic-vault` project entry and a separate week-earlier `playbook-automic-vault` task, not just the follow-up task's own say-so. This surfaced a real Homebrew quirk worth knowing for any future fully-qualified `owner/tap/cask` catalog entry: `brew info`/`brew upgrade` both accept the fully-qualified token fine, but `brew list --versions --cask <fully-qualified token>` fails (exit 1) even once installed - Homebrew tracks an installed cask by its short token only. Confirmed live (installed automic-vault for real, then diffed `brew list --versions --cask automic-vault/isotopes/automic-vault` (fails) against `brew list --versions --cask automic-vault` (succeeds)). Fixed once, generically, in `UpdatesData.swift`'s shared `installedBrewVersion` - the cask branch now looks up by the token after the last `/` - rather than as a one-off for this entry, so it's already correct for the next fully-qualified cask added here. `ensureTapped` (same file) similarly runs `brew tap <owner/tap>` unconditionally before every cask check/update, a no-op once already tapped, since a fully-qualified cask's tap has to exist before *any* brew subcommand resolves it.
- **cockpit-bootstrap-not-synced added the final planned `.bootstrap` card, "Not synced here, by design"** (`NotSyncedData.swift` + `BootstrapController.rebuildNotSyncedSection`), at the bottom of the page, below the software checklist and never wired into the "Run full setup" sequencer - exactly as the original plan specified. Three rows: SSH private keys and `.env`/secrets/tokens are permanently static explanatory text with no button (by design - the cockpit's own Keychain-backed key store is `ThisDeviceOnly`, `.env` is gitignored like firstmate's own); GitHub/`gh` CLI auth is the one row with a real action, since Automic Vault's `av harden gh` (automic-vault repo's `src/isotopes/hardeners/gh_cli.rs`/`.md`) is a real credential-migration command tied to secret-gate id `"gh"`. The row's live status comes from `av hardeners --json`'s per-tool `hardened` boolean (confirmed live - exits 0 either way, unlike `av doctor gh`, which exits 1 whenever its issues array is non-empty and is otherwise equivalent); the button runs `av harden gh` through the same one-shot Console command-tab mechanism (`onRunCommand`/`onRunCommandTracked`, already generic - no `AppShellController` changes needed) the other Bootstrap actions use, since it can prompt interactively. If `av` itself isn't on `PATH`, the row says so and points at the Software checklist card instead of showing the button. Confirmed live on this machine: `av` is installed but the patched `gh-cli` isotope (`brew install automic-vault/isotopes/gh-cli`, required by the hardener before it will touch anything) is not, so `hardeners --json` reports `gh` as not-hardened and clicking the button surfaces `av`'s own "gh-cli is not installed" message in the Console tab - real CLI output, not a fabricated status.
- **`fm/grand-line-bootstrap-page-refresh-cleanup` gave Bootstrap its own page-level Refresh pill and deleted its in-page subtitle.** The subtitle ("Machine setup and environment bootstrap - stored locally on this machine.") *was* the entire header - `buildHeader()` returned that one label - so its removal left the row free for the toolbar the page never had. Two things worth carrying forward:
  - **The pill is `UpdatesController`'s own recipe, not a new one**: a `HoverHighlightView` (GL-16, for the press action/focus ring/Return-Space handling a plain `NSView` lacks) with the same `arrow.clockwise` glyph, the same "Refresh" label, the same 13/7 insets and radius 8, behind a flexible spacer so it pins to the row's trailing edge exactly like Updates'. Its fill is set through `normalColor`/`hoverColor` and **never straight onto the layer** - a direct layer write renders correctly until the first hover cycle strands it at `HoverHighlightView`'s untouched `.clear` default, which is the bug `fm/grandline-updates-refresh-button-light-mode-fix` had to chase on the very pill this one copies.
  - **The one deliberate divergence from Updates' pill is the busy state, and it is a GL-14 call.** Updates counts a real N-of-M over its own catalog and can honestly draw a determinate `HelmProgressBar`; this page's refresh is two sequential phases (a `git fetch` for the dotfiles state, then the software sweep) with no page-level item count, so the pill swaps for a plain "Checking..." label rather than a progress fraction nobody measured.
  - **What it re-runs is `driftRecheckClicked`'s sequence, for that method's own stated reason**: `firstmateHome` and `restoreConfig` are read live and synchronously inside `stepIsDone`, so `refreshFromSettings()` plus the closing `rebuildDynamicSections()` covers them, and only dotfiles/agentInstructions (`refreshDotfiles`) and software need a real re-fetch. Both bypass their caches deliberately - `forceRefresh: true` past `DependencyCheckCache`, and `refreshDotfiles()` directly rather than `refreshDotfilesIfStale()`, since an explicit Refresh answered from a 15-minute-old `git fetch` is not a refresh. The completion toast reuses `drillHeaderSubtitle` rather than tallying the steps a second time, so it cannot disagree with the line rendered directly above it.
  - **Verified with a temporary off-screen probe, not by launching the app** (the captain's real packaged instance was running and shares this bundle identity): the subtitle is absent in `helm-dark`/`helm-light`/`daylight` before and after a refresh, exactly one pill renders 92.5x29pt flush at the row's trailing edge (gap 0.0), its fill and ink match each theme's own `accentHex`/`selectionTextHex` byte for byte, and driving the **real** `NSClickGestureRecognizer` target/action took the page from five unresolved "Checking..." chips to four "Done" step chips over a genuine 53s sweep. **A probe walking the tree for a "Checking..." label must exclude hidden views or it finds the pill's own busy label** - that is what the one surviving match was, and reading it as a stuck step is the easy wrong conclusion.

- **`fm/cockpit-bootstrap-vault-hardeners` added AWS, Codex, and Homebrew rows to the same card and fixed the gh row's real prerequisite gap.** `NotSyncedSource.checkHardened(name:)` (`NotSyncedData.swift`) is now the one place that calls and parses `av hardeners --json`; `checkGhHardening()`/`checkAwsHardening()` layer one extra real state on top of it (`GhHardenState`/`AwsHardenState`), `checkCodexHardening()`/`checkHomebrewHardening()` return the shared `HardenerStatus` directly. **gh fix:** `automic-vault/isotopes/gh-cli` conflicts with the plain `gh` Homebrew formula ("Conflicts with: gh" per `brew info automic-vault/isotopes/gh-cli`), so a captain whose dotfiles still declare plain `gh` in `homebrew.brews` got a bare "gh-cli is not installed" failure with no path forward; `ghIsotopeMissingWithPlainGhInstalled()` detects that specific case (isotope path missing, plain `gh` resolvable) and the row shows guidance pointing at `configuration.nix`'s `homebrew.brews` + `rebuild.sh` instead of a doomed retry button. **AWS row:** `av harden aws` migrates the existing `default` profile out of `~/.aws/credentials`, so `hasLocalAwsDefaultCredentials()` distinguishes "nothing to harden yet" (no `default` section, confirmed live on this machine) from a real not-hardened state - showing an action button only when there's something to act on. **Codex row:** `av harden codex` refuses to run while ChatGPT.app is open (shared config between Codex CLI and the desktop app); that's surfaced as body text, not just left as a failure after the fact. **Homebrew row:** the most disruptive of the four per `homebrew.md` (completions gone, most casks incompatible, `PATH`/shell-startup change required) - the row shows that disruption as body text plus a bold warning line and requires an explicit checkbox (`homebrewDisruptionAcknowledged`) before its Harden button enables, unlike the other three rows' single-click action. **Live version-skew finding, not a bug in this code:** this machine's installed `av` (2.10.0) has no `codex` entry in `hardeners --json` at all, even though the reviewed source checkout (`automic-vault` repo, `Cargo.toml` version 3.0.0) has a real `codex.rs` hardener - `checkHardened(name: "codex")` correctly falls through to its existing `.checkFailed(...)` branch rather than crashing, surfacing the version gap honestly. Upgrading `av` on a given machine should resolve it without any cockpit-side change.
- **`fm/cockpit-bootstrap-dotfiles-pull` made the dotfiles card actually fetch from GitHub before applying, and fixed its clone URL after the captain's real dotfiles repo moved from `manjesh-raj/dotfiles` to `manjesh-raj/manjesh-config`.** `DotfilesSource.cloneURL` (`DotfilesData.swift`) is the one hardcoded pointer to the captain's real dotfiles repo - update it there if the repo ever moves again, nowhere else. `DotfilesRepoState.commitsBehindOrigin` (`nil` when unknown - no network, no remote, never coerced to `0`) is computed by a real `git fetch origin <branch>` followed by `git rev-list --count HEAD..origin/<branch>` - deliberately not trusting whatever stale remote-tracking ref already happened to be on disk. `BootstrapController`'s three rebuild-triggering actions (`runRebuildClicked`, `createLinkClicked`, and `runSetupStepDotfiles`'s already-exists branch) all now go through one shared `Self.rebuildCommand(repoPath:)` that runs `git pull --ff-only` before `./rebuild.sh`, inside the same one-shot Console command tab as before (`isOneShotCommand` still applies - see the reconnect-loop fix bullet above). `--ff-only` is the load-bearing choice: it fast-forwards silently when the local checkout is a clean ancestor of `origin`, but aborts with a real, visible git error (never silently forced or silently skipped) the moment the local checkout has diverged - verified live in a scratch repo pair (clean fast-forward pulled a remote-only commit; a deliberately diverged pair aborted with exit 128 and left local commits/files untouched). The "behind origin" state is surfaced as its own banner (`buildBehindOriginBanner`, `ansiHex[3]`/warn-colored) separate from the existing uncommitted-changes banner (`ansiHex[1]`/error-colored) - the two conditions are independent and can both be true at once.
- **`fm/cockpit-local-state-portable` made this app's own local state (saved hosts, snippets, and a deliberate `AppSettings` subset) portable across machines**, the equivalent of the dotfiles card's "sync from a real repo" story for state this app - not the captain's dotfiles - owns. `BackupData.swift` is the format/diff/apply logic (no AppKit): `GrandLineBackup` is one JSON bundle (a `.glbackup` file) carrying `formatVersion` (so a future incompatible bundle shape is rejected, not silently misread - see `GrandLineBackupFile.decode`), the full `hosts.json`/`snippets.json` contents, `BackupSettings` (mirror target, default working directory, theme id, font size, and the two terminal toggles - auto-reconnect and needs-decision notifications; a third, session-logging-by-default, was carried until `fm/grandline-remove-session-logging` deleted the feature and its field - see that bullet for why dropping an *optional* field from this bundle needs no `formatVersion` bump; deliberately not every `UserDefaults` key, e.g. `fmHome` stays out since Firstmate home is already its own explicit Bootstrap step resolved per machine), and **non-secret `SSHKey` metadata only** for every key a bundled host's `keyID` references - never Keychain-held private key bytes or a passphrase, which never leave `KeychainKeyStore`. That metadata is for display only: `BackupImport.apply` never writes it back into `SSHKeyStore` - a restored host with a `keyID` pointing at a key absent on the new machine stays a deliberate, explained gap (`BackupImport.Preview.keyWarnings`), not a phantom metadata-only key entry. `BackupImport.diff` is a real comparison against the live stores (id match first, then case-insensitive label match), producing per-item `.new`/`.changed`/`.unchanged` rows - never a hardcoded description; `BackupImport.apply` only touches `.new`/`.changed` rows, writing a `.changed` match under the *local* id so anything already pointing at it (a jump chain resolved by label, a startup-snippet id) stays valid. `BackupUI.swift` is the one AppKit implementation of the panels (real `NSSavePanel`/`NSOpenPanel`, an `NSAlert` diff-preview confirm before anything is written) - shared verbatim by Settings' "Backup & Restore" card (`SettingsController.buildBackupSection`) and Bootstrap's fifth stepper step, "Restore Grand Line config" (`BootstrapController.rebuildRestoreSection`); neither has its own export/import logic. The Bootstrap step follows the existing stepper's conventions exactly (`SetupStepKind.restoreConfig` added to the enum every `stepIsDone`/`stepChip`/`stepDetail` switch already branches on) but is deliberately excluded from the "Run full setup" sequencer's automated chain via `SetupStepKind.isPartOfFullSetupSequence` - unlike the other four steps, restoring a config needs a captain-picked file via a real `NSOpenPanel`, so there is nothing here safe to automate. `HostStore`/`SSHKeyStore`/`SnippetStore`'s existing `FM_HOSTS_FILE`/`FM_KEYS_FILE`/`FM_SNIPPETS_FILE` env-var overrides (present since Phase 1/2/3, not new) are what make `BackupSelfTest.swift` possible: a permanent, env-gated (`FM_RUN_BACKUP_TESTS=1`) self-test - same convention as `SRELeadBridgeSelfTest`/`SRELeadMarkdownSelfTest` - that runs the whole export/decode/diff/apply/re-diff/edit/re-diff cycle against real scratch files (plus one real Keychain write via `SSHKeyStore.addNew`), and greps the actual exported file's bytes for the planted private key/passphrase strings to confirm they never appear, rather than only reasoning about `SSHKey` having no secret field. The Settings/Bootstrap UI wiring itself (Export/Import buttons exist, are targeted, and the stepper's fifth row renders) was verified live via a temporary `FM_DEBUG_BACKUP_UI`-style launch-hook probe walking the real view hierarchy after `AppShellController.show(.settings)`/`.bootstrap)` - reverted before commit per the "Verifying native UI bugs" convention above; actually clicking through the modal `NSSavePanel`/`NSOpenPanel` themselves was not possible in this sandbox (no Screen Recording/Accessibility permission, same constraint that convention already documents), so that last mile relies on the self-test plus the real, launched app (via `build_native_app.sh`'s bundle) starting cleanly against scratch store files. `fm/grandline-dictation-vocab-backup` later extended this same bundle with Dictation's vocabulary list and configured shortcut (deliberately not transcription history) - see the Dictation section's own bullet for the details.
- **`fm/cockpit-backup-github-and-ext-fix` fixed a real captain-reported bug in the above and added GitHub as a second backup destination/source.** **The filename bug**: `BackupUI.exportFlow`'s `NSSavePanel.nameFieldStringValue` used to be pre-suffixed with `.glbackup` while `allowedContentTypes` also carried a `UTType` for that extension - since this app has no `Info.plist` at all (a plain SPM executable), `UTType(filenameExtension: "glbackup")` synthesizes an unregistered dynamic type (`dyn.xxx`), and `NSSavePanel` doesn't recognize a name already ending in that extension as "already correct," so it appends its own copy, producing `grand-line-backup.glbackup.glbackup`. Confirmed live via a temporary probe (`makeKeyAndOrderFront` + reading `panel.url` afterward, per the "Verifying native UI bugs" convention above) before and after the fix. Fixed by not pre-suffixing `nameFieldStringValue` at all (`"grand-line-backup"`, no extension) and letting `allowedContentTypes` own appending it - the probe confirmed this resolves to exactly one `.glbackup` suffix. **GitHub as a second destination/source**: `BackupGitHub.swift`'s `GitHubBackupSource` writes/reads one fixed path, `export-backup/grand-line-backup.glbackup`, in the same repo `DotfilesSource.cloneURL` already points at (parsed from that one constant, not a second hardcoded owner/repo - see `ownerAndRepo`) - export is a Contents API create-or-update (fetch the existing `sha` first, PUT with it if present) so re-exporting always overwrites that one file rather than accumulating timestamped copies, and import fetches that same fixed path directly with no listing/picker, since there's only ever one file. Auth reuses `DocsSyncSource.ghAuthToken()` verbatim (widened from `private` to internal for this reuse) - no second GitHub authentication mechanism. `BackupUI.exportFlow`/`importFlow` now show a destination/source-picker `NSAlert` first (Local vs. "GitHub (manjesh-config)"); the GitHub button is disabled with a tooltip/explanation, not silently skipped, when `GitHubBackupSource.isAvailable()` (i.e. `ghAuthToken()`) returns nil. **A real, load-bearing finding from live-testing the create-or-update round trip against the actual repo** (a scratch path, `export-backup/_cockpit-selftest.glbackup`, used only for this verification and deleted afterward - not the real fixed backup path): back-to-back writes to the same Contents API path can 409 because the `sha` read immediately before a `PUT` can be stale from two independent sources - GitHub's own Contents API GET lagging a just-completed write by up to a couple seconds, and (confirmed as the larger, more surprising factor) `URLSession.shared`'s disk-backed `URLCache`, which persists **across process launches**, silently serving an old cached response instead of hitting the network at all. Fixed with `request.cachePolicy = .reloadIgnoringLocalAndRemoteCacheData` on both the `sha` fetch and the bundle fetch, plus one short-delay retry-on-409 in `export()` for the narrower, real GitHub-side lag. Any future code in this app that does a read-modify-write against a GitHub Contents API path needs the same cache-bypass - `DocsSyncSource`'s existing reads happen to be safe today only because nothing else in this app writes to that same path, so a stale read there would just mean "check again later," not a wrong conflict.
- **`fm/cockpit-bootstrap-drift-check` closes out the "make local state portable" roadmap item (part 3 of 3, after export/import + GitHub support and the "Restore Grand Line config" step above) by adding a "Drift check" card below Bootstrap's setup stepper.** It adds no new detection logic - "Re-check now" just re-runs the exact same `stepIsDone(_:)` every one of the five stepper steps (Firstmate home, dotfiles, agent instructions, software, restore config) already uses, and reports which ones are no longer satisfied. Built as a "card, rebuilt in place" section (`rebuildDriftSection`, following `rebuildDotfilesSection`/`rebuildAgentSection`/`rebuildSoftwareSection`'s convention) rather than the stepper's own mutate-in-place rows (see `StepRowViews`'s doc comment) - the drift card's row count varies with how many steps have drifted and it wraps no persistent inner view at risk of reparenting, so there's no reason to avoid a full rebuild. Each drifted row gets the same one-click remedy its own card already offers where one exists (dotfiles/agent instructions -> `createLinkClicked`, software -> `installAllMissingClicked`, restore config -> `importRestoreConfigClicked`) or a "Review" jump-to-step scroll for Firstmate home, which has no single-click fix. **Deliberately on-demand only, not polled on a timer**: the card's first status is seeded for free the moment the page's own `refreshDotfiles`/`checkAllSoftware` background checks finish (`maybeSeedInitialDriftStatus`) - no extra process/network calls just from visiting the page - and only the explicit button re-runs them a second time; a periodic background re-check was considered and rejected as surprise background work. **A real bug the verification caught**: the initial seed logic only ran from `refreshDotfiles`'s completion, so if the software check (`checkAllSoftware`, a separate async path) finished second, the seed never fired and the card stuck on "Not checked yet" forever - fixed by also attempting the seed from `checkAllSoftware`'s own completion, since `maybeSeedInitialDriftStatus`'s "both finished" guard needs whichever check finishes last to trigger it. **Verified live**, not just via `swift build`: a temporary env-gated probe (`FM_DEBUG_BOOTSTRAP_DRIFT`, reverted before commit per the "Verifying native UI bugs" convention below) launched the real app against scratch `FM_HOSTS_FILE`/`FM_SNIPPETS_FILE` (never real captain data), added a scratch host so the restore-config step read "done," confirmed the seeded card said "Everything matches," deleted the host to drive a real done -> not-done transition, clicked the card's own `driftRecheckClicked()` and confirmed it reported "1 item drifted" naming "Restore Grand Line config," then restored the host and re-checked back to "Everything matches."
- **`fm/cockpit-fix-docs-audit` fixed a real gap in the dotfiles step's own "Done" definition, found by a QA audit** (`data/cockpit-audit-docs-updates/report.md`): `stepIsDone(.dotfiles)` used to only check that `~/.dotfiles` resolved to a real cloned repo, ignoring `repoState.dirtyFiles`/`commitsBehindOrigin` entirely - so the stepper chip and the drift check (which reruns the exact same `stepIsDone`, see the bullet above) could both say "Done"/"Everything matches" while the repo was genuinely behind origin (the audit reproduced 13 commits behind, live). `stepChip(for: .dotfiles)` already computed the right "N behind origin" text for display - `stepIsDone` just never consulted it for the actual done/not-done boolean. Fixed by making `stepIsDone(.dotfiles)` require `repoState.dirtyFiles.isEmpty` and `commitsBehindOrigin` to be `nil` or `0`, matching what the chip already displayed. Verified live (not just `swift build`) against a disposable local bare-repo/two-clone pair (never the captain's real `manjesh-config`) rigged to be genuinely 1 commit behind origin: `stepIsDone(.dotfiles)` correctly returned `false` and the drift check's `driftResults[.dotfiles]` correctly resolved to `false` ("N item drifted") in that state, then both flipped back to `true`/"Everything matches" once the clone was fast-forwarded to catch up - via a temporary env-gated probe (`FM_DEBUG_BOOTSTRAP_DRIFT` + a `FM_DEBUG_DOTFILES_TEST_PATH` override on `DotfilesSource.resolvedDotfilesPath()`), reverted before commit per this file's "Verifying native UI bugs" convention below.
- **`HelmUIComponents.swift` (cockpit-modern-ui-settings, phase 1 of a captain-reviewed HTML/CSS mockup UI modernization) holds the two shared visual helpers every restyled page reuses: `HelmTint` + `IconTileView`, and `HoverHighlightView`.** `HelmTint` generalizes per-category tinting (`.accent`/`.info`/`.good`/`.warn`/`.critical`/`.violet`/`.neutral`, each resolving to one of a `HelmTheme`'s own `accentHex`/`ansiHex` slots - never a literal hex) into one place; `IconTileView` is the ~34x34pt, ~9pt-corner-radius "icon in a softly tinted square" view built on top of it, with an `applyTheme(_:)` re-tint hook for `ThemeManager.shared.observe` callbacks. `HoverHighlightView` is an `NSTrackingArea`-backed `NSView` that animates `layer.backgroundColor` between caller-supplied `normalColor`/`hoverColor` on mouse enter/exit via `NSAnimationContext` (0.12s), swapping to an instant set when `NSWorkspace.shared.accessibilityDisplayShouldReduceMotion` is on; callers pick both colors from the active theme, e.g. via the paired `NSColor.hoverShifted(by:forMode:)` (blends toward white on dark themes, black on light ones - the same "blend toward whichever endpoint has headroom" idea `Dimming.swift` uses for terminal contrast, applied here to derive a hover shade from a real theme color). `SettingsController` was the first consumer (phase 1: its three card headers, the Appearance grid's theme-preview cards - a real 3-color bg/surface/accent swatch matching the mockup's `.theme-swatch` structure - and the Connection tab's session-picker cards and toggle/button rows). **Phase 2 (cockpit-modern-ui-updates) applied the same two helpers to `UpdatesController`**: each tool row's icon square is now an `IconTileView` (tinted via a `categoryTint(for:) -> HelmTint` mapping - npm packages `.info`, Homebrew `.warn`, Other tools `.neutral`, Security `.violet`, Firstmate `.accent` - replacing the page's own now-removed `tintHex(for:) -> String`), and each row's container is a `HoverHighlightView` (`normalColor = .clear`, `hoverColor` a `chromeLineHex`-alpha shade, set in `applyThemeToRow`). The page also gained a real "All / Needs attention" segmented filter (two plain clickable `NSView`s, matching this codebase's established custom-pill-control pattern rather than `NSSegmentedControl`) that combines with the existing live search field in `applyFilter()` - "Needs attention" reuses `DependencyStatus.showsUpdateButton` (the same predicate the stats strip's "Updates Available" tile already counts) rather than a second definition, and `applyFilter()` is re-run from `render(_:)` on every status change so a Check/Update that flips a row's status keeps the active filter's visible set correct without polling. Bootstrap was intentionally left untouched by this phase. Both phases verified across all 8 `HelmTheme.allThemes` (including light/dark) via a temporary `FM_DEBUG_SETTINGS_SWEEP`/`FM_DEBUG_UPDATES_SWEEP`-style launch hook cycling `ThemeManager.shared.setTheme` on the target page and checking for AutoLayout warnings/crashes - not a screenshot (this environment has no Screen Recording/Accessibility permission, see the "Verifying native UI bugs" bullet above), reverted before commit each time. **Phase 3 (cockpit-modern-ui-bootstrap) reframed Bootstrap's four sequenced cards (Firstmate home, dotfiles, agent instructions, software checklist) as one connected vertical stepper**, `StepDotView` (a plain layer-backed circle - number or checkmark, deliberately not built on `IconTileView`, since a step dot is never an arbitrary SF Symbol) plus a `StepRowViews` struct per step holding the dot/line/title/chip/detail views. "Not synced here, by design" stayed a separate card below the stepper, unchanged, exactly as speced. The one load-bearing decision here diverges from every earlier dynamic section in this file: **the stepper's row scaffolding is built once in `loadView` and mutated in place (`refreshStepperVisuals`), never torn down and rebuilt** like `dotfilesStack`/`agentStack`/`softwareStack`'s own `clearStack`-then-repopulate convention - because a step's `stepContentBox` wraps one of those *already-persistent* stack views, and recreating the wrapper on every refresh would silently reparent that stack view into a brand-new box each time, leaving the old box's now-dangling leading/trailing/top/bottom constraints attached to a view that moved to a different superview (never crashes, just piles up dead constraints indefinitely - caught by reasoning about the reparenting, not by hitting the bug live). Each step's done/current/pending state is derived live every time (`stepIsDone`, reading `FirstmateHome.homeOk`/`dotfilesRepoPath`/`agentItems`/`softwareRows` - the same fields every other Bootstrap section already reads), never hardcoded; `refreshStepperVisuals` is called from `rebuildSoftwareSection` (via `defer`, covering every code path that can flip a step's doneness: initial check, install, and the shared `rebuildDynamicSections` sweep that also fires on theme change). The "Run full setup" bar was restyled to the mockup's icon-tile + title/subtitle + progress-track look (subtitle and fill width both derived from `setupSteps`, e.g. "Step 2 of 4 — {title}" while running) with its actual sequencing logic (skip-if-satisfied, stop-on-failure, real Console-tab waiting) byte-for-byte unchanged; the detailed per-step pass/fail list (`setupStack`) stayed put underneath the bar for failure-reason detail the compact bar can't show. Verified via the same temporary `FM_DEBUG_BOOTSTRAP_SWEEP`-style launch hook pattern as phases 1-2, this time delayed 5s before sweeping themes so the real background dotfiles/software checks complete first and exercise the new code path with live data, not just its initial loading state.
- **`ToolRowLayout` (`HelmUIComponents.swift`, cockpit-bootstrap-software-row-parity) factors the "tool checklist row" chrome - icon tile, name/detail text stack, a caller-populated trailing-controls stack, a disclosure chevron, and an expandable command-output log - out of `UpdatesController`'s per-tool rows into one place shared with `BootstrapController`'s software checklist rows.** `ToolRowLayout.Views` holds the concrete view instances (an `IconTileView`, labels, pill, `NSStackView`/`NSButton`/log field/container, and a `HoverHighlightView` row container); `.build(...)` assembles them and `.applyTheme(...)`/`.pill(...)`/`.setLogExpanded(...)` re-theme/update them, all idempotent (checking `superview` before re-adding a subview) so both callers' very different row lifecycles work against the same functions - `UpdatesController` builds each row's views once and mutates them in place, while `BootstrapController.rebuildSoftwareSection()` tears down and rebuilds fresh view instances on every check/install/theme change (its long-standing `clearStack`-then-repopulate convention), which is why `BootstrapController`'s per-item `SoftwareRowState` now also persists `log`/`isLogExpanded` on the model instead of the view - the view itself doesn't survive a rebuild, so the expand state has to. `DependencyCatalog.tint(for:)` (`UpdatesData.swift`) is the one category->`HelmTint` mapping both pages read, replacing `UpdatesController`'s former private copy. Bootstrap's software-row Install button changed from being *added only* when `.notInstalled` (so an installed row showed no button at all) to *always present*, with only its title/enabled state driven by `installButtonTitle`/`installButtonEnabled`. Verified live via a temporary env-gated launch-hook probe (walking the Bootstrap view hierarchy for buttons matching a `DependencyItem.id`, across all 8 `HelmTheme.allThemes`) that every row's button stays in the same stack position and never disappears; every catalog item was already installed on the dev machine at verification time, so the probe exercised the "installed -> disabled" branch live but not a real "not installed -> Install enabled" transition - reverted before commit, per the "Verifying native UI bugs" convention above. **`fm/cockpit-bootstrap-row-width-parity` extended `ToolRowLayout.build` with a `showDetails: Bool = true` parameter** so a caller with nothing to expand (no `CheckOutcome.log`) can get the icon-tile/name/detail/pill row without the disclosure chevron or log panel - `detailsTarget`/`detailsAction` became optional (`nil` when `showDetails` is false). Bootstrap's "Managed items" (`managedItemRow`), "Global agent instructions" (`agentInstructionRow`), and "Run full setup" step summary (`setupStepRow`) all moved onto this shared component (`showDetails: false`) instead of each hand-rolling a `[label, pill]`/`[label, pill, button]` `NSStackView` - the same fix also resolved a visible "card too narrow" bug: those hand-rolled rows used a horizontal `NSStackView` at the AppKit default `.gravityAreas` distribution, which doesn't fill available width (see gotcha (10) above) the same way `UpdatesController`'s per-row chevron did before `cockpit-bootstrap-software-row-parity` fixed it there. `agentInstructionRow`'s "Create link" button also picked up the same always-present/disabled-when-already-linked treatment `cockpit-bootstrap-software-row-parity` gave the software checklist's Install button, instead of being added to the row conditionally.

## Automation

**`.automation` (`fm/grandline-automation-pipeline`) is a new rail destination, reachable only via the Setup flyout's third row** (`AutomationController.swift`) - a single-page pipeline view: a "Run Automation" button, a progress summary line, and a vertical stepper covering all five setup steps Bootstrap's own stepper knows about (Firstmate home, Dotfiles & machine config, Agent instructions, Software checklist, and - unlike Bootstrap's own "Run full setup," which deliberately excludes it - Restore Grand Line config too). `BootstrapController.swift`'s own page, cards, and "Run full setup" button are untouched by this task.

- **Zero duplicate check/install logic - everything routes through the same shared layer Bootstrap already used.** `SetupStepChecks.swift` is a new file holding `SetupStepKind` (moved out of `BootstrapController`, which previously declared it as a private nested enum) plus `SetupStepChecks`, a set of pure `isDone` predicates (`firstmateHomeDone`/`dotfilesDone`/`agentInstructionsDone`/`softwareDone`/`restoreConfigDone`) extracted from `BootstrapController.stepIsDone(_:)`'s old body. `BootstrapController.stepIsDone(_:)` is now a thin wrapper delegating to these same functions (and widened from `private` to internal for `AutomationController` to call the identical decision logic) - the two pages can never disagree about what "done" means for a step. `DotfilesRunCommand.runOrCloneCommand`/`.rebuildCommand` (same file) is the one place the dotfiles step's clone-vs-rebuild command is built; `BootstrapController`'s own `rebuildCommand`/`runSetupStepDotfiles` now call through to it too. `SetupStepKind.isPartOfFullSetupSequence` (Bootstrap's own "exclude restore config from the automated chain" flag) stays defined as a file-scope extension in `BootstrapController.swift`, unchanged - it has no meaning for Automation's own sequencer, which always runs all five steps.
- **`AutomationController` keeps its own independently-cached copies of the dotfiles-side checks** (`dotfilesRepoPath`/`repoState`/`agentItems`, populated by calling `DotfilesSource.resolvedDotfilesPath()`/`.repoState(at:)`/`.agentInstructionItems(repoPath:)` directly) rather than reaching into `BootstrapController`'s own view-bound private state - each page's `viewWillAppear` re-derives its own dotfiles snapshot rather than sharing one. The `toolRows`/`DependencyCatalog.items` half of this page's checks no longer follows that pattern - see `fm/grand-line-shared-dependency-cache` below.
- **The Software checklist step renders as ~13 individually status-tinted chip rows** (one per `DependencyCatalog.items`, wrapped 3-per-row via `Array.chunked(into:)`), never a collapsed "Software (N tools)" summary line - a soft green tint for an installed tool, an accent-bordered highlight for the one `installAllMissing` is currently working on, muted/plain for a tool not yet reached.
- **Sequencing**: `runAutomationClicked()` walks all five `SetupStepKind` cases in order, re-running whichever background check a step's `stepIsDone` depends on right before deciding skip-vs-run (mirroring `BootstrapController.runSetupStepDotfiles`'s own "never trust a stale in-memory result" comment), marking a satisfied step "Skipped - already there" and stopping the whole run on the first real failure. The dotfiles step reuses `onRunCommandTracked` (wired by `AppShellController` to the same `runInConsole` Bootstrap's own dotfiles step uses) since cloning/rebuilding needs a real interactive `sudo` TTY; the software step reuses a local `installAllMissing` that calls `UpdatesSource.update`/`.check` one row at a time (never concurrently, matching `BootstrapController.installAllMissing`'s own "don't race two package-manager invocations" reasoning). **Restore config is the one step that pauses for a real captain interaction**: it sets that step's status to `.waitingForCaptain` and renders "Choose file…"/"Skip" buttons inline on the step row - "Choose file…" calls the same `BackupUI.importFlow` Bootstrap's own restore card uses, "Skip" marks it skipped - either way the sequence resumes from there. Firstmate home has no captain-facing action on this page (matching Bootstrap's own sequencer for this step): if it isn't already set up, the run stops and points at Bootstrap's Firstmate home card.
- **Verified live** (this project's own "Verifying native UI bugs without a real screenshot" convention, no Screen Recording/Accessibility permission in this sandbox): a temporary env-gated probe (`FM_DEBUG_AUTOMATION`, reverted before commit) mounted a real `AutomationController` in a real off-screen window against scratch `FM_HOSTS_FILE`/`FM_KEYS_FILE`/`FM_SNIPPETS_FILE`, confirmed a real non-zero `runButton` frame and exactly 5 real stepper rows and 13 real chip rows, forced a spread of step statuses across all five kinds and one tool row to "current" and confirmed the stepper rebuilt with the right pill/dot state and the chip grid rendered three distinct visual states (green/done, accent-bordered/current, muted/pending, matching the required layer background/border values), then swept `helm-dark`/`helm-light` confirming stable geometry with no crash.
- **`fm/grand-line-shared-dependency-cache` closed a real, scouted cost that outlived this section's own original "each page caches independently" tradeoff** (`data/grand-line-energy-regression-scout/report.md`, section 2): `UpdatesController`, `BootstrapController`, and this page each independently ran the identical 13-item `DependencyCatalog` sweep (5 npm-global checks, 3 Homebrew checks, herdr, no-mistakes, firstmate, Automic Vault, docs-sync) on their own first mount, with no shared cache - a captain visiting all three Setup-adjacent pages in one sitting paid for the whole sweep three times over. **`DependencyCheckCache.swift`** (a new file, `NSLock`-guarded, matching `ServiceHealthRegistry`'s own convention) is the shared, 15-minute-TTL'd cache (matching `BackgroundSignalsPoller.pollInterval`'s own established cadence for this class of check) all three pages now read through - `DependencyCheckCache.shared.check(item, forceRefresh:)` is a drop-in, synchronous replacement for a direct `UpdatesSource.check(item)` call, so every existing controller's own `DispatchQueue.global`/`.main` dispatch is unchanged. Concurrent callers racing for the *same* item (two pages mounting within the same few hundred milliseconds of launch, a real possibility since `viewWillAppear` fires on ordinary navigation) are coalesced onto one real check via a per-item `DispatchGroup` - not a `DispatchSemaphore`: a semaphore's `signal()` only releases one blocked `wait()` per call, so N concurrent waiters on one semaphore deadlock after the first is released (confirmed live: this file's own self-test hung on exactly that shape until it was rewritten to use `DispatchGroup.wait()`, which every waiter may safely call at once and all are released together on the matching `leave()`). Every explicit "Check"/"Refresh"/"Re-check now" affordance on all three pages - `UpdatesController.checkAllTapped`/`checkTapped(_:)`, the post-Update recheck on all three pages, `BootstrapController.driftRecheckClicked`, and `AutomationController.refreshCheckData(for: .software)` (the "never trust a stale in-memory result" call the sequencer already made before deciding skip-vs-run) - passes `forceRefresh: true`, which always bypasses the cache, runs the real check, and overwrites the shared entry so the other two pages see the truth next; only each page's own automatic first-visit sweep (`viewWillAppear`'s existing `hasCheckedOnce`/`hasCheckedSoftwareOnce`/`isLoadingSoftware` gates, unchanged) reads with `forceRefresh: false`. GitHubSync/Vault's own first-mount costs were deliberately left out of scope - the redundancy this fix closes is specifically "the same check run by more than one page," and neither of those is checked from a second page. **Verified** via `DependencyCheckCacheSelfTest.swift` (`FM_RUN_DEPENDENCY_CHECK_CACHE_TESTS=1`), which drives the real `DependencyCatalog.items` (all 13) through three simulated "page visit" sweeps against a counting fake standing in for `UpdatesSource.check` and asserts the real check ran exactly 13 times total, not 39 - the literal acceptance scenario - plus forceRefresh always bypassing a fresh hit, the TTL boundary, five concurrent callers for one item coalescing to one real check (re-run 5 times with no flake), two different items never coalescing together, `invalidate`, and `cachedOutcome` never itself triggering a check. Every one of these runs against a fresh, disposable `DependencyCheckCache()` instance, never `.shared`, and never a real subprocess. **Not launched live**: a real running instance of the app was found on this machine (`pgrep`) while this task was in progress, so - per this file's own repeated "no OS-level process isolation between builds sharing one bundle identity" warning - no build from this task's worktree was launched; verification instead relied on the self-test above (which reproduces the exact "visit Updates, then Bootstrap, then Automation" scenario with the real catalog), a full clean `swift build`/`swift build -c release` with zero new warnings, and the full self-test suite.

- **`fm/grand-line-automation-page-refresh-cleanup` removed the page's standing subtitle and gave it the app's shared page-level Refresh - and the reason it is in the drill header rather than a toolbar row of its own is the transferable half.** The captain asked for "a refresh matching the Updates page's". `UpdatesController.checkAllPill` is a hand-rolled `HoverHighlightView` in that page's own toolbar row, but only because it *swaps for a progress bar and a live count* and shares that row with a filter and a search field; `HelmButton(title: "Refresh", variant: .primary, symbol: "arrow.clockwise")` resolves to the identical accent-fill-and-label pill (AGENTS.md's own refresh-consistency entry says so), is what `ReviewController`/`VaultController`/`KubernetesController`/`FleetController`/`HomeCanvasController` all use, and `drillHeaderActions` is where those five put it. **Building a lone right-aligned button row in the page body would have been the "inventing a new visual pattern" the ask ruled out** - no other page has one. This overturns half of this page's `drillHeaderActions` "deliberately empty" comment; see that property's own doc comment for which half survives ("Run Automation" still stays beside the live step line it writes into).
- **The Pipeline pills are *sequencer* state, not live truth, and that is the one non-obvious thing to know before touching this page.** `buildStepRow` reads `steps[].status`, which is `.pending` for all five until a "Run Automation" pass touches it - so a fully-configured machine shows five "Pending" pills and a "0 of 5 steps ready" drill subtitle. `stepIsDone(_:)` is the live truth and is consulted only by `runStep`'s skip-vs-run decision and `publishSetupDriftSignal`. **This is the opposite of `BootstrapController`, whose stepper derives every step's state live** - a captain arriving from that page reasonably expects these pills to move. `rebuildStepper`'s own comment mentions "the live re-sync" and no such thing exists; that wording is stale. So Refresh deliberately re-runs the two real checks and leaves the pills alone: re-pointing them at `stepIsDone` would change what the Pipeline list *means* (and would make `progressSummary` print "Completed." on a machine where nothing ran, since it treats `.done`/`.skipped` as resolved), which is a product decision rather than a re-check. **Flagged to the captain rather than decided here.**
- **What Refresh does move, all through the single `rebuildStepper()` choke point both checks already end on**: the dotfiles step's detail line (to the resolved repo path), the software step's ("N of 13 tracked tools not installed"), all 13 live tool chips, the drill subtitle, and the `setupDrift` signal the Engineering hub card renders. It passes `forceRefresh: true` - a manual re-check must never be served a `DependencyCheckCache` hit Updates or Bootstrap wrote moments ago, the same rule `UpdatesController.checkAllTapped` and `refreshCheckData(for: .software)` already follow - and guards on both `isRunning` (a run owns `steps[].status` and re-runs these same sweeps itself) and its own `isRefreshing`. Its toast is the feedback that the sweep happened at all, since the page can legitimately look unchanged; GL-14 keeps an unanswerable step out of the satisfied count rather than folding it in.
- **Coverage is `DaylightDrillPageSlice3SelfTest.checkAutomationRefreshAffordance`** - subtitle absent, exactly one header action, a real `HelmButton` titled "Refresh", wired to a selector the page actually responds to, **the same instance on every read** (a fresh copy per read would never grey out while the sweeps are out - the property `DaylightDrillPageSlice4SelfTest` pins for Vault's own Refresh), and not also present in the page body. **The click itself is deliberately not driven**, per this suite's own header rule: it runs the real 13-item sweep plus a `git fetch`. That half was verified live against a real mounted shell (click disabled the button, both sweeps completed, the dotfiles path and tool-count line both moved, a second click worked). **All four regressions confirmed to reproduce by name** - subtitle reinstated, cluster emptied, button unwired, button rebuilt per read. **One injection initially failed to reproduce and the *injection* was the bug**: a subtitle added to `stepperStack` is wiped by `rebuildStepper`'s own teardown, so a faithful re-injection has to go in the page's `stack`.

### Scheduled automations (F11)

**`fm/grandline-feature-f11-scheduled-automations` added a "Schedules" card below the pipeline on this same page** - pick one of the app's existing actions, a cadence, and a notify-on setting, and it runs on its own (`AutomationSchedule.swift`, `ScheduleStore.swift`, `ScheduleRunner.swift`, `SchedulesCardView.swift`, `ScheduleEditorController.swift`). Feature F11 of the production-readiness review (`data/grandline-production-review/MANJESH_GRAND_LINE_PRODUCTION_REVIEW.md` section 25); read that entry before extending any of it.

- **`ScheduledActionKind` is a closed enum, and that is the security mechanism, not a style choice.** F11's own bar is "only ever schedules actions that exist today with their existing confirmations... git pushes and exports are the ceiling; `av harden`-class interactive actions are excluded". A fixed enum makes that structurally true - a schedule cannot name an action this app did not ship, and there is no free-text command field anywhere in the editor. The five reviewed cases are drift check, tool update check, fork sync, Vault recipe export and Grand Line config backup; the excluded ones and *why* are written out on that enum's own doc comment (software install mutates the toolchain, dotfiles rebuild needs an interactive `sudo` TTY, `av harden` can prompt, restore-config needs a file picker, app self-update replaces the running bundle). `ScheduleRunnerSelfTest.checkActionSafetyBar` fails on any new case, so widening the set is a deliberate edit rather than something that can slip in - confirmed by adding a sixth case and watching it fail by name.
- **`fm/grandline-schedule-daily-updates` deliberately widened that six-to-seven-item bar with the one case its own doc comment names by name as excluded: `ScheduledActionKind.toolUpdateInstall` runs `UpdatesSource.check` then, for any `.updateAvailable` result, `UpdatesSource.update` - with zero confirmation, including firstmate's own git self-update and the Automic Vault security cask.** This was not a silent widening: the agent building it found the exclusion, escalated via `needs-decision`, and the captain was shown the exact tradeoff (unattended `brew`/`npm` mutation with no human present, plus the two highest-blast-radius arms specifically) before approving it with no exceptions - see that task's git history for the decision record, and `checkActionSafetyBar`'s own updated comment. **The one distinction it kept**: a `.notInstalled` tool is never touched (matches Updates' own "Install in Bootstrap ->" routing for that exact status - a fresh install is a different, still-manual action from updating something already present), and a `.checkFailed` tool is left alone too, since its check never established there was anything to act on. Only `.updateAvailable` triggers `update()`. **A real self-created row, not a hidden default**: `ScheduleStore.seedDailyUpdatesScheduleIfNeeded()` calls the exact same `add(_:)` the Schedule Editor's Save button calls (daily, 11:00, `notifyOn: .changeOnly`, enabled), so the seeded row is indistinguishable from one the captain built by hand - editable, pausable, deletable, never special-cased in the UI. **Gated on the schedules.json file's own prior existence at construction, not on "does this action already exist" or "is the list empty"** - a presence-by-action check would resurrect it the instant the captain deletes it (zero schedules would then have that action, reading exactly like "never seeded"), and this action is precisely the one where a deliberate deletion must stick. **Called only from `main.swift`'s real launch wiring, right before `ScheduleRunner.shared.start(...)` - never from `ScheduleStore.init()` itself.** Several existing self-tests (`AppShellBodyWidthSelfTest`, `DestinationMountingSelfTest`, `DaylightModuleSelfTest`, `DaylightHardeningSelfTest`, `DaylightDrillPageSlice3SelfTest`) construct a bare `ScheduleStore()` with no `FM_SCHEDULES_FILE` override - purely to satisfy an initializer's parameter list - which resolves to this machine's *real* production `schedules.json`; auto-seeding inside `init()` would have made running the test suite silently create a live, auto-installing schedule on the captain's own machine (confirmed live on this exact machine: no `schedules.json` existed in the real Application Support directory before this task, so the hazard was real, not theoretical). `AppDelegate` - and therefore `let scheduleStore = ScheduleStore()` - is never constructed while any `FM_RUN_*_TESTS` suite runs (see GL-05's note in `main.swift`), which is what makes the explicit, separate call site safe. **No timezone field was added.** `ScheduleCadence` has none - it resolves against `Calendar.current`, i.e. whatever the OS's own system timezone is, matching every other cadence in this app; IST has no DST, and this machine's system timezone is already `Asia/Kolkata`, so a plain `daily(hour: 11, minute: 0)` needs no extra machinery. **`ScheduleActions.toolUpdateInstall` itself is deliberately not exercised by any self-test** - the same established convention `ScheduleRunnerSelfTest.swift`'s own header states for every other arm ("`ScheduleActions` calls real `brew`/`gh`/`git` paths and is deliberately not driven here"); what's tested instead is the seed-once/never-resurrected persistence contract and that the seeded 11:00 daily cadence behaves correctly under `ScheduleDueCalculator` (`ScheduleRunnerSelfTest.checkDailyUpdatesSeeding`) - confirmed to catch three real injected regressions, not merely to pass: removing the seed-once guard (duplicated on re-launch and resurrected after a simulated deletion) and removing `toolUpdateInstall` from `checkActionSafetyBar`'s reviewed set.
- **`ScheduleActions` calls the existing paths, never a reimplementation** - `DotfilesSource` + the same `SetupStepChecks` predicates Bootstrap's drift card uses, `UpdatesSource.check`, `GitHubSyncSource.check`/`.sync`, `VaultRecipeGit.export`, `GitHubBackupSource.export`. Every one already goes through the shared `Subprocess` runner, which is why nothing here needs its own timeout: F11 lists GL-02's bounded runner as its own dependency.
- **There is no stored "next run" date, and that is the whole missed-while-asleep mechanism.** `ScheduleDueCalculator.verdict` compares the most recent *occurrence* at-or-before now against `AutomationSchedule.lastFiredOccurrence`. One comparison covers all three cases: fires on time, does not re-fire within the same occurrence, and fires on wake for an occurrence the Mac slept through. It also produces exactly **one** catch-up run after a long gap rather than one per missed occurrence - the natural failure mode of a stored-nextRun implementation that advances in a loop, and the reason `FM_RUN_SCHEDULE_RUNNER_TESTS` pins it. Occurrence math goes through `Calendar.nextDate(… direction: .backward)` for DST correctness, searching from `now + 1s` because that search is strictly-before and a tick landing exactly on 02:00:00 would otherwise resolve a day late.
- **Three anchoring rules worth knowing before touching the store.** A new schedule seeds `lastFiredOccurrence` to the occurrence current at creation, so a nightly-02:00 schedule created at 15:00 means "starting tonight" rather than "and also right now". Re-enabling a paused schedule re-anchors to now rather than firing for what was missed - a deliberately paused schedule has no backlog, which is what separates "paused" from "the Mac was asleep". A manual "Run Now" passes no occurrence, so it records a result without consuming the scheduled one.
- **Reporting is split deliberately: Health always, notification per setting.** Every completed run reports to `ServiceHealthRegistry` under the new `.scheduledAutomations` case (F11: "runs log to the Health surface"), so a scheduler that has silently stopped is visible on the Settings Health card. `ScheduleNotifyOn` governs only the louder half via `NotificationSources.setScheduleResult` - one entry per schedule, replaced by that schedule's next run, cleared by a clean one. No macOS banner: this app reserves those for the two signals that already have one behind an explicit opt-in.
- **Runs continue while the app is locked**, matching `FleetNotifier` and `BackgroundSignalsPoller`. A schedule is unattended by definition, and nothing a run produces is visible behind the lock screen anyway. `AppLockGate` is for surfaces that show or write the captain's data while nobody is meant to be at the keyboard.
- **`SchedulesCardView` is a plain view class, not an extension on `AutomationController`** - that controller is already ~900 lines and a Swift extension cannot hold stored properties, which this card needs. The convention it follows is `HostsListSection`/`ShiftProjectDetailView`: the view owns rendering and hands every decision back through closures, and the controller owns only sheet presentation and the delete confirm. Rows are `HelmAccentRow` (a record the captain created, with its own state and actions) rather than `ToolRowLayout` (the fixed-column checklist rows directly above them on the same page), in a plain `NSStackView` rather than a table - the list is bounded by the action set times a handful of cadences, nowhere near the row count that makes a demand-driven table necessary.
- **Deliberately NOT done, though F11 mentions it:** "pairs with GL-13's poller gating so scheduled work replaces some polling". No existing poll was removed - `BackgroundSignalsPoller` is what keeps the Notification Center current for a captain with no schedules at all, so retiring any of it would be a regression for them rather than a saving.
- **Verified with `swift build` (zero warnings in this app's sources), `swift build -c release`, and the full suite via `Scripts/run-all-tests.sh` - without launching the app**, per the README's worktree rule. `FM_RUN_SCHEDULE_RUNNER_TESTS` was confirmed to catch four real injected regressions, not merely to pass: the skip-a-missed-run bug (failed three cases by name), the looping-advance catch-up bug, the off-by-one-second exact-occurrence bug, and a widened action set.
- **`fm/grandline-schedules-sidebar-move` moved this whole card off `.automation` onto its own rail destination, `.schedules` (`SchedulesController.swift`)**, per a captain correction: the card was two hops from the rail (hover/click the Setup flyout, then scroll past the pipeline stepper), and a captain checking on or adding a schedule shouldn't have to know that page existed. `SchedulesController` is a thin single-card page (subtitle + `SchedulesCardView.card`) that owns exactly what `AutomationController.buildSchedulesCard()`/`refreshSchedules()`/`presentScheduleEditor(editing:)`/`confirmDeleteSchedule(_:)` used to - moved verbatim, not rewritten. `AutomationController` lost its `scheduleStore` dependency entirely (it now only takes `hostStore`/`keyStore`/`snippetStore`/`dictationStore`) and its own "Run Automation" pipeline stepper is otherwise untouched. `ScheduleRunner.onNavigateToAutomation` was renamed to `onNavigateToSchedules` and now deep-links to `.schedules`, since that is where a notification's "show me" click should actually land. `RailDestination.schedules` is a utility (`isDailyUse == false`, same criterion as Vault/Docs/Tools - it runs itself and reports to Health rather than being checked in on daily), pinned in the rail's unified list directly above `.docs` and below `.dictation` - not part of the Setup flyout at all, unlike Updates/Bootstrap/Automation/GitHub Sync. `DestinationMountingSelfTest.swift`'s `schedulesHasItsOwnSlotAndAutomationNoLongerRendersIt` case is the permanent regression guard: it confirms `.schedules` mounts to its own slot and that the page behind `.automation` no longer contains a "Schedules" card header or a "New Schedule" control anywhere in its view tree (it walked the shared, fully-parented `SetupContainerController` root when written - since `fm/grandline-separate-setup-destinations` that is `AutomationController`'s own view tree and nothing else's, a strictly narrower check) - confirmed to catch a real regression by temporarily re-adding a `SchedulesCardView` to `AutomationController`'s own stack and watching this exact case fail by name, then reverting. Verified with `swift build`, `swift build -c release`, and the full `Scripts/run-all-tests.sh` suite (60 passed, 1 skipped for the documented Whisper-model reason) - without launching the app, per the worktree rule.
- **`fm/grandline-health-sidebar-move` applied the identical move to F1/GL-11's Health card, off the Settings page onto its own rail destination, `.health` (`HealthController.swift` + `HealthCardView.swift`)** - the Health card used to be the last card on Settings, scrolled to past Connection/Appearance/Terminal/Security/Backup. `HealthCardView` is a plain `NSObject` view class (the same `SchedulesCardView`/`HostsListSection` convention: it owns its own `HelmCard`, rebuilds every row from scratch on every `ServiceHealthRegistry` report or theme change - no persistent re-theming registries needed, since a rebuilt row always bakes in the current theme) holding exactly what `SettingsController`'s old `buildHealthSection()`/`rebuildHealthSection()`/`healthRow(for:)`/`healthFooter()`/`copyDiagnostics()`/`healthVisuals(_:)` used to, moved verbatim rather than rewritten - `ServiceHealthRegistry`/`PersistenceFailureReporter` and every reporter's call site are untouched. `HealthController` is a thin single-card page (subtitle + `HealthCardView.card`), the same shape `SchedulesController` already established. `RailDestination.health` is a utility (`isDailyUse == false`, same criterion as Schedules/Vault/Docs/Tools), pinned in the rail's unified list directly above "Setup" and below `.docs` - the same "it's the diagnostic you check when something feels stale, so it goes last" placement its old Settings-card comment used to explain, just applied to rail position instead of card order. `NotificationSources.navigateToHealth` (wired in `AppShellController`) now deep-links to `.health` instead of `.settings`. `DestinationMountingSelfTest.swift`'s `healthHasItsOwnSlotAndSettingsNoLongerRendersIt` case is the permanent regression guard, mirroring `schedulesHasItsOwnSlotAndAutomationNoLongerRendersIt` exactly: it confirms `.health` mounts to its own slot (not `.settings`) and that the real `SettingsController` root no longer contains a "Health" card header anywhere in its view tree - confirmed to catch a real regression by temporarily re-adding a `HealthCardView` to `SettingsController`'s own stack and watching this exact case fail by name, then reverting. Verified with `swift build`, `swift build -c release`, and the full `Scripts/run-all-tests.sh` suite (60 passed, 1 skipped for the documented Whisper-model reason) - without launching the app, per the worktree rule.
- **`fm/grandline-separate-setup-destinations` un-merged the Setup container: Updates, Bootstrap, Automation and GitHub Sync are four real destinations with four real titles now, and `SetupContainerController`/`SetupTab`/`SetupPageSummary` are deleted.** The same class of move as the two bullets above, and the captain's own reversal of `fm/grandline-design-fidelity-fixes` after using what it shipped: the Engineering canvas already gave each of the four its own distinct, always-visible card with its own status pill ("1 update", "1 drifted", "1 to run", "1 behind"), and clicking any of them landed on one body view whose drill header always said **"Setup"** with a `HelmSegmentedTabs` strip naming the sub-page underneath - *"we have 4 cards, however when we go inside it says setup and everything is lumped up."*
  - **The container's original justification genuinely expired rather than being overruled.** Its own header argued sibling navigation: the pre-Daylight icon rail's Setup *flyout* was these four pages' only entry point, so picking one stranded you from the other three. Daylight Phase 2 deleted that rail, and `fm/grandline-daylight-canvas-refinements` split Setup into four canvas cards - so by the time the captain saw it, the tab strip's only remaining effect was the lumping. **Before reversing a decision in this file, check whether its stated premise still holds; this one had quietly stopped being true two releases earlier.**
  - **Four slots, and the three things that had to change together.** `DestinationSlotID` gained `.updates`/`.bootstrap`/`.automation`/`.githubSync` and lost `.setup`; `AppShellController` registers the four controllers directly (they had been `addChild`ren of the container, which is why none of them ran `loadView` until the shared slot was first mounted - they are ordinary lazy slots now); and `show(_:)`'s one remaining destination-specific branch (`if slot.id == .setup, let tab = SetupTab(destination: dest) { setup.select(tab: tab) }`) is gone, so these four take the plain table path like everything else. **`RailDestination.bodyTitle` is deleted, not left as an alias** - its whole job was `slot == .setup ? "Setup" : title`, and a second name for "the title" is where a future lumped title could hide. Every registration reads `RailDestination.x.title`.
  - **`SetupPageSummary` went with the container, and that is the interesting half.** Its own header said it existed so the container "knows nothing about updates, drift, forks or steps" - a seam that only makes sense when something sits between the page and the shell. With the container gone, each of the four conforms to `DaylightDrillActions` directly, exactly like every other destination: `setupSummaryLine` -> `drillHeaderSubtitle`, `onSetupSummaryChanged` -> `onDrillSubtitleChanged` (wired in `AppShellController` beside Health's, Console's and Poneglyph's), plus a deliberately empty `drillHeaderActions` per page carrying the container's own reasoning (each page's real actions - Updates' Refresh pill, Bootstrap's "Run full setup", Automation's "Run Automation", GitHub Sync's "Sync All" - sit a few points below the header beside the state they report, so hoisting a copy would either duplicate a control §6.4's cluster exists to de-duplicate or separate a button from its state). **The subtitle also dropped its `"\(tab.title) · "` prefix**: the container needed it because it had no title of its own to say the page's name in, and repeating it under a header that now says "Updates" is the duplicate-title defect §6.4 exists to remove.
  - **Nothing on either side of the four pages needed changing, which is worth knowing before hunting for more.** `DaylightModule.opens` already mapped each canvas card to its own `RailDestination`; the ⌘K palette already listed all four by `title` and called `show(_:)`; `BriefingTarget.setup` -> `.bootstrap` is the morning briefing's drift clause pointing at the page that owns the drift card, unrelated to the container. The four pages' own internals are untouched - each already forced its own appearance and background in its own `ThemeManager.observe` closure, which is why `DestinationMountingSelfTest.everyDestinationForcesItsOwnAppearance` needed no work.
  - **Three guards, and they fail differently.** `DestinationMountingSelfTest.setupGroupHasFourSeparateSlotsAndFourTitles` is the old `setupGroupSharesOneSlotAndOneTitle` **inverted** (per this file's own precedent for an assertion that has become a record of an overturned decision - it asserted all four reported the body title "Setup"); its new `setupDestinationsShowTheirOwnDrillHeader` is the end-to-end case the captain's report maps onto, driving a real shell and checking all three independent things (own slot, own title, and a subtitle that is the page's live line rather than `drillSubtitle`'s static fallback - which is what a lost conformance or a lost `onDrillSubtitleChanged` silently degrades to); and `DaylightModuleSelfTest`'s existing per-destination sweep, repointed from `bodyTitle` to `title`, is now the app-wide guard that no destination shows a title other than its own. **All three confirmed to catch real regressions** (a hardcoded "Setup" title, a re-merged slot, and a dropped `DaylightDrillActions` conformance each reproduced by name; the last one reported the exact static fallback string).
  - **A self-test trap this pass hit: "does this page still render a `HelmSegmentedTabs`" is the wrong structural check here.** Updates owns a real one of its own - its All / Needs-attention filter - so that check failed on a control with nothing to do with the merge. The honest symptom is the *leftover label*: a page that kept the strip would render a pill naming each of its three siblings, which is the shape `DestinationMountingSelfTest`'s own split cases already use.
- **`fm/grand-line-health-remove-diagnostics-footer` removed the "Diagnostics" explanatory footer row from the bottom of the Health card** (a captain call after reviewing a screenshot - `healthFooter()`, which used `descRow` with a `nil` trailing view, is gone). `diagnosticsButton`/`copyDiagnostics()` are unchanged - only the row explaining what the button does was removed, not the button itself. `AuditUIFixesSelfTest.swift`'s `B3` case (which asserted the footer's text wasn't clipped - see the entry above) was retired rather than repointed, since its subject no longer exists.
- **`ScheduleSeeding.swift` (`fm/grandline-schedule-daily-github-sync`) is the pattern for pre-populating one specific F11 schedule at launch, rather than leaving every schedule purely captain-built from "+ New Schedule."** F11's own model has no free-text name field - a schedule is identified only by its `action`/`cadence`/`notifyOn` tuple, and its row title is always `action.title` (e.g. "Fork sync — all N forks"). A captain-facing schedule "name" (like the "daily-github-sync" this task adds) exists only as a task/PR-level label, never as app state. `ScheduleSeeding.seedDailyGitHubSyncIfNeeded(store:alreadySeeded:markSeeded:)` seeds one `AutomationSchedule(action: .forkSync, cadence: .daily(hour: 11, minute: 10))` into the shared `ScheduleStore` - `.forkSync` already existed (F11 shipped it as exactly `GitHubSyncSource.check`/`.sync` for every repo `showsSyncButton` already says is safe, the identical call `GitHubSyncController.syncAll()` makes for the manual "Sync All" button), so this adds no new schedulable action and no new safety behavior - it only decides *that* a schedule using the already-reviewed action exists by default. **Seeded exactly once, guarded by `AppSettings.didSeedDailyGitHubSyncSchedule`** (a persisted one-time flag, not a "store is empty" check - a captain who later edits the time or deletes the schedule outright must never have it silently reappear on a later launch, the same "seed once, never resurrect" contract `CommandLibraryStore.seedIfEmpty()` follows for its own starter catalog). Wired in `main.swift`, called once at launch right before `ScheduleRunner.shared.start(...)`, idempotent by construction so calling it every launch is safe. **No per-schedule timezone field exists anywhere in F11's model** - every `ScheduleCadence` is matched against `Calendar.current`'s components (`ScheduleDueCalculator`), i.e. the device's own local time; "11:10 AM IST" is expressed as the literal `hour: 11, minute: 10` on the assumption the captain's Mac is already set to IST, the same assumption every other `.daily(hour:minute:)` schedule on this page makes. A sibling schedule (`grandline-schedule-daily-updates`, see the bullet above) landed concurrently, using a deliberately reviewed *new* action (`.toolUpdateInstall`) rather than `.toolUpdateCheck` - the captain explicitly approved auto-install with no confirmation for that one, a materially different decision from this task's own read-only-safe `.forkSync` reuse. The two seed call sites merged cleanly in `main.swift` (two additive blocks near the same call); `ScheduleSeedingSelfTest.checkNeverAddsANewActionKind`'s reviewed set was updated to include the new action rather than treating its arrival as this task's own regression.
- **`fm/grand-line-schedule-history` added a browsable 7-day run history per schedule and fixed a real, confirmed-live gap where the Health page's "Scheduled automations" row reset to "Not run yet" after a rebuild/relaunch even though a schedule had genuinely run earlier that same session.** `ScheduleRunHistory.swift` (new) holds both halves: `ScheduleRunHistoryEntry`/`ScheduleRunHistoryStore` (an append-only JSONL log, `FleetLogStore.swift`'s exact shape - own directory under Application Support at `schedule-history/runs.jsonl`, override `FM_SCHEDULE_HISTORY_DIR`, pruned to `retentionWindow` = 7 days both on write and on every read) and `ScheduleHealthSeeding.seeds(from:)`, a pure function reconstructing what `ServiceHealthRegistry` should already know about `.scheduledAutomations` from that history. **Root cause, confirmed live before writing any fix** (not assumed): `ScheduleStore.schedules[].lastRun` already persists correctly to `schedules.json` and survives a rebuild fine - the Schedules card reading it was never wrong. `ServiceHealthRegistry` (`ServiceHealth.swift`) is deliberately pure in-memory with no persistence of its own, which is the *right* shape for every other health row (`.backgroundSignals`/`.fleetTasks`/`.shiftGitSync`/`.docsSync`/`.shiftDueItems`/`.persistence`, all driven by pollers/live processes that re-report within minutes of a fresh launch regardless) but the *wrong* shape specifically for `.scheduledAutomations`: a schedule that already ran hours earlier the same day has nothing to make it report again until its next scheduled occurrence, up to ~24h away for a daily job - so `ScheduleRunner.start()`'s `ServiceHealthRegistry.shared.register(.scheduledAutomations)` reset it to the unhelpful "not run yet"/unknown state on every fresh process with nothing to correct it. Fixed by having `start()` immediately replay `ScheduleHealthSeeding.seeds(from: historyStore.allEntries())` right after registering - `seeds(from:)` reconstructs the exact `consecutiveFailures` streak a live run would have produced (a trailing run of `.failed` entries ending at the very latest one, replayed oldest-first so each `recordFailure` call increments correctly; a `.clean` or `.changed` - "needs you" is still a *successful* run - latest entry seeds one `recordSuccess` instead, matching `ScheduleRunner.execute()`'s own live behavior exactly). **Verified end to end, not just at the unit-test level**: a temporary env-gated probe in `main.swift` (reverted before commit) wrote 3 real failure entries to a real on-disk `ScheduleRunHistoryStore`, then a genuinely *separate* process run - after an actual `swift build` recompiling `ScheduleRunner.swift` - read back `ServiceHealthRegistry.shared.state(.scheduledAutomations)` via the real `ScheduleRunner.start()` code path and confirmed `verdict=failing consecutiveFailures=3` with the correct detail/timestamp; a negative control (temporarily commenting out just the seeding loop, rebuilding, re-running) reproduced the *exact* original bug (`verdict=unknown consecutiveFailures=0`) despite the same real failure history sitting on disk, confirming the fix - not a coincidence - is what closes the gap. **Storage location (captain's own question, answered rather than assumed): Application Support, not a new folder in `manjesh-config`.** The existing precedent, `VaultRecipeGit.export`'s `automatic-vault-details-backup/` folder, was read before deciding against it - that folder is a deliberate, occasional *export* of portable configuration (secret names, hardened-tool metadata) meant to survive a wiped machine, gated by `ConfigRepoPrivacy` and committed/pushed to GitHub on every export. A schedule's run history is the opposite shape: fast-changing, purely operational, machine-local state written every time any scheduled action completes, possibly several times an hour across several schedules - git-committing/pushing on every run would mean unattended pushes at a cadence nobody asked for, real merge-conflict risk across machines sharing the repo, and a network/GitHub-auth dependency for data whose only consumer is this one machine's own Health/Schedules pages. `FleetLogStore.swift` already made and documented this identical call for the identical reason; this follows that precedent and leaves `automatic-vault-details-backup/` completely untouched. **UI**: `ScheduleHistoryController.swift` (new) is a small non-form sheet - `ShiftSnoozeCustomController`'s minimal shape (forced appearance only, no `HelmFormSheet`, since there's nothing to save) - listing a schedule's entries newest-first as `HelmAccentRow`s, reachable via a new "View History..." item on the Schedules card's existing "..." overflow menu (`SchedulesCardView.onViewHistory`, alongside Run Now/Edit/Delete - the app's own existing per-schedule-actions pattern, extended rather than a new gesture invented). `ScheduleRunVerdict` gained a `symbol` computed property (glyph per verdict, matching `SchedulesCardView.tickLabel`'s own choices) for the history row's badge. `ScheduleRunnerSelfTest.swift` gained `checkRunHistoryPersistsAndFilters` (real scratch-directory disk round trip via a fresh `ScheduleRunHistoryStore(directory:)` instance - the same "fresh instance over the same directory proves a real disk round trip" convention `checkPersistenceRoundTrip` already uses - including forgetting the in-memory cache and re-reading, proving the *file* carries the data) and `checkHealthSeedingFromHistory` (pure logic on `ScheduleHealthSeeding.seeds`: empty history, a clean/changed latest run, a trailing failure streak stopping correctly at an older success, and an all-failed history with no success to stop at). Verified with `swift build` (zero warnings), `swift build -c release` (confirmed 0 `FM_RUN_*` strings in the shipped binary), and the full `Scripts/run-all-tests.sh` suite (83 passed, 1 skipped for the pre-existing documented Whisper-model reason) - no regression to any other suite.
- **`fm/grandline-run-history-status-logs` fixed a real captain-reported gap in that same sheet: a run row's only status signal was its kicker ("Clean"/"Needs you"/"Failed"), and "Needs you" - itself a *success*, per `ScheduleRunVerdict.changed`'s own doc comment - reads as ambiguous at a glance; there was also no way to see a run's actual output.** Two additions, both reusing existing components rather than a bespoke look. **Status**: `ScheduleRunVerdict.outcomeChipText` ("Succeeded"/"Needs Attention"/"Failed") is a second, blunter signal rendered as the row's `HelmAccentRow.Content.chipText` (the same `ToolRowLayout.pill`-rendered chip convention every dense-checklist page already uses) - deliberately **not** a change to `.label`, which stays exactly the vocabulary `SchedulesCardView`'s own row on the main Schedules list renders, so the kicker/tint/badge are all byte-for-byte unchanged. **Logs**: `ScheduleActionResult` gained a `log: String` field (defaulting to `summary` when not given, so an early-return failure guard never leaves "View Log" blank) that `ScheduleRunHistoryEntry` now persists (`log: String?`, truncated at `maxLogLength` = 40,000 chars with a stated cut notice; a Swift-synthesized-`Decodable` `Optional`, so an old on-disk line with no `log` key still decodes to `nil` - no custom decoder needed, unlike `Host`'s non-`Optional`-default gotcha). Investigated first, not assumed: `Subprocess`-backed calls (`UpdatesSource.check`/`.update`, `GitHubSyncSource.check`/`.sync`) already captured real command stdout/stderr into `CheckOutcome.log`/`GitHubSyncCheckOutcome.log`/`GitHubSyncSyncOutcome.log` for the Updates/GitHub-Sync pages' own session-only expandable rows - `ScheduleActions.toolUpdateCheck`/`.forkSync`/`.toolUpdateInstall` just never carried it out to the persisted entry; `driftCheck`'s log is composed from `DotfilesSource`'s own already-structured repo/agent-item state (no raw subprocess call at that layer); `vaultRecipeExport`/`configBackupExport` (no deeper per-command log available in `VaultRecipeExportResult`/`GitHubBackupSource`, deliberately not modified - out of this task's blast radius) fall back to their own message/counts. **UI**: each Run History row gained a "View Log" `HelmButton` in `HelmAccentRow`'s `trailingAccessory` slot (built once per row *instance*, re-pointed at whichever entry a dequeued/reused row is currently showing via a `[ObjectIdentifier: HelmButton]` map - the same "ID-keyed dictionary at build time" pattern `SchedulesCardView.debugColumns` already established, since `trailingAccessory` is fixed at `HelmAccentRow.init` with no public getter), opening a new `ScheduleRunLogController.swift` - a small read-only sheet (`ScheduleHistoryController`'s own minimal shape: forced appearance, no `HelmFormSheet`) presented as a nested sheet-on-a-sheet (`HostEditorController.editPortForwarding`'s own "AppKit supports" precedent), showing the run's real log in a themed monospace `NSScrollView`/`NSTextView` (`ConsoleComposerPopover`'s own established code-block recipe: `HelmField.fill` background, `HelmType.code()`, `HelmSelection.apply` - required by `HelmContrastSelfTest.checkEveryTextViewIsThemed`'s source guard), plus Copy Log and the same M5/M6 `[spacer, Close]` footer-slack fix `ScheduleHistoryController` already carries. `ScheduleHistoryController.debugOnPresentLog` is a `#if FM_SELFTESTS`-only seam so a test can observe which entry a click resolved to without driving a real `presentAsSheet` from a headless suite (no existing self-test in this codebase does that). **`FM_RUN_SCHEDULE_RUN_HISTORY_STATUS_LOG_TESTS`** (new, window-backed - mounts real `ScheduleHistoryController`/`ScheduleRunLogController` instances and touches the real pasteboard, so it's in `run-all-tests.sh`'s `NEEDS_SESSION` list) covers the chip-vs-kicker distinction (including that `.failed`'s chip and kicker legitimately share the word "Failed" - only `.clean`/`.changed` need to differ), log persistence/truncation/old-format tolerance on real disk, the per-row View Log resolution (confirmed live to catch a real regression: temporarily nulling the chip made the exact row/chip-text failure reproduce, then restored), and the log controller's rendering/Copy/Escape behavior. Verified with `swift build` (zero warnings), `swift build -c release` (0 `FM_RUN_*` strings in the shipped binary), and the full `Scripts/run-all-tests.sh` suite (92 passed, 1 skipped for the documented Whisper-model reason) - no regression to any other suite, including the pre-existing `M5`/`M6`/`B8` cases in `AppKitAuditSelfTest`/`AuditUIFixesSelfTest` that already mount `ScheduleHistoryController`.


## GitHub Sync

**`.githubSync` (`fm/grandline-setup-github-sync`) is a fourth Setup-flyout-only rail destination, alongside Updates/Bootstrap/Automation** (`GitHubSyncController.swift` + `GitHubSyncData.swift`) - pulls the latest upstream changes into each of the captain's personal GitHub forks from inside the app, rather than by hand per repo. Page shape and per-repo row are deliberately copied from the existing sub-modules, not invented: card chrome + `FlippedView`/`NSScrollView` from `AutomationController.swift`'s `loadView`/`card(icon:title:content:)`, and per-repo rows from `ToolRowLayout` (`HelmUIComponents.swift`) - the exact same shared assembly `UpdatesController`'s per-tool rows use, including the check/action/busy-state/re-check-after-action contract (`UpdatesController.check(_:)`/`.update(_:)`).

- **`GitHubSyncCatalog.repos` lists 8 forks** (the captain's original 7 plus `quota-axi`, added mid-task at the captain's request once firstmate had freshly forked it) - **confirmed live via `gh api repos/manjesh-raj/<repo>` before writing the catalog, not assumed from the repo name**. All 8 are real forks of `kunchenguid/<repo>` **except `automic-vault`, which is a genuine non-fork** (`.fork == false`, `.parent == nil` - it's a private mirror the captain pushed by hand, not a GitHub-forked copy).
- **`fm/grandline-github-sync-manual-upstream` gave a non-fork repo a second, explicit path instead of a permanent "Not a Fork."** `GitHubSyncRepoConfig.manualUpstreamOwner`/`manualUpstreamName` (set for `automic-vault` -> `automic-vault/automic-vault`, the real upstream per the captain) is a small, per-repo, hand-declared config living right in the catalog - not automatic guessing, and not a second config file. **Why this needs a genuinely different mechanism, not a tweak to the fork path**: `gh api repos/{owner}/{repo}/compare/{a}:{branch}...{b}:{branch}` only works within a real GitHub-recorded fork network - confirmed live, a cross-repo compare between `manjesh-raj/automic-vault` and `automic-vault/automic-vault` 404s even though the two repos share real git history. So a repo with a manual upstream configured goes through `GitHubSyncSource.checkManual(_:upstreamFullName:)`/`syncManual(_:upstreamFullName:)` instead of `checkFork`/`syncFork` (both now private, dispatched from the still-public `check(_:)`/`sync(_:)` based on whether `manualUpstreamFullName` is set) - a small local scratch git clone (`localCloneDir(for:)`, under `~/Library/Application Support/GrandLine/github-sync-repos/`, override `FM_GITHUB_SYNC_CLONE_ROOT` - never the captain's own working copy of the repo) used to run the real git operations by hand: add/point an `upstream` remote, fetch both remotes, `git rev-list --left-right --count origin/<branch>...upstream/<branch>` for real ahead/behind counts (the exact same semantics as `compare`'s `ahead_by`/`behind_by`, just computed locally), and - only when the local-only count is genuinely `0` - `git checkout -B <branch> origin/<branch>` + `git merge --ff-only upstream/<branch>` + `git push origin <branch>:<branch>`. `--force`/`--rebase`/`-X ours`/`-X theirs` are never used here either, matching `syncFork`'s own "never force" guarantee - a repo with real local-only commits is refused (`refusedDiverged`), never overwritten. Auth reuses `DocsSyncSource.ghAuthToken()` via the identical `GIT_CONFIG_KEY_0`/`http.extraheader` Basic-auth injection `ShiftGitSync.runGit` already established (`ShiftGitSync.swift:748-759`) - no second credential path. `GitHubSyncStatus.notAFork` is now reached only by a repo that's both genuinely not a fork *and* has no manual upstream configured.
- **Verified live end to end against the real `manjesh-raj/automic-vault` repo, not simulated**: at the time this shipped, `automic-vault` was 332 commits behind `automic-vault/automic-vault` with 0 local-only commits (a clean, safe fast-forward - confirmed via `git rev-list --left-right --count` before writing any code). The real sync path was run - real clone, real fetch of both remotes, real `merge --ff-only`, real `git push` to `origin` - and confirmed afterward via `gh api repos/manjesh-raj/automic-vault/commits/main` that the pushed SHA (`72972be4...`) exactly matches `automic-vault/automic-vault`'s own `main` tip. A second pass through the real, shipped `GitHubSyncSource.check(_:)` code path (via a temporary env-gated probe in `main.swift`, reverted before commit) then confirmed the row now reports `.inSync` with `upstreamFullName == "automic-vault/automic-vault"`, not `.notAFork` - and the same pass confirmed no regression across all 7 real-fork repos (`chrome-devtools-axi`, `treehouse`, `tasks-axi`, `gh-axi`, `no-mistakes`, `lavish-axi`, `quota-axi`), all still resolving through `checkFork` to their real `kunchenguid/*` upstream exactly as before. The diverged-refusal path for a manual upstream was not live-tested against a genuinely diverged repo (none existed to test against, and fabricating one would risk real data) - it rests on the same `git merge --ff-only`/`rev-list --left-right` semantics already exercised live above, which refuse by construction whenever the local-only count is nonzero.
- **Status is always live, never cached**: `GitHubSyncSource.check(_:)` calls `gh api repos/{owner}/{repo}` for fork/parent/default-branch, then `gh api repos/{owner}/{repo}/compare/{owner}:{branch}...{parentOwner}:{branch}` - `compare`'s `ahead_by` is how many commits upstream has that the fork doesn't (how far behind), `behind_by` is how many commits the fork has that upstream doesn't (real diverged local commits, the exact number `gh repo sync` itself needs to be `0` to fast-forward safely). `behind_by > 0` maps to `GitHubSyncStatus.diverged`, never silently treated as just "behind."
- **Sync itself is `gh repo sync {owner}/{repo}` (source defaults to the repo's real parent) - no hand-rolled fetch/merge/push, and `--force` is never passed anywhere in this file, under any condition.** A refusal (real diverged local commits) is detected by matching `gh`'s own stderr text - `"can't sync because there are diverging changes; use --force to overwrite the destination branch"` (confirmed by inspecting the strings embedded in the real `gh` binary on this machine, `gh version 2.97.0` - `github.com/cli/cli/v2/pkg/cmd/repo/sync`) - and reported back as `GitHubSyncSyncOutcome.refusedDiverged`, distinct from a genuine failure (network/auth/etc). A diverged repo is left untouched by both the per-row "Sync now" action and "Sync all" (which only targets rows currently `showsSyncButton == true` - see the next bullet).
- **`GitHubSyncStatus.showsSyncButton` mirrors `DependencyStatus.showsUpdateButton`'s exact rule, per captain feedback mid-task: the Sync button (and "Sync all") never shows for a repo already `.inSync`** - only `.behind`/`.syncFailed`. A row always shows its live status pill (In Sync / N behind / Diverged / Not a Fork / Check Failed / Sync Failed) at a glance; the Sync button appears only when there's genuinely something to pull, exactly the "tell me the status, and if it's not up to date, give me a button to sync" shape the captain asked for - not an always-present button that's a no-op when already current.
- **`GitHubSyncSource` is this app's sixth near-duplicate copy of the `resolveExecutable`/`RunResult`/`run` Process-plumbing trio** (`UpdatesData.swift`, `VaultData.swift`, `NotSyncedData.swift`, `DocsData.swift`'s `ghAuthToken`-adjacent shelling, `BackupGitHub.swift`, and now this) - consolidating them remains explicitly out of scope per this codebase's own established convention (see `VaultData.swift`'s header).
- **Verified live, real network operations, not simulated**: every one of the 8 catalog repos' fork/parent/ahead/behind status was confirmed directly via `gh api` before this catalog was written; `GitHubSyncSource.check`/`.sync` were exercised end to end (not just the raw `gh` CLI) via a standalone compiled harness importing `GitHubSyncData.swift` directly, confirming two real forks (`chrome-devtools-axi`, `treehouse`) genuinely advanced from N-commits-behind to `inSync` through this file's own code path. The divergence-refusal path was **not** live-tested against a real diverged repo (none of the 8 catalog repos were diverged, and deliberately fabricating one to test this would risk real data, per this task's own explicit instruction) - it rests on the confirmed real refusal string above plus `gh repo sync`'s own documented fast-forward-only contract. The app was also relaunched standalone (scratch `FM_HOSTS_FILE`/`FM_KEYS_FILE`/`FM_SNIPPETS_FILE`/`FM_SHIFT_DIR`/`FM_DICTATION_DIR`) confirming no regression to Updates/Bootstrap/Automation or app startup.

## Bootstrap could dictate the window's width (UI modernization audit, the functional finding)

**`fm/grandline-bootstrap-window-shrink` closed the one *functional* finding of `data/grandline-ui-modernization-audit/report.md` - the captain-reviewed "visiting Bootstrap can force the whole window ~500pt narrower".** The audit reproduced it once, live, at `c7dea4f`: a window set to 1440x900, navigating Updates -> Bootstrap while the first-visit tool sweeps were still running, left the window at ~975pt and it stayed there. Read `BootstrapController.yieldsToWindowWidth`'s own doc comment before touching a label on that page.

- **The audit's diagnosis named the right class and the wrong view, and the difference is the whole finding.** It blamed "some transient checking-state layout on Bootstrap (in-flight rows/labels)" and told the fix task to bisect the *stepper's in-flight state*. There is nothing special about the loading state: the demand is present in both states, and it comes from `BootstrapController`'s own labels. That file carried **zero** priority adjustments and **zero** inequalities in 2500 lines, so every label it built sat at `NSTextField`'s default **750** horizontal compression resistance - above `NSLayoutPriorityWindowSizeStayPut` (500). Any single-line label whose text is *data* rather than fixed copy is therefore a hard floor on the whole window at whatever width that string needs. **Fourth time this exact class has shipped** (`ToolRowLayout`'s name column, Tools' landing-grid title, F9's eighth action button), and the first time in a page's own hand-rolled labels rather than in a shared component - every shared component had been swept and this file never had.
- **Measured, with `FM_HOME` pointing at a deeply nested directory: `currentPathLabel` reported an intrinsic width of 825pt, the page's own fitting width was 973pt, and a window asked for 960 came back 973.** That is the audit's "~975pt" - and note it is *not* `contentMinSize` (960), which is what the audit assumed ("its minimum"). It is the page's own label floor, which is why the window settled a few points *above* the minimum and stayed there. Three real offenders, and they are exactly the strings the audit's own screenshot shows: the resolved firstmate home (`currentPathLabel`), the dotfiles repo path (`repoLabel`), and the git remote URL (`metaLabel`).
- **`.byTruncatingTail` matters as much as the priority, and one of the offenders proves it.** `currentPathLabel` had asked for `.byTruncatingMiddle` since the day it was written and never once got it: a truncation mode only fires when something has genuinely made the label's *frame* narrower than its text, which at 750 can never happen. Lowering the priority without setting a truncation mode leaves the text clipped mid-glyph instead.
- **Wrapping labels are deliberately excluded** (`yieldsToWindowWidth` returns early on `cell.wraps`). Their intrinsic width is their `preferredMaxLayoutWidth` - <= 520 everywhere on this page, well under any real window - so they are not a floor, and squeezing one below the width its one-line intrinsic *height* was computed at is the documented "second line draws outside its own bounds" defect. Likewise **`ToolRowLayout`'s labels are already `.defaultLow`** and its pill/chip labels are `.required` on purpose, so nothing swept here touches them.
- **`track(_:)` is the one door, and the source guard is what keeps this closed.** This page builds most of its labels from twenty-six `dynamicLabels.append` call sites; a behavioural check can only ever see the labels that happen to be on screen in the state it drives. `track(_:)` appends to the re-theming list *and* applies the rule in one step, and `BootstrapWindowShrinkSelfTest` fails the build on a bare `dynamicLabels.append`.
- **`FirstmateHome.root` is a `static let` resolved once at process start, so a self-test cannot reach this by setting `FM_HOME`** - `BootstrapController.debugHomePathLabel` exists so the test drives the real label instead. The test's long path has to be genuinely long (~130 chars) rather than merely realistic: the floor is only *visible* once the label's intrinsic width plus the page's chrome crosses the app's narrowest allowed window, which is also why the audit's own pass 2 could not reproduce it.
- **What could NOT be reproduced, stated rather than implied.** The audit's literal scenario - programmatically driving Updates -> Bootstrap with a cold `DependencyCheckCache` at 1440x900 - does **not** shrink the window, neither on `main` nor at the audit's own commit `c7dea4f`, measured with the sanctioned probe app (`Scripts/build-probe-app.sh`) and with a headless shell. The audit ran one day before PR #384 deleted `SetupContainerController`, so its Updates->Bootstrap tab-switch path no longer exists in that form either. What *is* reproducible, deterministically and in both registers, is the underlying defect: the page overriding a width the window was asked for. The fix targets that; the specific navigation sequence was a red herring.
- **Verified** by `swift build` (clean debug and release, zero warnings in this app's sources), the release binary confirmed to carry no `FM_RUN_*` strings or the new debug hook, and the full `./Scripts/run-all-tests.sh` run - **without launching the app from the worktree**, per the README's rule; the reproduction used the sanctioned probe bundle, which has its own bundle id and scratch stores. **Three injected regressions each reproduced by name** (scripted file copies, never `git stash` - see this file's own warning about the shared stash stack): the helper reverted to a no-op (which reported the real symptom, `window asked for 1100pt came back 1278.5pt of content`), the same with the property named directly (`resists compression at 750.0, above windowSizeStayPut`), and one bare `dynamicLabels.append` reported by file:line.

## `HelmRefreshPill` is the app's one page-level re-check control

**`fm/grand-line-github-sync-page-refresh-cleanup` gave Setup > GitHub Sync the same Refresh button Setup > Updates has carried since `cockpit-updates-redesign`, and extracted that recipe into a shared component on the way rather than hand-rolling a second copy.** Two captain asks in one pass: delete the page's leading subtitle, and let a captain re-run the fork sync checks without leaving and re-entering the destination.

- **The extraction is the point, not a side effect.** The Updates pill is a `HoverHighlightView` + icon + label + click recognizer - a hand-rolled recipe that predates `HelmButton`'s own `.primary` variant, kept because the captain's own mockup asked for a filled labelled pill rather than the bordered `.secondary` square every toolbar glyph uses. Two sibling tasks (`grand-line-bootstrap-page-refresh-cleanup`, `grand-line-automation-page-refresh-cleanup`) were dispatched the same day asking for the same button on two more pages, so the choice was one definition or four. **`HelmRefreshPill` renders byte-for-byte as the Updates pill always did** - every metric moved rather than being re-chosen - which is what makes this an extraction rather than a restyle of a page nobody asked to change.
- **The rule the component now owns, and the reason it is a component at all: it paints its own fill through `applyTheme(_:)`, which sets `normalColor`/`hoverColor` and never writes `layer.backgroundColor`.** A caller that writes the layer strands the fill at `.clear` on the first hover cycle, because `mouseExited` repaints from a `normalColor` nobody set - a real, captain-reported light-mode bug this exact pill shipped once (`fm/grandline-updates-refresh-button-light-mode-fix`, still guarded by `UpdatesRefreshButtonThemeSelfTest`, which passes unchanged against the shared component including its hover-cycle case). Folding the fix inside is what stops a third page re-deriving it wrong.
- **`setAction(target:action:)` is separate from `init` and replaces rather than stacks.** Every caller holds the pill as a stored property (which cannot reference `self`) and wires it from its own builder, so a second `setAction` call must not leave two recognizers firing one action.
- **A Refresh must be visibly and structurally distinct from a page's mutating action, and on this page that mattered most.** GitHub Sync already owns "Sync All", which fast-forwards eight real forks on GitHub; the captain flagged the confusion risk explicitly. The pill is a small trailing control above the first card, Sync All stays the labelled primary button inside its own; and `finishCheckAll()` deliberately shows **no** `Toast`, unlike `UpdatesController`'s - this page's drill header already states the outcome in those exact words ("8 forks - all in sync"), and reserving the toast for the mutating action is part of what keeps the two legible.
- **The toolbar row is laid out with explicit constraints, not an `NSStackView`** - gotchas (10)/(12) together: a horizontal stack left at `.gravityAreas` has no rule for who absorbs the slack, and a bare `NSView()` spacer has no intrinsic content size, so a hugging priority on one is a no-op. The progress readout is `.defaultLow` compression resistance + `.byTruncatingTail` and its leading edge is a `>=`, so neither it nor the row can become a window-width floor (gotcha (13), `fm/grandline-bootstrap-window-shrink`'s own lesson).
- **`FM_RUN_GITHUB_SYNC_REFRESH_TESTS`** is window-free on purpose (nothing here needs a composited window, so it runs on the blocking CI lane rather than joining `NEEDS_SESSION`). Its sharpest check is a **source guard** that `refreshTapped()`/`checkAll()` can never reach `sync(row)`/`syncAll()` - `check(row)` and `sync(row)` differ by three characters at the call site, and a Refresh that reached the second would look identical on screen and mutate eight real repositories. **The behavioural half genuinely cannot run there**: `GitHubSyncSource.check` shells out to real `gh` against the captain's real forks and has **no test seam**, so driving the real click in CI would mean eight network round trips per run. It was verified live instead (a real mounted page, a real click on the real pill, every row observed entering "Checking..." and none "Syncing...").
- **Confirmed to catch three real regressions by scripted revert** (never `git stash` - see this file's own warning about the shared stash stack): `refreshTapped` re-pointed at `syncAll()`, the subtitle re-added, and the pill built but never wired - that last one being the "renders perfectly and does nothing" case no render can see.
- **A tautological assertion the compiler itself rejected, worth not rewriting: `!(syncAll is HelmRefreshPill)`.** The two types are unrelated (`HelmRefreshPill: HoverHighlightView`, `HelmButton: NSButton`), so Swift warns `cast ... always fails` - and CI fails the build on any warning in this app's sources. The honest fix is the one this file already records: assert behaviour, never silence the warning. The direction worth worrying about (a refactor sweeping Sync All up into the shared pill) is already caught by the lookup for a `HelmButton` titled "Sync All" returning nil.
- **Verified** by `swift build` (clean, zero warnings in this app's sources), the new suite, `FM_RUN_UPDATES_REFRESH_BUTTON_THEME_TESTS` (the migrated page's own regression guard, green unchanged), `FM_RUN_E2E_TESTING_POLICY_TESTS`, the full `./Scripts/run-all-tests.sh` run, and real off-screen renders of the real mounted page in both its idle and checking states - **without launching the app**, per the README's worktree rule: the captain's real packaged instance was running throughout and shares this bundle identity.

## The Schedules page, redesigned against two references

**`fm/grand-line-schedules-page-redesign` rebuilt what `.schedules` renders** - stat tiles, status-grouped rows with a run-history sparkline and a "Review" hand-off, a search field, and two run-history panels - against a captain-supplied HTML mockup (`data/grand-line-schedules-page-redesign/reference-design.html`, firstmate-side) plus a screenshot of a denser status-grouped variant. `SchedulesInsights.swift` is new; `SchedulesCardView`/`SchedulesController` grew. **Presentation only**: nothing about how a schedule is created, run or persisted moved.

- **The whole risk in this class of task is honesty, not layout, and that is what the new suite spends its assertions on.** Both references are standalone mockups carrying fabricated demo data (a fictional "Daily workspace report" schedule, a hardcoded 24-run chart, an invented activity feed), and a page that fabricates renders perfectly. So the rule applied throughout: wire a piece to real recorded data or scope it out, never pad a shape. `FM_RUN_SCHEDULES_REDESIGN_TESTS` therefore checks *where a number came from* rather than that a view exists - 0 bars for a never-run schedule, the tiles counted off the same array the rows were built from, "Review" only where a run genuinely surfaced something.
- **The enabling finding, worth checking before scoping a similar ask: this app already keeps a real per-run log.** `ScheduleRunHistoryStore` (a 7-day JSONL, appended by `ScheduleRunner.execute`) is what makes the sparkline, the activity feed and the 7-day chart all backable - `AutomationSchedule.lastRun`'s single record is not the only history here, which is easy to assume from the row's own meta line.
- **Two honesty caveats shaped the code rather than being footnotes.** The retention window is **7 days, not "the last 14 runs"** the second reference labels its sparkline with, so the strip draws exactly as many bars as there are real entries and states the real count in its tooltip. And the **"Review 2 changes" count is not backable at all** - a run records `ScheduleRunRecord.summary`, an already-composed sentence, with no structured change count anywhere - so the button says "Review", carries the run's own sentence in its tooltip, and navigates to the page that owns that action (`ScheduledActionKind.reviewDestination`). Inventing the number was the one thing the brief ruled out.
- **A per-row decoration whose width varies breaks a column.** The row's trailing cluster is `[review slot, sparkline, time column, overflow, toggle]` and the mono time column is a genuine column - one constant x down the list, which `DaylightDrillPageSlice3SelfTest` measures. So both variable-width elements take a **shared slot width computed once per render pass** (the widest real history across the visible rows; whether *any* visible row has something to review), and both collapse to zero on every row at once when nothing needs them - which is also why a history-free app has no dead gap. Every one of those width constraints sits at `HelmDaylightPriority.contentTie` (499), below `NSLayoutPriorityWindowSizeStayPut`, per gotcha (13).
- **Grouped by status, deliberately instead of the flat-list-plus-filter-dropdown reference 1 shows.** The brief allowed either and asked for one. The groups *are* the filter at this list size (bounded by `ScheduledActionKind.allCases` times a handful of cadences), so a dropdown would ask for an interaction to reveal what a section header already states. The search field stayed, because it narrows rather than re-states.
- **The reference's page header maps onto the drill header rather than being rebuilt under it.** Reference 1 opens with an eyebrow, a 28pt "Schedules" and a subtitle; `HelmDrillHeader` already renders exactly that, and Daylight §6.4's "a page never repeats its own destination name" has been a correction applied to Review, Docs and Health in turn. The same reasoning ruled out reference 2's compact top summary bar (its title-and-subtitle half is the duplicate) in favour of `HelmStatTile` cards for the same three real counts.
- **Two existing assertions were inverted rather than deleted**, per this file's own precedent for a check that has become a record of overturned behaviour. `DaylightDrillPageSlice3SelfTest`'s tick-glyph check asserted one glyph per row because "a schedule has no run history to draw" - no longer true, so it asserts the sparkline's bar count instead, with the *unchanged* property (a never-run schedule draws nothing) intact. Its "exactly one header action" check recorded that the add button was the only page-level action at the time, not a rule; it now asserts each action is the owning view's own wired instance and neither also renders in the body, which is what §6.4's cluster actually guarantees.
- **One store read per render, handed down.** `SchedulesController.renderAll` reads `ScheduleRunHistoryStore.shared.allEntries()` once and passes it to the card, the tiles, the feed and the chart - both so a render is one file-backed store hit rather than one per row, and so the page's numbers cannot disagree within a frame.
- **`DaylightModuleSelfTest.checkLiveModuleWiring` is time-bounded and can flake on a loaded machine - it is not a Schedules regression.** It failed once during this task's verification (four "chip is Checking... after a clean pass" lines) and passed three times standalone, at the base commit, and on a clean second full run. The mechanism is in the check itself: after `debugSetCounts` it calls `drainMainQueue()`, which is a fixed **4 x 10ms of wall clock**, and the canvas coalesces its render onto a `DispatchQueue.main.async` hop that rebuilds seven module cards - so a busy machine can simply not get there inside 40ms. Nothing in this redesign touches the canvas or `BackgroundSignalsPoller`; what it adds is one more mounted destination for the sweep that runs before it. **Re-run it standalone before treating a failure there as yours**, and note that file's own header already records that a headless suite never turns the run loop on its own.
- **Verified** by `swift build` (clean, zero warnings in this app's sources), the full `./Scripts/run-all-tests.sh` run (149 passed / 0 failed / 1 documented skip), and **real off-screen renders** (`bitmapImageRepForCachingDisplay`/`cacheDisplay`, this repo's screenshot substitute) of the real mounted page against real seeded schedules and a real seeded history store on `dusk`/`helm-light`/`daylight` - **without launching the app**, per the README's worktree rule: the captain's real packaged instance was running throughout and shares this bundle identity. That render caught one real defect nothing else could: seven day-bars across a half-page card resolve to ~120pt each, and a rounded 120x80 rectangle reads as a *card* rather than a bar - hence `ScheduleRunOverviewChart.maxBarWidth`. **Six injected regressions each reproduced by name** (scripted file copies, never `git stash` - see this file's own warning about the shared stash stack): the sparkline padded up to its slot count, a never-run schedule grouped as needing you, "Review" offered on a clean run, the active tile counting paused schedules, search narrowed to the title alone, and a fabricated bar for a never-run schedule (which the inverted slice 3 check caught).

## The Updates page shows every row's Check button

**`fm/grand-line-updates-page-check-button-visibility` retired D1's hover-reveal on Setup > Updates, after the captain photographed a list where four of five "npm packages" rows had an empty gap where their Check button should be while every "Homebrew" row showed its own.** Read `UpdatesController.buildRow`'s note and `ToolRowLayout.ActionReveal`'s before reinstating any of it.

- **The split was arithmetic, not a rendering fault, and it is what makes this a bug rather than the approved design.** `ReviewPRListView.actionReveal(row:of:)` is `(count <= alwaysRevealRowCount || row == 0) ? .always : .onAim` - "a short list keeps its actions, a long one keeps its first row's" - and Updates applied it **per category card**. Against the real catalog that is npm packages 5 rows (row 0 visible, four hidden), Homebrew 3 (all visible), Other tools 2 (all visible): two treatments for one kind of row, stacked in one scroll view, with nothing on screen explaining the difference. D1's own discoverability mitigation was doing exactly what it says and still produced a page the captain read as broken.
- **It also made Updates the odd one out among the five pages sharing `ToolRowLayout`.** Bootstrap, Automation, GitHub Sync and Vault all take the `.always` default, so one page opting in split the row component's behaviour across the app - which is why the fix is "this page opts out" rather than "loosen the policy". D1 is untouched where it was approved: `HelmAccentRow`'s mirror still backs Review's PR list and the Hosts/Keys/Snippets lists.
- **`.onAim` now has zero `ToolRowLayout` callers and was deliberately kept rather than deleted.** `abandonPendingClear`'s precedent (delete the un-guarded variant once its last caller goes) was considered and does not transfer: that was one wrong variant of one action, whereas this is half of a deliberately mirrored policy whose other half is live and tested. Deleting it would make the two row components answer the same question differently. The safeguard is the doc note on the enum plus a source guard, not removal.
- **The reusable half is why no render and no `isHidden` check could see this.** `.onAim` hides with `alphaValue`, and `cacheDisplay` - this repo's screenshot substitute - draws an `alphaValue = 0` view **visibly** (the lesson `HostsListSection` already recorded), while `checkButton.isHidden` stayed `false` throughout, which is exactly why the captain's buttons still worked on hover. **Read the alpha.** `UpdatesController.debugRowActionStates` exists for that and reads it back off the real row rather than re-deriving it.
- **`FM_RUN_UPDATES_ACTION_VISIBILITY_TESTS`** (window-backed, so it is in `run-all-tests.sh`'s `NEEDS_SESSION` list) asserts every row's actions at rest, an `.updateAvailable` row's Update button, that the button keeps its **own** hover feedback (the fix had to drop the gating without touching `HelmButton`'s feedback), and a source guard that this page does not opt back in. **It asserts its own discriminating power first**: the bug only bites a category longer than `alwaysRevealRowCount`, so a future catalog whose every category is short would let the policy return with every assertion still passing - that case fails loudly instead. All three injected regressions reproduced by name, including the vacuity guard.

## Settings became a sidebar-navigated master/detail page

`fm/grandline-settings-page-sidebar-redesign`, from a captain report with four
screenshots of the page as it stood.

**The shape that was replaced.** Settings was one continuously-scrolling column
of ten `HelmCard`s, arranged into two columns above 940pt of content width.
That is how it grew: every feature that needed a preference added a card to the
bottom of `cardsInOrder`, and F20, F21, F22 and F23 each added one within about
a week of each other. By the end the captain was scrolling past the fourteen
theme swatches to reach Export/Import, and the two-column round robin meant
Security sat beside Terminal Shortcuts for no reason either of them could
explain.

**The shape now** is the one macOS System Settings uses, and the one the F21
mockup had already drawn for its own sub-page: a `HelmPageSidebar` on the left
listing seven categories, and a detail pane on the right showing only the
selected category's cards. The shell's drill header already carried the back
arrow, the icon tile and the "Settings" title, so the only header change is
that its subtitle now names the selected category.

### The category mapping

Seven categories over the same ten cards. Nothing was dropped, nothing was
rewritten - a category is a grouping of the existing cards and nothing else,
which is what keeps this a navigation change rather than a rebuild of every
toggle and picker.

| Category | Cards |
|---|---|
| Appearance | Appearance |
| Terminal | Connection, Terminal, Terminal Shortcuts |
| Briefings | Morning briefing, Daily review |
| Menu bar | Compact mode |
| Shortcuts & Siri | Shortcuts & Siri |
| Security | Security |
| Backup | Backup & Restore |

The two groupings that merge cards are the two that were already written as
siblings. Connection, Terminal and Terminal Shortcuts are all "how a terminal
tab opens and behaves", and splitting the working directory away from the font
size would make the captain visit two panes to set up one tab. Morning briefing
and Daily review are two briefings over two sets of data, and each card's own
construction comment already says it sits beside the other deliberately.

### What was measured

- **The nav column absorbed the page's slack, and the render showed it.**
  `HelmPageSidebar`'s own width constraint sits at `contentTie` (499) so it can
  never be a window-width floor (gotcha (13)), which means it also merely
  *ties* with another 499 constraint rather than beating it. The detail column
  is capped at 900pt, so a wide window has real slack in the row - and with the
  scroll view's leading tied to `sidebar.trailingAnchor` (the shape
  `SchedulesController` and `CredentialVaultController` both use, where the
  content genuinely wants to be wide) Auto Layout resolved that slack by
  widening the column. Measured at a 1400pt window: the nav rows rendered
  **303pt wide against the component's own 208**. The fix is to pin the scroll
  view to the page by a constant and cap the column with `trailing <=`, which
  leaves the column's own width uncontested and lands the slack to the right of
  the detail pane, where it belongs.
- **Two columns went away rather than being kept per category.** With one
  category on screen there are rarely enough cards for a second column to be
  anything but a ragged gap, and a category with one card would render it at
  half width beside nothing. The detail pane is one column with a required
  `<= 900` cap - required is safe because it is a **maximum** (gotcha (17)'s
  footnote to (13)); a `==` or `>=` at that width would be a window-size cap.
- **The other six categories' cards are detached, not hidden.** Gotcha (15)
  measured that a hidden view is still solved by the window's full-screen
  minimum-size derivation, so `isHidden` would have kept all ten cards'
  constraint chains live. Cards are still built once and reparented, never
  rebuilt, so a toggle keeps its state and its wiring whichever pane it is in.
- **Rendered off-screen in both themes, seven panes each**, through a temporary
  `FM_DEBUG_SETTINGS_RENDER` probe reverted before commit (the "Verifying
  native UI bugs" convention). That probe is what caught the 303pt column; the
  self-tests all passed at that width.

### The suites

`FM_RUN_SETTINGS_SIDEBAR_TESTS` (`SettingsSidebarNavigationSelfTest`,
window-backed) is the new one, and its subject is **silent loss of reach** -
the failure mode where a setting still exists, still works, still syncs, and
has no row that reveals it. Nothing about that is visible in a diff, a build,
or a render of whichever pane happens to be selected. It asserts the category
partition against the page's own card list, a real row press swapping the pane
(through `HelmPageSidebar.debugClickRow(id:)`, the same `pick` the click
gesture calls), that the selected row is painted differently from a resting one
on both a Daylight and a legacy palette, that the header subtitle follows the
selection *and is announced*, and that a representative control per category
still writes through to `AppSettings` via `accessibilityPerformPress`.
Confirmed by injection: a card built and left out of the category map fails
`"a card (Backup & Restore) belongs to no category - it is built, wired, and
unreachable"`; an unwired `onSelect` fails 28 cases; a dropped
`onDrillSubtitleChanged?()` fails `"the page announced 0 subtitle changes"`.

Three existing suites were rewritten rather than relaxed, because each was
asserting the two-column arrangement as a *proxy* for something that is still
true:

- `SettingsThemeLayoutParitySelfTest` now sweeps the sidebar inside its
  fingerprint, measuring each card while its own pane is selected, and
  compares `paneSizes` where it used to compare `isTwoColumn`. Strictly more
  coverage: it is now ten cards across seven panes on all fourteen themes,
  where it was ten cards in one scroll.
- `DaylightDrillPageSlice6SelfTest`'s §7 case became "the detail pane is
  category-driven, not theme-driven", with its own vacuity guard (the
  fingerprint must distinguish at least two panes).
- `Audit3BugFixesSelfTest`'s B9 - "a card is as tall as its own content" -
  sweeps every pane instead of one two-column render. B9's original mechanism
  is gone with the arrangement; the property it is about is exactly what a
  vertical `NSStackView` at the default `.gravityAreas` reintroduces.

Three more failed the full run and were corrected the same way - each was
walking Settings' whole view tree for a card, or measuring its document
height, and only the selected category's cards are in that tree now. Each case
now says which pane it is about and drives `HelmPageSidebar.debugClickRow(id:)`
to get there, which also asserts the card is reachable through the navigation:

- `CompactModeViewSelfTest` - compact mode's "discoverable home" is the
  **Menu bar** category now, and the case asserts the row reaches it.
- `IntentsBackupSettingsViewSelfTest` - its `withMountedSettings` helper takes
  the category, and its window-cap case visits both new cards' panes rather
  than trusting one render.
- `WindowChromeFusionSelfTest`'s A3 needs a page taller than a 600pt window to
  scroll at all. Settings still is, but *which pane* now decides it: the
  default Appearance pane is a single card and does not reliably overflow, so
  the case selects **Terminal** (three cards, nine shortcut rows among them).
  `AppShellController.settingsForTests` exists for that.

### Left out, deliberately

The selected category is **not** persisted across launches; Settings opens on
Appearance every time. macOS System Settings does remember, and it would be a
reasonable follow-up - it is left out here because it is a new `AppSettings`
key and a new restore path, which is a different change from the navigation
one, and because opening on a known pane is the less surprising default while
the shape is new.

## The packaged bundle's CDHash stopped drifting between builds

The captain was getting a Keychain password dialog on every launch, thirteen
times in twenty-four hours.
A scout investigation root-caused it and its sibling prompt; the full
diagnostic evidence, including the unified-log transcripts and the controlled
experiment that pinned the keychain ACL to the CDHash, is in
`data/grandline-launch-permission-prompts-investigation/report.md` in
firstmate's own repo.
This section records only what changed here and what it measured.

The mechanism is short.
A classic file-keychain ACL binds to the **CDHash** of the binary that created
the item, not to its designated requirement.
The signing identity and the designated requirement were both perfectly stable
across rebuilds - the CDHash was not, so the ACL stopped matching after every
`build_native_app.sh` run and the captain was asked for his password again.

Two independent things were moving the CDHash, and both had to be fixed.
Each was confirmed by disabling only that half and watching two consecutive
builds diverge again.

**The App Intents metadata.**
`appintentsmetadataprocessor` writes semantically-identical JSON in a different
order on every run.
`extract.actionsdata` reorders its arrays, and the `version.json` beside it
reorders its object keys.
Both are sealed into `_CodeSignature/CodeResources`, which is hashed into the
CodeDirectory, so the bundle CDHash moved even when nothing had been edited.
`build_native_app.sh` now keeps the previous bundle's `Metadata.appintents`
before the bundle is thrown away, and after the processor runs it compares each
new file against its previous counterpart by **deep-sorted canonical form**
(recursively sort object keys and every array).
Where the two are semantically identical, the previous file's exact bytes are
kept.

The file that ships is therefore always one the processor itself produced.
The alternative - canonicalising the files in place - was **deliberately not
taken**: parameter order in a Shortcuts action plausibly matters to the App
Intents runtime, and nobody has verified that it does not.
This approach never has to care, because it only ever restores bytes the tool
wrote.

The scout's report names `extract.actionsdata` alone.
`version.json` drifts the same way and was found here, by diffing two whole
bundles rather than the one file, which is why the fix walks the directory
instead of naming a file.

**An always-dirty recompile, which nothing had noticed.**
The App Intents protocol list is the one input that goes on the *compiler's*
command line, and it used to be written into a fresh `mktemp -d` on every run.
A changing `-const-gather-protocols-file` argument makes SwiftPM recompile one
file per build.
That moves the object's mtime, which moves the `OSO` debug-map stab the linker
writes into the binary, which moves the CDHash.
Measured: two builds' binaries differed in exactly eighteen bytes, sixteen of
them `LC_UUID` and two of them a Unix timestamp inside one `OSO` entry naming
`StrawHatTranscriptStore.swift.o`.
Pinning the protocol list at `.build/appintents-protocols.json` ends it.

### What was measured

Four consecutive runs of `build_native_app.sh`, no code changes in between,
using a copy of the script with the `/Applications` install redirected to a
scratch directory so the captain's installed copy was never replaced:

| | CDHash |
|---|---|
| before, two builds | `4dffa765…` then `26c3d97f…` |
| pinned protocol list only, two builds | `32019777…` then `09eab441…` |
| both fixes, four builds | `c9b513ad…` four times |

The bundle still passes `codesign --verify --deep --strict`, still satisfies
its designated requirement, and still ships all five App Intents actions.

Not verified here: that the captain's Keychain dialog is actually gone.
That needs a relaunch of his own installed copy and is a captain-side check.
What is proved is the property the ACL needs, which is a CDHash that does not
move.
It also only holds while the local signing certificate is not regenerated -
`native/README.md` already records that the certificate is created once per
machine and persists.

## Settings, rebuilt to the captain's own HTML reference

`fm/grandline-settings-page-redesign`.
The captain hand-built a complete, runnable HTML/CSS/JS mock of the page he wanted and pasted it verbatim, saved at firstmate's `data/grandline-settings-page-redesign/captain-reference/settings-reference.html`.
His words were "make changes of the UI in Settings Page, here is an HTML code of how I want the UI to look", so this is a rebuild against a reference rather than a design exploration.

The reference was opened in a real browser and driven before any Swift was touched - the sidebar search, the back/forward buttons, the All/Dark/Light theme filter, the shortcut recorders, the account connect/disconnect and the secure-field reveals.
Four things about it turned out to be structural rather than cosmetic, and those are what changed.

### 1. The sidebar is searchable and grouped

The previous redesign (above) gave the page a `HelmPageSidebar` of eight categories under one "Settings" header.
The reference puts a search field and a persistent identity row above that list, splits it under three headings - Personalize, Your day, System - and shows a sentence when a search matches nothing.

The search filters the *page list*, not the rows, which is what the reference does and is also the useful behaviour: a captain searches for the setting ("sudo", "oauth", "font") and wants the page that holds it.
So every `Category` carries a `searchKeywords` string beside its title, and both are matched case-insensitively.

The identity row reads `NSFullUserName()`, falling back to `NSUserName()` for an account with no full name set - never a literal.
The footer states the version from the bundle (GL-18), and says "development build" rather than inventing a number when there is no `Info.plist` at all, which is what a plain `swift build` binary has.

### 2. Back and forward, with the page title in a toolbar

Settings cross-references itself now: the daily review's Google Calendar row carries a button that jumps to Google Accounts.
A cross-reference you cannot come back from is a dead end, so the detail pane grew a toolbar - back, forward, the page title, and a "Saved on this Mac" caption.

The history is a real browser history rather than a stack of two.
`select(_:)` truncates the forward entries before appending, so navigating somewhere new from the middle discards what was ahead instead of leaving Forward pointing at a branch the captain left.
Both buttons and the title are driven from one `show(_:)`, so a history move repaints exactly what a click does - including the sidebar's own selection, which a nav column still highlighting the page you just left would get wrong.

### 3. A page is a hero, then sections of grouped rows

This is the biggest change, and it is a new vocabulary rather than a restyle: `SettingsForm.swift` carries `SettingsHero`, `SettingsSection`, `SettingsGroup` and `SettingsRow`, matching the reference's `.hero` / `.section` / `.group` / `.row`.
A group is a real `HelmCard` with no header and a zero-inset body, so there is still exactly one card surface in the app (the component index's own rule); the rows carry their own padding and hairline separators, inset to where each row's label starts.

The page went from eleven topic cards to twenty-one sections, and the count is the point: "Terminal" used to be one card called "Font size and behavior" holding four unrelated rows plus a nine-row shortcut card, and it is now Connection / Text / Tabs / Split the terminal / Split panes / Global shortcut.

Two gotchas decide the row's own layout, and both are in `SettingsRow`'s header rather than at sixty call sites.
The trailing control sits at the row's trailing edge unconditionally (gotcha (10)) - the previous page made that opt-in per row, and with sixty rows of wildly different description lengths the opt-out is what reads as broken.
The text column yields through the **stack**-priority APIs, not the content ones, because a stack has no intrinsic content size and the content APIs are no-ops on it (gotcha (12)).

### 4. Dependent rows are dimmed and inert

The reference's `data-dep`: a sub-row is indented and greyed out while the switch it follows is off.
Four dependencies are real here - the light/dark pair under Follow system appearance, the two compact-mode sub-rows, and the daily review's two calendar rows.

Dimming alone is the dangerous half-fix.
A row that says a setting does not apply and then applies it is worse than no dimming at all, so `SettingsRow.isRowEnabled` disables every `NSControl` in the row's control column recursively - `HelmToggle`'s own click path is guarded on `isEnabled`, so the row is genuinely inert.
`SettingsRedesignSelfTest` presses a disabled switch and asserts the store did not move, and then presses it again with the parent on and asserts it did - so the inert claim cannot pass vacuously.

### Follow system appearance is a real new feature

The one thing the reference asked for that this app had no behaviour behind.
`ThemeManager` held exactly one selected theme, and ⌘⌥T flipped it to its own `pairId` counterpart by hand.

`SystemAppearanceFollower.swift` reads `AppleInterfaceStyle` from the global domain and listens for `AppleInterfaceThemeChangedNotification` on `DistributedNotificationCenter`, rather than reading `NSApp.effectiveAppearance`.
Two reasons, and the second is load-bearing: every themed view in this app forces its own `appearance` to its theme's mode, so reading an appearance back out of the view tree reads this app's answer rather than the system's question - and `NSApp` is nil in a headless suite, so anything touching it would crash a suite rather than fail one.

It is **off by default**, and that is not caution.
A captain who has picked one of the twenty-six palettes has expressed a preference for that palette, not for a mode, and turning this on by default would silently discard their stored `fm.themeID` the first time the sun set.

The decision itself is a pure static function over a Bool and two theme ids, which is what lets `SystemAppearanceFollowerSelfTest` be pure logic and therefore guard the **blocking** CI job.
What it guards is the fallbacks rather than the happy path: a stored id naming a retired palette must not resolve to `nil` (following would silently stop) or to a theme of the other mode (which reads as an inverted observer).

### What the reference asked for and this page deliberately does not draw

Every one of these would be a control that changes nothing, and GL-14's spirit applies to controls as much as to numbers.

- **Per-intent enable switches.** An App Intent is published by the app bundle's metadata; a switch here would either do nothing or - worse - read as a security boundary while the real ones sit elsewhere.
- **A "Reduce transparency" switch, a Spotlight suggestions switch, a Raycast "Linked" pill.** No settings behind any of them.
- **Vault auto-lock, clipboard-clear and Touch ID popups.** Those settings live *sealed inside* the encrypted vault file, so the page genuinely cannot read them without unlocking it - and AGENTS.md is explicit that anything reaching the vault from outside the vault page goes through the vault's own unlock. The Security page states that and offers a button to Poneglyph instead.
- **App lock idle/session pickers.** Those thresholds are `FM_APP_LOCK_*` environment overrides with no UI behind them, so the rows state the values actually in force (through a new `AppLockController.configuredThresholds()`, reading the same `envThreshold` the initialiser reads) and name the variable.
- **A "Run" button on the Try it flow.** Nothing in this app can invoke an App Intent on the captain's behalf. The card is an example built from the real catalogue's own titles, says so, and offers "Open Shortcuts" - which is real.

The reference's illustrative data is replaced everywhere by the real source: `HelmTheme.allThemes` for the grid and both pair popups, `GrandLineIntentCatalog.entries` for the actions, `GoogleOAuthClientStore` for the OAuth fields, the measured `BackupStoreSection` walk for the inventory, and `CompactModeHotkey.displayChord` for the global shortcut.

### The theme grid draws the app, not a colour strip

The card was three equal swatches (`backgroundHex` / `chromeBackgroundHex` / `accentHex`), which says what colours a palette contains but not what the app looks like in it - and two palettes with the same three hues in different roles are indistinguishable that way.

`SettingsThemeCard.swift` draws a miniature of this app instead: a sidebar column with a selected row, two content lines, and a card carrying an accent chip, in five of the previewed palette's own tokens.
The grid also gained the reference's All/Dark/Light filter.

One thing that is easy to get wrong and is written out in that file: the ring, the resting fill and the name are painted in the palette the grid is currently *in*, while everything inside the preview is painted in the palette being previewed.

### What was measured

- **The wide page's two columns overflowed at narrow widths, and the overflow was theme-dependent.**
  The App Intents page is the reference's one `.page.wide`, and its split constraint sits below `NSLayoutPriorityWindowSizeStayPut` (500) so it can never be a window-width floor (gotcha (13)) - which means it loses to the rows' own content minima, and those minima differ under Daylight because `HelmButton`'s insets do.
  Measured at an 820pt window: 268.0/250.5 under Daylight against 273.5/242.5 under Helm Dark, from one identical page.
  `SettingsThemeLayoutParitySelfTest` caught it, which is exactly what that suite exists for.
  The fix is the reference's own answer (`@media (max-width: 980px)`): below 720pt the page collapses to one column and the split is deactivated. At 820pt every card then measures 540pt on both themes; at 1400pt the wide page is 576/380 and every other page is 680.

- **The first version of that collapse accumulated constraints, and one collapse could not see it.**
  It built a fresh `width == columns.width` tie per column on every collapse and never deactivated any of them, so the page came back from its *first* widening and then never again - the stale required ties held both columns at the full page width inside a horizontal stack.
  Found by reading the code rather than by a render, because every render this branch took collapsed at most once.
  The ties are created once with the page and toggled against the split now, and `SettingsRedesignSelfTest` drives six resizes in both directions - the second widening is where the defect first shows.

- **Settings stopped being a "page scroll", and that is correct rather than a defect.**
  `ScrollEdgeObserver` discovers a page's scroll view geometrically - a scroll view pinned to the destination's *own* top edge, whose content therefore passes under the bar - and its header is explicit that a page whose top is a static strip (it names Console, Tools and Docs) "has nothing sliding under the bar, and correctly gets no edge".
  The new toolbar is exactly such a strip, so Settings joined that family and the bar no longer elevates when it scrolls.
  `WindowChromeFusionSelfTest`'s A3 case had picked Settings precisely because it was tall *and* top-anchored, and it now uses Bootstrap - whose scroll view is pinned to `root.topAnchor` and whose stepper is reliably taller than a 600pt window with nothing fetched.
  The rule was not bent to keep the old page: the observer's own documented definition is what decided which side of it Settings now falls on.

- **Review #3's B9 regressed through the wide page's two columns, and only CI could see it.**
  B9 is "a detail pane does not stretch a card past its own content".
  A horizontal `NSStackView` holding two columns of unequal height has to decide how tall the short one is, and `alignment = .top` says only where it sits, not that it keeps its own height.
  On a GitHub runner the solver took the other option: the App Intents page's right-hand card resolved to **271pt against 134pt of content**, matching the left column exactly.
  It did not reproduce on this machine at any of five widths or across a five-step resize sequence, so the fix removes the choice instead of re-tuning an alignment that happened to work here - the two columns are a plain container with two complete constraint sets, exactly one active, where each column is pinned to the top and only *capped* at the bottom and the container hugs the taller through one low-priority zero height. No constraint says the columns are the same height, so none can be resolved into saying it.

  Two fixes were tried first, and both are recorded because both look right and neither works.
  A `.required` **stack** hugging priority - gotcha (12)'s correct API for a view with no intrinsic size - is not honoured by `NSStackView`: with it set the section column still measured 342pt against 203pt, and on an *unpressured* page it introduced a stretch that had not been there before.
  Making the card's own bottom pin an inequality moved the problem rather than fixing it, because a `HelmCard`'s body is pinned to all four of its edges and that body is itself a stack with the same weakness.

  Reproduced locally by injecting the equal-heights constraint the runner's solver had settled on, at `.defaultHigh`: without the fix that gives 273pt against 134pt, which is the runner's own number. With the fix it gives 134 against 134.
  `SettingsRedesignSelfTest` now checks the same property across its whole resize sequence, and that is deliberately stronger than `Audit3BugFixesSelfTest`'s single-width sweep: under the injection the new guard fails at 1500pt while Audit3's own fixture still passes on this machine, which is exactly the gap that let this reach CI.

- **A suite pressed the wrong switch, because it addressed toggles by index.**
  `SettingsSidebarNavigationSelfTest` and `DaylightDrillPageSlice6SelfTest` both read `debugToggles[0]`, which was Reconnect automatically and became Follow system appearance the moment the Appearance page grew a switch at the top.
  Both now reach every toggle by name. `debugToggles` survives only as a count.

- **"No setting became unreachable" is asserted against rows now, not cards.**
  The reach check still partitions the page's sections across the eight categories, and the detachment half was rewritten: detachment happens one level up (the whole page leaves the detail pane), so an unmounted card still has a superview and always did.
  What gotcha (15) is actually about is whether the window's constraint solve can reach it, so the check asks `window == nil` directly.

### Confirmed to catch a regression, not merely to pass

Each injection was made by copying the file aside and editing it, never `git stash` and never `git checkout -- <file>`.

| Injection | Fails |
|---|---|
| `syncDependentRows` returns early | `SettingsRedesignSelfTest`'s dependent-row case, on both the dimming and the inert half |
| `SettingsRow.isRowEnabled` sets `alphaValue` but skips `setEnabled` | the same case, on the "pressing a disabled switch wrote through" line alone |
| `select(_:)` appends without truncating the forward entries | the history case, on forward truncation |
| `buildSidebarSections` ignores its `filter` argument | the search case, on every one of the four searches |
| `resolvedTheme` returns the stored id without checking its mode | `SystemAppearanceFollowerSelfTest`'s miscast-pair case |
| the wide page's collapse adds a fresh width tie instead of toggling the held pair | the collapse case, on resizes 2, 4 and 6 - the page never returns to two columns |
| the two columns are tied to one height (what the runner's solver settled on) | the collapse case's B9 check, at 273pt against 134pt of content |

### Every fix was confirmed to catch its regression

Four injections, each made by copying the file aside and editing it (never
`git stash`, never `git checkout -- <file>` on a branch with no commits), then
restored and diffed back to byte-identical.

| Injection | Failed |
|---|---|
| `FSEventStreamStart` deleted | case 9, by name |
| `git add`/`git commit` widened from `-- home` to the whole repo | case 3, five checks including "the commit should contain exactly the home/ file" |
| the divergence guard removed and `push --force` substituted | case 4 (all seven checks) and case 10's source guard |
| `statusLinePath` reverted to `dropFirst(3)` | case 11, three checks |

### What was not verified

The live half. This machine's agent shell has neither Screen Recording nor Accessibility permission, so there is no screenshot of the captain's own running instance - the renders behind the layout claims above are `cacheDisplay` captures of a real `NSWindow`, read back as PNGs, which is this repository's documented substitute.
The system's own light/dark switch was not triggered: the follower's decision is asserted directly and its observer registration is asserted by construction, but "macOS switched at sunset and the app followed" is a captain-side check.

## Settings: the nav column had no edge, and its rows had no colour

`fm/grandline-settings-sidebar-differentiation-fix`, following PR #457.

The captain's report was that the sidebar and the content column had "literally nothing, no proper blocks at all which differentiate", against a reference that separates them with "a very minute color change".
Both halves of that were true and neither was a layout bug.

Settings mounts the shared `HelmPageSidebar` at its default `Surface.plain`, which paints no fill of its own.
Every other page that uses the component wants exactly that, so the column sat transparent on the page ground - and the content column is that same ground.
Two regions, one colour, no edge.

### The tone is derived, because the obvious blend cannot work here

The reference states the relationship in its own CSS: `--side: color-mix(in srgb, var(--panel) 55%, var(--bg))`, a tone between the panel and the page.
Spelled that way here it resolves to nothing at all.
`chromeBackgroundHex == backgroundHex` in several palettes - `HelmCard.borderAlpha`'s own comment names `gruvbox-light`, `tokyo-night-dark` and `tokyo-night-light`, and `helm-dark` matched the two deliberately when the terminal background was aligned to the chrome - so in those themes a card/ground blend *is* the ground, at any mix fraction.
A derivation that can reproduce the defect in four palettes is not a fix.

`HelmTheme.sidePanelFill` therefore derives from the page ground alone, stepping it toward whichever of black/white reads as "a surface above this one" for that theme's register - lighten on dark, darken on light, the direction `NSColor.hoverShifted(by:forMode:)` already picks for a hover shade.
The step is **bisected to the smallest fraction clearing `sidePanelSeparation` (1.08:1)** rather than fixed, the same shape and for the same reason as `HelmTheme.mutedAlpha(for:)`: a flat fraction against near-white paper and against a near-black ground do not land on the same perceptual step.

1.08 is not a new number.
Daylight's `card` over its `paper` measures 1.08:1 and Dusk's measures 1.12:1, and that pair is what already carries "cards float on a ground" in the two palettes this design system was specified against.
`HelmTheme.sidePanelEdge` closes the band with the same hairline tone and the same damping `HelmCard.applyCardSurface` uses, because the separation is a *minimum* and a palette landing on it needs the edge to carry the boundary.

The band is the page's own view, not `HelmPageSidebar.Surface.panel`.
That case exists and would have been one word, but it paints the nav *list* as a card, and the region the reference tones is the whole column - the search field and identity row above the list and the version footer below it included.

### The rows

`HelmPageSidebar.RowIndicator` gained `.tile(symbol:tint:)`, rendering through `IconTileView` - this app's one colour-tile component, already drawing exactly this on the Updates page's tool rows.
This is the same opt-in widening `Surface`, `CountStyle` and `.dot` already are, and the file's header records that shape deliberately; the other six callers construct no tiles and render byte-identically.
A `.dot` is an identity marker for a record the captain named; a `.tile` is a destination's own standing colour.

Eight pages share seven `HelmTint` cases, so hues repeat, and **where** they repeat is the whole of the design.
A distinct count is not the goal - a column you can scan is, and that only breaks when two rows the eye takes in together are one colour.
Both repeats are therefore placed across a group boundary with rows between them.
That is also why Terminal is `.neutral` rather than `.accent`: `.accent` and `.info` are the *same hue* in some palettes (Dusk resolves both to `182/207/290`, its accent being its own ANSI blue), and Terminal sits directly under Menu Bar.
Measured, not reasoned - the first mapping shipped `.accent` there and the suite reported six distinct tiles where seven were expected.

`.neutral` on Terminal is a deliberate exception to AGENTS.md's warning about washing it as a tinted surface.
That warning is about `.neutral` as the identity-*less* default, where the commonest chip on a page becomes its heaviest; here it is one row of eight drawing the reference's own dark slate, and `IconTileView` still corrects the glyph to the 3:1 icon floor.

### Two measurement traps, both of which read as real colour bugs

**A `bitmapImageRepForCachingDisplay` sample must be measured on the rep's own raw components, and `HelmContrast.ratio`'s `NSColor` overload converts to sRGB internally.**
AGENTS.md already says not to compare a sample via `usingColorSpace(.sRGB)`; what was new here is that the rule applies to a ratio between *two samples*, not only to an equality against an expected colour - the plausible-sounding argument that both operands take the identical transform is wrong.
Measured: against a token separation of exactly 1.0800 in every palette, the `NSColor` overload reported **1.0597 for Daylight and 1.1305 for Dusk** - the display profile deflating every light palette below the floor and inflating every dark one above it.
On the tuple overload, fed the rep's raw components, the same two measure 1.0753 and 1.0801.
So the check uses the tuple overload with a 0.01 allowance for the bitmap's 8-bit quantisation, and the perceptual 1.08 in true sRGB is asserted separately and exhaustively over all twenty-six palettes.

**`HelmContrast.mix(a, b, t)` weights its *first* argument by `t`.**
Written the intuitive way round, the bisection inverts and converges on the pure endpoint - a white band on Nord Polar, a black one on Nord Snow.
It built clean and `swift build` had nothing to say; `ThemeFamilyRenderSelfTest` is what caught it.

### One existing suite had to move its sample point

`ThemeFamilyRenderSelfTest` sampled the Settings page's bottom-*left* corner as page ground, which is now inside the band.
Moving it a gutter to the right put it **inside the theme grid**, where it read the *selected* theme card's accent wash - which failed on `one-dark` alone, because one-dark's own card is the one that lands at that corner when one-dark is the theme being rendered.
A point that is outside the cards for fifteen palettes out of sixteen is not a ground sample.
It now samples the bare strip above the toolbar, derived from the band's and the content stack's own frames, with both bounds asserted rather than assumed.

### Confirmed to catch a regression, not merely to pass

Each injection was made by copying the file aside and editing it, never `git stash` and never `git checkout -- <file>`.

| Injection | Fails |
|---|---|
| the band is painted `theme.backgroundHex` (the pre-fix appearance) | the painted-band case, on "the band sample is off `sidePanelFill`" and on "1.0000 apart - they read as one flat surface" |
| the band and the divider are never added to the page | the painted-band case's vacuity guard (band frame `0x0`) and every divider case |
| the rows revert to `.symbol` | the tile case, on all eight rows ("carries 0 tiles, wanted 1") |
| Terminal returns `.accent` again | the tile case, at five distinct tiles against six |
| Menu Bar joins Terminal on `.neutral` (six distinct, but adjacent) | the tile case, on the adjacency line alone - which is the assertion that encodes the requirement |

### What was not verified

The live half, as ever: no Screen Recording permission, so the renders behind every claim above are `cacheDisplay` captures of a real off-screen `NSWindow`, read back as PNGs.
The band was reviewed that way in Daylight and Dusk and measured in fifteen palettes; the captain's own running instance is his check.
The tiles render at `IconTileView`'s own wash, which is lighter than the reference's flat saturated squares - that is the shared component's contract and changing it would restyle the Updates page too, so it was left alone rather than forked.

## Settings: the page header spanned the window, its content did not

`fm/grandline-settings-alignment-regression-fix`, following PR #458.

The captain reported the Settings page's alignment as broken after #458, with
"a solid black horizontal band spanning the full width at the very top of the
window, above/around the toolbar".

### The black band is not painted by this app

Root-caused before anything was changed, per the "Verifying native UI bugs"
convention, and the reported mechanism did not survive it.

The whole shell was mounted off screen at the captain's own 1512x950, built
through main.swift's exact window path (`.fullSizeContentView`,
`WindowChromeFusion.apply`, `followHelmTheme()`), navigated to Settings and
rendered. Three things came out of it:

- **The window's top strip is the theme's own ground, not black.** Sampled at
  the rep's row 0 - which is an unflipped view's top edge - across the full
  width, it measured Ayu Dark's `0d1017` at every x. The strip is painted
  twice over, by the shell root and by `DaylightBarController`'s own view.
- **#458 changed nothing outside the nav column.** Reverting its five files to
  `fe07aec` and rendering the same page produced an image whose difference
  bounding box against the current one is `(0, 152, 514, 1900)` in rep pixels -
  x up to 257pt, which is the band and its hairline exactly. No pixel outside
  the column moved.
- **#458 introduced no window-size floor or cap** (gotcha (13), which is what
  put black bars down the sides of a full-screen window once before). Squeezed,
  the window bottoms out at 564x225 with Settings showing; grown, it took
  1512x982, 1512x1200, 2000x1400 and 1728x1117 unchanged. Identical numbers on
  both sides of #458.

Measured against the captain's screenshot, the app's content begins 15 image
pixels down, and the band above it is about 11pt at that screenshot's own scale
(fixed by the nav band's known 256pt width landing at x 338, so 1.32 px/pt).
The window itself is 1512x950 in the same image. The band is the region above
the window, not a region of it.

### What *was* wrong, and is in the captain's screenshot

The page toolbar - the breadcrumb on its left, "Saved on this Mac" on its
right - was pinned to `root.trailingAnchor`, so it spanned the whole page.
The content column below it is deliberately capped at
`Category.contentMaxWidth` (680pt, or 980 for the one wide page). At the
captain's window those two ended at **1488 and 936**: a 552pt overhang, with
the header's trailing item floating over empty ground a third of a window away
from everything it labels. The captain's own reference puts the two on one
right edge, which is also what System Settings itself does.

The fix gives the toolbar the same three-part shape `pageContainer` already
uses a few lines above it, so the two edges cannot drift: a required `<=`
against the clip view, a required width cap that moves with the category, and a
`contentTie` (499) equality that takes up the slack. Gotcha (13) does not apply -
both required constraints are maxima, which can never be a window-width floor,
and the only equality sits below `NSLayoutPriorityWindowSizeStayPut`.

Measured against the **clip** view rather than `root` (gotcha (4)): with "Show
scroll bars: Always" a non-overlay scroller takes a real ~15pt bite out of the
clip without narrowing `scroll`, and the column is laid out inside that
narrower width. At a window too narrow for the cap to bind, pinning the header
to `root` would leave it exactly that track's width past the column.

### A third measurement trap for a pixel probe

`NSBitmapImageRep.colorAt(x:y:)` hands back the rep's own raw components in an
`NSColor` that is **tagged `Generic RGB` whatever the rep's real space is** -
"Color LCD" here, for a view inside a real window. So AGENTS.md's existing rule
(compare in `rep.colorSpace`, convert the *expected* colour) has a second half:
do not convert the *sample*, because its numbers are already right and only its
label is wrong. Measured on the new shell guard: the same ground pixel read
`(0.055, 0.063, 0.086)` raw and `(0.067, 0.078, 0.110)` after
`usingColorSpace(rep.colorSpace)`, against an expected `(0.053, 0.062, 0.088)` -
a clean pass turned into a 0.022 miss that reads exactly like the unpainted
layer the guard exists to catch.

### Confirmed to catch a regression, not merely to pass

- `SettingsSidebarNavigationSelfTest.checkTheHeaderEndsWhereItsColumnEnds`
  drives every category at 1512 and at 900 and compares both the header's and
  the column's real resolved edges. Restoring the old `root.trailingAnchor`
  pin failed it on **all eight categories** at the wide window, each naming its
  own gap (552.0pt for the seven ordinary pages, 252.0 for the wide one). It
  asserts its own discriminating power first: at the wide window it fails
  loudly unless the column is genuinely capped at least 100pt inside the page's
  gutter, so a future `contentMaxWidth` that grew past the window could not
  make the comparison vacuous.
- `AppShellBodyWidthSelfTest.theWindowsTopStripIsPaintedByTheTheme` samples the
  window's own top edge in a dark and a light palette. It guards the symptom
  that was reported rather than a defect that was found - nothing asserted this
  surface before, and `.fullSizeContentView` makes the shell root what the
  title-bar region shows. Because the strip is painted twice, deleting either
  paint alone leaves it green; painting `DaylightBarController`'s view
  `NSColor.black` reproduced the report and failed it by name.

### What was not verified

The captain's live window was not reproduced - this agent has no Screen
Recording or Accessibility permission, so the black band could only be
tested against a real off-screen render and against the screenshot's own
geometry, both of which say it is not the app. If it recurs on the captain's
machine with the window's own top strip demonstrably inside the capture, the
new shell guard is where to start.

- **The "black band at the top of the Settings page" was never a Settings defect, and two rounds of this page's own history were spent on it.** `fm/grandline-settings-sidebar-differentiation-fix` (#458) and `fm/grandline-settings-alignment-regression-fix` (#461) each reported it fixed; both had actually fixed something else real on this page and left the band alone. It is the 33pt menu-bar strip macOS reserves above *any* full-screen window on the captain's Mac, black because his menu bar auto-hides - reproduced on a stock 40-line AppKit app. The root cause, the control experiment and the fix (`FullScreenMenuBarFill`) are in [`24-window-and-layout.md`](24-window-and-layout.md); the lesson for this page is the method, not the mechanism: **both rounds looked for it in an off-screen synthetic render, which structurally cannot reproduce anything in the title-bar- or menu-bar-adjacent region.** Enumerate the real window list and capture individual windows instead.

## Bootstrap commits and pushes dotfile edits by itself (`fm/grandline-bootstrap-dotfiles-autocommit`)

Bootstrap's "Uncommitted changes" banner had always detected this correctly and
only ever flagged it.
The captain hit it repeatedly in one session with herdr theme changes and asked
for the card to handle it instead of telling him about it.

### Why a herdr theme change dirties a tracked file

`home.nix` declares several dotfiles as
`home.file.<path>.source = mkOutOfStoreSymlink "${dotfiles}/home/<path>"`.
That is not a copy.
`~/.config/herdr/config.toml` *is* `<dotfiles>/home/.config/herdr/config.toml`,
reached through a symlink chain, so anything that writes it writes the
`manjesh-config` checkout in place.
Two things do: herdr's own theme picker, and this app's `HerdrThemeSync`, which
rewrites `[theme.custom]` on every Helm theme change.
`DotfilesAutoSync.start()` is wired in `main.swift` immediately beside
`HerdrThemeSync.start()` for that reason - one of the writers it watches for is
the line above it.

### The shape is the fifth copy of one, not a new one

`ShiftGitSync`, `DocsRunbookGitSync`, `StickyBoardGitSync` and
`CredentialVaultGitSync` already do debounced-commit-and-push against a clone of
`manjesh-config`.
`DotfilesAutoSync` follows `CredentialVaultGitSync` closely: the same status
enum shape, the same `observeStatus` contract, the same GL-28 lock over the
status, the same `ConfigRepoPrivacy` gate before any push, the same
`Subprocess.git` runner, the same bounded git calls.

Three things are genuinely different, and each is why it is a separate class
rather than another subpath on `ShiftGitSync`.

- **The working tree is the captain's own checkout.**
  Every sibling syncs `~/Library/Application Support/GrandLine/shift-repo`, a
  clone this app created.
  This one operates on `~/.dotfiles`, which `bootstrap.sh` created and which
  home-manager symlinks live into the home directory.
  So it never clones, never resets, never checks out a branch, never
  force-pushes, and does nothing at all when there is no checkout there.
  It gets its own serial queue because it is a *different* repository - the
  shared-queue rule exists to stop two queues racing on one `.git/index.lock`,
  which does not apply across two working trees.
- **Nothing in this app calls `markDirty()`.**
  Every sibling is told about a write by the store that just performed it.
  These writes come from outside the app, so the trigger is a real recursive
  FSEvents watch on `<repo>/home`.
  `DispatchSource.makeFileSystemObjectSource` - the shape `SRELeadBridge` uses -
  watches one directory and does not recurse, and the file that started this is
  three levels down, so that shape genuinely did not fit.
- **The scope is a hard boundary.**
  See the next section.

### The scope boundary, and why it is a property of the command

`manjesh-config` also holds `automatic-vault-details-backup/`,
`grand-line-vault-backup/`, `export-backup/` and `GrandLineDocs/`.
Several of those are written by the sibling sync classes above, and a couple are
backup targets that can legitimately be half-written at any instant.
Sweeping one of those into an automatic commit is the failure this must not
have.

Every git write is therefore pathspec-limited to `home`, **including the commit
itself**: `git commit -m ... -- home` builds the commit from those paths alone
and ignores anything else that happens to be staged.
That makes the boundary a property of the command rather than of the caller's
discipline - a future edit that forgets to scope a `git add` still cannot
publish a backup folder, because the commit would not pick it up.

`DotfilesSource.repoState` still reports the whole repository's dirty state
undifferentiated, which is right - the captain wants to see those folders.
What changed is that only one of the two groups is handled for him, so
`BootstrapController.splitDirtyFiles` splits the banner's file list in two and
says which is which.

### Divergence is refused, never resolved

`syncNow()` fetches first, then asks the same two ancestor questions
`ShiftGitSync.pullNow` asks.

1. Neither ref an ancestor of the other - real divergence. Stop. Nothing is
   committed, nothing is pushed, the captain's uncommitted edit is left exactly
   where it was, and the banner says to resolve it by hand.
2. Strictly behind - fast-forward with `merge --ff-only` before committing.
   Git refuses that outright when an incoming change would overwrite the very
   file that is locally modified, which is the real-conflict case, and that
   refusal is reported rather than forced past.
3. Otherwise commit `home/` and push.

There is no force-push path in the file, and case 10 of the suite is a source
guard that fails the run if `--force`, `--force-with-lease`, `reset`, `checkout`,
`clean`, `rebase` or `clone` ever appears as a git verb in it.
This mirrors `syncFork`/`syncManual`'s own "refuse rather than overwrite real
diverged work" rule in `GitHubSyncData.swift`.

### The captain's own commits are not published for him

A bare "is HEAD ahead of origin" test would also be true of his own unpushed
work in that repository, and pushing that on his behalf is not what he asked
for.
`ownUnpushedCommitCount()` therefore counts only commits carrying
`DotfilesAutoSync.commitMessagePrefix`.
That is what makes the message prefix load-bearing rather than cosmetic, and it
is also how a push that failed while offline recovers on the next pass - the
in-memory "we have something to push" flag every sibling keeps does not survive
a relaunch, so this reads it back out of git instead.

### The debounce

A theme picker rewrites its config file more than once per selection, and
browsing a theme list rewrites it once per arrow key.
The timer is restarted on every event, so the commit only runs once the tree has
been quiet for `debounceInterval` (5s in production).
Case 2 of the suite fires three writes 80ms apart against a 0.6s debounce and
asserts exactly one commit results - and asserts first that nothing is committed
while the writes are still arriving, so a broken debounce fails rather than
passing vacuously.

### GL-13, and the one place this deliberately does not follow it

`ShiftGitSync`'s pull timer pauses while the app has been backgrounded.
The 10-minute safety-net pass here does not, and the reason is that the edits it
exists to catch are made *in another application* - herdr's theme picker, an
editor.
"The captain is not looking at Grand Line" is precisely when this feature has
work to do, so gating it would make the common case the broken one.
The cost is one local `git status` every ten minutes, which reaches the network
only when it finds something to sync.

### What the suite proves

`FM_RUN_DOTFILES_AUTO_SYNC_TESTS`, pure logic, so it guards the blocking CI job.
Every case runs against a real disposable local repository pair - a bare remote
plus one or two working clones - never the captain's own checkout.

1. A live dotfile edit is committed and pushed, and the remote holds the new
   content.
2. Three rapid edits collapse into one commit.
3. A dirty file in every one of `DotfilesAutoSync.neverAutoCommitted` stays
   uncommitted while the `home/` edit is published. The fixture asserts those
   folders really were dirty first, so the check cannot pass vacuously.
4. A genuinely diverged remote is refused: the local branch does not move, the
   remote stays exactly where the other machine left it, the captain's
   uncommitted edit survives, no push is attempted at all, and no git invocation
   carries a force flag.
5. A clean fast-forward is applied and then pushed.
6. A fast-forward that would clobber a live local edit is refused, and that edit
   is byte-identical afterwards.
7. The captain's own unpushed commit on a clean tree is not published.
8. `.off` and `.noRepo` both do nothing and both say so (GL-14).
9. **The real FSEvents wiring.** A real write three levels down under `home/`
   reaches a real commit and push with nothing else prompting it. Deleting the
   watcher is what this case catches; every other case drives `syncNow()` or
   `fileSystemChanged()` directly and would stay green.
10. The source guard above.
11. The banner's scope split parses every `git status --short` shape, including
    the trimmed first line below.

Git identity is set per-repository by the suite's own `makeClone` rather than
inherited from the machine's global config: production `git commit` carries no
`-c user.email`, so a runner with no global identity would otherwise fail every
case for a reason unrelated to the code under test.

### A real bug this turned up: `SubprocessResult.stdout` is trimmed

`BootstrapController.splitDirtyFiles` classifies each `git status --short` line
by its path, and the format's own "XY <path>" shape invites a `dropFirst(3)`.
That is wrong here.
`SubprocessResult.stdout` is trimmed (its own doc comment says so), so the very
first line of a status whose field is ` M` - an unstaged modification, the
commonest case there is - arrives with its leading space already gone, and a
fixed-offset drop eats the first character of the path.

Measured in this task's own first suite run: the first entry of a four-folder
status came back as `randLineDocs/seed.txt`.
A `home/` file landing on that line would have been classified as
"outside `home/`, flagged only" in the banner, which is the one classification
the whole card exists to get right.

`statusLinePath` splits on the first whitespace run after the status field
instead, which is correct for `M path`, ` M path`, `?? path`, `MM path` and
`R  old -> new` (classified by its destination), and strips the quotes git adds
around a path containing a space.
Case 11 pins all of those, and the suite's own `dirtyPaths` fixture helper now
calls the production parser rather than keeping a second `dropFirst(3)` of its
own - a fixture that mis-parses the same way is how case 3 could have passed on
a technicality.

### The self-test redirect is the highest-stakes entry in that block

`main.swift`'s `#if FM_SELFTESTS` block now sets `FM_DOTFILES_AUTOSYNC_PATH` to
a scratch path.
Every other entry in that block protects a store *this app created*.
This one protects the captain's real `~/.dotfiles`, and the class's whole job is
to `git commit` and `git push` it, so a suite that reached the production
singleton unprotected would publish whatever state that checkout was in.
The scratch path holds no `.git`, so an instance pointed at it reports
`.noRepo` and does nothing.

### What was not verified

The live card was not seen rendered on the captain's own display - this agent
has neither a mounted session for this suite nor a reason to launch a built copy
from a worktree (AGENTS.md's first standing rule).
The banner's text is asserted as a pure function of `(status, split)` via
`BootstrapController.autoSyncBannerText`, and its layout follows gotchas (10)
and (12) rather than being measured in a render.
Nothing here ran against the real `manjesh-config`.

## The Settings page's content column was left-pinned, not centred

`fm/grand-line-settings-page-centering-fix`.
The captain reported this three times, in the same words each time: every
settings page renders "left-aligned" and "touching the sidebar", with a large
empty gap down the right side only.
Two earlier rounds treated it as a sizing bug and changed the cap.
It was never a sizing bug.

### The mechanism

`SettingsController.loadView` positioned the content column with a **required**
`pageContainer.leading == content.leading + pageGutter`, plus a required width
cap and a `contentTie` (499) tie that took up whatever slack was left.
Every one of those is individually defensible, and the block's own comment
correctly cited gotcha (3)'s warning against tying a capped column to the
window with a required `==` width.
But a required *leading* pin is deliberate left-alignment with a ceiling: once
the cap binds, the column has nowhere to go, so every additional point of window
width becomes empty space on the right and only on the right.

Measured on a real composited probe window at 1400pt, before the fix:

    LayoutReportingStack x=256.0 w=680.0 rightGap=464.0

24pt of margin on the left against 464pt on the right.

Gotcha (3) already prescribes the right shape for exactly this case - "position
with `leadingAnchor >=` / `trailingAnchor <=` / `centerXAnchor ==` instead of a
width tie" - and `HostEditorController` had been the worked example of a
capped-and-centred column in this codebase the whole time.

### The fix

A required `centerX ==`, the leading and trailing pins demoted to `>=` / `<=`
so a `pageGutter` minimum survives at narrow widths, the required width cap
untouched, and the grow tie restated as a **width** rather than as a trailing
pin - because with a centring tie in play, a trailing pin is a statement about
position as well as about size.
Gotcha (13) is unaffected: the only required constraints are two maxima and a
centring tie, none of which can be a window-width floor, and the one equality
that could widen the column still sits below `NSLayoutPriorityWindowSizeStayPut`.

The toolbar had the identical left-pin shape and got the identical treatment,
so the page header and the column it heads cannot drift apart.

### The part the fix brief did not anticipate: the scroll area starts under the sidebar

Centring on the clip view alone was still visibly wrong, by half of a 25pt
overlap nobody had written down.
`scroll.leading` is `sidebarColumn.trailing`, but `sidebarPanel.trailing` is
`sidebarColumn.trailing + pageGutter` and `sidebarEdge` adds a 1pt rule on top
of that - so the first `pageGutter + 1` points of the scroll area are painted
over by the sidebar.
Centring on the clip view therefore lands the column half that overlap left of
the centre the captain can actually see: 219pt of visible margin on the left
against 244pt on the right, at 1400pt.

`visibleCentreNudge` is `(pageGutter + 1) / 2`, derived from the two
constraints that create the overlap rather than written as a number, and both
the column and the toolbar carry it.
It is correct at every width rather than only where the cap binds: below the
cap it costs the column `2 * nudge` of width, which is exactly what makes the
two visible gutters equal instead of the two clip-view gutters.

### Verified

Not by `screencapture`: Screen Recording is **not** granted to the agent shell
on this machine (both `-l <windowID>` and a full-screen capture fail with
"could not create image from display"), which contradicts AGENTS.md's own note
and is worth knowing before planning a round of visual work.
Instead, a temporary `FM_DEBUG_OPEN_DESTINATION` probe in `main.swift` drove
`build-probe-app.sh`'s separately-identified copy to a named settings category
at a named window width, then dumped live frames and rendered the **real,
composited, on-screen** window's own content view to a PNG the agent read back.
The instrumentation was reverted before committing.

Visible left / right margins after the fix, measured from the frames and
confirmed by pixel-scanning the renders for the sidebar's visible edge:

| Page | Window | Left | Right |
|---|---|---|---|
| Appearance | 1400 | 231.5 | 231.5 |
| Menu Bar | 1400 | 231.5 | 231.5 |
| Appearance | 1000 | 31.5 | 31.5 |
| Menu Bar | 1512 | 287.5 | 287.5 |
| App Intents (wide, 980 cap) | 1512 | 137.5 | 137.5 |

### What was not verified

The packaged `dist/Grand Line.app` was not launched, per AGENTS.md's first
standing rule; the probe is a debug build of the same sources with the same
layout code, and the defect is entirely inside the content view, so the
title-bar and menu-bar caveats on an off-screen render do not apply here.

### The centring assertion was written for a retina machine, and CI is 1x

The fix above was correct and the suite that guards it was not, which CI caught
on PR #480: `checkTheColumnIsCentredInTheVisibleSpace` passed 4/4 locally and
failed **every** page at **every** width on both windowed CI legs, always by
exactly 1.0pt - `288.0pt of visible margin on the left against 287.0pt on the
right`.

Nothing was wrong with the centring. The visible region beside the sidebar is
an odd number of points wide at every even window width (the sidebar's visible
edge lands on an odd coordinate, at `sidebarColumn.trailing + pageGutter + 1`,
and the column's cap is even), so the exact centre is a half point.
Auto Layout aligns a frame to the **backing store**, so that half point is
representable on a 2x Mac and is not on CI's 1x runner.
Shifting the column by `d` grows one margin by `d` and shrinks the other by
`d`, so the two differ by `2d`, and `d` is at most half a device pixel - 0.5pt
at 2x, 1.0pt at 1x.
The assertion's hard-coded `0.5` tolerance was silently a retina assumption.

Measured three ways rather than reasoned:

| Where | Window | Left / right |
|---|---|---|
| local, 2x | 1512 | 287.5 / 287.5 |
| local, 2x | 1512.5 | 288.0 / 287.5 |
| CI, 1x | 1512 | 288.0 / 287.0 |

The middle row is the point: **a half-point window width reproduces a 1x
rounding defect on a 2x machine**, because it pushes the same ideal centre off
the retina grid. `1512.5` is now a permanent fixture width for exactly that
reason - without it the suite could only ever fail in CI.

The tolerance is `1.0 / window.backingScaleFactor` - one device pixel, as
tight as the hardware allows rather than a round number picked to make CI
pass. It cannot mask the defect the case exists for: the pre-fix left-pin put
the column one point *left* of the sidebar's visible edge with the entire
slack on the right, which trips the case's "one margin is gone entirely" guard
before the tolerance is consulted at all. Re-confirmed by re-running the same
injection after the tolerance change - 38 failures, all in this case.

## Updates: the Automic Vault `Error: SIGTERM` and the `sudo` that nobody answered

`fm/grandline-updates-cask-upgrade-sigterm-1792041534`.
Pressing Update on Automic Vault ended with `brew upgrade automic-vault/isotopes/automic-vault failed: Error: SIGTERM`.
That text is brew's own last words when `Subprocess` stops it at `UpdatesRunLimits.timeout` (300 s).
The unified log on the captain's machine explained why brew was still running.

- 10:03:28 the upgrade starts. The 4.19.0 dmg was already in brew's download cache from 11 Oct, so it was not a slow download.
- 10:06:08 launchd removes `com.automicvault.menubar-helper` and the Automic Vault menubar app exits on SIGTERM. That is the user-domain half of brew's `uninstall launchctl:` step.
- 10:06:09 brew runs `sudo` for the system-domain half. `pam_tid` (Touch ID for sudo, on through nix-darwin since July) finds no terminal and raises a SecurityAgent dialog.
- 10:08:28 Grand Line stops brew at the 300 s limit.
- 10:19:42 the dialog is answered, eleven minutes after brew was gone.

Why `uninstall launchctl:` ran at all, when today's cask no longer has it: the installed cask file under `Caskroom/automic-vault/.metadata/4.18.0/.../Casks/automic-vault.json` is `{}`, so Homebrew 6.0.22 rebuilds the old cask from `INSTALL_RECEIPT.json`, whose `uninstall_artifacts` still say `launchctl: com.automicvault.menubar-helper, quit: com.automicvault` from the 3.2.0 install in August.
`uninstall_launchctl` always does a second pass with `sudo` (`Homebrew::Services::System.launchctl_find_service(service, sudo: true)`), in 6.0.1 as well as 6.0.22.

What changed:

- **A timeout reads as one.** `UpdateFailureText` and `failedUpdate(...)` give every update path the same "Stopped after 5 minutes: <command> was still running" detail, with a log that says the update may be partly done (Homebrew does not roll back on SIGTERM, and here it had already quit the app and deleted its launch agent). `BrewCaskInstallation.firstErrorLine` never returns brew's `Error: SIGTERM` for a timed-out run.
- **A cask upgrade that will run `sudo` is not started in the background.** `BrewCaskSudo` reads the same three sources brew uses for the old version's uninstall (installed cask file, receipt, current definition) and recognises the directives Homebrew 6.0.22 runs with `sudo`. The row then reads "Needs Password" and offers **Run in Terminal**, which opens the exact command in a Console tab through `runInConsole` and re-checks when it exits.
- **The limit was not raised.** The evidence is a dialog nobody answered for thirteen minutes, and no limit fixes that.
- **No environment variables were added.** stdin is already `/dev/null` (`aBackgroundChildReadsEndOfFileFromStdin` measures it), and nothing in the child's environment stops `pam_tid` from asking. `HOMEBREW_NO_AUTO_UPDATE` was considered and left out, because nothing measured showed auto-update mattered here, and `ensureTapped`'s `brew tap` is what refreshes the tap for Check.

`FM_RUN_UPDATES_FAILURE_TESTS` covers the data side, including the real runner reproducing `Error: SIGTERM` from a `/bin/sh` child that traps TERM. `UpdatesActionVisibilitySelfTest.checkANeedsPasswordRowOffersTheTerminalNotUpdate` covers the row through the real completion path and a real `performClick`.

## Setup in the sidebar layout (modular-shell stage 7)

In the sidebar layout, Setup's four tabs share one row of summary cards (`SetupSummary`), Updates is one table of tools, Setup steps is a list with Details, Automation is one card of switches, and GitHub sync opens on a paused-push card over a forks table.
The floating bar's pages are unchanged, except GitHub sync's subtitle, which no longer says "all in sync" over checks that failed.
The account, the decisions and the measurements are in [`03-navigation-and-chrome.md`](03-navigation-and-chrome.md), under "The captain's second list from the sidebar layout".

## Dotfiles auto-sync ignores herdr's session snapshots (`fm/grandline-dotfiles-sync-ignore-sessions-1793082301`)

The captain's Setup card showed "Dotfiles auto-sync · Diverged" over a changed-files list that was almost all `home/.config/herdr/session-snapshots/session-*.json`, as ` D` and `??` lines, plus a modified `config.toml`.
`~/.config/herdr` is symlinked into the checkout as a whole directory, and herdr writes a new snapshot every session and prunes the oldest.
The real repository's reflog showed auto-sync committing that churn every 15-30 minutes ("2 files under home/" each time), and 48 snapshots were tracked.

### What changed

- `DotfilesAutoSync.ignoredRuntimePaths` is a built-in list, holding `home/.config/herdr/session-snapshots` today.
  Every pathspec-limited `status`, `add` and `commit` carries a `:(exclude)` for each entry, and so does `DotfilesSource.repoState`'s status, which is the card's list.
- Snapshots an earlier build committed are untracked once, in a commit with the usual prefix, and the files stay on disk.
  `git commit -- <path>` cannot express that, because a pathspec commit re-reads each path from the working tree and puts a still-present snapshot straight back (measured on a scratch repository).
  The commit is built in a temporary `GIT_INDEX_FILE` read from `HEAD`, so nothing the captain staged can ride along, and the real index is brought into line with `git rm --cached`.
- The FSEvents callback now reads its event paths, and a batch that touched only ignored paths does not flip the card to Local changes or queue a pass.
- `config.toml` beside the snapshots still syncs.

### Why the card said Diverged, and what still needs a human

The ignore did not cause the divergence and does not clear it.
In the real repository, auto-sync committed `dd622f2` (a real `config.toml` change) at 21:30:53, the same second the app's Code snippets sync pushed `eac680c` from its own clone.
The push was rejected, and every pass since sees a local commit of ours and new commits on origin, which this class refuses to resolve by design.
Ignoring the churn makes such a race much rarer, because auto-sync now commits only on real config edits, but the current state needs `git -C ~/.dotfiles pull --rebase --autostash` once.
The origin commits touch only Code snippets and backups, so the rebase is clean.
The next pass then untracks the 48 snapshots and pushes.

### Considered and left out

- Other herdr files tracked in the same directory: `release-notes.json`, `.plugins.lock` and `herdr.sock.agent`.
  None was dirty in the captain's repository, so none was added.
- Adding the path to `manjesh-config`'s own `.gitignore`, which already lists herdr's `*.log`, `*.sock` and `session.json`.
  That is a change to the dotfiles repository rather than to this app, and auto-sync never writes outside `home/`.
- Rebasing auto-sync's own unpushed commits automatically when origin's new commits touch nothing under `home/`.
  That would clear this kind of Diverged without a human, but it reverses the "refused, never resolved" rule in `DotfilesAutoSync.swift`'s header, so it is a captain decision.

### Verified

`FM_RUN_DOTFILES_AUTO_SYNC_TESTS` cases 16-19 cover the exclusion, the one-time untracking, the card's list and the watcher filter, and case 10 now guards that every `git rm` carries `--cached`.
Each was confirmed to fail with its piece of the fix removed (the exclude pathspecs, the untracking call, the real-index update, the event filter).
A tour render against a scratch repository shaped like the screenshot showed the list down to the one `config.toml` line.
A second machine that fast-forwards over the untracking commit will have those tracked snapshot files removed from its disk, as git does for any file a pulled commit deletes. That was not tested on a real second machine.

## GitHub sync merges a diverged fork, and every Setup count agrees with its list (`fm/grandline-github-sync-counts-1793598867`)

The captain could not sync a fork with any difference from upstream, and Setup's GitHub sync card read "3 behind" above a list with seven forks up to date and one diverged.

### Why a diverged fork could not be synced

- Sync is `gh repo sync` (or a fast-forward from the scratch clone for a manual upstream), and both refuse a fork with commits of its own, by design.
- `showsSyncButton` was false for `.diverged`, so the row, its ⋯ menu, the inspector and Sync all offered nothing.
- A refusal set a placeholder `.diverged(0, 0)` and the re-check then replaced the refusal's reason with a bare "Diverged".
- A fork with its own commits and nothing new upstream was also classified `.diverged`, an alarm with nothing to pull.

### What the row offers now

- `.behind`: Sync, a fast-forward, confirmed first.
- `.diverged` with upstream ahead: Merge upstream, confirmed first, one fork at a time.
  A real fork uses GitHub's `merge-upstream` endpoint, which merges server-side and answers 409 without changing anything on a conflict.
  A manual-upstream repo merges with `--no-ff` in its scratch clone, checks the fork's tip is an ancestor of the result, and pushes without force.
  A conflict aborts the merge and pushes nothing.
- `.ahead`: nothing, because there is nothing to pull.
- Every failed action keeps a reason and a next step on the row, in the inspector and in a notice, and the fork is re-checked.
- "Sync all" and the scheduled fork sync stay fast-forward only. Neither can reach `mergeUpstream`.
- Every owner, repo name and branch passes `GitHubSyncInput` before it reaches an argv.

### Why the card read "3 behind"

- The card counted `showsSyncButton`, so a diverged fork was not counted at all.
- The page published only while it was on screen, as one snapshot stamped `Date()`, so a check or sync that finished behind another page never reached the card, and an older poll's count stood.
- The scheduled fork sync published nothing.

Each fork now keeps its newest reading in the poller (`ForkReading`), whoever took it, and the page adopts newer readings into its rows.
`SignalCounts.forksToSync` is every fork upstream is ahead of, and `SetupSummary.ForksFigure` is the one figure Setup's card and Home's card state: "N behind", "N diverged", "N to sync", "Couldn't check", "x / y read" or "In sync".

### The rest of the count audit

Setup steps became one per-step reading (`SetupStepsReading`), and the drift count Home and the bell read is derived from it.
The Updates page publishes behind another page, stamped with when its rows were really read.
Tool counts say "updates" only when every tool counted has one.
The scheduled tool check, tool install and drift check publish what they learned, through the shared check cache.
Smaller fixes: Home's Vault card, an unreadable `hosts.json`, a failed PR scan, the menu-bar overdue count at midnight, and "Tools installed" captioned as what it is.
`HelmMetricCard` steps a word figure down to 14pt before truncating it, because "1 diverged" did not fit a card at 1100pt.

### Verified

`FM_RUN_GITHUB_SYNC_MERGE_TESTS` runs the scratch-clone merge against real local repositories (clean, conflicting, and a fork that moved mid-merge) and drives the page's confirm, merge, refusal and Sync all paths through injected actions.
`FM_RUN_COUNT_AGREEMENT_TESTS` covers the audit fixes.
Each was confirmed to fail by name with its fix removed.
The live `gh api merge-upstream` call was not run against a real fork: no real repository was touched, and the 200 / 409 / 422 handling is asserted from the documented responses.

## The Drift check's dotfiles row (`fm/grandline-drift-check-dotfiles-1793872036`)

The captain's Drift check card showed "Dotfiles & machine config - Drifted - 1 file changed: ome/.config/herdr/config.toml · 31 commits behind origin", with a "Create link" button.
Every part of that row was wrong in a different way.

### What was wrong

- **"ome/".** The row cut each `git status --short` line with `dropFirst(3)`.
  `SubprocessResult.stdout` is trimmed, so the first ` M <path>` line arrives as `M <path>` and the drop ate the path's first letter.
  `BootstrapController.statusLinePath` already existed for exactly this, and the row was the one caller not using it.
- **"Create link".** It ran `git pull --ff-only && ./rebuild.sh`.
  A changed file is not a missing link.
  The pull refuses on a diverged checkout, so nothing happened beyond a Console error, and the file stayed changed either way.
  It could not overwrite the local change: git refuses when an incoming commit touches a modified file, and herdr's config is an out-of-store symlink that rebuild.sh does not rewrite.
- **"31 commits behind origin".** The number was right, and it was not drift.
  All 31 were this app's own Tasks, snippets, vault and daily-backup syncs, pushed from the app's own clone into `GrandLineDocs/` and the backup folders.
  The checkout was really diverged: one auto-sync commit of the herdr theme, whose push lost a same-second race with the Snippets sync on 2026-10-26.
  From then on every auto-sync pass stopped as `.diverged`, which is why `HerdrThemeSync`'s later `[theme.custom]` rewrites stayed uncommitted.

### What it does now

- The detail names the whole path, through `statusLinePath`, and says "diverged: 1 ahead, 31 behind" when both sides moved.
- `DotfilesRepoState` reads `commitsAheadOfOrigin` and `behindOriginPaths` (`git diff --name-only -z HEAD...origin/<branch>`).
- Being behind counts as drift only when a pull would change something outside the app's own data folders (`DotfilesRepoState.isBehindOnMachineConfig`, using `DotfilesAutoSync.neverAutoCommitted` and `ignoredRuntimePaths`).
  Unknown paths still count, as before.
  `SetupStepChecks.dotfilesDone` reads it, so the stepper, Automation, the drift schedule and the bell agree.
- The row's button comes from `DotfilesDrift.remedy`, and every option is an action the page already had:
  - "Sync now" for changes under `home/` while auto-sync is on and not stuck.
  - "Run rebuild.sh" for a clean checkout that is behind on machine config.
  - "Review" otherwise. It opens and scrolls to the Dotfiles step, whose auto-sync banner says what is wrong.

The captain picked both behaviours (cause-routed action, and behind-origin counted only for machine config) through Firstmate.

### Not done here

- Auto-sync still cannot recover from a push race with the app's own sibling syncs. It stops at `.diverged` until someone runs `git pull --rebase` by hand. Changing how it merges was out of scope.
- The Dotfiles step's own action button ("Sync Now" / "Run rebuild.sh") does not use `DotfilesDrift.remedy` yet, so it still offers Sync Now on a diverged checkout.

### Verified

`FM_RUN_DOTFILES_DRIFT_ROW_TESTS` builds the real drift row headless and reads its painted detail and its button's title and action.
It also runs `repoState` against a real diverged repository in the captain's shape.
Five injections each failed by name: `dropFirst(3)` restored, "Create link" restored, any-behind-is-drift restored, the ahead count removed, and Review only scrolling.
The before and after renders came from the tour lab's new `renderdrift` verb against a fixture checkout.

## Updates and GitHub Sync scroll over their tables (`fm/grandline-updates-page-scroll-trap-1793962002`)

The captain reported that Setup > Updates would not scroll with the pointer over the Tools card.
It scrolled over the margins either side of the card and stopped as soon as the pointer crossed into it.

### What was wrong

The Tools card is a `HelmDataTable` with `sizesToFitRows`, so the card grows to every row and the page does the scrolling.
The table still sits in its own `NSScrollView`, nested inside the page's.
AppKit has no scroll chaining between nested scroll views.
A wheel or trackpad event goes to the innermost scroll view under the pointer, and a plain `NSScrollView` keeps it even when it has nothing to scroll.
GitHub Sync's forks card is the same table shape, so that tab had the same trap.
Setup steps and Automation build their rows from `ToolRowLayout` with no nested scroll view, and scroll normally.

Home's Needs Attention list had already solved this for itself with a private `NeedsAttentionListScrollView`.

### What it does now

That class is now the shared `HelmNestedScrollView`.
It hands a wheel event to the next responder (the page) while its document fits vertically, and keeps it while rows are below the fold.
`HelmDataTable` and the Needs Attention list both use it.
This also covers every other fitted `HelmDataTable` sitting in a scrolling page, such as the Tasks page's tables, Log Analyzer, Vault and the health card.
No layout changed.

### Verified

`FM_RUN_HELM_DATA_TABLE_WHEEL_TESTS` loads the real Updates and GitHub Sync pages and delivers a `CGEvent`-built wheel event to the view hit-tested under the pointer.
It records which `NSScrollView` runs `scrollWheel(with:)` by exchanging that method for the duration of each case.
Over the margin the page receives it, which is the control.
Over the rows the page must receive it and the table's own scroll view must not.
A third case checks a clipped table still keeps its own wheel.

Two things were measured while writing it.
A synthetic wheel event never moves an off-screen window's scroll view, even over the margin, so no offset assertion could fail.
And neither `window.sendEvent` nor `NSApplication.sendEvent` delivered such an event to an off-screen window at all.
So the suite enters at the hit view, as `NSWindow` does, and builds no window, which puts it in CI's blocking headless lane.

Two injections each failed by name: a plain `NSScrollView` back in `HelmDataTable` (the captain's bug, on both pages), and a scroll view that always forwards (the clipped case).
The live scroll on a real trackpad is the captain's check: no composited window was launched from the worktree.

## Security > Power: keep running with the lid closed (`feature/lid-closed-keep-awake-toggle`)

### What it does

The Security page gained a Power card with one switch, "Keep running with the lid closed".
It drives `pmset -a disablesleep`, an undocumented macOS setting that stops the Mac sleeping at all, so the crew keep running in a closed laptop.
Turning it on runs `/usr/bin/pmset -a disablesleep 1` and turning it off runs the same with `0`.
Both are fixed literals in `LidClosedKeepAwake.swift`, run through `osascript` with `do shell script ... with administrator privileges`, so macOS's own authorization dialog asks for an administrator at the moment of the click.
Grand Line never sees or stores the password, installs no helper and edits no sudoers file.

### Decisions

There is no preference key.
The switch shows what `pmset -g` prints, re-read every time the Security page comes on screen and after every change.
`pmset -g` prints `SleepDisabled 1` under "System-wide power settings" when it is on, and a Mac that has never had it set prints no such line, which is off.
Output that is not recognisably `pmset -g`'s is unknown rather than off (GL-14), and the switch is then inert.

The switch never runs ahead of the system.
A click snaps it back to the real state while the prompt is up, and only the re-read decides what it shows next.
This matters more than it looks: an unprivileged `/usr/bin/pmset -a disablesleep 0` prints "must be run as root" and still exits 0 (measured on macOS 26.7), so an exit status alone is not evidence of a change.

The setting is left alone when Grand Line quits or crashes.
It is a system setting the captain chose, the reason to turn it on is often precisely that the app keeps running unattended, and a quit-time `osascript` prompt would block termination on a dialog.
The row says so when it is on, and the card's foot says it is a macOS setting rather than a Grand Line one.

`osascript` joined `ExternalToolGuard.protectedTools`, so no suite or tour can raise a real administrator prompt.

### Verified

`FM_RUN_LID_CLOSED_KEEP_AWAKE_TESTS` (headless) covers the fixed commands, the parser against this Mac's real `pmset -g` output, the cancel/failure classification and the state machine against a scripted `KeepAwakeSystem`.
It also reads this machine's real `pmset -g` once, read-only, so a format change in `pmset` fails by name.
Case 7 of `FM_RUN_SETTINGS_REDESIGN_TESTS` presses the real switch on a mounted page.
It was folded there rather than given its own window-backed suite, because the window-backed lane has a ceiling and that suite already mounts Settings.

Injections that each failed by name: setting the state optimistically before the re-read, dropping the refresh when the page is shown, removing `osascript` from the guard, and dropping the description re-wrap after a render.
The last one was found in an off-screen render, not from the code: "Waiting for approval" widens the control column and the description was clipped to its old line count (gotcha (22)).

Not verified: a real toggle with an approved administrator prompt, because an agent shell cannot answer that dialog.
Both AppleScripts were compiled with `osacompile` to confirm they parse.
Whether the setting survives a restart is disputed in public reports and was not tested here, which is the reason the switch re-reads rather than remembers.

### Renamed after review #5 (`fm/grand-line-bugfix-subprocess-terminal-misc`)

Review #5 pointed out that the row said "Keep running with the lid closed", while `pmset -a disablesleep 1` turns off every sleep, with the lid open or closed, on battery too.
The file header already said so and the row did not.
The row is now "Never sleep, even with the lid closed", its description says it turns off all sleep with the lid open or closed and on battery as well as on power, and the administrator prompt asks whether this Mac "is allowed to sleep at all".
Only text changed. The state machine and the two commands are untouched.
Case 1 of `FM_RUN_SETTINGS_REDESIGN_TESTS` asserts the new title and that the description says all three things, and fails against the old text.

## Security > Xcode: the Metal Toolchain switch (`fm/grand-line-metal-toolchain-settings-toggle`)

### What it does

The Security page gained an Xcode card under Power, with one switch, "Metal Toolchain".
Since Xcode 26 the Metal shader compiler is a separate component, and the release build (`swift build -c release`, run by `build_native_app.sh`) fails without it.
The captain's Mac was missing it, and nothing said so until a build broke.
Turning the switch on runs `xcodebuild -downloadComponent MetalToolchain`, the command Apple's "Downloading and installing additional Xcode components" page gives.
Turning it off runs `xcodebuild -deleteComponent metalToolchain`, which `xcodebuild -help` lists beside it and which is the command-line half of the Delete button in Xcode > Settings > Components.
All three argument lists are fixed literals in `MetalToolchain.swift`.
Neither direction runs as root or asks for a password.

### Decisions

It copies the lid switch's shape on purpose (`LidClosedKeepAwake.swift`): no preference key, the switch shows what `xcodebuild -showComponent metalToolchain -json` reports, re-read every time the page comes on screen and after every change, and the switch never runs ahead of the re-read.

A Mac that cannot have the component reads as unavailable ("Needs Xcode"), not as off.
That covers only the Command Line Tools selected (the `xcode-select` shim's "requires Xcode" error) and an Xcode before 26 (`invalid option`).
Anything else unreadable is unknown (GL-14).
The missing state is accepted as both `uninstalled` and `notInstalled`, because the second is how Xcode's own component enum spells it in `DVTFoundation` and it was not observable on a Mac that has the toolchain.

Removal asks first through `HelmConfirm`.
The lid switch has no confirm because macOS's administrator prompt is one, and nothing from macOS asks before `-deleteComponent`.
Turning it on never asks, since a download can be repeated.

Progress needed a streaming read, so `Subprocess.run`/`runAsync` gained an optional `onOutput` chunk observer rather than a second runner.
`xcodebuild` prints an `NSLog` line about its result bundle before every real error, so `SubprocessResult.failureSummary`'s "first stderr line" would always have been that line.
`failureReason` reads the `xcodebuild: error:` line instead, and turns the catalog-fetch failure into a plain "could not reach Apple's download server".

`ExternalToolGuard` now refuses every `xcodebuild` in a test process except `-showComponent` and `-version`, so no suite or tour can download or delete the real toolchain, while a suite can still check that this Mac's real output parses.

### Verified

`FM_RUN_METAL_TOOLCHAIN_TESTS` (headless) covers the fixed arguments, the parser against this Mac's real `-showComponent -json` output, the plain failure reasons, progress text across chunk boundaries and carriage returns, the state machine against a scripted system, and the guard.
It also reads this Mac's real status once, read-only.
Case 8 of `FM_RUN_SETTINGS_REDESIGN_TESTS` presses the real switch on a mounted page.
`FM_RUN_SUBPROCESS_TESTS` gained a case proving `onOutput` sees the first line while the child is still running.

Injections that each failed by name: setting the state optimistically before the re-read, dropping the removal confirm, and removing the guard's `xcodebuild` rule.

The card was rendered in the tour lab in Daylight and Dusk, reading the real "Installed now (build 27A266a)".

Not verified live: a real download from a missing state, and a real `-deleteComponent`.
Removing the captain's toolchain would break every Metal build on the Mac while it re-downloaded, including a parallel task's.
So the live "Downloading... (" line format is known only from the string in Xcode's own `Xcode3Core` binary, and the parser shows whatever is inside the parentheses, preferring a percentage.
Whether `-deleteComponent` needs privileges was not measured either, and a failure there surfaces as "Not removed - <xcodebuild's error>".

## Packaging: stamp the real SDK so the app keeps Liquid Glass (`fm/grand-line-sidebar-theme-regression`)

### What happened

After the captain moved to Xcode 27 and rebuilt the app, the sidebar turned warm brown in Dusk and beige in Daylight, and the toolbar lost its glass capsules.
No theme or sidebar code had changed.
The cause was the binary's `LC_BUILD_VERSION` load command.
The build installed on Nov 12 (`0.2.0-32-g57f53c8e`) said `minos 13.0, sdk 26.5`.
The build installed on Nov 15 (`0.2.0-42-g00d02cb3`) said `minos 13.0, sdk 13.0`.

AppKit decides between the macOS 26 look and the compatibility look from that `sdk` field.
With `sdk 13.0` the system sidebar is the old `NSVisualEffectView` sidebar material (material 7), which is tinted by the desktop picture.
With `sdk 26.0` or later it is an `NSContainerConcentricGlassEffectView`.

Swift 6.4 made the Swift Build engine SwiftPM's default, and that engine stamps the deployment target as the SDK version.
The legacy native engine stamped the real SDK.
A three-line package with `.macOS(.v13)` reproduces it: `swift build --build-system native` gives `sdk 27.0` and `--build-system swiftbuild` gives `sdk 13.0`.
#572 made the release build work under the new engine, which is why this only appeared after it.

### Decisions

`build_native_app.sh` passes `-Xlinker -platform_version -Xlinker macos -Xlinker <floor> -Xlinker <sdk>`, with the floor read from `Package.swift` and the SDK from `xcrun --show-sdk-version`.
Both engines honour it, and under the legacy engine the binary still has exactly one `LC_BUILD_VERSION`.
`--build-system native` was not used, because SwiftPM 6.4 already warns that it is deprecated.
After the build, the script fails if the binary's `sdk` is not the SDK the build used, so a future engine change cannot ship the old look silently.
`Scripts/build-probe-app.sh` passes the same flags, so a probe looks like the app it stands in for.

A plain `swift build` (the debug binary the suites and the tour lab run) is not changed.
Under Swift Build it still says `sdk 13.0` and mounts the compatibility sidebar.
The tour lab paints the sidebar on `HelmTheme.sidePanelFill` either way, so its renders are not affected by the material.

### Verified

A release build with the flags says `sdk 27.0` and `minos 13.0`, `Scripts/check-deployment-target.sh` passes, and the link prints no warnings.
The new check fails on the Nov 15 installed binary and on an unstamped debug binary, and passes on the stamped one.
Temporary, reverted instrumentation in the tour lab printed the real shell's sidebar ancestry in Dusk and Daylight.
The unstamped debug binary had `NSVisualEffectView(material 7)`, and the stamped one had `NSContainerConcentricGlassEffectView`.
The renders show the same split: the inset, rounded sidebar and capsule toolbar groups with the stamp, and the edge-to-edge sidebar and flat toolbar without it.

Not verified: the composited window on the captain's display, because an off-screen render cannot draw the desktop-tinted material.

## Dotfiles auto-commit is off by default (R5-SEC-03, `fm/grand-line-security-ui-fixes`)

S15 landed the secret scan and the `home/` pathspec, but left auto-commit on when the preference was unset.
So a new or restored machine pushed everything under `home/` to origin seconds after it appeared, with only `DotfilesSecretScan`'s pattern match between a dropped credential and GitHub.

- `AppSettings.dotfilesAutoCommitEnabled` is off when unset.
  There is deliberately no migration that writes `true` for existing installs, so a machine that relied on the old default reads as off after this change.
- The Setup page's Dotfiles step already carried the switch in its auto-sync banner.
  Its "off" wording now says what turning it on does, not only what is missing.
- The Health card no longer lists Dotfiles auto-sync while it is off.
  A switched-off service read as "Not run yet" forever, which would have been the common case now.
  `ServiceHealthRegistry.unregister` is new, and `DotfilesAutoSync` registers only when it is on.
- `DotfilesDriftRowSelfTest`'s "auto-sync healthy" case had been inheriting the old default.
  It now turns the switch on explicitly in its own suite domain.
- **Verified** by `DotfilesAutoSyncSelfTest` case 8b: putting back the old `nil ? true` getter fails it by name, and switching off removes the Health row.

## Setup as Sup-1: a full hero on all four sub-pages (Helm 7.2.0, `fm/grand-line-setup-sup1`)

The captain picked Sup-1 for Setup on the second page-redesign board (`data/grand-line-page-redesign-mockups-2/`).
In the sidebar layout, Updates, Setup steps, Automation and GitHub sync each opened with `SetupSummaryRow`, five boxed tiles on the card surface.
Each now opens with `SetupHeroRow` instead, and `SetupSummaryRow` is gone.

- The hero carries the kicker "Setup · This Mac", a verdict and a line that are the sub-page's own, the sub-page's actions as ghost pills, the same five figures as inset tiles, and an 86pt ring of the setup steps done.
- The figures are still `SetupSummaryFeed`'s cards, so the five tiles agree on every sub-page and with the sidebar's Setup badge.
  The feed now also hands out the steps reading (for the ring) and the config repo's last answer (for GitHub sync's verdict).
- The words are `SetupHeroWords`, which is pure and asserted headless by `SetupHeroSelfTest`.
  Each controller passes a closure that builds its words from the same readings plus its own facts: Updates' last check, Setup steps' failed steps and next undone step, Automation's switches, and the forks carrying commits of their own.
- Each pill mirrors one of the page's own controls (`SetupHeroRow.Action.mirroring`): it shows that control's title, enabled state and tooltip, and a press runs that control's own target and action.
  Updates has one pill, because Check for updates already is its refresh.
  The pages call `render()` wherever they change one of those controls.
- The gradient is the accent, amber while the sub-page's own subject needs attention, and red for a failed step, a diverged fork, every fork check failing or a paused push.
  It dims only while the sub-page's own reading has not been taken, because that is when its verdict cannot be stated.
  Another sub-page's unread figure is a dash on its tile with the reason as its tooltip.
  This reads the board's "an unread figure dims the hero" for the sub-page's own figure: dimming every tab until all five readings arrive would grey out a verdict that is already true.
- The tiles are the kit's new boxed hero style (`HelmKPIStrip` 1.3.0).
  A tinted tile keeps its signal on the gradient (`HelmHeroSurface.signalColor`), unlike the inline hero strip, because a boxed tile can be about another sub-page.
  `SetupHeroSelfTest` sweeps every theme in all three tones, plain and dimmed, for the captions and figures against the text floor and the quiet and signal figures against the large-text floor.
- The board drew `HelmModuleCard .heroSummary` as the build.
  It was not used: a module card is a canvas card with a click target, a header and Customize's strip, and `.heroSummary` has no pills or kicker.
  The hero is page code on the kit's pieces (`HelmHeroSurface`, the boxed strip, `HelmRingGauge`, `HelmButton.heroInk`), the way Tasks' band and Automic Vault's split card are.

### The width trap

The first render at 1100pt cut the body to one line ("on this Ma...").
The hero's height hug (`height == 0`) sat at `.defaultLow`, the same priority as the labels' horizontal compression, so Auto Layout narrowed the words to save a line.
Two changes fix it: the hug is at `.fittingSizeCompression`, and in the stacked layouts the words column is tied to the room beside the ring at `HelmDaylightPriority.contentTie`.
`SidebarRedesignsSelfTest.checkTheSetupHeroWidths` fails on the original shape by name (five cases at 1512 and 1100), and passes on the fix.

### Two CI findings

- `ReviewUIUXSelfTest`'s U7/X4 guard failed: the ring's VoiceOver label spelled its own "setup steps done". It reads `SetupPipelineProgress.summary` now, the module's one progress sentence.
- `SidebarRedesignsSelfTest`'s follow-up hover check failed on window-backed shard 1, while main passed it. `HelmDataTable.setRows` dropped the hovered row, and Tasks' store reloads in the background, so on the slower runner a re-render landed between the synthetic hover and the check. The same thing happens to a real pointer resting on a row. The table (1.0.1) now keeps the pointer's last position and finds the row under it again after `setRows`. The suite re-renders after the hover and checks the ⋯ is still there, and that check fails by name on the old table.

### Verified

- `FM_RUN_SETUP_HERO_TESTS` (new, headless) and `FM_RUN_SIDEBAR_REDESIGNS_TESTS` (window-backed, extended rather than adding a window-backed suite) pass.
- Replacing Updates' mirrored pill with a pill that runs nothing fails "the Check for updates pill did not start the sweep it mirrors".
- `FM_RUN_HELM_KIT_VERSION_TESTS` passes with the recorded `HelmKit.swift` digest.
- Renders: `env FM_SETUP_HERO_RENDER_DIR=<dir> FM_RUN_SIDEBAR_REDESIGNS_TESTS=1 .build/debug/GrandLine` writes the four sub-pages at 1512pt and 1100pt in Daylight and Dusk, and GitHub sync behind, diverged, failed and not checked.

Not verified: the composited window on the captain's display, since an off-screen render has no window chrome.

## Settings' split cards, Set-2 (Helm 7.3.0, `fm/grand-line-settings-set2`)

The captain's Settings pick on the second page-redesign board was Set-2, "Split card at the top of the page".
The settings list stays as it is.
In the sidebar layout each of the nine pages opens with a `HelmHeroSplitCard` (7.1.0, Dictation's Dic-1), and the floating bar keeps its hero header and its 680pt column.

### What the card is

- The panel says what the page has set now.
  The words are pure (`SettingsHeroWords` in `SettingsHeroSplit.swift`), one maker per page.
  Appearance's headline is the page's existing "Dusk is showing." line, with the family's two registers drawn as a preview tile where a ring would go (`HelmHeroColumn` 1.3.0's `Accessory`).
- The card's own half holds the page's main rows.
  They are the same `SettingsRow` instances, moved out of their sections by `buildSplitCards()` when the page adopts the sidebar layout, so every action, dependency and refresh stays wired.
  A section left with no rows goes, and its foot follows the card as a note.
- The rows per page: Appearance (Appearance, Window layout, Density, Profile), Terminal (Connection and Text), Shortcuts (the search field and the filter, from the bar over the list), Capture (all three), Menu Bar (compact mode and the icons), Briefings (the switch), App Intents (the actions), Security (the lock and the vault's pointer), Backup (the inventory, under a "What's in a backup" title).
- Pills are buttons the page already had, except two: Match macOS on Appearance and Open Overview on Briefings.
  Capture's Restore Default, Shortcuts' Restore All Defaults and Backup's Export and Import moved onto their panels.
- One colour: the theme's accent, so Appearance's panel is the theme that is showing.
  Amber when the page needs the captain (capture without Accessibility, a shortcut clash), and dimmed where the reading is absent (App Intents on a copy that publishes none, GL-14).
  The prototype toned each panel by its page's hue; the shipped hero cards use the accent and one second tone, and the report's own note on Set-3 called the accent the quieter call for nine pages.
- The column is allowed 900pt in the sidebar layout (`splitPageMaxWidth`), the prototype's width.
  The card sits beside its rows from 840pt and stacks below that.
  App Intents is one column there, since its second column is under the card.

### Two things that were not there before

- `AppSettings.lastBackupExport` records when the last export from this Mac happened, its size and where it went, written by `BackupUI.recordExport` after the bundle really landed.
  Backup's panel reads it, and says "No backup exported from this Mac yet." before the first one.
- Card rows show two lines of their description, with the whole of it in the hover text, the prototype's one-line descriptions with room for a second.

### Kit traps found on the way

- `HelmHeroColumn`'s `.panel` trailing column hugs its views at the required priority, which pins every view to the caption's 120pt width.
  A ring draws centred in whatever it is given, so Dictation never saw it.
  A preview tile stretched to 120pt with its two halves drawn at 38pt each, so the accessory sits in a host view.
- `.panel` pinned its content to the bottom with an equality, so on a card taller than its words (Backup's inventory) the pills sank to the foot of the card.
  It bounds the content now and hugs it at 245, which also gives a stacked card's panel a height of its own.

### Verified

`SettingsSplitCardWordsSelfTest` (headless) asserts every page's words and states, the tones on every app theme, the accessory, and the export record's round trip.
`SettingsSplitCardsViewSelfTest` (window-backed, ceiling 135) asserts in a real sidebar shell that every page opens with its card holding its own rows, that no row the floating bar draws became unreachable, the side-by-side and stacked layouts at 1512 and 1100 without growing the window, that a control on a card still writes its setting and the panel follows, the pills, Shortcuts' search from the card, Backup's record, and the ink.
`FM_SETTINGS_SPLIT_RENDER_DIR` writes the PR's renders.

Injected and watched fail, then restored:

- Leaving the moved rows in their groups fails "is on the card and in a section" on every page, and Appearance's section list.
- Dropping the accessory's host fails "the preview is 120.0 wide, want 76.0".
- Putting `.panel`'s bottom equality back without the hug fails "the pills sit 329.0pt under the words" on Backup.
  It only shows after a resize and a theme change, which is why the check takes that route first.
- Dropping Density's own refresh of the card fails nothing, and correctly: the density setter re-fires the theme, which refreshes every card.

Not verified: the composited window on the captain's display.

## SettingsController, split by page (FR5-P-06 of full review 5)

`SettingsController.swift` had reached 3,602 lines, one of six files over the 3,000-line budget, and the budget only warned.
It is split by page now, the way `HomeCanvasController` was split by card family (P-05 of the 2026-11-25 review).

- The main file keeps the class, its stored state, the controls, load, the sidebar, the toolbar, navigation, page assembly, the shared pieces, the actions and the self-test hooks: 1,994 lines.
- Each page is a `SettingsController+*.swift` extension: `+Appearance` (with the sidebar's modules), `+Terminal`, `+Capture`, `+MenuBar`, `+Briefings`, `+Intents`, `+Security` (with Power, Xcode and the lock thresholds), `+Backup`, and `+SplitCards` for the Set-2 card every page builds.
  `+Spotlight` already existed.
- The move is whole `// MARK:` sections, verbatim.
  A check that compared every non-blank line of the old file with the new family found none missing and none added.
  `private` was dropped only where the compiler said a member is now reached from another file, and the pages' seven stored properties moved into the main file's State section, because an extension cannot hold one.
- `SelfTestSources.settingsFiles` is the family, the same shape as `homeCanvasFiles`, and the eight guards that read `SettingsController.swift` by name read the family now.
  Reading it whole surfaced three Spotlight rows (`Show in Spotlight`, `Secrets`, `While Grand Line is locked`) that the feature inventory never had, because `+Spotlight` was never read.
  They have rows now, and the page actions and the Appearance tabs moved to rows named for their new files.
- `Scripts/line_budget.py` now fails a file over the budget that grew since the base revision, or that crossed the budget in this change, so the over-budget list can only shrink.
  CI passes the pull request's base, or the previous `main` on a push.
  A file over the budget that held or shrank is still a warning.

Not verified: the composited window on the captain's display.
The Settings suites (listed in the pull request) were run against the split.

## GitHub sync tracks infinitary-apps, a read-only mirror (`fm/grandline-setup-github-sync-infinitary`)

The captain created a private backup of the public `infinitary-labs/infinitary-apps` at `manjesh-raj/infinitary-apps` on 2026-12-17, with main and tags only.
Setup's GitHub sync tab now tracks it as a ninth entry, so the counts and words read "9 forks" where they read 8.
The 8-fork note near the top of this file's GitHub Sync section is history now.

- **It is a third kind of entry, a read-only mirror** (`GitHubSyncRepoConfig.isReadOnlyMirror`), not a second `automic-vault`.
  It shares the manual-upstream shape (GitHub records `fork: false`, so `compare` cannot be used), but its check and sync live in `GitHubSyncMirror.swift`.
- **Main and tags, nothing else.** The upstream has thousands of work branches.
  The sync pushes upstream's default branch onto the mirror's and the upstream tags the mirror is missing, by name, in one plain push.
  A tag that moved upstream is not missing, so it is never fetched or pushed over, and the row's detail line names it instead.
- **Never a place to work.** `GitHubSyncSource.mergeUpstream` refuses a mirror before it runs anything.
  The page offers no action for a diverged mirror, and the bell gives it no "Merge" child.
  `GitHubSyncRepoConfig.offersMergeUpstream(_:)` is the one definition the page asks, and the bell's child rows carry `allowsMergeUpstream` to apply the same rule.
  A mirror with commits of its own reads as diverged and is refused with nothing pushed, because the fix is a person's.
- **The scratch clone is inert.** It is cloned with `--no-checkout` and never checked out, so no file from the repository is written as a working tree.
  Every git command in it carries `-c core.hooksPath=/dev/null`, and the clone's config says the same.
  `-c` is what matters: a `core.hooksPath` that arrives through the environment (`GIT_CONFIG_COUNT`/`GIT_CONFIG_KEY_n`, which is how a firstmate lane's shell carries one) beats a repository's own config, and only a command-line `-c` beats it.
- **Tag drift with the branch in sync has no button.** The status is still a function of the two branches, the same as every other entry.
  When the branch is in sync and an upstream tag is missing, the row stays "In sync" and its detail says the next sync copies the tag.
  Giving it a button would need a new `GitHubSyncStatus` case, and a mirror of an active upstream moves its branch daily anyway.

`FM_RUN_GITHUB_SYNC_MIRROR_TESTS` (headless) runs the mirror's check and sync against scratch bare repositories, never the captain's GitHub.
It forces hooks on through the environment so the hook checks cannot pass vacuously, and it asserts the fixture's own power first (a planted hook does run when forced on).
Confirmed to catch, by injection: an empty `inertOptions` (two hooks ran), a clone without `--no-checkout` (the working tree appeared), pushing moved tags (the sync failed), and removing the merge guard, the page's gate or the bell's filter (each failed its case).

## The theme grids rebuild after the layout pass, and the theme tiles are drawn (full-app review 2026-12-23, FA-B-02)

Settings' two theme grids (Appearance's families and Terminal's schemes) choose their column count from their own width.
They heard about that width from `LayoutReportingStack.onLayout`, which runs inside `layout()`, and rebuilt there: every row removed and new ones added while the window was still in its layout pass.
AppKit does not support that.
CI had also logged one crash in `FM_RUN_SETTINGS_SIDEBAR_TESTS` from inside that rebuild, "The reciprocal (inf) for a row coefficient (0.000000) in engine ... is not finite" (run 50462369299, `native/CI-FLAKES.md`).
The review read the in-pass rebuild as the crash's cause, and so did the first version of this fix.

It was not the cause.
With the rebuild moved out of the pass, this branch's own CI run threw the same exception on its sixth attempt (run 51352214596, 2026-12-24).
That throw came from a plain page swap: `SettingsController.mountPage` removing the Appearance page on a click to Terminal, outside any layout pass.

### The cause: the theme tiles' previews

Each family tile's preview was two miniatures, the light register and the dark, built from views.
The preview held 81 constraints, six of them fractional multipliers: each half's nav column at 0.3 of its width, and its two lines at 0.66 and 0.42 of what was left.
Appearance's 13 tiles put 1,053 of those constraints into the window's engine, 78 of them fractional multipliers, chained through the grid's `.fillEqually` rows.
With Appearance mounted, the engine held about 7,200 rows, against about 3,800 without it.
Removing a page's worth of them in bulk, on a grid rebuild or on leaving the page, sometimes made the engine pivot on a zero coefficient and throw.

Measured with a temporary probe that read the window's engine through the private `_layoutEngine`:

- The crash reproduced locally once with the probe on (macOS 27, 1x, legacy scroll bars), on the same click as CI's sixth attempt.
- A scan just before the click found nothing wrong: the largest coefficient was 13.3, and no value was infinite.
  The infinity appeared during the removal itself.
- The row that blew up was one of a preview's own nav-row stacks, a row whose coefficient is 0.15, the nav column's 0.3 times a half's 0.5.
  The variables poisoned by the throw all belonged to the theme tiles and the grid rows holding them: nav-row pins, the 0.3 multiplier, the halves' pins and equal-width tie, card pins, label sizes and the rows' alignment constraints.

A stress loop then compared the two cards, with the probe off.
Each seed made 4 passes over 5 window widths, mounting Settings fresh at each width and clicking through 14 pages, which is 20 mounts and 280 page clicks.
Random heap ballast went in between clicks, so each seed laid memory out differently.
With the constraint-built card, 5 of 80 seeds crashed, every one with this exception from `mountPage`.
With the drawn card, none of 180 seeds crashed: 120 on the final code, and 60 on an earlier version of the drawing that differed only in how it drew the mini card's hairline.
That ran on macOS 27, at 1x and with legacy scroll bars as CI has them.
CI runs macOS 15, and every reading of the engine above is from macOS 27 too.

### What changed

- `ThemeMiniatureView` draws a family tile's preview, both registers side by side, in one view with no constraints inside it.
  Its geometry is the one the constraints produced, measured before the change, and each shape is snapped to the nearest device pixel as AppKit snapped those views' frames.
  The mini card's hairline keeps the full corner radius on its inner edge, as a layer border does, so the corners carry the same weight.
- `LayoutReportingStack` has two hooks now.
  `onLayout` still runs inside the pass, and is only for work that adds and removes no view (the page's own re-wrap sets `preferredMaxLayoutWidth` there).
  `afterLayout` runs on the next turn of the main queue, once however many passes ran before it, and both grids rebuild from it.
  That is the review's suggested fix, and it stays: it is right on its own, even though it was not what crashed.
- A deferred rebuild alone would show one frame at the old column count.
  So the two paths that change a grid's width on purpose rebuild straight after their own layout pass, outside it: a page click (`show(_:)`) and a window resize (`containerWidthMayHaveChanged`, which before this checked only the Appearance grid).
  `afterLayout` is the backstop for every other width change: a first mount, a text-size change, the shell's sidebar.
- "Choose a scheme" needed nothing.
  Its hidden sections stay in the tree and the scheme grid keeps the page's width while hidden (measured: 655pt to 475pt across a resize while hidden), so the rebuild the press makes is already at the right width.

### Verified

- **The drawing against the views it replaces.**
  156 previews were rendered with each card: 13 families, both modes, tile widths of 152, 163.5 and 207.25pt, at 1x and 2x.
  They were compared pixel by pixel.
  Every pixel more than 40 levels apart is an edge that moved by one device pixel, because the old frames rounded some line ends the other way.
  For example, a line whose exact width is 33.26pt drew 33.0pt wide and now draws 33.5pt.
  The exceptions, 247 pixels across all 156 renders, are under the translucent check or at the mini card's corners.
  A layer border steps its inner edge without antialiasing, and the drawing antialiases it.
  The corners' ink matches to 0.15%, and the renders look identical side by side.
- **S26 in `FM_RUN_UIUX_PROPOSALS_TESTS`**, which is headless and in CI's blocking lane.
  It fails if a tile's preview holds a fractional multiplier or more than 8 constraints.
  It also renders each tile and samples both halves: the ground, the nav column, the accent and muted nav rows and the ink line, each within 0.008 of its register's token.
  Each half was removed or broken on its own:
  - the constraint-built preview failed every family, with 81 constraints and 6 multipliers each;
  - dropping the nav fill failed all 26 registers;
  - dropping the ink line failed all 26;
  - swapping the halves failed every ground.
- **`FM_RUN_SETTINGS_SIDEBAR_TESTS` case 7.**
  It counts every subview a `LayoutReportingStack` gains or loses inside its own `layout()`, through a `#if FM_SELFTESTS` override of `didAddSubview` and `willRemoveSubview`, so it sees an in-pass change whichever hook or helper makes it.
  It drives a first mount on each grid's page, a page click, a resize and a click back, then checks each grid is built for the width it ended up with.
  The click and resize checks run with no run-loop turn in between, which is what keeps the first frame right.
  The first mount waits up to two seconds for each grid to settle, and reports the states it went through and its own grid's layout and hook counts.
  It passes at 1x and 2x, with and without legacy scroll bars.
  Each half was removed on its own and failed its own checks:
  - the old in-pass hook made 12 and 15 tree changes inside a pass;
  - with no after-layout hook, the Appearance grid stayed at `[5, 5, 5, 5]` at 655pt, CI's seventh-attempt state.
- The suites that build or measure Settings pass, along with every suite that scans the sources (they are listed in the pull request).

### Not verified

- **Why one 50ms turn did not settle the Appearance grid on CI's macOS 15 runner** (run 51352214596, seventh attempt, `[5, 5, 5, 5]` at 655pt, failed again on its re-run).
  Settings opens on Appearance, so that grid is first built before it has any width, at `HelmResponsiveGrid`'s 860pt fallback, and only the window's first pass can correct it.
  Locally that happens on the first after-layout run in every mode.
  The check now waits for the grid and prints its counts, so the next CI run says whether the hook ran.
- **The crash on macOS 15 itself.**
  The stress comparison ran on macOS 27, and CI's own runs are the only macOS 15 evidence.
- `SettingsController.pageWidthMayHaveChanged` still swaps the page's one- and two-column constraint sets from inside the page container's layout hook.
  It adds and removes no view, but it does remove constraints, and the measurements above say that is where the risk lives.
  `afterLayout` is the place to move it if it ever throws.

## FA-UX-12: Settings rows that say one thing (2026-12-28)

The 2026-12-23 full-app review found Settings rows carrying a paragraph each.
The Menu Bar page's ran to five or six lines, and one named `LSUIElement`.
The switch was easy to find, and what it did was hard to find.

### What shipped

- `SettingsRow` takes `more:`.
  The row shows one sentence of what the captain gets, and a quiet "More" button under it opens the rest (it reads "Less" once open).
  Its accessibility label is "More about <title>".
- About forty rows were rewritten across Appearance, Terminal, Capture, Menu Bar, Briefings, Security, Spotlight, Backup and Dictation.
- A section foot that the split card folds into a row (FR5-UI-08) now goes behind that row's More, not into its description.
  `SettingsSection.footStaysInSight` keeps a caveat in the description, and App lock sets it.
  The line saying the lock keeps people out of the windows and not the files (FA-S-01) is a security disclosure, and nobody should have to open anything to read it.
- The storage row became a two-line readout, one line per folder, with the 2 MB cap behind More.
- The Briefings foot no longer shows the `claude` command in backticks. It says "your own Claude login".

### Engineering detail the rows no longer carry

The report said this belongs here rather than in the app.

- **Hide the Dock icon.** The app switches to the `.accessory` activation policy, the runtime equivalent of `LSUIElement` (`CompactMode.activationPolicy`). The change is applied at once with no relaunch, and it is reversed the moment compact mode goes off, so the switch can never leave the captain with no way back to the window.
- **Separate icons.** Compact mode always uses the single icon, because with the window hidden it is the only surface there is. The vault's countdown rings and the crew's reply states are one implementation, hosted in both the merged popover and the separate ones.
- **Show the overdue count.** Off by default because a permanent red number is a bad neighbour in a menu bar. With the waiting calls also shown, the overdue count comes second.
- **Capture shortcut.** macOS only delivers keystrokes from other apps to a trusted Accessibility client. Without the grant the chord still works while Grand Line is frontmost, which is why a missing grant reads as "it only sometimes works" rather than as an error.
- **Interface text size.** Pages that set their fonts once at build time pick a new size up only after a relaunch.

### Layout traps found on the way

- **A bare fixed-width button in a row's text stack takes the column's slack.**
  The text stack hugs each arranged view at 250, and the description resists compression at 250.
  With More's button arranged directly in the stack, that tie went to the button, and Profile's description was cut to three words in an 80pt column (`checkDescriptionsWrapInFull` caught it, 45pt drawn of a 180pt description).
  The button now sits in a row view tied to the stack's width.
- **A quiet button's chevron does not line up with text above it.**
  The cell's image rect sits inside the button's padding, and the chevron symbol has about 4pt of empty side bearing inside its own image.
  `SettingsRow.moreGlyphInset` offsets the button by both, less the 2pt a label's text sits inside its frame. This was measured in a render.

### Checks

`SettingsSplitCardsViewSelfTest.checkEveryRowSaysOneThing` sweeps every row on every page.
A description must be one sentence, and the sentence counter's own discriminating power is asserted first.
No row may say `LSUIElement` or anything in backticks.
More opens and closes on the real Dock row in the window, which the fixture has dimmed, so this also proves More works in a dimmed row.
`checkFeetSitInTheirRows` now asserts that a folded foot is behind More, except App lock's, which must be in sight.

Left out of the sweep, by name:

- the App lock and Google sign-in rows, which are FA-UX-01's card and out of this branch's scope
- the Backup page's coverage list, a read-only inventory whose second sentence is a live count
- the live state that the lid-closed and Metal Toolchain rows append after their one sentence of help (the sweep holds the help itself to one sentence)

Six injections each failed by name:

- a foot folded into the description
- More's words shown in the description
- a More button that does nothing
- More without its accessibility label
- the bare button in the stack
- the lock caveat behind More

### Not verified

More was clicked with `performClick` in an off-screen window, not with a real pointer, and VoiceOver was not run.
