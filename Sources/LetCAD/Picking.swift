import Foundation
import OCCTSwift

/// A click on the model in the viewer, turned into an edge rule to write in the code.
///
/// The runner builds the clicked part once with the click's call site armed: the edge step written there (a
/// `.fillet` or `.chamfer`) keeps the solid it was given and stops, and four marks travel on with that solid
/// through every later move, so the click, made on the finished part, can be taken back to where the step saw it.
/// There the nearest edge, or the edges round the nearest face, are the ones meant, and the rule written is the
/// shortest one made of the usual words (`.top`, `.vertical`, `.circles`, `.new`, `.of("tag")`, `.at(.top)`…)
/// that takes exactly those edges: a rule about what the edges are, so it still takes them when the sizes change.
public enum Picking {
    /// This library's own files, whichever checkout it was compiled from: the viewer reads its names from them, for completion.
    public static let sources = URL(fileURLWithPath: #filePath).deletingLastPathComponent()

    struct Request: Decodable {
        let file: String?  // the edge step's file name and line; without them, the part as it is made
        let line: Int?
        let part: String
        let points: [[Double]]  // on the part, in its own coordinates: the click, and any added to it
        let reach: Double  // how far from an edge a click still means that edge, in mm
        let makes: Bool?  // which line made the face clicked, instead of an edge rule, see Tracing
    }

    // the solid an armed edge step was given
    struct Capture {
        let shape: Shape
        let before: Shape?
        let tags: [Tag]
        let off: Int  // lines between the call and the line asked about
    }

    final class State {
        let request: Request
        var captures: [Capture] = []
        init(_ request: Request) { self.request = request }
    }

    // set only while the runner answers a click, one at a time
    nonisolated(unsafe) static var state: State?
    static var isActive: Bool { state != nil }

    // An edge step at this file and line keeps what it was given, and is done: true when it should return at once.
    // The line can be off by a few, for a call written over several lines.
    @discardableResult
    static func capture(_ r: inout Rendered, _ file: String, _ line: Int) -> Bool {
        guard let state, let name = state.request.file, let asked = state.request.line,
              file.split(separator: "/").last.map(String.init) == name, abs(line - asked) <= 3, let shape = r.fused() else { return false }
        keep(&r, shape, off: abs(line - asked))
        return true
    }

    // a part being named: what is in it so far is in that part, and its shape is what a click without a call site means
    static func capture(_ r: inout Rendered, part: String, _ shape: Shape) {
        guard let state, state.request.makes != true else { return }
        if state.request.file == nil, state.request.part == part { keep(&r, shape, off: 0) }
        for i in r.probes.indices where r.probes[i].part == nil { r.probes[i].part = part }
    }

    private static func keep(_ r: inout Rendered, _ shape: Shape, off: Int) {
        guard let state else { return }
        state.captures.append(Capture(shape: shape, before: r.before, tags: r.tags, off: off))
        let marks = [SIMD3<Double>(0, 0, 0), SIMD3(1, 0, 0), SIMD3(0, 1, 0), SIMD3(0, 0, 1)].compactMap { Shape.vertex(at: $0) }
        r.probes.append(Probe(capture: state.captures.count - 1, marks: marks))
    }

    struct Answer: Encodable {
        var rule = ""  // to write after `edges:`
        var count = 0  // edges it takes now
        var stable = true  // false when only a position rule could be found
        var picked = ""  // "edge", "face" or "edges"
        var edges: [[[Double]]] = []  // what the rule takes, as lines on the part, to show
        var error: String?
    }

    /// The answer to a click, as JSON. `body` makes the model, with the request armed.
    public static func answer(_ json: String, _ body: () -> any Solid) -> String {
        var out = Answer()
        defer { state = nil }
        do {
            let request = try JSONDecoder().decode(Request.self, from: Data(json.utf8))
            let armed = State(request)
            state = armed
            if request.makes == true { return Tracing.answer(request, body) }
            let made = render(body())
            out = solve(request, armed.captures, made.probes)
        } catch {
            out.error = "\(error)"
        }
        return String(decoding: (try? JSONEncoder().encode(out)) ?? Data(), as: UTF8.self)
    }

    static func solve(_ request: Request, _ captures: [Capture], _ probes: [Probe]) -> Answer {
        var out = Answer()
        let site = request.file.map { "\($0), line \(request.line ?? 0)" } ?? "the \(request.part) part"
        let points = request.points.filter { $0.count == 3 }.map { SIMD3($0[0], $0[1], $0[2]) }
        guard let first = points.first else { out.error = "No point was clicked"; return out }
        // the copies of the step that ended up in the clicked part, the one nearest the click
        let mine = probes.filter { $0.part == request.part }
        let frames = (mine.isEmpty ? probes : mine).compactMap { p in p.frame.map { (captures[p.capture], $0) } }
        guard !frames.isEmpty else {
            out.error = captures.isEmpty ? "No rounding or chamfer at \(site) was made, save the file and let it build first" : "\(site) isn't in the \(request.part) part"
            return out
        }
        let exact = frames.contains { $0.0.off == 0 } ? frames.filter { $0.0.off == 0 } : frames
        let near = exact.map { pair -> (Capture, Frame, Double) in
            let vertex = Shape.vertex(at: pair.1.local(first))
            return (pair.0, pair.1, vertex.flatMap { pair.0.shape.minDistance(to: $0) } ?? .infinity)
        }
        guard let best = near.min(by: { $0.2 < $1.2 }) else { return out }
        let (capture, frame) = (best.0, best.1)

        let shape = capture.shape
        let all = shape.edges()
        let seen = Edges.seen(in: shape, before: capture.before, tags: capture.tags)
        guard !all.isEmpty, all.count == seen.count else { out.error = "The solid at \(site) has no edges"; return out }
        var target = [Bool](repeating: false, count: all.count)
        var kinds = Set<String>()
        let faces = shape.faces()
        for point in points.map(frame.local) {
            let distances = all.map { $0.distance(to: point) ?? .infinity }
            if let nearest = distances.indices.min(by: { distances[$0] < distances[$1] }), distances[nearest] <= request.reach {
                target[nearest] = true
                kinds.insert("edge")
                continue
            }
            // inside a face: the edges round it, without the seam of a round face
            guard let vertex = Shape.vertex(at: point) else { continue }
            let gaps = faces.map { vertex.distance(to: $0)?.distance ?? .infinity }
            guard let index = gaps.indices.min(by: { gaps[$0] < gaps[$1] }) else { continue }
            let face = faces[index]
            for (i, edge) in all.enumerated() where !edge.isSeam(on: face) {
                let middle = seen[i].points[seen[i].points.count / 2]
                if let on = face.project(point: middle), on.distance < Edges.tolerance * 10, face.classify(point: middle, tolerance: Edges.tolerance * 10) != .outside {
                    target[i] = true
                }
            }
            kinds.insert("face")
        }
        guard target.contains(true) else { out.error = "No edge there"; return out }
        let names = Set(capture.tags.map(\.name)).sorted()
        let found = Synthesis(seen, names: names, hasNew: capture.before != nil).rule(for: target)
        out.rule = found.code
        out.stable = found.stable
        out.count = found.mask.filter { $0 }.count
        out.picked = points.count > 1 || kinds.count > 1 ? "edges" : kinds.first ?? "edge"
        out.edges = zip(all, found.mask).filter { $0.1 }.map { pair in
            let edge = pair.0
            return edge.points(count: edge.curveType == .line ? 2 : 32).map(frame.world).map { [$0.x, $0.y, $0.z] }
        }
        return out
    }
}

// Where an armed step's solid went: four points that move with it
struct Probe {
    let capture: Int
    var marks: [Shape]  // the step's origin and one along each of its axes
    var part: String?  // the part it ended up in

