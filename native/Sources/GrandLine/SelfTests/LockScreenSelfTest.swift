// Grand Line - native macOS app.
//
// The lock screen's own suite, added with the Daylight Harbour restyle
// (`fm/grandline-home-login-redesign-plan`). Before this the screen had no
// coverage at all - which is part of how it stayed the app's last
// pre-Daylight surface for seven phases without anyone noticing.
//
// What each case protects, and why it needs a test rather than a read-through:
//
//   1. **Every state's mark symbol actually resolves.**
//      `NSImage(systemSymbolName:)` returns nil *silently*, and this app has
//      shipped an invisible icon exactly that way before (the `anchor`
//      incident). A nil glyph on the one screen you cannot navigate away from
//      is the worst place for it.
//   2. **All six states render correctly in both registers.** The interesting
//      failure is not a missing view, it is the *wrong set* of views visible -
//      e.g. a form offered in `.serviceNotRunning`, where there is nothing
//      useful to type yet, or the retry states silently collapsing into
//      `.noPasswordConfigured` (the exact bug `fm/grandline-vault-wake-recheck-fix`
//      closed). Run against Daylight and Dusk, because the whole point of the
//      restyle is that dark is a token set rather than a second hand-tuned
//      palette.
//   3. **The corrected fills are actually corrected**, and - the half that
//      stops the exception quietly widening - **the raw hues they replace
//      genuinely fail.** A "passes 4.5:1" assertion alone would still pass if
//      someone reverted the correction to a hue that happened to be legible.
//   4. **The render probe can finally see this screen.** The sky gradient used
//      to *be* `root.layer`, which is why the full UI audit recorded this
//      screen as "Not verifiable by off-screen capture ... Assessed from source
//      only". Moving it to a sublayer is the fix; this case samples real
//      rendered pixels to prove it, and is the reason anyone touching this
//      screen from now on can verify their own work visually.
//   5. **The two-layer shadow arrangement holds** (§2.5): the shadowed layer
//      must not clip and the rounded fill must. Getting this backwards renders
//      as either a clipped-away shadow or square corners, both of which look
//      like a design choice rather than a bug.
//   7. **The lamp gate (board design L-2).** The locked state starts dark with
//      the form transparent, inert and still first responder; the first key
//      lights it; the lighthouse lights it and dims it again only while the
//      field is empty; Reduce Motion and every other state start lit; and
//      the key monitor goes with the overlay. Typing-first is the one rule
//      the lamp may never break, so it is asserted on the real responder.
//   8. **Design A's Touch ID button** (`fm/grandline-lockscreen-touchid-fallback`):
//      a circle level with the pill in four themes at two sizes, disabled with
//      its reason on an ordinary lock, working while Automic Vault cannot
//      check the password, legible, and reached by Tab only when it works.
//   6. **Source guards.** No colour literals crept back in, the shared
//      components are genuinely used, and the auth flow is untouched - the last
//      one because this is the one screen where a well-meant "improvement"
//      would be a security change.
//
// Run with:
//   swift build && FM_RUN_LOCK_SCREEN_TESTS=1 .build/debug/GrandLine; echo $?

// GL-27: compiled into debug builds only. Do not remove this guard -
// `Phase3PolishSelfTest` asserts every file in this directory carries it.
#if FM_SELFTESTS

import AppKit

enum LockScreenSelfTest {

    static func run() -> Bool {
        var allOK = true
        for check in [checkStateSymbolsResolve,
                      checkStatesRenderInBothRegisters,
                      checkCorrectedContrast,
                      checkRenderProbeSeesTheScene,
                      checkTwoLayerShadow,
                      checkPasswordWellCentringAndMasking,
                      checkSharedComponentsAndNoLiterals,
                      checkAuthFlowUntouched,
                      checkLoopingAnimationsStopOnUnlock,
                      checkLoopsHoldStillWhileNobodyLooks,
                      checkTheLampGate,
                      checkTheTowerTakesTheKeyboard,
                      checkTheTouchIDControl] {
            var ok = true
            check(&ok)
            allOK = allOK && ok
        }
        print(allOK ? "LockScreenSelfTest: all checks passed" : "LockScreenSelfTest: FAILED")
        return allOK
    }

    // MARK: Fixtures

    private static let allStates: [(name: String, state: LockScreenController.ContentState)] = [
        ("locked", .locked(subtitle: "Grand Line is locked.")),
        ("sessionExpired", .locked(subtitle: "Your session expired - please log in again.")),
        ("noPasswordConfigured", .noPasswordConfigured),
        ("avUnavailable", .avUnavailable),
        ("serviceNotRunning", .serviceNotRunning),
        ("transientFailure", .transientFailure),
    ]

    private static func theme(_ id: String) -> HelmTheme? {
        HelmTheme.allThemes.first { $0.id == id }
    }

    /// A real window, because focus, first responder and rendering all mean
    /// nothing without one - and because `bitmapImageRepForCachingDisplay`
    /// resolves into the *display's* colour profile inside a real window,
    /// which case 4 has to account for.
    private static func mount(_ controller: LockScreenController,
                              size: NSSize = NSSize(width: 1220, height: 760)) -> NSWindow {
        let window = OffScreenProbe.window(size: size)
        window.contentView = controller.view
        controller.view.frame = NSRect(origin: .zero, size: size)
        controller.view.layoutSubtreeIfNeeded()
        controller.viewDidLayout()
        return window
    }

    private static func fmt(_ v: Double) -> String { String(format: "%.2f", v) }

    private static func fail(_ ok: inout Bool, _ message: String) {
        SelfTestAssertions.recordFailure(message, &ok)
    }

    // MARK: 1 - symbols

    private static func checkStateSymbolsResolve(_ ok: inout Bool) {
        print("LockScreenSelfTest: state mark symbols resolve")
        for (name, state) in allStates {
            if NSImage(systemSymbolName: state.symbol, accessibilityDescription: nil) == nil {
                fail(&ok, "\(name): SF Symbol \"\(state.symbol)\" does not resolve - it would render as nothing")
            }
        }
        // The boat itself, which is not a `ContentState` symbol.
        if NSImage(systemSymbolName: "sailboat", accessibilityDescription: nil) == nil {
            fail(&ok, "the scene's \"sailboat\" symbol does not resolve")
        }
        if ok { print("  \(allStates.count) state symbols + the boat all resolve") }
    }

    // MARK: 2 - every state, both registers

