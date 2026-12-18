// Grand Line - native macOS app.
//
// S17 of the 2026-11-17 UI/UX proposals: one banner for "something on this
// page needs you".
//
// Four pages put a notice above their content and each drew it differently:
//
//   - Home's tip was a row with a blue accent edge and a quiet action, on a
//     page whose rule (UI-4) is that only the attention card carries an edge.
//   - Secrets' Automic Vault page painted a full-width amber band with bold
//     amber text.
//   - GitHub sync's "Pushing is paused" was a card with a red edge, a tile and
//     two buttons under the text (`SetupPausedPushNotice`, now removed).
//   - Crew's answer banner was a row with a blue edge, a kicker, a title, a
//     body and a link pill.
//
// `HelmNotice` is the one recipe: a card surface, a tinted tile, an optional
// kicker, a title, a body and up to two actions on the trailing side. The
// edge rule becomes code rather than convention: an informational notice
// (any tint but `.warn` and `.critical`) has no edge, and a warning or a
// failure carries the card's 3pt attention edge in its own hue, because an
// edge means "this needs you".
//
// A dismissible notice adds a quiet trailing button. The caller owns what
// "dismissed" means and where it is remembered (Home's tips use
// `AppSettings.homeTipsDismissed`), so the notice never invents a second
// store for a setting that already has one.
//
// **Narrow (1.1.0).** Where the actions would leave the words less than
// `minimumTextWidth`, the actions go under the words instead, so a narrow
// page never truncates the title or wraps the body a word a line beside a
// button. The title wraps to two lines rather than truncating. The switch is
// two constraint sets decided by the notice's own width, as
// `HelmHeroSplitCard` does it, never a stack's orientation flipped.

import AppKit

final class HelmNotice: NSView {

    struct Content: Equatable {
        var tint: HelmTint
        var symbol: String
        /// Uppercased and kern'd, in `mutedInk`. For a notice that is one of a
        /// series ("Things you can do · day 1 of 7").
        var kicker: String? = nil
        var title: String
        var body: String? = nil
    }

    static let tileSide: CGFloat = 30
    /// Narrower than this beside the actions, the words go above them.
    static let minimumTextWidth: CGFloat = 220
    /// At most two actions: a notice asks for one thing, sometimes with an
    /// alternative.
    static let maximumActions = 2

    /// Whether a notice in `tint` carries the attention edge.
    static func hasEdge(_ tint: HelmTint) -> Bool { tint == .warn || tint == .critical }

    let card = HelmCard()
    private let tile = IconTileView(size: HelmNotice.tileSide, cornerRadius: 8)
    private let kickerLabel = NSTextField(labelWithString: "")
    private let titleLabel = NSTextField(wrappingLabelWithString: "")
    private let bodyLabel = NSTextField(wrappingLabelWithString: "")
    private let text = NSStackView()
    private let actions = NSStackView()
    private var dismissButton: HelmButton?
    /// The tile, the words and the actions in a row, or the actions under
    /// the words (`isStacked`).
    private var sideBySide: [NSLayoutConstraint] = []
    private var stacked: [NSLayoutConstraint] = []
    private var actionsGap: NSLayoutConstraint?
    private(set) var isStacked = false
    private var content = Content(tint: .info, symbol: "info.circle", title: "")
    private var theme: HelmTheme = ThemeManager.shared.theme

    /// Called after the dismiss button hides the notice.
    var onDismiss: (() -> Void)?

