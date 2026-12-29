import Foundation
import OCCTSwift

// Which line of the code made a face, for a click on the model in the viewer.
//
// While that is asked, and only then, every statement and every step whose call is known keeps the shape it made, and
// those shapes travel with the solid through every later move. The first of them the clicked point is on the surface of
// is where the face comes from: a cut's own wall is on its tool, a rounding is on nothing made before it.
struct Trace {
    let at: CodeLine
    var shapes: [Shape]  // what it made
    var before: [Shape] = []  // what a step was given: a face that was there already isn't made by it
    var name: String? = nil  // of the line or arc of a sketch, as several can be on one line of the code

    func moved(_ change: (Shape) -> Shape?) -> Trace {
        Trace(at: at, shapes: shapes.map { change($0) ?? $0 }, before: before.map { change($0) ?? $0 }, name: name)
    }
}

enum Tracing {
    static var isOn: Bool { Picking.state?.request.makes == true }

    // the parts of this package have lines of their own, that aren't in the model's code
    private static func isTheirs(_ at: CodeLine) -> Bool { at.module != "LetCAD" && at.module != "Parts" }

    // a statement, as it is when nothing is asked
    static func located(_ solid: some Solid, _ file: String, _ line: Int, _ column: Int) -> any Solid {
        let at = CodeLine(file: file, line: line, column: column)
        // a group's own solids have their lines, and an assembly or a group is looked for by its type
        guard isOn, isTheirs(at), !(solid is Group), !(solid is any Assembly) else { return solid }
        return LocatedSolid(content: solid, at: at)
    }

    static func located(_ profile: some Profile, _ file: String, _ line: Int, _ column: Int) -> any Profile {
        let at = CodeLine(file: file, line: line, column: column)
        return isOn && isTheirs(at) ? LocatedProfile(profile: profile, at: at) : profile
    }

    static func traced(_ made: Rendered, from input: Rendered, _ at: CodeLine?) -> Rendered {
        guard let at, isOn, isTheirs(at) else { return made }
        var r = made
        r.origins.append(Trace(at: at, shapes: made.solids, before: input.solids))
        return r
    }

    // a profile made into a block, with the lines and arcs it was drawn with first. A cut gives the `surface` it begins at
    static func origins(of profile: any Profile, depth: Double, surface: Double? = nil, _ place: (Shape) -> Shape?) -> [Trace] {
        guard isOn else { return [] }
        return found(profile, depth, surface).map { $0.moved(place) }
    }

    // the flat ends of a sketch stood up: where they are is said by the call, and not by the sketch
    static func ends(of profile: any Profile, _ at: CodeLine?, _ heights: [Double]) -> [Trace] {
        guard isOn, let at, isTheirs(at) else { return [] }
        return [Trace(at: at, shapes: heights.flatMap { z in profile.flat.faces.compactMap { $0.translated(by: SIMD3(0, 0, z)) } })]
    }

    private static func found(_ profile: any Profile, _ depth: Double, _ surface: Double?) -> [Trace] {
        switch profile {
        case let p as LocatedProfile:
            let block = surface.map { p.cutter(depth: depth, surface: $0) } ?? p.tool(depth: depth)
            return found(p.profile, depth, surface) + (block.map { [Trace(at: p.at, shapes: [$0])] } ?? [])
        case let p as PlacedProfile:
            return found(p.profile, depth, surface).map { $0.moved { p.placed($0) } }
        case let p as ModifiedProfile:
            let step = p.at.flatMap { at in isTheirs(at) ? p.tool(depth: depth).map { Trace(at: at, shapes: [$0], before: p.from.compactMap { $0.solid(depth: depth) }) } : nil }
            return p.from.flatMap { found($0, depth, nil) } + (step.map { [$0] } ?? [])
        case let p as Outline:
            return (p.drawn?.sides ?? []).filter { isTheirs($0.at) }.compactMap { side in
                let wall = side.wire(at: -depth).flatMap { Shape.fromWire($0) }?.extruded(by: SIMD3(0, 0, depth + SideFrame.margin))
                guard let wall else { return nil }
                let mirrored = p.drawn?.mirror.flatMap { wall.mirrored(planeNormal: $0 == "x" ? SIMD3(0, 1, 0) : SIMD3(1, 0, 0)) }
                return Trace(at: side.at, shapes: [wall] + (mirrored.map { [$0] } ?? []), name: side.name)
            }
        default: return []
        }
    }

