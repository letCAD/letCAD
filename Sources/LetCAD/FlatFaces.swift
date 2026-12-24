import Foundation

// MARK: - Flat faces without OpenCascade

// Where the flat faces of a preview's tree are, for what is drawn on them with `onFace:`. The exact answer is `Faces.seen(in:)`,
// this one must be the same: same face, same middle, or none at all, as a sketch in the wrong place is worse than a missing one.
//
// Every building block is made of flat pieces, and lists the ones that are flat in the real solid too. For each plane such a
// piece lies in, all the blocks are cut a hair under it and a hair above it: the face is where the tree is solid under it and
// empty above it. That is worked out exactly, in strips between the corners of those cuts, not by trying points.
//
// It runs at every step of a slider, in a debug build, so the inner loops use plain numbers rather than vectors.

// what a rule needs to know, so faces it can't take aren't looked for
struct FaceNeeds: Sendable {
    var normal: @Sendable (SIMD3<Double>) -> Bool = { _ in true }  // could it take a face looking that way
    var box = true  // it asks which side of the bounding box the face is in
    var tags: Set<String> = []  // the marks it asks for

    func and(_ o: FaceNeeds) -> FaceNeeds {
        FaceNeeds(normal: { [normal] in normal($0) && o.normal($0) }, box: box || o.box, tags: tags.union(o.tags))
    }
}

struct FlatFace {
    var face: Faces.Face
    var plane: Plane
    fileprivate var cells: [Cell]
    fileprivate var level: Plane  // what the cells are drawn in
    fileprivate var owners: Set<Int>  // the blocks it is a side of

    // whether a point on the plane is in the face or on its edge
    func holds(_ p: SIMD3<Double>) -> Bool {
        let x = (p * level.right).sum(), y = (p * level.up).sum()
        return cells.contains { c in
            guard y > c.low - 1e-6, y < c.high + 1e-6 else { return false }
            let t = max(0, min(1, (y - c.low) / (c.high - c.low)))
            return x > c.left.0 + (c.left.1 - c.left.0) * t - 1e-6 && x < c.right.0 + (c.right.1 - c.right.0) * t + 1e-6
        }
    }
}

extension Faces {
    // the face the rule takes in the preview, nil when there is none or it isn't certain
    func pick(in sketch: Sketched, _ node: SketchNode) -> Plane? {
        guard !sketch.unsure, let tree = BlockTree(node) else { return nil }
        guard let all = tree.faces(needs, tags: sketch.tags, bounds: needs.box ? node.bounds(.identity) : nil) else { return nil }
        let taken = zip(all, choose(all.map(\.face))).filter(\.1).map(\.0)
        guard let largest = taken.max(by: { $0.face.area < $1.face.area }) else { return nil }
        // as large as another one: OpenCascade's order decides, which isn't known here
        let same = taken.filter { $0.face.area > largest.face.area * 0.99 }
        return same.count == 1 ? largest.plane : nil
    }
}

// MARK: - Building blocks as flat pieces

private struct Block {
    // corners, in the world
    var x: [Double] = [], y: [Double] = [], z: [Double] = []
    var pieces: [[Int]] = []  // each flat, its corners in order
    var flats: [Side] = []
    var rough = false  // not quite where the real one is, away from its flat sides

    // a side that is flat in the real solid too
    struct Side {
        var normal: SIMD3<Double>  // out of the block
        var corners: [Int]  // around it
        var at: Double  // how far along the normal
    }

    func point(_ i: Int) -> SIMD3<Double> { SIMD3(x[i], y[i], z[i]) }

    mutating func add(_ p: SIMD3<Double>) {
        x.append(p.x)
        y.append(p.y)
        z.append(p.z)
    }

    mutating func flat(_ normal: SIMD3<Double>, _ corners: [Int]) {
        guard let first = corners.first else { return }
        flats.append(Side(normal: normal, corners: corners, at: (normal * point(first)).sum()))
    }

    // Outlines one above the other, each with the same number of points, joined by straight sides and closed at both ends.
    // `sides` are the outline's sides that are flat, between the rings `between`
    init(_ rings: [(z: Double, points: [SIMD2<Double>])], _ m: Rigid, sides: [Int] = [], between: (Int, Int) = (0, 1), folded: Bool = false) {
        guard let count = rings.first?.points.count, count > 2, rings.count > 1 else { return }
        for ring in rings { for p in ring.points { add(m.apply(SIMD3(p.x, p.y, ring.z))) } }
        for r in 1..<rings.count {
            let (a, b) = ((r - 1) * count, r * count)
            for i in 0..<count {
                let j = i + 1 == count ? 0 : i + 1
                if folded {  // four corners that aren't in one plane
                    pieces.append([a + i, a + j, b + j])
                    pieces.append([a + i, b + j, b + i])
                } else {
                    pieces.append([a + i, a + j, b + j, b + i])
                }
            }
        }
        let first = Array(0..<count), last = Array((rings.count - 1) * count..<rings.count * count)
        pieces.append(first)
        pieces.append(last)
        let up = m.turn(SIMD3(0, 0, 1))
        if area(rings[0].points) > 1e-9 { flat(-up, first) }
        if area(rings[rings.count - 1].points) > 1e-9 { flat(up, last) }
        // counterclockwise, the outside is on the right
        let outline = rings[between.0].points, turn = signedArea(outline) > 0 ? 1.0 : -1.0
        guard rings[between.1].z - rings[between.0].z > 1e-9 else { return }
        for i in sides {
            let j = i + 1 == count ? 0 : i + 1, d = outline[j] - outline[i], long = (d * d).sum().squareRoot()
            guard long > 1e-9 else { continue }
            let (a, b) = (between.0 * count, between.1 * count)
            flat(m.turn(SIMD3(d.y / long * turn, -d.x / long * turn, 0)), [a + i, a + j, b + j, b + i])
        }
    }

