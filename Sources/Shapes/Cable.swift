import OCCTSwift

// A round wire through points, with soft corners: `Cable(through: [[0, 0, 0], [20, 0, 0], [20, 0, 15]], ⌀1.7)`
public struct Cable: Solid, Primitive {
    public typealias Body = Never
    public var points: [SIMD3<Double>]
    public var diameter: Double

    public init(through points: [SIMD3<Double>], _ diameter: Diameter) { (self.points, self.diameter) = (points, diameter.value) }
    public init(through points: [SIMD3<Double>], d diameter: Double) { (self.points, self.diameter) = (points, diameter) }

    private var makes: Bool { points.count > 1 && diameter > 0 && zip(points, points.dropFirst()).allSatisfy { length($1 - $0) > 1e-9 } }

    func render() -> Rendered {
        made("Cable ⌀\(diameter) through \(points.count) points", makes ? swept() : nil)
    }

    // straight from point to point, with round joints
    func sketch() -> Sketched {
        guard makes else { return Sketched(issues: ["Cable could not be made"]) }
        return Sketched(solids: [.cable(points, radius: diameter / 2)])
    }

    // the softest corners that give a clean solid: OpenCascade can report success after a sweep that folds
    // over itself, so the volume is checked
    private func swept() -> Shape? {
        let r = diameter / 2
        for steps in [3, 2, 1, 0] {
            for reach in [1.6, 2, 1.2] {
                let path = softened(steps, reach)
                let start = path[1] - path[0]
                let expected = Double.pi * r * r * zip(path, path.dropFirst()).map { length($1 - $0) }.reduce(0, +)
                guard let spine = Wire.path(path), let section = Wire.circle(origin: path[0], normal: start / length(start), radius: r),
                      let wire = Shape.pipeShell(spine: spine, profile: section, transition: .rightCorner)?.orientedForward(),
                      wire.isValid, wire.solidCount == 1, let volume = wire.volume, abs(volume / expected - 1) < 0.03 else { continue }
                return wire
            }
        }
        return nil
    }

    // each corner cut by a curve of a few straight steps, that starts `reach` before it
    private func softened(_ steps: Int, _ reach: Double) -> [SIMD3<Double>] {
        var path = [points[0]]
        for i in 1..<max(points.count - 1, 1) {
            let (a, p, b) = (points[i - 1], points[i], points[i + 1])
            if steps == 0 { path.append(p); continue }
            let room = min(reach, length(a - p) * 0.45, length(b - p) * 0.45)
            let (from, to) = (p + (a - p) / length(a - p) * room, p + (b - p) / length(b - p) * room)
            for k in 0...steps {
                let u = Double(k) / Double(steps)
                path.append(from * ((1 - u) * (1 - u)) + p * (2 * u * (1 - u)) + to * (u * u))
            }
        }
        path.append(points[points.count - 1])
        return path
    }
}
