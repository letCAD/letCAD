import Foundation
import OCCTSwift
import Testing
@testable import Shapes

// `swift test --filter ShapesTests` checks the DSL against OpenCascade. One at a time: OpenCascade
// shares geometry between shapes, and isn't safe to use from several threads at once.
private func near(_ a: Double, _ b: Double, _ tolerance: Double = 1e-3) -> Bool { abs(a - b) < tolerance }
private func extent(_ solid: some Solid) -> Extent? { render(solid).bounds }
private func volume(_ made: Rendered) -> Double { made.solids.first?.volume ?? -1 }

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

    // MARK: - Outlines, cables and threads

    // straight sides, one round end and one soft corner
    private func tongue(_ width: Double) -> Outline {
        Outline(from: [0, 0], .line(to: [10, 0]), .arc(through: [10 + width / 2, width / 2], to: [10, width]),
                .curve([6, width], [0, width], to: [0, width / 2]))
    }

    @Test func outlinesAreExtruded() throws {
        let triangle = render(Extruded(Outline([[0, 0], [10, 0], [0, 10]]), h: 4))
        #expect(near(volume(triangle), 200))
        let nut = try #require(extent(Extruded(.regular(6, acrossFlats: 5.5), h: 4)))
        #expect(near(nut.max.y, 2.75) && near(nut.max.x, 2.75 / cos(.pi / 6)) && near(nut.min.z, 0) && near(nut.max.z, 4))
        let slot = try #require(extent(Extruded(Slot(20, 6), h: 3)))
        #expect(near(slot.max.x, 10) && near(slot.max.y, 3) && near(slot.min.z, 0) && near(slot.max.z, 3))
        let curved = try #require(extent(Extruded(tongue(6), h: 2)))
        #expect(near(curved.max.x, 13) && near(curved.max.y, 6) && near(curved.min.x, 0))
    }

    @Test func outlinesCutThroughASide() throws {
        // the same cut as the ready-made profile
        let drawn = render(Box(20).cut(on: .top, depth: 5) { Outline([[-5, -5], [5, -5], [5, 5], [-5, 5]]) })
        let ready = render(Box(20).cut(on: .top, depth: 5) { Rectangle(10, 10) })
        #expect(drawn.issues.isEmpty && volume(drawn) < 8000 && near(volume(drawn), volume(ready)))
    }

    @Test func loftJoinsOutlinesOfTheSameKind() throws {
        let square = { (w: Double) in Outline([[-w, -w], [w, -w], [w, w], [-w, w]]) }
        let pyramid = render(Loft([(z: 10, outline: square(5)), (z: 0, outline: square(10))]))  // in any order
        #expect(pyramid.issues.isEmpty && near(volume(pyramid), 10.0 / 3 * (400 + 100 + 200), 0.1))
        #expect(render(Loft([(z: 0, outline: square(10)), (z: 10, outline: tongue(6))])).issues.count == 1)
        #expect(render(Loft([(z: 0, outline: square(10))])).issues.count == 1)
    }

    @Test func cableFollowsItsPoints() throws {
        let straight = render(Cable(through: [[0, 0, 0], [20, 0, 0]], ⌀2))
        #expect(near(volume(straight), 20 * .pi, 0.01))
        let bent = render(Cable(through: [[0, 0, 0], [20, 0, 0], [20, 0, 15], [20, 12, 15]], ⌀1.7))
        let size = volume(bent)
        #expect(bent.issues.isEmpty && bent.solids.count == 1 && abs(size / (.pi * 0.85 * 0.85 * 47) - 1) < 0.1)
        #expect(render(Cable(through: [[0, 0, 0]], ⌀2)).issues.count == 1)
    }

    // a screw and its hole drawn from the same height line up: nothing of the screw is in the nut
    @Test func threadsFitInEachOther() throws {
        let screw = Cylinder(r: 9.8, h: 12).rotated(75).threaded(core: 9.8, depth: 1, pitch: 2.5, from: 2, to: 10)
        let hole = Cylinder(r: 10, h: 12).rotated(75).threaded(core: 10, depth: 1, pitch: 2.5, from: 1.5, to: 10.5)
        let made = render(screw)
        #expect(made.issues.isEmpty && made.solids.count == 1 && made.solids[0].isValid)
        #expect(near(made.bounds?.max.x ?? 0, 10.8, 0.05))
        let nut = render(Cylinder(r: 14, h: 12).subtracting { hole })
        #expect(nut.issues.isEmpty)
        let both = made.solids[0].intersection(nut.solids[0])
        #expect((both?.volume ?? 0) < 0.01)
    }

    @Test func aThreadThatCantBeMadeLeavesTheCore() throws {
        let r = render(Cylinder(r: 10, h: 12).threaded(core: 10, depth: 0, pitch: 2.5, from: 2, to: 10))
        #expect(r.issues.count == 1 && near(volume(r), .pi * 1200, 0.01))
    }

    @Test func severalRoundingsMeetAtACorner() throws {
        let box = Box(40, 30, 20)
        let r = render(box.rounded([(4, .vertical), (2, .top), (1, .all)]))
        let size = volume(r)
        #expect(r.issues.isEmpty && size < 24000 && size > 22000)
        let none = Edges { _ in false }
        #expect(render(box.rounded([(4, .vertical), (2, none)])).issues.count == 1)
    }

    @Test func seamsBetweenFlushBlocksGo() throws {
        let wall = Group { Box(10); Box(10).offset(x: 10) }
        #expect(render(wall.withoutSeams()).solids.first?.faces().count == 6)
    }

    @Test func onceIsMadeOnce() throws {
        final class Count { var n = 0 }
        let count = Count()
        let shell = Box(10).applying { count.n += 1; return $0 }.once()
        let built = Group {
            shell.subtracting { Cylinder(r: 2, h: 10) }.part("a")
            Box(4).intersecting { shell }.part("b")
        }.build()
        #expect(built.issues.isEmpty && built.printed.count == 2 && count.n == 1)
        #expect(near(built["b"]?.volume ?? -1, 64))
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
            Extruded(tongue(6), h: 4).rotated(90, around: .x), Extruded(.regular(6, acrossFlats: 5.5), h: 4),
            Loft([(z: 0, outline: tongue(6)), (z: 5, outline: tongue(8))]),
            Cable(through: [[0, 0, 0], [0, 0, 9]], ⌀2).offset(y: 3).once(),
            Cable(through: [[0, 0, 0], [20, 0, 0], [20, 0, 15]], ⌀1.7).rotated(30),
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
