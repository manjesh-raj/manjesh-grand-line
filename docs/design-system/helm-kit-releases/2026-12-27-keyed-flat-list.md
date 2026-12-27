# 2026-12-27 - A flat list keeps its rows by id

FA-PF-01 of the 2026-12-23 full-app review found the Vegapunk desk rebuilding every row of both cards on each fleet read.
A row that held the keyboard lost it on every read, and a read that changed nothing still drew the whole page twice.
The desk's lists are `HelmFlatList`s, which could only be emptied and filled again.

- `HelmKeyedRows` 1.0.0 → 1.1.0 (minor): three options, all off by default, so the existing callers are unchanged. `separator` gives each row its own hairline, kept by the row's key, with none above the first row unless `separatesFirst`. `tiePriority` sets the width tie's priority, for a list that can span the page (gotcha (13)). `fadesIn` false makes a new row appear at once. A row that moves now provably keeps the keyboard, because it never leaves its stack.
- `HelmFlatList` 1.0.0 → 1.1.0 (minor): `reconcileRows(_:key:make:update:theme:)` keeps rows by id through `HelmKeyedRows`. A row whose id is still there is updated in place and keeps its view, its hover and its focus. The hairlines follow the rows, and a new row appears at once, as `setRows` draws one. A list uses one of the two, never both.
