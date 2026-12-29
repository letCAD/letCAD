import Foundation
import OCCTSwift

// MARK: - Hollow

extension Solid {
    /// OpenCascade's shelling: the outside stays, the inside is taken away leaving walls this thick.
    /// The open sides lose their face, like the top of a cup.
    ///
    /// ```swift
    /// Box(60, 40, 25).fillet(3, edges: .vertical).hollow(wall: 2, open: .top)
    /// ```
    public func hollow(wall: Double, open side: Side, file: String = #fileID, line: Int = #line, column: Int = #column) -> Modified {
        hollow(wall: wall, open: [side], file: file, line: line, column: column)
    }

    /// Hollows the solid, leaving walls this thick. Without open sides, the room inside is closed.
    public func hollow(wall: Double, open sides: [Side] = [], file: String = #fileID, line: Int = #line, column: Int = #column) -> Modified {
        Modified(self, { input in
            var r = input
            guard let shape = r.fused(), let b = shape.tightBounds.map(Extent.init) else { return r }
            let failed = "Hollowing with a \(wall) mm wall failed, the solid is shown full. Edges rounded or chamfered by no more than the wall can cause it: hollow first, then round"
            if sides.isEmpty {
                // closed all round: the inside is the solid made smaller by the wall
                guard let inside = shape.inset(by: wall), let done = shape - inside, isHollowed(done, from: shape) else {
                    r.issues.append(failed)
                    return r
                }
                r.solids = [done]
            } else {
                let faces = shape.faces().filter { face in sides.contains { lies(face, on: $0, of: b) } }
                guard !faces.isEmpty else {
                    r.issues.append("Hollowing: no flat face on the \(sides.map { "\($0)" }.joined(separator: ", ")) side to leave open")
                    return r
                }
                guard let done = shape.shelled(thickness: -wall, openFaces: faces), isHollowed(done, from: shape) else {
                    r.issues.append(failed)
                    return r
                }
                r.solids = [done]
            }
            r.wall = wall
            return r
        }, preview: { input in
            var r = input
            guard let node = r.fused() else { return r }
            if !node.isBlock { r.unsure = true; r.issues.append("Hollowing is approximate in the instant preview") }
            r.solids = [.shell(wall: wall, open: sides, node)]
            r.wall = wall
            return r
        }, slow: true, at: CodeLine(file: file, line: line, column: column))
    }
}

// a sound solid with something taken out of it: OpenCascade can also answer with an empty shape, or a full one
private func isHollowed(_ done: Shape, from full: Shape) -> Bool {
    guard done.isValid, done.solidCount > 0, let volume = done.volume, let before = full.volume else { return false }
    return volume > 0 && volume < before * (1 - 1e-6)
}

extension Shape {
    // The solid with every face moved in by `wall`, nil when nothing is left inside. `offset(by:)` alone moves the faces
    // without joining them again, so a box's inside comes out as large as the box
    fileprivate func inset(by wall: Double) -> Shape? {
        guard wall > 0, let volume else { return nil }
        let outside = Shape.compound(subShapes(ofType: .shell))
        for join in [Shape.OffsetJoinType.intersection, .arc] {
            guard var inside = offset(by: -wall, joinType: join) else { continue }
            if inside.solidCount == 0 {  // some come back as a closed surface only
                guard let filled = Shape.solidFromShells(inside.subShapes(ofType: .shell)) else { continue }
                inside = filled
            }
            // a wall thicker than the solid has room for turns the inside inside out: its surface is then nearer than the wall
            guard inside.isValid, let left = inside.volume, left > 0, left < volume,
                  let gap = outside.flatMap({ Shape.compound(inside.subShapes(ofType: .shell))?.minDistance(to: $0) }),
                  gap > wall - 1e-3 else { continue }
            return inside
        }
        return nil
    }
}