    // a half section turned around the Z axis
    init(revolved points: [SIMD2<Double>], curved: Set<Int>, degrees: Double, _ m: Rigid) {
        let whole = degrees >= 360 - 1e-9, reach = points.map(\.x).max() ?? 0, count = points.count
        let steps = max(Int((Double(around(reach)) * min(degrees, 360) / 360).rounded(.up)), 2)
        let rings = whole ? steps : steps + 1
        for r in 0..<rings {
            let a = min(degrees, 360) * .pi / 180 * Double(r) / Double(steps), (c, s) = (cos(a), sin(a))
            for p in points { add(m.apply(SIMD3(p.x * c, p.x * s, p.y))) }
        }
        for r in 0..<steps {
            let a = r * count, b = (r + 1) % rings * count
            for i in 0..<count {
                let j = i + 1 == count ? 0 : i + 1
                if points[i].x > 1e-9 || points[j].x > 1e-9 { pieces.append([a + i, a + j, b + j, b + i]) }
            }
        }
        let turn = signedArea(points) > 0 ? 1.0 : -1.0
        for i in 0..<count where !curved.contains(i) {
            let j = i + 1 == count ? 0 : i + 1, d = points[j] - points[i]
            guard abs(d.y) < 1e-9, abs(d.x) > 1e-9 else { continue }
            let far = points[i].x > points[j].x ? i : j
            flat(m.turn(SIMD3(0, 0, d.x > 0 ? -turn : turn)), (0..<rings).map { $0 * count + far } + (whole ? [] : [far == i ? j : i, steps * count + (far == i ? j : i)]))
        }
        if !whole {
            let first = Array(0..<count), last = Array(steps * count..<(steps + 1) * count), a = degrees * .pi / 180
            pieces.append(first)
            pieces.append(last)
            flat(m.turn(SIMD3(0, -1, 0)), first)
            flat(m.turn(SIMD3(-sin(a), cos(a), 0)), last)
        }
    }

    // how far it goes along each axis
    var extent: Extent {
        Extent(min: SIMD3(x.min() ?? 0, y.min() ?? 0, z.min() ?? 0), max: SIMD3(x.max() ?? 0, y.max() ?? 0, z.max() ?? 0))
    }
}

private func signedArea(_ p: [SIMD2<Double>]) -> Double {
    var twice = 0.0
    for i in p.indices {
        let (a, b) = (p[i], p[i + 1 == p.count ? 0 : i + 1])
        twice += a.x * b.y - b.x * a.y
    }
    return twice / 2
}

// how many straight lines a circle needs to stay within 0.005 mm, a multiple of 4 so its width is exact
private func around(_ radius: Double) -> Int {
    guard radius > 0.01 else { return 8 }
    return min(max(Int(.pi / acos(1 - 0.005 / radius) / 4) * 4 + 4, 16), 240)
}

private func circle(_ radius: Double, _ count: Int) -> [SIMD2<Double>] {
    (0..<count).map { i in
        let a = 2 * .pi * Double(i) / Double(count)
        return SIMD2(cos(a), sin(a)) * radius
    }
}

// a rectangle with round corners, each corner `steps` lines; its flat sides start at the end of each corner
private func rectangle(_ w: Double, _ d: Double, _ r: Double, _ steps: Int) -> [SIMD2<Double>] {
    guard steps > 0 else { return [SIMD2(-w / 2, -d / 2), SIMD2(w / 2, -d / 2), SIMD2(w / 2, d / 2), SIMD2(-w / 2, d / 2)] }
    let centres = [(w / 2 - r, -d / 2 + r, -90.0), (w / 2 - r, d / 2 - r, 0), (-w / 2 + r, d / 2 - r, 90), (-w / 2 + r, -d / 2 + r, 180)]
    return centres.flatMap { x, y, start in
        (0...steps).map { i in
            let a = (start + 90 * Double(i) / Double(steps)) * .pi / 180
            return SIMD2(x + r * cos(a), y + r * sin(a))
        }
    }
}

