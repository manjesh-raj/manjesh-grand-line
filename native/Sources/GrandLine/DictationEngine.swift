// Grand Line - native macOS app.
//
// Dictation, phase 1 (fm/grandline-dictation-mvp): a first-party, in-process
// dictation pipeline - not an integration with the third-party
// "OpenSuperWhisper" app, which a captain-approved Lavish plan discussion
// explicitly rejected as impractical (different build system, a Rust-based
// engine incompatible with this app's plain-`swift build`-only, no-Xcode
// convention - see this project's own `native/README.md`/`CLAUDE.md`
// conventions).
//
// The pipeline is entirely Apple frameworks, no vendored engine:
//   - `AVAudioEngine` captures microphone audio while Right ⌥ Option is held.
//   - `SFSpeechRecognizer` (Apple's built-in Speech framework) transcribes it,
//     requesting on-device recognition (`requiresOnDeviceRecognition = true`)
//     whenever the recognizer reports it supports that for the current
//     locale/OS - falling back to Apple's server-backed recognition
//     otherwise, since not every locale/OS combination supports on-device.
//   - The final recognized text is pasted at the current cursor position via
//     `NSPasteboard` + a synthetic Cmd+V (`CGEvent`), not the Accessibility
//     `AXUIElement` API - see `DictationEngine.pasteAtCursor` below for why
//     that was the more reliable choice in practice.
//
// Vendoring `whisper.cpp` was explicitly ruled out of this phase (only ever a
// later upgrade path if Apple's Speech framework proves insufficient in real
// use) - see this file's own header and `CLAUDE.md`'s "Dictation" section for
// the full phase 1/2/3 split.
//
// Permission state (`DictationPermissions`) is read fresh every time via the
// real system APIs, never cached/assumed - `DictationController` polls it on
// every `viewWillAppear` and `DictationEngine.startRecording()` re-checks it
// before ever opening the microphone, so a permission revoked in System
// Settings after this app launched is caught immediately rather than only at
// next relaunch.

import AVFoundation
import AppKit
import ApplicationServices
import CoreGraphics
import Security
import Speech

/// A single permission's tri-state, mirroring the shape every other
/// permission check in this app already uses (see `SudoTouchIDData.swift`,
/// `VaultSource.checkAppPasswordConfigured`) - real state read from the OS,
/// never fabricated.
enum DictationPermissionState: Equatable {
    case notDetermined
    case granted
    case denied
}

/// The Dictation page's one real status value - exactly the four states the
/// task brief calls for, plus a `recording` state so the page (and, later,
/// any status-pill UI) can reflect an in-flight dictation truthfully rather
/// than freezing on whatever permission state was last read.
enum DictationStatus: Equatable {
    case ready
    case needsMicrophone
    case needsSpeechRecognition
    case needsAccessibility
    case recording
    case transcribing
    case cleaningUp
    case didNotCatchThat
    /// macOS's own system-level Dictation setting (System Settings ->
    /// Keyboard -> Dictation) is off - a real, captain-hit gap where every
    /// dictation attempt used to surface as the exact same generic
    /// "Didn't catch that" message a genuine no-speech miss shows, giving no
    /// clue that a system setting, not a real speech problem, was the cause.
    /// Distinguished by its own real, different `recognitionTask` error - see
    /// `DictationEngine`'s `systemDictationDisabledErrorDomain`/`Code` for the
    /// exact live-confirmed shape - never inferred from silence/timing.
    case systemDictationDisabled
    /// A dictation finished and the transcript reached the pasteboard, but
    /// the automatic ⌘V was never actually posted - either
    /// `AXIsProcessTrusted()` read false at that exact moment (the common
    /// case: Accessibility looks granted in System Settings but the running
    /// process isn't currently trusted - see `pasteAtCursor`'s doc comment)
    /// or the synthetic `CGEvent` itself failed to construct. Distinct from
    /// `.needsAccessibility`, which also covers the case where Dictation was
    /// never even used yet - this one only ever follows a real attempt, so
    /// its copy can say plainly what already happened ("copied to your
    /// clipboard") instead of only what's missing.
    case copiedOnly

    var title: String {
        switch self {
        case .ready: return "Ready"
        case .needsMicrophone: return "Needs Microphone access"
        case .needsSpeechRecognition: return "Needs Speech Recognition access"
        case .needsAccessibility: return "Needs Accessibility access"
        case .recording: return "Recording…"
        case .transcribing: return "Transcribing…"
        case .cleaningUp: return "Cleaning up…"
        case .didNotCatchThat: return "Didn't catch that"
        case .systemDictationDisabled: return "System Dictation is disabled"
        case .copiedOnly: return "Copied, not pasted"
        }
    }

    /// `shortcutDisplay` is the captain's *current* shortcut's display string
    /// (phase 2, fm/grandline-dictation-phase2 - the combo is no longer
    /// fixed at "Right ⌥ Option", so this text can no longer be a static
    /// per-case literal).
    func detail(shortcutDisplay: String) -> String {
        switch self {
        case .ready: return "Hold \(shortcutDisplay) anywhere to dictate."
        case .needsMicrophone: return "Grand Line needs permission to use your microphone before it can dictate."
        case .needsSpeechRecognition: return "Grand Line needs permission to use on-device Speech Recognition before it can dictate."
        case .needsAccessibility: return "Grand Line needs Accessibility access so the \(shortcutDisplay) shortcut works from any app, and so it can paste the result at your cursor."
        case .recording: return "Listening - release \(shortcutDisplay) to transcribe."
        case .transcribing: return "Turning your speech into text…"
        case .cleaningUp: return "Rewriting your transcript into a clean sentence…"
        case .didNotCatchThat: return "No speech was recognized that time - hold \(shortcutDisplay) and try again."
        case .systemDictationDisabled: return "macOS's own Dictation setting is off, so Grand Line can't transcribe speech. Turn it on in System Settings > Keyboard > Dictation, then try again."
        // fm/grand-line-dictation-autopaste-denied: the old copy told the
        // captain to "remove and re-add" without saying that the switch does
        // not count. They switched it off and on, which macOS records as a
        // change to the existing grant, and that grant was pinned to a
        // certificate the app is no longer signed with. Say so plainly.
        case .copiedOnly: return "Grand Line couldn't paste automatically that time, so the transcript is on your clipboard instead - press \u{2318}V to paste it. macOS denied the permission that posts the paste. If Grand Line is already switched on in System Settings > Privacy & Security > Accessibility, macOS is holding a grant made for an older signature of the app, and switching it off and on keeps that old grant. Select Grand Line there, remove it with the minus button, add it back with plus, then quit and reopen Grand Line. If it isn't listed, answer Allow when macOS asks and the next dictation will paste on its own."
        }
    }

    var symbol: String {
        switch self {
        case .ready: return "checkmark.circle.fill"
        case .needsMicrophone: return "mic.slash.fill"
        case .needsSpeechRecognition: return "exclamationmark.bubble.fill"
        case .needsAccessibility: return "hand.raised.slash.fill"
        case .recording: return "waveform"
        case .transcribing: return "ellipsis.circle.fill"
        case .cleaningUp: return "sparkles"
        case .didNotCatchThat: return "questionmark.circle.fill"
        case .systemDictationDisabled: return "gear.badge.xmark"
        case .copiedOnly: return "doc.on.clipboard.fill"
        }
    }

    var tint: HelmTint {
        switch self {
        case .ready: return .good
        case .needsMicrophone, .needsSpeechRecognition, .needsAccessibility, .didNotCatchThat, .systemDictationDisabled, .copiedOnly: return .warn
        case .recording, .transcribing, .cleaningUp: return .accent
        }
    }
}

/// Reads and requests the three real system permissions Dictation depends on.
/// Pure statics - no instance state - so both `DictationController` (for
/// display) and `DictationEngine` (before actually opening the microphone)
/// can consult the exact same source of truth.
enum DictationPermissions {
    static var microphone: DictationPermissionState {
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized: return .granted
        case .denied, .restricted: return .denied
        case .notDetermined: return .notDetermined
        @unknown default: return .notDetermined
        }
    }

    static var speechRecognition: DictationPermissionState {
        switch SFSpeechRecognizer.authorizationStatus() {
        case .authorized: return .granted
        case .denied, .restricted: return .denied
        case .notDetermined: return .notDetermined
        @unknown default: return .notDetermined
        }
    }

    static var isAccessibilityTrusted: Bool { AXIsProcessTrusted() }

    /// R5-UX-09: whether the dictation key's press should ask for
    /// Accessibility first. The key only reaches Grand Line from another app,
    /// and dictation only pastes, once that grant exists, so without it the
    /// key "does nothing" everywhere but here. The first press here is the
    /// one moment the app can catch the intent, so it asks then, once.
    static func shouldAskForAccessibility(trusted: Bool, alreadyAsked: Bool) -> Bool {
        !trusted && !alreadyAsked
    }

    /// What that one question says, naming the key the captain pressed.
    static func accessibilityRequest(key: String) -> HelmConfirm.Request {
        var request = HelmConfirm.Request(
            title: "Let dictation work in every app",
            body: "Hold \(key) in any app to dictate there. macOS only lets Grand Line hear that key in other apps, "
                + "and paste what you said, once it has Accessibility access. Until then dictation works here and "
                + "copies the text for you to paste.")
        request.confirmTitle = "Open Accessibility Settings"
        request.cancelTitle = "Not Now"
        request.symbol = "waveform"
        request.hue = .rose
        return request
    }

    /// Shows the real system microphone-access prompt the first time it's
    /// genuinely needed - a no-op (immediate `completion(true)`, no dialog)
    /// once already granted, matching `SFSpeechRecognizer.requestAuthorization`
    /// and `ShiftGlobalHotkey.requestPermissionIfNeeded()`'s own "safe to call
    /// every time" convention.
    static func requestMicrophone(_ completion: @escaping (Bool) -> Void) {
        AVCaptureDevice.requestAccess(for: .audio) { granted in
            DispatchQueue.main.async { completion(granted) }
        }
    }

    static func requestSpeechRecognition(_ completion: @escaping (Bool) -> Void) {
        SFSpeechRecognizer.requestAuthorization { status in
            DispatchQueue.main.async { completion(status == .authorized) }
        }
    }

    /// Shows the real system "Accessibility" permission prompt if not already
    /// granted - the exact same `AXIsProcessTrustedWithOptions` call
    /// `ShiftGlobalHotkey.requestPermissionIfNeeded()` already uses for
    /// Shift's own global hotkey, since this is the identical system
    /// permission (one process-wide Accessibility trust grant covers both
    /// features - there is no separate "Dictation" entry in System Settings).
    @discardableResult
    static func requestAccessibility() -> Bool {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        return AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
    }

    /// The one place that turns the three permission reads above into a
    /// single `DictationStatus` - checked in the same order the task brief
    /// lists them (Microphone, then Speech Recognition, then Accessibility),
    /// so a captain missing more than one sees the first one to resolve.
    static func currentStatus(isRecording: Bool = false, isTranscribing: Bool = false) -> DictationStatus {
        if isRecording { return .recording }
        if isTranscribing { return .transcribing }
        if microphone != .granted { return .needsMicrophone }
        if speechRecognition != .granted { return .needsSpeechRecognition }
        if !isAccessibilityTrusted { return .needsAccessibility }
        return .ready
    }
}

