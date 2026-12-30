import Foundation
import Parts
import LetCAD
import Testing

// `swift test --filter PartsTests` checks the tables against the standards, then the solids against the tables.
// One at a time: OpenCascade isn't safe to use from several threads at once.
private func near(_ a: Double?, _ b: Double, _ tolerance: Double = 0.02) -> Bool { a.map { abs($0 - b) < tolerance } ?? false }

@Suite(.serialized) struct PartsTests {
    // MARK: - Tables, against the standards

    @Test func metricSizesFollowISO261And273() {
        #expect(Metric.m3.pitch == 0.5 && Metric.m8.pitch == 1.25 && Metric.m12.pitch == 1.75)
        #expect(Metric.m3.tapDrill == 2.5 && Metric.m4.tapDrill == 3.3 && Metric.m5.tapDrill == 4.2 && Metric.m10.tapDrill == 8.5)
        #expect(Metric.m3.clearance() == 3.4 && Metric.m3.clearance(.close) == 3.2 && Metric.m3.clearance(.loose) == 3.6)
        #expect(Metric.m5.clearance() == 5.5 && Metric.m8.clearance() == 9 && Metric.m12.clearance(.loose) == 14.5)
        for size in Metric.allCases {
            #expect(size.clearance(.close) > size.diameter)
            #expect(size.clearance(.close) < size.clearance(.normal) && size.clearance(.normal) < size.clearance(.loose))
            #expect(size.tapDrill < size.diameter)
        }
        #expect("\(Metric.m2_5)" == "M2.5" && "\(Metric.m3)" == "M3")
    }

    @Test func aSliderValuePicksTheNearestSize() {
        #expect(Metric(3) == .m3 && Metric(2.5) == .m2_5 && Metric(3.4) == .m3 && Metric(7.1) == .m8 && Metric(100) == .m12)
    }

    @Test func screwLengthsAreTheStandardOnes() {
        #expect(ScrewLength.longest(upTo: 11) == 10 && ScrewLength.longest(upTo: 12) == 12 && ScrewLength.longest(upTo: 1) == 3)
    }

    @Test func headsFollowTheirStandards() throws {
        // ISO 4762: dk max, k = d, key
        #expect(SocketHeadScrew.head(.m3) == .init(diameter: 5.5, height: 3, key: 2.5, socketDepth: 1.3))
        #expect(SocketHeadScrew.head(.m5).diameter == 8.5 && SocketHeadScrew.head(.m8).diameter == 13 && SocketHeadScrew.head(.m8).key == 6)
        // ISO 7380-1 starts at M3
        #expect(ButtonHeadScrew.head(.m2_5) == nil)
        let button = try #require(ButtonHeadScrew.head(.m4))
        #expect(button.diameter == 7.6 && button.height == 2.2 && button.key == 2.5)
        // ISO 10642: 90°, so the head height is (dk - d) / 2
        for size in Metric.allCases {
            guard let head = CountersunkScrew.head(size) else { continue }
            #expect(near(head.height, (head.diameter - size.diameter) / 2))
        }
        #expect(CountersunkScrew.head(.m3)?.diameter == 6.72 && CountersunkScrew.head(.m2) == nil)
    }

    @Test func nutsWashersAndInsertsFollowTheirTables() throws {
        #expect(HexNut.sizes(.m3) == (5.5, 2.4) && HexNut.sizes(.m8) == (13, 6.8) && HexNut.sizes(.m3, style: .thin).height == 1.8)
        #expect(near(HexNut(.m3).acrossCorners, 6.351, 0.001))
        #expect(Washer.sizes(.m3) == (3.2, 7, 0.5) && Washer.sizes(.m6) == (6.4, 12, 1.6))
        let insert = try #require(HeatSetInsert.sizes(.m3))
        #expect(insert.hole == 4 && insert.outer == 4.6 && insert.hole < insert.outer)
        #expect(HeatSetInsert.sizes(.m10) == nil)
        #expect(HeatSetInsert(.m3).length == 5.7)
    }

