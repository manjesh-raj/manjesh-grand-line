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
//   - the art group, which shows the ship from the way it sails: a working
//     ship's wake, shortened as the ship turns end on, under the ship's own
//     picture for its heading (`VegapunkShipTurns`, FA-UX-14), mirrored for a
//     ship heading right,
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
// place, the scale, the depth and the picture for that angle's heading. The render
// server moves every ship, and the app does no work per frame. The angle at
// any moment is also known exactly from when the ship set off (`angle(at:)`),
// so a ship told to hold still stops where it is drawn, not where its
// animation began, and sails on from there.
//
// **Angles** are degrees: 0 at the right of the orbit and 90 at the front
// (the bottom of the sea, nearest the captain), measured clockwise as the
// captain looks at it. The working lane sails that way, as option A's mock
// does.
//
// **Moving between places is one transit** (the water-flow board's option A).
// A ship whose state changes sails from where it is drawn to its new berth,
// a new ship sails in from the edge of the sea on a spiral, and a ship whose
// crewmate has gone spirals out and fades. Each is one set of sampled
// keyframes (`transitSamples` steps) on the same place, scale, depth and
// picture keys a sailing ship runs, plus its opacity, worked out from the
// board's own poses (`Transit.pose`). A ship bound for the working lane meets
// it where its berth will have sailed to by then, and its turn of the lane is
// queued to begin the moment the transit ends, so the hand-over has no seam.
// The model under a transit is already where the ship is going, so whatever
// stops the transit early leaves the ship at its new place: Reduce Motion
// shows a change of state as a jump.
//
// **The lamp's reflection** (option D): five bars in the water under the
// lamp, coloured by it, which follow the lamp along the hull as the ship
// turns (`Key.lamp`) and shimmer while the sea's loops run.

import AppKit

@MainActor
final class VegapunkShipNode {

    /// The ellipse a ship sails, in the sea's coordinates (y up).
    struct Lane: Equatable {
        var centre: CGPoint
        var radii: CGSize
        /// 1 sails clockwise as the captain looks (every ring of the sea), -1
        /// back.
        var direction: Double
        var period: CFTimeInterval
    }

    enum Key {
        static let place = "sail.place"
        static let scale = "sail.scale"
        static let depth = "sail.depth"
        static let facing = "sail.facing"
        /// FA-UX-14: the picture for each heading, and the wake's length.
        static let turn = "sail.turn"
        static let wakeTurn = "sail.wake"
        /// Option D: the reflection following the lamp along the hull.
        static let lamp = "sail.lamp"
        static let wake = "loop.wake"
        static let beacon = "loop.beacon"
        static let shimmer = "loop.shimmer"
        /// Option A: one move between places, on the same layers and key
        /// paths as sailing, plus the ship's opacity.
        static let movePlace = "move.place"
        static let moveScale = "move.scale"
        static let moveDepth = "move.depth"
        static let moveFade = "move.fade"
        static let moveFacing = "move.facing"
        static let moveTurn = "move.turn"
        static let moveWake = "move.wake"
        static let moveLamp = "move.lamp"
        static let sailing = [place, scale, depth]
        static let transit = [movePlace, moveScale, moveDepth, moveFade, moveFacing, moveTurn, moveWake, moveLamp]
        /// Every key a sailing or moving ship runs, so nothing else moves a
        /// ship. These are the keys that keep running under Low Power Mode.
        static let orbit = sailing + [facing, turn, wakeTurn, lamp] + transit
    }

    /// Where a ship is round the orbit's centre: the ellipse it is on, its
    /// angle there, how fast that angle moves (degrees a second, signed, for
    /// a ship sailing the lane) and how opaque the ship is.
    struct Polar: Equatable, Sendable {
        var radii: CGSize
        var angle: Double
        var speed: Double = 0
        var alpha: CGFloat = 1
    }

    /// One move between places, from option A's mock: from where the ship is
    /// drawn to its new berth (`move`), in from the edge of the sea
    /// (`arrive`), or spiralling out from where it is and fading (`leave`).
    struct Transit: Equatable, Sendable {
        enum Kind: Equatable, Sendable { case move, arrive, leave }
        let kind: Kind
        let start: CFTimeInterval
        let duration: CFTimeInterval
        let from: Polar
        /// Where it is going, moving on at `to.speed` for a lane berth. The
        /// same as `from` for a leave.
        let to: Polar

        var end: CFTimeInterval { start + duration }

