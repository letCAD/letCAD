import Foundation

// `Outline { rules }` as the viewer shows it: every line and arc where the solver put it, what is still free, and the
// rules with the ones that disagree. Made for a sketch that can't be solved too, as far as the solver got.
struct DrawnSketch: Equatable, Sendable {
    struct Side: Equatable, Sendable {
        var name, kind: String
        var start: SIMD2<Double>
        var heading: Double  // radians
        var length, curvature: Double
        var free: [String]  // what no rule decides: "start", "direction", "length", "radius"
        var at: CodeLine
    }

    struct Rule: Equatable, Sendable {
        enum State: String, Sendable { case holds, twice, broken }
        var label: String
        var strokes: [Int]  // the sides it is about, from 0
        var state: State
        var at: CodeLine?
    }

    var sides: [Side] = []
    var rules: [Rule] = []
    var ways = 0  // how many more rules would decide all of it
    var mirror: String?
    var notes: [String] = []
    var solved = true

    // one that has nothing to draw, only notes
    init(mirror: Axis?) { self.mirror = mirror.map { "\($0)" } }

    init(_ strokes: [Stroke], x: [Double], free: Set<Int>, ways: Int, mirror: Axis?, rules: [Rule]) {
        self.init(mirror: mirror)
        (self.rules, self.ways) = (rules, ways)
        // JSON has no infinity: a solver that ran off leaves nothing to draw
        guard x.allSatisfy(\.isFinite) else { return }
        sides = strokes.map { s in
            var open: [String] = []
            for u in s.unknowns where free.contains(u.index) && !open.contains(u.what) { open.append(u.what) }
            return Side(name: s.title, kind: s.kind, start: SIMD2(x[s.x.index], x[s.y.index]), heading: x[s.direction.index], length: x[s.size.index],
                        curvature: s.curvatureUnknown.map { x[$0.index] } ?? s.bend.constantValue ?? 0, free: open, at: s.at)
        }
    }

    var json: [String: Any] {
        var j: [String: Any] = [
            "sides": sides.map { s -> [String: Any] in
                ["name": s.name, "kind": s.kind, "start": [s.start.x, s.start.y], "heading": s.heading, "length": s.length, "curvature": s.curvature,
                 "free": s.free, "file": s.at.file, "line": s.at.line, "column": s.at.column]
            },
            "rules": rules.map { r -> [String: Any] in
                var rule: [String: Any] = ["label": r.label, "sides": r.strokes, "state": r.state.rawValue]
                if let at = r.at { (rule["file"], rule["line"], rule["column"]) = (at.file, at.line, at.column) }
                return rule
            },
            "ways": ways, "notes": notes, "solved": solved,
        ]
        if let mirror { j["mirror"] = mirror }
        return j
    }
}

// The sketches a model uses, each once, collected while the preview is made
final class DrawnSketches: @unchecked Sendable {  // used by one thread, while the preview is made
    @TaskLocal static var current: DrawnSketches?

    private(set) var all: [DrawnSketch] = []

    // a loft can have a sketch for every height: this many are enough to look at
    func add(_ sketch: DrawnSketch) {
        if all.count < 24, !all.contains(sketch) { all.append(sketch) }
    }
}
