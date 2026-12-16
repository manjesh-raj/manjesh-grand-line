# 2026-12-15 - A button can take a drop

The Whiteboard's From image takes a screenshot dropped on its toolbar button (`fm/grandline-whiteboard-from-image`).

- `HelmButtonDropHandler` none → 1.0.0 (new): an opt-in drop target on a `HelmButton`, in an extension of its own. The page says which pasteboard types it accepts and what a drop does. A button without a handler registers for no drag types, so every other button is unchanged.