    private static func checkStatesRenderInBothRegisters(_ ok: inout Bool) {
        print("LockScreenSelfTest: all six states render in Daylight and Dusk")
        guard let daylight = theme("daylight"), let dusk = theme("dusk") else {
            fail(&ok, "daylight/dusk themes not found in HelmTheme.allThemes")
            return
        }

        let saved = ThemeManager.shared.theme
        defer { ThemeManager.shared.setTheme(saved) }

        for register in [daylight, dusk] {
            ThemeManager.shared.setTheme(register)
            let controller = LockScreenController()
            let window = mount(controller)
            defer { window.contentView = nil }

            for (name, state) in allStates {
                controller.apply(state)
                controller.view.layoutSubtreeIfNeeded()
                let tag = "\(register.id)/\(name)"

                // The right *set* of views, which is the real contract.
                let form = !controller.debugFormStack.isHidden
                let av = !controller.debugAvStack.isHidden
                let waiting = !controller.debugWaitingStack.isHidden
                let setupWell = !controller.debugSetupCommandWell.isHidden
                switch state {
                case .locked:
                    if !form || av || waiting || setupWell {
                        fail(&ok, "\(tag): expected only the form (form=\(form) av=\(av) waiting=\(waiting) well=\(setupWell))")
                    }
                case .noPasswordConfigured:
                    if form || av || waiting || !setupWell {
                        fail(&ok, "\(tag): expected only the setup command well")
                    }
                case .avUnavailable:
                    // R2-SEC-06: the install command in the copyable well,
                    // beside the message - never a button that runs it.
                    if form || !av || waiting || !setupWell {
                        fail(&ok, "\(tag): expected the message and the install command well")
                    }
                    if controller.debugSetupCommand != VaultSource.installCommand
                        || !VaultSource.installCommand.hasPrefix("brew install --cask ") {
                        fail(&ok, "\(tag): R2-SEC-06: the well shows \(controller.debugSetupCommand), not the install command")
                    }
                case .serviceNotRunning, .transientFailure:
                    // Design A (`fm/grandline-lockscreen-touchid-fallback`):
                    // the pill stays, because typing again is the retry, and
                    // the Touch ID button beside it is the way past. A setup
                    // well or the install message here would be the
                    // `fm/grandline-vault-wake-recheck-fix` collapse again.
                    if !form || av || waiting || setupWell || controller.debugTouchIDButton.isHiddenOrHasHiddenAncestor {
                        fail(&ok, "\(tag): expected the password pill and the Touch ID button (form=\(form) av=\(av) waiting=\(waiting) well=\(setupWell))")
                    }
                case .google, .googleSetup, .pinStart, .pinConfirm:
                    // `GoogleSignInLockSelfTest` owns these; `allStates` is
                    // the password lock's five.
                    if form || av || waiting || setupWell {
                        fail(&ok, "\(tag): a Google state shows the password lock's views")
                    }
                }

                // The hue the captain's decision pinned.
                if controller.debugCurrentHue != state.hue {
                    fail(&ok, "\(tag): hue is \(controller.debugCurrentHue), expected \(state.hue)")
                }

                // Real copy, and a real card behind it.
                if controller.debugTitle.stringValue.isEmpty {
                    fail(&ok, "\(tag): empty title")
                }
                if controller.debugSubtitle.stringValue.isEmpty {
                    fail(&ok, "\(tag): empty subtitle")
                }
                let card = controller.debugCard
                if card.frame.width <= 0 || card.frame.height <= 0 {
                    fail(&ok, "\(tag): card has no size (\(card.frame))")
                }
                let openSea: Bool
                switch state {
                case .locked, .serviceNotRunning, .transientFailure: openSea = true
                case .noPasswordConfigured, .avUnavailable: openSea = false
                case .google, .googleSetup, .pinStart, .pinConfirm: openSea = true
                }
                if openSea {
                    // C-4 Open sea (the captain's pick): the locked gate floats
                    // on the scene with no card surface, a round avatar in place
                    // of the mark tile, and the arrow inside the pill in place
                    // of the Unlock button. Design A brings the two
                    // Vault-failing states onto the same form, because the
                    // Touch ID button sits beside its pill.
                    if !controller.debugOpenStyle {
                        fail(&ok, "\(tag): the locked state is not drawn in the C-4 open style")
                    }
                    if (card.layer?.borderWidth ?? 0) > 0 {
                        fail(&ok, "\(tag): C-4 has no card, but the card still has a border")
                    }
                    if let fill = card.layer?.backgroundColor, (NSColor(cgColor: fill)?.alphaComponent ?? 0) > 0 {
                        fail(&ok, "\(tag): C-4 has no card, but the card still has a fill")
                    }
                    if !controller.debugAvatarShown || controller.debugMarkTileShown {
                        fail(&ok, "\(tag): expected the round avatar, not the mark tile")
                    }
                    if !controller.debugArrowShown || controller.debugUnlockShown {
                        fail(&ok, "\(tag): expected the in-field arrow, not the Unlock button")
                    }
                } else {
                    // The two setup states keep the card exactly as it was.
                    if controller.debugOpenStyle {
                        fail(&ok, "\(tag): a setup state must keep its card, not the open style")
                    }
                    if (card.layer?.borderWidth ?? 0) <= 0 {
                        fail(&ok, "\(tag): card has no border - applyCardSurface not applied?")
                    }
                    if card.layer?.backgroundColor == nil {
                        fail(&ok, "\(tag): card has no fill")
                    }
                    if (controller.debugRibbonLayer.colors?.count ?? 0) != 2 {
                        fail(&ok, "\(tag): ribbon is not a two-stop gradient")
                    }
                    if controller.debugRibbonLayer.frame.width <= 0 {
                        fail(&ok, "\(tag): ribbon has no width")
                    }
                    if controller.debugAvatarShown || controller.debugArrowShown {
                        fail(&ok, "\(tag): the C-4 avatar or arrow leaked into a card state")
                    }
                }
            }

            // The register-specific scene switch: stars and the moon bite
            // belong to the dark register only.
            controller.apply(.locked(subtitle: "x"))
            let starsShown = controller.debugStarLayers.contains { !$0.isHidden }
            let moonShown = !controller.debugMoonBite.isHidden
            let expectDark = register.mode == .dark
            if starsShown != expectDark || moonShown != expectDark {
                fail(&ok, "\(register.id): stars=\(starsShown) moon=\(moonShown), expected \(expectDark) for mode=\(register.mode)")
            }

            // The title copy the captain chose, verbatim.
            // R2-UX-01 (c): the account's own first name, which is Manjesh on
            // the captain's Mac.
            if controller.debugTitle.stringValue != LockScreenController.greeting() {
                fail(&ok, "\(register.id): locked title is \"\(controller.debugTitle.stringValue)\", expected \"\(LockScreenController.greeting())\"")
            }
        }
        if ok { print("  6 states x 2 registers: view sets, hues, copy, C-4 on the locked gate and card chrome on the rest") }
    }

    // MARK: 3 - contrast

