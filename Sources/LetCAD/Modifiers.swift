import Foundation
import Kernel

/// A solid changed by a modifier. Each modifier wraps the one before, in the order they're written.
public struct Modified: Solid, Primitive {
    public typealias Body = Never
    let content: any Solid
    let change: (Rendered) -> Rendered
    let preview: (Sketched) -> Sketched  // the same change in the instant preview
    // rounding, hollowing and the like, which never move the solid's sides: while the viewer asks about a click, left
    // out after the step it asks about, as they can't change where that step's solid ends up
    let slow: Bool
    let at: CodeLine?  // the call, where it is known, see Tracing

    init(_ content: any Solid, _ change: @escaping (Rendered) -> Rendered, preview: @escaping (Sketched) -> Sketched, slow: Bool = false, at: CodeLine? = nil) {
        (self.content, self.change, self.preview, self.slow, self.at) = (content, change, preview, slow, at)
    }

    func render() -> Rendered {
        let input = LetCAD.render(content)
        if slow && Picking.isActive && !input.probes.isEmpty { return input }
        return Tracing.traced(change(input), from: input, at)
    }
    func sketch() -> Sketched { preview(sketched(content)) }
}

// MARK: - Placing

extension Solid {
    /// Moves the solid. `z` is up, `x` to the right and `y` to the back.
    ///
    /// ```swift
    /// Cylinder(d: 8, h: 10).offset(x: 20, z: 5)
    /// ```
    public func offset(x: Double = 0, y: Double = 0, z: Double = 0) -> Modified {
        Modified(self, { $0.map("Moving") { $0.translated(by: SIMD3(x, y, z)) } },
                 preview: { $0.placed(.translation(SIMD3(x, y, z))) })
    }

    /// Short for `.offset(z: distance)`.
    public func up(_ distance: Double) -> Modified { offset(z: distance) }
    /// Short for `.offset(z: -distance)`.
    public func down(_ distance: Double) -> Modified { offset(z: -distance) }

    /// Turned around an axis through the origin, counterclockwise looking down the axis.
    public func rotated(_ degrees: Double, around axis: Axis = .z) -> Modified {
        Modified(self, { $0.map("Turning") { $0.rotated(axis: axis.vector, angle: degrees * .pi / 180) } },
                 preview: { $0.placed(.rotation(axis.vector, degrees * .pi / 180)) })
    }

    /// Reflected across the plane through the origin that the axis crosses: `.mirrored(.x)` swaps left and right.
    public func mirrored(_ axis: Axis) -> Modified {
        Modified(self, { $0.map("Mirroring") { $0.mirrored(planeNormal: axis.vector) } },
                 preview: { $0.placed(.mirror(axis.vector)) })
    }

    /// `count` copies turned evenly around an axis through the origin, the first where this one is: ribs round a
    /// knob, slots round a skirt. `over: 180` spreads them over half a turn, for a solid that crosses the axis
    /// and so makes two of each.
    ///
    /// ```swift
    /// Box(14, 1.2, 10).repeated(3, over: 180)   // six ribs, every 60°
    /// ```
    public func repeated(_ count: Int, around axis: Axis = .z, over degrees: Double = 360) -> Group {
        let step = degrees / Double(max(count, 1))
        return Group {
            for i in 0..<max(count, 0) { self.rotated(step * Double(i), around: axis) }
        }
    }

    /// For a `let count = 6`, which is a Double; the nearest whole number.
    @_disfavoredOverload public func repeated(_ count: Double, around axis: Axis = .z, over degrees: Double = 360) -> Group {
        repeated(Int(count.rounded()), around: axis, over: degrees)
    }
}

// MARK: - Booleans
//
// The solids in the closure are in the same place as this one, after the modifiers before it.
// A boolean that fails leaves the solid as it was, with a warning, so the rest of the model still shows.

extension Solid {
    /// Joins other solids to this one.
    ///
    /// ```swift
    /// Box(40, 40, 4).adding { Cylinder(d: 12, h: 20) }
    /// ```
    public func adding(@SolidBuilder _ other: () -> Group) -> Modified {
        let tool = other()
        return Modified(self, { base in boolean(base, tool, "Adding", .join) },
                        preview: { base in sketchBoolean(base, tool) { .union([$0, $1]) } })
    }

    /// Cuts other solids out of this one.
    ///
    /// ```swift
    /// Box(40, 40, 4).subtracting { Cylinder(d: 12, h: 4) }
    /// ```
    public func subtracting(@SolidBuilder _ other: () -> Group) -> Modified {
        let tool = other()
        return Modified(self, { base in boolean(base, tool, "Subtracting", .cut) },
                        preview: { base in sketchBoolean(base, tool) { .subtract($0, $1) } })
    }

    /// Only what both have.
    public func intersecting(@SolidBuilder _ other: () -> Group) -> Modified {
        let tool = other()
        return Modified(self, { base in boolean(base, tool, "Intersecting", .common) },
                        preview: { base in sketchBoolean(base, tool) { .intersect($0, $1) } })
    }
}