        /// Where the ship is `elapsed` seconds in. A move or an arrival
        /// blends the angle and the radii from where the ship set out to
        /// where its berth is at that moment, eased. A move blends its
        /// opacity too (a leaving ship that turns round comes back into
        /// sight); an arrival fades in over its first `arrivalFade` and is
        /// whole after that, as the board's entry is. A leave turns `leaveTurn` degrees on
        /// while its ring widens by `leaveSpread`, and fades out over its
        /// last three sevenths.
        func pose(at elapsed: Double) -> Polar {
            let t: Double = min(max(elapsed, 0), duration)
            let u: Double = VegapunkShipNode.smooth(t / duration)
            if kind == .leave {
                let turn: Double = from.speed < 0 ? -VegapunkShipNode.leaveTurn : VegapunkShipNode.leaveTurn
                let spread: CGFloat = 1 + VegapunkShipNode.leaveSpread * CGFloat(u)
                let fadeFrom: Double = duration * VegapunkShipNode.leaveFade.from
                let fadeOver: Double = duration * VegapunkShipNode.leaveFade.over
                let fade: Double = 1 - VegapunkShipNode.smooth((t - fadeFrom) / fadeOver)
                return Polar(radii: CGSize(width: from.radii.width * spread, height: from.radii.height * spread),
                             angle: VegapunkShipNode.normalised(from.angle + turn * u), speed: 0,
                             alpha: from.alpha * CGFloat(fade))
            }
            let fromAngle: Double = from.angle + from.speed * t
            let toAngle: Double = to.angle + to.speed * t
            let first: Double = VegapunkShipNode.signed(to.angle - from.angle)
            var apart: Double = VegapunkShipNode.signed(toAngle - fromAngle)
            // The way round it set out on, even as both ends move.
            while apart - first > 180 { apart -= 360 }
            while apart - first < -180 { apart += 360 }
            let share = CGFloat(u)
            let radii = CGSize(width: from.radii.width + (to.radii.width - from.radii.width) * share,
                               height: from.radii.height + (to.radii.height - from.radii.height) * share)
            var alpha: CGFloat = from.alpha + (to.alpha - from.alpha) * share
            if kind == .arrive {
                let fadeIn: Double = VegapunkShipNode.smooth(t / (duration * VegapunkShipNode.arrivalFade))
                alpha = min(to.alpha, CGFloat(fadeIn))
            }
            return Polar(radii: radii, angle: VegapunkShipNode.normalised(fromAngle + apart * u), speed: 0,
                         alpha: alpha)
        }
    }

    /// Steps of time in one transit: the board's "about 60 samples".
    nonisolated static let transitSamples = 60
    /// Where a new ship sets out: off the back right of the sea, at this
    /// many times the working lane's radii, unseen (the board's entry).
    nonisolated static let entryAngle: Double = 322
    nonisolated static let entrySpread: CGFloat = 2.6
    /// The share of an arrival over which the ship fades in.
    nonisolated static let arrivalFade: Double = 0.3
    /// How far a leaving ship turns on, how much its ring widens, and when
    /// (as shares of the leave) it starts to fade and for how long.
    nonisolated static let leaveTurn: Double = 58
    nonisolated static let leaveSpread: CGFloat = 2.4
    nonisolated static let leaveFade: (from: Double, over: Double) = (4.0 / 7.0, 3.0 / 7.0)
    /// The shares of a transit over which the picture turns from the
    /// heading it showed to the way it moves, and at the end to the heading
    /// its berth shows, so the picture never jumps at either end.
    nonisolated static let headingEase: (start: Double, end: Double) = (0.15, 0.25)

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
    /// A ship that holds still turns no nearer end on than this: the cosine
    /// of its heading is at least this much, so it rests with its side to
    /// the captain and its name under the length of its hull.
    nonisolated static let parkedFacing: CGFloat = 0.6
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
    /// The wake's own turn: it shortens towards the stern as the ship's
    /// length does, seen nearer end on.
    let wakeTurn = CALayer()
    let wake = CAShapeLayer()
    let ring = CAShapeLayer()
    let markDisc = CAShapeLayer()
    let markIcon = CAShapeLayer()
    let tag = CALayer()
    let tagName = CATextLayer()
    let tagCall = CATextLayer()
    let brackets = CAShapeLayer()
    /// Option D: the lamp's reflection in the water, five bars under the
    /// lamp, inside the art group so it mirrors with the picture.
    let reflection = CALayer()
    let reflectionBars = (0..<VegapunkSceneArt.Reflection.bars).map { _ in CALayer() }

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
    /// The berth family the ship lies at (`VegapunkSceneModel.Mooring`). The
    /// sea moves a ship when its look's mooring is not this one.
    private(set) var mooring: VegapunkSceneModel.Mooring
    /// The move under way, if any. It is over once its end has passed.
    private(set) var transit: Transit?
    /// The headings the transit's pictures show, one a step.
    private var transitHeadings: [Double] = []
    /// When the ship last set off, nil while it holds still. Later than now
    /// while a transit carries it to the lane: its turn is queued from then.
    private(set) var sailedFrom: CFTimeInterval?
    private(set) var lane: Lane?
    private(set) var width: CGFloat = 0
    /// The ship's pictures, from the scene's cache.
    private(set) var turns: VegapunkShipTurns?
    /// The heading a still ship shows (the sailing one's is in its keyframes),
    /// 180 until the ship has been placed.
    private(set) var heading: Double = 180
    private var placed = false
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
        mooring = VegapunkSceneModel.mooring(for: ship.look)
        for layer in [container, artGroup, picture, wakeTurn, wake, ring, markDisc, markIcon, tag, tagName, tagCall,
                      brackets, reflection] {
            layer.actions = VegapunkSceneView.quietActions
        }
        for bar in reflectionBars {
            bar.actions = VegapunkSceneView.quietActions
            reflection.addSublayer(bar)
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
        wakeTurn.addSublayer(wake)
        artGroup.addSublayer(reflection)
        artGroup.addSublayer(wakeTurn)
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
        let lamp = VegapunkScenePalette.lamp(for: ship.look)
        reflection.isHidden = lampX(heading: heading) == nil
        for bar in reflectionBars { bar.backgroundColor = lamp?.cgColor }
        placeReflection(heading: heading)
    }

