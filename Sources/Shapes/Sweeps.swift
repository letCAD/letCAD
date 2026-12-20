import Foundation
import OCCTSwift

// MARK: - Turning an outline around the Z axis

// An outline turned around the Z axis, like a part made on a lathe. It is drawn as a half section:
// x is the distance from the axis, y the height.
//
//     Revolved(Outline([[0, 0], [12, 0], [12, 3], [8, 6], [8, 40], [0, 40]]))  // a bottle's half section
//     Revolved(Outline([[20, 0], [24, 0], [24, 4], [20, 4]]), degrees: 90)         // a quarter of a ring
public struct Revolved: Solid, Primitive {
    public typealias Body = Never
    let outline: Outline
    let degrees: Double

    public init(_ outline: Outline, degrees: Double = 360) { (self.outline, self.degrees) = (outline, degrees) }

    private var problem: String? {
        guard degrees > 0 else { return "Revolving by \(degrees)° makes nothing" }
        guard outline.solved else { return outline.issues.joined(separator: "; ") }
        guard outline.points.allSatisfy({ $0.x >= -1e-9 }) else { return "A revolved outline must stay on one side of the axis, x ≥ 0" }
        return nil
    }

    func render() -> Rendered {
        if let problem { return Rendered(issues: [problem]) }
        let face = outline.wire(origin: .zero, u: SIMD3(1, 0, 0), v: SIMD3(0, 0, 1)).flatMap { Shape.face(from: $0) }
        let turned = degrees >= 360
            ? face?.revolved(axisOrigin: .zero, axisDirection: SIMD3(0, 0, 1))
            : face?.revolved(axisOrigin: .zero, axisDirection: SIMD3(0, 0, 1), angle: degrees * .pi / 180)
        var r = made("\(outline) turned \(degrees)°", turned?.orientedForward())
        r.issues = outline.issues + r.issues
        return r
    }

    func sketch() -> Sketched {
        if let problem { return Sketched(issues: [problem]) }
        return Sketched(solids: [.revolved(outline.points, degrees: min(degrees, 360))], issues: outline.issues)
    }
}

// MARK: - Sweeping an outline along a path

// The path a `Swept` outline follows
public enum Path: Sendable {
    case lines([SIMD3<Double>])  // straight from point to point, with mitred corners
    case smooth([SIMD3<Double>])  // a smooth curve through the points
    case helix(radius: Double, pitch: Double, turns: Double)  // around the Z axis, from (radius, 0, 0) going up, counterclockwise

    // points along the path, and its direction at the start
    var points: [SIMD3<Double>] {
        switch self {
        case .lines(let p), .smooth(let p): p
        case .helix(let r, let pitch, let turns):
            (0...max(Int(turns * 24), 2)).map { i in
                let a = Double(i) / 24 * 2 * .pi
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
        case .smooth(let p):
            guard p.count > 1 else { return nil }
            let last = p.count - 1
            return Wire.interpolate(through: p, startTangent: p[1] - p[0], endTangent: p[last] - p[last - 1])
        case .helix(let r, let pitch, let turns):
            guard r > 0, pitch > 0, turns > 0 else { return nil }
            return Wire.interpolate(through: points)  // given its end directions too, OpenCascade makes it 10% too long
        }
    }
}

// An outline swept along a path: a rail, a handle, a gasket groove, a spring.
// The outline is drawn across the start of the path, its y as close to up (+Z) as the path allows and its x to the
// side; on a helix, x points away from the axis.
//
//     Swept(Outline([[-2, 0], [2, 0], [2, 1], [-2, 1]]), along: .lines([[0, 0, 0], [40, 0, 0], [40, 30, 0]]))
//     Swept(.regular(4, acrossFlats: 1.5), along: .helix(radius: 8, pitch: 3, turns: 5))  // a square-wire spring
public struct Swept: Solid, Primitive {
    public typealias Body = Never
    let outline: Outline
    let path: Path

    public init(_ outline: Outline, along path: Path) { (self.outline, self.path) = (outline, path) }
    public init(_ circle: Circle, along path: Path) {
        let r = circle.diameter / 2
        self.init(Outline(from: [r, 0], .arc(through: [0, r], to: [-r, 0]), .arc(through: [0, -r], to: [r, 0])), along: path)
    }

    // the plane the outline is drawn in, at the start of the path
    private var frame: (origin: SIMD3<Double>, u: SIMD3<Double>, v: SIMD3<Double>)? {
        guard let start = path.points.first, let t = path.startDirection else { return nil }
        let reference: SIMD3<Double> = abs(t.z) > 0.999 ? SIMD3(0, 1, 0) : SIMD3(0, 0, 1)
        let up = reference - t * (reference * t).sum()
        let v = up / length(up)
        let u = SIMD3(t.y * v.z - t.z * v.y, t.z * v.x - t.x * v.z, t.x * v.y - t.y * v.x)
        return (start, u, v)
    }

    func render() -> Rendered {
        let what = "\(outline) swept along \(path.points.count) points"
        guard let frame, let spine = path.wire, let section = outline.wire(origin: frame.origin, u: frame.u, v: frame.v) else {
            return Rendered(issues: ["\(what) could not be made"])
        }
        // the first that gives one clean solid: OpenCascade can fold a sweep over itself at a tight corner
        let modes: [PipeSweepMode] = if case .helix = path { [.frenet, .correctedFrenet] } else { [.correctedFrenet, .frenet] }
        for mode in modes {
            for transition in [PipeTransitionMode.rightCorner, .roundCorner, .transformed] {
                guard let done = Shape.pipeShell(spine: spine, profile: section, mode: mode, transition: transition)?.orientedForward(),
                      done.isValid, done.solidCount == 1, (done.volume ?? 0) > 0 else { continue }
                return Rendered(solids: [done])
            }
        }
        return Rendered(issues: ["\(what) could not be made"])
    }

    // the preview can't sweep yet: it shows the mesh of the last build in the box around the path
    func sketch() -> Sketched {
        let reach = outline.points.map { length(SIMD3($0.x, $0.y, 0)) }.max() ?? 0
        let p = path.points
        guard let first = p.first else { return Sketched(issues: ["Swept could not be made"]) }
        let e = p.reduce(Extent(min: first, max: first)) { Extent(min: pointwiseMin($0.min, $1), max: pointwiseMax($0.max, $1)) }
        let pad = SIMD3(repeating: reach)
        return Sketched(solids: [.opaque(Extent(min: e.min - pad, max: e.max + pad))], issues: ["A swept outline is shown from the last build"])
    }
}