    @Test func bearingsAndConnectorsFollowTheirDatasheets() {
        #expect(Bearing.Size.b608.dimensions == (8, 22, 7) && Bearing.Size.b625.dimensions == (5, 16, 5) && Bearing.Size.b6001.dimensions == (12, 28, 8))
        #expect(LinearBearing.Size.lm8uu.dimensions == (8, 15, 24))
        // B2B-PH-K-S, 2 pins: B = 5.9; B4B-XH-A: B = 12.4
        #expect(near(JST(.ph, pins: 2).width, 5.9) && near(JST(.xh, pins: 4).width, 12.4) && near(JST(.xh, pins: 4).span, 7.5))
        #expect(USBC.cutout(clearance: 0).length == 8.94 && USBC.cutout(clearance: 0).width == 3.26)
    }

    @Test func batteriesServosAndStandoffsFollowTheirDatasheets() throws {
        // IEC 60086-2: LR6 is 14.5 x 50.5 at most, LR20 34.2 x 61.5
        #expect(Battery.Size.aa.dimensions == (14.5, 50.5) && Battery.Size.d.dimensions == (34.2, 61.5))
        #expect(Battery.Size.cr2032.dimensions == (20, 3.2) && Battery.Size.b18650.dimensions == (18.55, 65.25))
        #expect(try #require(Battery.Size.aaa.button) == (3.8, 0.8) && Battery.Size.b18650.button == nil)
        // Hitec's drawing: 34.2 and 14.2 mm from the shaft to the holes, 10 between the two of a tab
        let holes = Servo(.hs422).screws
        #expect(holes.count == 4 && near(holes[0].y, -14.2) && near(holes[3].y, 34.2) && near(holes[1].x - holes[0].x, 10))
        #expect(Servo(.mg90s).screws.count == 2 && Servo(.mg90s).screw == .m2 && Servo(.mg996r).screw == .m4)
        #expect(try #require(Standoff.sizes(.m3)) == (5.5, 10) && Standoff.sizes(.m6) == nil)
    }

    // MARK: - Solids, against the tables

    @Test func socketHeadScrewIsAsLongAndWideAsTheStandard() throws {
        let screw = SocketHeadScrew(.m3, length: 10)
        let size = try #require(screw.size)
        #expect(near(size.x, 5.5) && near(size.z, 13))  // head plus length
        let built = screw.build()
        #expect(built.issues.isEmpty)
        // a head with its socket cut, and a plain shank
        let head = Double.pi * 2.75 * 2.75 * 3, shank = Double.pi * 1.5 * 1.5 * 10
        let socket = 3.0.squareRoot() / 2 * 2.5 * 2.5 * 1.3  // a hexagon is √3/2 s² across flats s
        #expect(near(screw.volume, head + shank - socket, 1))
    }

    @Test func otherScrewsHaveTheirHeads() throws {
        let button = try #require(ButtonHeadScrew(.m4, length: 8).size)
        // the dome is 2.2 high, but the socket takes its top: it ends where the hexagon's flats, 1.25 mm from the axis, meet the dome
        let (r, k, flat) = (3.8, 2.2, 2.5 / 2)
        let centre = (k * k - r * r) / (2 * k)
        let top = centre + ((k - centre) * (k - centre) - flat * flat).squareRoot()
        #expect(near(button.x, 7.6))
        #expect(abs(button.z - (8 + top)) < 0.02)
        let countersunk = try #require(CountersunkScrew(.m5, length: 16).size)
        #expect(near(countersunk.x, 11.2) && near(countersunk.z, 16))  // overall length, head included
        #expect(ButtonHeadScrew(.m2, length: 6).build().issues.contains { $0.contains("M3") })
    }

    @Test func nutWasherAndInsertSolids() throws {
        let nut = try #require(HexNut(.m4).size)
        #expect(near(nut.y, 7) && near(nut.x, 7 / (3.0.squareRoot() / 2)) && near(nut.z, 3.2))  // flats across Y, corners along X
        #expect(near(Washer(.m5).volume, Double.pi / 4 * (10 * 10 - 5.3 * 5.3) * 1, 0.1))
        let insert = try #require(HeatSetInsert(.m3, length: 4).size)
        #expect(near(insert.x, 4.6) && near(insert.z, 4))
        #expect(HeatSetInsert(.m12).build().issues.count == 1)
    }

