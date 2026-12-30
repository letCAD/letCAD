import Parts
import Kernel
import Testing

// The examples in Sources/LetCAD/LetCAD.docc and Sources/Parts/Parts.docc, as they are written there.
// If one of these fails, update the matching page too.

// a model with holes of its own sizes, and points from a property
private struct WallPlate: Solid {
    var width = 60       // 40...100
    var depth = 40       // 30...80
    var thickness = 6    // 4...10
    var cable = 12       // 5...20

    var corners: [SIMD2<Double>] { Pattern.corners(width - 14, depth - 14) }

    var body: some Solid {
        Box(width, depth, thickness)
            .fillet(4, edges: .vertical)
            .hole(cable, on: .top)
            .hole(.m3, on: .top, at: corners, head: .countersunk)
    }
}

// MARK: - Round a Cube, and the landing page

private struct Cube: Solid {
    let color = "#f2b500"
    let side = 60
    var edgeRounding = 8.0  // 2...20

    var body: some Solid {
        Box(side)
            .fillet(edgeRounding)
    }
}

// MARK: - Put the Cube in a Box

private struct RedCube: Solid {
    let color = "#ff2600"
    var side = 80  // 10...80

    var body: some Solid {
        Box(side)
    }
}

private struct Container: Solid {
    let color = "#5b8ec4"
    let gap = 1

    let wall: Double
    @PartsBuilder var content: Parts

    var body: some Solid {
        Box(content.size + 2 * (gap + wall))
            .hollow(wall: wall, open: .top)
        content.offset(z: wall)
    }
}

private struct Lid: Solid {
    let color = "#e8994a"
    let fit = 0.2

    let width, wall: Double

    var body: some Solid {
        let lip = width - 2 * (wall + fit)

        Stack(.up) {
            Box(lip, lip, wall)
            Box(width, width, wall)
        }
    }
}

private struct CubeInBox: Assembly {
    var wall = 8  // 2...10
    var cube = RedCube()

    var width: Double { cube.side + 2 * (1 + wall) }

    var body: some Assembly {
        Container(wall: wall) {
            cube
        }
        Lid(width: width, wall: wall)
            .offset(z: width - wall)
    }
}