// a flat face of the shape facing that way, in that side of its bounding box
func lies(_ face: Face, on side: Side, of b: Extent) -> Bool {
    guard let n = face.normal, let fb = face.bounds else { return false }
    let i = side.axis.index
    let plane = side.sign > 0 ? b.max[i] : b.min[i]
    let t = Edges.tolerance
    return abs((n * side.normal).sum() - 1) < 1e-3 && abs(fb.min[i] - plane) < t && abs(fb.max[i] - plane) < t
}

// MARK: - Cutting through a side

/// How deep a cut on a side goes.
public enum Depth: Sendable, ExpressibleByFloatLiteral, ExpressibleByIntegerLiteral {
    /// Through the wall a `hollow` made, or through everything when there isn't one.
    case wall
    /// Through the whole solid.
    case all
    case mm(Double)

    public init(floatLiteral value: Double) { self = .mm(value) }
    public init(integerLiteral value: Int) { self = .mm(Double(value)) }
}

/// Where the profiles' x and y are measured from, on the side they're cut through.
public enum Origin: Sendable {
    case center, bottom, top, left, right
}

extension Solid {
    /// Cuts the profiles through a side, drawn as you look at that side from outside: x to the right, y up.
    /// On the top, y is towards the back; on the bottom, towards the front.
    ///
    /// ```swift
    /// .cut(on: .front, from: .bottom) {
    ///     Slot(9, 3.5).at(y: 6)  // a USB-C port, 6 mm up from the bottom of the front, centred across it
    /// }
    /// ```
    ///
    /// `start` leaves that much of the side whole and begins below it, for a pocket that is closed on the outside.
    /// `depth` is measured from there:
    ///
    /// ```swift
    /// .cut(on: .back, from: .bottom, start: 3, depth: 4) {
    ///     Rectangle(8.2, 13).at(y: 6.5)  // a nut slides in from below, behind 3 mm of plastic
    /// }
    /// ```
    ///
    /// The side is the solid's bounding box side, so it stays right when sizes change.
    public func cut(on side: Side, from origin: Origin = .center, start: Double = 0, depth: Depth = .wall,
                    file: String = #fileID, line: Int = #line, column: Int = #column,
                    @ProfileBuilder _ profiles: () -> [any Profile]) -> Modified {
        let drawn = profiles(), start = max(start, 0), step = "Cutting through the \(side)"
        // how far into the solid it ends: exactly the depth asked for, or a little past the far side so the cut is clean
        func end(_ b: Extent, _ wall: Double?) -> Double {
            switch depth {
            case .mm(let d): start + d
            case .all: b.size[side.axis.index] + SideFrame.margin
            case .wall: wall.map { $0 + 1 } ?? b.size[side.axis.index] + SideFrame.margin
            }
        }
        // a tool goes from its depth to the margin above 0: from the surface that margin is outside, further in it moves down
        // to `start` exactly
        func tool(to end: Double) -> (depth: Double, down: Double) {
            start > 0 ? (end - start - SideFrame.margin, start + SideFrame.margin) : (end, 0)
        }
        func isPast(_ end: Double) -> Bool { start > 0 && end <= start }
        let past = "\(step) starts \(start) mm in, where there is nothing left to cut"
        return Modified(self, { input in
            guard let b = input.bounds else { return input }
            let frame = SideFrame(side, b, origin), end = end(b, input.wall), (reach, down) = tool(to: end), surface = down - start
            var r = input
            guard !isPast(end) else {
                r.issues.append(past)
                return r
            }
            var tools = Rendered()
            for profile in drawn {
                tools.issues += profile.notes
                guard let made = profile.solidCutter(depth: reach, surface: surface), let local = down > 0 ? made.translated(by: SIMD3(0, 0, -down)) : made else {
                    tools.issues.append("\(profile) could not be made")
                    continue
                }
                guard let placed = frame.place(local) else {
                    tools.issues.append("Placing \(profile) on the \(side) failed")
                    continue
                }
                tools.solids.append(placed)
                r.origins += Tracing.origins(of: profile, depth: reach, surface: surface) { frame.place(down > 0 ? $0.translated(by: SIMD3(0, 0, -down)) ?? $0 : $0) }
            }
            r.issues += tools.issues
            tools.issues = []
            guard !tools.solids.isEmpty else { return r }
            return boolean(r, Group([tools.fused()]), step, mustShrink: true) { $0 - $1 }
        }, preview: { input in
            var r = input
            guard let b = input.bounds else { return input }
            let end = end(b, input.wall), (reach, down) = tool(to: end)
            guard !isPast(end) else {
                r.issues.append(past)
                return r
            }
            let frame = SideFrame(side, b, origin), place = frame.rigid.after(.translation(SIMD3(0, 0, -down)))
            let tools = (drawn + drawn.flatMap { frame.openings($0, b) }).compactMap { $0.sketchCutter(depth: reach, surface: down - start) }.map { $0.placed(place) }
            guard !tools.isEmpty, let base = r.fused() else { return r }
            r.solids = [.subtract(base, Sketched.union(tools)!)]
            return r
        }, at: CodeLine(file: file, line: line, column: column))
    }
}

