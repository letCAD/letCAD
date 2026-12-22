import Foundation
import OCCTSwift

/// How thick a solid's walls are, to check a minimum wall for printing or moulding.
///
/// ```swift
/// let walls = try #require(built.walls(of: "cup", thinnerThan: 1.2))
/// #expect(walls.spots.isEmpty, "\(walls.spots.first?.description ?? "")")  // in a test, so CI fails on a thin wall
/// ```
///
/// Rays go into the solid from points all over its surface, straight in, and the wall is as thick as the distance to
/// where they come out on the other side. A ray that comes out through a side at a steep angle, near an inside corner,
/// isn't counted. A place counts as thin only when it is thin over a few mm², so the tip of a sharp wedge, like the corner
/// where two strokes of an engraved letter meet, is left out. Long thin edges still count: a knife edge, a thread's crest,
/// a narrow ridge between engraved letters, so leave parts with those out of a wall check, or expect them.
public struct WallSpot: CustomStringConvertible, Sendable {
    /// Mm.
    public var thickness: Double
    /// Where the ray went in, and where it came out on the other side.
    public var points: (SIMD3<Double>, SIMD3<Double>)

    public var description: String {
        let p = points.0
        return "wall \(String(format: "%.2f", thickness)) mm at (\(String(format: "%.1f, %.1f, %.1f", p.x, p.y, p.z)))"
    }
}

/// What a wall check found.
public struct Walls: Sendable {
    /// The thinnest place, leaving out sharp tips; nil when no ray came out, such as for a shape that isn't closed.
    public var thinnest: WallSpot?
    /// Thinner than asked, thinnest first, each a few mm from the others.
    public var spots: [WallSpot]
}

/// Nil when the shape couldn't be meshed.
public func walls(of shape: Shape, thinnerThan limit: Double, deflection: Double = 0.02, samples: Int = 40_000, spots: Int = 8) -> Walls? {
    guard let mesh = shape.mesh(linearDeflection: deflection, angularDeflection: 0.3) else { return nil }
    let points = mesh.vertices.map { SIMD3<Double>(Double($0.x), Double($0.y), Double($0.z)) }
    return walls(points: points, triangles: mesh.indices.map { Int($0) }, thinnerThan: limit, samples: samples, spots: spots)
}

extension Built {
    /// The walls of a part, see `walls(of:thinnerThan:)`.
    public func walls(of part: String, thinnerThan limit: Double) -> Walls? {
        self[part].flatMap { LetCAD.walls(of: $0, thinnerThan: limit) }
    }
}

extension Solid {
    /// Where the walls are thinner than `limit`, and how thin the thinnest is.
    public func walls(thinnerThan limit: Double) -> Walls? {
        shape.flatMap { LetCAD.walls(of: $0, thinnerThan: limit) }
    }
}