// The heights of a block with rounded top and bottom edges, and how far its outline is in at each: from the bottom up
private func rounds(_ height: Double, _ r: SketchNode.Rounding) -> (levels: [(z: Double, inset: Double)], upright: (Int, Int)) {
    func quarter(_ r: Double) -> [(Double, Double)] {  // from the flat face to the upright side
        guard r > 1e-9 else { return [(0, 0)] }
        let steps = max(around(r) / 4, 3)
        return (0...steps).map { i in
            let a = .pi / 2 * Double(i) / Double(steps)
            return (r * (1 - cos(a)), r * (1 - sin(a)))
        }
    }
    let low = quarter(r.bottom), high = quarter(r.top)
    return (low.map { (z: $0.0, inset: $0.1) } + high.reversed().map { (z: height - $0.0, inset: $0.1) }, (low.count - 1, low.count))
}

// MARK: - The tree

private indirect enum Combined {
    case block(Int)
    case any([Combined])
    case but(Combined, Combined)
    case both(Combined, Combined)
}

struct BlockTree {
    private var blocks: [Block] = []
    private var taken: [Bool] = []  // a block that is taken away: its sides look the other way
    private var root = Combined.any([])

    // nil when there is something in it that can have flat faces nobody knows here
    init?(_ node: SketchNode) {
        guard let made = add(node, .identity, false) else { return nil }
        root = made
    }

    private mutating func block(_ b: Block, _ away: Bool) -> Combined {
        blocks.append(b)
        taken.append(away)
        return .block(blocks.count - 1)
    }

    private mutating func add(_ node: SketchNode, _ m: Rigid, _ away: Bool) -> Combined? {
        switch node {
        case .box(_, let r) where !r.bevel.isNone, .cylinder(_, _, let r) where !r.bevel.isNone:
            return nil  // the chamfers are flat faces too
        case .box(let s, let r):
            let corner = r.vertical > 1e-9 ? max(around(r.vertical) / 4, 3) : 0
            let (levels, upright) = rounds(s.z, r)
            let rings = levels.map { l in (z: l.z, points: rectangle(s.x - 2 * l.inset, s.y - 2 * l.inset, max(r.vertical - l.inset, 0), corner)) }
            let sides = corner > 0 ? (0..<4).map { $0 * (corner + 1) + corner } : [0, 1, 2, 3]
            return block(Block(rings, m, sides: sides, between: upright), away)
        case .cylinder(let radius, let h, let r):
            let n = around(radius)
            return block(Block(rounds(h, r).levels.map { (z: $0.z, points: circle(max(radius - $0.inset, 0), n)) }, m), away)
        case .cone(let bottom, let top, let h):
            let n = around(max(bottom, top))
            return block(Block([(z: 0, points: circle(bottom, n)), (z: h, points: circle(top, n))], m), away)
        case .sphere(let radius):
            let n = around(radius), half = n / 2
            var ball = Block((0...half).map { i in
                let a = .pi * Double(i) / Double(half)
                return (z: -radius * cos(a), points: circle(radius * sin(a), n))
            }, m)
            ball.flats = []
            return block(ball, away)
        case .slot(let length, let width, let h):
            // as OpenCascade gets it: a block and two cylinders, whose tops stay apart
            let straight = length - width, n = around(width / 2)
            let end = { (x: Double) in Block([(z: 0, points: circle(width / 2, n)), (z: h, points: circle(width / 2, n))], m.after(.translation(SIMD3(x, 0, 0)))) }
            guard straight > 1e-6 else { return block(end(0), away) }
            let middle = Block([(z: 0, points: rectangle(straight, width, 0, 0)), (z: h, points: rectangle(straight, width, 0, 0))], m, sides: [0, 1, 2, 3])
            return .any([block(middle, away), block(end(-straight / 2), away), block(end(straight / 2), away)])
        case .extruded(let points, let h, let curved):
            return block(Block([(z: 0, points: points), (z: h, points: points)], m, sides: points.indices.filter { !curved.contains($0) }), away)
        case .twisted(let points, let h, let degrees, let scale):
            // OpenCascade's sides aren't flat here, even when it only gets narrower
            let reach = points.map { ($0 * $0).sum() }.max()?.squareRoot() ?? 0
            let steps = degrees == 0 ? 1 : max(Int((Double(around(reach * max(scale, 1))) * abs(degrees) / 360).rounded(.up)), 2)
            return block(Block((0...steps).map { i in
                let t = Double(i) / Double(steps), a = degrees * t * .pi / 180, size = 1 + (scale - 1) * t
                let (c, s) = (cos(a) * size, sin(a) * size)
                return (z: h * t, points: points.map { SIMD2($0.x * c - $0.y * s, $0.x * s + $0.y * c) })
            }, m, folded: degrees != 0), away)
        case .loft(let sections):
            guard sections.count > 1, sections.allSatisfy({ $0.points.count == sections[0].points.count }) else { return nil }
            var skin = Block(sections, m, folded: true)
            skin.rough = sections.count > 2  // OpenCascade's goes through them smoothly
            return block(skin, away)
        case .revolved(let points, let degrees, let curved):
            guard points.count > 2, points.allSatisfy({ $0.x > -1e-9 }) else { return nil }
            return block(Block(revolved: points, curved: curved, degrees: degrees, m), away)
        case .placed(let p, let n):
            return add(n, m.after(p), away)
        case .once(_, let n):
            return add(n, m, away)
        case .union(let ns):
            var all: [Combined] = []
            for n in ns {
                guard let one = add(n, m, away) else { return nil }
                all.append(one)
            }
            return .any(all)
        case .subtract(let a, let b):
            guard let base = add(a, m, away), let tool = add(b, m, !away) else { return nil }
            return .but(base, tool)
        case .intersect(let a, let b):
            guard let one = add(a, m, away), let other = add(b, m, away) else { return nil }
            return .both(one, other)
        case .shell(let wall, let open, let n):
            guard let inside = n.inside(wall: wall, open: open), let base = add(n, m, away), let tool = add(inside, m, !away) else { return nil }
            return .but(base, tool)
        case .cable, .opaque:
            return nil
        }
    }

