import Foundation

// MARK: - Drawing an outline by its rules

// An outline written as what it must be rather than where each point goes: draw a few lines and arcs, say
// how they relate, and the solver works out every point, like a sketch in a CAD program.
//
//     Outline {
//         let bottom = Line(), right = Line(), top = Line(), left = Line()
//         bottom.horizontal; top.horizontal; right.vertical; left.vertical
//         bottom.start == [0, 0]
//         bottom.length == 30; right.length == 20
//     }
//
// Lines and arcs join end to start in the order they are made, and the last one joins the first. The outline
// goes counterclockwise unless the rules say otherwise. `Outline(mirroredAcross: .y) { … }` draws half, from
// the axis back to the axis, and adds its mirror image.
//
// The rules: `a.horizontal`, `a.vertical`, `a.parallel(to: b)`, `a.perpendicular(to: b)` for lines,
// `b.tangent(to: a)` where two meet, and any equation of sizes and points with `==`: `a.length == 12`,
// `a.end == [10, 4]`, `arc.center == .origin`, `arc.radius == r`, `a.end.y == b.start.y + 2`,
// `distance(a.start, b.end) == 30`, `a.heading == 45` (degrees, counterclockwise from +x).
//
// What can't be solved, and what is decided twice or not at all, is said in the viewer's notes.
// An outline with nothing left free gives the same shape for the same sizes, so sliders drive the rules.

/// A number made from the sketch: a length, a coordinate, an angle in degrees, or a sum of them.
public struct Quantity {
    // kept as a fraction, so a centre or a radius is never a division by zero while the solver moves
    let numerator: Node
    let denominator: Node?
    let label: String
    let isAngle: Bool  // degrees

    init(_ numerator: Node, over denominator: Node? = nil, _ label: String, angle: Bool = false) {
        (self.numerator, self.denominator, self.label, self.isAngle) = (numerator, denominator, label, angle)
    }

    public init(_ value: Double) { self.init(.constant(value), number(value)) }

    fileprivate var over: Node { denominator ?? .constant(1) }

    public static func + (a: Quantity, b: Quantity) -> Quantity {
        let n = a.denominator == nil && b.denominator == nil ? a.numerator + b.numerator : a.numerator * b.over + b.numerator * a.over
        return Quantity(n, over: product(a.denominator, b.denominator), "\(a.label) + \(b.label)", angle: a.isAngle || b.isAngle)
    }
    public static func - (a: Quantity, b: Quantity) -> Quantity {
        let n = a.denominator == nil && b.denominator == nil ? a.numerator - b.numerator : a.numerator * b.over - b.numerator * a.over
        return Quantity(n, over: product(a.denominator, b.denominator), "\(a.label) - \(b.label)", angle: a.isAngle || b.isAngle)
    }
    public static func * (a: Quantity, b: Quantity) -> Quantity {
        Quantity(a.numerator * b.numerator, over: product(a.denominator, b.denominator), "\(a.label) × \(b.label)", angle: a.isAngle || b.isAngle)
    }
    public static func / (a: Quantity, b: Quantity) -> Quantity {
        Quantity(a.numerator * b.over, over: a.over * b.numerator, "\(a.label) / \(b.label)", angle: a.isAngle && !b.isAngle)
    }
    public static prefix func - (a: Quantity) -> Quantity { Quantity(-a.numerator, over: a.denominator, "-\(a.label)", angle: a.isAngle) }

    public static func + (a: Quantity, b: Double) -> Quantity { a + Quantity(b) }
    public static func + (a: Double, b: Quantity) -> Quantity { Quantity(a) + b }
    public static func - (a: Quantity, b: Double) -> Quantity { a - Quantity(b) }
    public static func - (a: Double, b: Quantity) -> Quantity { Quantity(a) - b }
    public static func * (a: Quantity, b: Double) -> Quantity { a * Quantity(b) }
    public static func * (a: Double, b: Quantity) -> Quantity { Quantity(a) * b }
    public static func / (a: Quantity, b: Double) -> Quantity { a / Quantity(b) }