enum Combining { case join, cut, common }

// named parts inside the tool are left out: a tool is only used for its shape
func boolean(_ base: Rendered, _ tool: any Solid, _ step: String, _ how: Combining) -> Rendered {
    var result = base
    var other = render(tool)
    result.issues += other.issues
    other.issues = []
    let (tags, probes, origins) = (other.tags, other.probes, other.origins)  // a tagged tool stays known by its name, see Edges.of
    guard let other = other.fused() else { return result }  // nothing to do it with
    guard let shape = result.fused() else {
        result.issues.append("\(step): there is nothing to do it to")
        return result
    }
    let done: Shape?
    var missed = false
    switch how {
    case .join: done = shape + other
    case .common: done = shape & other
    case .cut:
        let cut = shape.cut(by: other)
        (done, missed) = (cut?.shape, cut?.missed ?? false)
    }
    guard let done else {
        result.issues.append("\(step) failed, the solid is shown without it")
        return result
    }
    // OpenCascade can report success after a cut that did nothing, which is nearly always a mistake
    if missed {
        result.issues.append("\(step) removed nothing: the tool doesn't reach the solid")
    }
    result.solids = [done]
    result.before = shape
    result.tags += tags
    result.probes += probes
    result.origins += origins
    return result
}

extension Solid {
    /// Removes the lines that joining leaves on faces that continue each other. Do it before rounding: a rounding
    /// that crosses such a line often fails.
    public func withoutSeams() -> Modified {
        Modified(self, { input in
            var r = input
            guard let shape = r.fused() else { return r }
            if let done = shape.unified() { r.solids = [done] } else { r.issues.append("Removing the seams failed, they are still there") }
            return r
        }, preview: { input in
            var r = input
            r.unsure = true  // faces that were apart are one now
            return r
        }, slow: true)
    }
}

// MARK: - Sharing

/// A solid several parts are made from, made only once however often it is used:
///
/// ```swift
/// let shell = housing.shell().once()
/// shell.subtracting { holes }.part("housing")
/// plug.intersecting { shell }.part("plug")
/// ```
public struct Once: Solid, Primitive {
    public typealias Body = Never
    private final class Store {
        var rendered: Rendered?, sketched: Sketched?
    }
    let content: any Solid
    private let store = Store()

    init(_ content: any Solid) { self.content = content }

    // what went wrong is told once too, by the first to use it
    func render() -> Rendered {
        if let done = store.rendered { return done }
        var made = LetCAD.render(content)
        _ = made.fused()
        store.rendered = made
        store.rendered?.issues = []
        return made
    }

    func sketch() -> Sketched {
        if let done = store.sketched { return done }
        var made = LetCAD.sketched(content)
        let id = "\(UInt(bitPattern: ObjectIdentifier(store)))"
        made.solids = made.fused().map { [.once(id, $0)] } ?? []
        store.sketched = made
        store.sketched?.issues = []
        return made
    }
}

extension Solid {
    /// Makes the solid once, however many parts are made from it.
    public func once() -> Once { Once(self) }
}

// MARK: - Roles

extension Solid {
    /// A part that is made: exported, checked and shown on its own, by name.
    public func part(_ name: String, color: Int? = nil) -> Modified {
        Modified(self, { named($0, name, ghost: false, color: color) }, preview: { sketchNamed($0, name, ghost: false, color: color) })
    }

    /// Shown for reference but never made, such as the battery a case is for; without a name it has its struct's.
    public func ghost(_ name: String? = nil, color: Int? = nil) -> Modified {
        Modified(self, { named($0, name ?? $0.owner.map(partName) ?? "ghost", ghost: true, color: color) },
                 preview: { sketchNamed($0, name ?? $0.owner.map(partName) ?? "ghost", ghost: true, color: color) })
    }

    /// Any operation of the Kernel the DSL doesn't have; a nil answer leaves the solid as it was, with a warning.
    public func applying(_ step: String = "A custom step", _ change: @escaping (Shape) -> Shape?) -> Modified {
        Modified(self, { input in
            var r = input
            guard let shape = r.fused() else { return r }
            guard let done = change(shape) else { r.issues.append("\(step) failed, the solid is shown without it"); return r }
            r.solids = [done]
            return r
        }, preview: { input in
            var r = input
            r.issues.append("\(step) is not in the instant preview")
            r.unsure = true
            return r
        })
    }
}

func named(_ input: Rendered, _ name: String, ghost: Bool, color: Int?) -> Rendered {
    var r = input
    guard let shape = r.fused() else {
        r.issues.append("\(name) is empty")
        return r
    }
    r.solids = []
    r.parts.insert(Part(name: name, shape: shape, ghost: ghost, color: color ?? r.paint?.rgb, owner: r.owner), at: 0)
    r.parts[0].origins = r.origins
    (r.paint, r.owner, r.origins) = (nil, nil, [])  // they're the part's now
    Picking.capture(&r, part: name, shape)
    return r
}
