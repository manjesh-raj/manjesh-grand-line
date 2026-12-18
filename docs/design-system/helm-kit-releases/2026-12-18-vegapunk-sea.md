# 2026-12-18 - The sea's loops, and a notice that fits a narrow page

`fm/grandline-vegapunk-phase2` draws Vegapunk's sea, whose brief asked that its motion take its durations from `HelmMotion` only.
Its seven loop periods and its frame-rate cap are named once there, so the scene's own files hold no time.
The same branch measured the page at its 660pt floor.
There, Phase 1's "Answering from Grand Line is off" notice truncated its title to "Answering..." and wrapped its body a word a line beside its button.

- `HelmMotion` 1.1.0 → 1.2.0 (minor): `HelmMotion.Loop` names the periods of the sea's ambient loops (the two lanes, the blink, the listening arcs, the steam, a ship's wake and the beacon ring) and `Loop.frameRate`, the 30 frames a second those slow loops are drawn at.
- `HelmNotice` 1.0.0 → 1.1.0 (minor): where the actions would leave the words less than `minimumTextWidth` (220pt), the actions go under the words, and the title wraps to two lines rather than truncating. A wide notice is unchanged. `isStacked` says which layout is drawn, and the switch is two constraint sets decided by the notice's own width, as `HelmHeroSplitCard` does it.
