// Grand Line - native macOS app.
//
// Vegapunk, Phase 2: one ship on the sea - its layers, its look, and how it
// sails its lane. `VegapunkSceneView` decides when a ship sails and when it
// holds still. This type draws one ship and moves it.
//
// **The layers.** One container carries the ship's place on its lane, its
// perspective scale (a ship at the front of the orbit is drawn a tenth larger
// than one at the back) and its depth against the island. Inside it, back to
// front:
//
//   - the beacon ring of a ship that needs the captain,
//   - the art group, which turns to face the way the ship sails: a working
//     ship's wake, under the ship's own picture (`VegapunkSceneArt.shipImage`),
//   - the mark of a ship that has stopped or finished: an anchor, a cross or
//     a tick in a dark disc,
//   - the name tag under the hull (the name, and "needs you" under it for a
//     call), or in a small or crowded sea only what the scene keeps of it,
//     and
//   - the corner brackets of the ship whose row is picked in the list, or
//     whose card is pinned.
//
// **Sailing is sampled keyframes**, as the lock screen's lens turns. One turn
// of the lane is `samplesPerTurn` steps of angle, and each step carries the
// place, the scale, the depth and the facing for that angle. The render
// server moves every ship, and the app does no work per frame. The angle at
// any moment is also known exactly from when the ship set off (`angle(at:)`),
// so a ship told to hold still stops where it is drawn, not where its
// animation began, and sails on from there.
//
// **Angles** are degrees: 0 at the right of the orbit and 90 at the front
// (the bottom of the sea, nearest the captain), measured clockwise as the
// captain looks at it. The inner lane sails that way and the outer lane sails
// back, as the study's mock does.

import AppKit

@MainActor
final class VegapunkShipNode {

    /// The ellipse a ship sails, in the sea's coordinates (y up).
    struct Lane: Equatable {
        var centre: CGPoint
        var radii: CGSize
        /// 1 sails clockwise as the captain looks (the inner lane), -1 back.
        var direction: Double
        var period: CFTimeInterval
    }

    enum Key {
        static let place = "sail.place"
        static let scale = "sail.scale"
        static let depth = "sail.depth"
        static let facing = "sail.facing"
        static let wake = "loop.wake"
        static let beacon = "loop.beacon"
        static let sailing = [place, scale, depth]
    }

    /// Steps of angle in one turn of a lane: 2.5 degrees, so a step's chord
    /// strays from the ellipse by well under a tenth of a point.
    nonisolated static let samplesPerTurn = 144
    /// A ship's depth in front of the island and behind it. The island is
    /// at `VegapunkIslandNode.depth`, between the two.
    nonisolated static let frontDepth: CGFloat = 30
    nonisolated static let backDepth: CGFloat = 10
    /// The point of the ship that sits on its lane, in a y-up unit box: the
    /// middle, 62% of the way down (the study's `translate(-50%, -62%)`).
    nonisolated static let anchor = CGPoint(x: 0.5, y: 0.38)
    /// A ship still mid-turn is drawn no thinner than this, so a ship that
    /// holds still never parks edge-on as a sliver.
    static let parkedFacing: CGFloat = 0.6
    /// How sharply a ship turns as it rounds an end of the orbit: its width
    /// follows six times the sine of its angle, clamped (the study's yaw).
    static let turnGain: Double = 6
    static let markDiameter: CGFloat = 15
    static let bracketArm: CGFloat = 9
    static let bracketWidth: CGFloat = 2
    /// The widest a name may run before it is cut in the middle.
    nonisolated static let tagTextWidth: CGFloat = 132
    nonisolated static let tagPadding = CGSize(width: 6, height: 2)
    nonisolated static let tagGap: CGFloat = 2
    /// The beacon ring's scale at the top of its pulse. The sea leaves room
    /// for it (`VegapunkSceneView.reach`).
    nonisolated static let beaconPulse: CGFloat = 1.04

