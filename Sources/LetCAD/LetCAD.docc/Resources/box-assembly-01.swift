import LetCAD

struct CubeInBox: Assembly {
    var wall = 8  // 2...10

    var body: some Assembly {
        Container(wall: wall) {
            Cube()
        }
    }
}
