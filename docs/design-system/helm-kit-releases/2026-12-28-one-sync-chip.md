# 2026-12-28 - One way to say where things are saved

FA-UX-03 of the 2026-12-23 full-app review: five phrases described one fact ("saved on this machine", "Saved on this Mac", "local only", "Stored locally", "synced to <repo>"), and Tasks had a sixth set of words in a pill of its own.
Every synced page now shows one chip on its header line, in the toolbar sync item's words.

- `WorkspaceModuleHeader` 2.2.0 → 2.3.0 (minor): a sync chip slot at the start of the page bar's accessory, `setSyncChip(_:)`. The line counts the chip when it decides whether to collapse and how much room the tools have.
- `WorkspaceToolbar` 4.1.0 → 4.2.0 (minor): `syncPanelAnchor`, the sync button while the bar shows it, so a click on a page's chip opens the panel under the toolbar's item.
- `Secrets (page)` 1.1.0 → 1.2.0 (minor): the subtitle and the hero's auto-lock ring no longer say "local only" or "backed up". The header chip says it.
- `Sticky Board (page)` 1.0.0 → 1.1.0 (minor): the subtitle and the case tag's meta line drop their sync phrase. The header chip says it.
- `Settings (page)` 1.1.0 → 1.1.1 (patch): the sidebar footer reads "On this Mac" rather than "Stored locally".
