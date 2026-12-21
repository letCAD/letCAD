import OCCTSwift

// The colour a part is shown in, in letCAD Studio and in the STEP it writes for CAD. Every solid has one, `.automatic`
// unless its struct says otherwise:
//
//     struct Lid: Solid {
//         var color: Color = "#e8994a"
//         var body: some Solid { Box(60, 40, 3) }
//     }
//
// It is OCCTSwift's own `Color`, so the name means the same whether a file imports LetCAD, OCCTSwift or both, and
// `.red`, `.gray` and `Color(red255: 232, green255: 153, blue255: 74)` work too.
public typealias Color = OCCTSwift.Color

extension Color: @retroactive ExpressibleByStringLiteral {
    // left to the viewer: its layer's colour, or the usual one
    public static var automatic: Color { .clear }

    // a literal can't fail: one that isn't "#rrggbb" is as good as automatic, and the build says so in its issues
    private static let unreadable = Color(red: 0, green: 0, blue: 0, alpha: -1)

    public init(stringLiteral hex: String) {
        guard hex.count == 7, hex.first == "#", hex.dropFirst().allSatisfy(\.isHexDigit), let rgb = Int(hex.dropFirst(), radix: 16) else {
            self = .unreadable
            return
        }
        self.init(red255: rgb >> 16, green255: rgb >> 8 & 0xff, blue255: rgb & 0xff)
    }

    // 0xRRGGBB, nil when automatic; a part can't be see-through, so any other alpha is left out
    public var rgb: Int? {
        guard alpha > 0 else { return nil }
        return [red, green, blue].reduce(0) { $0 << 8 | Int((min(max($1, 0), 1) * 255).rounded()) }
    }

    var isUnreadable: Bool { alpha < 0 }
}

extension Solid {
    public var color: Color { .automatic }
}

// a colour given in the code, and the struct whose `color` it is
struct Paint: Equatable {
    var rgb: Int
    var owner: String?  // nil for `.part(_:color:)`
}

extension Color {
    // as the `color` of this solid; nil when automatic
    func paint(of solid: any Solid) -> Paint? {
        rgb.map { Paint(rgb: $0, owner: String(describing: type(of: solid)).split(separator: "<").first.map(String.init)) }
    }

    func issue(of solid: any Solid) -> String? {
        isUnreadable ? "\(type(of: solid)): its colour is not written \"#rrggbb\", like \"#e8994a\"" : nil
    }
}

// A struct's colour is for everything in its body that isn't a part of its own: a red knob joined to a blue lid is
// blue, as they are one part. The parts inside keep their colour, and take this one when they have none. Ghosts don't,
// a bought battery isn't the colour of the case around it.
extension Rendered {
    func painted(by solid: any Solid) -> Rendered {
        var r = self
        if let issue = solid.color.issue(of: solid) { r.issues.append(issue) }
        guard let paint = solid.color.paint(of: solid) else { return r }
        if !r.solids.isEmpty { r.paint = paint }
        for i in r.parts.indices where !r.parts[i].ghost && r.parts[i].color == nil { r.parts[i].color = paint.rgb }
        return r
    }
}

// the same in the instant preview
extension Sketched {
    func painted(by solid: any Solid) -> Sketched {
        var s = self
        if let issue = solid.color.issue(of: solid) { s.issues.append(issue) }
        guard let paint = solid.color.paint(of: solid) else { return s }
        if !s.solids.isEmpty { s.paint = paint }
        for i in s.parts.indices where !s.parts[i].ghost && s.parts[i].paint == nil { s.parts[i].paint = paint }
        return s
    }
}

extension Solid {
    // The colour of each part that has one, by name, and the struct whose `color` gives it, nil for `.part(_:color:)`.
    // "body" is what isn't a named part. Read from the instant preview, so nothing is built
    public func partColors() -> [(name: String, rgb: Int, owner: String?)] {
        sketched(self).allParts.compactMap { part in part.paint.map { (part.name, $0.rgb, $0.owner) } }
    }
}