    /// The lamp's place across the art group at `heading`, in points, nil
    /// for a ship that carries no lamp. The picture for a heading to the
    /// right is its twin's, mirrored, so this is the twin's lamp.
    private func lampX(heading: Double) -> CGFloat? {
        guard let x = VegapunkShipModel.lampX(effort: ship.effort, look: ship.look, heading: Self.twin(heading))
        else { return nil }
        let pad = VegapunkSceneArt.shipPad(width)
        return pad + x * width / VegapunkSceneArt.shipBox.width
    }

    private func placeReflection(heading: Double) {
        guard width > 0, let x = lampX(heading: heading) else { return }
        reflection.position = CGPoint(x: x, y: reflection.position.y)
    }

    /// The heading whose picture shows `heading`: itself for a bow pointing
    /// left, else its mirror image (`VegapunkShipTurns.pose`).
    nonisolated static func twin(_ heading: Double) -> Double {
        let h = normalised(heading)
        return h >= 90 && h <= 270 ? h : normalised(180 - h)
    }

    /// The paint that follows the theme: the foam of the wake, and the
    /// pictures, which the scene draws and caches. A sailing ship's keyframes
    /// are drawn again with the new pictures, from where it set off.
    func restyle(turns: VegapunkShipTurns, palette: VegapunkScenePalette, scale: CGFloat) {
        self.turns = turns
        for layer in [picture, tagName, tagCall] { layer.contentsScale = scale }
        wake.strokeColor = palette.foam.cgColor
        if placed { show(heading: heading) }
        if let from = sailedFrom, let lane { addTurns(lane, from: from) }
        if let transit, !transitHeadings.isEmpty { addTransitTurns(transit) }
        layoutTag()
    }

    /// The still ship's picture for `heading`, mirrored for a ship heading
    /// right, and its wake's length.
    private func show(heading: Double) {
        self.heading = heading
        placed = true
        let pose = VegapunkShipTurns.pose(heading)
        picture.contents = turns?.image(pose.index)
        artGroup.transform = CATransform3DMakeScale(pose.mirrored ? -1 : 1, 1, 1)
        wakeTurn.transform = CATransform3DMakeScale(CGFloat(Self.wakeLength(heading)), 1, 1)
        placeReflection(heading: heading)
    }

    private func stopTurning() {
        artGroup.removeAnimation(forKey: Key.facing)
        picture.removeAnimation(forKey: Key.turn)
        wakeTurn.removeAnimation(forKey: Key.wakeTurn)
        reflection.removeAnimation(forKey: Key.lamp)
    }

