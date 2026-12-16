// Grand Line - native macOS app.
//
// One row of the Whiteboard's board list: a picture of the board, its name,
// and when it was last edited. Split out of `WhiteboardBoardSidebar.swift`
// (GL-36) when the row grew its thumbnail and its ⋯ menu.
//
// Click opens the board. The ⋯ button that shows on hover, and a right-click,
// open the same menu: Rename, Pin to top (Unpin on a pinned board), Duplicate
// and Delete. VoiceOver reaches the same four as the row's custom actions,
// because an activatable `HoverHighlightView` hides its children.
//
// The ⋯ button sits inside a row that has its own click recognizer, which is
// gotcha (20)'s shape. `HoverHighlightView.addGestureRecognizer` applies
// `HelmGestureArbitration`, so the button's click reaches the button, and
// `WhiteboardViewSelfTest` proves it with a real posted event.
//
// A dumb view: every action goes back through a closure.

import AppKit

/// Shows a board menu under a view. A seam, because `NSMenu.popUp` runs its
/// own tracking loop and a suite cannot get past it.
@MainActor
enum WhiteboardBoardMenus {
    static func present(_ menu: NSMenu, below view: NSView) {
        #if FM_SELFTESTS
        if let presenterForTests {
            presenterForTests(menu, view)
            return
        }
        #endif
        let y = view.isFlipped ? view.bounds.maxY + HelmMetrics.s1 : -HelmMetrics.s1
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: y), in: view)
    }

    #if FM_SELFTESTS
    /// Stands in for the menu's tracking loop. Receives the real menu and the
    /// view it was asked to show under.
    static var presenterForTests: ((NSMenu, NSView) -> Void)?
    #endif
}

/// A board's picture, drawn aspect-fit on the board's own background colour
/// so a wide or tall diagram is shown whole rather than cropped.
final class WhiteboardBoardThumbnailView: NSView {

    static let size = NSSize(width: 50, height: 34)

    /// A loaded picture and the colour of its corner, which is the board's
    /// background in that theme.
    struct Picture {
        let image: NSImage
        let background: NSColor
    }

    private let imageLayer = CALayer()
    private let placeholder = NSImageView()
    private(set) var picture: Picture?