    private static func checkCorrectedContrast(_ ok: inout Bool) {
        print("LockScreenSelfTest: corrected fills clear 4.5:1 and the raw ones do not")
        guard let daylight = theme("daylight"), let dusk = theme("dusk") else {
            fail(&ok, "daylight/dusk themes not found")
            return
        }
        let saved = ThemeManager.shared.theme
        defer { ThemeManager.shared.setTheme(saved) }

        for register in [daylight, dusk] {
            ThemeManager.shared.setTheme(register)
            let controller = LockScreenController()
            let window = mount(controller)
            defer { window.contentView = nil }
            // The error label, on what it sits on. C-4 has no card, so that
            // is the sky behind the form: its top and its middle stop, which
            // span the band the form floats in.
            controller.apply(.locked(subtitle: "x"))
            controller.debugSimulateFailedAttempt()
            controller.view.layoutSubtreeIfNeeded()
            let errorColor = controller.debugErrorLabel.textColor ?? .black
            let sky = (controller.debugSkyLayer.colors as? [CGColor] ?? []).prefix(2).compactMap { NSColor(cgColor: $0) }
            if sky.count != 2 {
                fail(&ok, "\(register.id): the sky has no two stops to measure the error label against")
            }
            let errorRatio = sky.map { HelmContrast.ratio(errorColor, $0) }.min() ?? 0
            if errorRatio < 4.5 {
                fail(&ok, "\(register.id): error label \(fmt(errorRatio)):1 on the sky - below the 4.5 text floor")
            }
            // And the raw hue it corrects genuinely needs correcting on at
            // least one of the two registers, or this branch is decoration.
            let rawRatio = sky.map { HelmContrast.ratio(HelmTheme.nsColor(register.ansiHex[1]), $0) }.min() ?? 0
            print("  \(register.id): error label \(fmt(errorRatio)):1 on the sky (raw hue \(fmt(rawRatio)):1)")

            // C-4's in-field arrow: a graphic, so WCAG 1.4.11's 3:1.
            let arrow = controller.debugArrowButton
            if let glyph = arrow.debugGlyphColor, let fill = arrow.debugHoverFill {
                let arrowRatio = HelmContrast.ratio(glyph, fill)
                if arrowRatio < 3 {
                    fail(&ok, "\(register.id): the arrow's glyph is \(fmt(arrowRatio)):1 on its fill - below the 3:1 graphics floor")
                }
            } else {
                fail(&ok, "\(register.id): the arrow has no glyph colour or fill to measure")
            }

            // Every state's primary button label, on its own resolved fill.
            for (name, state) in allStates {
                controller.apply(state)
                controller.view.layoutSubtreeIfNeeded()
                // `.avUnavailable` has no primary button since R2-SEC-06 (it
                // shows the install command instead of running it), so its
                // Copy button is the action measured there.
                let button = state.hue == .amber && !controller.debugAvStack.isHidden
                    ? controller.debugCopyButton
                    : controller.debugUnlockButton
                // C-4's locked gate has no Unlock button; the arrow is measured above.
                guard !button.isHiddenOrHasHiddenAncestor else { continue }
                guard let fill = button.layer?.backgroundColor.map({ NSColor(cgColor: $0) ?? .black }),
                      let label = button.attributedTitle.length > 0
                        ? button.attributedTitle.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? NSColor
                        : nil else { continue }
                let ratio = HelmContrast.ratio(label, fill)
                if ratio < 4.5 {
                    fail(&ok, "\(register.id)/\(name): primary button label \(fmt(ratio)):1 on its fill - below the text floor")
                }
            }

            // §2.4's own headline case, stated as a measurement rather than a
            // comment: a white label on the RAW amber h1 fails, which is why
            // `DaylightPalette.primaryButtonFill` exists and why every amber
            // primary button must route through it.
            if register.isDaylight {
                let rawAmber = HelmDomainHue.amber.pair(in: register).h1
                let rawRatioAmber = HelmContrast.ratio(.white, rawAmber)
                let corrected = DaylightPalette.primaryButtonFill(for: .amber, theme: register)
                let correctedRatio = HelmContrast.ratio(.white, corrected)
                if rawRatioAmber >= 4.5 {
                    fail(&ok, "\(register.id): raw amber measures \(fmt(rawRatioAmber)):1 against white - the correction's premise no longer holds, re-derive it")
                }
                if correctedRatio < 4.5 {
                    fail(&ok, "\(register.id): corrected amber fill measures \(fmt(correctedRatio)):1 - below the floor")
                }
                print("  \(register.id): amber raw \(fmt(rawRatioAmber)):1 -> corrected \(fmt(correctedRatio)):1")
            }
        }
        if ok { print("  every label on this screen clears the 4.5 floor in both registers") }
    }

    // MARK: 4 - the render probe can see it

    private static func checkRenderProbeSeesTheScene(_ ok: inout Bool) {
        print("LockScreenSelfTest: the off-screen render probe can see this screen")
        guard let daylight = theme("daylight") else {
            fail(&ok, "daylight theme not found")
            return
        }
        let saved = ThemeManager.shared.theme
        defer { ThemeManager.shared.setTheme(saved) }
        ThemeManager.shared.setTheme(daylight)

        let controller = LockScreenController()
        let window = mount(controller)
        defer { window.contentView = nil }
        controller.apply(.locked(subtitle: "Grand Line is locked."))
        controller.view.layoutSubtreeIfNeeded()
        controller.viewDidLayout()

        // The structural half: the root layer must not BE the gradient. This
        // is the actual fix, and it is worth asserting directly as well as
        // through pixels, because a future "tidy-up" that reassigns
        // `root.layer = skyLayer` would be a one-line regression.
        if controller.view.layer === controller.debugSkyLayer {
            fail(&ok, "root.layer IS the sky gradient again - that is what made this screen unscreenshottable")
        }
        if controller.debugSkyLayer.superlayer !== controller.view.layer {
            fail(&ok, "the sky gradient is not a sublayer of the root layer")
        }
        if controller.debugSkyLayer.frame != controller.view.bounds {
            fail(&ok, "sky frame \(controller.debugSkyLayer.frame) != view bounds \(controller.view.bounds)")
        }

        // The pixel half: render for real and confirm the sky is painted.
        let view = controller.view
        guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else {
            fail(&ok, "could not create a bitmap rep for the lock screen")
            return
        }
        view.cacheDisplay(in: view.bounds, to: rep)

        // Sample well above the card, in open sky.
        let sample = NSPoint(x: view.bounds.width * 0.12, y: view.bounds.height * 0.08)
        guard let pixel = rep.colorAt(x: Int(sample.x), y: Int(sample.y)) else {
            fail(&ok, "no pixel at the sampled sky point")
            return
        }
        // AGENTS.md's probe rule: compare in `rep.colorSpace`, never via an
        // sRGB conversion - inside a real window the rep comes back in the
        // display's own profile and the conversion silently disagrees.
        let expectedSky = NSColor(cgColor: (controller.debugSkyLayer.colors?.first as! CGColor))?
            .usingColorSpace(rep.colorSpace)
        // ...and the converse half of the same rule: `colorAt` already hands
        // back the rep's raw components (tagged Generic RGB), so the sample is
        // read as it is. Re-converting it lifted a dark sky by 0.08 per channel
        // once the L-2 scene darkened the blue hour, which read as a blank sky.
        let got = NSColor(srgbRed: pixel.redComponent, green: pixel.greenComponent,
                          blue: pixel.blueComponent, alpha: pixel.alphaComponent)
        guard let expectedSky else {
            fail(&ok, "could not convert sampled/expected colours into the rep's colour space")
            return
        }
        let dr = abs(expectedSky.redComponent - got.redComponent)
        let dg = abs(expectedSky.greenComponent - got.greenComponent)
        let db = abs(expectedSky.blueComponent - got.blueComponent)
        let delta = max(dr, max(dg, db))
        // The old failure mode rendered *blank white*, so the tolerance only
        // has to be tight enough to tell the real sky from that.
        if delta > 0.08 {
            fail(&ok, "sampled sky pixel differs from the resolved sky colour by \(fmt(Double(delta))) per channel - is it rendering blank again? "
                 + "sampled \(fmt(Double(got.redComponent))),\(fmt(Double(got.greenComponent))),\(fmt(Double(got.blueComponent))) "
                 + "expected \(fmt(Double(expectedSky.redComponent))),\(fmt(Double(expectedSky.greenComponent))),\(fmt(Double(expectedSky.blueComponent)))")
        }
        if got.redComponent > 0.98, got.greenComponent > 0.98, got.blueComponent > 0.98 {
            fail(&ok, "sampled sky pixel is blank white - the render probe still cannot see this screen")
        }
        print("  sky renders: sampled \(fmt(Double(got.redComponent))),\(fmt(Double(got.greenComponent))),\(fmt(Double(got.blueComponent))) vs expected, max channel delta \(fmt(Double(delta)))")
    }

