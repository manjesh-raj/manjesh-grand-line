// Grand Line - native macOS app.
//
// GitHub Sync's third kind of tracked repo: a **read-only mirror**.
// `fm/grandline-setup-github-sync-infinitary` added it for
// `manjesh-raj/infinitary-apps`, a private backup of the public
// `infinitary-labs/infinitary-apps`.
// The captain created it on 2026-12-17 with the upstream's main branch and its tags only.
//
// A mirror differs from the other manual-upstream entry (`automic-vault`) in
// two ways, and both are rules rather than preferences:
//
//   1. **It carries main and the tags, and nothing else.** The upstream has
//      thousands of work branches. The mirror must never pick them up, so the
//      sync pushes exactly two things: upstream's default branch onto the
//      mirror's, and the upstream's tags.
//   2. **It is a reference, never a place to work.** Grand Line never creates
//      a branch, a commit or a pull request there. There is no merge path:
//      `GitHubSyncSource.mergeUpstream` refuses a mirror before running
//      anything, and the page never offers one. A mirror with commits of its
//      own reads as diverged, and fixing it is a person's job.
//
// The upstream is untrusted text, so the scratch clone is kept inert:
//
//   - It is cloned with `--no-checkout` and never checked out, so no file
//     from the repository is ever written to disk as a working tree. Nothing
//     there can run: no `.gitattributes` filter, no submodule, no build step.
//   - Every git command in it carries `-c core.hooksPath=/dev/null`, and the
//     clone's own config says the same, so no hook runs. That covers a hook a
//     global `core.hooksPath` would otherwise supply, and the
//     `reference-transaction` hook a plain `git fetch` fires.
//   - Every push is a plain push. Git refuses a non-fast-forward branch
//     update and a moved tag on its own, so nothing on the mirror is ever
//     replaced. `--force` and `+` refspecs are never used here.
//
// The network-free core (`prepareClone`, `read`, `pushInClone`) takes plain
// remote URLs, so `GitHubSyncMirrorSelfTest` runs it against scratch bare
// repositories and never reaches the captain's real GitHub.

import Foundation

enum GitHubSyncMirror {

    // MARK: Git, made inert

    /// Prepended to every git command run in a mirror's scratch clone.
    static let inertOptions = ["-c", "core.hooksPath=/dev/null"]

    private static let gitTimeout: TimeInterval = 600

    private static func runGit(_ args: [String], cwd: URL?, authenticated: Bool) -> SubprocessResult {
        Subprocess.git(inertOptions + args, cwd: cwd,
                       authenticateFor: authenticated ? "https://github.com" : nil,
                       timeout: gitTimeout)
    }

    private static func joined(_ parts: [String]) -> String {
        parts.filter { !$0.isEmpty }.joined(separator: "\n")
    }

    // MARK: The scratch clone

    /// Clones `originURL` into `dir` without a working tree, if it is not
    /// there yet, and then (every time) disables hooks in its config and
    /// points its `upstream` remote at `upstreamURL`. Never re-clones.
    static func prepareClone(dir: URL, originURL: String, upstreamURL: String,
                             authenticated: Bool) -> (ok: Bool, log: String) {
        let fm = FileManager.default
        var log: [String] = []
        if !fm.fileExists(atPath: dir.appendingPathComponent(".git").path) {
            try? fm.createDirectory(at: dir.deletingLastPathComponent(), withIntermediateDirectories: true)
            // `--single-branch --no-tags` for the same disk reason as
            // `ensureManualClone`, and `--no-checkout` so the repository's
            // files never land on disk at all.
            let clone = runGit(["clone", "--no-checkout", "--single-branch", "--no-tags", originURL, dir.path],
                               cwd: nil, authenticated: authenticated)
            log.append(clone.combinedLog)
            guard clone.status == 0 else {
                try? fm.removeItem(at: dir)
                return (false, clone.combinedLog.isEmpty ? "git clone failed" : clone.combinedLog)
            }
        }
        // Persisted as well as passed per command, so a person who runs git
        // by hand in this directory does not run a hook either.
        let hooks = runGit(["config", "core.hooksPath", "/dev/null"], cwd: dir, authenticated: false)
        guard hooks.status == 0 else {
            return (false, joined(log + [hooks.combinedLog, "Could not disable git hooks in the scratch clone"]))
        }
        if runGit(["remote", "set-url", "upstream", upstreamURL], cwd: dir, authenticated: false).status != 0 {
            let add = runGit(["remote", "add", "upstream", upstreamURL], cwd: dir, authenticated: false)
            guard add.status == 0 else { return (false, joined(log + [add.combinedLog])) }
        }
        return (true, joined(log))
    }

