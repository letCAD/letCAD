import Foundation
import OCCTSwift

// The instant preview: the same tree of solids, described as signed distance functions instead of being
// made by OpenCascade. It needs no geometry kernel, so it is ready in a millisecond, and the viewer draws
// it on the GPU while the exact model is still being built.
//
// Boxes, cylinders, cones, spheres, placing, booleans and rounding the edges of a box or a cylinder are
// shown as they will be made. Hollowing is close but not exact on shapes that aren't a single block, and
// what can't be read (a custom edge rule, a raw OCCTSwift shape, `applying`) is listed in `issues`.

extension Solid {
    /// The preview as JSON, for the viewer.
    public func previewJSON() -> String {
        let drawn = DrawnSketches()
        let s = DrawnSketches.$current.withValue(drawn) { sketched(self) }
        let parts = s.allParts
        var out: [String: Any] = [
            "version": 1,
            "parts": parts.map { part -> [String: Any] in
                var p: [String: Any] = ["name": part.name, "ghost": part.ghost, "opaque": part.node.isOpaque, "node": part.node.json]
                if let b = part.node.bounds(.identity) { p["bounds"] = b.json }
                if let paint = part.paint { p["color"] = paint.rgb }
                return p
            },
            "issues": s.issues,
        ]
        if !drawn.all.isEmpty { out["sketches"] = drawn.all.map(\.json) }
        if let b = parts.compactMap({ $0.node.bounds(.identity) }).reduce(nil, { $0?.union($1) ?? $1 }) { out["bounds"] = b.json }
        // JSON has no infinity: writing one isn't an error that can be caught, it stops the program
        guard JSONSerialization.isValidJSONObject(out) else { return #"{"error":"a size of the preview is not a number"}"# }
        let data = (try? JSONSerialization.data(withJSONObject: out, options: [.sortedKeys])) ?? Data("{}".utf8)
        return String(decoding: data, as: UTF8.self)
    }
}

// MARK: - What flows between solids, like `Rendered`

struct SketchPart {
    var name: String
    var ghost: Bool
    var paint: Paint?
    var made: Made? = nil
    var node: SketchNode
    var isNamedByType = false, isApart = false  // like `Part`'s
}

// a solid marked with `tagged`, where it is now
struct SketchTag {
    var name: String
    var node: SketchNode
}

struct Sketched {
    var solids: [SketchNode] = []
    var parts: [SketchPart] = []
    var issues: [String] = []  // what the preview shows differently from the exact model
    var wall: Double? = nil
    var paint: Paint? = nil  // like `Rendered.paint`
    var made: Made? = nil  // what the solids are made of, for the part they become
    var owner: String? = nil  // like `Rendered.owner`
    var tags: [SketchTag] = []  // like `Rendered.tags`
    var unsure = false  // a step was left out or drawn roughly, so its flat faces may not be where they will be, see FlatFaces

    mutating func merge(_ other: Sketched) {
        solids += other.solids
        parts += other.parts
        issues += other.issues
        wall = wall ?? other.wall
        paint = paint ?? other.paint
        made = made ?? other.made
        owner = owner ?? other.owner
        tags += other.tags
        unsure = unsure || other.unsure
    }

    // the named parts, and the solids that are in none as "body"
    var allParts: [SketchPart] {
        guard let body = Sketched.union(solids) else { return parts }
        return [SketchPart(name: "body", ghost: false, paint: paint, made: made, node: body)] + parts
    }

    static func union(_ nodes: [SketchNode]) -> SketchNode? {
        nodes.count > 1 ? .union(nodes) : nodes.first
    }

    mutating func fused() -> SketchNode? {
        let node = Sketched.union(solids)
        solids = node.map { [$0] } ?? []
        return node
    }

    func placed(_ m: Rigid) -> Sketched {
        var out = self
        out.solids = solids.map { $0.placed(m) }
        out.parts = parts.map { var p = $0; p.node = p.node.placed(m); return p }
        out.tags = tags.map { SketchTag(name: $0.name, node: $0.node.placed(m)) }
        return out
    }