    // MARK: Finding them

    private static let hair = 1e-5  // how far under and above a plane the blocks are cut

    // the faces a rule could take, nil when one of them isn't certain
    func faces(_ needs: FaceNeeds, tags: [SketchTag] = [], bounds: Extent? = nil) -> [FlatFace]? {
        // the planes: once each, whichever way their sides look
        var planes: [(normal: SIMD3<Double>, at: Double, sides: [(block: Int, side: Int)])] = []
        func plane(_ n: SIMD3<Double>, _ at: Double) -> (Int, same: Bool)? {
            for (i, p) in planes.enumerated() {
                let along = p.normal.x * n.x + p.normal.y * n.y + p.normal.z * n.z
                if along > 1 - 1e-12, abs(p.at - at) < 1e-6 { return (i, true) }
                if along < -1 + 1e-12, abs(p.at + at) < 1e-6 { return (i, false) }
            }
            return nil
        }
        for (b, block) in blocks.enumerated() {
            for side in block.flats where needs.normal(taken[b] ? -side.normal : side.normal) && plane(side.normal, side.at) == nil {
                planes.append((side.normal, side.at, []))
            }
        }
        guard planes.count <= 300 else { return nil }  // it would no longer be instant
        for (b, block) in blocks.enumerated() {
            for (s, side) in block.flats.enumerated() {
                if let (i, _) = plane(side.normal, side.at) { planes[i].sides.append((b, s)) }
            }
        }
        var marked: [(name: String, tree: BlockTree)] = []
        for tag in tags where needs.tags.contains(tag.name) {
            guard let tree = BlockTree(tag.node) else { return nil }
            marked.append((tag.name, tree))
        }
        var found: [FlatFace] = []
        for p in planes {
            guard let here = faces(on: p.normal, p.at, p.sides, marked, bounds) else { return nil }
            found += here
        }
        return found
    }

    private func solid(_ c: Combined, _ inside: [Bool]) -> Bool {
        switch c {
        case .block(let i): return inside[i]
        case .any(let all):
            for one in all where solid(one, inside) { return true }
            return false
        case .but(let a, let b): return solid(a, inside) && !solid(b, inside)
        case .both(let a, let b): return solid(a, inside) && solid(b, inside)
        }
    }

    // the edges of what a plane goes through, a hair under it and a hair above it, for each block
    private func cuts(_ level: Plane, _ at: Double) -> [Cut] {
        blocks.enumerated().compactMap { i, block in
            var cut = Cut(block: i)
            let (n, r, u) = (level.normal, level.right, level.up)
            var h = [Double](repeating: 0, count: block.x.count), low = Double.infinity, high = -Double.infinity
            for k in h.indices {
                let d = n.x * block.x[k] + n.y * block.y[k] + n.z * block.z[k] - at
                h[k] = d
                if d < low { low = d }
                if d > high { high = d }
            }
            guard low < BlockTree.hair, high > -BlockTree.hair else { return nil }
            var x = h, y = h
            for k in h.indices {
                x[k] = r.x * block.x[k] + r.y * block.y[k] + r.z * block.z[k]
                y[k] = u.x * block.x[k] + u.y * block.y[k] + u.z * block.z[k]
            }
            // where a piece goes through the plane at this height, as pairs of points
            func through(_ piece: [Int], _ e: Double) -> [(Double, Double)] {
                var points: [(Double, Double)] = []
                var a = piece[piece.count - 1]
                for b in piece {
                    if (h[a] > e) != (h[b] > e) {
                        // from the same end for both pieces along this edge, so they meet
                        let (p, q) = a < b ? (a, b) : (b, a)
                        let t = (e - h[p]) / (h[q] - h[p])
                        points.append((x[p] + (x[q] - x[p]) * t, y[p] + (y[q] - y[p]) * t))
                    }
                    a = b
                }
                if points.count > 2 {  // in and out several times along one line
                    let xs = points.map(\.0), ys = points.map(\.1)
                    if xs.max()! - xs.min()! > ys.max()! - ys.min()! { points.sort { $0.0 < $1.0 } } else { points.sort { $0.1 < $1.1 } }
                }
                return points
            }
            for piece in block.pieces {
                let under = through(piece, -BlockTree.hair), above = through(piece, BlockTree.hair)
                // most sides stand upright on the plane, and are in the same place under it and above it
                if under.count == 2, above.count == 2, abs(under[0].0 - above[0].0) < 1e-9, abs(under[0].1 - above[0].1) < 1e-9,
                   abs(under[1].0 - above[1].0) < 1e-9, abs(under[1].1 - above[1].1) < 1e-9 {
                    cut.add(under[0], under[1], under: true, above: true)
                    continue
                }
                for k in stride(from: 0, to: under.count - 1, by: 2) { cut.add(under[k], under[k + 1], under: true, above: false) }
                for k in stride(from: 0, to: above.count - 1, by: 2) { cut.add(above[k], above[k + 1], under: false, above: true) }
            }
            return cut
        }
    }