/// The same on a triangle mesh: three indices into `points` for each triangle, wound anticlockwise seen from outside
/// (a mesh wound the other way round is turned). Points are spread over the surface about `limit / 2` apart, fewer on a
/// big part so there are about `samples` of them; every triangle gets one at least, so small details are all tried.
public func walls(points: [SIMD3<Double>], triangles: [Int], thinnerThan limit: Double, samples: Int = 40_000, spots: Int = 8) -> Walls {
    var faces: [WallTriangle] = []
    faces.reserveCapacity(triangles.count / 3)
    var signedVolume = 0.0
    for t in stride(from: 0, to: triangles.count - 2, by: 3) {
        let (a, b, c) = (points[triangles[t]], points[triangles[t + 1]], points[triangles[t + 2]])
        let n = cross(b - a, c - a)
        let twice = length(n)
        guard twice > 1e-12 else { continue }
        signedVolume += dot(a, cross(b, c))
        faces.append(WallTriangle(a: a, b: b, c: c, normal: n / twice, area: twice / 2))
    }
    if signedVolume < 0 { for i in faces.indices { faces[i].normal = -faces[i].normal } }
    guard !faces.isEmpty else { return Walls(thinnest: nil, spots: []) }
    let tree = TriangleTree(faces)
    let total = faces.reduce(0) { $0 + $1.area }
    let cell = max(limit / 2, (total / Double(max(samples, 1))).squareRoot(), 1e-3)

    var thickest: WallSpot?  // the thinnest of those at least `limit` thick
    var thin: [(spot: WallSpot, area: Double)] = []  // with the share of the surface its point stands for
    for (i, face) in faces.enumerated() {
        let inward = -face.normal
        // the triangle cut into m × m smaller ones, a point in the middle of each
        let m = max(1, min(64, Int((face.area.squareRoot() * 1.5 / cell).rounded(.up))))
        let share = face.area / Double(m * m)
        for u in 0..<m {
            for v in 0..<(m - u) {
                for flip in [false, true] where !flip || u + v < m - 1 {
                    let shift: Double = flip ? 2.0 / 3 : 1.0 / 3
                    let s: Double = (Double(u) + shift) / Double(m)
                    let t: Double = (Double(v) + shift) / Double(m)
                    let p: SIMD3<Double> = face.a + s * (face.b - face.a) + t * (face.c - face.a)
                    guard let hit = tree.nearest(from: p, along: inward, skipping: i),
                          dot(faces[hit.face].normal, face.normal) < -0.5 else { continue }  // out through a side, near a corner
                    let spot = WallSpot(thickness: hit.distance, points: (p, p + hit.distance * inward))
                    if hit.distance < limit { thin.append((spot, share)) } else if hit.distance < thickest?.thickness ?? .infinity { thickest = spot }
                }
            }
        }
    }
    // A thin place must be thin over some area: the tip of a sharp wedge is thin over a sliver only, such as the
    // corner where two strokes of an engraved letter meet, and is left out. A real thin wall is thin all along.
    let reach = max(2, limit * 2)
    let least = max(2, 4 * limit * limit)  // mm² of thin surface within reach, both sides of the wall counted
    var grid: [SIMD3<Int>: [Int]] = [:]
    func key(_ p: SIMD3<Double>) -> SIMD3<Int> { SIMD3(Int((p.x / reach).rounded(.down)), Int((p.y / reach).rounded(.down)), Int((p.z / reach).rounded(.down))) }
    for (n, t) in thin.enumerated() { grid[key(t.spot.points.0), default: []].append(n) }
    var real: [WallSpot] = []
    for t in thin {
        let k = key(t.spot.points.0)
        var area = 0.0
        search: for dx in -1...1 {
            for dy in -1...1 {
                for dz in -1...1 {
                    for n in grid[k &+ SIMD3(dx, dy, dz)] ?? [] where length(thin[n].spot.points.0 - t.spot.points.0) < reach {
                        area += thin[n].area
                        if area >= least { break search }
                    }
                }
            }
        }
        if area >= least { real.append(t.spot) }
    }
    // the thinnest of each place, places at least a few mm apart
    let apart = max(3, limit * 3)
    var chosen: [WallSpot] = []
    for spot in real.sorted(by: { $0.thickness < $1.thickness }) where chosen.count < spots {
        if chosen.contains(where: { length($0.points.0 - spot.points.0) < apart }) { continue }
        chosen.append(spot)
    }
    return Walls(thinnest: chosen.first ?? thickest, spots: chosen)
}

private struct WallTriangle {
    var a, b, c: SIMD3<Double>
    var normal: SIMD3<Double>  // outward
    var area: Double
}

// a bounding volume hierarchy over the triangles, so each ray only tests the few near it
private struct TriangleTree {
    struct Node {
        var low, high: SIMD3<Double>
        var first, count: Int  // a leaf's triangles in `order`; an inner node has count 0 and its children at first, first + 1
    }
    let faces: [WallTriangle]
    var order: [Int]
    var nodes: [Node] = []

    init(_ faces: [WallTriangle]) {
        self.faces = faces
        order = Array(faces.indices)
        let centres = faces.map { ($0.a + $0.b + $0.c) / 3 }
        nodes.reserveCapacity(faces.count)
        nodes.append(Node(low: .zero, high: .zero, first: 0, count: 0))
        split(0, 0, faces.count, centres)
    }