    // MARK: Reading the two sides

    struct Reading: Equatable {
        /// Commits on the mirror's branch that upstream's does not have. A
        /// healthy mirror always has zero.
        let localOnly: Int
        /// Commits on upstream's branch the mirror does not have yet.
        let upstreamAhead: Int
        /// Upstream tags the mirror does not have, by name, sorted.
        let missingTags: [String]
        /// Tags on both sides that point at different objects, by name,
        /// sorted. Never pushed over: a moved tag needs a person.
        let movedTags: [String]
    }

    /// Parses `git ls-remote --tags --refs` output into name -> object id.
    static func parseTags(_ output: String) -> [String: String] {
        var tags: [String: String] = [:]
        for line in output.split(separator: "\n") {
            let parts = line.split(separator: "\t", maxSplits: 1)
            guard parts.count == 2 else { continue }
            let ref = String(parts[1])
            guard ref.hasPrefix("refs/tags/") else { continue }
            let name = String(ref.dropFirst("refs/tags/".count))
            guard isSafeTagName(name) else { continue }
            tags[name] = String(parts[0])
        }
        return tags
    }

    /// A tag name this file will put in a refspec. Git's own ref-name rules
    /// already forbid every character rejected here, so a name that fails is
    /// one git could not have created. The check exists because the list
    /// comes off the network, the same reason `GitHubSyncInput` exists.
    static func isSafeTagName(_ name: String) -> Bool {
        guard !name.isEmpty, name.count <= 200, !name.hasPrefix("-"), !name.hasPrefix("/"),
              !name.hasSuffix("/"), !name.hasSuffix(".lock"), !name.contains(".."), !name.contains("@{") else { return false }
        let forbidden = Set(" ~^:?*[\\".unicodeScalars)
        return name.unicodeScalars.allSatisfy { $0.value > 0x20 && $0.value != 0x7F && !forbidden.contains($0) }
    }

    /// Fetches both branches (no tags) and lists both sides' tags, then
    /// counts. Writes nothing anywhere but the scratch clone's own
    /// remote-tracking refs.
    static func read(dir: URL, branch: String, upstreamBranch: String,
                     authenticated: Bool) -> (reading: Reading?, detail: String, log: String) {
        var log: [String] = []
        for (remote, ref) in [("origin", branch), ("upstream", upstreamBranch)] {
            let fetch = runGit(["fetch", "--no-tags", remote, ref], cwd: dir, authenticated: authenticated)
            log.append(fetch.combinedLog)
            guard fetch.status == 0 else { return (nil, "git fetch \(remote) failed", joined(log)) }
        }
        let count = runGit(["rev-list", "--left-right", "--count", "origin/\(branch)...upstream/\(upstreamBranch)"],
                           cwd: dir, authenticated: false)
        log.append(count.combinedLog)
        let counts = count.stdout.split(whereSeparator: { $0 == "\t" || $0 == " " }).compactMap { Int($0) }
        guard count.status == 0, counts.count == 2 else { return (nil, "Could not compare the two branches", joined(log)) }

        var tags: [[String: String]] = []
        for remote in ["origin", "upstream"] {
            let list = runGit(["ls-remote", "--tags", "--refs", remote], cwd: dir, authenticated: authenticated)
            guard list.status == 0 else {
                log.append(list.combinedLog)
                return (nil, "git ls-remote \(remote) failed", joined(log))
            }
            tags.append(parseTags(list.stdout))
        }
        let (mirror, upstream) = (tags[0], tags[1])
        let missing = upstream.keys.filter { mirror[$0] == nil }.sorted()
        let moved = upstream.keys.filter { mirror[$0] != nil && mirror[$0] != upstream[$0] }.sorted()
        let reading = Reading(localOnly: counts[0], upstreamAhead: counts[1], missingTags: missing, movedTags: moved)
        log.append("tags: \(upstream.count) upstream, \(mirror.count) on the mirror, \(missing.count) missing, \(moved.count) moved")
        return (reading, "", joined(log))
    }

