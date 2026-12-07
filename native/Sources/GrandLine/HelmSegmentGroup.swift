// Grand Line - native macOS app.
//
// Hs-5 of the header redesign board (`data/grandline-header-redesign-board/`):
// a page's tools as one segmented capsule.
//
// The window toolbar held every page's actions as one item of bordered pills,
// and the captain's screenshot showed the result: six pills at the weight of
// six separate controls, and the last of them (the text-size stepper) running
// into the Console shortcut beside it. Hs-5 moves a page's tools into the page
// bar under the toolbar and draws each group of them as one white capsule with
// thin dividers between its segments, the way macOS draws a toolbar group.
//
// The segments are the page's own `HelmButton`s, adopted as they are. A page
// keeps its target and action, rewrites a title when its state changes
// ("Forwarding Drags", "Restarting…"), tints a button, and hides one that does
// not apply to the current tab. The group only restyles them (`.segment`) and
// lays them out. That is why folding to icons uses `HelmButton.hidesTitle`
// rather than blanking a title, and why the menu form detaches the buttons
// instead of hiding them: `isHidden` is the page's.
//
// Three forms, chosen by whoever lays the group out (the page bar, from the
// width it has):
//
//   - `.labels`: every segment shows its glyph and its title.
//   - `.icons`: glyphs only. The title stays the button's tooltip, VoiceOver
//     label and menu title.
//   - `.menu`: one button with the group's glyph, its count and a chevron. A
//     click opens a menu that lists the visible segments, disabled ones
//     disabled, each running its segment's own action.

import AppKit

final class HelmSegmentGroup: NSView {

    enum Mode: Int, CaseIterable {
        case labels, icons, menu
    }

    /// The capsule's height, and the inset between it and a segment.
    static let height: CGFloat = 32
    static let inset: CGFloat = 2
    /// The space between two segments, where a divider is drawn.
    static let segmentSpacing: CGFloat = 3
    static let dividerHeight: CGFloat = 14

    /// The capsule's fill: the card surface, so the group reads as one raised
    /// control on the page ground in every theme.
    static func capsuleFill(_ theme: HelmTheme) -> NSColor {
        theme.isDaylight
            ? HelmTheme.nsColor(theme.daylightTokens.card)
            : HelmTheme.nsColor(theme.chromeBackgroundHex)
    }

    static func capsuleBorder(_ theme: HelmTheme) -> NSColor {
        HelmTheme.nsColor(theme.chromeLineHex).withAlphaComponent(0.65)
    }

    /// What the group is called: its menu's heading, its accessibility label
    /// and its menu button's tooltip.
    let name: String
    let buttons: [HelmButton]
    private(set) var mode: Mode = .labels

    /// Told when the group's own visibility or width changes, so whoever lays
    /// it out can fit its row again.
    var onLayoutChange: (() -> Void)?

    private let stack = HelmSegmentStack()
    private let menuButton: HelmButton
    private var dividers: [CALayer] = []
    private var observations: [NSKeyValueObservation] = []
    private var themeToken: ThemeObservation?

    init(name: String, buttons: [HelmButton], menuSymbol: String = "ellipsis") {
        self.name = name
        self.buttons = buttons
        menuButton = HelmButton(title: "", variant: .segment, size: .small, symbol: menuSymbol)
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        wantsLayer = true
        layer?.masksToBounds = false

        stack.orientation = .horizontal
        stack.alignment = .centerY
        stack.distribution = .fill
        stack.spacing = Self.segmentSpacing
        stack.translatesAutoresizingMaskIntoConstraints = false
        // The dividers follow the segments' frames, which are only final once
        // the stack itself has laid them out - after this view's `layout()`.
        stack.onLayout = { [weak self] in self?.layoutDividers() }
        addSubview(stack)
        NSLayoutConstraint.activate([
            heightAnchor.constraint(equalToConstant: Self.height),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: Self.inset),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -Self.inset),
            stack.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
        // Gotcha (10)/(12): a fixed-width group in a row, never the one that
        // stretches.
        setContentHuggingPriority(.required, for: .horizontal)
        setContentCompressionResistancePriority(.required, for: .horizontal)

        for button in buttons {
            button.variant = .segment
            button.translatesAutoresizingMaskIntoConstraints = false
            button.setContentHuggingPriority(.required, for: .horizontal)
            button.setContentCompressionResistancePriority(.required, for: .horizontal)
            stack.addArrangedSubview(button)
            observations.append(button.observe(\.isHidden) { [weak self] _, _ in self?.segmentsChanged() })
        }

        menuButton.symbolTrailing = false
        menuButton.translatesAutoresizingMaskIntoConstraints = false
        menuButton.target = self
        menuButton.action = #selector(openMenu(_:))
        menuButton.toolTip = name
        menuButton.setAccessibilityLabel(name)

        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        setAccessibilityLabel(name)
        themeToken = ThemeManager.shared.observe { [weak self] theme in self?.applyTheme(theme) }
        segmentsChanged()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) not supported") }

