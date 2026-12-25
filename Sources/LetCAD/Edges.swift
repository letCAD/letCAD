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

    /// Rounding that grows or shrinks along each edge, from `start` at one end to `end` at the other.
    ///
    /// ```swift
    /// .fillet(from: 1, to: 4, edges: .vertical.and(.back))
    /// ```
    public func fillet(from start: Double, to end: Double, edges selector: Edges, file: String = #fileID, line: Int = #line, column: Int = #column) -> Modified {
        let name = "Rounding \(start) to \(end) mm"
        return Modified(self, { input in
            var r = input
            if Picking.capture(&r, file, line) { return r }
            guard start > 0, end > 0, let shape = r.fused() else { return r }
            let edges = selector.select(in: shape, before: r.before, tags: r.tags)
            guard !edges.isEmpty else {
                r.issues.append("\(name): no edge matches")
                return r
            }
            for scale in [1, 0.75, 0.5] {
                if let done = shape.filleted(edges: edges, startRadius: start * scale, endRadius: end * scale), done.isValid,
                   done.solidCount == shape.solidCount {
                    if scale < 1 { r.issues.append("\(name) reduced to \(Int(scale * 100))%") }
                    r.solids = [done]
                    return r
                }
            }
            r.issues.append("\(name) failed on \(edges.count) edges, left sharp")
            return r
        }, preview: { input in
            var r = input
            r.issues.append("\(name): these edges are shown sharp in the instant preview")
            r.unsure = true
            return r
        }, slow: true, at: CodeLine(file: file, line: line, column: column))
    }
}
