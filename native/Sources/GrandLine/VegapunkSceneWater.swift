// Grand Line - native macOS app.
//
// Vegapunk's water (the water-flow board's option A, "Living Orbit", with
// option D's warm glow): everything the sea draws between its gradient and
// the island and its ships. `VegapunkSceneView` owns one, lays it out with the
// orbit and tells it when it may move.
//
// **What it draws**, back to front:
//
//   - a haze toward the top of the sea, so it reads as receding;
//   - a soft pool of light that drifts slowly across the water;
//   - four rows of swells that drift one way, smaller and fainter toward the
//     back;
//   - the island's warm glow, which is dark while nothing waits and warms
//     with every call waiting, up to `Water.glowFull` (option D);
//   - the working lane as a faint band of current, with flecks flowing the
//     way the ships sail, as fast as they sail;
//   - the inner ring's dots, lit only while a call waits there;
//   - the shallows round the island, which breathe, their foam line, which
//     runs round the shore, and a ripple rolling out from the shore every
//     few seconds.
//
// Every size is the board's own, in its units (`VegapunkSceneArt.Water`),
// scaled with the island (`unit`), so the water keeps its place against the
// orbit at any size of window.
//
// **Cheap to draw (PF-01).** Nothing here is a large gradient redrawn on
// every frame: the haze is a gradient that never animates, the light pool
// and the glow are small pictures stretched over their ellipses and moved or
// faded whole, and the swell rows are shapes the render server draws once
// and slides. Only the flecks, the inner ring's dots and the shore's foam
// move a dash along a line, as a ship's wake already does. Every loop runs at
// `HelmMotion.Loop.frameRate` with a `HelmMotion.Loop` period.
//
// **Still frame.** With the loops held (Reduce Motion, Pause motion, the
// decorative gate, and Low Power Mode, which keeps the ships moving but not
// the water) every layer rests at its loop's first frame: the rows and the
// pool where they start, the shallows at their resting light, no ripple. The
// glow and the inner ring still show the calls waiting, so the frame still
// says the state through light.

import AppKit

@MainActor
final class VegapunkSceneWater {

    enum Key {
        static let pool = "water.pool"
        static let swell = "water.swell"
        static let current = "water.current"
        static let callRing = "water.callRing"
        static let shallows = "water.shallows"
        static let shoreFoam = "water.foam"
        static let ripple = "water.ripple"
        /// The glow and the inner ring easing to a new level.
        static let fade = "water.fade"
        static let loops = [pool, swell, current, callRing, shallows, shoreFoam, ripple, fade]
    }

    let haze = CAGradientLayer()
    let pool = CALayer()
    let rows = VegapunkSceneArt.Water.rows.map { _ in CAShapeLayer() }
    let glow = CALayer()
    let band = CAShapeLayer()
    let flecks = CAShapeLayer()
    let callRing = CAShapeLayer()
    let shallows = CAShapeLayer()
    let shoreFoam = CAShapeLayer()
    let ripples = [CAShapeLayer(), CAShapeLayer()]

    /// Every layer, back to front. The sea puts them between its gradient
    /// and the stage.
    var layers: [CALayer] {
        var all: [CALayer] = [haze, pool]
        for row in rows { all.append(row) }
        for layer: CALayer in [glow, band, flecks, callRing, shallows, shoreFoam] { all.append(layer) }
        for ripple in ripples { all.append(ripple) }
        return all
    }

    private(set) var loopsRunning = false
    /// A call waits on the inner ring.
    private(set) var callWaiting = false
    /// The shore's lit lights the glow shows, nil while the count is not known.
    private(set) var lit: Int?
    /// Points per unit of the board's drawing.
    private(set) var unit: CGFloat = 0
    private var size: CGSize = .zero
    /// What the loops travel, worked out at layout: each row's repeat, the
    /// pool's drift, and how far the flecks, the dots and the foam run.
    private var rowRepeats: [CGFloat] = []
    private var poolDrift: CGVector = .zero
    private var fleckTravel: CGFloat = 0
    private var callRingTravel: CGFloat = 0
    private var foamTravel: CGFloat = 0

