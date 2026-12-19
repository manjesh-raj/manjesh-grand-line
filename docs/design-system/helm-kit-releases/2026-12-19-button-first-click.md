# 2026-12-19 - A button can decline the click that raises its window

Vegapunk's merge card (Phase 4) merges a pull request on one deliberate click.
AppKit's buttons take the first click on a window in the background, so the click meant to bring Grand Line forward could also have merged.

- `HelmButton` 1.6.0 → 1.7.0 (minor): `takesFirstClick`, on by default. Turned off, the first click on a window in the background only brings the window forward.
