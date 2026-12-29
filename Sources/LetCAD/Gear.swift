import Foundation
import Kernel

/// The outline of a gear, to extrude:
///
/// ```swift
/// Gear(teeth: 28, module: 2).extruded(h: 12)
/// Gear(teeth: 28, module: 2).extruded(h: 12, helix: 20)  // slanted teeth, which run quieter
/// ```
///
/// Two gears run together when they have the same `module`, the size of the teeth, and their middles are
/// `gear.distance(to: other)` apart. One tooth points along x, and `.rotated` turns a gap there. Helical gears need opposite
/// angles, 20 and -20.
///
/// The teeth are the usual ones: involutes with a 20° pressure angle, one module high above the pitch circle and 1.25 below it.
/// With fewer than 17 teeth, real ones are cut away a little at the foot, which these aren't, so they can rub there.
public struct Gear: Profile, ProfilePrimitive {
    public var teeth: Int
    /// The size of the teeth: the pitch diameter divided by their number.
    public var module: Double
    /// How much thinner each tooth is, in mm along the pitch circle.
    public var play: Double
    public var inside: Bool
    public var only: ClosedRange<Int>?

    /// `play` is the room for a gear to turn in, taken off each tooth: 0.1 suits most printers.
    ///
    /// With `inside` it is the hole of a ring that such a gear turns in, to subtract:
    ///
    /// ```swift
    /// Circle(d: 82).subtracting { Gear(teeth: 72, module: 1, inside: true) }.extruded(h: 10)
    /// ```
    ///
    /// `only` leaves out the teeth that never meet another. They are counted counterclockwise from the one along x, 0, so
    /// `only: -2...2` is five teeth to the right and a round back.
    public init(teeth: Int, module: Double, play: Double = 0.1, inside: Bool = false, only: ClosedRange<Int>? = nil) {
        (self.teeth, self.module, self.play, self.inside, self.only) = (teeth, module, play, inside, only)
    }

    /// For a `let teeth = 28`, which is a Double.
    @_disfavoredOverload public init(teeth: Double, module: Double, play: Double = 0.1, inside: Bool = false, only: ClosedRange<Int>? = nil) {
        self.init(teeth: Int(teeth.rounded()), module: module, play: play, inside: inside, only: only)
    }

    /// The diameter where two gears meet.
    public var pitch: Double { module * Double(teeth) }
    /// The diameter across the ends of the teeth. For a hole `inside` a ring, the bottom of the ring's gaps, where it is widest.
    public var outer: Double { pitch + (inside ? 2.5 : 2) * module }
    /// The diameter at the bottom of the gaps. For a hole `inside` a ring, the ends of the ring's teeth, where it is narrowest.
    public var root: Double { pitch - (inside ? 2 : 2.5) * module }

    /// How far apart the middles of the two are when they run together, one in a ring as well.
    public func distance(to other: Gear) -> Double {
        inside == other.inside ? (pitch + other.pitch) / 2 : abs(pitch - other.pitch) / 2
    }

    /// Stood up like any profile, with teeth that slant by `helix` degrees. A positive angle turns counterclockwise on the way
    /// up, like a normal screw. The gear it runs with needs the opposite angle, and a ring around it the same one.
    public func extruded(h height: Double, helix: Double, both: Bool = false,
                         file: String = #fileID, line: Int = #line, column: Int = #column) -> Extruded {
        let turn = height * tan(helix * .pi / 180) / (pitch / 2) * 180 / .pi
        return extruded(h: height, twist: turn, both: both, file: file, line: line, column: column)
    }

    public var description: String { "Gear of \(teeth) teeth, module \(module)" }

    // MARK: - Drawing

    // One side of a tooth that points along x, the lower one, from the bottom of the gap to the tip. The other is its mirror image
    private struct Side {
        var line: (SIMD2<Double>, SIMD2<Double>)?  // straight up from the bottom, below the base circle
        var curve: [SIMD2<Double>]  // the four poles of the involute
    }

    // The side is an involute, the path of the end of a string unwound from the base circle. It keeps the speed even
    private var side: Side? {
        let count = Double(teeth), pressure = Double.pi / 9
        guard teeth > 0, module > 0, root > 0 else { return nil }
        let base = pitch / 2 * cos(pressure), tip = outer / 2, low = root / 2
        let end = ((tip / base) * (tip / base) - 1).squareRoot()  // how far the string is unwound at the tip, in radians
        // half of the tooth's angle at the base circle
        let half = .pi / (2 * count) + (inside ? play : -play) / pitch + tan(pressure) - pressure
        let start = polar(base, -half), corner = polar(tip, end - atan(end) - half)
        var curve = [start, start, corner - polar(base * end * end / 3, end - half), corner]
        var line: (SIMD2<Double>, SIMD2<Double>)?
        if low < base {
            line = (polar(low, -half), start)
        } else {  // the gap ends above the base circle, so the first bit of the curve isn't there
            var (a, b) = (0.0, 1.0)
            for _ in 0..<50 {
                let t = (a + b) / 2, p = point(curve, t)
                if (p * p).sum().squareRoot() < low { a = t } else { b = t }
            }
            curve = rest(of: curve, from: b)
        }
        // the tooth ends in a tip, and there is a gap to the next
        guard corner.y < 0, let foot = line?.0 ?? curve.first, atan2(foot.y, foot.x) > -.pi / count else { return nil }
        return Side(line: line, curve: curve)
    }