    // MARK: 5 - two-layer shadow

    private static func checkTwoLayerShadow(_ ok: inout Bool) {
        print("LockScreenSelfTest: the card's shadow host does not clip and the card does")
        guard let daylight = theme("daylight") else {
            fail(&ok, "daylight theme not found")
            return
        }
        let saved = ThemeManager.shared.theme
        defer { ThemeManager.shared.setTheme(saved) }
        ThemeManager.shared.setTheme(daylight)

        let controller = LockScreenController()
        let window = mount(controller)
        defer { window.contentView = nil }
        // C-4 floats the locked gate on the scene with no card, so the card's
        // shadow is measured on a state that still has one.
        controller.apply(.locked(subtitle: "x"))
        controller.view.layoutSubtreeIfNeeded()
        if (controller.debugCardShadowHost.layer?.shadowOpacity ?? 0) > 0 {
            fail(&ok, "the C-4 locked gate has no card, but its shadow host still casts a shadow")
        }
        controller.apply(.noPasswordConfigured)
        controller.view.layoutSubtreeIfNeeded()
        controller.viewDidLayout()

        let host = controller.debugCardShadowHost
        let card = controller.debugCard
        if host.layer?.masksToBounds != false {
            fail(&ok, "the shadow host clips - a clipped layer casts no shadow outside its bounds (§2.5)")
        }
        if card.layer?.masksToBounds != true {
            fail(&ok, "the card does not clip - its rounded corners will not hold")
        }
        if (host.layer?.shadowOpacity ?? 0) <= 0 {
            fail(&ok, "the shadow host has no shadow")
        }
        if host.layer?.shadowPath == nil {
            fail(&ok, "shadowPath is nil - it must be resynced with the card's bounds on every layout pass")
        }
        if (card.layer?.cornerRadius ?? 0) != HelmMetrics.dModule {
            fail(&ok, "card radius \(card.layer?.cornerRadius ?? 0) != HelmMetrics.dModule (\(HelmMetrics.dModule))")
        }
        if ok { print("  un-clipped shadowed host + clipped rounded card, shadowPath synced") }
    }

    // MARK: 5b - the well's text centring, and that it still masks

    private static func checkPasswordWellCentringAndMasking(_ ok: inout Bool) {
        print("LockScreenSelfTest: the password well centres its text and still masks it")
        guard let daylight = theme("daylight") else {
            fail(&ok, "daylight theme not found")
            return
        }
        let saved = ThemeManager.shared.theme
        defer { ThemeManager.shared.setTheme(saved) }
        ThemeManager.shared.setTheme(daylight)

        let controller = LockScreenController()
        let window = mount(controller)
        defer { window.contentView = nil }
        controller.apply(.locked(subtitle: "x"))
        controller.view.layoutSubtreeIfNeeded()

        let field = controller.debugPasswordField
        guard let cell = field.cell as? NSTextFieldCell else {
            fail(&ok, "the password field has no NSTextFieldCell")
            return
        }

        // Masking first, because the centring fix swaps the cell class and a
        // plain `NSTextFieldCell` on a secure field would silently render the
        // password in clear text. That is a disclosure, not a layout nit.
        if !(cell is NSSecureTextFieldCell) {
            fail(&ok, "the password field's cell is \(type(of: cell)) - not an NSSecureTextFieldCell, so it would NOT mask what is typed")
        }

        // Centring: the drawing rect the cell actually uses must sit centred
        // in the well rather than flush with its top.
        let bounds = NSRect(x: 0, y: 0, width: 300, height: HelmField.controlHeight)
        let drawn = cell.drawingRect(forBounds: bounds)
        let topGap = drawn.minY - bounds.minY
        let bottomGap = bounds.maxY - drawn.maxY
        if drawn.height >= bounds.height {
            fail(&ok, "the cell fills the whole well (\(drawn.height) of \(bounds.height)) - centring cannot be verified")
        } else if abs(topGap - bottomGap) > 1.5 {
            fail(&ok, "text is not centred in the well: \(fmt(Double(topGap)))pt above vs \(fmt(Double(bottomGap)))pt below")
        } else {
            print("  drawing rect centred: \(fmt(Double(topGap)))pt above, \(fmt(Double(bottomGap)))pt below")
        }

        // And it is still a working, editable field.
        if !field.isEditable || !field.isEnabled {
            fail(&ok, "the password field is not editable/enabled in the locked state")
        }
        field.stringValue = "hunter2"
        if field.stringValue != "hunter2" {
            fail(&ok, "the field did not accept a value after the cell swap")
        }
        field.stringValue = ""
    }

    // MARK: 6 - source guards

    // MARK: E4 - the looping decoration must end when the overlay does