    init() {
        let quiet = VegapunkSceneView.quietActions
        for layer in layers { layer.actions = quiet }
        haze.type = .axial
        // y points up: the top of the sea is 1.
        haze.startPoint = CGPoint(x: 0.5, y: 1)
        haze.endPoint = CGPoint(x: 0.5, y: 1 - VegapunkSceneArt.Water.hazeDepth)
        for picture in [pool, glow] { picture.contentsGravity = .resize }
        pool.contents = Self.softPicture(.white, opacity: VegapunkSceneArt.Water.poolOpacity)
        glow.contents = Self.softPicture(VegapunkScenePalette.lampCall, opacity: VegapunkSceneArt.Water.glowOpacity)
        glow.opacity = 0
        for (row, spec) in zip(rows, VegapunkSceneArt.Water.rows) {
            row.fillColor = nil
            row.lineCap = .round
            row.opacity = spec.opacity
        }
        band.fillColor = nil
        band.opacity = VegapunkSceneArt.Water.bandOpacity
        for line in [flecks, callRing, shoreFoam] {
            line.fillColor = nil
            line.lineCap = .round
        }
        flecks.opacity = VegapunkSceneArt.Water.fleckOpacity
        callRing.opacity = 0
        shallows.opacity = Float(VegapunkSceneArt.Shallows.opacity)
        for ripple in ripples {
            ripple.fillColor = nil
            ripple.opacity = 0
        }
    }

    // MARK: Layout

    /// Lays the water out round `geometry`'s orbit, in a sea `geometry.size`
    /// big. A running loop starts again, because its distances changed.
    func layout(_ geometry: VegapunkSceneView.Geometry) {
        size = geometry.size
        unit = geometry.islandSize.width / VegapunkSceneArt.islandBox.width
        // A sea with no room yet has no water to draw: every distance below
        // is a share of the island, and a row's repeat of zero has no end.
        guard unit > 0, size.width > 0, size.height > 0 else {
            unit = 0
            for layer in layers { (layer as? CAShapeLayer)?.path = nil }
            if loopsRunning { setLoops(true, now: CACurrentMediaTime()) }
            return
        }
        let u = unit, centre = geometry.centre
        let water = VegapunkSceneArt.Water.self
        haze.frame = CGRect(origin: .zero, size: size)

        // The rows: each one repeat wider than the sea, so sliding it one
        // repeat to the right brings it back to where it started.
        rowRepeats = []
        for (row, spec) in zip(rows, water.rows) {
            let k: CGFloat = spec.scale * u
            let span: CGFloat = water.rowRepeat * k
            let height: CGFloat = water.rowHeight * k
            rowRepeats.append(span)
            row.frame = CGRect(x: -span, y: centre.y - spec.y * u - height / 2, width: size.width + 2 * span,
                               height: height)
            row.path = Self.swells(seed: spec.seed, scale: k, every: span, width: size.width + 2 * span,
                                   baseline: height / 2)
            row.lineWidth = water.swellWidth * u
        }

        // The light pool and the glow, each a picture over its ellipse.
        let poolCentre = CGPoint(x: centre.x + water.pool.centre.x * u, y: centre.y - water.pool.centre.y * u)
        let poolSize = CGSize(width: 2 * water.pool.radii.width * u, height: 2 * water.pool.radii.height * u)
        let from = CGVector(dx: water.poolDrift.from.x * u, dy: -water.poolDrift.from.y * u)
        poolDrift = CGVector(dx: water.poolDrift.to.x * u - from.dx, dy: -water.poolDrift.to.y * u - from.dy)
        pool.bounds = CGRect(origin: .zero, size: poolSize)
        pool.position = CGPoint(x: poolCentre.x + from.dx, y: poolCentre.y + from.dy)
        glow.bounds = CGRect(x: 0, y: 0, width: 2 * water.glow.radii.width * u, height: 2 * water.glow.radii.height * u)
        glow.position = CGPoint(x: centre.x + water.glow.centre.x * u, y: centre.y - water.glow.centre.y * u)

        // The current band and its flecks on the working lane, and the dots
        // on the inner ring.
        let lane = geometry.lanes[VegapunkSceneModel.Ring.working.rawValue]
        let current = Self.ring(centre: centre, radii: lane)
        band.frame = CGRect(origin: .zero, size: size)
        flecks.frame = band.frame
        band.path = current.path
        flecks.path = current.path
        band.lineWidth = water.bandWidth * u
        flecks.lineWidth = water.fleckWidth * u
        // The flecks flow as fast as a ship sails: in one loop they run as
        // far as a ship does, which is `fleckRepeats` of their pattern.
        let speed: CGFloat = current.length / CGFloat(HelmMotion.Loop.workingLane)
        fleckTravel = speed * CGFloat(HelmMotion.Loop.current)
        let fleck: CGFloat = fleckTravel / water.fleckRepeats
        let fleckShare: CGFloat = water.fleckDash / (water.fleckDash + water.fleckGap)
        flecks.lineDashPattern = [NSNumber(value: Double(fleck * fleckShare)),
                                  NSNumber(value: Double(fleck * (1 - fleckShare)))]
        let inner = Self.ring(centre: centre, radii: geometry.lanes[VegapunkSceneModel.Ring.call.rawValue])
        callRing.frame = band.frame
        callRing.path = inner.path
        callRing.lineWidth = water.callRingWidth * u
        callRing.lineDashPattern = [NSNumber(value: Double(water.callRingDash * u)),
                                    NSNumber(value: Double(water.callRingGap * u))]
        callRingTravel = (water.callRingDash + water.callRingGap) * u * water.callRingRepeats

        // The shallows, their foam and the ripples, on the island's shore.
        let islandOrigin = CGPoint(x: geometry.islandCentre.x - geometry.islandSize.width * VegapunkIslandNode.anchor.x,
                                   y: geometry.islandCentre.y - geometry.islandSize.height * VegapunkIslandNode.anchor.y)
        let island = CGRect(origin: islandOrigin, size: geometry.islandSize)
        let shore = VegapunkSceneArt.Shallows.self
        let middle = VegapunkSceneArt.point(shore.centre.x, shore.centre.y, in: island,
                                            viewBox: VegapunkSceneArt.islandBox)
        Self.ellipse(shallows, centre: middle, radii: CGSize(width: shore.water.width * u, height: shore.water.height * u))
        Self.ellipse(shoreFoam, centre: middle, radii: CGSize(width: shore.foam.width * u, height: shore.foam.height * u))
        shoreFoam.lineWidth = shore.foamWidth * u
        shoreFoam.lineDashPattern = shore.foamDash.map { NSNumber(value: Double($0 * u)) }
        foamTravel = shore.foamDash.reduce(0, +) * u * shore.foamRepeats
        for ripple in ripples {
            Self.ellipse(ripple, centre: middle, radii: CGSize(width: shore.ripple.width * u, height: shore.ripple.height * u))
            ripple.lineWidth = shore.rippleWidth * u
        }
        if loopsRunning { setLoops(true, now: CACurrentMediaTime()) }
    }

