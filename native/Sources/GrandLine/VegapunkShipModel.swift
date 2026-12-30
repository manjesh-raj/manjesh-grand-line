// Grand Line - native macOS app.
//
// FA-UX-14 (the captain's ask, steering 003): a Vegapunk ship with depth.
//
// Until this, a ship was one flat side view (`VegapunkSceneArt.classes`), and
// a ship rounding an end of its lane turned by squeezing that picture to a
// sliver and back out mirrored. It read as a sheet of paper turning over.
//
// **The model.** Each class keeps its own drawing's proportions, read from
// the same side view, so a ship seen side on still matches the study:
//
//   - a hull of stations along its length, each a rounded section from the
//     deck edge down to the keel, with the drawing's sheer and keel line and
//     a beam that is fine at the bow and wide at the stern,
//   - a deck, and the galleon's stern castle as a box on it,
//   - masts and the galleon's bowsprit as lines,
//   - sails from the drawing's own outlines, swung off the centre line about
//     their mast and bellied, so seen end on they still have a width,
//   - the pennant, which always streams towards the bow side of the picture,
//     so the project's colour never turns edge on, and
//   - the lamp, drawn last, so a ship's state shows from every side.
//
// **The camera** looks down at `pitch`, close to the tilt the lanes' ellipses
// draw the sea at. A heading is degrees in the plane of the sea: 180 sails
// towards the left of the picture, 90 towards the captain, 0 to the right and
// 270 away. Faces turned away from the captain are culled, and the parts left
// are painted back to front.
//
// **Pictures, not frames.** `VegapunkShipTurns` bakes one picture for every
// `step` degrees of heading from 90 to 270 (a ship whose bow points left), and
// a ship heading right shows the mirror of its twin. The ship node hands those
// pictures to the render server as keyframes, as it already did its place and
// scale, so a sailing ship costs the app nothing per frame.

import AppKit

enum VegapunkShipModel {

    // MARK: The camera

    /// How far the camera looks down at the sea, in degrees.
    static let pitch: Double = 18
    /// Where the light comes from: above, from the left and the captain's side.
    static let light = Vector(x: -0.5, y: 0.75, z: 0.45).normalised

    struct Vector {
        var x: CGFloat
        var y: CGFloat
        var z: CGFloat

        static func - (a: Vector, b: Vector) -> Vector { Vector(x: a.x - b.x, y: a.y - b.y, z: a.z - b.z) }

        func dot(_ other: Vector) -> CGFloat {
            let xx: CGFloat = x * other.x
            let yy: CGFloat = y * other.y
            let zz: CGFloat = z * other.z
            return xx + yy + zz
        }

        func cross(_ o: Vector) -> Vector {
            let cx: CGFloat = y * o.z - z * o.y
            let cy: CGFloat = z * o.x - x * o.z
            let cz: CGFloat = x * o.y - y * o.x
            return Vector(x: cx, y: cy, z: cz)
        }

        var length: CGFloat { dot(self).squareRoot() }

        var normalised: Vector {
            let l = length
            guard l > 0 else { return self }
            return Vector(x: x / l, y: y / l, z: z / l)
        }
    }

    /// A heading seen from the captain's seat. Model space has x towards the
    /// bow, y up and z to starboard, in the side drawing's units. The world
    /// has x to the right of the picture, y up and z towards the captain.
    struct Camera {
        let cosH: CGFloat, sinH: CGFloat, cosP: CGFloat, sinP: CGFloat
        /// The side drawing's point the model's origin sits on.
        let origin: CGPoint

        init(heading: Double, origin: CGPoint) {
            let h = VegapunkShipNode.toRadians(heading)
            let p = VegapunkShipNode.toRadians(VegapunkShipModel.pitch)
            cosH = CGFloat(cos(h))
            sinH = CGFloat(sin(h))
            cosP = CGFloat(cos(p))
            sinP = CGFloat(sin(p))
            self.origin = origin
        }

        func world(_ v: Vector) -> Vector {
            let x: CGFloat = v.x * cosH - v.z * sinH
            let z: CGFloat = v.x * sinH + v.z * cosH
            return Vector(x: x, y: v.y, z: z)
        }

        /// Where a model point lands in the drawing (y down).
        func project(_ v: Vector) -> CGPoint {
            let w = world(v)
            let up: CGFloat = w.y * cosP - w.z * sinP
            return CGPoint(x: origin.x + w.x, y: origin.y - up)
        }

