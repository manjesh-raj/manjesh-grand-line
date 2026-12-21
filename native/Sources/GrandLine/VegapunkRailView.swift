// Grand Line - native macOS app.
//
// Vegapunk's full page: the Decisions and Tasks cards that rest at the sea's
// top-left (the captain's full-page rework). Each is one slim line, a title
// and a count, until a click on it opens its list under it, and a second
// click closes it. Both start closed. The page keeps which one is open for
// the session only (`VegapunkController.openCards`), so a fresh launch shows
// the sea with two slim lines over it.
//
//   - **Decisions** is the desk's Waiting on you: every held call, every
//     crewmate's question and every crewmate that needs attention. Its count
//     is the calls waiting, the number the island's lights show.
//   - **Tasks** is the rest of the desk: In flight (scouts and held work are
//     in flight too), Queued, and Landed in the last 7 days, each under its
//     own lane header. Its count is the work in flight and queued.
//
// A row's click opens its card over the island (`onSelect`). The lists are
// `VegapunkQueueView`, the old list column's own rows, so hover, the
// keyboard press, the focus ring and VoiceOver all come from the one row
// component (GL-16).
//
// **Room.** The page keeps the rail `VegapunkController.edgeInset` from the
// window's edges, so no card is ever clipped, and its foot never passes the
// top of the message box's band: a long list scrolls inside its card. A
// closed card is `closedWidth` wide, which holds any title and count whole,
// and an open one `openWidth`.

import AppKit

/// One of the rail's two cards: a one-line header, and its list under it
/// while it is open.
final class VegapunkRailCard: NSView {

    enum Kind: String, CaseIterable {
        case decisions = "Decisions"
        case tasks = "Tasks"

        /// The desk's sections this card lists.
        var sections: [VegapunkDesk.SectionID] {
            switch self {
            case .decisions: return [.waiting]
            case .tasks: return [.inFlight, .queued, .landed]
            }
        }

        /// The open list's preference for its whole height: under the
        /// window's own 500 (gotcha (13)), and Decisions' above Tasks', so
        /// with both open the calls keep their room first.
        var fitPriority: NSLayoutConstraint.Priority {
            self == .decisions ? NSLayoutConstraint.Priority(491) : NSLayoutConstraint.Priority(490)
        }
    }

    static let closedWidth: CGFloat = 196
    static let openWidth: CGFloat = 340
    static let headerHeight: CGFloat = 36
    /// An open list keeps at least this much of its height when both are
    /// open on a short window, or all of it where it is shorter.
    static let listFloor: CGFloat = 88
    static let floorPriority = NSLayoutConstraint.Priority(492)

    /// The header was clicked: open or close.
    var onToggle: (() -> Void)?
    /// A row was clicked.
    var onSelect: ((String) -> Void)?

    let kind: Kind
    let header: HoverHighlightView = VegapunkRailHeader()
    let titleLabel = NSTextField(labelWithString: "")
    let countLabel = NSTextField(labelWithString: "")
    let queue = VegapunkQueueView()
    let scroll = NSScrollView()
    private let document = FlippedView()
    private let stack = NSStackView()
    private var width: NSLayoutConstraint?
    private(set) var isOpen = false
    private var theme: HelmTheme = ThemeManager.shared.theme

    init(kind: Kind) {
        self.kind = kind
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        wantsLayer = true
        build()
        applyTheme(theme)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) not supported") }

    private func build() {
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 0
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)

