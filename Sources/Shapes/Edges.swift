import OCCTSwift

// Which edges an operation takes, chosen by a rule rather than a number, so the choice stays right
// when sizes change. Rules combine like build123d's and CadQuery's selectors:
//
//     .rounded(2)                                   // every edge
//     .rounded(2, edges: .vertical)                 // the upright ones
//     .rounded(1, edges: [.top, .bottom])           // either: an array is any of them
//     .rounded(1, edges: .top.excluding(.front))    // the top ones, but not those at the front
//
// `.top`, `.front` and the other sides are the edges lying in that side of the solid's bounding box.
public struct Edges: Sendable, ExpressibleByArrayLiteral {
    // what a rule sees: points along the edge, and the box around the whole solid
    public struct Edge: Sendable {
        public let points: [SIMD3<Double>]
        public let min, max: SIMD3<Double>  // the solid's bounding box
    }

    let test: @Sendable (Edge) -> Bool
    // what the instant preview knows the rule takes: all, vertical, top, bottom; nil for a rule it can't read
    let hint: Set<String>?

    public init(_ test: @escaping @Sendable (Edge) -> Bool) { (self.test, hint) = (test, nil) }
    init(hint: Set<String>, _ test: @escaping @Sendable (Edge) -> Bool) { (self.test, self.hint) = (test, hint) }

    // any of them
    public init(arrayLiteral rules: Edges...) {
        test = { edge in rules.contains { $0.test(edge) } }
        hint = rules.allSatisfy { $0.hint != nil } ? rules.reduce(into: Set<String>()) { $0.formUnion($1.hint!) } : nil
    }

    public static let all = Edges(hint: ["all"]) { _ in true }

    // straight and along the axis
    public static func parallel(to axis: Axis) -> Edges {
        Edges(hint: axis == .z ? ["vertical"] : ["parallel"]) { edge in
            guard let first = edge.points.first, let last = edge.points.last, length(last - first) > tolerance else { return false }
            return edge.points.allSatisfy { p in (0..<3).allSatisfy { $0 == axis.index || abs(p[$0] - first[$0]) < tolerance } }
        }
    }

    public static let vertical = parallel(to: .z)

    // flat in a plane of constant height, straight or curved
    public static let horizontal = Edges(hint: ["top", "bottom"]) { edge in
        guard let z = edge.points.first?.z else { return false }
        return edge.points.allSatisfy { abs($0.z - z) < tolerance }
    }

    // lying in that side of the bounding box
    public static func on(_ side: Side) -> Edges {
        Edges(hint: ["\(side)"]) { edge in
            let i = side.axis.index
            let plane = side.sign > 0 ? edge.max[i] : edge.min[i]
            return !edge.points.isEmpty && edge.points.allSatisfy { abs($0[i] - plane) < tolerance }
        }
    }

    public static let top = on(.top)
    public static let bottom = on(.bottom)
    public static let front = on(.front)
    public static let back = on(.back)
    public static let left = on(.left)
    public static let right = on(.right)

    public func excluding(_ other: Edges) -> Edges {
        let test = self.test
        return Edges { edge in test(edge) && !other.test(edge) }
    }

    // both
    public func and(_ other: Edges) -> Edges {
        let test = self.test
        return Edges { edge in test(edge) && other.test(edge) }
    }

    static let tolerance = 1e-4

    // the edges of the shape this selector takes
    func select(in shape: Shape) -> [OCCTSwift.Edge] {
        guard let b = shape.tightBounds else { return [] }
        return shape.edges().filter { test(Edge(points: $0.points(count: 9), min: b.min, max: b.max)) }
    }
}

func length(_ v: SIMD3<Double>) -> Double { (v * v).sum().squareRoot() }

extension Solid {
    // Rounds the chosen edges. A radius that is too big is tried at 75% and 50% before giving up,
    // with a warning either way, so the rest of the model still shows.
    public func rounded(_ radius: Double, edges selector: Edges = .all) -> Modified {
        Modified(self, { input in
            var r = input
            guard radius > 0, let shape = r.fused() else { return r }
            let edges = selector.select(in: shape)
            guard !edges.isEmpty else {
                r.issues.append("Rounding \(radius) mm: no edge matches")
                return r
            }
            for scale in [1, 0.75, 0.5] {
                if let done = shape.filleted(edges: edges, radius: radius * scale), done.isValid {
                    if scale < 1 { r.issues.append("Rounding \(radius) mm reduced to \(radius * scale) mm") }
                    r.solids = [done]
                    return r
                }
            }
            r.issues.append("Rounding \(radius) mm failed on \(edges.count) edges, left sharp")
            return r
        }, preview: { input in
            var r = input
            guard radius > 0, let node = r.fused() else { return r }
            if let done = node.rounded(radius, selector.hint) {
                r.solids = [done]
            } else {
                r.issues.append("Rounding \(radius) mm: these edges are shown sharp in the instant preview")
            }
            return r
        })
    }
}

extension Solid {
    // Several radii in one go, for edges that meet: one rounding after the other often fails there.
    // An edge takes the first radius whose rule it matches.
    //
    //     .rounded([(4, strapEdges), (6, .back), (1.5, .front)])
    public func rounded(_ roundings: [(radius: Double, edges: Edges)]) -> Modified {
        let name = "Rounding " + roundings.map { "\($0.radius)" }.joined(separator: ", ") + " mm"
        return Modified(self, { input in
            var r = input
            guard let shape = r.fused() else { return r }
            var taken = Set<Int>()
            var list: [(edgeIndex: Int, radius: Double)] = []
            for (radius, edges) in roundings {
                let mine = edges.select(in: shape).filter { taken.insert($0.index).inserted }
                if radius > 0, mine.isEmpty { r.issues.append("\(name): no edge matches for \(radius) mm") }
                if radius > 0.05 { list += mine.map { (edgeIndex: $0.index, radius: radius) } }
            }
            guard !list.isEmpty else { return r }
            for scale in [1, 0.75, 0.5] {
                guard let done = shape.blendedEdges(list.map { (edgeIndex: $0.edgeIndex, radius: $0.radius * scale) }),
                      done.isValid, done.solidCount == shape.solidCount else { continue }
                if scale < 1 { r.issues.append("\(name) reduced to \(Int(scale * 100))%") }
                r.solids = [done]
                return r
            }
            r.issues.append("\(name) failed on \(list.count) edges, left sharp")
            return r
        }, preview: { input in
            var r = input
            if roundings.contains(where: { $0.radius > 0 }) { r.issues.append("\(name): these edges are shown sharp in the instant preview") }
            return r
        })
    }
}
