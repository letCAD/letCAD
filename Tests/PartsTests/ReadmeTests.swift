import Parts
import Testing

// The README's example, as it is written there
private struct Cube: Solid {
    var side = 40     // 10...80
    var rounding = 6  // 0...15

    var body: some Solid {
        Box(side)
            .fillet(rounding)
            .color("#f2b500")
    }
}

@Test func readmeExampleBuilds() throws {
    // a cube with every edge rounded: its core, six slabs, twelve quarter cylinders and eight eighths of a ball
    let core = 28.0, r = 6.0
    let exact = core * core * core + 6 * core * core * r + 3 * Double.pi * r * r * core + 4 / 3 * Double.pi * r * r * r
    #expect(abs(try #require(Cube().volume) - exact) < 0.01)
    #expect(Cube().build().issues.isEmpty)
}

// The rule in "Edges by what they are": it takes the hole's upper rim and nothing else, whatever the sizes
@Test(arguments: [10.0, 24.0]) func readmeEdgeRuleFollowsTheHole(hole: Double) throws {
    let plain = Box(40, 40, 10).subtracting { Cylinder(d: hole, h: 10).tagged("hole") }
    let rounded = plain.fillet(2, edges: .of("hole").at(.top))
    let built = rounded.build()
    #expect(built.issues.isEmpty)
    // what is cut off is a 2 mm square less a quarter circle, turned round the hole: 2π × its area × its centre's radius
    let r = hole / 2, area = 4 - Double.pi, centre = r + (4 - Double.pi * (2 - 8 / (3 * Double.pi))) / area
    let cut = try #require(plain.volume) - (try #require(rounded.volume))
    #expect(abs(cut - 2 * Double.pi * area * centre) < 0.05, "\(cut)")
}

// "Exact solids, not triangles": true cylinders of the radii written in the code
@Test func readmeCupIsExact() throws {
    let cup = Cylinder(r: 21, h: 46.1).hollow(wall: 2, open: .top)
    let exact = Double.pi * (21 * 21 * 46.1 - 19 * 19 * 44.1)
    #expect(abs(try #require(cup.volume) - exact) < 0.01)
}