    private func faces(on normal: SIMD3<Double>, _ at: Double, _ sides: [(block: Int, side: Int)], _ marked: [(name: String, tree: BlockTree)],
                       _ bounds: Extent?) -> [FlatFace]? {
        let level = Plane(facing: normal)
        // the rectangle around the sides in this plane: nothing outside it matters
        var window = Reach()
        // a number for each block, so a set of them is one number too: the blocks that end in this plane, and all of them
        let codes = blocks.indices.map { i -> UInt64 in
            let a = (UInt64(i) &+ 1) &* 0x9e37_79b9_7f4a_7c15, b = (a ^ (a >> 30)) &* 0xbf58_476d_1ce4_e5b9
            return b ^ (b >> 27)
        }
        var own = [UInt64](repeating: 0, count: blocks.count), owners: Set<Int> = [], around: [Int: [Reach]] = [:]
        for (b, s) in sides {
            var one = Reach()
            for k in blocks[b].flats[s].corners {
                let p = blocks[b].point(k)
                one.add((p * level.right).sum(), (p * level.up).sum())
            }
            // two sides of one block that go on in one line are two faces, told apart by nothing here
            if around[b, default: []].contains(where: { $0.meets(one) }) { return nil }
            around[b, default: []].append(one)
            window.add(one)
            own[b] = codes[b]
            owners.insert(b)
        }
        let cuts = cuts(level, at).compactMap { $0.kept(in: window) }
        if cuts.contains(where: { blocks[$0.block].rough && !owners.contains($0.block) }) { return nil }

        // the heights where something changes: corners, and where edges of two blocks cross
        var heights = [window.low.1, window.high.1]
        for (i, cut) in cuts.enumerated() {
            for e in cut.edges {
                if e.y0 > window.low.1 { heights.append(e.y0) }
                if e.y1 < window.high.1 { heights.append(e.y1) }
            }
            for other in cuts[(i + 1)...] where cut.reach.meets(other.reach) {
                for a in cut.edges where other.reach.meets(a) {
                    for b in other.edges where a.y0 < b.y1 && b.y0 < a.y1 {
                        if let y = a.crossing(b), y > window.low.1, y < window.high.1 { heights.append(y) }
                    }
                }
            }
        }
        heights.sort()

        var edges = cuts.flatMap { cut in cut.edges.map { (block: cut.block, edge: $0) } }
        edges.sort { $0.edge.y0 < $1.edge.y0 }
        var cells: [Cell] = [], strips: [Range<Int>] = []
        var under = [Bool](repeating: false, count: blocks.count), above = under
        var state: UInt64 = 0, signs: [UInt64: Int] = [:], ends: [UInt64: Set<Int>] = [:]
        var active: [Int] = [], next = 0, low = heights[0]
        for high in heights.dropFirst() where high - low > 1e-7 {
            let y = (low + high) / 2, start = cells.count
            while next < edges.count, edges[next].edge.y0 < y {
                active.append(next)
                next += 1
            }
            active.removeAll { edges[$0].edge.y1 <= y }
            var row = active.map { i in (x: edges[i].edge.x(at: y), i: i) }
            // short, and nearly in order: the edges stay where they were in the strip before
            for k in row.indices.dropFirst() {
                let one = row[k]
                var at = k
                while at > 0, row[at - 1].x > one.x {
                    row[at] = row[at - 1]
                    at -= 1
                }
                row[at] = one
            }
            for k in row.indices { active[k] = row[k].i }
            var key: UInt64 = 0
            for (k, here) in row.enumerated() {
                let block = edges[here.i].block, edge = edges[here.i].edge
                if edge.above {
                    above[block].toggle()
                    state ^= codes[block] &* 3
                }
                if edge.under {
                    under[block].toggle()
                    state ^= codes[block]
                }
                if edge.under != edge.above { key ^= own[block] }
                // up to the next edge, when that isn't the same place
                guard k + 1 < row.count, row[k + 1].x - here.x > 1e-7, key != 0 else { continue }
                // the same few combinations of blocks come back in every strip
                let sign: Int
                if let known = signs[state] { sign = known } else {
                    let (a, b) = (solid(root, under), solid(root, above))
                    sign = a == b ? 0 : a ? 1 : -1
                    signs[state] = sign
                    if sign != 0 { ends[key] = owners.filter { under[$0] != above[$0] } }
                }
                guard sign != 0 else { continue }
                let right = edges[row[k + 1].i].edge
                cells.append(Cell(low: low, high: high, left: (edge.x(at: low), edge.x(at: high)), right: (right.x(at: low), right.x(at: high)),
                                  sign: sign, key: key))
            }
            state = 0
            for here in row {
                under[edges[here.i].block] = false
                above[edges[here.i].block] = false
            }
            strips.append(start..<cells.count)
            low = high
        }

        // cells that touch along a side are one face, as long as the same blocks end there: OpenCascade keeps the others apart
        var group = Array(cells.indices)
        func top(_ i: Int) -> Int {
            var i = i
            while group[i] != i { i = group[i] }
            return i
        }
        for (s, strip) in strips.enumerated() {
            // both rows go from left to right
            var from = s > 0 ? strips[s - 1].lowerBound : 0
            for i in strip {
                if i > strip.lowerBound, cells[i].isLike(cells[i - 1]), abs(cells[i].left.0 + cells[i].left.1 - cells[i - 1].right.0 - cells[i - 1].right.1) < 1e-6 {
                    group[top(i)] = top(i - 1)
                }
                guard s > 0 else { continue }
                let below = strips[s - 1].upperBound, left = cells[i].left.0, right = cells[i].right.0
                while from < below, cells[from].right.1 < left { from += 1 }
                var j = from
                while j < below, cells[j].left.1 < right {
                    if min(right, cells[j].right.1) - max(left, cells[j].left.1) > 1e-6, cells[i].isLike(cells[j]) { group[top(i)] = top(j) }
                    j += 1
                }
            }
        }
        var list: [Int: [Int]] = [:]
        for i in cells.indices { list[top(i), default: []].append(i) }

        let tagged = marked.map { (name: $0.name, tree: $0.tree, cuts: $0.tree.cuts(level, at)) }
        return list.keys.sorted().compactMap { g -> FlatFace? in
            let mine = list[g]!.map { cells[$0] }
            var reach = Reach(), area = 0.0
            for c in mine {
                reach.add(min(c.left.0, c.left.1), c.low)
                reach.add(max(c.right.0, c.right.1), c.high)
                area += (c.right.0 + c.right.1 - c.left.0 - c.left.1) / 2 * (c.high - c.low)
            }
            let long = max(reach.high.0 - reach.low.0, reach.high.1 - reach.low.1)
            guard area > long * 1e-3 else { return nil }  // a hair, from a side that leans
            let out = mine[0].sign > 0 ? normal : -normal
            let middle = level.right * ((reach.low.0 + reach.high.0) / 2) + level.up * ((reach.low.1 + reach.high.1) / 2) + level.normal * at
            var onBox: Set<Side> = []
            if let bounds {
                for side in Side.allCases where (out * side.normal).sum() > 1 - 1e-3 {
                    let i = side.axis.index
                    if abs(middle[i] - (side.sign > 0 ? bounds.max[i] : bounds.min[i])) < Edges.tolerance { onBox.insert(side) }
                }
            }
            var names: Set<String> = []
            if !tagged.isEmpty {
                let rim = BlockTree.rim(mine)
                for tag in tagged where !names.contains(tag.name) && rim.allSatisfy({ tag.tree.ends(at: $0, tag.cuts) }) { names.insert(tag.name) }
            }
            let face = Faces.Face(normal: out, center: middle, area: area, onBox: onBox, tags: names)
            return FlatFace(face: face, plane: Plane(at: middle, facing: out), cells: mine, level: level, owners: ends[mine[0].key] ?? [])
        }
    }

