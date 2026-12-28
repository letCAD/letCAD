import Foundation
import OCCTSwift

/// A round hole for a cut, that can be wider at the surface or pointed at the bottom: a counterbore, a nut trap, a drilled
/// hole. With `import Parts`, every kind of `Hole` makes one when it is written without its depth:
///
/// ```swift
/// Box(40, 20, 8).cut(on: .bottom) { Hole.counterbore(.m3).at(x: 12) }
/// ```
///
/// The cut says how deep the hole goes, and the wider part is always at the surface, and whole, even when the cut's `depth`
/// is less than its own. Anywhere but in a cut, as in `extruded(h:)` or when it is subtracted from a sketch, it is flat like
/// the other profiles: a circle as wide as the hole.
public struct HoleProfile: Profile, ProfilePrimitive {
    // what is wider at the surface
    package enum Opening: Sendable {
        case cone(diameter: Double)  // 90°
        case bore(diameter: Double, depth: Double)
        case hex(acrossFlats: Double, depth: Double)  // a corner along x
    }

    public let diameter: Double
    let opening: Opening?
    let tip: Double?  // the angle of the cone at the bottom, below the cut's depth
    let longest: Double?  // it stops there when the cut goes further

    package init(d diameter: Double, opening: Opening? = nil, tip: Double? = nil, longest: Double? = nil) {
        (self.diameter, self.opening, self.longest) = (diameter, opening, longest)
        self.tip = tip.flatMap { $0 > 0 && $0 < 180 ? $0 : nil }
    }

    // the same with a cone at the bottom
    package func pointed(_ tip: Double?) -> HoleProfile { HoleProfile(d: diameter, opening: opening, tip: tip, longest: longest) }

    public var description: String {
        switch opening {
        case nil: "Hole ⌀\(diameter)"
        case .cone(let d): "Countersink ⌀\(diameter) to ⌀\(d)"
        case .bore(let d, _): "Counterbore ⌀\(diameter) to ⌀\(d)"
        case .hex(let flats, _): "Nut trap ⌀\(diameter), \(flats) across"
        }
    }

    private var hole: Circle { Circle(d: diameter) }

    var issues: [String] {
        switch opening {
        case .cone(let wide) where wide <= diameter: ["\(self) has no cone: the head must be wider than the hole"]
        case .bore(let wide, _) where wide <= diameter, .hex(let wide, _) where wide <= diameter: ["\(self) isn't wider at the surface than the hole"]
        default: []
        }
    }

    func tool(depth: Double) -> Shape? { hole.tool(depth: depth) }
    func preview(depth: Double) -> SketchNode? { hole.preview(depth: depth) }
    func flatten() -> Flat { hole.flatten() }
    func contour() -> [Contour] { hole.contour() }

    func cutter(depth: Double, surface: Double) -> Shape? {
        guard diameter > 0 else { return nil }
        var r = LetCAD.render(solid(depth, surface))
        return r.issues.isEmpty ? r.fused() : nil
    }

    func cutterPreview(depth: Double, surface: Double) -> SketchNode? {
        guard diameter > 0 else { return nil }
        return Sketched.union(sketched(solid(depth, surface)).solids)
    }

    // from the bottom to the margin above 0; `surface` is where the cut begins, at 0 or on that margin
    private func solid(_ depth: Double, _ surface: Double) -> Group {
        let r = diameter / 2, top = SideFrame.margin
        let bottom = max(-depth, surface - (longest ?? .infinity))
        var pocket: Extruded?
        // the side of what is turned, from the surface down to where it is as wide as the hole
        var side: [SIMD2<Double>] = [[r, surface]]
        switch opening {
        case .cone(let d) where d > diameter: side = [[d / 2, surface], [r, surface - (d / 2 - r)]]
        case .bore(let d, let h) where d > diameter && h > 0: side = [[d / 2, surface], [d / 2, surface - h], [r, surface - h]]
        case .hex(let flats, let h) where flats > diameter && h > 0: pocket = Extruded(Outline.regular(6, acrossFlats: flats), h: top - surface + h)
        default: break
        }
        if surface < top - 1e-6 { side.insert([side[0].x, top], at: 0) }
        if bottom < side[side.count - 1].y - 1e-6 { side.append([r, bottom]) }
        let end = side[side.count - 1].y
        let point = tip.map { end - r / tan($0 / 2 * .pi / 180) } ?? end
        let turned = Revolved(Outline([[0, point]] + side.reversed() + [[0, side[0].y]]))
        guard let pocket else { return Group([turned]) }
        return Group([turned, pocket.offset(z: top - pocket.height)])
    }
}
