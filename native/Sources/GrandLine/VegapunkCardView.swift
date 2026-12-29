// Grand Line - native macOS app.
//
// Vegapunk, Phase 1: a card, drawn. One `HelmCard`, opened over the island
// for the picked row since the captain's full-page rework (`VegapunkCard` is
// the data, `VegapunkPopoverView` the place).
//
// From the top, in the study's decision card's shape: the header
// (`VegapunkCardHeader`) with the kind as a stamp chip (DECISION, NOTE or
// ATTENTION), the task id and a chip with the crewmate's model; then the
// themed line as a poster (CAPTAIN'S CALL, SHIP'S LOG, SIGNAL FLAG), the
// headline, the captain's own words when firstmate kept them ("You asked"),
// and the body. Then, for a call: its options as picks, a reply field and the
// day to defer it to. Then the exact commands the keys run, with the words an
// answer sends under them, the result of the last press, the card's closing
// line, and the footer: the count line and the buttons with their keys, and
// on a decision Chat with Return, which opens the thread.
//
// **Keys belong to the focused card.** ⌘1 presses the default button (the
// last one), ⌘2 to ⌘4 the others from right to left, R goes to the reply
// field, and Return opens the card's thread (Phase 3, `VegapunkThreadView`). They
// are handled here, and only while the window's first responder is this
// card or something inside it. Never as menu items, which would put one
// chord in two places (`NavigationCoherenceSelfTest` fails a duplicate), and
// never through an event monitor, which the lock gate would have to know of.
//
// **The card shows, the page runs.** A press calls `onAction`, and the page
// decides what runs (`VegapunkActions`). The card keeps what the captain is
// doing - the picks, the reply, the day - and says what came of it. Nothing
// reads as sent before the script has said so (GL-14).
//
// **A sent card is settled.** Once firstmate has recorded an answer or a put
// aside, the card keeps saying so until the fleet is read again: its write
// buttons go off, so a second press cannot send the call twice, and it
// offers no draft, so the words just sent are not kept as unsent.
//
// **A merge card (Phase 4) merges on one click and nothing else.** Its story
// and instruments sit under the headline (`VegapunkMergeStory`), and the
// pull request, its checks and the risk line sit directly over the buttons
// (`VegapunkMergeStrip`). It has no keys (`VegapunkCard.key(ofActionAt:)`),
// its Merge button never takes the keyboard focus, so neither Tab nor Space
// can reach it, and it is on only while the checks this card read are
// green (`VegapunkMergeGate`). VoiceOver can still press it by name, which
// is as deliberate as a click.
//
// **Words with chips (the card enhancements).** The headline, the body, the
// captain's own words and a reply are scanned (`VegapunkTextScan`), and a
// link, a path, a pull request, a commit, a branch, a task id or a key reads
// as a chip with Copy and its own action, inline in the words
// (`VegapunkRichText`, TextKit 2). Tab walks the chips in reading order,
// Return or Space runs the focused one, ⌘C copies it, and O on the card
// opens its main link. The headline stops at two lines and the body folds
// past six (C9). The header says where the card sits among the calls waiting,
// and J and K move to the next and the previous one (C15). Its ⋯ menu copies
// the card, shows the task's folder and Quick Looks the brief (C14).
//
// **A decision's preview (Phase 5) sits under its body**
// (`VegapunkPreviewSection`): the page its crewmate wrote, in a locked web
// view, or one calm line when there is none. A key pressed while that page
// has the focus is the page's, so none of the card's keys fire then: a
// press meant for the page never sends the card's answer. Escape takes the
// keys back from it.

import AppKit
import Quartz

final class VegapunkCardView: NSView, NSTextViewDelegate {

    /// What the last press came to, in the card's own words.
    enum Status: Equatable {
        case working(String)
        case done(String)
        case refused(String)
        case failed(String)
        case unknown(String)
        case read(String)
        /// Something changed under the captain, that nothing they pressed
        /// did: the question was reworded (FA-B-04).
        case notice(String)

        var text: String {
            switch self {
            case .working(let text), .done(let text), .refused(let text), .failed(let text), .unknown(let text),
                 .read(let text), .notice(let text):
                return text
            }
        }

        var tint: HelmTint {
            switch self {
            case .working: return .neutral
            case .done: return .good
            case .refused, .unknown, .notice: return .warn
            case .failed: return .critical
            case .read: return .info
            }
        }
    }

    /// A button or its key was pressed.
    var onAction: ((VegapunkCardAction.Role) -> Void)?
    /// The picks or the reply changed.
    var onEdit: (() -> Void)?
    /// A note's Got it, by its button or by ⌘1: the captain has read it.
    var onGotIt: (() -> Void)?
    /// Escape in the reply field: the card closes, and nothing is decided.
    var onClose: (() -> Void)?
    /// FA-UX-13: the lock line's Open Settings.
    var onOpenSettings: (() -> Void)?