    let id: String
    private(set) var ship: VegapunkShip
    let container = CALayer()
    let artGroup = CALayer()
    let picture = CALayer()
    let wake = CAShapeLayer()
    let ring = CAShapeLayer()
    let markDisc = CAShapeLayer()
    let markIcon = CAShapeLayer()
    let tag = CALayer()
    let tagName = CATextLayer()
    let tagCall = CATextLayer()
    let brackets = CAShapeLayer()

    /// Where on its lane the ship is, as of `sailedFrom` while it sails.
    private(set) var angle: Double
    /// The lane the ship sails, 0 the inner one. A ship that sets out on a
    /// new sea takes the model's (`VegapunkSceneModel.berths`), and a ship
    /// that joins one that sails takes the berth the sea finds it. Either way
    /// it keeps that lane while it is at sea: a re-read that deals the lanes
    /// again moves no ship (`VegapunkSceneView.render`). Moving one kept its
    /// angle and put two ships side by side at one angle, one on each ring
    /// (the captain's report).
    private(set) var laneIndex: Int
    /// When the ship last set off, nil while it holds still.
    private(set) var sailedFrom: CFTimeInterval?
    private(set) var lane: Lane?
    private(set) var width: CGFloat = 0
    private(set) var loopsRunning = false
    private(set) var isLit = false
    /// What the name tag shows.
    enum Tag: Equatable {
        /// The name, and "needs you" under it for a call.
        case full
        /// "needs you" alone: a call in a sea too small for names.
        case callOnly
        /// The name with "needs you" after it, on one line: the chart's, where
        /// a ship has a line's room for its tag.
        case inline
        case hidden
    }
    private(set) var tagMode: Tag = .full
    /// The chart's: the tag hangs over the hull rather than under it, on the
    /// side away from the ship's island.
    private(set) var tagAbove = false
    /// The chart's: where a still ship's tag must stay, in the stage's
    /// coordinates. A long name on a ship by the paper's edge slides along
    /// rather than run off the paper. Nil hangs it centred over the hull.
    private(set) var tagRoom: CGRect?

    init(ship: VegapunkShip, berth: VegapunkSceneModel.Berth? = nil) {
        id = ship.id
        self.ship = ship
        laneIndex = berth?.lane ?? ship.lane
        angle = berth?.angle ?? ship.startAngle
        for layer in [container, artGroup, picture, wake, ring, markDisc, markIcon, tag, tagName, tagCall, brackets] {
            layer.actions = VegapunkSceneView.quietActions
        }
        container.anchorPoint = Self.anchor
        picture.contentsGravity = .resize
        wake.fillColor = nil
        wake.lineCap = .round
        ring.fillColor = nil
        ring.lineWidth = 1.5
        markIcon.fillColor = nil
        markIcon.lineWidth = 1.4
        markIcon.lineCap = .round
        markIcon.lineJoin = .round
        markIcon.strokeColor = NSColor.white.cgColor
        brackets.fillColor = nil
        brackets.lineWidth = Self.bracketWidth
        brackets.strokeColor = NSColor.white.cgColor
        brackets.isHidden = true
        for text in [tagName, tagCall] {
            text.alignmentMode = .center
            // The tag cuts its own name (`fitted`): a text layer asked to
            // truncate an attributed string that does not fit drew nothing
            // at all in this sea's off-screen render.
            text.truncationMode = .none
            text.isWrapped = false
        }
        tag.backgroundColor = VegapunkScenePalette.tag.cgColor
        tag.addSublayer(tagName)
        tag.addSublayer(tagCall)
        artGroup.addSublayer(wake)
        artGroup.addSublayer(picture)
        markDisc.addSublayer(markIcon)
        container.addSublayer(ring)
        container.addSublayer(artGroup)
        container.addSublayer(markDisc)
        container.addSublayer(tag)
        container.addSublayer(brackets)
        applyLook()
    }

    /// The same task, read again: its look, words and colours may have
    /// moved. Its lane and its place on it do not.
    func update(_ ship: VegapunkShip) {
        self.ship = ship
        applyLook()
        layoutTag()
    }

    // MARK: Look

