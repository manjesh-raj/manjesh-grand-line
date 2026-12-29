# 2026-12-28 - Settings rows that say one thing

FA-UX-12 of the 2026-12-23 full-app review: many Settings rows carried a paragraph, and the Menu Bar page's ran to five or six lines with implementation detail such as `LSUIElement`.

- `Settings (page)` 1.1.1 → 1.2.0 (minor): a `SettingsRow` may take `more:`, the rest of what it has to say. The row then shows one sentence of what the captain gets, and a quiet "More" button under it (chevron down, "Less" with a chevron up once open), lined up with the words above it. More opens in a dimmed row too, so a switch can be read about before the one it depends on is turned on. Its accessibility label is "More about <row title>".
- A section foot the split card folds into a row (FR5-UI-08) goes behind that row's More. A section may set `footStaysInSight` for a caveat that must be read without opening anything, and App lock does, for its "windows, not files" line.
- About forty rows across Appearance, Terminal, Capture, Menu Bar, Briefings, Security, Spotlight, Backup and Dictation were rewritten to one sentence plus More. The engineering detail that was dropped is recorded in `docs/history/09-setup-updates-bootstrap.md`.
- Left as they were: the App lock and Google sign-in rows, which belong to FA-UX-01, and the Backup page's coverage list, a read-only inventory whose second sentence is a live count.
