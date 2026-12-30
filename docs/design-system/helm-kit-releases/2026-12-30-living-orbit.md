# 2026-12-30 - Living Orbit: the sea's new clock

`feature/grandline-vegapunk-water-flow-build` builds the water-flow board's option A for Vegapunk's sea.
The two dashed lanes became three rings with meaning, ships move between them when their state changes, and the water moves.
Every one of those motions takes its time from `HelmMotion.Loop`, so the scene's own files still hold no time.

- `HelmMotion` 1.2.0 → 2.0.0 (major): `Loop.innerLane` (84 s) and `Loop.outerLane` (128 s) were removed with the two-lane layout. `Loop.workingLane` (60 s) is the one lane a ship sails now, and it is the sea's pace, which the captain has not chosen yet. New tokens name the ships' moves between places (`transit`, `arrival`, `departure`), the lights' change of level (`glow`), and the water's loops (`lightPool`, `swellRows`, `current`, `callRing`, `shallows`, `shoreFoam`, `ripple` and `rippleStagger`, `shimmer` and `shimmerStagger`).
