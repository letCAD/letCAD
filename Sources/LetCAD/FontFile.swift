#if !canImport(CoreText)
import Foundation

// Reads the outlines of letters from a font's file, where there is no CoreText to ask. It knows TrueType and OpenType
// outlines, accented letters and kerning. Letters go left to right, and one the font doesn't have is drawn as its empty box.
struct FontFile {
    enum Step {
        case move(SIMD2<Double>), line(SIMD2<Double>)
        case quadratic(SIMD2<Double>, SIMD2<Double>), cubic(SIMD2<Double>, SIMD2<Double>, SIMD2<Double>)
    }

    private let data: Bytes
    private let tables: [String: Range<Int>]
    private let unitsPerEm: Double
    private let glyphCount: Int
    private let characters: [UInt32: Int]
    private let kerning: [Int: Double]
    private let compact: CompactFont?

    /// The font at `offset` in the file: 0, or one of a collection's.
    init?(_ data: Bytes, at offset: Int = 0) {
        self.data = data
        tables = FontFile.tables(data, at: offset)
        guard let head = tables["head"], let maxp = tables["maxp"], let cmap = tables["cmap"], tables["hmtx"] != nil, tables["hhea"] != nil else { return nil }
        unitsPerEm = Double(data.u16(head.lowerBound + 18))
        glyphCount = data.u16(maxp.lowerBound + 4)
        compact = tables["CFF "].flatMap { CompactFont(data.part($0)) }
        guard unitsPerEm > 0, compact != nil || (tables["glyf"] != nil && tables["loca"] != nil) else { return nil }
        characters = FontFile.characters(data, cmap.lowerBound)
        kerning = tables["kern"].map { FontFile.kerning(data, $0.lowerBound) } ?? [:]
    }

    /// Each letter's outline, `size` high, one after the other from the origin.
    func outlines(_ string: String, size: Double) -> [[Step]] {
        let scale = size / unitsPerEm
        var x = 0.0, before: Int?
        return string.precomposedStringWithCanonicalMapping.unicodeScalars.map { character in
            let glyph = characters[character.value] ?? 0
            if let before { x += kerning[before << 16 | glyph] ?? 0 }
            let shift = SIMD2(x, 0)
            let at = { (p: SIMD2<Double>) in (p + shift) * scale }
            (x, before) = (x + advance(glyph), glyph)
            return (compact?.steps(glyph) ?? steps(glyph)).map { step in
                switch step {
                case .move(let p): .move(at(p))
                case .line(let p): .line(at(p))
                case .quadratic(let a, let p): .quadratic(at(a), at(p))
                case .cubic(let a, let b, let p): .cubic(at(a), at(b), at(p))
                }
            }
        }
    }

    private func advance(_ glyph: Int) -> Double {
        let count = data.u16(tables["hhea"]!.lowerBound + 34)
        return count > 0 ? Double(data.u16(tables["hmtx"]!.lowerBound + 4 * min(glyph, count - 1))) : 0
    }

    // MARK: TrueType

    private func steps(_ glyph: Int, depth: Int = 0) -> [Step] {
        guard glyph < glyphCount, depth < 6, let loca = tables["loca"], let glyf = tables["glyf"] else { return [] }
        let long = data.u16(tables["head"]!.lowerBound + 50) == 1
        let place = { (i: Int) in long ? data.u32(loca.lowerBound + 4 * i) : 2 * data.u16(loca.lowerBound + 2 * i) }
        guard place(glyph + 1) > place(glyph) else { return [] }  // a space
        let start = glyf.lowerBound + place(glyph), contours = data.i16(start)
        return contours < 0 ? composite(start + 10, depth) : simple(start + 10, contours)
    }

    private func simple(_ start: Int, _ contours: Int) -> [Step] {
        guard contours > 0 else { return [] }
        let ends = (0..<contours).map { data.u16(start + 2 * $0) }, count = ends.last! + 1
        var at = start + 2 * contours
        at += 2 + data.u16(at)  // the hinting instructions
        var flags: [Int] = []
        while flags.count < count, at < data.count {
            let flag = data.u8(at)
            at += 1
            flags.append(flag)
            if flag & 8 != 0 {
                flags += Array(repeating: flag, count: data.u8(at))
                at += 1
            }
        }
        guard flags.count >= count else { return [] }
        func coordinates(short: Int, same: Int) -> [Double] {
            var value = 0
            return flags.prefix(count).map { flag in
                if flag & short != 0 {
                    value += flag & same != 0 ? data.u8(at) : -data.u8(at)
                    at += 1
                } else if flag & same == 0 {
                    value += data.i16(at)
                    at += 2
                }
                return Double(value)
            }
        }
        let x = coordinates(short: 2, same: 16), y = coordinates(short: 4, same: 32)
        var all: [Step] = [], first = 0
        for end in ends where end >= first {
            all += FontFile.contour((first...end).map { (SIMD2(x[$0], y[$0]), flags[$0] & 1 != 0) })
            first = end + 1
        }
        return all
    }

