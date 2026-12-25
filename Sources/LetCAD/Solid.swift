import OCCTSwift

/// Something with a shape, described the way SwiftUI describes a view: a struct whose `body` is made of
/// other solids. Box, Cylinder, Stack and the rest are the building blocks; your own types combine them.
///
/// ```swift
/// struct Battery: Solid {
///     var body: some Solid {
///         Stack(.up) {
///             Cylinder(d: 34, h: 59)
///             Cylinder(d: 8, h: 2)
///         }
///     }
/// }
/// ```
///
/// Everything is in mm, Z is up, and the front is the side facing -Y.
public protocol Solid {
    associatedtype Body: Solid
    associatedtype ColorValue: SolidColor = Color
    /// What it is made of. Solids written one after the other are joined.
    @SolidBuilder var body: Body { get }
    /// What it is shown in, `.automatic` unless the struct gives one, see Color.
    var color: ColorValue { get }
    /// What it is made of, `.unknown` unless the struct says so, see Material.
    var material: Material { get }
}

// The building blocks have no body: they make their geometry directly
extension Solid where Body == Never {
    public var body: Never { fatalError("\(Self.self) is a building block and has no body") }
}

extension Never: Solid {
    public typealias Body = Never
}

// The ones this library makes. Kept internal, so the public protocol stays `body`, `color` and `material`
protocol Primitive {
    func render() -> Rendered
    func sketch() -> Sketched  // the instant preview, see Sketch.swift
}

func render(_ solid: any Solid) -> Rendered {
    if let primitive = solid as? any Primitive { return primitive.render() }
    let body = Preview.$isDrawing.withValue(false) { solid.body as any Solid }
    if solid is any Assembly { return render(Parts([body])) }
    var r = render(body)
    if !r.solids.isEmpty { r.owner = typeName(of: solid) }
    return r.painted(by: solid).made(by: solid)
}

// what a `build` was asked for
enum Building {
    @TaskLocal static var isDraft = false
    @TaskLocal static var only: Set<String>?
}

// the struct's name, `Tray` for a `Tray<Cube>` too
func typeName(of solid: any Solid) -> String {
    String(describing: type(of: solid)).split(separator: "<").first.map(String.init) ?? "part"
}

// MARK: - Result builder

/// Several solids written one after the other are joined into one, like OpenSCAD and Cadova do.
/// `if`, `if let`, `switch` and `for` work as in SwiftUI.
@resultBuilder
public enum SolidBuilder {
    public static func buildExpression(_ solid: some Solid, file: String = #fileID, line: Int = #line, column: Int = #column) -> [any Solid] {
        [Tracing.located(solid, file, line, column)]
    }
    public static func buildBlock(_ parts: [any Solid]...) -> [any Solid] { parts.flatMap { $0 } }
    public static func buildOptional(_ part: [any Solid]?) -> [any Solid] { part ?? [] }
    public static func buildEither(first: [any Solid]) -> [any Solid] { first }
    public static func buildEither(second: [any Solid]) -> [any Solid] { second }
    public static func buildArray(_ parts: [[any Solid]]) -> [any Solid] { parts.flatMap { $0 } }
    public static func buildLimitedAvailability(_ part: [any Solid]) -> [any Solid] { part }
    public static func buildFinalResult(_ parts: [any Solid]) -> Group { Group(parts) }
}

/// Solids side by side, joined into one. A `Stack` places them, a `Group` leaves them where they are.
public struct Group: Solid, Primitive {
    public typealias Body = Never
    let children: [any Solid]

    /// Joins the solids written in the closure.
    public init(@SolidBuilder _ content: () -> Group) { children = content().children }
    init(_ children: [any Solid]) { self.children = children }

    func render() -> Rendered {
        children.reduce(into: Rendered()) { $0.merge(LetCAD.render($1)) }
    }

    func sketch() -> Sketched {
        children.reduce(into: Sketched()) { $0.merge(sketched($1)) }
    }
}

