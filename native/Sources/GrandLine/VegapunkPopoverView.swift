// Grand Line - native macOS app.
//
// Vegapunk's full page: the card of a picked row, opened over the island with
// the sea dimmed behind it (the captain's full-page rework, in the style of
// the study's decision cards). A call opens here from its Decisions row, from
// "Open the call" on its ship's card, from the menu bar and Home, and from the
// chart's Log Pose. A row of Tasks opens here too, as its card or its facts.
//
// **What it is.** A scrim over the whole page, the rail and the message box
// with it, and a column of the page's own views centred over the island: the
// "answering" notice, the card with its thread beside it, and the row's
// facts (`setContent`). They are the views the old detail column held, so
// every key, draft and write path is the one the page already had. Each
// brings its own card surface, so the column itself paints nothing.
//
// **Closing.** Escape, or a click on the dimmed sea, asks the page to close
// it (`onClose`). The page keeps what was typed: a card's draft is saved on
// close and shown again when the call opens next (`VegapunkDrafts`).
//
// **Room.** The column is centred on `anchor`, the island's middle, at a
// preference low enough to give way: it keeps `margin` from every edge of the
// page, is at most `maximumWidth` wide, and scrolls when the page is too
// short for the card. Every preference sits under the window's own 500
// (gotcha (13)), so the column never holds the window.

import AppKit

final class VegapunkPopoverView: NSView {

    /// Room for the cards' shadows, inside the column's width on each side.
    static let shadowRoom: CGFloat = HelmMetrics.s3
    /// The column's widest with the thread closed, and with it open beside
    /// the card. The study's decision card is 760pt with each key inside its
    /// button. A native key is a cap of its own beside its button, so the
    /// card here is 776pt, which keeps the four buttons and Chat on one row
    /// as the study draws them. With the thread open the card keeps that
    /// width and the thread sits beside it (`VegapunkCardRow`).
    static let cardWidth: CGFloat = 776 + 2 * shadowRoom
    static let threadWidth: CGFloat = cardWidth + VegapunkCardRow.gap + VegapunkThreadView.width
    /// From every edge of the page.
    static let margin: CGFloat = 24
    /// The column's preference for the island's middle, and for its widest.
    static let anchorPriority = NSLayoutConstraint.Priority(450)
    static let growPriority = NSLayoutConstraint.Priority(480)
    static let fitPriority = NSLayoutConstraint.Priority(490)

    /// Escape, or a click on the dimmed sea.
    var onClose: (() -> Void)?

    private let scrim = Scrim()
    let scroll = NSScrollView()
    private let document = FlippedView()
    private let column = Column()
    private var centreX: NSLayoutConstraint?
    private var centreY: NSLayoutConstraint?
    private var width: NSLayoutConstraint?

    /// The island's middle, in this view's coordinates (y up). Nil centres
    /// the column on the page.
    var anchor: CGPoint? {
        didSet { if anchor != oldValue { needsLayout = true } }
    }

    /// The column's widest: `cardWidth`, or `threadWidth` with the thread
    /// open beside the card.
    var maximumWidth: CGFloat = VegapunkPopoverView.cardWidth {
        didSet { width?.constant = maximumWidth }
    }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        translatesAutoresizingMaskIntoConstraints = false
        wantsLayer = true
        scrim.translatesAutoresizingMaskIntoConstraints = false
        scrim.wantsLayer = true
        scrim.onClick = { [weak self] in self?.onClose?() }
        addSubview(scrim)

        scroll.translatesAutoresizingMaskIntoConstraints = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        // Pinned rather than inherited, as `CompactModePopover` pins its
        // body. With "Show scroll bars: Always" a legacy scroller takes a
        // ~15pt track out of the clip view, and the card is as wide as the
        // clip view, so the card lost 15pt and its footer the room it keeps
        // to spare: 729pt of footer for 709pt of buttons, measured with
        // `-AppleShowScrollBars Always`, which is how CI's runner shows them.
        // An overlay scroller takes nothing.
        scroll.scrollerStyle = .overlay
        scroll.drawsBackground = false
        scroll.borderType = .noBorder
        // The cards' shadows reach past their frames, and the column keeps
        // room for them inside the clip view.
        scroll.contentView.wantsLayer = true
        scroll.documentView = document
        document.translatesAutoresizingMaskIntoConstraints = false
        column.orientation = .vertical
        column.alignment = .leading
        column.spacing = HelmMetrics.s3
        column.translatesAutoresizingMaskIntoConstraints = false
        document.addSubview(column)
        addSubview(scroll)

