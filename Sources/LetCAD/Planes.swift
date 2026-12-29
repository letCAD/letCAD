import Foundation
import OCCTSwift

// MARK: - Planes

/// Somewhere to draw: x to the right and y up as you look at the plane from the side it faces.
///
/// ```swift
/// Plane(at: [0, 0, 20], facing: [1, 0, 1])  // tilted 45°, looking up and to the right
/// ```
///
/// `up` says which way y goes. Without it, y goes as far up as the plane allows, and to the back on a level one, so a plane
/// facing the front is drawn on like `.cut(on: .front)`.
public struct Plane: Sendable {
    /// Where x = y = 0 is.
    public let origin: SIMD3<Double>
    /// Where x and y go, and which way the plane faces.
    public let right, up, normal: SIMD3<Double>

    /// A plane through `origin`, facing `normal`.
    public init(at origin: SIMD3<Double> = .zero, facing normal: SIMD3<Double>, up: SIMD3<Double>? = nil) {
        let n = length(normal) > 1e-9 ? normal / length(normal) : SIMD3(0, 0, 1)
        // what is left of a direction in the plane
        let along = { (v: SIMD3<Double>) -> SIMD3<Double>? in
            let flat = v - n * (v * n).sum()
            return length(flat) > 1e-6 * max(length(v), 1e-9) ? flat / length(flat) : nil
        }
        let v = up.flatMap(along) ?? (abs(n.z) > 1 - 1e-9 ? along(SIMD3(0, n.z, 0)) : along(SIMD3(0, 0, 1))) ?? SIMD3(0, 1, 0)
        (self.origin, self.normal, self.up) = (origin, n, v)
        right = SIMD3(v.y * n.z - v.z * n.y, v.z * n.x - v.x * n.z, v.x * n.y - v.y * n.x)
    }

    /// A plane through `origin`, facing the same way as a side.
    public init(at origin: SIMD3<Double> = .zero, facing side: Side) { self.init(at: origin, facing: side.normal) }

    // from the ground to here: x to the right, y up, z out of the plane
    var rigid: Rigid {
        Rigid(x: SIMD3(right.x, up.x, normal.x), y: SIMD3(right.y, up.y, normal.y), z: SIMD3(right.z, up.z, normal.z), t: origin)
    }
}

extension Rigid {
    // the way back; a turn's inverse is its transpose
    var inverse: Rigid {
        let back = Rigid(x: SIMD3(x.x, y.x, z.x), y: SIMD3(x.y, y.y, z.y), z: SIMD3(x.z, y.z, z.z))
        return Rigid(x: back.x, y: back.y, z: back.z, t: -back.turn(t))
    }
}

extension Shape {
    func moved(by m: Rigid) -> Shape? {
        Matrix12Grouped([m.x.x, m.x.y, m.x.z, m.y.x, m.y.y, m.y.z, m.z.x, m.z.y, m.z.z, m.t.x, m.t.y, m.t.z]).flatMap { transformed(matrix: $0) }
    }
}

extension Solid {
    /// Moved from the ground onto a plane: what stood on z = 0 now stands on it.
    ///
    /// ```swift
    /// Text("UP", size: 6).extruded(h: 1).placed(on: Plane(at: [0, -10, 5], facing: [0, -1, 1]))
    /// ```
    public func placed(on plane: Plane) -> Modified {
        Modified(self, { $0.map("Placing") { $0.moved(by: plane.rigid) } }, preview: { $0.placed(plane.rigid) })
    }
}

// MARK: - Faces by rule

/// Which flat face of a solid to draw on, by what it is rather than by number, so it stays right when the sizes change:
///
/// ```swift
/// .cut(onFace: .sloped, depth: 2) { Text("OPEN") }
/// .extrude(onFace: .facing([1, 0, 1]), h: 3) { Circle(d: 8) }
/// .cut(onFace: .of("boss").at(.top)) { Circle(d: 3) }
/// ```
///
/// The rule must take one face. When it takes several, the largest is drawn on, with a note.
public struct Faces: Sendable {
    /// What a rule sees of a flat face.
    public struct Face: Sendable {
        /// Out of the solid.
        public let normal: SIMD3<Double>
        /// The middle of the face, where x = y = 0 when you draw on it.
        public let center: SIMD3<Double>
        /// In mm².
        public let area: Double
        let onBox: Set<Side>  // the sides of the solid's bounding box it lies in
        let tags: Set<String>
    }

