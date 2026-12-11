# Contributing

`AGENTS.md` holds the standing rules for changing this code, and `native/README.md` is the front door for building and testing it.
This file covers what those two do not: how big a pull request should be, how a new feature is accepted, and what a second reader of a pull request is for.

## One feature per pull request

A pull request carries one feature, or one fix.
That holds even when several features are planned together or dispatched as one task.
A batch can still be one task, and it lands as several pull requests.

The reason is FR5-P-03 of full review 5.
To clear a review backlog quickly, one pull request carried twelve features (#638, 102 files and 12,896 inserted lines) and another carried 22 UX changes.
Nobody can review that as one change, and nothing in the process accepted each feature on its own.
Every one of the fourteen code-level findings in that review's bugs, performance and security sections was in code #638 added.

## One acceptance step per new feature

A new feature gets one written acceptance step that uses the real thing, not a fixture.
A dev server feature is accepted against a real Vite project.
A calendar feature is accepted against a real calendar, and a reading-list feature against a real reading list of a couple of hundred articles.

Write the step in the feature's `docs/history` entry, in the same "what was not verified" style the rest of that file uses.
Say what the step is, and whether it was done.
If it was not done before the merge, say so plainly, so the second reader below can decide whether it has to be.

The case that shows why: FR5-B-01.
The dev server suite ran a `printf` that printed Vite's banner, so the feature was never loaded against a real dev server before it merged, and hot reload never connected.
One run against a real Vite project would have shown it.

## The second reader

Every pull request gets a second reader before it merges.
The author's own PR body is not that reader, however thorough it is.
Review #2 found three defects that shipped through green CI and a careful PR body (R2-BUG-02, R2-BUG-03 and R2-BUG-05), and a second reader looking at the renders would have caught two of them.

The reader's job is narrow on purpose:

- **Look at the renders.** For a change anyone can see, open each before-and-after render in the PR and judge it as the captain would see it, not as the code says it should look. Things to check are a truncated label, two readings of one number, a pane at the wrong width, and a toast that says something false.
- **Read the "Not verified" list.** Decide whether anything on it is risky enough to verify before merging. If it is, say so on the PR.
- **Do not review the diff line by line.** CI, the source guards and the revert proofs cover that. The reader is there for what those cannot see.

The tour lab makes this a ten-minute task.
A tour (`FM_REVIEW_TOUR`, documented in the README's environment table) mounts the real shell on scratch stores, walks the pages the PR touched and writes one PNG per `render`.
A reader can re-run the PR's own tour against its branch rather than trusting the attached images.

Who counts as a reader:

- the captain;
- for an agent-written PR, a separate agent run in review-only mode, given the PR body and the renders but not the author's conversation.

Record the outcome on the PR, either as a review or as a comment that says what was looked at.
The pull request template's "Second reader" checklist is the place to tick it.