    private static func product(_ a: Node?, _ b: Node?) -> Node? {
        switch (a, b) {
        case (nil, nil): nil
        case (let x?, nil), (nil, let x?): x
        case (let x?, let y?): x * y
        }
    }
}

public func sqrt(_ q: Quantity) -> Quantity {
    // √(n / d) = √(n d) / |d|
    guard let d = q.denominator else { return Quantity(q.numerator.apply(.sqrt), "√(\(q.label))") }
    return Quantity((q.numerator * d).apply(.sqrt), over: d.apply(.abs), "√(\(q.label))")
}

/// A point of the sketch: where a line or an arc starts or ends, or an arc's centre.
public struct Position {
    public let x: Quantity
    public let y: Quantity

    public init(x: Quantity, y: Quantity) { (self.x, self.y) = (x, y) }
    public init(_ p: SIMD2<Double>) { self.init(x: Quantity(p.x), y: Quantity(p.y)) }

    /// x = 0, y = 0.
    public static var origin: Position { Position(SIMD2(0, 0)) }

    var label: String { x.label.hasSuffix(" x") ? String(x.label.dropLast(2)) : "(\(x.label), \(y.label))" }
}

/// The distance between two points of the sketch.
public func distance(_ a: Position, _ b: Position) -> Quantity {
    let (dx, dy) = (b.x - a.x, b.y - a.y)
    let d = sqrt(dx * dx + dy * dy)
    return Quantity(d.numerator, over: d.denominator, "distance from \(a.label) to \(b.label)")
}

/// A rule the sketch must keep: one equation or more, each zero when it holds.
public struct Constraint {
    let rows: [Node]
    let label: String
    var problem: String? = nil  // a rule that can't be used as written
    var at: CodeLine? = nil  // where it is written in the code
}

// MARK: - Equations

public func == (a: Quantity, b: Quantity) -> Constraint {
    let label = "\(a.label) = \(b.label)"
    if a.isAngle || b.isAngle {
        // the same direction, a whole turn either way included
        guard a.denominator == nil, b.denominator == nil else { return Constraint(rows: [], label: label, problem: "\(label) divides an angle") }
        return Constraint(rows: [((a.numerator - b.numerator) * .constant(.pi / 360)).apply(.sin) * .constant(2)], label: label)
    }
    return Constraint(rows: [a.numerator * b.over - b.numerator * a.over], label: label)
}
public func == (a: Quantity, b: Double) -> Constraint {
    if !a.isAngle { Drawing.current?.sizes.append(abs(b)) }
    return a == Quantity(b)
}
public func == (a: Double, b: Quantity) -> Constraint { b == a }

public func == (a: Position, b: Position) -> Constraint {
    let (x, y) = (a.x == b.x, a.y == b.y)
    return Constraint(rows: x.rows + y.rows, label: "\(a.label) = \(b.label)")
}
public func == (a: Position, b: SIMD2<Double>) -> Constraint {
    Drawing.current?.sizes += [abs(b.x), abs(b.y)]
    let c = a == Position(b)
    return Constraint(rows: c.rows, label: "\(a.label) = (\(number(b.x)), \(number(b.y)))")
}
public func == (a: SIMD2<Double>, b: Position) -> Constraint { b == a }

// MARK: - Lines and arcs

/// Which way an arc bends as it is drawn: left is counterclockwise.
public enum Turn: Sendable { case left, right }

/// A line or an arc of the sketch, drawn from its start along its heading, bending by its curvature. That
/// way a bend that is free to go either way can straighten and turn the other way without anything breaking.
public class Stroke {
    let x: Unknown, y: Unknown, direction: Unknown, size: Unknown
    let bend: Node  // curvature: 1 / radius, positive turning left
    let name: String?
    let kind: String
    private(set) var number = 0
    fileprivate(set) weak var drawing: Drawing?
    let at: CodeLine  // where it is made in the code
    var curvatureUnknown: Unknown? { if case .unknown(let u) = bend.op { u } else { nil } }

