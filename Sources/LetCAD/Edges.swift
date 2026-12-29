import OCCTSwift

/// Which edges an operation takes, chosen by a rule rather than a number, so the choice stays right
/// when sizes change. Rules combine like build123d's and CadQuery's selectors:
///
/// ```swift
/// .fillet(2)                                   // every edge
/// .fillet(2, edges: .vertical)                 // the upright ones
/// .fillet(1, edges: [.top, .bottom])           // either: an array is any of them
/// .fillet(1, edges: .top.excluding(.front))    // the top ones, but not those at the front
/// .fillet(0.5, edges: .new)                    // the ones the last cut made
/// .chamfer(1, edges: .circles.and(.top))       // the rims of round holes in the top
/// ```
///
/// `.top`, `.front` and the other sides are the edges lying in that side of the solid's bounding box.
public struct Edges: Sendable, ExpressibleByArrayLiteral {
    /// What a rule sees: points along the edge, and the box around the whole solid.
    public struct Edge: Sendable {
        public let points: [SIMD3<Double>]
        /// The solid's bounding box.
        public let min, max: SIMD3<Double>
        public let kind: Kind
        public let length: Double
        /// Not on the solid as it was before the last boolean or cut.
        public let isNew: Bool
        let tags: Tags?  // the solids marked with `tagged`, for `.of`
        let index: Int  // in the solid's `edges()`

        /// Along the surface of a solid marked `.tagged(name)`, all the way, and not the seam of a round face.
        public func lies(on tag: String) -> Bool {
            guard let tags, let shapes = tags.shapes[tag], points.count > 2 else { return false }
            let probes = [points[points.count / 3], points[points.count / 2], points[2 * points.count / 3]]
            return shapes.contains { shape in probes.allSatisfy { shape.classify(point: $0, tolerance: Edges.tolerance * 10) == .onBoundary } }
                && !tags.isSeam(index)
        }
    }

    /// What an edge is: straight, part of a circle, or any other curve.
    public enum Kind: Sendable {
        case line, circle, curve
    }

    // which of the solid's edges the rule takes, given all of them: most rules look at one edge at a time,
    // `at(_:)` compares an edge with the others
    let choose: @Sendable ([Edge]) -> [Bool]
    // what the instant preview knows the rule takes: all, vertical, top, bottom; nil for a rule it can't read
    let hint: Set<String>?
    private(set) var mayBeNone = false

    /// A rule of your own, asked about each edge.
    public init(_ test: @escaping @Sendable (Edge) -> Bool) {
        choose = { edges in edges.map(test) }
        hint = nil
    }

    init(hint: Set<String>, _ test: @escaping @Sendable (Edge) -> Bool) {
        choose = { edges in edges.map(test) }
        self.hint = hint
    }

    init(all choose: @escaping @Sendable ([Edge]) -> [Bool]) {
        self.choose = choose
        hint = nil
    }

    /// Any of them.
    public init(arrayLiteral rules: Edges...) {
        choose = { edges in
            let taken = rules.map { $0.choose(edges) }
            return edges.indices.map { i in taken.contains { $0[i] } }
        }
        hint = rules.allSatisfy { $0.hint != nil } ? rules.reduce(into: Set<String>()) { $0.formUnion($1.hint!) } : nil
    }

    /// Every edge.
    public static let all = Edges(hint: ["all"]) { _ in true }

    /// Straight and along the axis.
    public static func parallel(to axis: Axis) -> Edges {
        Edges(hint: axis == .z ? ["vertical"] : ["parallel"]) { edge in
            guard let first = edge.points.first, let last = edge.points.last, length(last - first) > tolerance else { return false }
            return edge.points.allSatisfy { p in (0..<3).allSatisfy { $0 == axis.index || abs(p[$0] - first[$0]) < tolerance } }
        }
    }

    /// The upright edges.
    public static let vertical = parallel(to: .z)

    /// Flat in a plane of constant height, straight or curved.
    public static let horizontal = Edges(hint: ["top", "bottom"]) { edge in
        guard let z = edge.points.first?.z else { return false }
        return edge.points.allSatisfy { abs($0.z - z) < tolerance }
    }

