import Foundation
import OCCTSwift

// MARK: - Turning an outline around the Z axis

/// A sketch turned around the Z axis, like a part made on a lathe. It is drawn as a half section:
/// x is the distance from the axis, y the height.
///
/// ```swift
/// Revolved(Outline([[0, 0], [12, 0], [12, 3], [8, 6], [8, 40], [0, 40]]))  // a bottle's half section
/// Revolved(Circle(d: 4).at(x: 20), degrees: 90)                                // a quarter of a ring
/// ```
public struct Revolved: Solid, Primitive {
    public typealias Body = Never
    let profile: any Profile
    let degrees: Double

    /// A sketch turned round the Z axis, all the way or for `degrees`.
    public init(_ profile: some Profile, degrees: Double = 360) { (self.profile, self.degrees) = (profile, degrees) }
    public init(_ outline: Outline, degrees: Double = 360) { (profile, self.degrees) = (outline, degrees) }

    private var problem: String? {
        guard degrees > 0 else { return "Revolving by \(degrees)° makes nothing" }
        if let outline = profile as? Outline, !outline.solved { return outline.issues.joined(separator: "; ") }
        guard profile.contours.allSatisfy({ $0.outer.allSatisfy { $0.x >= -1e-9 } }) else { return "A revolved outline must stay on one side of the axis, x ≥ 0" }
        return nil
    }

    func render() -> Rendered {
        if let problem { return Rendered(issues: [problem]) }
        let pieces = profile.flat.faces.map { face -> Shape? in
            // stood up, so y is the height
            let face = face.rotated(axis: SIMD3(1, 0, 0), angle: .pi / 2)
            let turned = degrees >= 360
                ? face?.revolved(axisOrigin: .zero, axisDirection: SIMD3(0, 0, 1))
                : face?.revolved(axisOrigin: .zero, axisDirection: SIMD3(0, 0, 1), angle: degrees * .pi / 180)
            return turned?.orientedForward()
        }
        let whole = pieces.isEmpty || pieces.contains { $0 == nil } ? nil : fuse(pieces.compactMap { $0 }).shape
        var r = made("\(profile) turned \(degrees)°", whole)
        r.issues = profile.notes + r.issues
        return r
    }

    func sketch() -> Sketched {
        if let problem { return Sketched(issues: [problem]) }
        let turned = { (contour: Contour) in SketchNode.revolved(contour.outer, degrees: min(degrees, 360), curved: contour.curved[0]) }
        // a hole is turned all the way, or a part turn would have a thin skin over its ends
        let pieces = profile.contours.map { contour -> SketchNode in
            guard let holes = Sketched.union(zip(contour.holes, contour.curved.dropFirst()).map { .revolved($0, degrees: 360, curved: $1) }) else { return turned(contour) }
            return .subtract(turned(contour), holes)
        }
        guard let node = Sketched.union(pieces) else { return Sketched(issues: profile.notes + ["\(profile) turned \(degrees)° could not be made"]) }
        return Sketched(solids: [node], issues: profile.notes)
    }
}

// MARK: - Sweeping an outline along a path

/// The path a `Swept` outline follows.
public enum Path: Sendable {
    /// Straight from point to point, with mitred corners.
    case lines([SIMD3<Double>])
    /// A smooth curve through the points.
    case smooth([SIMD3<Double>])
    /// Around the Z axis, from (radius, 0, 0) going up, counterclockwise.
    case helix(radius: Double, pitch: Double, turns: Double)

    // points along the path, and its direction at the start
    var points: [SIMD3<Double>] {
        switch self {
        case .lines(let p), .smooth(let p): p
        case .helix(let r, let pitch, let turns):
            (0...max(Int(turns * 48), 2)).map { i in
                let a = Double(i) / 48 * 2 * .pi
                return SIMD3(r * cos(a), r * sin(a), pitch * a / (2 * .pi))
            }
        }
    }

    var startDirection: SIMD3<Double>? {
        switch self {
        case .helix(let r, let pitch, _):
            return SIMD3(0, 2 * .pi * r, pitch) / length(SIMD3(0, 2 * .pi * r, pitch))
        default:
            let p = points
            guard p.count > 1, length(p[1] - p[0]) > 1e-9 else { return nil }
            return (p[1] - p[0]) / length(p[1] - p[0])
        }
    }

    var wire: Wire? {
        switch self {
        case .lines(let p):
            return Wire.path(p)
        // no end directions: given them, OpenCascade bends the curve away between the points, and a helix came out 10% too long
        case .smooth(let p):
            return p.count > 1 ? Wire.interpolate(through: p) : nil
        case .helix(let r, let pitch, let turns):
            guard r > 0, pitch > 0, turns > 0 else { return nil }
            return Wire.interpolate(through: points)
        }
    }
}