    struct Answer: Encodable {
        var file, name: String?
        var line, column: Int?
        var edges: [[[Double]]] = []  // round the face, as lines on the part, to show
        var error: String?
    }

    static func answer(_ request: Picking.Request, _ body: () -> any Solid) -> String {
        let made = Building.$isDraft.withValue(true) { render(body()) }
        return String(decoding: (try? JSONEncoder().encode(look(request, made))) ?? Data(), as: UTF8.self)
    }

    private static func look(_ request: Picking.Request, _ made: Rendered) -> Answer {
        guard let clicked = request.points.first, clicked.count == 3 else { return Answer(error: "No point was clicked") }
        var r = made
        let part = r.parts.first { $0.name == request.part }
        guard let shape = part?.shape ?? r.fused() else { return Answer(error: "There is no \(request.part) part") }
        let point = SIMD3(clicked[0], clicked[1], clicked[2])
        // the click is on the mesh, a little off a round face
        guard let vertex = Shape.vertex(at: point) else { return Answer() }
        let faces = shape.faces(), gaps = faces.map { vertex.distance(to: $0)?.distance ?? .infinity }
        guard let nearest = gaps.indices.min(by: { gaps[$0] < gaps[$1] }), gaps[nearest] < 0.5 else { return Answer(error: "There is no face there") }
        let face = faces[nearest], on = face.project(point: point)?.point ?? point
        let edges = shape.edges().filter { edge in
            let points = edge.points(count: 5)
            return !edge.isSeam(on: face) && [points[points.count / 2], points[points.count / 4]].allSatisfy { p in
                (face.project(point: p)?.distance ?? .infinity) < Edges.tolerance * 10 && face.classify(point: p, tolerance: Edges.tolerance * 10) != .outside
            }
        }
        var answer = Answer(edges: edges.map { $0.points(count: $0.curveType == .line ? 2 : 32).map { [$0.x, $0.y, $0.z] } })
        guard let spot = Shape.vertex(at: on) else { return answer }
        func touches(_ shapes: [Shape]) -> Bool {
            shapes.contains { $0.faces().contains { (spot.distance(to: $0)?.distance ?? .infinity) < 1e-3 } }
        }
        let origins = part?.origins ?? r.origins
        guard let from = (origins.first { touches($0.shapes) && !touches($0.before) }) else { return answer }
        (answer.file, answer.line, answer.column, answer.name) = (from.at.file, from.at.line, from.at.column, from.name)
        return answer
    }
}

private struct LocatedSolid: Solid, Primitive {
    typealias Body = Never
    let content: any Solid
    let at: CodeLine

    func render() -> Rendered {
        var r = LetCAD.render(content)
        if !r.solids.isEmpty { r.origins.append(Trace(at: at, shapes: r.solids)) }
        for i in r.parts.indices { r.parts[i].origins.append(Trace(at: at, shapes: [r.parts[i].shape])) }
        return r
    }

    func sketch() -> Sketched { sketched(content) }
}

private struct LocatedProfile: Profile, ProfilePrimitive {
    let profile: any Profile
    let at: CodeLine
    var description: String { profile.description }

    func tool(depth: Double) -> Shape? { profile.solid(depth: depth) }
    func preview(depth: Double) -> SketchNode? { profile.sketchTool(depth: depth) }
    func cutter(depth: Double, surface: Double) -> Shape? { profile.solidCutter(depth: depth, surface: surface) }
    func cutterPreview(depth: Double, surface: Double) -> SketchNode? { profile.sketchCutter(depth: depth, surface: surface) }
    func flatten() -> Flat { profile.flat }
    func contour() -> [Contour] { profile.contours }
    var issues: [String] { profile.notes }
}

extension DrawnSketch.Side {
    fileprivate func wire(at z: Double) -> Wire? {
        func point(_ s: Double) -> SIMD3<Double> {
            let half = curvature * s / 2, chord = abs(half) < 1e-9 ? s : s * sin(half) / half
            return SIMD3(start.x + chord * cos(heading + half), start.y + chord * sin(heading + half), z)
        }
        return abs(curvature) < 1e-9 ? Wire.line(from: point(0), to: point(length)) : Wire.arc(start: point(0), midpoint: point(length / 2), end: point(length))
    }
}
