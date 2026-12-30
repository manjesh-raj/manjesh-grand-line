// Grand Line - native macOS app.
//
// Vegapunk, Phase 2: the sea's pictures - the Egghead dome on its island, the
// four ship classes, the outline ship, the marks and the waves - and the
// colours they are painted in.
//
// **Why a separate file.** These are pictures, as the lock screen's are
// (`LockSceneArt.swift`). Every shape is the study's own SVG path, ported line
// for line (`data/grandline-vegapunk-study/site/islands.html`), and
// `SVGPath` turns each one into a `CGPath`. The scene's motion and hit testing
// live in `VegapunkSceneView`; this file only says what things look like.
//
// **The colours.** The sea follows the theme, as the lock screen's sky and sea
// do: its three gradient stops are the blue domain hue blended toward the
// theme's ink by day and into the theme's ground by night, so a palette that
// moves its blue moves the sea with it. The island and the ships keep the
// picture's own paint in two registers, the study's Daylight and Dusk values,
// as the Going Merry keeps its wood and sail. The lamps are shared by both
// registers, because a lamp's colour is a state and has to read the same way
// on either.
//
// **Coordinates.** The study's paths are drawn with y pointing down in their
// own view boxes. `path(_:in:viewBox:)` maps one into a rectangle of a layer
// whose y points up, so no layer here is geometry-flipped.

import AppKit

/// The sea's paint for one theme.
struct VegapunkScenePalette: Equatable {
    let isDark: Bool
    // The sea, from the theme.
    let seaA: NSColor
    let seaB: NSColor
    let seaC: NSColor
    let foam: NSColor
    /// The working lane's current band: the foam, fainter.
    let foamSoft: NSColor
    // The picture's own paint, by register.
    let seaInk: NSColor
    let rock: NSColor
    let rock2: NSColor
    let green: NSColor
    let dome: NSColor
    let dome2: NSColor
    let domeLine: NSColor
    let eye: NSColor
    let hull: NSColor
    let hull2: NSColor
    let sail: NSColor
    let sailLine: NSColor
    let smoke: NSColor
    let ear: NSColor
    let earArc: NSColor

    // The lamps, the same in both registers.
    static let lampHot = paint(0xFFB04A)
    static let lampCool = paint(0xC6E4FF)
    static let lampOK = paint(0x7BE3B2)
    static let lampBad = paint(0xFF8C8C)
    static let lampCall = paint(0xFFE08A)
    /// The rim of a lit shore light.
    static let callEdge = paint(0x8A6A14)
    /// A ship's name tag and a mark's disc: deep navy over the sea, which is
    /// blue in both registers, so the white words on them read the same way
    /// by day and by night.
    static let tag = paint(0x0E1430, 0.66)
    static let markDisc = paint(0x0E1430, 0.7)
    static let tagInk = NSColor.white

    /// The sea's paint for `theme`.
    static func forTheme(_ theme: HelmTheme) -> VegapunkScenePalette {
        let blue = HelmDomainHue.blue.pair(in: theme)
        let ground = HelmTheme.nsColor(theme.backgroundHex)
        let ink = HelmTheme.nsColor(theme.chromeInkHex)
        if theme.mode == .dark {
            let deep = toward(ground, paint(0x000000), 0.35)
            return VegapunkScenePalette(
                isDark: true,
                seaA: toward(ground, blue.h1, 0.44), seaB: toward(ground, blue.h1, 0.17),
                seaC: toward(deep, blue.h1, 0.08), foam: paint(0xC4D2FF, 0.4), foamSoft: paint(0xC4D2FF, 0.16),
                seaInk: paint(0xF1F0FB), rock: paint(0x5C6185), rock2: paint(0x3D4263), green: paint(0x44705F),
                dome: paint(0xD3D7EE), dome2: paint(0x8D94BF), domeLine: paint(0x4B527E), eye: paint(0xC6E4FF),
                hull: paint(0xA8835C), hull2: paint(0x6B5038), sail: paint(0xE9E8F8), sailLine: paint(0x6A6E90),
                smoke: paint(0xB7BDDB), ear: paint(0x8FF0E6), earArc: paint(0x8FF0E6))
        }
        return VegapunkScenePalette(
            isDark: false,
            seaA: toward(blue.h2, paint(0xFFFFFF), 0.06), seaB: toward(blue.h1, ink, 0.18),
            seaC: toward(blue.h1, ink, 0.46), foam: paint(0xFFFFFF, 0.66), foamSoft: paint(0xFFFFFF, 0.26),
            seaInk: paint(0xFFFFFF), rock: paint(0xE2CFA4), rock2: paint(0xBFA678), green: paint(0x8DBB90),
            dome: paint(0xFFFDF6), dome2: paint(0xD5DCF2), domeLine: paint(0x6F78A6), eye: paint(0x2B3F86),
            hull: paint(0x6E4827), hull2: paint(0x4A2E17), sail: paint(0xFFFDF6), sailLine: paint(0x9A8762),
            smoke: paint(0xFFFFFF), ear: paint(0x0F9C90), earArc: paint(0xE9FFFB))
    }