    @Test func holesCutWhatTheyShould() throws {
        let plate = Box(20, 20, 6)
        let before = try #require(plate.volume)
        func removed(_ hole: Hole) -> Double { before - (plate.subtracting { hole.offset(z: 6) }.volume ?? before) }
        #expect(near(removed(.clearance(.m3, depth: 6)), Double.pi / 4 * 3.4 * 3.4 * 6, 0.1))
        #expect(near(removed(.tap(.m3, depth: 4)), Double.pi / 4 * 2.5 * 2.5 * 4, 0.1))
        // the bore takes the head with 0.5 mm around it, as deep as the head
        let bore = Double.pi / 4 * (6.5 * 6.5 * 3 + 3.4 * 3.4 * 3)
        #expect(near(removed(.counterbore(.m3, depth: 6)), bore, 0.1))
        #expect(near(removed(.insert(.m3)), Double.pi / 4 * 4 * 4 * 6, 0.1))  // 5.7 long, 1 mm deeper, through 6
        // a drill's cone goes below the depth: 5 / 2 / tan(59°) = 1.502 mm. Without a tip, or with one that is no cone, it is flat
        let straight = Double.pi / 4 * 25 * 3, cone = Double.pi * 6.25 * 1.5021 / 3
        #expect(near(removed(.drilled(d: 5, depth: 3)), straight, 0.01))
        #expect(near(removed(.drilled(d: 5, depth: 3, tip: 118)), straight + cone, 0.01))
        #expect(near(removed(.drilled(d: 5, depth: 3, tip: 180)), straight, 0.01) && near(removed(.drilled(d: 5, depth: 3, tip: 0)), straight, 0.01))
        #expect(near(Hole.drilled(d: 5, depth: 3, tip: 118).size?.z ?? 0, 1 + 3 + 1.5021, 0.001) && Hole.drilled(d: 5, depth: 3, tip: 118).diameter == 5)
        // a countersunk screw ends flush in its countersink, with the gap around it
        let sink = Hole.countersink(.m4, depth: 6, gap: 0)
        let screw = CountersunkScrew(.m4, length: 10)
        #expect(near(screw.overlap(with: plate.subtracting { sink.offset(z: 6) }.offset(z: -6)), 0, 0.05))
        #expect(near(sink.diameter, 8.96))
        // a nut drops into its trap
        let trap = plate.subtracting { Hole.nutTrap(.m3, depth: 6).offset(z: 6) }
        #expect(near(HexNut(.m3).offset(z: 6 - 2.4).overlap(with: trap), 0, 0.05))
    }

    @Test func aCountersinkInACutIsTheHoleOnThatSide() throws {
        let plate = Box(20, 20, 6)
        #expect(Countersink(.m3).diameter == 3.4 && near(Countersink(.m3).head, 7.12))
        // the bottom: the hole turned over, where y goes towards the front
        let cut = plate.cut(on: .bottom, from: .top) { Countersink(.m3).at(y: -5) }
        let hole = plate.subtracting { Hole.countersink(.m3, depth: 6).rotated(180, around: .x).offset(y: -5) }
        #expect(cut.build().issues.isEmpty)
        let left = try #require(hole.volume)
        #expect(near(cut.volume, left, 0.01) && near(cut.overlap(with: hole), left, 0.01))
        // the screw ends flush
        let tight = plate.cut(on: .top) { Countersink(.m4, gap: 0) }
        #expect(near(CountersunkScrew(.m4, length: 10).offset(z: 6).overlap(with: tight), 0, 0.05))
    }

