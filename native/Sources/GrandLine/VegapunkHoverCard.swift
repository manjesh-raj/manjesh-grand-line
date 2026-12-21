// Grand Line - native macOS app.
//
// Vegapunk, Phase 2: the card a ship shows while the pointer rests on it, or
// once it is clicked and pinned (the study's hover card): the crewmate's
// small popover. It shows the task's id and a state pill, then the task's own
// words, its project, what it last said, where it is on its route, its model
// and its effort. Its one button is "Open the call", on the card of a ship
// whose call is waiting, which opens that call's card over the island (the
// captain's full-page rework). Answering stays that card's job.
//
// It sits beside its ship, over the sea's own layers, so the sea positions
// it by frame (`VegapunkSceneView.layout`) and asks it how tall it is for a
// width (`height(forWidth:)`). Its contents are laid out by frame too,
// against that same width, so a wrapping label's width never comes from its
// own resolved size (gotcha (22)). In a sea too narrow for a card beside a
// ship, it docks along the sea's foot at the sea's width and leaves the
// route out, as the study's narrow layout does (`docks(inSea:)`).

import AppKit

final class VegapunkHoverCard: NSView {

    /// The card's width: the study's `min(238px, 46%)` of the sea.
    static let maximumWidth: CGFloat = 238
    static let widthShare: CGFloat = 0.46
    /// From the sea's top and right edges.
    static let inset: CGFloat = 10
    static let padding = NSEdgeInsets(top: 10, left: 12, bottom: 10, right: 12)
    static let labelColumn: CGFloat = 64

    /// Narrower than this at the corner, a card's rows wrap a word a line.
    static let minimumWidth: CGFloat = 200
    /// The task id's lines beside the pill.
    static let idLines = 2

    static func width(forSea width: CGFloat) -> CGFloat {
        floor(min(maximumWidth, width * widthShare))
    }

    /// Whether the card docks along the sea's foot instead of its corner.
    static func docks(inSea width: CGFloat) -> Bool {
        Self.width(forSea: width) < minimumWidth
    }

    /// Docked, the card spans the sea and leaves the route out.
    var docked = false {
        didSet {
            guard docked != oldValue else { return }
            route.isHidden = docked || shown?.progress == nil
            needsLayout = true
        }
    }

    enum Row: String, CaseIterable {
        case task = "Task", project = "Project", now = "Now", progress = "Progress", model = "Model"
        case effort = "Effort"
    }

    /// "Open the call" was pressed.
    var onOpenCall: (() -> Void)?
    static let openCallTitle = "Open the call"

    private(set) var shown: VegapunkShip.Card?
    private let idLabel = NSTextField(wrappingLabelWithString: "")
    private(set) lazy var openCallButton = HelmButton(title: Self.openCallTitle, variant: .primary, size: .small,
                                                      target: self, action: #selector(openCallTapped))
    let pill = HelmStatusPill(style: .pill)
    private var labels: [Row: NSTextField] = [:]
    private var values: [Row: NSTextField] = [:]
    let route = VegapunkRouteView()
    let sails = VegapunkSailsView()
    private var theme: HelmTheme = ThemeManager.shared.theme

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        idLabel.font = HelmType.code()
        idLabel.maximumNumberOfLines = Self.idLines
        addSubview(idLabel)
        // The pill lays out its own word, and this card places it by frame.
        pill.translatesAutoresizingMaskIntoConstraints = true
        addSubview(pill)
        for row in Row.allCases {
            let label = NSTextField(labelWithString: row.rawValue)
            label.font = HelmType.caption()
            let value = NSTextField(wrappingLabelWithString: "")
            value.font = row == .effort ? NSFont.systemFont(ofSize: HelmType.scaled(12), weight: .semibold)
                                        : HelmType.caption()
            value.maximumNumberOfLines = row == .now ? 4 : 2
            value.lineBreakMode = .byWordWrapping
            labels[row] = label
            values[row] = value
            addSubview(label)
            addSubview(value)
        }
        addSubview(route)
        addSubview(sails)
        // Placed by frame, as the pill is.
        openCallButton.translatesAutoresizingMaskIntoConstraints = true
        openCallButton.isHidden = true
        addSubview(openCallButton)
        isHidden = true
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        applyTheme(theme)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) not supported") }

    override var isFlipped: Bool { true }

    /// A click on the card stays on the card: it does not reach the sea,
    /// where an empty click lets a pinned ship go.
    override func mouseDown(with event: NSEvent) {}

    // MARK: Content

