import LetCAD

struct Cube: Solid {
    var body: some Solid {
        Box(60)
            .rounded(8, edges: [.vertical, .top])
    }
}
