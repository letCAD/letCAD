import Foundation
import OCCTSwift
import Testing
import Shapes

// The box with a lid from Examples/box, written twice: once with OCCTSwift directly, as that example does, and once
// with Shapes. Both must give the same solids. The README quotes the size of each, so keep the two halves in step.

// MARK: Shapes

private struct ShapesBox: Solid {
    var width = 60.0, depth = 40.0, height = 30.0, wall = 2.0, corner = 3.0

    var body: some Solid {
        Box(width + 2 * wall, depth + 2 * wall, height + wall)
            .rounded(corner, edges: .vertical)
            .subtracting { Box(width, depth, height + 1).offset(z: wall) }
            .offset(z: -wall)
    }
}

private struct ShapesLid: Solid {
    var box = ShapesBox()
    var height = 3.0, gap = 0.2, label = 1.0, plug = 3.0

    var body: some Solid {
        Stack(.down) {
            Box(box.width + 2 * box.wall, box.depth + 2 * box.wall, height)
            Box(box.width - 2 * gap, box.depth - 2 * gap, plug)
        }
        .subtracting {
            if label > 0.5 { Box(box.width * 2 / 3, box.depth / 2, 1.6).offset(z: height - 0.6) }
        }
        .offset(z: box.height)
    }
}

// MARK: OCCTSwift directly, from Examples/box/Sources/box/Model.swift and the helpers it uses in Geometry.swift

private typealias Point = SIMD3<Double>

private struct BuildError: Error {
    let step: String
    init(_ step: String) { self.step = step }
}

private func need<T>(_ value: T?, _ step: String) throws -> T {
    guard let value else { throw BuildError(step) }
    return value
}

private func box(_ a: Point, _ b: Point) throws -> Shape {
    try need(Shape.box(origin: a, width: b.x - a.x, height: b.y - a.y, depth: b.z - a.z), "box")
}

private func cut(_ body: Shape, _ tools: [Shape], _ step: String) throws -> Shape {
    var result = body
    var before = try need(body.volume, "\(step) volume")
    for (i, tool) in tools.enumerated() {
        let next = try need(result - tool, "\(step) \(i + 1)")
        guard let after = next.volume, after < before - 0.01 else { throw BuildError("\(step) \(i + 1) removed nothing") }
        (result, before) = (next, after)
    }
    return result
}

private func join(_ a: Shape, _ b: Shape, _ step: String) throws -> Shape {
    let result = try need(a + b, step)
    guard let before = a.volume, let after = result.volume, after > before + 0.01 else { throw BuildError("\(step) added nothing") }
    return result
}

private func edges(_ shape: Shape, where test: (Point) -> Bool) -> [Edge] {
    shape.edges().filter { edge in
        let points = edge.points(count: 9)
        return !points.isEmpty && points.allSatisfy(test)
    }
}

private func fillet(_ shape: Shape, _ edges: [Edge], _ radius: Double, _ name: String, _ notes: inout [String]) -> Shape {
    guard radius > 0.05 else { return shape }
    for scale in [1, 0.75, 0.5] where !edges.isEmpty {
        if let done = shape.filleted(edges: edges, radius: radius * scale), done.isValid, done.solidCount == 1 {
            if scale < 1 { notes.append("\(name) rounding reduced to \(radius * scale) mm") }
            return done
        }
    }
    notes.append("\(name) rounding failed (\(edges.count) edges)")
    return shape
}

private struct RawBox {
    var width = 60.0, depth = 40.0, height = 30.0, wall = 2.0, corner = 3.0

    func body(_ notes: inout [String]) throws -> Shape {
        let (w, d) = (width / 2 + wall, depth / 2 + wall)
        let outside = try box(Point(-w, -d, -wall), Point(w, d, height))
        let rounded = fillet(outside, edges(outside) { abs($0.x) > w - 0.01 && abs($0.y) > d - 0.01 }, corner, "corner", &notes)
        return try cut(rounded, [box(Point(-width / 2, -depth / 2, 0), Point(width / 2, depth / 2, height + 1))], "inside")
    }
}

private struct RawLid {
    var height = 3.0, gap = 0.2, label = 1.0, plug = 3.0

    func build(_ s: RawBox) throws -> Shape {
        let (w, d) = (s.width / 2 + s.wall, s.depth / 2 + s.wall)
        let top = try box(Point(-w, -d, s.height), Point(w, d, s.height + height))
        let inner = try box(Point(-s.width / 2 + gap, -s.depth / 2 + gap, s.height - plug), Point(s.width / 2 - gap, s.depth / 2 - gap, s.height))
        let lid = try join(top, inner, "lid")
        guard label > 0.5 else { return lid }
        let recess = try box(Point(-s.width / 3, -s.depth / 4, s.height + height - 0.6), Point(s.width / 3, s.depth / 4, s.height + height + 1))
        return try cut(lid, [recess], "label recess")
    }
}

// MARK: the check

@Suite(.serialized) struct SameBoxTests {
    @Test(arguments: [(3.0, 1.0), (0.0, 0.0), (8.0, 1.0)])
    func bothWaysGiveTheSameBox(corner: Double, label: Double) throws {
        var notes: [String] = []
        let raw = RawBox(corner: corner)
        let rawBody = try raw.body(&notes)
        let rawLid = try RawLid(label: label).build(raw)

        let box = ShapesBox(corner: corner)
        let built = Group {
            box.part("box")
            ShapesLid(box: box, label: label).part("lid")
        }.build()
        #expect(built.issues.isEmpty && notes.isEmpty)

        for (name, made) in [("box", rawBody), ("lid", rawLid)] {
            let a = try #require(made.volume), b = try #require(built[name]?.volume)
            #expect(abs(a - b) < 0.01 * a / 100, "\(name): \(a) vs \(b) mm³")
            let ea = try #require(made.bounds), eb = try #require(built[name]?.bounds)
            #expect(far(ea.min, eb.min) < 1e-3 && far(ea.max, eb.max) < 1e-3, "\(name) bounds")
        }
    }
}

private func far(_ a: SIMD3<Double>, _ b: SIMD3<Double>) -> Double { ((a - b) * (a - b)).sum().squareRoot() }