    /// The pictures of every heading through a turn of `lane` from `angle`,
    /// as keyframes that began at `start`: each step's picture, its mirror
    /// (read at the step's middle, so it flips where the heading is end on)
    /// and the wake's length. The pictures cross-fade from step to step.
    private func addTurns(_ lane: Lane, from start: CFTimeInterval) {
        guard let turns else {
            stopTurning()
            return
        }
        // Until every picture is drawn (off the main thread) the ship keeps
        // the turn it was showing, after a theme change, or else sails with
        // its still picture, and the turn starts when they are ready.
        guard turns.isComplete else {
            if picture.animation(forKey: Key.turn) == nil { stopTurning() }
            turns.drawAll { [weak self, weak turns] in
                guard let self, let turns, self.turns === turns, let from = self.sailedFrom, let lane = self.lane
                else { return }
                self.addTurns(lane, from: from)
            }
            return
        }
        stopTurning()
        let steps = Self.samplesPerTurn
        var images: [Any] = [], mirrors: [NSNumber] = [], wakes: [NSNumber] = [], times: [NSNumber] = []
        var lamps: [NSNumber] = []
        for step in 0...steps {
            let a: Double = angle + lane.direction * 360 * Double(step) / Double(steps)
            let heading = Self.heading(a, direction: lane.direction)
            if let image = turns.image(VegapunkShipTurns.pose(heading).index) { images.append(image) }
            wakes.append(NSNumber(value: Self.wakeLength(heading)))
            if let x = lampX(heading: heading) { lamps.append(NSNumber(value: Double(x))) }
            if step < steps {
                let middle = Self.heading(a + lane.direction * 180 / Double(steps), direction: lane.direction)
                mirrors.append(NSNumber(value: VegapunkShipTurns.pose(middle).mirrored ? -1.0 : 1.0))
            }
            times.append(NSNumber(value: Double(step) / Double(steps)))
        }
        let mirror = Self.loop("transform.scale.x", mirrors, times, period: lane.period, from: start)
        mirror.calculationMode = .discrete
        artGroup.add(mirror, forKey: Key.facing)
        wakeTurn.add(Self.loop("transform.scale.x", wakes, times, period: lane.period, from: start),
                     forKey: Key.wakeTurn)
        if images.count == times.count {
            picture.add(Self.loop("contents", images, times, period: lane.period, from: start), forKey: Key.turn)
        }
        if lamps.count == times.count {
            reflection.add(Self.loop("position.x", lamps, times, period: lane.period, from: start), forKey: Key.lamp)
        }
    }

    // MARK: Place

    /// Sizes the ship for `width` and puts it on `lane`. A sailing ship sails
    /// on from the angle it is at; a still one is placed there. A move under
    /// way carries on while nothing about its lane changed, and otherwise
    /// ends at once where it was going.
    func place(on lane: Lane, width: CGFloat, now: CFTimeInterval) {
        if let transit, now < transit.end {
            if lane == self.lane, width == self.width { return }
            finishTransit(now: now)
        }
        let sailing = sailedFrom != nil
        if sailing { angle = angle(at: now) }
        self.lane = lane
        if width != self.width {
            self.width = width
            layoutParts()
        }
        if sailing { startSailing(now: now) } else { holdStill() }
    }

    /// Sets off, or holds still where it is. While a transit carries the
    /// ship to the lane, its turn is queued from the transit's end, or taken
    /// off the queue, and the transit carries on either way.
    func setSailing(_ sail: Bool, now: CFTimeInterval) {
        guard lane != nil else { return }
        if let transit, now < transit.end {
            guard transit.kind != .leave, transit.to.speed != 0 else { return }
            if sail, sailedFrom == nil {
                startSailing(now: transit.end)
            } else if !sail, sailedFrom != nil {
                sailedFrom = nil
                for key in Key.sailing { container.removeAnimation(forKey: key) }
                stopTurning()
            }
            return
        }
        if sail, sailedFrom == nil {
            startSailing(now: now)
        } else if !sail, sailedFrom != nil {
            angle = angle(at: now)
            sailedFrom = nil
            for key in Key.sailing { container.removeAnimation(forKey: key) }
            stopTurning()
            holdStill()
        }
    }

    var isSailing: Bool { sailedFrom != nil }

    /// A transit is carrying the ship at `now`.
    func isMoving(at now: CFTimeInterval) -> Bool { transit.map { now < $0.end } ?? false }

    /// Where the ship is drawn at `now`, round the orbit's centre: on its
    /// transit, on its lane as it sails, or at its berth.
    func polar(at now: CFTimeInterval) -> Polar? {
        guard let lane else { return nil }
        if let transit, now < transit.end { return transit.pose(at: now - transit.start) }
        if let from = sailedFrom, now >= from {
            return Polar(radii: lane.radii, angle: angle(at: now), speed: lane.direction * 360 / lane.period)
        }
        return Polar(radii: lane.radii, angle: angle, speed: 0, alpha: CGFloat(container.opacity))
    }

    // MARK: Moving between places

