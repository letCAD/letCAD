import Foundation
import OCCTSwift

// MARK: - Drawing an outline

// A flat outline of your own, drawn from point to point and closed with a straight line:
//
//     Outline(from: [0, 0], .line(to: [10, 0]), .arc(through: [12, 3], to: [10, 6]), .line(to: [0, 6]))
//     Outline(from: [0, -5], .corner([8, -5], r: 2), .corner([8, 5], r: 2), .line(to: [0, 5]))  // two round corners
//
// Cut it through a side like any profile, stand it up with `Extruded`, or join several with `Loft`.
public struct Outline: Profile, ProfilePrimitive {
    public enum Segment: Sendable {
        case line(to: SIMD2<Double>)
        case arc(through: SIMD2<Double>, to: SIMD2<Double>)
        case curve(SIMD2<Double>, SIMD2<Double>, to: SIMD2<Double>)  // leaves towards the first point, arrives from the second
        case corner(SIMD2<Double>, r: Double)  // straight to the point and round it, when the next side is straight too

        var end: SIMD2<Double> {
            switch self {
            case .line(let p), .arc(_, let p), .curve(_, _, let p), .corner(let p, _): p
            }
        }
        var kind: Int {
            switch self {
            case .line, .corner: 0
            case .arc: 1
            case .curve: 2
            }
        }
    }

    let start: SIMD2<Double>
    let segments: [Segment]  // closed: the last one ends at the start
    var notes: [String] = []  // from solving `Outline { rules }`: what is decided twice or not at all
    var solved = true  // false when its rules can't all hold, and it has no segments

    public init(from start: SIMD2<Double>, _ segments: Segment...) { self.init(start, segments) }

    // straight lines through the points
    public init(_ points: [SIMD2<Double>]) { self.init(points.first ?? .zero, points.dropFirst().map { .line(to: $0) }) }

    // straight sides round the points, each corner rounded by its own radius, 0 to leave it sharp:
    // `Outline(corners: [([0, 0], 2), ([10, 0], 2), ([10, 6], 0), ([0, 6], 0)])`
    public init(corners: [(SIMD2<Double>, r: Double)]) {
        guard corners.count > 2 else {
            self.init(corners.map(\.0))
            return
        }
        // drawn from the middle of the first side, then from where the last corner ends, so no side is in two pieces
        let middle = (corners[0].0 + corners[1].0) / 2
        let round = Outline(middle, (corners.dropFirst() + corners.prefix(1)).map { .corner($0.0, r: $0.r) })
        let last = round.segments.dropLast()
        self.init(last.last?.end ?? middle, Array(last))
    }

    init(_ start: SIMD2<Double>, _ segments: [Segment]) {
        self.start = start
        let d = (segments.last?.end ?? start) - start
        self.segments = Outline.turned(start, (d * d).sum() > 1e-18 ? segments + [.line(to: start)] : segments)
    }

    // each corner as a straight side up to its rounding, and the arc. A radius too big for the sides is made to fit
    private static func turned(_ start: SIMD2<Double>, _ segments: [Segment]) -> [Segment] {
        guard segments.contains(where: { if case .corner = $0 { true } else { false } }) else { return segments }
        var out: [Segment] = []
        var at = start
        for (i, segment) in segments.enumerated() {
            guard case .corner(let p, let r) = segment else {
                out.append(segment)
                at = segment.end
                continue
            }
            let next: SIMD2<Double>? = if i + 1 < segments.count {
                switch segments[i + 1] {
                case .line(let q), .corner(let q, _): q
                default: nil
                }
            } else { nil }
            let (back, on) = (at - p, (next ?? p) - p)
            let (lb, ln) = ((back * back).sum().squareRoot(), (on * on).sum().squareRoot())
            guard r > 0, lb > 1e-9, ln > 1e-9 else {
                if lb > 1e-9 { out.append(.line(to: p)) }
                at = p
                continue
            }
            let (a, b) = (back / lb, on / ln)
            let half = acos(max(-1, min(1, (a * b).sum()))) / 2
            let d = min(r / tan(half), lb, ln)  // from the corner to where the rounding starts
            let middle = a + b, lm = (middle * middle).sum().squareRoot()
            guard d > 1e-9, lm > 1e-9 else {
                out.append(.line(to: p))
                at = p
                continue
            }
            let radius = d * tan(half)
            if lb - d > 1e-9 { out.append(.line(to: p + a * d)) }
            out.append(.arc(through: p + middle / lm * (radius / sin(half) - radius), to: p + b * d))
            at = p + b * d
        }
        return out
    }

    public var description: String { solved ? "Outline of \(segments.count) sides" : "Outline whose rules can't all hold" }

