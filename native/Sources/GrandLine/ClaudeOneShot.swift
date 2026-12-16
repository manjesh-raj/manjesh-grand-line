// Grand Line - native macOS app.
//
// GL-26 (production-readiness review): the one `claude -p ... --output-format
// json` runner. Five copies of it had accumulated - `SRELeadRunner`,
// `SRELeadPostmortem`, `DictationCleanup`, `ConsoleCommandComposer`,
// `LogAnalyzerAI` - each with its own `Process` setup, its own
// finish-exactly-once lock, its own timeout constant, and its own copy of the
// same ~30-line JSON parse. They had already drifted in ways that were bugs
// waiting to be noticed rather than deliberate differences:
//
//  - Four bounded the wait (20 / 20 / 45 / 120 seconds); `SRELeadRunner` did
//    not bound it at all, so a wedged `claude` left an SRE Lead turn spinning
//    forever with no way out but closing the pane.
//  - All five drained stdout to EOF and stderr only afterwards - GL-02's
//    half-fix - so a `claude` writing a large diagnostic to stderr while
//    stdout stayed open would deadlock the turn. `claude` failure output is
//    exactly the realistic case for that.
//  - Three treated an empty `result` string as success, two as failure.
//
// ## The shape being consolidated, and what is deliberately preserved
//
// `--output-format json` (one JSON object on the last line of stdout), not
// `stream-json` - see `SRELeadRunner`'s original header for why: these callers
// only ever need the final reply, and the streaming parser would add
// line-buffering and event dispatch to get right with no cheap way to test it.
//
// stdin is never left as a terminal or an open pipe, and that is load-bearing
// rather than tidy: `claude -p` probes for piped stdin and (confirmed live, in
// `SRELeadRunner`'s original comment) waits ~3s before proceeding without it
// on *every* turn. It now carries the prompt itself and then closes (see
// below), which satisfies the probe immediately.
//
// The per-caller `claudePathOverrideForTests` seams are all kept exactly as
// they were: each caller resolves its own executable and passes it in. That is
// what lets the existing `DictationCleanupSelfTest`,
// `SRELeadPostmortemSelfTest`, `ConsoleCommandComposerSelfTest`,
// `SRELeadPerTabSelfTest` and `NotificationCenterSRELeadSelfTest` fake-`claude`
// harnesses keep working. A fake that needs to see the prompt reads its stdin.
//
// **The prompt travels on stdin, never in argv** (SEC-02 of the 2026-10 full
// review). argv is visible to every other process of the same user through
// `ps`, and these prompts carry dictation transcripts, article bodies and
// redacted logs. `claude -p` with no positional prompt reads it from stdin
// (measured against the real CLI). It also removes the ARG_MAX ceiling on a
// long prompt. Nothing goes through a shell either way, so a prompt containing
// backticks or `$(...)` is inert.
//
// ## `--tools`: why every run here is fail-closed on the built-in set
//
// Full review #3's S1. Before that fix, the runners passed `--allowedTools`
// and nothing else. `--allowedTools` is *additive to* the captain's own
// `~/.claude/settings.json` `permissions.allow`, and `--strict-mcp-config`
// scopes only MCP servers - so the ambient allowlist's `Bash(python3 -)`
// (arbitrary code on stdin) reached every persona in this app, including the
// crew whose whole promise is read-only.
//
// That is not theoretical. Measured live with a real `claude -p` and the
// captain's real settings file:
//
//  - `--allowedTools mcp__luffy-stores__shift_read` **alone** - today's Straw
//    Hat shape - ran `echo '...' | python3 -` and **wrote the marker file**,
//    with `permission_denials: []`. The prompt asking for it was ordinary
//    conversation text, which is exactly what a runbook body or a task title
//    is.
//  - Adding `--tools ""` denied it: the model reported having no Bash tool at
//    all, and the file was not written.
//  - `--tools "Task,TodoWrite"` denied it **even with `--permission-mode
//    bypassPermissions` also passed**, which is the important half: `--tools`
//    gates which built-in tools exist at all, *below* permission checking, so
//    it cannot be widened by a settings file, a permission mode or a future
//    allow rule.
//  - `--tools ""` does **not** strip MCP tools - the model still attempted an
//    MCP call under it (denied by `--allowedTools`, which is the layer meant
//    to decide that).
//
// So `--tools` is emitted on **every** run from this file, from a parameter
// that defaults to the empty list. It is a positive allowlist over the
// built-in set rather than a denylist, which is deliberate: a denylist
// (`--disallowedTools Bash,Edit,...`) goes stale the moment the CLI gains a
// built-in tool nobody here has heard of, and this list is the one place that
// would silently not cover it. A caller that genuinely needs a built-in tool
// names it (SRE Lead's `TodoWrite`); a caller that says nothing gets
// none. `ClaudeOneShotToolPolicySelfTest` guards both the argv and the call
// sites.

