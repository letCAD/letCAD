/// ISO metric thread sizes, M2 to M12, with the coarse pitch everyone means when they say "M3".
///
/// ```swift
/// Metric.m3.clearance()   // 3.4, the normal clearance hole of ISO 273
/// Metric.m3.tapDrill      // 2.5
/// Metric(screwSize)       // the nearest size, so a `// 2.5, 3, 4, 5` slider can choose it
/// ```
///
/// Every part and hole in this library takes one of these, so a screw, its nut and its hole always agree.
public enum Metric: Double, Sendable, CaseIterable, Comparable, CustomStringConvertible {
    case m2 = 2, m2_5 = 2.5, m3 = 3, m4 = 4, m5 = 5, m6 = 6, m8 = 8, m10 = 10, m12 = 12

    /// The nearest size to a diameter in mm, for a slider that holds a plain number.
    public init(_ diameter: Double) {
        self = Metric.allCases.min { abs($0.rawValue - diameter) < abs($1.rawValue - diameter) }!
    }

    public var diameter: Double { rawValue }
    public var description: String { rawValue == rawValue.rounded() ? "M\(Int(rawValue))" : "M\(rawValue)" }
    public static func < (a: Metric, b: Metric) -> Bool { a.rawValue < b.rawValue }

    /// Coarse pitch, ISO 261.
    public var pitch: Double {
        switch self {
        case .m2: 0.4
        case .m2_5: 0.45
        case .m3: 0.5
        case .m4: 0.7
        case .m5: 0.8
        case .m6: 1
        case .m8: 1.25
        case .m10: 1.5
        case .m12: 1.75
        }
    }

    /// The drill for tapping a thread: diameter less one pitch, ISO 2306.
    public var tapDrill: Double { ((diameter - pitch) * 100).rounded() / 100 }

    /// Clearance holes of ISO 273: fine, medium and coarse.
    public enum Fit: Sendable, CaseIterable {
        case close, normal, loose
    }

    /// The clearance hole for this size, in mm.
    public func clearance(_ fit: Fit = .normal) -> Double {
        let (close, normal, loose): (Double, Double, Double) = switch self {
        case .m2: (2.2, 2.4, 2.6)
        case .m2_5: (2.7, 2.9, 3.1)
        case .m3: (3.2, 3.4, 3.6)
        case .m4: (4.3, 4.5, 4.8)
        case .m5: (5.3, 5.5, 5.8)
        case .m6: (6.4, 6.6, 7)
        case .m8: (8.4, 9, 10)
        case .m10: (10.5, 11, 12)
        case .m12: (13, 13.5, 14.5)
        }
        return switch fit {
        case .close: close
        case .normal: normal
        case .loose: loose
        }
    }

    // the hex key a socket head takes, across flats: ISO 4762 for socket heads, ISO 7380 and 10642 for the others
    var socketHeadKey: Double {
        switch self {
        case .m2: 1.5
        case .m2_5: 2
        case .m3: 2.5
        case .m4: 3
        case .m5: 4
        case .m6: 5
        case .m8: 6
        case .m10: 8
        case .m12: 10
        }
    }
}

/// Lengths screws are sold in, ISO 4762's preferred series. A screw for a joint is the longest that fits.
public enum ScrewLength {
    /// Every standard length, in mm.
    public static let standard: [Double] = [3, 4, 5, 6, 8, 10, 12, 14, 16, 18, 20, 22, 25, 28, 30, 35, 40, 45, 50,
                                            55, 60, 65, 70, 75, 80, 90, 100, 110, 120]

    /// The longest standard length up to `mm`, or the shortest when even that is too long.
    public static func longest(upTo mm: Double) -> Double {
        standard.last { $0 <= mm + 1e-9 } ?? standard[0]
    }
}
