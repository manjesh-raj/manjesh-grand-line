# 2026-12-12 - Hero and card text wraps instead of being cut

FR5-UI-06 of full review 5: text was cut with an ellipsis in heroes and cards that had room for it.

- `HelmHeroColumn` 1.8.0 → 1.8.1 (patch): a hero's headline and body wrap and are never cut at a line count; a panel's words wrap at the room its trailing column really leaves, and that column keeps its own width instead of taking the panel's slack; a band's ring caption is drawn at the width it wraps at and takes up to three lines.
- `HelmHeroRow` 1.0.0 → 1.0.1 (patch): a plain title or subtitle wraps to a second line at the row's width rather than losing its end; a code subtitle keeps its own truncation.
- `HelmModuleCard` 2.0.1 → 2.0.2 (patch): a `.note` body takes up to four lines by default, not two, and a `.heroSplit` note wraps at its report column rather than the whole card body.