    // points along the edge of a face, one for each straight bit of it at least
    private static func rim(_ cells: [Cell]) -> [(Double, Double)] {
        var points: [(Double, Double)] = []
        for c in cells {
            let y = (c.low + c.high) / 2, left = (c.left.0 + c.left.1) / 2, right = (c.right.0 + c.right.1) / 2
            if !cells.contains(where: { $0.low == c.low && abs($0.right.0 + $0.right.1 - 2 * left) < 1e-6 }) { points.append((left, y)) }
            if !cells.contains(where: { $0.low == c.low && abs($0.left.0 + $0.left.1 - 2 * right) < 1e-6 }) { points.append((right, y)) }
            // what no cell goes on from, below and above
            for (at, from, to, next) in [(c.low, c.left.0, c.right.0, cells.filter { $0.high == c.low }.map { ($0.left.1, $0.right.1) }),
                                         (c.high, c.left.1, c.right.1, cells.filter { $0.low == c.high }.map { ($0.left.0, $0.right.0) })] {
                var x = from
                for (a, b) in next.sorted(by: { $0.0 < $1.0 }) {
                    if min(a, to) - x > 1e-4 { points.append(((x + min(a, to)) / 2, at)) }
                    x = max(x, b)
                }
                if to - x > 1e-4 { points.append(((x + to) / 2, at)) }
            }
        }
        return points
    }

