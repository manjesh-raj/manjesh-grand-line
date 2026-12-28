// Grand Line - native macOS app.
//
// FA-UX-04 of the 2026-12-23 full-app review: a first run with one clear next
// step. A Personal Home used to open on six cards, each an empty state with
// two lines of instructions, and each page then had its own "Add an example"
// button. Six explanations at once read as a manual, not a welcome.
//
// So a Personal Home opens on one "Get started" card with three steps that
// tick themselves off from what the stores hold, and the other cards wait
// until their module has a first thing in it. The card offers a sample
// workspace once, next to "Start empty", so a new person can see a full Home
// before deciding, and clear the sample again in one click.
//
// `HomeGetStarted` is the pure half: what is done, what shows, and which
// cards wait. It is stated against facts the canvas reads once per render, so
// a suite can walk every case without a window. GL-14: a store that has not
// loaded yet is `nil`, never "empty", so a card is never hidden and a step is
// never ticked on a guess.

import AppKit

enum HomeGetStarted {

    enum Step: String, CaseIterable {
        case task, note, link

        var title: String {
            switch self {
            case .task: return "Add your first task"
            case .note: return "Write today\u{2019}s note"
            case .link: return "Save a link"
            }
        }

        var detail: String {
            switch self {
            case .task: return "Something to do, with a day if it has one."
            case .note: return "One page for today, ready to write in."
            case .link: return "Something to read later, from the clipboard."
            }
        }

        var buttonTitle: String {
            switch self {
            case .task: return "New task"
            case .note: return "Open today\u{2019}s note"
            case .link: return "Open Reading list"
            }
        }

        var page: RailDestination {
            switch self {
            case .task: return .shift
            case .note: return .notebook
            case .link: return .readingList
            }
        }
    }

    /// What the stores hold. `nil` is "not read yet" (GL-14).
    struct Facts: Equatable {
        var hasTask: Bool?
        var hasPage: Bool?
        var hasNote: Bool?
        var hasLink: Bool?
    }

    /// What the card shows.
    enum Mode: Equatable {
        case hidden
        /// The three steps, and the sample offer until it is answered.
        case steps(done: Set<Step>, offersSample: Bool)
        /// A sample is loaded: say so, with Clear and Keep.
        case sample
    }

    static func isDone(_ step: Step, _ facts: Facts) -> Bool {
        switch step {
        case .task: return facts.hasTask == true
        case .note: return facts.hasPage == true
        case .link: return facts.hasLink == true
        }
    }

    static func mode(profile: WorkspaceProfile, facts: Facts, closed: Bool,
                     sampleAnswered: Bool, sampleLoaded: Bool) -> Mode {
        guard profile == .personal, !closed else { return .hidden }
        if sampleLoaded { return .sample }
        let done = Set(Step.allCases.filter { isDone($0, facts) })
        if done.count == Step.allCases.count { return .hidden }
        // A Mac that already has things in it has seen a full Home.
        let offers = !sampleAnswered && done.isEmpty
        return .steps(done: done, offersSample: offers)
    }

    /// Whether every step is done, which closes the card for good: deleting
    /// everything later does not bring the welcome back.
    static func isFinished(_ facts: Facts) -> Bool {
        Step.allCases.allSatisfy { isDone($0, facts) }
    }

    /// Whether a Home card waits for its module's first thing while the card
    /// shows. A store not read yet does not hide its card.
    static func waitsForFirstItem(_ module: DaylightModule, _ facts: Facts) -> Bool {
        switch module {
        case .tasks, .calendar, .focusTimer: return facts.hasTask == false
        case .notebook: return facts.hasPage == false
        case .stickyBoard: return facts.hasNote == false
        case .readingList: return facts.hasLink == false
        default: return false
        }
    }
}

/// The sample workspace: a few things in each of the four stores, tagged by
/// id so "Clear the sample" removes exactly what it added and nothing the
/// person wrote since. A sample thing the person changed is theirs now, and
/// stays.
@MainActor
enum HomeSampleWorkspace {

    /// One added thing, as `kind:id`, the form AppSettings keeps.
    struct Added: Equatable {
        enum Kind: String { case task, page, note, link }
        let kind: Kind
        let id: String
        var stored: String { "\(kind.rawValue):\(id)" }
        init(_ kind: Kind, _ id: String) { self.kind = kind; self.id = id }
        init?(stored: String) {
            let parts = stored.split(separator: ":", maxSplits: 1).map(String.init)
            guard parts.count == 2, let kind = Kind(rawValue: parts[0]), !parts[1].isEmpty else { return nil }
            self.init(kind, parts[1])
        }
    }

