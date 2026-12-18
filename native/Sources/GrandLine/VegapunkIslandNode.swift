// Grand Line - native macOS app.
//
// Vegapunk, Phase 2: the Egghead dome on its island, in the middle of the
// sea. The first mate lives in the dome, and the shore's six lights count the
// calls waiting on the captain.
//
// **One still picture and the live parts over it.** The sand, rock, palms,
// dome, door and pier are drawn once into an image for a size, a scale and a
// palette (`VegapunkSceneArt.islandImage`), as the lock screen draws its
// lighthouse. Everything that changes is a layer of its own:
//
//   - the eyes and their glints, and the lids that come halfway down while
//     the first mate works,
//   - the antenna's knob,
//   - the three listening arcs either side of the knob,
//   - the three puffs of steam from the pipe,
//   - the six lights, and the plaque that writes the count past six.
//
// **The first mate's three states**, as the study's island page draws them.
// Idle: cool eyes that blink now and then. Listening: mint eyes and knob, and
// arcs that pulse out from the knob. Working: ember eyes under half-closed
// lids, and steam from the pipe. Each state changes a shape as well as a
// colour, so it reads in grey and in the Reduce Motion frame. Phase 3 adds a
// fourth, not known, for an inbox that could not be read: the eyes are
// hollow dashed outlines that never blink, so an unknown first mate is never
// drawn as an idle one (GL-14).
//
// **The count is never colour alone, and unknown is never zero (GL-14).** A
// lit light is filled and glows, an unlit one is hollow, and while the
// latest read has failed all six are dashed, the island is greyed, the first
// mate is drawn as not known (hollow, still eyes) and the plaque says
// "? not known".

import AppKit

@MainActor
final class VegapunkIslandNode {

    enum Key {
        static let blink = "loop.blink"
        static let listen = "loop.listen"
        static let steam = "loop.steam"
    }

    /// Between the ships behind it and the ships in front of it.
    nonisolated static let depth: CGFloat = 20
    /// The point of the island on the orbit's centre: the middle, 62% of the
    /// way down (the study's `translate(-50%, -62%)`), in a y-up unit box.
    nonisolated static let anchor = CGPoint(x: 0.5, y: 0.38)
    /// The still frame's steam: opacity, offset (drawing units, y down) and
    /// scale of each puff, oldest last (the study's Reduce Motion frame).
    static let stillPuffs: [(opacity: Float, dx: CGFloat, dy: CGFloat, scale: CGFloat)] = [
        (0.92, 1, -5, 0.8), (0.62, 4, -14, 1.05), (0.34, 7, -23, 1.3),
    ]
    /// The still frame's arcs, innermost first.
    static let stillArcs: [Float] = [0.95, 0.7, 0.45]
    /// Where a puff of steam ends up, in drawing units with y down, and how
    /// large it grows on the way.
    static let puffRise = CGPoint(x: 9, y: -30)
    static let puffScales: (from: CGFloat, to: CGFloat) = (0.6, 1.5)
    static let plaquePadding = CGSize(width: 7, height: 2)

    let container = CALayer()
    let art = CALayer()
    let eyes = [CAShapeLayer(), CAShapeLayer()]
    let glints = [CAShapeLayer(), CAShapeLayer()]
    let lids = [CAShapeLayer(), CAShapeLayer()]
    let lidLine = CAShapeLayer()
    let knob = CAShapeLayer()
    let arcs = (0..<6).map { _ in CAShapeLayer() }
    let puffs = (0..<3).map { _ in CAShapeLayer() }
    let lights = (0..<VegapunkSceneModel.lightCount).map { _ in CAShapeLayer() }
    let plaque = CAShapeLayer()
    let plaqueText = CATextLayer()

    private(set) var size: CGSize = .zero
    private(set) var scale: CGFloat = 2
    private(set) var firstMate: VegapunkSea.FirstMate = .idle
    private(set) var count: VegapunkSea.Lights = .count(0)
    private(set) var greyed = false
    private(set) var loopsRunning = false
    private var palette: VegapunkScenePalette?
    /// What the island's still image was last drawn for.
    private var drawnFor: (size: CGSize, scale: CGFloat, isDark: Bool, greyed: Bool, theme: String)?
    private var themeID = ""