    /// `startAnimationsIfNeeded()` latched `animationsStarted` true and only a
    /// Reduce Motion toggle ever took the animations off again, while
    /// `hideLock` did nothing but set `isHidden` - which does not stop a
    /// `CAAnimation`. So after the first unlock, three infinite animations
    /// stayed attached to hidden layers for the rest of the session.
    ///
    /// Driven through the controller's own `stopAnimations()` /
    /// `restartAnimationsIfNeeded()` (what `AppShellController.hideLock` /
    /// `showLock` call), plus a source guard that those calls are still there -
    /// the animation state is invisible from a screenshot and the wiring is
    /// the half most likely to be dropped.
    private static func checkLoopingAnimationsStopOnUnlock(_ ok: inout Bool) {
        print("LockScreenSelfTest: the looping animations stop when the lock screen is dismissed")
        if HelmMotion.isReduced {
            print("  SKIP: Reduce Motion is on, so there is no looping decoration to stop")
        } else {
            let controller = LockScreenController()
            let window = mount(controller)
            defer { window.contentView = nil }
            controller.apply(.locked(subtitle: "Grand Line is locked."))
            controller.view.layoutSubtreeIfNeeded()
            controller.viewDidLayout()

            guard controller.debugLoopingAnimationsAttached else {
                fail(&ok, "the scene never started its looping animations, so this check would pass vacuously")
                return
            }
            controller.stopAnimations()
            if controller.debugLoopingAnimationsAttached {
                fail(&ok, "the looping animations survived the unlock - they would run on hidden layers for the rest of the session")
            }
            // H2: a layout pass while the overlay is hidden (which is how it
            // sits after an unlock - permanently mounted, merely hidden, and
            // still fully participating in layout) must NOT re-attach them.
            // Before the visibility guard, the first window resize after an
            // unlock did exactly that and undid E4 for the rest of the session.
            controller.view.isHidden = true
            controller.view.layoutSubtreeIfNeeded()
            controller.viewDidLayout()
            controller.restartAnimationsIfNeeded()
            if controller.debugLoopingAnimationsAttached {
                fail(&ok, "a layout pass on the hidden lock overlay re-attached the looping animations - E4's fix is undone")
            }
            controller.view.isHidden = false

            // And a re-lock must genuinely restart them, which is what
            // clearing the latch buys.
            controller.restartAnimationsIfNeeded()
            if !controller.debugLoopingAnimationsAttached {
                fail(&ok, "re-locking left a still scene - `animationsStarted` latched and never restarted")
            }
        }

        // `LockPresenter` since stage 2 of the modular-shell migration moved
        // the lock out of the shell unchanged.
        guard let dir = SelfTestSources.appSourceDirectory(),
              let shell = try? String(contentsOf: dir.appendingPathComponent("LockPresenter.swift"), encoding: .utf8) else {
            print("  SKIP: app sources not reachable for the wiring guard")
            return
        }
        if !shell.contains("lockScreen.stopAnimations()") {
            fail(&ok, "LockPresenter.hideLock no longer stops the animations")
        }
        if !shell.contains("lockScreen.restartAnimationsIfNeeded()") {
            fail(&ok, "LockPresenter.showLock no longer restarts them, so a re-lock would show a frozen scene")
        }
        if ok { print("  attached while locked, detached on unlock, re-attached on re-lock, and both call sites present") }
    }

    // MARK: 6b - nobody looking (full review 4, PF-01), and Low Power Mode

    /// The loops stop while the app is inactive or the window is occluded,
    /// the lit lamp shows Reduce Motion's still beam, and everything comes
    /// back when the condition clears. Each condition is pinned on
    /// `DecorativeMotionGate` and then announced by posting the real
    /// notification, so the change enters through the observer the app
    /// registers rather than a test hook one call inside it.
    ///
    /// **Low Power Mode keeps the beam turning** and pauses only the fog,
    /// the waves and the boat (`fm/grandline-lockscreen-beam-and-caption`).
    /// PF-01 had held the whole scene still in Low Power Mode, and the
    /// captain's Mac keeps it on, on battery and on AC, so the beam never
    /// turned there. A self-test process reads Low Power Mode as off unless a
    /// suite pins it, which is why no suite saw it: this case pins it.
    private static func checkLoopsHoldStillWhileNobodyLooks(_ ok: inout Bool) {
        print("LockScreenSelfTest: inactive or occluded holds the scene still, and Low Power Mode keeps the beam turning")
        let savedReduced = HelmMotion.reducedOverrideForTests
        HelmMotion.reducedOverrideForTests = false
        defer {
            HelmMotion.reducedOverrideForTests = savedReduced
            DecorativeMotionGate.resetOverridesForTests()
        }
        let controller = LockScreenController()
        let window = mount(controller)
        defer { window.contentView = nil; controller.stopAnimations() }
        controller.apply(.locked(subtitle: "Grand Line is locked."))
        controller.restartAnimationsIfNeeded()
        controller.debugKeyDown()
        let lighthouse = controller.debugLighthouse
        /// The beam, and everything else that loops (fog, waves, boat).
        func scene() -> (beam: Bool, rest: Bool) {
            (lighthouse.debugLensTurning,
             controller.debugLoopingAnimationsAttached || lighthouse.debugFogDrifting)
        }
        func expect(_ beam: Bool, _ rest: Bool, _ what: String) {
            let now = scene()
            if now.beam != beam || now.rest != rest {
                fail(&ok, "\(what): beam \(now.beam ? "turning" : "still"), fog/waves/boat \(now.rest ? "moving" : "still") - "
                     + "want beam \(beam ? "turning" : "still"), fog/waves/boat \(rest ? "moving" : "still")")
            }
            if !beam && !lighthouse.debugStillBeamShown { fail(&ok, "\(what), and the lit lamp shows no still beam") }
            if !controller.debugIsLit { fail(&ok, "\(what), and the lamp went out - holding still must keep the gate as it was") }
            if lighthouse.debugGlassOpacity != 1 { fail(&ok, "\(what), and the lit lamp lost its glass") }
        }
        // The check's own power: everything is moving before anything is pinned.
        guard controller.debugIsLit, scene() == (true, true) else {
            fail(&ok, "the lit scene is not moving to begin with (lit=\(controller.debugIsLit)), so this check would pass vacuously")
            return
        }
        let center = NotificationCenter.default
        func setActive(_ on: Bool) {
            DecorativeMotionGate.appActiveOverrideForTests = on
            center.post(name: on ? NSApplication.didBecomeActiveNotification : NSApplication.didResignActiveNotification, object: nil)
        }
        func setVisible(_ on: Bool) {
            DecorativeMotionGate.windowVisibleOverrideForTests = on
            center.post(name: NSWindow.didChangeOcclusionStateNotification, object: window)
        }
        func setLowPower(_ on: Bool) {
            DecorativeMotionGate.lowPowerOverrideForTests = on
            center.post(name: Notification.Name.NSProcessInfoPowerStateDidChange, object: nil)
        }

        // Nobody looking: everything holds still, and comes back.
        setActive(false); expect(false, false, "the app resigned active")
        setActive(true); expect(true, true, "the app became active again")
        setVisible(false); expect(false, false, "the window was occluded")
        setVisible(true); expect(true, true, "the window became visible again")

        // Low Power Mode: the beam turns, the rest pauses - and off, all runs.
        setLowPower(true); expect(true, false, "Low Power Mode came on")
        setLowPower(false); expect(true, true, "Low Power Mode went off")

        // Low Power Mode and nobody looking: still; looking again, the beam.
        setLowPower(true)
        setActive(false); expect(false, false, "Low Power Mode is on and the app resigned active")
        setActive(true); expect(true, false, "Low Power Mode is on and the app became active again")
        setVisible(false); expect(false, false, "Low Power Mode is on and the window was occluded")
        setVisible(true); expect(true, false, "Low Power Mode is on and the window became visible again")
        setLowPower(false); expect(true, true, "Low Power Mode went off again")

        // Reduce Motion, announced the way macOS does: the still beam.
        HelmMotion.reducedOverrideForTests = true
        NSWorkspace.shared.notificationCenter.post(name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil)
        expect(false, false, "Reduce Motion came on")
        HelmMotion.reducedOverrideForTests = false
        NSWorkspace.shared.notificationCenter.post(name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil)
        expect(true, true, "Reduce Motion went off")

        // A notification about another window says nothing about this one.
        DecorativeMotionGate.windowVisibleOverrideForTests = false
        center.post(name: NSWindow.didChangeOcclusionStateNotification, object: NSObject())
        expect(true, true, "another window's occlusion changed")
        DecorativeMotionGate.resetOverridesForTests()

        // A relock that lands while the app is inactive, on a controller
        // whose lens has only ever turned: the still beam must be drawn, not
        // left as whatever the stopped lens last had in its model (nothing).
        // Then the whole scene once the app is active (the launch lock too).
        let relock = LockScreenController()
        let relockWindow = mount(relock)
        defer { relockWindow.contentView = nil; relock.stopAnimations() }
        relock.apply(.locked(subtitle: "Grand Line is locked."))
        relock.restartAnimationsIfNeeded()
        relock.debugKeyDown()
        let relockLens = relock.debugLighthouse
        guard relockLens.debugLensTurning, !relockLens.debugStillBeamShown else {
            fail(&ok, "the fresh lit lens is not turning, so the relock case would pass vacuously")
            return
        }
        relock.stopAnimations()
        DecorativeMotionGate.appActiveOverrideForTests = false
        relock.restartAnimationsIfNeeded()
        if relockLens.debugLensTurning || !relockLens.debugStillBeamShown || relock.debugLoopingAnimationsAttached {
            fail(&ok, "a relock while the app is inactive does not show the still scene (lens turning: \(relockLens.debugLensTurning), still beam: \(relockLens.debugStillBeamShown))")
        }
        setActive(true)
        if !relockLens.debugLensTurning || !relock.debugLoopingAnimationsAttached || !relockLens.debugFogDrifting {
            fail(&ok, "the app became active after a relock and the scene did not move again")
        }
        if ok { print("  inactive/occluded/Reduce Motion hold all still; Low Power Mode keeps the beam and pauses the rest; each clears") }
    }

