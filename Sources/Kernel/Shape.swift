import Foundation
import KernelBridge

/// A piece of geometry made by Open Cascade: usually a solid, but also a face, a wire, or several of them together.
/// It never changes: every operation gives a new one, or nil when Open Cascade can't make it.
public final class Shape: @unchecked Sendable {
    let made: OpaquePointer

    init(_ made: OpaquePointer) { self.made = made }
    convenience init?(_ made: OpaquePointer?) {
        guard let made else { return nil }
        self.init(made)
    }
    deinit { kbRelease(made) }
}

/// What a shape is made of, in Open Cascade's order.
public enum ShapeType: Int32, Sendable {
    case compound = 0, compSolid, solid, shell, face, wire, edge, vertex
}

extension SIMD3<Double> {
    var c: KBVector { KBVector(x: x, y: y, z: z) }
    init(_ v: KBVector) { self.init(v.x, v.y, v.z) }
}

typealias Box = (min: SIMD3<Double>, max: SIMD3<Double>)

// what the bridge writes through a pointer, nil when it says there is none
func asked<T, R>(_ blank: T, _ ask: (UnsafeMutablePointer<T>) -> Bool, _ read: (T) -> R) -> R? {
    var value = blank
    return ask(&value) ? read(value) : nil
}

func readBox(_ ask: (UnsafeMutablePointer<KBBox>) -> Bool) -> Box? {
    asked(KBBox(), ask) { (SIMD3($0.min), SIMD3($0.max)) }
}

func readVector(_ ask: (UnsafeMutablePointer<KBVector>) -> Bool) -> SIMD3<Double>? {
    asked(KBVector(), ask) { SIMD3($0) }
}

// `count` groups of `size` numbers
func groups<T>(_ numbers: KBNumbers, of size: Int, _ read: (UnsafePointer<Double>) -> T) -> [T] {
    guard let values = numbers.values else { return [] }
    defer { kbFree(values) }
    return (0..<Int(numbers.count)).map { read(values + $0 * size) }
}

func points(_ numbers: KBNumbers) -> [SIMD3<Double>] { groups(numbers, of: 3) { SIMD3($0[0], $0[1], $0[2]) } }

func shapes(_ found: KBShapes) -> [Shape] {
    guard let shapes = found.shapes else { return [] }
    defer { kbFree(shapes) }
    return (0..<Int(found.count)).compactMap { Shape(shapes[$0]) }
}

// a list of shapes, kept alive while the bridge reads it
func with<T: AnyObject, R>(_ shapes: [T], _ pointer: (T) -> OpaquePointer, _ body: (UnsafePointer<OpaquePointer>?, Int32) -> R) -> R {
    withExtendedLifetime(shapes) {
        shapes.map(pointer).withUnsafeBufferPointer { body($0.baseAddress, Int32($0.count)) }
    }
}

// MARK: - Building blocks

extension Shape {
    /// Centred on the origin.
    public static func box(width: Double, height: Double, depth: Double) -> Shape? {
        box(origin: SIMD3(-width / 2, -height / 2, -depth / 2), width: width, height: height, depth: depth)
    }
    /// From its lowest corner: `width` along x, `height` along y and `depth` along z.
    public static func box(origin: SIMD3<Double>, width: Double, height: Double, depth: Double) -> Shape? {
        Shape(kbBox(origin.c, width, height, depth))
    }
    public static func cylinder(radius: Double, height: Double) -> Shape? {
        cylinder(at: SIMD2(0, 0), bottomZ: 0, radius: radius, height: height)
    }
    public static func cylinder(at position: SIMD2<Double>, bottomZ: Double, radius: Double, height: Double) -> Shape? {
        cylinder(at: SIMD3(position.x, position.y, bottomZ), direction: SIMD3(0, 0, 1), radius: radius, height: height)
    }
    /// From the middle of its base, along `direction`.
    public static func cylinder(at origin: SIMD3<Double>, direction: SIMD3<Double>, radius: Double, height: Double) -> Shape? {
        Shape(kbCylinder(origin.c, direction.c, radius, height))
    }
    public static func cone(at origin: SIMD3<Double>, direction: SIMD3<Double>, bottomRadius: Double, topRadius: Double, height: Double) -> Shape? {
        Shape(kbCone(origin.c, direction.c, bottomRadius, topRadius, height))
    }
    public static func sphere(center: SIMD3<Double> = .zero, radius: Double) -> Shape? { Shape(kbSphere(center.c, radius)) }
    public static func vertex(at point: SIMD3<Double>) -> Shape? { Shape(kbVertex(point.c)) }