import Foundation

struct ClaudeOneShotError: Error, CustomStringConvertible {
    let message: String
    var description: String { message }
}

struct ClaudeReply {
    /// The assistant's final reply text, trimmed. Never empty - an empty
    /// `result` is reported as a failure, since every caller in this app treats
    /// "no reply" as something to tell the captain about rather than render.
    let text: String
    /// `claude`'s own session id, when it reported one. `SRELeadRunner` threads
    /// this back through `--resume` to continue a conversation; the four
    /// stateless callers ignore it.
    let sessionID: String?
}

enum ClaudeOneShot {

    /// A run that has not answered by this point is assumed unreachable rather
    /// than slow. Callers with a known-different shape pass their own: a
    /// dictation rewrite must not hold up a paste for long (20s), a log
    /// analysis legitimately takes minutes (120s).
    static let defaultTimeout: TimeInterval = 60

    /// The bound `SRELeadRunner` never had. A real SRE Lead turn can run
    /// several bridged `kubectl` calls through a captain's own terminal, so
    /// this is deliberately generous - but it is a bound, which is the point.
    /// **This is a called-out behaviour change**: before consolidation an SRE
    /// Lead turn could hang indefinitely.
    static let conversationTimeout: TimeInterval = 300

    /// The built-in tools a caller gets when it names none - i.e. none at
    /// all. Kept as a named constant so the intent reads at every call site
    /// that takes the default, and so the suite can assert the default rather
    /// than a bare `[]` literal.
    static let noBuiltInTools: [String] = []

    /// `--tools`' argument for a given set of built-in tool names. The empty
    /// list is `""`, which the CLI documents as "disable all tools" (from the
    /// built-in set) - **not** an omitted flag, which would restore the
    /// ambient allowlist this exists to shut out.
    static func builtInToolsArgument(_ tools: [String]) -> String {
        tools.joined(separator: ",")
    }

    /// Where every caller's `claude` comes from. `SRELead.resolveClaude()`
    /// remains the single resolver (it also honours
    /// `SRELead.claudePathOverrideForTests`), so this is a pointer, not a
    /// second search path.
    static func resolve() -> String? { SRELead.resolveClaude() }

    /// Run one turn. `completion` is always called on the main thread, exactly
    /// once - which is the contract all five original copies hand-rolled with
    /// their own lock, and is now provided by `Subprocess.run` returning once.
    ///
    /// - Parameters:
    ///   - executable: the resolved `claude` path. Passed in rather than
    ///     resolved here so each caller keeps its own test seam.
    ///   - extraArguments: inserted before `--output-format json`. This is how
    ///     SRE Lead adds its MCP config, persona and tool allowlist.
    ///   - builtInTools: the built-in tools this run may use, emitted as
    ///     `--tools`. Defaults to **none**; see this file's header for the
    ///     measurement behind making that the default rather than the
    ///     ambient allowlist.
    ///   - cancellation: cancel an in-flight turn (SRE Lead's pane teardown).
    ///   - images: pictures for the model to read alongside the prompt (the
    ///     Whiteboard's From image). Empty for every other caller, which keeps
    ///     the plain-text stdin and the `json` envelope exactly as they were.
    ///     See `ClaudeOneShot+Images.swift` for the stdin shape.
    @discardableResult
    static func run(
        executable: String,
        prompt: String,
        extraArguments: [String] = [],
        builtInTools: [String] = noBuiltInTools,
        resumeSessionID: String? = nil,
        cwd: URL? = nil,
        timeout: TimeInterval = defaultTimeout,
        label: String = "claude -p",
        cancellation: SubprocessCancellation? = nil,
        images: [ClaudeImageAttachment] = [],
        completion: @escaping (Result<ClaudeReply, ClaudeOneShotError>) -> Void
    ) -> SubprocessCancellation {
        let token = cancellation ?? SubprocessCancellation()
        var arguments = argv(extraArguments: extraArguments, builtInTools: builtInTools,
                             streamsInput: !images.isEmpty)
        if let resumeSessionID {
            arguments += ["--resume", resumeSessionID]
        }
        // The image bytes travel on stdin inside the one user message, never
        // in argv and never through a temporary file (SEC-02's rule, applied
        // to a picture).
        let stdin = images.isEmpty ? Data(prompt.utf8) : streamJSONUserMessage(prompt: prompt, images: images)

        DispatchQueue.global(qos: .userInitiated).async {
            let result = Subprocess.run(
                executable: executable,
                arguments: arguments,
                cwd: cwd,
                stdin: stdin,
                timeout: timeout,
                log: AppLog.ai,
                label: label,
                cancellation: token
            )
            let parsed = parse(result)
            DispatchQueue.main.async { completion(parsed) }
        }
        return token
    }

