import LetCAD

/// A hex standoff, standing on z = 0 around the Z axis, with a thread in each end. With `stud`, the lower thread is one
/// that sticks out, down from z = 0, to go through a board or into another standoff. A corner points along X, like `HexNut`.
///
/// ```swift
/// Standoff(.m3, height: 20)
/// Standoff(.m3, height: 10, stud: 6)
/// ```
///
/// Standoffs have no ISO standard: the sizes are those of Würth Elektronik's brass ones, M2 to M5. The threads are drawn
/// smooth at their nominal diameter, like a screw's.
public struct Standoff: Solid {
    public var thread: Metric
    public var height: Double
    /// How far the stud sticks out, 0 for none.
    public var stud: Double

    public init(_ size: Metric, height: Double, stud: Double = 0) {
        (self.thread, self.height, self.stud) = (size, height, stud)
    }

    /// Across flats, and how deep the thread goes in from each end. A short standoff is threaded all the way.
    public static func sizes(_ size: Metric) -> (acrossFlats: Double, threadDepth: Double)? {
        switch size {
        case .m2: (4, 5)
        case .m2_5: (5, 5)
        case .m3: (5.5, 10)
        case .m4: (7, 10)
        case .m5: (8, 10)
        case .m6, .m8, .m10, .m12: nil
        }
    }

    public var acrossFlats: Double { Self.sizes(thread)?.acrossFlats ?? 0 }

    public var body: some Solid {
        if let s = Self.sizes(thread) {
            let d = thread.diameter
            // the stud needs something to be part of, so the thread above it stops short of the bottom
            let through = stud <= 0 && height <= 2 * s.threadDepth
            let deep = through ? height + 1 : min(s.threadDepth, height * 0.75)

            Extruded(.regular(6, acrossFlats: s.acrossFlats), h: height)
                .subtracting {
                    Cylinder(d: d, h: deep + 1).offset(z: height - deep)
                    if stud <= 0, !through { Cylinder(d: d, h: deep + 1).offset(z: -1) }
                }
            if stud > 0 { Cylinder(d: d, h: stud).offset(z: -stud) }
        } else {
            Unavailable("There is no common \(thread) standoff, they go up to M5")
        }
    }
}
