import OCCTSwift

// Measuring, without leaving the DSL: sizes and volumes for `info`, gaps and clashes for checks.
//
//     let built = body.build()
//     a.info = ["Cup: \(built.volume(of: "cup") ?? 0) mm³", "Gap to the battery: \(built.gap("cap", "battery") ?? 0) mm"]
//     a.notes += built.clashes().map(\.description)
extension Solid {
    /// In mm³, named parts and ghosts included.
    public var volume: Double? { shape?.volume }

    /// The size of the box around it: width, depth and height.
    public var size: SIMD3<Double>? { shape?.tightBounds.map { $0.max - $0.min } }

    /// The shortest distance between the two, 0 when they touch or overlap.
    public func gap(to other: some Solid) -> Double? {
        guard let a = shape, let b = other.shape else { return nil }
        return a.minDistance(to: b)
    }

    /// How much of the two is in the same place, in mm³; 0 when they don't overlap.
    public func overlap(with other: some Solid) -> Double? {
        guard let a = shape, let b = other.shape else { return nil }
        return LetCAD.overlap(a, b)
    }
}

/// Two parts in the same place.
public struct Clash: CustomStringConvertible, Sendable {
    public var a, b: String
    /// mm³.
    public var volume: Double
    public var description: String { "\(a) and \(b) overlap by \((volume * 10).rounded() / 10) mm³" }
}

extension Built {
    /// The volume of a part, in mm³.
    public func volume(of part: String) -> Double? { self[part]?.volume }

    /// The size of the box around a part: width, depth and height.
    public func size(of part: String) -> SIMD3<Double>? { self[part]?.tightBounds.map { $0.max - $0.min } }

    /// The shortest distance between two parts, 0 when they touch.
    public func gap(_ a: String, _ b: String) -> Double? {
        guard let x = self[a], let y = self[b] else { return nil }
        return x.minDistance(to: y)
    }

    /// Every pair of parts that overlap by more than `tolerance` mm³, ghosts included: a lid in its box, a battery
    /// in its case. Pairs that are meant to touch only touch, so they aren't listed.
    public func clashes(tolerance: Double = 0.01) -> [Clash] {
        var found: [Clash] = []
        for (i, a) in parts.enumerated() {
            for b in parts[(i + 1)...] {
                guard let ba = a.shape.tightBounds, let bb = b.shape.tightBounds,
                      (0..<3).allSatisfy({ ba.min[$0] < bb.max[$0] && bb.min[$0] < ba.max[$0] }),  // their boxes overlap
                      let v = overlap(a.shape, b.shape), v > tolerance else { continue }
                found.append(Clash(a: a.name, b: b.name, volume: v))
            }
        }
        return found
    }
}

func overlap(_ a: Shape, _ b: Shape) -> Double? {
    guard a.minDistance(to: b).map({ $0 < 1e-6 }) ?? true else { return 0 }
    guard let common = a & b else { return nil }
    return max(common.volume ?? 0, 0)
}