    init() {
        // Two plain loops, not one array. A `+` chain joining this mixed
        // literal to six arrays ran Swift 6.1's type checker past its limit
        // on CI (Xcode 16.4), though Swift 6.4 solves it in under 100 scopes.
        let quiet = VegapunkSceneView.quietActions
        for layer: CALayer in [container, art, lidLine, knob, plaque, plaqueText] { layer.actions = quiet }
        for group: [CAShapeLayer] in [eyes, glints, lids, arcs, puffs, lights] {
            for layer in group { layer.actions = quiet }
        }
        container.anchorPoint = Self.anchor
        container.zPosition = Self.depth
        art.contentsGravity = .resize
        container.addSublayer(art)
        container.addSublayer(knob)
        for arc in arcs {
            arc.fillColor = nil
            arc.lineCap = .round
            container.addSublayer(arc)
        }
        for puff in puffs { container.addSublayer(puff) }
        for (eye, glint) in zip(eyes, glints) {
            eye.addSublayer(glint)
            container.addSublayer(eye)
        }
        for lid in lids { container.addSublayer(lid) }
        lidLine.fillColor = nil
        lidLine.lineCap = .round
        container.addSublayer(lidLine)
        for light in lights { container.addSublayer(light) }
        plaqueText.alignmentMode = .center
        plaqueText.isWrapped = false
        plaque.addSublayer(plaqueText)
        container.addSublayer(plaque)
    }

    /// Unit: points per unit of the island's 260-wide drawing.
    private var unit: CGFloat { size.width / VegapunkSceneArt.islandBox.width }

    // MARK: Layout

    /// Sizes every part for an island `size` wide, centred on `centre`.
    func place(at centre: CGPoint, size: CGSize, scale: CGFloat) {
        container.position = centre
        guard size != self.size || scale != self.scale else { return }
        self.size = size
        self.scale = scale
        container.bounds = CGRect(origin: .zero, size: size)
        art.frame = container.bounds
        for layer in [art, plaqueText] { layer.contentsScale = scale }
        let box = VegapunkSceneArt.islandBox
        let rect = container.bounds
        let island = VegapunkSceneArt.Island.self
        for (index, eye) in eyes.enumerated() {
            let frame = mapped(island.eyes[index])
            eye.bounds = CGRect(origin: .zero, size: frame.size)
            eye.position = CGPoint(x: frame.midX, y: frame.midY)
            eye.path = CGPath(roundedRect: eye.bounds, cornerWidth: frame.width / 2, cornerHeight: frame.width / 2,
                              transform: nil)
            eye.shadowPath = eye.path
            eye.shadowOffset = .zero
            let spot = VegapunkSceneArt.point(island.glints[index].x, island.glints[index].y, in: rect, viewBox: box)
            let r = island.glintRadius * unit
            let glint = CGRect(x: spot.x - frame.minX - r, y: spot.y - frame.minY - r, width: 2 * r, height: 2 * r)
            glints[index].path = CGPath(ellipseIn: glint, transform: nil)
            lids[index].path = CGPath(rect: mapped(island.lids[index]), transform: nil)
        }
        lidLine.path = VegapunkSceneArt.path(island.lidLine, in: rect, viewBox: box)
        lidLine.lineWidth = 1.6 * unit
        let knobCentre = VegapunkSceneArt.point(island.knob.cx, island.knob.cy, in: rect, viewBox: box)
        let knobRadius = island.knob.r * unit
        knob.path = CGPath(ellipseIn: CGRect(x: knobCentre.x - knobRadius, y: knobCentre.y - knobRadius,
                                             width: 2 * knobRadius, height: 2 * knobRadius), transform: nil)
        knob.shadowPath = knob.path
        knob.shadowOffset = .zero
        knob.lineWidth = 1.5 * unit
        for (index, arc) in arcs.enumerated() {
            arc.path = VegapunkSceneArt.path(island.arcs[index], in: rect, viewBox: box)
            arc.lineWidth = 2 * unit
            arc.shadowOffset = .zero
            arc.shadowRadius = 2 * unit
        }
        layoutPuffs()
        for (index, light) in lights.enumerated() {
            let centre = VegapunkSceneArt.point(island.lights[index].x, island.lights[index].y, in: rect, viewBox: box)
            let r = island.lightRadius * unit
            light.path = CGPath(ellipseIn: CGRect(x: centre.x - r, y: centre.y - r, width: 2 * r, height: 2 * r),
                                transform: nil)
            light.shadowPath = light.path
            light.shadowOffset = .zero
            light.lineWidth = 1.6 * unit
        }
        layoutPlaque()
        redrawArt()
        paint()
        // The loops' offsets are in points, so they follow the new size.
        if loopsRunning { setLoops(true, now: CACurrentMediaTime()) } else { applyStillFrame() }
    }