// MARK: - Escape hatches, both ways

// A raw OCCTSwift shape can go anywhere a solid can, for what the DSL doesn't have yet:
//
//     Box(20).subtracting { Shape.cylinder(radius: 3, height: 30) }
extension Shape: Solid, Primitive {
    public typealias Body = Never
    func render() -> Rendered { Rendered(solids: [self]) }

    // the preview can't read a raw shape, the viewer shows its mesh from the last build
    func sketch() -> Sketched {
        guard let b = tightBounds else { return Sketched(issues: ["A raw shape has no size, the preview leaves it out"]) }
        return Sketched(solids: [.opaque(Extent(b))], issues: ["A raw OCCTSwift shape is shown from the last build"])
    }
}

// What OCCTSwift answers when it can't make a shape: nothing, with a warning
extension Optional: Solid where Wrapped: Solid {
    public typealias Body = Never
}

extension Optional: Primitive where Wrapped: Solid {
    func render() -> Rendered {
        if let solid = self { return LetCAD.render(solid) }
        return Rendered(issues: ["A raw shape was nil, OpenCascade could not make it"])
    }

    func sketch() -> Sketched {
        if let solid = self { return sketched(solid) }
        return Sketched()
    }
}

extension Solid {
    /// Everything this solid makes, as plain OCCTSwift shapes: the parts by name, and what went wrong.
    /// A draft leaves out threads, the slowest step, for a quick look. `only` leaves out the solids of an assembly that
    /// make none of the parts named.
    public func build(draft: Bool = false, only: Set<String>? = nil) -> Built {
        let r = Building.$isDraft.withValue(draft) { Building.$only.withValue(only) { LetCAD.render(self) } }
        var built = Built(parts: r.parts, issues: r.issues)
        if !r.solids.isEmpty {
            let (body, issues) = fuse(r.solids)
            built.issues += issues
            if let body { built.parts.insert(Part(name: "body", shape: body, color: r.paint?.rgb, owner: r.owner), at: 0) }
        }
        return built
    }

    /// All of it as one OCCTSwift shape, named parts and ghosts included, nil when there is nothing.
    public var shape: Shape? {
        let r = LetCAD.render(self)
        return fuse(r.solids + r.parts.map(\.shape)).shape
    }
}

/// A named piece of the result.
public struct Part {
    public var name: String
    public var shape: Shape
    /// Shown, but not made: a battery, a board, a screw.
    public var ghost = false
    /// 0xRRGGBB.
    public var color: Int?
    /// The struct it is made by, nil for a bare shape.
    public var owner: String?
    var isNamedByType = false  // not by `.part`, see Parts
    var isApart = false  // in `Parts`, so what holds it doesn't paint it
    var origins: [Trace] = []  // see Tracing

    public init(name: String, shape: Shape, ghost: Bool = false, color: Int? = nil, owner: String? = nil) {
        (self.name, self.shape, self.ghost, self.color, self.owner) = (name, shape, ghost, color, owner)
    }
}

/// What `build()` makes: the parts by name, and what went wrong.
public struct Built {
    /// Every part, ghosts included.
    public var parts: [Part]
    /// What could not be done, the model was made without it.
    public var issues: [String]

    /// The parts that are made, and the ghosts, in the shape letCAD Studio's Assembly takes.
    public var printed: [(name: String, shape: Shape)] { parts.filter { !$0.ghost }.map { ($0.name, $0.shape) } }
    public var ghosts: [(name: String, shape: Shape)] { parts.filter(\.ghost).map { ($0.name, $0.shape) } }

    /// The shape of the part with this name.
    public subscript(_ name: String) -> Shape? { parts.first { $0.name == name }?.shape }
}

// MARK: - What flows between solids

