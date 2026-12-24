import Parts  // brings LetCAD, and with it whole numbers as sizes
import Testing

// a model as it is written, with whole numbers only
private struct Block: Solid {
    let side = 35
    var holes = 6
    var body: some Solid {
        Box(side, side / 2, side * 0.2)
            .subtracting { Cylinder(d: 2, h: side).repeated(holes) }
    }
}

@Suite struct WholeNumberTests {
    private func near(_ a: Double?, _ b: Double) -> Bool { a.map { abs($0 - b) < 1e-6 } ?? false }

    @Test func wholeNumbersAreSizes() {
        let side = 35
        #expect(type(of: side) == Double.self && type(of: -side) == Double.self)
        #expect(side / 2 == 17.5 && 35 / 2 == 17.5 && side * 0.5 == 17.5)
        #expect(near(Box(side).size?.x, 35) && near(Block().size?.y, 17.5) && near(Block().size?.z, 7))
        // a slider can write a fraction into it
        var block = Block()
        block.holes = 5.5
        #expect(type(of: block.holes) == Double.self)
        #expect([1, 2].last == 2 && max(side, 3) == 35 && 7 % 2 == 1)
    }

    @Test func countsStillCount() {
        let count = 6
        var seen: [Int] = []
        for i in 0..<count { seen.append(i) }
        #expect(seen == [0, 1, 2, 3, 4, 5])
        for i in 1...count / 2 { seen.append(i) }
        #expect(seen.suffix(3) == [1, 2, 3])
        #expect((0..<3).map { $0 * 2 } == [0, 2, 4])
        #expect((0..<count).map { 360 / count * $0 }.last == 300)
        var partial: [Int] = []
        for i in 0..<2.5 { partial.append(i) }  // the whole numbers in it
        for i in 1...2.5 { partial.append(i) }
        #expect(partial == [0, 1, 2, 1, 2])
        #expect((0..<5).contains(2.5) && !(0...5).contains(5.5))  // still a range of sizes where one is wanted
    }

    @Test func aCountWithASize() {
        let side = 10
        let places = (0..<3).map { i -> Double in i * side + 0.5 }
        #expect(places == [0.5, 10.5, 20.5])
        let points = [1.5, 2.5]
        #expect(side / points.count == 5 && points.count - 0.5 == 1.5)
        #expect((0..<3).map { SIMD2($0 * 5, 0) }.last == SIMD2(10, 0))  // Int still, as Swift has it
        let turned = (0..<3).map { i in Box(2).offset(x: i * side) }
        #expect(near(Group { turned[0]; turned[2] }.size?.x, 22))
    }

    @Test func countsOfCopies() {
        let count = 4
        #expect(near(Box(4, 2, 3).offset(x: 6).repeated(count).volume, 96))
        #expect(Pattern.circle(count, d: 20) == Pattern.circle(4, d: 20) && Pattern.row(count, spacing: 5).count == 4)
        #expect(Pattern.grid(count - 1, count, spacing: 8) == Pattern.grid(3, 4, spacing: 8))
        #expect(near(JST(.xh, pins: count).width, 12.4))
        #expect(near(Outline.regular(count, acrossFlats: 10).extruded(h: 3).volume, 300))
    }
}