    /// A rectangle of the drawing (y down) in the island's points (y up).
    private func mapped(_ rect: CGRect) -> CGRect {
        let box = VegapunkSceneArt.islandBox
        let origin = VegapunkSceneArt.point(rect.minX, rect.maxY, in: container.bounds, viewBox: box)
        return CGRect(x: origin.x, y: origin.y, width: rect.width * unit, height: rect.height * unit)
    }

    /// Each puff is its own layer centred on its shapes, so it grows about
    /// its own middle (the study's `transform-origin: center`).
    private func layoutPuffs() {
        let island = VegapunkSceneArt.Island.self
        var bounds = island.puffBase
        for circle in island.puffCircles {
            bounds = bounds.union(CGRect(x: circle.x - circle.r, y: circle.y - circle.r, width: 2 * circle.r,
                                         height: 2 * circle.r))
        }
        let frame = mapped(bounds)
        let shapes = CGMutablePath()
        let toLocal = CGAffineTransform(translationX: -frame.minX, y: -frame.minY)
        let rect = container.bounds, box = VegapunkSceneArt.islandBox
        for circle in island.puffCircles {
            let centre = VegapunkSceneArt.point(circle.x, circle.y, in: rect, viewBox: box)
            let r = circle.r * unit
            shapes.addEllipse(in: CGRect(x: centre.x - r, y: centre.y - r, width: 2 * r, height: 2 * r),
                              transform: toLocal)
        }
        shapes.addRect(mapped(island.puffBase), transform: toLocal)
        for puff in puffs {
            puff.bounds = CGRect(origin: .zero, size: frame.size)
            puff.position = CGPoint(x: frame.midX, y: frame.midY)
            puff.path = shapes
        }
    }

    private func layoutPlaque() {
        guard size.width > 0 else { return }
        let font = HelmType.kicker()
        let words = count.plaque ?? ""
        plaqueText.string = NSAttributedString(string: words, attributes: [.font: font,
                                                                           .foregroundColor: VegapunkScenePalette.tagInk])
        let pad = Self.plaquePadding
        let textSize = CGSize(width: ceil(NSAttributedString(string: words, attributes: [.font: font]).size().width),
                              height: ceil(font.ascender - font.descender + font.leading))
        let plaqueSize = CGSize(width: textSize.width + 2 * pad.width, height: textSize.height + 2 * pad.height)
        let centre = VegapunkSceneArt.Island.plaqueCentre
        plaque.bounds = CGRect(origin: .zero, size: plaqueSize)
        plaque.position = CGPoint(x: size.width * centre.x, y: size.height * (1 - centre.y))
        plaque.path = CGPath(roundedRect: plaque.bounds.insetBy(dx: 0.5, dy: 0.5), cornerWidth: plaqueSize.height / 2,
                             cornerHeight: plaqueSize.height / 2, transform: nil)
        plaqueText.frame = CGRect(x: pad.width, y: pad.height, width: textSize.width, height: textSize.height)
        plaque.isHidden = count.plaque == nil
    }

    // MARK: State

    /// The first mate's state and the count, in `palette`. A failed read
    /// greys the picture and hides the first mate's marks.
    func render(firstMate: VegapunkSea.FirstMate, lights count: VegapunkSea.Lights, greyed: Bool,
                palette: VegapunkScenePalette, themeID: String) {
        self.firstMate = firstMate
        self.count = count
        self.greyed = greyed
        self.palette = palette
        self.themeID = themeID
        redrawArt()
        layoutPlaque()
        paint()
        if loopsRunning { setLoops(true, now: CACurrentMediaTime()) } else { applyStillFrame() }
    }

    /// What the first mate shows: not known when the fleet read failed, so
    /// neither a stale "working" nor an "idle" nobody saw is drawn over a
    /// picture that says nothing is known (GL-14). Phase 2 drew idle here,
    /// when the first mate had no other state.
    var shownState: VegapunkSea.FirstMate { greyed ? .notKnown : firstMate }