    /// Puts the ship at `berth` on `lane`, the place its look's `mooring`
    /// gives it. Animated, it sails there in one transit from where it is
    /// drawn at `now`, or from `entry` for a ship that is new to the sea;
    /// otherwise it is there at once. `sails` says the berth is on the
    /// working lane, which moves on while the ship is under way.
    func move(to berth: VegapunkSceneModel.Berth, on lane: Lane?, mooring: VegapunkSceneModel.Mooring, sails: Bool,
              animated: Bool, entry: Polar? = nil, now: CFTimeInterval) {
        guard let lane else {
            // Not placed yet: the sea places it at its berth when it lays out.
            self.mooring = mooring
            laneIndex = berth.lane
            angle = berth.angle
            return
        }
        let from = entry ?? polar(at: now)
        let shown: Double? = entry == nil ? shownHeading(at: now) : nil
        removeTransitAnimations()
        transit = nil
        for key in Key.sailing { container.removeAnimation(forKey: key) }
        stopTurning()
        sailedFrom = nil
        self.mooring = mooring
        laneIndex = berth.lane
        self.lane = lane
        angle = berth.angle
        container.opacity = 1
        guard animated, let from, width > 0 else {
            holdStill()
            return
        }
        let duration = entry == nil ? HelmMotion.Loop.transit : HelmMotion.Loop.arrival
        let speed: Double = sails ? lane.direction * 360 / lane.period : 0
        // A still berth is measured clear of the dome first, so the ship
        // sails to where it will rest.
        if !sails { holdStill() }
        let to = Polar(radii: lane.radii, angle: angle, speed: speed)
        let move = Transit(kind: entry == nil ? .move : .arrive, start: now, duration: duration, from: from, to: to)
        if sails {
            // It meets the lane where its berth will have sailed to by then.
            angle = Self.normalised(angle + speed * duration)
            applyStill(lane)
        }
        transit = move
        addTransit(move, sails: sails, from: shown)
    }

    /// The heading the ship shows at `now`: its transit's, its lane's as it
    /// sails, or its still picture's.
    private func shownHeading(at now: CFTimeInterval) -> Double {
        if let transit, now < transit.end, transitHeadings.count == Self.transitSamples + 1 {
            let share: Double = (now - transit.start) / transit.duration
            let step = Int((share * Double(Self.transitSamples)).rounded())
            return transitHeadings[min(max(step, 0), Self.transitSamples)]
        }
        if let from = sailedFrom, now >= from, let lane {
            return Self.heading(angle(at: now), direction: lane.direction)
        }
        return heading
    }

    /// Spirals out from where the ship is drawn and fades. Returns when the
    /// leave ends, nil for a ship that was never placed, which the sea takes
    /// off at once.
    func leave(now: CFTimeInterval) -> CFTimeInterval? {
        guard let lane, width > 0, let from = polar(at: now) else { return nil }
        let shown = shownHeading(at: now)
        removeTransitAnimations()
        for key in Key.sailing { container.removeAnimation(forKey: key) }
        stopTurning()
        sailedFrom = nil
        let move = Transit(kind: .leave, start: now, duration: HelmMotion.Loop.departure, from: from, to: from)
        transit = move
        // The model is where the leave ends: gone.
        let last = move.pose(at: move.duration)
        container.position = Self.point(last.angle, centre: lane.centre, radii: last.radii)
        container.opacity = 0
        addTransit(move, sails: false, from: shown)
        return move.end
    }

    /// Ends a transit at once, with the ship where it was going: what Reduce
    /// Motion and a change of size show. A turn queued for its end is taken
    /// off the queue, so the sea sets the ship sailing from its berth now.
    func finishTransit(now: CFTimeInterval) {
        guard transit != nil else { return }
        removeTransitAnimations()
        transit = nil
        transitHeadings = []
        if let from = sailedFrom, from > now {
            sailedFrom = nil
            for key in Key.sailing { container.removeAnimation(forKey: key) }
            stopTurning()
        }
        if lane != nil, container.opacity > 0 { holdStill() }
    }

    private func removeTransitAnimations() {
        for key in [Key.movePlace, Key.moveScale, Key.moveDepth, Key.moveFade] { container.removeAnimation(forKey: key) }
        artGroup.removeAnimation(forKey: Key.moveFacing)
        picture.removeAnimation(forKey: Key.moveTurn)
        wakeTurn.removeAnimation(forKey: Key.moveWake)
        reflection.removeAnimation(forKey: Key.moveLamp)
    }

