# 2026-12-07 - Setup's tabs as Console's capsule

The captain asked for the Setup page's section switcher to look like Console's action bar (`fm/grandline-setup-tabs-console-style`).
Setup's four tabs now draw as one `HelmSegmentGroup` capsule of icon-plus-label segments, and every other module keeps the sliding-thumb strip.

- `WorkspacePageTabs` 1.0.0 → 1.1.0 (minor): `setTabs` takes `symbols`, and a module that names a glyph for every tab draws its tabs as the capsule form. The segments are built by `HelmPageToolbar.labeledButton`, the same factory Console's tools use, and the lit tab takes the accent's wash. The folded popup is unchanged.
