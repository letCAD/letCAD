import LetCAD

/// T-slot aluminium extrusion of the 20 series (2020, 2040, 2060, 2080), slot 6, standing on z = 0 and going up
/// `length`. The outside, the slot opening, the lip and the M5 bore are the standard sizes; the cavity behind
/// the slot is drawn simplified, with straight 45° flanks.
///
/// ```swift
/// Extrusion(.p2040, length: 300).rotated(90, around: .y)   // lying along X
/// ```
public struct Extrusion: Solid {
    /// The profile, by its outside size: `.p2040` is 20 x 40 mm.
    public enum Size: Sendable, CaseIterable {
        case p2020, p2040, p2060, p2080

        public var units: Int {
            switch self {
            case .p2020: 1
            case .p2040: 2
            case .p2060: 3
            case .p2080: 4
            }
        }
    }

    /// The size of one square.
    public static let grid: Double = 20
    public static let slotOpening: Double = 6.2
    /// How thick the face is at the slot.
    public static let lip: Double = 1.8
    /// From the face to the bottom of the cavity.
    public static let slotDepth: Double = 6.1
    /// Behind the lip, where a T-nut turns.
    public static let cavityWidth: Double = 11
    /// The centre hole, tapped M5.
    public static let bore: Double = 4.2
    /// The screws and T-nuts it takes.
    public static let bolt = Metric.m5

    public var profile: Size
    public var length: Double

    /// A length of extrusion, standing on z = 0.
    public init(_ profile: Size, length: Double) { (self.profile, self.length) = (profile, length) }

    public var width: Double { Self.grid }
    public var depth: Double { Self.grid * Double(profile.units) }

    // One T-slot, as the cutter for the +X face, drawn from the outside in: the opening through the lip, the
    // cavity behind it where a T-nut turns, its 45° flanks back to the opening's width, and the floor.
    // Half is drawn and mirrored across the slot's middle; it starts 1 mm outside the face so the cut is clean.
    static var slot: Outline {
        let face = grid / 2
        return Outline(mirroredAcross: .x) {
            let outside = Line(), opening = Line(), underLip = Line(), cavity = Line(), flank = Line(), neck = Line(), floor = Line()
            outside.start == [face + 1, 0]; outside.heading == 90; outside.length == slotOpening / 2
            opening.heading == 180; opening.end.x == face - lip
            underLip.heading == 90; underLip.end.y == cavityWidth / 2
            cavity.heading == 180; cavity.length == 1  // full width 1 mm behind the lip
            flank.heading == 225; flank.end.y == slotOpening / 2
            neck.heading == 180; neck.end.x == face - slotDepth
            floor.heading == -90; floor.end.y == 0
        }
    }

    // one 20 x 20 square: a T-slot in each face, and the bore down the middle
    var square: some Solid {
        Box(Self.grid, Self.grid, length)
            .subtracting {
                Extruded(Self.slot, h: length + 2).offset(z: -1).repeated(4)
                Cylinder(d: Self.bore, h: length + 2).offset(z: -1)
            }
    }

    public var body: some Solid {
        square.at(Pattern.row(profile.units, spacing: Self.grid, along: .y))
    }
}