    /// The row's detail line for a reading: the branch's state in the same
    /// words every other entry uses, then what is true of the tags.
    static func detail(_ reading: Reading, upstream: String) -> String {
        var text = GitHubSyncStatus.detail(localOnly: reading.localOnly, upstreamAhead: reading.upstreamAhead,
                                           upstream: upstream)
        if !reading.missingTags.isEmpty {
            let n = reading.missingTags.count
            text += ". \(CountWords.counted(n, "tag")) not mirrored yet - the next sync copies "
                + (n == 1 ? "it" : "them")
        }
        if !reading.movedTags.isEmpty {
            text += ". \(CountWords.counted(reading.movedTags.count, "tag")) moved upstream and "
                + "\(reading.movedTags.count == 1 ? "is" : "are") left alone"
        }
        return text
    }

    // MARK: Pushing

    /// Brings the mirror up to date from a scratch clone whose two branches
    /// were just fetched: the upstream tags the mirror is missing are fetched
    /// (never over a local tag), then upstream's branch and those tags are
    /// pushed to the mirror in one plain push. Refuses, pushing nothing, while the mirror has
    /// commits of its own.
    static func pushInClone(dir: URL, branch: String, upstreamBranch: String, reading: Reading,
                            repoFullName: String, upstreamFullName: String,
                            authenticated: Bool) -> GitHubSyncSyncOutcome {
        var log: [String] = []
        guard GitHubSyncInput.isSafeBranch(branch), GitHubSyncInput.isSafeBranch(upstreamBranch) else {
            return GitHubSyncSyncOutcome(ok: false, refusedDiverged: false,
                                         detail: "Refused - a branch name is not safe to pass to git", log: "")
        }
        guard reading.localOnly == 0 else {
            return GitHubSyncSyncOutcome(
                ok: false, refusedDiverged: true,
                detail: "Refused - \(repoFullName) has \(CountWords.counted(reading.localOnly, "commit")) that "
                    + "\(upstreamFullName) doesn't. It is a read-only mirror, so nothing was pushed.",
                log: "",
                problem: mirrorHasOwnCommits(repoFullName: repoFullName, upstreamFullName: upstreamFullName,
                                             branch: branch))
        }
        guard reading.upstreamAhead > 0 || !reading.missingTags.isEmpty else {
            return GitHubSyncSyncOutcome(ok: true, refusedDiverged: false,
                                         detail: "Already in sync with \(upstreamFullName)", log: "")
        }
        // The counts were taken against these same refs, and the push below
        // is not forced, so this cannot change the outcome. It makes the
        // fast-forward an explicit precondition rather than an inference.
        let ancestor = runGit(["merge-base", "--is-ancestor", "origin/\(branch)", "upstream/\(upstreamBranch)"],
                              cwd: dir, authenticated: false)
        log.append(ancestor.combinedLog)
        guard ancestor.status == 0 else {
            return GitHubSyncSyncOutcome(ok: false, refusedDiverged: true,
                                         detail: "Refused - \(upstreamFullName)'s \(upstreamBranch) is not a fast-forward of "
                                             + "\(repoFullName)'s \(branch). Nothing was pushed.",
                                         log: joined(log))
        }
        // Only the tags the mirror is missing, by name. A tag that moved
        // upstream is not missing, so it is never fetched or pushed, and the
        // rest of the sync still goes through. No `+`: a tag the clone
        // already holds is never moved, and git fails the fetch instead.
        let tagSpecs = reading.missingTags.map { "refs/tags/\($0):refs/tags/\($0)" }
        if !tagSpecs.isEmpty {
            let tags = runGit(["fetch", "--no-tags", "upstream"] + tagSpecs, cwd: dir, authenticated: authenticated)
            log.append(tags.combinedLog)
            if tags.status != 0 {
                return tagFetchFailed(tags.combinedLog, log: joined(log),
                                      repoFullName: repoFullName, upstreamFullName: upstreamFullName)
            }
        }
        let push = runGit(["push", "origin", "refs/remotes/upstream/\(upstreamBranch):refs/heads/\(branch)"] + tagSpecs,
                          cwd: dir, authenticated: authenticated)
        log.append(push.combinedLog)
        guard push.status == 0 else {
            return GitHubSyncSyncOutcome(
                ok: false, refusedDiverged: false,
                detail: "Not fully synced - GitHub refused part of the push to \(repoFullName). Nothing was overwritten.",
                log: joined(log),
                problem: GitHubSyncProblem(
                    reason: "Git refused at least one update to \(repoFullName). That happens when the mirror changed "
                        + "on GitHub while the sync ran, or when a tag on the mirror points somewhere else than "
                        + "upstream's. The output names which.",
                    nextStep: "Nothing was overwritten. Check again. A tag that differs has to be fixed by hand.",
                    compareURL: nil))
        }
        return GitHubSyncSyncOutcome(
            ok: true, refusedDiverged: false,
            detail: "Mirrored \(upstreamFullName)'s \(upstreamBranch) and tags to \(repoFullName)",
            log: joined(log))
    }

