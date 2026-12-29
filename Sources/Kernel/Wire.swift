import KernelBridge

/// Edges that follow each other: an outline or a path.
public final class Wire: Sendable {
    let shape: Shape

    init(wire: Shape) { shape = wire }
    private convenience init?(_ made: OpaquePointer?) {
        guard let made else { return nil }
        self.init(wire: Shape(made))
    }
    /// The first wire in a shape.
    public convenience init?(_ shape: Shape) { self.init(kbFirstWire(shape.made)) }
}

extension Wire {
    public static func line(from start: SIMD3<Double>, to end: SIMD3<Double>) -> Wire? { Wire(kbLine(start.c, end.c)) }
    public static func arc(start: SIMD3<Double>, midpoint: SIMD3<Double>, end: SIMD3<Double>) -> Wire? {
        Wire(kbArc(start.c, midpoint.c, end.c))
    }
    public static func circle(origin: SIMD3<Double> = .zero, normal: SIMD3<Double> = SIMD3(0, 0, 1), radius: Double) -> Wire? {
        Wire(kbCircle(origin.c, normal.c, radius))
    }
    /// Straight from point to point, and back to the first.
    public static func polygon3D(_ points: [SIMD3<Double>], closed: Bool = true) -> Wire? {
        Wire(kbPolygon(points.map(\.c), Int32(points.count), closed))
    }
    /// Straight from point to point. Nil when two that follow each other are in the same place.
    public static func path(_ points: [SIMD3<Double>], closed: Bool = false) -> Wire? {
        guard zip(points, points.dropFirst()).allSatisfy({ (($0 - $1) * ($0 - $1)).sum() > 1e-14 }) else { return nil }
        return polygon3D(points, closed: closed)
    }
    /// A smooth curve pulled towards the points in the middle, four at least.
    public static func cubicBSpline(poles: [SIMD3<Double>]) -> Wire? { Wire(kbCubicSpline(poles.map(\.c), Int32(poles.count))) }
    /// A smooth curve through every point.
    public static func interpolate(through points: [SIMD3<Double>], closed: Bool = false, tolerance: Double = 1e-6) -> Wire? {
        Wire(kbInterpolate(points.map(\.c), Int32(points.count), closed, tolerance))
    }
    /// Wires that each begin where the one before ends, as one.
    public static func join(_ wires: [Wire]) -> Wire? {
        with(wires, \.shape.made) { Wire(kbJoinWires($0, $1)) }
    }
}

extension Wire {
    public var bounds: (min: SIMD3<Double>, max: SIMD3<Double>)? { shape.bounds }
    public var length: Double? { asked(0.0, { kbWireLength(shape.made, $0) }) { $0 } }
    /// Which way it goes, from 0 where it starts to 1 where it ends.
    public func tangent(at parameter: Double) -> SIMD3<Double>? { readVector { kbWireTangent(shape.made, parameter, $0) } }

    public var orderedEdgeCount: Int { Int(kbWireEdgeCount(shape.made)) }
    /// Points along one of its edges, close enough to draw it: a straight one has its two ends.
    public func orderedEdgePoints(at index: Int, maxPoints: Int? = nil) -> [SIMD3<Double>]? {
        let all = points(kbWireEdgePoints(shape.made, Int32(index)))
        guard !all.isEmpty else { return nil }
        return maxPoints.map { Array(all.prefix($0)) } ?? all
    }
}

/// A skin over several wires, one after the other.
public final class ThruSectionsBuilder {
    private let isSolid, isRuled: Bool, precision: Double
    private var wires: [Shape] = [], compatible = true
    public private(set) var shape: Shape?

    /// `isRuled` goes straight from each wire to the next.
    public init(isSolid: Bool = true, isRuled: Bool = false, precision: Double = 1e-6) {
        (self.isSolid, self.isRuled, self.precision) = (isSolid, isRuled, precision)
    }

    public func addWire(_ wire: Shape) { wires.append(wire) }
    /// Pairs up the sides of wires that have different ones.
    public func checkCompatibility(_ check: Bool = true) { compatible = check }

    public func build() -> Bool {
        shape = with(wires, \.made) { Shape(kbLoft($0, $1, isSolid, isRuled, precision, compatible)) }
        return shape != nil
    }
}
