<!--
Process issue P3. `~/.claude/CLAUDE.md` has required a Summary and a Reason in
every PR description for a long time and nothing carried the reminder into the
repository, so the two headings below are the template's whole job. Delete any
section that genuinely does not apply rather than leaving it empty.
-->

## Summary

<!-- What changed. -->

## Reason

<!-- Why the change was needed. -->

## Design system

<!--
S01 of the 2026-11-17 UI/UX proposals: each Helm kit component is versioned
in `native/Sources/GrandLine/HelmKitVersion.swift`, with one release file per
change in `docs/design-system/helm-kit-releases/` (rules in
`docs/design-system/helm-kit-versions.md`). One line per component that moved,
or "No design-system change".

Design system: component · before → after · bump
-->

## Verification

<!--
This repository's own house rule (AGENTS.md, "Verification conventions"): say
what you actually ran, and say what you did not.

- A fix gets the revert-and-watch-fail treatment: name the injection, the case
  that failed, and that restoring it made the case pass again.
- Say which suites you ran. A cross-cutting change owes a full local
  `./Scripts/run-all-tests.sh`; a narrow one may name the suites it ran and why
  that was the whole relevant set.
- State what was not verified, in the "Not verified" section below.
  "Verified by `swift build` only", "not reproducible in this sandbox" and
  "the live half is the captain's own check" are all acceptable; implying a
  check that did not happen is not.
-->

## Writes in flight

<!--
FA-P-05 of the 2026-12-23 review: Vegapunk's four defects that no suite
caught were each a state that only exists between two events - a send in
flight, a refresh while typing, a callback during teardown, two renders per
read. For a change that writes to the fleet (a reply to a crewmate, anything
that writes firstmate's state or inbox), answer the three questions below for
each write, and name the check that covers each answer, or say there is none.
Delete this section if the change writes nothing to the fleet.
-->

For each write, while it is still running:

- [ ] The card or page is left and opened again: the write is not sent twice, and the reopened card shows it as in flight or done.
- [ ] A refresh lands: nothing the captain typed is wiped, and the write's result is not overwritten by older data.
- [ ] The page hides or is torn down: the callback does not touch a view that is gone, and the result is not lost.

## Renders

<!--
For anything a person can see: before-and-after renders of each page the
change touches, from the tour lab (`FM_REVIEW_TOUR`) where possible, so the
second reader below can judge them without building the branch.
Write "No visible change" when there is none.
-->

## Not verified

<!--
Everything you did not check, one item per line. The second reader reads this
list and decides whether any of it has to be checked before merge.

Then everything you found and did not fix, each with where it is tracked (an
issue, or a finding in a review report). AGENTS.md: "State what was not fixed,
and where it is tracked."
-->

## Second reader

<!--
R2-PROC-03 of the second full review: a second reader looks at the renders
and the "Not verified" list, not the diff. CONTRIBUTING.md says what that
job is. For an agent-written PR, a separate agent in review-only mode counts.
-->

- [ ] A second reader looked at every render above.
- [ ] A second reader read the "Not verified" list and either accepted it or asked for a check.