    let choose: @Sendable ([Face]) -> [Bool]
    let needs: FaceNeeds  // what the instant preview can leave out for this rule

    init(needs: FaceNeeds = FaceNeeds(), choosing choose: @escaping @Sendable ([Face]) -> [Bool]) { (self.choose, self.needs) = (choose, needs) }
    init(needs: FaceNeeds, _ test: @escaping @Sendable (Face) -> Bool) { self.init(needs: needs, choosing: { $0.map(test) }) }
    /// A rule of your own, asked about each flat face.
    public init(_ test: @escaping @Sendable (Face) -> Bool) { self.init(needs: FaceNeeds(), test) }

    // a rule that only asks which way the face looks
    private init(looking test: @escaping @Sendable (SIMD3<Double>) -> Bool) { self.init(needs: FaceNeeds(normal: test, box: false)) { test($0.normal) } }

    /// Facing exactly this way, wherever they are.
    public static func facing(_ direction: SIMD3<Double>) -> Faces {
        Faces(looking: { (($0 * direction).sum() / max(length(direction), 1e-9)) > 1 - 1e-6 })
    }
    /// Facing the same way as a side, wherever they are.
    public static func facing(_ side: Side) -> Faces { facing(side.normal) }

    /// Lying in that side of the solid's bounding box, as `cut(on:)` draws on.
    public static func on(_ side: Side) -> Faces { Faces(needs: FaceNeeds(normal: { ($0 * side.normal).sum() > 1 - 1e-3 })) { $0.onBox.contains(side) } }

    /// Neither upright nor level.
    public static let sloped = Faces(looking: { abs($0.z) > 1e-6 && abs($0.z) < 1 - 1e-6 })

    /// On the surface of a solid marked `.tagged(name)`.
    public static func of(_ tag: String) -> Faces { Faces(needs: FaceNeeds(box: false, tags: [tag])) { $0.tags.contains(tag) } }

    /// Both rules at once.
    public func and(_ other: Faces) -> Faces {
        Faces(needs: needs.and(other.needs), choosing: { faces in zip(choose(faces), other.choose(faces)).map { $0 && $1 } })
    }

    /// Of the faces this rule takes, those furthest that way.
    public func at(_ side: Side) -> Faces {
        Faces(needs: needs, choosing: { faces in
            let taken = choose(faces)
            let reach = faces.map { ($0.center * side.normal).sum() }
            guard let most = zip(reach, taken).filter(\.1).map(\.0).max() else { return taken }
            return zip(reach, taken).map { $1 && $0 > most - Edges.tolerance }
        })
    }

    // the flat faces of what has been made, and the plane to draw on for each. `outline` is the face itself
    static func seen(in shape: Shape, tags: [Tag]) -> [(face: Face, plane: Plane, outline: Shape)] {
        guard let b = shape.tightBounds.map(Extent.init) else { return [] }
        return shape.faces().compactMap { face in
            guard face.isPlanar, let n = face.normal, let outline = Shape.fromFace(face) else { return nil }
            // its middle: of the rectangle around it, as you look at it
            let level = Plane(facing: n)
            guard let around = outline.moved(by: level.rigid.inverse)?.tightBounds.map(Extent.init) else { return nil }
            let plane = Plane(at: level.rigid.apply(around.center), facing: n)
            let edges = outline.edges().map { $0.points(count: 7) }
            let marked = tags.filter { tag in
                edges.allSatisfy { p in p.count > 5 && [p[2], p[3], p[4]].allSatisfy { tag.shape.classify(point: $0, tolerance: Edges.tolerance * 10) == .onBoundary } }
            }
            let seen = Face(normal: n, center: plane.origin, area: face.area(),
                            onBox: Set(Side.allCases.filter { lies(face, on: $0, of: b) }), tags: Set(marked.map(\.name)))
            return (seen, plane, outline)
        }
    }

    // the one face the rule takes, or why there is none
    func pick(in shape: Shape, tags: [Tag], _ step: String) -> (plane: Plane, outline: Shape, issues: [String])? {
        let all = Faces.seen(in: shape, tags: tags)
        let taken = zip(all, choose(all.map(\.face))).filter(\.1).map(\.0)
        guard let largest = taken.max(by: { $0.face.area < $1.face.area }) else { return nil }
        return (largest.plane, largest.outline, taken.count > 1 ? ["\(step): \(taken.count) faces match, the largest is used"] : [])
    }
}