    init(_ name: String?, kind: String, bend: Node?, at: CodeLine) {
        self.name = name
        self.at = at
        self.kind = kind
        x = Unknown(.length, "start", 0)
        y = Unknown(.length, "start", 0)
        direction = Unknown(.angle, "direction", 0)
        size = Unknown(.length, "length", 0)
        let k = bend ?? Node(.unknown(Unknown(.curvature, "radius", 0)))
        self.bend = k
        for u in unknowns { u.owner = self }
        if let drawing = Drawing.current {
            self.drawing = drawing
            drawing.strokes.append(self)
            number = drawing.strokes.count
        }
    }

    var unknowns: [Unknown] { [x, y, direction, size] + (curvatureUnknown.map { [$0] } ?? []) }
    var title: String { name ?? "\(kind) \(number)" }

    private lazy var nodes: (x: Node, y: Node, theta: Node, length: Node, endX: Node, endY: Node, endTheta: Node) = {
        let (x0, y0, t, l) = (Node(.unknown(x)), Node(.unknown(y)), Node(.unknown(direction)), Node(.unknown(size)))
        // the chord, from the start to the end, points half way through the turn
        let half = bend * l * .constant(0.5)
        let chord = l * half.apply(.sinc)
        let middle = t + half
        return (x0, y0, t, l, x0 + chord * middle.apply(.cos), y0 + chord * middle.apply(.sin), t + bend * l)
    }()

    /// Where it starts.
    public var start: Position { Position(x: Quantity(nodes.x, "\(title) start x"), y: Quantity(nodes.y, "\(title) start y")) }
    /// Where it ends.
    public var end: Position { Position(x: Quantity(nodes.endX, "\(title) end x"), y: Quantity(nodes.endY, "\(title) end y")) }
    /// How long it is, along the arc for an arc.
    public var length: Quantity { Quantity(nodes.length, "\(title) length") }
    /// Where it heads at its start and at its end, in degrees counterclockwise from +x.
    public var heading: Quantity { Quantity(nodes.theta * .constant(180 / .pi), "\(title) heading", angle: true) }
    /// Where it heads at its end, in degrees counterclockwise from +x.
    public var endHeading: Quantity { Quantity(nodes.endTheta * .constant(180 / .pi), "\(title) end heading", angle: true) }

    /// Meets the other one without a kink; they must follow each other.
    public func tangent(to other: Stroke) -> Constraint {
        let label = "\(title) tangent to \(other.title)"
        guard let drawing, drawing === other.drawing else { return Constraint(rows: [], label: label, problem: "\(label): both must be drawn in the same Outline { }") }
        if drawing.follows(other, self) { return Constraint(rows: (heading == other.endHeading).rows, label: label) }
        if drawing.follows(self, other) { return Constraint(rows: (endHeading == other.heading).rows, label: label) }
        return Constraint(rows: [], label: label, problem: "\(label): only a line or an arc that follows the other can be tangent to it")
    }

    // the solved shape, for the outline
    func point(_ v: [Double], at s: Double) -> SIMD2<Double> {
        let (x0, y0, t) = (v[x.index], v[y.index], v[direction.index])
        let k = curvatureUnknown.map { v[$0.index] } ?? bend.constantValue ?? 0
        let half = k * s / 2
        let chord = s * Node.sinc(half).value
        return SIMD2(x0 + chord * cos(t + half), y0 + chord * sin(t + half))
    }
}

/// A straight side of a sketch drawn by its rules. Its name is used in the notes.
public final class Line: Stroke {
    public init(_ name: String? = nil, file: String = #fileID, line: Int = #line, column: Int = #column) {
        super.init(name, kind: "line", bend: .constant(0), at: CodeLine(file: file, line: line, column: column))
    }

