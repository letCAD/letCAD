import LetCAD

/// Ball bearings stand on z = 0 around the Z axis. Sizes are bore x outside x width, ISO 15 for the
/// deep groove ones, so `Bearing(.b608)` is the 8 x 22 x 7 skateboard bearing.
public struct Bearing: Solid {
    /// The size, by the bearing's name.
    public enum Size: String, Sendable, CaseIterable {
        /// Miniature.
        case mr63 = "MR63", mr85 = "MR85", mr105 = "MR105"
        /// 60x, 62x, 68x, 69x.
        case b603 = "603", b623 = "623", b624 = "624", b625 = "625", b626 = "626", b608 = "608", b688 = "688", b698 = "698"
        case b6000 = "6000", b6001 = "6001", b6002 = "6002", b6200 = "6200", b6201 = "6201", b6202 = "6202"
        case b6800 = "6800", b6900 = "6900"

        /// Bore, outside diameter, width.
        public var dimensions: (bore: Double, outer: Double, width: Double) {
            switch self {
            case .mr63: (3, 6, 2.5)
            case .mr85: (5, 8, 2.5)
            case .mr105: (5, 10, 4)
            case .b603: (3, 9, 5)
            case .b623: (3, 10, 4)
            case .b624: (4, 13, 5)
            case .b625: (5, 16, 5)
            case .b626: (6, 19, 6)
            case .b608: (8, 22, 7)
            case .b688: (8, 16, 5)
            case .b698: (8, 19, 6)
            case .b6000: (10, 26, 8)
            case .b6001: (12, 28, 8)
            case .b6002: (15, 32, 9)
            case .b6200: (10, 30, 9)
            case .b6201: (12, 32, 10)
            case .b6202: (15, 35, 11)
            case .b6800: (10, 19, 5)
            case .b6900: (10, 22, 6)
            }
        }
    }

    public var type: Size

    public init(_ size: Size) { self.type = size }

    public var bore: Double { type.dimensions.bore }
    public var outer: Double { type.dimensions.outer }
    public var width: Double { type.dimensions.width }

    // the races take about a third of the ring each, the shields between them sit a little below the faces
    var shield: (inner: Double, outer: Double, recess: Double) {
        let ring = (outer - bore) / 2
        return (bore + ring * 0.6, outer - ring * 0.6, min(0.3, width * 0.06))
    }

    public var body: some Solid {
        Cylinder(d: outer, h: width)
            .subtracting {
                Cylinder(d: bore, h: width + 2).offset(z: -1)
                shieldRecess.offset(z: -1)  // in the bottom face
                shieldRecess.offset(z: width - shield.recess)  // in the top face
            }
    }

    // the ring between the races where a shield sits, reaching 1 mm past the face so the cut is clean
    var shieldRecess: some Solid {
        let s = shield
        return Cylinder(d: s.outer, h: s.recess + 1)
            .subtracting { Cylinder(d: s.inner, h: s.recess + 3).offset(z: -1) }
    }

    /// The pocket to press it into, from the surface at z = 0 down, `fit` larger than the bearing across.
    /// With `through`, a hole the shaft and inner race can turn in goes on below it.
    public func seat(fit: Double = 0.1, depth: Double? = nil, through: Double = 0) -> some Solid {
        let deep = depth ?? width
        let race = shield.inner
        return Group {
            Cylinder(d: outer + fit, h: deep + 1).offset(z: -deep)
            if through > 0 { Cylinder(d: race, h: through + 1).offset(z: -deep - through) }
        }
    }
}

/// Linear ball bushings for round rails, LMxUU.
public struct LinearBearing: Solid {
    public enum Size: String, Sendable, CaseIterable {
        case lm6uu = "LM6UU", lm8uu = "LM8UU", lm10uu = "LM10UU", lm12uu = "LM12UU"

        /// Shaft, outside diameter, length.
        public var dimensions: (bore: Double, outer: Double, length: Double) {
            switch self {
            case .lm6uu: (6, 12, 19)
            case .lm8uu: (8, 15, 24)
            case .lm10uu: (10, 19, 29)
            case .lm12uu: (12, 21, 30)
            }
        }
    }

    public var type: Size

    public init(_ size: Size) { self.type = size }

    public var body: some Solid {
        let d = type.dimensions
        Cylinder(d: d.outer, h: d.length)
            .subtracting { Cylinder(d: d.bore, h: d.length + 2).offset(z: -1) }
    }
}
