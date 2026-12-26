#if !canImport(CoreText)
import Foundation

// The outlines in an OpenType font's CFF table: each letter is a small program that draws it
// (Adobe's Technical Notes 5176, the format, and 5177, the programs)
struct CompactFont {
    private let data: Bytes
    private let programs: [Range<Int>]
    private let shared: [Range<Int>]
    private let own: [[Range<Int>]]  // for each of the font's parts
    private let part: [Int]  // which part each letter is from, empty when there is one

    init?(_ data: Bytes) {
        self.data = data
        let (_, afterNames) = CompactFont.index(data, data.u8(2))
        let (tops, afterTops) = CompactFont.index(data, afterNames)
        let (_, afterTexts) = CompactFont.index(data, afterTops)
        shared = CompactFont.index(data, afterTexts).items
        guard let top = tops.first.map({ CompactFont.settings(data, $0) }), let start = top[17]?.first else { return nil }
        programs = CompactFont.index(data, Int(start)).items
        func routines(_ settings: [Int: [Double]]) -> [Range<Int>] {
            guard let place = settings[18], place.count == 2 else { return [] }
            let size = Int(place[0]), start = Int(place[1])
            guard size >= 0, start >= 0, let offset = CompactFont.settings(data, start..<start + size)[19]?.first else { return [] }
            return CompactFont.index(data, start + Int(offset)).items
        }
        if let parts = top[1236]?.first, let select = top[1237]?.first {  // a large font, in parts
            own = CompactFont.index(data, Int(parts)).items.map { routines(CompactFont.settings(data, $0)) }
            part = CompactFont.parts(data, Int(select), programs.count)
        } else {
            own = [routines(top)]
            part = []
        }
        if programs.isEmpty { return nil }
    }

    func steps(_ glyph: Int) -> [FontFile.Step] {
        guard programs.indices.contains(glyph) else { return [] }
        let from = part.indices.contains(glyph) ? part[glyph] : 0
        var pen = Pen(data: data, shared: shared, own: own.indices.contains(from) ? own[from] : [])
        _ = pen.run(programs[glyph], depth: 0)
        pen.close()
        return pen.steps
    }

    private static func index(_ data: Bytes, _ start: Int) -> (items: [Range<Int>], end: Int) {
        let count = data.u16(start), size = data.u8(start + 2)
        guard count > 0, (1...4).contains(size) else { return ([], start + 2) }
        let offsets = (0...count).map { i in (0..<size).reduce(0) { $0 << 8 | data.u8(start + 3 + i * size + $1) } }
        let base = start + 2 + (count + 1) * size
        return (zip(offsets, offsets.dropFirst()).map { base + $0..<base + max($0, $1) }, base + offsets[count])
    }

    // numbers, then what they set. The settings of two bytes are 1200 and up
    private static func settings(_ data: Bytes, _ range: Range<Int>) -> [Int: [Double]] {
        var all: [Int: [Double]] = [:], numbers: [Double] = [], at = range.lowerBound
        while at < range.upperBound {
            let b = data.u8(at)
            at += 1
            switch b {
            case 0...21:
                var key = b
                if b == 12 {
                    key = 1200 + data.u8(at)
                    at += 1
                }
                all[key] = numbers
                numbers = []
            case 28:
                numbers.append(Double(data.i16(at)))
                at += 2
            case 29:
                numbers.append(Double(Int32(truncatingIfNeeded: data.u32(at))))
                at += 4
            case 30:
                // a decimal number, two digits to a byte. None of the settings read here are one
                while at < range.upperBound, data.u8(at) & 15 != 15 { at += 1 }
                at += 1
                numbers.append(0)
            case 32...246: numbers.append(Double(b - 139))
            case 247...250:
                numbers.append(Double((b - 247) * 256 + data.u8(at) + 108))
                at += 1
            case 251...254:
                numbers.append(Double(-(b - 251) * 256 - data.u8(at) - 108))
                at += 1
            default: break
            }
        }
        return all
    }

    private static func parts(_ data: Bytes, _ start: Int, _ count: Int) -> [Int] {
        if data.u8(start) == 0 { return (0..<count).map { data.u8(start + 1 + $0) } }
        var all: [Int] = []
        for i in 0..<data.u16(start + 1) {
            let range = start + 3 + 3 * i, next = min(data.u16(range + 3), count)
            all += Array(repeating: data.u8(range + 2), count: max(0, next - all.count))
        }
        return all
    }

    // runs a letter's program
    private struct Pen {
        let data: Bytes, shared: [Range<Int>], own: [Range<Int>]
        var steps: [FontFile.Step] = []
        private var at = SIMD2<Double>.zero, start: SIMD2<Double>?
        private var stack: [Double] = [], hints = 0

        init(data: Bytes, shared: [Range<Int>], own: [Range<Int>]) { (self.data, self.shared, self.own) = (data, shared, own) }