    init() {
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        wantsLayer = true
        layer?.cornerRadius = HelmMetrics.s1 + HelmMetrics.s0
        layer?.masksToBounds = true
        layer?.borderWidth = 1
        imageLayer.contentsGravity = .resizeAspect
        layer?.addSublayer(imageLayer)
        placeholder.image = HelmSymbol.image("scribble.variable", pointSize: 13, weight: .medium)
        placeholder.imageScaling = .scaleProportionallyDown
        placeholder.translatesAutoresizingMaskIntoConstraints = false
        addSubview(placeholder)
        NSLayoutConstraint.activate([
            widthAnchor.constraint(equalToConstant: Self.size.width),
            heightAnchor.constraint(equalToConstant: Self.size.height),
            placeholder.centerXAnchor.constraint(equalTo: centerXAnchor),
            placeholder.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
        setAccessibilityElement(false)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) not supported") }

    override func layout() {
        super.layout()
        imageLayer.frame = bounds.insetBy(dx: 1, dy: 1)
    }

    func set(_ picture: Picture?, theme: HelmTheme) {
        self.picture = picture
        imageLayer.contents = picture?.image
        imageLayer.contentsScale = window?.backingScaleFactor ?? 2
        placeholder.isHidden = picture != nil
        layer?.backgroundColor = (picture?.background ?? HelmField.fill(theme)).cgColor
        layer?.borderColor = HelmTheme.nsColor(theme.chromeLineHex).cgColor
        placeholder.contentTintColor = HelmTheme.mutedInk(theme)
    }

    /// Reads a thumbnail file. `nil` when there is none or it is not an image.
    static func load(_ url: URL) -> Picture? {
        guard FileManager.default.fileExists(atPath: url.path),
              let image = NSImage(contentsOf: url),
              let rep = image.representations.first as? NSBitmapImageRep ?? image.tiffRepresentation
                .flatMap(NSBitmapImageRep.init(data:)),
              rep.pixelsWide > 0, rep.pixelsHigh > 0 else { return nil }
        let corner = rep.colorAt(x: 0, y: 0) ?? .white
        return Picture(image: image, background: corner)
    }
}

/// One board in the list.
final class WhiteboardBoardRow: HoverHighlightView, NSTextFieldDelegate {
    let board: WhiteboardBoard

    var onOpen: (() -> Void)?
    var onRename: ((String) -> Void)?
    var onDelete: (() -> Void)?
    var onPin: ((Bool) -> Void)?
    var onDuplicate: (() -> Void)?

    static let height: CGFloat = 48
    static let menuButtonSide: CGFloat = 24

    private let thumbnail = WhiteboardBoardThumbnailView()
    private let nameLabel = NSTextField(labelWithString: "")
    private let detailLabel = NSTextField(labelWithString: "")
    private lazy var menuButton: HelmButton = {
        let button = HelmButton(symbol: "ellipsis", variant: .secondary, size: .small,
                                target: self, action: #selector(menuButtonClicked))
        button.toolTip = "Rename, pin, duplicate or delete this board"
        button.setAccessibilityLabel("Board actions")
        return button
    }()
    private var clickRecognizer: NSClickGestureRecognizer?
    private var textBeforeEdge: NSLayoutConstraint!
    private var textBeforeMenu: NSLayoutConstraint!
    private var isOpen = false
    private var menuIsOpen = false
    private(set) var isRenaming = false
    private var palette: HelmPageSidebar.RowPalette?
    private var theme: HelmTheme = ThemeManager.shared.theme

    init(board: WhiteboardBoard, now: Date = Date()) {
        self.board = board
        super.init(frame: .zero)
        build(now: now)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) not supported") }

    private func build(now: Date) {
        translatesAutoresizingMaskIntoConstraints = false
        cornerRadius = HelmMetrics.rControl
        let inset = HelmMetrics.s2 - 2

        nameLabel.stringValue = board.name
        nameLabel.font = HelmType.caption()
        nameLabel.lineBreakMode = .byTruncatingTail
        nameLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        nameLabel.delegate = self
        detailLabel.stringValue = Self.detail(for: board, now: now)
        detailLabel.font = HelmType.captionSmall()
        detailLabel.lineBreakMode = .byTruncatingTail
        detailLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        toolTip = board.name

        // Gotcha (5): the picture and the button keep their size; only the
        // text gives way.
        thumbnail.setContentHuggingPriority(.required, for: .horizontal)
        thumbnail.setContentCompressionResistancePriority(.required, for: .horizontal)
        menuButton.translatesAutoresizingMaskIntoConstraints = false
        menuButton.isHidden = true
        let insets = menuButton.alignmentRectInsets

        for view in [thumbnail, nameLabel, detailLabel, menuButton] as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        // The two lines share one text column, whose trailing edge moves in
        // past the ⋯ button while it shows, so neither line runs under it.
        let text = NSLayoutGuide()
        addLayoutGuide(text)
        textBeforeEdge = text.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -inset)
        textBeforeMenu = text.trailingAnchor.constraint(equalTo: menuButton.leadingAnchor, constant: -HelmMetrics.s1)
        NSLayoutConstraint.activate([
            heightAnchor.constraint(equalToConstant: Self.height),
            thumbnail.leadingAnchor.constraint(equalTo: leadingAnchor, constant: inset),
            thumbnail.centerYAnchor.constraint(equalTo: centerYAnchor),
            text.leadingAnchor.constraint(equalTo: thumbnail.trailingAnchor, constant: HelmMetrics.s2 + 1),
            textBeforeEdge,
            nameLabel.leadingAnchor.constraint(equalTo: text.leadingAnchor),
            nameLabel.trailingAnchor.constraint(lessThanOrEqualTo: text.trailingAnchor),
            nameLabel.bottomAnchor.constraint(equalTo: centerYAnchor, constant: 1),
            detailLabel.leadingAnchor.constraint(equalTo: text.leadingAnchor),
            detailLabel.trailingAnchor.constraint(lessThanOrEqualTo: text.trailingAnchor),
            detailLabel.topAnchor.constraint(equalTo: nameLabel.bottomAnchor, constant: 1),
            // `HelmPageToolbar.iconButton`'s measured rule: size the frame,
            // not the alignment rect, so the bordered square is 24pt.
            menuButton.widthAnchor.constraint(equalToConstant: Self.menuButtonSide - insets.left - insets.right),
            menuButton.heightAnchor.constraint(equalToConstant: Self.menuButtonSide - insets.top - insets.bottom),
            menuButton.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -inset),
            menuButton.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])

        let click = NSClickGestureRecognizer(target: self, action: #selector(rowClicked))
        addGestureRecognizer(click)
        clickRecognizer = click
        onHoverChange = { [weak self] _ in self?.refreshMenuButton() }
        accessibilityRoleOverride = .button
        accessibilityLabelOverride = "\(board.name), \(WhiteboardBoardList.editedText(board.updated, now: now)), "
            + CountWords.counted(board.elementCount, "element")
    }

    /// "3:04 PM · 12 elements". The time reads under its group's title, so it
    /// is the clock time today and the weekday within the week.
    static func detail(for board: WhiteboardBoard, now: Date = Date()) -> String {
        "\(WhiteboardBoardList.timeText(board.updated, now: now)) \u{00B7} \(CountWords.counted(board.elementCount, "element"))"
    }

    @objc private func rowClicked() {
        guard !isRenaming else { return }
        onOpen?()
    }

    func setThumbnail(_ picture: WhiteboardBoardThumbnailView.Picture?) {
        thumbnail.set(picture, theme: theme)
    }

    func apply(palette: HelmPageSidebar.RowPalette, isOpen: Bool, theme: HelmTheme) {
        self.palette = palette
        self.isOpen = isOpen
        self.theme = theme
        if !isRenaming {
            nameLabel.textColor = isOpen ? palette.selectedInk : palette.ink
            nameLabel.font = isOpen
                ? .systemFont(ofSize: HelmType.caption().pointSize, weight: .semibold)
                : HelmType.caption()
        }
        detailLabel.textColor = Self.detailInk(palette: palette, isOpen: isOpen)
        thumbnail.set(thumbnail.picture, theme: theme)
        // Both colours, never `layer.backgroundColor` directly - the
        // `HoverHighlightView` rule `HelmPageSidebar.applyTheme` follows.
        normalColor = isOpen ? palette.selectedFill : .clear
        hoverColor = isOpen ? palette.selectedFill : palette.hoverFill
        accessibilityValueOverride = isOpen ? "open on the canvas" : nil
    }

    /// The detail line's ink. On the open row it sits on the accent wash,
    /// where the plain muted ink measured 4.03:1 (Daylight) and 3.49:1 (Dusk),
    /// so it is moved towards the theme's own ink until it clears 4.5:1.
    static func detailInk(palette: HelmPageSidebar.RowPalette, isOpen: Bool) -> NSColor {
        guard isOpen else { return palette.muted }
        return HelmContrast.legibleOn(fill: palette.selectedFill, preferring: palette.muted)
    }

    private func refreshMenuButton() {
        let show = (isHovering || menuIsOpen) && !isRenaming
        guard menuButton.isHidden == show else { return }
        menuButton.isHidden = !show
        textBeforeEdge.isActive = !show
        textBeforeMenu.isActive = show
    }

    // MARK: Menu

    func boardMenu() -> NSMenu {
        let menu = NSMenu()
        let items: [(String, String, Selector)] = [
            ("Rename", "pencil", #selector(renameFromMenu)),
            (board.pinned ? "Unpin" : "Pin to top", board.pinned ? "pin.slash" : "pin", #selector(pinFromMenu)),
            ("Duplicate", "plus.square.on.square", #selector(duplicateFromMenu)),
        ]
        for (title, symbol, action) in items {
            let item = NSMenuItem(title: title, action: action, keyEquivalent: "").withSymbol(symbol)
            item.target = self
            menu.addItem(item)
        }
        menu.addItem(.separator())
        let delete = NSMenuItem(title: "Delete\u{2026}", action: #selector(deleteFromMenu), keyEquivalent: "")
            .withSymbol("trash")
        delete.target = self
        menu.addItem(delete)
        return menu
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        isRenaming ? nil : boardMenu()
    }

    @objc private func menuButtonClicked() {
        menuIsOpen = true
        refreshMenuButton()
        WhiteboardBoardMenus.present(boardMenu(), below: menuButton)
        menuIsOpen = false
        refreshMenuButton()
    }

    @objc private func renameFromMenu() { beginRename() }
    @objc private func pinFromMenu() { onPin?(!board.pinned) }
    @objc private func duplicateFromMenu() { onDuplicate?() }
    @objc private func deleteFromMenu() { onDelete?() }

    override func accessibilityCustomActions() -> [NSAccessibilityCustomAction]? {
        [
            NSAccessibilityCustomAction(name: "Rename") { [weak self] in self?.beginRename(); return true },
            NSAccessibilityCustomAction(name: board.pinned ? "Unpin" : "Pin to top") { [weak self] in
                guard let self else { return false }
                self.onPin?(!self.board.pinned)
                return true
            },
            NSAccessibilityCustomAction(name: "Duplicate") { [weak self] in self?.onDuplicate?(); return true },
            NSAccessibilityCustomAction(name: "Delete") { [weak self] in self?.onDelete?(); return true },
        ]
    }

    // MARK: Inline rename

    /// The name becomes an editable field in place, `TabChipView`'s way:
    /// `selectText(nil)` alone opens the session (gotcha (1)), and the
    /// delegate commits on Return *and* on focus loss (gotcha (19)).
    func beginRename() {
        guard !isRenaming else { return }
        isRenaming = true
        clickRecognizer?.isEnabled = false
        refreshMenuButton()
        // A themed well rather than a stock bezel (the contrast suite's
        // stock-bezel guard), with the field editor's own focus ring.
        nameLabel.isEditable = true
        nameLabel.isSelectable = true
        nameLabel.focusRingType = .exterior
        nameLabel.drawsBackground = true
        nameLabel.backgroundColor = HelmField.fill(theme)
        nameLabel.textColor = HelmTheme.nsColor(theme.chromeInkHex)
        nameLabel.selectText(nil)
    }

    private func endRename(commit: Bool) {
        guard isRenaming else { return }
        isRenaming = false
        let typed = nameLabel.stringValue
        nameLabel.isEditable = false
        nameLabel.isSelectable = false
        nameLabel.drawsBackground = false
        clickRecognizer?.isEnabled = true
        if commit, !typed.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, typed != board.name {
            onRename?(typed)
        } else {
            nameLabel.stringValue = board.name
        }
        if let palette { apply(palette: palette, isOpen: isOpen, theme: theme) }
        refreshMenuButton()
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        if selector == #selector(NSResponder.cancelOperation(_:)) {
            endRename(commit: false)
            window?.makeFirstResponder(nil)
            return true
        }
        return false
    }

    func controlTextDidEndEditing(_ obj: Notification) {
        endRename(commit: true)
    }

    #if FM_SELFTESTS
    var debugIsOpen: Bool { isOpen }
    var debugDetailText: String { detailLabel.stringValue }
    var debugDetailColor: NSColor? { detailLabel.textColor }
    var debugNameField: NSTextField { nameLabel }
    var debugMenuButton: HelmButton { menuButton }
    var debugThumbnail: WhiteboardBoardThumbnailView { thumbnail }
    /// A click through the row's own recognizer target, the way a click lands.
    func debugClick() { rowClicked() }
    func debugCommitRename(_ name: String) {
        beginRename()
        nameLabel.stringValue = name
        endRename(commit: true)
    }
    #endif
}