extension Solid {
    /// Cuts the profiles into one flat face, sloped or not, from its middle and straight into it. Like `cut(on:)`, through the
    /// wall of a hollow by default.
    public func cut(onFace rule: Faces, depth: Depth = .wall,
                    file: String = #fileID, line: Int = #line, column: Int = #column,
                    @ProfileBuilder _ profiles: () -> [any Profile]) -> Modified {
        let drawn = profiles(), step = "Cutting into a face"
        func reach(_ bounds: Extent?, _ wall: Double?) -> Double {
            let through = bounds.map { length($0.size) + SideFrame.margin } ?? 0
            return switch depth {
            case .mm(let d): d
            case .all: through
            case .wall: wall.map { $0 + 1 } ?? through
            }
        }
        return onFace(rule, step, CodeLine(file: file, line: line, column: column), { r, plane in
            let deep = reach(r.bounds, r.wall)
            let tool = Rendered.fusing(drawn, step) { $0.solidCutter(depth: deep)?.moved(by: plane.rigid) }
            r.issues += tool.issues
            for profile in drawn { r.origins += Tracing.origins(of: profile, depth: deep, surface: 0) { $0.moved(by: plane.rigid) } }
            if !tool.solids.isEmpty { r = boolean(r, Group(tool.solids), step, mustShrink: true) { $0 - $1 } }
        }, preview: { r, base, plane in
            var deep = reach(r.bounds, r.wall)
            // as deep as the solid is thick: a little further, or a skin without thickness would be drawn over the hole's end
            if case .mm = depth, let tree = BlockTree(base) {
                let points = drawn.flatMap(\.contours).flatMap { c in [c.outer.reduce(.zero, +) / Double(max(c.outer.count, 1))] + c.outer }
                let past = { (more: Double) in Plane(at: plane.origin - plane.normal * (deep + more), facing: plane.normal, up: plane.up) }
                if [0.01, SideFrame.margin].allSatisfy({ tree.isEmpty(on: past($0), at: points) }) { deep += SideFrame.margin }
            }
            let tool = Sketched.union(drawn.compactMap { $0.sketchCutter(depth: deep)?.placed(plane.rigid) })
            r.issues += drawn.flatMap(\.notes)
            if let tool { r.solids = [.subtract(base, tool)] }
        })
    }

    /// Raises the profiles from one flat face, sloped or not, from its middle and straight out of it.
    public func extrude(onFace rule: Faces, h height: Double, twist: Double = 0, scale: Double = 1,
                        file: String = #fileID, line: Int = #line, column: Int = #column,
                        @ProfileBuilder _ profiles: () -> [any Profile]) -> Modified {
        let raised = Group(profiles().map { Extruded(any: $0, height, twist, scale, false) }), step = "Raising from a face"
        return onFace(rule, step, CodeLine(file: file, line: line, column: column), { r, plane in r = raise(r, raised.placed(on: plane), step) }, preview: { r, base, plane in
            let up = sketched(raised).placed(plane.rigid)
            r.issues += up.issues
            if let up = Sketched.union(up.solids) { r.solids = [.union([base, up])] }
        })
    }

    // `preview` gets the solid as one node too
    private func onFace(_ rule: Faces, _ step: String, _ at: CodeLine, _ change: @escaping (inout Rendered, Plane) -> Void,
                        preview: @escaping (inout Sketched, SketchNode, Plane) -> Void) -> Modified {
        Modified(self, { input in
            var r = input
            guard let shape = r.fused() else { return r }
            guard let found = rule.pick(in: shape, tags: r.tags, step) else {
                r.issues.append("\(step): no flat face matches")
                return r
            }
            r.issues += found.issues
            change(&r, found.plane)
            return r
        }, preview: { input in
            var r = input
            guard let base = r.fused() else { return r }
            if let plane = rule.pick(in: r, base) {
                preview(&r, base, plane)
            } else {
                r.issues.append("\(step) is not in the instant preview: it can't tell yet which face it is")
                r.unsure = true
            }
            return r
        }, at: at)
    }