    // points off the curve pull it, and between two of them there is one on it, halfway
    private static func contour(_ points: [(at: SIMD2<Double>, on: Bool)]) -> [Step] {
        guard points.count > 1 else { return [] }
        let begin = points.firstIndex { $0.on }
        let start = begin.map { points[$0].at } ?? (points[0].at + points[points.count - 1].at) / 2
        let first = begin.map { $0 + 1 } ?? 0
        var steps: [Step] = [.move(start)], pull: SIMD2<Double>?
        for i in 0..<(begin == nil ? points.count : points.count - 1) {
            let p = points[(first + i) % points.count]
            switch (pull, p.on) {
            case (nil, true): steps.append(.line(p.at))
            case (nil, false): pull = p.at
            case (let q?, true):
                steps.append(.quadratic(q, p.at))
                pull = nil
            case (let q?, false):
                steps.append(.quadratic(q, (q + p.at) / 2))
                pull = p.at
            }
        }
        steps.append(pull.map { .quadratic($0, start) } ?? .line(start))
        return steps
    }

    // an accented letter is made of others
    private func composite(_ start: Int, _ depth: Int) -> [Step] {
        var all: [Step] = [], at = start, more = true
        while more, at < data.count {
            let flags = data.u16(at), glyph = data.u16(at + 2)
            at += 4
            var move = SIMD2<Double>.zero
            // the other way to place it, by matching points, is hardly used
            if flags & 1 != 0 {
                if flags & 2 != 0 { move = SIMD2(Double(data.i16(at)), Double(data.i16(at + 2))) }
                at += 4
            } else {
                if flags & 2 != 0 { move = SIMD2(Double(data.i8(at)), Double(data.i8(at + 1))) }
                at += 2
            }
            var (a, b, c, d) = (1.0, 0.0, 0.0, 1.0)
            let part = { (i: Int) in Double(data.i16(at + 2 * i)) / 16384 }
            if flags & 8 != 0 {
                (a, d) = (part(0), part(0))
                at += 2
            } else if flags & 0x40 != 0 {
                (a, d) = (part(0), part(1))
                at += 4
            } else if flags & 0x80 != 0 {
                (a, b, c, d) = (part(0), part(1), part(2), part(3))
                at += 8
            }
            let place = { (p: SIMD2<Double>) in SIMD2(a * p.x + c * p.y, b * p.x + d * p.y) + move }
            all += steps(glyph, depth: depth + 1).map { step in
                switch step {
                case .move(let p): .move(place(p))
                case .line(let p): .line(place(p))
                case .quadratic(let q, let p): .quadratic(place(q), place(p))
                case .cubic(let q, let r, let p): .cubic(place(q), place(r), place(p))
                }
            }
            more = flags & 0x20 != 0
        }
        return all
    }

    // MARK: Tables

    static func tables(_ data: Bytes, at offset: Int) -> [String: Range<Int>] {
        guard [0x0001_0000, 0x4F54_544F, 0x7472_7565].contains(data.u32(offset)) else { return [:] }  // 1.0, OTTO, true
        var all: [String: Range<Int>] = [:]
        for i in 0..<data.u16(offset + 4) {
            let entry = offset + 12 + 16 * i, start = data.u32(entry + 8), length = data.u32(entry + 12)
            guard start + length <= data.count else { continue }
            all[String(decoding: (0..<4).map { UInt8(data.u8(entry + $0)) }, as: UTF8.self)] = start..<start + length
        }
        return all
    }

    /// Where each font starts: a .ttc file holds several.
    static func fonts(in data: Bytes) -> [Int] {
        guard data.u32(0) == 0x7474_6366 else { return [0] }
        return (0..<min(data.u32(8), 256)).map { data.u32(12 + 4 * $0) }
    }