    var bounds: Extent? {
        (solids + parts.map(\.node)).compactMap { $0.bounds(.identity) }.reduce(nil) { $0?.union($1) ?? $1 }
    }
}

func sketched(_ solid: any Solid) -> Sketched {
    if let primitive = solid as? any Primitive { return primitive.sketch() }
    let body = Preview.$isDrawing.withValue(true) { solid.body as any Solid }
    if solid is any Assembly { return sketched(Parts([body])) }
    var s = sketched(body)
    if !s.solids.isEmpty { s.owner = typeName(of: solid) }
    return s.painted(by: solid).made(by: solid)
}

// a boolean in the preview; like `boolean`, the tool's named parts are left out
func sketchBoolean(_ base: Sketched, _ tool: any Solid, _ make: (SketchNode, SketchNode) -> SketchNode) -> Sketched {
    var result = base
    var other = sketched(tool)
    result.issues += other.issues
    result.tags += other.tags
    result.unsure = result.unsure || other.unsure
    guard let o = other.fused(), let b = result.fused() else { return result }
    result.solids = [make(b, o)]
    return result
}

func sketchNamed(_ input: Sketched, _ name: String, ghost: Bool, color: Int?) -> Sketched {
    var r = input
    guard let node = r.fused() else { return r }
    r.solids = []
    r.parts.insert(SketchPart(name: name, ghost: ghost, paint: color.map { Paint(rgb: $0) } ?? r.paint, made: r.made, node: node), at: 0)
    (r.paint, r.made, r.owner) = (nil, nil, nil)
    return r
}

// MARK: - The tree the viewer draws

// Each building block is in its own frame, as it is made: centred on Z and standing on z = 0
indirect enum SketchNode {
    case box(SIMD3<Double>, Rounding)
    case cylinder(radius: Double, height: Double, Rounding)
    case cone(bottom: Double, top: Double, height: Double)  // radii
    case sphere(radius: Double)
    case slot(length: Double, width: Double, height: Double)  // a stadium, `length` along X, made upright like a box
    case extruded([SIMD2<Double>], height: Double, curved: Set<Int>)  // a closed outline of straight lines; `curved` are the ones that stand for a curve
    case twisted([SIMD2<Double>], height: Double, degrees: Double, scale: Double)  // the same, turned and scaled evenly on the way up
    case loft([(z: Double, points: [SIMD2<Double>])])  // the same number of points at each height, straight in between
    case cable([SIMD3<Double>], radius: Double)
    case revolved([SIMD2<Double>], degrees: Double, curved: Set<Int>)  // a half section, x from the Z axis and y up, turned from +X counterclockwise
    case placed(Rigid, SketchNode)
    case union([SketchNode])
    case subtract(SketchNode, SketchNode)
    case intersect(SketchNode, SketchNode)
    case shell(wall: Double, open: [Side], SketchNode)
    case once(String, SketchNode)  // used in several places: the viewer draws it with one function
    case opaque(Extent)  // a raw shape: the viewer shows its mesh instead

    // the rounded and the chamfered edges of a box or a cylinder
    struct Rounding: Equatable {
        var vertical = 0.0, top = 0.0, bottom = 0.0
        var bevel = Bevel()
        static let none = Rounding()
    }

    // chamfers, how far back from the edge. Where three edges of a box are chamfered in one step their corner is a triangle;
    // when the upright ones came first, the chamfer at that end follows the outline they left
    struct Bevel: Equatable {
        var vertical = 0.0, top = 0.0, bottom = 0.0
        var topCorners = false, bottomCorners = false

        var isNone: Bool { vertical == 0 && top == 0 && bottom == 0 }
        var numbers: [Double] { [vertical, top, bottom, topCorners ? 1 : 0, bottomCorners ? 1 : 0] }
    }

    func placed(_ m: Rigid) -> SketchNode {
        if case .placed(let inner, let node) = self { return .placed(m.after(inner), node) }
        return .placed(m, self)
    }

    var isOpaque: Bool {
        switch self {
        case .opaque: true
        case .placed(_, let n), .shell(_, _, let n), .once(_, let n): n.isOpaque
        case .union(let ns): ns.contains { $0.isOpaque }
        case .subtract(let a, let b), .intersect(let a, let b): a.isOpaque || b.isOpaque
        default: false
        }
    }

    // the box around it, after `m`; exact for the building blocks, however they are turned
    func bounds(_ m: Rigid) -> Extent? {
        switch self {
        case .box(let s, _):
            return Extent(corners: Extent(min: SIMD3(-s.x / 2, -s.y / 2, 0), max: SIMD3(s.x / 2, s.y / 2, s.z)), m)
        case .cylinder(let r, let h, _):
            return disc(m, 0, r).union(disc(m, h, r))
        case .cone(let r1, let r2, let h):
            return disc(m, 0, r1).union(disc(m, h, r2))
        case .sphere(let r):
            let c = m.apply(.zero)
            return Extent(min: c - SIMD3(repeating: r), max: c + SIMD3(repeating: r))
        case .slot(let length, let width, let h):
            let r = width / 2, straight = max(length - width, 0) / 2
            let left = Rigid.translation(SIMD3(-straight, 0, 0)), right = Rigid.translation(SIMD3(straight, 0, 0))
            return SketchNode.cylinder(radius: r, height: h, .none).bounds(m.after(left))?
                .union(SketchNode.cylinder(radius: r, height: h, .none).bounds(m.after(right))!)
        case .extruded(let points, let h, _):
            return Extent(around: points.flatMap { [SIMD3($0.x, $0.y, 0), SIMD3($0.x, $0.y, h)] }, m)
        case .twisted(let points, let h, let degrees, let scale):
            // a slice every 2°, at least the bottom and the top
            let slices = max(Int(abs(degrees) / 2), 1)
            return Extent(around: (0...slices).flatMap { i -> [SIMD3<Double>] in
                let t = Double(i) / Double(slices), a = degrees * t * .pi / 180, size = 1 + (scale - 1) * t
                let (c, s) = (cos(a) * size, sin(a) * size)
                return points.map { SIMD3($0.x * c - $0.y * s, $0.x * s + $0.y * c, h * t) }
            }, m)
        case .revolved(let points, _, _):
            let reach = points.map { abs($0.x) }.max() ?? 0
            let low = points.map(\.y).min() ?? 0, high = points.map(\.y).max() ?? 0
            return Extent(corners: Extent(min: SIMD3(-reach, -reach, low), max: SIMD3(reach, reach, high)), m)
        case .loft(let sections):
            return Extent(around: sections.flatMap { s in s.points.map { SIMD3($0.x, $0.y, s.z) } }, m)
        case .cable(let points, let r):
            // round at the corners, flat at both ends
            let path = points.map(m.apply), last = path.count - 1
            return path.indices.compactMap { i -> Extent? in
                var reach = SIMD3(repeating: r)
                if i == 0 || i == last {
                    let along = i == 0 ? path[1] - path[0] : path[last] - path[last - 1]
                    let n = along / length(along)
                    reach = SIMD3(1 - n.x * n.x, 1 - n.y * n.y, 1 - n.z * n.z)
                    reach = SIMD3(max(reach.x, 0).squareRoot(), max(reach.y, 0).squareRoot(), max(reach.z, 0).squareRoot()) * r
                }
                return Extent(min: path[i] - reach, max: path[i] + reach)
            }.reduce(nil) { $0?.union($1) ?? $1 }
        case .placed(let p, let n):
            return n.bounds(m.after(p))
        case .once(_, let n):
            return n.bounds(m)
        case .union(let ns):
            return ns.compactMap { $0.bounds(m) }.reduce(nil) { $0?.union($1) ?? $1 }
        case .subtract(let a, _):
            return a.bounds(m)
        case .intersect(let a, let b):
            guard let ea = a.bounds(m), let eb = b.bounds(m) else { return nil }
            let e = Extent(min: pointwiseMax(ea.min, eb.min), max: pointwiseMin(ea.max, eb.max))
            return (0..<3).allSatisfy { e.min[$0] <= e.max[$0] } ? e : nil
        case .shell(_, _, let n):
            return n.bounds(m)
        case .opaque(let e):
            return Extent(corners: e, m)
        }
    }

    // a circle of radius r at height z in the frame, after m
    private func disc(_ m: Rigid, _ z: Double, _ r: Double) -> Extent {
        let c = m.apply(SIMD3(0, 0, z))
        let a = m.turn(SIMD3(0, 0, 1))
        let half = SIMD3((1 - a.x * a.x).squareRoot(), (1 - a.y * a.y).squareRoot(), (1 - a.z * a.z).squareRoot()) * r
        return Extent(min: c - half, max: c + half)
    }

    // the same block with rounded edges, if the preview can show it: a box or a cylinder, upright
    func fillet(_ radius: Double, _ hint: Set<String>?) -> SketchNode? {
        guard let hint, hint.isSubset(of: ["all", "vertical", "top", "bottom"]) else { return nil }
        switch self {
        case .placed(let m, let n):
            let up = m.turn(SIMD3(0, 0, 1)).z
            guard abs(abs(up) - 1) < 1e-9 else { return nil }
            // turned upside down, its top edges are the block's bottom ones
            let flipped = Set(hint.map { up > 0 ? $0 : $0 == "top" ? "bottom" : $0 == "bottom" ? "top" : $0 })
            return n.fillet(radius, flipped).map { .placed(m, $0) }
        case .box(let s, var r):
            let all = hint.contains("all")
            guard let radius = r.bevel.isNone ? radius : r.fitting(radius, hint, s) else { return nil }
            let side = min(s.x, s.y) / 2
            if all || hint.contains("vertical") { r.vertical = max(r.vertical, min(radius, side)) }
            if all || hint.contains("top") { r.top = max(r.top, min(radius, side, s.z)) }
            if all || hint.contains("bottom") { r.bottom = max(r.bottom, min(radius, side, s.z)) }
            if r.top + r.bottom > s.z { (r.top, r.bottom) = (r.top * s.z / (r.top + r.bottom), r.bottom * s.z / (r.top + r.bottom)) }
            return .box(s, r)
        case .cylinder(let radiusOf, let h, var r):
            let all = hint.contains("all")
            if hint == ["vertical"] { return self }  // a cylinder has no upright edges to round
            guard let radius = r.bevel.isNone ? radius : r.fitting(radius, hint.subtracting(["vertical"]), SIMD3(radiusOf * 2, radiusOf * 2, h), round: true) else { return nil }
            if all || hint.contains("top") { r.top = max(r.top, min(radius, radiusOf, h)) }
            if all || hint.contains("bottom") { r.bottom = max(r.bottom, min(radius, radiusOf, h)) }
            if r.top + r.bottom > h { (r.top, r.bottom) = (r.top * h / (r.top + r.bottom), r.bottom * h / (r.top + r.bottom)) }
            return .cylinder(radius: radiusOf, height: h, r)
        default:
            return nil
        }
    }

    // the same block with chamfered edges, for the blocks and the edges `fillet` can show
    func chamfer(_ size: Double, _ hint: Set<String>?) -> SketchNode? {
        guard let hint, hint.isSubset(of: ["all", "vertical", "top", "bottom"]) else { return nil }
        let all = hint.contains("all"), top = all || hint.contains("top"), bottom = all || hint.contains("bottom")
        switch self {
        case .placed(let m, let n):
            let up = m.turn(SIMD3(0, 0, 1)).z
            guard abs(abs(up) - 1) < 1e-9 else { return nil }
            let flipped = Set(hint.map { up > 0 ? $0 : $0 == "top" ? "bottom" : $0 == "bottom" ? "top" : $0 })
            return n.chamfer(size, flipped).map { .placed(m, $0) }
        case .box(let s, var r):
            guard let size = r.fitting(size, hint, s) else { return nil }
            let upright = all || hint.contains("vertical")
            if upright { r.bevel.vertical = size }
            if top { (r.bevel.top, r.bevel.topCorners) = (size, upright) }
            if bottom { (r.bevel.bottom, r.bevel.bottomCorners) = (size, upright) }
            return .box(s, r)
        case .cylinder(let radius, let h, var r):
            guard hint != ["vertical"], let size = r.fitting(size, hint.subtracting(["vertical"]), SIMD3(radius * 2, radius * 2, h), round: true) else { return nil }
            if top { r.bevel.top = size }
            if bottom { r.bevel.bottom = size }
            return .cylinder(radius: radius, height: h, r)
        default:
            return nil
        }
    }

    // a single building block, maybe placed: hollowing those is exact, but not where a chamfer leans over an open side
    var isBlock: Bool {
        switch self {
        case .box(_, let r), .cylinder(_, _, let r): r.bevel.isNone
        case .sphere, .slot: true
        case .placed(_, let n): n.isBlock
        default: false
        }
    }

    var json: [String: Any] {
        switch self {
        case .box(let s, let r):
            return ["op": "box", "size": [s.x, s.y, s.z], "round": [r.vertical, r.top, r.bottom]].merging(r.json) { $1 }
        case .cylinder(let radius, let h, let r):
            return ["op": "cylinder", "r": radius, "h": h, "round": [0, r.top, r.bottom]].merging(r.json) { $1 }
        case .cone(let r1, let r2, let h):
            return ["op": "cone", "r1": r1, "r2": r2, "h": h]
        case .sphere(let r):
            return ["op": "sphere", "r": r]
        case .slot(let length, let width, let h):
            return ["op": "slot", "length": length, "width": width, "h": h]
        case .extruded(let points, let h, _):
            return ["op": "extrude", "points": points.flatMap { [$0.x, $0.y] }, "h": h]
        case .twisted(let points, let h, let degrees, let scale):
            return ["op": "extrude", "points": points.flatMap { [$0.x, $0.y] }, "h": h, "degrees": degrees, "scale": scale]
        case .revolved(let points, let degrees, _):
            return ["op": "revolve", "points": points.flatMap { [$0.x, $0.y] }, "degrees": degrees]
        case .loft(let sections):
            return ["op": "loft", "z": sections.map(\.z), "points": sections.map { $0.points.flatMap { [$0.x, $0.y] } }]
        case .cable(let points, let r):
            return ["op": "cable", "points": points.flatMap { [$0.x, $0.y, $0.z] }, "r": r]
        case .once(let id, let n):
            return ["op": "once", "id": id, "child": n.json]
        case .placed(let m, let n):
            return ["op": "place", "m": m.rows, "child": n.json]
        case .union(let ns):
            return ["op": "union", "children": ns.map(\.json)]
        case .subtract(let a, let b):
            return ["op": "subtract", "a": a.json, "b": b.json]
        case .intersect(let a, let b):
            return ["op": "intersect", "a": a.json, "b": b.json]
        case .shell(let wall, let open, let n):
            var j: [String: Any] = ["op": "shell", "wall": wall, "open": open.map { "\($0)" }, "child": n.json]
            if let b = n.bounds(.identity) { j["box"] = b.json }
            return j
        case .opaque(let e):
            return ["op": "opaque", "box": e.json]
        }
    }
}

// MARK: - Moves that keep sizes: turning, mirroring and moving

struct Rigid {
    // the rows of the 3 x 3 part, then where the origin goes
    var x = SIMD3<Double>(1, 0, 0), y = SIMD3<Double>(0, 1, 0), z = SIMD3<Double>(0, 0, 1)
    var t = SIMD3<Double>(0, 0, 0)