        /// Nearer the captain is larger.
        func depth(_ v: Vector) -> CGFloat {
            let w = world(v)
            return w.z * cosP + w.y * sinP
        }

        /// The way to the camera, in the world.
        var toCamera: Vector { Vector(x: 0, y: sinP, z: cosP) }
    }

    // MARK: The classes

    /// A hull, in the side drawing's units.
    struct Hull {
        /// The drawing's x at the middle of the hull, and the deck's y at its ends.
        let centre: CGFloat
        let deckEnds: CGFloat
        let halfLength: CGFloat
        /// Half the flat run of the keel.
        let keel: CGFloat
        /// The keel's y in the drawing.
        let keelY: CGFloat
        /// How far the deck dips at the waist.
        let sag: CGFloat
        let halfBeam: CGFloat
        /// The galleon's stern castle: its drawing x from and to, and its top y.
        let castle: (from: CGFloat, to: CGFloat, top: CGFloat)?
    }

    static func hull(for sails: Int?) -> Hull {
        switch sails ?? 1 {
        case 3:
            return Hull(centre: 32, deckEnds: 38, halfLength: 27, keel: 17.5, keelY: 49.2, sag: 2.5, halfBeam: 9,
                        castle: nil)
        case 4:
            return Hull(centre: 31, deckEnds: 38, halfLength: 27, keel: 16.7, keelY: 49.2, sag: 2.7, halfBeam: 9.5,
                        castle: (from: 47.5, to: 57.6, top: 30.5))
        default:
            return Hull(centre: 32, deckEnds: 38, halfLength: 25, keel: 15.8, keelY: 49.2, sag: 2.4, halfBeam: 8.5,
                        castle: nil)
        }
    }

    // MARK: Geometry

    /// A face to paint: its outline in the drawing, how lit it is, and how near.
    struct Face {
        var outline: [CGPoint]
        var brightness: CGFloat
        var depth: CGFloat
    }

    /// Stations along the hull, closer together at the ends.
    static let stations = 12
    /// The angles of each section's rings, deck edge (0) to keel (90).
    static let rings: [Double] = [0, 30, 60, 90]

    /// Model x of a drawing x.
    static func modelX(_ drawingX: CGFloat, _ hull: Hull) -> CGFloat { hull.centre - drawingX }
    /// Model y of a drawing y: up from the deck's ends' line, less 2.
    static func modelY(_ drawingY: CGFloat, _ hull: Hull) -> CGFloat { hull.deckEnds + 2 - drawingY }

    /// The deck's height at model x.
    static func deck(_ x: CGFloat, _ hull: Hull) -> CGFloat {
        let u: CGFloat = x / hull.halfLength
        let dip: CGFloat = hull.sag * (1 - u * u)
        return 2 - dip
    }

    /// The keel's height at model x: flat amidships, rising to the deck at the ends.
    static func bottom(_ x: CGFloat, _ hull: Hull) -> CGFloat {
        let flat: CGFloat = modelY(hull.keelY, hull)
        let run: CGFloat = abs(x) - hull.keel
        guard run > 0 else { return flat }
        let t: CGFloat = min(1, run / (hull.halfLength - hull.keel))
        let rise: CGFloat = pow(t, 1.35) * (deck(x, hull) - flat)
        return flat + rise
    }

    /// Half the beam at model x: fine at the bow, a transom at the stern.
    static func halfBeam(_ x: CGFloat, _ hull: Hull) -> CGFloat {
        let u: CGFloat = max(-1, min(1, x / hull.halfLength))
        if u >= 0 {
            let fine: CGFloat = max(0, 1 - u * u)
            return hull.halfBeam * pow(fine, 0.55)
        }
        return hull.halfBeam * (1 - 0.42 * u * u)
    }

    /// A point of the hull's skin: station x, ring `angle`, on side `side`.
    static func skin(_ x: CGFloat, angle: Double, side: CGFloat, _ hull: Hull) -> Vector {
        let a = VegapunkShipNode.toRadians(angle)
        let across: CGFloat = pow(CGFloat(cos(a)), 0.75)
        let down: CGFloat = pow(CGFloat(sin(a)), 1.3)
        let top = deck(x, hull), keel = bottom(x, hull)
        let y: CGFloat = top + (keel - top) * down
        let z: CGFloat = side * halfBeam(x, hull) * across
        return Vector(x: x, y: y, z: z)
    }