/// Owns the actual hold-to-record -> transcribe -> paste pipeline. One
/// instance for the app's whole lifetime (built by the app delegate, exactly
/// like `ShiftNotificationScheduler`/`ShiftGlobalHotkey`), driven by
/// `DictationHotkey`'s onDown/onUp callbacks.
final class DictationEngine: WhisperEngineSharing {
    // PF6 of the 2026-09-25 full review: both of these were built in `init`,
    // and `AppDelegate` builds the engine at launch - so every launch paid for
    // an `AVAudioEngine` and an `SFSpeechRecognizer` whether or not the
    // captain ever held the dictation key. Neither is touched outside a real
    // recording, so both are built on first use now. (Measured cost on this
    // machine: 1.4ms for the pair - real, but well under the review's estimate
    // for it, and worth saying so.)
    //
    // The audio engine is deliberately an optional rather than a `lazy var`:
    // the teardown paths call `stop()` on it, and a `lazy var` would *build*
    // one in order to stop a recording that never started. `_audioEngine?` is
    // what keeps those paths free.
    private var _audioEngine: AVAudioEngine?
    private var audioEngine: AVAudioEngine {
        if let existing = _audioEngine { return existing }
        let engine = AVAudioEngine()
        _audioEngine = engine
        return engine
    }
    private let locale: Locale
    private var recognizerBuilt = false
    private var _recognizer: SFSpeechRecognizer?
    private var recognizer: SFSpeechRecognizer? {
        if recognizerBuilt { return _recognizer }
        recognizerBuilt = true
        _recognizer = SFSpeechRecognizer(locale: locale) ?? SFSpeechRecognizer()
        return _recognizer
    }
    private var recognitionRequest: SFSpeechAudioBufferRecognitionRequest?
    private var recognitionTask: SFSpeechRecognitionTask?
    private(set) var isRecording = false
    private var isFinishing = false

    /// The most recent non-empty transcript seen from *any* result while a
    /// recognition is in flight - partial or final. Needed because a real,
    /// live-reproduced `SFSpeechRecognizer` quirk (confirmed on-device, with
    /// `shouldReportPartialResults = true` below) can deliver a non-final
    /// result carrying the correct, complete transcript, then a *final*
    /// result whose `bestTranscription.formattedString` is empty - most
    /// reliably reproduced by holding the hotkey through a few seconds of
    /// trailing silence after speech ends, a completely ordinary real usage
    /// pattern. `finish(text:)` falls back to this instead of the (possibly
    /// empty) final text so that a correctly recognized utterance is never
    /// silently discarded. Reset at the start of every `beginCapture`.
    private var bestTranscriptSeen = ""

    /// Guards against waiting forever for a final result that may never
    /// arrive - scheduled right after `endAudio()` in `stopRecording()`,
    /// cancelled the moment `finish(text:)` actually runs (whether triggered
    /// by a real final result, a real error, or this timeout itself).
    private var finishTimeoutWorkItem: DispatchWorkItem?

    /// Bounded wait, after the hotkey is released and `endAudio()` is called,
    /// for a final result to arrive before finalizing with whatever transcript
    /// (if any) has been seen so far. Chosen generously above the ~4-5s
    /// trailing-silence gap that reliably reproduced the empty-final-result
    /// quirk above, while still being far short of "the captain gives up and
    /// assumes the app is broken."
    private static let finishTimeout: TimeInterval = 8

    /// Defense-in-depth ceiling on top of `finishTimeout` above (see
    /// `hardCeilingWorkItem`'s doc comment) - deliberately independent of
    /// this engine's own internal state, so it stays a real safety net even
    /// against a class of bug this task's own fix didn't anticipate.
    ///
    /// fm/grandline-dictation-long-utterance-status-race: this used to be a
    /// single fixed constant (`finishTimeout + 5` = 13s) regardless of how
    /// much audio was actually captured - live-reproduced (real mic, real
    /// `say`-produced ~49s utterance, local Whisper engine enabled) that a
    /// genuinely long recording can legitimately need more than 13s total
    /// (Apple's own finalization wait plus, once the local Whisper engine is
    /// enabled, `whisper_full`'s own processing - both scale with audio
    /// length, not just a fixed cost). When that happens, this ceiling used
    /// to fire *before* the real `finish(text:)` completion, forcing the
    /// display to "Didn't catch that" even though the real pipeline went on
    /// to succeed moments later (a correct transcript pasted and recorded to
    /// history) - exactly the captain's reported symptom: history and the
    /// visible status disagreeing, only for long utterances. Confirmed live
    /// with Metal disabled (`FM_WHISPER_METAL_RESOURCES_OVERRIDE` pointed at
    /// an empty directory, simulating slower-than-this-machine's-own
    /// Metal-accelerated transcription): the ceiling fired at exactly 13s
    /// while the real transcription was still running.
    ///
    /// `hardCeilingDuration(forCapturedAudioSeconds:)` below now scales this
    /// ceiling with the recording's own captured duration instead of a fixed
    /// number, so a longer recording gets a proportionally longer allowance
    /// before it's considered "stuck" - see that method's own doc comment for
    /// the reasoning and its limits. This is deliberately *not* the whole
    /// fix: see `report(_:isCeilingTimeout:)`'s doc comment for the other
    /// half - a late-but-real completion must still be able to correct an
    /// already-shown ceiling-forced display, since no fixed (or even
    /// duration-scaled) ceiling can rule out every legitimately-slow case
    /// (a cold model load, thermal throttling, genuinely slower hardware).
    private static func hardCeilingDuration(forCapturedAudioSeconds capturedAudioSeconds: TimeInterval) -> TimeInterval {
        let baseline = finishTimeout + 5 // 13s - unchanged, so a short utterance's behavior is untouched.
        // Live-measured on real Apple Silicon with Metal: a ~49s utterance's
        // whole pipeline (Apple finalization + whisper transcription)
        // completed in ~5-6s - so allowing the recording's own duration again,
        // on top of the fixed baseline, is a generous multiple of that real
        // measurement, comfortably covering realistic variance (slower
        // hardware, thermal throttling, a cold model load) without waiting
        // anywhere near what a full CPU-only Metal fallback would need (a
        // distinct, much bigger performance problem - see this file's
        // "Whisper engine" section in `CLAUDE.md` for the ~20x-realtime
        // CPU-only cost that motivated adding Metal acceleration in the
        // first place; no ceiling sized for interactive use should try to
        // wait that out).
        return baseline + max(0, capturedAudioSeconds)
    }

    /// The exact `NSError` shape `SFSpeechRecognizer`'s `recognitionTask(with:)`
    /// completion reports when macOS's own system-level Dictation setting
    /// (System Settings > Keyboard > Dictation) is off - confirmed live on a
    /// real Mac (fm/grandline-dictation-system-disabled-message) by toggling
    /// that setting off and running this exact completion closure:
    /// `domain == "kLSRErrorDomain"`, `code == 201`,
    /// `localizedDescription == "Siri and Dictation are disabled"`. This is a
    /// distinct, identifiable failure - live-confirmed separately (same real
    /// Mac, setting back on) that a genuine no-speech miss instead reports
    /// `domain == "kAFAssistantErrorDomain"`, `code == 1110`,
    /// `"No speech detected"`, which must keep resolving to
    /// `.didNotCatchThat` completely unchanged.
    private static let systemDictationDisabledErrorDomain = "kLSRErrorDomain"
    private static let systemDictationDisabledErrorCode = 201

    /// The most recent status this engine actually told `onStatusChanged`
    /// about - tracked purely so `hardCeilingWorkItem` can check "are we
    /// still showing Transcribing…" without touching `isFinishing`/
    /// `isRecording` at all (see that property's own doc comment for why
    /// that separation matters).
    private var lastReportedStatus: DictationStatus = .ready

