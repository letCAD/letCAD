import Foundation
import KernelBridge

/// One face of a shape.
public final class Face: Sendable {
    let shape: Shape
    /// Its number in the shape's `faces()`.
    public let index: Int

    init(_ face: Shape, index: Int) { (shape, self.index) = (face, index) }

    /// The nearest place on the surface a face is part of, which goes on past the face's edges.
    public struct SurfaceProjection: Sendable {
        public let point: SIMD3<Double>
        public let u, v: Double
        public let distance: Double
    }

    public var bounds: (min: SIMD3<Double>, max: SIMD3<Double>)? { shape.bounds }
    public var isPlanar: Bool { kbFaceIsPlanar(shape.made) }
    /// Which way its middle faces, out of the solid.
    public var normal: SIMD3<Double>? { readVector { kbFaceNormal(shape.made, $0) } }
    public func area(tolerance: Double = 1e-6) -> Double { kbFaceArea(shape.made, tolerance) }

    /// `tolerance` is in radians.
    public func isVertical(tolerance: Double = 0.01) -> Bool { normal.map { abs($0.z) < sin(tolerance) } ?? false }
    public func isUpwardFacing(tolerance: Double = 0.01) -> Bool { normal.map { $0.z > cos(tolerance) } ?? false }
    public func isDownwardFacing(tolerance: Double = 0.01) -> Bool { normal.map { $0.z < -cos(tolerance) } ?? false }

    /// Whether a point is on the face, within its edges.
    public func classify(point: SIMD3<Double>, tolerance: Double = 1e-6) -> PointClassification {
        PointClassification(rawValue: kbFaceClassify(shape.made, point.c, tolerance)) ?? .unknown
    }
    public func project(point: SIMD3<Double>) -> SurfaceProjection? {
        asked(KBProjection(), { kbFaceProject(shape.made, point.c, $0) }) {
            SurfaceProjection(point: SIMD3($0.point), u: $0.u, v: $0.v, distance: $0.distance)
        }
    }
}

/// One edge of a shape.
public final class Edge: Sendable {
    let shape: Shape
    /// Its number in the shape's `edges()`.
    public let index: Int

    init(_ edge: Shape, index: Int) { (shape, self.index) = (edge, index) }

    public enum CurveType: Int32, Sendable {
        case line = 0, circle, ellipse, hyperbola, parabola, bezierCurve, bsplineCurve, offsetCurve, other
    }

    public var bounds: (min: SIMD3<Double>, max: SIMD3<Double>)? { shape.bounds }
    public var curveType: CurveType { CurveType(rawValue: kbEdgeCurve(shape.made)) ?? .other }
    public var length: Double { kbEdgeLength(shape.made) }

    /// Where its curve begins and ends, for `point(at:)` and `tangent(at:)`.
    public var parameterBounds: (first: Double, last: Double)? {
        var first = 0.0, last = 0.0
        return kbEdgeRange(shape.made, &first, &last) ? (first, last) : nil
    }
    public func point(at parameter: Double) -> SIMD3<Double>? { readVector { kbEdgePoint(shape.made, parameter, $0) } }
    public func tangent(at parameter: Double) -> SIMD3<Double>? { readVector { kbEdgeTangent(shape.made, parameter, $0) } }

    /// Points along it, its ends included; without a count, one for each half millimetre.
    public func points(count: Int? = nil) -> [SIMD3<Double>] {
        let count = count ?? min(max(Int(min(length / 0.5, 9_999)) + 1, 2), 10_000)
        return Kernel.points(kbEdgePoints(shape.made, Int32(clamping: count)))
    }

    /// The shortest distance to the edge, its ends included.
    public func distance(to point: SIMD3<Double>) -> Double? {
        let distance = kbEdgeDistance(shape.made, point.c)
        return distance < 0 ? nil : distance
    }

    /// Where a round face meets itself.
    public func isSeam(on face: Face) -> Bool { kbEdgeIsSeam(shape.made, face.shape.made) }
    /// The faces on each side of it, nil when it isn't one of the shape's edges.
    public func adjacentFaces(in shape: Shape) -> [Face]? {
        let numbers = groups(kbEdgeFaces(self.shape.made, shape.made), of: 1) { Int($0[0]) }
        guard !numbers.isEmpty else { return nil }
        let faces = shape.faces()
        return numbers.map { faces[$0] }
    }
}

/// An edge measured along its length.
public struct EdgeCurve: Sendable {
    private let edge: Edge

    public init?(_ edge: Edge) {
        guard edge.parameterBounds != nil else { return nil }
        self.edge = edge
    }

    /// Points the same distance apart along the edge, its ends included.
    public func points(count: Int) -> [SIMD3<Double>] { Kernel.points(kbEdgeEvenPoints(edge.shape.made, Int32(clamping: count))) }
}