    /// - Parameters:
    ///   - actions: up to two `HelmButton`s, on the trailing side.
    ///   - dismissTitle: when given, a quiet trailing button that hides the
    ///     notice and calls `onDismiss`.
    init(actions buttons: [NSView] = [], dismissTitle: String? = nil) {
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        precondition(buttons.count <= Self.maximumActions, "a HelmNotice takes at most two actions")

        kickerLabel.font = HelmType.kicker()
        titleLabel.font = HelmType.cardTitle()
        titleLabel.isSelectable = false
        titleLabel.maximumNumberOfLines = 2
        titleLabel.lineBreakMode = .byWordWrapping
        titleLabel.cell?.truncatesLastVisibleLine = true
        bodyLabel.font = HelmType.body()
        bodyLabel.maximumNumberOfLines = 0
        for label in [kickerLabel, titleLabel, bodyLabel] {
            label.translatesAutoresizingMaskIntoConstraints = false
            label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        }

        for label in [kickerLabel, titleLabel, bodyLabel] { text.addArrangedSubview(label) }
        text.orientation = .vertical
        text.alignment = .leading
        text.spacing = HelmMetrics.s1
        text.translatesAutoresizingMaskIntoConstraints = false
        bodyLabel.widthAnchor.constraint(equalTo: text.widthAnchor).isActive = true
        text.setHuggingPriority(.defaultLow, for: .horizontal)

        actions.orientation = .horizontal
        actions.alignment = .centerY
        actions.spacing = HelmMetrics.s2
        actions.translatesAutoresizingMaskIntoConstraints = false
        for button in buttons { actions.addArrangedSubview(button) }
        if let dismissTitle {
            let button = HelmButton(title: dismissTitle, variant: .quiet, size: .small,
                                    target: self, action: #selector(dismissTapped))
            dismissButton = button
            actions.addArrangedSubview(button)
        }
        for view in actions.arrangedSubviews {
            view.setContentHuggingPriority(.required, for: .horizontal)
            view.setContentCompressionResistancePriority(.required, for: .horizontal)
        }
        actions.setHuggingPriority(.required, for: .horizontal)
        actions.setClippingResistancePriority(.required, for: .horizontal)
        actions.isHidden = actions.arrangedSubviews.isEmpty

        // Only the words flex (gotcha (10)): the tile and the actions keep
        // their own widths.
        let row = NSView()
        row.translatesAutoresizingMaskIntoConstraints = false
        tile.translatesAutoresizingMaskIntoConstraints = false
        for view in [tile, text, actions] as [NSView] { row.addSubview(view) }
        let gap = actions.leadingAnchor.constraint(equalTo: text.trailingAnchor, constant: HelmMetrics.s3)
        actionsGap = gap
        // The row is as tall as its tallest part (gotcha (16)): every part
        // stays inside it, and it is no taller.
        let hug = row.heightAnchor.constraint(equalToConstant: 0)
        hug.priority = NSLayoutConstraint.Priority(240)
        NSLayoutConstraint.activate([
            tile.leadingAnchor.constraint(equalTo: row.leadingAnchor),
            text.leadingAnchor.constraint(equalTo: tile.trailingAnchor, constant: HelmMetrics.s3),
            actions.trailingAnchor.constraint(lessThanOrEqualTo: row.trailingAnchor),
            tile.topAnchor.constraint(greaterThanOrEqualTo: row.topAnchor),
            tile.bottomAnchor.constraint(lessThanOrEqualTo: row.bottomAnchor),
            text.topAnchor.constraint(greaterThanOrEqualTo: row.topAnchor),
            text.bottomAnchor.constraint(lessThanOrEqualTo: row.bottomAnchor),
            actions.topAnchor.constraint(greaterThanOrEqualTo: row.topAnchor),
            actions.bottomAnchor.constraint(lessThanOrEqualTo: row.bottomAnchor),
            hug,
        ])
        sideBySide = [
            tile.centerYAnchor.constraint(equalTo: row.centerYAnchor),
            text.centerYAnchor.constraint(equalTo: row.centerYAnchor),
            actions.centerYAnchor.constraint(equalTo: row.centerYAnchor),
            gap,
            actions.trailingAnchor.constraint(equalTo: row.trailingAnchor),
        ]
        stacked = [
            tile.topAnchor.constraint(equalTo: row.topAnchor),
            text.topAnchor.constraint(equalTo: row.topAnchor),
            text.trailingAnchor.constraint(equalTo: row.trailingAnchor),
            actions.leadingAnchor.constraint(equalTo: text.leadingAnchor),
            actions.topAnchor.constraint(equalTo: text.bottomAnchor, constant: HelmMetrics.s3),
        ]
        NSLayoutConstraint.activate(sideBySide)
        gap.constant = actions.isHidden ? 0 : HelmMetrics.s3

        card.setBody(row, insets: HelmCard.contentInsets)
        card.translatesAutoresizingMaskIntoConstraints = false
        addSubview(card)
        NSLayoutConstraint.activate([
            card.leadingAnchor.constraint(equalTo: leadingAnchor),
            card.trailingAnchor.constraint(equalTo: trailingAnchor),
            card.topAnchor.constraint(equalTo: topAnchor),
            card.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) not supported") }

    func configure(_ content: Content, theme: HelmTheme) {
        self.content = content
        kickerLabel.isHidden = (content.kicker ?? "").isEmpty
        titleLabel.stringValue = content.title
        bodyLabel.stringValue = content.body ?? ""
        bodyLabel.isHidden = (content.body ?? "").isEmpty
        tile.configure(symbol: content.symbol, tint: content.tint)
        card.setAttentionEdge(Self.hasEdge(content.tint) ? content.tint : nil)
        setAccessibilityLabel([content.kicker, content.title, content.body].compactMap { $0 }.joined(separator: ". "))
        applyTheme(theme)
        needsLayout = true
    }

    /// Replaces the trailing actions (a dismiss button, if any, stays last).
    func setActions(_ buttons: [NSView]) {
        precondition(buttons.count <= Self.maximumActions, "a HelmNotice takes at most two actions")
        for view in actions.arrangedSubviews where view !== dismissButton {
            actions.removeArrangedSubview(view)
            view.removeFromSuperview()
        }
        for (index, button) in buttons.enumerated() {
            button.setContentHuggingPriority(.required, for: .horizontal)
            button.setContentCompressionResistancePriority(.required, for: .horizontal)
            actions.insertArrangedSubview(button, at: index)
        }
        actions.isHidden = actions.arrangedSubviews.isEmpty
        actionsGap?.constant = actions.isHidden ? 0 : HelmMetrics.s3
        needsLayout = true
    }

    func applyTheme(_ theme: HelmTheme) {
        self.theme = theme
        card.applyTheme(theme)
        tile.applyTheme(theme)
        let muted = HelmTheme.mutedInk(theme)
        kickerLabel.attributedStringValue = NSAttributedString(
            string: (content.kicker ?? "").uppercased(), attributes: HelmType.kickerAttributes(color: muted))
        titleLabel.textColor = HelmTheme.nsColor(theme.chromeInkHex)
        bodyLabel.textColor = muted
    }

    /// Gotcha (22): the words wrap at the notice's own width less the tile,
    /// the actions and the insets - widths the labels do not decide. The
    /// same widths decide whether the actions go under the words.
    override func layout() {
        super.layout()
        let insets = HelmCard.contentInsets
        let column = bounds.width - insets.left - insets.right - Self.tileSide - HelmMetrics.s3
        let actionsWidth = actions.isHidden ? 0 : actions.fittingSize.width + HelmMetrics.s3
        let stack = !actions.isHidden && bounds.width > 0 && column - actionsWidth < Self.minimumTextWidth
        if stack != isStacked {
            isStacked = stack
            NSLayoutConstraint.deactivate(stack ? sideBySide : stacked)
            NSLayoutConstraint.activate(stack ? stacked : sideBySide)
            needsLayout = true
        }
        let width = max(160, floor(column - (stack ? 0 : actionsWidth)))
        for label in [titleLabel, bodyLabel] where abs(label.preferredMaxLayoutWidth - width) > 0.5 {
            label.preferredMaxLayoutWidth = width
            label.invalidateIntrinsicContentSize()
        }
    }

    @objc private func dismissTapped() {
        isHidden = true
        onDismiss?()
    }

    #if FM_SELFTESTS
    var debugTitle: String { titleLabel.stringValue }
    var debugBody: String { bodyLabel.isHidden ? "" : bodyLabel.stringValue }
    var debugKicker: String { kickerLabel.isHidden ? "" : kickerLabel.stringValue }
    var debugHasEdge: Bool { card.debugAttentionEdgeColor != nil }
    var debugActionTitles: [String] { actions.arrangedSubviews.compactMap { ($0 as? NSButton)?.title } }
    var debugTitleLabel: NSTextField { titleLabel }
    var debugTextFrame: CGRect { text.frame }
    var debugActionsFrame: CGRect { actions.frame }
    var debugTileFrame: CGRect { tile.frame }
    var debugContent: Content { content }
    func debugDismiss() { dismissButton?.performClick(nil) }
    #endif
}
