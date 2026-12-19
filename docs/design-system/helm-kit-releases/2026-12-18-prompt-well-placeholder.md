# 2026-12-18 - A prompt well's text and placeholder fit the field they are in

`fm/grandline-vegapunk-phase3` rendered Vegapunk's message box off screen and found two faults in the well under it.
The text view was made 200pt wide, and its autoresizing mask added every width the clip view grew to from zero on top of that.
So a long line wrapped 200pt past the field's edge, and the field scrolled sideways to keep the cursor in view, cutting off the start of every line.
The placeholder was fitted from the text view's width during the well's own `layout()`, before the text view was resized, so the box's 540pt field showed "press i to write a mess…".

- `HelmPromptWell` 1.0.1 → 1.0.2 (patch): the text view is kept exactly as wide as the clip view, and the placeholder is fitted again whenever the text view's frame changes.
