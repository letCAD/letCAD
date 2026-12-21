import Foundation
import OCCTSwift
import Testing
import LetCAD

// The box with a lid from letCAD Studio's Examples/box, written twice: once with OCCTSwift alone, and once with LetCAD.
// Both must give the same solids. Studio's README quotes the size of each, so keep the two halves in step.

// MARK: LetCAD

private struct LetCADBox: Solid {
    var width = 60.0, depth = 40.0, height = 30.0, wall = 2.0, corner = 3.0

    var body: some Solid {
        Box(width + 2 * wall, depth + 2 * wall, height + wall)
            .rounded(corner, edges: .vertical)
            .subtracting { Box(width, depth, height + 1).offset(z: wall) }
            .offset(z: -wall)
    }
}

private struct LetCADLid: Solid {
    var box = LetCADBox()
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

// MARK: OCCTSwift alone, the same model as Examples/box without that example's helpers

private struct RawBox {
    var width = 60.0, depth = 40.0, height = 30.0, wall = 2.0, corner = 3.0

    func body() -> Shape? {
        let (w, d) = (width / 2 + wall, depth / 2 + wall)
        guard var outside = Shape.box(origin: SIMD3(-w, -d, -wall), width: 2 * w, height: 2 * d, depth: height + wall) else { return nil }
        if corner > 0 {
            let vertical = outside.edges().filter { edge in
                edge.points(count: 9).allSatisfy { abs($0.x) > w - 0.01 && abs($0.y) > d - 0.01 }
            }
            guard let rounded = outside.filleted(edges: vertical, radius: corner) else { return nil }
            outside = rounded
        }
        guard let inside = Shape.box(origin: SIMD3(-width / 2, -depth / 2, 0), width: width, height: depth, depth: height + 1) else { return nil }
        return outside - inside
    }
}

private struct RawLid {
    var height = 3.0, gap = 0.2, label = 1.0, plug = 3.0

    func build(_ s: RawBox) -> Shape? {
        let (w, d) = (s.width / 2 + s.wall, s.depth / 2 + s.wall)
        guard let top = Shape.box(origin: SIMD3(-w, -d, s.height), width: 2 * w, height: 2 * d, depth: height),
              let inner = Shape.box(origin: SIMD3(-s.width / 2 + gap, -s.depth / 2 + gap, s.height - plug),
                                    width: s.width - 2 * gap, height: s.depth - 2 * gap, depth: plug),
              let lid = top + inner else { return nil }
        guard label > 0.5 else { return lid }
        guard let recess = Shape.box(origin: SIMD3(-s.width / 3, -s.depth / 4, s.height + height - 0.6),
                                     width: s.width * 2 / 3, height: s.depth / 2, depth: 1.6) else { return nil }
        return lid - recess
    }
}

// MARK: the check

@Suite(.serialized) struct SameBoxTests {
    @Test(arguments: [(3.0, 1.0), (0.0, 0.0), (8.0, 1.0)])
    func bothWaysGiveTheSameBox(corner: Double, label: Double) throws {
        let raw = RawBox(corner: corner)
        let rawBody = try #require(raw.body())
        let rawLid = try #require(RawLid(label: label).build(raw))

        let box = LetCADBox(corner: corner)
        let built = Group {
            box.part("box")
            LetCADLid(box: box, label: label).part("lid")
        }.build()
        #expect(built.issues.isEmpty)

        for (name, made) in [("box", rawBody), ("lid", rawLid)] {
            let a = try #require(made.volume), b = try #require(built[name]?.volume)
            #expect(abs(a - b) < 0.01 * a / 100, "\(name): \(a) vs \(b) mm³")
            let ea = try #require(made.bounds), eb = try #require(built[name]?.bounds)
            #expect(far(ea.min, eb.min) < 1e-3 && far(ea.max, eb.max) < 1e-3, "\(name) bounds")
        }
    }
}

private func far(_ a: SIMD3<Double>, _ b: SIMD3<Double>) -> Double { ((a - b) * (a - b)).sum().squareRoot() }