    /// Lying in that side of the bounding box.
    public static func on(_ side: Side) -> Edges {
        Edges(hint: ["\(side)"]) { edge in
            let i = side.axis.index
            let plane = side.sign > 0 ? edge.max[i] : edge.min[i]
            return !edge.points.isEmpty && edge.points.allSatisfy { abs($0[i] - plane) < tolerance }
        }
    }

    /// The edges in the top of the solid.
    public static let top = on(.top)
    /// The edges in the bottom of the solid.
    public static let bottom = on(.bottom)
    /// The edges in the front of the solid, the side facing -Y.
    public static let front = on(.front)
    /// The edges in the back of the solid.
    public static let back = on(.back)
    /// The edges in the left side of the solid.
    public static let left = on(.left)
    /// The edges in the right side of the solid.
    public static let right = on(.right)

    // MARK: By what they are

    /// The straight edges.
    public static let straight = Edges { $0.kind == .line }
    /// Whole circles and arcs: the rims of holes and round corners.
    public static let circles = Edges { $0.kind == .circle }
    /// Every edge that isn't straight.
    public static let curved = Edges { $0.kind != .line }

    /// The edges longer than `mm`.
    public static func longer(than mm: Double) -> Edges { Edges { $0.length > mm } }
    /// The edges shorter than `mm`.
    public static func shorter(than mm: Double) -> Edges { Edges { $0.length < mm } }

    /// Whole length inside the region, in the solid's own coordinates; leave an axis out for no limit.
    public static func within(x: ClosedRange<Double> = -.infinity...(.infinity), y: ClosedRange<Double> = -.infinity...(.infinity),
                              z: ClosedRange<Double> = -.infinity...(.infinity)) -> Edges {
        Edges { edge in !edge.points.isEmpty && edge.points.allSatisfy { x.contains($0.x) && y.contains($0.y) && z.contains($0.z) } }
    }

    // MARK: By where they came from

    /// The edges the last boolean or `cut(on:)` made, and anything since: the rim of a hole just cut, the seam where
    /// a boss was added. They follow the cut wherever the sizes move it, which a position rule can't.
    ///
    /// ```swift
    /// Box(40, 30, 10).subtracting { Cylinder(d: 8, h: 20) }.chamfer(0.8, edges: .new)
    /// ```
    public static let new = Edges { $0.isNew }

    /// The edges along the surface of a solid marked with `.tagged(name)`, wherever it is now and however many
    /// steps ago it was added or cut. Clicking an edge in the viewer writes these for you.
    ///
    /// ```swift
    /// Box(40, 30, 10)
    ///     .subtracting { Cylinder(d: 8, h: 20).tagged("hole") }
    ///     .chamfer(0.5, edges: .of("hole").at(.top))  // the hole's rim on top, not the one underneath
    /// ```
    public static func of(_ tag: String) -> Edges { Edges { $0.lies(on: tag) } }

    /// The edges this rule takes, but not those the other takes.
    public func excluding(_ other: Edges) -> Edges {
        let choose = self.choose
        return Edges(all: { edges in zip(choose(edges), other.choose(edges)).map { $0 && !$1 } })
    }

    /// Both.
    public func and(_ other: Edges) -> Edges {
        let choose = self.choose
        return Edges(all: { edges in zip(choose(edges), other.choose(edges)).map { $0 && $1 } })
    }

    /// Of the edges this rule takes, the ones furthest that way: `.of("hole").at(.top)` is the hole's top rim
    /// wherever the hole ends, which `.top` alone can't say when the hole stops inside the solid.
    public func at(_ side: Side) -> Edges {
        let choose = self.choose
        return Edges(all: { edges in
            let taken = choose(edges), i = side.axis.index
            let along = zip(edges, taken).filter { $0.1 }.flatMap { pair in pair.0.points.map { $0[i] } }
            guard let end = side.sign > 0 ? along.max() : along.min() else { return taken }
            return zip(edges, taken).map { edge, take in take && edge.points.allSatisfy { abs($0[i] - end) < Edges.tolerance } }
        })
    }

    /// The same rule, without a note when no edge matches: for edges that are only there at some sizes.
    public var ifAny: Edges {
        var rule = self
        rule.mayBeNone = true
        return rule
    }

    static let tolerance = 1e-4

