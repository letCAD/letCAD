import LetCAD

struct Container: Solid {
    let color = "#5b8ec4"

    var body: some Solid {
        Box(98)
            .hollow(wall: 8, open: .top)
    }
}