    /// The parts each look shows: the wake for working, the ring for a call,
    /// a mark for a ship that has stopped or finished.
    private func applyLook() {
        wake.isHidden = ship.look != .working
        ring.isHidden = ship.look != .needsYou
        ring.strokeColor = VegapunkScenePalette.lampCall.cgColor
        markDisc.fillColor = VegapunkScenePalette.markDisc.cgColor
        markDisc.isHidden = VegapunkSceneArt.mark(for: ship.look) == nil
        layoutMark()
        tagCall.isHidden = ship.look != .needsYou
    }

    /// The paint that follows the theme: the foam of the wake, and the
    /// picture, which the scene draws and caches.
    func restyle(picture image: CGImage?, palette: VegapunkScenePalette, scale: CGFloat) {
        picture.contents = image
        for layer in [picture, tagName, tagCall] { layer.contentsScale = scale }
        wake.strokeColor = palette.foam.cgColor
        layoutTag()
    }

    // MARK: Place

    /// Sizes the ship for `width` and puts it on `lane`. A sailing ship sails
    /// on from the angle it is at; a still one is placed there.
    func place(on lane: Lane, width: CGFloat, now: CFTimeInterval) {
        let sailing = sailedFrom != nil
        if sailing { angle = angle(at: now) }
        self.lane = lane
        if width != self.width {
            self.width = width
            layoutParts()
        }
        if sailing { startSailing(now: now) } else { holdStill() }
    }

    /// Sets off, or holds still where it is.
    func setSailing(_ sail: Bool, now: CFTimeInterval) {
        guard lane != nil else { return }
        if sail, sailedFrom == nil {
            startSailing(now: now)
        } else if !sail, sailedFrom != nil {
            angle = angle(at: now)
            sailedFrom = nil
            for key in Key.sailing { container.removeAnimation(forKey: key) }
            artGroup.removeAnimation(forKey: Key.facing)
            holdStill()
        }
    }

    var isSailing: Bool { sailedFrom != nil }

    /// The angle the ship is at, at `now`.
    func angle(at now: CFTimeInterval) -> Double {
        guard let from = sailedFrom, let lane else { return angle }
        return Self.normalised(angle + lane.direction * 360 * (now - from) / lane.period)
    }

    /// `angle` is the angle at `now`. Every turn from here is sampled.
    private func startSailing(now: CFTimeInterval) {
        guard let lane else { return }
        let steps = Self.samplesPerTurn
        var places: [NSValue] = [], scales: [NSNumber] = [], facings: [NSNumber] = []
        var depths: [NSNumber] = [], times: [NSNumber] = []
        for step in 0...steps {
            let a = angle + lane.direction * 360 * Double(step) / Double(steps)
            places.append(NSValue(point: Self.point(a, on: lane)))
            scales.append(NSNumber(value: Double(Self.perspective(a))))
            facings.append(NSNumber(value: Double(Self.facing(a, direction: lane.direction))))
            // Discrete: one depth for each step, read at its middle.
            if step < steps { depths.append(NSNumber(value: Double(Self.depth(a + lane.direction * 180 / Double(steps))))) }
            times.append(NSNumber(value: Double(step) / Double(steps)))
        }
        let depth = Self.loop("zPosition", depths, times, period: lane.period, from: now)
        depth.calculationMode = .discrete
        container.add(Self.loop("position", places, times, period: lane.period, from: now), forKey: Key.place)
        container.add(Self.loop("transform.scale", scales, times, period: lane.period, from: now), forKey: Key.scale)
        container.add(depth, forKey: Key.depth)
        artGroup.add(Self.loop("transform.scale.x", facings, times, period: lane.period, from: now), forKey: Key.facing)
        sailedFrom = now
        // The model under the animation is where the ship set off, so a
        // presentation read before the first frame is still on the lane.
        holdStill()
    }