    static func stationX(_ index: Int, _ hull: Hull) -> CGFloat {
        let t = Double(index) / Double(stations)
        let pi: Double = .pi
        return hull.halfLength * CGFloat(cos(t * pi))
    }

    /// Lambert light with a floor, so a face in shadow keeps its colour.
    static func brightness(_ normal: Vector, camera: Camera) -> CGFloat {
        let lit: CGFloat = max(0, camera.world(normal).dot(light))
        return 0.55 + 0.45 * lit
    }

    /// The hull's faces that look at the captain, and its deck.
    static func hullFaces(_ hull: Hull, camera: Camera) -> (sides: [Face], deck: Face) {
        var sides: [Face] = []
        let view = camera.toCamera
        for side in [CGFloat(1), CGFloat(-1)] {
            for i in 0..<stations {
                let x0 = stationX(i, hull), x1 = stationX(i + 1, hull)
                for k in 0..<(rings.count - 1) {
                    let quad = [skin(x0, angle: rings[k], side: side, hull), skin(x1, angle: rings[k], side: side, hull),
                                skin(x1, angle: rings[k + 1], side: side, hull),
                                skin(x0, angle: rings[k + 1], side: side, hull)]
                    guard var normal = faceNormal(quad) else { continue }
                    // Outward: away from the hull's centre line.
                    let mid = centroid(quad)
                    let axis = Vector(x: mid.x, y: (deck(mid.x, hull) + bottom(mid.x, hull)) / 2, z: 0)
                    if normal.dot(mid - axis) < 0 { normal = Vector(x: -normal.x, y: -normal.y, z: -normal.z) }
                    guard camera.world(normal).dot(view) > 0 else { continue }
                    sides.append(Face(outline: quad.map(camera.project), brightness: brightness(normal, camera: camera),
                                      depth: camera.depth(mid)))
                }
            }
        }
        var rim: [Vector] = []
        for i in 0...stations { rim.append(skin(stationX(i, hull), angle: 0, side: 1, hull)) }
        for i in stride(from: stations, through: 0, by: -1) { rim.append(skin(stationX(i, hull), angle: 0, side: -1, hull)) }
        let deckFace = Face(outline: rim.map(camera.project),
                            brightness: brightness(Vector(x: 0, y: 1, z: 0), camera: camera), depth: 0)
        return (sides, deckFace)
    }

    /// The galleon's stern castle: a box on the deck, its faces that look at the captain.
    static func castleFaces(_ hull: Hull, camera: Camera) -> [Face] {
        guard let castle = hull.castle else { return [] }
        let fore = modelX(castle.from, hull), aft = modelX(castle.to, hull)
        let top = modelY(castle.top, hull)
        let w: CGFloat = halfBeam(fore, hull) * 0.82
        let base: CGFloat = min(deck(fore, hull), deck(aft, hull)) - 0.5
        func p(_ x: CGFloat, _ y: CGFloat, _ z: CGFloat) -> Vector { Vector(x: x, y: y, z: z) }
        let boxes: [([Vector], Vector)] = [
            ([p(fore, top, -w), p(aft, top, -w), p(aft, top, w), p(fore, top, w)], Vector(x: 0, y: 1, z: 0)),
            ([p(fore, base, w), p(aft, base, w), p(aft, top, w), p(fore, top, w)], Vector(x: 0, y: 0, z: 1)),
            ([p(fore, base, -w), p(aft, base, -w), p(aft, top, -w), p(fore, top, -w)], Vector(x: 0, y: 0, z: -1)),
            ([p(fore, base, -w), p(fore, base, w), p(fore, top, w), p(fore, top, -w)], Vector(x: 1, y: 0, z: 0)),
            ([p(aft, base, -w), p(aft, base, w), p(aft, top, w), p(aft, top, -w)], Vector(x: -1, y: 0, z: 0)),
        ]
        let view = camera.toCamera
        return boxes.compactMap { quad, normal in
            guard camera.world(normal).dot(view) > 0 else { return nil }
            return Face(outline: quad.map(camera.project), brightness: brightness(normal, camera: camera),
                        depth: camera.depth(centroid(quad)))
        }
    }

    static func centroid(_ points: [Vector]) -> Vector {
        var sum = Vector(x: 0, y: 0, z: 0)
        for p in points { sum = Vector(x: sum.x + p.x, y: sum.y + p.y, z: sum.z + p.z) }
        let n = CGFloat(max(1, points.count))
        return Vector(x: sum.x / n, y: sum.y / n, z: sum.z / n)
    }