    /// The line is level.
    public var horizontal: Constraint { Constraint(rows: [direction.node.apply(.sin)], label: "\(title) horizontal") }
    /// The line is upright.
    public var vertical: Constraint { Constraint(rows: [direction.node.apply(.cos)], label: "\(title) vertical") }
    /// The two lines run the same way.
    public func parallel(to other: Line) -> Constraint {
        Constraint(rows: [(direction.node - other.direction.node).apply(.sin)], label: "\(title) parallel to \(other.title)")
    }
    /// The two lines are at 90°.
    public func perpendicular(to other: Line) -> Constraint {
        Constraint(rows: [(direction.node - other.direction.node).apply(.cos)], label: "\(title) perpendicular to \(other.title)")
    }
}

/// A round side of a sketch drawn by its rules. Its name is used in the notes.
public final class Arc: Stroke {
    /// Free to bend either way, by as much as the rules need.
    public init(_ name: String? = nil, file: String = #fileID, line: Int = #line, column: Int = #column) {
        super.init(name, kind: "arc", bend: nil, at: CodeLine(file: file, line: line, column: column))
    }

    /// A fixed radius, turning left (counterclockwise, the way an outline goes round) or right.
    public init(_ name: String? = nil, r: Double, turning: Turn = .left, file: String = #fileID, line: Int = #line, column: Int = #column) {
        Drawing.current?.sizes.append(r)
        super.init(name, kind: "arc", bend: .constant(r > 0 ? (turning == .left ? 1 : -1) / r : 0), at: CodeLine(file: file, line: line, column: column))
    }

    /// Its radius, positive when it turns left and negative when it turns right.
    public var radius: Quantity { Quantity(.constant(1), over: bend, "\(title) radius") }
    /// How much it bends: 1 / radius.
    public var curvature: Quantity { Quantity(bend, "\(title) curvature") }
    /// How far round it goes, in degrees, positive turning left.
    public var sweep: Quantity { Quantity(bend * Node(.unknown(size)) * .constant(180 / .pi), "\(title) sweep", angle: true) }
    /// The middle of its circle.
    public var center: Position {
        // the start, a radius to its left: (x k - sin θ) / k, (y k + cos θ) / k
        let (x0, y0, t) = (Node(.unknown(x)), Node(.unknown(y)), Node(.unknown(direction)))
        return Position(x: Quantity(x0 * bend - t.apply(.sin), over: bend, "\(title) center x"),
                        y: Quantity(y0 * bend + t.apply(.cos), over: bend, "\(title) center y"))
    }
}

extension Unknown {
    var node: Node { Node(.unknown(self)) }
}

// MARK: - The sketch being drawn

/// Collects the rules written in an outline's closure.
@resultBuilder
public enum ConstraintBuilder {
    // a rule is an operator or a property, neither of which can ask where it is written: the builder can
    public static func buildExpression(_ c: Constraint, file: String = #fileID, line: Int = #line, column: Int = #column) -> [Constraint] {
        buildExpression([c], file: file, line: line, column: column)
    }
    public static func buildExpression(_ c: [Constraint], file: String = #fileID, line: Int = #line, column: Int = #column) -> [Constraint] {
        c.map { rule in
            var rule = rule
            rule.at = rule.at ?? CodeLine(file: file, line: line, column: column)
            return rule
        }
    }
    public static func buildExpression(_ s: Stroke) -> [Constraint] { [] }  // a line or an arc with no rules of its own
    public static func buildBlock(_ parts: [Constraint]...) -> [Constraint] { parts.flatMap { $0 } }
    public static func buildOptional(_ part: [Constraint]?) -> [Constraint] { part ?? [] }
    public static func buildEither(first: [Constraint]) -> [Constraint] { first }
    public static func buildEither(second: [Constraint]) -> [Constraint] { second }
    public static func buildArray(_ parts: [[Constraint]]) -> [Constraint] { parts.flatMap { $0 } }
}

// What the solver found: the outline's segments, or why there are none, and what to tell the user
struct SketchResult {
    var start = SIMD2<Double>(0, 0)
    var segments: [Outline.Segment] = []
    var notes: [String] = []
    var failed = false
    var iterations = 0
    var drawn: DrawnSketch? = nil  // for the viewer
}

final class Drawing: @unchecked Sendable {  // used by one thread, while its Outline is made
    @TaskLocal static var current: Drawing?