    /// Phase 6: the chart's ship, at anchor at `point`, life size, facing
    /// `facing` (1 keeps the art, which faces left, and -1 mirrors it). It
    /// has no lane, so nothing can set it sailing (`setSailing` needs one).
    func anchor(at point: CGPoint, facing: CGFloat, width: CGFloat, tagAbove: Bool = false,
                tagRoom: CGRect? = nil) {
        self.tagAbove = tagAbove
        self.tagRoom = tagRoom
        sailedFrom = nil
        lane = nil
        for key in Key.sailing { container.removeAnimation(forKey: key) }
        artGroup.removeAnimation(forKey: Key.facing)
        if width != self.width {
            self.width = width
            layoutParts()
        }
        container.position = point
        container.transform = CATransform3DIdentity
        container.zPosition = Self.frontDepth
        artGroup.transform = CATransform3DMakeScale(facing, 1, 1)
        layoutTag()
    }

    /// FA-UI-07: the dome's box. A ship held still on the far half of its
    /// lane is drawn behind the island, and one resting behind the dome lost
    /// its hull and its name under it. A sailing ship still passes behind.
    var keepsClearOf: CGRect?

    /// The model values for `angle`: what the ship shows while it is still.
    private func holdStill() {
        guard let lane else { return }
        applyStill(lane)
        // Measured where it is, so the tag's width counts, then moved along
        // the lane to the nearest angle clear of the dome. The model frames,
        // not `reachFrame`'s presentation: mid-resize the presentation is
        // still where the ship was, and the union of the two spanned half
        // the sea (measured, it moved a ship nowhere near the dome).
        if sailedFrom == nil, let dome = keepsClearOf, !dome.isNull, !container.isHidden,
           let stage = container.superlayer {
            var reach = container.frame
            if !ring.isHidden { reach = reach.union(container.convert(ring.frame, to: stage)) }
            if !tag.isHidden { reach = reach.union(container.convert(tag.frame, to: stage)) }
            reach = reach.offsetBy(dx: -container.position.x, dy: -container.position.y)
            let clear = Self.clearAngle(from: angle, on: lane, reach: reach, avoiding: dome)
            if clear != angle {
                angle = clear
                applyStill(lane)
            }
        }
    }

    /// The nearest angle to `start`, in steps of a sample, at which a ship
    /// whose drawing spans `reach` about its lane point is not behind the
    /// island inside `dome`.
    nonisolated static func clearAngle(from start: Double, on lane: Lane, reach: CGRect,
                                       avoiding dome: CGRect) -> Double {
        func blocked(_ angle: Double) -> Bool {
            // On the near half the ship is drawn over the island.
            guard sin(toRadians(angle)) < 0 else { return false }
            let p = point(angle, on: lane)
            return reach.offsetBy(dx: p.x, dy: p.y).intersects(dome)
        }
        guard blocked(start) else { return start }
        let step: Double = 360 / Double(samplesPerTurn)
        for index in 1...(samplesPerTurn / 2) {
            for candidate in [start + step * Double(index), start - step * Double(index)] {
                let angle = normalised(candidate)
                if !blocked(angle) { return angle }
            }
        }
        return start
    }

    private func applyStill(_ lane: Lane) {
        let scale = Self.perspective(angle)
        container.position = Self.point(angle, on: lane)
        container.transform = CATransform3DMakeScale(scale, scale, 1)
        container.zPosition = Self.depth(angle)
        artGroup.transform = CATransform3DMakeScale(Self.parked(Self.facing(angle, direction: lane.direction),
                                                                direction: lane.direction), 1, 1)
    }

    private static func loop(_ keyPath: String, _ values: [Any], _ times: [NSNumber], period: CFTimeInterval,
                             from start: CFTimeInterval) -> CAKeyframeAnimation {
        let animation = CAKeyframeAnimation(keyPath: keyPath)
        animation.values = values
        animation.keyTimes = times
        animation.duration = period
        animation.repeatCount = .infinity
        animation.calculationMode = .linear
        animation.isRemovedOnCompletion = false
        animation.beginTime = start
        animation.preferredFrameRateRange = HelmMotion.Loop.frameRate
        return animation
    }

    // MARK: The orbit

