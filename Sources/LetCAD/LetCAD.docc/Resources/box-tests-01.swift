import LetCAD
import Testing
@testable import cube

@Test func cubeFitsInItsBox() {
    let built = CubeInBox().build()
    #expect(built.issues.isEmpty)
    #expect(built.clashes().isEmpty)
}