    /// A face's normal from its first and opposite corners, nil for a point.
    static func faceNormal(_ quad: [Vector]) -> Vector? {
        guard quad.count >= 3 else { return nil }
        let a = quad[2] - quad[0], b = quad[quad.count - 1] - quad[1]
        let n = a.cross(b)
        guard n.length > 0.0001 else { return nil }
        return n.normalised
    }

    // MARK: The rig

    /// How far a sail is swung off the centre line, and how deep its belly is
    /// as a share of its width.
    static let swing: Double = 32
    static let belly: CGFloat = 0.2

    /// The drawing's outline of a path, its curves cut into short lines, one
    /// list of points for each subpath.
    static func outlines(_ d: String) -> [[CGPoint]] {
        var result: [[CGPoint]] = []
        var current: [CGPoint] = []
        var last = CGPoint.zero
        SVGPath.cgPath(d).applyWithBlock { pointer in
            let element = pointer.pointee
            let points = element.points
            switch element.type {
            case .moveToPoint:
                if current.count > 1 { result.append(current) }
                current = [points[0]]
                last = points[0]
            case .addLineToPoint:
                current.append(points[0])
                last = points[0]
            case .addQuadCurveToPoint:
                let c = points[0], e = points[1]
                for step in 1...6 {
                    let t = CGFloat(step) / 6, u = 1 - t
                    let x: CGFloat = u * u * last.x + 2 * u * t * c.x + t * t * e.x
                    let y: CGFloat = u * u * last.y + 2 * u * t * c.y + t * t * e.y
                    current.append(CGPoint(x: x, y: y))
                }
                last = e
            case .addCurveToPoint:
                let c1 = points[0], c2 = points[1], e = points[2]
                for step in 1...8 {
                    let t = CGFloat(step) / 8, u = 1 - t
                    let a: CGFloat = u * u * u, b: CGFloat = 3 * u * u * t, c: CGFloat = 3 * u * t * t, f: CGFloat = t * t * t
                    let x: CGFloat = a * last.x + b * c1.x + c * c2.x + f * e.x
                    let y: CGFloat = a * last.y + b * c1.y + c * c2.y + f * e.y
                    current.append(CGPoint(x: x, y: y))
                }
                last = e
            case .closeSubpath:
                break
            @unknown default:
                break
            }
        }
        if current.count > 1 { result.append(current) }
        return result
    }

    /// One sail's skin: the model point for a drawing point, swung about its
    /// mast at `mast` (drawing x) and bellied across its width `span`.
    static func sailPoint(_ p: CGPoint, mast: CGFloat, span: CGFloat, _ hull: Hull) -> Vector {
        let mx = modelX(mast, hull)
        let d: CGFloat = modelX(p.x, hull) - mx
        let reach = abs(d)
        let s = VegapunkShipNode.toRadians(swing)
        let x: CGFloat = mx + d * CGFloat(cos(s))
        let u: CGFloat = span > 0 ? min(1, reach / span) : 0
        let pi: CGFloat = .pi
        let bulge: CGFloat = belly * span * sin(pi * u)
        let z: CGFloat = reach * CGFloat(sin(s)) + bulge
        return Vector(x: x, y: modelY(p.y, hull), z: z)
    }

    /// How lit a sail is at a share `u` of the way from its mast to its edge,
    /// from either side: a sail lets light through.
    static func sailLight(at u: CGFloat, forward: Bool, camera: Camera) -> CGFloat {
        let s = VegapunkShipNode.toRadians(swing)
        let pi: CGFloat = .pi
        let slope: CGFloat = CGFloat(sin(s)) + belly * pi * cos(pi * u)
        let along: CGFloat = (forward ? 1 : -1) * CGFloat(cos(s))
        let normal = Vector(x: -slope, y: 0, z: along).normalised
        let lit: CGFloat = abs(camera.world(normal).dot(light))
        return 0.8 + 0.2 * lit
    }
}

// MARK: Painting

extension VegapunkShipModel {

    /// The mast a sail is bent to: the one nearest its luff.
    struct Mast {
        let x: CGFloat
        let top: CGFloat
        let foot: CGFloat
    }

    /// One sail of the drawing: its outline, its mast, how far it reaches
    /// from the mast, and whether it reaches towards the bow.
    struct Sail {
        let outline: [CGPoint]
        let mast: Mast
        let span: CGFloat
        let forward: Bool
    }

