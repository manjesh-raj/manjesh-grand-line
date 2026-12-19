// Grand Line - native macOS app.
//
// Vegapunk, Phase 3: dictation in the message box (V10). The captain picked
// Grand Line's own Dictation engine, so this records with the app's one
// `DictationEngine` and follows the Dictation page's own setting: Apple
// Speech on a fresh install, local Whisper when that page turns it on.
// `fm-inbox.sh say` and `fm-voice-relay.py` are not used.
//
// **The words go into the box, and nothing is sent.** A recording here is a
// box recording (`DictationEngine.startRecording(deliveringTo:)`): its words
// arrive through `DictationDeliveryTarget` and are inserted at the box's
// cursor, never pasted at a cursor somewhere else. The captain reads them and
// one press sends.
//
// **Tap to toggle.** While the box has the keyboard focus, a press of the
// Dictation key starts recording and the next press stops it
// (`DictationKeyRouting`), and the microphone button does the same. No
// Accessibility grant is needed, because nothing is pasted.
//
// **Long recordings in pieces.** After `pieceLength` (about 100 seconds)
// the recording is cut at the next pause, the piece's words go in, and the
// next piece starts as soon as they have. A pause is no new words heard for
// `pause`. The pause needed shortens after half a minute more, and a piece
// is cut at `pieceCeiling` even without one, so one recording is never
// unbounded. The engine runs one recognition at a time, so the next piece
// starts once the last one's words are in: usually well under a second at a
// pause, and a word spoken in that moment can be missed. That is why the cut
// waits for a pause.
//
// **When it stops.** The captain's press, the page leaving the screen, or
// the app locking. A recording the captain stopped still puts its words in.
// A piece that heard nothing ends the recording and says why.

import Foundation

final class VegapunkLineDictation: DictationDeliveryTarget {

    enum State: Equatable {
        case idle
        /// Recording a piece that began at `since`.
        case listening(since: Date)
        /// A piece was cut at a pause and its words are on their way. The
        /// next piece starts when they land.
        case writingDown
        /// The captain stopped, and the last piece's words are on their way.
        case finishing

        var isListening: Bool {
            if case .listening = self { return true }
            return false
        }
    }

    /// Why a press could not start a recording.
    enum Refusal: Equatable {
        case locked
        case busy
        case unavailable

        var message: String {
            switch self {
            case .locked: return "Grand Line is locked. Unlock it to talk."
            case .busy: return "Dictation is finishing another recording. Try again in a moment."
            case .unavailable: return "Dictation is not available yet."
            }
        }
    }

    struct Timing: Equatable {
        /// How long a piece runs before a pause cuts it.
        var pieceLength: TimeInterval = 100
        /// No new words for this long is a pause.
        var pause: TimeInterval = 1.5
        /// The pause that cuts a piece half a minute past `pieceLength`.
        var shortPause: TimeInterval = 0.6
        /// A piece is cut here even without a pause.
        var pieceCeiling: TimeInterval = 160
        /// How often a running piece looks for a pause.
        var tick: TimeInterval = 0.5
        /// How long the box waits for a stopped piece's words before it
        /// stops saying it is writing them down. Words that land later still
        /// go in.
        var deliveryWait: TimeInterval = 90
    }

    static let standardTiming = Timing()

    private(set) var state: State = .idle
    /// The current piece's words so far, as recognition revises them.
    private(set) var heard = ""
    /// Pieces whose words went in during this recording.
    private(set) var pieces = 0

    /// A piece's words, to put in at the box's cursor.
    var onWords: ((String) -> Void)?
    /// The state or the words heard changed.
    var onChange: (() -> Void)?
    /// A recording ended with no words in its last piece, and why.
    var onEnded: ((DictationStatus) -> Void)?

    private let engine: () -> DictationBoxEngine?
    private let timing: Timing
    private let clock: () -> Date
    private var lastHeardAt: Date?
    /// The piece was cut at a pause, so the next one starts when its words
    /// land. The captain's stop clears it.
    private var wantsMore = false
    private var timer: Timer?
    private var waitWatchdog: DispatchWorkItem?

    init(engine: @escaping () -> DictationBoxEngine? = { GrandLineServices.shared.dictationBox },
         timing: Timing = VegapunkLineDictation.standardTiming, clock: @escaping () -> Date = { Date() }) {
        self.engine = engine
        self.timing = timing
        self.clock = clock
    }

    deinit {
        timer?.invalidate()
        waitWatchdog?.cancel()
    }

    var isRecording: Bool { state != .idle }

    // MARK: The captain's press

    /// The microphone button, or the Dictation key while the box has the
    /// focus: starts a recording, or stops the one running.
    @discardableResult
    func toggle() -> Refusal? {
        switch state {
        case .idle:
            return start()
        case .listening, .writingDown:
            stop()
            return nil
        case .finishing:
            return nil
        }
    }

    func start() -> Refusal? {
        guard state == .idle else { return nil }
        guard AppLockGate.shared.allows(.dictation) else { return .locked }
        guard let engine = engine() else { return .unavailable }
        guard !engine.isBusy else { return .busy }
        pieces = 0
        beginPiece(engine)
        return nil
    }

    /// The captain's stop, the page leaving the screen, or the lock. The
    /// words heard so far still go in.
    func stop() {
        switch state {
        case .idle, .finishing:
            return
        case .writingDown:
            // The cut piece's words are already on their way: no next piece.
            wantsMore = false
            state = .finishing
            onChange?()
        case .listening:
            wantsMore = false
            state = .finishing
            stopTimer()
            armWaitWatchdog()
            onChange?()
            engine()?.stopRecording()
        }
    }

    // MARK: Pieces

