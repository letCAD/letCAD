import Foundation
import OCCTSwift
import Testing
@testable import LetCAD

// `swift test --filter LetCADTests` checks the DSL against OpenCascade. One at a time: OpenCascade
// shares geometry between shapes, and isn't safe to use from several threads at once.
private func near(_ a: Double, _ b: Double, _ tolerance: Double = 1e-3) -> Bool { abs(a - b) < tolerance }
private func extent(_ solid: some Solid) -> Extent? { render(solid).bounds }
private func volume(_ made: Rendered) -> Double { made.solids.first?.volume ?? -1 }

@Suite(.serialized) struct LetCADTests {
    @Test func fitsFindOverlapsTouchesAndSmallGaps() throws {
        let built = Group {
            Box(10).part("a")  // -5 to 5
            Box(10).offset(x: 9).part("b")  // 4 to 14: 1 mm into a
            Box(10).offset(x: 19).part("c")  // 14 to 24: on b
            Box(10).offset(x: 29.1).part("d")  // 0.1 mm from c
            Box(10).offset(x: 40).part("e")  // 0.9 mm from d, further than asked
        }.build()
        let fits = built.fits(within: 0.2)
        #expect(fits.count == 3)
        let ab = try #require(fits.first { $0.a == "a" && $0.b == "b" })
        #expect(ab.kind == .overlap && near(ab.volume, 100, 0.01) && ab.common != nil)
        #expect(fits.first { $0.a == "b" && $0.b == "c" }?.kind == .touch)
        let cd = try #require(fits.first { $0.a == "c" && $0.b == "d" })
        #expect(cd.kind == .gap && near(cd.distance, 0.1))
        // a part wholly inside another is all overlap, though their surfaces are apart
        let nested = Group { Box(20).part("case"); Box(4).offset(z: 8).part("board") }.build().fits(within: 0.2)
        #expect(nested.count == 1 && nested[0].kind == .overlap && near(nested[0].volume, 64, 0.01))
    }

    @Test func buildingBlocksStandCentredOnTheGround() throws {
        let box = try #require(extent(Box(60, 40, 25)))
        #expect(box.min == SIMD3(-30, -20, 0) && box.max == SIMD3(30, 20, 25))
        let cylinder = try #require(extent(Cylinder(d: 10, h: 4)))
        #expect(near(cylinder.min.x, -5) && near(cylinder.max.z, 4) && near(cylinder.min.z, 0))
        let sphere = try #require(extent(Sphere(r: 3)))
        #expect(near(sphere.min.z, -3) && near(sphere.max.z, 3))
    }

    @Test func stackPutsEachSolidOnTheOneBefore() throws {
        let battery = Stack(.up) {
            Cylinder(d: 34, h: 59)
            Cylinder(d: 8, h: 2)
        }
        let b = try #require(extent(battery))
        #expect(near(b.min.z, 0) && near(b.max.z, 61))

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
        let built = Box(10).fillet(6).build()
        #expect(built.parts.count == 1)
        #expect(built.issues.contains { $0.contains("reduced") || $0.contains("left sharp") })
        #expect(Box(10).fillet(1, edges: .vertical).build().issues.isEmpty)
    }

    // half the width, where the roundings meet: OpenCascade refuses most of these at exactly that radius
    @Test func aRoundingCanBeHalfTheWidth() throws {
        func arch(_ w: Double, _ h: Double, _ d: Double) -> Modified {
            Arch(w, h: h).extruded(h: d).placed(on: Plane(at: [0, d / 2, 0], facing: .front))
        }
        for (w, h, d) in [(17.0, 8.5, 20.0), (5, 10, 8), (33, 20, 40), (8, 0.5, 12)] {
            let r = w / 2
            let r1 = render(arch(w, h, d).fillet(r, edges: .front.excluding(.bottom)))
            let back = (w * h + .pi * r * r / 2) * (d - r)
            let front = .pi * r * r / 2 * h + .pi * r * r * r / 3  // half a cylinder, and a quarter of a sphere on it
            #expect(r1.issues.isEmpty, "\(r1.issues)")
            #expect(near(volume(r1) / (back + front), 1, 2e-3), "\(w) x \(h): \(volume(r1)), not \(back + front)")
            // what is outside is known to be outside: later cuts depend on it, and it goes wrong before the shape looks wrong
            let shape = try #require(r1.solids.first)
            var wrong = 0
            for i in 0..<20 { for j in 0..<20 { for k in 0..<20 {
                let p = SIMD3((Double(i) + 0.5) / 20 * 2.2 * r - 1.1 * r, (Double(j) + 0.5) / 20 * 1.1 * r - 0.1 * r - d / 2, (Double(k) + 0.5) / 20 * (h + 1.1 * r))
                let up = max(p.z - h, 0), along = max(r - d / 2 - p.y, 0)
                let reach = (p.x * p.x + up * up + along * along).squareRoot() / r
                if abs(reach - 1) > 0.02, (shape.classify(point: p) == .inside) != (reach < 1) { wrong += 1 }
            } } }
            #expect(wrong == 0, "\(w) x \(h): \(wrong) points on the wrong side")
            // a cut across the round end divides it in two
            let block = Box(w, 3 * d, h + w).offset(x: w / 2 + r / 10), arch = arch(w, h, d).fillet(r, edges: .front.excluding(.bottom))
            let halves = volume(render(arch.subtracting { block })) + volume(render(arch.intersecting { block }))
            #expect(near(halves / volume(r1), 1, 1e-6))
            // the steps after it work too: a hole through the tip, and the back rounded
            let after = render(arch.fillet(r / 10, edges: .back.excluding(.bottom))
                .subtracting { Cylinder(d: r / 4, h: 3 * d).rotated(90, around: .x).offset(y: 1.5 * d, z: h) })
            #expect(after.issues.isEmpty && after.solids.first?.isValid == true, "\(after.issues)")
        }
        let ball = render(Box(20).fillet(10))
        #expect(ball.issues.isEmpty && near(volume(ball) / (4000 * .pi / 3), 1, 3e-3))
        #expect(render(Box(17, 40, 30).fillet(8.5, edges: .top)).issues.isEmpty)
        #expect(render(Box(20).fillet([(10, .all)])).issues.isEmpty)
        // more than half still doesn't fit, and says so
        #expect(render(Box(20).fillet(10.1)).issues.count == 1)
    }

    @Test func hollowLeavesWalls() throws {
        let cup = Box(60, 40, 25).hollow(wall: 2, open: .top)
        let built = cup.build()
        #expect(built.issues.isEmpty)
        let volume = try #require(built["body"]?.volume)
        #expect(near(volume, 60.0 * 40 * 25 - 56.0 * 36 * 23, 1))
    }

    // closed all round: a cavity inside, the same wall everywhere
    @Test func hollowWithNoOpenSideLeavesACavity() throws {
        func check(_ solid: some Solid, inside: Double, _ name: String) throws {
            let full = try #require(solid.volume), size = try #require(solid.size)
            let built = solid.hollow(wall: 2).build()
            #expect(built.issues.isEmpty, "\(name): \(built.issues)")
            let shape = try #require(built["body"], "\(name) is empty")
            #expect(shape.isValid && shape.solidCount == 1, "\(name)")
            #expect(near(shape.volume ?? 0, full - inside, 0.5), "\(name): \(shape.volume ?? 0) instead of \(full - inside)")
            #expect(near(length((built.size(of: "body") ?? .zero) - size), 0, 1e-3), "\(name) changed size")
        }
        try check(Box(40, 30, 20), inside: 36 * 26 * 16, "box")
        try check(Cylinder(d: 30, h: 20), inside: .pi * 13 * 13 * 16, "cylinder")
        try check(Sphere(d: 30), inside: 4 / 3 * .pi * 13 * 13 * 13, "sphere")
        // the round corners keep their centres: 3 mm outside is 1 mm inside
        try check(Box(40, 30, 20).fillet(3, edges: .vertical), inside: (36 * 26 - (4 - .pi)) * 16, "box with round corners")
        try check(Cylinder(d: 30, h: 20).subtracting { Cylinder(d: 10, h: 20) }, inside: .pi * (13 * 13 - 7 * 7) * 16, "tube")
        let corner = Extruded(Rectangle(40, 40).subtracting { Rectangle(30, 30).at(x: 10, y: 10) }, h: 20)
        #expect(corner.hollow(wall: 2).build().issues.isEmpty)
        #expect(Box(40, 30, 20).fillet(3).hollow(wall: 2).build().issues.isEmpty)
    }