    /// A project's pennant: one of six of the seven domain hues (slate reads
    /// as "no colour"), picked by a stable hash of the project's name, and
    /// lifted toward white at night so a small flag still shows on a dark
    /// sea. The categorical set, as a set of ships is (`categoricalHex`).
    func pennant(for project: String?) -> NSColor {
        guard let project, !project.isEmpty else { return sail }
        let hues: [HelmDomainHue] = [.amber, .rose, .green, .teal, .violet, .blue]
        let hue = HelmTheme.nsColor(hues[ReadingListTags.stableIndex(of: project) % hues.count].categoricalHex)
        return isDark ? Self.toward(hue, Self.paint(0xFFFFFF), HelmDomainHue.fallbackLightenFraction) : hue
    }

    /// The lamp a look carries, nil for the outline ship.
    static func lamp(for look: VegapunkShip.Look) -> NSColor? {
        switch look {
        case .working: return lampHot
        case .needsYou: return lampCall
        case .blocked, .failed: return lampBad
        case .paused: return lampCool
        case .done: return lampOK
        case .unknown: return nil
        }
    }

    /// `a` moved toward `b` by `t`, in straight sRGB (`HelmContrast.mix`, as
    /// the lock screen's scene blends).
    static func toward(_ a: NSColor, _ b: NSColor, _ t: CGFloat) -> NSColor {
        let mixed = HelmContrast.color(HelmContrast.mix(HelmContrast.components(b), HelmContrast.components(a),
                                                        Double(t)))
        return mixed.withAlphaComponent(a.alphaComponent)
    }

    /// `#rrggbb` (and an optional alpha) to an sRGB colour: the picture's
    /// own paint.
    private static func paint(_ hex: UInt32, _ alpha: CGFloat = 1) -> NSColor {
        NSColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
                blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
    }
}

enum VegapunkSceneArt {

    // MARK: Mapping a drawing into a layer

    /// `d`, drawn in a `viewBox` whose y points down, mapped into `rect` of a
    /// layer whose y points up.
    static func path(_ d: String, in rect: CGRect, viewBox: CGSize) -> CGPath {
        var transform = mapping(rect, viewBox: viewBox)
        return SVGPath.cgPath(d).copy(using: &transform) ?? CGMutablePath()
    }

    /// The transform `path(_:in:viewBox:)` applies.
    static func mapping(_ rect: CGRect, viewBox: CGSize) -> CGAffineTransform {
        let sx = rect.width / viewBox.width
        let sy = rect.height / viewBox.height
        return CGAffineTransform(a: sx, b: 0, c: 0, d: -sy, tx: rect.minX, ty: rect.maxY)
    }

    /// A point of the drawing, mapped the same way.
    static func point(_ x: CGFloat, _ y: CGFloat, in rect: CGRect, viewBox: CGSize) -> CGPoint {
        CGPoint(x: x, y: y).applying(mapping(rect, viewBox: viewBox))
    }

    // MARK: The island

    /// The island's drawing space.
    static let islandBox = CGSize(width: 260, height: 222)

