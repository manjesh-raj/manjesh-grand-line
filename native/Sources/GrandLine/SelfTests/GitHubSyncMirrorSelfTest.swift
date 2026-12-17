// Grand Line - native macOS app.
//
// `fm/grandline-setup-github-sync-infinitary`: GitHub sync tracks a ninth
// entry, `manjesh-raj/infinitary-apps`, a read-only mirror of the public
// `infinitary-labs/infinitary-apps` carrying main and tags only.
//
// What this suite pins, and why each half needs real git rather than a fixture:
//
// 1. The catalog entry itself: the ninth repo, its upstream, the mirror flag,
//    and that no other entry became a mirror.
// 2. A mirror sync carries upstream's main and its tags, and nothing else.
//    Upstream's work branches never reach the mirror, a tag that moved
//    upstream is left alone, and a mirror with commits of its own is refused
//    with nothing pushed. These are properties of the git commands, so they
//    run against scratch bare repositories (never the captain's GitHub).
// 3. The scratch clone is inert: it has no working tree, its config disables
//    hooks, and a hook planted in it never runs during a check or a sync.
// 4. Nothing ever merges into a mirror: `mergeUpstream` refuses before
//    running anything, the page offers no action for a diverged mirror, and
//    the bell gives it no "Merge" child.
//
// Headless: real git subprocesses, a real page's `loadView` with no window.
//
// Run with:
//   swift build && FM_RUN_GITHUB_SYNC_MIRROR_TESTS=1 .build/debug/GrandLine; echo $?
//
// GL-27: compiled into debug builds only.
#if FM_SELFTESTS

import AppKit

enum GitHubSyncMirrorSelfTest {

    static func run() -> Bool {
        print("GitHubSyncMirrorSelfTest")
        var ok = true
        checkTheCatalogEntry(&ok)
        checkTagNames(&ok)
        checkTheDetailWords(&ok)
        checkMergeIsRefusedBeforeAnythingRuns(&ok)
        checkASyncMirrorsMainAndTagsOnly(&ok)
        checkAMovedTagIsLeftAlone(&ok)
        checkAMirrorWithItsOwnCommitsIsRefused(&ok)
        checkThePageNeverOffersAMerge(&ok)
        checkTheBellNeverOffersAMerge(&ok)
        print(ok ? "\nGitHubSyncMirrorSelfTest: all checks passed" : "\nGitHubSyncMirrorSelfTest: FAILED")
        return ok
    }

    private static let mirrorName = "manjesh-raj/infinitary-apps"

    private static var mirror: GitHubSyncRepoConfig? {
        GitHubSyncCatalog.repos.first { $0.fullName == mirrorName }
    }

    // MARK: 1 - the catalog

    private static func checkTheCatalogEntry(_ ok: inout Bool) {
        print("\n-- the catalog tracks infinitary-apps as a read-only mirror --")
        let repos = GitHubSyncCatalog.repos
        // Nine since this branch added infinitary-apps; every count and word
        // on Setup's GitHub sync tab is derived from this number.
        check(repos.count == 9, "the catalog has \(repos.count) entries, want 9", &ok)
        check(repos.last?.fullName == mirrorName, "infinitary-apps is the last entry: \(repos.last?.fullName ?? "none")", &ok)
        guard let mirror else {
            fail("\(mirrorName) is not in the catalog", &ok)
            return
        }
        check(mirror.manualUpstreamFullName == "infinitary-labs/infinitary-apps",
              "its upstream is \(mirror.manualUpstreamFullName ?? "nil")", &ok)
        check(mirror.isReadOnlyMirror && !mirror.allowsMergeUpstream, "it is a read-only mirror that never merges", &ok)
        check(GitHubSyncInput.isSafe(mirror), "its names pass the argv gate", &ok)
        check(repos.filter(\.isReadOnlyMirror).map(\.fullName) == [mirrorName],
              "it is the only mirror: \(repos.filter(\.isReadOnlyMirror).map(\.fullName))", &ok)
        let vault = repos.first { $0.name == "automic-vault" }
        check(vault?.manualUpstreamFullName == "automic-vault/automic-vault" && vault?.isReadOnlyMirror == false
                && vault?.allowsMergeUpstream == true,
              "automic-vault is unchanged: still a manual upstream that can merge", &ok)
        // A mirror flag with no upstream would have nothing to mirror.
        check(!GitHubSyncInput.isSafe(GitHubSyncRepoConfig(owner: "manjesh-raj", name: "x", readOnlyMirror: true)),
              "a mirror with no upstream is refused by the argv gate", &ok)
    }

