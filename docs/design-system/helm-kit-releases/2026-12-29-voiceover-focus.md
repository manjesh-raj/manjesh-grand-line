# 2026-12-29 - Where VoiceOver's focus lands

FA-O-04 of the 2026-12-23 full-app review: a VoiceOver pass over the newest surfaces, made checkable.
A Home card stopped Tab twice and the first stop was one VoiceOver could not name, and a card with nothing to open was still a button.

- `HelmModuleCard` 2.0.2 → 2.0.3 (patch): the card is the one key view, and hands VoiceOver the button inside it as the focus, so Tab stops once and VoiceOver reads the card's name. The inner button is a button only while the card opens something.
- `HelmGestureArbitration` 1.0.0 → 1.1.0 (minor): `HoverHighlightView.takesKeyboardFocus`, for a container that takes the focus for its button, and `VoiceOverHasAnotherWay`, for a view that takes a click VoiceOver makes another way (a dimmed backdrop Escape closes), with the reason it gives.
- `Sticky Board (page)` 1.2.0 → 1.2.1 (patch): the board's note count is static text to VoiceOver. It had been forced to be an element with no role.
