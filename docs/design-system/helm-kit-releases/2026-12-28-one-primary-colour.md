# 2026-12-28 - One primary colour per theme

The 2026-12-23 full-app review's UI findings, fixed in one pull request.
FA-UI-11 found three primary button colours on one theme: "New task" blue, "Add credential" amber, and the task sheet's Create Task rose.
Every sheet that named no hue also took `HelmFormSheet`'s rose default, so Plan my day and DevOps Hub confirmed in Tasks' colour.
FA-UI-01 found the toolbar's crumb clipped under the sidebar on every page.
FA-UI-02 found the toolbar's hover highlights overlapping their neighbours with names on.
FA-UI-03 found the sidebar's list ending on a group heading hidden behind the pinned Settings row.

- `HelmButton` 1.6.0 → 1.7.0 (minor): `fillsWithDomainHue`, off by default. A `.primary` button paints the theme's one primary colour whatever `domainHue` it is handed, and only a hero surface that sets the option keeps its hue (the lock screen and the menu-bar lock). Add credential, the credential inspector's Edit, Review's Merge and the focus timer's Finish lose their page hue.
- `HelmFormSheet` 1.2.0 → 1.2.1 (patch): Save is the theme's primary colour. The sheet's hue stays on its ribbon and its fields' focus rings.
- `WorkspaceToolbar` 4.0.0 → 4.0.1 (patch): the crumb sits in its own host, a page gutter clear of the sidebar's edge, so it is never drawn under the sidebar. A glyph button measures the toolbar's real slot padding rather than assuming it.
- `WorkspaceSidebar` 4.1.0 → 4.1.1 (patch): the list fades at its foot rather than cutting a row, and it never ends on a group heading with no rows under it.
