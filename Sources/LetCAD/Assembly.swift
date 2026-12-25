import OCCTSwift

/// Several parts put together, written like a part. Each solid in its `body` stays a part of its own, named after its
/// struct, with its own colour, file and checks; `.part("name")` gives another name, and `.ghost()` shows one that is
/// bought, not made:
///
/// ```swift
/// struct CubeInBox: Assembly {
///     var cube = Cube()
///
///     var body: some Assembly {
///         Container { cube }
///         Lid(width: cube.side).offset(z: 100)
///     }
/// }
/// ```
///
/// Sizes that several parts share are the assembly's own, and it passes them on: `Cup(radius: battery.radius + clearance)`.
/// Parts that overlap need no list: letCAD Studio checks every pair.
public protocol Assembly: Solid {
    /// What to watch out for with these sizes, shown with the build's own.
    var notes: [String] { get }
    /// What to know about it, like how much it holds.
    var info: [String] { get }
}

// what is in a `body`, so an assembly's can be `some Assembly`
extension Group: Assembly {}
extension Parts: Assembly {}

extension Assembly {
    public var notes: [String] { [] }
    public var info: [String] { [] }
}

/// Solids that stay apart, each a part with its own name. It's what a container holds, as a SwiftUI view holds its content:
///
/// ```swift
/// struct Container: Solid {
///     var wall = 2
///     @PartsBuilder var content: Parts
///
///     var body: some Solid {
///         Box(content.size + 2 * wall).hollow(wall: wall, open: .top)
///         content.offset(z: wall)
///     }
/// }
///
/// Container { Cube() }
/// ```
public struct Parts: Solid, Primitive {
    public typealias Body = Never

    // built once, for its size and for the parts themselves
    private final class Store {
        var rendered: Rendered?, sketched: Sketched?
    }
    let solids: [any Solid]
    private let store = Store()

    init(_ solids: [any Solid]) { self.solids = solids.flatMap(Parts.apart) }

    // the ones in a group, a loop or an `if` too
    private static func apart(_ solid: any Solid) -> [any Solid] {
        (solid as? Group)?.children.flatMap(apart) ?? [solid]
    }

    /// Whether there is nothing in it, as in `Container {}`.
    public var isEmpty: Bool { solids.isEmpty }

    /// The box around all of them: width, depth and height, 0 when there are none. The instant preview measures what it
    /// draws, which leaves out threads and the like.
    public var size: SIMD3<Double> {
        guard let box = Preview.isDrawing ? sketch().bounds : render().bounds else { return .zero }
        return ((box.max - box.min) * 1e5).rounded(.toNearestOrAwayFromZero) / 1e5
    }

    func render() -> Rendered {
        if let done = store.rendered { return done }
        var all = Rendered()
        // the preview tells the names without building
        let only = Building.only, names = only == nil ? [] : sketch().parts.map(\.name)
        var kept: [String] = [], at = 0
        for solid in solids {
            if let only {
                let count = sketched(solid).allParts.count, own = names.dropFirst(at).prefix(count)
                at += count
                if !own.isEmpty, only.isDisjoint(with: own) { continue }
                kept += own
            }
            // an assembly is the parts it lists, so they are left out one by one
            var r = Building.$only.withValue(solids.count == 1 && solid is any Assembly ? only : nil) { LetCAD.render(solid) }
            if !r.solids.isEmpty {
                r = named(r, partName(r.owner), ghost: false, color: nil)
                if !r.parts.isEmpty { r.parts[0].isNamedByType = true }
            }
            for i in r.parts.indices { r.parts[i].isApart = true }
            all.merge(r)
        }
        // the same names as when every part is built
        let given = kept.count == all.parts.count && only != nil ? kept : distinct(all.parts.map { ($0.name, $0.isNamedByType) })
        for i in all.parts.indices { all.parts[i].name = given[i] }
        store.rendered = all
        return all
    }

    func sketch() -> Sketched {
        if let done = store.sketched { return done }
        var all = Sketched()
        for solid in solids {
            var s = sketched(solid)
            if !s.solids.isEmpty {
                s = sketchNamed(s, partName(s.owner), ghost: false, color: nil)
                if !s.parts.isEmpty { s.parts[0].isNamedByType = true }
            }
            for i in s.parts.indices { s.parts[i].isApart = true }
            all.merge(s)
        }
        let names = distinct(all.parts.map { ($0.name, $0.isNamedByType) })
        for i in all.parts.indices { all.parts[i].name = names[i] }
        store.sketched = all
        return all
    }
}

/// Collects what is written in a container's closure or an assembly's body, keeping each solid apart.
@resultBuilder
public enum PartsBuilder {
    public static func buildExpression(_ solid: some Solid, file: String = #fileID, line: Int = #line, column: Int = #column) -> [any Solid] {
        [Tracing.located(solid, file, line, column)]
    }
    public static func buildBlock(_ parts: [any Solid]...) -> [any Solid] { parts.flatMap { $0 } }
    public static func buildOptional(_ part: [any Solid]?) -> [any Solid] { part ?? [] }
    public static func buildEither(first: [any Solid]) -> [any Solid] { first }
    public static func buildEither(second: [any Solid]) -> [any Solid] { second }
    public static func buildArray(_ parts: [[any Solid]]) -> [any Solid] { parts.flatMap { $0 } }
    public static func buildLimitedAvailability(_ part: [any Solid]) -> [any Solid] { part }
    public static func buildFinalResult(_ parts: [any Solid]) -> Parts { Parts(parts) }
}

extension Solid {
    /// This as parts: those of an assembly, or the one a single solid is, named after its struct.
    public func assembled() -> Parts { Parts([self]) }
}

// whether a `body` is asked for by the instant preview, which measures without building
enum Preview {
    @TaskLocal static var isDrawing = false
}

// "phone-stand" for PhoneStand
func partName(_ type: String?) -> String {
    guard let type else { return "part" }
    var name = ""
    let letters = Array(type)
    for (i, c) in letters.enumerated() {
        let starts = i > 0 && c.isUppercase && (!letters[i - 1].isUppercase || (i + 1 < letters.count && letters[i + 1].isLowercase))
        name += (starts && letters[i - 1] != "_" ? "-" : "") + c.lowercased()
    }
    return name
}

// the second cube is "cube-2"; a name given with `.part` is left as it is
private func distinct(_ parts: [(name: String, byType: Bool)]) -> [String] {
    var taken = Set(parts.filter { !$0.byType }.map(\.name))
    return parts.map { name, byType in
        guard byType else { return name }
        var n = 1, free = name
        while !taken.insert(free).inserted { n += 1; free = "\(name)-\(n)" }
        return free
    }
}