    private func beginPiece(_ engine: DictationBoxEngine) {
        heard = ""
        lastHeardAt = nil
        wantsMore = false
        state = .listening(since: clock())
        startTimer()
        onChange?()
        // Last: a missing permission ends the recording at once, inside
        // this call, through `dictationEnded`.
        engine.startRecording(deliveringTo: self)
    }

    /// Looks for the pause that cuts a long piece. The timer's action.
    func tick() {
        guard case .listening(let since) = state else { return }
        let now = clock()
        let elapsed = now.timeIntervalSince(since)
        let quiet = now.timeIntervalSince(lastHeardAt ?? since)
        guard Self.shouldCut(elapsed: elapsed, quiet: quiet, timing: timing) else { return }
        wantsMore = true
        state = .writingDown
        stopTimer()
        armWaitWatchdog()
        onChange?()
        engine()?.stopRecording()
    }

    /// Whether a piece `elapsed` long, with no new words for `quiet`, is cut.
    static func shouldCut(elapsed: TimeInterval, quiet: TimeInterval, timing: Timing) -> Bool {
        if elapsed >= timing.pieceCeiling { return true }
        if elapsed >= timing.pieceLength + 30 { return quiet >= timing.shortPause }
        if elapsed >= timing.pieceLength { return quiet >= timing.pause }
        return false
    }

    private func startTimer() {
        stopTimer()
        // A selector rather than a block. A `Timer` block is `@Sendable`, and
        // this class is main-thread state rather than `Sendable`, so a block
        // that captures it is a diagnostic at strict concurrency, where the
        // gate (FR5-P-05) holds this file at zero. The target holds this
        // dictation weakly, as the block did.
        let target = VegapunkLineDictationTimerTarget(self)
        let timer = Timer(timeInterval: timing.tick, target: target,
                          selector: #selector(VegapunkLineDictationTimerTarget.fire(_:)),
                          userInfo: nil, repeats: true)
        // A pause is judged to the half second, so the timer may drift.
        timer.tolerance = timing.tick / 2
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func stopTimer() {
        timer?.invalidate()
        timer = nil
    }

    private func armWaitWatchdog() {
        waitWatchdog?.cancel()
        let watchdog = DispatchWorkItem { [weak self] in
            guard let self, self.state == .writingDown || self.state == .finishing else { return }
            self.wantsMore = false
            self.state = .idle
            self.heard = ""
            self.onChange?()
        }
        waitWatchdog = watchdog
        DispatchQueue.main.asyncAfter(deadline: .now() + timing.deliveryWait, execute: watchdog)
    }

    // MARK: DictationDeliveryTarget

    func dictationHeard(_ text: String) {
        guard state.isListening else { return }
        heard = text
        lastHeardAt = clock()
        onChange?()
    }

    func dictationDelivered(_ text: String) {
        waitWatchdog?.cancel()
        waitWatchdog = nil
        let words = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if !words.isEmpty {
            pieces += 1
            onWords?(words)
        }
        heard = ""
        if wantsMore, state == .writingDown, AppLockGate.shared.allows(.dictation), let engine = engine(),
           !engine.isBusy {
            beginPiece(engine)
            return
        }
        wantsMore = false
        stopTimer()
        state = .idle
        onChange?()
    }

    func dictationEnded(_ status: DictationStatus) {
        waitWatchdog?.cancel()
        waitWatchdog = nil
        wantsMore = false
        stopTimer()
        state = .idle
        heard = ""
        onEnded?(status)
        onChange?()
    }

    // MARK: Words

    /// What the box says while it records, or nil when it is not.
    var words: String? {
        switch state {
        case .idle:
            return nil
        case .listening:
            let tail = Self.tail(of: heard)
            return tail.isEmpty ? "Listening\u{2026}" : "Listening: \u{2026}\(tail)"
        case .writingDown:
            return "Writing down what you said\u{2026} the next part starts in a moment."
        case .finishing:
            return "Writing down what you said\u{2026}"
        }
    }

    /// The last few words heard, for the line under the box.
    static func tail(of text: String, limit: Int = 60) -> String {
        let words = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard words.count > limit else { return words }
        return String(words.suffix(limit)).trimmingCharacters(in: .whitespaces)
    }

    /// Why a recording ended with no words, in the box's own words.
    static func endedWords(_ status: DictationStatus) -> String? {
        switch status {
        case .didNotCatchThat: return "Didn\u{2019}t catch that. Press the microphone and try again."
        case .needsMicrophone: return "Grand Line needs microphone access to listen. The Dictation page asks for it."
        case .needsSpeechRecognition:
            return "Grand Line needs Speech Recognition access to listen. The Dictation page asks for it."
        case .systemDictationDisabled:
            return "macOS Dictation is off, so Grand Line can\u{2019}t turn speech into words."
        case .ready, .needsAccessibility:
            // Speech recognition was not available, or the recording was
            // dropped: nothing went in, and the box says so (GL-14).
            return "Nothing was written down. The Dictation page says whether dictation is ready."
        case .recording, .transcribing, .cleaningUp, .copiedOnly:
            return nil
        }
    }

    // MARK: Self-test surface

    #if FM_SELFTESTS
    var debugIsTimerRunning: Bool { timer != nil }
    var debugIsWaiting: Bool { waitWatchdog != nil }
    #endif
}

/// The tick timer's target. It holds the dictation weakly, so a timer left
/// running cannot keep a closed box's dictation alive.
private final class VegapunkLineDictationTimerTarget: NSObject {
    private weak var owner: VegapunkLineDictation?

    init(_ owner: VegapunkLineDictation) {
        self.owner = owner
    }

    @objc func fire(_ timer: Timer) {
        owner?.tick()
    }
}
