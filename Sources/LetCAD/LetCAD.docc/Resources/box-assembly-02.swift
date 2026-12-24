import LetCAD

struct CubeInBox: Assembly {
    var wall = 8  // 2...10
    var cube = Cube()

    var width: Double { cube.side + 2 * (1 + wall) }

    var body: some Assembly {
        Container(wall: wall) {
            cube
        }
        Lid(width: width, wall: wall)
            .offset(z: width - wall)
    }
}