    deinit {
        if let themeToken { ThemeManager.shared.unobserve(themeToken) }
    }

    /// The segments the page shows right now.
    var visibleButtons: [HelmButton] { buttons.filter { !$0.isHidden } }

    // MARK: Forms

    func setMode(_ newMode: Mode) {
        guard newMode != mode else { return }
        mode = newMode
        applyMode()
    }

    private func applyMode() {
        switch mode {
        case .labels, .icons:
            if menuButton.superview != nil {
                stack.removeArrangedSubview(menuButton)
                menuButton.removeFromSuperview()
            }
            for button in buttons where button.superview !== stack { stack.addArrangedSubview(button) }
            for button in buttons { button.hidesTitle = mode == .icons }
        case .menu:
            for button in buttons where button.superview === stack {
                stack.removeArrangedSubview(button)
                button.removeFromSuperview()
            }
            if menuButton.superview == nil { stack.addArrangedSubview(menuButton) }
            refreshMenuButton()
        }
        needsLayout = true
        onLayoutChange?()
    }

    private func refreshMenuButton() {
        let count = visibleButtons.count
        menuButton.title = "\(count)"
        menuButton.toolTip = "\(name): " + visibleButtons.map(Self.menuTitle).joined(separator: ", ")
        menuButton.setAccessibilityLabel("\(name), \(count) tools")
    }

    /// The width the group needs in `mode`, measured without changing what
    /// it shows. A segment's width with or without its title comes from the
    /// button's own sizing, so it follows the theme and the text scale.
    func fittingWidth(for mode: Mode) -> CGFloat {
        let visible = visibleButtons
        guard !visible.isEmpty else { return 0 }
        let segments: [CGFloat]
        switch mode {
        case .labels: segments = visible.map { Self.width(of: $0, showingTitle: true) }
        case .icons: segments = visible.map { Self.width(of: $0, showingTitle: false) }
        case .menu:
            let wasHidden = menuButton.hidesTitle
            menuButton.hidesTitle = false
            if menuButton.title.isEmpty { menuButton.title = "\(visible.count)" }
            defer { menuButton.hidesTitle = wasHidden }
            segments = [ceil(menuButton.intrinsicContentSize.width)]
        }
        let spacing = Self.segmentSpacing * CGFloat(max(0, segments.count - 1))
        return ceil(segments.reduce(0, +) + spacing + 2 * Self.inset)
    }

    /// A button's width with or without its title, measured from its own
    /// sizing and left as it was found.
    static func width(of button: HelmButton, showingTitle: Bool) -> CGFloat {
        guard button.hidesTitle == showingTitle else { return ceil(button.intrinsicContentSize.width) }
        button.hidesTitle = !showingTitle
        defer { button.hidesTitle = showingTitle }
        return ceil(button.intrinsicContentSize.width)
    }

    private func segmentsChanged() {
        isHidden = visibleButtons.isEmpty
        if mode == .menu { refreshMenuButton() }
        needsLayout = true
        onLayoutChange?()
    }

    // MARK: Menu form

    static func menuTitle(_ button: HelmButton) -> String {
        [button.menuFormTitle ?? "", button.title, button.accessibilityLabel() ?? "", button.toolTip ?? ""]
            .first { !$0.isEmpty } ?? "Action"
    }