    /// An orbit angle in degrees, in radians. Every `sin` and `cos` here goes
    /// through this, typed, because `.pi`, `sin` and literal overloads in one
    /// expression grow expensive for Swift 6.1's type checker (CI's compiler).
    nonisolated static func toRadians(_ degrees: Double) -> Double {
        let pi: Double = .pi
        return degrees * pi / 180
    }

    nonisolated static func point(_ angle: Double, on lane: Lane) -> CGPoint {
        point(angle, centre: lane.centre, radii: lane.radii)
    }

    /// The same point on an ellipse of `radii` about `centre`, for a layout
    /// that measures where a ship will be before any lane sails.
    nonisolated static func point(_ angle: Double, centre: CGPoint, radii: CGSize) -> CGPoint {
        let radians = toRadians(angle)
        let x: CGFloat = centre.x + CGFloat(cos(radians)) * radii.width
        let y: CGFloat = centre.y - CGFloat(sin(radians)) * radii.height
        return CGPoint(x: x, y: y)
    }

    /// Nearer is larger: 1 at the front, 0.8 at the back.
    nonisolated static func perspective(_ angle: Double) -> CGFloat {
        let rise = CGFloat(sin(toRadians(angle)))
        return 0.9 + 0.1 * rise
    }

    /// In front of the island on the near half of the orbit, behind it on
    /// the far half.
    static func depth(_ angle: Double) -> CGFloat {
        sin(toRadians(angle)) > 0 ? frontDepth : backDepth
    }

    /// The art faces left. A ship sailing left at the front keeps it, one
    /// sailing right is mirrored, and one rounding an end of the orbit turns
    /// through edge-on.
    static func facing(_ angle: Double, direction: Double) -> CGFloat {
        let turn: Double = sin(toRadians(angle)) * turnGain * direction
        return CGFloat(max(-1, min(1, turn)))
    }

    static func parked(_ facing: CGFloat, direction: Double) -> CGFloat {
        guard abs(facing) < parkedFacing else { return facing }
        let sign: CGFloat = facing == 0 ? (direction < 0 ? -1 : 1) : (facing < 0 ? -1 : 1)
        return sign * parkedFacing
    }

    nonisolated static func normalised(_ angle: Double) -> Double {
        let turned = angle.truncatingRemainder(dividingBy: 360)
        return turned < 0 ? turned + 360 : turned
    }

    // MARK: Loops

    /// Runs the wake's drift and the beacon's pulse, or holds both still.
    func setLoops(_ on: Bool, now: CFTimeInterval) {
        wake.removeAnimation(forKey: Key.wake)
        ring.removeAnimation(forKey: Key.beacon)
        loopsRunning = on
        ring.opacity = 1
        ring.transform = CATransform3DIdentity
        guard on else { return }
        if ship.look == .working, width > 0 {
            let drift = CABasicAnimation(keyPath: "lineDashPhase")
            drift.fromValue = Self.wakeDash * Self.wakeUnit(width) * 4
            drift.toValue = 0
            drift.duration = HelmMotion.Loop.wake
            drift.repeatCount = .infinity
            drift.isRemovedOnCompletion = false
            drift.beginTime = now
            drift.preferredFrameRateRange = HelmMotion.Loop.frameRate
            wake.add(drift, forKey: Key.wake)
        }
        if ship.look == .needsYou {
            let ease = CAMediaTimingFunction(name: .easeInEaseOut)
            let opacity = CAKeyframeAnimation(keyPath: "opacity")
            opacity.values = [0.5, 1, 0.5]
            let scale = CAKeyframeAnimation(keyPath: "transform.scale")
            scale.values = [0.94, Self.beaconPulse, 0.94]
            for part in [opacity, scale] {
                part.keyTimes = [0, 0.5, 1]
                part.timingFunctions = [ease, ease]
            }
            let pulse = CAAnimationGroup()
            pulse.animations = [opacity, scale]
            pulse.duration = HelmMotion.Loop.beacon
            pulse.repeatCount = .infinity
            pulse.isRemovedOnCompletion = false
            pulse.beginTime = now
            pulse.preferredFrameRateRange = HelmMotion.Loop.frameRate
            ring.add(pulse, forKey: Key.beacon)
        }
    }

