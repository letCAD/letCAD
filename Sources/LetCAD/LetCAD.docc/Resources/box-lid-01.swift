import LetCAD

struct Lid: Solid {
    let color = "#e8994a"
    let fit = 0.2

    let width, wall: Double

    var body: some Solid {
        let lip = width - 2 * (wall + fit)

        Stack(.up) {
            Box(lip, lip, wall)
            Box(width, width, wall)
        }
    }
}