    // what rules see of each of the shape's edges, in the order of `shape.edges()`
    static func seen(in shape: Shape, before: Shape? = nil, tags: [Tag] = []) -> [Edge] {
        guard let b = shape.tightBounds else { return [] }
        let old = before.map { OldEdges($0) }
        let all = shape.edges()
        let marked = tags.isEmpty ? nil : Tags(tags, shape, all)
        return all.map { e in
            let points = e.points(count: 9)
            let kind: Kind = switch e.curveType {
            case .line: .line
            case .circle: .circle
            default: .curve
            }
            let isNew = old.map { !$0.contains(points) } ?? false
            return Edge(points: points, min: b.min, max: b.max, kind: kind, length: e.length, isNew: isNew, tags: marked, index: e.index)
        }
    }

    // the edges of the shape this selector takes; `before` is the solid before the last boolean, for `.new`
    func select(in shape: Shape, before: Shape? = nil, tags: [Tag] = []) -> [OCCTSwift.Edge] {
        let taken = choose(Edges.seen(in: shape, before: before, tags: tags))
        return zip(shape.edges(), taken).filter { $0.1 }.map { $0.0 }
    }
}

// a solid marked with `tagged`, where it is now
struct Tag {
    let name: String
    let shape: Shape
}

// the tagged solids by name, shared by every edge of one selection
final class Tags: @unchecked Sendable {
    let shapes: [String: [Shape]]
    private let solid: Shape
    private let edges: [OCCTSwift.Edge]

    init(_ tags: [Tag], _ solid: Shape, _ edges: [OCCTSwift.Edge]) {
        shapes = Dictionary(grouping: tags, by: \.name).mapValues { $0.map(\.shape) }
        (self.solid, self.edges) = (solid, edges)
    }

    // where a round face meets itself: not an edge anyone rounds
    func isSeam(_ i: Int) -> Bool {
        guard edges.indices.contains(i) else { return false }
        return edges[i].adjacentFaces(in: solid)?.contains { edges[i].isSeam(on: $0) } ?? false
    }
}

extension Solid {
    /// Gives the solid a name that edge rules can use after it has been joined or cut: `.of("hole")` takes the
    /// edges along its surface, wherever the sizes put it. It changes nothing else.
    ///
    /// ```swift
    /// .subtracting { Cylinder(d: 8, h: 20).tagged("hole") }
    /// .chamfer(0.5, edges: .of("hole"))
    /// ```
    public func tagged(_ name: String) -> Modified {
        Modified(self, { input in
            var r = input
            guard let shape = r.fused() else { return r }
            r.tags.append(Tag(name: name, shape: shape))
            return r
        }, preview: { input in
            var r = input
            if let node = r.fused() { r.tags.append(SketchTag(name: name, node: node)) }
            return r
        })
    }
}

// The edges of a solid before a boolean. An edge of the result is old when it lies along one of them:
// a cut shortens edges, it doesn't make them new
private struct OldEdges {
    let edges: [(edge: OCCTSwift.Edge, min: SIMD3<Double>, max: SIMD3<Double>)]

    init(_ shape: Shape) {
        edges = shape.edges().compactMap { e in e.bounds.map { (e, $0.min, $0.max) } }
    }

    func contains(_ points: [SIMD3<Double>]) -> Bool {
        guard points.count > 2 else { return false }
        // a point a third of the way along, and two thirds: not the ends, which new edges share with old ones
        let probes = [points[points.count / 3], points[2 * points.count / 3]]
        let t = Edges.tolerance * 10
        return edges.contains { old in
            probes.allSatisfy { p in
                (0..<3).allSatisfy { p[$0] > old.min[$0] - t && p[$0] < old.max[$0] + t } && (old.edge.distance(to: p) ?? .infinity) < t
            }
        }
    }
}

func length(_ v: SIMD3<Double>) -> Double { (v * v).sum().squareRoot() }

// OpenCascade refuses many roundings that meet exactly in the middle, as in a round end, where the face between them would
// have no width at all. A thousandth smaller they work: 0.01 mm on a 10 mm radius. Closer than that also makes a solid, and one
// that looks right, but OpenCascade then takes some points outside it for inside, which later cuts depend on.
private let nearlyFull = 0.999