    func moved(_ change: (Shape) -> Shape?) -> Probe {
        var p = self
        p.marks = marks.map { change($0) ?? $0 }
        return p
    }

    var frame: Frame? {
        let points = marks.compactMap { $0.vertices().first }
        guard points.count == 4 else { return nil }
        return Frame(origin: points[0], axes: (points[1] - points[0], points[2] - points[0], points[3] - points[0]))
    }
}

// a move, turn or mirror, from the step's coordinates to the part's
struct Frame {
    let origin: SIMD3<Double>
    let axes: (SIMD3<Double>, SIMD3<Double>, SIMD3<Double>)

    func world(_ p: SIMD3<Double>) -> SIMD3<Double> { origin + axes.0 * p.x + axes.1 * p.y + axes.2 * p.z }

    // the axes stay square and one long, so going back is the transpose
    func local(_ p: SIMD3<Double>) -> SIMD3<Double> {
        let d = p - origin
        return SIMD3((d * axes.0).sum(), (d * axes.1).sum(), (d * axes.2).sum())
    }
}

// The shortest rule, written with the usual words, that takes exactly the edges asked for
struct Synthesis {
    struct Term {
        let code: String
        let mask: Bits
        let cost: Double  // words in it; `.at` and `.excluding` cost a little more than a word, so a word is used if one fits
    }