    private mutating func split(_ node: Int, _ from: Int, _ to: Int, _ centres: [SIMD3<Double>]) {
        var low = SIMD3<Double>(repeating: .infinity), high = SIMD3<Double>(repeating: -.infinity)
        var cLow = low, cHigh = high
        for k in from..<to {
            let f = faces[order[k]]
            low = pointwiseMin(low, pointwiseMin(f.a, pointwiseMin(f.b, f.c)))
            high = pointwiseMax(high, pointwiseMax(f.a, pointwiseMax(f.b, f.c)))
            cLow = pointwiseMin(cLow, centres[order[k]])
            cHigh = pointwiseMax(cHigh, centres[order[k]])
        }
        nodes[node].low = low
        nodes[node].high = high
        let size = cHigh - cLow
        let axis = size.x >= size.y && size.x >= size.z ? 0 : size.y >= size.z ? 1 : 2
        guard to - from > 4, size[axis] > 1e-9 else {
            nodes[node].first = from
            nodes[node].count = to - from
            return
        }
        let middle = (cLow[axis] + cHigh[axis]) / 2
        var i = from, j = to - 1
        while i <= j {
            if centres[order[i]][axis] < middle { i += 1 } else { order.swapAt(i, j); j -= 1 }
        }
        let half = i == from || i == to ? (from + to) / 2 : i
        let left = nodes.count
        nodes.append(Node(low: .zero, high: .zero, first: 0, count: 0))
        nodes.append(Node(low: .zero, high: .zero, first: 0, count: 0))
        nodes[node].first = left
        split(left, from, half, centres)
        split(left + 1, half, to, centres)
    }

    // the first triangle the ray meets, and how far along
    func nearest(from origin: SIMD3<Double>, along direction: SIMD3<Double>, skipping: Int) -> (face: Int, distance: Double)? {
        let inverse = SIMD3<Double>(1 / direction.x, 1 / direction.y, 1 / direction.z)
        var best: (face: Int, distance: Double)?
        var stack = [0]
        while let n = stack.popLast() {
            let node = nodes[n]
            guard let enter = enters(node, origin, inverse), enter < best?.distance ?? .infinity else { continue }
            if node.count == 0 {
                stack.append(node.first)
                stack.append(node.first + 1)
                continue
            }
            for k in node.first..<(node.first + node.count) where order[k] != skipping {
                if let t = hit(faces[order[k]], origin, direction), t < best?.distance ?? .infinity { best = (order[k], t) }
            }
        }
        return best
    }

    private func enters(_ node: Node, _ origin: SIMD3<Double>, _ inverse: SIMD3<Double>) -> Double? {
        let a = (node.low - origin) * inverse, b = (node.high - origin) * inverse
        let near = pointwiseMin(a, b), far = pointwiseMax(a, b)
        let enter = max(near.x, near.y, near.z, 0), exit = min(far.x, far.y, far.z)
        return enter <= exit ? enter : nil
    }

    // Möller–Trumbore, both sides; nil when it misses or is behind
    private func hit(_ f: WallTriangle, _ origin: SIMD3<Double>, _ direction: SIMD3<Double>) -> Double? {
        let e1 = f.b - f.a, e2 = f.c - f.a
        let p = cross(direction, e2)
        let det = dot(e1, p)
        guard abs(det) > 1e-14 else { return nil }
        let s = origin - f.a
        let u = dot(s, p) / det
        guard u >= -1e-9, u <= 1 + 1e-9 else { return nil }
        let q = cross(s, e1)
        let v = dot(direction, q) / det
        guard v >= -1e-9, u + v <= 1 + 1e-9 else { return nil }
        let t = dot(e2, q) / det
        return t > 1e-7 ? t : nil
    }
}

private func dot(_ a: SIMD3<Double>, _ b: SIMD3<Double>) -> Double { (a * b).sum() }
private func cross(_ a: SIMD3<Double>, _ b: SIMD3<Double>) -> SIMD3<Double> {
    SIMD3(a.y * b.z - a.z * b.y, a.z * b.x - a.x * b.z, a.x * b.y - a.y * b.x)
}