extension Solid {
    /// Rounds the chosen edges, up to half the width for a round end. Where OpenCascade can't make roundings meet exactly,
    /// the radius is a thousandth smaller. One that is too big is tried at 75% and 50% before giving up, with a warning either
    /// way, so the rest of the model still shows.
    ///
    /// ```swift
    /// Box(20, 40, 10).fillet(10, edges: .vertical)  // two round ends
    /// ```
    public func fillet(_ radius: Double, edges selector: Edges = .all, file: String = #fileID, line: Int = #line, column: Int = #column) -> Modified {
        Modified(self, { input in
            var r = input
            if Picking.capture(&r, file, line) { return r }
            guard radius > 0, let shape = r.fused() else { return r }
            let edges = selector.select(in: shape, before: r.before, tags: r.tags)
            guard !edges.isEmpty else {
                r.issues.append("Rounding \(radius) mm: no edge matches")
                return r
            }
            for scale in [1, nearlyFull, 0.75, 0.5] {
                if let done = shape.filleted(edges: edges, radius: radius * scale), done.isValid,
                   scale != nearlyFull || done.solidCount == shape.solidCount {
                    if scale < nearlyFull { r.issues.append("Rounding \(radius) mm reduced to \(radius * scale) mm") }
                    r.solids = [done]
                    return r
                }
            }
            r.issues.append("Rounding \(radius) mm failed on \(edges.count) edges, left sharp")
            return r
        }, preview: { input in
            var r = input
            guard radius > 0, let node = r.fused() else { return r }
            if let done = node.fillet(radius, selector.hint) {
                r.solids = [done]
            } else {
                r.issues.append("Rounding \(radius) mm: these edges are shown sharp in the instant preview")
                r.unsure = true
            }
            return r
        }, slow: true, at: CodeLine(file: file, line: line, column: column))
    }
}

extension Solid {
    /// Several radii in one go, for edges that meet: one rounding after the other often fails there.
    /// An edge takes the first radius whose rule it matches.
    ///
    /// ```swift
    /// .fillet([(4, strapEdges), (6, .back), (1.5, .front)])
    /// ```
    public func fillet(_ roundings: [(radius: Double, edges: Edges)], file: String = #fileID, line: Int = #line, column: Int = #column) -> Modified {
        fillet(firstOf: [roundings], file: file, line: line, column: column)
    }

    /// The same with other choices to fall back on: the first that works at full size is used, and only the last one is
    /// made smaller. For edges where OpenCascade takes some radii and fails on others close by.
    ///
    /// ```swift
    /// .fillet(firstOf: [[(3, sides), (2, tips)], [(3, sides), (1.7, tips)]])
    /// ```
    public func fillet(firstOf choices: [[(radius: Double, edges: Edges)]], file: String = #fileID, line: Int = #line, column: Int = #column) -> Modified {
        func name(_ roundings: [(radius: Double, edges: Edges)]) -> String {
            "Rounding " + roundings.map { "\(($0.radius * 1000).rounded() / 1000)" }.joined(separator: ", ") + " mm"
        }
        return Modified(self, { input in
            var r = input
            if Picking.capture(&r, file, line) { return r }
            guard let shape = r.fused() else { return r }
            let seen = Edges.seen(in: shape, before: r.before, tags: r.tags), all = shape.edges()
            for (i, roundings) in choices.enumerated() {
                let last = i == choices.count - 1
                var taken = Set<Int>()
                var list: [(edgeIndex: Int, radius: Double)] = []
                for (radius, edges) in roundings {
                    let mine = zip(all, edges.choose(seen)).filter { $0.1 }.map { $0.0 }.filter { taken.insert($0.index).inserted }
                    if i == 0, radius > 0, mine.isEmpty, !edges.mayBeNone { r.issues.append("\(name(roundings)): no edge matches for \(radius) mm") }
                    if radius > 0.05 { list += mine.map { (edgeIndex: $0.index, radius: radius) } }
                }
                guard !list.isEmpty else { return r }
                for scale in last ? [1, nearlyFull, 0.75, 0.5] : [1, nearlyFull] {
                    guard let done = shape.blendedEdges(list.map { (edgeIndex: $0.edgeIndex, radius: $0.radius * scale) }),
                          done.isValid, done.solidCount == shape.solidCount else { continue }
                    if scale < nearlyFull { r.issues.append("\(name(roundings)) reduced to \(Int(scale * 100))%") }
                    r.solids = [done]
                    return r
                }
                if last { r.issues.append("\(name(roundings)) failed on \(list.count) edges, left sharp") }
            }
            return r
        }, preview: { input in
            var r = input
            if let first = choices.first, first.contains(where: { $0.radius > 0 }) {
                r.issues.append("\(name(first)): these edges are shown sharp in the instant preview")
                r.unsure = true
            }
            return r
        }, slow: true, at: CodeLine(file: file, line: line, column: column))
    }
}

