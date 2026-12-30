import LetCAD

// Nuts and washers stand on z = 0 around the Z axis. A nut's corner points along X, like `Outline.regular`.

/// ISO 4032 hex nut, or the thin ISO 4035 one.
public struct HexNut: Solid {
    /// Regular is ISO 4032, thin is ISO 4035.
    public enum Style: Sendable { case regular, thin }

    public var thread: Metric
    public var style: Style

    public init(_ size: Metric, style: Style = .regular) { (self.thread, self.style) = (size, style) }

    /// Across flats, and the largest height.
    public static func sizes(_ size: Metric, style: Style = .regular) -> (acrossFlats: Double, height: Double) {
        let (s, m, thin): (Double, Double, Double) = switch size {
        case .m2: (4, 1.6, 1.2)
        case .m2_5: (5, 2, 1.6)
        case .m3: (5.5, 2.4, 1.8)
        case .m4: (7, 3.2, 2.2)
        case .m5: (8, 4.7, 2.7)
        case .m6: (10, 5.2, 3.2)
        case .m8: (13, 6.8, 4)
        case .m10: (16, 8.4, 5)
        case .m12: (18, 10.8, 6)
        }
        return (s, style == .regular ? m : thin)
    }

    public var acrossFlats: Double { Self.sizes(thread, style: style).acrossFlats }
    public var height: Double { Self.sizes(thread, style: style).height }
    public var acrossCorners: Double { acrossFlats / (3.0.squareRoot() / 2) }

    public var body: some Solid {
        Extruded(.regular(6, acrossFlats: acrossFlats), h: height)
            .subtracting { Cylinder(d: thread.diameter, h: height + 2).offset(z: -1) }
    }
}

public typealias ISO4032 = HexNut

/// ISO 7089 (DIN 125-A) plain washer.
public struct Washer: Solid {
    public var thread: Metric

    public init(_ size: Metric) { self.thread = size }

    /// Smallest hole, largest outside diameter, thickness.
    public static func sizes(_ size: Metric) -> (inner: Double, outer: Double, thickness: Double) {
        switch size {
        case .m2: (2.2, 5, 0.3)
        case .m2_5: (2.7, 6, 0.5)
        case .m3: (3.2, 7, 0.5)
        case .m4: (4.3, 9, 0.8)
        case .m5: (5.3, 10, 1)
        case .m6: (6.4, 12, 1.6)
        case .m8: (8.4, 16, 1.6)
        case .m10: (10.5, 20, 2)
        case .m12: (13, 24, 2.5)
        }
    }

    public var inner: Double { Self.sizes(thread).inner }
    public var outer: Double { Self.sizes(thread).outer }
    public var thickness: Double { Self.sizes(thread).thickness }

    public var body: some Solid {
        Cylinder(d: outer, h: thickness)
            .subtracting { Cylinder(d: inner, h: thickness + 2).offset(z: -1) }
    }
}

public typealias ISO7089 = Washer

// MARK: - Heat-set inserts

/// A brass insert melted into a printed hole, top flush at z = 0, reaching down `length`. Inserts have no ISO
/// standard: the sizes are the common tapered ones (Ruthex, CNC Kitchen and most others), M2 to M8.
/// The knurl is drawn as a plain cylinder at its outside diameter.
///
/// `HeatSetInsert(.m3, style: .wide)` is the short M3 one that many printers are built with, sold as M3 x 5 x 4.
public struct HeatSetInsert: Solid {
    /// Wide is 5 mm across and 4 mm long, for M3 only.
    public enum Style: Sendable { case regular, wide }

    public var thread: Metric
    public var style: Style
    public var length: Double

    /// The usual length for the size when none is given.
    public init(_ size: Metric, style: Style = .regular, length: Double? = nil) {
        (self.thread, self.style) = (size, style)
        self.length = length ?? Self.sizes(size, style: style)?.length ?? 0
    }

    /// Outside diameter, usual length, and the hole to print for it.
    public static func sizes(_ size: Metric, style: Style = .regular) -> (outer: Double, length: Double, hole: Double)? {
        if style == .wide { return size == .m3 ? (5, 4, 4.4) : nil }
        return switch size {
        case .m2: (3.6, 4, 3.2)
        case .m2_5: (4, 5.7, 3.7)
        case .m3: (4.6, 5.7, 4)
        case .m4: (6, 8.1, 5.3)
        case .m5: (7.1, 9.5, 6.4)
        case .m6: (8.4, 12.7, 7.6)
        case .m8: (11.1, 12.7, 10.2)
        case .m10, .m12: nil
        }
    }

    public var body: some Solid {
        if let s = Self.sizes(thread, style: style) {
            Cylinder(d: s.outer, h: length).offset(z: -length)
                .subtracting { Cylinder(d: thread.diameter, h: length + 2).offset(z: -length - 1) }
        } else if style == .wide {
            Unavailable("There is no wide \(thread) heat-set insert, only M3")
        } else {
            Unavailable("There is no common \(thread) heat-set insert, they go up to M8")
        }
    }
}
