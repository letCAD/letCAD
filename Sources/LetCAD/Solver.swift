import Foundation

// The numbers behind `Outline { … }`: unknowns, the expressions made of them, and a Newton solver that finds
// the unknowns that make every constraint hold. Pure Swift, no geometry kernel: a sketch of tens of
// constraints solves in well under a millisecond, so it can run on every slider move.

// MARK: - Unknowns and expressions

// A number the solver finds, with the value it starts from
final class Unknown {
    enum Kind { case length, angle, curvature }
    let kind: Kind
    let what: String  // for messages: "start x", "direction"
    weak var owner: Stroke?
    var value: Double
    var index = -1

    init(_ kind: Kind, _ what: String, _ value: Double) { (self.kind, self.what, self.value) = (kind, what, value) }
}

// A node of an expression; shared nodes are computed once
final class Node {
    enum Op {
        case constant(Double)
        case unknown(Unknown)
        case add, subtract, multiply, divide, negate
        case sin, cos, sinc, sqrt, abs
    }
    let op: Op
    let inputs: [Node]

    init(_ op: Op, _ inputs: [Node] = []) { (self.op, self.inputs) = (op, inputs) }

    static func constant(_ v: Double) -> Node { Node(.constant(v)) }

    var constantValue: Double? { if case .constant(let v) = op { v } else { nil } }

    static func + (a: Node, b: Node) -> Node {
        if a.constantValue == 0 { return b }
        if b.constantValue == 0 { return a }
        if let x = a.constantValue, let y = b.constantValue { return .constant(x + y) }
        return Node(.add, [a, b])
    }
    static func - (a: Node, b: Node) -> Node {
        if b.constantValue == 0 { return a }
        if let x = a.constantValue, let y = b.constantValue { return .constant(x - y) }
        return Node(.subtract, [a, b])
    }
    static func * (a: Node, b: Node) -> Node {
        if a.constantValue == 0 || b.constantValue == 0 { return .constant(0) }
        if a.constantValue == 1 { return b }
        if b.constantValue == 1 { return a }
        if let x = a.constantValue, let y = b.constantValue { return .constant(x * y) }
        return Node(.multiply, [a, b])
    }
    static func / (a: Node, b: Node) -> Node {
        if b.constantValue == 1 { return a }
        if let x = a.constantValue, let y = b.constantValue, y != 0 { return .constant(x / y) }
        return Node(.divide, [a, b])
    }
    static prefix func - (a: Node) -> Node {
        if let x = a.constantValue { return .constant(-x) }
        return Node(.negate, [a])
    }
    func apply(_ op: Op) -> Node {
        if let x = constantValue {
            switch op {
            case .sin: return .constant(sin(x))
            case .cos: return .constant(cos(x))
            case .sinc: return .constant(Node.sinc(x).value)
            case .sqrt: return .constant(x.squareRoot())
            case .abs: return .constant(Swift.abs(x))
            default: break
            }
        }
        return Node(op, [self])
    }

    // sin(x) / x and its slope, without dividing by zero
    static func sinc(_ x: Double) -> (value: Double, slope: Double) {
        if Swift.abs(x) < 1e-4 {
            let x2 = x * x
            return (1 - x2 / 6 + x2 * x2 / 120, -x / 3 + x * x2 / 30)
        }
        let (s, c) = (sin(x), cos(x))
        return (s / x, (x * c - s) / (x * x))
    }
}

// MARK: - The expressions, flattened to run fast

// Every expression of a sketch in one list, each node after its inputs, so values are one pass forward and
// slopes one pass back
struct Tape {
    private enum Step {
        case constant(Double)
        case unknown(Int)
        case unary(Node.Op, Int)
        case binary(Node.Op, Int, Int)
    }
    private var steps: [Step] = []
    private var slot: [ObjectIdentifier: Int] = [:]
    private(set) var outputs: [Int] = []
    let count: Int  // unknowns

    init(_ roots: [Node], unknowns: Int) {
        count = unknowns
        outputs = roots.map { add($0) }
    }

