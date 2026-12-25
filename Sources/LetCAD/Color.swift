import OCCTSwift

/// The colour a part is shown in, in letCAD Studio and in the STEP it writes for CAD. Every solid has one, `.automatic`
/// unless its struct says otherwise:
///
/// ```swift
/// struct Lid: Solid {
///     let color = "#e8994a"
///     var body: some Solid { Box(60, 40, 3) }
/// }
/// ```
///
/// Without a type that is a String, which works as well as a `Color`.
/// It is OCCTSwift's own `Color`, so the name means the same whether a file imports LetCAD, OCCTSwift or both, and
/// `.red`, `.gray` and `Color(red255: 232, green255: 153, blue255: 74)` work too.
public typealias Color = OCCTSwift.Color

extension Color: @retroactive ExpressibleByStringLiteral {
    /// Left to the viewer: its layer's colour, or the usual one.
    public static var automatic: Color { .clear }

    // a literal can't fail: one that isn't "#rrggbb" is as good as automatic, and the build says so in its issues
    private static let unreadable = Color(red: 0, green: 0, blue: 0, alpha: -1)

    /// A colour written `"#rrggbb"`.
    public init(stringLiteral hex: String) {
        guard hex.count == 7, hex.first == "#", hex.dropFirst().allSatisfy(\.isHexDigit), let rgb = Int(hex.dropFirst(), radix: 16) else {
            self = .unreadable
            return
        }
        self.init(red255: rgb >> 16, green255: rgb >> 8 & 0xff, blue255: rgb & 0xff)
    }

    /// 0xRRGGBB, nil when automatic; a part can't be see-through, so any other alpha is left out.
    public var rgb: Int? {
        guard alpha > 0 else { return nil }
        return [red, green, blue].reduce(0) { $0 << 8 | Int((min(max($1, 0), 1) * 255).rounded()) }
    }

    var isUnreadable: Bool { alpha < 0 }
}

/// What a struct's `color` can be: a `Color`, or the text of one, which is what Swift makes of `let color = "#e8994a"`.
public protocol SolidColor {
    var asColor: Color { get }
}

extension Color: SolidColor {
    public var asColor: Color { self }
}

extension String: SolidColor {
    public var asColor: Color { Color(stringLiteral: self) }
}

extension Solid {
    public var color: Color { .automatic }
}

// a colour given in the code, and by what: a struct's `color`, a `.color(…)` call, or neither for `.part(_:color:)`
struct Paint: Equatable {
    var rgb: Int
    var owner: String? = nil  // the struct
    var at: CodeLine? = nil  // the call
}

/// Where a call is in the code: its file's name, and the line and column of its "(", from 1.
public struct CodeLine: Sendable, Hashable {
    public let file: String
    public let line, column: Int
    let module: String

    // file: as `#fileID` has it, "module/File.swift"
    init(file: String, line: Int, column: Int) {
        (self.file, self.line, self.column) = (file.split(separator: "/").last.map(String.init) ?? file, line, column)
        module = file.split(separator: "/").first.map(String.init) ?? ""
    }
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
        if let issue = solid.color.asColor.issue(of: solid) { r.issues.append(issue) }
        guard let paint = solid.color.asColor.paint(of: solid) else { return r }
        if !r.solids.isEmpty { r.paint = paint }
        for i in r.parts.indices where !r.parts[i].ghost && !r.parts[i].isApart && r.parts[i].color == nil { r.parts[i].color = paint.rgb }
        return r
    }
}

// the same in the instant preview
extension Sketched {
    func painted(by solid: any Solid) -> Sketched {
        var s = self
        if let issue = solid.color.asColor.issue(of: solid) { s.issues.append(issue) }
        guard let paint = solid.color.asColor.paint(of: solid) else { return s }
        if !s.solids.isEmpty { s.paint = paint }
        for i in s.parts.indices where !s.parts[i].ghost && !s.parts[i].isApart && s.parts[i].paint == nil { s.parts[i].paint = paint }
        return s
    }
}

// MARK: - The modifier

extension Solid {
    /// The colour of the part this becomes, and of the parts in it that have none yet, so one written further in wins, as
    /// in SwiftUI. For a shape without a struct of its own; the `color` of a struct is over the ones in its body.
    ///
    /// ```swift
    /// Cylinder(d: 30, h: 5).color("#5b8ec4").part("cap")
    /// ```
    public func color(_ color: Color, file: String = #fileID, line: Int = #line, column: Int = #column) -> Modified {
        let issues = color.isUnreadable ? ["A colour in \(CodeLine(file: file, line: line, column: column).file), line \(line), is not written \"#rrggbb\", like \"#5b8ec4\""] : []
        let paint = color.rgb.map { Paint(rgb: $0, at: CodeLine(file: file, line: line, column: column)) }
        return Modified(self, { input in
            var r = input
            r.issues += issues
            guard let paint else { return r }
            if !r.solids.isEmpty { r.paint = r.paint ?? paint }
            for i in r.parts.indices where r.parts[i].color == nil { r.parts[i].color = paint.rgb }
            return r
        }, preview: { input in
            var s = input
            s.issues += issues
            guard let paint else { return s }
            if !s.solids.isEmpty { s.paint = s.paint ?? paint }
            for i in s.parts.indices where s.parts[i].paint == nil { s.parts[i].paint = paint }
            return s
        })
    }
}

// MARK: - For the viewer

/// A part's colour, and what in the code gives it: the struct whose `color` it is or the `.color(…)` call, neither for `.part(_:color:)`.
public struct PartColor: Sendable, Equatable {
    public let name: String
    /// 0xRRGGBB.
    public let rgb: Int
    public let owner: String?
    public let at: CodeLine?
}

extension Solid {
    /// The colour of each part that has one, "body" for what isn't a named part. Read from the instant preview, so
    /// nothing is built.
    public func partColors() -> [PartColor] {
        sketched(self).allParts.compactMap { part in part.paint.map { PartColor(name: part.name, rgb: $0.rgb, owner: $0.owner, at: $0.at) } }
    }
}
