import LetCAD

struct Cube: Solid {
    let side = 60
    let edgeRounding = 8

    var body: some Solid {
        Box(side)
            .rounded(edgeRounding)
    }
}