// A side seen from outside: u to the right, v up, n out of the solid
struct SideFrame {
    static let margin = 0.5  // the tools start this far outside, so they cut cleanly through the face

    let side: Side
    let point: SIMD3<Double>  // where u = v = 0, on the face

    init(_ side: Side, _ b: Extent, _ origin: Origin) {
        self.side = side
        let i = side.axis.index
        var p = b.center
        p[i] = side.sign > 0 ? b.max[i] : b.min[i]
        let (u, v) = SideFrame.axes(side)
        let half = b.size / 2
        let (hu, hv) = ((u * u * half).sum(), (v * v * half).sum())  // half the side's width and height
        switch origin {
        case .center: break
        case .bottom: p -= v * hv
        case .top: p += v * hv
        case .left: p -= u * hu
        case .right: p += u * hu
        }
        point = p
    }

    // right and up, looking at the side from outside
    static func axes(_ side: Side) -> (u: SIMD3<Double>, v: SIMD3<Double>) {
        switch side {
        case .top: (SIMD3(1, 0, 0), SIMD3(0, 1, 0))
        case .bottom: (SIMD3(1, 0, 0), SIMD3(0, -1, 0))
        case .front: (SIMD3(1, 0, 0), SIMD3(0, 0, 1))
        case .back: (SIMD3(-1, 0, 0), SIMD3(0, 0, 1))
        case .right: (SIMD3(0, 1, 0), SIMD3(0, 0, 1))
        case .left: (SIMD3(0, -1, 0), SIMD3(0, 0, 1))
        }
    }

    // For the preview, which draws a skin over a cut that ends exactly where the solid does: a strip along each straight edge of
    // the profile that lies on the edge of the side, a little into the profile and out of the solid
    func openings(_ profile: any Profile, _ b: Extent) -> [any Profile] {
        guard let around = profile.sketchTool(depth: 1)?.bounds(.identity) else { return [] }
        let (u, v) = SideFrame.axes(side), low = b.min - point, high = b.max - point
        func near(_ a: Double, _ b: Double) -> Bool { abs(a - b) < 1e-6 }
        var strips: [any Profile] = []
        for (i, axis) in [u, v].enumerated() {
            let ends = [(low * axis).sum(), (high * axis).sum()]
            for (edge, out) in [(ends.min()!, -1.0), (ends.max()!, 1.0)] where near(out < 0 ? around.min[i] : around.max[i], edge) {
                let wide = SideFrame.margin + min(SideFrame.margin, around.size[i]) / 2, middle = edge + out * (SideFrame.margin - wide / 2)
                for c in profile.contours {
                    for j in c.outer.indices where !c.curved[0].contains(j) {
                        let p = c.outer[j], q = c.outer[(j + 1) % c.outer.count], long = abs(p[1 - i] - q[1 - i]), at = (p[1 - i] + q[1 - i]) / 2
                        guard near(p[i], edge), near(q[i], edge), long > 1e-6 else { continue }
                        strips.append(i == 0 ? Rectangle(wide, long).at(x: middle, y: at) : Rectangle(long, wide).at(x: at, y: middle))
                    }
                }
            }
        }
        return strips
    }