        header.cornerRadius = HelmMetrics.rPanel
        // A click, and the keyboard's and VoiceOver's press, open or close it.
        header.addGestureRecognizer(NSClickGestureRecognizer(target: self, action: #selector(headerClicked)))
        header.onAccessibilityPress = { [weak self] in self?.headerClicked() }
        titleLabel.font = NSFont.systemFont(ofSize: HelmType.scaled(13), weight: .semibold)
        titleLabel.stringValue = kind.rawValue
        countLabel.font = NSFont.monospacedDigitSystemFont(ofSize: HelmType.scaled(13), weight: .medium)
        countLabel.alignment = .right
        for label in [titleLabel, countLabel] {
            label.translatesAutoresizingMaskIntoConstraints = false
            label.lineBreakMode = .byClipping
            // Gotcha (5): neither words gives. The card is wide enough for
            // both whole (`closedWidth`).
            label.setContentHuggingPriority(.required, for: .horizontal)
            label.setContentCompressionResistancePriority(.required, for: .horizontal)
            header.addSubview(label)
        }

        scroll.translatesAutoresizingMaskIntoConstraints = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.drawsBackground = false
        scroll.borderType = .noBorder
        scroll.documentView = document
        document.translatesAutoresizingMaskIntoConstraints = false
        document.addSubview(queue)
        queue.onSelect = { [weak self] id in self?.onSelect?(id) }

        stack.addArrangedSubview(header)
        stack.addArrangedSubview(scroll)
        scroll.isHidden = true

        let inset = HelmMetrics.s3
        let fit = scroll.heightAnchor.constraint(equalTo: document.heightAnchor)
        fit.priority = kind.fitPriority
        let floor = scroll.heightAnchor.constraint(greaterThanOrEqualToConstant: Self.listFloor)
        floor.priority = Self.floorPriority
        let width = widthAnchor.constraint(equalToConstant: Self.closedWidth)
        self.width = width
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor),
            stack.topAnchor.constraint(equalTo: topAnchor),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor),
            width,
            header.widthAnchor.constraint(equalTo: stack.widthAnchor),
            header.heightAnchor.constraint(equalToConstant: Self.headerHeight),
            titleLabel.leadingAnchor.constraint(equalTo: header.leadingAnchor, constant: inset),
            titleLabel.centerYAnchor.constraint(equalTo: header.centerYAnchor),
            countLabel.trailingAnchor.constraint(equalTo: header.trailingAnchor, constant: -inset),
            countLabel.centerYAnchor.constraint(equalTo: header.centerYAnchor),
            countLabel.leadingAnchor.constraint(greaterThanOrEqualTo: titleLabel.trailingAnchor,
                                                constant: HelmMetrics.s2),
            scroll.widthAnchor.constraint(equalTo: stack.widthAnchor),
            // Gotcha (4): the clip view's width, never the scroll view's.
            document.widthAnchor.constraint(equalTo: scroll.contentView.widthAnchor),
            queue.leadingAnchor.constraint(equalTo: document.leadingAnchor, constant: inset),
            queue.trailingAnchor.constraint(equalTo: document.trailingAnchor, constant: -inset),
            queue.topAnchor.constraint(equalTo: document.topAnchor, constant: HelmMetrics.s1),
            queue.bottomAnchor.constraint(equalTo: document.bottomAnchor, constant: -inset),
            scroll.heightAnchor.constraint(lessThanOrEqualTo: document.heightAnchor),
            floor, fit,
        ])
        refreshAccessibility()
    }

    // MARK: Showing

    /// The card's sections of `desk`, and its count.
    func render(_ desk: VegapunkDesk, selected: String?, theme: HelmTheme) {
        self.theme = theme
        let mine = desk.sections.filter { kind.sections.contains($0.id) }
        queue.render(mine, selected: selected, theme: theme, headers: kind == .tasks)
        countLabel.stringValue = "\(Self.count(kind, in: desk))"
        refreshAccessibility()
        applyTheme(theme)
    }

    /// Decisions: the calls waiting. Tasks: the work in flight and queued.
    static func count(_ kind: Kind, in desk: VegapunkDesk) -> Int {
        desk.sections.filter { section in
            switch kind {
            case .decisions: return section.id == .waiting
            case .tasks: return section.id == .inFlight || section.id == .queued
            }
        }.reduce(0) { $0 + $1.rows.count }
    }

    /// Opens or closes the list.
    func setOpen(_ open: Bool) {
        guard open != isOpen else { return }
        isOpen = open
        scroll.isHidden = !open
        width?.constant = open ? Self.openWidth : Self.closedWidth
        refreshAccessibility()
        applyTheme(theme)
        if open {
            scroll.contentView.scroll(to: .zero)
            scroll.reflectScrolledClipView(scroll.contentView)
        }
    }

    @objc private func headerClicked() {
        onToggle?()
    }

    private func refreshAccessibility() {
        let count = countLabel.stringValue
        header.accessibilityLabelOverride = count.isEmpty ? kind.rawValue : "\(kind.rawValue), \(count)"
        header.accessibilityValueOverride = isOpen ? "expanded" : "collapsed"
        header.setAccessibilityExpanded(isOpen)
        header.toolTip = nil
    }

    func applyTheme(_ theme: HelmTheme) {
        self.theme = theme
        // A small panel over the sea, rounded as the ship's card is.
        HelmCard.applyCardSurface(to: self, theme: theme, daylightRadius: HelmMetrics.rPanel)
        shadow = HelmCard.elevation(for: theme, level: .raised)
        titleLabel.textColor = HelmTheme.nsColor(theme.chromeInkHex)
        countLabel.textColor = HelmTheme.mutedInk(theme)
        header.normalColor = .clear
        header.hoverColor = HelmTheme.nsColor(theme.chromeInkHex).withAlphaComponent(theme.mode == .dark ? 0.08 : 0.05)
        queue.applyTheme(theme)
    }

    // MARK: Self-test surface

    #if FM_SELFTESTS
    var debugCount: String { countLabel.stringValue }
    var debugTitle: String { titleLabel.stringValue }
    #endif
}