    /// `layer` as the ellipse about `centre`: its own box, so it grows and
    /// shrinks about its middle.
    private static func ellipse(_ layer: CAShapeLayer, centre: CGPoint, radii: CGSize) {
        layer.bounds = CGRect(x: 0, y: 0, width: 2 * radii.width, height: 2 * radii.height)
        layer.position = centre
        let samples = ring(centre: CGPoint(x: radii.width, y: radii.height), radii: radii)
        layer.path = samples.path
    }

    /// A ring about `centre`, drawn the way the ships sail (clockwise as the
    /// captain looks), so a dash moved along it runs with them, and its
    /// length.
    static func ring(centre: CGPoint, radii: CGSize) -> (path: CGPath, length: CGFloat) {
        let path = CGMutablePath()
        let steps = VegapunkShipNode.samplesPerTurn
        var length: CGFloat = 0
        var last = VegapunkShipNode.point(0, centre: centre, radii: radii)
        path.move(to: last)
        for step in 1...steps {
            let angle: Double = 360 * Double(step) / Double(steps)
            let next = VegapunkShipNode.point(angle, centre: centre, radii: radii)
            path.addLine(to: next)
            length += hypot(next.x - last.x, next.y - last.y)
            last = next
        }
        path.closeSubpath()
        return (path, length)
    }

    /// One row of swells, `width` long: the board's seven a repeat, scattered
    /// by `seed`, each two shallow humps.
    static func swells(seed: Int, scale k: CGFloat, every span: CGFloat, width: CGFloat, baseline: CGFloat) -> CGPath {
        let water = VegapunkSceneArt.Water.self
        let path = CGMutablePath()
        let repeats = Int((width / span).rounded(.up)) + 1
        for rep in 0..<repeats {
            for index in 0..<water.swellsPerRepeat {
                let across: Int = (index * 151 + seed * 67) % 1000
                let drop: Int = (index * 37 + seed * 13) % 34 - 17
                let x: CGFloat = CGFloat(rep) * span + CGFloat(across) * k
                // The board's y points down.
                let y: CGFloat = baseline - CGFloat(drop) * k
                let half: CGFloat = water.swellLength / 2 * k
                let rise: CGFloat = water.swellRise * k
                path.move(to: CGPoint(x: x, y: y))
                path.addQuadCurve(to: CGPoint(x: x + half, y: y), control: CGPoint(x: x + half / 2, y: y + rise))
                path.addQuadCurve(to: CGPoint(x: x + 2 * half, y: y), control: CGPoint(x: x + 1.5 * half, y: y - rise))
            }
        }
        return path
    }

