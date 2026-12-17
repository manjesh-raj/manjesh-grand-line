# 2026-12-17 - A split page's divider follows the theme

`fm/grandline-vegapunk-phase0` found the divider beside Vegapunk's list column painted in the previous theme's colour, Dusk's dark hair across Daylight's paper.
AppKit paints a divider in a subview of its own and read the colour again only when that subview's appearance changed, which `applyTheme` does before it sets the colour.
A switch between two palettes of one mode left it unchanged.

- `HelmSplitPage` 2.0.0 → 2.0.1 (patch): `ThemedSplitView` draws its divider itself, so it reads the theme's colour on every draw, and `applyTheme`'s redraw reaches it.