    struct Stores {
        let shift: ShiftStore
        let notebook: NotebookStore
        let sticky: StickyBoardStore
        let readingList: ReadingListStore
    }

    static let taskTitles = ["Plan the week", "Book a dentist appointment", "Tick this task when you have read it"]

    /// Adds the sample and returns what it added.
    static func load(into stores: Stores, now: Date = Date(), calendar: Calendar = .current) -> [Added] {
        var added: [Added] = []
        for (offset, title) in taskTitles.enumerated() {
            var task = ShiftTask.fresh(now: now)
            task.title = title
            if offset < 2, let day = calendar.date(byAdding: .day, value: offset, to: now) {
                task.dueDate = ShiftDateFormatting.components(from: day).dateStr
            }
            stores.shift.addTask(task)
            added.append(Added(.task, task.id))
        }
        let page = stores.notebook.createPage(title: SeedExamples.notebookTitle, content: SeedExamples.notebookContent)
        added.append(Added(.page, page.id))
        let note = stores.sticky.addNote(title: SeedExamples.stickyTitle, text: SeedExamples.stickyText,
                                         color: .yellow, x: 40, y: 40, rotationDegrees: -1.5)
        added.append(Added(.note, note.id))
        if case .added(let link) = stores.readingList.add(SeedExamples.readingListURL, now: now) {
            added.append(Added(.link, link.id))
        }
        return added
    }

    /// Whether any of the sample is still there.
    static func isPresent(_ added: [Added], in stores: Stores) -> Bool {
        added.contains { exists($0, in: stores) }
    }

    /// Removes what is still the sample's. Returns how many went.
    @discardableResult
    static func clear(_ added: [Added], from stores: Stores) -> Int {
        var removed = 0
        for item in added where exists(item, in: stores) {
            switch item.kind {
            case .task:
                if stores.shift.activeTasks.first(where: { $0.id == item.id }).map({ taskTitles.contains($0.title) }) == true,
                   stores.shift.deleteTask(id: item.id) { removed += 1 }
            case .page:
                if stores.notebook.page(id: item.id)?.content == SeedExamples.notebookContent {
                    stores.notebook.deletePage(id: item.id)
                    removed += 1
                }
            case .note:
                if stores.sticky.notes.first(where: { $0.id == item.id })?.text == SeedExamples.stickyText,
                   stores.sticky.deleteNote(id: item.id) != nil { removed += 1 }
            case .link:
                if stores.readingList.delete(id: item.id) != nil { removed += 1 }
            }
        }
        return removed
    }

    private static func exists(_ item: Added, in stores: Stores) -> Bool {
        switch item.kind {
        case .task: return stores.shift.activeTasks.contains { $0.id == item.id }
        case .page: return stores.notebook.page(id: item.id) != nil
        case .note: return stores.sticky.notes.contains { $0.id == item.id }
        case .link: return stores.readingList.links.contains { $0.id == item.id }
        }
    }
}

/// The card. One `HelmCard`, a step per row, and the offer or the sample's
/// line under them.
final class HomeGetStartedCard: NSView {

    var onStep: ((HomeGetStarted.Step) -> Void)?
    var onLoadSample: (() -> Void)?
    var onStartEmpty: (() -> Void)?
    var onClearSample: (() -> Void)?
    var onKeepSample: (() -> Void)?
    var onHide: (() -> Void)?