    // the notes a solid made from it adds: why it couldn't be solved, or what its rules leave free
    var issues: [String] { notes.map { "Outline: \($0)" } }

    func wire(at z: Double) -> Wire? { wire(origin: SIMD3(0, 0, z), u: SIMD3(1, 0, 0), v: SIMD3(0, 1, 0)) }

    // drawn in any plane: x along u, y along v, from the origin. Public, for OCCTSwift code that lofts or sweeps it itself
    public func wire(origin: SIMD3<Double>, u: SIMD3<Double>, v: SIMD3<Double>) -> Wire? {
        let on = { (p: SIMD2<Double>) in origin + u * p.x + v * p.y }
        if segments.allSatisfy({ $0.kind == 0 }) { return Wire.polygon3D(([start] + segments.dropLast().map(\.end)).map(on)) }
        var pieces: [Wire] = []
        var at = start
        for segment in segments {
            let piece: Wire? = switch segment {
            case .line(let p), .corner(let p, _): Wire.line(from: on(at), to: on(p))
            case .arc(let middle, let p): Wire.arc(start: on(at), midpoint: on(middle), end: on(p))
            case .curve(let a, let b, let p): Wire.cubicBSpline(poles: [at, a, b, p].map(on))
            }
            guard let piece else { return nil }
            pieces.append(piece)
            at = segment.end
        }
        return Wire.join(pieces)
    }

    func tool(depth: Double) -> Shape? {
        guard let wire = wire(at: -depth) else { return nil }
        return Shape.extrude(profile: wire, direction: SIMD3(0, 0, 1), length: depth + SideFrame.margin)?.orientedForward()
    }

    func preview(depth: Double) -> SketchNode? {
        guard segments.count > 1 else { return nil }
        return SketchNode.extruded(points, height: depth + SideFrame.margin).placed(.translation(SIMD3(0, 0, -depth)))
    }

    // the outline as straight lines, for the preview: as many for every outline with the same segments, so a loft can pair them
    var points: [SIMD2<Double>] {
        var list: [SIMD2<Double>] = []
        var at = start
        for segment in segments {
            list.append(at)
            switch segment {
            case .line, .corner: break
            case .arc(let middle, let p):
                list += Outline.arc(at, middle, p, steps: 24).dropFirst().dropLast()
            case .curve(let a, let b, let p):
                for i in 1..<8 {
                    let t = Double(i) / 8, u = 1 - t
                    list.append(at * (u * u * u) + a * (3 * u * u * t) + b * (3 * u * t * t) + p * (t * t * t))
                }
            }
            at = segment.end
        }
        return list
    }

    private static func arc(_ a: SIMD2<Double>, _ m: SIMD2<Double>, _ b: SIMD2<Double>, steps: Int) -> [SIMD2<Double>] {
        let (p, q) = (m - a, b - a)
        let cross = 2 * (p.x * q.y - p.y * q.x)
        let even = (0...steps).map { a + q * (Double($0) / Double(steps)) }
        guard abs(cross) > 1e-12 else { return even }  // straight
        let (pp, qq) = ((p * p).sum(), (q * q).sum())
        let center = a + SIMD2(q.y * pp - p.y * qq, p.x * qq - q.x * pp) / cross
        let angle = { (v: SIMD2<Double>) in atan2(v.y - center.y, v.x - center.x) }
        let radius = ((a - center) * (a - center)).sum().squareRoot()
        // counterclockwise when the middle is on the right of the line from start to end
        var sweep = angle(b) - angle(a)
        if cross > 0 { if sweep < 0 { sweep += 2 * .pi } } else if sweep > 0 { sweep -= 2 * .pi }
        return (0...steps).map {
            let t = angle(a) + sweep * Double($0) / Double(steps)
            return center + SIMD2(cos(t), sin(t)) * radius
        }
    }
}

extension Outline {
    // equal sides, measured across the flats like a nut; a corner points along x
    public static func regular(_ sides: Int, acrossFlats width: Double) -> Outline {
        let corner = width / 2 / cos(.pi / Double(sides))
        return Outline((0..<sides).map { i in
            let a = 2 * .pi * Double(i) / Double(sides)
            return SIMD2(corner * cos(a), corner * sin(a))
        })
    }
}

// MARK: - Solids from outlines

// A profile stood up on z = 0: `Extruded(Slot(37, 12), h: 3)`, `Extruded(.regular(6, acrossFlats: 5.5), h: 4)`
public struct Extruded: Solid, Primitive {
    public typealias Body = Never
    let profile: any Profile
    let height: Double

    public init(_ profile: some Profile, h height: Double) { (self.profile, self.height) = (profile, height) }
    public init(_ outline: Outline, h height: Double) { (profile, self.height) = (outline, height) }