    // no room for the wall: the solid stays whole and says so, never an empty one or a wrong cavity
    @Test func hollowWithTooThickAWallIsShownFull() throws {
        func check(_ solid: some Solid, wall: Double) throws {
            let full = try #require(solid.volume)
            let built = solid.hollow(wall: wall).build()
            #expect(built.issues.contains { $0.contains("shown full") }, "\(solid) with \(wall) mm walls: \(built.issues)")
            #expect(near(built.volume(of: "body") ?? 0, full, 1e-3))
        }
        try check(Box(40, 30, 20), wall: 10)
        try check(Box(40, 30, 20), wall: 12)
        try check(Cylinder(d: 30, h: 40), wall: 16)
        try check(Sphere(d: 30), wall: 16)
        try check(Cylinder(d: 30, h: 20).subtracting { Cylinder(d: 24, h: 20) }, wall: 2)  // the tube's own wall is 3
        try check(Box(40, 30, 20).fillet(1), wall: 2)  // its corners would turn inside out
        try check(Box(10), wall: 0)
        try check(Box(10), wall: -1)
        // with an open side too: OpenCascade answers with the full solid here
        #expect(Box(40, 30, 20).fillet(1).hollow(wall: 2, open: .top).build().issues.contains { $0.contains("shown full") })
    }

    // a wall check and an STL export put triangles on the shape, which must not change its size
    @Test func sizesStayTheSameOnceMeshed() throws {
        let built = Cylinder(d: 30, h: 20).part("post").build()
        let post = try #require(built["post"])
        let exact = SIMD3<Double>(30, 30, 20)
        #expect(near(length((built.size(of: "post") ?? .zero) - exact), 0, 1e-6))
        #expect(built.walls(of: "post", thinnerThan: 1) != nil)
        #expect(near(length((built.size(of: "post") ?? .zero) - exact), 0, 1e-6), "\(String(describing: built.size(of: "post"))) after a wall check")
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("letcad-\(UUID().uuidString).stl")
        defer { try? FileManager.default.removeItem(at: file) }
        try Exporter.writeSTL(shape: post, to: file, deflection: 0.05)
        #expect(near(length((built.size(of: "post") ?? .zero) - exact), 0, 1e-6), "\(String(describing: built.size(of: "post"))) after an export")
        // an imported STL has triangles only, and is still measured
        let read = try #require(Shape.readSTL(from: file.path))
        #expect(near(length((read.tightBounds.map { $0.max - $0.min } ?? .zero) - exact), 0, 0.1))
    }