    /// Shows `card`, with "Open the call" where `call` says the ship's call
    /// is waiting.
    func show(_ card: VegapunkShip.Card, call: Bool = false) {
        shown = card
        openCallButton.isHidden = !call
        openCallButton.setAccessibilityLabel("Open the call for \(card.taskID)")
        idLabel.stringValue = card.taskID
        pill.configure(text: card.state, tint: VegapunkQueueView.leadTint(card.stateTone) ?? .neutral, theme: theme)
        values[.task]?.stringValue = card.task
        values[.project]?.stringValue = card.project
        values[.now]?.stringValue = card.now
        values[.progress]?.stringValue = card.progress?.words ?? "Not known"
        values[.model]?.stringValue = card.model
        values[.effort]?.stringValue = card.effort.words
        route.route = card.progress
        route.isHidden = docked || card.progress == nil
        sails.lit = card.effort.sailCount
        setAccessibilityLabel("\(card.taskID), \(card.state). "
            + Row.allCases.map { "\($0.rawValue): \(values[$0]?.stringValue ?? "")" }.joined(separator: ". "))
        isHidden = false
        needsLayout = true
    }

    func clear() {
        shown = nil
        isHidden = true
    }

    @objc private func openCallTapped() {
        onOpenCall?()
    }

    func applyTheme(_ theme: HelmTheme) {
        self.theme = theme
        // The study's card is rounded 12 in every theme: it is a small
        // panel over the sea, not one of the page's own cards.
        HelmCard.applyCardSurface(to: self, theme: theme, daylightRadius: HelmMetrics.rPanel)
        shadow = HelmCard.elevation(for: theme, level: .raised)
        let ink = HelmTheme.nsColor(theme.chromeInkHex)
        let muted = HelmTheme.mutedInk(theme)
        idLabel.textColor = muted
        for row in Row.allCases {
            labels[row]?.textColor = muted
            values[row]?.textColor = ink
        }
        pill.applyTheme(theme)
        route.theme = theme
        sails.theme = theme
    }

    // MARK: Layout

    /// How tall the card is at `width`.
    func height(forWidth width: CGFloat) -> CGFloat {
        arrange(width: width, apply: false)
    }

    override func layout() {
        super.layout()
        _ = arrange(width: bounds.width, apply: true)
    }

    /// The card's rows, top to bottom, at `width`: the id beside the pill,
    /// then a label column and a value column, the route across the card's
    /// whole width under Progress (as the study draws it), and the sails
    /// before the effort's word.
    @discardableResult
    private func arrange(width: CGFloat, apply: Bool) -> CGFloat {
        let pad = Self.padding
        let inner = max(0, width - pad.left - pad.right)
        let gap = HelmMetrics.s2
        var y = pad.top
        let pillSize = pill.fittingSize
        let idWidth = max(0, inner - pillSize.width - gap)
        breakID(width: idWidth)
        let idHeight = Self.height(of: idLabel, width: idWidth)
        if apply {
            idLabel.frame = CGRect(x: pad.left, y: y, width: idWidth, height: idHeight)
            pill.frame = CGRect(x: width - pad.right - pillSize.width, y: y, width: pillSize.width,
                                height: pillSize.height)
        }
        y += max(idHeight, pillSize.height) + gap
        let valueX = pad.left + Self.labelColumn
        for row in Row.allCases {
            guard let label = labels[row], let value = values[row] else { continue }
            let labelHeight = Self.height(of: label, width: Self.labelColumn - HelmMetrics.s1)
            var valueLeft = valueX
            if row == .effort {
                let glyphs = sails.preferredSize
                if apply {
                    sails.frame = CGRect(x: valueX, y: y + max(0, (labelHeight - glyphs.height) / 2),
                                         width: glyphs.width, height: glyphs.height)
                }
                valueLeft += glyphs.width + HelmMetrics.s1 + 2
            }
            let valueHeight = Self.height(of: value, width: max(0, pad.left + inner - valueLeft))
            if apply {
                label.frame = CGRect(x: pad.left, y: y, width: Self.labelColumn - HelmMetrics.s1, height: labelHeight)
                value.frame = CGRect(x: valueLeft, y: y, width: max(0, pad.left + inner - valueLeft),
                                     height: valueHeight)
            }
            y += max(labelHeight, valueHeight)
            if row == .progress, !route.isHidden {
                y += HelmMetrics.s2
                let routeHeight = route.preferredHeight
                if apply { route.frame = CGRect(x: pad.left, y: y, width: inner, height: routeHeight) }
                y += routeHeight + HelmMetrics.s1
            }
            y += row == Row.allCases.last ? 0 : HelmMetrics.s1
        }
        if !openCallButton.isHidden {
            y += HelmMetrics.s3
            let size = openCallButton.fittingSize
            if apply {
                openCallButton.frame = CGRect(x: width - pad.right - size.width, y: y, width: size.width,
                                              height: size.height)
            }
            y += size.height
        }
        return ceil(y + pad.bottom)
    }

