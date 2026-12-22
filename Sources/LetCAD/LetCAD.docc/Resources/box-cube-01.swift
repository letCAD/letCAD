import LetCAD

struct Cube: Solid {
    let color = "#ff2600"
    var side = 80  // 10...80

    var body: some Solid {
        Box(side)
    }
}