    /// Several shapes as one, side by side, without joining them.
    public static func compound(_ shapes: [Shape]) -> Shape? {
        with(shapes, \.made) { Shape(kbCompound($0, $1)) }
    }
    /// The first shell of each shape: the outside of the solid, then its hollows.
    public static func solidFromShells(_ shells: [Shape]) -> Shape? {
        with(shells, \.made) { Shape(kbSolidFromShells($0, $1)) }
    }
}

// MARK: - From wires and faces

extension Shape {
    public static func fromWire(_ wire: Wire) -> Shape? { wire.shape }
    public static func fromFace(_ face: Face) -> Shape? { face.shape }

    /// The face inside a closed wire.
    public static func face(from wire: Wire, planar: Bool = true) -> Shape? { Shape(kbFace(wire.shape.made, planar)) }
    /// The same with holes, drawn either way round.
    public static func face(outer: Wire, holes: [Wire]) -> Shape? {
        with(holes, \.shape.made) { Shape(kbFaceWithHoles(outer.shape.made, $0, $1)) }
    }

    /// The solid a flat closed wire makes when it is moved `length` that way.
    public static func extrude(profile: Wire, direction: SIMD3<Double>, length: Double) -> Shape? {
        let long = (direction * direction).sum().squareRoot()
        guard long > 0, long.isFinite, length != 0, length.isFinite else { return nil }
        return face(from: profile)?.extruded(by: direction / long * length)
    }
    public func extruded(by vector: SIMD3<Double>) -> Shape? { Shape(kbExtrude(made, vector.c)) }

    /// Turned all the way round an axis.
    public func revolved(axisOrigin: SIMD3<Double>, axisDirection: SIMD3<Double>) -> Shape? {
        Shape(kbRevolve(made, axisOrigin.c, axisDirection.c, 0, true))
    }
    /// `angle` is in radians.
    public func revolved(axisOrigin: SIMD3<Double>, axisDirection: SIMD3<Double>, angle: Double) -> Shape? {
        Shape(kbRevolve(made, axisOrigin.c, axisDirection.c, angle, false))
    }

    /// A wire swept along another. `withContact` moves it to the path first, `withCorrection` turns it square to it.
    public static func pipeShell(spine: Wire, profile: Wire, mode: PipeSweepMode = .frenet, transition: PipeTransitionMode = .transformed,
                                 withContact: Bool = false, withCorrection: Bool = false, solid: Bool = true) -> Shape? {
        let (kind, binormal, guide): (KBSweepMode, SIMD3<Double>, Wire?) = switch mode {
        case .frenet: (KBSweepFrenet, .zero, nil)
        case .correctedFrenet: (KBSweepCorrectedFrenet, .zero, nil)
        case .fixed(let binormal): (KBSweepFixed, binormal, nil)
        case .auxiliary(let spine): (KBSweepAuxiliary, .zero, spine)
        }
        return withExtendedLifetime(guide) {
            Shape(kbSweep(spine.shape.made, profile.shape.made, kind, binormal.c, guide?.shape.made, transition.rawValue, withContact, withCorrection, solid))
        }
    }
}

/// How a swept outline turns as it follows its path.
public enum PipeSweepMode: Sendable {
    /// With every bend of the path.
    case frenet
    /// The same, without the sudden turns where the path straightens.
    case correctedFrenet
    /// Always the same way up.
    case fixed(binormal: SIMD3<Double>)
    /// Facing a second path beside it.
    case auxiliary(spine: Wire)
}

/// What a sweep does at a sharp corner.
public enum PipeTransitionMode: Int32, Sendable {
    case transformed = 0, rightCorner, roundCorner
}

// MARK: - Joining and cutting

/// For shapes whose faces lie on each other without crossing: quicker, and wrong when they do cross.
public enum BooleanGlue: Int32, Sendable {
    case off = 0, shift, full
}

extension Shape {
    /// How long joining or cutting may take, in seconds, before it gives up.
    public static let defaultBooleanTimeout: Double = 120