    private mutating func add(_ node: Node) -> Int {
        if let i = slot[ObjectIdentifier(node)] { return i }
        let step: Step
        switch node.op {
        case .constant(let v): step = .constant(v)
        case .unknown(let u): step = .unknown(u.index)
        case .add, .subtract, .multiply, .divide: step = .binary(node.op, add(node.inputs[0]), add(node.inputs[1]))
        default: step = .unary(node.op, add(node.inputs[0]))
        }
        steps.append(step)
        slot[ObjectIdentifier(node)] = steps.count - 1
        return steps.count - 1
    }

    func values(_ x: [Double]) -> [Double] {
        var v = [Double](repeating: 0, count: steps.count)
        for (i, step) in steps.enumerated() {
            switch step {
            case .constant(let c): v[i] = c
            case .unknown(let k): v[i] = x[k]
            case .binary(let op, let a, let b):
                switch op {
                case .add: v[i] = v[a] + v[b]
                case .subtract: v[i] = v[a] - v[b]
                case .multiply: v[i] = v[a] * v[b]
                default: v[i] = v[a] / v[b]
                }
            case .unary(let op, let a):
                switch op {
                case .negate: v[i] = -v[a]
                case .sin: v[i] = sin(v[a])
                case .cos: v[i] = cos(v[a])
                case .sinc: v[i] = Node.sinc(v[a]).value
                case .sqrt: v[i] = v[a].squareRoot()
                default: v[i] = abs(v[a])
                }
            }
        }
        return v
    }

    func residuals(_ x: [Double]) -> [Double] {
        let v = values(x)
        return outputs.map { v[$0] }
    }

    // the residuals, and the slope of each against each unknown, one row per residual
    func jacobian(_ x: [Double]) -> (residuals: [Double], rows: [[Double]]) {
        let v = values(x)
        var rows: [[Double]] = []
        var adjoint = [Double](repeating: 0, count: steps.count)
        for out in outputs {
            for i in 0...out { adjoint[i] = 0 }
            adjoint[out] = 1
            var row = [Double](repeating: 0, count: count)
            for i in stride(from: out, through: 0, by: -1) {
                let g = adjoint[i]
                guard g != 0 else { continue }
                switch steps[i] {
                case .constant: break
                case .unknown(let k): row[k] += g
                case .binary(let op, let a, let b):
                    switch op {
                    case .add: adjoint[a] += g; adjoint[b] += g
                    case .subtract: adjoint[a] += g; adjoint[b] -= g
                    case .multiply: adjoint[a] += g * v[b]; adjoint[b] += g * v[a]
                    default: adjoint[a] += g / v[b]; adjoint[b] -= g * v[a] / (v[b] * v[b])
                    }
                case .unary(let op, let a):
                    switch op {
                    case .negate: adjoint[a] -= g
                    case .sin: adjoint[a] += g * cos(v[a])
                    case .cos: adjoint[a] -= g * sin(v[a])
                    case .sinc: adjoint[a] += g * Node.sinc(v[a]).slope
                    case .sqrt: adjoint[a] += v[i] > 0 ? g / (2 * v[i]) : 0
                    default: adjoint[a] += v[a] >= 0 ? g : -g
                    }
                }
            }
            rows.append(row)
        }
        return (outputs.map { v[$0] }, rows)
    }
}

// MARK: - Solving

struct Solution {
    var x: [Double]
    var residuals: [Double]
    var converged: Bool
    var iterations: Int
}

enum Solver {
    static let tolerance = 1e-10