    // a tool made with x right, y up and z out of the solid, moved onto this side
    func place(_ tool: Shape) -> Shape? {
        let quarter = Double.pi / 2
        var s: Shape? = tool
        switch side {
        case .top: break
        case .bottom: s = s?.rotated(axis: SIMD3(1, 0, 0), angle: .pi)
        case .front: s = s?.rotated(axis: SIMD3(1, 0, 0), angle: quarter)
        case .back: s = s?.rotated(axis: SIMD3(1, 0, 0), angle: quarter)?.rotated(axis: SIMD3(0, 0, 1), angle: .pi)
        case .right: s = s?.rotated(axis: SIMD3(1, 0, 0), angle: quarter)?.rotated(axis: SIMD3(0, 0, 1), angle: quarter)
        case .left: s = s?.rotated(axis: SIMD3(1, 0, 0), angle: quarter)?.rotated(axis: SIMD3(0, 0, 1), angle: -quarter)
        }
        return s?.translated(by: point)
    }

    // the same move, for the preview
    var rigid: Rigid {
        let quarter = Double.pi / 2
        let x = SIMD3<Double>(1, 0, 0), z = SIMD3<Double>(0, 0, 1)
        let turn: Rigid = switch side {
        case .top: .identity
        case .bottom: .rotation(x, .pi)
        case .front: .rotation(x, quarter)
        case .back: Rigid.rotation(z, .pi).after(.rotation(x, quarter))
        case .right: Rigid.rotation(z, quarter).after(.rotation(x, quarter))
        case .left: Rigid.rotation(z, -quarter).after(.rotation(x, quarter))
        }
        return Rigid.translation(point).after(turn)
    }
}

// MARK: - Profiles

/// A flat outline cut through a side.
public protocol Profile: CustomStringConvertible {}

protocol ProfilePrimitive {
    // made around the origin, x right, y up, from z = -depth to a little above 0
    func tool(depth: Double) -> Shape?
    func preview(depth: Double) -> SketchNode?  // the same, for the instant preview
    // what a cut takes away, when that isn't the same all the way down. `surface` is the height the cut begins at
    func cutter(depth: Double, surface: Double) -> Shape?
    func cutterPreview(depth: Double, surface: Double) -> SketchNode?
    func flatten() -> Flat  // the same drawn flat on z = 0, see Flat
    func contour() -> [Contour]  // and as straight lines, for the preview of what is made from it
    var issues: [String] { get }  // what its drawing left out
}

extension ProfilePrimitive {
    func cutter(depth: Double, surface: Double) -> Shape? { tool(depth: depth) }
    func cutterPreview(depth: Double, surface: Double) -> SketchNode? { preview(depth: depth) }
    var issues: [String] { [] }
}

extension Profile {
    func solid(depth: Double) -> Shape? {
        (self as? any ProfilePrimitive)?.tool(depth: depth)
    }

    func sketchTool(depth: Double) -> SketchNode? {
        (self as? any ProfilePrimitive)?.preview(depth: depth)
    }

    func solidCutter(depth: Double, surface: Double = 0) -> Shape? {
        (self as? any ProfilePrimitive)?.cutter(depth: depth, surface: surface)
    }

    func sketchCutter(depth: Double, surface: Double = 0) -> SketchNode? {
        (self as? any ProfilePrimitive)?.cutterPreview(depth: depth, surface: surface)
    }
}

// upright blocks stand on z = 0, a tool goes from -depth to the margin above
private func upright(_ node: SketchNode, depth: Double) -> SketchNode { node.placed(.translation(SIMD3(0, 0, -depth))) }

