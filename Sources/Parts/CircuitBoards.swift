import LetCAD

/// A common computer or microcontroller, with its plugs, chips and pins, to give it a place in a case. The board lies on
/// z = 0, centred, seen from above with its length along x: the Raspberry Pi's memory card and the others' USB plug are at
/// the left. A Raspberry Pi 3, 4 or 5 has its card holder below the board, so its posts are at least 2 mm high.
///
/// ```swift
/// let board = CircuitBoard(.raspberryPi5)
///
/// Box(95, 66, 3)
/// board.posts(height: 5).offset(z: 8)
/// board.offset(z: 8).ghost()
/// ```
///
/// The plugs, chips and pins are ghosts of their own, in their own colours, so they are never made or cut with the board.
///
/// The boards and their holes are as on Raspberry Pi's, Arduino's, Espressif's and Seeed's drawings, and so is the middle of
/// each plug of a Raspberry Pi. How far the plugs stick out, the other boards' plugs, and the chips are near enough to
/// look right and no more. Raspberry Pi and Arduino only give a thickness for the Pico, and 1.6 mm is the usual one. Copies
/// can differ, above all of the ESP32: measure yours before you cut an opening.
public struct CircuitBoard: Solid {
    public enum Model: String, Sendable, CaseIterable {
        /// 3B and 3B+.
        case raspberryPi3 = "Raspberry Pi 3"
        case raspberryPi4 = "Raspberry Pi 4"
        case raspberryPi5 = "Raspberry Pi 5"
        /// Every Zero.
        case raspberryPiZero = "Raspberry Pi Zero"
        /// Pico and Pico 2, with wireless or without.
        case raspberryPiPico = "Raspberry Pi Pico"
        case arduinoUno = "Arduino Uno"
        case arduinoNano = "Arduino Nano"
        /// Espressif's DevKitC V4, with the end of its antenna. It has no screw holes.
        case esp32 = "ESP32 DevKitC"
        /// Every Seeed Studio XIAO, whatever its chip. It has no screw holes, and its USB plug sticks out 1.5 mm.
        case xiao = "XIAO"

        /// Length, width and thickness of the board.
        public var dimensions: (length: Double, width: Double, thickness: Double) {
            switch self {
            case .raspberryPi3, .raspberryPi4, .raspberryPi5: (85, 56, 1.6)
            case .raspberryPiZero: (65, 30, 1.6)
            case .raspberryPiPico: (51, 21, 1)
            case .arduinoUno: (68.58, 53.34, 1.6)
            case .arduinoNano: (43.18, 17.78, 1.6)
            case .esp32: (54.3, 27.94, 1.6)
            case .xiao: (20.95, 17.78, 1.25)
            }
        }

        // the diameter of the holes, of the screw that goes through, and of a post that stays clear of the pins
        fileprivate var sizes: (hole: Double, screw: Double, post: Double)? {
            switch self {
            case .raspberryPi3, .raspberryPi4, .raspberryPi5: (2.7, 2.5, 6)
            case .raspberryPiZero: (2.75, 2.5, 6)
            case .raspberryPiPico: (2.1, 2, 4.5)
            case .arduinoUno: (3.2, 3, 5)
            case .arduinoNano: (1.78, 1.6, 3)
            case .esp32, .xiao: nil
            }
        }

        // from the front left corner
        fileprivate var corners: [(x: Double, y: Double)] {
            switch self {
            case .raspberryPi3, .raspberryPi4, .raspberryPi5: [(3.5, 3.5), (61.5, 3.5), (3.5, 52.5), (61.5, 52.5)]
            case .raspberryPiZero: [(3.5, 3.5), (61.5, 3.5), (3.5, 26.5), (61.5, 26.5)]
            case .raspberryPiPico: [(2, 4.8), (49, 4.8), (2, 16.2), (49, 16.2)]
            case .arduinoUno: [(13.97, 2.54), (66.04, 7.62), (15.24, 50.8), (66.04, 35.56)]
            case .arduinoNano: [(1.27, 1.27), (41.91, 1.27), (1.27, 16.51), (41.91, 16.51)]
            case .esp32, .xiao: []
            }
        }
    }

    public var type: Model

    public init(_ model: Model) { self.type = model }