    private static func tagFetchFailed(_ output: String, log: String,
                                       repoFullName: String, upstreamFullName: String) -> GitHubSyncSyncOutcome {
        let clobber = output.contains("would clobber existing tag")
        return GitHubSyncSyncOutcome(
            ok: false, refusedDiverged: false,
            detail: clobber
                ? "Not synced - \(upstreamFullName) moved a tag Grand Line had already copied. Nothing was pushed."
                : "git fetch of \(upstreamFullName)'s tags failed. Nothing was pushed.",
            log: log,
            problem: clobber ? movedTagProblem(repoFullName: repoFullName, upstreamFullName: upstreamFullName) : nil)
    }

    private static func mirrorHasOwnCommits(repoFullName: String, upstreamFullName: String,
                                            branch: String) -> GitHubSyncProblem {
        GitHubSyncProblem(
            reason: "\(repoFullName) is a read-only mirror of \(upstreamFullName), but its \(branch) has commits "
                + "upstream does not. Grand Line never merges into a mirror or overwrites one.",
            nextStep: "Nothing was changed. Find where those commits came from and reset the mirror's \(branch) "
                + "to upstream's by hand, then Check again.",
            compareURL: nil)
    }

    private static func movedTagProblem(repoFullName: String, upstreamFullName: String) -> GitHubSyncProblem {
        GitHubSyncProblem(
            reason: "\(upstreamFullName) now points a tag at a different commit than the copy already taken. "
                + "Grand Line never moves a tag on \(repoFullName).",
            nextStep: "Nothing was pushed. Decide by hand whether the mirror should follow the moved tag. "
                + "The output names it.",
            compareURL: nil)
    }

    // MARK: The entry points GitHubSyncSource dispatches to