@Test(arguments: [2.0, 8.0, 10.0]) func documentedCubeFitsInItsBox(wall: Double) throws {
    let built = CubeInBox(wall: wall).build()
    #expect(built.issues.isEmpty)
    #expect(built.clashes().isEmpty)
    #expect(built.printed.map(\.name) == ["container", "red-cube", "lid"])
    // the tutorial's first box is written with its size, 98
    if wall == 8 { #expect(built.size(of: "container")?.x == 98) }
}

// MARK: - Make a Case

private struct Case: Solid {
    var width = 60   // 50...100
    var depth = 40   // 40...80
    var height = 25  // 15...40

    var body: some Solid {
        Box(width, depth, height)
            .fillet(3, edges: .vertical)
            .hollow(wall: 2, open: .top)
            .cut(on: .front, from: .bottom) {
                USBC.cutout().at(y: 8)
            }
            .subtracting {
                Hole.clearance(.m3, depth: 2)
                    .at(Pattern.corners(width - 16, depth - 16))
                    .offset(z: 2)
            }
            .cut(on: .back, depth: 0.6) { Text("letCAD", size: 8) }
    }
}

// at the ends of its sliders too
@Test(arguments: [(60.0, 40.0, 25.0), (50, 40, 15), (100, 80, 40)]) func documentedCaseBuilds(size: (Double, Double, Double)) throws {
    let built = Case(width: size.0, depth: size.1, height: size.2).build()
    #expect(built.issues.isEmpty, "\(built.issues)")
}

// MARK: - The articles

private struct Tray: Solid {
    let wall = 2
    var width = 80     // 40...120
    var rounding = 6.0 // 2...12

    var body: some Solid {
        Box(width, 50, 20)
            .fillet(rounding, edges: .vertical)
            .hollow(wall: wall, open: .top)
    }
}

private struct SwitchedTray: Solid {
    var round = true

    var body: some Solid {
        if round {
            Box(80, 50, 20).fillet(6, edges: .vertical)
        } else {
            Box(80, 50, 20)
        }
    }
}

@Test func documentedSwitchRoundsTheTray() throws {
    let round = SwitchedTray().build(), square = SwitchedTray(round: false).build()
    #expect(round.issues.isEmpty && square.issues.isEmpty)
    let volumes = try [round, square].map { try #require($0.printed.first?.shape.volume) }
    #expect(volumes[0] < volumes[1] && abs(volumes[1] - 80_000) < 1)
}

private struct Cup: Solid {
    let color = "#5b8ec4"
    let radius, height, wall: Double

    var body: some Solid {
        Cylinder(r: radius + wall, h: height + wall)
            .hollow(wall: wall, open: .top)
    }
}

private struct Cell: Solid {
    let color = "#1a9661"
    let radius = 17
    let height = 61

    var body: some Solid { Cylinder(r: radius, h: height) }
}

private struct BatteryCup: Assembly {
    let wall = 2
    var clearance = 2.0  // 0...5
    var cell = Cell()

    var body: some Assembly {
        cell.offset(z: wall).ghost()
        Cup(radius: cell.radius + clearance, height: 40, wall: wall)
    }
}

private struct SphereInBox: Assembly {
    var body: some Assembly {
        Container(wall: 8) { Sphere(d: 40).offset(z: 20) }
    }
}

private struct Plate: Assembly {
    let corners = Pattern.corners(50, 30)

    var body: some Assembly {
        Box(60, 40, 12)
            .subtracting {
                Hole.counterbore(.m3, depth: 12).at(corners).offset(z: 12)
                Bearing(.b608).seat(through: 5).offset(z: 12)
            }
            .part("plate")
        SocketHeadScrew(.m3, length: 16).at(corners).offset(z: 9).ghost("screws")
    }
}

private struct ServoPlate: Assembly {
    let servo = Servo(.mg90s)

    var body: some Assembly {
        Box(30, 50, 4)
            .cut(on: .top) { servo.cutout() }
            .hole(servo.screw.tapDrill, on: .top, at: servo.screws)
            .part("plate")
        servo.offset(z: 4).ghost()
    }
}

private struct PiMount: Assembly {
    let board = CircuitBoard(.raspberryPi5)

    var body: some Assembly {
        Group {
            Box(95, 66, 3)
            board.posts(height: 5).offset(z: 8)
        }
        .part("base")
        board.offset(z: 8).ghost()
    }
}

private struct ScrewedLid: Assembly {
    var body: some Assembly {
        Box(20, 20, 12)
            .cut(on: .top, depth: 9) { Hole.pilot(.d3) }
            .part("post")
        Box(20, 20, 6)
            .cut(on: .top) { Hole.counterbore(.d3) }
            .offset(z: 12)
            .part("lid")
        SelfTappingScrew(.d3, length: 10).offset(z: 15).ghost("screw")
    }
}

private struct Bracket: Solid {
    var screw = 3  // 3, 4, 5

    var body: some Solid {
        Box(30, 30, 5)
            .subtracting { Hole.clearance(Metric(screw), depth: 5).offset(z: 5) }
    }
}

private enum Examples {
    static var combining: [(String, any Solid)] { [
        ("combining-boss", Box(40, 40, 6)
            .adding { Cylinder(d: 20, h: 18) }
            .subtracting { Cylinder(d: 10, h: 18) }),
        ("combining-stack", Stack(.up) {
            Cylinder(d: 34, h: 59)
            Cylinder(d: 8, h: 2)
        }),
        ("combining-repeat", Cylinder(d: 30, h: 10)
            .adding { Box(4, 4, 10).offset(x: 15).repeated(8) }),
        ("combining-loop", Box(80, 20, 5)
            .subtracting {
                for i in 0..<4 {
                    Cylinder(d: 6, h: 5).offset(x: i * 18 - 27)
                }
            }),
        ("cone", Cone(d1: 20, d2: 8, h: 15)),
    ] }

    static var edges: [(String, any Solid)] { [
        ("cube-round", Box(60).fillet(8)),
        ("cube-vertical", Box(60).fillet(8, edges: .vertical)),
        ("cube-top", Box(60).fillet(8, edges: [.vertical, .top])),
        ("edges-chamfer", Box(60).chamfer(3, edges: .top)),
        ("edges-either", Box(60).fillet(4, edges: [.top, .bottom])),
        ("edges-both", Box(60).fillet(4, edges: .vertical.and(.front))),
        ("edges-excluding", Box(60).fillet(4, edges: .top.excluding(.front))),
        ("edges-new", Box(40, 40, 10)
            .subtracting { Cylinder(d: 16, h: 10) }
            .chamfer(1, edges: .new)),
        ("edges-round-ends", Box(20, 40, 10).fillet(10, edges: .vertical)),
        ("edges-round-arch", Arch(17, h: 10)
            .extruded(h: 20)
            .fillet(8.5, edges: .top.excluding(.front))),
        ("edges-hole", Box(40, 40, 10)
            .subtracting { Cylinder(d: 16, h: 10).tagged("hole") }
            .fillet(3, edges: .vertical)
            .fillet(2, edges: .of("hole").at(.top))),
        ("edges-meet", Box(60, 40, 20).fillet([(6, .vertical), (2, .top)])),
        ("edges-growing", Box(60, 40, 20).fillet(from: 2, to: 10, edges: .vertical)),
        ("edges-growing-round", Box(60, 40, 20).fillet(from: 1, to: 8, toward: .right, edges: .top)),
        ("edges-widest-in-the-middle", Box(60, 40, 20).fillet(from: 1, through: 8, to: 1, edges: .top.and(.front))),
        ("edges-several-radii", Box(60, 40, 20)
            .fillet([(at: 0, r: 1), (at: 0.2, r: 8), (at: 1, r: 1)], edges: .top.and(.front))),
    ] }

    static var sides: [(String, any Solid)] { [
        ("sides-hollow", Box(60, 40, 25)
            .hollow(wall: 2, open: .top)),
        ("sides-cut", Box(60, 40, 25)
            .hollow(wall: 2, open: .top)
            .cut(on: .front, from: .bottom) {
                Slot(9, 3.5).at(y: 8)
            }),
        ("sides-pocket", Box(30, 20, 20)
            .cut(on: .back, from: .bottom, start: 3, depth: 4) {
                Rectangle(8, 14).at(y: 7)
            }),
        ("sides-hole", Box(60, 40, 10)
            .hole(8, on: .top)
            .hole(3, on: .front, at: (-20, 0), (20, 0), depth: 12)
            .hole(3.4, on: .top, at: .corners(50, 30))),
        ("sides-hole-screws", Box(60, 40, 10)
            .hole(.m3, on: .top, at: .corners(50, 30), head: .countersunk)),
        ("parts-hole", Box(60, 40, 10)
            .hole(.m3, on: .top, at: .corners(50, 30), head: .socket)
            .hole(.m4, on: .front)),
        ("wall-plate", WallPlate()),
        ("sides-countersink", Box(40, 20, 6)
            .cut(on: .bottom, from: .top) { Countersink(.m3).at(y: -5) }),
        ("sides-holes", Box(40, 20, 8)
            .cut(on: .bottom) {
                Hole.counterbore(.m3).at(x: 12)
                Hole.nutTrap(.m3).at(x: -12)
            }),
        ("sides-engraved", Box(60, 40, 10)
            .cut(on: .top, depth: 0.6) { Text("letCAD", size: 10) }),
        ("sides-text", Box(60, 40, 10)
            .extrude(on: .top, h: 1) { Text("letCAD", size: 10) }),
        ("sides-sloped", Box(40, 40, 20)
            .chamfer(12, edges: .top.and(.front))
            .extrude(onFace: .sloped, h: 6) { Circle(d: 8) }),
        ("sides-plane", Cylinder(d: 10, h: 20)
            .placed(on: Plane(at: [0, 0, 20], facing: [1, 0, 1]))),
    ] }

    static var sketches: [(String, any Solid)] { [
        ("sketch-arch", Arch(17, h: 10)
            .subtracting { Circle(d: 5).at(y: 10) }
            .extruded(h: 20)),
        ("sketch-gears", GearPair()),
        ("sketch-gear-ring", Circle(d: 82)
            .subtracting { Gear(teeth: 72, module: 1, inside: true) }
            .extruded(h: 10)),
        ("sketch-plate", Rectangle(60, 40)
            .fillet(6)
            .subtracting {
                Circle(d: 5).at(x: 20)
                Circle(d: 5).at(x: -20)
            }
            .extruded(h: 4)),
        ("sketch-twist", Outline.regular(6, acrossFlats: 40)
            .fillet(5)
            .extruded(h: 60, twist: 60)),
        ("sketch-outline", Outline(from: [0, 0],
            .line(to: [30, 0]),
            .arc(through: [35, 5], to: [30, 10]),
            .line(to: [0, 10])
        )
        .extruded(h: 5)),
        ("sketch-revolved", Revolved(Outline([[0, 0], [15, 0], [15, 3], [4, 6], [4, 25], [10, 30], [0, 30]]))),
        ("sketch-swept", Swept(Circle(d: 3), along: .helix(radius: 10, pitch: 6, turns: 5))),
        ("sketch-loft", Loft([(z: 0, profile: Rectangle(30, 30).fillet(3)), (z: 25, profile: Circle(d: 16))])),
    ] }

    static var rules: [(String, any Solid)] { [
        ("rules-rectangle", Outline {
            let bottom = Line(), right = Line(), top = Line(), left = Line()
            bottom.horizontal; top.horizontal
            right.vertical; left.vertical
            bottom.start == [0, 0]
            bottom.length == 30
            right.length == 20
        }
        .extruded(h: 5)),
        ("rules-tube", Outline(mirroredAcross: .y) {
            let tube = Arc("tube"), bend = Arc("bend"), side = Line("side"), top = Line("top")
            tube.start == [0, -10]
            tube.center == .origin
            bend.tangent(to: tube)
            side.tangent(to: bend)
            side.vertical
            side.start == [18, 12]
            side.length == 6
            top.horizontal
            top.end.x == 0
        }
        .extruded(h: 8)),
    ] }

    static var models: [(String, any Solid)] { [
        ("cube-color", Cube()),
        ("tray", Tray()),
        ("assembly-battery", BatteryCup()),
        ("sphere-in-box", SphereInBox()),
        ("cap", Cylinder(d: 30, h: 5).color("#e8994a").part("cap")),
        ("parts-plate", Plate()),
        ("parts-holeed", Box(20, 20, 20)
            .subtracting { Hole.drilled(d: 5, depth: 12, tip: 118).offset(z: 20) }),
        ("bracket", Bracket()),
        ("servo-plate", ServoPlate()),
        ("pi-mount", PiMount()),
        ("plastic-screw-lid", ScrewedLid()),
        ("magnet-pockets", Box(40, 40, 6)
            .cut(on: .bottom) {
                for p in Pattern.corners(26, 26) { Hole.magnet(d: 6, h: 2).at(x: p.x, y: p.y) }
            }),
        ("coin-cell", Box(24, 24, 40)
            .subtracting { Battery(.cr2032).seat().offset(z: 40) }),
        ("raw-shape", Box(20).subtracting {
            Shape.cylinder(radius: 3, height: 20)
        }),
        ("applying", Box(20).applying("Scaling") { $0.scaled(by: 1.5) }),
    ] }

    static var all: [(String, any Solid)] { combining + edges + sides + sketches + rules + models }
}

@Test func documentedExamplesBuild() throws {
    for (name, solid) in Examples.all {
        let built = solid.build()
        #expect(built.issues.isEmpty, "\(name): \(built.issues)")
        #expect(!built.parts.isEmpty && built.parts.allSatisfy { ($0.shape.volume ?? 0) > 0 }, "\(name) builds nothing")
    }
}

// what the pages say about the numbers
@Test func documentedNumbersAreRight() throws {
    let side = 35
    #expect(side / 2 == 17.5)

    // the rectangle from rules is 30 x 20, and the cut in the hollow box goes through its front only
    let size = try #require(Examples.rules[0].1.size)
    #expect(abs(size.x - 30) < 1e-6 && abs(size.y - 20) < 1e-6)
    let box = Box(60, 40, 25).hollow(wall: 2, open: .top)
    let cut = box.cut(on: .front, from: .bottom) { Slot(9, 3.5).at(y: 8) }
    let slot = (9 - 3.5) * 3.5 + Double.pi * 1.75 * 1.75
    #expect(abs(try #require(box.volume) - (try #require(cut.volume)) - 2 * slot) < 0.01)

    // a rounding that is too big is made smaller and said, and the solid is still there
    let tooBig = Box(20).fillet(15).build()
    #expect(!tooBig.issues.isEmpty && !tooBig.parts.isEmpty)
    #expect(!Box(20).subtracting { Box(5).offset(x: 50) }.build().issues.isEmpty)
    #expect(!Box(0).build().issues.isEmpty)
    #expect(!Box(20).fillet(2, edges: .of("nothing")).build().issues.isEmpty)
}

@Test func documentedHolesReachTheirPattern() throws {
    #expect(Hole.tap(.m4, depth: 8).at(Pattern.circle(6, d: 40)).volume != nil)
    #expect(Hole.insert(.m3).at(Pattern.row(3, spacing: 15)).volume != nil)
    #expect(Cylinder(d: 5, h: 2).at(Pattern.grid(4, 2, spacing: 8)).volume != nil)
    #expect(!ButtonHeadScrew(.m2, length: 6).build().issues.isEmpty)
}

// MARK: - Planning a Part: each "before" has the fault the page describes, and each "after" doesn't

private struct PlannedCup: Solid {
    let radius, wall: Double
    var body: some Solid { Cylinder(r: radius, h: 40).hollow(wall: wall, open: .top) }
}

private struct PlannedLid: Solid {
    let radius: Double
    var body: some Solid { Cylinder(r: radius, h: 3) }
}

private struct GearPair: Solid {
    var body: some Solid {
        let small = Gear(teeth: 18, module: 2), large = Gear(teeth: 36, module: 2)

        small.extruded(h: 8)
        large.rotated(180 + 360 / 36 / 2).extruded(h: 8)
            .offset(x: small.distance(to: large))
    }
}

private struct CupWithLid: Assembly {
    var wall = 2  // 1...4
    var radius: Double { 19 + wall }

    var body: some Assembly {
        PlannedCup(radius: radius, wall: wall)
        PlannedLid(radius: radius).offset(z: 40)
    }
}

private struct JoinedBoxWithLid: Solid {
    var body: some Solid {
        Box(60, 40, 25).hollow(wall: 2, open: .top)
        Box(60, 40, 3).offset(z: 25)
    }
}

private struct PlannedTray: Solid {
    var body: some Solid { Box(60, 40, 25).hollow(wall: 2, open: .top) }
}

private struct FlatLid: Solid {
    var body: some Solid { Box(60, 40, 3) }
}

private struct BoxWithLid: Assembly {
    var body: some Assembly {
        PlannedTray()
        FlatLid().offset(z: 25)
    }
}

private func soundVolume(_ solid: any Solid) throws -> Double {
    let built = solid.build()
    #expect(built.issues.isEmpty, "\(built.issues)")
    return try #require(built.printed.first?.shape.volume)
}

// the pairs that make the same shape
@Test func plannedShapesAreTheSame() throws {
    let pairs: [(any Solid, any Solid)] = [
        (Box(40, 20, 4)
            .adding {
                Cylinder(d: 20, h: 4).offset(x: -20)
                Cylinder(d: 20, h: 4).offset(x: 20)
            },
         Slot(60, 20).extruded(h: 4)),
        (Outline([[-30, 0], [30, 0], [30, 8], [5, 8], [5, 40], [-5, 40], [-5, 8], [-30, 8]])
            .extruded(h: 4),
         Rectangle(60, 8).at(y: 4)
            .adding { Rectangle(10, 40).at(y: 20) }
            .extruded(h: 4)),
        (Box(60, 40, 25)
            .subtracting { Box(56, 36, 23).offset(z: 2) },
         Box(60, 40, 25)
            .hollow(wall: 2, open: .top)),
    ]
    for (before, after) in pairs {
        #expect(abs(try soundVolume(before) - (try soundVolume(after))) < 0.01)
    }
}

@Test func plannedDividerFollowsTheTray() throws {
    let wall = 2
    for width in [80.0, 100] {
        let tray = Box(width, 50, 20).hollow(wall: wall, open: .top)
        let empty = try soundVolume(tray)
        let fixed = try soundVolume(tray.adding { Box(76, wall, 20) }) - empty
        let following = try soundVolume(tray.adding { Box(width - 2 * wall, wall, 20) }) - empty
        // the part of the divider inside the floor adds nothing
        #expect(abs(following - (width - 2 * wall) * wall * 18) < 0.01)
        #expect(abs(fixed - 76 * wall * 18) < 0.01)
    }
}

@Test(arguments: [1.0, 2, 4]) func plannedLidFitsItsCup(wall: Double) throws {
    let built = CupWithLid(wall: wall).build()
    #expect(built.issues.isEmpty && built.clashes().isEmpty)
    #expect(built.printed.count == 2)
    let widths = built.printed.compactMap { built.size(of: $0.name)?.x }
    #expect(widths.count == 2 && widths.allSatisfy { abs($0 - 2 * (19 + wall)) < 1e-3 })
}

@Test func plannedHoleStaysOpen() throws {
    let closed = try soundVolume(Box(40, 40, 6)
        .subtracting { Cylinder(d: 10, h: 6) }
        .adding { Cylinder(d: 20, h: 18) })
    let open = try soundVolume(Box(40, 40, 6)
        .adding { Cylinder(d: 20, h: 18) }
        .subtracting { Cylinder(d: 10, h: 18) })
    #expect(abs(closed - open - Double.pi * 25 * 18) < 0.01)
}

@Test func plannedRoundingLeavesThePost() throws {
    let both = try soundVolume(Box(60, 40, 5)
        .adding { Box(10, 10, 20) }
        .fillet(3, edges: .vertical))
    let plateOnly = try soundVolume(Box(60, 40, 5)
        .fillet(3, edges: .vertical)
        .adding { Box(10, 10, 20) })
    // four round corners take this much from each mm of height, and 15 mm of the post is above the plate
    let corners = (4 - Double.pi) * 9
    #expect(abs(plateOnly - both - corners * 15) < 0.01)
}

// measured with a thin bar straight through a corner, since `walls` leaves out the insides of corners
@Test func plannedBoxHasEvenWalls() throws {
    func corner(_ box: Modified) throws -> Double {
        let bar = 0.01
        let inWall = box.intersecting { Box(10, bar, 1).rotated(45).offset(x: 28, y: 18, z: 10) }
        return try soundVolume(inWall) / bar
    }
    let thin = try corner(Box(60, 40, 25)
        .fillet(6, edges: .vertical)
        .cut(on: .top, depth: 23) { Rectangle(56, 36) })
    let even = try corner(Box(60, 40, 25)
        .fillet(6, edges: .vertical)
        .hollow(wall: 2, open: .top))
    #expect(abs(thin - (6 - 4 * 2.0.squareRoot())) < 0.02, "\(thin)")
    #expect(abs(even - 2) < 0.02, "\(even)")

    // no bigger than the wall, the rounding has to come after
    #expect(!Box(60, 40, 25).fillet(2, edges: .vertical).hollow(wall: 2, open: .top).build().issues.isEmpty)
    #expect(Box(60, 40, 25).hollow(wall: 2, open: .top).fillet(2, edges: .vertical).build().issues.isEmpty)
}

@Test func plannedPortKeepsItsHeight() throws {
    func middle(_ height: Double, _ port: (Modified) -> Modified) throws -> Double {
        let box = Box(60, 40, height).hollow(wall: 2, open: .top)
        let plug = try #require(box.subtracting { port(box) }.shape?.bounds)
        return (plug.min.z + plug.max.z) / 2
    }
    for height in [25.0, 40] {
        let fromMiddle = try middle(height) { $0.cut(on: .front) { Slot(9, 3.5).at(y: -4.5) } }
        let fromFloor = try middle(height) { $0.cut(on: .front, from: .bottom) { Slot(9, 3.5).at(y: 8) } }
        #expect(abs(fromMiddle - (height / 2 - 4.5)) < 0.01)
        #expect(abs(fromFloor - 8) < 0.01)
    }
}

@Test func plannedPartsAreSeparate() throws {
    #expect(JoinedBoxWithLid().build().printed.count == 1)
    let built = BoxWithLid().build()
    #expect(built.printed.count == 2 && built.issues.isEmpty && built.clashes().isEmpty)
}

@Test(arguments: [40.0, 80, 120]) func plannedTrayBuilds(width: Double) {
    #expect(Tray(width: width).build().issues.isEmpty)
}
