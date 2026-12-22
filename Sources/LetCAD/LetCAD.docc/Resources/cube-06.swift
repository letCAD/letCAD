import LetCAD

struct Cube: Solid {
    let side = 60
    var edgeRounding = 8.0  // 2...20

    var body: some Solid {
        Box(side)
            .rounded(edgeRounding)
    }
}