    enum Island {
        static let rockBase = "M30 168C54 178 90 183 130 183C170 183 206 178 230 168C230 178 226 186 218 191"
            + "C196 200 164 204 130 204C96 204 64 200 42 191C34 186 30 178 30 168Z"
        static let rockTop = "M30 168C38 150 60 138 86 135C96 128 110 125 130 125C150 125 164 128 174 135"
            + "C200 138 222 150 230 168C206 178 170 183 130 183C90 183 54 178 30 168Z"
        static let strata = "M48 190C70 197 98 200 130 200C162 200 190 197 212 190"
        static let green = "M50 158C60 150 72 146 86 145C81 152 79 159 79 166C68 166 57 163 50 158Z"
            + "M172 144C185 146 199 150 209 158C201 163 190 166 179 166C179 158 176 151 172 144Z"
        static let trunks = "M58 152C57 143 59 136 62 130M204 150C205 142 204 135 201 129"
        static let fronds = "M62 130C55 125 47 126 43 132C50 130 56 130 62 130Z"
            + "M62 130C60 122 64 115 71 113C67 118 65 124 62 130Z"
            + "M62 130C68 125 77 126 81 132C74 130 68 130 62 130Z"
            + "M201 129C194 124 186 125 182 131C189 129 195 129 201 129Z"
            + "M201 129C199 121 203 114 210 112C206 117 204 123 201 129Z"
            + "M201 129C207 124 216 125 220 131C213 129 207 129 201 129Z"
        static let pipe = "M156 72L163 57L170 57L166 74Z"
        static let pipeFront = "M157 70L163.5 57.5L169.5 57.5L166.5 71Z"
        static let dome = "M84 163C80 106 100 50 130 50C160 50 180 106 176 163C162 169 146 171 130 171"
            + "C114 171 98 169 84 163Z"
        static let domeShade = "M152 59C170 79 180 119 175 162.5C167 165.5 159 167.5 151 168.8C159 134.8 159 91.8 152 59Z"
        static let ribs = "M91 111L101 104L110.5 112L120.5 104L130 112L140 104L149.5 112L159.5 104L168.5 111"
            + "M84.5 151C98.5 156 114.5 158 130 158C145.5 158 161.5 156 175.5 151M130 50L130 31"
        static let door = "M124 170.5L124 162.5C124 159.2 126.7 156.5 130 156.5C133.3 156.5 136 159.2 136 162.5"
            + "L136 170.5Z"
        static let pier = "M123 190L137 190L137 208L123 208Z"
        /// The antenna's ring and knob: (cx, cy, rx, ry) and (cx, cy, r).
        static let ring = (cx: CGFloat(130), cy: CGFloat(39), rx: CGFloat(15), ry: CGFloat(4.5))
        static let knob = (cx: CGFloat(130), cy: CGFloat(27), r: CGFloat(4.5))
        /// The eyes, the glints and the lids, left then right.
        static let eyes = [CGRect(x: 108, y: 121, width: 14, height: 20), CGRect(x: 138, y: 121, width: 14, height: 20)]
        static let glints = [CGPoint(x: 112.5, y: 127), CGPoint(x: 142.5, y: 127)]
        static let glintRadius: CGFloat = 2
        static let lids = [CGRect(x: 106.5, y: 119, width: 17, height: 10), CGRect(x: 136.5, y: 119, width: 17, height: 10)]
        static let lidLine = "M107.5 129L122.5 129M137.5 129L152.5 129"
        /// The listening arcs, innermost first, left then right of the knob.
        static let arcs = [
            "M123 21Q118.8 27 123 33", "M117 17Q110 27 117 37", "M111 13Q101.2 27 111 41",
            "M137 21Q141.2 27 137 33", "M143 17Q150 27 143 37", "M149 13Q158.8 27 149 41",
        ]
        /// One puff of steam: three circles and a base, at the pipe's mouth.
        static let puffCircles = [(x: CGFloat(163.7), y: CGFloat(53.2), r: CGFloat(2.9)),
                                  (x: CGFloat(172.4), y: CGFloat(53), r: CGFloat(3.1)),
                                  (x: CGFloat(168), y: CGFloat(50.8), r: CGFloat(4.1))]
        static let puffBase = CGRect(x: 163.7, y: 52, width: 8.7, height: 4.1)
        /// The six shore lights, left to right.
        static let lights = [CGPoint(x: 62, y: 176), CGPoint(x: 87, y: 183), CGPoint(x: 111, y: 186.5),
                             CGPoint(x: 149, y: 186.5), CGPoint(x: 173, y: 183), CGPoint(x: 198, y: 176)]
        static let lightRadius: CGFloat = 5.2
    }