    /// The task id breaks after a hyphen where its lines hold it that way
    /// ("grandline-vegapunk-" over "phase0"), and anywhere otherwise, so it
    /// is never cut short and leaves no lone character on a line of its own
    /// that a hyphen could have taken.
    private func breakID(width: CGFloat) {
        idLabel.lineBreakMode = .byWordWrapping
        idLabel.maximumNumberOfLines = 0
        let whole = Self.height(of: idLabel, width: width)
        idLabel.maximumNumberOfLines = Self.idLines
        if whole > Self.height(of: idLabel, width: width) + 0.5 { idLabel.lineBreakMode = .byCharWrapping }
    }

    /// A label's height at `width`, as its cell draws it.
    private static func height(of field: NSTextField, width: CGFloat) -> CGFloat {
        field.preferredMaxLayoutWidth = width
        guard let cell = field.cell else { return 0 }
        return ceil(cell.cellSize(forBounds: NSRect(x: 0, y: 0, width: width, height: .greatestFiniteMagnitude)).height)
    }

    #if FM_SELFTESTS
    func debugValue(_ row: Row) -> String? { isHidden ? nil : values[row]?.stringValue }
    var debugTaskID: String? { isHidden ? nil : idLabel.stringValue }
    var debugFrames: [Row: (label: CGRect, value: CGRect)] {
        Dictionary(Row.allCases.compactMap { row in
            guard let label = labels[row], let value = values[row] else { return nil }
            return (row, (label.frame, value.frame))
        }, uniquingKeysWith: { first, _ in first })
    }
    var debugIDFrame: CGRect { idLabel.frame }
    var debugOpenCallShown: Bool { !isHidden && !openCallButton.isHidden }
    var debugIDBreak: NSLineBreakMode { idLabel.lineBreakMode }
    /// Whether the whole id is drawn: its every line fits the label's frame.
    var debugIDIsWhole: Bool {
        let lines = idLabel.maximumNumberOfLines
        idLabel.maximumNumberOfLines = 0
        defer { idLabel.maximumNumberOfLines = lines }
        return Self.height(of: idLabel, width: idLabel.frame.width) <= idLabel.frame.height + 0.5
    }
    #endif
}

/// The card's route: four stops in four equal columns, as the study draws
/// it. A stop passed is filled and joined to the next by a solid line, the
/// stop the task is at is lit with a ring, and the rest are hollow and
/// joined by dotted lines. Each stop's word is centred under it.
final class VegapunkRouteView: NSView {

    static let dot: CGFloat = 8
    static let labelGap: CGFloat = 4
    /// The line between two stops stops this far short of each dot's centre.
    static let lineInset: CGFloat = 6
    /// The least room between two stops' words.
    static let wordGap: CGFloat = 4

    var route: VegapunkRoute? { didSet { needsDisplay = true } }
    var theme: HelmTheme = ThemeManager.shared.theme { didSet { needsDisplay = true } }

    override var isFlipped: Bool { true }

    private var font: NSFont { HelmType.captionSmall() }
    private var nowFont: NSFont { NSFont.systemFont(ofSize: font.pointSize, weight: .bold) }

    var preferredHeight: CGFloat {
        Self.dot + Self.labelGap + ceil(nowFont.ascender - nowFont.descender + nowFont.leading)
    }

    /// Each stop's dot centre at `width`: the middle of its own column.
    static func centres(width: CGFloat, count: Int) -> [CGFloat] {
        let column = width / CGFloat(max(count, 1))
        return (0..<count).map { column * (CGFloat($0) + 0.5) }
    }

    /// Where each word starts, given the words' widths: centred under its
    /// stop, kept inside `width` and apart from its neighbours. Nil for a
    /// word that cannot fit beside the others, which is then not drawn - the
    /// stop the task is at always keeps its word.
    static func wordOrigins(widths: [CGFloat], width: CGFloat, now: Int) -> [CGFloat?] {
        let centres = centres(width: width, count: widths.count)
        var xs: [CGFloat] = zip(centres, widths).map { wordOrigin(centre: $0, word: $1, width: width) }
        for i in xs.indices.dropFirst() { xs[i] = max(xs[i], xs[i - 1] + widths[i - 1] + wordGap) }
        for i in xs.indices.reversed() {
            let limit = i == xs.count - 1 ? width - widths[i] : xs[i + 1] - wordGap - widths[i]
            xs[i] = min(xs[i], limit)
        }
        if xs.first.map({ $0 >= 0 }) ?? true { return xs }
        // Too narrow for every word: only the stop the task is at speaks.
        return widths.indices.map { index in
            index == now ? wordOrigin(centre: centres[index], word: widths[index], width: width) : nil
        }
    }

