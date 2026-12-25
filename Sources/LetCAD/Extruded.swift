import Foundation
import OCCTSwift

// MARK: - Standing a sketch up

/// A profile stood up on z = 0: `Extruded(Slot(37, 12), h: 3)`, `Extruded(.regular(6, acrossFlats: 5.5), h: 4)`.
/// `Slot(37, 12).extruded(h: 3)` is the same.
///
/// - `twist` turns it on the way up, in degrees over the whole height, counterclockwise seen from above and the other way when
/// it is negative. It turns around the sketch's origin, so a sketch off to the side makes a spiral.
/// - `scale` makes the top that many times the size of the bottom, towards the origin: 0.5 is half.
/// - `both` puts half of the height below z = 0; a twist or a scale still runs from the bottom to the top.
///
/// ```swift
/// Extruded(.regular(6, acrossFlats: 20), h: 40, twist: 90)
/// Rectangle(30, 20).fillet(3).extruded(h: 12, scale: 0.8)
/// ```
public struct Extruded: Solid, Primitive {
    public typealias Body = Never
    let profile: any Profile
    let height: Double
    let twist, scale: Double
    let both: Bool
    var at: CodeLine? = nil  // the call of `.extruded`, see Tracing

    /// A sketch made `h` thick, standing on z = 0.
    public init(_ profile: some Profile, h height: Double, twist: Double = 0, scale: Double = 1, both: Bool = false) {
        self.init(any: profile, height, twist, scale, both)
    }
    /// The same, so an outline can be written `.regular(6, acrossFlats: 5.5)`.
    public init(_ outline: Outline, h height: Double, twist: Double = 0, scale: Double = 1, both: Bool = false) {
        self.init(any: outline, height, twist, scale, both)
    }
    init(any profile: any Profile, _ height: Double, _ twist: Double, _ scale: Double, _ both: Bool) {
        (self.profile, self.height, self.twist, self.scale, self.both) = (profile, height, twist, scale, both)
    }

    private var isStraight: Bool { twist == 0 && scale == 1 }
    private var bottom: Double { both ? -height / 2 : 0 }
    // profiles are made as cutting tools, from -depth to a little above 0
    private var depth: Double { height - SideFrame.margin }

    private var what: String {
        "\(profile), \(height) high" + (twist == 0 ? "" : ", twisted \(twist)°") + (scale == 1 ? "" : ", \(scale) times the size at the top")
    }

    func render() -> Rendered {
        guard height > 0 else { return Rendered(issues: profile.notes + ["\(what) could not be made"]) }
        guard scale > 0 else { return Rendered(issues: profile.notes + ["\(what) could not be made: the scale must be more than 0"]) }
        let shape = isStraight ? profile.solid(depth: depth)?.translated(by: SIMD3(0, 0, depth)) : turned()
        var r = made(what, both ? shape?.translated(by: SIMD3(0, 0, bottom)) : shape)
        r.issues = profile.notes + r.issues
        if isStraight { r.origins = Tracing.origins(of: profile, depth: depth) { $0.translated(by: SIMD3(0, 0, depth + bottom)) } + Tracing.ends(of: profile, at, [bottom, bottom + height]) }
        return r
    }

    private func turned() -> Shape? {
        let blocks = profile.flat.faces.map { twisted($0, height: height, degrees: twist, scale: scale) }
        guard !blocks.isEmpty, !blocks.contains(where: { $0 == nil }) else { return nil }
        return fuse(blocks.compactMap { $0 }).shape
    }

    func sketch() -> Sketched {
        let node: SketchNode? = if height <= 0 || scale <= 0 { nil } else if isStraight {
            profile.sketchTool(depth: depth)?.placed(.translation(SIMD3(0, 0, depth)))
        } else {
            Sketched.union(profile.contours.map { $0.upright(height: height, twist: twist, scale: scale) })
        }
        guard let node else { return Sketched(issues: profile.notes + ["\(what) could not be made"]) }
        return Sketched(solids: [both ? node.placed(.translation(SIMD3(0, 0, bottom))) : node], issues: profile.notes)
    }
}