/// Collects the profiles written in a closure.
@resultBuilder
public enum ProfileBuilder {
    public static func buildExpression(_ profile: some Profile, file: String = #fileID, line: Int = #line, column: Int = #column) -> [any Profile] {
        [Tracing.located(profile, file, line, column)]
    }
    public static func buildBlock(_ parts: [any Profile]...) -> [any Profile] { parts.flatMap { $0 } }
    public static func buildOptional(_ part: [any Profile]?) -> [any Profile] { part ?? [] }
    public static func buildEither(first: [any Profile]) -> [any Profile] { first }
    public static func buildEither(second: [any Profile]) -> [any Profile] { second }
    public static func buildArray(_ parts: [[any Profile]]) -> [any Profile] { parts.flatMap { $0 } }
}

/// A rectangle centred on the origin: `Rectangle(30, 20)`.
public struct Rectangle: Profile, ProfilePrimitive {
    public var width, height: Double
    /// `width` across and `height` up.
    public init(_ width: Double, _ height: Double) { (self.width, self.height) = (width, height) }
    public var description: String { "Rectangle \(width) x \(height)" }

    func tool(depth: Double) -> Shape? {
        Shape.box(origin: SIMD3(-width / 2, -height / 2, -depth), width: width, height: height, depth: depth + SideFrame.margin)
    }

    func preview(depth: Double) -> SketchNode? {
        guard width > 0, height > 0 else { return nil }
        return upright(.box(SIMD3(width, height, depth + SideFrame.margin), .none), depth: depth)
    }

    private var outline: Outline? {
        let (x, y) = (width / 2, height / 2)
        return x > 0 && y > 0 ? Outline([SIMD2(-x, -y), SIMD2(x, -y), SIMD2(x, y), SIMD2(-x, y)]) : nil
    }
    func flatten() -> Flat { outline?.flatten() ?? Flat() }
    func contour() -> [Contour] { outline?.contour() ?? [] }
}

/// A circle centred on the origin: `Circle(d: 6)`, or `Circle(r: 3)`.
public struct Circle: Profile, ProfilePrimitive {
    public var diameter: Double
    /// A circle by its diameter.
    public init(d diameter: Double) { self.diameter = diameter }
    /// A circle by its radius.
    public init(r radius: Double) { diameter = radius * 2 }
    public var description: String { "Circle ⌀\(diameter)" }

    func tool(depth: Double) -> Shape? {
        Shape.cylinder(at: SIMD2(0, 0), bottomZ: -depth, radius: diameter / 2, height: depth + SideFrame.margin)
    }

    func preview(depth: Double) -> SketchNode? {
        guard diameter > 0 else { return nil }
        return upright(.cylinder(radius: diameter / 2, height: depth + SideFrame.margin, .none), depth: depth)
    }

    func flatten() -> Flat { Flat(faces: [Wire.circle(radius: diameter / 2).flatMap { Shape.face(from: $0) }].compactMap { $0 }) }
    func contour() -> [Contour] { diameter > 0 ? outline.contour() : [] }

    // from the right, counterclockwise, in two halves
    var outline: Outline {
        let r = diameter / 2
        return Outline(from: [r, 0], .arc(through: [0, r], to: [-r, 0]), .arc(through: [0, -r], to: [r, 0]))
    }
}

/// A round hole that opens in a 90° cone, so a countersunk screw's head ends flush with the surface. It goes in a cut, on any
/// side, and the cone is always at the surface:
///
/// ```swift
/// Box(40, 20, 6).cut(on: .bottom) { Countersink(d: 3.4, head: 7.12).at(x: 12) }
/// ```
///
/// With `import Parts`, `Countersink(.m3)` has the sizes of the screw.
///
/// The cone is cut whole, even when the cut's `depth` is less than the cone's. Anywhere but in a cut, as in `extruded(h:)` or
/// when it is subtracted from a sketch, it is flat like the other profiles: a circle as wide as the hole.
public struct Countersink: Profile, ProfilePrimitive {
    public var diameter, head: Double
    /// `d` is the hole's diameter, and `head` the cone's at the surface.
    public init(d diameter: Double, head: Double) { (self.diameter, self.head) = (diameter, head) }
    public var description: String { hole.description }

    private var hole: HoleProfile { HoleProfile(d: diameter, opening: .cone(diameter: head)) }

