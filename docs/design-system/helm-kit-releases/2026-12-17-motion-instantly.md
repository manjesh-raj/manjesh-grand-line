# 2026-12-17 - A change that must land at once

`fm/grandline-vegapunk-phase0` found the sidebar's squeeze animating its row heights, so a heading was drawn across the row under it.
The fix was a zero-duration `NSAnimationContext` group, and the motion table keeps every UI duration in `HelmMotion`.

- `HelmMotion` 1.0.0 → 1.1.0 (minor): `instantly(_:)` runs a change inside a zero-duration group, so an AppKit change that animates through the current context, such as a view-based table's row heights, lands at once.