    public static func + (a: Shape, b: Shape) -> Shape? { a.combined(KBJoin, b) }
    public static func - (a: Shape, b: Shape) -> Shape? { a.combined(KBCut, b) }
    public static func & (a: Shape, b: Shape) -> Shape? { a.combined(KBCommon, b) }

    /// `a - b`, that also says when nothing was removed because the tool doesn't reach.
    public func cut(by tool: Shape) -> (shape: Shape, missed: Bool)? {
        var missed = false
        return Shape(kbCut(made, tool.made, Shape.defaultBooleanTimeout, &missed)).map { ($0, missed) }
    }

    /// `fuzzyValue` is how far apart faces may be and still count as touching.
    public func union(_ other: Shape, fuzzyValue: Double = 0, glue: BooleanGlue = .off, timeout: Double = Shape.defaultBooleanTimeout) -> Shape? {
        combined(KBJoin, other, fuzzy: fuzzyValue, glue: glue, timeout: timeout)
    }

    /// The other cut out of this one, as `-`.
    public func subtracting(_ other: Shape, fuzzyValue: Double = 0, glue: BooleanGlue = .off, timeout: Double = Shape.defaultBooleanTimeout) -> Shape? {
        combined(KBCut, other, fuzzy: fuzzyValue, glue: glue, timeout: timeout)
    }
    /// Only what both have, as `&`.
    public func intersection(_ other: Shape, fuzzyValue: Double = 0, glue: BooleanGlue = .off, timeout: Double = Shape.defaultBooleanTimeout) -> Shape? {
        combined(KBCommon, other, fuzzy: fuzzyValue, glue: glue, timeout: timeout)
    }

    private func combined(_ operation: KBBoolean, _ other: Shape, fuzzy: Double = 0, glue: BooleanGlue = .off,
                          timeout: Double = Shape.defaultBooleanTimeout) -> Shape? {
        Shape(kbBoolean(made, other.made, operation, fuzzy, glue.rawValue, timeout))
    }
}

// MARK: - Rounding

extension Shape {
    /// Every edge.
    public func filleted(radius: Double) -> Shape? { filleted(edges: edges(), radius: radius) }

    /// The edges must be this shape's own. Nil when the result isn't sound.
    public func filleted(edges: [Edge], radius: Double) -> Shape? { blendedEdges(edges.map { ($0.index, radius) }) }

    /// Rounding that goes from one radius to another along each edge.
    public func filleted(edges: [Edge], startRadius: Double, endRadius: Double) -> Shape? {
        let starts = edges.map { _ in startRadius }, ends = edges.map { _ in endRadius }
        return Shape(kbFillet(made, edges.map { Int32($0.index) }, starts, ends, Int32(edges.count)))
    }

    /// A radius for each edge, by its number in `edges()`.
    public func blendedEdges(_ edgeRadii: [(edgeIndex: Int, radius: Double)]) -> Shape? {
        Shape(kbFillet(made, edgeRadii.map { Int32($0.edgeIndex) }, edgeRadii.map(\.radius), nil, Int32(edgeRadii.count)))
    }

    /// Radii at places along each edge.
    public func filletEvolving(_ edges: [EvolvingFilletEdge]) -> Shape? {
        let points = edges.flatMap(\.radiusPoints)
        return Shape(kbFilletAlong(made, edges.map { Int32($0.edgeIndex) }, edges.map { Int32($0.radiusPoints.count) }, Int32(edges.count),
                                   points.map(\.parameter), points.map(\.radius)))
    }

    /// The edges a fillet would round, each with whether it goes along it backwards. Edges that run smoothly into each other
    /// are rounded as one, so those between them that weren't asked for are here too.
    public func filletEdges(_ edges: [Edge]) -> [(edge: Edge, backwards: Bool)] {
        let all = self.edges()
        return groups(kbFilletEdges(made, edges.map { Int32($0.index) }, Int32(edges.count)), of: 2) { (all[Int($0[0])], $0[1] != 0) }
    }

    /// The first face with these corners rounded, by their numbers in `vertices()`.
    public func fillet2D(vertexIndices: [Int], radii: [Double]) -> Shape? {
        guard vertexIndices.count == radii.count else { return nil }
        return Shape(kbFillet2D(made, vertexIndices.map(Int32.init), radii, Int32(radii.count)))
    }