// MARK: - Chamfers and rounding that changes along the edge

extension Solid {
    /// Bevels the chosen edges at 45°, `size` back from the edge on both faces. Like rounding, a size that is too
    /// big is tried at 75% and 50% first.
    ///
    /// ```swift
    /// Box(40, 30, 10).chamfer(1, edges: .top)
    /// ```
    public func chamfer(_ size: Double, edges selector: Edges = .all, file: String = #fileID, line: Int = #line, column: Int = #column) -> Modified {
        Modified(self, { input in
            var r = input
            if Picking.capture(&r, file, line) { return r }
            guard size > 0, let shape = r.fused() else { return r }
            let edges = selector.select(in: shape, before: r.before, tags: r.tags)
            guard !edges.isEmpty else {
                r.issues.append("Chamfering \(size) mm: no edge matches")
                return r
            }
            for scale in [1, 0.75, 0.5] {
                guard let builder = ChamferBuilder(shape: shape) else { break }
                guard edges.allSatisfy({ builder.addEdge($0, distance: size * scale) }),
                      let done = builder.build(), done.isValid, done.solidCount == shape.solidCount else { continue }
                if scale < 1 { r.issues.append("Chamfering \(size) mm reduced to \(size * scale) mm") }
                r.solids = [done]
                return r
            }
            r.issues.append("Chamfering \(size) mm failed on \(edges.count) edges, left sharp")
            return r
        }, preview: { input in
            var r = input
            guard size > 0, let node = r.fused() else { return r }
            if let done = node.chamfer(size, selector.hint) {
                r.solids = [done]
            } else {
                r.issues.append("Chamfering \(size) mm: these edges are shown sharp in the instant preview")
                r.unsure = true
            }
            return r
        }, slow: true, at: CodeLine(file: file, line: line, column: column))
    }

    /// Rounding that changes along each edge, from one radius to another, and `through` a third halfway if there is one.
    /// It goes from the left end of an edge to the right one, from front to back, and from the bottom to the top.
    ///
    /// ```swift
    /// .fillet(from: 2, to: 6, edges: .vertical)                          // 2 mm at the foot, 6 mm at the top
    /// .fillet(from: 1, through: 6, to: 1, edges: .top.and(.front))       // widest in the middle
    /// .fillet(from: 2, to: 6, toward: .left, edges: .top)                // all round the top, widest on the left
    /// ```
    ///
    /// `toward` is for edges that meet: it measures across all of them together, from one end to the other, so they have the
    /// same radius where they meet, and an edge that goes straight across has one radius all along. The rim of a round hole
    /// has no ends, so there it needs a side to go `toward`. A radius of 0 fades out.
    public func fillet(from start: Double, through middle: Double? = nil, to end: Double, toward side: Side? = nil, edges selector: Edges, file: String = #fileID, line: Int = #line, column: Int = #column) -> Modified {
        var radii = [(at: 0.0, r: start), (at: 1.0, r: end)]
        if let middle { radii.insert((at: 0.5, r: middle), at: 1) }
        let name = "Rounding " + radii.map { "\($0.r)" }.joined(separator: " to ") + " mm"
        return fillet(radii, toward: side, edges: selector, name: name, CodeLine(file: file, line: line, column: column))
    }

    /// The same with radii at places of your own, 0 where an edge starts and 1 where it ends. The change in between is
    /// smooth and stays between the radii given.
    ///
    /// ```swift
    /// .fillet([(at: 0, r: 1), (at: 0.2, r: 6), (at: 1, r: 1)], edges: .top.and(.front))   // widest near the left end
    /// ```
    public func fillet(_ radii: [(at: Double, r: Double)], toward side: Side? = nil, edges selector: Edges, file: String = #fileID, line: Int = #line, column: Int = #column) -> Modified {
        let name = "Rounding " + radii.map { "\($0.r)" }.joined(separator: ", ") + " mm"
        return fillet(radii, toward: side, edges: selector, name: name, CodeLine(file: file, line: line, column: column))
    }

