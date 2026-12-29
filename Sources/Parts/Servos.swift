import LetCAD

/// Hobby servos. The shaft is on the Z axis and the body goes towards the back. The tabs rest on z = 0, with the body
/// below, as when it is dropped into a hole in a plate:
///
/// ```swift
/// let servo = Servo(.mg90s)
///
/// Box(50, 60, 4)
///     .cut(on: .top) { servo.cutout() }
///     .hole(servo.screw.tapDrill, on: .top, at: servo.screws)
/// servo.offset(z: 4).ghost()
/// ```
///
/// From below, the top of the tabs is against the plate: `servo.offset(z: -servo.tabThickness)`.
///
/// Servos sold under one name differ by a few tenths from maker to maker, so measure yours. The sizes are from
/// TowerPro's tables for the SG90 and the MG90S, TowerPro's MG996R datasheet, and Hitec's HS-422 drawing.
public struct Servo: Solid {
    /// The size, by the servo's name.
    public enum Size: String, Sendable, CaseIterable {
        /// Micro, 9 g.
        case sg90 = "SG90", mg90s = "MG90S"
        /// Standard.
        case mg996r = "MG996R", hs422 = "HS-422"

        /// The body's length and width, and the length with the tabs. Then heights from the bottom: to under the tabs,
        /// to the top of the body, with the round part of a micro servo, and to the top of the shaft.
        public var dimensions: (length: Double, width: Double, tabs: Double, toTabs: Double, body: Double, shaft: Double) {
            switch self {
            case .sg90: (22.7, 12.2, 32.3, 17, 27, 30.3)
            case .mg90s: (22.8, 12.4, 32.1, 18.5, 28.4, 32.5)
            case .mg996r: (40.7, 20, 53.6, 26.6, 36.6, 42.9)
            case .hs422: (40.6, 19.8, 53.4, 26.8, 36.6, 41.1)
            }
        }

        /// Between the middles of the screw holes, along the body and across it. A micro servo has one hole in each tab.
        /// Hitec gives them for the HS-422. The MG996R has the 49.5 x 10 mm of most standard servos. The makers' tables
        /// leave them out for the micro ones, and 28 mm is the usual size.
        public var screwSpacing: (along: Double, across: Double) {
            switch self {
            case .sg90, .mg90s: (28, 0)
            case .mg996r: (49.5, 10)
            case .hs422: (48.4, 10)
            }
        }

        var micro: Bool { self == .sg90 || self == .mg90s }
    }

    public var type: Size

    public init(_ size: Size) { self.type = size }

    public var length: Double { type.dimensions.length }
    public var width: Double { type.dimensions.width }

    /// From under the tabs, at z = 0, to their top.
    public var tabThickness: Double { 2.5 }
    /// Where the body ends above z = 0, and with it the round part of a micro servo.
    public var bodyTop: Double { type.dimensions.body - type.dimensions.toTabs }
    /// Where the shaft ends above z = 0.
    public var shaftTop: Double { type.dimensions.shaft - type.dimensions.toTabs }

    /// The screw its holes are for.
    public var screw: Metric { type.micro ? .m2 : .m4 }

    /// The middle of each screw hole, for `at:`.
    public var screws: [SIMD2<Double>] {
        let s = type.screwSpacing
        let sides = s.across == 0 ? [0] : [-s.across / 2, s.across / 2]
        return [middle - s.along / 2, middle + s.along / 2].flatMap { y in sides.map { SIMD2($0, y) } }
    }

    // from the shaft to the middle of the body. The shaft is 10.3 mm from the front on Hitec's drawing, 5.9 on a micro servo
    var middle: Double { length / 2 - (type.micro ? 5.9 : 10.3) }

    public var body: some Solid {
        let d = type.dimensions
        let hole = type.micro ? 2.2 : 4.5
        let round = 4.0  // the round part a micro servo's shaft comes out of, over its box

        Box(width, length, d.body - (type.micro ? round : 0)).offset(y: middle, z: -d.toTabs)
            .adding {
                Box(width, d.tabs, tabThickness).offset(y: middle)
                if type.micro {
                    Cylinder(d: width - 0.6, h: bodyTop)
                    Cylinder(d: 5.6, h: bodyTop).offset(y: 6)
                }
                Cylinder(d: type.micro ? 4.8 : 6, h: shaftTop)
            }
            .subtracting { Cylinder(d: hole, h: tabThickness + 2).at(screws).offset(z: -1) }
    }

    /// The opening the body goes through, `clearance` around it on each side, for a cut. The shaft is at its x = 0, y = 0:
    /// `.cut(on: .top) { Servo(.sg90).cutout() }`, or `servo.cutout().extruded(h: 5)` for a solid.
    public func cutout(clearance: Double = 0.2) -> PlacedProfile {
        Rectangle(width + 2 * clearance, length + 2 * clearance).at(y: middle)
    }

    /// The arm to put on it, for a micro servo: `servo.horn.offset(z: servo.bodyTop + 0.2)`.
    public var horn: Horn { Horn(servo: type) }

    /// The single arm that comes with a micro servo. It points to the front, with its underside at z = 0. No datasheet
    /// gives its sizes, so measure yours. Standard servos come with too many kinds to have one here.
    public struct Horn: Solid {
        let servo: Size

        /// Of the round part that goes on the shaft.
        public let height = 4.0
        /// Of the arm, whose top is level with the round part's.
        public let blade = 1.5
        /// From the shaft to the middle of its round end.
        public let reach = 16.5

        /// Its shape from above, to cut a pocket for it: `horn.outline.offset(by: 0.15).extruded(h: horn.height)`.
        public var outline: some Profile {
            Outline([[-2.8, 0], [-1.9, -reach], [1.9, -reach], [2.8, 0]])
                .adding {
                    Circle(d: 7)
                    Circle(d: 3.8).at(y: -reach)
                }
        }

        public var body: some Solid {
            if servo.micro {
                Cylinder(d: 7, h: height)
                    .adding { outline.extruded(h: blade).offset(z: height - blade) }
                    .subtracting { Cylinder(d: 4.8, h: height + 2).offset(z: -1) }
            } else {
                Unavailable("There is no common arm for a \(servo.rawValue), only for the SG90 and the MG90S")
            }
        }
    }
}
