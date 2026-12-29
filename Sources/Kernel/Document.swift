import Foundation
import KernelBridge

/// Several parts in one STEP file, with their names and colours, for CAD apps. Shapes, assemblies and the places where a
/// shape is used are labels, each known by a number.
///
/// ```swift
/// let document = Document.create()!
/// let model = document.newShapeLabel()
/// let lid = document.addShape(shape, makeAssembly: false)
/// document.node(at: lid)?.setName("lid")
/// document.addComponent(assemblyLabelId: model, shapeLabelId: lid)
/// document.updateAssemblies()
/// try document.write(to: url)
/// ```
public final class Document {
    let made: OpaquePointer

    private init(_ made: OpaquePointer) { self.made = made }
    deinit { kbReleaseDocument(made) }

    public static func create() -> Document? { kbDocument().map(Document.init) }

    /// Its label, -1 when it can't be added. With `makeAssembly`, a compound becomes an assembly of what is in it.
    @discardableResult public func addShape(_ shape: Shape, makeAssembly: Bool = true) -> Int64 { kbDocumentAdd(made, shape.made, makeAssembly) }
    /// An empty one, which becomes an assembly when something is placed in it.
    public func newShapeLabel() -> Int64 { kbDocumentNew(made) }
    /// Uses a shape in an assembly. The label of that use, -1 when one of the two doesn't exist.
    @discardableResult public func addComponent(assemblyLabelId: Int64, shapeLabelId: Int64, translation: (Double, Double, Double) = (0, 0, 0)) -> Int64 {
        kbDocumentPlace(made, assemblyLabelId, shapeLabelId, KBVector(x: translation.0, y: translation.1, z: translation.2))
    }
    public func node(at labelId: Int64) -> AssemblyNode? { kbDocumentHas(made, labelId) ? AssemblyNode(document: self, label: labelId) : nil }
    /// To be done after the last `addComponent`.
    public func updateAssemblies() { kbDocumentUpdate(made) }

    /// As STEP, in millimetres.
    public func write(to url: URL) throws {
        guard kbDocumentWrite(made, url.path) else { throw Exporter.ExportError.exportFailed("\(url.path) could not be written") }
    }

    // MARK: Reading

    /// A STEP file with the names and colours in it. `Shape.loadSTEP` reads only its shapes.
    public static func loadSTEP(from url: URL) throws -> Document {
        guard let read = kbDocumentRead(url.path) else { throw ImportError.importFailed("\(url.path) could not be read") }
        return Document(read)
    }
    /// What is in no assembly: usually the one that holds everything.
    public var rootNodes: [AssemblyNode] { items(in: -1) }
    /// The one the shapes' sizes are in.
    public var lengthUnit: LengthUnit? {
        let metres = kbDocumentUnit(made)
        return metres > 0 ? LengthUnit(metres: metres) : nil
    }

    public struct LengthUnit: Sendable, Hashable {
        public let metres: Double
        /// Such as "mm", nil for one that isn't common.
        public var name: String? { [("mm", 0.001), ("cm", 0.01), ("m", 1), ("in", 0.0254), ("ft", 0.3048)].first { abs($0.1 / metres - 1) < 1e-9 }?.0 }
    }

    func items(in label: Int64) -> [AssemblyNode] {
        var found: [AssemblyNode] = []
        while let next = node(at: kbDocumentItem(made, label, Int32(found.count))) { found.append(next) }
        return found
    }
}

/// A shape, an assembly, or a use of one, in a `Document`.
public struct AssemblyNode {
    let document: Document
    let label: Int64

    @discardableResult public func setName(_ name: String) -> Bool { kbDocumentName(document.made, label, name) }
    /// Open Cascade takes linear colours here, see `Color.linearRGB`.
    public func setColor(_ color: Color) { kbDocumentColor(document.made, label, color.red, color.green, color.blue) }

    public var name: String? {
        guard let name = kbDocumentNameOf(document.made, label) else { return nil }
        defer { kbFree(name) }
        return String(cString: name)
    }
    /// Its own, linear as `setColor` takes it. A use of a shape often has none, and its `referredNode` does.
    public var color: Color? { asked(KBVector(), { kbDocumentColorOf(document.made, label, $0) }) { Color(red: $0.x, green: $0.y, blue: $0.z) } }
    /// Where it is in the assembly that holds it.
    public var shape: Shape? { Shape(kbDocumentShape(document.made, label)) }
    public var isAssembly: Bool { kbDocumentIsAssembly(document.made, label) }
    /// What an assembly holds. For a use of one, ask its `referredNode`.
    public var children: [AssemblyNode] { document.items(in: label) }
    /// What this is a use of, nil for a shape or an assembly itself.
    public var referredNode: AssemblyNode? { document.node(at: kbDocumentUsed(document.made, label)) }
}

extension Color {
    /// The same colour as an amount of light, which is what Open Cascade counts in.
    public var linearRGB: Color {
        func light(_ c: Double) -> Double { c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
        return Color(red: light(red), green: light(green), blue: light(blue), alpha: alpha)
    }
    /// The way back from `linearRGB`, to the colour as screens and web pages write it.
    public var sRGB: Color {
        func written(_ c: Double) -> Double { c <= 0.0031308 ? c * 12.92 : 1.055 * pow(c, 1 / 2.4) - 0.055 }
        return Color(red: written(red), green: written(green), blue: written(blue), alpha: alpha)
    }
}

// MARK: - Edges, for drawing

extension Shape {
    /// A copy that knows how smoothly its faces meet at each edge, for `maxContinuity(edge:)`.
    public func encodingRegularity(toleranceDegrees: Double = 1e-10 * 180 / .pi) -> Shape? { Shape(kbSmoothEdgesMarked(made, toleranceDegrees)) }
    /// How the faces on both sides of an edge meet: 0 at an angle, 1 and 2 in the same direction, from 3 with the same curvature.
    public static func maxContinuity(edge: Shape) -> Int { Int(kbEdgeSmoothness(edge.made)) }
}

extension Edge {
    public struct TangentialDeflectionPoint: Sendable {
        public let parameter, x, y, z: Double
    }

    /// The points of the triangles along it, once the shape has a mesh.
    public func meshPolygonPoints() -> [(Double, Double, Double)] {
        groups(kbEdgeMeshPoints(shape.made), of: 3) { ($0[0], $0[1], $0[2]) }
    }

    /// Points close enough to draw it: turning no more than an angle, in radians, and no further than `curvatureDeflection` from it.
    public func tangentialDeflectionPoints(angularDeflection: Double = 0.1, curvatureDeflection: Double = 0.1, minPoints: Int = 2) -> [TangentialDeflectionPoint] {
        groups(kbEdgeDrawnPoints(shape.made, angularDeflection, curvatureDeflection, Int32(clamping: minPoints)), of: 4) {
            TangentialDeflectionPoint(parameter: $0[0], x: $0[1], y: $0[2], z: $0[3])
        }
    }
}

// MARK: - Settings for the whole program

/// What Open Cascade prints itself, such as its statistics after each STEP file.
public enum Messenger {
    public enum Gravity: Int32, Sendable { case trace = 0, info, warning, alarm, fail }

    /// Only prints what is at least this serious. Set it once, before other threads use Open Cascade.
    @discardableResult public static func setDefaultTraceLevel(_ level: Gravity) -> Bool { kbTraceLevel(level.rawValue) }
}

/// Lets joining and cutting use every core of the processor. Off at first, as it is only faster for large shapes. Set it once.
public func useAllCores(_ on: Bool = true) { kbUseAllCores(on) }