    /// `move`'s keyframes: place, scale, depth (read at each step's middle)
    /// and opacity, then the pictures for the way the ship faces.
    private func addTransit(_ move: Transit, sails: Bool, from start: Double?) {
        guard let lane else { return }
        let steps = Self.transitSamples
        var places: [NSValue] = [], scales: [NSNumber] = [], fades: [NSNumber] = [], times: [NSNumber] = []
        var depths: [NSNumber] = [], points: [CGPoint] = [], poses: [Polar] = []
        for step in 0...steps {
            let pose = move.pose(at: move.duration * Double(step) / Double(steps))
            let point = Self.point(pose.angle, centre: lane.centre, radii: pose.radii)
            poses.append(pose)
            points.append(point)
            places.append(NSValue(point: point))
            scales.append(NSNumber(value: Double(Self.perspective(pose.angle))))
            fades.append(NSNumber(value: Double(pose.alpha)))
            times.append(NSNumber(value: Double(step) / Double(steps)))
            if step < steps {
                let middle = move.pose(at: move.duration * (Double(step) + 0.5) / Double(steps))
                depths.append(NSNumber(value: Double(Self.depth(middle.angle))))
            }
        }
        let depth = Self.transitAnimation("zPosition", depths, times, move)
        depth.calculationMode = .discrete
        container.add(Self.transitAnimation("position", places, times, move), forKey: Key.movePlace)
        container.add(Self.transitAnimation("transform.scale", scales, times, move), forKey: Key.moveScale)
        container.add(depth, forKey: Key.moveDepth)
        container.add(Self.transitAnimation("opacity", fades, times, move), forKey: Key.moveFade)
        let finalAngle = poses.last?.angle ?? angle
        let lanes = Self.heading(finalAngle, direction: lane.direction)
        let end: Double? = move.kind == .leave ? nil : (sails ? lanes : Self.parked(lanes))
        transitHeadings = Self.headings(along: points, poses: poses, from: start, to: end)
        addTransitTurns(move)
    }

    /// The way a ship faces at each step of a transit: the way it moves, eased
    /// in from `start`, the heading it showed, and out to `end`, the heading
    /// its berth shows (none for a leave, which fades out as it goes).
    nonisolated static func headings(along points: [CGPoint], poses: [Polar], from start: Double?,
                                     to end: Double?) -> [Double] {
        guard points.count > 1, points.count == poses.count else { return points.map { _ in start ?? 180 } }
        var raw: [Double] = []
        var last: Double = start ?? 180
        for index in points.indices {
            let a = index + 1 < points.count ? points[index] : points[index - 1]
            let b = index + 1 < points.count ? points[index + 1] : points[index]
            let radii = poses[index].radii
            let dx: Double = Double(b.x - a.x) / Double(max(radii.width, 1))
            // Towards the captain is down the sea, y falling.
            let dy: Double = Double(a.y - b.y) / Double(max(radii.height, 1))
            if abs(dx) + abs(dy) > 1e-6 {
                let pi: Double = .pi
                last = normalised(atan2(dy, dx) * 180 / pi)
            }
            raw.append(last)
        }
        let count = Double(points.count - 1)
        return raw.enumerated().map { index, moving -> Double in
            let share: Double = Double(index) / count
            var heading: Double = moving
            if let start { heading = blend(start, moving, smooth(share / headingEase.start)) }
            if let end {
                let intoEnd: Double = smooth((share - (1 - headingEase.end)) / headingEase.end)
                heading = blend(heading, end, intoEnd)
            }
            return heading
        }
    }

    /// The pictures for a transit's headings, as the lane's turns are: each
    /// step's picture, its mirror (read at the step's middle), the wake's
    /// length and the lamp's place. Drawn off the main thread first when the
    /// ship's pictures are not all drawn yet.
    private func addTransitTurns(_ move: Transit) {
        guard let turns, transitHeadings.count == Self.transitSamples + 1 else { return }
        guard turns.isComplete else {
            turns.drawAll { [weak self, weak turns] in
                guard let self, let turns, self.turns === turns, let transit = self.transit,
                      transit == move, CACurrentMediaTime() < transit.end else { return }
                self.addTransitTurns(transit)
            }
            return
        }
        artGroup.removeAnimation(forKey: Key.moveFacing)
        picture.removeAnimation(forKey: Key.moveTurn)
        wakeTurn.removeAnimation(forKey: Key.moveWake)
        reflection.removeAnimation(forKey: Key.moveLamp)
        let steps = Self.transitSamples
        var images: [Any] = [], mirrors: [NSNumber] = [], wakes: [NSNumber] = [], lamps: [NSNumber] = []
        var times: [NSNumber] = []
        for (step, heading) in transitHeadings.enumerated() {
            if let image = turns.image(VegapunkShipTurns.pose(heading).index) { images.append(image) }
            wakes.append(NSNumber(value: Self.wakeLength(heading)))
            if let x = lampX(heading: heading) { lamps.append(NSNumber(value: Double(x))) }
            if step < steps {
                let middle = Self.blend(heading, transitHeadings[step + 1], 0.5)
                mirrors.append(NSNumber(value: VegapunkShipTurns.pose(middle).mirrored ? -1.0 : 1.0))
            }
            times.append(NSNumber(value: Double(step) / Double(steps)))
        }
        let mirror = Self.transitAnimation("transform.scale.x", mirrors, times, move)
        mirror.calculationMode = .discrete
        artGroup.add(mirror, forKey: Key.moveFacing)
        wakeTurn.add(Self.transitAnimation("transform.scale.x", wakes, times, move), forKey: Key.moveWake)
        if images.count == times.count {
            picture.add(Self.transitAnimation("contents", images, times, move), forKey: Key.moveTurn)
        }
        if lamps.count == times.count {
            reflection.add(Self.transitAnimation("position.x", lamps, times, move), forKey: Key.moveLamp)
        }
    }