    /// A soft round light: `color` at `opacity` in the middle, clear at the
    /// edge. Small, because it is soft: the layer stretches it.
    private static func softPicture(_ color: NSColor, opacity: CGFloat) -> CGImage? {
        let side = 128
        let paint = color.usingColorSpace(.sRGB) ?? color
        let colors: [CGColor] = [paint.withAlphaComponent(opacity).cgColor, paint.withAlphaComponent(0).cgColor]
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let gradient = CGGradient(colorsSpace: space, colors: colors as CFArray, locations: [0, 1])
        else { return nil }
        let middle = CGPoint(x: CGFloat(side) / 2, y: CGFloat(side) / 2)
        context.drawRadialGradient(gradient, startCenter: middle, startRadius: 0, endCenter: middle,
                                   endRadius: CGFloat(side) / 2, options: [])
        return context.makeImage()
    }

    // MARK: Paint and state

    /// The theme's paint. A failed read greys the shallows with the island.
    func paint(_ palette: VegapunkScenePalette, greyed: Bool) {
        let tone: (NSColor) -> NSColor = { greyed ? VegapunkSceneArt.grey($0) : $0 }
        // Daylight's gradient wrapper, which DaylightHardening's source guard
        // asks of every `.colors` write.
        HelmMotion.withoutImplicitAnimation {
            haze.colors = [palette.seaC.withAlphaComponent(VegapunkSceneArt.Water.hazeOpacity).cgColor,
                           palette.seaC.withAlphaComponent(0).cgColor]
        }
        HelmMotion.withoutActions {
            for row in rows { row.strokeColor = palette.foam.cgColor }
            band.strokeColor = palette.foamSoft.cgColor
            flecks.strokeColor = palette.foam.cgColor
            callRing.strokeColor = VegapunkScenePalette.lampCall.cgColor
            shallows.fillColor = tone(palette.seaA).cgColor
            shoreFoam.strokeColor = tone(palette.foam).cgColor
            for ripple in ripples { ripple.strokeColor = tone(palette.foam).cgColor }
        }
    }

    /// The glow's opacity for `lit` shore lights: dark while nothing waits
    /// and while the count is not known (GL-14), then warming with every
    /// call up to `Water.glowFull`, the board's `0.25 + 0.75 * calls / 5`.
    nonisolated static func glowLevel(lit: Int?) -> Float {
        guard let lit, lit > 0 else { return 0 }
        let share = Float(min(lit, VegapunkSceneArt.Water.glowFull)) / Float(VegapunkSceneArt.Water.glowFull)
        return 0.25 + 0.75 * share
    }

    /// Shows the calls waiting: the inner ring's dots while a call waits on
    /// it, and the glow for `lit` lights (nil: not known). `animated` eases
    /// each to its new level; otherwise it is there at once.
    func showCalls(waiting: Bool, lit: Int?, animated: Bool, now: CFTimeInterval) {
        let ringLevel: Float = waiting ? VegapunkSceneArt.Water.callRingOpacity : 0
        let glowLevel = Self.glowLevel(lit: lit)
        callWaiting = waiting
        self.lit = lit
        let levels: [(layer: CALayer, level: Float)] = [(callRing, ringLevel), (glow, glowLevel)]
        for (layer, level) in levels where layer.opacity != level {
            let shown = (layer.presentation() ?? layer).opacity
            layer.removeAnimation(forKey: Key.fade)
            layer.opacity = level
            guard animated else { continue }
            let fade = CABasicAnimation(keyPath: "opacity")
            fade.fromValue = shown
            fade.toValue = level
            fade.duration = HelmMotion.Loop.glow
            fade.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            fade.beginTime = now
            fade.preferredFrameRateRange = HelmMotion.Loop.frameRate
            layer.add(fade, forKey: Key.fade)
        }
        if loopsRunning { addCallRingLoop(now: now) }
    }

    // MARK: Loops

