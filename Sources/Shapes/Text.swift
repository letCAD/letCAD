import Foundation
import OCCTSwift
#if canImport(CoreText)
import CoreText
#endif

// Lettering, as a profile: cut it into a side to engrave it, stand it up with `Extruded` and add it to emboss it.
// It is centred on the origin like the other profiles. `size` is the font size in mm: capitals are about 0.7 of it.
//
//     .cut(on: .top, depth: 0.6) { Text("FAHLO", size: 8) }                 // engraved
//     Box(40, 20, 3).adding { Extruded(Text("v2", size: 6), h: 0.8).offset(z: 3) }  // embossed
//
// Any font installed on the Mac works, by its PostScript name, such as "Helvetica-Bold" or "Menlo-Regular".
public struct Text: Profile, ProfilePrimitive {
    public var string: String
    public var size: Double
    public var font: String

    public init(_ string: String, size: Double = 5, font: String = "Helvetica-Bold") {
        (self.string, self.size, self.font) = (string, size, font)
    }

    public var description: String { "Text \"\(string)\"" }

    // each letter's outer outline with the holes inside it, like the middle of an "o"
    struct Island {
        var outer: Outline
        var holes: [Outline]
    }

    var islands: [Island] {
        let contours = Text.contours(string, size: size, font: font)
        guard !contours.isEmpty else { return [] }
        let flat = contours.map(\.points)
        // how many others each one is inside: even is solid, odd is a hole
        let inside = flat.indices.map { i in
            flat.indices.filter { j in j != i && area(flat[j]) > area(flat[i]) && encloses(flat[j], flat[i][0]) }
        }
        var islands: [Int: Island] = [:]
        for i in contours.indices where inside[i].count % 2 == 0 { islands[i] = Island(outer: contours[i], holes: []) }
        for i in contours.indices where inside[i].count % 2 == 1 {
            // its letter is the smallest outline around it that is solid
            guard let parent = inside[i].filter({ inside[$0].count == inside[i].count - 1 }).min(by: { area(flat[$0]) < area(flat[$1]) })
            else { continue }
            islands[parent]?.holes.append(contours[i])
        }
        return islands.keys.sorted().compactMap { islands[$0] }
    }

    func tool(depth: Double) -> Shape? {
        let letters = islands.compactMap { island -> Shape? in
            guard let outer = island.outer.wire(at: -depth) else { return nil }
            let holes = island.holes.compactMap { $0.wire(at: -depth) }
            let face = holes.isEmpty ? Shape.face(from: outer) : Shape.face(outer: outer, holes: holes)
            return face?.extruded(by: SIMD3(0, 0, depth + SideFrame.margin))?.orientedForward()
        }
        guard !letters.isEmpty else { return nil }
        return fuse(letters).shape
    }

    func preview(depth: Double) -> SketchNode? {
        let h = depth + SideFrame.margin
        let letters = islands.map { island -> SketchNode in
            let solid = SketchNode.extruded(island.outer.points, height: h)
            guard !island.holes.isEmpty else { return solid }
            return .subtract(solid, .union(island.holes.map { .extruded($0.points, height: h + 2).placed(.translation(SIMD3(0, 0, -1))) }))
        }
        guard !letters.isEmpty else { return nil }
        return Sketched.union(letters)?.placed(.translation(SIMD3(0, 0, -depth)))
    }

    // the outlines of the letters, in mm, centred on the origin
    static func contours(_ string: String, size: Double, font name: String) -> [Outline] {
        #if canImport(CoreText)
        guard !string.isEmpty, size > 0 else { return [] }
        let font = CTFontCreateWithName(name as CFString, CGFloat(size), nil)
        let text = NSAttributedString(string: string, attributes: [NSAttributedString.Key(kCTFontAttributeName as String): font])
        let line = CTLineCreateWithAttributedString(text)
        var drawn: [(start: SIMD2<Double>, segments: [Outline.Segment])] = []
        for run in CTLineGetGlyphRuns(line) as! [CTRun] {
            let attributes = CTRunGetAttributes(run) as NSDictionary
            let runFont = attributes[kCTFontAttributeName as String].map { $0 as! CTFont } ?? font
            let count = CTRunGetGlyphCount(run)
            var glyphs = [CGGlyph](repeating: 0, count: count)
            var positions = [CGPoint](repeating: .zero, count: count)
            CTRunGetGlyphs(run, CFRange(location: 0, length: 0), &glyphs)
            CTRunGetPositions(run, CFRange(location: 0, length: 0), &positions)
            for (glyph, position) in zip(glyphs, positions) {
                guard let path = CTFontCreatePathForGlyph(runFont, glyph, nil) else { continue }
                let shift = SIMD2(Double(position.x), Double(position.y))
                var start = SIMD2<Double>.zero, at = start
                var segments: [Outline.Segment] = []
                func finish() {
                    if segments.count > 1 { drawn.append((start, segments)) }
                    segments = []
                }
                func add(_ segment: Outline.Segment) {
                    let d = segment.end - at
                    if (d * d).sum() > 1e-12 { segments.append(segment) }
                    at = segment.end
                }
                path.applyWithBlock { element in
                    let p = element.pointee.points
                    let point = { (i: Int) in SIMD2(Double(p[i].x), Double(p[i].y)) + shift }
                    switch element.pointee.type {
                    case .moveToPoint:
                        finish()
                        start = point(0)
                        at = start
                    case .addLineToPoint:
                        add(.line(to: point(0)))
                    case .addQuadCurveToPoint:
                        // the same curve as a cubic
                        let (q, end) = (point(0), point(1))
                        add(.curve(at + (q - at) * (2.0 / 3), end + (q - end) * (2.0 / 3), to: end))
                    case .addCurveToPoint:
                        add(.curve(point(0), point(1), to: point(2)))
                    case .closeSubpath:
                        finish()
                        at = start
                    @unknown default:
                        break
                    }
                }
                finish()
            }
        }
        // centred on the origin
        let all = drawn.flatMap { [$0.start] + $0.segments.map(\.end) }
        guard let first = all.first else { return [] }
        let low = all.reduce(first) { pointwiseMin($0, $1) }, high = all.reduce(first) { pointwiseMax($0, $1) }
        let centre = (low + high) / 2
        return drawn.map { contour in
            Outline(contour.start - centre, contour.segments.map { segment in
                switch segment {
                case .line(let p): .line(to: p - centre)
                case .arc(let m, let p): .arc(through: m - centre, to: p - centre)
                case .curve(let a, let b, let p): .curve(a - centre, b - centre, to: p - centre)
                case .corner(let p, let r): .corner(p - centre, r: r)
                }
            })
        }
        #else
        return []
        #endif
    }
}

// the area inside a closed outline of straight lines
private func area(_ p: [SIMD2<Double>]) -> Double {
    abs(zip(p, p.dropFirst() + p.prefix(1)).map { $0.x * $1.y - $1.x * $0.y }.reduce(0, +)) / 2
}

// whether the point is inside the closed outline, by counting crossings
private func encloses(_ p: [SIMD2<Double>], _ point: SIMD2<Double>) -> Bool {
    var inside = false
    for (a, b) in zip(p, p.dropFirst() + p.prefix(1)) where (a.y > point.y) != (b.y > point.y) {
        if point.x < a.x + (point.y - a.y) / (b.y - a.y) * (b.x - a.x) { inside.toggle() }
    }
    return inside
}