    /// A word `word` wide, centred on `centre` and moved inside `0...width`.
    /// In typed steps, because nested `min`/`max` over literals in one
    /// closure grows expensive for Swift 6.1's type checker (CI's compiler).
    private static func wordOrigin(centre: CGFloat, word: CGFloat, width: CGFloat) -> CGFloat {
        let centred: CGFloat = centre - word / 2
        let last: CGFloat = max(0, width - word)
        return min(max(0, centred), last)
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let route else { return }
        let stops = VegapunkRoute.stops
        let centres = Self.centres(width: bounds.width, count: stops.count)
        let ink = HelmTheme.nsColor(theme.chromeInkHex)
        let muted = HelmTheme.mutedInk(theme)
        let good = HelmTheme.nsColor(HelmTint.good.hex(in: theme))
        let warn = HelmTheme.nsColor(HelmTint.warn.hex(in: theme))
        let mid = Self.dot / 2
        for index in centres.indices.dropLast() {
            let line = NSBezierPath()
            line.move(to: NSPoint(x: centres[index] + Self.lineInset, y: mid))
            line.line(to: NSPoint(x: centres[index + 1] - Self.lineInset, y: mid))
            line.lineWidth = 1.5
            if index < route.now {
                good.setStroke()
            } else {
                line.setLineDash([1.5, 2.5], count: 2, phase: 0)
                muted.setStroke()
            }
            line.stroke()
        }
        let words = stops.enumerated().map { index, name in
            NSAttributedString(string: name, attributes: [
                .font: index == route.now ? nowFont : font,
                .foregroundColor: index <= route.now ? ink : muted,
            ])
        }
        let origins = Self.wordOrigins(widths: words.map { ceil($0.size().width) }, width: bounds.width,
                                       now: route.now)
        for (index, centre) in centres.enumerated() {
            let rect = NSRect(x: centre - mid, y: 0, width: Self.dot, height: Self.dot)
            let dot = NSBezierPath(ovalIn: rect.insetBy(dx: 0.75, dy: 0.75))
            dot.lineWidth = 1.5
            if index < route.now {
                good.setFill()
                dot.fill()
            } else if index == route.now {
                warn.withAlphaComponent(0.28).setFill()
                NSBezierPath(ovalIn: rect.insetBy(dx: -3, dy: -3)).fill()
                VegapunkScenePalette.lampHot.setFill()
                dot.fill()
                warn.setStroke()
                dot.stroke()
            } else {
                HelmTheme.nsColor(theme.chromeBackgroundHex).setFill()
                dot.fill()
                muted.setStroke()
                dot.stroke()
            }
            if let x = origins[index] { words[index].draw(at: NSPoint(x: x, y: Self.dot + Self.labelGap)) }
        }
    }

    #if FM_SELFTESTS
    /// Each stop's word frame as drawn at the current width, nil where a
    /// word is left out.
    var debugWordFrames: [CGRect?] {
        guard let route else { return [] }
        let words = VegapunkRoute.stops.enumerated().map { index, name in
            NSAttributedString(string: name, attributes: [.font: index == route.now ? nowFont : font])
        }
        let widths = words.map { ceil($0.size().width) }
        return Self.wordOrigins(widths: widths, width: bounds.width, now: route.now).enumerated().map { index, x in
            x.map { CGRect(x: $0, y: Self.dot + Self.labelGap, width: widths[index], height: ceil(words[index].size().height)) }
        }
    }
    #endif
}

/// The card's effort: four small sails, as many lit as the ship carries.
final class VegapunkSailsView: NSView {

    static let glyph = CGSize(width: 9, height: 12)
    static let spacing: CGFloat = 2

    /// The lit sails, nil when the effort is not known (all four dashed).
    var lit: Int? { didSet { needsDisplay = true } }
    var theme: HelmTheme = ThemeManager.shared.theme { didSet { needsDisplay = true } }

    var preferredSize: CGSize {
        CGSize(width: Self.glyph.width * 4 + Self.spacing * 3, height: Self.glyph.height)
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        let ink = HelmTheme.nsColor(theme.chromeInkHex)
        let muted = HelmTheme.mutedInk(theme)
        for index in 0..<4 {
            let rect = CGRect(x: CGFloat(index) * (Self.glyph.width + Self.spacing), y: 0, width: Self.glyph.width,
                              height: Self.glyph.height)
            context.saveGState()
            context.addPath(VegapunkSceneArt.path(VegapunkSceneArt.sailGlyph, in: rect,
                                                  viewBox: VegapunkSceneArt.sailGlyphBox))
            if let lit, index < lit {
                context.setFillColor(ink.cgColor)
                context.fillPath()
            } else {
                context.setLineWidth(1)
                context.setLineJoin(.round)
                if lit == nil { context.setLineDash(phase: 0, lengths: [2, 1.5]) }
                context.setStrokeColor(muted.cgColor)
                context.strokePath()
            }
            context.restoreGState()
        }
    }
}