    var strokes: [Stroke] = []
    var sizes: [Double] = []  // the lengths written in the rules, to start the solver at about the right size
    let closed: Bool

    init(closed: Bool) { self.closed = closed }

    // b is drawn right after a
    func follows(_ a: Stroke, _ b: Stroke) -> Bool {
        b.number == a.number + 1 || (closed && a.number == strokes.count && b.number == 1 && strokes.count > 1)
    }

    static func draw(mirroredAcross axis: Axis?, _ rules: () -> [Constraint]) -> SketchResult {
        let drawing = Drawing(closed: axis == nil)
        let constraints = Drawing.$current.withValue(drawing) { rules() }
        return drawing.solve(constraints, mirror: axis)
    }

    private func solve(_ rules: [Constraint], mirror: Axis?) -> SketchResult {
        var result = SketchResult()
        func fail(_ note: String) -> SketchResult {
            result.failed = true
            result.notes.append(note)
            let notes = result.notes
            result.drawn?.notes = notes
            result.drawn?.solved = false
            return result
        }
        result.drawn = DrawnSketch(mirror: mirror)
        guard !strokes.isEmpty else { return fail("An Outline { } needs at least one Line or Arc") }
        if mirror == .z { return fail("An outline is mirrored across .x or .y") }
        let problems = rules.compactMap(\.problem)
        if !problems.isEmpty { return fail(problems.joined(separator: "; ")) }

        // the unknowns, in order
        let unknowns = strokes.flatMap(\.unknowns)
        for (i, u) in unknowns.enumerated() { u.index = i }
        let foreign = rules.flatMap(\.rows).flatMap(Drawing.unknowns).filter { $0.index < 0 || $0.index >= unknowns.count || unknowns[$0.index] !== $0 }
        if let stray = foreign.first?.owner { return fail("\(stray.title) is used in an Outline { } it wasn't drawn in") }

        // each joins the next, end to start
        var joints: [Constraint] = []
        for (a, b) in zip(strokes, strokes.dropFirst()) { joints.append(Constraint(rows: (a.end == b.start).rows, label: "\(a.title) joining \(b.title)")) }
        if closed, strokes.count > 1, let a = strokes.last, let b = strokes.first {
            joints.append(Constraint(rows: (a.end == b.start).rows, label: "\(a.title) joining \(b.title)"))
        }
        let all = joints + rules
        let rows = all.flatMap(\.rows)
        let owner = all.enumerated().flatMap { i, c in c.rows.map { _ in i } }
        let tape = Tape(rows, unknowns: unknowns.count)

        let size = sizes.filter { $0 > 1e-6 }.max() ?? 10
        let scale = unknowns.map { u -> Double in
            switch u.kind {
            case .length: size
            case .angle: 1
            case .curvature: 1 / size
            }
        }
        layout(size: size, mirrored: mirror != nil)
        settle(tape, unknowns)

        let solution = drawable(Solver.solve(tape, from: unknowns.map(\.value), scale: scale), tape, unknowns, scale)
        result.iterations = solution.iterations
        for (u, v) in zip(unknowns, solution.x) { u.value = v }
        let (_, jacobian) = tape.jacobian(solution.x)
        let analysis = Solver.analyse(jacobian, scale: scale)
        let again = Array(Set(analysis.dependent.map { owner[$0] })).sorted()
        let twice = again.map { all[$0].label }
        let off = Set(solution.residuals.enumerated().filter { !(abs($0.element) <= 1e-6) }.map { owner[$0.offset] }).sorted()
        // when they disagree, the rule that is one too many is named before those the solver couldn't meet
        let broken = solution.converged ? [] : again.first.map { [$0] } ?? off
        result.drawn = DrawnSketch(strokes, x: solution.x, free: Set(analysis.free), ways: unknowns.count - analysis.rank, mirror: mirror,
                                   rules: all.indices.dropFirst(joints.count).map { i in
            let touched = Set(all[i].rows.flatMap(Drawing.unknowns).compactMap { $0.owner?.number })
            return .init(label: all[i].label, strokes: touched.map { $0 - 1 }.sorted(), state: broken.contains(i) ? .broken : again.contains(i) ? .twice : .holds, at: all[i].at)
        })

        guard solution.converged else {
            // the first rule the ones before it already decide is the one that disagrees with them
            if let first = twice.first { return fail("\(first) can't hold together with the rules before it") }
            let mine = off.filter { $0 >= joints.count }
            return fail("These rules can't all hold: " + (mine.isEmpty ? off : mine).prefix(4).map { all[$0].label }.joined(separator: ", "))
        }
        if !twice.isEmpty { result.notes.append("Decided more than once, remove one: " + twice.joined(separator: ", ")) }
        if analysis.rank < unknowns.count { result.notes.append(freedom(jacobian, unknowns, scale, ways: unknowns.count - analysis.rank)) }

        // what it is drawn from: lines and arcs that go forward, ending where a mirrored half needs to
        let x = solution.x
        if let backwards = strokes.first(where: { x[$0.size.index] < -1e-7 }) {
            return fail("\(backwards.title) goes backwards: its length came out as \(number(x[backwards.size.index]))")
        }
        let first = strokes[0].point(x, at: 0), last = strokes[strokes.count - 1].point(x, at: x[strokes[strokes.count - 1].size.index])
        if let mirror {
            let across = mirror == .y ? 0 : 1
            for (p, which) in [(first, "starts"), (last, "ends")] where abs(p[across]) > 1e-6 {
                result.notes.append("A half outline mirrored across \(mirror) starts and ends on it, but it \(which) at \(mirror == .y ? "x" : "y") = \(number(p[across]))")
            }
        }

        result.start = first
        var halves: [(from: SIMD2<Double>, middle: SIMD2<Double>, to: SIMD2<Double>, straight: Bool)] = []
        for s in strokes {
            let l = x[s.size.index]
            guard l > 1e-9 else { continue }
            let k = s.curvatureUnknown.map { x[$0.index] } ?? s.bend.constantValue ?? 0
            halves.append((s.point(x, at: 0), s.point(x, at: l / 2), s.point(x, at: l), abs(k * l) < 1e-6))
        }
        if let mirror {
            let flip = { (p: SIMD2<Double>) in mirror == .y ? SIMD2(-p.x, p.y) : SIMD2(p.x, -p.y) }
            halves += halves.reversed().map { (flip($0.to), flip($0.middle), flip($0.from), $0.straight) }
        }
        let notes = result.notes
        result.drawn?.notes = notes
        result.segments = halves.map { $0.straight ? .line(to: $0.to) : .arc(through: $0.middle, to: $0.to) }
        return result
    }