    /// The island's still art, drawn once for a size, a scale and a palette:
    /// the shallows, the rock, the palms, the dome, the door and the pier. The
    /// parts that change with the first mate or the count are layers of their
    /// own (`VegapunkIslandNode`). A failed read draws it grey and faded, the
    /// study's "a failed read greys the island". The sea draws its own
    /// shallows, which breathe (`shallows: false`); the chart keeps these.
    static func islandImage(size: CGSize, scale: CGFloat, palette p: VegapunkScenePalette, greyed: Bool,
                            shallows: Bool = true) -> CGImage? {
        guard let context = bitmap(size, scale: scale) else { return nil }
        let paint = Painter(context: context, rect: CGRect(origin: .zero, size: size), viewBox: islandBox,
                            scale: scale, greyed: greyed)
        if greyed { context.setAlpha(greyedAlpha) }
        if shallows {
            // The shallows and their foam line.
            paint.fillEllipse(Shallows.centre, radii: Shallows.water, p.seaA, alpha: Shallows.opacity)
            paint.strokeEllipse(Shallows.centre, radii: Shallows.foam, p.foam, width: Shallows.foamWidth,
                                dash: Shallows.foamDash)
        }
        // The rock, its strata, the grass and the palms.
        paint.fill(Island.rockBase, p.rock2)
        paint.fill(Island.rockTop, p.rock)
        paint.stroke(Island.strata, p.rock, width: 1.6, alpha: 0.55)
        paint.fill(Island.green, p.green)
        paint.stroke(Island.trunks, p.hull, width: 2.4)
        paint.fill(Island.fronds, p.green)
        // The pipe behind the dome, the dome and its shade, the pipe's near
        // half, the ribs and the antenna.
        paint.fill(Island.pipe, p.domeLine)
        paint.fill(Island.dome, p.dome)
        paint.stroke(Island.dome, p.domeLine, width: 1.4)
        paint.fill(Island.domeShade, p.dome2)
        paint.fill(Island.pipeFront, p.domeLine)
        paint.stroke(Island.ribs, p.domeLine, width: 2)
        paint.strokeEllipse(CGPoint(x: Island.ring.cx, y: Island.ring.cy),
                            radii: CGSize(width: Island.ring.rx, height: Island.ring.ry), p.domeLine, width: 2)
        // The door and the pier.
        paint.fill(Island.door, p.domeLine)
        paint.fill(Island.pier, p.hull)
        return context.makeImage()
    }

    /// How faded the island is while the latest read has failed.
    static let greyedAlpha: CGFloat = 0.72

    /// The shallows round the island and the foam line on them, in the
    /// island's drawing (y down). The chart draws them into the island's
    /// picture; the sea draws them as layers of their own, so they breathe
    /// and a ripple can roll out from the shore (option A).
    enum Shallows {
        static let centre = CGPoint(x: 130, y: 186)
        static let water = CGSize(width: 128, height: 31)
        static let opacity: CGFloat = 0.55
        static let foam = CGSize(width: 111, height: 24)
        static let foamWidth: CGFloat = 1.6
        static let foamDash: [CGFloat] = [10, 7]
        /// The foam's dash runs this many repeats round in one loop.
        static let foamRepeats: CGFloat = 10
        /// A breath: how far the shallows swell, and their light between.
        static let breath: CGFloat = 1.04
        static let breathLight: (low: Float, high: Float) = (0.5, 0.66)
        /// A ripple rolling out from the shore: where it starts, its line,
        /// how far it spreads, and how strong it starts before it fades.
        static let ripple = CGSize(width: 118, height: 27)
        static let rippleWidth: CGFloat = 1.3
        static let rippleSpread: CGFloat = 1.55
        static let rippleOpacity: Float = 0.6
    }

    /// An empty sRGB bitmap of `size` points at `scale`, drawn in points.
    static func bitmap(_ size: CGSize, scale: CGFloat) -> CGContext? {
        let width = Int((size.width * scale).rounded(.up)), height = Int((size.height * scale).rounded(.up))
        guard width > 0, height > 0, let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        context.scaleBy(x: scale, y: scale)
        return context
    }

    /// Draws one of the study's drawings into a bitmap: its paths mapped into
    /// `rect`, its line widths and dashes scaled with it, and every colour
    /// greyed when the picture is.
    struct Painter {
        let context: CGContext
        let rect: CGRect
        let viewBox: CGSize
        /// The bitmap's pixels per point, for a glow's blur, which Core
        /// Graphics measures in pixels.
        let scale: CGFloat
        var greyed = false

        /// Points per unit of the drawing.
        var unit: CGFloat { rect.width / viewBox.width }