    /// Absolute wall-clock watchdog, scheduled every time `.transcribing` is
    /// reported and cancelled the moment any other status is reported -
    /// fires `Self.hardTranscribingCeiling` after `.transcribing` regardless
    /// of `isFinishing`/`isRecording`'s internal state. This is deliberately
    /// NOT the same mechanism as `finishTimeoutWorkItem` (which the real bug
    /// fixed by this task lived in - see `finish(text:)`'s doc comment for
    /// the exact race): that timeout calls back into `finish(text:)`, which
    /// can itself be silently swallowed by `isFinishing`'s own guard if
    /// something has gone wrong internally. This watchdog bypasses all of
    /// that and forces the *displayed* status back to something actionable
    /// on its own, so "stuck on Transcribing… forever" stays categorically
    /// impossible even against a future bug this task's own fix didn't
    /// anticipate, not just against the specific race found and fixed here.
    private var hardCeilingWorkItem: DispatchWorkItem?

    /// The one place `onStatusChanged` is ever invoked from - tracks
    /// `lastReportedStatus` and arms/disarms `hardCeilingWorkItem` so every
    /// status transition (not just the ones this task happened to touch)
    /// keeps that watchdog correctly in sync.
    ///
    /// fm/grandline-dictation-long-utterance-status-race: `onStatusChanged`
    /// now carries a second `isCeilingTimeout` flag, `true` only for the one
    /// call the hard ceiling itself makes when it gives up waiting. This is
    /// the "supersede/correct" half of that task's fix (the other half is
    /// `hardCeilingDuration(forCapturedAudioSeconds:)`'s duration-aware
    /// scaling above): the ceiling firing does not mean the real pipeline
    /// stopped - `finish(text:)`/`deliver(_:duration:)` keep running in the
    /// background regardless and will call `report(_:)` again with the real
    /// outcome once they complete, exactly like they already did before this
    /// fix. What consumers need is a way to tell "this is a tentative
    /// give-up, a real result may still follow" apart from "this is the real,
    /// final outcome" - `DictationHUDController.handle(_:isCeilingTimeout:)`
    /// is the one consumer that needed this distinction (it gates on
    /// `wasActive` to tell a real completion apart from an unrelated
    /// permission-button click - see that file's header - and used to clear
    /// that flag on the ceiling's forced failure too, silently discarding any
    /// later, real, successful completion). `DictationController`'s own
    /// status card has no such gating and already showed the eventual real
    /// correction unconditionally.
    private func report(_ status: DictationStatus, isCeilingTimeout: Bool = false) {
        lastReportedStatus = status
        if status == .transcribing {
            hardCeilingWorkItem?.cancel()
            let capturedAudioSeconds = recordingStartedAt.map { Date().timeIntervalSince($0) } ?? 0
            let ceiling = Self.hardCeilingDuration(forCapturedAudioSeconds: capturedAudioSeconds)
            let workItem = DispatchWorkItem { [weak self] in
                guard let self, self.lastReportedStatus == .transcribing else { return }
                self.lastReportedStatus = .didNotCatchThat
                self.onStatusChanged?(.didNotCatchThat, true)
            }
            hardCeilingWorkItem = workItem
            DispatchQueue.main.asyncAfter(deadline: .now() + ceiling, execute: workItem)
        } else {
            hardCeilingWorkItem?.cancel()
            hardCeilingWorkItem = nil
        }
        onStatusChanged?(status, isCeilingTimeout)
    }

    /// Fired on every state transition (recording start/stop, back to ready,
    /// a permission gap discovered at record time) - `DictationController`
    /// subscribes while visible so the page never shows a stale status.
    ///
    /// The second parameter, `isCeilingTimeout`, is `true` only for the one
    /// call `report(_:isCeilingTimeout:)`'s hard-ceiling watchdog itself
    /// makes (see that method's doc comment) - every other call passes
    /// `false`, including the real, final correction that always follows a
    /// ceiling-forced display once the actual pipeline completes.
    var onStatusChanged: ((DictationStatus, Bool) -> Void)?

    /// Fired with the final recognized text and real recording duration right
    /// after a successful paste (phase 2, fm/grandline-dictation-phase2) -
    /// this is exactly the "real, pasted text" moment the task brief's
    /// history acceptance criteria describes, so `AppDelegate` wires this
    /// straight into `DictationStore.recordHistory`. Never fired for an
    /// empty/"didn't catch that" result.
    var onTranscript: ((String, TimeInterval) -> Void)?

    /// Supplies the captain's personal vocabulary (phase 2) at the moment a
    /// new recording begins - read fresh every time rather than cached, so
    /// an edit made on the Dictation page takes effect on the very next
    /// recording with no restart needed. `nil`/empty is a normal, harmless
    /// state (no bias applied).
    var vocabularyProvider: (() -> [String])?

    /// Reports whether the "Clean up my sentences" toggle (phase 3) is on -
    /// read fresh at the moment a dictation finishes, not cached, so a toggle
    /// flipped mid-recording takes effect on that very dictation's result.
    /// `nil`/`false` means "paste the raw transcript," matching every other
    /// provider closure's own "absent means off/empty" convention above.
    var cleanupEnabledProvider: (() -> Bool)?

    /// Reports whether the "Use local Whisper engine" toggle is on
    /// (fm/grandline-dictation-whisper-engine) - read fresh at the start of
    /// every recording, matching every other provider closure's convention.
    var localWhisperEnabledProvider: (() -> Bool)?

    /// Resamples the live tap audio to 16kHz mono Float32 for the local
    /// Whisper engine, accumulating across the whole recording - only ever
    /// actually used when `localWhisperEnabledProvider` is true, so the
    /// default (toggle off) path pays no extra CPU for this at all beyond
    /// the one `providerProviders?() ?? false` check.
    private let whisperResampler = DictationAudioResampler()

    /// Loaded when the dictation key goes down (R5-PERF-02's pre-warm) and
    /// kept while the Mac is on AC power. On battery or in Low Power Mode it
    /// is released after `whisperIdleUnloadInterval`, and under memory
    /// pressure it is released at once. See `whisperIdleUnloadInterval` for why
    /// "cached for the app's whole lifetime" used to be an energy bug, and
    /// `idleDeadlineDecision` for why it no longer is on AC. Loading is not
    /// free (`WhisperCppEngine.init?` reads and parses a ~574MB model), and
    /// whether the model exists at all is still re-checked from `beginCapture`,
    /// since a captain could delete/redownload it between recordings.
    ///
    /// Guarded by `whisperEngineLock`: loaded on `whisperLoadQueue` and
    /// released from the main thread by the idle timer, which without a lock is
    /// a real data race on a reference (GL-28's rule).
    private var cachedWhisperEngine: WhisperCppEngine?
    private var cachedWhisperEngineModelPath: String?
    private let whisperEngineLock = NSLock()

    /// R5-PERF-02: every load goes through this one serial queue, so the
    /// pre-warm started on key-down and the transcription at key-up never
    /// parse the model twice. The second caller waits for the first load and
    /// then finds it cached.
    private let whisperLoadQueue = DispatchQueue(label: "com.manjesh.grandline.dictation.whisper-load",
                                                 qos: .userInitiated)

    /// R5-PERF-02: releases a resident engine as soon as the system reports
    /// memory pressure. Installed while an engine is resident, cancelled when
    /// it is released. Main-thread only.
    private var whisperMemoryPressureSource: DispatchSourceMemoryPressure?

    /// T5: whether this engine currently has a tap on the input node. Reading
    /// `audioEngine.inputNode` instantiates it, which blocks in a process with
    /// no audio input, so every teardown path asks this first.
    private var tapInstalled = false
    private var whisperIdleUnload: DispatchWorkItem?

    /// How long a loaded local Whisper engine stays resident after the last
    /// dictation finishes with it.
    ///
    /// **E2 of `data/grand-line-e2e-audit/report.md`, and the captain's own
    /// framing of it: "The Dictation has an ready key which we have configured
    /// and should be active only when this key is selected, we don't need any
    /// background process."** Creating a whisper context creates a ggml Metal
    /// device whose residency-set keeper is an infinite `usleep(5ms)` loop -
    /// **200 wake-ups per second for the life of the process**, which the
    /// audit's 5-second `sample` of the captain's real instance found in
    /// *all 3259 samples*, matching Activity Monitor's "202 idle wake-ups"
    /// exactly. Sustained wake-up rate is weighted heavily in the Energy
    /// Impact score on Apple Silicon, and the same context pins ~600MB of
    /// model memory and holds GPU residency sets. One dictation this session
    /// was enough to start it, forever.
    ///
    /// `whisper_free` (this engine's `deinit`) runs `ggml_metal_rsets_free`,
    /// which is what actually stops that thread - so releasing the engine is
    /// the fix, and nothing short of releasing it is.
    ///
    /// 2 minutes rather than the report's suggested 5-10: the captain's
    /// instruction is that this must not be a background process, and a
    /// waker running ten minutes after the ready key was last touched is one.
    /// Two minutes still covers a burst of dictations (the case the cache
    /// exists for) while making "idle" mean idle. The reload it costs is a
    /// one-time Metal-accelerated model load, against a permanent 200Hz
    /// waker - which is not a close trade.
    ///
    /// **R5-PERF-02 changed the trade on AC power.** Review #5 measured that
    /// reload as the 703MB peak footprint and a multi-second delay at the
    /// start of most dictations, because most are more than two minutes
    /// apart. The 200Hz waker is now gone once the engine is idle: the vendored
    /// ggml parks its residency thread when the keep-alive runs out (local
    /// patch 1 in `Vendor/whisper.cpp/README.md`). So a resident engine on AC
    /// costs memory and nothing else, and this deadline only *releases* on
    /// battery or in Low Power Mode. On AC it re-arms itself, which is how an
    /// unplugged Mac still lets go within one interval.
    static let whisperIdleUnloadInterval: TimeInterval = 120

