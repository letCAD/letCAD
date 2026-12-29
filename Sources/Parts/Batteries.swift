import LetCAD

/// A battery cell, standing on z = 0 around the Z axis with its plus side up. Sizes are the largest a cell may be, so
/// what fits this one fits any: IEC 60086-2 for the ones you throw away, and Samsung's 35E and 50E datasheets for the
/// two lithium ones, which have a flat top. Those sold with a protection circuit are a few mm longer: measure yours.
///
/// ```swift
/// Box(24, 24, 40).subtracting { Battery(.cr2032).seat().offset(z: 40) }
/// ```
public struct Battery: Solid {
    /// The size, by the cell's name.
    public enum Size: String, Sendable, CaseIterable {
        case aaa = "AAA", aa = "AA", c = "C", d = "D"
        /// Lithium-ion, rechargeable.
        case b18650 = "18650", b21700 = "21700"
        /// Coin and button cells.
        case cr2016 = "CR2016", cr2025 = "CR2025", cr2032 = "CR2032", lr44 = "LR44"

        /// Largest diameter, and largest height with the plus button.
        public var dimensions: (diameter: Double, height: Double) {
            switch self {
            case .aaa: (10.5, 44.5)
            case .aa: (14.5, 50.5)
            case .c: (26.2, 50)
            case .d: (34.2, 61.5)
            case .b18650: (18.55, 65.25)
            case .b21700: (21.25, 70.8)
            case .cr2016: (20, 1.6)
            case .cr2025: (20, 2.5)
            case .cr2032: (20, 3.2)
            case .lr44: (11.6, 5.4)
            }
        }

        /// The plus button: the widest and the lowest it may be. The others have none.
        public var button: (diameter: Double, height: Double)? {
            switch self {
            case .aaa: (3.8, 0.8)
            case .aa: (5.5, 1)
            case .c: (7.5, 1.5)
            case .d: (9.5, 1.5)
            case .b18650, .b21700, .cr2016, .cr2025, .cr2032, .lr44: nil
            }
        }
    }

    public var type: Size

    public init(_ size: Size) { self.type = size }

    public var diameter: Double { type.dimensions.diameter }
    /// With the plus button.
    public var height: Double { type.dimensions.height }

    public var body: some Solid {
        let button = type.button
        let can = height - (button?.height ?? 0)
        Cylinder(d: diameter, h: can)
            .fillet(min(0.6, can / 4))
        if let button {
            Cylinder(d: button.diameter, h: button.height + 1).offset(z: can - 1)
        }
    }

    /// The pocket it stands in, from the surface at z = 0 down, `fit` larger than the battery across. As deep as the
    /// battery is high, or `depth`: more leaves room for a spring, less lets it stick out to be taken.
    public func seat(fit: Double = 0.5, depth: Double? = nil) -> some Solid {
        let deep = depth ?? height
        return Cylinder(d: diameter + fit, h: deep + 1).offset(z: -deep)
    }
}