    /// Runs the water's loops, or holds every layer at its first frame.
    func setLoops(_ on: Bool, now: CFTimeInterval) {
        for layer in layers {
            for key in Key.loops { layer.removeAnimation(forKey: key) }
        }
        loopsRunning = on
        shallows.opacity = Float(VegapunkSceneArt.Shallows.opacity)
        shallows.transform = CATransform3DIdentity
        for ripple in ripples {
            ripple.opacity = 0
            ripple.transform = CATransform3DIdentity
        }
        guard on, unit > 0 else { return }
        let linear = CAMediaTimingFunction(name: .linear)
        let ease = CAMediaTimingFunction(name: .easeInEaseOut)

        let drift = CABasicAnimation(keyPath: "position")
        drift.isAdditive = true
        drift.fromValue = NSValue(point: .zero)
        drift.toValue = NSValue(point: CGPoint(x: poolDrift.dx, y: poolDrift.dy))
        drift.autoreverses = true
        drift.timingFunction = ease
        pool.add(Self.looping(drift, period: HelmMotion.Loop.lightPool, from: now), forKey: Key.pool)

        for (index, row) in rows.enumerated() where index < rowRepeats.count {
            let slide = CABasicAnimation(keyPath: "position.x")
            slide.isAdditive = true
            slide.fromValue = 0
            slide.toValue = rowRepeats[index]
            slide.timingFunction = linear
            row.add(Self.looping(slide, period: HelmMotion.Loop.swellRows[index], from: now), forKey: Key.swell)
        }

        // Dashes run forward along a line as its phase falls.
        let flow = CABasicAnimation(keyPath: "lineDashPhase")
        flow.fromValue = fleckTravel
        flow.toValue = 0
        flow.timingFunction = linear
        flecks.add(Self.looping(flow, period: HelmMotion.Loop.current, from: now), forKey: Key.current)
        addCallRingLoop(now: now)

        let foam = CABasicAnimation(keyPath: "lineDashPhase")
        foam.fromValue = foamTravel
        foam.toValue = 0
        foam.timingFunction = linear
        shoreFoam.add(Self.looping(foam, period: HelmMotion.Loop.shoreFoam, from: now), forKey: Key.shoreFoam)

        let shore = VegapunkSceneArt.Shallows.self
        let swell = CAKeyframeAnimation(keyPath: "transform.scale")
        swell.values = [1, shore.breath, 1]
        let light = CAKeyframeAnimation(keyPath: "opacity")
        light.values = [shore.breathLight.low, shore.breathLight.high, shore.breathLight.low]
        for part in [swell, light] {
            part.keyTimes = [0, 0.5, 1]
            part.timingFunctions = [ease, ease]
        }
        let breathe = CAAnimationGroup()
        breathe.animations = [swell, light]
        shallows.add(Self.looping(breathe, period: HelmMotion.Loop.shallows, from: now), forKey: Key.shallows)

        let out = CAMediaTimingFunction(name: .easeOut)
        for (index, ripple) in ripples.enumerated() {
            let grow = CABasicAnimation(keyPath: "transform.scale")
            grow.fromValue = 1
            grow.toValue = shore.rippleSpread
            let fade = CABasicAnimation(keyPath: "opacity")
            fade.fromValue = shore.rippleOpacity
            fade.toValue = 0
            let roll = CAAnimationGroup()
            roll.animations = [grow, fade]
            roll.timingFunction = out
            // The second ripple half a ripple behind the first.
            let start = now - HelmMotion.Loop.rippleStagger * Double(index)
            ripple.add(Self.looping(roll, period: HelmMotion.Loop.ripple, from: start), forKey: Key.ripple)
        }
    }

    /// The inner ring's dots run back the other way, only while a call waits
    /// there.
    private func addCallRingLoop(now: CFTimeInterval) {
        callRing.removeAnimation(forKey: Key.callRing)
        guard callWaiting, unit > 0 else { return }
        let back = CABasicAnimation(keyPath: "lineDashPhase")
        back.fromValue = 0
        back.toValue = callRingTravel
        back.timingFunction = CAMediaTimingFunction(name: .linear)
        callRing.add(Self.looping(back, period: HelmMotion.Loop.callRing, from: now), forKey: Key.callRing)
    }

    private static func looping(_ animation: CAAnimation, period: CFTimeInterval,
                                from start: CFTimeInterval) -> CAAnimation {
        animation.duration = period
        animation.repeatCount = .infinity
        animation.isRemovedOnCompletion = false
        animation.beginTime = start
        animation.preferredFrameRateRange = HelmMotion.Loop.frameRate
        return animation
    }
}