    /// What the idle deadline does (R5-PERF-02). Pure, so the policy is
    /// testable without the 574MB model.
    enum IdleDeadlineDecision: Equatable {
        /// Nothing is loaded, so there is nothing to keep or release.
        case nothingResident
        /// On AC power: stay loaded, look again after one more interval.
        case stayResident
        /// On battery or in Low Power Mode: release now.
        case release
    }

    static func idleDeadlineDecision(isResident: Bool, prefersReducedPower: Bool) -> IdleDeadlineDecision {
        guard isResident else { return .nothingResident }
        return prefersReducedPower ? .release : .stayResident
    }

    #if FM_SELFTESTS
    /// Shortens the idle window so `DictationEngineSelfTest` can prove the
    /// release actually fires rather than only that it was scheduled. Never
    /// set in the shipping app (GL-27 keeps this whole seam out of release).
    static var whisperIdleUnloadIntervalOverrideForTests: TimeInterval?
    #endif

    /// Whether *this specific recording* is using the local Whisper engine -
    /// decided once at `beginCapture` time (toggle + model ready + engine
    /// loads), not re-checked mid-recording, so a toggle flip while already
    /// recording can't switch engines mid-flight.
    private var usingLocalWhisperThisRecording = false

    /// Wall-clock time the current capture actually started (audio engine
    /// running) - `finish(text:)` uses this to compute the real duration
    /// recorded into history. `nil` outside of an active capture.
    private var recordingStartedAt: Date?

    init(locale: Locale = Locale(identifier: "en-US")) {
        self.locale = locale
    }

    /// Tracks "the captain still wants to record" across an async permission
    /// request - the hold-to-record gesture that triggered `startRecording()`
    /// can easily release before a system permission dialog resolves (the
    /// captain's very first, brief tap of Right ⌥ Option is the common case
    /// this exists for). `stopRecording()` clears it so a permission grant
    /// that lands *after* the key was already released doesn't start
    /// recording anyway.
    private var wantsToRecord = false

    // MARK: A box that takes the words (Vegapunk, Phase 3)

    /// The box the next capture's words go to, from
    /// `startRecording(deliveringTo:)` until the capture begins.
    private var pendingBox: BoxSession?
    /// The box this recording's words go to, from the capture's start until
    /// `finish` takes it.
    private var boxSession: BoxSession?
    /// The statuses reported now belong to a box's recording, from its
    /// capture until its last report. Its words never paste, and the shell
    /// keeps the floating HUD out of it: the box shows its own recording.
    private(set) var reportsForBox = false

    /// The one recording a box started. Its words go to the box even if the
    /// box is gone by then, and so go nowhere: they never paste.
    private final class BoxSession {
        weak var target: DictationDeliveryTarget?
        init(_ target: DictationDeliveryTarget) { self.target = target }
    }

    /// The engine is between a start and that recording's last report, so a
    /// box waits rather than starting a second recording over it.
    var isBusy: Bool { wantsToRecord || isRecording || pendingBox != nil || reportsForBox }

    /// Vegapunk, Phase 3: a recording whose words go to `target` - the
    /// message box - and never to a paste. `target` hears the words as they
    /// are recognised, then exactly one of `dictationDelivered` or
    /// `dictationEnded`. The box stops it with `stopRecording()`, as the
    /// hotkey's release does. A no-op while `isBusy`.
    func startRecording(deliveringTo target: DictationDeliveryTarget) {
        guard !isBusy else { return }
        pendingBox = BoxSession(target)
        wantsToRecord = true
        beginIfPermissionsReady()
    }

    /// A box's recording ended with no words: its last report has been
    /// made, so the statuses are the hotkey's again.
    private func endBoxSession(_ box: BoxSession?, status: DictationStatus) {
        guard let box else { return }
        reportsForBox = false
        box.target?.dictationEnded(status)
    }

    /// Called by `DictationHotkey`'s onDown. A no-op if already recording.
    /// Drives the real system permission prompts inline the first time
    /// Microphone/Speech Recognition access is genuinely needed - the actual
    /// "hold Right ⌥ Option" usage flow the task brief describes, not just
    /// the Dictation page's own manual "Request access" buttons.
    func startRecording() {
        guard !isRecording else { return }
        wantsToRecord = true
        beginIfPermissionsReady()
    }

    private func beginIfPermissionsReady() {
        guard wantsToRecord else { return }
        if DictationPermissions.microphone == .notDetermined {
            DictationPermissions.requestMicrophone { [weak self] _ in self?.beginIfPermissionsReady() }
            return
        }
        if DictationPermissions.speechRecognition == .notDetermined {
            DictationPermissions.requestSpeechRecognition { [weak self] _ in self?.beginIfPermissionsReady() }
            return
        }
        guard DictationPermissions.microphone == .granted,
              DictationPermissions.speechRecognition == .granted,
              let recognizer, recognizer.isAvailable else {
            let status = DictationPermissions.currentStatus()
            let box = pendingBox
            pendingBox = nil
            if box != nil { wantsToRecord = false }
            report(status)
            endBoxSession(box, status: status)
            return
        }
        beginCapture(recognizer: recognizer)
    }