    let edges: [Edges.Edge]
    let words: [Term]

    init(_ edges: [Edges.Edge], names: [String], hasNew: Bool) {
        self.edges = edges
        // what an edge belongs to says the most, then where it is, then which way it goes and what it is
        var rules: [(String, Edges)] = names.map { (".of(\(literal($0)))", Edges.of($0)) }
        if hasNew { rules.append((".new", .new)) }
        rules += [(".top", .top), (".bottom", .bottom), (".front", .front), (".back", .back), (".left", .left), (".right", .right),
                  (".vertical", .vertical), (".horizontal", .horizontal), (".parallel(to: .x)", .parallel(to: .x)),
                  (".parallel(to: .y)", .parallel(to: .y)), (".circles", .circles), (".straight", .straight), (".curved", .curved)]
        var seen = Set<Bits>()
        var words: [Term] = []
        for (code, rule) in rules {
            let mask = Bits(rule.choose(edges))
            // nothing, everything, or the same edges as a word before it
            guard !mask.isEmpty, mask.count < edges.count, seen.insert(mask).inserted else { continue }
            words.append(Term(code: code, mask: mask, cost: 1))
        }
        self.words = words
    }

    func rule(for wanted: [Bool]) -> (code: String, mask: [Bool], stable: Bool) {
        let target = Bits(wanted)
        if target.count == edges.count { return (".all", wanted, true) }
        if let one = exact(target) { return (one.code, one.mask.bools(edges.count), true) }
        // several rules side by side, each taking only edges asked for
        var left = target
        var parts: [Term] = []
        while !left.isEmpty, parts.count < 4, let i = left.first, let best = widest(containing: i, within: target, left: left) {
            parts.append(best)
            left = left.subtracting(best.mask)
        }
        var mask = parts.reduce(Bits(count: edges.count)) { $0.union($1.mask) }
        var codes = parts.map(\.code)
        // what no word can say: where it is now, which won't follow the sizes
        let stable = left.isEmpty
        for i in left.indices where codes.count < 8 {
            codes.append(position(edges[i]))
            mask.insert(i)
        }
        let code = codes.count == 1 ? codes[0] : "[" + codes.joined(separator: ", ") + "]"
        return (code, mask.bools(edges.count), stable)
    }

    // the cheapest rule taking exactly these edges, from up to three words that take them all, one that takes none
    // of them left out, and `.at(side)` to keep the furthest
    private func exact(_ target: Bits) -> Term? {
        var best: Term?
        func consider(_ t: Term) {
            if t.mask == target, t.cost < best?.cost ?? .infinity { best = t }
        }
        for t in candidates(containing: target) {
            consider(t)
            if t.cost < 4, t.mask != target { for at in furthest(t) { consider(at) } }
        }
        return best
    }

    // rules taking all of `target`, and maybe more
    private func candidates(containing target: Bits) -> [Term] {
        let over = words.filter { target.isSubset(of: $0.mask) }
        let apart = words.filter { $0.mask.intersection(target).isEmpty }
        var out = over
        for (i, a) in over.enumerated() {
            for b in over[(i + 1)...] {
                let ab = a.mask.intersection(b.mask)
                guard ab != a.mask, ab != b.mask else { continue }
                out.append(Term(code: "\(a.code).and(\(b.code))", mask: ab, cost: 2))
            }
        }
        for (i, a) in over.enumerated() {
            for (j, b) in over.enumerated() where j > i {
                for c in over[(j + 1)...] {
                    let abc = a.mask.intersection(b.mask).intersection(c.mask)
                    guard abc != a.mask.intersection(b.mask), abc != a.mask.intersection(c.mask), abc != b.mask.intersection(c.mask) else { continue }
                    out.append(Term(code: "\(a.code).and(\(b.code)).and(\(c.code))", mask: abc, cost: 3))
                }
            }
        }
        let bases = out.filter { $0.cost < 3 }
        for base in bases {
            for b in apart {
                let left = base.mask.subtracting(b.mask)
                guard left != base.mask else { continue }
                out.append(Term(code: "\(base.code).excluding(\(b.code))", mask: left, cost: base.cost + 1.2))
            }
        }
        return out
    }