    /// A class's rig, read once from its drawing's paths: reading them for
    /// every picture cost more than drawing it.
    struct Rig {
        let masts: [Mast]
        let spars: [[CGPoint]]
        let sails: [Sail]
        let flag: [CGPoint]
        let trim: [CGPoint]

        init(_ ship: VegapunkSceneArt.ShipClass) {
            var masts: [Mast] = [], spars: [[CGPoint]] = []
            for line in VegapunkShipModel.outlines(ship.masts) {
                guard let first = line.first, let last = line.last else { continue }
                if abs(first.x - last.x) < 0.01 {
                    masts.append(Mast(x: first.x, top: min(first.y, last.y), foot: max(first.y, last.y)))
                } else {
                    spars.append(line)
                }
            }
            self.masts = masts
            self.spars = spars
            sails = ship.sails.compactMap { d -> Sail? in
                guard let points = VegapunkShipModel.outlines(d).first, let low = points.map(\.x).min(),
                      let high = points.map(\.x).max() else { return nil }
                let near: (Mast) -> CGFloat = { min(abs(low - $0.x), abs(high - $0.x)) }
                guard let mast = masts.min(by: { near($0) < near($1) }) else { return nil }
                let span = points.map { abs($0.x - mast.x) }.max() ?? 0
                let mean: CGFloat = points.map(\.x).reduce(0, +) / CGFloat(points.count)
                return Sail(outline: points, mast: mast, span: span, forward: mean < mast.x)
            }
            flag = VegapunkShipModel.outlines(ship.flag).first ?? []
            trim = VegapunkShipModel.outlines(ship.trim).first ?? []
        }
    }

    static let rigs = VegapunkSceneArt.classes.map(Rig.init)