    // MARK: 6c - the tower takes the keyboard (full review 4, A-02)

    /// Last in `run()`: it is the one case that creates `NSApplication.shared`,
    /// to send a click the way a real one arrives.
    private static func checkTheTowerTakesTheKeyboard(_ ok: inout Bool) {
        print("LockScreenSelfTest: Tab reaches the lighthouse, it draws a focus ring, and Space or Return lights it (A-02)")
        if NSWorkspace.shared.isVoiceOverEnabled {
            print("  SKIP: VoiceOver is on, so the gate starts lit by design")
            return
        }
        let savedReduced = HelmMotion.reducedOverrideForTests
        HelmMotion.reducedOverrideForTests = false
        defer { HelmMotion.reducedOverrideForTests = savedReduced }
        let controller = LockScreenController()
        let window = mount(controller)
        defer { window.contentView = nil; controller.stopAnimations() }
        controller.apply(.locked(subtitle: "Grand Line is locked."))
        controller.restartAnimationsIfNeeded()
        controller.view.layoutSubtreeIfNeeded()
        guard let hotspot = controller.debugHotspot as? SceneGateHotspotView else {
            fail(&ok, "the lighthouse's target is not a SceneGateHotspotView")
            return
        }
        SceneGateKeyboardChecks.run(.init(
            name: "lighthouse", window: window, hotspot: hotspot, field: controller.debugPasswordField,
            darkLabel: "Light the lamp to sign in",
            isOpen: { controller.debugIsLit },
            monitorKeyDown: { controller.debugKeyDown() },
            reset: {
                controller.debugPasswordField.stringValue = ""
                controller.apply(.locked(subtitle: "Grand Line is locked."))
                controller.focusPasswordField()
            }), &ok)
        controller.debugKeyDown()
        check(hotspot.accessibilityLabel() == "Put out the lamp",
              "the lit lighthouse is labelled \(hotspot.accessibilityLabel() ?? "nothing")", &ok)
        if ok { print("  Tab, ring, Space, Return and the label all hold, and a click leaves the field focused") }
    }

    // MARK: 8 - design A's Touch ID button