    private func polar(_ r: Double, _ angle: Double) -> SIMD2<Double> { SIMD2(r * cos(angle), r * sin(angle)) }

    private func point(_ p: [SIMD2<Double>], _ t: Double) -> SIMD2<Double> {
        let u = 1 - t
        let first = p[0] * (u * u * u) + p[1] * (3 * u * u * t)
        return first + p[2] * (3 * u * t * t) + p[3] * (t * t * t)
    }

    // the same curve without what is before t
    private func rest(of p: [SIMD2<Double>], from t: Double) -> [SIMD2<Double>] {
        func mix(_ a: SIMD2<Double>, _ b: SIMD2<Double>) -> SIMD2<Double> { a + (b - a) * t }
        let (a, b, c) = (mix(p[0], p[1]), mix(p[1], p[2]), mix(p[2], p[3]))
        let (d, e) = (mix(a, b), mix(b, c))
        return [mix(d, e), e, c, p[3]]
    }

    private var drawnTeeth: [Int] {
        guard let only, only.count < teeth else { return Array(0..<max(teeth, 0)) }
        return Array(only)
    }

    // Counterclockwise round the whole gear in one line, which is a lot less work than joining every tooth to a circle
    private var outline: Outline? {
        guard let side else { return nil }
        let step = 2 * Double.pi / Double(teeth), list = drawnTeeth
        var start: SIMD2<Double>?, segments: [Outline.Segment] = []
        let foot = side.line?.0 ?? side.curve[0], low = atan2(foot.y, foot.x)
        for (n, i) in list.enumerated() {
            let turn = Double(i) * step, c = cos(turn), s = sin(turn)
            func at(_ p: SIMD2<Double>) -> SIMD2<Double> { SIMD2(p.x * c - p.y * s, p.x * s + p.y * c) }
            func mirrored(_ p: SIMD2<Double>) -> SIMD2<Double> { at(SIMD2(p.x, -p.y)) }
            if start == nil { start = at(foot) }
            let p = side.curve
            if side.line != nil { segments.append(.line(to: at(p[0]))) }
            segments.append(.curve(at(p[1]), at(p[2]), to: at(p[3])))
            segments.append(.arc(through: at(SIMD2(outer / 2, 0)), to: mirrored(p[3])))
            segments.append(.curve(mirrored(p[2]), mirrored(p[1]), to: mirrored(p[0])))
            if side.line != nil { segments.append(.line(to: mirrored(foot))) }
            // along the bottom of the gap to the next tooth
            let next = n + 1 < list.count ? Double(list[n + 1]) * step : Double(list[0]) * step + 2 * .pi
            let from = turn - low, to = next + low
            segments.append(.arc(through: polar(root / 2, (from + to) / 2), to: n + 1 < list.count ? polar(root / 2, to) : start!))
        }
        return start.map { Outline($0, segments) }
    }

    var issues: [String] {
        if outline == nil { return ["\(self) can't be drawn: its teeth need more room"] }
        return []
    }

    func tool(depth: Double) -> Shape? { outline?.tool(depth: depth) }
    func flatten() -> Flat { outline?.flatten() ?? Flat(issues: issues) }

    func preview(depth: Double) -> SketchNode? {
        guard let contour = contour().first else { return nil }
        return SketchNode.extruded(contour.outer, height: depth + SideFrame.margin, curved: contour.curved[0]).placed(.translation(SIMD3(0, 0, -depth)))
    }

    // The instant preview draws every line of every tooth, so these are few: an `Outline` has 24 for each arc
    func contour() -> [Contour] {
        guard let side else { return [] }
        let step = 2 * Double.pi / Double(teeth), list = drawnTeeth
        let foot = side.line?.0 ?? side.curve[0], low = atan2(foot.y, foot.x)
        let up = (side.line.map { [$0.0] } ?? []) + (0...5).map { point(side.curve, Double($0) / 5) }
        let tooth = up + [SIMD2(outer / 2, 0)] + up.reversed().map { SIMD2($0.x, -$0.y) }
        var points: [SIMD2<Double>] = [], curved: Set<Int> = []
        for (n, i) in list.enumerated() {
            let turn = Double(i) * step, c = cos(turn), s = sin(turn), first = points.count
            points += tooth.map { SIMD2($0.x * c - $0.y * s, $0.x * s + $0.y * c) }
            let next = n + 1 < list.count ? Double(list[n + 1]) * step : Double(list[0]) * step + 2 * .pi
            let from = turn - low, to = next + low, pieces = max(2, Int(((to - from) / (.pi / 36)).rounded(.up)))
            points += (1..<pieces).map { polar(root / 2, from + (to - from) * Double($0) / Double(pieces)) }
            curved.formUnion(first..<points.count)
            if side.line != nil { curved.subtract([first, first + tooth.count - 2]) }
        }
        return [Contour(outer: points, curved: [curved])]
    }
}