    /// Blocking variant, for a caller already on a background queue that wants
    /// the reply inline. Same parsing, same bound.
    static func runSync(
        executable: String,
        prompt: String,
        extraArguments: [String] = [],
        builtInTools: [String] = noBuiltInTools,
        cwd: URL? = nil,
        timeout: TimeInterval = defaultTimeout,
        label: String = "claude -p"
    ) -> Result<ClaudeReply, ClaudeOneShotError> {
        let result = Subprocess.run(
            executable: executable,
            arguments: argv(extraArguments: extraArguments, builtInTools: builtInTools),
            cwd: cwd,
            stdin: Data(prompt.utf8),
            timeout: timeout,
            log: AppLog.ai,
            label: label
        )
        return parse(result)
    }

    /// The argv both runners share: `-p` with **no** positional prompt (the
    /// prompt goes on stdin - see this file's header), the caller's extras,
    /// then the fail-closed `--tools` and the JSON envelope.
    ///
    /// `streamsInput` is the image form. `claude -p` accepts an image only as
    /// a content block inside a `stream-json` user message, and refuses
    /// `--input-format stream-json` unless the output is `stream-json` too
    /// (measured against claude 2.1.345: "--input-format=stream-json requires
    /// output-format=stream-json"), which in `-p` mode also needs
    /// `--verbose`. The last line of that output is the same `result` object
    /// the `json` envelope prints, so `parse` reads both unchanged.
    static func argv(extraArguments: [String], builtInTools: [String], streamsInput: Bool = false) -> [String] {
        let format = streamsInput
            ? ["--input-format", "stream-json", "--output-format", "stream-json", "--verbose"]
            : ["--output-format", "json"]
        return ["-p"] + extraArguments + ["--tools", builtInToolsArgument(builtInTools)] + format
    }

    /// The one copy of what were five near-identical parses. Kept `internal`
    /// so `ClaudeOneShotSelfTest` can drive it directly against hand-built
    /// payloads, including the malformed ones a fake `claude` cannot easily
    /// produce.
    static func parse(_ result: SubprocessResult) -> Result<ClaudeReply, ClaudeOneShotError> {
        if result.launchFailed {
            return .failure(ClaudeOneShotError(message: "could not start claude: \(result.stderr)"))
        }
        if result.timedOut {
            return .failure(ClaudeOneShotError(
                message: "claude did not respond within \(Int(result.duration.rounded()))s"))
        }

        // `claude` can print progress/diagnostic lines before the single JSON
        // object it ends with, so the payload is the last non-empty line - not
        // the whole of stdout.
        let stdout = String(data: result.stdoutData, encoding: .utf8) ?? ""
        let lastLine = stdout
            .split(separator: "\n", omittingEmptySubsequences: true)
            .last
            .map(String.init)

        guard let line = lastLine,
              let jsonData = line.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: jsonData) as? [String: Any] else {
            let stderr = result.stderr
            let detail = stderr.isEmpty
                ? "claude exited with no parseable output (status \(result.status))."
                : stderr
            return .failure(ClaudeOneShotError(message: detail))
        }

        let sessionID = obj["session_id"] as? String

        if let isError = obj["is_error"] as? Bool, isError {
            let detail = (obj["result"] as? String) ?? "claude reported an error."
            return .failure(ClaudeOneShotError(message: detail))
        }

        guard let text = obj["result"] as? String else {
            return .failure(ClaudeOneShotError(message: "claude's response had no reply text."))
        }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            // Two of the five copies accepted an empty reply and three
            // rejected it. Rejecting is the honest reading: every caller here
            // renders the text or pastes it, and an empty render is a silent
            // failure the captain cannot distinguish from "nothing to say".
            return .failure(ClaudeOneShotError(message: "claude's reply was empty."))
        }
        return .success(ClaudeReply(text: trimmed, sessionID: sessionID))
    }
}