    /// Paints `effort`'s ship at `heading` with `paint`, in the side
    /// drawing's units. The looks are `VegapunkSceneArt.shipImage`'s: an
    /// outline for a state that is not known, faint sails for a ship that has
    /// stopped, and the lamp in the look's colour.
    static func draw(effort: VegapunkEffort, look: VegapunkShip.Look, palette p: VegapunkScenePalette,
                     pennant: NSColor, heading: Double, paint: VegapunkSceneArt.Painter) {
        let ghost = look == .unknown || look == .paused
        let sails = ghost ? 1 : effort.sailCount
        let ship = VegapunkSceneArt.classes[(sails ?? 1) - 1]
        let rig = rigs[(sails ?? 1) - 1]
        let hull = self.hull(for: sails)
        let camera = Camera(heading: heading, origin: CGPoint(x: hull.centre, y: hull.deckEnds + 2))
        let (sides, deckFace) = hullFaces(hull, camera: camera)

        if ghost {
            let alpha = look == .paused ? VegapunkSceneArt.pausedGhostAlpha : VegapunkSceneArt.ghostAlpha
            let dash: [CGFloat] = [3, 3]
            paint.stroke(drawn: silhouette(sides + [deckFace]), p.seaInk, width: 1.6, dash: dash, alpha: alpha)
            for mast in rig.masts {
                paint.stroke(drawn: line(mastPoints(mast, hull: hull, camera: camera)), p.seaInk, width: 1.6,
                             dash: dash, alpha: alpha)
            }
            for sail in rig.sails {
                paint.stroke(drawn: polygon(sailShape(sail, hull: hull, camera: camera).outline), p.seaInk, width: 1.6,
                             dash: dash, alpha: alpha)
            }
            return
        }

        // The hull's dark edge: every face stroked wide in the dark wood
        // first, as one path, so what the faces' fills leave of it is the
        // outline.
        let underlay = CGMutablePath()
        for face in sides + [deckFace] { underlay.addPath(polygon(face.outline)) }
        paint.stroke(drawn: underlay, p.hull2, width: 2)
        // The hull, far faces first, each stroked thinly in its own colour so
        // no seam shows between two faces.
        for face in sides.sorted(by: { $0.depth < $1.depth }) {
            let colour = shade(p.hull, toward: p.hull2, face.brightness, share: 0.8)
            paint.fillAndStroke(drawn: polygon(face.outline), colour, width: 0.35)
        }
        trim(hull, rig: rig, camera: camera, paint: paint, palette: p)
        let deckColour = p.hull.blended(withFraction: 0.16, of: p.sail) ?? p.hull
        paint.fill(drawn: polygon(deckFace.outline), shade(deckColour, toward: p.hull2, deckFace.brightness, share: 0.5))
        paint.stroke(drawn: polygon(deckFace.outline), p.hull2, width: 0.6)

        // The rig, back to front.
        let furled: CGFloat = look == .blocked || look == .failed ? 0.16 : 1
        var parts: [(depth: CGFloat, draw: () -> Void)] = []
        for mast in rig.masts {
            let ends = mastPoints(mast, hull: hull, camera: camera)
            let middle = Vector(x: modelX(mast.x, hull), y: modelY((mast.top + mast.foot) / 2, hull), z: 0)
            parts.append((camera.depth(middle), { paint.stroke(drawn: line(ends), p.hull2, width: 1.8) }))
        }
        for spar in rig.spars {
            let ends = spar.map { camera.project(Vector(x: modelX($0.x, hull), y: modelY($0.y, hull), z: 0)) }
            let middle = Vector(x: modelX(spar[0].x, hull), y: modelY(spar[0].y, hull), z: 0)
            parts.append((camera.depth(middle), { paint.stroke(drawn: line(ends), p.hull2, width: 1.8) }))
        }
        for sail in rig.sails {
            let shape = sailShape(sail, hull: hull, camera: camera)
            let near = sailLight(at: 0.15, forward: sail.forward, camera: camera)
            let far = sailLight(at: 0.85, forward: sail.forward, camera: camera)
            parts.append((shape.depth, {
                paint.fillGradient(drawn: polygon(shape.outline), from: shape.luff, to: shape.leech,
                                   colors: [shade(p.sail, toward: p.sailLine, near, share: 0.45),
                                            shade(p.sail, toward: p.sailLine, far, share: 0.45)], alpha: furled)
                paint.stroke(drawn: polygon(shape.outline), p.sailLine, width: 0.9, alpha: furled)
            }))
        }
        for face in castleFaces(hull, camera: camera) {
            let colour = shade(p.hull, toward: p.hull2, face.brightness, share: 0.8)
            parts.append((face.depth, {
                paint.fill(drawn: polygon(face.outline), colour)
                paint.stroke(drawn: polygon(face.outline), p.hull2, width: 0.8)
            }))
        }
        for part in parts.sorted(by: { $0.depth < $1.depth }) { part.draw() }

        if effort.sailCount == nil, let sail = rig.sails.first {
            let centre = camera.project(sailPoint(VegapunkSceneArt.unknownEffortMarkCentre, mast: sail.mast.x,
                                                  span: sail.span, hull))
            let open: CGFloat = max(0.55, abs(camera.cosH))
            paint.glyph(VegapunkSceneArt.unknownEffortMark, centredAt: centre,
                        height: VegapunkSceneArt.unknownEffortMarkHeight * open, p.hull2, alpha: furled)
        }
        if let flag = pennantShape(rig, hull: hull, camera: camera) {
            paint.fill(drawn: polygon(flag), pennant)
            paint.stroke(drawn: polygon(flag), p.hull2, width: 0.6)
        }
        if let lamp = VegapunkScenePalette.lamp(for: look) {
            let at = camera.project(Vector(x: modelX(ship.lamp.x, hull), y: modelY(ship.lamp.y, hull), z: 0))
            let r = VegapunkSceneArt.lampRadius
            let radii = CGSize(width: r, height: r)
            paint.fillEllipse(at, radii: radii, lamp, glow: VegapunkSceneArt.lampGlow)
            paint.strokeEllipse(at, radii: radii, p.hull2, width: 0.8)
        }
    }

    /// Where the lamp of `effort`'s ship lands across the side drawing, in
    /// its units, seen at `heading`: the point `draw` paints it at. Nil for a
    /// look that carries no lamp (the outline and the paused ghost). Option
    /// D's reflection in the water hangs under it.
    static func lampX(effort: VegapunkEffort, look: VegapunkShip.Look, heading: Double) -> CGFloat? {
        guard look != .unknown, look != .paused, VegapunkScenePalette.lamp(for: look) != nil else { return nil }
        let sails = effort.sailCount
        let ship = VegapunkSceneArt.classes[(sails ?? 1) - 1]
        let hull = self.hull(for: sails)
        let camera = Camera(heading: heading, origin: CGPoint(x: hull.centre, y: hull.deckEnds + 2))
        return camera.project(Vector(x: modelX(ship.lamp.x, hull), y: modelY(ship.lamp.y, hull), z: 0)).x
    }