    var issues: [String] { hole.issues }
    func tool(depth: Double) -> Shape? { hole.tool(depth: depth) }
    func preview(depth: Double) -> SketchNode? { hole.preview(depth: depth) }
    func cutter(depth: Double, surface: Double) -> Shape? { hole.cutter(depth: depth, surface: surface) }
    func cutterPreview(depth: Double, surface: Double) -> SketchNode? { hole.cutterPreview(depth: depth, surface: surface) }
    func flatten() -> Flat { hole.flatten() }
    func contour() -> [Contour] { hole.contour() }
}

/// A rectangle with round ends, `length` across and `width` up; turn it with `.rotated(90)`.
public struct Slot: Profile, ProfilePrimitive {
    public var length, width: Double
    /// `length` across, round ends included, and `width` up.
    public init(_ length: Double, _ width: Double) { (self.length, self.width) = (length, width) }
    public var description: String { "Slot \(length) x \(width)" }

    func tool(depth: Double) -> Shape? {
        let r = width / 2
        let straight = length - width
        let end = { (x: Double) in Shape.cylinder(at: SIMD2(x, 0), bottomZ: -depth, radius: r, height: depth + SideFrame.margin) }
        guard straight > 1e-6 else { return end(0) }
        guard let middle = Rectangle(straight, width).tool(depth: depth), let a = end(-straight / 2), let b = end(straight / 2),
              let joined = middle + a else { return nil }
        return joined + b
    }

    func preview(depth: Double) -> SketchNode? {
        guard width > 0, length > 0 else { return nil }
        return upright(.slot(length: max(length, width), width: width, height: depth + SideFrame.margin), depth: depth)
    }

    // a circle when it is no longer than wide
    private var outline: Outline? {
        guard width > 0, length > 0 else { return nil }
        let r = width / 2, x = (length - width) / 2
        guard x > 1e-6 else { return Circle(d: width).outline }
        return Outline(from: [-x, -r], .line(to: [x, -r]), .arc(through: [x + r, 0], to: [x, r]), .line(to: [-x, r]), .arc(through: [-x - r, 0], to: [-x, -r]))
    }
    func flatten() -> Flat { outline?.flatten() ?? Flat() }
    func contour() -> [Contour] { outline?.contour() ?? [] }
}

/// Round on top and straight down to its base, like a doorway: `width` across, with straight sides `h` high and a half circle on
/// them. `h` is also how high the middle of the round is, so an arch around a screw takes the screw's height:
///
/// ```swift
/// Arch(17, h: 8.5).extruded(h: 20)
/// .cut(on: .back, from: .bottom) { Arch(11, h: 8.5) }  // open at the bottom, round over the top
/// ```
///
/// Unlike the other profiles it stands on y = 0, centred across.
public struct Arch: Profile, ProfilePrimitive {
    public var width, height: Double
    /// `width` across, with straight sides `h` high. The round adds half the width on top.
    public init(_ width: Double, h height: Double) { (self.width, self.height) = (width, height) }
    public var description: String { "Arch \(width) x \(height)" }

    // from the left of the base, counterclockwise; half a circle when it has no straight sides
    private var outline: Outline? {
        guard width > 0, height >= 0 else { return nil }
        let r = width / 2
        let round = Outline.Segment.arc(through: [0, height + r], to: [-r, height])
        return height > 1e-6 ? Outline(from: [-r, 0], .line(to: [r, 0]), .line(to: [r, height]), round)
            : Outline(from: [-r, 0], .line(to: [r, 0]), .arc(through: [0, r], to: [-r, 0]))
    }

    func tool(depth: Double) -> Shape? { outline?.tool(depth: depth) }
    func preview(depth: Double) -> SketchNode? { outline?.preview(depth: depth) }
    func flatten() -> Flat { outline?.flatten() ?? Flat() }
    func contour() -> [Contour] { outline?.contour() ?? [] }
}