    private let card = HelmCard()
    private let titleLabel = NSTextField(labelWithString: "Get started")
    private let subtitleLabel = NSTextField(wrappingLabelWithString: "")
    private let hideButton = HelmButton(title: "Hide", variant: .quiet, size: .small)
    private let body = NSStackView()
    private var rows: [HomeGetStarted.Step: StepRow] = [:]
    private let footRule = NSView()
    private let footLabel = NSTextField(wrappingLabelWithString: "")
    private let footPrimary = HelmButton(title: "Load a sample workspace", variant: .secondary, size: .small)
    private let footSecondary = HelmButton(title: "Start empty", variant: .quiet, size: .small)
    private let foot = NSStackView()
    private(set) var mode: HomeGetStarted.Mode = .hidden

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        build()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) not supported") }

    private func build() {
        card.translatesAutoresizingMaskIntoConstraints = false
        addSubview(card)
        NSLayoutConstraint.activate([
            card.topAnchor.constraint(equalTo: topAnchor),
            card.leadingAnchor.constraint(equalTo: leadingAnchor),
            card.trailingAnchor.constraint(equalTo: trailingAnchor),
            card.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
        hideButton.target = self
        hideButton.action = #selector(hideTapped)
        hideButton.setAccessibilityLabel("Hide Get started")
        card.setHeader(symbol: "sparkles", tint: .accent, titleLabel: titleLabel, subtitleLabel: subtitleLabel,
                       actions: [hideButton])

        body.orientation = .vertical
        // Trailing: the step rows are full width, and the rule and the foot
        // are as wide as the words column, so they start on the header
        // title's edge rather than on the tile's.
        body.alignment = .trailing
        body.spacing = HelmMetrics.s1
        body.translatesAutoresizingMaskIntoConstraints = false
        for step in HomeGetStarted.Step.allCases {
            let row = StepRow(step: step)
            row.onTap = { [weak self] in self?.onStep?(step) }
            rows[step] = row
            body.addArrangedSubview(row)
            row.widthAnchor.constraint(equalTo: body.widthAnchor).isActive = true
        }
        footRule.wantsLayer = true
        footRule.translatesAutoresizingMaskIntoConstraints = false
        footRule.heightAnchor.constraint(equalToConstant: 1).isActive = true
        body.addArrangedSubview(footRule)
        footRule.widthAnchor.constraint(equalTo: body.widthAnchor, constant: -StepRow.wordsInset).isActive = true
        body.setCustomSpacing(HelmMetrics.s3, after: rows[.link]!)
        body.setCustomSpacing(HelmMetrics.s3, after: footRule)

        footLabel.font = HelmType.body()
        footLabel.setContentHuggingPriority(.defaultLow, for: .horizontal)
        footLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        footPrimary.target = self
        footPrimary.action = #selector(footPrimaryTapped)
        footSecondary.target = self
        footSecondary.action = #selector(footSecondaryTapped)
        for button in [footPrimary, footSecondary] {
            button.setContentHuggingPriority(.required, for: .horizontal)
            button.setContentCompressionResistancePriority(.required, for: .horizontal)
        }
        foot.orientation = .horizontal
        foot.alignment = .centerY
        foot.distribution = .fill
        foot.spacing = HelmMetrics.s2
        foot.addArrangedSubview(footLabel)
        foot.addArrangedSubview(footPrimary)
        foot.addArrangedSubview(footSecondary)
        body.addArrangedSubview(foot)
        foot.widthAnchor.constraint(equalTo: body.widthAnchor, constant: -StepRow.wordsInset).isActive = true

        card.setBody(body, insets: NSEdgeInsets(top: HelmMetrics.s3, left: HelmMetrics.s4,
                                                bottom: HelmMetrics.s4, right: HelmMetrics.s4))
        setAccessibilityElement(false)
    }

    func configure(_ mode: HomeGetStarted.Mode, theme: HelmTheme) {
        self.mode = mode
        isHidden = mode == .hidden
        // With a sample loaded, "Keep it" is the way to close the card, and
        // a second Hide beside it would only say the same thing.
        hideButton.isHidden = mode == .sample
        switch mode {
        case .hidden:
            return
        case .steps(let done, let offers):
            titleLabel.stringValue = "Get started"
            let left = HomeGetStarted.Step.allCases.count - done.count
            subtitleLabel.stringValue = done.isEmpty
                ? "Three things to try. Each card on Home appears once it has something in it."
                : "\(left) to go. Each card on Home appears once it has something in it."
            for (step, row) in rows {
                row.isHidden = false
                row.configure(done: done.contains(step), theme: theme)
            }
            footRule.isHidden = !offers
            foot.isHidden = !offers
            footLabel.stringValue = "Want to see a full Home first?"
            footPrimary.title = "Load a sample workspace"
            footSecondary.title = "Start empty"
        case .sample:
            titleLabel.stringValue = "This is a sample workspace"
            subtitleLabel.stringValue = "Every card has something in it now. Clear the sample when you are ready to start on your own."
            for row in rows.values { row.isHidden = true }
            footRule.isHidden = true
            foot.isHidden = false
            footLabel.stringValue = "Anything you changed stays."
            footPrimary.title = "Clear the sample"
            footSecondary.title = "Keep it"
        }
        applyTheme(theme)
    }

    func applyTheme(_ theme: HelmTheme) {
        card.applyTheme(theme)
        footRule.layer?.backgroundColor = HelmFlatList.hairRowColor(theme).cgColor
        footLabel.textColor = HelmTheme.mutedInk(theme)
        for row in rows.values { row.applyTheme(theme) }
    }

    @objc private func hideTapped() { onHide?() }

    @objc private func footPrimaryTapped() {
        if mode == .sample { onClearSample?() } else { onLoadSample?() }
    }

    @objc private func footSecondaryTapped() {
        if mode == .sample { onKeepSample?() } else { onStartEmpty?() }
    }

    #if FM_SELFTESTS
    var debugTitle: String { titleLabel.stringValue }
    var debugSubtitle: String { subtitleLabel.stringValue }
    var debugOffersSample: Bool { !foot.isHidden && mode != .sample }
    var debugCardFill: CGColor? { card.layer?.backgroundColor }
    var debugHeaderTitle: NSTextField { titleLabel }
    var debugFootLabel: NSTextField { footLabel }
    func debugRow(_ step: HomeGetStarted.Step) -> StepRow? { rows[step] }
    func debugPressFootPrimary() { footPrimary.performClick(nil) }
    func debugPressFootSecondary() { footSecondary.performClick(nil) }
    func debugPressHide() { hideButton.performClick(nil) }
    #endif

    /// One step: a ring that becomes a tick, the step's words, and a button
    /// that goes there. A done step keeps its words, muted, and loses its
    /// button.
    final class StepRow: NSView {
        /// The header's own columns (`HelmCard.setHeader`): a tile, then the
        /// title one row spacing past it. The ring sits under the tile's
        /// centre and the words on the title's edge.
        static let markColumn = HelmMetrics.tileBase
        static let wordsInset = markColumn + HelmMetrics.s3

        let step: HomeGetStarted.Step
        var onTap: (() -> Void)?
        private let mark = NSImageView()
        private let title = NSTextField(labelWithString: "")
        private let detail = NSTextField(labelWithString: "")
        let button: HelmButton
        private(set) var isDone = false

        init(step: HomeGetStarted.Step) {
            self.step = step
            button = HelmButton(title: step.buttonTitle, variant: .secondary, size: .small)
            super.init(frame: .zero)
            title.stringValue = step.title
            title.font = HelmType.rowTitle()
            detail.stringValue = step.detail
            detail.font = HelmType.caption()
            detail.lineBreakMode = .byTruncatingTail
            mark.setAccessibilityElement(false)
            button.target = self
            button.action = #selector(tapped)
            let words = NSStackView(views: [title, detail])
            words.orientation = .vertical
            words.alignment = .leading
            words.spacing = HelmMetrics.s0
            words.setClippingResistancePriority(.defaultLow, for: .horizontal)
            title.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
            detail.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
            for view in [mark, words, button] as [NSView] {
                view.translatesAutoresizingMaskIntoConstraints = false
                addSubview(view)
            }
            button.setContentHuggingPriority(.required, for: .horizontal)
            button.setContentCompressionResistancePriority(.required, for: .horizontal)
            NSLayoutConstraint.activate([
                mark.centerXAnchor.constraint(equalTo: leadingAnchor, constant: Self.markColumn / 2),
                mark.centerYAnchor.constraint(equalTo: centerYAnchor),
                mark.widthAnchor.constraint(equalToConstant: 18),
                mark.heightAnchor.constraint(equalToConstant: 18),
                words.leadingAnchor.constraint(equalTo: leadingAnchor, constant: Self.wordsInset),
                words.topAnchor.constraint(equalTo: topAnchor, constant: HelmMetrics.s1),
                words.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -HelmMetrics.s1),
                words.trailingAnchor.constraint(lessThanOrEqualTo: button.leadingAnchor, constant: -HelmMetrics.s3),
                button.trailingAnchor.constraint(equalTo: trailingAnchor),
                button.centerYAnchor.constraint(equalTo: centerYAnchor),
            ])
            button.setAccessibilityLabel("\(step.buttonTitle): \(step.title)")
        }

        required init?(coder: NSCoder) { fatalError("init(coder:) not supported") }

        func configure(done: Bool, theme: HelmTheme) {
            isDone = done
            button.isHidden = done
            title.setAccessibilityLabel(done ? "\(step.title), done" : step.title)
            applyTheme(theme)
        }

        func applyTheme(_ theme: HelmTheme) {
            let ink = HelmTheme.nsColor(theme.chromeInkHex)
            let muted = HelmTheme.mutedInk(theme)
            title.textColor = isDone ? muted : ink
            detail.textColor = muted
            let surface = HelmTheme.nsColor(theme.chromeBackgroundHex)
            mark.image = HelmSymbol.image(isDone ? "checkmark.circle.fill" : "circle", pointSize: 16,
                                          weight: isDone ? .semibold : .regular)
            mark.contentTintColor = isDone
                ? HelmContrast.legibleTintedText(tintHex: HelmTint.good.hex(in: theme), over: surface, theme: theme)
                : muted
        }

        @objc private func tapped() { onTap?() }

        #if FM_SELFTESTS
        var debugTitle: String { title.stringValue }
        var debugButtonShown: Bool { !button.isHidden }
        var debugTitleColor: NSColor? { title.textColor }
        var debugTitleLabel: NSTextField { title }
        #endif
    }
}