    // MARK: Lit and tag

    func setLit(_ lit: Bool) {
        isLit = lit
        brackets.isHidden = !lit
    }

    func setTag(_ mode: Tag) {
        let changed = mode != tagMode
        tagMode = mode
        tag.isHidden = mode == .hidden || (mode == .callOnly && ship.look != .needsYou)
        if changed { layoutTag() }
    }

    // MARK: Layout

    var height: CGFloat { width * VegapunkSceneArt.shipBox.height / VegapunkSceneArt.shipBox.width }

    /// The wake's dash, in its drawing's units (the study's `5 5`).
    static let wakeDash: CGFloat = 5
    /// Points per unit of the wake's 40-unit drawing for a ship `width` wide.
    static func wakeUnit(_ width: CGFloat) -> CGFloat {
        width * wakeWidthShare / VegapunkSceneArt.wakeBox.width
    }
    /// The wake's width and place, as shares of the ship's box (the study's
    /// `left:88%; top:58%; width:62%`).
    static let wakeWidthShare: CGFloat = 0.62
    static let wakeOrigin = CGPoint(x: 0.88, y: 0.58)
    /// The beacon ring's diameter and centre, as shares of the ship's box.
    nonisolated static let ringShare: CGFloat = 1.28
    nonisolated static let ringCentreFromTop: CGFloat = 0.46
    /// The mark's place: its right edge past the stern, its top 44% down.
    static let markRight: CGFloat = 1.08
    static let markTop: CGFloat = 0.44
    /// The brackets' reach past the box: top, sides and bottom (the study's
    /// `inset: -10% -12% -6%`).
    nonisolated static let bracketReach = NSEdgeInsets(top: 0.10, left: 0.12, bottom: 0.06, right: 0.12)
    /// How far over the hull a tag drawn above it starts, as a share of the
    /// ship's height: as far as the brackets reach (`bracketReach.top`), so
    /// a lit ship's tag clears them. Nonisolated, so the chart's layout can
    /// leave room for it.
    nonisolated static let tagLift: CGFloat = 0.10

    private func layoutParts() {
        let w = width, h = height
        let pad = VegapunkSceneArt.shipPad(w)
        container.bounds = CGRect(x: 0, y: 0, width: w, height: h)
        artGroup.bounds = CGRect(x: 0, y: 0, width: w + 2 * pad, height: h + 2 * pad)
        artGroup.position = CGPoint(x: w / 2, y: h / 2)
        picture.frame = artGroup.bounds

        let unit = Self.wakeUnit(w)
        let wakeSize = CGSize(width: w * Self.wakeWidthShare,
                              height: w * Self.wakeWidthShare * VegapunkSceneArt.wakeBox.height
                                  / VegapunkSceneArt.wakeBox.width)
        wake.frame = CGRect(x: pad + w * Self.wakeOrigin.x, y: pad + h * (1 - Self.wakeOrigin.y) - wakeSize.height,
                            width: wakeSize.width, height: wakeSize.height)
        wake.path = VegapunkSceneArt.path(VegapunkSceneArt.wake, in: CGRect(origin: .zero, size: wakeSize),
                                          viewBox: VegapunkSceneArt.wakeBox)
        wake.lineWidth = 1.6 * unit
        wake.lineDashPattern = [NSNumber(value: Double(Self.wakeDash * unit)),
                                NSNumber(value: Double(Self.wakeDash * unit))]

        let diameter = w * Self.ringShare
        ring.bounds = CGRect(x: 0, y: 0, width: diameter, height: diameter)
        ring.position = CGPoint(x: w / 2, y: h * (1 - Self.ringCentreFromTop))
        ring.path = CGPath(ellipseIn: ring.bounds.insetBy(dx: ring.lineWidth / 2, dy: ring.lineWidth / 2),
                           transform: nil)

        let reach = Self.bracketReach
        let spanX: CGFloat = 1 + reach.left + reach.right
        let spanY: CGFloat = 1 + reach.top + reach.bottom
        let box = CGRect(x: -w * reach.left, y: -h * reach.bottom, width: w * spanX, height: h * spanY)
        brackets.path = Self.bracketPath(box)
        layoutMark()
        layoutTag()
    }

