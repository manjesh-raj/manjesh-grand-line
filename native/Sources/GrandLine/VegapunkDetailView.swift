// Grand Line - native macOS app.
//
// Vegapunk, Phase 0: the read-only detail of the selected row. One `HelmCard`
// with a `.card` section header (the kind of row, and its task id), then the
// row's words in full: the question or the hold's reason, the facts the
// snapshot gives about the task and its crewmate, the backlog row's own body
// lines, and a closing line.
//
// **Read only.** Since Phase 1 a row that carries a card opens it above this
// one (`VegapunkCardView`), and this card then shows only the row's facts,
// under "Details" (`renderFacts`). A row with no card shows its whole detail
// here, as in Phase 0.
//
// Every fact is one line of a single wrapping label with a tab stop, so a
// long value wraps under its own column rather than under its label, and
// there is one wrap width to keep right (gotcha (22)) instead of one per
// fact.

import AppKit

final class VegapunkDetailView: NSView {

    /// The width of the facts' label column.
    static let factLabelWidth: CGFloat = 112

    let card = HelmCard()
    private let header = HelmSectionHeader(size: .card)
    private let body = NSStackView()
    private let titleLabel = NSTextField(wrappingLabelWithString: "")
    private let leadLabel = NSTextField(wrappingLabelWithString: "")
    private let factsLabel = NSTextField(wrappingLabelWithString: "")
    private let linesLabel = NSTextField(wrappingLabelWithString: "")
    private let footnoteLabel = NSTextField(wrappingLabelWithString: "")
    private var detail: VegapunkDesk.Detail?
    private var theme: HelmTheme = ThemeManager.shared.theme

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        translatesAutoresizingMaskIntoConstraints = false
        card.translatesAutoresizingMaskIntoConstraints = false
        addSubview(card)
        // The card casts the Daylight family's resting shadow, which falls
        // outside the card, and this view is exactly the card's size. Clipped
        // here, the shadow showed only inside the card's square frame, as a
        // grey patch in each bottom corner. Unclipped, it reaches the page as
        // any other card's does.
        clipsToBounds = false
        NSLayoutConstraint.activate([
            card.leadingAnchor.constraint(equalTo: leadingAnchor),
            card.trailingAnchor.constraint(equalTo: trailingAnchor),
            card.topAnchor.constraint(equalTo: topAnchor),
            card.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
        card.setHeader(header)

        body.orientation = .vertical
        body.alignment = .leading
        body.spacing = HelmMetrics.s3
        body.translatesAutoresizingMaskIntoConstraints = false
        for label in labels {
            label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
            label.isSelectable = true
        }
        titleLabel.font = HelmType.sectionTitle()
        leadLabel.font = HelmType.body()
        linesLabel.font = HelmType.caption()
        footnoteLabel.font = HelmType.caption()
        for view in [titleLabel, leadLabel, factsLabel, linesLabel, footnoteLabel] as [NSView] {
            body.addArrangedSubview(view)
            view.widthAnchor.constraint(equalTo: body.widthAnchor).isActive = true
        }
        card.setBody(body, insets: HelmCard.contentInsets)
        render(nil, theme: theme)
    }

    convenience init() { self.init(frame: .zero) }

    required init?(coder: NSCoder) { fatalError("init(coder:) not supported") }

    private var labels: [NSTextField] { [titleLabel, leadLabel, factsLabel, linesLabel, footnoteLabel] }

    // MARK: Render

    /// `nil` is a desk with no row to show.
    func render(_ detail: VegapunkDesk.Detail?, symbol: String? = nil, tint: HelmTint = .neutral,
                theme: HelmTheme) {
        self.detail = detail
        self.theme = theme
        guard let detail else {
            header.configure(leading: .tile(symbol: "brain.head.profile", tint: .neutral), title: "Nothing selected",
                             subline: "Pick a row to read it here.")
            set(titleLabel, nil)
            set(leadLabel, nil)
            factsLabel.attributedStringValue = NSAttributedString()
            factsLabel.isHidden = true
            set(linesLabel, nil)
            set(footnoteLabel, nil)
            card.setAttentionEdge(nil)
            applyTheme(theme)
            return
        }
        header.configure(leading: .tile(symbol: symbol ?? "doc.text", tint: tint), title: detail.kicker,
                         subline: detail.subtitle)
        set(titleLabel, detail.title)
        set(leadLabel, detail.lead)
        set(linesLabel, detail.lines.isEmpty ? nil : detail.lines.joined(separator: "\n"))
        set(footnoteLabel, detail.footnote)
        card.setAttentionEdge(tint == .warn || tint == .critical ? tint : nil)
        applyTheme(theme)
    }

    /// Under a row's card: the facts and the backlog row's own lines, with
    /// the words the card already shows left out.
    func renderFacts(_ detail: VegapunkDesk.Detail, theme: HelmTheme) {
        self.detail = detail
        self.theme = theme
        header.configure(leading: .tile(symbol: "list.bullet.rectangle", tint: .neutral), title: "Details",
                         subline: detail.subtitle)
        set(titleLabel, nil)
        set(leadLabel, nil)
        set(linesLabel, detail.lines.isEmpty ? nil : detail.lines.joined(separator: "\n"))
        set(footnoteLabel, nil)
        card.setAttentionEdge(nil)
        applyTheme(theme)
    }

    func applyTheme(_ theme: HelmTheme) {
        self.theme = theme
        card.applyTheme(theme)
        header.applyTheme(theme)
        let ink = HelmTheme.nsColor(theme.chromeInkHex)
        let muted = HelmTheme.mutedInk(theme)
        titleLabel.textColor = ink
        leadLabel.textColor = ink
        linesLabel.textColor = muted
        footnoteLabel.textColor = muted
        let facts = Self.factsText(detail?.facts ?? [], rawLine: detail?.rawLine, ink: ink, muted: muted)
        factsLabel.attributedStringValue = facts
        factsLabel.isHidden = facts.length == 0
    }

    /// Gotcha (22): every label wraps at the card's content width, which the
    /// page column decides.
    override func layout() {
        super.layout()
        let insets = HelmCard.contentInsets
        let width = max(0, (bounds.width - insets.left - insets.right).rounded(.down))
        var changed = false
        for label in labels where abs(label.preferredMaxLayoutWidth - width) > 0.5 {
            label.preferredMaxLayoutWidth = width
            label.invalidateIntrinsicContentSize()
            changed = true
        }
        if changed { super.layout() }
    }

    private func set(_ label: NSTextField, _ text: String?) {
        label.stringValue = text ?? ""
        label.isHidden = (text ?? "").isEmpty
    }

    /// One line per fact: the label muted, a tab, the value in ink, wrapped
    /// lines indented to the value column. The backlog line itself last, in
    /// the code face.
    static func factsText(_ facts: [VegapunkDesk.Fact], rawLine: String?, ink: NSColor,
                          muted: NSColor) -> NSAttributedString {
        let paragraph = NSMutableParagraphStyle()
        paragraph.tabStops = [NSTextTab(textAlignment: .left, location: factLabelWidth)]
        paragraph.headIndent = factLabelWidth
        paragraph.paragraphSpacing = HelmMetrics.s1
        paragraph.lineBreakMode = .byWordWrapping
        var all = facts
        if let rawLine = rawLine?.trimmedNonEmpty {
            all.append(.init(label: "Backlog line", value: rawLine, isCode: true))
        }
        let text = NSMutableAttributedString()
        for (index, fact) in all.enumerated() {
            if index > 0 { text.append(NSAttributedString(string: "\n")) }
            text.append(NSAttributedString(string: fact.label + "\t", attributes: [
                .font: HelmType.caption(), .foregroundColor: muted, .paragraphStyle: paragraph,
            ]))
            text.append(NSAttributedString(string: fact.value, attributes: [
                .font: fact.isCode ? HelmType.code() : HelmType.caption(), .foregroundColor: ink,
                .paragraphStyle: paragraph,
            ]))
        }
        return text
    }

    #if FM_SELFTESTS
    var debugHeaderTitle: String { header.titleLabel.stringValue }
    var debugTitle: String { titleLabel.isHidden ? "" : titleLabel.stringValue }
    var debugLead: String { leadLabel.isHidden ? "" : leadLabel.stringValue }
    var debugFacts: String { factsLabel.isHidden ? "" : factsLabel.stringValue }
    var debugFootnote: String { footnoteLabel.isHidden ? "" : footnoteLabel.stringValue }
    #endif
}