    /// `colour` in light `brightness` (0.55 to 1): the lit face keeps its
    /// colour, and a face in shadow leans `share` of the way to `dark`.
    static func shade(_ colour: NSColor, toward dark: NSColor, _ brightness: CGFloat, share: CGFloat) -> NSColor {
        let shadow: CGFloat = max(0, min(1, (1 - brightness) / 0.45))
        return colour.blended(withFraction: shadow * share, of: dark) ?? colour
    }

    static func mastPoints(_ mast: Mast, hull: Hull, camera: Camera) -> [CGPoint] {
        let x = modelX(mast.x, hull)
        return [camera.project(Vector(x: x, y: modelY(mast.top, hull), z: 0)),
                camera.project(Vector(x: x, y: modelY(mast.foot, hull), z: 0))]
    }

    /// A sail's outline in the drawing, its depth, and the two ends of its
    /// light: the mast at half its height, and its far edge.
    static func sailShape(_ sail: Sail, hull: Hull,
                          camera: Camera) -> (outline: [CGPoint], depth: CGFloat, luff: CGPoint, leech: CGPoint) {
        let mast = sail.mast.x, span = sail.span
        let skin = sail.outline.map { sailPoint($0, mast: mast, span: span, hull) }
        let ys = sail.outline.map(\.y)
        let middle: CGFloat = ((ys.min() ?? 0) + (ys.max() ?? 0)) / 2
        let edge = sail.outline.max { abs($0.x - mast) < abs($1.x - mast) } ?? CGPoint(x: mast, y: middle)
        let luff = camera.project(sailPoint(CGPoint(x: mast, y: middle), mast: mast, span: span, hull))
        let leech = camera.project(sailPoint(CGPoint(x: edge.x, y: middle), mast: mast, span: span, hull))
        return (skin.map(camera.project), camera.depth(centroid(skin)), luff, leech)
    }

    /// The pennant at its masthead. It streams towards the bow side of the
    /// picture and is never drawn narrower than `pennantFloor` of its length,
    /// so the project's colour shows from every side.
    static let pennantFloor: CGFloat = 0.6

    static func pennantShape(_ rig: Rig, hull: Hull, camera: Camera) -> [CGPoint]? {
        let points = rig.flag
        guard let fly = points.map(\.x).max(), let top = points.map(\.y).min() else { return nil }
        let staff = rig.masts.min { abs($0.x - fly) < abs($1.x - fly) }?.x ?? fly
        let anchor = camera.project(Vector(x: modelX(staff, hull), y: modelY(top, hull), z: 0))
        let reach: CGFloat = max(pennantFloor, abs(camera.cosH))
        return points.map { CGPoint(x: anchor.x + ($0.x - fly) * reach, y: anchor.y + ($0.y - top)) }
    }

    /// The light stripe along the hull, on the side the captain sees.
    static func trim(_ hull: Hull, rig: Rig, camera: Camera,
                     paint: VegapunkSceneArt.Painter, palette p: VegapunkScenePalette) {
        guard let from = rig.trim.first, let to = rig.trim.last else { return }
        let side: CGFloat = camera.world(Vector(x: 0, y: 0, z: 1)).z >= 0 ? 1 : -1
        let y = modelY(from.y, hull)
        var points: [CGPoint] = []
        for step in 0...16 {
            let t = CGFloat(step) / 16
            let x = modelX(from.x + (to.x - from.x) * t, hull)
            let top = deck(x, hull), keel = bottom(x, hull)
            guard y > keel else { continue }
            // How far round the section the stripe's height is.
            let share: CGFloat = max(0, min(1, (top - y) / max(0.01, top - keel)))
            let sine: CGFloat = pow(share, 1 / 1.3)
            let across: CGFloat = pow(max(0, 1 - sine * sine), 0.375)
            points.append(camera.project(Vector(x: x, y: y, z: side * halfBeam(x, hull) * across)))
        }
        guard points.count > 1 else { return }
        paint.stroke(drawn: line(points), p.sail, width: 1.2, alpha: 0.75)
    }

    static func polygon(_ points: [CGPoint]) -> CGPath {
        let path = CGMutablePath()
        guard let first = points.first else { return path }
        path.move(to: first)
        for point in points.dropFirst() { path.addLine(to: point) }
        path.closeSubpath()
        return path
    }

    static func line(_ points: [CGPoint]) -> CGPath {
        let path = CGMutablePath()
        guard let first = points.first else { return path }
        path.move(to: first)
        for point in points.dropFirst() { path.addLine(to: point) }
        return path
    }

