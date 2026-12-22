import LetCADParts

struct Case: Solid {
    var width = 60   // 50...100
    var depth = 40   // 40...80
    var height = 25  // 15...40

    var body: some Solid {
        Box(width, depth, height)
            .rounded(3, edges: .vertical)
            .hollow(wall: 2, open: .top)
            .cut(on: .front, from: .bottom) {
                USBC.cutout().at(y: 8)
            }
            .subtracting {
                Hole.clearance(.m3, depth: 2)
                    .at(Pattern.corners(width - 16, depth - 16))
                    .offset(z: 2)
            }
            .cut(on: .back, depth: 0.6) { Text("letCAD", size: 8) }
    }
}