    // profiles are made as cutting tools, from -depth to a little above 0
    private var depth: Double { height - SideFrame.margin }

    private var notes: [String] { (profile as? Outline)?.issues ?? [] }

    func render() -> Rendered {
        var r = made("\(profile), \(height) high", height > 0 ? profile.solid(depth: depth)?.translated(by: SIMD3(0, 0, depth)) : nil)
        r.issues = notes + r.issues
        return r
    }

    func sketch() -> Sketched {
        guard height > 0, let node = profile.sketchTool(depth: depth) else { return Sketched(issues: notes + ["\(profile) could not be made"]) }
        return Sketched(solids: [node.placed(.translation(SIMD3(0, 0, depth)))], issues: notes)
    }
}

// A smooth skin through outlines at different heights. They need the same segments in the same order, so each
// side of one goes to the same side of the next
public struct Loft: Solid, Primitive {
    public typealias Body = Never
    let sections: [(z: Double, outline: Outline)]

    public init(_ sections: [(z: Double, outline: Outline)]) { self.sections = sections.sorted { $0.z < $1.z } }

    private var problem: String? {
        guard sections.count > 1 else { return "A loft needs at least two outlines" }
        if let unsolved = sections.first(where: { !$0.outline.solved }) { return unsolved.outline.issues.joined(separator: "; ") }
        let kinds = sections.map { $0.outline.segments.map(\.kind) }
        return kinds.allSatisfy { $0 == kinds[0] } ? nil : "A loft's outlines need the same segments in the same order"
    }

    func render() -> Rendered {
        if let problem { return Rendered(issues: [problem]) }
        var r = made("Loft through \(sections.count) outlines", loft(sections.map { $0.outline.wire(at: $0.z) }, precision: 1e-4))
        r.issues = notes + r.issues
        return r
    }

    func sketch() -> Sketched {
        if let problem { return Sketched(issues: [problem]) }
        return Sketched(solids: [.loft(thinned(sections.map { (z: $0.z, points: $0.outline.points) }))], issues: notes)
    }

    // each outline's notes once: a loft through sections of one sketch says the same thing for all of them
    private var notes: [String] {
        var out: [String] = []
        for issue in sections.flatMap(\.outline.issues) where !out.contains(issue) { out.append(issue) }
        return out
    }
}

func loft(_ wires: [Wire?], precision: Double) -> Shape? {
    let builder = ThruSectionsBuilder(isSolid: true, isRuled: false, precision: precision)
    builder.checkCompatibility(false)
    for wire in wires {
        guard let section = wire.flatMap({ Shape.fromWire($0) }) else { return nil }
        builder.addWire(section)
    }
    return builder.build() ? builder.shape?.orientedForward() : nil
}

// The preview draws a loft straight between its outlines, and every point costs time on the graphics card. Outlines and
// points that the straight sides between their neighbours pass within `tolerance` are left out.
func thinned(_ sections: [(z: Double, points: [SIMD2<Double>])], tolerance: Double = 0.02) -> [(z: Double, points: [SIMD2<Double>])] {
    guard sections.count > 1, let count = sections.first?.points.count, count > 3, sections.allSatisfy({ $0.points.count == count }) else { return sections }
    // the numbers to keep: from each one as far as everything skipped is close enough
    func kept(_ n: Int, _ close: (_ from: Int, _ skipped: Int, _ to: Int) -> Bool) -> [Int] {
        var keep = [0]
        while let from = keep.last, from < n - 1 {
            var to = from + 1
            while to + 1 < n, (from + 1...to).allSatisfy({ close(from, $0, to + 1) }) { to += 1 }
            keep.append(to)
        }
        return keep
    }
    let heights = kept(sections.count) { from, skipped, to in
        let (a, b, s) = (sections[from], sections[to], sections[skipped])
        let t = (s.z - a.z) / max(b.z - a.z, 1e-9)
        return (0..<count).allSatisfy { i in
            let d = a.points[i] * (1 - t) + b.points[i] * t - s.points[i]
            return (d * d).sum() < tolerance * tolerance
        }
    }
    let left = heights.map { sections[$0] }
    let corners = kept(count) { from, skipped, to in
        left.allSatisfy { s in
            let (a, e) = (s.points[from], s.points[to] - s.points[from])
            let w = s.points[skipped] - a, l = (e * e).sum()
            let d = w - e * (l > 1e-12 ? max(0, min(1, (w * e).sum() / l)) : 0)
            return (d * d).sum() < tolerance * tolerance
        }
    }
    return left.map { s in (z: s.z, points: corners.map { s.points[$0] }) }
}