    private func redrawArt() {
        guard let palette, size.width > 0 else { return }
        if let drawn = drawnFor, drawn.size == size, drawn.scale == scale, drawn.isDark == palette.isDark,
           drawn.greyed == greyed, drawn.theme == themeID { return }
        art.contents = VegapunkSceneArt.islandImage(size: size, scale: scale, palette: palette, greyed: greyed)
        drawnFor = (size, scale, palette.isDark, greyed, themeID)
    }

    private func paint() {
        guard let palette else { return }
        let state = shownState
        let tone: (NSColor) -> NSColor = { [greyed] in greyed ? VegapunkSceneArt.grey($0) : $0 }
        let eyeColor: NSColor
        let glow: CGFloat
        switch state {
        case .idle: (eyeColor, glow) = (palette.eye, 4)
        case .listening: (eyeColor, glow) = (palette.ear, 5)
        case .working: (eyeColor, glow) = (VegapunkScenePalette.lampHot, 6)
        case .notKnown: (eyeColor, glow) = (palette.eye, 0)
        }
        let hollow = state == .notKnown
        let dash: [NSNumber] = [NSNumber(value: Double(1.5 * unit)), NSNumber(value: Double(1.2 * unit))]
        for (eye, glint) in zip(eyes, glints) {
            eye.fillColor = hollow ? nil : tone(eyeColor).cgColor
            eye.strokeColor = hollow ? tone(eyeColor).cgColor : nil
            eye.lineWidth = hollow ? max(1, unit) : 0
            eye.lineDashPattern = hollow ? dash : nil
            eye.shadowColor = tone(eyeColor).cgColor
            eye.shadowRadius = glow * unit
            eye.shadowOpacity = greyed || hollow ? 0 : 1
            glint.fillColor = NSColor.white.withAlphaComponent(0.85).cgColor
            glint.isHidden = state == .working || hollow
        }
        for lid in lids {
            lid.fillColor = palette.dome.cgColor
            lid.isHidden = state != .working
        }
        lidLine.strokeColor = palette.domeLine.cgColor
        lidLine.isHidden = state != .working
        let knobColor: NSColor = VegapunkIslandNode.knobColor(state, palette: palette)
        knob.fillColor = tone(knobColor).cgColor
        knob.strokeColor = tone(palette.domeLine).cgColor
        knob.shadowColor = knobColor.cgColor
        knob.shadowRadius = (state == .working ? 6 : 5) * unit
        knob.shadowOpacity = state == .idle || state == .notKnown || greyed ? 0 : 1
        for arc in arcs {
            arc.strokeColor = palette.earArc.cgColor
            arc.shadowColor = palette.ear.cgColor
            arc.shadowOpacity = 1
            arc.isHidden = state != .listening
        }
        for puff in puffs {
            puff.fillColor = palette.smoke.cgColor
            puff.isHidden = state != .working
        }
        let lit = count.lit
        for (index, light) in lights.enumerated() {
            switch count {
            case .notKnown:
                light.fillColor = nil
                light.strokeColor = tone(palette.domeLine).cgColor
                light.lineDashPattern = [NSNumber(value: Double(2.5 * unit)), NSNumber(value: Double(2 * unit))]
                light.shadowOpacity = 0
            case .count:
                light.lineDashPattern = nil
                if index < lit {
                    light.fillColor = VegapunkScenePalette.lampCall.cgColor
                    light.strokeColor = VegapunkScenePalette.callEdge.cgColor
                    light.shadowColor = VegapunkScenePalette.lampCall.cgColor
                    light.shadowRadius = 4 * unit
                    light.shadowOpacity = 1
                } else {
                    light.fillColor = nil
                    light.strokeColor = palette.domeLine.cgColor
                    light.shadowOpacity = 0
                }
            }
        }
        plaque.fillColor = VegapunkScenePalette.plaque.cgColor
        if case .notKnown = count {
            plaque.strokeColor = NSColor.white.cgColor
            plaque.lineDashPattern = [3, 2]
        } else {
            plaque.strokeColor = VegapunkScenePalette.lampCall.cgColor
            plaque.lineDashPattern = nil
        }
        plaque.lineWidth = 1
    }

    /// The antenna's knob: cool while idle or not known, mint while
    /// listening, ember while working. A typed switch rather than a nested
    /// ternary, which CI's older compiler is slow to type-check.
    static func knobColor(_ state: VegapunkSea.FirstMate, palette: VegapunkScenePalette) -> NSColor {
        switch state {
        case .idle, .notKnown: return VegapunkScenePalette.lampCool
        case .listening: return palette.ear
        case .working: return VegapunkScenePalette.lampHot
        }
    }