    // each hole in a cut is the solid it is in `subtracting`, on the bottom and with the same depth
    @Test func everyHoleGoesInACut() throws {
        let plate = Box(30, 30, 12)
        let holes: [(String, HoleProfile, Hole)] = [
            ("clearance", Hole.clearance(.m3, fit: .loose), .clearance(.m3, depth: 8, fit: .loose)),
            ("tap", Hole.tap(.m4), .tap(.m4, depth: 8)),
            ("drilled", Hole.drilled(d: 5), .drilled(d: 5, depth: 8)),
            ("drilled with a tip", Hole.drilled(d: 5, tip: 118), .drilled(d: 5, depth: 8, tip: 118)),
            ("counterbore", Hole.counterbore(.m3), .counterbore(.m3, depth: 8)),
            ("button counterbore", Hole.counterbore(.m4, head: .button, sink: 1), .counterbore(.m4, depth: 8, head: .button, sink: 1)),
            ("countersink", Hole.countersink(.m3), .countersink(.m3, depth: 8)),
            ("insert", Hole.insert(.m3), .insert(.m3)),
            ("wide insert", Hole.insert(.m3, style: .wide), .insert(.m3, style: .wide)),
            ("magnet", Hole.magnet(d: 6, h: 2), .magnet(d: 6, h: 2)),
            ("pilot", Hole.pilot(.d2_6), .pilot(.d2_6, depth: 8)),
            ("self-tapping clearance", Hole.clearance(.d3), .clearance(.d3, depth: 8)),
            ("self-tapping counterbore", Hole.counterbore(.d2_6, sink: 1), .counterbore(.d2_6, depth: 8, sink: 1)),
            ("nut trap", Hole.nutTrap(.m3), .nutTrap(.m3, depth: 8)),
        ]
        for (name, drawn, hole) in holes {
            let cut = plate.cut(on: .bottom, depth: 8) { drawn.at(x: 4, y: -5) }
            let solid = plate.subtracting { hole.rotated(180, around: .x).offset(x: 4, y: 5) }
            let left = try #require(solid.volume)
            #expect(cut.build().issues.isEmpty && left < 12 * 900 - 10, "\(name)")
            #expect(near(cut.volume, left, 0.01) && near(cut.overlap(with: solid), left, 0.01), "\(name)")
        }
        // an insert stops by itself where a cut goes through, and at a shallower cut
        let deep = { (h: Double) in 12 * 900 - Double.pi * 4 * h }
        #expect(near(plate.cut(on: .top) { Hole.insert(.m3) }.volume, deep(6.7), 0.01))
        #expect(near(plate.cut(on: .top, depth: 3) { Hole.insert(.m3) }.volume, deep(3), 0.01))
        #expect(near(plate.cut(on: .top, start: 2, depth: .all) { Hole.insert(.m3) }.volume, deep(6.7), 0.01))
        // a screw sits in its counterbore, on a side
        let block = Box(30, 30, 30).cut(on: .front) { Hole.counterbore(.m3) }
        let screw = SocketHeadScrew(.m3, length: 10).rotated(90, around: .x).offset(y: -15 + 3, z: 15)
        #expect(near(screw.overlap(with: block), 0, 0.05) && near(screw.gap(to: block), 0, 0.05))
        // without a type, an insert is still a solid
        let insert = Hole.insert(.m3)
        #expect(insert.depth == 6.7)
    }

    // a hole for a screw is the cut with its `Hole`
    @Test func aScrewsSizeMakesItsHole() throws {
        let plate = Box(60, 40, 12)
        let same: [(String, any Solid, any Solid)] = [
            ("through", plate.hole(.m3, on: .top), plate.cut(on: .top) { Hole.clearance(.m3) }),
            ("fit", plate.hole(.m3, on: .front, fit: .loose, depth: 9), plate.cut(on: .front, depth: 9) { Hole.clearance(.m3, fit: .loose) }),
            ("countersunk", plate.hole(.m3, on: .bottom, from: .top, at: (10, -5), head: .countersunk),
             plate.cut(on: .bottom, from: .top) { Countersink(.m3).at(x: 10, y: -5) }),
            ("socket", plate.hole(.m3, on: .top, at: .corners(50, 30), head: .socket, depth: 8),
             plate.cut(on: .top, depth: 8) { for p in Pattern.corners(50, 30) { Hole.counterbore(.m3).at(x: p.x, y: p.y) } }),
            ("button", plate.hole(.m4, on: .left, head: .button, depth: 20), plate.cut(on: .left, depth: 20) { Hole.counterbore(.m4, head: .button) }),
        ]
        for (name, holed, cut) in same {
            let left = try #require(cut.volume)
            #expect(holed.build().issues.isEmpty && left < 60 * 40 * 12 - 10, "\(name)")
            #expect(near(holed.volume, left, 0.01) && near(holed.overlap(with: cut), left, 0.01), "\(name)")
        }
        // the tip goes below the depth, under a head too: 3.4 / 2 / tan(59°) = 1.0215
        let flat = try #require(plate.hole(.m3, on: .top, head: .socket, depth: 8).volume)
        let pointed = try #require(plate.hole(.m3, on: .top, head: .socket, depth: 8, tip: 118).volume)
        #expect(near(flat - pointed, Double.pi * 1.7 * 1.7 * 1.0215 / 3, 0.01))
    }

