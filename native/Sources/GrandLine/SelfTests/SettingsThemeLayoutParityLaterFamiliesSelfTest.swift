// Grand Line - native macOS app.
//
// The second half of Settings' theme-parity sweep: the page's layout must be
// the same under every theme, and this suite checks the six families added
// after the original seven (Nord, Dracula/Alucard, One, Ayu, Night Owl/Light
// Owl and Oxocarbon, docs/history/44), each against the same reference theme
// the first half uses.
//
// Split from `SettingsThemeLayoutParitySelfTest` by FR5-P-02 of full review
// 5: the whole sweep mounted the page once per theme, took a median 207s on
// CI, and timed out against the runner's 300s per-suite bound on `main` twice
// in ten days (runs 46009137299 and 47775008385). That file holds the
// fixture, the settle, the comparison, the reason each part of it is what it
// is, and the partition both halves assert. Nothing here re-states them.
//
// Window-backed: listed in `NEEDS_SESSION` in `Scripts/run-all-tests.sh`. It
// mounts its windows through `SettingsThemeLayoutParitySelfTest`'s own
// `OffScreenProbe.window`, which is what its `session-not-window` marker says.
//
// Run with:
//   swift build && FM_RUN_SETTINGS_THEME_LAYOUT_PARITY_LATER_FAMILIES_TESTS=1 \
//     .build/debug/GrandLine; echo $?
//
// GL-27: compiled into debug builds only. Do not remove this guard -
// `Phase3PolishSelfTest` asserts every file in this directory carries it.
#if FM_SELFTESTS

import AppKit

enum SettingsThemeLayoutParityLaterFamiliesSelfTest {

    static func run() -> Bool {
        // A suite that changes the active theme must put it back
        // (`Phase3PolishSelfTest.checkSuitesRestoreTheTheme`).
        let savedTheme = ThemeManager.shared.theme
        defer { ThemeManager.shared.setTheme(savedTheme) }

        var allOK = true
        var ok = true
        SettingsThemeLayoutParitySelfTest.checkThePartitionIsExact(&ok)
        allOK = allOK && ok
        ok = true
        SettingsThemeLayoutParitySelfTest.checkFingerprintMatchesAcrossThemes(
            SettingsThemeLayoutParitySelfTest.laterFamilyThemes, label: "the six later families", &ok)
        allOK = allOK && ok
        print(allOK ? "SettingsThemeLayoutParityLaterFamiliesSelfTest: all checks passed"
                    : "SettingsThemeLayoutParityLaterFamiliesSelfTest: FAILED")
        return allOK
    }
}

#endif