    private static func checkTagNames(_ ok: inout Bool) {
        print("\n-- tag names off the network are checked before they reach a refspec --")
        for name in ["v1.2.3", "release/2026-12", "desktop-v0.4.0-rc.1"] {
            check(GitHubSyncMirror.isSafeTagName(name), "\(name) is accepted", &ok)
        }
        for name in ["", "-v1", "a:b", "a b", "a..b", "a*", "x.lock", "/v1", "a\u{7F}b", "a^{}"] {
            check(!GitHubSyncMirror.isSafeTagName(name), "\(name.debugDescription) is refused", &ok)
        }
        let parsed = GitHubSyncMirror.parseTags("aaa\trefs/tags/v1\nbbb\trefs/tags/-x\nccc\trefs/heads/main\nnoise\n")
        check(parsed == ["v1": "aaa"], "ls-remote output keeps only safe tag refs: \(parsed)", &ok)
    }

    private static func checkTheDetailWords(_ ok: inout Bool) {
        print("\n-- a mirror's detail line says what is true of the branch and the tags --")
        let up = "infinitary-labs/infinitary-apps"
        func words(_ local: Int, _ ahead: Int, missing: [String] = [], moved: [String] = []) -> String {
            GitHubSyncMirror.detail(.init(localOnly: local, upstreamAhead: ahead, missingTags: missing, movedTags: moved),
                                    upstream: up)
        }
        check(words(0, 0) == "In sync with \(up)", "in sync: \(words(0, 0))", &ok)
        check(words(0, 3, missing: ["v2"]) == "3 commits behind \(up). 1 tag not mirrored yet - the next sync copies it",
              "behind with a tag: \(words(0, 3, missing: ["v2"]))", &ok)
        check(words(0, 0, missing: ["a", "b"], moved: ["v1"])
                == "In sync with \(up). 2 tags not mirrored yet - the next sync copies them. 1 tag moved upstream and is left alone",
              "tags only: \(words(0, 0, missing: ["a", "b"], moved: ["v1"]))", &ok)
    }

    // MARK: 2 - never a merge

    private static func checkMergeIsRefusedBeforeAnythingRuns(_ ok: inout Bool) {
        print("\n-- mergeUpstream refuses a mirror before it runs anything --")
        guard let mirror else { return fail("no mirror in the catalog", &ok) }
        // `gh` is refused in a test process, so a refusal that got as far as
        // `gh` would read "gh api ... failed". This one must not get there.
        let outcome = GitHubSyncSource.mergeUpstream(mirror)
        check(!outcome.ok && outcome.log.isEmpty && outcome.detail.contains("read-only mirror"),
              "the merge was refused up front: \(outcome.detail)", &ok)
        check(outcome.problem?.nextStep.contains("Nothing was changed") == true, "and it says nothing changed", &ok)
    }

    // MARK: 3 - real git

    private struct Rig {
        let root: URL
        let upstream: URL
        let mirror: URL
        let work: URL
        let clone: URL
        let markers: URL

        @discardableResult
        func git(_ args: [String], in dir: URL) -> SubprocessResult { Subprocess.git(args, cwd: dir, timeout: 30) }
        func tip(_ repo: URL, _ ref: String = "refs/heads/main") -> String { git(["rev-parse", ref], in: repo).stdout }
        func refs(_ repo: URL, _ prefix: String) -> [String] {
            git(["for-each-ref", "--format=%(refname)", prefix], in: repo).stdout
                .split(separator: "\n").map(String.init).sorted()
        }
        func commit(_ file: String, in dir: URL) {
            try? "\(file)\n".write(to: dir.appendingPathComponent(file), atomically: true, encoding: .utf8)
            git(["add", "-A"], in: dir)
            git(["commit", "-q", "-m", file], in: dir)
        }
        var hooks: URL { clone.appendingPathComponent(".git/hooks") }
        func hookRan() -> [String] {
            ((try? FileManager.default.contentsOfDirectory(atPath: markers.path)) ?? []).sorted()
        }
        func clearMarkers() {
            for name in hookRan() { try? FileManager.default.removeItem(at: markers.appendingPathComponent(name)) }
        }
        func remove() { try? FileManager.default.removeItem(at: root) }
    }