        let shadowRoom = Self.shadowRoom
        let centreX = scroll.centerXAnchor.constraint(equalTo: centerXAnchor)
        centreX.priority = Self.anchorPriority
        let centreY = scroll.centerYAnchor.constraint(equalTo: centerYAnchor)
        centreY.priority = Self.anchorPriority
        let grow = scroll.widthAnchor.constraint(equalTo: widthAnchor, constant: -2 * Self.margin)
        grow.priority = Self.growPriority
        let fit = scroll.heightAnchor.constraint(equalTo: document.heightAnchor)
        fit.priority = Self.fitPriority
        let width = scroll.widthAnchor.constraint(lessThanOrEqualToConstant: maximumWidth)
        self.centreX = centreX
        self.centreY = centreY
        self.width = width
        NSLayoutConstraint.activate([
            scrim.leadingAnchor.constraint(equalTo: leadingAnchor),
            scrim.trailingAnchor.constraint(equalTo: trailingAnchor),
            scrim.topAnchor.constraint(equalTo: topAnchor),
            scrim.bottomAnchor.constraint(equalTo: bottomAnchor),
            scroll.leadingAnchor.constraint(greaterThanOrEqualTo: leadingAnchor, constant: Self.margin),
            scroll.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -Self.margin),
            scroll.topAnchor.constraint(greaterThanOrEqualTo: topAnchor, constant: Self.margin),
            scroll.bottomAnchor.constraint(lessThanOrEqualTo: bottomAnchor, constant: -Self.margin),
            scroll.heightAnchor.constraint(lessThanOrEqualTo: document.heightAnchor),
            width, grow, fit, centreX, centreY,
            // Gotcha (4): the clip view's width, never the scroll view's.
            document.widthAnchor.constraint(equalTo: scroll.contentView.widthAnchor),
            column.leadingAnchor.constraint(equalTo: document.leadingAnchor, constant: shadowRoom),
            column.trailingAnchor.constraint(equalTo: document.trailingAnchor, constant: -shadowRoom),
            column.topAnchor.constraint(equalTo: document.topAnchor, constant: shadowRoom),
            column.bottomAnchor.constraint(equalTo: document.bottomAnchor, constant: -shadowRoom),
        ])
        isHidden = true
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        setAccessibilityLabel("Open card")
    }

    convenience init() { self.init(frame: .zero) }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) not supported") }

    /// The page's views, top to bottom, each as wide as the column.
    func setContent(_ views: [NSView]) {
        for view in column.arrangedSubviews {
            column.removeArrangedSubview(view)
            view.removeFromSuperview()
        }
        for view in views {
            view.translatesAutoresizingMaskIntoConstraints = false
            column.addArrangedSubview(view)
            view.widthAnchor.constraint(equalTo: column.widthAnchor).isActive = true
        }
    }

    var isOpen: Bool { !isHidden }

    /// Shows the column at its top, or hides it.
    func setOpen(_ open: Bool) {
        guard open == isHidden else { return }
        isHidden = !open
        if open {
            scroll.contentView.scroll(to: .zero)
            scroll.reflectScrolledClipView(scroll.contentView)
        }
    }

    func applyTheme(_ theme: HelmTheme) {
        // The sea, dimmed: dark in both registers, so the card's own surface
        // is what reads.
        let alpha: CGFloat = theme.mode == .dark ? 0.52 : 0.38
        scrim.layer?.backgroundColor = NSColor(srgbRed: 0.04, green: 0.06, blue: 0.16, alpha: alpha).cgColor
    }

    override func layout() {
        let size = bounds.size
        let point = anchor ?? CGPoint(x: size.width / 2, y: size.height / 2)
        // Centred on the island: its offsets from this view's own middle.
        let dx = point.x - size.width / 2
        let dy = size.height / 2 - point.y
        if let centreX, abs(centreX.constant - dx) > 0.25 { centreX.constant = dx }
        if let centreY, abs(centreY.constant - dy) > 0.25 { centreY.constant = dy }
        super.layout()
    }

    /// Escape, when the column itself holds the keys.
    override func cancelOperation(_ sender: Any?) {
        onClose?()
    }

    #if FM_SELFTESTS
    var debugScrim: NSView { scrim }
    var debugColumn: NSView { column }
    #endif
}

/// The column of cards. A click that no card handles ends here. A view
/// passes on a click it does not handle, and the transparent scroll view
/// around the column handed one to the view behind it, the scrim: a real
/// click on a card's padding reached `Scrim.mouseDown` and closed the card
/// the captain had just clicked into (measured, `Thread.callStackSymbols`).
private final class Column: NSStackView, VoiceOverHasAnotherWay {
    override func mouseDown(with event: NSEvent) {}

    var voiceOversWay: String { "a click here does nothing: it only keeps the click from the scrim behind" }
}

/// The dimmed sea. A click on it closes the card, and nothing under it
/// takes the click.
private final class Scrim: NSView, VoiceOverHasAnotherWay {
    var onClick: (() -> Void)?

    var voiceOversWay: String { "Escape, or the card's Cancel action, closes the card a click here closes" }

    override func mouseDown(with event: NSEvent) {
        onClick?()
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}