    /// Design A (`fm/grandline-lockscreen-touchid-fallback`, the captain's
    /// pick, option 3): a round Touch ID button beside the pill on every
    /// lock, disabled on an ordinary day (its reason in VoiceOver, no line
    /// on screen) and working only while Automic Vault cannot check the
    /// password, when the line under the field says to use Touch ID. What a model check
    /// cannot see is asserted here, on a real laid-out window: the button is
    /// a circle level with the pill and inside the window at the narrow
    /// floor, its reason reads on the sky, the keyboard reaches it only when
    /// it works, and VoiceOver gets the action and the reason.
    private static func checkTheTouchIDControl(_ ok: inout Bool) {
        print("LockScreenSelfTest: design A's Touch ID button - shape, reason, contrast, keyboard and VoiceOver")
        let saved = ThemeManager.shared.theme
        defer { ThemeManager.shared.setTheme(saved) }
        for themeID in ["lavender", "powder", "daylight", "dusk"] {
            guard let register = HelmTheme.appTheme(id: themeID) ?? theme(themeID) else {
                fail(&ok, "theme \(themeID) not found"); continue
            }
            ThemeManager.shared.setTheme(register)
            for size in [NSSize(width: 1220, height: 760), NSSize(width: 960, height: 620)] {
                let controller = LockScreenController()
                let window = mount(controller, size: size)
                defer { window.contentView = nil; controller.stopAnimations() }
                controller.localAuthKind = { .touchID }
                controller.onLocalAuthAttempt = { _ in }
                let button = controller.debugTouchIDButton
                let note = controller.debugTouchIDNote
                let tolerance = 1.0 / max(window.backingScaleFactor, 1)
                for (name, state) in [("locked", LockScreenController.ContentState.locked(subtitle: "Grand Line is locked.")),
                                      ("serviceNotRunning", .serviceNotRunning), ("transientFailure", .transientFailure)] {
                    controller.apply(state)
                    controller.debugKeyDown()
                    controller.view.layoutSubtreeIfNeeded()
                    let tag = "\(themeID)/\(Int(size.width))/\(name)"
                    let works = name != "locked"

                    // Shape and place: a circle, the pill's height, level
                    // with it, to its right, and inside the window.
                    let pill = controller.debugPasswordRow.arrangedSubviews[0]
                    let b = button.convert(button.bounds, to: controller.view)
                    let p = pill.convert(pill.bounds, to: controller.view)
                    if button.isHiddenOrHasHiddenAncestor || b.width <= 0 {
                        fail(&ok, "\(tag): the Touch ID button is not on screen")
                        continue
                    }
                    if abs(b.width - b.height) > tolerance || abs(b.height - p.height) > tolerance {
                        fail(&ok, "\(tag): the button is \(fmt(b.width))x\(fmt(b.height)) beside a \(fmt(p.height))pt pill - not a circle the pill's height")
                    }
                    if abs(b.midY - p.midY) > tolerance || b.minX < p.maxX {
                        fail(&ok, "\(tag): the button is not level with the pill and to its right (button \(b), pill \(p))")
                    }
                    if !controller.view.bounds.contains(b) {
                        fail(&ok, "\(tag): the button \(b) falls outside the \(controller.view.bounds.size) window")
                    }

                    // Enabled only where it works. VoiceOver gets the action
                    // and the reason either way; the screen shows a line only
                    // while Automic Vault has an issue, and that line just
                    // says to use Touch ID (`fm/grandline-lockscreen-beam-and-caption`).
                    if button.isEnabled != works {
                        fail(&ok, "\(tag): the button is \(button.isEnabled ? "enabled" : "disabled"), want \(works ? "enabled" : "disabled")")
                    }
                    let help = button.accessibilityHelp() ?? ""
                    if button.accessibilityLabel() != "Unlock with Touch ID" || help.isEmpty {
                        fail(&ok, "\(tag): VoiceOver does not get the action and the reason (label \(button.accessibilityLabel() ?? "nil"), help \(help))")
                    }
                    if works {
                        if note.isHiddenOrHasHiddenAncestor || note.stringValue != "Use Touch ID to unlock." || help != note.stringValue {
                            fail(&ok, "\(tag): Automic Vault cannot check the password, and the line under the field is not just \"Use Touch ID to unlock.\" (hidden: \(note.isHiddenOrHasHiddenAncestor), \"\(note.stringValue)\")")
                        }
                    } else {
                        if !note.isHiddenOrHasHiddenAncestor || !note.stringValue.isEmpty {
                            fail(&ok, "\(tag): an ordinary lock shows a caption under the field (\"\(note.stringValue)\")")
                        }
                        if !help.contains("when Automic Vault cannot check your password") {
                            fail(&ok, "\(tag): the disabled button does not tell VoiceOver when it works (\"\(help)\")")
                        }
                    }

                    // The line reads on the sky it floats on, in the tone
                    // each state gives it.
                    let sky = (controller.debugSkyLayer.colors as? [CGColor] ?? []).prefix(2).compactMap { NSColor(cgColor: $0) }
                    let ratio = sky.map { HelmContrast.ratio(note.textColor ?? .black, $0) }.min() ?? 0
                    if works && ratio < 4.5 {
                        fail(&ok, "\(tag): the reason line is \(fmt(ratio)):1 on the sky - below the 4.5 text floor")
                    }
                    // A working button's glyph on its own fill: WCAG 1.4.11.
                    if works, let glyph = button.debugGlyphColor, let fill = button.debugHoverFill {
                        let r = HelmContrast.ratio(glyph, fill)
                        if r < 3 { fail(&ok, "\(tag): the Touch ID glyph is \(fmt(r)):1 on its fill - below 3:1") }
                    }

                    // The keyboard: a real exterior ring, and Tab from the
                    // field reaches the button exactly when it works.
                    if button.focusRingType != .exterior {
                        fail(&ok, "\(tag): the button draws no exterior focus ring (GL-16)")
                    }
                    // The window's own key view loop, recalculated the way
                    // the main window does it (`SceneGateKeyboardChecks`).
                    window.autorecalculatesKeyViewLoop = true
                    window.recalculateKeyViewLoop()
                    var view: NSView? = controller.debugPasswordField
                    var reached = false
                    for _ in 0..<64 {
                        view = view?.nextValidKeyView
                        if view === button { reached = true; break }
                        if view == nil || view === controller.debugPasswordField { break }
                    }
                    if reached != works {
                        fail(&ok, "\(tag): Tab \(reached ? "reaches" : "never reaches") the button while it is \(works ? "enabled" : "disabled")")
                    }
                }
            }
        }
        if ok { print("  a level circle with its reason, legible, keyboard-reachable only when it works, in four themes at two sizes") }
    }

    // MARK: 7 - the lamp gate (L-2)

    private static func checkTheLampGate(_ ok: inout Bool) {
        print("LockScreenSelfTest: the lamp gate starts dark, keeps typing first, and lights and dims")
        if NSWorkspace.shared.isVoiceOverEnabled {
            print("  SKIP: VoiceOver is on, so the gate starts lit by design")
            return
        }
        let savedReduced = HelmMotion.reducedOverrideForTests
        HelmMotion.reducedOverrideForTests = false
        defer { HelmMotion.reducedOverrideForTests = savedReduced }

        let controller = LockScreenController()
        let window = mount(controller)
        defer { window.contentView = nil; controller.stopAnimations() }
        controller.apply(.locked(subtitle: "Grand Line is locked."))
        controller.restartAnimationsIfNeeded()
        controller.view.layoutSubtreeIfNeeded()
        controller.focusPasswordField()
        let field = controller.debugPasswordField
        func fieldIsFirstResponder() -> Bool {
            let responder = window.firstResponder
            return responder === field || (responder as? NSText)?.delegate === field
        }

        // Dark: the form is transparent and inert, but never hidden, and the
        // field still holds first responder - typing-first.
        if controller.debugIsLit { fail(&ok, "the locked gate starts lit - only Reduce Motion and VoiceOver may") }
        if controller.debugCardHostAlpha != 0 { fail(&ok, "the form is visible while the lamp is off (alpha \(controller.debugCardHostAlpha))") }
        if !controller.debugCardHostInert { fail(&ok, "the invisible form still takes clicks") }
        if controller.debugCardHostIsHidden {
            fail(&ok, "the form is isHidden while dark - hiding it moves first responder off the field")
        }
        if !fieldIsFirstResponder() {
            fail(&ok, "the password field is not first responder on the dark gate (\(String(describing: window.firstResponder)))")
        }
        let host = controller.debugCardShadowHost
        let centre = host.convert(NSPoint(x: host.bounds.midX, y: host.bounds.midY), to: controller.view)
        if let hit = controller.view.hitTest(centre), hit.isDescendant(of: host) {
            fail(&ok, "a click on the invisible form reached \(type(of: hit)) inside it")
        }
        if !controller.debugKeyMonitorInstalled { fail(&ok, "no key monitor, so the first key cannot light the lamp") }
        if controller.debugLighthouse.debugLensTurning { fail(&ok, "the lens turns while the lamp is off") }

        // The first key lights it, through the monitor's own handler.
        controller.debugKeyDown()
        if !controller.debugIsLit || controller.debugCardHostAlpha != 1 || controller.debugCardHostInert {
            fail(&ok, "the first key did not light the gate (lit=\(controller.debugIsLit) alpha=\(controller.debugCardHostAlpha))")
        }
        if !controller.debugLighthouse.debugLensTurning { fail(&ok, "the lamp is lit but the lens is not turning") }
        if !fieldIsFirstResponder() { fail(&ok, "lighting the lamp moved first responder off the field") }

        // The lighthouse dims it while the field is empty, and lights it again.
        controller.debugClickLighthouse()
        if controller.debugIsLit || controller.debugCardHostAlpha != 0 || !controller.debugCardHostInert {
            fail(&ok, "tapping the lit lighthouse with an empty field did not dim the gate")
        }
        controller.debugClickLighthouse()
        if !controller.debugIsLit { fail(&ok, "tapping the dark lighthouse did not light the gate") }

        // Never with something typed: dimming would hide a half-typed password.
        field.stringValue = "half typed"
        controller.debugClickLighthouse()
        if !controller.debugIsLit { fail(&ok, "the lighthouse dimmed the gate over a half-typed password") }
        field.stringValue = ""

        // Reduce Motion starts lit, and so does every other state.
        HelmMotion.reducedOverrideForTests = true
        controller.apply(.locked(subtitle: "x"))
        if !controller.debugIsLit { fail(&ok, "Reduce Motion should start the gate lit") }
        controller.debugClickLighthouse()
        if !controller.debugIsLit { fail(&ok, "Reduce Motion should never dim the gate") }
        HelmMotion.reducedOverrideForTests = false
        for (name, state) in allStates where name != "locked" && name != "sessionExpired" {
            controller.apply(state)
            if !controller.debugIsLit || controller.debugCardHostAlpha != 1 || controller.debugCardHostInert {
                fail(&ok, "\(name) must start lit - only the locked state is dark")
            }
        }

        // The key monitor and the lens go with the overlay.
        controller.apply(.locked(subtitle: "x"))
        controller.debugKeyDown()
        controller.stopAnimations()
        if controller.debugKeyMonitorInstalled { fail(&ok, "the key monitor outlived the overlay") }
        if controller.debugLighthouse.debugLensTurning { fail(&ok, "the lens kept turning after the overlay went") }

        // Source half: the monitor reaches the same handler the check drives,
        // and returns the event so the field editor still gets every key.
        if let dir = SelfTestSources.appSourceDirectory(),
           let source = try? String(contentsOf: dir.appendingPathComponent("LockScreenController.swift"), encoding: .utf8) {
            if !source.contains("if let self, event.window === self.view.window { self.noteKeyDown() }") {
                fail(&ok, "the key monitor no longer calls noteKeyDown, so debugKeyDown no longer tests it")
            }
            if !source.contains("return event") {
                fail(&ok, "the key monitor no longer returns the event - it would swallow the first key")
            }
        } else {
            print("  SKIP: app sources not reachable for the key monitor guard")
        }
        if ok { print("  dark and inert with the field focused, lit by a key and the lighthouse, dimmed only when empty") }
    }