    /// Upstream: main with three commits, a work branch, an annotated `v1` on
    /// the first commit and a lightweight `v2` on main's tip. The mirror: main
    /// at the first commit with `v1`, as the captain's backup would be a few
    /// commits ago. The scratch clone comes from the real `prepareClone`, and
    /// then gets a `pre-push` and a `reference-transaction` hook planted in
    /// it that would leave a marker if git ever ran them.
    private static func makeRig() -> Rig? {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("gl-mirror-\(UUID().uuidString)", isDirectory: true)
        let rig = Rig(root: root, upstream: root.appendingPathComponent("upstream.git"),
                      mirror: root.appendingPathComponent("mirror.git"), work: root.appendingPathComponent("work"),
                      clone: root.appendingPathComponent("clone"), markers: root.appendingPathComponent("markers"))
        try? fm.createDirectory(at: rig.work, withIntermediateDirectories: true)
        try? fm.createDirectory(at: rig.markers, withIntermediateDirectories: true)
        rig.git(["init", "-q", "-b", "main"], in: rig.work)
        rig.git(["config", "user.name", "Self Test"], in: rig.work)
        rig.git(["config", "user.email", "selftest@example.test"], in: rig.work)
        rig.git(["config", "commit.gpgsign", "false"], in: rig.work)
        rig.git(["config", "tag.gpgsign", "false"], in: rig.work)
        rig.commit("package.json", in: rig.work)
        rig.git(["tag", "-a", "v1", "-m", "v1"], in: rig.work)
        rig.git(["init", "-q", "--bare", rig.upstream.path], in: root)
        rig.git(["init", "-q", "--bare", rig.mirror.path], in: root)
        rig.git(["push", "-q", rig.mirror.path, "main", "refs/tags/v1"], in: rig.work)
        rig.commit("two.txt", in: rig.work)
        rig.commit("three.txt", in: rig.work)
        rig.git(["tag", "v2"], in: rig.work)
        rig.git(["checkout", "-q", "-b", "feature/work-in-progress"], in: rig.work)
        rig.commit("wip.txt", in: rig.work)
        rig.git(["checkout", "-q", "main"], in: rig.work)
        rig.git(["push", "-q", rig.upstream.path, "main", "feature/work-in-progress", "refs/tags/v1", "refs/tags/v2"],
                in: rig.work)

        let prepared = GitHubSyncMirror.prepareClone(dir: rig.clone, originURL: rig.mirror.path,
                                                     upstreamURL: rig.upstream.path, authenticated: false)
        let hooks = rig.hooks
        try? fm.createDirectory(at: hooks, withIntermediateDirectories: true)
        for hook in ["pre-push", "reference-transaction", "post-checkout"] {
            let script = hooks.appendingPathComponent(hook)
            try? "#!/bin/sh\ntouch '\(rig.markers.path)/\(hook)'\nexit 0\n".write(to: script, atomically: true, encoding: .utf8)
            try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script.path)
        }
        // The fixture's own discriminating power: the upstream really is ahead
        // and really has a branch and a tag the mirror lacks.
        guard prepared.ok, rig.tip(rig.upstream) != rig.tip(rig.mirror),
              rig.refs(rig.upstream, "refs/heads").count == 2, rig.refs(rig.mirror, "refs/tags") == ["refs/tags/v1"] else {
            print("  fixture: prepareClone ok=\(prepared.ok) log=\(prepared.log)")
            rig.remove()
            return nil
        }
        return rig
    }

    /// Runs `body` with every git child told, through the environment, to
    /// take its hooks from the rig's planted hook directory. That is the
    /// channel a captain's global `core.hooksPath` (or a harness's
    /// `GIT_CONFIG_*`) reaches git through, and it beats the clone's own
    /// config, so only the mirror's per-command `-c core.hooksPath=/dev/null`
    /// can stop the hooks. It also makes the check independent of whatever
    /// the shell running this suite already exports.
    private static func withHooksForcedOn<T>(_ rig: Rig, _ body: () -> T) -> T {
        let keys = ["GIT_CONFIG_COUNT", "GIT_CONFIG_KEY_0", "GIT_CONFIG_VALUE_0"]
        let saved = keys.map { ProcessInfo.processInfo.environment[$0] }
        setenv("GIT_CONFIG_COUNT", "1", 1)
        setenv("GIT_CONFIG_KEY_0", "core.hooksPath", 1)
        setenv("GIT_CONFIG_VALUE_0", rig.hooks.path, 1)
        defer {
            for (key, value) in zip(keys, saved) {
                if let value { setenv(key, value, 1) } else { unsetenv(key) }
            }
        }
        return body()
    }

    private static func read(_ rig: Rig) -> GitHubSyncMirror.Reading? {
        GitHubSyncMirror.read(dir: rig.clone, branch: "main", upstreamBranch: "main", authenticated: false).reading
    }

    private static func push(_ rig: Rig, _ reading: GitHubSyncMirror.Reading) -> GitHubSyncSyncOutcome {
        GitHubSyncMirror.pushInClone(dir: rig.clone, branch: "main", upstreamBranch: "main", reading: reading,
                                     repoFullName: mirrorName, upstreamFullName: "infinitary-labs/infinitary-apps",
                                     authenticated: false)
    }

    private static func checkASyncMirrorsMainAndTagsOnly(_ ok: inout Bool) {
        print("\n-- a sync carries upstream's main and tags, and nothing else --")
        guard let rig = makeRig() else { return fail("could not build the git fixture", &ok) }
        defer { rig.remove() }

        // The clone is inert before anything else runs in it.
        let config = rig.git(["config", "--local", "--get", "core.hooksPath"], in: rig.clone).stdout
        check(config == "/dev/null", "the scratch clone's config disables hooks: \(config.debugDescription)", &ok)
        check(!FileManager.default.fileExists(atPath: rig.clone.appendingPathComponent("package.json").path),
              "the scratch clone has no working tree: the repository's files never land on disk", &ok)

        // The fixture's discriminating power: with hooks forced on, a plain
        // ref update in the clone does run the planted hook.
        withHooksForcedOn(rig) {
            _ = rig.git(["update-ref", "refs/fixture/probe", "refs/remotes/origin/main"], in: rig.clone)
        }
        guard rig.hookRan() == ["reference-transaction"] else {
            return fail("fixture: a planted hook does not run when forced on (\(rig.hookRan())), so the hook checks would be vacuous", &ok)
        }
        rig.clearMarkers()

        guard let reading = withHooksForcedOn(rig, { read(rig) }) else { return fail("the read failed", &ok) }
        check(reading == .init(localOnly: 0, upstreamAhead: 2, missingTags: ["v2"], movedTags: []),
              "the read sees 2 commits and 1 tag to copy: \(reading)", &ok)
        let outcome = withHooksForcedOn(rig) { push(rig, reading) }
        check(outcome.ok, "the sync succeeded: \(outcome.detail)\n\(outcome.log)", &ok)
        check(rig.tip(rig.mirror) == rig.tip(rig.upstream), "the mirror's main is upstream's main, exactly", &ok)
        check(rig.refs(rig.mirror, "refs/tags") == ["refs/tags/v1", "refs/tags/v2"],
              "the mirror has every upstream tag: \(rig.refs(rig.mirror, "refs/tags"))", &ok)
        check(rig.refs(rig.mirror, "refs/heads") == ["refs/heads/main"],
              "the mirror has main and no work branch: \(rig.refs(rig.mirror, "refs/heads"))", &ok)
        check(rig.git(["cat-file", "-t", "refs/tags/v1"], in: rig.mirror).stdout == "tag",
              "an annotated tag stays annotated", &ok)
        check(rig.hookRan().isEmpty, "no hook ran during the read or the sync: \(rig.hookRan())", &ok)
        check(!FileManager.default.fileExists(atPath: rig.clone.appendingPathComponent("package.json").path),
              "and the sync never checked anything out", &ok)

        let again = withHooksForcedOn(rig) { read(rig) }
        check(again == .init(localOnly: 0, upstreamAhead: 0, missingTags: [], movedTags: []),
              "a check after the sync reads in sync: \(again.map { "\($0)" } ?? "no reading")", &ok)
        if let again {
            let second = withHooksForcedOn(rig) { push(rig, again) }
            check(second.ok && second.detail.hasPrefix("Already in sync"), "a second sync has nothing to do: \(second.detail)", &ok)
        }
        check(rig.hookRan().isEmpty, "still no hook: \(rig.hookRan())", &ok)
    }

    private static func checkAMovedTagIsLeftAlone(_ ok: inout Bool) {
        print("\n-- a tag that moved upstream is never pushed over the mirror's --")
        guard let rig = makeRig() else { return fail("could not build the git fixture", &ok) }
        defer { rig.remove() }
        let mirrorsV1 = rig.tip(rig.mirror, "refs/tags/v1")
        // Upstream re-points v1 at main's tip. Only the fixture forces this.
        rig.git(["tag", "-f", "-a", "v1", "-m", "v1 again"], in: rig.work)
        rig.git(["push", "-q", "--force", rig.upstream.path, "refs/tags/v1"], in: rig.work)
        guard rig.tip(rig.upstream, "refs/tags/v1") != mirrorsV1 else { return fail("fixture: v1 did not move", &ok) }

        guard let reading = read(rig) else { return fail("the read failed", &ok) }
        check(reading.movedTags == ["v1"] && reading.missingTags == ["v2"],
              "the read names the moved tag and the missing one: \(reading)", &ok)
        let outcome = push(rig, reading)
        check(outcome.ok, "the rest of the sync still went through: \(outcome.detail)\n\(outcome.log)", &ok)
        check(rig.tip(rig.mirror, "refs/tags/v1") == mirrorsV1, "the mirror's v1 is where it was", &ok)
        check(rig.tip(rig.mirror) == rig.tip(rig.upstream) && rig.refs(rig.mirror, "refs/tags").contains("refs/tags/v2"),
              "and main and v2 arrived", &ok)
    }

    private static func checkAMirrorWithItsOwnCommitsIsRefused(_ ok: inout Bool) {
        print("\n-- a mirror with commits of its own is refused and left exactly as it was --")
        guard let rig = makeRig() else { return fail("could not build the git fixture", &ok) }
        defer { rig.remove() }
        let stray = rig.root.appendingPathComponent("stray")
        rig.git(["clone", "-q", rig.mirror.path, stray.path], in: rig.root)
        rig.git(["config", "user.name", "Self Test"], in: stray)
        rig.git(["config", "user.email", "selftest@example.test"], in: stray)
        rig.git(["config", "commit.gpgsign", "false"], in: stray)
        rig.commit("stray.txt", in: stray)
        rig.git(["push", "-q", "origin", "main"], in: stray)
        let before = rig.tip(rig.mirror)
        let tagsBefore = rig.refs(rig.mirror, "refs/tags")

        guard let reading = withHooksForcedOn(rig, { read(rig) }) else { return fail("the read failed", &ok) }
        check(reading.localOnly == 1 && reading.upstreamAhead == 2, "the read sees 1 own commit, 2 behind: \(reading)", &ok)
        check(GitHubSyncStatus.from(localOnly: reading.localOnly, upstreamAhead: reading.upstreamAhead).isDiverged,
              "which reads as diverged", &ok)
        let outcome = withHooksForcedOn(rig) { push(rig, reading) }
        check(!outcome.ok && outcome.refusedDiverged && outcome.problem != nil, "the sync refused: \(outcome.detail)", &ok)
        check(rig.tip(rig.mirror) == before && rig.refs(rig.mirror, "refs/tags") == tagsBefore,
              "nothing on the mirror changed, not even the tags", &ok)
        check(rig.hookRan().isEmpty, "no hook ran: \(rig.hookRan())", &ok)
    }

    // MARK: 4 - the page and the bell

    private static func checkThePageNeverOffersAMerge(_ ok: inout Bool) {
        print("\n-- the page offers a mirror Sync when behind, and nothing when diverged --")
        guard let index = GitHubSyncCatalog.repos.firstIndex(where: { $0.isReadOnlyMirror }),
              let vaultIndex = GitHubSyncCatalog.repos.firstIndex(where: { $0.name == "automic-vault" }) else {
            return fail("the catalog has no mirror or no automic-vault", &ok)
        }
        let responder = HelmConfirm.responderForTests
        var asked: [HelmConfirm.Request] = []
        HelmConfirm.responderForTests = { asked.append($0); return .confirm }
        defer { HelmConfirm.responderForTests = responder }
        var merged: [String] = []
        let page = GitHubSyncController()
        page.actions = GitHubSyncActions(
            check: { _ in GitHubSyncCheckOutcome(status: .inSync, upstreamFullName: nil, detail: "", log: "") },
            sync: { _ in GitHubSyncSyncOutcome(ok: true, refusedDiverged: false, detail: "", log: "") },
            mergeUpstream: { repo in
                DispatchQueue.main.async { merged.append(repo.fullName) }
                return GitHubSyncSyncOutcome(ok: true, refusedDiverged: false, detail: "", log: "")
            })
        page.view.frame = NSRect(x: 0, y: 0, width: 1100, height: 900)
        page.view.layoutSubtreeIfNeeded()
        let diverged = GitHubSyncStatus.diverged(localOnly: 1, upstreamAhead: 26)
        page.debugApplyCheck(index: index, status: diverged, upstream: "infinitary-labs/infinitary-apps")
        page.debugApplyCheck(index: vaultIndex, status: diverged, upstream: "automic-vault/automic-vault")
        func row(_ name: String) -> HelmDataTable.Row? {
            page.debugForksTable.debugRows.first { if case .record(let key) = $0.kind { return key == name }; return false }
        }
        // The neighbour still offers its merge, so the check below is about
        // the mirror rather than about a page that offers nothing at all.
        check(row("manjesh-raj/automic-vault")?.primary?.title == "Merge",
              "fixture: a diverged automic-vault still offers Merge", &ok)
        check(row(mirrorName) != nil, "the mirror has a row", &ok)
        check(row(mirrorName)?.primary == nil, "a diverged mirror has no button: \(row(mirrorName)?.primary?.title ?? "none")", &ok)
        check(row(mirrorName)?.menu.contains { $0.title.hasPrefix("Merge") } == false,
              "and no merge in its \u{22EF} menu: \(row(mirrorName)?.menu.map(\.title) ?? [])", &ok)
        page.requestSync(page.rows[index])
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))
        check(asked.isEmpty && merged.isEmpty, "asking it to sync neither confirms nor merges: \(asked.map(\.title)) \(merged)", &ok)

        page.debugApplyCheck(index: index, status: .behind(4), upstream: "infinitary-labs/infinitary-apps")
        check(row(mirrorName)?.primary?.title == "Sync", "a behind mirror offers Sync: \(row(mirrorName)?.primary?.title ?? "none")", &ok)
    }

    private static func checkTheBellNeverOffersAMerge(_ ok: inout Bool) {
        print("\n-- the bell gives a diverged mirror no Merge child --")
        let diverged = GitHubSyncStatus.diverged(localOnly: 1, upstreamAhead: 26)
        let children = NotificationSignalChildren.forks([
            .init(id: "a", name: "automic-vault", status: diverged, detail: ""),
            .init(id: "m", name: "infinitary-apps", status: diverged, detail: "", allowsMerge: false),
            .init(id: "b", name: "infinitary-apps-behind", status: .behind(2), detail: "", allowsMerge: false),
        ], perform: { _ in })
        check(children.map(\.id) == ["a", "b"] && children.map(\.actionLabel) == ["Merge", "Sync"],
              "children are \(children.map { "\($0.id):\($0.actionLabel ?? "-")" })", &ok)
    }
}

#endif