/// The two cards, stacked at the sea's top-left.
final class VegapunkRailView: NSView {

    /// A card opened or closed, with which cards are open now.
    var onToggle: ((Set<VegapunkRailCard.Kind>) -> Void)?
    /// A row was clicked.
    var onSelect: ((String) -> Void)?

    let notice = HelmNotice()
    let decisions = VegapunkRailCard(kind: .decisions)
    let tasks = VegapunkRailCard(kind: .tasks)
    private let stack = NSStackView()

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        translatesAutoresizingMaskIntoConstraints = false
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = HelmMetrics.s2
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        notice.isHidden = true
        stack.addArrangedSubview(notice)
        for card in cards {
            stack.addArrangedSubview(card)
            card.onToggle = { [weak self, weak card] in
                guard let self, let card else { return }
                card.setOpen(!card.isOpen)
                self.onToggle?(self.openCards)
            }
            card.onSelect = { [weak self] id in self?.onSelect?(id) }
        }
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor),
            stack.topAnchor.constraint(equalTo: topAnchor),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor),
            notice.widthAnchor.constraint(equalToConstant: VegapunkRailCard.openWidth),
        ])
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        setAccessibilityLabel("Vegapunk's desk")
    }

    convenience init() { self.init(frame: .zero) }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) not supported") }

    var cards: [VegapunkRailCard] { [decisions, tasks] }

    var openCards: Set<VegapunkRailCard.Kind> { Set(cards.filter(\.isOpen).map(\.kind)) }

    func card(_ kind: VegapunkRailCard.Kind) -> VegapunkRailCard { kind == .decisions ? decisions : tasks }

    /// Both cards from `desk`, the open ones as `open` says.
    func render(_ desk: VegapunkDesk, selected: String?, open: Set<VegapunkRailCard.Kind>, theme: HelmTheme) {
        for card in cards {
            card.render(desk, selected: selected, theme: theme)
            card.setOpen(open.contains(card.kind))
        }
    }

    /// Moves the picked row in both lists, rebuilding nothing.
    func select(_ id: String?) {
        for card in cards { card.queue.select(id) }
    }

    /// The rail's size with both cards closed and the notice as it is: what
    /// the sea keeps clear of its orbit, so opening a card never moves it.
    var restingSize: CGSize {
        let cardsHeight = CGFloat(cards.count) * VegapunkRailCard.headerHeight
            + CGFloat(cards.count - 1) * stack.spacing
        guard !notice.isHidden else { return CGSize(width: VegapunkRailCard.closedWidth, height: cardsHeight) }
        let noticeHeight = notice.fittingSize.height
        return CGSize(width: VegapunkRailCard.openWidth, height: noticeHeight + stack.spacing + cardsHeight)
    }

    func applyTheme(_ theme: HelmTheme) {
        for card in cards { card.applyTheme(theme) }
    }

    /// The keyboard goes to the picked row in an open card, so Escape in
    /// the message box gives the keys back to the page.
    @discardableResult
    func focusSelection() -> Bool {
        for card in cards where card.isOpen && card.queue.focusSelection() { return true }
        return false
    }
}

/// A card's one line. It takes the click that brings Grand Line forward, as
/// a ship on the sea does, so the first click on Decisions opens it.
private final class VegapunkRailHeader: HoverHighlightView {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}