    // A first guess: a round outline about as big as the sizes in the rules, or half of one when mirrored,
    // each stroke heading on from the one before
    private func layout(size: Double, mirrored: Bool) {
        let n = Double(strokes.count)
        let turn = (mirrored ? Double.pi : 2 * .pi) / n
        let length = size * turn
        var at = SIMD2<Double>(0, -size)
        var heading = 0.0
        for s in strokes {
            s.x.value = at.x
            s.y.value = at.y
            s.direction.value = heading
            if let k = s.curvatureUnknown {
                s.size.value = length
                k.value = turn / length
            } else {
                let k = s.bend.constantValue ?? 0
                s.size.value = k == 0 ? length : min(max(turn / abs(k), size / 10), 4 * size)
            }
            at = s.point(Drawing.local(s), at: s.size.value)
            heading = s.direction.value + (s.curvatureUnknown?.value ?? s.bend.constantValue ?? 0) * s.size.value
            if s.curvatureUnknown == nil, s.bend.constantValue == 0 { heading += turn }
        }
    }

    // The rules often have more than one answer, and some can't be drawn: a side that runs backwards, or an arc that goes
    // more than once round. From one of those, look for another: those sides turned round, or other first guesses. The one
    // found first stays when there is none
    private func drawable(_ found: Solution, _ tape: Tape, _ unknowns: [Unknown], _ scale: [Double]) -> Solution {
        func curvature(_ s: Stroke, _ x: [Double]) -> Double { s.curvatureUnknown.map { x[$0.index] } ?? s.bend.constantValue ?? 0 }
        func fits(_ x: [Double]) -> Bool {
            strokes.allSatisfy { s in x[s.size.index] >= -1e-7 && abs(curvature(s, x) * x[s.size.index]) <= 2 * .pi + 1e-6 }
        }
        guard !fits(found.x), found.x.allSatisfy(\.isFinite) else { return found }
        let next = strokes.indices.map { $0 + 1 < strokes.count ? $0 + 1 : closed && strokes.count > 1 ? 0 : nil }
        let apart = { (a: Double, b: Double) in remainder(a - b, 2 * .pi) }
        var last = found.x
        for _ in 0..<4 {
            func heading(_ i: Int) -> Double { last[strokes[i].direction.index] }
            func end(_ i: Int) -> Double { heading(i) + curvature(strokes[i], last) * last[strokes[i].size.index] }
            let smooth = strokes.indices.map { i in next[i].map { abs(apart(end(i), heading($0))) < 1e-3 } ?? false }
            for s in strokes {
                let length = last[s.size.index], k = curvature(s, last)
                if length < 0, k == 0 { last[s.direction.index] += .pi }
                last[s.size.index] = abs(length).truncatingRemainder(dividingBy: abs(k) > 1e-9 ? 2 * .pi / abs(k) : .infinity)
            }
            // an arc that met its neighbours without a kink still does
            for (i, s) in strokes.enumerated() where abs(curvature(s, last)) > 1e-9 {
                if let before = next.firstIndex(of: i), smooth[before] { last[s.direction.index] = end(before) }
                guard let after = next[i], smooth[i] else { continue }
                let k = curvature(s, last), turn = apart(heading(after), heading(i)) * (k < 0 ? -1 : 1)
                last[s.size.index] = (turn < -1e-9 ? turn + 2 * .pi : max(turn, 0)) / abs(k)
            }
            let next = Solver.solve(tape, from: last, scale: scale)
            if next.converged, fits(next.x) { return next }
            guard next.x.allSatisfy(\.isFinite) else { break }
            last = next.x
        }
        return found
    }

