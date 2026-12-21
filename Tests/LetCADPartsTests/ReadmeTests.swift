import LetCADParts
import Testing

// The README's example, as it is written there
private struct Case: Solid {
    var width = 60.0, depth = 40.0, height = 25.0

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
