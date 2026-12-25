import Foundation
import OCCTSwift

// MARK: - A sketch as flat faces

// What every profile can be made into: flat faces on z = 0, holes included. Extruding with a twist, revolving,
// sweeping and the 2D booleans all start from it, so they take any sketch.
struct Flat {
    var faces: [Shape] = []  // apart from each other
    var issues: [String] = []

    init(faces: [Shape] = [], issues: [String] = []) { (self.faces, self.issues) = (faces, issues) }

    // every face in the shape, with the ones that touch joined into one
    init(_ shape: Shape?, issues: [String] = []) {
        self.issues = issues
        guard let shape, shape.subShapeCount(ofType: .face) > 0 else { return }
        faces = (shape.unified() ?? shape).subShapes(ofType: .face)
    }

    // one closed outline, or several, with the ones inside another as its holes
    init(wires: [Wire], issues: [String] = []) {
        self.issues = issues
        for island in nested(wires.map { $0.flatPoints }) {
            let holes = island.holes.map { wires[$0] }
            let face = holes.isEmpty ? Shape.face(from: wires[island.outer]) : Shape.face(outer: wires[island.outer], holes: holes)
            if let face { faces.append(face) }
        }
    }

    // all of it as one shape, for a boolean
    var shape: Shape? { faces.count > 1 ? Shape.compound(faces) : faces.first }

    var area: Double { faces.reduce(0) { $0 + ($1.surfaceArea ?? 0) } }

    // each face's edges, outside and holes, in whatever plane it has been moved to
    var islands: [(outer: Wire, holes: [Wire])] {
        faces.compactMap { face in
            let wires = face.subShapes(ofType: .wire).compactMap { Wire($0) }
            let sizes = wires.map { wire -> Double in
                wire.bounds.map { length($0.max - $0.min) } ?? 0  // the longest diagonal is around the others
            }
            guard let outer = sizes.indices.max(by: { sizes[$0] < sizes[$1] }) else { return nil }
            return (wires[outer], wires.indices.filter { $0 != outer }.map { wires[$0] })
        }
    }

    // the same as straight lines, for the instant preview
    var contours: [Contour] { islands.map { island in
        let outer = island.outer.flatLines, holes = island.holes.map(\.flatLines)
        return Contour(outer: outer.points, holes: holes.map(\.points), curved: [outer.curved] + holes.map(\.curved))
    } }

    func map(_ change: (Shape) -> Shape?) -> Flat {
        Flat(faces: faces.compactMap(change), issues: issues)
    }
}

// an outline with its holes, as straight lines
struct Contour {
    var outer: [SIMD2<Double>]
    var holes: [[SIMD2<Double>]] = []
    var curved: [Set<Int>]  // the lines that stand for a curve: of the outside, then of each hole. Line 0 goes from point 0 to 1

    func map(_ change: (SIMD2<Double>) -> SIMD2<Double>) -> Contour {
        Contour(outer: outer.map(change), holes: holes.map { $0.map(change) }, curved: curved)
    }

    // stood up on z = 0 like `Extruded`
    func upright(height: Double, twist: Double = 0, scale: Double = 1) -> SketchNode {
        func block(_ points: [SIMD2<Double>], _ curved: Set<Int>, _ below: Double) -> SketchNode {
            guard twist != 0 || scale != 1 else {
                return .extruded(points, height: height + 2 * below, curved: curved).placed(.translation(SIMD3(0, 0, -below)))
            }
            // the same twist and narrowing, carried on a little below and above
            let size = { (z: Double) in 1 + (scale - 1) * z / height }
            let start = -twist * below / height * .pi / 180, first = size(-below)
            let from = points.map { p in SIMD2(p.x * cos(start) - p.y * sin(start), p.x * sin(start) + p.y * cos(start)) * first }
            return SketchNode.twisted(from, height: height + 2 * below, degrees: twist * (height + 2 * below) / height, scale: size(height + below) / first)
                .placed(.translation(SIMD3(0, 0, -below)))
        }
        let solid = block(outer, curved[0], 0)
        guard !holes.isEmpty else { return solid }
        // the holes go past both ends, or a thin skin would be drawn over them
        let past = min(1, height * min(scale, 1) / 2)
        return .subtract(solid, Sketched.union(zip(holes, curved.dropFirst()).map { block($0, $1, past) })!)
    }
}

