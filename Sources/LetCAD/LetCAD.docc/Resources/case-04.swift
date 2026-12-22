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
    }
}