    public var length: Double { type.dimensions.length }
    public var width: Double { type.dimensions.width }
    public var thickness: Double { type.dimensions.thickness }

    /// The middle of each screw hole, for `at:`. The ESP32 and XIAO boards have none.
    public var holes: [SIMD2<Double>] {
        type.corners.map { SIMD2($0.x - length / 2, $0.y - width / 2) }
    }
    /// The diameter of the screw its holes are for: 2.5 mm for a Raspberry Pi, 2 for a Pico, 3 for an Uno and 1.6 for a Nano.
    public var screw: Double? { type.sizes?.screw }

    /// Of the board itself.
    public var color: Color {
        switch type {
        case .arduinoUno, .arduinoNano: "#16727f"
        case .esp32, .xiao: "#1b1d21"
        default: "#1f7a4a"
        }
    }

    @SolidBuilder public var body: some Solid {
        let hole = type.sizes?.hole ?? 0
        Box(length, width, thickness)
            .subtracting {
                for p in holes { Cylinder(d: hole, h: thickness + 2).offset(x: p.x, y: p.y, z: -1) }
            }
        for kind in Piece.Kind.allCases {
            let pieces = type.pieces.filter { $0.kind == kind }
            if !pieces.isEmpty {
                Group { for piece in pieces { piece } }
                    .offset(x: -length / 2, y: -width / 2, z: thickness)
                    .ghost("\(type.rawValue) \(kind.rawValue)", color: kind.rgb)
            }
        }
    }

    /// A post under each screw hole, from z = 0 down `height`, thin enough to stay clear of the pins. Each has a hole all the
    /// way for the screw to cut its thread in, 0.85 of the screw's diameter, or `hole` wide.
    @SolidBuilder public func posts(height: Double, hole: Double? = nil) -> some Solid {
        if let sizes = type.sizes {
            for p in holes {
                Cylinder(d: sizes.post, h: height)
                    .subtracting { Cylinder(d: hole ?? sizes.screw * 0.85, h: height + 2).offset(z: -1) }
                    .offset(x: p.x, y: p.y, z: -height)
            }
        } else {
            Unavailable("The \(type.rawValue) has no screw holes: hold it by its edges")
        }
    }
}

// MARK: - What is on it

// a block on the board: its middle from the front left corner, its size, and how far over the top of the board it starts
private struct Piece: Solid {
    enum Kind: String, CaseIterable {
        case plugs, chips, pins

        var rgb: Int {
            switch self {
            case .plugs: 0xb9bec5
            case .chips: 0x34373d
            case .pins: 0xd6ab3c
            }
        }
    }
    enum Opening { case none, left, right, front }

    let kind: Kind
    let x, y, length, width, height: Double
    var z = 0.0
    var opening = Opening.none
    var slots: [SIMD2<Double>] = []  // the holes of a socket, from its middle

    init(_ kind: Kind, _ x: Double, _ y: Double, _ length: Double, _ width: Double, _ height: Double, z: Double = 0,
         open opening: Opening = .none, slots: [SIMD2<Double>] = []) {
        (self.kind, self.x, self.y, self.length, self.width, self.height) = (kind, x, y, length, width, height)
        (self.z, self.opening, self.slots) = (z, opening, slots)
    }

    var body: some Solid {
        let wall = 0.5, deep = 5.0
        let along = opening == .left || opening == .right

        Box(length, width, height)
            .subtracting {
                if opening != .none {
                    Box(along ? deep : length - 2 * wall, along ? width - 2 * wall : deep, height - 2 * wall)
                        .offset(x: opening == .left ? -length / 2 : opening == .right ? length / 2 : 0,
                                y: opening == .front ? -width / 2 : 0, z: wall)
                }
                for slot in slots { Box(1, 1, height).offset(x: slot.x, y: slot.y, z: 1) }
            }
            .offset(x: x, y: y, z: z)
    }
}

extension CircuitBoard.Model {
    // a row of pads along x, from the first one's middle
    private func pads(_ count: Int, x: Double, y: Double) -> [Piece] {
        (0..<count).map { Piece(.pins, x + 2.54 * Double($0), y, 1.6, 1.6, 0.1) }
    }