    // the stroke's own values, laid out at the unknowns' indices
    private static func local(_ s: Stroke) -> [Double] {
        var v = [Double](repeating: 0, count: (s.unknowns.map(\.index).max() ?? 0) + 1)
        for u in s.unknowns { v[u.index] = u.value }
        return v
    }

    // Before solving everything at once, settle what a rule decides alone: a point given by coordinates, a
    // horizontal line, the next stroke starting where the last one ends
    private func settle(_ tape: Tape, _ unknowns: [Unknown]) {
        var settled = Set<Int>()
        var x = unknowns.map(\.value)
        let (_, rows) = tape.jacobian(x)
        let uses = rows.map { row in row.indices.filter { row[$0] != 0 } }
        for _ in 0..<3 {
            var progress = true
            while progress {
                progress = false
                for (r, used) in uses.enumerated() {
                    let open = used.filter { !settled.contains($0) }
                    guard open.count == 1, let k = open.first else { continue }
                    // Newton on the one unknown
                    var v = x
                    for _ in 0..<30 {
                        let (res, j) = tape.jacobian(v)
                        if abs(res[r]) < 1e-12 { break }
                        guard abs(j[r][k]) > 1e-14 else { break }
                        v[k] -= res[r] / j[r][k]
                    }
                    if abs(tape.residuals(v)[r]) < 1e-9 {
                        x = v
                        settled.insert(k)
                        progress = true
                    }
                }
            }
            // a stroke whose start is still a guess starts where the last one ends
            for (a, b) in zip(strokes, strokes.dropFirst()) where !settled.contains(b.x.index) && !settled.contains(b.y.index) {
                let end = a.point(x, at: x[a.size.index])
                x[b.x.index] = end.x
                x[b.y.index] = end.y
            }
        }
        for (u, v) in zip(unknowns, x) { u.value = v }
    }