/// A profile moved and turned on its side.
public struct PlacedProfile: Profile, ProfilePrimitive {
    let profile: any Profile
    let x, y, degrees: Double
    public var description: String { profile.description }

    func tool(depth: Double) -> Shape? { profile.solid(depth: depth).flatMap(placed) }
    func preview(depth: Double) -> SketchNode? { profile.sketchTool(depth: depth).map(placed) }
    func cutter(depth: Double, surface: Double) -> Shape? { profile.solidCutter(depth: depth, surface: surface).flatMap(placed) }
    func cutterPreview(depth: Double, surface: Double) -> SketchNode? { profile.sketchCutter(depth: depth, surface: surface).map(placed) }

    func placed(_ shape: Shape) -> Shape? {
        let turned = degrees == 0 ? shape : shape.rotated(axis: SIMD3(0, 0, 1), angle: degrees * .pi / 180)
        return turned?.translated(by: SIMD3(x, y, 0))
    }

    private func placed(_ node: SketchNode) -> SketchNode {
        node.placed(Rigid.translation(SIMD3(x, y, 0)).after(.rotation(SIMD3(0, 0, 1), degrees * .pi / 180)))
    }

    var issues: [String] { profile.notes }

    func flatten() -> Flat {
        profile.flat.map(placed)
    }

    func contour() -> [Contour] {
        let (c, s) = (cos(degrees * .pi / 180), sin(degrees * .pi / 180))
        return profile.contours.map { $0.map { SIMD2($0.x * c - $0.y * s + x, $0.x * s + $0.y * c + y) } }
    }
}

extension Profile {
    /// Where its centre goes, or the middle of an `Arch`'s base, from the origin chosen in `cut(on:from:)`.
    public func at(x: Double = 0, y: Double = 0) -> PlacedProfile { PlacedProfile(profile: self, x: x, y: y, degrees: 0) }

    /// Turned counterclockwise as you look at the side.
    public func rotated(_ degrees: Double) -> PlacedProfile { PlacedProfile(profile: self, x: 0, y: 0, degrees: degrees) }
}

// MARK: - Draft

extension Solid {
    /// Tilts the upright sides inward going up, by `degrees`, so a moulded or cast part comes out of its mould.
    /// The sides keep their size at the bottom of the solid, or at the height `from`.
    ///
    /// ```swift
    /// Box(40, 30, 20).drafted(2)
    /// ```
    public func drafted(_ degrees: Double, from neutral: Double? = nil, file: String = #fileID, line: Int = #line, column: Int = #column) -> Modified {
        let name = "Draft of \(degrees)°"
        return Modified(self, { input in
            var r = input
            guard degrees != 0, let shape = r.fused(), let b = shape.tightBounds, let before = shape.volume else { return r }
            let sides = shape.faces().filter { $0.isVertical() }
            guard !sides.isEmpty else {
                r.issues.append("\(name): there are no upright sides")
                return r
            }
            let plane = (point: SIMD3(0, 0, neutral ?? b.min.z), normal: SIMD3<Double>(0, 0, 1))
            // OpenCascade's sign depends on which way each face points, so both are tried and the one that takes
            // away from above the neutral plane is kept
            let angle = abs(degrees) * .pi / 180
            let tries = [angle, -angle].compactMap { a -> (Shape, Double)? in
                guard let done = shape.drafted(faces: sides, direction: SIMD3(0, 0, 1), angle: a, neutralPlane: plane),
                      done.isValid, done.solidCount == shape.solidCount, let v = done.volume else { return nil }
                return (done, v)
            }
            let inward = degrees > 0
            guard let best = tries.min(by: { inward ? $0.1 < $1.1 : $0.1 > $1.1 }), inward ? best.1 < before : best.1 > before else {
                r.issues.append("\(name) failed, the sides are left upright")
                return r
            }
            r.solids = [best.0]
            return r
        }, preview: { input in
            var r = input
            r.issues.append("\(name) is shown upright in the instant preview")
            r.unsure = true
            return r
        }, slow: true, at: CodeLine(file: file, line: line, column: column))
    }
}
