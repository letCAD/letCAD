import LetCADParts
import Testing

// The README's example, as it is written there
private struct Case: Solid {
    var width = 60, depth = 40, height = 25

    var body: some Solid {
        Box(width, depth, height)
            .rounded(3, edges: .vertical)
            .hollow(wall: 2, open: .top)
            .cut(on: .front, from: .bottom) { USBC.cutout().at(y: 8) }
            .subtracting { Hole.clearance(.m3, depth: 2).at(Pattern.corners(44, 24)).offset(z: 2) }
    }
}

@Test func readmeExampleBuilds() throws {
    let volume = try #require(Case().volume)
    // the walls and floor, less the port and the four holes
    #expect(volume > 10_000 && volume < 14_500, "\(volume)")
    #expect(Case().build().issues.isEmpty)
}

// The rule in "Edges by what they are": it takes the hole's upper rim and nothing else, whatever the sizes
@Test(arguments: [10.0, 24.0]) func readmeEdgeRuleFollowsTheHole(hole: Double) throws {
    let plain = Box(40, 40, 10).subtracting { Cylinder(d: hole, h: 10).tagged("hole") }
    let rounded = plain.rounded(2, edges: .of("hole").at(.top))
    let built = rounded.build()
    #expect(built.issues.isEmpty)
    // what is cut off is a 2 mm square less a quarter circle, turned round the hole: 2π × its area × its centre's radius
    let r = hole / 2, area = 4 - Double.pi, centre = r + (4 - Double.pi * (2 - 8 / (3 * Double.pi))) / area
    let cut = try #require(plain.volume) - (try #require(rounded.volume))
    #expect(abs(cut - 2 * Double.pi * area * centre) < 0.05, "\(cut)")
}

// The cup in "Exact solids, not triangles": true cylinders of the radii written in the code
@Test func readmeCupIsExact() throws {
    let cup = Cylinder(r: 20.65, h: 46.45).hollow(wall: 2, open: .top)
    let exact = Double.pi * (20.65 * 20.65 * 46.45 - 18.65 * 18.65 * 44.45)
    #expect(abs(try #require(cup.volume) - exact) < 0.01)
}
