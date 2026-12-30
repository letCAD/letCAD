import LetCAD

/// A round magnet, standing on z = 0 around the Z axis. Magnets are sold by their diameter and height, so any size can be
/// written. The usual ones for printed parts are 6 x 2, 6 x 3, 8 x 3, 10 x 2 and 10 x 3 mm. `Hole.magnet` is the pocket.
///
/// ```swift
/// Box(40, 40, 6)
///     .cut(on: .bottom) {
///         for p in Pattern.corners(26, 26) { Hole.magnet(d: 6, h: 2).at(x: p.x, y: p.y) }
///     }
/// ```
///
/// Makers allow themselves 0.1 mm more or less each way.
public struct Magnet: Solid {
    public var diameter: Double
    public var height: Double

    public init(d diameter: Double, h height: Double) { (self.diameter, self.height) = (diameter, height) }

    public var body: some Solid {
        // the plating rounds the edges a little
        Cylinder(d: diameter, h: height)
            .fillet(min(0.2, height / 4, diameter / 4))
    }
}

extension Hole {
    /// The pocket a round magnet is pushed or glued into, `fit` larger than the magnet across. It is 0.2 mm deeper than
    /// `height`, so the magnet never sticks out, or as deep as `depth`: `Hole.magnet(d: 6, h: 2).offset(z: top)`.
    public static func magnet(d diameter: Double, h height: Double, fit: Double = 0.2, depth: Double? = nil) -> Hole {
        Hole(kind: .plain(diameter: diameter + fit), depth: depth ?? height + 0.2)
    }

    /// The pocket for a round magnet, in a cut: `.cut(on: .bottom) { Hole.magnet(d: 6, h: 2) }`. It is as deep as the magnet
    /// needs, 0.2 mm more than its height, and never deeper than the cut.
    // `let hole = Hole.magnet(d: 6, h: 2)` is the solid, like `insert`
    @_disfavoredOverload public static func magnet(d diameter: Double, h height: Double, fit: Double = 0.2, depth: Double? = nil) -> HoleProfile {
        let hole: Hole = magnet(d: diameter, h: height, fit: fit, depth: depth)
        return hole.profile(longest: hole.depth)
    }
}