// Geometry is never an error: a step that fails is left out, and says so in `issues`
struct Rendered {
    var solids: [Shape] = []  // not joined yet, joining is slow and often not needed
    var parts: [Part] = []  // named, kept apart from the solids
    var issues: [String] = []
    var wall: Double? = nil  // set by `hollow`, so a cut on a face knows how deep the wall is
    var before: Shape? = nil  // the solid before the last boolean, so `Edges.new` can tell which edges it made
    var tags: [Tag] = []  // solids marked with `tagged`, where they are now, for `Edges.of`
    var paint: Paint? = nil  // the colour of the solids, for the part they become; nil while there are none
    var owner: String? = nil  // the struct the solids are made by, which names the part they become
    var probes: [Probe] = []  // where the solid a click in the viewer asked about went, see Picking
    var origins: [Trace] = []  // which line made what, only while the viewer asks, see Tracing

    var isEmpty: Bool { solids.isEmpty && parts.isEmpty }

    mutating func merge(_ other: Rendered) {
        // the edges a boolean made are only known while its result is alone
        before = isEmpty ? other.before : other.isEmpty ? before : nil
        solids += other.solids
        parts += other.parts
        issues += other.issues
        wall = wall ?? other.wall
        paint = paint ?? other.paint  // the first, when solids of several colours are joined
        owner = owner ?? other.owner
        tags += other.tags
        probes += other.probes
        origins += other.origins
    }

    // the solids joined into one, for an operation that needs a single shape
    mutating func fused() -> Shape? {
        let (shape, issues) = fuse(solids)
        self.issues += issues
        solids = shape.map { [$0] } ?? []
        return shape
    }

    // every shape moved the same way, the named parts too
    func map(_ step: String, _ change: (Shape) -> Shape?) -> Rendered {
        var out = self
        var failed = false
        out.solids = solids.map { shape in
            if let moved = change(shape) { return moved }
            failed = true
            return shape
        }
        out.parts = parts.map { part in
            var p = part
            if let moved = change(part.shape) { p.shape = moved } else { failed = true }
            p.origins = part.origins.map { $0.moved(change) }
            return p
        }
        out.before = before.flatMap(change)
        out.tags = tags.map { Tag(name: $0.name, shape: change($0.shape) ?? $0.shape) }
        out.probes = probes.map { $0.moved(change) }
        out.origins = origins.map { $0.moved(change) }
        if failed { out.issues.append("\(step) failed, a shape was left where it was") }
        return out
    }

    // the box around everything, named parts included
    var bounds: Extent? {
        (solids + parts.map(\.shape)).compactMap(\.tightBounds).map(Extent.init).reduce(nil) { $0?.union($1) ?? $1 }
    }
}

func fuse(_ shapes: [Shape]) -> (shape: Shape?, issues: [String]) {
    guard var result = shapes.first else { return (nil, []) }
    for next in shapes.dropFirst() {
        guard let joined = result + next else {
            // kept together without joining, so nothing is lost; the viewer's check shows it is not one solid
            return (Shape.compound(shapes), ["Joining \(shapes.count) shapes failed, they are kept side by side"])
        }
        result = joined
    }
    return (result, [])
}

extension Shape {
    // `bounds` can be loose around curved faces, which would leave gaps in a Stack. Both measure the triangles once the
    // shape has some, after a wall check or an STL export, and add how far those may be off, so a copy without them is measured
    var tightBounds: (min: SIMD3<Double>, max: SIMD3<Double>)? {
        let exact = copy(copyGeometry: false, copyMesh: false) ?? self
        return exact.boundingBoxOptimal() ?? exact.bounds
    }
}

struct Extent {
    var min, max: SIMD3<Double>
    init(min: SIMD3<Double>, max: SIMD3<Double>) { (self.min, self.max) = (min, max) }
    init(_ b: (min: SIMD3<Double>, max: SIMD3<Double>)) { (min, max) = (b.min, b.max) }
    var center: SIMD3<Double> { (min + max) / 2 }
    var size: SIMD3<Double> { max - min }
    func union(_ o: Extent) -> Extent { Extent(min: pointwiseMin(min, o.min), max: pointwiseMax(max, o.max)) }
}