    // the same rule, keeping only its edges furthest one way
    private func furthest(_ t: Term) -> [Term] {
        let bools = t.mask.bools(edges.count)
        return Side.allCases.compactMap { side in
            let mask = Bits(Edges(all: { _ in bools }).at(side).choose(edges))
            return mask == t.mask || mask.isEmpty ? nil : Term(code: "\(t.code).at(.\(side))", mask: mask, cost: t.cost + 1.1)
        }
    }

    // the rule taking the most of the edges still left, and nothing that wasn't asked for
    private func widest(containing i: Int, within target: Bits, left: Bits) -> Term? {
        let one = Bits(indices: [i], count: edges.count)
        var options = candidates(containing: one).filter { $0.mask.isSubset(of: target) }
        options += options.filter { $0.cost < 4 }.flatMap(furthest).filter { $0.mask.isSubset(of: target) && $0.mask.contains(i) }
        return options.max { a, b in
            let (na, nb) = (a.mask.intersection(left).count, b.mask.intersection(left).count)
            return na != nb ? na < nb : a.cost > b.cost
        }
    }

    private func position(_ edge: Edges.Edge) -> String {
        let low = edge.points.reduce(SIMD3(repeating: Double.infinity)) { pointwiseMin($0, $1) }
        let high = edge.points.reduce(SIMD3(repeating: -Double.infinity)) { pointwiseMax($0, $1) }
        func range(_ a: Double, _ b: Double) -> String { "\(number((a * 100).rounded(.down) / 100 - 0.01))...\(number((b * 100).rounded(.up) / 100 + 0.01))" }
        return ".within(x: \(range(low.x, high.x)), y: \(range(low.y, high.y)), z: \(range(low.z, high.z)))"
    }
}

private func number(_ value: Double) -> String {
    let text = String(format: "%.2f", value).replacing(/\.?0+$/, with: "")
    return text == "-0" ? "0" : text
}

private func literal(_ text: String) -> String {
    "\"" + text.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\""
}

// a set of edges by index, small and quick to compare
struct Bits: Hashable {
    private(set) var words: [UInt64]

    init(count: Int) { words = Array(repeating: 0, count: (count + 63) / 64) }

    init(_ bools: [Bool]) {
        self.init(count: bools.count)
        for (i, on) in bools.enumerated() where on { insert(i) }
    }

    init(indices: [Int], count: Int) {
        self.init(count: count)
        for i in indices { insert(i) }
    }

    mutating func insert(_ i: Int) { words[i / 64] |= 1 << UInt64(i % 64) }
    func contains(_ i: Int) -> Bool { words[i / 64] & (1 << UInt64(i % 64)) != 0 }
    var isEmpty: Bool { words.allSatisfy { $0 == 0 } }
    var count: Int { words.reduce(0) { $0 + $1.nonzeroBitCount } }
    var first: Int? { indices.first }
    var indices: [Int] { (0..<words.count * 64).filter(contains) }

    func intersection(_ o: Bits) -> Bits { var b = self; b.words = zip(words, o.words).map { $0 & $1 }; return b }
    func union(_ o: Bits) -> Bits { var b = self; b.words = zip(words, o.words).map { $0 | $1 }; return b }
    func subtracting(_ o: Bits) -> Bits { var b = self; b.words = zip(words, o.words).map { $0 & ~$1 }; return b }
    func isSubset(of o: Bits) -> Bool { zip(words, o.words).allSatisfy { $0 & ~$1 == 0 } }
    func bools(_ count: Int) -> [Bool] { (0..<count).map(contains) }
}