    static let identity = Rigid()

    static func translation(_ v: SIMD3<Double>) -> Rigid { Rigid(t: v) }

    // counterclockwise looking down the axis, as OCCTSwift's `rotated(axis:angle:)`
    static func rotation(_ axis: SIMD3<Double>, _ angle: Double) -> Rigid {
        let k = axis / length(axis)
        let (c, s) = (cos(angle), sin(angle))
        let cross = [SIMD3(0, -k.z, k.y), SIMD3(k.z, 0, -k.x), SIMD3(-k.y, k.x, 0)]
        let rows = (0..<3).map { i in SIMD3<Double>.unit(i) * c + cross[i] * s + k * (k[i] * (1 - c)) }
        return Rigid(x: rows[0], y: rows[1], z: rows[2])
    }

    // across the plane through the origin with this normal
    static func mirror(_ normal: SIMD3<Double>) -> Rigid {
        let n = normal / length(normal)
        let rows = (0..<3).map { i in SIMD3<Double>.unit(i) - n * (2 * n[i]) }
        return Rigid(x: rows[0], y: rows[1], z: rows[2])
    }

    func turn(_ v: SIMD3<Double>) -> SIMD3<Double> { SIMD3((x * v).sum(), (y * v).sum(), (z * v).sum()) }
    func apply(_ p: SIMD3<Double>) -> SIMD3<Double> { turn(p) + t }

