import Foundation
import Shapes

// T-slot aluminium extrusion of the 20 series (2020, 2040, 2060, 2080), slot 6, standing on z = 0 and going up
// `length`. The outside, the slot opening, the lip and the M5 bore are the standard sizes; the cavity behind
// the slot is drawn simplified, with straight 45° flanks.
//
//     Extrusion(.p2040, length: 300).rotated(90, around: .y)   // lying along X
public struct Extrusion: Solid {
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

    public static let grid: Double = 20  // the size of one square
    public static let slotOpening: Double = 6.2
    public static let lip: Double = 1.8  // how thick the face is at the slot
    public static let slotDepth: Double = 6.1  // from the face to the bottom of the cavity
    public static let cavityWidth: Double = 11  // behind the lip, where a T-nut turns
    public static let bore: Double = 4.2  // the centre hole, tapped M5
    public static let bolt = Metric.m5  // the screws and T-nuts it takes

    public var profile: Size
    public var length: Double

    public init(_ profile: Size, length: Double) { (self.profile, self.length) = (profile, length) }

    public var width: Double { Self.grid }
    public var depth: Double { Self.grid * Double(profile.units) }

    // the cross section of one 20 x 20 square, around the origin
    static var section: Outline {
        let (h, o, c) = (grid / 2, slotOpening / 2, cavityWidth / 2)
        let lipEnd = h - lip, bottom = h - slotDepth
        let flank = lipEnd - 1  // the cavity is full width 1 mm behind the lip, then narrows at 45°
        // along the +X face going up, then turned for the other three
        let notch: [SIMD2<Double>] = [
            [h, -o], [lipEnd, -o], [lipEnd, -c], [flank, -c], [flank - (c - o), -o], [bottom, -o],
            [bottom, o], [flank - (c - o), o], [flank, c], [lipEnd, c], [lipEnd, o], [h, o],
        ]
        var points: [SIMD2<Double>] = []
        for side in 0..<4 {
            let a = Double(side) * .pi / 2
            let turn = { (p: SIMD2<Double>) in SIMD2(p.x * cos(a) - p.y * sin(a), p.x * sin(a) + p.y * cos(a)) }
            points += ([SIMD2(h, -h)] + notch).map(turn)
        }
        return Outline(points)
    }

    public var body: some Solid {
        let squares = profile.units
        Group {
            for i in 0..<squares {
                Extruded(Self.section, h: length).offset(y: (Double(i) - Double(squares - 1) / 2) * Self.grid)
            }
        }
        .subtracting {
            for i in 0..<squares {
                Cylinder(d: Self.bore, h: length + 2).offset(y: (Double(i) - Double(squares - 1) / 2) * Self.grid, z: -1)
            }
        }
    }
}
