import LetCAD

struct Cube: Solid {
    let color = "#f2b500"
    let side = 60
    var edgeRounding = 8.0  // 2...20

    var body: some Solid {
        Box(side)
            .rounded(edgeRounding)
    }
}