    // pins that stand in a black strip, 2.54 mm apart, around a middle
    private func header(_ columns: Int, _ rows: Int, x: Double, y: Double) -> [Piece] {
        [Piece(.chips, x, y, 2.54 * Double(columns), 2.54 * Double(rows), 2.5)]
            + (0..<columns * rows).map { i in
                Piece(.pins, x + 2.54 * (Double(i % columns) - Double(columns - 1) / 2),
                      y + 2.54 * (Double(i / columns) - Double(rows - 1) / 2), 0.64, 0.64, 6, z: 2.5)
            }
    }

    // a black strip with a row of holes for wires
    private func socket(_ count: Int, x: Double, y: Double) -> Piece {
        Piece(.chips, x, y, 2.54 * Double(count), 2.54, 8.5,
              slots: (0..<count).map { SIMD2(2.54 * (Double($0) - Double(count - 1) / 2), 0) })
    }

    // the plugs of a Raspberry Pi 3, 4 or 5 at its right, by their middles, with the pins and the card holder
    private func raspberryPi(ethernet: Double, usb: [Double]) -> [Piece] {
        header(20, 2, x: 32.5, y: 52.5)
            + [Piece(.plugs, 77.35, ethernet, 21.3, 16, 13.5, open: .right), Piece(.plugs, 7, 28, 14, 12, 1.4, z: -3, open: .left)]
            + usb.flatMap { y in
                // two on top of each other
                [Piece(.plugs, 79.25, y, 17.5, 13.2, 8, open: .right), Piece(.plugs, 79.25, y, 17.5, 13.2, 8, z: 8, open: .right)]
            }
    }

    private func usbC(x: Double) -> Piece { Piece(.plugs, x, 2.5, USBC.shell.width, USBC.receptacleDepth, USBC.shell.height, open: .front) }
    private func microUSB(x: Double) -> Piece { Piece(.plugs, x, 1.8, 7.6, 5.6, 2.7, open: .front) }
    private func microHDMI(x: Double) -> Piece { Piece(.plugs, x, 2.5, 7, 8, 3.1, open: .front) }