    private func beginCapture(recognizer: SFSpeechRecognizer) {
        guard wantsToRecord, !isRecording else { return }
        let request = SFSpeechAudioBufferRecognitionRequest()
        // Partial results are required, not optional: see `bestTranscriptSeen`
        // above for the real, live-reproduced failure mode this fixes (a
        // final result can arrive with an empty transcript even though an
        // immediately-prior partial result had the real, correct one).
        request.shouldReportPartialResults = true
        if recognizer.supportsOnDeviceRecognition {
            request.requiresOnDeviceRecognition = true
        }
        // Phase 2: bias recognition toward the captain's own personal
        // vocabulary - a real, documented API for exactly this purpose
        // (`SFSpeechRecognitionRequest.contextualStrings`), not a cosmetic
        // list. Read fresh on every recording, never cached.
        let vocabulary = vocabularyProvider?() ?? []
        if !vocabulary.isEmpty {
            request.contextualStrings = vocabulary
        }
        recognitionRequest = request
        isFinishing = false
        bestTranscriptSeen = ""
        finishTimeoutWorkItem?.cancel()
        finishTimeoutWorkItem = nil
        boxSession = pendingBox
        pendingBox = nil
        reportsForBox = boxSession != nil

        // Decided once, here, not re-checked mid-recording - see
        // `usingLocalWhisperThisRecording`'s doc comment. Still runs the
        // Apple Speech pipeline below unconditionally either way: this is
        // deliberate, not wasted work. Running both in parallel means a
        // local-Whisper transcription failure (model fails to load, produces
        // no usable text) has an already-computed Apple transcript to fall
        // back to immediately in `finish(text:)`, with no extra latency and
        // no separate "try Apple after Whisper already failed" code path
        // that would itself need its own timeout/fallback handling.
        usingLocalWhisperThisRecording = localWhisperEnabledProvider?() ?? false
        if usingLocalWhisperThisRecording {
            whisperResampler.reset()
            // R5-PERF-02: start loading now, while the captain is still
            // speaking, rather than after the key comes up. A cold load is
            // seconds of disk and Metal setup, and this overlaps it with the
            // recording instead of adding it to the wait for the paste.
            prewarmWhisperEngine()
            // E2 (tech debt): a dictation started just before the idle deadline
            // and held through it used to have the engine released mid-recording
            // and re-parse the 547MB model at finish. Correctness was never at
            // risk (the background transcribe holds its own strong reference),
            // but the latency was real and avoidable. Re-armed by
            // `scheduleWhisperIdleUnload()` at the end of that transcription.
            whisperIdleUnload?.cancel()
            whisperIdleUnload = nil
        }

        let inputNode = audioEngine.inputNode
        let format = inputNode.outputFormat(forBus: 0)
        inputNode.removeTap(onBus: 0)
        // T5: this closure runs on `AVAudioEngine`'s real-time render thread,
        // and it used to read `self.recognitionRequest` (an Optional class
        // reference) and `self.usingLocalWhisperThisRecording` - both written
        // on the main thread. GL-28(d) locked the resampler's sample array and
        // left these two unguarded, which is a formal data race (a tap callback
        // can race `finish()`'s nil-store on that reference), even where arm64
        // makes the store look atomic.
        //
        // Snapshotted rather than locked: both are fixed for the whole of a
        // recording, and taking a lock on the audio render thread is the worse
        // of the two fixes. `request` is the same object the recogniser already
        // holds, and the tap is removed before anything drops it (see
        // `finish`), so nothing is appended to a request that has gone away.
        let capturedRequest = request
        let usesLocalWhisper = usingLocalWhisperThisRecording
        tapInstalled = true
        inputNode.installTap(onBus: 0, bufferSize: 1024, format: format) { [weak self] buffer, _ in
            capturedRequest.append(buffer)
            if usesLocalWhisper {
                self?.whisperResampler.append(buffer)
            }
        }

        audioEngine.prepare()
        do {
            try audioEngine.start()
        } catch {
            removeTapIfInstalled()
            recognitionRequest = nil
            let status = DictationPermissions.currentStatus()
            let box = boxSession
            boxSession = nil
            if box != nil { wantsToRecord = false }
            report(status)
            endBoxSession(box, status: status)
            return
        }

        isRecording = true
        recordingStartedAt = Date()
        report(.recording)

        recognitionTask = recognizer.recognitionTask(with: request) { [weak self] result, error in
            guard let self else { return }
            if let result {
                let text = result.bestTranscription.formattedString
                if !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    self.bestTranscriptSeen = text
                    self.boxSession?.target?.dictationHeard(text)
                }
                if result.isFinal {
                    self.finish(text: text)
                }
            } else if let error {
                let nsError = error as NSError
                if nsError.domain == Self.systemDictationDisabledErrorDomain,
                   nsError.code == Self.systemDictationDisabledErrorCode {
                    // Live-confirmed on a real Mac (System Settings > Keyboard
                    // > Dictation toggled off, a real recognitionTask run):
                    // this exact domain/code, with no usable transcript ever
                    // possible in this state - report the specific,
                    // actionable status directly rather than falling into the
                    // generic "Didn't catch that" bucket below. See
                    // `DictationStatus.systemDictationDisabled`'s doc comment.
                    self.finish(text: nil, systemDictationDisabled: true)
                    return
                }
                // A real error still might trail a good partial result (e.g.
                // a transient no-speech-detected error after real words were
                // already recognized) - `finish` falls back to
                // `bestTranscriptSeen` rather than discarding it outright.
                self.finish(text: nil)
            }
        }
    }

    /// Called by `DictationHotkey`'s onUp. Stops capturing audio immediately
    /// and signals end-of-audio to the recognizer; the recognizer's own
    /// completion (above) is what actually finishes the pipeline and pastes,
    /// since a final result can arrive slightly after `endAudio()`.
    ///
    /// Guards on `isRecording`, which `finish(text:)` now also clears the
    /// moment recognition actually ends (see that method's doc comment) -
    /// so if recognition already completed before the hotkey was released,
    /// this call correctly no-ops instead of re-triggering the stuck-forever
    /// race a captain hit with Right ⌘ Command configured (reproduced live
    /// and just as reproducible with the default Right ⌥ Option - it's a
    /// pure timing race, not specific to either key; see this file's header
    /// and `CLAUDE.md`'s Dictation section for the full writeup).
    private func removeTapIfInstalled() {
        guard tapInstalled else { return }
        tapInstalled = false
        audioEngine.inputNode.removeTap(onBus: 0)
    }

    /// F-05: drop a recording without transcribing or pasting anything - a
    /// voice memo took the key over (Right ⌥ was pressed first, then ⇧).
    func discardRecording() {
        wantsToRecord = false
        guard isRecording else { return }
        isRecording = false
        finishTimeoutWorkItem?.cancel()
        finishTimeoutWorkItem = nil
        removeTapIfInstalled()
        _audioEngine?.stop()   // PF6: never build one just to stop it.
        recognitionTask?.cancel()
        recognitionTask = nil
        recognitionRequest = nil
        bestTranscriptSeen = ""
        recordingStartedAt = nil
        let box = boxSession
        boxSession = nil
        report(.ready)
        endBoxSession(box, status: .ready)
    }

    func stopRecording() {
        wantsToRecord = false
        // A box stopped before its capture began (a permission prompt still
        // open): it ends here, with nothing heard.
        if !isRecording, let box = pendingBox {
            pendingBox = nil
            endBoxSession(box, status: DictationPermissions.currentStatus())
        }
        guard isRecording else { return }
        isRecording = false
        report(.transcribing)
        removeTapIfInstalled()
        _audioEngine?.stop()   // PF6: never build one just to stop it.
        recognitionRequest?.endAudio()

        // A final result can be delayed indefinitely (or, per the quirk
        // `bestTranscriptSeen` exists for, arrive but carry no usable text) -
        // this timeout is what turns "wait forever" into "finalize with
        // whatever was actually heard, or say so honestly."
        let workItem = DispatchWorkItem { [weak self] in self?.finish(text: nil) }
        finishTimeoutWorkItem = workItem
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.finishTimeout, execute: workItem)
    }

    private func finish(text: String?, systemDictationDisabled: Bool = false) {
        guard !isFinishing else { return }
        isFinishing = true
        // This recording's box, if a box started it: carried to the one
        // place its words land, so they never reach a paste.
        let box = boxSession
        boxSession = nil
        finishTimeoutWorkItem?.cancel()
        finishTimeoutWorkItem = nil
        recognitionTask?.cancel()
        recognitionTask = nil
        // T5: the tap holds the request, so it has to come off first - dropping
        // the reference while a tap callback might still be running is the race
        // this fix exists to remove.
        //
        // Guarded on `tapInstalled` rather than removed unconditionally:
        // touching `audioEngine.inputNode` *instantiates* it, and in a process
        // with no audio input (a headless self-test) that blocks. Reaching for
        // it only when this engine genuinely installed a tap keeps that off the
        // no-recording path entirely.
        removeTapIfInstalled()
        recognitionRequest = nil

        // The real root cause of the stuck-forever bug this method's header
        // now documents: recognition can complete (a real final result, OR -
        // as live-reproduced here - a fast error like "Siri and Dictation
        // are disabled") *before* the hotkey is ever released. `isRecording`
        // used to stay `true` in that case (only `stopRecording()` ever
        // cleared it), so the *later* `stopRecording()` call on release
        // would still pass its own `guard isRecording`, overwrite the status
        // this method is about to set back to `.transcribing`, and schedule
        // a second `finishTimeoutWorkItem` - whose eventual `finish(text:)`
        // call then hit the `guard !isFinishing` above and returned with no
        // status update at all. Stuck on "Transcribing…" forever, with no
        // error and no revert. Tearing capture down right here, the moment
        // recognition actually ends, closes that race: by the time
        // `stopRecording()` runs later, `isRecording` is already `false` and
        // it correctly no-ops instead of stomping this method's own result.
        if isRecording {
            isRecording = false
            removeTapIfInstalled()
            _audioEngine?.stop()   // PF6: never build one just to stop it.
        }

        // No usable transcript is ever possible in this state (recognition
        // never really ran) - report the specific status directly rather
        // than falling through the generic empty-text handling below, which
        // would otherwise indistinguishably report `.didNotCatchThat`.
        if systemDictationDisabled {
            report(.systemDictationDisabled)
            endBoxSession(box, status: .systemDictationDisabled)
            return
        }

        let trimmed = text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let appleText = !trimmed.isEmpty ? text! : (bestTranscriptSeen.isEmpty ? nil : bestTranscriptSeen)
        let duration = recordingStartedAt.map { Date().timeIntervalSince($0) } ?? 0
        recordingStartedAt = nil

        // The local Whisper engine (fm/grandline-dictation-whisper-engine) is
        // attempted only when this specific recording opted into it (decided
        // once at `beginCapture`, see `usingLocalWhisperThisRecording`'s doc
        // comment) - the default (toggle off) path skips this block
        // entirely and goes straight to the Apple-computed `appleText`,
        // exactly matching this method's pre-existing behavior byte for
        // byte. `whisper_full` runs on a background queue since it can take
        // a real, noticeable amount of time on CPU; the already-computed
        // `appleText` is what a failed/empty local transcription falls back
        // to, with no extra latency for that fallback path.
        guard usingLocalWhisperThisRecording else {
            finishWithFinalText(appleText, duration: duration, box: box)
            return
        }

        let samples = whisperResampler.samples
        let vocabulary = vocabularyProvider?() ?? []
        let initialPrompt = vocabulary.isEmpty ? nil : vocabulary.joined(separator: ", ")
        let modelReady = WhisperModelManager.shared.isReady
        let modelPath = WhisperModelManager.shared.modelPathOnDisk
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            var whisperText: String?
            if modelReady {
                // FR5-PF-03: on the one serial queue, so a voice memo using
                // the same engine is never inside `whisper_full` at once.
                whisperText = self?.withWhisperEngine(modelPath: modelPath) {
                    $0.transcribe(samples: samples, initialPrompt: initialPrompt, language: "en", cancellation: nil)
                } ?? nil
            }
            DispatchQueue.main.async {
                // A missing model, a load failure, or an empty/failed
                // transcription all fall back to the Apple Speech result
                // computed in parallel above - a broken local engine must
                // never mean dictation stops working entirely.
                self?.finishWithFinalText(whisperText ?? appleText, duration: duration, box: box)
                // E2: the engine is resident from here until the ready key is
                // used again or this fires.
                self?.scheduleWhisperIdleUnload()
            }
        }
    }

    /// Loads (or reuses the cached) local Whisper engine for `modelPath` and
    /// runs `body` with it - called from a background queue, by `finish(text:)`
    /// above and by a voice memo (`WhisperEngineSharing`). Serialised on
    /// `whisperLoadQueue`, so a pre-warm still in flight is waited for rather
    /// than duplicated, and (FR5-PF-03) so two callers are never inside
    /// `whisper_full` on one context at once. Caching across recordings
    /// avoids re-parsing the ~574MB model file on every single dictation,
    /// which would otherwise be a real, noticeable delay before the local
    /// engine could start transcribing at all.
    func withWhisperEngine<T>(modelPath: String, _ body: (WhisperTranscribing) -> T) -> T? {
        dispatchPrecondition(condition: .notOnQueue(.main))
        return whisperLoadQueue.sync {
            guard let engine = loadWhisperEngineOnLoadQueue(modelPath: modelPath) else { return nil }
            return body(engine)
        }
    }

    /// FR5-PF-03: how many long jobs (a memo transcribed window by window)
    /// are using the engine. While any is, the idle release waits, so the
    /// model is not parsed again between two windows. Main thread only.
    private var sharedWhisperUses = 0

    func beginSharedWhisperUse() {
        dispatchPrecondition(condition: .onQueue(.main))
        sharedWhisperUses += 1
    }

    func endSharedWhisperUse() {
        dispatchPrecondition(condition: .onQueue(.main))
        sharedWhisperUses = max(0, sharedWhisperUses - 1)
        // Armed here, as after a dictation, so an engine a memo loaded is
        // released on battery like one Dictation loaded (E2).
        if sharedWhisperUses == 0, isWhisperEngineResident { scheduleWhisperIdleUnload() }
    }

    /// R5-PERF-02: load the engine in the background, when the dictation key
    /// goes down. A no-op unless local Whisper is on and its model is ready,
    /// and a cheap one when the engine is already resident.
    private func prewarmWhisperEngine() {
        guard WhisperModelManager.shared.isReady else { return }
        let modelPath = WhisperModelManager.shared.modelPathOnDisk
        whisperLoadQueue.async { [weak self] in
            guard self?.loadWhisperEngineOnLoadQueue(modelPath: modelPath) != nil else { return }
            // Armed here as well as after a transcription, because a recording
            // can end without reaching the local-Whisper finish (too short,
            // cancelled, a permission lost), and an engine nobody arms a
            // deadline for would stay resident on battery.
            DispatchQueue.main.async { self?.scheduleWhisperIdleUnload() }
        }
    }

    private func loadWhisperEngineOnLoadQueue(modelPath: String) -> WhisperCppEngine? {
        dispatchPrecondition(condition: .onQueue(whisperLoadQueue))
        whisperEngineLock.lock()
        if let cachedWhisperEngine, cachedWhisperEngineModelPath == modelPath {
            whisperEngineLock.unlock()
            return cachedWhisperEngine
        }
        whisperEngineLock.unlock()
        // Deliberately not holding the lock across the load: it reads and
        // parses ~547MB, and the only other toucher is the idle timer, whose
        // job is to release a *stale* engine - releasing one while this load
        // is in flight is harmless (the new one is assigned below). Note the
        // timer is armed at the *end* of a transcription and cancelled at the
        // start of the next `beginCapture`, so it cannot fire mid-recording;
        // the comment here used to say it was "rearmed after every dictation",
        // which described neither end of that.
        guard let engine = WhisperCppEngine(modelPath: modelPath) else { return nil }
        whisperEngineLock.lock()
        cachedWhisperEngine = engine
        cachedWhisperEngineModelPath = modelPath
        whisperEngineLock.unlock()
        DispatchQueue.main.async { [weak self] in self?.watchMemoryPressureWhileResident() }
        return engine
    }

    /// R5-PERF-02: a resident engine is the largest thing this app holds, so
    /// it is the first thing to give back when the system asks.
    private func watchMemoryPressureWhileResident() {
        dispatchPrecondition(condition: .onQueue(.main))
        guard whisperMemoryPressureSource == nil, isWhisperEngineResident else { return }
        let source = DispatchSource.makeMemoryPressureSource(eventMask: [.warning, .critical], queue: .main)
        source.setEventHandler { [weak self] in self?.releaseWhisperEngine(reason: "memory pressure") }
        whisperMemoryPressureSource = source
        source.resume()
    }

    /// E2: arm (or re-arm) the idle release. Called on the main thread after
    /// every dictation that used the local engine, so a burst of dictations
    /// keeps pushing the release out and a genuinely idle app stops waking.
    private func scheduleWhisperIdleUnload() {
        whisperIdleUnload?.cancel()
        let item = DispatchWorkItem { [weak self] in self?.whisperIdleDeadlineReached() }
        whisperIdleUnload = item
        var interval = Self.whisperIdleUnloadInterval
        #if FM_SELFTESTS
        if let override = Self.whisperIdleUnloadIntervalOverrideForTests { interval = override }
        #endif
        DispatchQueue.main.asyncAfter(deadline: .now() + interval, execute: item)
    }

    /// R5-PERF-02: on AC power a resident engine stays, and the deadline
    /// re-arms so unplugging still releases it within one interval.
    private func whisperIdleDeadlineReached() {
        // Never mid-dictation: the pre-warm arms this while the key is still
        // held, and a long recording must not lose the engine it is about to
        // use.
        guard !isRecording, !isFinishing, sharedWhisperUses == 0 else {
            scheduleWhisperIdleUnload()
            return
        }
        switch Self.idleDeadlineDecision(isResident: isWhisperEngineResident,
                                         prefersReducedPower: PowerSource.prefersReducedBackgroundWork()) {
        case .nothingResident:
            whisperIdleUnload = nil
        case .stayResident:
            scheduleWhisperIdleUnload()
        case .release:
            releaseWhisperEngine(reason: "idle on battery")
        }
    }

    /// Drop the cached engine, which runs `whisper_free` -> the ggml Metal
    /// residency thread stops. Safe to call when nothing is loaded.
    func releaseWhisperEngine(reason: String) {
        whisperEngineLock.lock()
        let had = cachedWhisperEngine != nil
        cachedWhisperEngine = nil
        cachedWhisperEngineModelPath = nil
        whisperEngineLock.unlock()
        whisperIdleUnload?.cancel()
        whisperIdleUnload = nil
        whisperMemoryPressureSource?.cancel()
        whisperMemoryPressureSource = nil
        if had {
            AppLog.lifecycle.info("released the local Whisper engine (\(reason, privacy: .public))")
        }
    }

    /// True while a local Whisper engine is loaded - i.e. while the ggml Metal
    /// residency thread this app is responsible for is running.
    var isWhisperEngineResident: Bool {
        whisperEngineLock.lock()
        defer { whisperEngineLock.unlock() }
        return cachedWhisperEngine != nil
    }

    /// The one place both the Apple-only path and the local-Whisper path
    /// converge once a final transcript (or `nil`) has been decided - runs
    /// the optional "Clean up my sentences" rewrite and pastes/records the
    /// result, exactly like this method did before the local-engine option
    /// existed.
    private func finishWithFinalText(_ finalText: String?, duration: TimeInterval, box: BoxSession? = nil) {
        guard let finalText else {
            report(.didNotCatchThat)
            endBoxSession(box, status: .didNotCatchThat)
            return
        }

        guard cleanupEnabledProvider?() == true else {
            deliver(finalText, duration: duration, box: box)
            return
        }

        report(.cleaningUp)
        // Same vocabulary list `beginCapture` already biases live recognition
        // with, read fresh here too - see `DictationCleanup.swift`'s header
        // for why this whole-sentence pass can catch a misrecognition
        // `contextualStrings` alone couldn't prevent.
        let vocabulary = vocabularyProvider?() ?? []
        DictationCleanup.rewrite(finalText, vocabulary: vocabulary) { [weak self] result in
            guard let self else { return }
            switch result {
            case .success(let cleaned):
                self.deliver(cleaned, duration: duration, box: box)
            case .failure:
                // A cleanup failure (no network, not authenticated, claude
                // missing, a timeout, a garbled response) must never lose or
                // block the dictation - fall back to the raw transcript
                // rather than silently dropping the paste. See this file's
                // header for the full pipeline contract.
                self.deliver(finalText, duration: duration, box: box)
            }
        }
    }

    /// Pastes and records the final text (raw or, when the "Clean up my
    /// sentences" toggle is on and the rewrite succeeded, cleaned) - the one
    /// place both paths above converge, so paste and history always agree on
    /// which text was actually used.
    private func deliver(_ text: String, duration: TimeInterval, box: BoxSession? = nil) {
        // Vegapunk, Phase 3: a box's words go to the box, and nothing is
        // pasted or put on the clipboard. They are still the captain's
        // dictation, so history records them as it records a paste.
        if let box {
            onTranscript?(text, duration)
            report(DictationPermissions.currentStatus())
            reportsForBox = false
            box.target?.dictationDelivered(text)
            return
        }
        let outcome = Self.pasteAtCursor(text)
        onTranscript?(text, duration)
        // `DictationPermissions.currentStatus()` already reads
        // `AXIsProcessTrusted()` fresh, so it naturally resolves to
        // `.needsAccessibility` on the same `.skippedNoTrust` path
        // `pasteAtCursor` just took - the two calls can't disagree, since
        // both read the identical live trust state. The one outcome that
        // call can't distinguish on its own is `.eventCreationFailed`
        // (trust genuinely true, but `CGEvent(keyboardEventSource:...)`
        // itself returned `nil`) - vanishingly rare in practice, but still
        // real degradation the status must not paper over as `.ready`.
        switch outcome {
        case .posted:
            report(DictationPermissions.currentStatus())
        case .skippedNoTrust:
            report(.copiedOnly)
        case .eventCreationFailed:
            report(.copiedOnly)
        }
    }

    /// What actually happened the moment `pasteAtCursor` ran - the piece the
    /// old `Void` return type couldn't say, which is exactly how a real
    /// captain-reported bug (`fm/grandline-dictation-autopaste-not-firing`)
    /// stayed silent: the pasteboard write always succeeds, so a trust
    /// check that read false at that exact instant produced no error, no
    /// log, and a status that still resolved to something that read as
    /// success. See `deliver(_:duration:)`, the one caller.
    enum PasteOutcome: Equatable {
        /// The synthetic ⌘V was actually posted to the HID event tap.
        /// `CGEvent.post` itself returns no success/failure signal (Apple's
        /// API has none), so this only ever means "trust was true and both
        /// events were constructed" - not a delivery guarantee.
        case posted
        /// The live paste gate (`isAccessibilityTrustedForPaste`, which reads
        /// `CGPreflightPostEventAccess()` and `AXIsProcessTrusted()`) came
        /// back false at the moment of paste, and the once-per-launch
        /// `CGRequestPostEventAccess()` recovery did not turn it around in
        /// time for this dictation. Live-confirmed on this task (`AGENTS.md`'s "Verifying
        /// native UI bugs" convention, via a read-only `lldb -p` attach to
        /// the captain's own running instance): this is a real, reachable
        /// state even while System Settings > Privacy & Security >
        /// Accessibility shows a "Grand Line" row toggled on - the toggle
        /// reflects whichever grant `tccd` has on record, and a locally
        /// self-signed dev build (`TeamIdentifier=not set`) is exactly the
        /// case Apple's TCC is least willing to carry a grant across
        /// without re-confirmation (this repo's own rename history,
        /// `docs/history/45-rename-to-grand-line.md`, already documents the
        /// identical mechanism for the Keychain ACL). Toggling the row off
        /// and back on does not reliably fix this - removing it and
        /// re-adding it does.
        ///
        /// `fm/grand-line-dictation-autopaste-denied` measured why, from
        /// `tccd`'s own log on the captain's machine: the row stores the
        /// designated requirement the app had when it was granted, which for
        /// the self-signed "Grand Line Local Dev" build pinned the signing
        /// certificate's leaf hash. Recreating that certificate moved the
        /// hash, `tccd` logged "Failed to match existing code requirement" and
        /// denied, and a toggle is recorded as a `Modify` of the same stale
        /// row. `Scripts/check-signing-identity.sh` catches such a change at
        /// build time, and `Scripts/local-signing-identity.sh` now anchors
        /// the requirement on a local CA, so reissuing the certificate no
        /// longer moves it.
        case skippedNoTrust
        /// Trust was true, but `CGEvent(keyboardEventSource:virtualKey:keyDown:)`
        /// returned `nil` for one or both events - undocumented when this can
        /// happen and not reproduced live, but real degradation all the same,
        /// so it is never silently folded into `.posted`.
        case eventCreationFailed
    }

    /// Pastes `text` at the current cursor position in whichever app
    /// currently has focus.
    ///
    /// Chose `NSPasteboard` + a synthetic Cmd+V (`CGEvent`) over the
    /// Accessibility `AXUIElement` API (e.g. `kAXSelectedTextAttribute`)
    /// deliberately: `AXUIElement` text-insertion only works against apps
    /// that expose a conforming Accessibility text role for their focused
    /// element, which excludes most terminal emulators (including this app's
    /// own SwiftTerm-based Console tabs) and many Electron/web-based editors
    /// - a synthetic Cmd+V lands in any app that accepts a real paste
    /// keystroke, which is a strictly larger and more predictable set. Both
    /// approaches need the same Accessibility trust already required for the
    /// global hotkey (`DictationHotkey`), so there's no permission-cost
    /// difference between them - only a reliability one.
    /// GL-29's most important seam. Set, `pasteAtCursor` routes here instead
    /// of touching the pasteboard or posting a synthetic ⌘V - so a self-test
    /// can drive the whole finish/deliver path without typing the captain's
    /// test fixtures into whatever app happens to be frontmost, and without
    /// clobbering their clipboard. Never set in the shipping app.
    static var pasteSinkForTests: ((String) -> Void)?

    @discardableResult
    static func pasteAtCursor(_ text: String) -> PasteOutcome {
        if let sink = pasteSinkForTests {
            sink(text)
            return .posted
        }
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
        // GL-11: this used to `return` here with no log at all on a false
        // read - the one place a real captain report (clipboard updated,
        // nothing ever typed, status still read as success) went completely
        // dark. Every branch below logs, so `log show --predicate
        // 'subsystem == "com.manjesh.grandline.native" && category ==
        // "dictation"'` can now answer "did the trust check actually pass"
        // after the fact, not just "is it granted in Settings right now."
        if !isAccessibilityTrustedForPaste() {
            AppLog.dictation.notice("paste gate closed on the first read - asking macOS for post-event access before giving up")
            // The old code returned here, which is the whole of the captain's
            // report: the app knew it could not paste and did nothing about
            // it except tell the captain to go repair System Settings by
            // hand. `requestPostEventAccessIfNotYetAsked()` is the in-app
            // version of that repair - see its own doc comment.
            guard requestPostEventAccessIfNotYetAsked() else {
                AppLog.dictation.notice("paste skipped: no post-event access - transcript left on the pasteboard only")
                logClosedGateIdentity()
                return .skippedNoTrust
            }
            AppLog.dictation.notice("post-event access became true on request - continuing with the synthetic \u{2318}V")
        }
        // Virtual keycode 9 = 'v' (kVK_ANSI_V).
        let vKeyCode: CGKeyCode = 9
        let source = CGEventSource(stateID: .hidSystemState)
        let keyDown = CGEvent(keyboardEventSource: source, virtualKey: vKeyCode, keyDown: true)
        let keyUp = CGEvent(keyboardEventSource: source, virtualKey: vKeyCode, keyDown: false)
        guard let keyDown, let keyUp else {
            AppLog.dictation.error("paste skipped: CGEvent construction for the synthetic \u{2318}V returned nil despite AXIsProcessTrusted() == true")
            return .eventCreationFailed
        }
        keyDown.flags = .maskCommand
        keyUp.flags = .maskCommand
        let frontmost = NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? "unknown"
        keyDown.post(tap: .cghidEventTap)
        keyUp.post(tap: .cghidEventTap)
        AppLog.dictation.notice("posted synthetic \u{2318}V (frontmost app at post time: \(frontmost, privacy: .public))")
        return .posted
    }

    /// The two facts that decide a denied paste when System Settings shows
    /// the grant switched on, logged next to the denial.
    ///
    /// `fm/grand-line-dictation-autopaste-denied` found both on the captain's
    /// machine, and both are invisible from inside the app's own permission
    /// reads, which only ever say "false":
    ///
    /// - `tccd` compares every check against the designated requirement the
    ///   app had when the grant was made. When the signing certificate is
    ///   recreated the requirement moves, and `tccd` logs "Failed to match
    ///   existing code requirement" with both requirements. Logging ours here
    ///   makes the two logs comparable line for line.
    /// - A rebuild that replaces the bundle under a running copy leaves `tccd`
    ///   unable to read this process's signature at all (`-67034`), which
    ///   also denies until the app is relaunched.
    private static func logClosedGateIdentity() {
        let requirement = runningDesignatedRequirement() ?? "unavailable"
        let matchesDisk = KeychainKeyStore.runningCodeMatchesDisk()
        AppLog.dictation.notice("closed paste gate: running as \(requirement, privacy: .public); code matches its bundle on disk: \(matchesDisk, privacy: .public)")
    }

    /// This process's designated requirement as text, the same string
    /// `codesign -d -r-` prints for the bundle. `nil` when it cannot be read.
    static func runningDesignatedRequirement() -> String? {
        var code: SecCode?
        guard SecCodeCopySelf([], &code) == errSecSuccess, let code else { return nil }
        var staticCode: SecStaticCode?
        guard SecCodeCopyStaticCode(code, [], &staticCode) == errSecSuccess, let staticCode else { return nil }
        var requirement: SecRequirement?
        guard SecCodeCopyDesignatedRequirement(staticCode, [], &requirement) == errSecSuccess, let requirement else { return nil }
        var text: CFString?
        guard SecRequirementCopyString(requirement, [], &text) == errSecSuccess, let text else { return nil }
        return text as String
    }

    // MARK: Probe / self-test surface (GL-29)

    /// The finish/race/timeout state machine is the part of this file with
    /// three real shipped bugs in its history (the delayed-empty-final-result
    /// hang, the `.transcribing` stomp when recognition beats the key release,
    /// and the hard ceiling permanently winning over a slow-but-real result) -
    /// and all three were verified only by probes that were then reverted,
    /// which is exactly why the review called this the highest-risk untested
    /// subsystem. These shims are the permanent version of those probes.
    ///
    /// They drive the *real* methods; nothing here reimplements a decision.

    /// Stand in for a real capture having started, so `finish`/`stopRecording`
    /// see the state they would see mid-dictation.
    func debugBeginCaptureForTests(startedAt: Date = Date(), deliveringTo target: DictationDeliveryTarget? = nil) {
        isRecording = true
        isFinishing = false
        bestTranscriptSeen = ""
        boxSession = target.map(BoxSession.init)
        pendingBox = nil
        reportsForBox = boxSession != nil
        recordingStartedAt = startedAt
        usingLocalWhisperThisRecording = false
        report(.recording)
    }

    /// Feed a partial/final recognition result exactly as the real
    /// `recognitionTask` callback does, so the `bestTranscriptSeen` fallback
    /// is exercised rather than described.
    func debugNoteTranscriptForTests(_ text: String) {
        if !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            bestTranscriptSeen = text
            boxSession?.target?.dictationHeard(text)
        }
    }

    func debugFinishForTests(text: String?, systemDictationDisabled: Bool = false) {
        finish(text: text, systemDictationDisabled: systemDictationDisabled)
    }

    func debugStopRecordingForTests() { stopRecording() }

    var debugIsRecordingForTests: Bool { isRecording }
    var debugIsFinishingForTests: Bool { isFinishing }
    var debugBestTranscriptForTests: String { bestTranscriptSeen }

    /// E2: load the real local engine for `modelPath` through the *real*
    /// `loadWhisperEngine`, so a test that has a model on disk can prove the
    /// residency flag and the release both mean what they say.
    @discardableResult
    func debugLoadWhisperEngineForTests(modelPath: String) -> Bool {
        whisperLoadQueue.sync { loadWhisperEngineOnLoadQueue(modelPath: modelPath) } != nil
    }

    /// FR5-PF-03: how many long jobs hold the shared engine.
    var debugSharedWhisperUsesForTests: Int { sharedWhisperUses }

    /// E2: arm the idle release exactly as a finished local-Whisper dictation
    /// does.
    func debugScheduleWhisperIdleUnloadForTests() { scheduleWhisperIdleUnload() }

    /// R5-PERF-02: whether the idle deadline is still armed, so a suite can
    /// tell "re-armed on AC" from "released on battery".
    var debugIsWhisperIdleDeadlineArmedForTests: Bool { whisperIdleUnload != nil }

    /// R5-PERF-02: whether a memory-pressure source is watching the resident
    /// engine.
    var debugIsWatchingMemoryPressureForTests: Bool { whisperMemoryPressureSource != nil }

    static func debugHardCeilingDurationForTests(capturedAudioSeconds: TimeInterval) -> TimeInterval {
        hardCeilingDuration(forCapturedAudioSeconds: capturedAudioSeconds)
    }

    #if FM_SELFTESTS
    /// `fm/grandline-dictation-autopaste-not-firing`: this file's own doc
    /// comment on `isAccessibilityTrustedForPaste()` already said "so a test
    /// can stub it," but no stub ever existed - a self-test could only ever
    /// observe whichever way `AXIsProcessTrusted()` happened to read on
    /// *this* machine, which is exactly how a regression here could ship
    /// unnoticed on a CI runner that has never been Accessibility-trusted at
    /// all (every case would silently exercise only the untrusted branch).
    /// Overrides the live system read when set, restored to `nil` by every
    /// caller so a real `AXIsProcessTrusted()` read is what every other
    /// suite still sees.
    static var accessibilityTrustOverrideForTests: Bool?
    #endif

    /// Whether this process may post the synthetic ⌘V, decided from the
    /// two reads rather than the one.
    ///
    /// `fm/grand-line-dictation-autopaste-fix`: this used to be
    /// `AXIsProcessTrusted()` alone, and that is the wrong question for what
    /// this code actually does. `AXIsProcessTrusted()` answers "may this
    /// process drive other apps through the Accessibility *API*";
    /// `CGPreflightPostEventAccess()` answers "may this process *post* events",
    /// which is the operation below. They are two separate CoreGraphics /
    /// HIServices entry points reading TCC, and this app has already been
    /// burnt once by trusting a permission read that did not describe the
    /// thing being attempted (`AGENTS.md` gotcha (21) - a privacy-pane toggle
    /// shown ON is not proof a live check reads true). Taking either as
    /// sufficient is strictly more permissive than the old gate, so it can
    /// only ever add a paste attempt that used to be refused - it can never
    /// suppress one that used to happen.
    static func isAccessibilityTrustedForPaste() -> Bool {
        #if FM_SELFTESTS
        if let override = accessibilityTrustOverrideForTests { return override }
        #endif
        return pasteGateIsOpen(postEventAccess: CGPreflightPostEventAccess(), axTrusted: AXIsProcessTrusted())
    }

    /// The gate's rule, split out from the two live system reads so a test can
    /// assert it without depending on whichever way this machine happens to be
    /// configured - including the case the fix exists for
    /// (`postEventAccess: true, axTrusted: false`), which the old AX-only gate
    /// refused and this one allows.
    static func pasteGateIsOpen(postEventAccess: Bool, axTrusted: Bool) -> Bool {
        postEventAccess || axTrusted
    }

    /// Set once a request has actually been put to the OS this launch, so a
    /// captain dictating repeatedly against a closed gate is asked once, not
    /// once per sentence. GL-28: `pasteAtCursor` can run off the main thread
    /// (`SFSpeechRecognizer`'s `recognitionTask` callback carries no queue
    /// guarantee), so this latch is read and written under a lock rather than
    /// bare.
    private static var hasRequestedPostEventAccessThisLaunch = false
    private static let postEventAccessLock = NSLock()

    #if FM_SELFTESTS
    /// How many times `requestPostEventAccessIfNotYetAsked()` reached the real
    /// `CGRequestPostEventAccess()`. A suite must never pop a system dialog on
    /// the captain's own machine, so this is what proves it did not.
    static var postEventAccessRequestCountForTests = 0

    /// The once-per-launch latch is process-global, so the *first* suite case
    /// to reach a closed gate would otherwise consume it and leave every later
    /// case unable to tell "short-circuited by the test override" from
    /// "short-circuited by the latch". Reset it explicitly rather than relying
    /// on case order.
    static func debugResetPostEventAccessRequestStateForTests() {
        hasRequestedPostEventAccessThisLaunch = false
        postEventAccessRequestCountForTests = 0
    }
    #endif

    /// Ask macOS, at most once per launch, for the post-event access the paste
    /// needs - and report whether the gate is open afterwards.
    ///
    /// This is the actual fix for the captain's report. The prior round
    /// (`fm/grandline-dictation-autopaste-not-firing`,
    /// `docs/history/16-dictation.md`) established by a live `lldb -p` attach
    /// that the running process genuinely was not trusted while System
    /// Settings showed the row toggled on, and concluded that the only
    /// recovery was for the captain to remove and re-add the row by hand. The
    /// captain did that and the app still only ever copied - confirmed again
    /// on this task from the app's own log on the captain's real instance,
    /// which prints "paste skipped: AXIsProcessTrusted() read false" for every
    /// dictation.
    ///
    /// `CGRequestPostEventAccess()` presents the system's own post-event
    /// access prompt when macOS has no record for this app yet. It does
    /// **not** replace an existing record: measured on
    /// `fm/grand-line-dictation-autopaste-denied`, with a row pinned to an
    /// older certificate it answered `false` at once, showed nothing and
    /// wrote nothing, so that case still needs the row removed by hand (see
    /// `PasteOutcome.skippedNoTrust`). It cannot block on the captain's answer, so the
    /// dictation that raises the prompt still ends up copy-only and this
    /// function says `false` for it; the dictation after it takes the
    /// `alreadyAsked` path, re-reads the gate, and pastes. That is worth
    /// saying out loud in a PR rather than implying an instant fix.
    @discardableResult
    static func requestPostEventAccessIfNotYetAsked() -> Bool {
        #if FM_SELFTESTS
        // A forced override means a suite is driving this path deliberately.
        // Never put a real TCC prompt in front of the captain from a test.
        if accessibilityTrustOverrideForTests != nil { return false }
        #endif
        postEventAccessLock.lock()
        let alreadyAsked = hasRequestedPostEventAccessThisLaunch
        hasRequestedPostEventAccessThisLaunch = true
        postEventAccessLock.unlock()

        guard !alreadyAsked else {
            // The captain has already been shown the prompt this launch. If
            // they answered Allow, this read is now true and the paste goes
            // ahead on this very dictation; if they dismissed it, it is false
            // and nothing asks again until the next launch.
            AppLog.dictation.notice("post-event access already requested this launch - not asking again")
            return isAccessibilityTrustedForPaste()
        }
        #if FM_SELFTESTS
        postEventAccessRequestCountForTests += 1
        #endif
        askForPostEventAccessOnMain()
        // The prompt is asynchronous from this call's point of view, so the
        // dictation that raised it is still copy-only. Say `false` rather than
        // pretending otherwise - `.copiedOnly`'s own copy tells the captain
        // the next one will paste.
        return false
    }

    /// `CGRequestPostEventAccess()` presents a system alert, and `pasteAtCursor`
    /// is not guaranteed to be on the main thread (GL-04/GL-12's own
    /// reasoning) - so the OS call is hopped, while the once-per-launch
    /// decision above stays synchronous and therefore assertable.
    private static func askForPostEventAccessOnMain() {
        let ask = {
            let granted = CGRequestPostEventAccess()
            AppLog.dictation.notice("requested post-event access from macOS - it answered \(granted, privacy: .public)")
        }
        if Thread.isMainThread { ask() } else { DispatchQueue.main.async(execute: ask) }
    }
}