// Which outlines are inside which: even is solid, odd is a hole, like the middle of an "o"
func nested(_ outlines: [[SIMD2<Double>]]) -> [(outer: Int, holes: [Int])] {
    let sizes = outlines.map { area($0) }
    let around = outlines.indices.map { i in
        outlines.indices.filter { j in j != i && !outlines[i].isEmpty && sizes[j] > sizes[i] && encloses(outlines[j], outlines[i][0]) }
    }
    return outlines.indices.filter { around[$0].count % 2 == 0 }.map { i in
        // a hole belongs to the smallest solid outline around it
        (i, outlines.indices.filter { h in
            around[h].count % 2 == 1
                && around[h].filter { around[$0].count == around[h].count - 1 }.min { sizes[$0] < sizes[$1] } == i
        })
    }
}

// the points a curve needs to be drawn with straight lines never further than `tolerance` from it: every one costs time on
// the graphics card
private func fewer(_ points: [SIMD2<Double>], _ tolerance: Double) -> [SIMD2<Double>] {
    guard points.count > 2, let a = points.first, let b = points.last else { return points }
    let along = b - a, long = (along * along).sum()
    var far = 0, most = 0.0
    for i in 1..<points.count - 1 {
        let w = points[i] - a
        let off = w - along * (long > 1e-18 ? max(0, min(1, (w * along).sum() / long)) : 0)
        let d = (off * off).sum()
        if d > most { (far, most) = (i, d) }
    }
    guard most > tolerance * tolerance else { return [a, b] }
    return fewer(Array(points[...far]), tolerance).dropLast() + fewer(Array(points[far...]), tolerance)
}

extension Wire {
    // points along it, in order, its corners included; x and y only
    var flatPoints: [SIMD2<Double>] { flatLines.points }

    // the same, and which of the lines between them stand for a curve
    var flatLines: (points: [SIMD2<Double>], curved: Set<Int>) {
        var list: [SIMD2<Double>] = [], curved: Set<Int> = []
        var pieces = (0..<orderedEdgeCount).compactMap { orderedEdgePoints(at: $0) }.map { $0.map { SIMD2($0.x, $0.y) } }.filter { $0.count > 1 }
        func apart(_ a: SIMD2<Double>, _ b: SIMD2<Double>) -> Double { ((a - b) * (a - b)).sum() }
        // an edge can come the other way round: the first one is turned to end where the second begins
        if pieces.count > 1 {
            let (a, b) = (pieces[0], pieces[1])
            let ends = min(apart(a.last!, b.first!), apart(a.last!, b.last!)), starts = min(apart(a.first!, b.first!), apart(a.first!, b.last!))
            if starts < ends { pieces[0].reverse() }
        }
        let tolerance = max(0.02, bounds.map { LetCAD.length($0.max - $0.min) / 5000 } ?? 0)
        for (piece, isCurve) in pieces.map({ (fewer($0, tolerance), $0.count > 2) }) {  // a straight edge has its two ends only
            let next = list.last.map { apart($0, piece.first!) > apart($0, piece.last!) } == true ? piece.reversed() : piece
            let first = max(list.count - 1, 0)
            list += list.isEmpty ? next[...] : next.dropFirst()
            if isCurve { curved.formUnion(first..<list.count - 1) }
        }
        if let first = list.first, let last = list.last, list.count > 1, apart(first, last) < 1e-12 { list.removeLast() }
        return (list, curved)
    }
}

// made once, the first time it is asked for
final class Lazy<Value> {
    private var value: Value?
    private let make: () -> Value
    init(_ make: @escaping () -> Value) { self.make = make }
    var made: Value {
        if let value { return value }
        let new = make()
        value = new
        return new
    }
}

extension Profile {
    var flat: Flat { (self as? any ProfilePrimitive)?.flatten() ?? Flat() }
    var contours: [Contour] { (self as? any ProfilePrimitive)?.contour() ?? [] }
    var notes: [String] { (self as? any ProfilePrimitive)?.issues ?? [] }
}

// MARK: - Sketches made from others