// A flat face stood up while it turns and changes size. OpenCascade can answer with a solid that is wrong and call it valid, so
// each try is measured: a slice at any height is the face turned and scaled, which makes the volume known.
func twisted(_ face: Shape, height: Double, degrees: Double, scale: Double) -> Shape? {
    let flat = Flat(faces: [face])
    guard let island = flat.islands.first else { return nil }
    let expected = flat.area * height * (1 + scale + scale * scale) / 3

    func all(_ make: (Wire) -> Shape?) -> Shape? {
        guard var solid = make(island.outer)?.orientedForward() else { return nil }
        for hole in island.holes {
            guard let tool = make(hole)?.orientedForward(), let cut = solid - tool else { return nil }
            solid = cut
        }
        guard solid.isValid, solid.solidCount == 1, let volume = solid.volume, abs(volume / expected - 1) < 1e-3 else { return nil }
        return solid
    }

    if scale == 1 {
        // straight up, held to a helix that turns it. Drawn here, as OCCTSwift's own helix turns the same way whatever it is asked
        let count = max(Int(abs(degrees) / 7.5), 8)
        let turn = (0...count).map { i -> SIMD3<Double> in
            let t = Double(i) / Double(count), a = degrees * t * .pi / 180
            return SIMD3(cos(a), sin(a), height * t)
        }
        if let spine = Wire.line(from: .zero, to: SIMD3(0, 0, height)), let guide = Wire.interpolate(through: turn),
           let done = all({ Shape.pipeShell(spine: spine, profile: $0, mode: .auxiliary(spine: guide)) }) { return done }
    }
    // a skin through turned copies: further apart than this it cuts the corners
    for step in degrees == 0 ? [360.0] : [7.5, 3.75] {
        let count = degrees == 0 ? 1 : max(Int((abs(degrees) / step).rounded(.up)), 4)
        let skin = { (wire: Wire) -> Shape? in
            guard let section = Shape.fromWire(wire) else { return nil }
            let builder = ThruSectionsBuilder(isSolid: true, isRuled: degrees == 0, precision: 1e-5)
            builder.checkCompatibility(false)
            for i in 0...count {
                let t = Double(i) / Double(count)
                guard let placed = section.scaled(by: 1 + (scale - 1) * t)?.rotated(axis: SIMD3(0, 0, 1), angle: degrees * t * .pi / 180)?
                    .translated(by: SIMD3(0, 0, height * t)) else { return nil }
                builder.addWire(placed)
            }
            return builder.build() ? builder.shape : nil
        }
        if let done = all(skin) { return done }
    }
    return nil
}

/// What `extruded(upTo:)` makes.
public struct ExtrudedUpTo: Solid, Primitive {
    public typealias Body = Never
    let profile: any Profile
    let target: any Solid

    private var what: String { "\(profile) up to a solid" }

    func render() -> Rendered {
        var r = Rendered(issues: profile.notes)
        var other = LetCAD.render(target)
        r.issues += other.issues
        other.solids += other.parts.map(\.shape)
        other.parts = []
        guard let solid = other.fused(), let b = solid.tightBounds, b.max.z > 0 else {
            r.issues.append("\(what) could not be made: there is nothing above the sketch")
            return r
        }
        // past the solid, cut by it; what still stands on the ground is the answer
        let top = b.max.z + 1
        guard let post = profile.flat.map({ $0.extruded(by: SIMD3(0, 0, top))?.orientedForward() }).shape, let cut = post - solid else {
            r.issues.append("\(what) could not be made")
            return r
        }
        let standing = cut.solids.filter { ($0.tightBounds?.min.z ?? 1) < 1e-6 }
        guard !standing.isEmpty, standing.allSatisfy({ ($0.tightBounds?.max.z ?? top) < top - 0.5 }) else {
            r.issues.append(standing.isEmpty ? "\(what) could not be made: the solid is already at the sketch"
                : "\(what) could not be made: the solid doesn't cover the whole sketch")
            return r
        }
        r.solids = standing
        _ = r.fused()
        return r
    }

    // up to one flat face when that is all there is above the sketch. Otherwise where it ends isn't known without building it
    func sketch() -> Sketched {
        if let post = straight() { return post }
        let made = render()
        guard let shape = made.solids.first, let b = shape.tightBounds else { return Sketched(issues: made.issues) }
        return Sketched(solids: [.opaque(Extent(b))], issues: made.issues + ["\(what) is shown from the last build"])
    }

    private func straight() -> Sketched? {
        var other = sketched(target)
        other.solids += other.parts.map(\.node)
        let points = profile.contours.flatMap(\.outer)
        guard !points.isEmpty, !other.unsure, let node = other.fused(), let plane = BlockTree(node)?.ceiling(over: points) else { return nil }
        // as high as it goes, less what is over the plane
        let heights = points.map { plane.height(over: $0) }
        guard let high = heights.max(), let low = heights.min(), var post = profile.sketchTool(depth: high - SideFrame.margin)?
            .placed(.translation(SIMD3(0, 0, high - SideFrame.margin))) else { return nil }
        if high - low > 1e-9, let b = post.bounds(.identity) {
            let far = 2 * length(b.size) + 2, middle = SIMD2(b.center.x, b.center.y)
            let over = Plane(at: SIMD3(middle.x, middle.y, plane.height(over: middle)), facing: -plane.normal)
            post = .subtract(post, SketchNode.box(SIMD3(far, far, far), .none).placed(over.rigid))
        }
        return Sketched(solids: [post], issues: profile.notes + other.issues)
    }
}

extension Profile {
    /// The same as `Extruded(self, h: …)`, for the end of a chain: `Rectangle(30, 20).fillet(3).extruded(h: 4)`.
    public func extruded(h height: Double, twist: Double = 0, scale: Double = 1, both: Bool = false,
                         file: String = #fileID, line: Int = #line, column: Int = #column) -> Extruded {
        var made = Extruded(any: self, height, twist, scale, both)
        made.at = CodeLine(file: file, line: line, column: column)
        return made
    }

    /// From z = 0 until it meets a solid above it, whatever that solid's shape there. The solid must cover the whole sketch, and
    /// isn't part of the result:
    ///
    /// ```swift
    /// Circle(d: 6).extruded(upTo: dome)  // a post under a dome
    /// ```
    public func extruded(upTo solid: some Solid) -> ExtrudedUpTo { ExtrudedUpTo(profile: self, target: solid) }
}