    private func layoutMark() {
        guard width > 0 else { return }
        let d = Self.markDiameter
        markDisc.frame = CGRect(x: width * Self.markRight - d, y: height * (1 - Self.markTop) - d, width: d, height: d)
        markDisc.path = CGPath(ellipseIn: markDisc.bounds, transform: nil)
        markIcon.frame = markDisc.bounds
        guard let mark = VegapunkSceneArt.mark(for: ship.look) else {
            markIcon.path = nil
            return
        }
        let inner = markDisc.bounds.insetBy(dx: 2.5, dy: 2.5)
        let path = CGMutablePath()
        path.addPath(VegapunkSceneArt.path(mark, in: inner, viewBox: VegapunkSceneArt.markBox))
        if ship.look == .blocked {
            let ring = VegapunkSceneArt.anchorRing
            let centre = VegapunkSceneArt.point(ring.cx, ring.cy, in: inner, viewBox: VegapunkSceneArt.markBox)
            let r = ring.r * inner.width / VegapunkSceneArt.markBox.width
            path.addEllipse(in: CGRect(x: centre.x - r, y: centre.y - r, width: 2 * r, height: 2 * r))
        }
        markIcon.path = path
    }

    /// The tag's two fonts: the name's, and the call's "needs you".
    static var tagNameFont: NSFont { NSFont.systemFont(ofSize: HelmType.scaled(11), weight: .semibold) }
    static var tagCallFont: NSFont { HelmType.kicker() }

    /// The tallest a tag is drawn: a name over "needs you". The sea keeps
    /// this much room under its nearest ships.
    static var tallestTagHeight: CGFloat {
        let name = tagNameFont, call = tagCallFont
        let lines = ceil(name.ascender - name.descender + name.leading) + ceil(call.ascender - call.descender + call.leading)
        return lines + 2 * tagPadding.height
    }

    /// The name tag under the hull: the name, cut in the middle past
    /// `tagTextWidth`, and "needs you" under it for a ship with a call. A
    /// call-only tag drops the name.
    private func layoutTag() {
        let nameFont = Self.tagNameFont
        let callFont = Self.tagCallFont
        let nameAttributes: [NSAttributedString.Key: Any] = [.font: nameFont,
                                                             .foregroundColor: VegapunkScenePalette.tagInk]
        let name = NSAttributedString(string: Self.fitted(ship.label, attributes: nameAttributes,
                                                          width: Self.tagTextWidth),
                                      attributes: nameAttributes)
        let call = NSAttributedString(string: "needs you",
                                      attributes: [.font: callFont, .foregroundColor: VegapunkScenePalette.lampCall])
        tagName.string = name
        tagCall.string = call
        let nameShown = tagMode != .callOnly
        tagName.isHidden = !nameShown
        let nameWidth = nameShown ? min(ceil(name.size().width), Self.tagTextWidth) : 0
        let nameHeight = nameShown ? ceil(nameFont.ascender - nameFont.descender + nameFont.leading) : 0
        let callShown = ship.look == .needsYou
        let callWidth = callShown ? ceil(call.size().width) : 0
        let callHeight = callShown ? ceil(callFont.ascender - callFont.descender + callFont.leading) : 0
        let pad = Self.tagPadding
        let inline = tagMode == .inline && callShown
        let textWidth = inline ? nameWidth + Self.inlineGap + callWidth : max(nameWidth, callWidth)
        let textHeight = inline ? max(nameHeight, callHeight) : nameHeight + callHeight
        let size = CGSize(width: textWidth + 2 * pad.width, height: textHeight + 2 * pad.height)
        tag.bounds = CGRect(origin: .zero, size: size)
        tag.cornerRadius = min(size.height / 2, HelmMetrics.rControl)
        let lifted = height * (1 + Self.tagLift) + Self.tagGap + size.height / 2
        var x = width / 2
        if let room = tagRoom, lane == nil {
            // The container's middle is its position in the stage.
            let left = container.position.x - size.width / 2
            let right = container.position.x + size.width / 2
            x += max(room.minX - left, 0) + min(room.maxX - right, 0)
        }
        tag.position = CGPoint(x: x, y: tagAbove ? lifted : -Self.tagGap - size.height / 2)
        if inline {
            // Side by side, each in the middle of the line.
            tagName.frame = CGRect(x: pad.width, y: ((size.height - nameHeight) / 2).rounded(), width: nameWidth,
                                   height: nameHeight)
            tagCall.frame = CGRect(x: pad.width + nameWidth + Self.inlineGap,
                                   y: ((size.height - callHeight) / 2).rounded(), width: callWidth, height: callHeight)
            return
        }
        tagName.frame = CGRect(x: pad.width, y: size.height - pad.height - nameHeight, width: textWidth,
                               height: nameHeight)
        tagCall.frame = CGRect(x: pad.width, y: pad.height, width: textWidth, height: callHeight)
    }

