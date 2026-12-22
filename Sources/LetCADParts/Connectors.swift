import LetCAD

// Openings for connectors, drawn as profiles for `cut(on:)`, and the connector itself as a block to show
// as a ghost. Each profile is centred: place it with `.at(x:y:)` from the middle of the connector.
//
//     .cut(on: .front, from: .bottom) { USBC.cutout().at(y: 6) }

// USB Type-C. The receptacle's shell is 8.94 x 3.26 mm on the common mid-mount and top-mount parts, and a
// cable's plug overmould can be up to 12.35 x 6.5 mm by the USB-IF's Type-C specification
public enum USBC {
    public static let shell = (width: 8.94, height: 3.26)
    public static let overmould = (width: 12.35, height: 6.5)
    public static let receptacleDepth = 7.35  // a typical receptacle, front to back

    // the hole the receptacle shows through, `clearance` around it on each side
    public static func cutout(clearance: Double = 0.25) -> Slot {
        Slot(shell.width + 2 * clearance, shell.height + 2 * clearance)
    }

    // the opening a cable's plug goes into, for a receptacle set back behind a thick wall
    public static func plugCutout(clearance: Double = 0.25) -> Slot {
        Slot(overmould.width + 2 * clearance, overmould.height + 2 * clearance)
    }

    // the receptacle, its opening facing up on z = 0... z = depth
    public static func receptacle(depth: Double = receptacleDepth) -> Extruded {
        Extruded(Slot(shell.width, shell.height), h: depth)
    }
}

// JST wire-to-board headers, top entry: the PH (2 mm pitch) and XH (2.5 mm) series, from JST's datasheets.
// The size is the header's body, which the plug's housing goes into.
public struct JST: Sendable {
    public enum Series: Sendable, CaseIterable {
        case ph, xh

        public var pitch: Double {
            switch self {
            case .ph: 2
            case .xh: 2.5
            }
        }
    }

    public var series: Series
    public var pins: Int

    public init(_ series: Series, pins: Int) { (self.series, self.pins) = (series, pins) }
    // for a `let pins = 4`, which is a Double
    @_disfavoredOverload public init(_ series: Series, pins: Double) { self.init(series, pins: Int(pins.rounded())) }

    // the body's width across the pins, depth, and height above the board: B2B-PH-K is 2n + 1.9 by 4.5,
    // 6 high; B2B-XH-A is 2.5n + 2.4 by 5.75, 7 high
    public var width: Double {
        switch series {
        case .ph: 2 * Double(pins) + 1.9
        case .xh: 2.5 * Double(pins) + 2.4
        }
    }

    public var depth: Double {
        switch series {
        case .ph: 4.5
        case .xh: 5.75
        }
    }

    public var height: Double {
        switch series {
        case .ph: 6
        case .xh: 7
        }
    }

    // from the first pin to the last
    public var span: Double { series.pitch * Double(pins - 1) }

    // the hole a plug goes through to reach the header, width across, depth up
    public func cutout(clearance: Double = 0.3) -> Rectangle {
        Rectangle(width + 2 * clearance, depth + 2 * clearance)
    }

    // the header on a board at z = 0, pins along X
    public var header: Box { Box(width, depth, height) }
}