    /// FA-UX-13: once the captain has read the page's "Answering from Grand
    /// Line is off" notice, the card says it in one line over its locked
    /// buttons instead, with the same way to Settings. The page decides.
    var showsAnsweringChip = false {
        didSet { if showsAnsweringChip != oldValue { refresh() } }
    }
    private lazy var answeringChip: HelmButton = {
        let button = HelmButton(title: "Answering is off \u{00B7} Open \(PlaceName.of(.settings))", variant: .quiet,
                                size: .small, symbol: "lock.fill", target: self,
                                action: #selector(answeringChipPressed))
        button.toolTip = "Turn on \u{201C}\(VegapunkActions.settingTitle)\u{201D} in \(PlaceName.of(.settings)) "
            + "\u{203A} Security to answer a call from its card"
        button.isHidden = true
        return button
    }()
    /// Return: the card's thread (Phase 3).
    var onOpenThread: (() -> Void)?
    /// C15: J or the down chevron (+1), K or the up chevron (-1).
    var onStep: ((Int) -> Void)?
    /// A task chip opens that task's card, a note chip its round.
    var onRoute: ((VegapunkChipModel.Main) -> Void)?
    /// C14: Quick Look one file. The page shows the panel.
    var onQuickLook: ((URL) -> Void)?
    /// The page's clock: the day Put aside offers first, and every "12 min
    /// ago" on the card (C10). The page wires it to its own, and a suite
    /// pins it.
    var today: () -> Date = { Date() }

    static let replyHeight: CGFloat = 76
    static let gotItTitle = "Got it"
    static let chatTitle = "Chat"
    static let deferTitle = "Defer until"
    static let dateFieldMinimumWidth: CGFloat = 170

    let card = HelmCard()
    let header = VegapunkCardHeader()
    private let body = NSStackView()
    /// The themed line, as the study's poster over the headline.
    private let posterLabel = NSTextField(labelWithString: "")
    /// C5 and C9: the headline, at most two lines.
    let headlineText = VegapunkRichText()
    private let youAskedLabel = NSTextField(labelWithString: "")
    /// C21: the captain's own words, with their chips.
    let youAskedText = VegapunkRichText()
    /// C1 to C4, C9: the body, folded past six lines.
    let bodyText = VegapunkRichText()
    /// C5: a crew question's task words, muted under the body.
    private let taskLabel = NSTextField(wrappingLabelWithString: "")
    /// C19: the chips under the body.
    let linksText = VegapunkRichText()
    /// C13: the chips' keys, while the card has chips.
    private let keysRow = NSStackView()
    private let mainLinkKeys = NSStackView()
    private var keyHints: [HelmKeyHint] = []
    private var keyWords: [NSTextField] = []
    /// C8: the page under review, in the Preview's place.
    private let reviewLabel = NSTextField(labelWithString: VegapunkCardView.reviewTitle)
    let reviewText = VegapunkRichText()
    private let questionsStack = NSStackView()
    private let replyCaption = NSTextField(wrappingLabelWithString: "")
    let replyField = HelmTextView(height: VegapunkCardView.replyHeight)
    private let putAsideLabel = NSTextField(labelWithString: VegapunkCardView.deferTitle)
    let putAsideDate = HelmDateField(elements: [.yearMonthDay])
    private let putAsideRow = NSStackView()
    let commandBox = VegapunkCommandBox()
    /// Phase 4: a merge card's story and instruments, and its strip.
    let mergeStory = VegapunkMergeStory()
    let mergeStrip = VegapunkMergeStrip()
    /// Phase 5: a decision's preview.
    let previewSection = VegapunkPreviewSection()
    private let statusLabel = NSTextField(wrappingLabelWithString: "")
    /// C16: Read it again's state, as an entry.
    let stateEntry = VegapunkStatusEntry()
    /// C16: what a script said, in a closed fold.
    let outputFold = VegapunkOutputFold()
    private let closingLabel = NSTextField(wrappingLabelWithString: "")
    private let footer = VegapunkCardFooter()
    private var countLabel: NSTextField { footer.countLabel }
    private(set) var buttons: [HelmButton] = []
    private var hints: [HelmKeyHint] = []
    /// Chat, beside a decision's buttons: Return's own button, which opens
    /// the thread. It writes nothing, so it is not one of `buttons`.
    private(set) lazy var chatButton = HelmButton(title: Self.chatTitle, variant: .quiet, target: self,
                                                  action: #selector(chatPressed))
    private let chatHint = HelmKeyHint(keys: [HelmKeyHint.returnKey])
    private(set) var questionViews: [VegapunkQuestionView] = []

    private(set) var shown: VegapunkCard?
    private(set) var picks: [Int: VegapunkPick] = [:]
    private(set) var status: Status?
    private(set) var sending: VegapunkCardAction.Role?
    /// firstmate recorded this card's answer or put aside.
    private(set) var settled = false
    /// Phase 4: what was read of a merge card's pull request.
    private(set) var pullRequest: VegapunkPullRequestReading = .notRead
    private var answering = false
    private var tint: HelmTint = .neutral
    private var theme: HelmTheme = ThemeManager.shared.theme
    /// C16: what Read it again read, and when.
    private var crewState: (line: VegapunkCrewStateLine, output: String, at: Date)?

    static let reviewTitle = "Review page"

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        translatesAutoresizingMaskIntoConstraints = false
        focusRingType = .exterior
        card.translatesAutoresizingMaskIntoConstraints = false
        addSubview(card)
        // The card's resting shadow falls outside it, as the detail's does
        // (`VegapunkDetailView`), so nothing here clips it.
        clipsToBounds = false
        NSLayoutConstraint.activate([
            card.leadingAnchor.constraint(equalTo: leadingAnchor),
            card.trailingAnchor.constraint(equalTo: trailingAnchor),
            card.topAnchor.constraint(equalTo: topAnchor),
            card.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
        card.setHeader(header, insets: HelmCard.headerInsets)
        header.previousButton.target = self
        header.previousButton.action = #selector(previousPressed(_:))
        header.nextButton.target = self
        header.nextButton.action = #selector(nextPressed(_:))
        header.menuButton.target = self
        header.menuButton.action = #selector(menuPressed(_:))
        build()
        card.setBody(body, insets: HelmCard.contentInsets)
        isHidden = true
    }

    convenience init() { self.init(frame: .zero) }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) not supported") }

    private var wrappingLabels: [NSTextField] {
        [taskLabel, replyCaption, statusLabel, closingLabel]
    }

    /// Every run of words with chips, which wrap at the card's width.
    private var richTexts: [VegapunkRichText] { [headlineText, youAskedText, bodyText, linksText, reviewText] }

    private func build() {
        body.orientation = .vertical
        body.alignment = .leading
        body.spacing = HelmMetrics.s3
        body.translatesAutoresizingMaskIntoConstraints = false
        for label in wrappingLabels {
            label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        }
        statusLabel.isSelectable = true
        posterLabel.lineBreakMode = .byTruncatingTail
        posterLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        youAskedLabel.font = HelmType.caption()
        youAskedLabel.lineBreakMode = .byTruncatingTail
        youAskedLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        reviewLabel.font = HelmType.rowTitle()
        taskLabel.font = HelmType.caption()
        headlineText.capLines = 2
        bodyText.foldLines = Self.bodyFoldLines
        youAskedText.foldLines = Self.bodyFoldLines
        for text in richTexts {
            text.keyTarget = self
            text.onRoute = { [weak self] main in self?.onRoute?(main) }
            text.onChipEscape = { [weak self] in self?.takeKeys() }
        }
        buildKeysRow()
        replyCaption.font = HelmType.caption()
        statusLabel.font = HelmType.caption()
        closingLabel.font = HelmType.caption()
        countLabel.font = HelmType.caption()

        questionsStack.orientation = .vertical
        questionsStack.alignment = .leading
        questionsStack.spacing = HelmMetrics.s4
        questionsStack.translatesAutoresizingMaskIntoConstraints = false

        replyField.wellSurface = .raised
        replyField.textView.delegate = self
        replyField.textView.setAccessibilityLabel("Your answer")

        putAsideLabel.font = HelmType.body()
        putAsideLabel.setContentHuggingPriority(.required, for: .horizontal)
        putAsideLabel.setContentCompressionResistancePriority(.required, for: .horizontal)
        putAsideDate.setAccessibilityLabel(Self.deferTitle)
        putAsideDate.widthAnchor.constraint(greaterThanOrEqualToConstant: Self.dateFieldMinimumWidth).isActive = true
        putAsideDate.onChange = { [weak self] _ in self?.refresh() }
        putAsideRow.orientation = .horizontal
        putAsideRow.alignment = .centerY
        putAsideRow.spacing = HelmMetrics.s2
        putAsideRow.setViews([putAsideLabel, putAsideDate], in: .leading)

        let full: [NSView] = [posterLabel, headlineText, youAskedLabel, youAskedText, bodyText, taskLabel, linksText,
                              keysRow, reviewText, previewSection, mergeStory, questionsStack, replyCaption,
                              replyField, commandBox, statusLabel, stateEntry, outputFold, closingLabel, mergeStrip,
                              footer]
        for view in [posterLabel, headlineText, youAskedLabel, youAskedText, bodyText, taskLabel, linksText, keysRow,
                     reviewLabel, reviewText, previewSection, mergeStory, questionsStack, replyCaption, replyField,
                     putAsideRow, commandBox, statusLabel, stateEntry, outputFold, closingLabel, mergeStrip,
                     answeringChip, footer] as [NSView] {
            body.addArrangedSubview(view)
            if full.contains(where: { $0 === view }) {
                view.widthAnchor.constraint(equalTo: body.widthAnchor).isActive = true
            }
        }
        body.setCustomSpacing(HelmMetrics.s1, after: posterLabel)
        body.setCustomSpacing(HelmMetrics.s1, after: youAskedLabel)
        body.setCustomSpacing(HelmMetrics.s2, after: bodyText)
        body.setCustomSpacing(HelmMetrics.s2, after: taskLabel)
        body.setCustomSpacing(HelmMetrics.s1, after: reviewLabel)
        body.setCustomSpacing(HelmMetrics.s4, after: reviewText)
        body.setCustomSpacing(HelmMetrics.s1, after: statusLabel)
        body.setCustomSpacing(HelmMetrics.s1, after: replyCaption)
        body.setCustomSpacing(HelmMetrics.s4, after: questionsStack)
        body.setCustomSpacing(HelmMetrics.s4, after: mergeStory)
        body.setCustomSpacing(HelmMetrics.s4, after: previewSection)
        mergeStory.isHidden = true
        mergeStrip.isHidden = true
        previewSection.isHidden = true
        stateEntry.isHidden = true
        outputFold.isHidden = true
        reviewLabel.isHidden = true
    }

    /// The body folds past this many lines (C9).
    static let bodyFoldLines = 6

    /// C13: "tab next chip ↩ open it ⌘C copy it O open the main link",
    /// packed at the leading edge. The row is as wide as the body, so it
    /// fills (gotcha (10)), each pair hugs its keys and words through the
    /// stack's own priority (gotcha (12)), and a spacer at the end takes the
    /// rest. Left to the defaults, the first pair took it, and "tab" sat a
    /// row's width from "next chip".
    private func buildKeysRow() {
        let pairs: [([String], String)] = [
            (["tab"], "next chip"), ([HelmKeyHint.returnKey], "open it"), ([HelmKeyHint.command, "C"], "copy it"),
        ]
        keysRow.orientation = .horizontal
        keysRow.alignment = .centerY
        keysRow.distribution = .fill
        keysRow.spacing = HelmMetrics.s3
        keysRow.translatesAutoresizingMaskIntoConstraints = false
        func pair(_ keys: [String], _ words: String) -> NSStackView {
            let hint = HelmKeyHint(keys: keys)
            let label = NSTextField(labelWithString: words)
            label.font = HelmType.caption()
            // The words give way before the window does (gotcha (13)).
            label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
            keyHints.append(hint)
            keyWords.append(label)
            let stack = NSStackView(views: [hint, label])
            stack.orientation = .horizontal
            stack.alignment = .centerY
            stack.spacing = HelmMetrics.s1
            stack.setHuggingPriority(.required, for: .horizontal)
            return stack
        }
        for (keys, words) in pairs { keysRow.addArrangedSubview(pair(keys, words)) }
        let main = pair(["O"], "open the main link")
        for view in main.arrangedSubviews { mainLinkKeys.addArrangedSubview(view) }
        mainLinkKeys.orientation = .horizontal
        mainLinkKeys.alignment = .centerY
        mainLinkKeys.spacing = HelmMetrics.s1
        mainLinkKeys.setHuggingPriority(.required, for: .horizontal)
        keysRow.addArrangedSubview(mainLinkKeys)
        let rest = NSView()
        rest.translatesAutoresizingMaskIntoConstraints = false
        keysRow.addArrangedSubview(rest)
        keysRow.setAccessibilityElement(false)
    }

    // MARK: Showing a card

    /// Opens `card`. The open card stays as it is when `card` is the same
    /// card asking the same thing, so a refresh never clears what the
    /// captain is doing; a different card starts from its draft.
    func show(_ card: VegapunkCard, draft: VegapunkDraft?, answering: Bool, symbol: String, tint: HelmTint,
              theme: HelmTheme) {
        let same = shown.map { $0.id == card.id && $0.questionDigest == card.questionDigest } ?? false
        let actionsChanged = shown?.actions != card.actions
        self.answering = answering
        self.tint = tint
        self.theme = theme
        shown = card
        if !same {
            picks = draft?.picks(for: card.questions) ?? [:]
            replyField.string = draft?.reply ?? ""
            putAsideDate.dateValue = VegapunkActions.tomorrow(after: today())
            status = nil
            sending = nil
            settled = false
            pullRequest = .notRead
            rebuildQuestions(card)
        }
        if !same || actionsChanged { rebuildFooter(card) }
        if !same {
            // C9: a fold is kept per card while it is open, so only a new
            // card closes them.
            for text in richTexts { text.isExpanded = false }
            crewState = nil
            outputFold.show(script: "", output: "", theme: theme)
        }
        header.configure(kind: card.kind, taskID: card.taskID, chip: card.chip, tint: tint)
        showWords(card)
        set(closingLabel, Self.closingWords(card))
        replyField.isHidden = !card.takesAnswer
        putAsideRow.isHidden = !card.actions.contains { $0.role == .putAside }
        mergeStory.isHidden = card.merge == nil
        mergeStrip.isHidden = card.merge == nil
        // C8: a declared preview keeps its section. None at all draws none,
        // and a review page the card links takes its place. Not knowing
        // whether one is declared is still said (GL-14).
        let review = Self.reviewPage(card)
        if let preview = card.preview, preview != .none {
            previewSection.show(preview, theme: theme)
        } else {
            previewSection.clear()
        }
        previewSection.isHidden = card.preview == nil || card.preview == VegapunkPreviewState.none
        reviewText.set(blocks: review.map { [.words([.chip($0)])] } ?? [], style: .body)
        reviewLabel.isHidden = review == nil
        reviewText.isHidden = review == nil
        isHidden = false
        refresh()
    }

    /// C8: the review page a card links, when it shows no preview of its
    /// own: a Lavish board first, then an artifact.
    static func reviewPage(_ card: VegapunkCard) -> VegapunkChipModel? {
        switch card.preview {
        case nil, .none?, .unknown?: return VegapunkTextScan.reviewPage(card.chips)
        default: return nil
        }
    }

    /// The headline, the captain's words, the body and what sits under it.
    private func showWords(_ card: VegapunkCard) {
        headlineText.set(card.headline, context: card.scan, style: .headline)
        let marks = card.reply != nil
        var style = VegapunkRichText.Style.body
        style.marksQuestion = marks
        bodyText.set(card.body, context: card.scan, style: style)
        bodyText.isHidden = bodyText.isEmpty
        youAskedText.set(card.youAsked.map { "\u{201C}\($0)\u{201D}" }, context: card.scan, style: .body)
        youAskedText.isHidden = card.youAsked == nil
        youAskedLabel.isHidden = card.youAsked == nil
        set(taskLabel, card.taskWords.map { "Task \u{00B7} \($0)" })
        linksText.set(blocks: Self.linkBlocks(card.links), style: .body)
        linksText.isHidden = card.links.isEmpty
        let chips = card.chips
        keysRow.isHidden = chips.isEmpty
        mainLinkKeys.isHidden = card.mainLink?.main == nil
    }

    /// The chips under the body, side by side, wrapping as words do.
    static func linkBlocks(_ links: [VegapunkChipModel]) -> [VegapunkBlock] {
        guard !links.isEmpty else { return [] }
        var segments: [VegapunkSegment] = []
        for (index, chip) in links.enumerated() {
            if index > 0 { segments.append(.text("  ")) }
            segments.append(.chip(chip))
        }
        return [.words(segments)]
    }

    /// Phase 5: whether the page this card is on can be seen, which is when
    /// a preview's web view may exist.
    func setPreviewLive(_ live: Bool) {
        previewSection.setLive(live)
    }

    /// Phase 4: what was read of the open merge card's pull request.
    func setPullRequest(_ reading: VegapunkPullRequestReading) {
        pullRequest = reading
        refresh()
    }

    /// Whether the open card may merge now, or nil for a card that does not
    /// merge.
    var mergeGate: VegapunkMergeGate.State? {
        guard let card = shown, card.merge != nil else { return nil }
        return VegapunkMergeGate.state(pullRequest, taskID: card.taskID)
    }

    /// No card: the page shows its read-only detail instead.
    func clear() {
        shown = nil
        picks = [:]
        status = nil
        sending = nil
        settled = false
        pullRequest = .notRead
        rebuildQuestions(nil)
        previewSection.clear()
        previewSection.isHidden = true
        crewState = nil
        header.setPosition(nil)
        isHidden = true
    }

    /// C15: where the open card sits among the calls waiting, or nil.
    func setPosition(_ position: (index: Int, count: Int)?) {
        header.setPosition(position)
    }

    /// The setting changed while a card is open.
    func setAnswering(_ answering: Bool) {
        self.answering = answering
        refresh()
    }

    func setStatus(_ status: Status?) {
        setStatus(status, script: nil, output: nil)
    }

    /// C16: one sentence on the card, and what `script` said in a closed
    /// fold under it with Copy, when it said more than the sentence.
    func setStatus(_ status: Status?, script: String?, output: String?) {
        self.status = status
        crewState = nil
        let words = output?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let more = !words.isEmpty && words != status?.text
        outputFold.show(script: script ?? "the script", output: more ? words : "", theme: theme)
        refresh()
    }

    /// C16: Read it again came back with `fm-crew-state.sh`'s line, read at
    /// `at`. It shows as an entry, as Details shows a status (C6).
    func showCrewState(_ line: VegapunkCrewStateLine, output: String, at: Date) {
        status = nil
        crewState = (line, output, at)
        outputFold.show(script: "", output: "", theme: theme)
        refresh()
    }

    /// The action now running, which disables the buttons until it is done.
    func setSending(_ role: VegapunkCardAction.Role?) {
        sending = role
        refresh()
    }

    /// firstmate recorded this card's write: it says so until another card
    /// opens, and sends nothing more.
    func settle(_ status: Status) {
        settle(status, script: nil, output: nil)
    }

    /// Settled, with what the script said kept in the fold (C16): a reply
    /// typed into the crewmate's session but not confirmed is settled, so
    /// nothing invites a resend, and the pane's words say why.
    func settle(_ status: Status, script: String?, output: String?) {
        settled = true
        setStatus(status, script: script, output: output)
    }

    private func rebuildQuestions(_ card: VegapunkCard?) {
        for view in questionViews { view.removeFromSuperview() }
        questionViews = []
        let questions = card?.questions ?? []
        for (index, question) in questions.enumerated() {
            let view = VegapunkQuestionView(question: question, index: index, of: questions.count)
            view.setPick(picks[index])
            view.onPick = { [weak self] pick in self?.picked(pick, question: index) }
            questionsStack.addArrangedSubview(view)
            view.widthAnchor.constraint(equalTo: questionsStack.widthAnchor).isActive = true
            questionViews.append(view)
        }
        questionsStack.isHidden = questionViews.isEmpty
    }

    private func rebuildFooter(_ card: VegapunkCard) {
        let titles = card.actions.isEmpty ? [Self.gotItTitle] : card.actions.map(\.title)
        var pairs: [(hint: HelmKeyHint, button: HelmButton)] = []
        for (index, title) in titles.enumerated() {
            let isDefault = index == titles.count - 1
            let button = HelmButton(title: title, variant: isDefault ? .primary : .secondary, target: self,
                                    action: #selector(buttonPressed(_:)))
            let key = card.actions.isEmpty ? 1 : (card.key(ofActionAt: index) ?? 0)
            let hint = HelmKeyHint(keys: [HelmKeyHint.command, String(key)])
            // FA-UI-06: a card with actions lists their keys in its command
            // box, ⌘1 first, so the row does not number them right to left.
            hint.isHidden = key == 0 || !card.actions.isEmpty
            // C17: a button says what it does in its tooltip and to
            // VoiceOver, with its key.
            let help = card.actions.indices.contains(index) ? card.actions[index].help : nil
            let chord = key == 0 ? nil : "\(HelmKeyHint.command)\(key)"
            button.toolTip = [help, chord.map { help == nil ? $0 : "(\($0))" }].compactMap { $0 }
                .joined(separator: " ").trimmedNonEmpty
            button.setAccessibilityHelp(help)
            if card.actions.indices.contains(index), card.actions[index].role == .merge {
                // One deliberate click: never the keyboard focus, so no Tab
                // lands on it and no Space presses it, and never the click
                // that only brings Grand Line forward.
                button.refusesFirstResponder = true
                button.takesFirstClick = false
                button.toolTip = "Runs \(VegapunkActions.mergeScriptName) once, on this click. No key merges."
            }
            pairs.append((hint, button))
        }
        buttons = pairs.map(\.button)
        hints = pairs.map(\.hint)
        chatButton.toolTip = "Open the thread (\(HelmKeyHint.returnKey))"
        footer.setButtons(card.chats ? pairs + [(chatHint, chatButton)] : pairs)
    }

    // MARK: State

    /// What the answer is now.
    var answerState: VegapunkAnswers.State {
        guard let card = shown else { return .needsWords }
        return VegapunkAnswers.state(card.questions, picks: picks, reply: replyField.string)
    }

    var putAsideDay: String { VegapunkActions.dayString(putAsideDate.dateValue) }

    /// The write a press of `role` makes now, or nil when it makes none (the
    /// answer is not ready, or the role writes nothing).
    func write(for role: VegapunkCardAction.Role) -> VegapunkWrite? {
        guard let card = shown else { return nil }
        switch role {
        case .answer:
            guard case .ready(let words) = answerState else { return nil }
            return .answer(taskID: card.taskID, words: words, release: card.releases)
        case .putAside:
            guard let reason = card.holdReason else { return nil }
            return .putAside(taskID: card.taskID, reason: reason, until: putAsideDay)
        case .abandon:
            // The drop needs no pick: the captain's words, if any, ride along.
            let words = VegapunkCallWords.abandon(reply: replyField.string)
            guard Data(words.utf8).count <= VegapunkAnswers.maximumBytes else { return nil }
            return .answer(taskID: card.taskID, words: words, release: false)
        case .critique, .readAgain, .openCrew, .merge, .readChecks, .answerNote, .notNow, .replyCrew:
            return nil
        }
    }

    /// C12: what Send to crewmate sends now, or nil while the answer is not
    /// ready: each question's prompt and the picked option's words, then the
    /// reply, as a call's answer is made.
    var crewReplyWords: String? {
        guard shown?.repliesToCrew == true, case .ready(let words) = answerState else { return nil }
        return words
    }

    /// A reply card's answer, as the note that carries it, or nil when the
    /// open card is no reply's or its answer is not ready.
    var answerNote: VegapunkNote? {
        guard let reply = shown?.reply, case .ready(let words) = answerState else { return nil }
        return VegapunkNote.answer(words, noteID: reply.noteID, reply: reply.words)
    }

    /// Critique's note to the first mate: the ask, and the reply's words.
    var critiqueWords: String { VegapunkCallWords.critique(reply: replyField.string) }

    /// The unsent picks and reply, for the draft store. None once sent.
    var draft: VegapunkDraft? {
        guard let card = shown, card.takesAnswer, !settled else { return nil }
        return VegapunkDraft(picks: VegapunkDraft.stored(picks), reply: replyField.string,
                             question: card.questionDigest)
    }

    /// Sends focus to what stops the answer: the first open question, or the
    /// reply field.
    func pointAtWhatIsMissing() {
        switch answerState {
        case .questionOpen(let index, _) where questionViews.indices.contains(index):
            questionViews[index].focusChoices()
            questionViews[index].scrollToVisible(questionViews[index].bounds)
        case .ready:
            break
        default:
            window?.makeFirstResponder(replyField.textView)
        }
    }

    private func picked(_ pick: VegapunkPick, question index: Int) {
        guard !settled else {
            questionViews[index].setPick(picks[index])
            return
        }
        picks[index] = pick
        // A pick of "Something else" asks for words, so they go there next.
        if pick == .instead { window?.makeFirstResponder(replyField.textView) }
        refresh()
        onEdit?()
    }

    func textDidChange(_ notification: Notification) {
        refresh()
        onEdit?()
    }

    /// Escape in the reply field closes the card. What was typed stays as
    /// the card's draft, so a card closed by accident loses nothing.
    func textView(_ textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        guard commandSelector == #selector(NSResponder.cancelOperation(_:)) else { return false }
        onClose?()
        return true
    }

    @objc private func answeringChipPressed() { onOpenSettings?() }

    // MARK: Drawing the state

    private func refresh() {
        guard let open = shown else { return }
        footer.setCount(VegapunkAnswers.line(VegapunkAnswers.count(open.questions, picks: picks)) ?? "")
        let idle = sending == nil
        let gate = mergeGate
        var relaid = false
        for (index, button) in buttons.enumerated() {
            let role = open.actions.indices.contains(index) ? open.actions[index].role : nil
            button.isEnabled = idle && enables(role, gate: gate)
            if hints.indices.contains(index) { hints[index].alphaValue = button.isEnabled ? 1 : 0.5 }
            // FA-UX-13: a button off only because answering is off says so
            // with a lock, and why to VoiceOver.
            let locked = !answering && !settled && Self.answeringGates(role)
            let symbol: String? = locked ? "lock.fill" : nil
            if button.symbolName != symbol {
                button.symbolName = symbol
                relaid = true
            }
            let help = open.actions.indices.contains(index) ? open.actions[index].help : nil
            button.setAccessibilityHelp(locked ? VegapunkActions.Refusal.answeringOff.message : help)
        }
        if relaid { footer.needsLayout = true }
        answeringChip.isHidden = !showsAnsweringChip || answering || settled
        if let merge = open.merge, let gate {
            mergeStory.show(merge, reading: pullRequest, theme: theme)
            mergeStrip.show(merge, reading: pullRequest, gate: gate, context: open.scan, theme: theme)
        }
        // A sent card reads back what was sent: its reply is not edited and
        // its closing line, which says what sending will do, has done it.
        replyField.textView.isEditable = !settled
        closingLabel.isHidden = settled || closingLabel.stringValue.isEmpty
        replyCaption.stringValue = replyCaptionWords(open)
        replyCaption.isHidden = !open.takesAnswer
        let preview = previewWords(open)
        commandBox.set(lines: commandLines(open), caption: preview.caption, preview: preview.words)
        set(statusLabel, status?.text)
        if let crewState {
            stateEntry.show(crewState: crewState.line, output: crewState.output, readAt: crewState.at,
                            context: open.scan, now: today(), theme: theme)
        }
        stateEntry.isHidden = crewState == nil
        // An edge means "this needs you", which a note never does.
        let edge = open.kind != .note && (tint == .warn || tint == .critical)
        card.setAttentionEdge(edge ? tint : nil)
        applyTheme(theme)
    }

    /// The buttons the answering setting gates (`enables`).
    static func answeringGates(_ role: VegapunkCardAction.Role?) -> Bool {
        switch role {
        case .answer?, .putAside?, .abandon?: return true
        default: return false
        }
    }

    /// Whether an idle card's button for `role` is on. An answer or a put
    /// aside needs the answering setting, a merge needs the merge gate, and
    /// neither once the card is settled.
    private func enables(_ role: VegapunkCardAction.Role?, gate: VegapunkMergeGate.State?) -> Bool {
        switch role {
        case .answer?, .putAside?, .abandon?:
            return answering && !settled
        case .critique?, .answerNote?, .replyCrew?:
            // A note, or a reply into a crewmate's session as Crew sends it:
            // the lock gates it, not the answering setting.
            return !settled
        case .notNow?:
            return true
        case .merge?:
            return gate == .ready && !settled
        case .readChecks?:
            return pullRequest != .reading
        case .readAgain?, .openCrew?, nil:
            return true
        }
    }

    private func replyCaptionWords(_ card: VegapunkCard) -> String {
        if card.questions.isEmpty { return card.repliesToCrew ? "Your answer to the crewmate, in words"
                                                              : "Your answer, in words" }
        if picks.values.contains(.instead) { return "Your answer, in words, for \u{201C}Something else\u{201D}" }
        return "Anything to add (optional)"
    }

    /// The line over the answer's words, and the words.
    private func previewWords(_ card: VegapunkCard) -> (caption: String?, words: String?) {
        if card.merges {
            return ("One click on \u{201C}Merge the pull request\u{201D} runs this, once. The script checks the pull "
                    + "request on GitHub again before it merges, and refuses if anything changed.", nil)
        }
        guard card.takesAnswer else { return (nil, nil) }
        switch answerState {
        case .ready(let words):
            if let note = answerNote {
                return ("The first mate gets this note, on stdin, never in the command line:", note.body)
            }
            if card.repliesToCrew { return ("\(VegapunkActions.answerPlaceholder) is these words:", words) }
            return ("\(VegapunkActions.answerFilePlaceholder) is a private file holding these words, removed once "
                    + "the script is done:", words)
        case let state:
            // A crew question's closing says where the words go, so its
            // caption only says what is missing, as a call's does.
            return (VegapunkActions.words(for: state), nil)
        }
    }

    private func commandLines(_ card: VegapunkCard) -> [VegapunkCommandBox.Line] {
        // A merge card's command runs on a click, so it is shown with no key.
        if card.merges, let merge = card.merge {
            return [.init(key: "", command: VegapunkActions.displayMerge(taskID: card.taskID, url: merge.url))]
        }
        // FA-UI-06: every key the card answers to, ⌘1 first, as a sentence
        // that names its button. The row's caps went: read left to right
        // they ran ⌘4 to ⌘1, so this list is where the keys are read.
        var lines: [(key: Int, line: VegapunkCommandBox.Line)] = []
        for (index, action) in card.actions.enumerated() {
            guard let key = card.key(ofActionAt: index) else { continue }
            lines.append((key, .init(key: "\(HelmKeyHint.command)\(key)",
                                     command: command(for: action.role, card: card) ?? "",
                                     name: action.title, says: Self.rest(of: action))))
        }
        return lines.sorted { $0.key < $1.key }.map(\.line)
    }

    /// FA-UI-06: the closing line, less any sentence the key list already
    /// says. The default's sentence was the whole closing on most cards, so
    /// it stood twice, once by ⌘1 and once over the buttons.
    static func closingWords(_ card: VegapunkCard) -> String? {
        guard var words = card.closing?.trimmedNonEmpty, !card.merges else { return card.closing }
        for action in card.actions {
            guard let help = action.help?.trimmedNonEmpty else { continue }
            let sentence = rest(of: action).map { "\(action.title) \($0)" } ?? help
            for said in [sentence, help] { words = words.replacingOccurrences(of: said, with: "") }
        }
        return words.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// The rest of an action's sentence after its name: its help, which
    /// already starts with the name ("Approve records ...") or starts with
    /// a verb ("Closes the call as dropped.").
    static func rest(of action: VegapunkCardAction) -> String? {
        guard let help = action.help?.trimmedNonEmpty else { return nil }
        if help.hasPrefix(action.title + " ") { return String(help.dropFirst(action.title.count + 1)) }
        return help.prefix(1).lowercased() + help.dropFirst()
    }

    private func command(for role: VegapunkCardAction.Role, card: VegapunkCard) -> String? {
        switch role {
        case .answer:
            return VegapunkActions.displayCommand(.answer(taskID: card.taskID, words: "", release: card.releases))
        case .putAside:
            guard let reason = card.holdReason else { return nil }
            return VegapunkActions.displayCommand(.putAside(taskID: card.taskID, reason: reason, until: putAsideDay))
        case .abandon:
            // FA-UI-06: Approve and Abandon run the same script line, and
            // what differs is the file it reads, so the line says so.
            return VegapunkActions.displayCommand(.answer(taskID: card.taskID, words: "", release: false))
                .replacingOccurrences(of: VegapunkActions.answerFilePlaceholder,
                                      with: VegapunkActions.abandonFilePlaceholder)
        case .critique, .answerNote:
            return VegapunkActions.displayNote()
        case .readAgain:
            return VegapunkActions.displayRead(taskID: card.taskID)
        case .replyCrew:
            return VegapunkActions.displaySend(taskID: card.taskID, key: card.decisionKey)
        case .merge:
            return card.merge.map { VegapunkActions.displayMerge(taskID: card.taskID, url: $0.url) }
        case .openCrew, .readChecks, .notNow:
            return nil
        }
    }

    func applyTheme(_ theme: HelmTheme) {
        self.theme = theme
        card.applyTheme(theme)
        header.applyTheme(theme)
        let ink = HelmTheme.nsColor(theme.chromeInkHex)
        let muted = HelmTheme.mutedInk(theme)
        let surface = HelmTheme.nsColor(theme.chromeBackgroundHex)
        for label in [putAsideLabel, reviewLabel] { label.textColor = ink }
        for label in [replyCaption, closingLabel, countLabel, taskLabel, youAskedLabel] { label.textColor = muted }
        for label in keyWords { label.textColor = muted }
        for hint in keyHints { hint.applyTheme(theme) }
        for text in richTexts { text.applyTheme(theme) }
        let poster = [shown?.kind.themedLine, shown.flatMap { posterDetail($0) }].compactMap { $0 }
            .joined(separator: " \u{00B7} ")
        posterLabel.attributedStringValue = Self.posterText(poster, color: muted)
        posterLabel.toolTip = shown.flatMap { card in
            card.askedAt.map { "Asked \(VegapunkTimeWords.full($0, calendar: card.scan.calendar))" }
        }
        chatHint.applyTheme(theme)
        youAskedLabel.stringValue = shown?.youAskedAt.map { "You asked \u{00B7} \($0)" } ?? "You asked"
        statusLabel.textColor = status.map {
            $0.tint == .neutral ? muted
                : HelmContrast.legibleTintedText(tintHex: $0.tint.hex(in: theme), over: surface, theme: theme)
        } ?? muted
        for view in questionViews { view.applyTheme(theme) }
        for hint in hints { hint.applyTheme(theme) }
        stateEntry.applyTheme(theme)
        outputFold.applyTheme(theme)
        commandBox.applyTheme(theme)
        mergeStory.applyTheme(theme)
        mergeStrip.applyTheme(theme)
        previewSection.applyTheme(theme)
        // A theme can change a button's font, and so its width.
        footer.needsLayout = true
    }

    /// The study's poster: the themed line in small serif capitals, spaced
    /// at the study's 0.2em (`.poster` in its style sheet). It is the
    /// decision card's wanted-poster motif, not a chrome kicker, so it keeps
    /// its own kern rather than `HelmType.kickerKern`.
    static func posterText(_ words: String, color: NSColor) -> NSAttributedString {
        let size = HelmType.scaled(10.5)
        let base = NSFont.systemFont(ofSize: size, weight: .bold)
        let serif = base.fontDescriptor.withDesign(.serif).flatMap { NSFont(descriptor: $0, size: size) } ?? base
        return NSAttributedString(string: words.uppercased(), attributes: [
            .font: serif, .foregroundColor: color,
            .kern: size * 0.2, // kern-exempt: the study's serif poster motif at 0.2em, not a kicker
        ])
    }

    /// C10: after the themed line, how long the question has waited ("asked
    /// 12 h ago"), against the page's clock. Past the age's horizon, the day
    /// and time. A reply's card keeps the time it already carries.
    func posterDetail(_ card: VegapunkCard) -> String? {
        if let detail = card.posterDetail { return detail }
        guard let asked = card.askedAt else { return nil }
        let when = VegapunkTimeWords.age(of: asked, now: today())
            ?? VegapunkTimeWords.dayAndClock(asked, calendar: card.scan.calendar)
        return "asked \(when)"
    }

    private func set(_ label: NSTextField, _ text: String?) {
        label.stringValue = text ?? ""
        label.isHidden = (text ?? "").isEmpty
    }

    /// Gotcha (22): every label wraps at the card's content width, which the
    /// page column decides.
    override func layout() {
        super.layout()
        let insets = HelmCard.contentInsets
        let width = max(0, (bounds.width - insets.left - insets.right).rounded(.down))
        var changed = false
        for label in wrappingLabels where abs(label.preferredMaxLayoutWidth - width) > 0.5 {
            label.preferredMaxLayoutWidth = width
            label.invalidateIntrinsicContentSize()
            changed = true
        }
        for text in richTexts where abs(text.availableWidth - width) > 0.5 {
            text.availableWidth = width
            changed = true
        }
        if changed { super.layout() }
    }

    // MARK: Pressing

    /// Chat: the thread, as Return opens it.
    @objc private func chatPressed() {
        onOpenThread?()
    }

    @objc private func buttonPressed(_ sender: NSButton) {
        guard let index = buttons.firstIndex(where: { $0 === sender }) else { return }
        // A merge is a click. The Merge button never takes the focus, so a
        // press while it holds it can only be a key (Space), and is ignored.
        if shown?.actions.indices.contains(index) == true, shown?.actions[index].role == .merge,
           sender.window?.firstResponder === sender {
            return
        }
        press(actionAt: index)
    }

    private func press(actionAt index: Int) {
        guard let card = shown else { return }
        if card.actions.isEmpty {
            onGotIt?()
            return
        }
        guard card.actions.indices.contains(index) else { return }
        onAction?(card.actions[index].role)
    }

    /// ⌘`key` on this card. False when the card has nothing on that key.
    @discardableResult
    func pressKey(_ key: Int) -> Bool {
        guard let card = shown else { return false }
        if card.actions.isEmpty {
            guard key == 1 else { return false }
            onGotIt?()
            return true
        }
        guard let index = card.actionIndex(forKey: key) else { return false }
        press(actionAt: index)
        return true
    }

    // MARK: Chips and the header (C13 to C15)

    /// O: the card's main link, through its own chip, so it opens exactly as
    /// a click on that chip would. False when the card has none that opens.
    @discardableResult
    func openMainLink() -> Bool {
        guard let main = shown?.mainLink else { return false }
        guard let chip = richTexts.flatMap(\.chips).first(where: { $0.model == main }), chip.canRunMain else {
            return false
        }
        chip.runMain()
        return true
    }

    /// Escape on a chip gives the keys back to the card.
    private func takeKeys() {
        window?.makeFirstResponder(self)
    }

    @objc private func previousPressed(_ sender: Any?) { onStep?(-1) }

    @objc private func nextPressed(_ sender: Any?) { onStep?(1) }

    /// C14: one item of the header's menu.
    struct MenuItem: Equatable {
        enum Action: Equatable {
            case copyCard, copyTaskID, copyMainLink, showFolder(String), quickLook(String)
        }
        let title: String
        let action: Action
    }

    /// C14: what the ⋯ menu offers for `card`. An item with nothing behind
    /// it is left out: no main link, no folder, no brief or no report found
    /// on this Mac.
    static func menuItems(for card: VegapunkCard, exists: (String) -> Bool) -> [MenuItem] {
        var items = [MenuItem(title: "Copy the card as text", action: .copyCard),
                     MenuItem(title: "Copy the task id", action: .copyTaskID)]
        if card.mainLink != nil { items.append(MenuItem(title: "Copy the main link", action: .copyMainLink)) }
        if let folder = card.files.folder, exists(folder) {
            items.append(MenuItem(title: "Show the task folder in Finder", action: .showFolder(folder)))
        }
        if let brief = card.files.brief, exists(brief) {
            items.append(MenuItem(title: "Quick Look the brief", action: .quickLook(brief)))
        }
        if let report = card.files.report, exists(report) {
            items.append(MenuItem(title: "Quick Look the report", action: .quickLook(report)))
        }
        return items
    }

    /// The menu itself. Each item runs `menuItemChosen`, which reads what
    /// it carries.
    func headerMenu(exists: (String) -> Bool = { FileManager.default.fileExists(atPath: $0) }) -> NSMenu {
        let menu = NSMenu(title: "More about this task")
        menu.autoenablesItems = false
        guard let card = shown else { return menu }
        var opens = false
        for item in Self.menuItems(for: card, exists: exists) {
            // The copies, then what opens: one separator between the two.
            switch item.action {
            case .showFolder, .quickLook:
                if !opens { menu.addItem(.separator()) }
                opens = true
            case .copyCard, .copyTaskID, .copyMainLink:
                break
            }
            let entry = NSMenuItem(title: item.title, action: #selector(menuItemChosen(_:)), keyEquivalent: "")
            entry.target = self
            entry.representedObject = MenuChoice(item.action)
            menu.addItem(entry)
        }
        return menu
    }

    /// An item's action, as its menu item carries it.
    private final class MenuChoice: NSObject {
        let action: MenuItem.Action
        init(_ action: MenuItem.Action) { self.action = action }
    }

    @objc private func menuPressed(_ sender: NSButton) {
        let menu = headerMenu()
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: sender.bounds.height + HelmMetrics.s1), in: sender)
    }

    @objc private func menuItemChosen(_ sender: NSMenuItem) {
        guard let card = shown, let choice = sender.representedObject as? MenuChoice else { return }
        switch choice.action {
        case .copyCard: VegapunkChipActions.copy(card.asText)
        case .copyTaskID: VegapunkChipActions.copy(card.taskID)
        case .copyMainLink: if let main = card.mainLink { VegapunkChipActions.copy(main.value) }
        case .showFolder(let path): VegapunkChipActions.reveal(path)
        case .quickLook(let path): onQuickLook?(URL(fileURLWithPath: path))
        }
    }

    // MARK: Quick Look's controller (C14)

    // The panel looks for its controller along the keys. The open card is it
    // while a file was asked for, and hands over `VegapunkQuickLook`. These
    // come from an Objective-C category, so they are `nonisolated` and say
    // what is true: AppKit calls them on the main thread.

    nonisolated override func acceptsPreviewPanelControl(_ panel: QLPreviewPanel!) -> Bool {
        MainActor.assumeIsolated { shown != nil && VegapunkQuickLook.shared.url != nil }
    }

    nonisolated override func beginPreviewPanelControl(_ panel: QLPreviewPanel!) {
        guard let panel else { return }
        MainActor.assumeIsolated { VegapunkQuickLook.shared.attach(panel) }
    }

    nonisolated override func endPreviewPanelControl(_ panel: QLPreviewPanel!) {
        guard let panel else { return }
        MainActor.assumeIsolated { VegapunkQuickLook.shared.detach(panel) }
    }

    // MARK: Focus and keys

    override var acceptsFirstResponder: Bool { shown != nil && !isHidden }

    // FA-O-04: the card takes the keyboard focus when it opens, so it is what
    // VoiceOver lands on. It was not an accessibility element, so the window
    // reported itself as focused (measured) and opening a decision said
    // nothing. Now it is a group that names the card, and its words and
    // buttons are inside it.
    override func isAccessibilityElement() -> Bool { shown != nil && !isHidden }
    override func accessibilityRole() -> NSAccessibility.Role? { .group }

    /// VoiceOver's Cancel closes the card, as Escape and a click on the
    /// dimmed sea do. Nothing is decided, and what was typed stays as the
    /// card's draft.
    override func accessibilityPerformCancel() -> Bool {
        guard let onClose, shown != nil else { return false }
        onClose()
        return true
    }
    override func accessibilityLabel() -> String? {
        guard shown != nil else { return nil }
        let stamp = header.stampLabel.stringValue.lowercased()
        let kind = stamp.prefix(1).uppercased() + stamp.dropFirst()
        let headline = headlineText.isHidden ? "" : headlineText.writtenText
        return [kind, header.idLabel.stringValue, headline]
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: ", ")
    }

    // GL-16: a focusable view draws a real exterior ring, in the card's shape.
    override var focusRingMaskBounds: NSRect { bounds }

    override func drawFocusRingMask() {
        let radius = card.layer?.cornerRadius ?? HelmMetrics.rCard
        NSBezierPath(roundedRect: bounds, xRadius: radius, yRadius: radius).fill()
    }

    /// A sent card's inputs take no clicks: a click on one lands on the
    /// card, which only takes the focus.
    override func hitTest(_ point: NSPoint) -> NSView? {
        guard let hit = super.hitTest(point) else { return nil }
        guard settled else { return hit }
        let inputs: [NSView] = [questionsStack, replyField, putAsideRow]
        return inputs.contains { hit.isDescendant(of: $0) } ? self : hit
    }

    /// A click on the card's own ground focuses it, so its keys work.
    override func mouseDown(with event: NSEvent) {
        if !ownsFocus { window?.makeFirstResponder(self) }
        super.mouseDown(with: event)
    }

    /// The window's first responder is this card or inside it. A field being
    /// edited counts, through its field editor.
    var ownsFocus: Bool {
        guard let responder = window?.firstResponder as? NSView else { return false }
        return responder === self || responder.isDescendant(of: self)
    }

    /// Phase 5: not while the preview's page has the focus. A key pressed
    /// there is the page's, so ⌘1 meant for it never sends the answer.
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if !isHidden, let key = Self.commandDigit(event), ownsFocus, !previewSection.ownsFocus, pressKey(key) {
            return true
        }
        return super.performKeyEquivalent(with: event)
    }

    override func keyDown(with event: NSEvent) {
        // Phase 5: a key the preview's page did not take goes no further. It
        // is not the card's, and not the message box's either (I). Escape
        // alone gives the keys back to the card, so the keyboard is never
        // shut in the page.
        if previewSection.ownsFocus {
            if Self.isEscape(event) { window?.makeFirstResponder(self) }
            return
        }
        if Self.isReplyKey(event), shown?.takesAnswer == true, !replyField.isHidden {
            window?.makeFirstResponder(replyField.textView)
            return
        }
        // A reply's card has no thread: it is the thread.
        if Self.isThreadKey(event), let open = shown, open.reply == nil {
            onOpenThread?()
            return
        }
        // C13: Tab steps from the card to its first chip, as a chip steps on
        // to the next. The card steps the loop itself rather than leave Tab
        // to the window, which stepped nothing for a key sent to a window
        // that was not key (measured in a suite's window).
        if VegapunkChip.stepKeyView(for: event, from: self) { return }
        // C13: O opens the main link. C15: J and K move to the next and the
        // previous waiting card. Letters, so a text field takes them first
        // and they never fire while words are typed.
        switch Self.plainLetter(event) {
        case "o"?:
            if openMainLink() { return }
        case "j"?:
            if header.nextButton.isHidden == false { onStep?(1); return }
        case "k"?:
            if header.previousButton.isHidden == false { onStep?(-1); return }
        default:
            break
        }
        // Escape closes an instrument's note a click kept open.
        if Self.isEscape(event), !mergeStory.isHidden, mergeStory.instruments.unpin() { return }
        super.keyDown(with: event)
    }

    /// Escape, with no modifier.
    static func isEscape(_ event: NSEvent) -> Bool {
        let modifiers = event.modifierFlags.intersection(KeyChord.relevantModifierMask)
        return modifiers.isEmpty && event.charactersIgnoringModifiers == "\u{1b}"
    }

    /// Return or Enter, with no modifier.
    static func isThreadKey(_ event: NSEvent) -> Bool {
        let modifiers = event.modifierFlags.intersection(KeyChord.relevantModifierMask)
        guard modifiers.isEmpty, let characters = event.charactersIgnoringModifiers else { return false }
        return characters == "\r" || characters == "\u{3}"
    }

    /// ⌘1 to ⌘4 exactly: a chord with any other modifier held is not one of
    /// a card's keys (gotcha (21)).
    static func commandDigit(_ event: NSEvent) -> Int? {
        guard event.type == .keyDown,
              event.modifierFlags.intersection(KeyChord.relevantModifierMask) == .command,
              let characters = event.charactersIgnoringModifiers, characters.count == 1,
              let digit = Int(characters), (1...VegapunkCard.maximumKey).contains(digit) else { return nil }
        return digit
    }

    /// A letter typed with no modifier, lowercased, or nil.
    static func plainLetter(_ event: NSEvent) -> String? {
        let modifiers = event.modifierFlags.intersection(KeyChord.relevantModifierMask)
        guard modifiers.isEmpty, let characters = event.charactersIgnoringModifiers?.lowercased(),
              characters.count == 1, characters.first?.isLetter == true else { return nil }
        return characters
    }

    /// R, with no modifier but Shift.
    static func isReplyKey(_ event: NSEvent) -> Bool {
        let modifiers = event.modifierFlags.intersection(KeyChord.relevantModifierMask)
        return (modifiers.isEmpty || modifiers == .shift) && event.charactersIgnoringModifiers?.lowercased() == "r"
    }

    // MARK: Self-test surface

    #if FM_SELFTESTS
    var debugAnsweringChip: HelmButton? { answeringChip.isHidden ? nil : answeringChip }
    #endif

    #if FM_SELFTESTS
    var debugStamp: String { header.stampLabel.stringValue }
    var debugThemedLine: String { posterLabel.stringValue }
    /// The task id and the chip, as the header draws them.
    var debugStampDetail: String { "\(header.idLabel.stringValue) \u{00B7} \(header.chipLabel.stringValue)" }
    var debugChatShown: Bool { chatButton.superview != nil && !chatButton.isHidden }
    var debugHeadline: String { headlineText.isHidden ? "" : headlineText.writtenText }
    var debugYouAsked: String {
        youAskedLabel.isHidden ? "" : youAskedLabel.stringValue + "\n" + youAskedText.writtenText
    }
    var debugBody: String { bodyText.isHidden ? "" : bodyText.writtenText }
    var debugTaskWords: String { taskLabel.isHidden ? "" : taskLabel.stringValue }
    var debugPosterTooltip: String? { posterLabel.toolTip }
    var debugReviewShown: Bool { !reviewText.isHidden && !reviewLabel.isHidden }
    var debugKeysShown: Bool { !keysRow.isHidden }
    /// C13: the first key's distance from the row's leading edge, the room
    /// between each shown key's caps and its words (a key hint draws its
    /// caps at its leading edge, so a hint stretched wider than its caps
    /// leaves its words far away), and how much wider the row is than its
    /// keys and words.
    var debugKeyGaps: (lead: CGFloat, gaps: [CGFloat], slack: CGFloat) {
        keysRow.layoutSubtreeIfNeeded()
        let lead = keyHints.first.map { keysRow.convert($0.bounds, from: $0).minX } ?? -1
        let gaps = zip(keyHints, keyWords).filter { !$0.0.isHiddenOrHasHiddenAncestor }.map { hint, words in
            keysRow.convert(words.bounds, from: words).minX
                - (keysRow.convert(hint.bounds, from: hint).minX + hint.fittingSize.width)
        }
        let pairs = keysRow.arrangedSubviews.filter { !$0.isHidden && !$0.subviews.isEmpty }
        let content = pairs.map(\.fittingSize.width).reduce(0, +) + keysRow.spacing * CGFloat(max(0, pairs.count - 1))
        return (lead, gaps, keysRow.bounds.width - content)
    }
    var debugMainLinkKeyShown: Bool { !keysRow.isHidden && !mainLinkKeys.isHidden }
    /// Every chip on the card, in reading order.
    var debugChips: [VegapunkChip] { richTexts.filter { !$0.isHidden }.flatMap(\.chips) }
    var debugReplyCaption: String { replyCaption.isHidden ? "" : replyCaption.stringValue }
    var debugReplyShown: Bool { !replyField.isHidden }
    var debugPutAsideShown: Bool { !putAsideRow.isHidden }
    var debugCount: String { countLabel.stringValue }
    var debugStatus: String { statusLabel.isHidden ? "" : statusLabel.stringValue }
    var debugStatusColor: NSColor? { statusLabel.textColor }
    var debugClosing: String { closingLabel.isHidden ? "" : closingLabel.stringValue }
    var debugButtonTitles: [String] { buttons.map(\.title) }
    var debugButtonsEnabled: [Bool] { buttons.map(\.isEnabled) }
    var debugHints: [HelmKeyHint] { hints }
    var debugFooter: VegapunkCardFooter { footer }
    var debugKeys: [String] { hints.map { $0.isHidden ? "" : $0.debugCapGlyphs.joined() } }
    var debugMergeShown: Bool { !mergeStory.isHidden && !mergeStrip.isHidden }
    var debugPosition: String { header.positionLabel.isHidden ? "" : header.positionLabel.stringValue }
    var debugStateEntry: VegapunkStatusEntry? { stateEntry.isHidden ? nil : stateEntry }
    var debugOutputFold: VegapunkOutputFold? { outputFold.isHidden ? nil : outputFold }
    var debugButtonTooltips: [String?] { buttons.map(\.toolTip) }
    /// C14: the header's menu, as a click on ⋯ pops it up.
    func debugHeaderMenu(exists: @escaping (String) -> Bool) -> NSMenu { headerMenu(exists: exists) }
    func debugPressPrevious() { header.previousButton.performClick(nil) }
    func debugPressNext() { header.nextButton.performClick(nil) }
    #endif
}