    private static func characters(_ data: Bytes, _ cmap: Int) -> [UInt32: Int] {
        var formats: [Int: Int] = [:]
        for i in 0..<data.u16(cmap + 2) {
            let platform = data.u16(cmap + 4 + 8 * i), encoding = data.u16(cmap + 6 + 8 * i)
            guard platform == 0 || (platform == 3 && [0, 1, 10].contains(encoding)) else { continue }  // Unicode, or symbols
            let table = cmap + data.u32(cmap + 8 + 8 * i)
            formats[data.u16(table)] = table
        }
        var all: [UInt32: Int] = [:]
        if let table = formats[12] {
            for i in 0..<min(data.u32(table + 12), 65536) {
                let group = table + 16 + 12 * i, first = data.u32(group), last = data.u32(group + 4), glyph = data.u32(group + 8)
                guard last >= first, last <= 0x10FFFF else { continue }
                for c in first...last { all[UInt32(c)] = glyph + c - first }
            }
        } else if let table = formats[4] {
            let half = data.u16(table + 6), ends = table + 14, starts = ends + half + 2, deltas = starts + half, ranges = deltas + half
            for i in 0..<half / 2 {
                let first = data.u16(starts + 2 * i), last = data.u16(ends + 2 * i), delta = data.u16(deltas + 2 * i), range = data.u16(ranges + 2 * i)
                guard last >= first else { continue }
                for c in first...last where c != 0xFFFF {
                    let found = range == 0 ? c : data.u16(ranges + 2 * i + range + 2 * (c - first))
                    let glyph = range != 0 && found == 0 ? 0 : (found + delta) & 0xFFFF
                    if glyph != 0 { all[UInt32(c)] = glyph }
                }
            }
        }
        return all
    }

    private static func kerning(_ data: Bytes, _ kern: Int) -> [Int: Double] {
        guard data.u16(kern) == 0 else { return [:] }
        var all: [Int: Double] = [:], table = kern + 4
        for _ in 0..<data.u16(kern + 2) {
            let coverage = data.u16(table + 4)
            if coverage & 0xFF07 == 1 {  // pairs, along the line
                for i in 0..<data.u16(table + 6) {
                    let pair = table + 14 + 6 * i
                    all[data.u16(pair) << 16 | data.u16(pair + 2)] = Double(data.i16(pair + 4))
                }
            }
            table += data.u16(table + 2)
        }
        return all
    }

    /// The font's names: its PostScript name, such as "Helvetica-Bold", and its full one, "Helvetica Bold".
    static func names(_ data: Bytes, at offset: Int) -> Set<String> {
        guard let name = tables(data, at: offset)["name"]?.lowerBound else { return [] }
        let texts = name + data.u16(name + 4)
        var all: Set<String> = []
        for i in 0..<data.u16(name + 2) {
            let record = name + 6 + 12 * i, platform = data.u16(record)
            guard [4, 6].contains(data.u16(record + 6)) else { continue }
            let start = texts + data.u16(record + 10), length = data.u16(record + 8)
            guard start + length <= data.count else { continue }
            let bytes = (start..<start + length).map { UInt8(data.u8($0)) }
            all.insert(platform == 1 ? String(decoding: bytes, as: UTF8.self)
                : String(decoding: stride(from: 0, to: length - 1, by: 2).map { UInt16(bytes[$0]) << 8 | UInt16(bytes[$0 + 1]) }, as: UTF16.self))
        }
        return all
    }
}

/// Numbers in a font's file, the high byte first. What is past its end reads as 0, so a damaged font draws nothing.
struct Bytes {
    private let bytes: Data
    /// Looks into the file as it is needed, since some fonts are tens of megabytes. nil when it can't be read.
    init?(file: String) {
        guard let bytes = try? Data(contentsOf: URL(fileURLWithPath: file), options: .mappedIfSafe) else { return nil }
        self.bytes = bytes
    }
    private init(_ bytes: Data) { self.bytes = bytes }
    func part(_ range: Range<Int>) -> Bytes { Bytes(Data(bytes[range])) }  // counted from 0 again

    var count: Int { bytes.count }
    func u8(_ i: Int) -> Int { i >= 0 && i < bytes.count ? Int(bytes[i]) : 0 }
    func u16(_ i: Int) -> Int { u8(i) << 8 | u8(i + 1) }
    func u32(_ i: Int) -> Int { u16(i) << 16 | u16(i + 2) }
    func i8(_ i: Int) -> Int { Int(Int8(truncatingIfNeeded: u8(i))) }
    func i16(_ i: Int) -> Int { Int(Int16(truncatingIfNeeded: u16(i))) }
}
#endif