    /// The menu the menu form opens: one row per visible segment, in order.
    func makeMenu() -> NSMenu {
        let menu = NSMenu(title: name)
        menu.autoenablesItems = false
        for button in visibleButtons {
            let item = HelmSegmentMenuItem(title: Self.menuTitle(button), button: button)
            item.isEnabled = button.isEnabled
            item.toolTip = button.toolTip
            // The app's one symbol path, with a weight, like every glyph here.
            if let symbol = button.symbolName {
                item.image = HelmSymbol.image(symbol, pointSize: 13, weight: .regular)
            }
            menu.addItem(item)
        }
        return menu
    }

    @objc private func openMenu(_ sender: NSButton) {
        let menu = makeMenu()
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: sender.bounds.height + 4), in: sender)
    }

    // MARK: Drawing

    override func layout() {
        super.layout()
        layer?.cornerRadius = bounds.height / 2
        layoutDividers()
    }

    /// A divider between every two visible segments, centred in the gap.
    private func layoutDividers() {
        let shown = stack.arrangedSubviews.filter { !$0.isHidden && $0.superview != nil }
        let needed = max(0, shown.count - 1)
        while dividers.count < needed {
            let divider = CALayer()
            layer?.addSublayer(divider)
            dividers.append(divider)
        }
        let color = HelmTheme.nsColor(ThemeManager.shared.theme.chromeLineHex).withAlphaComponent(0.9).cgColor
        for (index, divider) in dividers.enumerated() {
            guard index < needed else { divider.isHidden = true; continue }
            let left = convert(shown[index].frame, from: stack)
            let right = convert(shown[index + 1].frame, from: stack)
            let x = ((left.maxX + right.minX) / 2).rounded(.down)
            divider.isHidden = false
            divider.backgroundColor = color
            divider.frame = CGRect(x: x, y: ((bounds.height - Self.dividerHeight) / 2).rounded(),
                                   width: 1 / max(window?.backingScaleFactor ?? 2, 1), height: Self.dividerHeight)
        }
    }

    func applyTheme(_ theme: HelmTheme) {
        layer?.backgroundColor = Self.capsuleFill(theme).cgColor
        layer?.borderColor = Self.capsuleBorder(theme).cgColor
        layer?.borderWidth = 1
        layer?.shadowColor = NSColor.black.cgColor
        layer?.shadowOpacity = theme.mode == .dark ? 0 : 0.06
        layer?.shadowRadius = 2
        layer?.shadowOffset = CGSize(width: 0, height: -1)
        needsLayout = true
    }

    #if FM_SELFTESTS
    var debugMenuButton: HelmButton { menuButton }
    /// The divider frames that show, in this view's coordinates.
    var debugDividerFrames: [CGRect] { dividers.filter { !$0.isHidden }.map(\.frame) }
    /// The segments in the capsule right now, in order.
    var debugShownSegments: [NSView] { stack.arrangedSubviews.filter { !$0.isHidden } }
    #endif
}

/// The group's row of segments, which says when it has laid them out.
final class HelmSegmentStack: NSStackView {
    var onLayout: (() -> Void)?

    override func layout() {
        super.layout()
        onLayout?()
    }
}

/// A menu row that runs its segment's own action, the way a click on the
/// segment does.
final class HelmSegmentMenuItem: NSMenuItem {
    private weak var button: HelmButton?

    init(title: String, button: HelmButton) {
        self.button = button
        super.init(title: title, action: #selector(fire), keyEquivalent: "")
        target = self
    }

    required init(coder: NSCoder) { fatalError("init(coder:) is not used") }

    /// The segment's own target and action, called directly: the segment is
    /// out of the window while the group shows its menu form, and a page's
    /// buttons always name their target.
    @objc private func fire() {
        guard let button, button.isEnabled, let action = button.action else { return }
        if let target = button.target as? NSObject {
            target.perform(action, with: button)
        } else {
            _ = button.sendAction(action, to: nil)
        }
    }
}