    // whether the solid's surface goes through a point of the plane: some of what is close around it is in it, and some isn't
    private func ends(at p: (Double, Double), _ cuts: [Cut]) -> Bool {
        var seen = (false, false)
        for (dx, dy) in [(-1e-4, -0.7e-4), (1e-4, -0.7e-4), (-0.7e-4, 1e-4), (0.7e-4, 1e-4)] {
            for level in [false, true] {
                var inside = [Bool](repeating: false, count: blocks.count)
                for cut in cuts {
                    for e in cut.edges where (level ? e.above : e.under) && e.y0 < p.1 + dy && e.y1 >= p.1 + dy && e.x(at: p.1 + dy) < p.0 + dx { inside[cut.block].toggle() }
                }
                if solid(root, inside) { seen.0 = true } else { seen.1 = true }
            }
        }
        return seen.0 && seen.1
    }

    // whether a point is in the solid
    func contains(_ p: SIMD3<Double>) -> Bool {
        holds(SIMD2(p.x, p.y), cuts(Plane(facing: .top), p.z))
    }

    // whether there is nothing at any of these points of a plane
    func isEmpty(on plane: Plane, at points: [SIMD2<Double>]) -> Bool {
        let level = Plane(facing: plane.normal), cuts = cuts(level, (plane.origin * plane.normal).sum())
        return !points.contains { p in
            let at = plane.rigid.apply(SIMD3(p.x, p.y, 0))
            return holds(SIMD2((at * level.right).sum(), (at * level.up).sum()), cuts)
        }
    }

    private func holds(_ p: SIMD2<Double>, _ cuts: [Cut]) -> Bool {
        var inside = [Bool](repeating: false, count: blocks.count)
        for cut in cuts { for e in cut.edges where e.under && e.y0 < p.y && e.y1 >= p.y && e.x(at: p.y) < p.x { inside[cut.block].toggle() } }
        return solid(root, inside)
    }

    // MARK: Going up to one

    // The one flat face straight above every point of a sketch on z = 0, nil when it isn't certain that it is the first thing
    // above all of it
    func ceiling(over points: [SIMD2<Double>]) -> Plane? {
        guard let first = points.first else { return nil }
        let low = points.reduce(first) { pointwiseMin($0, $1) }, high = points.reduce(first) { pointwiseMax($0, $1) }
        guard let all = faces(FaceNeeds(normal: { $0.z < -1e-3 }, box: false)) else { return nil }
        let above = all.filter { f in
            points.allSatisfy { p in
                let z = f.plane.height(over: p)
                return z > 1e-3 && f.holds(SIMD3(p.x, p.y, z))
            }
        }
        guard above.count == 1, let face = above.first else { return nil }
        let top = points.map { face.plane.height(over: $0) }.max() ?? 0
        // nothing else may come down over the sketch
        for (i, block) in blocks.enumerated() {
            guard face.owners.contains(i) else {
                let e = block.extent
                if e.min.x < high.x, e.max.x > low.x, e.min.y < high.y, e.max.y > low.y, e.min.z < top, e.max.z > 0 { return nil }
                continue
            }
            for k in block.x.indices where block.x[k] > low.x && block.x[k] < high.x && block.y[k] > low.y && block.y[k] < high.y && block.z[k] > 0 {
                if block.z[k] < face.plane.height(over: SIMD2(block.x[k], block.y[k])) - 1e-6 { return nil }
            }
            let few = stride(from: 0, to: points.count, by: max(points.count / 8, 1)).map { points[$0] } + [(low + high) / 2]
            for p in few where block.isBelow(face.plane.height(over: p) - 1e-3, over: p) { return nil }
        }
        return face.plane
    }
}

extension Block {
    // whether a piece of it is between z = 0 and this height, straight over a point
    fileprivate func isBelow(_ height: Double, over p: SIMD2<Double>) -> Bool {
        pieces.contains { piece in
            // the corners first: most pieces are nowhere near
            var lowest = Double.infinity
            for k in piece where z[k] < lowest { lowest = z[k] }
            guard lowest < height, encloses(piece.map { SIMD2(x[$0], y[$0]) }, p) else { return false }
            var n = SIMD3<Double>.zero  // by all its corners, as three can be in one line
            for (a, b) in zip(piece, piece.dropFirst() + piece.prefix(1)) {
                n += SIMD3((y[a] - y[b]) * (z[a] + z[b]), (z[a] - z[b]) * (x[a] + x[b]), (x[a] - x[b]) * (y[a] + y[b]))
            }
            guard abs(n.z) > 1e-12 else { return false }
            let at = z[piece[0]] - (n.x * (p.x - x[piece[0]]) + n.y * (p.y - y[piece[0]])) / n.z
            return at > 0 && at < height
        }
    }
}

extension Plane {
    // where it is straight above a point on the ground
    func height(over p: SIMD2<Double>) -> Double {
        origin.z - (normal.x * (p.x - origin.x) + normal.y * (p.y - origin.y)) / normal.z
    }
}