    // MARK: Loops

    /// Runs the shown state's loop - the blink, the arcs or the steam - or
    /// draws its still frame.
    func setLoops(_ on: Bool, now: CFTimeInterval) {
        for eye in eyes { eye.removeAnimation(forKey: Key.blink) }
        for arc in arcs { arc.removeAnimation(forKey: Key.listen) }
        for puff in puffs { puff.removeAnimation(forKey: Key.steam) }
        loopsRunning = on
        applyStillFrame()
        guard on, size.width > 0 else { return }
        switch shownState {
        case .idle:
            for eye in eyes {
                let blink = CAKeyframeAnimation(keyPath: "transform.scale.y")
                blink.values = [1, 1, 0.12, 1]
                blink.keyTimes = [0, 0.92, 0.95, 1]
                eye.add(Self.looping(blink, period: HelmMotion.Loop.blink, from: now), forKey: Key.blink)
            }
        case .listening:
            for (index, arc) in arcs.enumerated() {
                let pulse = CAKeyframeAnimation(keyPath: "opacity")
                pulse.values = [0.2, 1, 0.2]
                pulse.keyTimes = [0, 0.45, 1]
                let ease = CAMediaTimingFunction(name: .easeInEaseOut)
                pulse.timingFunctions = [ease, ease]
                let delay = HelmMotion.Loop.listenStagger * Double(index % 3)
                arc.add(Self.looping(pulse, period: HelmMotion.Loop.listen, from: now + delay), forKey: Key.listen)
            }
        case .working:
            let ease = CAMediaTimingFunction(name: .easeOut)
            for (index, puff) in puffs.enumerated() {
                let opacity = CAKeyframeAnimation(keyPath: "opacity")
                opacity.values = [0, 0.95, 0]
                opacity.keyTimes = [0, 0.14, 1]
                opacity.timingFunctions = [ease, ease]
                let rise = CABasicAnimation(keyPath: "transform")
                rise.fromValue = NSValue(caTransform3D: CATransform3DMakeScale(Self.puffScales.from,
                                                                               Self.puffScales.from, 1))
                rise.toValue = NSValue(caTransform3D: puffTransform(dx: Self.puffRise.x, dy: Self.puffRise.y,
                                                                    scale: Self.puffScales.to))
                rise.timingFunction = ease
                let group = CAAnimationGroup()
                group.animations = [opacity, rise]
                let delay = HelmMotion.Loop.steamStagger * Double(index)
                puff.add(Self.looping(group, period: HelmMotion.Loop.steam, from: now + delay), forKey: Key.steam)
            }
        case .notKnown:
            // Nothing moves: a first mate nobody can read does not blink.
            break
        }
    }

    private static func looping(_ animation: CAAnimation, period: CFTimeInterval,
                                from start: CFTimeInterval) -> CAAnimation {
        animation.duration = period
        animation.repeatCount = .infinity
        animation.isRemovedOnCompletion = false
        animation.beginTime = start
        // Until its stagger is up, a delayed loop shows its first frame.
        animation.fillMode = .backwards
        animation.preferredFrameRateRange = HelmMotion.Loop.frameRate
        return animation
    }

    /// A puff's transform for an offset in drawing units (y down) and a
    /// scale: grown about its middle, then moved.
    private func puffTransform(dx: CGFloat, dy: CGFloat, scale: CGFloat) -> CATransform3D {
        CATransform3DConcat(CATransform3DMakeScale(scale, scale, 1),
                            CATransform3DMakeTranslation(dx * unit, -dy * unit, 0))
    }

    /// The still frame: the eyes open, the arcs at three strengths, the
    /// steam caught at three heights. What Reduce Motion and Pause motion
    /// show, and what a loop's model holds under its animation.
    private func applyStillFrame() {
        for eye in eyes { eye.transform = CATransform3DIdentity }
        for (index, arc) in arcs.enumerated() { arc.opacity = Self.stillArcs[index % 3] }
        for (puff, still) in zip(puffs, Self.stillPuffs) {
            puff.opacity = still.opacity
            puff.transform = puffTransform(dx: still.dx, dy: still.dy, scale: still.scale)
        }
    }

    /// Where the island is drawn, in the sea's coordinates.
    var drawnFrame: CGRect { container.frame }
}