    /// Raises the profiles from a side, the opposite of `cut(on:)` and drawn the same way: as you look at that side from outside,
    /// x to the right, y up.
    ///
    /// ```swift
    /// Box(60, 40, 25).extrude(on: .front, h: 1) { Text("letCAD", size: 10) }
    /// ```
    ///
    /// The side is the solid's bounding box side, so on a round one only what touches it holds on: use `adding` there.
    public func extrude(on side: Side, from origin: Origin = .center, h height: Double, twist: Double = 0, scale: Double = 1,
                        file: String = #fileID, line: Int = #line, column: Int = #column,
                        @ProfileBuilder _ profiles: () -> [any Profile]) -> Modified {
        let raised = Group(profiles().map { Extruded(any: $0, height, twist, scale, false) })
        return Modified(self, { input in
            guard let b = input.bounds else { return input }
            let frame = SideFrame(side, b, origin), step = "Raising from the \(side)"
            var tool = LetCAD.render(raised)
            tool.solids = tool.solids.compactMap { frame.place($0) }
            var r = input
            r.issues += tool.issues
            return raise(r, Group(tool.solids), step)
        }, preview: { input in
            guard let b = input.bounds else { return input }
            let tool = sketched(raised).placed(SideFrame(side, b, origin).rigid)
            var r = input
            r.issues += tool.issues
            guard let base = r.fused(), let up = Sketched.union(tool.solids) else { return r }
            r.solids = [.union([base, up])]
            return r
        }, at: CodeLine(file: file, line: line, column: column))
    }
}

// joined to the solid, with a note when it stands apart from it
private func raise(_ base: Rendered, _ tool: some Solid, _ step: String) -> Rendered {
    var base = base
    let tool = LetCAD.render(tool)
    base.issues += tool.issues
    guard !tool.solids.isEmpty else { return base }
    let before = base.fused()?.solidCount ?? 0
    var r = boolean(base, Group(tool.solids), step) { $0 + $1 }
    if let after = r.solids.first?.solidCount, before > 0, after > before { r.issues.append("\(step): what is raised doesn't touch the solid everywhere") }
    return r
}

extension Rendered {
    // each profile made into a solid, and what couldn't be
    static func fusing(_ profiles: [any Profile], _ step: String, _ make: (any Profile) -> Shape?) -> Rendered {
        var out = Rendered()
        for profile in profiles {
            out.issues += profile.notes
            if let tool = make(profile) { out.solids.append(tool) } else { out.issues.append("\(step): \(profile) could not be made") }
        }
        return out
    }
}

// MARK: - Sketches from solids

extension Solid {
    /// The solid sliced by a plane, as a sketch drawn on it. A slice is made with OpenCascade, so the instant preview waits for it.
    ///
    /// ```swift
    /// bottle.section(z: 40).offset(by: 0.3).extruded(h: 10)  // a sleeve's inside, for the bottle at that height
    /// ```
    public func section(on plane: Plane) -> ModifiedProfile {
        ModifiedProfile("Section") {
            var r = LetCAD.render(self)
            r.solids += r.parts.map(\.shape)
            guard let shape = r.fused()?.moved(by: plane.rigid.inverse), let b = shape.tightBounds,
                  let sheet = Rectangle(2 * (max(abs(b.min.x), abs(b.max.x)) + 1), 2 * (max(abs(b.min.y), abs(b.max.y)) + 1)).flat.faces.first
            else { return Flat(issues: r.issues + ["There is nothing to take a section of"]) }
            var out = Flat(sheet & shape, issues: r.issues)
            if out.faces.isEmpty { out.issues.append("The section is empty: the plane doesn't cross the solid") }
            return out
        }
    }

    /// The solid sliced level at this height, as a sketch.
    public func section(z height: Double) -> ModifiedProfile { section(on: Plane(at: SIMD3(0, 0, height), facing: .top)) }

    /// The outline of one flat face, holes included, as a sketch around the face's middle: a gasket, a lid that fits.
    ///
    /// ```swift
    /// box.outline(ofFace: .on(.top)).offset(by: -0.2).extruded(h: 1)
    /// ```
    public func outline(ofFace rule: Faces) -> ModifiedProfile {
        ModifiedProfile("Outline of a face") {
            var r = LetCAD.render(self)
            r.solids += r.parts.map(\.shape)
            let step = "The outline of a face"
            guard let shape = r.fused(), let found = rule.pick(in: shape, tags: r.tags, step) else {
                return Flat(issues: r.issues + ["\(step): no flat face matches"])
            }
            return Flat(found.outline.moved(by: found.plane.rigid.inverse), issues: r.issues + found.issues)
        }
    }
}