    /// The outline of every face together, for the hull's dark edge.
    static func silhouette(_ faces: [Face]) -> CGPath {
        var shape: CGPath = CGMutablePath()
        for face in faces where face.outline.count > 2 {
            shape = shape.union(polygon(face.outline))
        }
        return shape
    }
}

// MARK: Pictures for every heading

/// A ship's pictures for every heading it turns through: one each `step`
/// degrees from 90 (bow towards the captain) through 180 (bow to the left)
/// to 270 (stern towards the captain). A ship heading right shows its twin's
/// picture mirrored.
///
/// A still ship draws the one picture it shows, on the main thread. A sailing
/// ship needs every picture before its keyframes can run, and drawing them
/// all is about a millisecond each, so `drawAll` draws them off the main
/// thread: measured, a sea of twelve sailing ships held the main thread for a
/// third of a second when it set off with them drawn there.
@MainActor
final class VegapunkShipTurns {
    /// 7.5 degrees, 25 pictures. Neighbouring pictures cross-fade as the ship
    /// turns, so the step sets memory rather than smoothness: each picture of
    /// a 60pt ship at 2x is about 86KB, about 2.2MB for a sailing style.
    nonisolated static let step: Double = 7.5
    nonisolated static let count = Int(180 / step) + 1

    let effort: VegapunkEffort
    let look: VegapunkShip.Look
    let palette: VegapunkScenePalette
    let pennant: NSColor
    let width: CGFloat
    let scale: CGFloat
    private var drawn: [Int: CGImage] = [:]
    private var waiting: [@MainActor () -> Void] = []

    init(effort: VegapunkEffort, look: VegapunkShip.Look, palette: VegapunkScenePalette, pennant: NSColor,
         width: CGFloat, scale: CGFloat) {
        self.effort = effort
        self.look = look
        self.palette = palette
        self.pennant = pennant
        self.width = width
        self.scale = scale
    }

    /// Which picture shows `heading`, and whether it is mirrored.
    nonisolated static func pose(_ heading: Double) -> (index: Int, mirrored: Bool) {
        let h = VegapunkShipNode.normalised(heading)
        let pointsLeft = h >= 90 - 1e-6 && h <= 270 + 1e-6
        let twin = pointsLeft ? h : VegapunkShipNode.normalised(180 - h)
        let index = Int(((twin - 90) / step).rounded())
        return (max(0, min(count - 1, index)), !pointsLeft)
    }

    nonisolated static func heading(of index: Int) -> Double { 90 + Double(index) * step }

    /// The picture at `index`, drawn now if it has not been.
    func image(_ index: Int) -> CGImage? {
        if let image = drawn[index] { return image }
        let image = VegapunkSceneArt.shipPicture(effort: effort, look: look, palette: palette, pennant: pennant,
                                                 heading: Self.heading(of: index), width: width, scale: scale)
        drawn[index] = image
        return image
    }

    func image(heading: Double) -> CGImage? { image(Self.pose(heading).index) }

    /// Every picture has been drawn.
    var isComplete: Bool { drawn.count == Self.count }

    /// How many pictures have been drawn, for a check that a still ship draws one.
    var drawnCount: Int { drawn.count }

    /// Draws every picture not drawn yet, off the main thread, then calls
    /// `ready` on the main thread. Callers that ask while a drawing is under
    /// way wait for that one.
    func drawAll(then ready: @escaping @MainActor () -> Void) {
        guard !isComplete else {
            ready()
            return
        }
        waiting.append(ready)
        guard waiting.count == 1 else { return }
        let missing = (0..<Self.count).filter { drawn[$0] == nil }
        let effort = effort, look = look, palette = palette, pennant = pennant, width = width, scale = scale
        Task.detached(priority: .userInitiated) { [weak self] in
            var made: [(Int, CGImage)] = []
            for index in missing {
                if let image = VegapunkSceneArt.shipPicture(effort: effort, look: look, palette: palette,
                                                            pennant: pennant, heading: Self.heading(of: index),
                                                            width: width, scale: scale) {
                    made.append((index, image))
                }
            }
            await self?.finish(Drawn(pictures: made))
        }
    }

    private func finish(_ pictures: Drawn) {
        for (index, image) in pictures.pictures where drawn[index] == nil { drawn[index] = image }
        let ready = waiting
        waiting = []
        for each in ready { each() }
    }

    /// Finished pictures on their way to the main thread. A `CGImage` is
    /// immutable once made, so handing one across threads is safe.
    private struct Drawn: @unchecked Sendable {
        let pictures: [(Int, CGImage)]
    }
}
