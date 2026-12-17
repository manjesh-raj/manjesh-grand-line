# Whiteboard (embedded Excalidraw)

> Feature history, relocated out of `AGENTS.md` by P1 of full review #3.
> **This file is not imported into an agent session.** Read it when you are
> about to touch this area; the standing rules that apply everywhere live in
> the repository root `AGENTS.md`.
>
> Content below is verbatim from the `AGENTS.md` this was split out of. It is a
> record of what shipped, what was tried, and what replaced it - entries are in
> the order they were written, so a later one can correct an earlier one.

## Whiteboard (embedded Excalidraw)

**`.whiteboard` (`fm/grand-line-whiteboard-excalidraw`) is a rail destination hosting the real, vendored `@excalidraw/excalidraw` in a `WKWebView`, plus an AI action that draws a diagram onto it from a plain-English description and then refines it turn by turn (see the iterative-refinement bullet below).** Five Swift files - `WhiteboardAssets.swift` (where the bundle is), `WhiteboardWebView.swift` (the bridge + display gating), `WhiteboardDiagram.swift` (the Claude call and what a reply is allowed to contain), `WhiteboardController.swift` (the page) and `WhiteboardComposerPopover.swift` (the prompt) - plus two suites and `native/Vendor/Excalidraw/`, the bundle itself (**read its README before touching any of it**). Placement: Stores space (alongside Docs/Tools/Vault/Dictation), `isDailyUse == false`, `domainHue == .violet` (this app's own AI hue).

- **Embedded rather than reimplemented, and vendored rather than fetched - two separate decisions, both recorded in `Vendor/Excalidraw/README.md`.** The short forms: rebuilding an infinite hand-drawn canvas in AppKit would stay permanently behind the real thing; and this app has zero remote dependencies and is offline-first, so the built bundle is committed (8.7MB: an ~8.1MB single IIFE script, 145KB CSS, 480KB of woff2). `swift build` never touches it. `Scripts/build-excalidraw-web.sh` regenerates it and is the only thing in this repo that needs node/npm - build-time only, never at launch.
- **Offline is enforced, not promised, and `FM_RUN_WHITEBOARD_TESTS` reads the bytes rather than trusting the comment.** `web/index.html` carries `default-src 'self'` + `connect-src 'self'`, which is what makes the CDN font fallback baked into the library (`ASSETS_FALLBACK_URL`) unreachable; `frame-src` is deliberately *absent* so it inherits `default-src` and Excalidraw's embeddable-link feature has nowhere to load into; the web view uses a **non-persistent** data store, so nothing is written to disk. The suite parses the CSP out of the meta tag rather than substring-searching the file - the page's own comments discuss directives by name, and the first draft of that check failed on its own explanatory comment.
- **The AI asks for Excalidraw's *element skeleton*, not its real element shape, and that is the whole robustness story.** A full element carries `id`/`seed`/`version`/`versionNonce`/`updated`/`boundElements`/`containerId` plus arrow-and-label binding bookkeeping that has to agree across elements; `convertToExcalidrawElements()` exists precisely so a host can hand the library a small skeleton and let it fill all of that in. So the prompt asks for the documented small surface, and `WhiteboardDiagram.parse` only checks things it can actually check: valid JSON, a list of objects (a `{"elements":[…]}` wrapper is accepted too - models produce it and it is unambiguous), a `type` in a **narrowed** allow-list, and a `maxElements` (300) cap. `image`/`embeddable`/`iframe` are refused **by name**: the first needs a `fileId` that only exists for a file already in the scene, and the other two exist to load a remote URL the CSP blocks anyway, so accepting one would only draw a broken box.
- **`ClaudeOneShot`'s sixth caller, adding no new invocation shape** - `ConsoleCommandComposer` is the sibling to copy from, including the `claudePathOverrideForTests` seam. Unlike Console's composer the result is applied immediately rather than shown for review: a shell command is dangerous and a diagram is not, and Excalidraw's own ⌘Z takes it back.
- **Battery: the gating is three layers, and the first two are the load-bearing ones.** (1) The destination is lazy (`DestinationRegistry`) *and* the page is only loaded on first mount, so a session that never opens the Whiteboard starts **no web content process at all** - measured, machine-wide WebKit.WebContent count 0 before opening and exactly 1 after. (2) WebKit's own visibility state does the work: a `WKWebView` whose NSView is hidden reports `document.visibilityState === "hidden"` and stops compositing and `requestAnimationFrame`, and the destination model already hides the view. That only holds because the page has **no always-on loop** - keep it that way (`whiteboard.js`'s one rAF loop is a probe that stays dormant until a native call starts it). (3) `suspend()`/`resume()` pause Excalidraw's own CSS transitions and drop focus - the part WebKit cannot know about. `viewDidHide`/`viewDidUnhide` are the trigger, the same *effective*-visibility signal `CockpitTerminalView.refreshDisplayGating` uses and for the same reason.
- **Measured live on the real app** (a separately-bundled probe copy with its own bundle id and every `FM_*` store pointed at scratch, so the captain's running instance was never touched): visible+frontmost the page ticks ~30fps (63 rAF frames in 2s, `visibilityState=visible`) and its WebContent process burns **+0.05s CPU over 20s idle (~0.25%)**; navigated away it reports `visibility=hidden`, `suspended=true`, **1 frame in 3s** (the one already scheduled before the flip, then nothing) and **+0.02s over 20s (~0.1%)**. Total WebContent CPU for a whole session including loading the 8MB bundle, mounting React/Excalidraw and rendering an AI diagram: **0.91s**.
- **A real limitation of the window-backed suite, stated rather than papered over: a process launched from a terminal cannot measure the *visible* half.** A suite is not a composited UI app (activation policy `.accessory`, `NSApp.run()` never called), so the window server never composites its windows and WebKit reports the page `hidden` **even while the view is shown** - confirmed by reading `visibilityState` back through the bridge, and identical for a `nohup`-launched unbundled binary. `WhiteboardViewSelfTest` therefore asserts only the direction a regression would break (hiding always reaches the page) and prints a NOTE for the other half. To measure the visible half, assemble a `.app` with its own bundle id and `open` it - that is what produced the numbers above, and `open --env KEY=VAL` is how the store overrides get in.
- **`WKWebView.takeSnapshot(with:)` is the way to see a web-hosted page from an agent session** - `cacheDisplay`/`bitmapImageRepForCachingDisplay` (this repo's usual screenshot substitute) does not capture web content. It returned real PNGs of the real canvas with a real AI diagram on it, which is how the light/dark theme sync and the diagram quality were actually verified rather than assumed.
- **The page has no `HelmPageToolbar`, deliberately.** Excalidraw owns the body edge to edge inside one card; every canvas action is already in its own toolbar a few points below, and a second strip repeating it is the duplication §6.4 exists to remove. The three *page-level* actions (Generate diagram, Fit to content, Clear) are hoisted into the shell's drill header cluster. `DestinationMountingSelfTest`'s label floor needs an honest override for this page for the same reason: the body is a canvas, and its only native labels are the loading/unavailable states.
- **The AI action is a conversation, not a one-shot box (`fm/grandline-whiteboard-iterative-refine`).** It shipped as "type a description, get a diagram, done": a follow-up like "make this bigger" was read as a completely fresh, context-free request, so the only way to adjust a diagram was to rewrite the original description and regenerate from nothing. After a first generation the popover is in **refine** mode - the title reads "Refine the diagram", the turns so far are listed above the field, the button says "Refine", and "Start over" appears. Read `WhiteboardDiagram.swift`'s "Iterative refinement" header section and `WhiteboardComposerPopover.swift`'s "two modes" section before changing any of it.
  - **A refine turn carries two independent kinds of context, and they answer different questions.** The **board**, re-serialized from the live canvas on *every* turn (`snapshot` in `whiteboard.js`), is the load-bearing half: the whole point of embedding a real Excalidraw is that the captain moves, deletes and draws with its own tools between two AI turns, so what the model *said* it drew and what is on the board are two different things and only one is the truth. **`claude --resume <session_id>`** - threaded exactly as `SRELeadRunner` does, this app's established precedent for a remembering AI feature - is the second half, carrying the *intent* accumulated over several turns that a bare board dump cannot express. Neither alone is sufficient: resume alone drifts from reality the first time a box is nudged, board-only forgets why the diagram looks the way it does.
  - **Because the board half carries correctness, a failed resume is recovered from rather than lost.** A turn that fails *while resuming* is retried once without `--resume` - a genuine equivalent, since the prompt already carries the whole board - which turns "the session went stale" into a turn that just worked. A *fresh* turn's failure is never retried: there is no session to blame, so a second identical call would only double the wait.
  - **A refinement always replaces the board, so the prompt's two loudest rules are load-bearing rather than stylistic**: reply with the COMPLETE revised diagram (anything left out is deleted from the canvas), and keep the ids it was given (which is what makes a refinement read as the same diagram edited rather than a new one that looks similar). `WhiteboardDiagram.formatRules` is shared verbatim by both prompts - a rule that drifts between them is a diagram that renders on turn one and fails on turn two, which is exactly the bug this file already shipped once.
  - **`WhiteboardDiagram.run(turn:resumeSessionID:)` is the single entry point** (`Turn.fresh`/`Turn.refine`), replacing the old `generate(description:)`. Two copies of everything after the prompt - resolving `claude`, bounding the wait, parsing, sanitising - is how the two paths would start disagreeing about which replies are acceptable.
  - **The append checkbox is unchanged and is *not* the same mechanism** - checked before assuming otherwise: it only ever decided whether `loadScene` adds the new elements to the live scene or replaces it, and passed no context to the model at all. It is still offered, still byte-identical, for a **first generation only** - a refinement inherently replaces the board with its own revision, so the add-or-replace question does not exist there. The example chips are likewise hidden mid-conversation, where they would read as "click to throw this away".
  - **Two ways out, and they do different things on purpose.** "Start over" drops the conversation and leaves the board alone (clearing it is the destination's own Clear action, which asks first - a popover button that silently wiped real work would be the worse surprise, and the status line says so). Clearing the board *does* end the session, since a board with nothing on it has nothing to refine.
  - **`snapshot` is deliberately lossy, in a stated direction, and three of its jobs are not field copies.** Excalidraw publishes no inverse of `convertToExcalidrawElements`, so it reconstructs the documented skeleton surface only: a shape's caption lives as a separate `text` element with a `containerId` and is folded back into `label`; an arrow's bindings come from `startBinding`/`endBinding`; and a frame's membership lives on each *child*'s `frameId`, not on the frame. **A bound caption inherits its container's `frameId`** - naming it as a frame child produces a skeleton the app's own validator refuses and `convertToExcalidrawElements` crashes on, found by a real self-test run rather than by reading the code. Note also that **a skeleton's `id` is a reference key for bindings, not the id the drawn element ends up with**: `convertToExcalidrawElements` mints its own, so a snapshot reports the *real* ids and a test must find elements by label, not by the id its fixture used.
  - **Verified** with `swift build` (clean debug and release, zero warnings in this app's sources), the release binary carrying no `FM_RUN_*` strings, and all 93 runnable suites - **without launching the app**, per the README's worktree rule (the captain's real instance was running throughout). `FM_RUN_WHITEBOARD_TESTS` gained the refine-prompt contents, the board encoder, and a real multi-turn exchange through the actual `Process` path against an argv-recording fake `claude`; `FM_RUN_WHITEBOARD_VIEW_TESTS` gained the snapshot round trip through the real page and a full multi-turn exchange driven through the popover's own button target/action. **Seven injected regressions each reproduced by name**: the board dropped from the refine prompt, `--resume` never threaded, the stale-session recovery removed, a follow-up sent as a fresh generation, turns never recorded, "Start over" keeping the session id, and Clear no longer ending the session.
  - **A pre-existing harness hazard was fixed while writing this, and it is worth knowing before adding a case:** `WhiteboardViewSelfTest`'s composer scenarios waited on "the status is not the interim one", which the *previous* case's leftover status already satisfies - so a wait could return before the turn it was waiting for had even started, and a completion landing later rewrote the popover's state in the middle of the next case (producing a run of unrelated-looking failures, including a spurious "could not start claude: file doesn't exist" from a since-deleted fake script). Every scenario now calls `debugClearStatus()` *before* clicking and waits for a genuinely new terminal status via the shared `settled(_:)` predicate, which excludes **both** interim statuses. Do the same in any new scenario.
- - **`fm/grandline-devops-space-and-diagram-tool` added a *deterministic* text-to-diagram path beside the AI one: `WhiteboardDiagramDSL.swift` (the parser, the layout and the component library - pure logic, no AppKit) and `WhiteboardDSLPopover.swift` (a second popover on this page, plus a native structure preview).** Read the first file's header before touching either; it carries the decisions below in full.
  - **It never calls a model, and that is enforced as a source guard rather than left to convention.** `WhiteboardDSLSelfTest.checkNoModelCall` fails the build if `WhiteboardDiagramDSL.swift` so much as mentions `ClaudeOneShot`/`resolveClaude`/`Subprocess`/`URLSession`/`Process(`. The reason it has to be a *source* check: a `claude` call added here would still produce a diagram - just slowly, non-deterministically and broken offline - so every behavioural case would keep passing. This is also why **this suite runs in CI** while its AI sibling cannot (that one needs a fake `claude` on disk).
  - **The mode is picked, never inferred from the arrow spelling.** Reading `-->` as a flowchart edge and `->` as a sequence message would let one character silently decide the whole shape of the output. An explicit `HelmSegmentedTabs` picker (also what the captain's reviewed mockup shows) removes the trap instead of making it load-bearing - and with the mode known, **each mode accepts both spellings**. The one place they still differ is *inside* sequence mode, where `-->` is a dashed reply and `->` a solid call: mermaid's own convention, a styling difference within one element type rather than a mode switch.
  - **The label is peeled off before anything is tokenised as an arrow**, or `A --> B: maps a->b` tears itself apart. Split on the **first** colon (a later one, in a URL, survives), then split the remainder on arrows longest-token-first (`-->` before `->`, or the shorter token eats the longer one's tail and glues a stray `-` to a node name). A hyphen inside a name (`api-gateway`) is untouched, because neither token matches `-g`.
  - **Flowchart layout is Kahn's algorithm taking `rank[v] = max(rank[v], rank[u]+1)`** - the *longest* path, so a node sits below every one of its inputs rather than the first that reached it. Rows run top to bottom (mermaid's own `graph TD`, and the direction a fan-out reads best), each row centred against the widest. **A cycle is laid out, not refused** - a retry loop is an ordinary thing to diagram - so anything Kahn leaves unranked is placed afterwards in first-appearance order, one rank below its highest already-ranked input.
  - **Labels are computed before widths, and widths before layout.** The first draft measured the bare name, laid out, then widened a typed node's box for its emoji - which left the row off its own centre line and could eat into the gap the arrows need. Order matters here; a later re-measure is not a fix.
  - **Flowchart arrows are bound to both shapes; sequence messages are deliberately bound to nothing.** Excalidraw binds arrows to *shapes*, and a lifeline is a `line` - a binding would either be refused or land on the actor box at the top and drag every message up to it. Absolute geometry between two lifeline positions is both what works and what a sequence diagram means.
  - **A component is a styled `rectangle` with a bound label and an emoji, never an image** - `image`/`embeddable`/`iframe` are not in `WhiteboardDiagram.allowedTypes`, so an icon set would be a second asset pipeline for something this canvas cannot draw. Its colours are **literal hexes, and that is the correct exception**: they are painted inside Excalidraw's own canvas by Excalidraw, not by this app's chrome, and every one is a default Excalidraw swatch verified present in the vendored bundle. The seven presets are reachable from the DSL as `kind(Name)` (with aliases) **and** as a clickable palette; `DiagramComponent.named` plus an alias-collision check keep the two from disagreeing about what exists.
  - **A palette click always appends, whatever the replace checkbox says** - that checkbox is about the diagram the *text* describes, and a palette button that wiped a board would be the worst possible surprise. Pinned by its own case, and confirmed to catch the regression.
  - **`whiteboard.js` needed no change at all.** The DSL path reuses the existing `loadScene` bridge call and `WhiteboardController.load(elements:append:)` verbatim - one sink, so the two paths cannot drift about what "insert" means - which is what keeps `Scripts/build-excalidraw-web.sh` out of this change entirely (see that script's own note: a JS edit needs a rebuild, because the app loads the committed artifact).
  - **It is a popover on this page rather than a destination, and the captain's "output still lives as normal Excalidraw elements" constraint is most of the reason.** A separate destination would have to reach across into `WhiteboardController` for its `WKWebView` - a dependency pointing the wrong way, on a lazily-mounted page (GL-37) - and the captain would type on one page and watch the result appear on another. The board *behind* the popover is the reviewed mockup's middle panel.
  - **The preview is a *structure* preview and says so.** It cannot be faithful (Excalidraw draws with a hand-drawn font at a roughness this process has no renderer for), so it uses the app's own ink on the app's own field fill with each component's hue as an accent - which is also what keeps it legible in all fourteen themes rather than only the light ones Excalidraw's pastel palette is designed for.
  - **A test-only accessor must read the thing it names.** `debugHasPreview` originally returned `parsed != nil`, so injecting "the preview is never handed the diagram" passed silently - the only UI injection of five that did. It reads the preview view's own box count now. **Any `debug*` hook that stands in for a downstream view is worth this check before trusting the suite that uses it.**
  - **Verified** by `swift build` (clean debug and release, zero warnings in this app's sources) and the full suite - **without launching the app**, per the README's worktree rule. **Twelve injected regressions each reproduced by name**: label-split-after-arrows, first-arrival ranking, sequence spacing flattened, sequence messages bound, a disallowed element type, a `claude` call, comment-shifted line numbers, a palette click honouring the replace checkbox, Insert left enabled on a parse failure, the preview never handed its diagram, the popover unwired from the canvas, and a typo'd toolbar symbol.

**Not persisted, and that is a stated decision rather than an omission.** A board survives navigating away and back (the destination stays mounted for the process's life) but a relaunch starts fresh. Persisting it would mean choosing a store, a format and a backup story for a scratch surface, and half-persistence would be worse than none; Excalidraw's own Save/Open actions cover a board worth keeping.
- **Two suites**: `FM_RUN_WHITEBOARD_TESTS` (pure logic - asset resolution including the `FM_WHITEBOARD_WEB_DIR` precedence, the offline CSP, the prompt's contents, every parse branch, the real `Process` path against a fake `claude`, and the destination tables; runs in CI) and `FM_RUN_WHITEBOARD_VIEW_TESTS` (window-backed - mounts the real page, waits for the real Excalidraw component to report ready, loads a real skeleton through the real bridge, checks append grows the board, and measures the hidden-state gating; in `run-all-tests.sh`'s `NEEDS_SESSION` list).
- **`fm/grand-line-whiteboard-generate-crash` fixed a real, captain-reported crash: generating a diagram for "Kubernetes request path" (and any prompt where the model groups elements into a boundary box) surfaced a raw JS error, `undefined is not an object (evaluating 'o.children.forEach')`, in the popover.** Root-caused by reading the vendored bundle's own `convertToExcalidrawElements()`: it iterates every `"frame"`/`"magicframe"`-typed skeleton element and calls `.forEach` on its `children` field with **no nil guard** - a frame with no `children` key (which is exactly what an unguided model produces, since the prompt never mentioned the field) throws deep inside the library. Reproduced live, byte-for-byte, with a standalone `WKWebView` loading the real bundle directly - this is the fast, reliable way to reproduce/verify a Whiteboard bug without going through the whole composer/Claude plumbing. Fixed at two layers, deliberately: (1) `WhiteboardDiagram.parse()` now validates a `"frame"` element's `children` is a non-empty array of strings that reference other declared ids in the same skeleton (never itself), refusing with a specific message *before* the skeleton ever reaches the page - the prompt also now documents the requirement with a worked example; (2) `whiteboard.js`'s `loadScene` wraps its own `convertToExcalidrawElements` call in a **second, inner** try/catch that replaces *any* internal library error (not just this one) with one generic, always-actionable message, logging the real detail to the JS console for debugging rather than ever putting it in the reply the captain sees - this is the defense-in-depth half, proven independently by `WhiteboardViewSelfTest.checkFrameChildrenSafetyNet`, which calls `controller.debugLoad` directly (bypassing Swift-side `parse()` entirely) with a malformed frame skeleton. **A change to `src/whiteboard.js` needs `bash Scripts/build-excalidraw-web.sh` re-run before it takes effect** - the app loads the *committed* `web/whiteboard.js` artifact at runtime, never the source, and `swift build` has no way to know the source changed since it isn't a Swift/SPM input. Both new checks were confirmed to actually catch their regressions (not just pass) by re-introducing each bug in isolation, rebuilding, and watching the specific new assertions fail with the exact original symptoms, before restoring the fix. **A real, unrelated self-test race was found and fixed along the way**: `WhiteboardViewSelfTest.checkComposerDrawsOntoTheCanvas`'s second scenario waited on `!composer.debugStatus.contains("Drew") && !composer.debugStatus.isEmpty` - a condition already satisfied by the *synchronous* interim status ("Asking Claude for a diagram…") set the instant the button is clicked, before the async `claude` call even starts. So it never actually waited for the real completion; the stale completion (reading a since-`defer`-deleted fake-`claude` script path) fired later and clobbered whatever test ran next with a spurious "could not start claude: ... No such file or directory". Fixed by waiting for the interim status to be gone (`!contains("Asking")`) instead, matching the positive-outcome wait every other scenario in that file already uses - **any new scenario added to this suite should wait for a specific terminal status, never for "no longer the initial empty/placeholder state," which the interim status can satisfy on its own.**

### Every component draws a real icon, and the captions that used to clip

**`fm/grand-line-whiteboard-component-icons-overhaul`: the captain reported a placed component
rendering as a blue box with a monitor emoji and the text "S", the rest of the label gone - and,
separately, that the whole library looked like "a simple square with the text and some icon".** Both
are fixed. Read `WhiteboardLabel.swift`'s header, `Scripts/build-whiteboard-icons.py`'s docstring
and `Vendor/Excalidraw/README.md`'s two new sections before extending any of it.

- **The clipped caption was TWO independent bugs, and finding only one of them would have left the
  captain's own screenshot unfixed.** Every plausible single explanation is wrong, and each was
  ruled out by measurement rather than reasoning:
  - **Not the container's size.** The same caption truncates at the same character in a 120pt box,
    a 260pt box and a 900pt box.
  - **Not wrapping.** A 240pt-tall container shows one truncated line, not several.
  - **Not length.** A 30-character ASCII caption renders in full.
  - **Bug one, the general case: Excalidraw measures a text element before its own webfont has
    loaded, sizes the element to fallback metrics, and clips the real render to that width.** The
    rule is exact and was fitted against 11 samples with no exceptions: *a bound caption is clipped
    iff its Excalifont width exceeds its fallback width + 10* (the bound-text padding). Fixed in
    `src/whiteboard.js` by not posting `ready` until the font is genuinely in use. Two things that
    look like that fix and are **not**, both measured: `document.fonts.ready` resolves while every
    face is still `unloaded`, and `document.fonts.load(spec)` resolves *before* the face is usable
    by `measureText`. Only polling the measurement against a family that certainly does not exist
    reports the truth.
  - **Bug two, and it survives the font fix: a *bound* caption containing `U+FE0F` (VARIATION
    SELECTOR-16) is truncated regardless.** Proven independent by rendering the emoji caption with
    all seven Excalifont faces confirmed loaded - still `🖥️ Se`. Proven not to be about emoji at
    all by `A\u{FE0F}B Server`, which has none and truncates to `AB S`. `WhiteboardLabel` strips
    both presentation selectors from every caption at the point one is built.
- **`WhiteboardLabel` must work on `unicodeScalars`, never `Character`s, and shipping it the obvious
  way makes it a silent no-op.** `U+FE0F` is folded into the grapheme cluster it modifies, so
  `"\u{1F5A5}\u{FE0F} Server".contains("\u{FE0F}")` is **false** - a `Character`-based filter
  leaves the selector exactly where it was while reporting success. Caught by its own self-test, not
  by reading it; the same trap this file already records for CRLF.
- **The library is 62 real icons now: a white chip carrying the component's glyph in its role hue,
  generated by `Scripts/build-whiteboard-icons.py` from committed Material Symbols sources.** The
  caption is the component's plain title (or, for a typed DSL node, the captain's own node name) and
  carries no emoji at all.
  - **AWS Architecture Icons are deliberately NOT bundled**, and that is a licence conclusion rather
    than a scoping one. The asset package ships no licence file of any kind, the icons page grants
    only permission to *create diagrams*, and the AWS Trademark Guidelines say the opposite of what
    bundling needs (s3(d) bars sublicensing; s15 declines authorisation for AWS content in third
    party materials). Service *names* are still used as captions, which is ordinary nominative use.
  - **The official Kubernetes icons ARE safely licensed** (Apache-2.0 or CC-BY-4.0, per
    `kubernetes/community`'s own `icons/README.md`) and were verified as such. They are not used
    because they are full-colour badges in their own visual language, and mixing them would put two
    icon styles side by side in one diagram. That is a follow-up the captain can ask for, not a
    licence refusal.
- **The chip is white-with-a-coloured-glyph because Excalidraw inverts images on a dark canvas, and
  that was measured.** It applies `invert(93%) hue-rotate(180deg)` to every image in dark theme,
  **SVG included** - its own guard for SVGs compares the cached mime type against a map with no
  `svg` key, so it never fires. That transform flips lightness and keeps hue, so a white chip
  becomes a near-black chip and the glyph stays the same hue a shade lighter, which is what a dark
  diagram should look like. A solid role-coloured tile with a white glyph - the AWS look - was
  rendered beside it in both registers and is better in light and visibly inverted in dark, which is
  the register this app defaults to.
- **`WhiteboardDiagram.appAuthoredTypes` is one type wider than `allowedTypes`, and the asymmetry is
  the point.** `image` stays out of the set a *model* may use, for that set's own stated reason: an
  image skeleton is meaningless without a `fileId` naming a file already in the scene, and a model
  has no way to put one there. `DiagramDSL` does - it mints the id from a closed enum and sends the
  matching file in the same `loadScene` call - so widening `allowedTypes` would hand the model the
  type as well, which is exactly what is being refused.
- **A node is `[rectangle, image]` in one group, and which element is which matters.** The rectangle
  stays the arrow-binding target, so every existing connector keeps working; the caption stays a
  *bound* label (pinned to the bottom, with the icon above) so it still re-centres, re-wraps and
  double-click-edits with its container. A standalone text element was tried and is **worse**: it
  clips for exactly the same font reason, and it needs its centre computed by hand.
- **`whiteboard.js`'s `loadScene` takes an optional `files` array now**, added before the elements
  that reference it - an `image` whose `fileId` names a file the scene does not have yet renders as
  a broken placeholder and **stays** broken, because nothing re-resolves it later. The payload is
  omitted entirely when there is no artwork, so a plain `A --> B` diagram sends byte-for-byte what
  it always did.
- **Four assertions elsewhere were inverted rather than deleted**, each having become a record of the
  old behaviour - the same precedent this file records for `SessionRestoreSelfTest` and
  `checkSettingsTwoColumnLayout`. The one worth naming states its own now-false premise in its
  comment: "the emoji is the icon - there is no image element type this canvas will accept".
- **A pre-existing arrow-binding defect was found and deliberately left alone**: a bound arrow whose
  endpoints share an x coordinate is drawn slanting well off target. Reproduced with no icons, no
  groups and no components, and reproduced identically at the node height used *before* this task,
  so it is neither caused by nor affected by it. See `Vendor/Excalidraw/README.md`.
- **Verified** with `swift build` (clean, zero warnings in this app's sources), the full suite, and
  real `WKWebView.takeSnapshot` renders of the real canvas - the palette, a full generated
  architecture diagram, and both light and dark registers - **without launching the app**, per the
  README's worktree rule. **Six injected regressions each reproduced by name** (scripted file
  copies, never `git stash`): the font wait removed (which reported the real numbers, "sized 88.88
  but renders at 106.93"), the selector sanitiser made a no-op, the emoji put back in the caption,
  the artwork not sent alongside the element that references it, the generated file drifted from its
  sources, and a component's box emitted with no icon.
  - **One of those initially passed and the *test* was the bug**, which is worth repeating: the
    caption check measured the canvas font at probe time, by which point it had lazily loaded - so
    with the font race injected, both the assigned width and the "expected" width were the same
    wrong number and the check passed against the very defect it exists for. It forces the face in
    from the test first and carries a vacuity guard that fails when the two measurements agree.

## F15 - screenshot capture and annotate (`fm/grandline-feature-f15-screenshot-annotate`)

**Full review #3 §8's F15 - "capture region -> Whiteboard, annotate, copy" - shipped as two buttons on
this destination and two File-menu items, not as a page of its own.**
Three new files: `ScreenRegionCapture.swift` (how a region of the screen becomes an `NSImage`),
`WhiteboardCaptureScene.swift` (the pure middle: encode, place, flatten, copy) and one new bridge
command, `exportImage`, in `Vendor/Excalidraw/src/whiteboard.js`.
The captain's own reviewed mockup is F15 in the "Grand Line Futures" artifact, and the shape here
matches it: a capture verb and a copy verb in the drill header, and a subtitle that says the
unredacted original is never written to disk.

- **`screencapture -i`, not ScreenCaptureKit, and the reason is TCC rather than API age.**
  SCK has no region-drag input at all - it captures a display, a window or an application - so
  choosing it would have meant hand-building the selection overlay every Mac user already has in
  muscle memory.
  It also needs Screen Recording permission, which `screencapture` in *interactive* mode does not:
  the system's own capture agent does the capture on the captain's explicit drag, so this app never
  holds a standing "read every pixel" grant.
  For an app carrying a credential vault that is the better posture, not merely the cheaper one.
  The cost, stated rather than discovered: a capture cannot be scripted or scheduled, because it
  needs the captain present.
- **`-c`, so the unredacted original never reaches disk.**
  That is what makes the footer promise real rather than a slogan, and it also means the intake path
  is the one this app already had - `ShiftImageAttachmentWell.image(fromPasteboard:)`, unchanged
  since the task-attachment work.
  Two consequences were checked rather than assumed: the general pasteboard is clobbered (which is
  what `⌃⇧⌘4` does system-wide, and the flow's own last step overwrites it again anyway), and the
  capture never lands in the encrypted clipboard history, because
  `ClipboardHistoryStore.record(from:)` only ever records `.string`.
  That second one is asserted against the real store, with its own discriminating half, because "a
  screenshot of a token silently landed in an on-disk history" is the failure this app cannot have.
- **Cancel is not failure, and the exit status cannot tell them apart.**
  `screencapture -i` exits **0** when the captain presses Escape.
  What separates the two is that a cancelled capture writes nothing, so the rule is
  `NSPasteboard.changeCount` moving across the run - extracted into
  `ScreenRegionCapture.decide(outcome:status:stderr:pasteboardChanged:)`, a pure function, precisely
  so the three-way decision is testable with no screen.
  A cancel is deliberately silent: escaping out of a misjudged drag is a decision, and a toast for
  it would fire constantly.
- **The capture is not re-encoded through `normalizedPNGData`, and that is the one place F15 declines
  to reuse an existing path.**
  That function redraws at the image's **point** size, halving a Retina capture.
  For a task attachment that is right; for a screenshot of a log line or a dashboard axis it throws
  away the only thing that made the capture worth taking.
  `WhiteboardCaptureScene.pngCapture` encodes the backing representation's own pixel grid instead
  and records the scale, so the image is *placed* at the size the captain dragged while carrying
  twice the detail into a zoom.
  The suite asserts both halves, including that `normalizedPNGData` really does halve it - if that
  ever stops being true, the justification for a second encoder is wrong and should fail.
- **Nothing new was invented on the canvas.**
  `loadScene` has taken a `files` array alongside element skeletons since the component-icon work, so
  a capture is one more file plus one `image` element through that same sink.
  A capture **appends below** whatever is already on the board rather than replacing it, which means
  the board is read back first - `boardBottom` over a real `snapshot`, not an assumption.
- **A real bug the window-backed suite caught, and the reason that suite exists:**
  `toSkeleton` omits any numeric field whose value is `0`, so the first capture - placed at the
  origin - comes back with **no `y` at all**.
  The first `boardBottom` required one, returned `nil` for a board holding exactly one capture, and
  the second capture landed exactly on top of the first.
  Every logic-level assertion passed throughout; the failure was only visible against a real canvas.
- **`exportImage` is Excalidraw's own `exportToCanvas`**, so a freehand stroke, a bound arrow label
  and a blurred rectangle all flatten the way the captain drew them.
  The native side has no renderer and should never grow one.
  An empty board **refuses** rather than returning a blank PNG over the captain's clipboard, the
  background is included (a transparent PNG pasted into a ticket renders dark-on-white), and
  `maxWidthOrHeight` is bounded from the native side because the PNG travels back base64-encoded
  inside one bridge reply (GL-35).
- **The bridge command must not be declared `async`, and this cost a debugging round.**
  The native side evaluates `window.GrandLineWhiteboard.<name>(id, payload);` as an expression
  statement, and `evaluateJavaScript` fails an expression whose value is a `Promise` with "returned a
  result of an unsupported type" - which reaches the caller as a bridge failure *before* the real
  reply arrives, so a working export looked broken.
  The entry point is now a plain method that starts `exportImageAsync` and returns nothing.
  **Any future bridge command doing async work needs the same shape.**
- **GL-09: both halves are gated, with a case each.**
  `screencapture -i` draws its crosshair over the whole *display*, above this app's own lock overlay,
  and the chord lives in the File menu, which no overlay covers - so a locked app could otherwise be
  made to grab any pixel on screen and put it on the clipboard.
  `.screenCapture` and `.whiteboardCopy` are separate `AppLockedSurface` cases per that file's own
  header rule, and each was confirmed to fail by name with the *other* gate still in place.
- **⌘⇧S, not the mockup's ⌘⇧5.**
  ⌘⇧5 belongs to macOS's Screenshot app system-wide, so an app menu item declaring it would never
  fire - a dead menu item of exactly the kind the duplicate-chord rule exists to prevent, with the
  system rather than a sibling item as the winner.
  ⌘⇧S was checked free against `buildMenu`'s own chords (⌘⌃S is Show Hosts).
  Copy Board as Image gets a menu item and no chord: the header button is the discoverable copy
  action and every ⌘⇧ letter that reads as "copy" is taken.
- **What was NOT verified, plainly.**
  The actual system region drag cannot run in CI or from an agent session - it needs a captain to
  drag a rectangle - so `ScreenRegionCapture.capture` is built with the subprocess behind an
  injectable `Runner` and everything on both sides of that one call is covered.
  `FM_RUN_SCREEN_CAPTURE_ANNOTATE_TESTS` (CI's blocking lane) covers the decision, the intake, the
  encode and the placement maths; `FM_RUN_WHITEBOARD_CAPTURE_VIEW_TESTS` (`NEEDS_SESSION`) drives a
  real Excalidraw canvas with an injected capture and **pixel-samples the flattened PNG** for the
  fixture's own colour - which is the only check that can tell a working export from one rendering
  a broken placeholder, confirmed by dropping the `files` from the payload and watching it fail
  alone while everything else still passed.
  The live half - the crosshair, the shutter, the real clipboard - is the captain's own check.

## The empty-board card is gone (`fm/grandline-popover-redesign`)

The captain did not want R4-UX-07's "A blank board" empty state over a new board.
The Whiteboard now opens straight onto an empty canvas, and the subtitle no longer says "An empty board".
The example-diagram action went with the card, since the card was its only entry point.
`WhiteboardViewSelfTest` now asserts that nothing covers the ready canvas.

## From image and the saved boards (`fm/grandline-whiteboard-from-image`)

The bar gained a third way to draw: **From image**, between From text and Generate.
The captain chooses, pastes or drops a screenshot of a diagram, and Claude redraws it as ordinary editable elements.
The same branch added the board list the captain asked for in the middle of the task, so every board is now kept.

### From image

- **The picture travels on stdin, never in argv and never through a file.**
  `claude -p` takes an image only as a content block inside a `stream-json` user message.
  Measured against claude 2.1.345: `--input-format stream-json` is refused unless the output is `stream-json` too, and `-p` then also needs `--verbose`.
  The last line of that output is the same `result` object the `json` envelope prints, so `ClaudeOneShot.parse` reads both unchanged.
  `ClaudeOneShot.run` grew an `images:` parameter, and `--tools ""` stays on.
  `WhiteboardImageSelfTest` proves it from inside a fake `claude` that writes down its own argv and stdin.
- **Intake.** A file must conform to `public.image` and be under 20 MB.
  The picture is shrunk so its long edge is at most 1568 pixels, through the F15 capture encoder.
  It is sent as PNG, falling back to JPEG when the PNG is over 3.75 MB, and refused below 32 pixels.
  The clipboard is asked `CredentialVaultClipboard.isConcealed` before anything is read from it.
- **"No diagram" is an answer, not a parse error.**
  The prompt asks for `NO_DIAGRAM` when there is nothing to draw, and the popover says so plainly.
  Measured once against the real model: a screenshot of the Code page's sidebar was redrawn as a wireframe rather than refused, which is a fair reading of a UI screenshot.
- **Cancel** terminates the `claude` child through `SubprocessCancellation`, and a reply that arrives after a Cancel is ignored by a run counter.
- **Drops.** A screenshot dropped on the From image button opens the popover with it loaded.
  `HelmButton+DropTarget.swift` adds that as an opt-in, because the button must stay a plain `HelmButton` to fold inside the page bar's segment capsule.
  A screenshot dropped on the canvas itself keeps Excalidraw's own behaviour and becomes a picture, which was the captain's call.
- **The privacy note** is in the button's tooltip and on the popover's face, both in `AITransparency.willSendToClaude("the image")`.
  The page banner is unchanged.
- **The recorded answer.** The suites never call the model.
  `WhiteboardImageSelfTest.recordedReply` is one real reply to this app's prompt for the sample architecture diagram, and it reproduced all five boxes, their colours and the five bound arrows.

### Saved boards

- **Every board is a standard `.excalidraw` file** under `whiteboards/boards/` in the data folder (`FM_WHITEBOARD_DIR`), with `index.json` beside them holding names and dates.
  Excalidraw itself can open the files.
  Nothing syncs them, and a `.glbackup` carries them as the Whiteboards section.
- **Nothing to migrate.** Before this branch a board lived only in the web view's memory, so no earlier build wrote one anywhere.
- **Saving is event-driven.** The page posts `sceneChanged` 400 ms after the last element edit.
  It compares the sum of the elements' `version` counters, so pointer moves, selection and scrolling post nothing.
  The history then reads the scene with `getScene` and writes it.
  An empty new board is never written, and a save with no edit in it is skipped, so viewing a board does not move its "Edited" time.
- **Switching boards is ordered.** Open, New and Delete go through one serial queue in `WhiteboardBoardHistory`, and the board on the canvas is saved before the canvas changes.
  `setScene` loads a board as `CaptureUpdateAction.NEVER` and clears the undo history, so ⌘Z after opening a board cannot walk back into the previous one.
- **A fresh diagram never overwrites a saved board.**
  From text, From image or a first Generate set to replace the board start a new board when the one showing is saved and has something on it.
  A Generate refinement still edits its own board.
- **Names** come from the image's file name, the Generate description, or the board's top-left-most text.
  The text is Excalidraw's `originalText`, because a label's `text` carries the wrap's line breaks (a box labelled "Second board" read as "Second").
  A rename is the captain's own and is never replaced.
- **Delete** asks first, moves the file to `trash/`, and offers Undo.
  The file is removed when the Undo offer ends, and anything a crash leaves in `trash/` is cleared at the next launch.
- **GL-01 and GL-21.** An unreadable `index.json` is moved aside and the list is rebuilt from the files.
  A scene file the index does not name is listed as "Recovered board".

### What was not verified

- **Undo is not one step for any of the three ways to draw.**
  `loadScene` calls `updateScene` without `captureUpdate`, which Excalidraw 0.18.1 records as `EVENTUALLY`.
  This was read from the 0.18.1 types and source, not measured, and From image matches the other two paths rather than fixing all three.
- **The drop on the button and the system file panel** need real event dispatch, and were checked by reading the wiring only.
- **The last 400 ms of edits before quitting** are not saved, because the save is asynchronous through the web view.

## Boards sync to the config repository (`fm/grandline-whiteboard-config-sync`)

The captain asked for the saved boards to sync to `manjesh-config`, the way Tasks and Runbooks already do.
Before this branch the boards lived only in `whiteboards/` on one Mac.

### The mechanism is the existing one

- **`WhiteboardGitSync` reuses everything `ShiftGitSync` already owns.**
  The same clone (`ShiftGitSync.shared.workingTree`), the same serial queue, the same `Subprocess.git` auth through `DocsSyncSource.ghAuthToken`, the same `ConfigRepoPrivacy` gate, the same `DotfilesSecretScan` and the same quit-time flush budget.
  It never pulls on its own.
  `ShiftGitSync` pulls at launch and every five minutes, and this class runs a pass after each pull that changed the tree (`observeRemoteChanges`).
- **The local folder stays the source of truth.**
  A save is still one synchronous file write.
  A pass is debounced 3 seconds after the last edit and runs on the git queue.
  Only applying another Mac's boards touches the main thread, and that is one file write per board.
- **Layout in the repository** is `GrandLineDocs/whiteboards/boards/<id>.excalidraw` plus `<id>.json` (name, pin, dates, a revision and the scene's SHA-256), and `deleted/<id>.json` for a delete.
  `index.json`, `thumbs/`, `trash/` and the open board never leave the Mac.
- **The commit message names a count, never a board**, and the log lines carry ids and sizes only.

### Deciding each board

`WhiteboardSyncPlanner` is a pure function over the local folder, the clone, and `sync-state.json` (this Mac's record of the version it last agreed on for each board).
It is the whole conflict policy, and `WhiteboardGitSyncSelfTest` covers it row by row.

- **Every write carries a revision one past the highest seen.** Revisions only grow, so a lower revision in the clone is a revert and this Mac's copy goes back over it.
- **A delete is a tombstone** with its own revision, not a missing file.
  A board missing from the clone with no tombstone is exported again, and a board missing locally with no delete asked for is imported again.
  So a lost file can only bring a board back, never delete one everywhere.
  Tombstones are pruned after 180 days (GL-35).
- **A delete is recorded before the file moves** (`noteLocalDelete`), so no pass can read the folder without the board and without the delete.
  Undo before the pass leaves the repository as it was.
  Undo after the push exports the board over its tombstone, so it comes back on every Mac.
- **An edit wins over a delete.** A board edited here after another Mac deleted it comes back everywhere.
  A board deleted here after another Mac edited it is imported again rather than dropped.
- **Both Macs changing a board's scene keeps both.**
  The other Mac's version becomes "<name> (conflict copy)" as a new board, and this Mac's goes over the original.
  A rename on one Mac and a pin on the other merge field by field.
- **The board on the canvas follows.** Replaced by another Mac and untouched, it reopens with the new version.
  Replaced while the canvas holds an unsaved edit, the edit is saved as a conflict copy rather than over the other Mac's version (`WhiteboardBoardStore.syncRevisions`).
  Deleted elsewhere while untouched, the canvas goes blank.
- **What is not sent is said.** A board over 10 MB, or one the secret scan holds back, stays on this Mac, and the footer reads "N boards not synced" with each name and reason in the tooltip.
  The secret scan strips embedded images' base64 first, because a picture's base64 can contain `AKIA`.

### The switch and the footer

- **Settings › Backup & Restore › Sync whiteboards to GitHub**, on by default, stored inverted as `fm.whiteboardSyncDisabled` so a missing key means on.
  Off cancels a waiting pass and leaves the boards where they are, here and in the repository.
- **The board list's footer shows the sync's real state** (`WhiteboardSyncFooter`): checking, syncing soon, syncing, synced, waiting to merge, offline, failed, or sync off.
  GL-14: only a pass that pushed, or found nothing to push, reads "Synced to GitHub".
- **A `.glbackup` still carries the folder**, minus `sync-state.json`, which describes this Mac's clone and means nothing on another.
  `BackupCoverage` lists the repository folder as the Whiteboards module's second storage location.

### A hazard found and left alone

`ShiftGitSync` merges diverged history with `-s ours` and then takes the remote side only for `personal-tasks` paths.
So the other Mac's changes in any other `GrandLineDocs` folder are dropped from the merged tree.
Fixing that is a change to Shift's sync and was out of scope.
The whiteboard format is built to survive it: the next pass on each Mac sees its own boards missing from the clone with no tombstone, and exports them again.
`checkRevertHeals` reproduces the `-s ours` merge against a real bare repository and asserts both Macs end with both boards.

### What was not verified

- **Nothing was pushed to the real `manjesh-config`.** Every check runs against a disposable bare repository in a temporary folder, and `WhiteboardGitSync.shared` is `nil` in any self-test process.
- **The footer's look** was not rendered. Its strings and tints are asserted, and the footer component is the one Code Preview already uses.
- **The quit flush's 3 second budget** was measured only against a local bare repository, not over the network.