        mutating func close() {
            if let start { steps.append(.line(start)) }
            start = nil
        }
        private mutating func move(_ x: Double, _ y: Double) {
            close()
            at += SIMD2(x, y)
            start = at
            steps.append(.move(at))
        }
        private mutating func line(_ x: Double, _ y: Double) {
            at += SIMD2(x, y)
            steps.append(.line(at))
        }
        private mutating func curve(_ d: [Double]) {
            let a = at + SIMD2(d[0], d[1]), b = a + SIMD2(d[2], d[3])
            at = b + SIMD2(d[4], d[5])
            steps.append(.cubic(a, b, at))
        }
        private mutating func addHints() {
            hints += stack.count / 2
            stack = []
        }

        // true when the letter is done
        mutating func run(_ range: Range<Int>, depth: Int) -> Bool {
            guard depth < 11 else { return true }
            var i = range.lowerBound
            while i < range.upperBound {
                let b = data.u8(i)
                i += 1
                switch b {
                case 28:
                    stack.append(Double(data.i16(i)))
                    i += 2
                case 32...246: stack.append(Double(b - 139))
                case 247...250:
                    stack.append(Double((b - 247) * 256 + data.u8(i) + 108))
                    i += 1
                case 251...254:
                    stack.append(Double(-(b - 251) * 256 - data.u8(i) - 108))
                    i += 1
                case 255:
                    stack.append(Double(Int32(truncatingIfNeeded: data.u32(i))) / 65536)
                    i += 4
                case 10, 29:
                    let routines = b == 10 ? own : shared
                    let number = Int(stack.popLast() ?? 0) + (routines.count < 1240 ? 107 : routines.count < 33900 ? 1131 : 32768)
                    guard routines.indices.contains(number) else { return true }
                    if run(routines[number], depth: depth + 1) { return true }
                case 11: return false
                case 14: return true
                case 1, 3, 18, 23: addHints()
                case 19, 20:
                    addHints()
                    i += (hints + 7) / 8
                case 12:
                    flex(data.u8(i))
                    i += 1
                    stack = []
                default:
                    draw(b)
                    stack = []
                }
            }
            return false
        }

        private mutating func draw(_ command: Int) {
            let s = stack, n = s.count
            switch command {
            // the width can come before the first move, so the last numbers count
            case 21: if n >= 2 { move(s[n - 2], s[n - 1]) }
            case 22: if n >= 1 { move(s[n - 1], 0) }
            case 4: if n >= 1 { move(0, s[n - 1]) }
            case 5: for i in stride(from: 0, to: n - 1, by: 2) { line(s[i], s[i + 1]) }
            case 6, 7: for i in 0..<n { (i % 2 == 0) == (command == 6) ? line(s[i], 0) : line(0, s[i]) }
            case 8, 24:  // curves, and a line at the end
                var i = 0
                while i + 6 <= n {
                    curve(Array(s[i..<i + 6]))
                    i += 6
                }
                if command == 24, i + 2 <= n { line(s[i], s[i + 1]) }
            case 25:  // lines, and a curve at the end
                guard n >= 6 else { return }
                for i in stride(from: 0, to: n - 7, by: 2) { line(s[i], s[i + 1]) }
                curve(Array(s[(n - 6)...]))
            case 26, 27:  // curves that start and end upright, or level
                var i = n % 4 == 0 ? 0 : 1, side = i == 1 ? s[0] : 0
                while i + 4 <= n {
                    curve(command == 26 ? [side, s[i], s[i + 1], s[i + 2], 0, s[i + 3]] : [s[i], side, s[i + 1], s[i + 2], s[i + 3], 0])
                    (i, side) = (i + 4, 0)
                }
            case 30, 31:  // curves that start upright and end level, and the other way around, in turn
                var i = 0, level = command == 31
                while i + 4 <= n {
                    let last = n - i == 5 ? s[i + 4] : 0
                    curve(level ? [s[i], 0, s[i + 1], s[i + 2], last, s[i + 3]] : [0, s[i], s[i + 1], s[i + 2], s[i + 3], last])
                    (i, level) = (i + 4, !level)
                }
            default: break
            }
        }

        // two shallow curves
        private mutating func flex(_ command: Int) {
            let s = stack
            switch command {
            case 34 where s.count >= 7:
                curve([s[0], 0, s[1], s[2], s[3], 0])
                curve([s[4], 0, s[5], -s[2], s[6], 0])
            case 35 where s.count >= 12:
                curve(Array(s[0..<6]))
                curve(Array(s[6..<12]))
            case 36 where s.count >= 9:
                curve([s[0], s[1], s[2], s[3], s[4], 0])
                curve([s[5], 0, s[6], s[7], s[8], -(s[1] + s[3] + s[7])])
            case 37 where s.count >= 11:
                let x = s[0] + s[2] + s[4] + s[6] + s[8], y = s[1] + s[3] + s[5] + s[7] + s[9]
                curve(Array(s[0..<6]))
                curve(Array(s[6..<10]) + (abs(x) > abs(y) ? [s[10], -y] : [-x, s[10]]))
            default: break
            }
        }
    }
}
#endif
