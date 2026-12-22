import LetCADParts
import Testing

private typealias IntegerLiteralType = Int  // Swift's own rule, in this file

@Test func aFileCanKeepSwiftsRule() {
    let side = 35
    #expect(type(of: side) == Int.self && side / 2 == 17)
}