/// An outline swept along a path: a rail, a handle, a gasket groove, a spring.
/// The outline is drawn across the start of the path, its y as close to up (+Z) as the path allows and its x to the
/// side; on a helix, x points away from the axis.
///
/// ```swift
/// Swept(Rectangle(4, 1), along: .lines([[0, 0, 0], [40, 0, 0]]))
/// Swept(Outline([[-2, 0], [2, 0], [2, 1], [-2, 1]]), along: .lines([[0, 0, 0], [40, 0, 0], [40, 30, 0]]))
/// Swept(.regular(4, acrossFlats: 1.5), along: .helix(radius: 8, pitch: 3, turns: 5))  // a square-wire spring
/// ```
public struct Swept: Solid, Primitive {
    public typealias Body = Never
    let profile: any Profile
    let path: Path

    public init(_ outline: Outline, along path: Path) { (profile, self.path) = (outline, path) }
    public init(_ circle: Circle, along path: Path) { self.init(circle.outline, along: path) }
    /// Any other sketch, holes included: a tube is `Swept(Circle(d: 8).subtracting { Circle(d: 6) }, along: …)`.
    public init(_ profile: some Profile, along path: Path) { (self.profile, self.path) = (profile, path) }

    // the plane the outline is drawn in, at the start of the path
    private func frame(_ spine: Wire) -> (origin: SIMD3<Double>, u: SIMD3<Double>, v: SIMD3<Double>, t: SIMD3<Double>)? {
        guard let start = path.points.first, let along = spine.tangent(at: 0) ?? path.startDirection, length(along) > 1e-12 else { return nil }
        let t = along / length(along)
        let reference: SIMD3<Double> = abs(t.z) > 0.999 ? SIMD3(0, 1, 0) : SIMD3(0, 0, 1)
        let up = reference - t * (reference * t).sum()
        let v = up / length(up)
        let u = SIMD3(t.y * v.z - t.z * v.y, t.z * v.x - t.x * v.z, t.x * v.y - t.y * v.x)
        return (start, u, v, t)
    }

    func render() -> Rendered {
        let what = "\(profile) swept along \(path.points.count) points"
        let failed = Rendered(issues: profile.notes + ["\(what) could not be made"])
        guard let spine = path.wire, let frame = frame(spine) else { return failed }
        // drawn in the plane across the start; an outline draws itself there
        let across = Rigid(x: SIMD3(frame.u.x, frame.v.x, -frame.t.x), y: SIMD3(frame.u.y, frame.v.y, -frame.t.y), z: SIMD3(frame.u.z, frame.v.z, -frame.t.z), t: frame.origin)
        let sections: [(outer: Wire, holes: [Wire])]
        if let outline = profile as? Outline {
            guard let wire = outline.wire(origin: frame.origin, u: frame.u, v: frame.v) else { return failed }
            sections = [(wire, [])]
        } else {
            sections = profile.flat.map { $0.moved(by: across) }.islands
        }
        guard !sections.isEmpty else { return failed }

        // the first that gives one clean solid: OpenCascade can fold a sweep over itself at a tight corner
        let modes: [PipeSweepMode] = if case .helix = path { [.frenet, .correctedFrenet] } else { [.correctedFrenet, .frenet] }
        func sweep(_ section: Wire, _ mode: PipeSweepMode, _ transition: PipeTransitionMode) -> Shape? {
            guard let done = Shape.pipeShell(spine: spine, profile: section, mode: mode, transition: transition)?.orientedForward(),
                  done.isValid, done.solidCount == 1, (done.volume ?? 0) > 0 else { return nil }
            return done
        }
        func piece(_ section: (outer: Wire, holes: [Wire])) -> Shape? {
            for mode in modes {
                for transition in [PipeTransitionMode.rightCorner, .roundCorner, .transformed] {
                    let tools = section.holes.map { sweep($0, mode, transition) }
                    guard let solid = sweep(section.outer, mode, transition), !tools.contains(where: { $0 == nil }) else { continue }
                    let done = tools.reduce(solid as Shape?) { all, tool in all.flatMap { a in tool.flatMap { a - $0 } } }
                    if let done { return done }
                }
            }
            return nil
        }
        let pieces = sections.map(piece)
        guard !pieces.contains(where: { $0 == nil }) else { return failed }
        var r = Rendered(solids: pieces.compactMap { $0 }, issues: profile.notes)
        _ = r.fused()
        return r
    }

    // the preview can't sweep yet: it shows the mesh of the last build in the box around the path
    func sketch() -> Sketched {
        let reach = profile.contours.flatMap(\.outer).map { length(SIMD3($0.x, $0.y, 0)) }.max() ?? 0
        let p = path.points
        guard let first = p.first else { return Sketched(issues: ["Swept could not be made"]) }
        let e = p.reduce(Extent(min: first, max: first)) { Extent(min: pointwiseMin($0.min, $1), max: pointwiseMax($0.max, $1)) }
        let pad = SIMD3(repeating: reach)
        return Sketched(solids: [.opaque(Extent(min: e.min - pad, max: e.max + pad))], issues: profile.notes + ["A swept outline is shown from the last build"])
    }
}