    fileprivate var pieces: [Piece] {
        switch self {
        case .raspberryPi3:
            raspberryPi(ethernet: 10.25, usb: [29, 47]) + [
                microUSB(x: 10.6),
                Piece(.plugs, 32, 4.3, 15, 11.6, 5.8, open: .front),  // HDMI
                Piece(.chips, 53.5, 5.5, 7, 13, 6), Piece(.plugs, 53.5, -2, 6, 2, 6, open: .front),  // sound
                Piece(.chips, 3.8, 28, 3, 22, 5.5), Piece(.chips, 45, 11.5, 3, 22, 5.5),  // display and camera
                Piece(.plugs, 26, 32, 14, 14, 2), Piece(.plugs, 12, 44, 10, 8, 1.5), Piece(.chips, 58, 34, 8, 8, 1),
            ]
        case .raspberryPi4:
            raspberryPi(ethernet: 45.75, usb: [9, 27]) + [
                usbC(x: 11.2), microHDMI(x: 26), microHDMI(x: 39.5),
                Piece(.chips, 54, 5.5, 7, 13, 6), Piece(.plugs, 54, -2, 6, 2, 6, open: .front),
                Piece(.chips, 3.8, 28, 3, 22, 5.5), Piece(.chips, 47, 11.5, 3, 22, 5.5),
                Piece(.plugs, 29, 32.5, 15, 15, 2.4), Piece(.chips, 45, 32.5, 10, 14.5, 1), Piece(.plugs, 12, 44, 10, 8, 1.5),
                Piece(.chips, 60, 40, 7, 7, 1), Piece(.chips, 61, 22, 6, 6, 1),
            ]
        case .raspberryPi5:
            raspberryPi(ethernet: 10.2, usb: [29.1, 47]) + [
                usbC(x: 11.2), microHDMI(x: 25.8), microHDMI(x: 39.2),
                Piece(.chips, 48.5, 10, 3, 16, 4), Piece(.chips, 54.5, 10, 3, 16, 4),  // cameras or displays
                Piece(.chips, 3.8, 28, 3, 12, 2.5),  // PCIe
                Piece(.plugs, 29, 32, 17, 17, 2.4), Piece(.chips, 46, 32, 10, 14.5, 1), Piece(.plugs, 12, 44, 10, 8, 1.5),
                Piece(.chips, 60, 32, 12, 12, 1), Piece(.chips, 12, 16, 6, 6, 1),
            ]
        case .raspberryPiZero:
            pads(20, x: 8.37, y: 25.23) + pads(20, x: 8.37, y: 27.77) + [
                Piece(.plugs, 12.4, 3, 11.2, 7.6, 3.4, open: .front), microUSB(x: 41.4), microUSB(x: 54),
                Piece(.plugs, 6.5, 16.9, 13, 12, 1.4, open: .left), Piece(.chips, 63, 15, 3.5, 16, 1.2),
                Piece(.plugs, 28, 14.5, 14, 14, 1.4), Piece(.plugs, 48, 14.5, 9, 9, 1.5),
            ]
        case .raspberryPiPico:
            pads(20, x: 1.37, y: 1.61) + pads(20, x: 1.37, y: 19.39)
                + (0..<3).map { Piece(.pins, 49.6, 7.96 + 2.54 * Double($0), 1.6, 1.6, 0.1) } + [
                    Piece(.plugs, 1.5, 10.5, 5.6, 7.6, 2.7, open: .left), Piece(.chips, 27, 10.5, 7, 7, 0.9),
                    Piece(.chips, 18.5, 10.5, 4, 3, 0.8), Piece(.plugs, 12, 7, 4.2, 3.3, 1.8), Piece(.chips, 38, 10.5, 3, 3, 0.8),
                ]
        case .arduinoUno:
            header(2, 3, x: 64.9, y: 27.9) + [
                socket(10, x: 30.226, y: 50.8), socket(8, x: 54.61, y: 50.8), socket(8, x: 36.83, y: 2.54), socket(6, x: 57.15, y: 2.54),
                Piece(.plugs, 1.9, 38.1, 16.5, 12, 10.9, open: .left), Piece(.chips, 5.1, 7.62, 14, 9, 10.9, open: .left),
                Piece(.chips, 45, 15, 35.6, 7, 4.4), Piece(.pins, 45, 15, 33.5, 9, 1), Piece(.chips, 21, 38, 7, 7, 1),
                Piece(.plugs, 22, 27, 11, 4.6, 3.5), Piece(.plugs, 6.5, 49.3, 6, 6, 3.5),
                Piece(.plugs, 18, 10, 6.3, 6.3, 5.4), Piece(.plugs, 18, 18, 6.3, 6.3, 5.4),
            ]
        case .arduinoNano:
            pads(15, x: 3.81, y: 1.27) + pads(15, x: 3.81, y: 16.51) + header(2, 3, x: 40.4, y: 8.89) + [
                Piece(.plugs, 3.2, 8.89, 9.2, 7.7, 3.9, open: .left), Piece(.chips, 26, 8.89, 7, 7, 1),
                Piece(.plugs, 15, 8.89, 3.5, 6, 2),
            ]
        case .esp32:
            pads(19, x: 1.24, y: 1.27) + pads(19, x: 1.24, y: 26.67) + [
                Piece(.plugs, 1.8, 13.97, 5.6, 7.6, 2.7, open: .left),
                Piece(.plugs, 3.5, 6, 3, 4, 2), Piece(.plugs, 3.5, 22, 3, 4, 2),
                Piece(.chips, 14, 13.97, 5, 5, 1), Piece(.chips, 21, 9, 6.5, 3.5, 1.7),
                Piece(.chips, 41.5, 13.97, 25.5, 18, 0.8), Piece(.plugs, 38.4, 13.97, 17.6, 15.8, 2.3, z: 0.8),  // the radio
            ]
        case .xiao:
            pads(7, x: 2.92, y: 1.27) + pads(7, x: 2.92, y: 16.51) + [
                Piece(.plugs, 2.175, 8.89, USBC.receptacleDepth, USBC.shell.width, USBC.shell.height, open: .left),
                Piece(.plugs, 13.5, 8.89, 12, 12, 1.5), Piece(.chips, 1.65, 3.05, 2.6, 1.6, 0.55), Piece(.chips, 1.65, 14.73, 2.6, 1.6, 0.55),
            ]
        }
    }
}