        private func paint(_ color: NSColor) -> CGColor {
            (greyed ? VegapunkSceneArt.grey(color) : color).cgColor
        }

        func fill(_ d: String, _ color: NSColor, alpha: CGFloat = 1) {
            fill(VegapunkSceneArt.path(d, in: rect, viewBox: viewBox), color, alpha: alpha)
        }

        func stroke(_ d: String, _ color: NSColor, width: CGFloat, dash: [CGFloat] = [], alpha: CGFloat = 1) {
            stroke(VegapunkSceneArt.path(d, in: rect, viewBox: viewBox), color, width: width, dash: dash, alpha: alpha)
        }

        func fillEllipse(_ centre: CGPoint, radii: CGSize, _ color: NSColor, alpha: CGFloat = 1, glow: CGFloat = 0) {
            fill(ellipse(centre, radii), color, alpha: alpha, glow: glow)
        }

        func strokeEllipse(_ centre: CGPoint, radii: CGSize, _ color: NSColor, width: CGFloat, dash: [CGFloat] = []) {
            stroke(ellipse(centre, radii), color, width: width, dash: dash)
        }

        private func ellipse(_ centre: CGPoint, _ radii: CGSize) -> CGPath {
            var transform = VegapunkSceneArt.mapping(rect, viewBox: viewBox)
            return CGPath(ellipseIn: CGRect(x: centre.x - radii.width, y: centre.y - radii.height,
                                            width: radii.width * 2, height: radii.height * 2), transform: &transform)
        }