    /// A mirror's check: both default branches from GitHub, then `read`.
    static func check(_ repo: GitHubSyncRepoConfig, upstreamFullName: String) -> GitHubSyncCheckOutcome {
        switch prepare(repo, upstreamFullName: upstreamFullName) {
        case .failed(let detail, let log):
            return GitHubSyncCheckOutcome(status: .checkFailed, upstreamFullName: upstreamFullName, detail: detail, log: log)
        case .ready(let dir, let branch, let upstreamBranch, let prepLog):
            let result = read(dir: dir, branch: branch, upstreamBranch: upstreamBranch, authenticated: true)
            let log = joined([prepLog, result.log])
            guard let reading = result.reading else {
                return GitHubSyncCheckOutcome(status: .checkFailed, upstreamFullName: upstreamFullName,
                                              detail: result.detail, log: log)
            }
            return GitHubSyncCheckOutcome(
                status: .from(localOnly: reading.localOnly, upstreamAhead: reading.upstreamAhead),
                upstreamFullName: upstreamFullName,
                detail: detail(reading, upstream: upstreamFullName), log: log)
        }
    }

    /// A mirror's sync: a fresh `read`, never a stale row, then `pushInClone`.
    static func sync(_ repo: GitHubSyncRepoConfig, upstreamFullName: String) -> GitHubSyncSyncOutcome {
        switch prepare(repo, upstreamFullName: upstreamFullName) {
        case .failed(let detail, let log):
            return GitHubSyncSyncOutcome(ok: false, refusedDiverged: false, detail: detail, log: log)
        case .ready(let dir, let branch, let upstreamBranch, let prepLog):
            let result = read(dir: dir, branch: branch, upstreamBranch: upstreamBranch, authenticated: true)
            guard let reading = result.reading else {
                return GitHubSyncSyncOutcome(ok: false, refusedDiverged: false, detail: result.detail,
                                             log: joined([prepLog, result.log]))
            }
            let pushed = pushInClone(dir: dir, branch: branch, upstreamBranch: upstreamBranch, reading: reading,
                                     repoFullName: repo.fullName, upstreamFullName: upstreamFullName,
                                     authenticated: true)
            return GitHubSyncSyncOutcome(ok: pushed.ok, refusedDiverged: pushed.refusedDiverged, detail: pushed.detail,
                                         log: joined([prepLog, result.log, pushed.log]), problem: pushed.problem)
        }
    }

    /// What `mergeUpstream` answers for a mirror. Nothing is run.
    static func refuseMerge(_ repo: GitHubSyncRepoConfig) -> GitHubSyncSyncOutcome {
        let upstream = repo.manualUpstreamFullName ?? "its upstream"
        return GitHubSyncSyncOutcome(
            ok: false, refusedDiverged: false,
            detail: "Refused - \(repo.fullName) is a read-only mirror of \(upstream). Grand Line never merges into it.",
            log: "",
            problem: GitHubSyncProblem(
                reason: "\(repo.fullName) is a read-only mirror, so Grand Line never adds a commit to it.",
                nextStep: "Nothing was changed. A mirror only ever fast-forwards to \(upstream).",
                compareURL: nil))
    }

    private enum Prepared {
        case ready(dir: URL, branch: String, upstreamBranch: String, log: String)
        case failed(detail: String, log: String)
    }

    private static func prepare(_ repo: GitHubSyncRepoConfig, upstreamFullName: String) -> Prepared {
        guard Subprocess.resolveExecutable("gh") != nil else { return .failed(detail: "'gh' not found on PATH", log: "") }
        guard let origin = GitHubSyncSource.fetchDefaultBranch(repo.fullName) else {
            return .failed(detail: "gh api repos/\(repo.fullName) failed", log: "")
        }
        guard let upstream = GitHubSyncSource.fetchDefaultBranch(upstreamFullName) else {
            return .failed(detail: "gh api repos/\(upstreamFullName) failed", log: origin.log)
        }
        let dir = GitHubSyncSource.localCloneDir(for: repo)
        let clone = prepareClone(dir: dir, originURL: "https://github.com/\(repo.fullName).git",
                                 upstreamURL: "https://github.com/\(upstreamFullName).git", authenticated: true)
        let log = joined([origin.log, upstream.log, clone.log])
        guard clone.ok else { return .failed(detail: "Could not prepare the scratch clone of \(repo.fullName)", log: log) }
        return .ready(dir: dir, branch: origin.branch, upstreamBranch: upstream.branch, log: log)
    }
}
