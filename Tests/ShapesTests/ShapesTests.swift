import Foundation
import OCCTSwift
import Testing
@testable import Shapes

// `swift test --filter ShapesTests` checks the DSL against OpenCascade. One at a time: OpenCascade
// shares geometry between shapes, and isn't safe to use from several threads at once.
private func near(_ a: Double, _ b: Double, _ tolerance: Double = 1e-3) -> Bool { abs(a - b) < tolerance }
private func extent(_ solid: some Solid) -> Extent? { render(solid).bounds }

@Suite(.serialized) struct ShapesTests {
    @Test func buildingBlocksStandCentredOnTheGround() throws {
        let box = try #require(extent(Box(60, 40, 25)))
        #expect(box.min == SIMD3(-30, -20, 0) && box.max == SIMD3(30, 20, 25))
        let cylinder = try #require(extent(Cylinder(⌀10, h: 4)))
        #expect(near(cylinder.min.x, -5) && near(cylinder.max.z, 4) && near(cylinder.min.z, 0))
        let sphere = try #require(extent(Sphere(r: 3)))
        #expect(near(sphere.min.z, -3) && near(sphere.max.z, 3))
    }

    @Test func stackPutsEachSolidOnTheOneBefore() throws {
        let battery = Stack(.up) {
            Cylinder(⌀33.3, h: 59.4)
            Cylinder(⌀8, h: 2.1)
        }
        let b = try #require(extent(battery))
        #expect(near(b.min.z, 0) && near(b.max.z, 61.5))

        let spaced = try #require(extent(Stack(.right, spacing: 5) { Box(10); Box(10); Box(10) }))
        #expect(near(spaced.min.x, -5) && near(spaced.max.x, 35))

        let down = try #require(extent(Stack(.down) { Box(10); Box(4) }))
        #expect(near(down.min.z, -4) && near(down.max.z, 10))
    }

    @Test func modifiersMoveEverything() throws {
        let moved = try #require(extent(Box(10).offset(x: 5, z: -10)))
        #expect(near(moved.min.x, 0) && near(moved.max.z, 0))
        let turned = try #require(extent(Box(20, 10, 2).rotated(90)))
        #expect(near(turned.max.x, 5) && near(turned.max.y, 10))
    }

    @Test func edgesArePickedByRule() throws {
        let shape = try #require(Box(10).shape)
        func count(_ s: Edges) -> Int { s.select(in: shape).count }
        #expect(count(.all) == 12)
        #expect(count(.vertical) == 4)
        #expect(count(.horizontal) == 8)
        #expect(count(.top) == 4)
        #expect(count([.top, .bottom]) == 8)
        #expect(count(.top.excluding(.front)) == 3)
        #expect(count(.parallel(to: .x).and(.front)) == 2)
    }

    @Test func roundingThatIsTooBigIsReducedNotFatal() {
        let built = Box(10).rounded(6).build()
        #expect(built.parts.count == 1)
        #expect(built.issues.contains { $0.contains("reduced") || $0.contains("left sharp") })
        #expect(Box(10).rounded(1, edges: .vertical).build().issues.isEmpty)
    }

    @Test func hollowLeavesWalls() throws {
        let cup = Box(60, 40, 25).hollow(wall: 2, open: .top)
        let built = cup.build()
        #expect(built.issues.isEmpty)
        let volume = try #require(built["body"]?.volume)
        #expect(near(volume, 60 * 40 * 25 - 56 * 36 * 23, 1))
    }

    @Test func cutOnASideGoesThroughThatWallOnly() throws {
        let open = Box(60, 40, 25).hollow(wall: 2, open: .top)
        let ported = open.cut(on: .front, from: .bottom) { Rectangle(10, 4).at(y: 6) }
        let built = ported.build()
        #expect(built.issues.isEmpty)
        let before = try #require(open.shape?.volume)
        let after = try #require(built["body"]?.volume)
        #expect(near(before - after, 10 * 4 * 2, 1))  // the front wall only, not the back

        let missed = Box(10).cut(on: .front) { Circle(⌀2).at(x: 50) }.build()
        #expect(missed.issues.contains { $0.contains("removed nothing") })
    }

    @Test func failuresBecomeWarnings() {
        let built = Group {
            Box(0)
            Box(10)
        }.build()
        #expect(built.parts.count == 1)
        #expect(built.issues.contains { $0.contains("could not be made") })
    }