        /// One character, `height` drawing units tall at its glyph's own
        /// bounds, centred on `centre` (drawing units, y down).
        func glyph(_ text: String, centredAt centre: CGPoint, height: CGFloat, _ color: NSColor, alpha: CGFloat = 1) {
            let font = NSFont.systemFont(ofSize: height * unit * 1.35, weight: .heavy)
            let fromContext = NSAttributedString.Key(kCTForegroundColorFromContextAttributeName as String)
            let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [
                .font: font, fromContext: true,
            ]))
            let bounds = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
            let point = VegapunkSceneArt.point(centre.x, centre.y, in: rect, viewBox: viewBox)
            context.saveGState()
            context.setAlpha(alpha)
            context.setFillColor(paint(color))
            context.textMatrix = .identity
            context.textPosition = CGPoint(x: point.x - bounds.midX, y: point.y - bounds.midY)
            CTLineDraw(line, context)
            context.restoreGState()
        }

        /// A path in the drawing's units (y down), filled. FA-UX-14's ship
        /// model draws its faces this way.
        func fill(drawn path: CGPath, _ color: NSColor, alpha: CGFloat = 1) {
            var transform = VegapunkSceneArt.mapping(rect, viewBox: viewBox)
            fill(path.copy(using: &transform) ?? path, color, alpha: alpha)
        }

        /// A path in the drawing's units, filled and stroked in one colour.
        func fillAndStroke(drawn path: CGPath, _ color: NSColor, width: CGFloat) {
            var transform = VegapunkSceneArt.mapping(rect, viewBox: viewBox)
            context.saveGState()
            context.addPath(path.copy(using: &transform) ?? path)
            let paint = paint(color)
            context.setFillColor(paint)
            context.setStrokeColor(paint)
            context.setLineWidth(width * unit)
            context.setLineJoin(.round)
            context.drawPath(using: .fillStroke)
            context.restoreGState()
        }

        func stroke(drawn path: CGPath, _ color: NSColor, width: CGFloat, dash: [CGFloat] = [], alpha: CGFloat = 1) {
            var transform = VegapunkSceneArt.mapping(rect, viewBox: viewBox)
            stroke(path.copy(using: &transform) ?? path, color, width: width, dash: dash, alpha: alpha)
        }

        /// A path in the drawing's units, filled with `colors` running from
        /// `start` to `end`: a sail's light across its belly.
        func fillGradient(drawn path: CGPath, from start: CGPoint, to end: CGPoint, colors: [NSColor],
                          alpha: CGFloat = 1) {
            var transform = VegapunkSceneArt.mapping(rect, viewBox: viewBox)
            guard let space = CGColorSpace(name: CGColorSpace.sRGB),
                  let gradient = CGGradient(colorsSpace: space, colors: colors.map(paint) as CFArray, locations: nil)
            else { return }
            context.saveGState()
            context.setAlpha(alpha)
            context.addPath(path.copy(using: &transform) ?? path)
            context.clip()
            context.drawLinearGradient(gradient, start: start.applying(transform), end: end.applying(transform),
                                       options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
            context.restoreGState()
        }

        private func fill(_ path: CGPath, _ color: NSColor, alpha: CGFloat, glow: CGFloat = 0) {
            context.saveGState()
            context.setAlpha(alpha)
            if glow > 0 { context.setShadow(offset: .zero, blur: glow * unit * scale, color: paint(color)) }
            context.addPath(path)
            context.setFillColor(paint(color))
            context.fillPath()
            context.restoreGState()
        }

        private func stroke(_ path: CGPath, _ color: NSColor, width: CGFloat, dash: [CGFloat], alpha: CGFloat = 1) {
            context.saveGState()
            context.setAlpha(alpha)
            context.addPath(path)
            context.setStrokeColor(paint(color))
            context.setLineWidth(width * unit)
            context.setLineCap(.round)
            context.setLineJoin(.round)
            if !dash.isEmpty { context.setLineDash(phase: 0, lengths: dash.map { $0 * unit }) }
            context.strokePath()
            context.restoreGState()
        }
    }

    /// A colour's luma as a grey, keeping its alpha.
    static func grey(_ color: NSColor) -> NSColor {
        let c = HelmContrast.components(color)
        let luma = 0.2126 * c.0 + 0.7152 * c.1 + 0.0722 * c.2
        return NSColor(srgbRed: CGFloat(luma), green: CGFloat(luma), blue: CGFloat(luma),
                       alpha: color.alphaComponent)
    }

    // MARK: The ships

    /// A ship's drawing space.
    static let shipBox = CGSize(width: 64, height: 56)

    /// One ship class: the study's `ship-1` to `ship-4`, as a side view.
    /// FA-UX-14 draws it in three dimensions (`VegapunkShipModel`): its rig
    /// comes from these paths, and its hull from the same drawing's sheer,
    /// keel and ends (`VegapunkShipModel.hull(for:)`).
    struct ShipClass {
        let masts: String
        let sails: [String]
        let flag: String
        let trim: String
        let lamp: CGPoint
    }

    /// Sloop, Brig, Frigate and Galleon: one to four sails.
    static let classes: [ShipClass] = [
        ShipClass(masts: "M30 9v30", sails: ["M28 13C20.500 18.500 15.500 27 14.500 36H28z"],
                  flag: "M30 8.500H20.500l2.800 2.500-2.800 2.500H30z", trim: "M10.200 43.600h43.600",
                  lamp: CGPoint(x: 53.5, y: 34.6)),
        ShipClass(masts: "M30 7v32", sails: ["M28 11C20 17 15 26.500 14 36h14z",
                                             "M32.500 15.500c5.300 5 8.400 12 9.300 20.500h-9.300z"],
                  flag: "M30 6.500H20.500l2.800 2.500-2.800 2.500H30z", trim: "M10.200 43.600h43.600",
                  lamp: CGPoint(x: 53.5, y: 34.6)),
        ShipClass(masts: "M21 11v28M40 5v34",
                  sails: ["M19 14C12.500 19.500 8.800 27.500 8 36h11z", "M38 9.500c-5.200 2.800-8.200 6.800-9.200 11.500H38z",
                          "M38 23c-6.300 2.800-10 7.500-11.200 13H38z", "M42.500 15c4.600 5.200 7.300 12.300 8 21h-8z"],
                  flag: "M40 4.500H30.500l2.800 2.500-2.800 2.500H40z",
                  trim: "M8.400 43.600h47.200", lamp: CGPoint(x: 55.5, y: 34.6)),
        ShipClass(masts: "M17 12v27M31 4v35M46 12v18M7.500 37.500L1.500 32",
                  sails: ["M15 15C9.500 20 6.600 27.800 6 36h9z", "M29 8.500c-4.600 2.600-7.200 6.500-8 11H29z",
                          "M29 21.500c-5.800 2.900-9.200 8-10.200 14.500H29z", "M44 14.500c-4.500 2.800-7 7.200-7.800 12.500H44z"],
                  flag: "M31 3.500H21.500l2.800 2.500-2.800 2.500H31z",
                  trim: "M8 43.600h47.600M47.500 34.500H58", lamp: CGPoint(x: 60.2, y: 27.5)),
    ]

    /// The outline ship, for a state that is not known: the sloop's mast,
    /// sail and hull, dashed, with no lamp and no pennant. A paused crewmate
    /// is the same outline, fainter (`pausedGhostAlpha`), the captain's
    /// "faded ghost ship".
    static let ghostAlpha: CGFloat = 0.85
    static let pausedGhostAlpha: CGFloat = 0.6
    static let lampRadius: CGFloat = 2.9

    /// The room around a ship's picture, as a share of its width, so the
    /// lamp's glow is not cut at the stern.
    static let shipPadding: CGFloat = 0.14

    /// A ship's picture, `width` points wide and padded by `shipPadding` on
    /// every side. The study's styles: masts in the dark wood, sails with a
    /// fine line, the pennant in the project's colour, the hull, its trim, and
    /// the lamp with its glow. Furled sails are drawn faint. An effort that is
    /// not known flies the sloop's one sail, painted, with a question mark on
    /// it (`unknownEffortMark`): a dashed sail read as the outline of a state
    /// that is not known, on a ship whose lamp and wake said it was working.
    /// The outline ship has no paint at all, and a paused one is that outline,
    /// fainter. This is the ship side on, bow to the left: the chart's, and
    /// the picture a check compares.
    static func shipImage(effort: VegapunkEffort, look: VegapunkShip.Look, palette p: VegapunkScenePalette,
                          pennant: NSColor, width: CGFloat, scale: CGFloat) -> CGImage? {
        shipPicture(effort: effort, look: look, palette: p, pennant: pennant, heading: 180, width: width, scale: scale)
    }

    /// FA-UX-14: the same ship seen at `heading` (`VegapunkShipModel`), in
    /// the same padded box, so its anchor, its marks and its targets stay
    /// where they were.
    static func shipPicture(effort: VegapunkEffort, look: VegapunkShip.Look, palette p: VegapunkScenePalette,
                            pennant: NSColor, heading: Double, width: CGFloat, scale: CGFloat) -> CGImage? {
        let height = width * shipBox.height / shipBox.width
        let pad = shipPad(width)
        guard let context = bitmap(CGSize(width: width + 2 * pad, height: height + 2 * pad), scale: scale) else {
            return nil
        }
        let paint = Painter(context: context, rect: CGRect(x: pad, y: pad, width: width, height: height),
                            viewBox: shipBox, scale: scale)
        VegapunkShipModel.draw(effort: effort, look: look, palette: p, pennant: pennant, heading: heading, paint: paint)
        return context.makeImage()
    }

    /// The mark on the sail of a ship whose effort is not known, where the
    /// sloop's sail is widest, in the ship's drawing units (y down).
    static let unknownEffortMark = "?"
    static let unknownEffortMarkCentre = CGPoint(x: 23.2, y: 28.5)
    static let unknownEffortMarkHeight: CGFloat = 9

    /// The padding `shipImage` draws around a ship `width` points wide.
    static func shipPad(_ width: CGFloat) -> CGFloat { (width * shipPadding).rounded(.up) }

    /// A lamp's glow, in the drawing's units (the study's 4px drop shadow).
    static let lampGlow: CGFloat = 4

    /// A working ship's wake, astern: the study's 40x16 drawing, placed at
    /// 88% across and 58% down the ship's box and 62% of its width.
    static let wake = "M2 5q6-4 12 0t12 0M6 11q5-3 10 0t10 0"
    static let wakeBox = CGSize(width: 40, height: 16)

    // MARK: Marks

    /// A mark's drawing space (the study's 16x16 icons).
    static let markBox = CGSize(width: 16, height: 16)
    /// The anchor of a blocked ship.
    static let anchor = "M8 5v8.500M5 7.500h6M3 9.500c.300 2.500 2.300 4 5 4s4.700-1.500 5-4"
    static let anchorRing = (cx: CGFloat(8), cy: CGFloat(3.5), r: CGFloat(1.5))
    /// The tick of a ship whose crewmate is done.
    static let tick = "M3.500 8.500l3 3 6-7"
    /// The cross of a ship that failed.
    static let cross = "M4.500 4.500l7 7M11.500 4.500l-7 7"
    /// The two bars of a paused crewmate's ghost, so a pause is a shape and
    /// not only a fainter outline.
    static let pause = "M6 4.500v7M10 4.500v7"

    /// The mark a look carries, nil for none.
    static func mark(for look: VegapunkShip.Look) -> String? {
        switch look {
        case .blocked: return anchor
        case .failed: return cross
        case .done: return tick
        case .paused: return pause
        case .working, .needsYou, .unknown: return nil
        }
    }

    /// The card's effort glyph: one sail (the study's `#sail`, 12x16).
    static let sailGlyph = "M9.500 1.500C5 4.500 2.500 9 2 14.500h7.500z"
    static let sailGlyphBox = CGSize(width: 12, height: 16)

    // MARK: The sea

    /// Option A's water, in the board's own drawing: a 1000-wide scene whose
    /// island is 260 wide (`islandBox`), so one unit is the orbit's width
    /// times `islandShare` over 260 (`VegapunkSceneView.waterUnit`). Offsets
    /// are from the orbit's centre, y down, as the board draws them.
    enum Water {
        /// The rows of swells, back to front: how far above (negative) or
        /// below the orbit's centre each runs, its scale, its opacity, and the
        /// seed that scatters its swells. Smaller and fainter toward the back.
        static let rows: [(y: CGFloat, scale: CGFloat, opacity: Float, seed: Int)] = [
            (-198, 0.62, 0.32, 1), (-118, 0.78, 0.38, 2), (187, 1.08, 0.5, 3), (244, 1.18, 0.42, 4),
        ]
        /// One row's pattern repeats every this many units, at its scale,
        /// and a row's layer is this tall: its swells scatter 34 up and down.
        static let rowRepeat: CGFloat = 1000
        static let rowHeight: CGFloat = 48
        /// Swells in one repeat of a row.
        static let swellsPerRepeat = 7
        /// One swell, 32 units long: two shallow humps (the board's
        /// `q8-6 16 0t16 0`).
        static let swellLength: CGFloat = 32
        static let swellRise: CGFloat = 6
        static let swellWidth: CGFloat = 1.5
        /// The soft pool of light: its centre, its radii, and the two ends
        /// of its drift.
        static let pool = (centre: CGPoint(x: -80, y: -38), radii: CGSize(width: 300, height: 130))
        static let poolDrift = (from: CGPoint(x: -70, y: -14), to: CGPoint(x: 90, y: 34))
        static let poolOpacity: CGFloat = 0.2
        /// The island's warm glow (option D): centre and radii, and its
        /// strongest opacity at the middle.
        static let glow = (centre: CGPoint(x: 0, y: 28), radii: CGSize(width: 270, height: 120))
        static let glowOpacity: CGFloat = 0.6
        /// The calls that light the glow fully.
        static let glowFull = 5
        /// The working lane's current band, and its flecks: dash, gap and
        /// line, and the share of a fleck's repeat that is dash.
        static let bandWidth: CGFloat = 18
        static let bandOpacity: Float = 0.45
        static let fleckWidth: CGFloat = 1.5
        static let fleckOpacity: Float = 0.8
        static let fleckDash: CGFloat = 3
        static let fleckGap: CGFloat = 24
        /// Fleck repeats the dash phase moves through in one loop.
        static let fleckRepeats: CGFloat = 5
        /// The inner ring's dots while a call waits.
        static let callRingWidth: CGFloat = 1.4
        static let callRingDash: CGFloat = 2
        static let callRingGap: CGFloat = 9
        static let callRingOpacity: Float = 0.6
        static let callRingRepeats: CGFloat = 12
        /// The haze toward the top of the sea, so it reads as receding: the
        /// sea's edge colour at this opacity at the top, clear this far down.
        static let hazeOpacity: CGFloat = 0.75
        static let hazeDepth: CGFloat = 0.42
    }

    /// A lamp's reflection in the water under its ship (option D): five bars
    /// going down from just under the hull, each narrower and fainter, in the
    /// board's units for a ship 50 wide.
    enum Reflection {
        static let shipWidth: CGFloat = 50
        static let bars = 5
        static let firstDrop: CGFloat = 17
        static let step: CGFloat = 7
        static let width: CGFloat = 6.8
        static let narrowing: CGFloat = 0.9
        static let height: CGFloat = 2.6
        static let opacity: Float = 0.75
        static let fading: Float = 0.13
        /// A shimmer widens a bar by this much and dims it to this share.
        static let shimmerWidth: CGFloat = 1.45
        static let shimmerDim: Float = 0.55
    }
}