/// A sketch changed by a modifier: joined with others, cut, rounded, offset.
public struct ModifiedProfile: Profile, ProfilePrimitive {
    public let description: String
    private let made: Lazy<Flat>
    let from: [any Profile]  // what it is made of, and the call where it is known, see Tracing
    let at: CodeLine?

    init(_ description: String, from: [any Profile] = [], at: CodeLine? = nil, _ make: @escaping () -> Flat) {
        (self.description, self.from, self.at) = (description, from, at)
        made = Lazy(make)
    }

    var issues: [String] { made.made.issues }
    func flatten() -> Flat { made.made }
    func contour() -> [Contour] { made.made.contours }

    func tool(depth: Double) -> Shape? {
        let blocks = made.made.faces.compactMap {
            $0.translated(by: SIMD3(0, 0, -depth))?.extruded(by: SIMD3(0, 0, depth + SideFrame.margin))?.orientedForward()
        }
        return blocks.isEmpty ? nil : fuse(blocks).shape
    }

    func preview(depth: Double) -> SketchNode? {
        Sketched.union(contour().map { $0.upright(height: depth + SideFrame.margin) })?.placed(.translation(SIMD3(0, 0, -depth)))
    }
}

extension Profile {
    /// One sketch from several. The profiles in the closure are in the same place as this one, like solids in a boolean:
    ///
    /// ```swift
    /// Rectangle(60, 40).subtracting { Circle(d: 5).at(x: 20); Circle(d: 5).at(x: -20) }
    /// ```
    public func adding(@ProfileBuilder _ others: () -> [any Profile]) -> ModifiedProfile {
        combined("Adding to", others()) { $0 + $1 }
    }

    /// Cuts the others out of this sketch.
    public func subtracting(@ProfileBuilder _ others: () -> [any Profile]) -> ModifiedProfile {
        combined("Subtracting from", others(), mustShrink: true) { $0 - $1 }
    }

    /// Only what both have.
    public func intersecting(@ProfileBuilder _ others: () -> [any Profile]) -> ModifiedProfile {
        combined("Intersecting", others()) { $0 & $1 }
    }

    private func combined(_ step: String, _ others: [any Profile], mustShrink: Bool = false, _ operation: @escaping (Shape, Shape) -> Shape?) -> ModifiedProfile {
        ModifiedProfile(description, from: [self] + others) {
            let base = self.flat, tools = others.map(\.flat)
            let what = "\(step) \(self)"
            var issues = base.issues + tools.flatMap(\.issues)
            for (other, tool) in zip(others, tools) where tool.faces.isEmpty { issues.append("\(other) could not be made") }
            // joined first, so profiles that overlap count once
            let joined = tools.flatMap(\.faces).reduce(nil as Shape?) { all, face in all.map { $0 + face ?? $0 } ?? face }
            guard let shape = base.shape, let joined else { return Flat(faces: base.faces, issues: issues) }
            guard let done = operation(shape, joined) else {
                return Flat(faces: base.faces, issues: issues + ["\(what) failed, the sketch is shown without it"])
            }
            var out = Flat(done, issues: issues)
            if mustShrink, out.area > base.area - 1e-6 { out.issues.append("\(what) removed nothing: the other sketch doesn't reach it") }
            if out.faces.isEmpty { out.issues.append("\(what) leaves nothing") }
            return out
        }
    }
}

// MARK: - Corners and offsets

extension Profile {
    /// Rounds every corner of the sketch, its holes' too. A radius that is too big is tried at 75% and 50%, like `fillet` on
    /// a solid. Round a sketch before twisting it: the edges of a twisted solid are spirals, not upright edges.
    public func fillet(_ radius: Double, file: String = #fileID, line: Int = #line, column: Int = #column) -> ModifiedProfile {
        cornered(radius, "Rounding", "radius", CodeLine(file: file, line: line, column: column)) { face, corners, r in
            face.fillet2D(vertexIndices: corners.map(\.vertex), radii: corners.map { _ in r })
        }
    }

    /// Cuts every corner of the sketch off, `size` from it along both sides.
    public func chamfer(_ size: Double, file: String = #fileID, line: Int = #line, column: Int = #column) -> ModifiedProfile {
        cornered(size, "Chamfering", "size", CodeLine(file: file, line: line, column: column)) { face, corners, d in
            face.chamfer2D(edgePairs: corners.map(\.edges), distances: corners.map { _ in d })
        }
    }