// MARK: - A box in this app that takes the words (Vegapunk, Phase 3)

/// A text box inside Grand Line that takes dictated words itself, rather
/// than a paste at the cursor: Vegapunk's message box. The engine calls it on
/// the main thread, and ends each recording with exactly one of
/// `dictationDelivered` and `dictationEnded`.
protocol DictationDeliveryTarget: AnyObject {
    /// The words heard so far in this recording, as recognition revises them.
    func dictationHeard(_ text: String)
    /// The recording's final words. Nothing was pasted.
    func dictationDelivered(_ text: String)
    /// The recording ended with no words: nothing was heard, a permission is
    /// missing, or it was dropped. `status` is what the engine reported.
    func dictationEnded(_ status: DictationStatus)
}

/// What a box needs from the engine, so a suite can drive a box with a fake.
protocol DictationBoxEngine: AnyObject {
    var isBusy: Bool { get }
    func startRecording(deliveringTo target: DictationDeliveryTarget)
    func stopRecording()
}

extension DictationEngine: DictationBoxEngine {}

/// A box that takes the dictation key while it has the keyboard focus: a
/// press of the key starts or stops the box's own recording (tap to toggle),
/// instead of a hold that pastes. The hotkey asks at each key-down.
protocol DictationKeyTarget: AnyObject {
    /// The box has the keyboard focus in the key window, and may record.
    var takesDictationKey: Bool { get }
    /// The dictation key went down while `takesDictationKey`.
    func dictationKeyPressed()
}

/// The boxes that may take the dictation key, held weakly. Main thread only:
/// the hotkey's monitors run there, and so does every box.
enum DictationKeyRouting {
    private final class Entry {
        weak var target: DictationKeyTarget?
        init(_ target: DictationKeyTarget) { self.target = target }
    }

    private static var entries: [Entry] = []

    static func register(_ target: DictationKeyTarget) {
        entries.removeAll { $0.target == nil || $0.target === target }
        entries.append(Entry(target))
    }

    static func unregister(_ target: DictationKeyTarget) {
        entries.removeAll { $0.target == nil || $0.target === target }
    }

    /// The box that takes the key now, if one does.
    static func focusedTarget() -> DictationKeyTarget? {
        for entry in entries {
            if let target = entry.target, target.takesDictationKey { return target }
        }
        return nil
    }
}