    // this move after the other one
    func after(_ o: Rigid) -> Rigid {
        func row(_ r: SIMD3<Double>) -> SIMD3<Double> { o.x * r.x + o.y * r.y + o.z * r.z }
        return Rigid(x: row(x), y: row(y), z: row(z), t: apply(o.t))
    }

    var rows: [Double] { [x.x, x.y, x.z, t.x, y.x, y.y, y.z, t.y, z.x, z.y, z.z, t.z] }
}

extension SIMD3 where Scalar == Double {
    static func unit(_ i: Int) -> SIMD3<Double> {
        var v = SIMD3<Double>(0, 0, 0)
        v[i] = 1
        return v
    }
}

extension Extent {
    // the box around this one's corners, after m
    init(corners e: Extent, _ m: Rigid) {
        var lo = SIMD3<Double>(repeating: .infinity), hi = SIMD3<Double>(repeating: -.infinity)
        for i in 0..<8 {
            let p = m.apply(SIMD3(i & 1 == 0 ? e.min.x : e.max.x, i & 2 == 0 ? e.min.y : e.max.y, i & 4 == 0 ? e.min.z : e.max.z))
            lo = pointwiseMin(lo, p)
            hi = pointwiseMax(hi, p)
        }
        self.init(min: lo, max: hi)
    }

