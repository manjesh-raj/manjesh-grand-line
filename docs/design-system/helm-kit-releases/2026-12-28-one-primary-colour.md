# 2026-12-28 - One primary colour per theme

The 2026-12-23 full-app review's UI findings, fixed in one pull request.
FA-UI-01 found the toolbar's crumb clipped under the sidebar on every page.
FA-UI-02 found the toolbar's hover highlights overlapping their neighbours with names on.
FA-UI-03 found the sidebar's list ending on a group heading hidden behind the pinned Settings row.

- `WorkspaceToolbar` 4.0.0 → 4.0.1 (patch): the crumb sits in its own host, a page gutter clear of the sidebar's edge, so it is never drawn under the sidebar. A glyph button measures the toolbar's real slot padding rather than assuming it.
- `WorkspaceSidebar` 4.1.0 → 4.1.1 (patch): the list fades at its foot rather than cutting a row, and it never ends on a group heading with no rows under it.
