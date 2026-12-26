import Foundation
import OCCTSwift
#if canImport(CoreText)
import CoreText
#endif

/// Lettering, as a profile: cut it into a side to engrave it, stand it up with `Extruded` and add it to emboss it.
/// It is centred on the origin like the other profiles. `size` is the font size in mm: capitals are about 0.7 of it.
///
/// ```swift
/// .cut(on: .top, depth: 0.6) { Text("HELLO", size: 8) }                 // engraved
/// Box(40, 20, 3).adding { Extruded(Text("v2", size: 6), h: 0.8).offset(z: 3) }  // embossed
/// ```
///
/// Any font installed on the computer works, by its PostScript name, such as "Helvetica-Bold" or "Menlo-Regular". Linux
/// seldom has Helvetica: Liberation Sans, drawn to the same widths, takes its place there when it is installed.
public struct Text: Profile, ProfilePrimitive {
    public var string: String
    public var size: Double
    public var font: String

    /// A line of text, `size` high.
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
        return nested(contours.map(\.points)).map { Island(outer: contours[$0.outer], holes: $0.holes.map { contours[$0] }) }
    }

    func flatten() -> Flat {
        Flat(faces: islands.compactMap { island in
            guard let outer = island.outer.wire(at: 0) else { return nil }
            let holes = island.holes.compactMap { $0.wire(at: 0) }
            return holes.isEmpty ? Shape.face(from: outer) : Shape.face(outer: outer, holes: holes)
        })
    }

    func contour() -> [Contour] { islands.map { Contour(outer: $0.outer.points, holes: $0.holes.map(\.points), curved: [$0.outer.curved] + $0.holes.map(\.curved)) } }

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
            let solid = SketchNode.extruded(island.outer.points, height: h, curved: island.outer.curved)
            guard !island.holes.isEmpty else { return solid }
            return .subtract(solid, .union(island.holes.map { .extruded($0.points, height: h + 2, curved: $0.curved).placed(.translation(SIMD3(0, 0, -1))) }))
        }
        guard !letters.isEmpty else { return nil }
        return Sketched.union(letters)?.placed(.translation(SIMD3(0, 0, -depth)))
    }

    // the outlines of the letters, in mm, centred on the origin
    static func contours(_ string: String, size: Double, font name: String) -> [Outline] {
        guard !string.isEmpty, size > 0 else { return [] }
        let drawn = Text.letters(string, size: size, font: name)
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
    }

    private typealias Drawn = (start: SIMD2<Double>, segments: [Outline.Segment])

    #if canImport(CoreText)
    private static func letters(_ string: String, size: Double, font name: String) -> [Drawn] {
        let font = CTFontCreateWithName(name as CFString, CGFloat(size), nil)
        let text = NSAttributedString(string: string, attributes: [NSAttributedString.Key(kCTFontAttributeName as String): font])
        let line = CTLineCreateWithAttributedString(text)
        var drawn: [Drawn] = []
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
        return drawn
    }
    #else
    var issues: [String] {
        guard !string.isEmpty, InstalledFonts.shared.font(font) == nil else { return [] }
        return ["There is no font installed to write \"\(string)\" with. On Ubuntu and Debian: sudo apt install fonts-liberation"]
    }

    // the letters are read from the font's own file
    private static func letters(_ string: String, size: Double, font name: String) -> [Drawn] {
        var drawn: [Drawn] = []
        for letter in InstalledFonts.shared.font(name)?.outlines(string, size: size) ?? [] {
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
            for step in letter {
                switch step {
                case .move(let p):
                    finish()
                    (start, at) = (p, p)
                case .line(let p): add(.line(to: p))
                case .quadratic(let q, let p): add(.curve(at + (q - at) * (2.0 / 3), p + (q - p) * (2.0 / 3), to: p))
                case .cubic(let a, let b, let p): add(.curve(a, b, to: p))
                }
            }
            finish()
        }
        return drawn
    }
    #endif
}

// the area inside a closed outline of straight lines
func area(_ p: [SIMD2<Double>]) -> Double {
    var twice = 0.0
    for (a, b) in zip(p, p.dropFirst() + p.prefix(1)) { twice += a.x * b.y - b.x * a.y }
    return abs(twice) / 2
}

// whether the point is inside the closed outline, by counting crossings
func encloses(_ p: [SIMD2<Double>], _ point: SIMD2<Double>) -> Bool {
    var inside = false
    for (a, b) in zip(p, p.dropFirst() + p.prefix(1)) where (a.y > point.y) != (b.y > point.y) {
        if point.x < a.x + (point.y - a.y) / (b.y - a.y) * (b.x - a.x) { inside.toggle() }
    }
    return inside
}