    // the box around points, after m
    init?(around points: [SIMD3<Double>], _ m: Rigid) {
        guard let first = points.first.map(m.apply) else { return nil }
        self = points.dropFirst().reduce(Extent(min: first, max: first)) { e, p in
            let q = m.apply(p)
            return Extent(min: pointwiseMin(e.min, q), max: pointwiseMax(e.max, q))
        }
    }

    var json: [Double] { [min.x, min.y, min.z, max.x, max.y, max.z] }
}

extension SketchNode.Rounding {
    // The size a next step rounds or chamfers these edges of a block by: like the exact model, 75% or 50% when it is too big.
    // nil when that doesn't fit either, or for what the preview can't show: edges that aren't sharp any more, and upright
    // ones after those they end at
    func fitting(_ size: Double, _ hint: Set<String>, _ block: SIMD3<Double>, round: Bool = false) -> Double? {
        let all = hint.contains("all"), up = !round && (all || hint.contains("vertical"))
        let ends = (top: all || hint.contains("top"), bottom: all || hint.contains("bottom"))
        let used = (top: top + bevel.top, bottom: bottom + bevel.bottom)
        if up, vertical + bevel.vertical + used.top + used.bottom > 0 { return nil }
        if ends.top && used.top > 0 || ends.bottom && used.bottom > 0 { return nil }
        let across = min(block.x, block.y)
        var most = across / 2
        if ends.top || ends.bottom {
            most = min(most, (block.z - used.top - used.bottom) / (ends.top && ends.bottom ? 2 : 1))
            if vertical > 0 { most = min(most, vertical) }
            // the outline moves in by the size, and each of its eight sides gets shorter by twice the tangent of 22.5°
            if bevel.vertical > 0 { most = min(most, min(bevel.vertical * 2.0.squareRoot(), across - 2 * bevel.vertical) / (2 * (2.0.squareRoot() - 1))) }
        }
        return [1, 0.75, 0.5].map { size * $0 }.first { $0 > 0 && $0 < most - 1e-9 }
    }

    fileprivate var json: [String: Any] { bevel.isNone ? [:] : ["chamfer": bevel.numbers] }
}
