import LetCAD

struct Cube: Solid {
    var body: some Solid {
        Box(60)
            .fillet(8, edges: [.vertical, .top])
    }
}