    /// The first face with the corners between these edges cut off.
    public func chamfer2D(edgePairs: [(Int, Int)], distances: [Double]) -> Shape? {
        guard edgePairs.count == distances.count else { return nil }
        return Shape(kbChamfer2D(made, edgePairs.flatMap { [Int32($0.0), Int32($0.1)] }, distances, Int32(distances.count)))
    }
}

/// An edge, and the radii it is rounded with at places along it, 0 where it starts and 1 where it ends.
public struct EvolvingFilletEdge: Sendable {
    public let edgeIndex: Int
    public let radiusPoints: [(parameter: Double, radius: Double)]

    public init(edge: Edge, radiusPoints: [(parameter: Double, radius: Double)]) {
        (edgeIndex, self.radiusPoints) = (edge.index, radiusPoints)
    }
}

/// Bevels edges, each by its own distance.
public final class ChamferBuilder {
    private let shape: Shape
    private var edges: [Int32] = [], distances: [Double] = []

    public init?(shape: Shape) { self.shape = shape }

    /// False when it isn't one of the shape's edges, or the distance isn't more than 0.
    public func addEdge(_ edge: Edge, distance: Double) -> Bool {
        guard distance > 0, edge.index >= 0, edge.index < shape.subShapeCount(ofType: .edge) else { return false }
        edges.append(Int32(edge.index))
        distances.append(distance)
        return true
    }

    public func build() -> Shape? { Shape(kbChamfer(shape.made, edges, distances, Int32(edges.count))) }
}

// MARK: - Hollowing, drafting and offsetting

extension Shape {
    /// What fills the gap between two faces that move apart.
    public enum OffsetJoinType: Int32, Sendable {
        case arc = 0, tangent, intersection
    }

    /// Hollow, with these faces taken away. A negative thickness keeps the outside where it is.
    public func shelled(thickness: Double, openFaces: [Face]) -> Shape? {
        Shape(kbShell(made, openFaces.map { Int32($0.index) }, Int32(openFaces.count), thickness))
    }

    /// The faces tilted by `angle` radians, turning where they cross the neutral plane.
    public func drafted(faces: [Face], direction: SIMD3<Double>, angle: Double, neutralPlane: (point: SIMD3<Double>, normal: SIMD3<Double>)) -> Shape? {
        Shape(kbDraft(made, faces.map { Int32($0.index) }, Int32(faces.count), direction.c, angle, neutralPlane.point.c, neutralPlane.normal.c))
    }

    /// Every face moved out by `distance`, or in when it is negative.
    public func offset(by distance: Double, tolerance: Double = 1e-7, joinType: OffsetJoinType = .arc, removeInternalEdges: Bool = false) -> Shape? {
        Shape(kbOffset(made, distance, tolerance, joinType.rawValue, removeInternalEdges))
    }

    /// The outline of a flat face moved out, as wires.
    public func offsetFace(distance: Double, joinType: OffsetJoinType = .arc) -> Shape? {
        Shape(kbOffsetFace(made, distance, joinType.rawValue))
    }

    /// Faces that continue each other become one, and so do edges.
    public func unified(unifyEdges: Bool = true, unifyFaces: Bool = true, concatBSplines: Bool = true) -> Shape? {
        Shape(kbUnify(made, unifyEdges, unifyFaces, concatBSplines))
    }

    public func copy(copyGeometry: Bool = true, copyMesh: Bool = false) -> Shape? { Shape(kbCopy(made, copyGeometry, copyMesh)) }

    /// The same solid with its outside out.
    public func orientedForward() -> Shape? { Shape(kbForward(made)) }
}

// MARK: - Placing

/// A turn and a move, as twelve numbers: the turn row by row, then the move.
public struct Matrix12Grouped: Sendable {
    public let values: [Double]
    /// Nil without exactly twelve.
    public init?(_ values: [Double]) {
        guard values.count == 12 else { return nil }
        self.values = values
    }
}

extension Shape {
    public func translated(by offset: SIMD3<Double>) -> Shape? { Shape(kbMove(made, offset.c)) }
    /// Around an axis through the origin, by `angle` radians.
    public func rotated(axis: SIMD3<Double>, angle: Double) -> Shape? { Shape(kbRotate(made, axis.c, angle)) }
    /// From the origin.
    public func scaled(by factor: Double) -> Shape? { Shape(kbScale(made, factor)) }
    public func mirrored(planeNormal: SIMD3<Double>, planeOrigin: SIMD3<Double> = .zero) -> Shape? {
        Shape(kbMirror(made, planeNormal.c, planeOrigin.c))
    }
    public func transformed(matrix: Matrix12Grouped) -> Shape? { Shape(kbPlace(made, matrix.values)) }
}