    static func unknowns(_ node: Node) -> [Unknown] {
        var seen = Set<ObjectIdentifier>(), out: [Unknown] = []
        var stack = [node]
        while let n = stack.popLast() {
            guard seen.insert(ObjectIdentifier(n)).inserted else { continue }
            if case .unknown(let u) = n.op { out.append(u) }
            stack += n.inputs
        }
        return out
    }

    // What is still free, in words: the whole outline sliding or turning, then the sizes no rule decides
    private func freedom(_ rows: [[Double]], _ unknowns: [Unknown], _ scale: [Double], ways: Int) -> String {
        let n = unknowns.count
        func moves(_ v: [Double]) -> Bool {
            let size = v.reduce(0) { $0 + $1 * $1 }.squareRoot()
            return rows.allSatisfy { row in abs(zip(row, v).reduce(0) { $0 + $1.0 * $1.1 }) < 1e-7 * size * max(1, row.reduce(0) { $0 + abs($1) }) }
        }
        var slide = [[Double]](repeating: [Double](repeating: 0, count: n), count: 3)
        for s in strokes {
            slide[0][s.x.index] = 1
            slide[1][s.y.index] = 1
            slide[2][s.x.index] = -s.y.value
            slide[2][s.y.index] = s.x.value
            slide[2][s.direction.index] = 1
        }
        let rigid = slide.enumerated().filter { moves($0.element) }
        var words: [String] = []
        let names = ["slide left and right", "slide up and down", "turn"]
        if !rigid.isEmpty {
            var what = rigid.map { names[$0.offset] }
            if what.prefix(2) == names.prefix(2) { what.replaceSubrange(0..<2, with: ["slide in any direction"]) }
            let list = what.count > 1 ? what.dropLast().joined(separator: ", ") + " and " + what.last! : what[0]
            words.append("it can \(list): pin it, like `\(strokes[0].title).start == [0, 0]`" + (rigid.contains { $0.offset == 2 } ? " and a heading" : ""))
        }
        let left = ways - rigid.count
        if left > 0 {
            // pinned in place, what can still change
            let pinned = rows + rigid.map { r in (0..<n).map { r.element[$0] / (scale[$0] * scale[$0]) } }
            var parts: [String] = []
            for k in Solver.analyse(pinned, scale: scale).free {
                let u = unknowns[k]
                guard u.what != "start" || (u.owner === strokes.first && rigid.isEmpty) else { continue }
                let part = "\(u.owner?.title ?? "?") \(u.what)"
                if !parts.contains(part) { parts.append(part) }
            }
            let one = left == 1 ? "1 more rule" : "\(left) more rules"
            words.append(parts.isEmpty ? "\(one) needed" : "\(one) for: " + parts.joined(separator: ", "))
        }
        return "Not fully decided, \(words.joined(separator: "; "))"
    }
}

private func number(_ v: Double) -> String {
    let r = (v * 1000).rounded() / 1000
    return r == r.rounded() ? String(Int(r)) : String(r)
}

// MARK: - The outline

extension Outline {
    /// An outline solved from its rules: what it must be, rather than where each point goes.
    ///
    /// ```swift
    /// Outline {
    ///     let bottom = Line(), right = Line(), top = Line(), left = Line()
    ///     bottom.horizontal; top.horizontal; right.vertical; left.vertical
    ///     bottom.start == [0, 0]
    ///     bottom.length == 30; right.length == 20
    /// }
    /// ```
    ///
    /// Lines and arcs join end to start in the order they are made, and the last one joins the first. Mirrored
    /// across `.y`, the half is drawn from the y axis back to it, on the +x side, and its mirror image closes it.
    public init(mirroredAcross axis: Axis? = nil, @ConstraintBuilder _ rules: () -> [Constraint]) {
        let result = Drawing.draw(mirroredAcross: axis, rules)
        self.init(result.start, result.segments)
        notes = result.notes
        solved = !result.failed
        drawn = result.drawn
    }
}