    private func fillet(_ radii: [(at: Double, r: Double)], toward side: Side?, edges selector: Edges, name: String, _ at: CodeLine) -> Modified {
        Modified(self, { input in
            var r = input
            if Picking.capture(&r, at.file, at.line) { return r }
            guard radii.contains(where: { $0.r > 0 }), let shape = r.fused() else { return r }
            guard let law = RadiusLaw(radii) else {
                r.issues.append("\(name): the places must go up, from 0 to 1, and no radius can be below 0")
                return r
            }
            let edges = selector.select(in: shape, before: r.before, tags: r.tags)
            guard !edges.isEmpty else {
                r.issues.append("\(name): no edge matches")
                return r
            }
            guard let laws = law.along(edges, of: shape, toward: side) else {
                r.issues.append("\(name): the edges don't go toward the \(side.map { "\($0)" } ?? "end"), left sharp")
                return r
            }
            // a rim that ends where it starts can't have two radii there
            if side == nil, law.points.first?.r != law.points.last?.r, edges.contains(where: { edge in
                let ends = edge.points(count: 2)
                return ends.count == 2 && length(ends[0] - ends[1]) < Edges.tolerance
            }) {
                r.issues.append("\(name): a closed edge has no ends, say which side it goes `toward`")
                return r
            }
            // where such roundings meet at a sharp corner, OpenCascade fails at about one size in six, a different one on each kind
            // of processor, and works at sizes a hair away: so those are tried first, none more than a thousandth smaller
            for scale in [1, 0.99999, 0.9999, 0.9997, 0.9995, nearlyFull, 0.75, 0.5] {
                let list = laws.map { edge, points in
                    EvolvingFilletEdge(edge: edge, radiusPoints: points.map { ($0.at, max($0.r * scale, RadiusLaw.least)) })
                }
                if let done = shape.filletEvolving(list), done.isValid, done.solidCount == shape.solidCount {
                    if scale < nearlyFull { r.issues.append("\(name) reduced to \(Int(scale * 100))%") }
                    r.solids = [done]
                    return r
                }
            }
            r.issues.append("\(name) failed on \(edges.count) edges, left sharp")
            return r
        }, preview: { input in
            var r = input
            guard radii.contains(where: { $0.r > 0 }) else { return r }
            r.issues.append("\(name): these edges are shown sharp in the instant preview")
            r.unsure = true
            return r
        }, slow: true, at: at)
    }
}

// A radius that changes along an edge. OpenCascade draws its own curve through the radii it is given, which can go far
// past them: 1, 6 and 1 mm at 0, 0.2 and 1 came out 7.9 mm wide. So it gets this curve instead, at enough places
struct RadiusLaw {
    typealias Point = (at: Double, r: Double)

    static let least = 0.01  // OpenCascade has no rounding of 0 mm, so one that fades out ends in this

    let points: [Point]
    private let slopes: [Double]

    init?(_ radii: [Point]) {
        guard let first = radii.first, let last = radii.last, radii.allSatisfy({ $0.r >= 0 && $0.r.isFinite && (0...1).contains($0.at) }),
              zip(radii, radii.dropFirst()).allSatisfy({ $1.at - $0.at > 1e-6 }) else { return nil }
        // the first and last radius go on to the ends
        points = (first.at > 0 ? [(0, first.r)] : []) + radii + (last.at < 1 ? [(1, last.r)] : [])
        let steps = zip(points, points.dropFirst()).map { ($1.r - $0.r) / ($1.at - $0.at) }
        let widths = zip(points, points.dropFirst()).map { $1.at - $0.at }
        // a cubic between each two that stays between them (Fritsch and Butland), eased at the ends as OpenCascade does for two radii
        slopes = points.indices.map { i in
            if i == 0 { return steps[0] * 3 / 7 }
            if i == steps.count { return steps[i - 1] * 3 / 7 }
            let (a, b) = (steps[i - 1], steps[i])
            guard a * b > 0 else { return 0 }
            let (u, v) = (2 * widths[i] + widths[i - 1], widths[i] + 2 * widths[i - 1])
            return (u + v) / (u / a + v / b)
        }
    }