extension SketchNode {
    // what a hollow takes out of a block that stands upright in its own frame, nil for one whose inside isn't known exactly
    fileprivate func inside(wall: Double, open: [Side]) -> SketchNode? {
        guard wall > 0 else { return nil }
        switch self {
        case .placed(let m, let n):
            // the open sides, as the block sees them
            let back = m.inverse
            var sides: [Side] = []
            for side in open {
                let there = back.turn(side.normal)
                guard let own = Side.allCases.first(where: { ($0.normal * there).sum() > 1 - 1e-9 }) else { return nil }
                sides.append(own)
            }
            return n.inside(wall: wall, open: sides)?.placed(m)
        case .box(let s, let r):
            // OpenCascade gives up on corners rounded by no more than the wall
            guard r.bevel.isNone, r.top == 0, r.bottom == 0, r.vertical == 0 || r.vertical > wall + 1e-6 else { return nil }
            guard r.vertical == 0 || open.allSatisfy({ $0 == .top || $0 == .bottom }) else { return nil }
            var low = SIMD3(-s.x / 2 + wall, -s.y / 2 + wall, wall), high = SIMD3(s.x / 2 - wall, s.y / 2 - wall, s.z - wall)
            for side in open { if side.sign > 0 { high[side.axis.index] += wall + 1 } else { low[side.axis.index] -= wall + 1 } }
            let size = high - low
            guard size.x > 1e-6, size.y > 1e-6, size.z > 1e-6 else { return nil }
            return SketchNode.box(size, Rounding(vertical: max(r.vertical - wall, 0))).placed(.translation(SIMD3((low.x + high.x) / 2, (low.y + high.y) / 2, low.z)))
        case .cylinder(let radius, let h, let r):
            guard r == .none, radius > wall + 1e-6, open.allSatisfy({ $0 == .top || $0 == .bottom }) else { return nil }
            let low = open.contains(.bottom) ? -1 : wall, high = open.contains(.top) ? h + 1 : h - wall
            guard high - low > 1e-6 else { return nil }
            return SketchNode.cylinder(radius: radius - wall, height: high - low, .none).placed(.translation(SIMD3(0, 0, low)))
        default:
            return nil
        }
    }
}

// MARK: - In the plane

private struct Reach {
    var low = (Double.infinity, Double.infinity), high = (-Double.infinity, -Double.infinity)

    mutating func add(_ x: Double, _ y: Double) {
        low = (min(low.0, x), min(low.1, y))
        high = (max(high.0, x), max(high.1, y))
    }
    mutating func add(_ o: Reach) {
        add(o.low.0, o.low.1)
        add(o.high.0, o.high.1)
    }
    func meets(_ o: Reach) -> Bool { low.0 < o.high.0 + 1e-6 && o.low.0 < high.0 + 1e-6 && low.1 < o.high.1 + 1e-6 && o.low.1 < high.1 + 1e-6 }
    func meets(_ e: Edge2) -> Bool { e.y0 < high.1 && e.y1 > low.1 && min(e.x0, e.x1) < high.0 && max(e.x0, e.x1) > low.0 }
}

// an edge of a cut, going up
private struct Edge2 {
    var x0, y0, x1, y1: Double
    var under, above: Bool  // the plane

    func x(at y: Double) -> Double { y <= y0 ? x0 : y >= y1 ? x1 : x0 + (x1 - x0) * (y - y0) / (y1 - y0) }

    // the height where it crosses another
    func crossing(_ o: Edge2) -> Double? {
        let (ax, ay, bx, by) = (x1 - x0, y1 - y0, o.x1 - o.x0, o.y1 - o.y0)
        let cross = ax * by - ay * bx
        guard abs(cross) > 1e-12 else { return nil }
        let t = ((o.x0 - x0) * by - (o.y0 - y0) * bx) / cross, s = ((o.x0 - x0) * ay - (o.y0 - y0) * ax) / cross
        return t >= 0 && t <= 1 && s >= 0 && s <= 1 ? y0 + ay * t : nil
    }
}

private struct Cut {
    var block: Int
    var edges: [Edge2] = []
    var reach = Reach()

    init(block: Int) { self.block = block }

    // level edges aren't crossed by a level line, their ends are the ends of others
    mutating func add(_ a: (Double, Double), _ b: (Double, Double), under: Bool, above: Bool) {
        reach.add(a.0, a.1)
        reach.add(b.0, b.1)
        guard abs(a.1 - b.1) > 1e-9 else { return }
        edges.append(a.1 < b.1 ? Edge2(x0: a.0, y0: a.1, x1: b.0, y1: b.1, under: under, above: above) : Edge2(x0: b.0, y0: b.1, x1: a.0, y1: a.1, under: under, above: above))
    }

    // what is beside the window is kept on its left only, where it tells what is in the window
    func kept(in window: Reach) -> Cut? {
        guard reach.meets(window) else { return nil }
        var cut = self
        cut.edges = edges.filter { $0.y0 < window.high.1 && $0.y1 > window.low.1 }
        return cut
    }
}

// a piece of a face between two heights, its sides straight
private struct Cell {
    var low, high: Double
    var left, right: (Double, Double)  // at the low height and at the high one
    var sign: Int  // 1 when the solid is under it
    var key: UInt64  // the blocks that end here

    func isLike(_ o: Cell) -> Bool { key == o.key && sign == o.sign }
}
