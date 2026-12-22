import Foundation
import OCCTSwift

/// How close two parts come: in the same place, touching, or nearer than a gap you want kept.
///
/// ```swift
/// let built = body.build()
/// #expect(built.fits(within: 0.2).filter { $0.kind == .overlap }.isEmpty)  // in a test, so CI fails on a clash
/// ```
public struct Fit: CustomStringConvertible {
    /// How two parts meet.
    public enum Kind: String, Codable, Sendable {
        /// They share some volume.
        case overlap
        /// Their surfaces meet, nothing is shared.
        case touch
        /// Apart, but nearer than asked.
        case gap
    }
    /// The names of the two parts.
    public var a, b: String
    public var kind: Kind
    /// Mm between them, 0 when they touch or overlap.
    public var distance: Double
    /// mm³ they share, 0 unless they overlap.
    public var volume: Double
    /// The nearest points, one on each.
    public var points: (SIMD3<Double>, SIMD3<Double>)?
    /// What they share, to show it.
    public var common: Shape?

    public init(a: String, b: String, kind: Kind, distance: Double, volume: Double, points: (SIMD3<Double>, SIMD3<Double>)?, common: Shape?) {
        (self.a, self.b, self.kind, self.distance, self.volume, self.points, self.common) = (a, b, kind, distance, volume, points, common)
    }

    public var description: String {
        switch kind {
        case .overlap: "\(a) and \(b) overlap by \(round(volume, 2)) mm³"
        case .touch: "\(a) touches \(b)"
        case .gap: "\(a) is \(round(distance, 2)) mm from \(b)"
        }
    }
}

private func round(_ v: Double, _ places: Double) -> Double {
    let scale = pow(10, places)
    return (v * scale).rounded() / scale
}

/// Every pair of shapes that overlap, touch, or come nearer than `within` mm. Pairs whose boxes are further apart
/// than that are never measured, so this stays quick with many parts. `checked` leaves pairs out, `progress` is
/// called before each pair that is measured. A pair OpenCascade could not measure is in `failed`.
public func fits(_ shapes: [(name: String, shape: Shape)], within: Double, tolerance: Double = 0.01,
                 checked: (String, String) -> Bool = { _, _ in true },
                 progress: (Int, Int) -> Void = { _, _ in }) -> (fits: [Fit], failed: [String]) {
    let boxes = shapes.map { $0.shape.bounds }
    var pairs: [(Int, Int)] = []
    for i in shapes.indices {
        for j in shapes.indices where j > i && checked(shapes[i].name, shapes[j].name) {
            guard let p = boxes[i], let q = boxes[j] else { pairs.append((i, j)); continue }
            if boxGap(p, q) <= within { pairs.append((i, j)) }
        }
    }
    var found: [Fit] = [], failed: [String] = []
    for (n, (i, j)) in pairs.enumerated() {
        progress(n, pairs.count)
        let (a, b) = (shapes[i], shapes[j])
        if let fit = measure(a, b, tolerance: tolerance) { found.append(fit) } else { failed.append("\(a.name) / \(b.name)") }
    }
    progress(pairs.count, pairs.count)
    return (found.filter { $0.kind != .gap || $0.distance < within }, failed)
}

// nil when OpenCascade couldn't tell; any gap comes back, the caller drops those further than it asked
private func measure(_ a: (name: String, shape: Shape), _ b: (name: String, shape: Shape), tolerance: Double) -> Fit? {
    let touching = 1e-3  // mm: nearer than this is touching
    guard let d = a.shape.distance(to: b.shape) else { return nil }
    var fit = Fit(a: a.name, b: b.name, kind: .gap, distance: d.distance, volume: 0, points: (d.pointOnShape1, d.pointOnShape2), common: nil)
    if d.distance > touching {
        // one wholly inside the other has its surface apart from the other's, but is all overlap
        let inside = [(a.shape, b.shape), (b.shape, a.shape)].contains { inner, outer in
            inner.vertices().first.map { outer.classify(point: $0) == .inside } ?? false
        }
        if !inside { return fit }
    }
    guard let common = a.shape & b.shape else { return nil }
    let volume = common.solidCount == 0 ? 0 : max(common.volume ?? 0, 0)
    fit.distance = 0
    if volume > tolerance {
        fit.kind = .overlap
        fit.volume = volume
        fit.common = common
        if let box = common.bounds { let centre = (box.min + box.max) / 2; fit.points = (centre, centre) }
    } else {
        fit.kind = .touch
    }
    return fit
}

// the shortest distance between two boxes, 0 when they overlap; no two shapes inside them can be nearer
private func boxGap(_ p: (min: SIMD3<Double>, max: SIMD3<Double>), _ q: (min: SIMD3<Double>, max: SIMD3<Double>)) -> Double {
    var sum = 0.0
    for k in 0..<3 {
        let apart = max(p.min[k] - q.max[k], q.min[k] - p.max[k], 0)
        sum += apart * apart
    }
    return sum.squareRoot()
}

extension Built {
    /// Every pair of parts, ghosts included, that overlap, touch or are nearer than `within` mm.
    public func fits(within gap: Double, tolerance: Double = 0.01) -> [Fit] {
        LetCAD.fits(parts.map { ($0.name, $0.shape) }, within: gap, tolerance: tolerance).fits
    }
}
