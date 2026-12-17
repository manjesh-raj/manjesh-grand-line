// Grand Line - native macOS app.
//
// Vegapunk's figures: the desk's summary numbers, above the detail, where
// Phase 2's island scene will go (`VegapunkController.sceneSlot`).
//
// **One tile a figure, in as many columns as fit whole.** The figures were
// one `HelmKPIStrip` row, and its boxed tiles share the row's width equally
// whatever their words need. Measured in a 1100pt window, where the desk is
// 425pt wide: six tiles read "W...", "St..." and "La...". So each figure is
// its own one-item boxed strip, and the app's one wrapping grid
// (`HelmResponsiveGrid`) decides how many go in a row from the real width -
// one row on a wide desk, two on a narrow one, the last padded so every tile
// stays the same width.
//
// **The narrowest tile is measured, not guessed.** It is the widest caption
// or figure in the tile's own fonts, plus the card's insets, so a longer
// caption or a larger text scale wraps sooner rather than truncating.
//
// **A re-flow waits for the next main-queue turn.** A width change arrives in
// a layout pass, and rebuilding the rows then would change the constraints
// that pass is solving. Home's grid re-flows the same way. A figure that
// changes while the columns hold is updated in place, so a refresh never
// rebuilds the rows.

import AppKit

final class VegapunkFiguresView: NSView {

    /// The gap between tiles, across and down: the boxed strip's own.
    static let spacing = HelmMetrics.s4

    private let rowsStack = NSStackView()
    private var items: [HelmKPIStrip.Item] = []
    private var tiles: [HelmKPIStrip] = []
    private var theme = ThemeManager.shared.theme
    private var minimumTileWidth: CGFloat = 0
    private var builtColumns = 0
    private var reflowPending = false

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        rowsStack.orientation = .vertical
        rowsStack.alignment = .leading
        rowsStack.spacing = Self.spacing
        rowsStack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(rowsStack)
        NSLayoutConstraint.activate([
            rowsStack.leadingAnchor.constraint(equalTo: leadingAnchor),
            rowsStack.trailingAnchor.constraint(equalTo: trailingAnchor),
            rowsStack.topAnchor.constraint(equalTo: topAnchor),
            rowsStack.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
    }

    convenience init() { self.init(frame: .zero) }

    required init?(coder: NSCoder) { fatalError("init(coder:) not supported") }

    func configure(_ newItems: [HelmKPIStrip.Item], theme: HelmTheme) {
        self.theme = theme
        let sameTiles = newItems.map(\.caption) == items.map(\.caption)
        items = newItems
        minimumTileWidth = Self.minimumTileWidth(for: newItems)
        if sameTiles, !tiles.isEmpty, columns(for: bounds.width) == builtColumns {
            for (tile, item) in zip(tiles, newItems) { tile.configure([item], theme: theme) }
        } else {
            rebuild()
        }
    }

    override func layout() {
        super.layout()
        guard !items.isEmpty, bounds.width > 0, !reflowPending,
              columns(for: bounds.width) != builtColumns else { return }
        reflowPending = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.reflowPending = false
            if self.columns(for: self.bounds.width) != self.builtColumns { self.rebuild() }
        }
    }

    /// The narrowest tile that shows its caption and figure whole: the
    /// widest of them in `BoxedCell`'s own fonts, plus the card's insets.
    static func minimumTileWidth(for items: [HelmKPIStrip.Item]) -> CGFloat {
        let caption = NSTextField(labelWithString: "")
        caption.font = .systemFont(ofSize: HelmType.scaled(HelmKPIStrip.boxedCaptionSize), weight: .medium)
        let value = NSTextField(labelWithString: "")
        value.font = HelmType.metric(HelmKPIStrip.boxedMetricSize)
        var widest: CGFloat = 0
        for item in items {
            caption.stringValue = item.caption
            value.stringValue = item.reading.text { $0 }
            widest = max(widest, caption.fittingSize.width, value.fittingSize.width)
        }
        return ceil(widest) + HelmCard.contentInsets.left + HelmCard.contentInsets.right
    }

    private func columns(for width: CGFloat) -> Int {
        HelmResponsiveGrid.columns(containerWidth: width, minItemWidth: minimumTileWidth, spacing: Self.spacing)
    }

    private func rebuild() {
        for row in rowsStack.arrangedSubviews {
            rowsStack.removeArrangedSubview(row)
            row.removeFromSuperview()
        }
        tiles = []
        builtColumns = columns(for: bounds.width)
        let rows = HelmResponsiveGrid.rows(items, containerWidth: bounds.width, minItemWidth: minimumTileWidth,
                                           spacing: Self.spacing) { item, _ in
            let tile = HelmKPIStrip(density: .boxed)
            tile.configure([item], theme: theme)
            tiles.append(tile)
            return tile
        }
        for row in rows {
            rowsStack.addArrangedSubview(row)
            row.widthAnchor.constraint(equalTo: rowsStack.widthAnchor).isActive = true
        }
    }

    #if FM_SELFTESTS
    /// How many tiles each row holds, spacers left out.
    var debugTilesPerRow: [Int] {
        rowsStack.arrangedSubviews.map { row in
            (row as? NSStackView)?.arrangedSubviews.filter { $0 is HelmKPIStrip }.count ?? 0
        }
    }
    var debugTiles: [HelmKPIStrip] { tiles }
    var debugMinimumTileWidth: CGFloat { minimumTileWidth }
    #endif
}