    /// One of a transit's keyframe animations: once, from its start.
    private static func transitAnimation(_ keyPath: String, _ values: [Any], _ times: [NSNumber],
                                         _ move: Transit) -> CAKeyframeAnimation {
        let animation = CAKeyframeAnimation(keyPath: keyPath)
        animation.values = values
        animation.keyTimes = times
        let period = move.duration
        animation.duration = period
        animation.calculationMode = .linear
        animation.beginTime = move.start
        animation.preferredFrameRateRange = HelmMotion.Loop.frameRate
        return animation
    }

    /// `u` of the way from `a` to `b`, round the shorter way, in degrees.
    nonisolated static func blend(_ a: Double, _ b: Double, _ u: Double) -> Double {
        normalised(a + signed(b - a) * u)
    }

    /// An angle in degrees, from -180 up to 180.
    nonisolated static func signed(_ angle: Double) -> Double {
        normalised(angle + 180) - 180
    }

    /// Smoothstep: 0 to 1 over 0 to 1, easing in and out (the board's `smooth`).
    nonisolated static func smooth(_ u: Double) -> Double {
        let x: Double = min(max(u, 0), 1)
        return x * x * (3 - 2 * x)
    }

    /// The angle the ship is at, at `now`.
    func angle(at now: CFTimeInterval) -> Double {
        guard let from = sailedFrom, let lane else { return angle }
        return Self.normalised(angle + lane.direction * 360 * (now - from) / lane.period)
    }

    /// `angle` is the angle at `now`. Every turn from here is sampled.
    private func startSailing(now: CFTimeInterval) {
        guard let lane else { return }
        let steps = Self.samplesPerTurn
        var places: [NSValue] = [], scales: [NSNumber] = []
        var depths: [NSNumber] = [], times: [NSNumber] = []
        for step in 0...steps {
            let a = angle + lane.direction * 360 * Double(step) / Double(steps)
            places.append(NSValue(point: Self.point(a, on: lane)))
            scales.append(NSNumber(value: Double(Self.perspective(a))))
            // Discrete: one depth for each step, read at its middle.
            if step < steps { depths.append(NSNumber(value: Double(Self.depth(a + lane.direction * 180 / Double(steps))))) }
            times.append(NSNumber(value: Double(step) / Double(steps)))
        }
        let depth = Self.loop("zPosition", depths, times, period: lane.period, from: now)
        depth.calculationMode = .discrete
        container.add(Self.loop("position", places, times, period: lane.period, from: now), forKey: Key.place)
        container.add(Self.loop("transform.scale", scales, times, period: lane.period, from: now), forKey: Key.scale)
        container.add(depth, forKey: Key.depth)
        addTurns(lane, from: now)
        sailedFrom = now
        // The model under the animation is where the ship set off, so a
        // presentation read before the first frame is still on the lane.
        holdStill()
    }