    func radius(at t: Double) -> Double {
        let i = min(max((points.lastIndex { $0.at <= t } ?? 0), 0), points.count - 2)
        let (p, q) = (points[i], points[i + 1])
        let w = q.at - p.at, x = min(max((t - p.at) / w, 0), 1)
        return p.r + x * (w * slopes[i] + x * (3 * (q.r - p.r) - w * (2 * slopes[i] + slopes[i + 1]) + x * (w * (slopes[i] + slopes[i + 1]) - 2 * (q.r - p.r))))
    }

    // the radii for each edge, at places from its start to its end; nil when all the edges go straight across `side`
    func along(_ edges: [OCCTSwift.Edge], of shape: Shape, toward side: Side?) -> [(edge: OCCTSwift.Edge, points: [Point])]? {
        let runs = RadiusLaw.runs(edges, of: shape)
        guard let side else {
            let chosen = Set(edges.map(\.index))
            return runs.filter { chosen.contains($0.edge.index) }.map { edge, backwards in
                let ends = edge.points(count: 2)
                guard let way = ends.first.flatMap({ first in ends.last.map { $0 - first } }) else { return (edge, sampled(from: 0, to: 1)) }
                let longest = (0..<3).max { abs(way[$0]) < abs(way[$1]) - Edges.tolerance } ?? 0
                let falls = way[longest] < 0
                return (edge, falls != backwards ? sampled(from: 1, to: 0) : sampled(from: 0, to: 1))
            }
        }
        let steps = 32
        let ways = runs.map { edge, backwards in
            let way = (EdgeCurve(edge)?.points(count: steps + 1) ?? edge.points(count: steps + 1)).map { $0[side.axis.index] * side.sign }
            return (edge: edge, way: backwards ? way.reversed() : way)
        }
        guard let low = ways.flatMap(\.way).min(), let high = ways.flatMap(\.way).max(), high - low > Edges.tolerance else { return nil }
        return ways.map { edge, way in
            let places = way.map { ($0 - low) / (high - low) }
            guard let first = places.first, let last = places.last else { return (edge, sampled(from: 0, to: 1)) }
            if edge.curveType == .line { return (edge, sampled(from: first, to: last)) }
            return (edge, places.enumerated().map { (Double($0.offset) / Double(places.count - 1), radius(at: $0.element)) })
        }
    }

    // OpenCascade rounds edges that run smoothly into each other as one, with the ones between that weren't chosen, and
    // measures along all of them the same way, which is backwards for some
    private static func runs(_ edges: [OCCTSwift.Edge], of shape: Shape) -> [(edge: OCCTSwift.Edge, backwards: Bool)] {
        guard let builder = FilletBuilder(shape: shape) else { return edges.map { ($0, false) } }
        for edge in edges { builder.addEdge(edge, radius: 1) }
        let all = Dictionary(grouping: shape.edges()) { builder.contour(for: $0) }
        guard builder.contourCount > 0 else { return edges.map { ($0, false) } }  // none it can round: it says so later
        return (0..<builder.contourCount).flatMap { i in
            (0..<builder.edgeCount(contour: i + 1)).compactMap { j -> (edge: OCCTSwift.Edge, backwards: Bool)? in
                guard let piece = builder.edge(contour: i + 1, index: j + 1), let points = piece.edges().first?.points(count: 5),
                      let edge = all[i + 1]?.first(where: { zip($0.points(count: 5), points).allSatisfy { length($0 - $1) < 1e-6 } }) else { return nil }
                return (edge, piece.orientation == .reversed)
            }
        }
    }

    // along a straight edge that goes from one place to another
    private func sampled(from a: Double, to b: Double) -> [Point] {
        let (low, high) = (min(a, b), max(a, b))
        guard high - low > 1e-6 else { return [(0, radius(at: a)), (1, radius(at: a))] }
        let whole = low < 1e-6 && high > 1 - 1e-6
        // two radii end to end is a curve OpenCascade has itself
        var places = whole && points.count == 2 ? [0, 1] : [low]
        if places.count == 1 {
            let stops = [low] + points.map(\.at).filter { $0 > low + 1e-6 && $0 < high - 1e-6 } + [high]
            for (p, q) in zip(stops, stops.dropFirst()) { places += (1...12).map { p + (q - p) * Double($0) / 12 } }
        }
        let list = places.map { (at: ($0 - a) / (b - a), r: radius(at: $0)) }
        return (a < b ? list : list.reversed()).map { (min(max($0.at, 0), 1), $0.r) }
    }
}