    @Test func screwsFitTheirHoles() throws {
        let lid = Box(20, 20, 5).subtracting { Hole.counterbore(.m3, depth: 5).offset(z: 5) }
        let screw = SocketHeadScrew(.m3, length: 10).offset(z: 5 - 3)  // seated at the bottom of the bore
        #expect(near(screw.overlap(with: lid), 0, 0.05))
        #expect(near(screw.gap(to: lid), 0, 0.05))  // touching: the head sits on the step
    }

    @Test func bearingSitsInItsSeat() throws {
        let bearing = Bearing(.b608)
        let size = try #require(bearing.size)
        #expect(near(size.x, 22) && near(size.z, 7))
        let block = Box(30, 30, 10).subtracting { bearing.seat(through: 3).offset(z: 10) }
        #expect(block.build().issues.isEmpty)
        #expect(near(bearing.offset(z: 3).overlap(with: block), 0, 0.05))
    }

    @Test func magnetsFitTheirPockets() throws {
        for (d, h) in [(6.0, 2.0), (6, 3), (8, 3), (10, 2), (10, 3), (3, 1)] {
            let magnet = Magnet(d: d, h: h), size = try #require(magnet.size)
            #expect(magnet.build().issues.isEmpty && near(size.x, d) && near(size.z, h), "\(d) x \(h)")
            let block = Box(20, 20, 10).cut(on: .top) { Hole.magnet(d: d, h: h) }
            #expect(block.build().issues.isEmpty)
            #expect(near(block.volume, 4000 - Double.pi / 4 * pow(d + 0.2, 2) * (h + 0.2), 0.05), "\(d) x \(h)")
            // on the pocket's floor, just below the surface
            #expect(near(magnet.offset(z: 10 - h - 0.2).overlap(with: block), 0, 0.05), "\(d) x \(h)")
        }
        #expect(near(Hole.magnet(d: 6, h: 2, fit: 0.5, depth: 5).size?.z, 6))
    }

    @Test func selfTappingScrewsPassOnePartAndBiteTheOther() throws {
        for size in SelfTappingScrew.Size.allCases {
            let screw = SelfTappingScrew(size, length: 10), box = try #require(screw.size)
            #expect(screw.build().issues.isEmpty && near(box.x, size.head.diameter) && near(box.z, 10 + size.head.height), "\(size)")
            #expect(size.pilot > size.diameter * 0.8 && size.pilot < size.diameter * 0.9, "\(size)")
            #expect(size.clearance(.close) > size.diameter && size.clearance(.close) < size.clearance() && size.clearance() < size.clearance(.loose))
            let lid = Box(20, 20, 6).cut(on: .top) { Hole.counterbore(size) }
            #expect(near(screw.offset(z: 6 - size.head.height).overlap(with: lid), 0, 0.05), "\(size)")
            // the thread is what overlaps the post
            let post = Box(20, 20, 12).cut(on: .top, depth: 11) { Hole.pilot(size) }
            let bite = Double.pi / 4 * (pow(size.diameter, 2) - pow(size.pilot, 2)) * 10
            #expect(near(screw.offset(z: 12).overlap(with: post), bite, 0.1), "\(size)")
        }
        #expect(SelfTappingScrew.Size(2.5) == .d2_6 && near(SelfTappingScrew.Size.d2_6.clearance(), 3, 0.001))
    }