    @Test func partsAndGhostsStayApart() {
        let built = Group {
            Box(10).part("base")
            Cylinder(d: 5, h: 20).ghost("pin")
            Shape.box(origin: SIMD3(20, 0, 0), width: 1, height: 1, depth: 1)  // a raw OCCTSwift shape
        }.build()
        #expect(built.parts.map(\.name) == ["body", "base", "pin"])
        #expect(built.printed.map(\.name) == ["body", "base"])
        #expect(built.ghosts.map(\.name) == ["pin"])
    }

    @Test func controlFlowWorksInBuilders() {
        let holes = 3
        let rounded = false
        let solid = Group {
            for i in 0..<holes { Box(2).offset(x: Double(i) * 5) }
            if rounded { Sphere(r: 1) } else { Box(1).offset(z: 10) }
        }
        #expect(render(solid).solids.count == 4)
    }

    @Test func readmeEnclosureBuildsCleanly() throws {
        let enclosure = Box(60, 40, 25)
            .rounded(3, edges: .vertical)
            .hollow(wall: 2, open: .top)
            .cut(on: .front, from: .bottom) {
                Slot(9, 3.5).at(y: 6)
            }
        let built = enclosure.build()
        #expect(built.issues.isEmpty)
        #expect(built["body"]?.solidCount == 1)
    }

    // MARK: - Instant preview

    // the preview places solids with its own sizes, so they must match OpenCascade's
    @Test func previewBoundsMatchTheExactOnes() throws {
        let solids: [any Solid] = [
            Box(60, 40, 25), Cylinder(⌀10, h: 4), Cone(⌀8, ⌀2, h: 5), Sphere(r: 3),
            Stack(.up) { Cylinder(⌀33.3, h: 59.4); Cylinder(⌀8, h: 2.1) },
            Stack(.right, spacing: 5) { Box(10); Cylinder(⌀6, h: 3); Box(10) },
            Box(20, 10, 2).rotated(30), Cylinder(⌀10, h: 20).rotated(90, around: .x).offset(y: 4),
            Box(10).offset(x: 10).mirrored(.x),
            Box(60, 40, 25).rounded(3, edges: .vertical).hollow(wall: 2, open: .top),
        ]
        for solid in solids {
            let exact = try #require(render(solid).bounds)
            let preview = try #require(sketched(solid).bounds)
            #expect((0..<3).allSatisfy { near(exact.min[$0], preview.min[$0], 0.01) && near(exact.max[$0], preview.max[$0], 0.01) },
                    "\(type(of: solid)): exact \(exact.min) \(exact.max), preview \(preview.min) \(preview.max)")
        }
    }

    @Test func previewKeepsPartsAndSaysWhatItCantShow() throws {
        let json = Group {
            Box(30, 20, 5).rounded(1, edges: .top.excluding(.front)).part("base")
            Cylinder(d: 5, h: 20).ghost("pin")
            Shape.box(origin: SIMD3(20, 0, 0), width: 1, height: 1, depth: 1)
        }.previewJSON()
        let tree = try #require(try JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any])
        let parts = try #require(tree["parts"] as? [[String: Any]])
        #expect(parts.map { $0["name"] as? String } == ["body", "base", "pin"])
        #expect(parts.map { $0["opaque"] as? Bool } == [true, false, false])  // the raw shape keeps its mesh
        #expect(parts[2]["ghost"] as? Bool == true)
        #expect((tree["issues"] as? [String])?.count == 2)  // the custom edge rule and the raw shape
    }

    @Test func previewRoundsBoxesAndCylinders() {
        func round(_ s: some Solid) -> SketchNode.Rounding? {
            var k = sketched(s)
            switch k.fused() {
            case .box(_, let r)?, .cylinder(_, _, let r)?, .placed(_, .box(_, let r))?, .placed(_, .cylinder(_, _, let r))?: return r
            default: return nil
            }
        }
        #expect(round(Box(60, 40, 25).rounded(3, edges: .vertical)) == .init(vertical: 3, top: 0, bottom: 0))
        #expect(round(Cylinder(⌀12, h: 2).rounded(1.4, edges: .top)) == .init(vertical: 0, top: 1.4, bottom: 0))
        #expect(round(Cylinder(⌀12, h: 2).offset(z: 5).rotated(180, around: .x).rounded(1, edges: .top)) == .init(vertical: 0, top: 0, bottom: 1))
        #expect(round(Box(10).rounded(2)) == .init(vertical: 2, top: 2, bottom: 2))
    }
}