    // Levenberg-Marquardt, taking the smallest step that fixes the residuals: when the constraints leave some
    // freedom, the unknowns stay as close as they can to where they started. `scale` brings the unknowns to
    // similar sizes, millimetres next to radians.
    static func solve(_ tape: Tape, from start: [Double], scale: [Double], maxIterations: Int = 200) -> Solution {
        let n = start.count
        var u = (0..<n).map { start[$0] / scale[$0] }
        let x = { (u: [Double]) in (0..<n).map { u[$0] * scale[$0] } }
        var r = tape.residuals(x(u))
        var cost = r.reduce(0) { $0 + $1 * $1 }
        guard cost.isFinite else { return Solution(x: start, residuals: r, converged: false, iterations: 0) }
        var lambda = 1e-6
        var iteration = 0
        while iteration < maxIterations {
            if r.allSatisfy({ abs($0) < tolerance }) { return Solution(x: x(u), residuals: r, converged: true, iterations: iteration) }
            iteration += 1
            let (_, rows) = tape.jacobian(x(u))
            let j = rows.map { row in (0..<n).map { row[$0] * scale[$0] } }
            let m = j.count
            // J Jᵀ, then a damped solve for y, and the step Jᵀ y
            var a = [[Double]](repeating: [Double](repeating: 0, count: m), count: m)
            for p in 0..<m {
                for q in p..<m {
                    var s = 0.0
                    for k in 0..<n { s += j[p][k] * j[q][k] }
                    a[p][q] = s
                    a[q][p] = s
                }
            }
            let diagonal = max((0..<m).map { a[$0][$0] }.max() ?? 1, 1e-12)
            var improved = false
            for _ in 0..<30 {
                var damped = a
                for p in 0..<m { damped[p][p] += lambda * diagonal }
                guard let y = choleskySolve(damped, r.map { -$0 }) else {
                    lambda *= 10
                    continue
                }
                var next = u
                for k in 0..<n {
                    var s = 0.0
                    for p in 0..<m { s += j[p][k] * y[p] }
                    next[k] += s
                }
                let nr = tape.residuals(x(next))
                let nc = nr.reduce(0) { $0 + $1 * $1 }
                if nc.isFinite && nc < cost {
                    (u, r, cost) = (next, nr, nc)
                    lambda = max(lambda / 4, 1e-15)
                    improved = true
                    break
                }
                lambda *= 8
            }
            if !improved { break }
        }
        return Solution(x: x(u), residuals: r, converged: r.allSatisfy { abs($0) < tolerance * 100 }, iterations: iteration)
    }

    // a symmetric positive definite system, nil when it isn't
    static func choleskySolve(_ a: [[Double]], _ b: [Double]) -> [Double]? {
        let n = b.count
        var l = [[Double]](repeating: [Double](repeating: 0, count: n), count: n)
        for i in 0..<n {
            for k in 0...i {
                var s = a[i][k]
                for p in 0..<k { s -= l[i][p] * l[k][p] }
                if i == k {
                    guard s > 0, s.isFinite else { return nil }
                    l[i][i] = s.squareRoot()
                } else {
                    l[i][k] = s / l[k][k]
                }
            }
        }
        var y = b
        for i in 0..<n {
            for p in 0..<i { y[i] -= l[i][p] * y[p] }
            y[i] /= l[i][i]
        }
        for i in stride(from: n - 1, through: 0, by: -1) {
            for p in (i + 1)..<n { y[i] -= l[p][i] * y[p] }
            y[i] /= l[i][i]
        }
        return y
    }

    // Which rows add nothing to the ones before them, and which unknowns no row pins down. Rows are taken in
    // order, so a constraint is only called redundant when the ones written before it already decide it.
    static func analyse(_ rows: [[Double]], scale: [Double]) -> (dependent: [Int], free: [Int], rank: Int) {
        let n = scale.count
        var basis: [[Double]] = []
        var dependent: [Int] = []
        for (i, raw) in rows.enumerated() {
            var row = (0..<n).map { raw[$0] * scale[$0] }
            let size = row.reduce(0) { $0 + $1 * $1 }.squareRoot()
            guard size > 1e-12 else {
                dependent.append(i)
                continue
            }
            row = row.map { $0 / size }
            for _ in 0..<2 {  // twice, to keep it orthogonal
                for q in basis {
                    let d = zip(row, q).reduce(0) { $0 + $1.0 * $1.1 }
                    for k in 0..<n { row[k] -= d * q[k] }
                }
            }
            let left = row.reduce(0) { $0 + $1 * $1 }.squareRoot()
            if left < 1e-7 {
                dependent.append(i)
            } else {
                basis.append(row.map { $0 / left })
            }
        }
        // an unknown is free when moving it alone is not fully seen by the rows
        let free = (0..<n).filter { k in 1 - basis.reduce(0) { $0 + $1[k] * $1[k] } > 1e-6 }
        return (dependent, free, basis.count)
    }
}