    @Test func circuitBoardsStandOnTheirPosts() throws {
        for model in CircuitBoard.Model.allCases {
            let board = CircuitBoard(model), size = try #require(board.size)
            #expect(board.build().issues.isEmpty, "\(model)")
            #expect(size.x >= board.length - 0.01 && size.x < board.length + 8 && size.y >= board.width - 0.01 && size.y < board.width + 4, "\(model)")
            // the board is what is made, the plugs, chips and pins are only shown, each in its colour
            let parts = board.assembled().build().parts
            #expect(parts.map(\.name) == ["circuit-board"] + ["plugs", "chips", "pins"].map { "\(model.rawValue) \($0)" }, "\(model)")
            #expect(parts.map(\.ghost) == [false, true, true, true] && Set(parts.map(\.color)).count == 4, "\(model)")
            #expect(board.holes.allSatisfy { abs($0.x) < board.length / 2 - 1 && abs($0.y) < board.width / 2 - 1 }, "\(model)")
            guard let screw = board.screw else { continue }
            let posts = board.posts(height: 5)
            #expect(posts.build().issues.isEmpty && near(posts.size?.z, 5), "\(model)")
            #expect(near(posts.overlap(with: board), 0, 0.05) && near(posts.gap(to: board), 0, 0.05), "\(model)")
            // a screw goes through each hole of the board, over the hole in its post
            #expect(board.holes.count == 4)
            #expect(near(Cylinder(d: screw, h: 4).at(board.holes).offset(z: -1).overlap(with: board), 0, 0.05), "\(model)")
            #expect(near(Cylinder(d: screw * 0.84, h: 4).at(board.holes).offset(z: -4).overlap(with: posts), 0, 0.05), "\(model)")
        }
        // Raspberry Pi's drawing: 58 x 49 between the holes, 3.5 from the edges
        let pi = CircuitBoard(.raspberryPi5).holes
        #expect(near(pi[1].x - pi[0].x, 58) && near(pi[2].y - pi[0].y, 49) && near(pi[0].x, 3.5 - 42.5))
        for model in [CircuitBoard.Model.esp32, .xiao] {
            #expect(CircuitBoard(model).holes.isEmpty)
            #expect(CircuitBoard(model).posts(height: 5).build().issues.contains { $0.contains("no screw holes") }, "\(model)")
        }
    }

    @Test func theWideInsertIsForM3Only() throws {
        let insert = HeatSetInsert(.m3, style: .wide), size = try #require(insert.size)
        #expect(near(size.x, 5) && near(size.z, 4))
        #expect(near(Hole.insert(.m3, style: .wide).diameter, 4.4) && Hole.insert(.m3, style: .wide).depth == 5)
        #expect(HeatSetInsert(.m4, style: .wide).build().issues.contains { $0.contains("only M3") })
    }

    @Test func batteriesStandInTheirSeats() throws {
        for size in Battery.Size.allCases {
            let battery = Battery(size), built = battery.build()
            let box = try #require(battery.size)
            #expect(built.issues.isEmpty && near(box.x, battery.diameter) && near(box.z, battery.height), "\(size)")
            let side = battery.diameter + 6, high = battery.height + 4
            let block = Box(side, side, high).subtracting { battery.seat().offset(z: high) }
            #expect(block.build().issues.isEmpty, "\(size)")
            #expect(near(battery.offset(z: 4).overlap(with: block), 0, 0.05), "\(size)")
            #expect(near(block.volume, side * side * high - Double.pi / 4 * pow(battery.diameter + 0.5, 2) * battery.height, 1), "\(size)")
        }
        #expect(near(Battery(.aa).seat(depth: 60).size?.z, 61))
    }

    @Test func servosGoThroughTheirOpenings() throws {
        for size in Servo.Size.allCases {
            let servo = Servo(size), d = size.dimensions
            let box = try #require(servo.size)
            #expect(servo.build().issues.isEmpty, "\(size)")
            #expect(near(box.x, d.width) && near(box.y, d.tabs) && near(box.z, d.shaft), "\(size)")
            let plate = Box(60, 90, 4)
                .cut(on: .top) { servo.cutout() }
                .hole(servo.screw.tapDrill, on: .top, at: servo.screws)
            #expect(plate.build().issues.isEmpty, "\(size)")
            // the opening and every hole are cut, clear of each other
            let opening = (d.width + 0.4) * (d.length + 0.4), hole = Double.pi / 4 * pow(servo.screw.tapDrill, 2)
            #expect(near(plate.volume, 4 * (60 * 90 - opening - Double(servo.screws.count) * hole), 0.1), "\(size)")
            // its tabs on the plate, or against it from below
            #expect(near(servo.offset(z: 4).overlap(with: plate), 0, 0.05), "\(size)")
            #expect(near(servo.offset(z: 4).gap(to: plate), 0, 0.05), "\(size)")
            #expect(near(servo.offset(z: -servo.tabThickness).overlap(with: plate), 0, 0.05), "\(size)")
            // the screws go through the tabs' holes
            let screws = SocketHeadScrew(servo.screw, length: 6).at(servo.screws).offset(z: servo.tabThickness)
            #expect(near(screws.overlap(with: servo), 0, 0.05), "\(size)")
        }
        let servo = Servo(.mg90s)
        #expect(near(servo.horn.size?.y, 3.5 + 16.5 + 1.9) && near(servo.horn.size?.z, 4))
        #expect(near(servo.horn.offset(z: servo.bodyTop).overlap(with: servo), 0, 0.05))
        #expect(Servo(.mg996r).horn.build().issues.contains { $0.contains("MG996R") })
    }

