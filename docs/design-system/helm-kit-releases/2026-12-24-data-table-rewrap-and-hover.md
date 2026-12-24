# 2026-12-24 - A data table re-wraps after its column moves, and tracks the pointer from the start

FA-P-01 of the 2026-12-23 full-app review asked for a clean tree to pass locally on the macOS the dev Mac runs.
On macOS 27 two window-backed suites failed on a clean `main` in this table, and the register in `native/CI-FLAKES.md` had both suites as unnamed flakes on CI's macOS 15.

Health's services table wrapped "Writes Connections and Tasks to disk" at 636pt inside a 315pt label, so the row was one line tall and its text was cut (`FM_RUN_MAIN_SPLIT_SHELL_PANES_TESTS`, FR5-UI-06).
A title cell took its wrap width from the column when it was configured, and a later column change re-measured the row heights without configuring the cells again.

The Hosts table had no tracking area at all (`FM_RUN_PAGE_REDESIGNS_TESTS`), so no row could show hovered.
The area was added only in `updateTrackingAreas`, which macOS 27 did not call for a window that was never ordered in.

- `HelmDataTable` 1.2.0 → 1.2.1 (patch): after its columns change width, each loaded title cell wraps its second line at the new width. The pointer-tracking area is added once, when the tracking view is made, and `.inVisibleRect` keeps it on the visible rect, so it no longer waits for `updateTrackingAreas`.
