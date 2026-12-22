import LetCAD

struct Container: Solid {
    let color = "#5b8ec4"
    let gap = 1

    let wall: Double
    @PartsBuilder var content: Parts

    var body: some Solid {
        Box(content.size + 2 * (gap + wall))
            .hollow(wall: wall, open: .top)
        content.offset(z: wall)
    }
}