    @Test func standoffsTakeTheirScrews() throws {
        let hexagon = 3.0.squareRoot() / 2 * 5.5 * 5.5, bore = Double.pi / 4 * 9
        let size = try #require(Standoff(.m3, height: 20).size)
        #expect(near(size.y, 5.5) && near(size.z, 20))
        #expect(near(Standoff(.m3, height: 20).volume, (hexagon - bore) * 20, 0.1))  // threaded all the way
        #expect(near(Standoff(.m3, height: 30).volume, hexagon * 30 - bore * 20, 0.1))  // 10 mm from each end
        let stud = Standoff(.m3, height: 20, stud: 6)
        #expect(stud.build().issues.isEmpty && near(stud.size?.z, 26))
        #expect(near(stud.volume, hexagon * 20 - bore * 10 + bore * 6, 0.1))
        #expect(near(Standoff(.m3, height: 6, stud: 6).volume, hexagon * 6 - bore * 4.5 + bore * 6, 0.1))
        #expect(near(SocketHeadScrew(.m3, length: 8).offset(z: 20).overlap(with: stud), 0, 0.05))
        #expect(Standoff(.m8, height: 20).build().issues.contains { $0.contains("M5") })
    }

    @Test func extrusionHasTheStandardEnvelopeAndSlots() throws {
        let one = try #require(Extrusion(.p2020, length: 50).size)
        #expect(near(one.x, 20) && near(one.y, 20) && near(one.z, 50))
        let two = try #require(Extrusion(.p2040, length: 50).size)
        #expect(near(two.x, 20) && near(two.y, 40))
        let profile = Extrusion(.p2020, length: 10)
        #expect(profile.build().issues.isEmpty)
        // a block narrower than the slot opening fits in it, a wider one doesn't
        #expect(near(Box(4, 6, 4).offset(x: 9, z: 3).overlap(with: profile), 0, 0.05))  // inside the +X slot opening, 6 < 6.2
        #expect((Box(4, 6.6, 4).offset(x: 9, z: 3).overlap(with: profile) ?? 0) > 0.1)  // wider than the opening
        // the section is 400 mm² less four slots of 48.4 mm² and the bore; a real 2020 is lighter, with hollow corners
        let area = try #require(profile.volume) / 10
        #expect(near(area, 400 - 4 * 48.38 - Double.pi / 4 * 4.2 * 4.2, 1))
    }

    @Test func connectorsCutTheirOpenings() throws {
        let wall = Box(30, 2, 15)
        let ported = wall.cut(on: .front, from: .bottom) {
            USBC.cutout().at(y: 5)
            JST(.xh, pins: 4).cutout().at(x: 0, y: 11)
        }
        #expect(ported.build().issues.isEmpty)
        #expect(near(USBC.receptacle().size?.x, 8.94))
        #expect(near(JST(.ph, pins: 3).header.size?.x, 7.9))
    }

    @Test func copiesGoAtEveryPoint() throws {
        let corners = Pattern.corners(30, 20)
        #expect(corners.count == 4 && corners[2] == SIMD2(15, 10))
        #expect(Pattern.circle(6, d: 20).count == 6 && near(Pattern.circle(4, d: 20)[1].y, 10))
        #expect(Pattern.row(3, spacing: 10) == [SIMD2(-10, 0), SIMD2(0, 0), SIMD2(10, 0)])
        #expect(Pattern.grid(3, 2, spacing: 10) == [SIMD2(-10, -5), SIMD2(0, -5), SIMD2(10, -5), SIMD2(-10, 5), SIMD2(0, 5), SIMD2(10, 5)])
        #expect(Pattern.grid(1, 1, spacing: 10) == [SIMD2(0, 0)] && Pattern.grid(3, 0, spacing: 10).isEmpty)
        let plate = Box(40, 30, 3).subtracting { Hole.clearance(.m3, depth: 3).at(corners).offset(z: 3) }
        #expect(near((Box(40, 30, 3).volume ?? 0) - (plate.volume ?? 0), 4 * Double.pi / 4 * 3.4 * 3.4 * 3, 0.2))
    }
}