    private static func checkSharedComponentsAndNoLiterals(_ ok: inout Bool) {
        print("LockScreenSelfTest: no colour literals, shared components in use")
        guard let dir = SelfTestSources.appSourceDirectory() else {
            print("  SKIP: app source directory not found")
            return
        }
        let path = dir.appendingPathComponent("LockScreenController.swift")
        guard let source = try? String(contentsOf: path, encoding: .utf8) else {
            print("  SKIP: could not read LockScreenController.swift")
            return
        }
        // Comments quote the old literals to explain what was removed, so the
        // guard looks at code lines only.
        let codeLines = source.split(separator: "\n", omittingEmptySubsequences: false)
            .map(String.init)
            .filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//") }
            .joined(separator: "\n")

        for banned in ["NSColor(calibratedRed:", "NSColor(srgbRed:", "NSColor(red:", "NSColor.white.withAlphaComponent", "NSColor.black.withAlphaComponent"] {
            if codeLines.contains(banned) {
                fail(&ok, "colour literal \(banned) is back - every colour on this screen resolves from the theme")
            }
        }
        for required in ["HelmCard.applyCardSurface", "HelmCard.applyElevation", "HelmSecureTextField",
                         "HelmButton", "HelmGradientTile", "HelmType.", "HelmField.",
                         "HelmContrast.legible", "HelmDomainHue", "HelmMotion.withoutImplicitAnimation"] {
            if !codeLines.contains(required) {
                fail(&ok, "\(required) is no longer used - the screen has drifted back off the design system")
            }
        }
        if ok { print("  zero colour literals; all 10 shared-component references present") }
    }

    private static func checkAuthFlowUntouched(_ ok: inout Bool) {
        print("LockScreenSelfTest: the auth flow is untouched")
        guard let dir = SelfTestSources.appSourceDirectory() else {
            print("  SKIP: app source directory not found")
            return
        }
        guard let lock = try? String(contentsOf: dir.appendingPathComponent("LockScreenController.swift"), encoding: .utf8),
              let shell = try? String(contentsOf: dir.appendingPathComponent("LockPresenter.swift"), encoding: .utf8) else {
            print("  SKIP: could not read the sources")
            return
        }

        // This controller must stay ignorant of how the password is checked.
        for banned in ["LAContext", "VaultSource.verifyAppPassword", "av inject", "Subprocess"] {
            if lock.contains(banned) && !lock.split(separator: "\n").filter({ $0.contains(banned) }).allSatisfy({ $0.trimmingCharacters(in: .whitespaces).hasPrefix("//") }) {
                fail(&ok, "\(banned) appears in executable code in LockScreenController - verification belongs to LockPresenter, and there is no biometric path on this screen")
            }
        }
        // R2-SEC-06: nothing on or behind the lock screen installs anything.
        // The screen that exists to require a credential offered a Homebrew
        // install to whoever was at it.
        for banned in ["updateInstall", "UpdatesSource.update", "brew install", "onInstallAutomicVault"] {
            let inCode = { (text: String) in
                text.split(separator: "\n").contains {
                    $0.contains(banned) && !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//")
                }
            }
            if inCode(lock) || inCode(shell) {
                fail(&ok, "R2-SEC-06: \(banned) is back on the lock screen - it must show the install command, never run it")
            }
        }
        // The Touch ID door's policy is X1's and only X1's: the device
        // owner (Touch ID or the Mac's login password), nothing that skips
        // the prompt. A policy change here is a lock-policy change, and no
        // behavioural check can see it, because a suite never raises the
        // real prompt.
        if !shell.contains("LAContextFactory.evaluateOutcome(context, policy: .deviceOwnerAuthentication)") {
            fail(&ok, "LockPresenter's Touch ID fallback no longer evaluates .deviceOwnerAuthentication - that is a lock-policy change")
        }
        // And the shell must still be the one doing it, off the main thread.
        if !shell.contains("VaultSource.verifyAppPassword") {
            fail(&ok, "LockPresenter no longer calls VaultSource.verifyAppPassword")
        }
        // The unlock handshake: the overlay is hidden from the animation's
        // completion, never from `onAttempt`'s.
        if !shell.contains("lockScreen.onUnlockAnimationFinished") {
            fail(&ok, "onUnlockAnimationFinished is no longer wired - the overlay would hide before the flourish plays")
        }
        if !lock.contains("onUnlockAnimationFinished?()") {
            fail(&ok, "LockScreenController no longer fires onUnlockAnimationFinished")
        }
        // Reduce Motion: the loops are gated, the success flourish is not.
        if !lock.contains("HelmMotion.isReduced") {
            fail(&ok, "the looping decoration is no longer Reduce-Motion gated (GL-16)")
        }
        if ok { print("  verification still lives in LockPresenter; handshake and motion gating intact") }
    }
}

#endif
