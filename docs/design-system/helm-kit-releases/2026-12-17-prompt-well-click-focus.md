# 2026-12-17 - A click anywhere in a prompt well focuses it

The captain needed four or five clicks to get from the terminal into SRE Lead's composer (`fm/grandline-sre-lead-redesign`, phase 1).
Only 38% of the well was its text view, and a click on its padding, its ❯ prompt or its placeholder did not focus it.

- `HelmPromptWell` 1.0.0 → 1.0.1 (patch): the well answers its own hit test, so a click anywhere in it reaches the text view, except one on an enabled control with an action (the send button, Compose's footer buttons) or on the scroller.