    private func cornered(_ size: Double, _ step: String, _ kind: String, _ at: CodeLine, _ change: @escaping (Shape, [Corner], Double) -> Shape?) -> ModifiedProfile {
        ModifiedProfile(description, from: [self], at: at) {
            var out = self.flat
            guard size > 0 else { return out }
            out.faces = out.faces.map { face in
                let corners = Corner.all(of: face)
                guard !corners.isEmpty else { return face }
                for part in [1, 0.75, 0.5] {
                    guard let done = change(face, corners, size * part), done.isValid, let made = done.subShapes(ofType: .face).first else { continue }
                    if part < 1 { out.issues.append("\(step) \(self): \(size) mm is too big, the \(kind) is reduced to \(size * part) mm") }
                    return made
                }
                out.issues.append("\(step) \(self) by \(size) mm failed, its corners are left sharp")
                return face
            }
            return out
        }
    }

    /// Every side moved out by `distance`, or in when it is negative; holes shrink as the outside grows. Going out, the corners
    /// are round, or `sharp`. What is narrower than the offset goes away.
    ///
    /// ```swift
    /// outline.offset(by: -2)  // 2 mm inside, for a lip
    /// ```
    public func offset(by distance: Double, sharp: Bool = false, file: String = #fileID, line: Int = #line, column: Int = #column) -> ModifiedProfile {
        ModifiedProfile(description, from: [self], at: CodeLine(file: file, line: line, column: column)) {
            let base = self.flat
            guard abs(distance) > 1e-9 else { return base }
            var out = Flat(issues: base.issues), grown: [Shape] = []
            func moved(_ wire: Wire, by d: Double) -> [Shape] {
                let done = Shape.face(from: wire)?.offsetFace(distance: d, joinType: sharp ? .intersection : .arc)
                return Flat(wires: done?.subShapes(ofType: .wire).compactMap { Wire($0) } ?? []).faces
            }
            // the outside and each hole on their own: OpenCascade gets a face with holes wrong
            for island in base.islands {
                var pieces = moved(island.outer, by: distance)
                for hole in island.holes {
                    let holes = moved(hole, by: -distance)
                    if holes.isEmpty, let b = hole.bounds, min(b.max.x - b.min.x, b.max.y - b.min.y) > 2 * distance + 1e-6 {
                        out.issues.append("Offsetting a hole of \(self) by \(distance) mm failed, it is left out")
                    }
                    for tool in holes { pieces = pieces.flatMap { piece in (piece - tool).map { Flat($0).faces } ?? [piece] } }
                }
                grown += pieces
            }
            // pieces that were apart can meet
            let joined = grown.dropFirst().reduce(grown.first) { all, face in all.flatMap { $0 + face } }
            out.faces = grown.count > 1 ? joined.map { Flat($0).faces } ?? grown : grown
            if out.faces.isEmpty, !base.faces.isEmpty { out.issues.append("Offsetting \(self) by \(distance) mm leaves nothing") }
            return out
        }
    }
}

// where two sides of a face meet at an angle: not where one runs smoothly into the other
struct Corner {
    let vertex: Int
    let edges: (Int, Int)

    static func all(of face: Shape) -> [Corner] {
        // each edge's ends, and which way it leaves them
        let ends = face.edges().flatMap { edge -> [(edge: Int, point: SIMD3<Double>, away: SIMD3<Double>)] in
            guard let range = edge.parameterBounds else { return [] }
            return [(range.first, 1.0), (range.last, -1.0)].compactMap { at, sign in
                guard let point = edge.point(at: at), let along = edge.tangent(at: at), length(along) > 0 else { return nil }
                return (edge.index, point, along / length(along) * sign)
            }
        }
        return face.vertices().enumerated().compactMap { i, corner in
            let meeting = ends.filter { length($0.point - corner) < 1e-6 }
            guard meeting.count == 2, meeting[0].edge != meeting[1].edge else { return nil }
            let straight = length(meeting[0].away + meeting[1].away) < 1e-3
            return straight ? nil : Corner(vertex: i, edges: (meeting[0].edge, meeting[1].edge))
        }
    }
}