// MARK: - What it is made of

extension Shape {
    /// Every distinct part of that kind, in a fixed order.
    public func subShapes(ofType type: ShapeType) -> [Shape] { shapes(kbSubShapes(made, type.rawValue)) }
    public func subShapeCount(ofType type: ShapeType) -> Int { Int(kbCount(made, type.rawValue)) }

    public var solids: [Shape] { subShapes(ofType: .solid) }
    public var solidCount: Int { subShapeCount(ofType: .solid) }
    public func faces() -> [Face] { subShapes(ofType: .face).enumerated().map { Face($1, index: $0) } }
    public func edges() -> [Edge] { subShapes(ofType: .edge).enumerated().map { Edge($1, index: $0) } }
    public func vertices() -> [SIMD3<Double>] { points(kbVertices(made)) }
}

// MARK: - Measuring

/// Where a point is.
public enum PointClassification: Int32, Sendable {
    case inside = 0, outside, onBoundary, unknown
}

extension Shape {
    /// The shortest distance between two shapes, and where it is on each.
    public struct DistanceResult: Sendable, Equatable {
        public var distance: Double
        public var pointOnShape1: SIMD3<Double>
        public var pointOnShape2: SIMD3<Double>
        /// How many places are as near.
        public var solutionCount: Int
    }

    /// Whether Open Cascade finds nothing wrong with it. It doesn't look for a surface that crosses itself.
    public var isValid: Bool { kbIsValid(made) }
    /// Nil when it encloses nothing, or is inside out.
    public var volume: Double? { asked(0.0, { kbVolume(made, $0) }) { $0 } }
    public var surfaceArea: Double? { asked(0.0, { kbArea(made, $0) }) { $0 } }
    /// The box around it, quick but often a little too large around curves.
    public var bounds: (min: SIMD3<Double>, max: SIMD3<Double>)? { readBox { kbBounds(made, $0) } }
    /// The box that fits, slower.
    public func boundingBoxOptimal(useShapeTolerance: Bool = false) -> (min: SIMD3<Double>, max: SIMD3<Double>)? {
        readBox { kbTightBounds(made, useShapeTolerance, $0) }
    }

    public func distance(to other: Shape, deflection: Double = 1e-6) -> DistanceResult? {
        asked(KBDistance(), { kbDistance(made, other.made, deflection, $0) }) {
            DistanceResult(distance: $0.distance, pointOnShape1: SIMD3($0.a), pointOnShape2: SIMD3($0.b), solutionCount: Int($0.solutions))
        }
    }
    public func distance(to face: Face, deflection: Double = 1e-6) -> DistanceResult? { distance(to: face.shape, deflection: deflection) }
    public func minDistance(to other: Shape) -> Double? { distance(to: other)?.distance }

    /// Whether a point is in the solid.
    public func classify(point: SIMD3<Double>, tolerance: Double = 1e-6) -> PointClassification {
        PointClassification(rawValue: kbClassify(made, point.c, tolerance)) ?? .unknown
    }

    /// Triangles no further than `linearDeflection` mm from the surface, turning no more than `angularDeflection` radians.
    public func mesh(linearDeflection: Double = 0.1, angularDeflection: Double = 0.5) -> Mesh? {
        asked(KBMesh(), { kbMesh(made, linearDeflection, angularDeflection, $0) }) { Mesh($0) }
    }
}

/// Triangles: three `indices` for each, counterclockwise seen from outside.
public final class Mesh: Sendable {
    public let vertices: [SIMD3<Float>]
    public let indices: [UInt32]

    init(_ mesh: KBMesh) {
        let points = UnsafeBufferPointer(start: mesh.points, count: Int(mesh.pointCount) * 3)
        vertices = (0..<Int(mesh.pointCount)).map { SIMD3(points[3 * $0], points[3 * $0 + 1], points[3 * $0 + 2]) }
        indices = Array(UnsafeBufferPointer(start: mesh.corners, count: Int(mesh.cornerCount)))
        kbFree(mesh.points)
        kbFree(mesh.corners)
    }
}