    @Test func cutOnASideGoesThroughThatWallOnly() throws {
        let open = Box(60, 40, 25).hollow(wall: 2, open: .top)
        let ported = open.cut(on: .front, from: .bottom) { Rectangle(10, 4).at(y: 6) }
        let built = ported.build()
        #expect(built.issues.isEmpty)
        let before = try #require(open.shape?.volume)
        let after = try #require(built["body"]?.volume)
        #expect(near(before - after, 10 * 4 * 2, 1))  // the front wall only, not the back

        let missed = Box(10).cut(on: .front) { Circle(d: 2).at(x: 50) }.build()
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

    // this file imports OCCTSwift too, whose `Color` it is
    private struct Lid: Solid {
        var color: Color = "#e8994a"
        var body: some Solid { Box(10).adding { Knob().offset(z: 10) } }
    }
    private struct Knob: Solid {
        let color: Color = "#C8553D"
        var body: some Solid { Cylinder(d: 4, h: 5) }
    }
    private struct Plain: Solid {
        var body: some Solid { Box(5) }
    }
    // a String, as Swift reads a color without a type
    private struct Short: Solid {
        let color = "#f2b500"
        var body: some Solid { Box(5) }
    }
    private struct ShortVar: Solid {
        var color = "#5b8ec4"
        var body: some Solid { Box(5) }
    }
    private struct Other: Solid {
        var color = 5.0  // something else called color: left alone
        var body: some Solid { Box(5) }
    }
    private struct Kit: Solid {
        var color: Color = "#111111"
        var body: some Solid {
            Lid().offset(x: 20).part("lid")
            Plain().part("plain")
            Box(3).part("set", color: 0x123456)
            Plain().ghost("bought")
            Knob()
        }
    }

    private func colors(_ solid: some Solid) -> [String: Int] {
        let built = Dictionary(solid.build().parts.compactMap { part in part.color.map { (part.name, $0) } }, uniquingKeysWith: { a, _ in a })
        let read = Dictionary(solid.partColors().map { ($0.name, $0.rgb) }, uniquingKeysWith: { a, _ in a })
        #expect(built == read)  // the same without building
        return built
    }

    @Test func aPartTakesTheColorOfItsStruct() throws {
        #expect(Plain().color == .automatic)
        #expect(colors(Plain().part("plain")) == [:])
        #expect(colors(Other().part("other")) == [:])
        #expect(colors(Short().part("short")) == ["short": 0xf2b500])
        #expect(colors(ShortVar(color: "#00ff00").part("short")) == ["short": 0x00ff00])
        #expect(ShortVar(color: "blue").part("short").build().issues == ["ShortVar: its colour is not written \"#rrggbb\", like \"#e8994a\""])
        #expect(colors(Lid()) == ["body": 0xe8994a])
        #expect(colors(Lid().fillet(1, edges: .bottom).offset(z: 3).part("lid")) == ["lid": 0xe8994a])
        #expect(colors(Lid(color: "#00ff00").part("lid")) == ["lid": 0x00ff00])  // a value of one lid, not of the struct
        #expect(colors(Lid().part("lid", color: 0x123456)) == ["lid": 0x123456])
        #expect(colors(Box(20).subtracting { Lid() }.part("box")) == [:])  // a tool doesn't paint
        #expect(colors(Lid().once().part("lid")) == ["lid": 0xe8994a])
        #expect(colors(Group { Lid().part("lid"); Box(4) }) == ["lid": 0xe8994a])  // it stays with its part

        // inside another struct: what is a part of its own keeps its colour, the rest takes the outer one
        #expect(colors(Kit()) == ["body": 0x111111, "lid": 0xe8994a, "plain": 0x111111, "set": 0x123456])
        let owners = Dictionary(Kit().partColors().map { ($0.name, $0.owner) }, uniquingKeysWith: { a, _ in a })
        #expect(owners == ["body": "Kit", "lid": "Lid", "plain": "Kit", "set": nil])
        #expect(Kit().previewJSON().contains("\"color\":\(0xe8994a)"))
    }

    @Test func theColorModifierPaintsThePartItBecomes() throws {
        let line = #line; let cup = Box(10).subtracting { Box(4).color("#ff0000") }.color("#5b8ec4").part("cup")
        let model = Group {
            cup
            Group { Box(5).part("lid").color("#E8994A"); Box(5).part("clip", color: 0x123456) }.color("#000000")  // set ones stay
            Box(3).color("#aaaaaa").offset(z: 20)  // what isn't a part is the body
            Cylinder(d: 5, h: 20).ghost("pin")
        }
        #expect(colors(model) == ["body": 0xaaaaaa, "cup": 0x5b8ec4, "lid": 0xe8994a, "clip": 0x123456])  // a cut's tool doesn't paint
        let at = Dictionary(model.partColors().map { ($0.name, $0.at) }, uniquingKeysWith: { a, _ in a })
        #expect(at["cup"] == CodeLine(file: "LetCADTests/LetCADTests.swift", line: line, column: 90))  // the "(" of `.color`
        #expect(at["cup"]??.file == "LetCADTests.swift")
        #expect(at["clip"] == .some(nil))

        #expect(colors(Box(5).color("#111111").color("#222222").part("a")) == ["a": 0x111111])  // further in wins
        #expect(colors(Lid().color("#222222").part("lid")) == ["lid": 0xe8994a])
        #expect(colors(Plain().color(.red).part("plain")) == ["plain": 0xff0000])
        let wrong = Box(5).color("blue").part("a").build()
        #expect(wrong.parts.first?.color == nil)
        #expect(wrong.issues.contains { $0.contains("LetCADTests.swift") && $0.contains("#rrggbb") })
    }

    private typealias Material = LetCAD.Material  // OCCTSwift has one too, for how a shape looks
    private struct Shell: Solid {
        let material = Material.petg
        var body: some Solid {
            Box(20)
            Sphere(r: 2).ghost("ball")
            Box(4).material(.abs).part("clip")
            Box(4).part("tab")
        }
    }
    private struct Pack: LetCAD.Assembly {
        let material = Material.asa  // for what has none and isn't a part of its own, so for nothing here
        var body: some LetCAD.Assembly {
            Shell()
            Cylinder(d: 34, h: 61).material(.custom("Cell", stiffness: 2000)).ghost("battery")
            Plain()
        }
    }

    @Test func aPartKnowsWhatItIsMadeOf() throws {
        func made(_ solid: some Solid) -> [String: Material] { Dictionary(solid.partMaterials().map { ($0.name, $0.material) }, uniquingKeysWith: { a, _ in a }) }
        #expect(Plain().material == .unknown && made(Plain().part("plain")) == [:])
        #expect(made(Shell()) == ["body": .petg, "clip": .abs, "tab": .petg])
        #expect(made(Pack()) == ["shell": .petg, "clip": .abs, "tab": .petg, "battery": .custom("Cell", stiffness: 2000)])
        #expect(made(Box(5).material(.pla).material(.abs).part("a")) == ["a": .pla])  // further in wins
        #expect(made(Box(20).subtracting { Shell() }.part("box")) == [:])  // a cut's tool isn't what it's made of
        let line = #line; let cup = Box(10).fillet(1).material(.pla).part("cup")
        #expect(cup.partMaterials() == [PartMaterial(name: "cup", material: .pla, owner: nil, at: CodeLine(file: "LetCADTests/LetCADTests.swift", line: line, column: 63))])
        #expect(Shell().partMaterials().first?.owner == "Shell")
        #expect(near(try #require(cup.volume), try #require(Box(10).fillet(1).volume)))
        #expect(Box(5).material(.custom(stiffness: 0)).part("a").build().issues.count == 1)
        #expect(Material.nylonPA12.code == "nylonPA12" && Material.custom(stiffness: 2000).code == "custom(stiffness: 2000)")
        #expect(Material.custom("My \"foam\"", stiffness: 0.5, strength: 3, poisson: 0.1).code == #"custom("My \"foam\"", stiffness: 0.5, strength: 3, poisson: 0.1)"#)
    }

    @Test func aColorIsWrittenAsHex() {
        #expect(("#E8994a" as Color).rgb == 0xe8994a)
        #expect(Color.red.rgb == 0xff0000)  // OCCTSwift's names work too
        #expect(Color.automatic.rgb == nil)
        for wrong in ["e8994a", "#e899", "#+e8994", "blue", ""] { #expect(Color(stringLiteral: wrong).rgb == nil) }
        let built = Lid(color: "blue").part("lid").build()
        #expect(built.parts.first?.color == nil)
        #expect(built.issues == ["Lid: its colour is not written \"#rrggbb\", like \"#e8994a\""])
        #expect(Lid().part("lid").build().issues.isEmpty)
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
            .fillet(3, edges: .vertical)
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

    @Test func outlineCornersAreRounded() throws {
        let round = { (r: Double) in Outline(from: [0, -5], .corner([8, -5], r: r), .corner([8, 5], r: r), .corner([-8, 5], r: r), .corner([-8, -5], r: r), .line(to: [0, -5])) }
        let made = render(Extruded(round(2), h: 3))
        #expect(made.issues.isEmpty && near(volume(made), 3 * (160 - (4 - .pi) * 4), 0.01))
        #expect(near(volume(render(Extruded(round(0), h: 3))), 480, 0.01))
        // too big for the short sides: made to fit
        let most = render(Extruded(Outline(from: [0, 0], .line(to: [10, 0]), .corner([10, 4], r: 50), .line(to: [0, 4])), h: 1))
        #expect(most.issues.isEmpty && near(volume(most), 40 - (4 - .pi) * 4, 0.01))
        // all of them at once, without a side in two pieces
        let all = Outline(corners: [([-8, -5], r: 2), ([8, -5], r: 2), ([8, 5], r: 2), ([-8, 5], r: 0)])
        #expect(all.segments.count == 7 && near(volume(render(Extruded(all, h: 1))), 160 - (4 - .pi) * 3, 0.01))
        // the corner between a side and an arc stays sharp
        #expect(Outline(from: [0, 0], .corner([10, 0], r: 2), .arc(through: [12, 3], to: [10, 6])).segments.count == 3)
    }

    @Test func thePreviewThinsALoft() throws {
        // a cone in eleven steps needs two; a curved side needs more
        let ring = { (r: Double) in Outline(from: [r, 0], .arc(through: [0, r], to: [-r, 0]), .arc(through: [0, -r], to: [r, 0])).points }
        #expect(thinned((0...10).map { (z: Double($0), points: ring(20 - Double($0))) }).count == 2)
        let dome = (0...40).map { (z: Double($0) / 4, points: ring((400 - Double($0 * $0) / 16).squareRoot())) }
        let less = thinned(dome)
        #expect((3..<20).contains(less.count) && less[0].z == 0 && less.last?.z == 10)
        #expect(Set(less.map(\.points.count)).count == 1)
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
        let straight = render(Cable(through: [[0, 0, 0], [20, 0, 0]], d: 2))
        #expect(near(volume(straight), 20 * .pi, 0.01))
        let bent = render(Cable(through: [[0, 0, 0], [20, 0, 0], [20, 0, 15], [20, 12, 15]], d: 1.7))
        let size = volume(bent)
        #expect(bent.issues.isEmpty && bent.solids.count == 1 && abs(size / (.pi * 0.85 * 0.85 * 47) - 1) < 0.1)
        #expect(render(Cable(through: [[0, 0, 0]], d: 2)).issues.count == 1)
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
        let r = render(box.fillet([(4, .vertical), (2, .top), (1, .all)]))
        let size = volume(r)
        #expect(r.issues.isEmpty && size < 24000 && size > 22000)
        let none = Edges { _ in false }
        #expect(render(box.fillet([(4, .vertical), (2, none)])).issues.count == 1)
        #expect(render(box.fillet([(4, .vertical), (2, none.ifAny)])).issues.isEmpty)
    }

    @Test func anotherRoundingIsTriedWhenOneFails() throws {
        let box = Box(40, 30, 20)
        let r = render(box.fillet(firstOf: [[(16, .vertical)], [(4, .vertical)]]))  // 16 is more than half the width
        #expect(r.issues.isEmpty && near(volume(r), volume(render(box.fillet(4, edges: .vertical))), 0.01))
        let last = render(box.fillet(firstOf: [[(40, .vertical)], [(16, .vertical)]]))  // only the last is made smaller
        #expect(last.issues.count == 1 && near(volume(last), volume(render(box.fillet(12, edges: .vertical))), 0.01))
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
            Box(60, 40, 25), Cylinder(d: 10, h: 4), Cone(d1: 8, d2: 2, h: 5), Sphere(r: 3),
            Stack(.up) { Cylinder(d: 34, h: 59); Cylinder(d: 8, h: 2) },
            Stack(.right, spacing: 5) { Box(10); Cylinder(d: 6, h: 3); Box(10) },
            Box(20, 10, 2).rotated(30), Cylinder(d: 10, h: 20).rotated(90, around: .x).offset(y: 4),
            Box(10).offset(x: 10).mirrored(.x),
            Box(60, 40, 25).fillet(3, edges: .vertical).hollow(wall: 2, open: .top),
            Extruded(tongue(6), h: 4).rotated(90, around: .x), Extruded(.regular(6, acrossFlats: 5.5), h: 4),
            Loft([(z: 0, outline: tongue(6)), (z: 5, outline: tongue(8))]),
            Cable(through: [[0, 0, 0], [0, 0, 9]], d: 2).offset(y: 3).once(),
            Cable(through: [[0, 0, 0], [20, 0, 0], [20, 0, 15]], d: 1.7).rotated(30),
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
            Box(30, 20, 5).fillet(1, edges: .top.excluding(.front)).part("base")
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
        #expect(round(Box(60, 40, 25).fillet(3, edges: .vertical)) == .init(vertical: 3, top: 0, bottom: 0))
        #expect(round(Cylinder(d: 12, h: 2).fillet(1.4, edges: .top)) == .init(vertical: 0, top: 1.4, bottom: 0))
        #expect(round(Cylinder(d: 12, h: 2).offset(z: 5).rotated(180, around: .x).fillet(1, edges: .top)) == .init(vertical: 0, top: 0, bottom: 1))
        #expect(round(Box(10).fillet(2)) == .init(vertical: 2, top: 2, bottom: 2))
    }

    // MARK: - The rest of the DSL

    @Test func aCutOnASideIsAsDeepAsAsked() throws {
        let r = render(Box(20).cut(on: .top, depth: 5) { Rectangle(10, 10) })
        #expect(r.issues.isEmpty && near(volume(r), 8000 - 500, 0.01))
        let through = render(Box(20).cut(on: .front, depth: .all) { Circle(d: 4) })
        #expect(near(volume(through), 8000 - .pi * 4 * 20, 0.05))
    }

    @Test func aCutCanStartBelowTheSurface() throws {
        for side in Side.allCases {
            let solid = Box(20).cut(on: side, start: 3, depth: 4) { Rectangle(10, 6) }
            let r = render(solid)
            #expect(r.issues.isEmpty && near(volume(r), 8000 - 240, 0.01))
            // closed on the outside, open from 3 to 7 mm in
            let shape = try #require(r.solids.first)
            let face = SIMD3(0, 0, 10) + side.normal * 10
            let inside = [1.0, 2.99, 3.01, 6.99, 7.01].map { shape.classify(point: face - side.normal * $0) == .inside }
            #expect(inside == [true, true, false, false, true], "\(side): \(inside)")
            // the instant preview takes the same piece away
            guard case .subtract(_, let tool)? = sketched(solid).solids.first else { Issue.record("no cut in the preview"); continue }
            let b = try #require(tool.bounds(.identity)), i = side.axis.index
            let ends = [b.min[i], b.max[i]].map { abs($0 - face[i]) }.sorted()
            #expect(near(ends[0], 3, 1e-6) && near(ends[1], 7, 1e-6))
        }
        // a pocket thinner than the margin tools have, and one that opens at the bottom
        #expect(near(volume(render(Box(20).cut(on: .top, start: 2, depth: 0.2) { Circle(d: 10) })), 8000 - .pi * 25 * 0.2, 0.01))
        #expect(near(volume(render(Box(20).cut(on: .back, from: .bottom, start: 3, depth: 4) { Rectangle(8, 14).at(y: 7) })), 8000 - 448, 0.01))
        // to the far side, and through a hollow's wall
        #expect(near(volume(render(Box(20).cut(on: .top, start: 5, depth: .all) { Rectangle(10, 10) })), 8000 - 1500, 0.01))
        let box = Box(40, 40, 20).hollow(wall: 2, open: .top), full = volume(render(box))
        #expect(near(volume(render(box.cut(on: .front, start: 0.5) { Rectangle(4, 4) })), full - 24, 0.01))
        // from the surface, it is the cut there always was
        #expect(near(volume(render(Box(20).cut(on: .top, start: 0, depth: 5) { Rectangle(10, 10) })), 7500, 0.01))
    }

    @Test func aCountersinkOpensAtTheSurfaceOfEverySide() throws {
        // ⌀4 opening to ⌀8: the cone is 2 deep, and takes this much more than the hole
        let hole = { (h: Double) in Double.pi * 4 * h }, cone = Double.pi * 2 / 3 * (16 + 8 + 4) - Double.pi * 4 * 2
        func inside(_ r: Rendered, _ side: Side, _ depth: Double, _ out: Double) throws -> Bool {
            let (u, _) = SideFrame.axes(side)
            return try #require(r.solids.first).classify(point: SIMD3(0, 0, 10) + side.normal * (10 - depth) + u * (3 + out)) == .inside
        }
        for side in Side.allCases {
            let solid = Box(20).cut(on: side) { Countersink(d: 4, head: 8).at(x: 3) }, r = render(solid)
            #expect(r.issues.isEmpty && near(volume(r), 8000 - hole(20) - cone, 0.01), "\(side)")
            // 3.5 from the axis: air just under the surface, plastic below the cone
            #expect(try !inside(r, side, 0.3, 3.5) && inside(r, side, 0.7, 3.5) && inside(r, side, 19.7, 3.5), "\(side)")
            // the instant preview takes the same piece away
            guard case .subtract(_, let tool)? = sketched(solid).solids.first else { Issue.record("no cut in the preview"); continue }
            let b = try #require(tool.bounds(.identity)), across = SideFrame.axes(side).v
            #expect(near((b.size * across * across).sum(), 8, 0.05), "\(side)")
        }
        // below the surface the cone starts where the cut does, and it stays whole in a shallow cut
        let sunk = render(Box(20).cut(on: .top, start: 3, depth: 6) { Countersink(d: 4, head: 8).at(x: 3) })
        #expect(sunk.issues.isEmpty && near(volume(sunk), 8000 - hole(6) - cone, 0.01))
        #expect(try inside(sunk, .top, 2.9, 0) && !inside(sunk, .top, 3.3, 3.5) && inside(sunk, .top, 3.7, 3.5))
        #expect(near(volume(render(Box(20).cut(on: .top, depth: 1) { Countersink(d: 4, head: 8) })), 8000 - hole(2) - cone, 0.01))
        // on a face, and through a hollow's wall
        #expect(near(volume(render(Box(20).cut(onFace: .on(.top)) { Countersink(d: 4, head: 8) })), 8000 - hole(20) - cone, 0.01))
        let box = Box(40, 40, 20).hollow(wall: 3, open: .top)
        #expect(near(volume(render(box.cut(on: .front) { Countersink(d: 4, head: 8) })), volume(render(box)) - hole(3) - cone, 0.01))
        // flat anywhere else, and a head that is no wider than the hole says so
        #expect(near(volume(render(Countersink(d: 4, head: 8).extruded(h: 5))), hole(5), 0.01))
        let straight = render(Box(20).cut(on: .top) { Countersink(d: 4, head: 4) })
        #expect(straight.issues.count == 1 && near(volume(straight), 8000 - hole(20), 0.01))
    }

    // the instant preview takes away as much as the cut does, wherever the hole is wider or pointed
    @Test func theHolesOfACutAreTheSameInThePreview() throws {
        let holes = [HoleProfile(d: 4), HoleProfile(d: 4, opening: .cone(diameter: 8)), HoleProfile(d: 4, opening: .bore(diameter: 8, depth: 3)),
                     HoleProfile(d: 4, opening: .hex(acrossFlats: 7, depth: 3)), HoleProfile(d: 4, tip: 118), HoleProfile(d: 4, longest: 5)]
        for hole in holes {
            for surface in [0, SideFrame.margin] {
                let made = try #require(hole.cutter(depth: 10, surface: surface)?.tightBounds.map(Extent.init))
                let drawn = try #require(hole.cutterPreview(depth: 10, surface: surface)?.bounds(.identity))
                #expect(length(made.min - drawn.min) < 0.05 && length(made.max - drawn.max) < 0.05, "\(hole) at \(surface): \(made) \(drawn)")
                #expect(near(made.max.z, SideFrame.margin, 1e-6), "\(hole)")
            }
        }
        // a bore below the surface starts where the cut does, and stays whole in a shallow one
        let bore = HoleProfile(d: 4, opening: .bore(diameter: 8, depth: 3))
        #expect(near(volume(render(Box(20).cut(on: .top, start: 2, depth: 6) { bore })), 8000 - Double.pi * (16 * 3 + 4 * 3), 0.01))
        #expect(near(volume(render(Box(20).cut(on: .top, depth: 1) { bore })), 8000 - Double.pi * 16 * 3, 0.01))
        #expect(render(Box(20).cut(on: .top) { HoleProfile(d: 4, opening: .bore(diameter: 3, depth: 2)) }).issues.count == 1)
    }

    @Test func holesGoThroughASide() throws {
        let box = Box(40, 30, 20), full = 24000.0, round = { (d: Double) in Double.pi * d * d / 4 }
        func left(_ solid: some Solid) -> Double {
            let r = render(solid)
            #expect(r.issues.isEmpty, "\(r.issues)")
            return volume(r)
        }
        // through everything, whichever the side, and to a depth
        for side in Side.allCases {
            let through = [40.0, 30, 20][side.axis.index]
            #expect(near(left(box.hole(5, on: side)), full - round(5) * through, 0.01), "\(side)")
            #expect(near(left(box.hole(5, on: side, depth: 12)), full - round(5) * 12, 0.01), "\(side)")
        }
        // the tip is below the depth: 5 / 2 / tan(59°) = 1.5022
        #expect(near(left(box.hole(5, on: .top, depth: 12, tip: 118)), full - round(5) * (12 + 1.5022 / 3), 0.01))
        // through the wall of a hollow, or both with `.all`
        let cup = Box(40, 30, 20).hollow(wall: 2, open: .top), walls = left(cup)
        #expect(near(left(cup.hole(5, on: .front)), walls - round(5) * 2, 0.01))
        #expect(near(left(cup.hole(5, on: .front, depth: .all)), walls - round(5) * 4, 0.01))

        // where it's put, with sizes too
        let x = 10.0
        let one = try #require(render(box.hole(5, on: .front, from: .bottom, at: (x, 6), depth: 4)).solids.first)
        #expect(one.classify(point: SIMD3(10, -14, 6)) == .outside && one.classify(point: SIMD3(-10, -14, 6)) == .inside)
        #expect(near(left(box.hole(5, on: .top, at: (10, 0), (-10, 0))), full - 2 * round(5) * 20, 0.01))
        #expect(near(left(box.hole(5, on: .top, at: .corners(28, 18))), full - 4 * round(5) * 20, 0.01))
        #expect(near(left(box.hole(3, on: .top, at: .circle(6, d: 20))), full - 6 * round(3) * 20, 0.01))
        #expect(near(left(box.hole(3, on: .top, at: .grid(3, 2, spacing: 8))), full - 6 * round(3) * 20, 0.01))
        #expect(near(left(box.hole(3, on: .top, at: [[10, 0], [-10, 5]])), full - 2 * round(3) * 20, 0.01))

        // the instant preview has it too, and what can't be made says so
        guard case .subtract(_, let tool)? = sketched(box.hole(5, on: .top, at: (10, 0), depth: 12)).solids.first else { Issue.record("no hole in the preview"); return }
        let b = try #require(tool.bounds(.identity))
        #expect(near(b.min.x, 7.5, 0.05) && near(b.max.x, 12.5, 0.05) && near(b.min.z, 8))
        #expect(render(box.hole(0, on: .top)).issues.count == 1)
    }

    // the preview draws a skin where a cut ends exactly on the solid's edge, so there it goes a little past it
    @Test func aCutThatEndsAtTheEdgeIsOpenInThePreview() throws {
        func tool(_ solid: some Solid) throws -> Extent {
            guard case .subtract(_, let tool)? = sketched(solid).solids.first else { throw CancellationError() }
            return try #require(tool.bounds(.identity))
        }
        let block = Box(20)
        for side in [Side.front, .back, .left, .right] {
            let arch = try tool(block.cut(on: side, from: .bottom, start: 3, depth: 4) { Arch(8, h: 6) })
            #expect(near(arch.min.z, -0.5) && near(arch.max.z, 10, 0.01), "\(side)")
        }
        #expect(near(try tool(block.cut(on: .top, from: .left, depth: 4) { Rectangle(6, 6).at(x: 3) }).min.x, -10.5))
        #expect(near(try tool(block.cut(on: .back, from: .top, depth: 4) { Rectangle(6, 6).at(y: -3) }).max.z, 20.5))
        // not where it stops short, only touches the edge with a curve, or already goes past
        #expect(near(try tool(block.cut(on: .front, from: .bottom, depth: 4) { Rectangle(6, 6).at(y: 4) }).min.z, 1))
        #expect(near(try tool(block.cut(on: .front, from: .bottom, depth: 4) { Circle(d: 6).at(y: 3) }).min.z, 0))
        #expect(near(try tool(block.cut(on: .front, from: .bottom, depth: 4) { Rectangle(6, 6) }).min.z, -3))
    }

    @Test func aCutThatStartsPastTheSolidSaysSo() {
        let cup = Box(40, 40, 20).hollow(wall: 2, open: .top)
        for solid in [cup.cut(on: .front, start: 5) { Circle(d: 4) }, Box(20).cut(on: .top, start: 25, depth: .all) { Circle(d: 4) },
                      Box(20).cut(on: .top, start: 25, depth: 2) { Circle(d: 4) }] {
            let r = render(solid)
            #expect(r.issues.count == 1 && r.solids.count == 1, "\(r.issues)")
        }
    }

    @Test func edgesArePickedByWhatTheyAre() throws {
        let holed = Box(20, 20, 5).subtracting { Cylinder(d: 6, h: 10).offset(z: -1) }
        let made = render(holed)
        let shape = try #require(made.solids.first)
        func count(_ s: Edges) -> Int { s.select(in: shape, before: made.before).count }
        #expect(count(.straight) >= 12)  // the box, and the hole's seam
        #expect(count(.circles) >= 2)  // the rims of the hole, maybe split at a seam
        #expect(count(.circles.and(.top)) == count(.circles) / 2)
        #expect(count(.longer(than: 19)) == 8)
        #expect(count(.within(z: 4...6)) == 4 + count(.circles) / 2)
        // what the cut made: the hole's rims and its seam, never the box's own edges
        #expect(count(.new) > 0 && count(.new.and(.straight)) <= 1 && count(.new.and(.longer(than: 19))) == 0)
    }

    @Test func theEdgesACutMadeCanBeChamfered() throws {
        let plain = render(Box(20, 20, 5).subtracting { Cylinder(d: 6, h: 10).offset(z: -1) })
        let r = render(Box(20, 20, 5).subtracting { Cylinder(d: 6, h: 10).offset(z: -1) }.chamfer(0.5, edges: .new.and(.circles)))
        #expect(r.issues.isEmpty && volume(r) < volume(plain) - 1)
        #expect(render(Box(10).chamfer(0.5, edges: .new)).issues.count == 1)  // no cut, so nothing is new
    }

    @Test func chamfersAndVariableRounding() throws {
        let box = render(Box(20, 20, 10).chamfer(1, edges: .top))
        // four 45° bevels of 1 mm along 20 mm edges take away about 4 x 20 x 0.5
        #expect(box.issues.isEmpty && abs(volume(box) - (4000 - 40)) < 2)
        let growing = render(Box(20, 20, 10).fillet(from: 1, to: 4, edges: .vertical.and(.front)))
        #expect(growing.issues.isEmpty && volume(growing) < 4000 && volume(growing) > 3950)
        #expect(render(Box(10).chamfer(20)).issues.contains { $0.contains("left sharp") || $0.contains("reduced") })
    }

    // the radius of a rounding along the edge between the top and a side, at a point of that edge: how far in the solid
    // starts, straight in from the edge
    private func rounding(_ solid: Rendered, at p: SIMD3<Double>, out: SIMD3<Double>) -> Double {
        guard let shape = solid.solids.first else { return .nan }
        let inward = -(out + [0, 0, 1]) / 2.squareRoot()
        var low = 0.0, high = 10.0
        for _ in 0..<30 {
            let middle = (low + high) / 2
            if shape.classify(point: p + inward * middle, tolerance: 1e-7) == .outside { low = middle } else { high = middle }
        }
        return low / (2.squareRoot() - 1)
    }

    @Test func aRoundingGrowsTowardASide() throws {
        // the area a slice loses to four round corners is (4 - pi) r²
        func radius(_ solid: some Solid, _ z: Double) -> Double { ((400 - solid.section(z: z).flat.area) / (4 - .pi)).squareRoot() }
        let up = Box(20).fillet(from: 1, to: 5, edges: .vertical)
        let down = Box(20).fillet(from: 1, to: 5, toward: .bottom, edges: .vertical)
        #expect(up.build().issues.isEmpty && down.build().issues.isEmpty)
        #expect(near(radius(up, 0.01), 1, 0.02) && near(radius(up, 10), 3, 0.02) && near(radius(up, 19.99), 5, 0.02))
        #expect(near(radius(down, 0.01), 5, 0.02) && near(radius(down, 19.99), 1, 0.02))
        // it meets in the middle at the top, and fades out at the foot
        #expect(Box(20).fillet(from: 0, to: 10, toward: .top, edges: .vertical).build().issues.isEmpty)
    }

    @Test func aRoundingGoesFromLeftToRightAndFrontToBack() throws {
        // whichever way OpenCascade runs along each edge
        let sides: [(rule: Edges, from: SIMD3<Double>, to: SIMD3<Double>, out: SIMD3<Double>)] = [
            (.front, [-19, -15, 20], [19, -15, 20], [0, -1, 0]), (.back, [-19, 15, 20], [19, 15, 20], [0, 1, 0]),
            (.left, [-20, -14, 20], [-20, 14, 20], [-1, 0, 0]), (.right, [20, -14, 20], [20, 14, 20], [1, 0, 0])]
        for block in [Box(40, 30, 20).once(), Box(40, 30, 20).mirrored(.x).once(), Box(30, 40, 20).rotated(90).once()] {
            for (rule, from, to, out) in sides {
                let r = render(block.fillet(from: 1, to: 5, edges: .top.and(rule)))
                #expect(r.issues.isEmpty && near(rounding(r, at: from, out: out), 1, 0.15) && near(rounding(r, at: to, out: out), 5, 0.15))
            }
        }
    }

    @Test func aRoundingGrowsAllRoundARim() throws {
        // edges that run into each other, some of them backwards for OpenCascade: right on every side, whichever way it grows
        let block = Box(40, 30, 20).fillet(6, edges: .vertical).once()
        let middles: [(side: Side, at: SIMD3<Double>)] = [(.right, [20, 0, 20]), (.left, [-20, 0, 20]), (.back, [0, 15, 20]), (.front, [0, -15, 20])]
        for (side, _) in middles {
            let r = render(block.fillet(from: 1, to: 4, toward: side, edges: .top))
            #expect(r.issues.isEmpty)
            for (other, at) in middles {
                let expected = other == side ? 4 : other.axis == side.axis ? 1 : 2.5
                #expect(near(rounding(r, at: at, out: other.normal), expected, 0.02), "toward \(side), at the \(other)")
            }
        }
        let rim = render(Cylinder(d: 30, h: 10).fillet(from: 1, to: 4, toward: .right, edges: .top))
        #expect(rim.issues.isEmpty)
        #expect(near(rounding(rim, at: [15, 0, 10], out: [1, 0, 0]), 4, 0.02) && near(rounding(rim, at: [-15, 0, 10], out: [-1, 0, 0]), 1, 0.02))
        #expect(near(rounding(rim, at: [0, 15, 10], out: [0, 1, 0]), 2.5, 0.02))
    }

    @Test(arguments: [Side.right, .left, .back, .front]) func growingRoundingsMeetAtSharpCorners(side: Side) {
        // OpenCascade fails at some of these at full size, not the same ones on Intel and ARM
        for width in [50.0, 60, 70] {
            for (from, to) in [(1.0, 3.0), (1, 7.9), (1, 8), (2, 8)] {
                let r = render(Box(width, 40, 20).fillet(from: from, to: to, toward: side, edges: .top))
                #expect(r.issues.isEmpty, "\(width) mm wide, \(from) to \(to) mm toward \(side)")
                // full size: the widest side has its whole radius
                let at = side.normal * SIMD3(width / 2, 20, 0) + [0, 0, 20]
                #expect(near(rounding(r, at: at, out: side.normal), to, 0.02))
            }
        }
    }

    @Test func severalRadiiAlongAnEdge() throws {
        let r = render(Box(40, 20, 20).fillet([(at: 0, r: 1), (at: 0.25, r: 6), (at: 1, r: 1)], edges: .top.and(.front)))
        #expect(r.issues.isEmpty)
        let along = stride(from: -19.0, through: 19, by: 2).map { (x: Double) in rounding(r, at: [x, -10, 20], out: [0, -1, 0]) }
        // OpenCascade's own curve through these goes to nearly 8 mm
        #expect(near(try #require(along.max()), 6, 0.05) && along.allSatisfy { $0 > 0.98 })
        #expect(near(rounding(r, at: [-10, -10, 20], out: [0, -1, 0]), 6, 0.05))
        let middle = render(Box(40, 20, 20).fillet(from: 1, through: 6, to: 2, edges: .top.and(.front)))
        #expect(near(rounding(middle, at: [0, -10, 20], out: [0, -1, 0]), 6, 0.02) && near(rounding(middle, at: [19.9, -10, 20], out: [0, -1, 0]), 2, 0.05))
        // the inside corners where a wall stands on a plate
        let wall = Box(40, 40, 5).adding { Box(40, 5, 25) }.withoutSeams()
            .fillet(from: 2, through: 8, to: 2, edges: .new.and(.parallel(to: .x)).at(.bottom))
        #expect(wall.build().issues.isEmpty && (wall.volume ?? 0) > 12_400)  // 12 000 without
    }

    @Test func aChangingRadiusSaysWhatIsWrong() {
        func issue(_ solid: some Solid) -> String { solid.build().issues.joined() }
        #expect(issue(Box(20).fillet(from: 1, to: 3, toward: .top, edges: .top)).contains("don't go toward the top"))
        #expect(issue(Cylinder(d: 20, h: 5).fillet(from: 1, to: 3, edges: .top)).contains("closed edge"))
        #expect(issue(Box(20).fillet([(at: 0.5, r: 1), (at: 0.2, r: 2)], edges: .top)).contains("must go up"))
        #expect(issue(Box(20).fillet(from: 1, to: 3, toward: .top, edges: .circles)).contains("no edge matches"))
        #expect(issue(Box(20).fillet(from: 5, to: 18, toward: .top, edges: .vertical)).contains("reduced to 50%"))
        #expect(issue(Box(20).fillet(from: 0, to: 0, toward: .top, edges: .vertical)).isEmpty)
    }

    @Test func draftNarrowsTheSidesGoingUp() throws {
        let r = render(Box(20, 20, 10).drafted(5))
        let shape = try #require(r.solids.first)
        #expect(r.issues.isEmpty && volume(r) < 4000)
        // the top is smaller than the bottom, which keeps its size
        let top = try #require(shape.faces().first { $0.isUpwardFacing() }?.bounds)
        let bottom = try #require(shape.faces().first { $0.isDownwardFacing() }?.bounds)
        #expect(near(bottom.max.x - bottom.min.x, 20, 0.01) && top.max.x - top.min.x < 19)
    }

    @Test func revolvedOutlinesTurnAroundZ() throws {
        let ring = Outline([[8, 0], [10, 0], [10, 4], [8, 4]])
        let full = render(Revolved(ring))
        #expect(full.issues.isEmpty && near(volume(full), .pi * (100 - 64) * 4, 0.05))
        let quarter = render(Revolved(ring, degrees: 90))
        #expect(near(volume(quarter), volume(full) / 4, 0.05))
        let b = try #require(quarter.bounds)
        #expect(near(b.min.x, 0, 0.01) && near(b.min.y, 0, 0.01) && near(b.max.x, 10, 0.01))
        #expect(render(Revolved(Outline([[-1, 0], [2, 0], [2, 3]]))).issues.count == 1)
    }

    @Test func outlinesSweepAlongPaths() throws {
        let square = Outline([[-1, -1], [1, -1], [1, 1], [-1, 1]])
        let rail = render(Swept(square, along: .lines([[0, 0, 0], [30, 0, 0]])))
        #expect(rail.issues.isEmpty && near(volume(rail), 4 * 30, 0.05))
        let bent = render(Swept(square, along: .lines([[0, 0, 0], [30, 0, 0], [30, 20, 0]])))
        #expect(bent.issues.isEmpty && bent.solids.count == 1 && abs(volume(bent) / (4 * 50) - 1) < 0.05)
        let curve = render(Swept(Circle(d: 2), along: .smooth([[0, 0, 0], [10, 5, 0], [20, 0, 5]])))
        #expect(curve.issues.isEmpty && volume(curve) > 0)
        let spring = render(Swept(Circle(d: 1.5), along: .helix(radius: 8, pitch: 3, turns: 4)))
        let wire = .pi * 0.75 * 0.75 * 4 * (pow(2 * .pi * 8, 2) + 9).squareRoot()
        #expect(spring.issues.isEmpty && abs(volume(spring) / wire - 1) < 0.05)
        let b = try #require(spring.bounds)
        #expect(near(b.max.x, 8.75, 0.1) && b.max.z > 11.5)
    }

    // a curve through points on a circle is as long as the circle, and the outline stands square to its start
    @Test func smoothPathsDontBendBetweenTheirPoints() throws {
        for count in [5, 9, 13] {
            let arc = (0..<count).map { i -> SIMD3<Double> in
                let a = Double(i) / Double(count - 1) * .pi
                return [20 * cos(a), 20 * sin(a), 0]
            }
            let path = Path.smooth(arc)
            let length = try #require(path.wire?.length)
            #expect(abs(length / (20 * .pi) - 1) < 0.005, "\(count) points: \(length) mm")
            let tube = render(Swept(Circle(d: 2), along: path))
            #expect(tube.issues.isEmpty && abs(volume(tube) / (20 * .pi * .pi) - 1) < 0.01, "\(count) points: \(volume(tube)) mm³")
        }
        let helix = try #require(Path.helix(radius: 8, pitch: 3, turns: 4).wire?.length)
        #expect(abs(helix / 201.4197 - 1) < 0.0001, "\(helix) mm")
    }

    @Test func textIsEngravedAndEmbossed() throws {
        let letters = Text("AO", size: 10)
        #expect(letters.islands.count == 2 && letters.islands.allSatisfy { $0.holes.count == 1 })
        let engraved = render(Box(40, 20, 5).cut(on: .top, depth: 1) { letters })
        #expect(engraved.issues.isEmpty && volume(engraved) < 4000 && volume(engraved) > 3900)
        let raised = render(Extruded(letters, h: 1))
        let b = try #require(raised.bounds)
        #expect(raised.issues.isEmpty && near(b.min.z, 0) && near(b.max.z, 1) && near(b.min.x, -b.max.x, 0.01))
        #expect(render(Extruded(Text("", size: 10), h: 1)).issues.count == 1)
    }

    @Test func filesAreImported() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("shapes-import-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appendingPathComponent("block.step")
        try Exporter.writeSTEP(shape: try #require(Box(10, 6, 4).shape), to: url)
        let r = render(Imported(url: url).offset(z: 1))
        #expect(r.issues.isEmpty && near(volume(r), 240, 0.01) && near(r.bounds?.max.z ?? 0, 5, 0.01))
        #expect(render(Imported("missing.step")).issues.count == 1)
        #expect(Imported("parts/a.step", relativeTo: "/x/y/Model.swift").url.path == "/x/y/parts/a.step")
    }

    @Test func anImportedFileComesApart() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("shapes-import-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("two.step")
        let two = try #require(Shape.compound([Box(10, 6, 4).shape, Box(2).offset(x: 20).shape].compactMap { $0 }))
        try Exporter.writeSTEP(shape: two, to: url)
        let pieces = Imported(url: url).pieces
        #expect(pieces.count == 2 && pieces.contains { near($0.min.x, 19, 0.01) && near($0.max.z, 2, 0.01) })
        let both = render(Pieces(pieces).offset(z: 1).ghost("both"))
        #expect(both.parts.count == 1 && both.issues.isEmpty && near(both.parts[0].shape.volume ?? 0, 248, 0.01))
        #expect(Imported("missing.step").pieces.isEmpty)

        // the second time it comes from the copy on disk, until the file changes
        var reads = 0
        let read = { reads += 1; return try? Shape.loadSTEP(fromPath: url.path) }
        let kept = folder.appendingPathComponent("kept")
        let first = Imported.onDisk(url, Date(timeIntervalSince1970: 1), in: kept, over: 0, read)
        let again = Imported.onDisk(url, Date(timeIntervalSince1970: 1), in: kept, over: 0, read)
        #expect(reads == 1 && near(first?.volume ?? 0, again?.volume ?? -1, 0.01))
        _ = Imported.onDisk(url, Date(timeIntervalSince1970: 2), in: kept, over: 0, read)
        #expect(reads == 2)
        #expect(try FileManager.default.contentsOfDirectory(atPath: kept.path).count == 1)
    }

    @Test func partsAreMeasured() throws {
        let built = Group {
            Box(10).part("a")
            Box(10).offset(x: 5).part("b")
            Box(10).offset(x: 20).ghost("c")
        }.build()
        #expect(near(built.volume(of: "a") ?? 0, 1000))
        #expect(built.size(of: "b").map { near($0.x, 10) } == true)
        #expect(near(built.gap("a", "c") ?? -1, 10))
        let clashes = built.clashes()
        #expect(clashes.count == 1 && clashes[0].a == "a" && clashes[0].b == "b" && near(clashes[0].volume, 500, 0.01))
        #expect(near(Box(10).gap(to: Box(10).offset(x: 12)) ?? -1, 2))
        #expect(near(Box(10).overlap(with: Box(10).offset(z: 5)) ?? -1, 500, 0.01))
    }

    @Test func previewDrawsRevolvedAndShowsTheRestFromTheBuild() throws {
        let json = Group {
            Revolved(Outline([[8, 0], [10, 0], [10, 4], [8, 4]]), degrees: 270)
            Swept(Outline([[-1, -1], [1, -1], [1, 1], [-1, 1]]), along: .lines([[0, 0, 0], [30, 0, 0]]))
            Box(10).chamfer(1).drafted(2)
        }.previewJSON()
        #expect(json.contains("\"op\":\"revolve\"") && json.contains("\"op\":\"opaque\""))
        let tree = try #require(try JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any])
        let issues = try #require(tree["issues"] as? [String])
        #expect(issues.count == 2 && !issues.contains { $0.contains("Chamfering") }, "\(issues)")  // the sweep and the draft
        #expect(json.contains("\"chamfer\":[1,1,1,1,1]"))  // the chamfer is drawn, but not one on what isn't a box or a cylinder
        #expect(Sphere(r: 5).chamfer(1).previewJSON().contains("Chamfering"))
    }

    // MARK: - Edges by what they belong to, and picked in the viewer

    @Test func edgesOfATaggedSolidFollowIt() throws {
        // a blind hole from z = 5, standing out of the top: its rim at the top, its floor's edge at 5
        let made = render(Box(20, 20, 10).subtracting { Cylinder(d: 6, h: 6).offset(z: 5).tagged("hole") }.offset(x: 30))
        let shape = try #require(made.solids.first)
        func edges(_ s: Edges) -> [OCCTSwift.Edge] { s.select(in: shape, before: made.before, tags: made.tags) }
        #expect(edges(.of("hole")).count == 2)  // the two circles, not the seam down the side
        #expect(edges(.of("hole").and(.circles)).count == 2)
        let rim = edges(.of("hole").and(.circles).at(.top)), floor = edges(.of("hole").at(.bottom))
        #expect(rim.count == 1 && floor.count == 1)
        #expect(near(rim.first?.bounds?.max.z ?? 0, 10) && near(floor.first?.bounds?.max.z ?? 0, 5))
        #expect(near(floor.first?.bounds?.min.x ?? 0, 27))  // moved with the box
        #expect(edges(.of("nothing")).isEmpty && edges(.of("hole").and(.front)).isEmpty)
        // a tagged solid can be rounded by its name
        let rounded = render(Box(20, 20, 10).subtracting { Cylinder(d: 6, h: 20).offset(z: -1).tagged("hole") }.chamfer(0.5, edges: .of("hole")))
        #expect(rounded.issues.isEmpty)
    }

    private struct Picked: Decodable {
        let rule: String
        let count: Int
        let stable: Bool
        let picked: String
        let edges: [[[Double]]]
        let error: String?
    }

    private func pick(_ solid: some Solid, line: Int?, part: String, at points: [[Double]]) throws -> Picked {
        let file = line == nil ? "" : #""file":"LetCADTests.swift","line":\#(line!),"#
        let points = points.map { "[\($0.map { "\($0)" }.joined(separator: ","))]" }.joined(separator: ",")
        let json = Picking.answer(#"{\#(file)"part":"\#(part)","points":[\#(points)],"reach":0.3}"#) { solid }
        return try JSONDecoder().decode(Picked.self, from: Data(json.utf8))
    }

    private struct Made: Decodable {
        let file: String?
        let line: Int?
        let edges: [[[Double]]]
        let error: String?
    }

    private func made(_ part: String, at p: [Double], _ body: () -> any Solid) throws -> Made {
        let json = Picking.answer(#"{"part":"\#(part)","points":[[\#(p[0]),\#(p[1]),\#(p[2])]],"reach":0.3,"makes":true}"#, body)
        return try JSONDecoder().decode(Made.self, from: Data(json.utf8))
    }

    private struct Tray: Solid {
        static let first = #line + 2
        var body: some Solid {
            Box(40, 30, 10)
                .fillet(3, edges: .vertical)
                .hollow(wall: 2, open: .top)
                .cut(on: .front, from: .bottom) {
                    Rectangle(6, 3).at(y: 5)
                    Circle(d: 3).at(x: 12, y: 5)
                }
                .offset(x: 5)
            Cylinder(d: 6, h: 5).offset(x: 5, z: 1)
        }
    }

    @Test func aClickOnAFaceFindsTheLineThatMadeIt() throws {
        let first = Tray.first
        func line(_ p: [Double]) throws -> Int? {
            let answer = try made("tray", at: [p[0] + 105, p[1], p[2]]) { Tray().rotated(0).offset(x: 100).part("tray") }
            #expect(answer.error == nil && answer.file == "LetCADTests.swift" && !answer.edges.isEmpty)
            return answer.line.map { $0 - first }
        }
        #expect(try line([5, 0, 0]) == 0)  // the bottom of the box
        #expect(try line([19.12, 14.12, 5]) == 1)  // a round corner
        #expect(try line([8, 5, 2]) == 2)  // the floor inside
        #expect(try line([0, -14, 6.5]) == 4)  // the ceiling of the square hole
        #expect(try line([12, -14, 6.5]) == 5)  // the round one
        #expect(try line([0, 0, 6]) == 8)  // the top of the post
    }

    @Test func aFaceOfASketchIsMadeByItsSide() throws {
        var lines: [Int] = []
        let model = { () -> any Solid in
            Group {
                Outline(mirroredAcross: .y) {
                    let base = Line(), side = Line(); let first = #line
                    let top = Line(); let _ = lines = [first, #line]
                    base.start == .origin; base.heading == 0; base.length == 10; side.vertical; side.length == 6
                    top.horizontal; top.end.x == 0
                }.extruded(h: 4).part("clip")
            }
        }
        #expect(try made("clip", at: [10, 3, 2], model).line == lines[0])
        #expect(try made("clip", at: [-10, 3, 2], model).line == lines[0])
        #expect(try made("clip", at: [3, 6, 2], model).line == lines[1])
        #expect(try made("clip", at: [50, 6, 2], model).error == "There is no face there")
        // a sketch cut and rounded: the cut, and the round corner of the step itself
        let start = #line + 3
        let plate = { () -> any Solid in
            Group {
                Rectangle(40, 30)
                    .fillet(5)
                    .subtracting {
                        Circle(d: 8)
                    }
                    .extruded(h: 3).part("plate")
            }
        }
        #expect(try made("plate", at: [18.5355, 13.5355, 1], plate).line == start + 1)
        #expect(try made("plate", at: [4, 0, 1], plate).line == start + 3)
        #expect(try made("plate", at: [10, 0, 3], plate).line == start + 5)
        #expect(try made("plate", at: [20, 0, 1], plate).line == start)
        // nothing is kept when it isn't asked
        #expect(render(model()).parts.first?.origins.isEmpty == true)
    }

    @Test func aClickOnAnEdgeBecomesARuleAboutWhatItIs() throws {
        // the chamfer is asked about; the plate is turned and moved after it, as a model places its parts
        let line = #line; let plate = Box(20, 20, 10).subtracting { Cylinder(d: 6, h: 6).offset(z: 5).tagged("hole") }.chamfer(0.5).rotated(90).offset(x: 100).part("plate")
        // the floor's edge of the hole, at (0, 3, 5) before turning
        let floor = try pick(plate, line: line, part: "plate", at: [[97, 0, 5]])
        #expect(floor.error == nil)
        #expect(floor.rule == #".of("hole").at(.bottom)"# && floor.count == 1 && floor.stable && floor.picked == "edge")
        #expect(floor.edges.first?.allSatisfy { near($0[2], 5) && near(hypot($0[0] - 100, $0[1]), 3, 0.01) } == true)
        // an upright corner, at (10, 10) before turning
        let corner = try pick(plate, line: line, part: "plate", at: [[90, 10, 4]])
        #expect(corner.rule == ".back.and(.right)" && corner.count == 1)
        // inside the top face: its four sides and the hole's rim, every edge at the top
        let face = try pick(plate, line: line, part: "plate", at: [[95, 5, 10]])
        #expect(face.rule == ".top" && face.count == 5 && face.picked == "face")
        // two upright corners side by side
        let two = try pick(plate, line: line, part: "plate", at: [[90, 10, 4], [90, -10, 4]])
        #expect(two.rule == ".back.and(.vertical)" && two.count == 2 && two.picked == "edges")
        // a line that isn't there
        let missing = try pick(plate, line: line + 50, part: "plate", at: [[100, 3, 5]])
        #expect(missing.error != nil)
    }

    @Test func copiesTurnEvenlyRoundAnAxis() throws {
        // four boxes off the axis, one each way: they don't touch, so four times the volume
        let four = Box(4, 2, 3).offset(x: 6).repeated(4)
        #expect(near(four.volume ?? 0, 4 * 24))
        let b = try #require(extent(four))
        #expect(near(b.min.x, -8) && near(b.max.x, 8) && near(b.min.y, -8) && near(b.max.y, 8))
        // a box across the axis spread over half a turn: two crossing bars, the middle counted once
        #expect(near(Box(10, 1, 1).repeated(2, over: 180).volume ?? 0, 19))
        // the same as writing the turns out
        let ribs = Box(12, 1.2, 5).repeated(3, over: 180)
        let written = Group { for i in 0..<3 { Box(12, 1.2, 5).rotated(60 * Double(i)) } }
        #expect(near(ribs.volume ?? 0, written.volume ?? -1))
        #expect(Box(3).repeated(0).build().parts.isEmpty)
    }

    @Test func wallsFindTheThinPlace() throws {
        // 2 mm walls everywhere: nothing thinner than 1.5 mm, and the thinnest is 2
        let cup = try #require(Box(40, 30, 20).hollow(wall: 2, open: .top).walls(thinnerThan: 1.5))
        #expect(cup.spots.isEmpty)
        #expect(near(cup.thinnest?.thickness ?? 0, 2, 0.05))
        // a hole 0.8 mm from the right side
        let holed = Box(40, 30, 20).subtracting { Cylinder(d: 10, h: 30).offset(x: 14.2, z: -5) }
        let thin = try #require(holed.walls(thinnerThan: 1.2))
        let spot = try #require(thin.spots.first)
        #expect(near(spot.thickness, 0.8, 0.05))
        #expect(spot.points.0.x > 18 && spot.points.1.x > 18)
    }
}