    /// Phase 6: the chart's ship, at anchor at `point`, life size, side on,
    /// facing `facing` (1 has its bow to the left, -1 to the right). It
    /// has no lane, so nothing can set it sailing (`setSailing` needs one).
    func anchor(at point: CGPoint, facing: CGFloat, width: CGFloat, tagAbove: Bool = false,
                tagRoom: CGRect? = nil) {
        self.tagAbove = tagAbove
        self.tagRoom = tagRoom
        sailedFrom = nil
        lane = nil
        removeTransitAnimations()
        transit = nil
        for key in Key.sailing { container.removeAnimation(forKey: key) }
        stopTurning()
        if width != self.width {
            self.width = width
            layoutParts()
        }
        container.position = point
        container.transform = CATransform3DIdentity
        container.zPosition = Self.frontDepth
        show(heading: facing < 0 ? 0 : 180)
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
        show(heading: Self.parked(Self.heading(angle, direction: lane.direction)))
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

    /// FA-UX-14: the way a ship at `angle` sails, in degrees on the sea:
    /// 180 towards the left of the picture, 90 towards the captain, 0 to the
    /// right and 270 away. A lane is a circle seen at a tilt, so the heading
    /// runs a quarter turn ahead of the angle, and behind it on the lane that
    /// sails back.
    nonisolated static func heading(_ angle: Double, direction: Double) -> Double {
        normalised(angle + 90 * direction)
    }

    /// A still ship's heading: `heading`, or the nearest one no nearer end
    /// on than `parkedFacing`.
    nonisolated static func parked(_ heading: Double) -> Double {
        let h = normalised(heading)
        let facing = Double(parkedFacing)
        guard abs(cos(toRadians(h))) < facing else { return h }
        let pi: Double = .pi
        let limit: Double = acos(facing) * 180 / pi
        if h < 180 { return h < 90 ? limit : 180 - limit }
        return h < 270 ? 180 + limit : 360 - limit
    }

    /// The wake's length at `heading`, as a share of its side-on length: the
    /// ship's own length seen from the captain's seat.
    nonisolated static func wakeLength(_ heading: Double) -> Double {
        max(0.001, abs(cos(toRadians(heading))))
    }

    nonisolated static func normalised(_ angle: Double) -> Double {
        let turned = angle.truncatingRemainder(dividingBy: 360)
        return turned < 0 ? turned + 360 : turned
    }

    // MARK: Loops

    /// Runs the wake's drift, the beacon's pulse and the reflection's
    /// shimmer, or holds them still.
    func setLoops(_ on: Bool, now: CFTimeInterval) {
        wake.removeAnimation(forKey: Key.wake)
        ring.removeAnimation(forKey: Key.beacon)
        for bar in reflectionBars { bar.removeAnimation(forKey: Key.shimmer) }
        loopsRunning = on
        ring.opacity = 1
        ring.transform = CATransform3DIdentity
        let art = VegapunkSceneArt.Reflection.self
        for (index, bar) in reflectionBars.enumerated() {
            bar.opacity = art.opacity - art.fading * Float(index)
            bar.transform = CATransform3DIdentity
        }
        guard on else { return }
        if !reflection.isHidden {
            let ease = CAMediaTimingFunction(name: .easeInEaseOut)
            for (index, bar) in reflectionBars.enumerated() {
                let still = bar.opacity
                let widen = CAKeyframeAnimation(keyPath: "transform.scale.x")
                widen.values = [1, art.shimmerWidth, 1]
                let dim = CAKeyframeAnimation(keyPath: "opacity")
                dim.values = [still, still * art.shimmerDim, still]
                for part in [widen, dim] {
                    part.keyTimes = [0, 0.5, 1]
                    part.timingFunctions = [ease, ease]
                }
                let shimmer = CAAnimationGroup()
                shimmer.animations = [widen, dim]
                shimmer.duration = HelmMotion.Loop.shimmer
                shimmer.repeatCount = .infinity
                shimmer.isRemovedOnCompletion = false
                // Each bar a little further through its shimmer than the one above.
                shimmer.beginTime = now - HelmMotion.Loop.shimmerStagger * Double(index)
                shimmer.preferredFrameRateRange = HelmMotion.Loop.frameRate
                bar.add(shimmer, forKey: Key.shimmer)
            }
        }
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
        wakeTurn.frame = artGroup.bounds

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

        layoutReflection()

        let reach = Self.bracketReach
        let spanX: CGFloat = 1 + reach.left + reach.right
        let spanY: CGFloat = 1 + reach.top + reach.bottom
        let box = CGRect(x: -w * reach.left, y: -h * reach.bottom, width: w * spanX, height: h * spanY)
        brackets.path = Self.bracketPath(box)
        layoutMark()
        layoutTag()
    }

    /// The reflection's five bars, hanging from the waterline under the
    /// lamp, in the board's sizes for a ship of this width. The art group's
    /// waterline is the ship's anchor: its middle, 38% up its box.
    private func layoutReflection() {
        let art = VegapunkSceneArt.Reflection.self
        let k = width / art.shipWidth
        let pad = VegapunkSceneArt.shipPad(width)
        reflection.bounds = .zero
        reflection.position = CGPoint(x: lampX(heading: heading) ?? pad + width / 2, y: pad + height * Self.anchor.y)
        for (index, bar) in reflectionBars.enumerated() {
            let barWidth: CGFloat = (art.width - art.narrowing * CGFloat(index)) * k
            let barHeight: CGFloat = art.height * k
            let drop: CGFloat = (art.firstDrop + art.step * CGFloat(index)) * k
            bar.bounds = CGRect(x: 0, y: 0, width: barWidth, height: barHeight)
            bar.position = CGPoint(x: 0, y: -drop - barHeight / 2)
            bar.cornerRadius = barHeight / 2
        }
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