    /// Between the name and "needs you" on an inline tag.
    static let inlineGap: CGFloat = 6

    /// `text`, cut in the middle with an ellipsis until it is no wider than
    /// `width`: the most of its two ends that fit, the start favoured.
    static func fitted(_ text: String, attributes: [NSAttributedString.Key: Any], width: CGFloat) -> String {
        func measure(_ words: String) -> CGFloat {
            ceil(NSAttributedString(string: words, attributes: attributes).size().width)
        }
        guard measure(text) > width else { return text }
        let characters = Array(text)
        func cut(keeping kept: Int) -> String {
            String(characters.prefix((kept + 1) / 2)) + "\u{2026}" + String(characters.suffix(kept / 2))
        }
        var low = 0, high = characters.count - 1
        while low < high {
            let mid = (low + high + 1) / 2
            if measure(cut(keeping: mid)) <= width { low = mid } else { high = mid - 1 }
        }
        return cut(keeping: low)
    }

    private static func bracketPath(_ box: CGRect) -> CGPath {
        let path = CGMutablePath()
        let arm = bracketArm
        for (corner, dx, dy) in [(CGPoint(x: box.minX, y: box.maxY), arm, -arm),
                                 (CGPoint(x: box.maxX, y: box.maxY), -arm, -arm),
                                 (CGPoint(x: box.minX, y: box.minY), arm, arm),
                                 (CGPoint(x: box.maxX, y: box.minY), -arm, arm)] {
            path.move(to: CGPoint(x: corner.x + dx, y: corner.y))
            path.addLine(to: corner)
            path.addLine(to: CGPoint(x: corner.x, y: corner.y + dy))
        }
        return path
    }

    // MARK: Hit testing

    /// Where the ship is drawn now, in the sea's coordinates: the moving
    /// ship's presentation, or the still ship's model.
    var drawnFrame: CGRect { (container.presentation() ?? container).frame }

    /// Everything the ship draws, where it is drawn: its hull, its ring for
    /// a call and its tag. A card beside the ship keeps clear of all of it,
    /// because the tag is wider than the hull: beside the hull alone, a
    /// pinned card covered the end of its own ship's name (measured, a render
    /// of the full page). A ship with a card is held still, so its model
    /// frames are where it is drawn.
    var reachFrame: CGRect {
        guard !container.isHidden, let stage = container.superlayer else { return drawnFrame }
        var frame = drawnFrame
        if !ring.isHidden { frame = frame.union(container.convert(ring.frame, to: stage)) }
        if !tag.isHidden { frame = frame.union(container.convert(tag.frame, to: stage)) }
        return frame
    }

    #if FM_SELFTESTS
    /// The tag's frame where its ship is drawn, nil while it is not shown.
    var debugTagFrame: CGRect? {
        guard !tag.isHidden, !container.isHidden, let stage = container.superlayer else { return nil }
        return container.convert(tag.frame, to: stage)
    }

    var debugReachFrame: CGRect { reachFrame }
    #endif

    var drawnDepth: CGFloat { (container.presentation() ?? container).zPosition }
}
