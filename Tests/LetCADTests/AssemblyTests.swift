@testable import LetCAD
import Foundation
import Testing

private struct Cube: Solid {
    let color = "#ff2600"
    var side: Double = 40
    var body: some Solid { Box(side) }
}

private struct PhoneStand: Solid {
    var body: some Solid { Box(10).adding { Cube(side: 2).offset(z: 10) } }
}

private struct Container: Solid {
    let color = "#5b8ec4"
    let gap: Double = 1
    var wall: Double = 8
    var inside: Double = 20
    @PartsBuilder var content: Parts

    var body: some Solid {
        let room = content.isEmpty ? SIMD3(repeating: inside) : content.size
        Box(room + 2 * (gap + wall)).hollow(wall: wall, open: .top)
        content.offset(z: wall)
    }
}

private struct CubeInBox: Assembly {
    var cube = Cube()
    var body: some Assembly {
        Container { cube }
    }
}

private struct Desk: Assembly {
    var two = true
    var body: some Solid {
        Cube()
        if two { Cube().offset(x: 100) }
        Cube().offset(x: 200).up(5).down(5).part("last")
        PhoneStand().offset(x: 300)
        PhoneStand().offset(x: 400).ghost()
        Box(1).offset(x: 500)
    }
    var notes: [String] { ["careful"] }
}

@Suite struct AssemblyTests {
    // the same parts, colours and boxes built and in the preview
    private func parts(_ solid: some Solid) -> [String] {
        let built = solid.build()
        #expect(built.issues.isEmpty)
        let drawn = sketched(solid).allParts
        #expect(drawn.map(\.name) == built.parts.map(\.name))
        #expect(drawn.map(\.ghost) == built.parts.map(\.ghost))
        #expect(drawn.map { $0.paint?.rgb } == built.parts.map(\.color))
        for (a, b) in zip(drawn, built.parts) {
            guard let x = a.node.bounds(.identity), let y = b.shape.tightBounds else { Issue.record("\(a.name) has no size"); continue }
            #expect((0..<3).allSatisfy { abs(x.min[$0] - y.min[$0]) < 1e-3 && abs(x.max[$0] - y.max[$0]) < 1e-3 }, "\(a.name)")
        }
        return built.parts.map { $0.name + ($0.ghost ? " (ghost)" : "") }
    }

    @Test func partsAreNamedAfterTheirStructs() {
        #expect(parts(Desk()) == ["cube", "cube-2", "last", "phone-stand", "phone-stand (ghost)", "part"] || parts(Desk()) == ["cube", "cube-2", "last", "phone-stand-2", "phone-stand (ghost)", "part"])
        #expect(parts(Desk(two: false)).prefix(2) == ["cube", "last"])
        #expect(Desk().build().parts.map(\.owner).prefix(4) == ["Cube", "Cube", "Cube", "PhoneStand"])
        #expect(parts(Cube().assembled()) == ["cube"])
        #expect(parts(CubeInBox().assembled()) == parts(CubeInBox()))
        #expect(partName("USBPlug") == "usb-plug" && partName("M3Screw") == "m3-screw" && partName(nil) == "part")
        #expect((CubeInBox().notes, Desk().notes) == ([], ["careful"]))
    }

    @Test func aContainerFitsItsContentAndKeepsItApart() throws {
        #expect(parts(CubeInBox()) == ["container", "cube"])
        let built = CubeInBox(cube: Cube(side: 30)).build()
        #expect(built.parts.map(\.color) == [0x5b8ec4, 0xff2600])
        let box = try #require(built["container"]?.tightBounds), cube = try #require(built["cube"]?.tightBounds)
        #expect(abs(box.max.x - box.min.x - 48) < 1e-6)  // 30, and a gap and a wall on both sides
        #expect(abs(cube.min.z - 8) < 1e-6 && abs(cube.max.z - 38) < 1e-6)
        #expect(built.clashes().isEmpty)
        #expect(Container { Cube(); Cube().offset(x: 60) }.content.size == [100, 40, 40])
        #expect(parts(Container(inside: 30) {}.assembled()) == ["container"])
        #expect(Container {}.content.size == .zero)
    }

    @Test func onlyThePartsAskedFor() {
        let names = { (only: Set<String>) in Desk().assembled().build(only: only).parts.map(\.name) }
        #expect(names(["cube-2"]) == ["cube-2"])
        #expect(names(["last", "part"]) == ["last", "part"])
        #expect(names(["nothing"]) == [])
        #expect(CubeInBox().build(only: ["cube"]).parts.map(\.name) == ["container", "cube"])  // one solid makes both
        #expect(Desk().assembled().build().parts.count == 6)
    }

    @Test func aDraftLeavesOutThreads() throws {
        let screw = Cylinder(d: 10, h: 20).threaded(core: 5, depth: 1, pitch: 3, from: 4, to: 16)
        let draft = try #require(screw.build(draft: true)["body"]?.volume), exact = try #require(screw.build()["body"]?.volume)
        #expect(abs(draft - 500 * Double.pi) < 1e-3 && exact > draft + 10)
        #expect(screw.build(draft: true).issues.isEmpty)
    }

    @Test func thePartsInAContainerArentPaintedByIt() {
        struct Bare: Solid { var body: some Solid { Box(5) } }
        #expect(Container { Bare() }.assembled().build().parts.map(\.color) == [0x5b8ec4, nil])
    }
}
