import Foundation
import OCCTSwift
import Testing
@testable import LetCAD

private func near(_ a: Double, _ b: Double) -> Bool { abs(a - b) < 1e-6 }

// Examples/phone-stand of letCAD Studio, as it is written there
private struct PhoneStand: Solid {
    var width: Double = 70, height: Double = 95, lean: Double = 25, phone: Double = 11, plug: Double = 14, depth: Double = 80
    let wall = 4.0, foot = 6.0, lip = 4.0, shelf = 22.0
    var front: SIMD3<Double> { [0, -cos(lean * .pi / 180), sin(lean * .pi / 180)] }
    var line: Double { -depth * 0.2 }

    var back: some Solid {
        Rectangle(width, height).rounded(12).adding { Rectangle(width, 24).at(y: 12 - height / 2) }
            .at(y: height / 2)
            .extruded(h: wall)
            .placed(on: Plane(at: [0, line, 1], facing: front))
    }

    var up: SIMD3<Double> { Plane(facing: front).up }
    var reach: Double { phone + lip }
    var shelved: Modified { back.extrude(onFace: .facing(front), h: reach) { Rectangle(width, wall).at(y: shelf - height / 2) } }
    var lipped: Modified { shelved.extrude(onFace: .facing(up).at(.front), h: 5) { Rectangle(width, lip).at(y: (reach - lip) / 2) } }

    var body: some Solid {
        lipped
            .cut(onFace: .facing(up).at(.bottom), depth: Depth.mm(wall)) { Slot(plug, 6) }
            .adding {
                Rectangle(width + 6, depth).rounded(12).extruded(h: foot, scale: 0.95)
                for x in [-width / 4, width / 4] {
                    Circle(d: 9).at(x: x, y: line + height * sin(lean * .pi / 180) * 0.6).extruded(upTo: back)
                }
            }
    }
}

extension LetCADTests {
    // The preview finds flat faces without OpenCascade. It must find the ones OpenCascade makes, or say it can't: in the same
    // serialized suite, as OpenCascade isn't safe from several threads at once
    @Suite struct FlatFaces {
        private func wedge(_ h: Double = 20) -> Modified {
            Extruded(Outline([[0, 0], [30, 0], [0, 30]]), h: h, both: true).rotated(90, around: .x)
        }

        // every flat face of the exact solid is one of the preview's: the same way, middle, size, box sides and tags; and no more
        private func compare(_ name: String, _ solid: any Solid, _ tags: Set<String> = [], box: Bool = true) throws {
            var exact = render(solid), shown = sketched(solid)
            let (made, drawn) = (exact.fused(), shown.fused())
            let shape = try #require(made), node = try #require(drawn)
            #expect(!shown.unsure && shown.issues.isEmpty, "\(name): \(shown.issues)")
            let real = Faces.seen(in: shape, tags: exact.tags).map(\.face)
            let tree = try #require(BlockTree(node), "\(name)")
            var found = try #require(tree.faces(FaceNeeds(tags: tags), tags: shown.tags, bounds: node.bounds(.identity)), "\(name)").map(\.face)
            for face in real {
                let i = found.firstIndex { f in
                    length(f.normal - face.normal) < 1e-6 && length(f.center - face.center) < 0.02
                        && abs(f.area - face.area) < 0.05 + face.area * 5e-3 && f.tags == face.tags && (!box || f.onBox == face.onBox)
                }
                #expect(i != nil, "\(name): \(face) isn't found among \(found.filter { length($0.normal - face.normal) < 1e-6 })")
                if let i { found.remove(at: i) }
            }
            #expect(found.isEmpty, "\(name): these aren't real: \(found)")
        }

        @Test func theFacesAreOpenCascades() throws {
            let l = Outline([[0, 0], [20, 0], [20, 10], [10, 10], [10, 20], [0, 20]])
            let solids: [(String, any Solid)] = [
                ("box", Box(20, 16, 10)), ("turned box", Box(20, 16, 10).rotated(30, around: .x).rotated(20).offset(x: 5, y: 3, z: -7)),
                ("rounded box", Box(20, 16, 10).rounded(2)), ("upright edges", Box(20, 16, 10).rounded(3, edges: .vertical)),
                ("cylinder", Cylinder(d: 9, h: 4).rounded(1, edges: .top)), ("cone", Cone(d1: 8, d2: 3, h: 5).rotated(40, around: .y)),
                ("slot", Slot(20, 6).extruded(h: 3)), ("L", l.extruded(h: 4).mirrored(.x)), ("narrower", Rectangle(20, 10).extruded(h: 5, scale: 0.5)),
                ("twisted", Rectangle(20, 10).extruded(h: 5, twist: 40)), ("rounded sketch", Rectangle(20, 10).rounded(3).extruded(h: 5)),
                ("holes", Rectangle(30, 20).subtracting { Circle(d: 5).at(x: 8); Rectangle(4, 4).at(x: -8) }.extruded(h: 5)),
                ("arc", Outline(from: [0, 0], .line(to: [10, 0]), .arc(through: [10, 5], to: [0, 0])).extruded(h: 2)),
                ("three quarters", Revolved(l.at(x: 2), degrees: 270)),
                ("bottle", Revolved(Outline([[0, 0], [12, 0], [12, 3], [8, 6], [8, 9], [0, 9]]))),
                ("loft", Loft([(z: 0, outline: Outline([[0, 0], [10, 0], [10, 10], [0, 10]])), (z: 5, outline: Outline([[1, 1], [9, 1], [9, 9], [1, 9]]))])),
                // what joining and cutting leaves of them
                ("overlapping", Box(20, 20, 5).adding { Box(20, 20, 5).offset(x: 10) }), ("side by side", Box(20, 20, 5).adding { Box(20, 20, 5).offset(x: 20) }),
                ("stacked", Box(20, 20, 5).adding { Box(8, 30, 5).offset(x: 9, z: 5) }), ("grooved", Box(20, 20, 5).subtracting { Box(6, 30, 2).offset(x: 2, z: 3) }),
                ("common", Box(20, 20, 5).intersecting { Box(6, 30, 5).rotated(20) }), ("off a corner", Box(20, 20, 5).subtracting { Cylinder(d: 15, h: 9).offset(x: 10, y: 10, z: -1) }),
                ("a ball in it", Box(20, 20, 5).subtracting { Sphere(d: 8).offset(x: 6, y: 3, z: 5) }),
                ("ramp and post", wedge().adding { Cylinder(d: 5, h: 25).offset(x: 12, y: 3) }), ("ramp cut", wedge().subtracting { Box(8, 8, 60).offset(x: 14, y: 8) }),
                ("tilted post", Box(30, 30, 4).adding { Box(6, 6, 30).rotated(30, around: .y) }),
                ("hollow", Box(30, 20, 10).rounded(4, edges: .vertical).hollow(wall: 2, open: .top)), ("closed", Box(20, 20, 10).hollow(wall: 2)),
                ("cup", Cylinder(d: 20, h: 12).hollow(wall: 2, open: .top)), ("tunnel", Box(30, 20, 10).rotated(90, around: .x).hollow(wall: 2, open: [.top, .bottom])),
                ("in pieces", Box(20, 20, 5).subtracting { Box(4, 30, 9).offset(z: -1) }), ("shared", Box(5).offset(x: 1).once().adding { Box(2, 2, 9) }),
            ]
            for (name, solid) in solids { try compare(name, solid) }
            // the preview's box around a part turn is the whole turn's, so `.on(side)` finds nothing there and says so
            try compare("quarter ring", Revolved(Rectangle(4, 6).at(x: 10), degrees: 90), box: false)
        }

        @Test func theFacesOfTaggedSolidsAreToo() throws {
            try compare("boss", Box(40, 40, 10).adding { Box(10, 10, 5).offset(x: 8, z: 10).tagged("boss") }, ["boss"])
            try compare("hole", Box(20, 20, 10).tagged("box").subtracting { Box(5, 5, 6).offset(x: 3, z: 5).tagged("hole") }, ["box", "hole"])
            try compare("round boss", wedge().adding { Cylinder(d: 6, h: 9).tagged("post").offset(x: 5, z: 20) }.rotated(25), ["post"])
            try compare("two", Box(20, 20, 4).adding { Box(4, 4, 6).offset(x: 6).tagged("leg"); Box(4, 4, 7).offset(x: -6).tagged("leg") }, ["leg"])
        }

        // MARK: - Drawn on them

        // Where the preview puts things: the plane each rule gives, the size of the whole, and what is solid at many points
        private func same(_ name: String, _ solid: any Solid, within: Double = 0.02) throws {
            let exact = render(solid), shown = sketched(solid)
            // the largest of several is used, by both
            #expect(shown.issues.isEmpty && exact.issues.allSatisfy { $0.hasSuffix("the largest is used") }, "\(name): \(shown.issues) \(exact.issues)")
            let (e, p) = (try #require(exact.bounds), try #require(shown.bounds))
            #expect(length(e.min - p.min) < within && length(e.max - p.max) < within, "\(name): exact \(e), preview \(p)")
            var (r, s) = (exact, shown)
            let (made, drawn) = (r.fused(), s.fused())
            let shape = try #require(made), tree = try #require(drawn.flatMap { BlockTree($0) })
            // points that aren't in a pattern with the sizes
            var wrong = 0, inside = 0
            for i in 1...400 {
                let t = SIMD3(Double(i) * 0.754_877_666, Double(i) * 0.569_840_291, Double(i) * 0.430_159_709)
                let at = e.min + (t - t.rounded(.down)) * e.size
                let real = shape.classify(point: at, tolerance: 0.03)
                if real == .onBoundary { continue }
                if real == .inside { inside += 1 }
                if (real == .inside) != tree.contains(at) { wrong += 1 }
            }
            #expect(wrong == 0 && inside > 0, "\(name): \(wrong) of 400 points are wrong, \(inside) inside")
        }

        private func plane(_ rule: Faces, _ solid: any Solid) -> (exact: Plane?, shown: Plane?) {
            var exact = render(solid), shown = sketched(solid)
            return (exact.fused().flatMap { rule.pick(in: $0, tags: exact.tags, "")?.plane }, shown.fused().flatMap { rule.pick(in: shown, $0) })
        }

        @Test func theSamePlaneIsDrawnOn() throws {
            let part = Box(40, 40, 10).adding { Box(10, 10, 5).offset(x: 8, z: 10).tagged("boss") }
            let covered = Box(40, 30, 10).adding { Box(14, 40, 8).offset(x: 17, z: 6) }
            let wrench = Rectangle(110, 11).adding { Circle(d: 23).at(x: -55); Circle(d: 19).at(x: 55) }.rounded(8).extruded(h: 4.2, both: true)
                .adding { Circle(d: 23).at(x: -55).extruded(h: 7, both: true); Circle(d: 19).at(x: 55).extruded(h: 7, both: true) }
                .subtracting { Cylinder(d: 10, h: 20).offset(x: 55, z: -10); Box(20, 10, 20).offset(x: -60, z: -10) }
            let cases: [(String, Faces, any Solid)] = [
                ("slope", .sloped, wedge()), ("slope turned", .sloped, wedge().rotated(33).offset(x: 4)), ("slope by direction", .facing([1, 0, 1]), wedge()),
                ("boss", .of("boss").at(.top), part), ("boss side", .of("boss").at(.front), part), ("lowest", .facing(.top).at(.bottom), part), ("highest", .on(.top), part),
                ("partly covered", .facing(.top).at(.bottom), covered), ("covered side", .on(.front), covered),
                ("both rules", .facing(.right).and(.on(.right)), covered), ("a test", Faces { $0.normal.z > 0.9 && $0.area < 300 }, part),
                ("largest", .facing(.top), part), ("cup floor", .facing(.top).at(.bottom), Box(30, 20, 10).hollow(wall: 2, open: .top)),
            ]
            for (name, rule, solid) in cases {
                let (exact, shown) = plane(rule, solid)
                let (e, s) = (try #require(exact, "\(name)"), try #require(shown, "\(name)"))
                #expect(length(e.origin - s.origin) < 0.01 && length(e.normal - s.normal) < 1e-9 && length(e.up - s.up) < 1e-9 && length(e.right - s.right) < 1e-9,
                        "\(name): exact \(e), preview \(s)")
            }
            // the handle's rounding runs smoothly into the ends, so where they meet depends on every bit of the curves, which the
            // preview draws as short lines
            let (exact, shown) = plane(.facing(.top).at(.bottom), wrench)
            let (e, s) = (try #require(exact), try #require(shown))
            #expect(length(e.origin - s.origin) < 0.1 && length(e.normal - s.normal) < 1e-9, "wrench: exact \(e), preview \(s)")
        }

        @Test func raisedAndCutSketchesAreInThePreview() throws {
            let l = Outline([[0, 0], [8, 0], [8, 2], [2, 2], [2, 5], [0, 5]])  // tells left from right and up from down
            try same("raised", wedge().extrude(onFace: .sloped, h: 3) { l; Circle(d: 3).at(x: -5, y: 2) })
            try same("cut", wedge().cut(onFace: .sloped, depth: 2) { l })
            try same("through", wedge().cut(onFace: .sloped) { l })
            try same("all", wedge().rotated(33).cut(onFace: .sloped, depth: .all) { l })
            try same("through a wall", Box(30, 20, 15).hollow(wall: 2, open: .top).cut(onFace: .on(.front)) { l })
            try same("twisted", wedge().extrude(onFace: .sloped, h: 5, twist: 30, scale: 0.7) { l })
            try same("chained", wedge().extrude(onFace: .sloped, h: 8) { Rectangle(8, 6).at(x: 2, y: 3) }
                .extrude(onFace: .sloped.at(.top), h: 4) { l }.extrude(onFace: .facing(.back).at(.top), h: 2) { Circle(d: 3) })
            try same("boss", Box(40, 40, 10).adding { Box(10, 10, 5).offset(x: 8, z: 10).tagged("boss") }.cut(onFace: .of("boss").at(.top), depth: 3) { l })
            try same("sides", Box(20, 30, 10).extrude(onFace: .facing(.left), h: 2) { l }.extrude(onFace: .facing(.bottom), h: 2) { l }.cut(onFace: .facing(.back), depth: 2) { l })
        }

        // cut as deep as the solid is thick, the hole is open: its tool goes on past the far side, and only then
        @Test func aHoleThroughIsOpenInThePreview() throws {
            func depth(_ thick: Double, _ solid: some Solid) throws -> Double {
                guard case .subtract(_, let tool)? = sketched(solid.cut(onFace: .on(.top), depth: 4) { Slot(6, 3).at(x: 4) }).solids.first else { return 0 }
                return thick - (try #require(tool.bounds(.identity)).min.z)
            }
            #expect(near(try depth(4, Box(20, 10, 4)), 4.5))
            #expect(near(try depth(9, Box(20, 10, 9)), 4))
            #expect(near(try depth(4, Box(20, 10, 4).adding { Box(3).offset(x: 4, z: -3) }), 4))  // something is behind it
            #expect(near(try depth(4, Box(20, 10, 4).adding { Box(3).offset(x: -8, z: -3) }), 4.5))
        }

        #if canImport(CoreText)
        @Test func letteringIsRaisedInThePreview() throws {
            try same("letters", wedge().extrude(onFace: .sloped, h: 1) { Text("AO", size: 10) })
            try same("between letters", wedge().cut(onFace: .sloped, depth: 1) { Text("AO", size: 10) }.extrude(onFace: .facing([1, 0, 1]).at(.top), h: 2) { Circle(d: 2) }, within: 0.05)
        }
        #endif

        // left out with a note, rather than drawn in the wrong place
        @Test func anUncertainFaceIsLeftOut() {
            func noted(_ solid: some Solid) -> Bool {
                let s = sketched(solid)
                return s.unsure && s.issues.contains { $0.contains("is not in the instant preview") }
            }
            func drawn(_ solid: some Solid, _ rule: Faces) -> Bool { noted(solid.cut(onFace: rule, depth: 1) { Circle(d: 1) }) }
            #expect(drawn(Box(10), .sloped))  // there is none
            #expect(drawn(Box(10), Faces { _ in true }))  // six as large
            #expect(drawn(Box(10).chamfered(1, edges: .top), .on(.top)))  // a step before it isn't shown
            #expect(drawn(Box(10).cut(onFace: .sloped) { Circle(d: 1) }, .on(.top)))  // nor what was left out before
            #expect(drawn(Box(10).adding { Box(3).offset(x: 9).chamfered(1) }, .on(.top)))
            #expect(drawn(Shape.box(width: 5, height: 5, depth: 5)!, .on(.top)))
            #expect(drawn(Box(10).adding { Cone(d1: 8, d2: 4, h: 14) }.hollow(wall: 1, open: .bottom), .on(.top)))
            #expect(drawn(Box(20, 10, 10).withoutSeams(), .on(.top)))
            #expect(!drawn(Box(20, 10, 10), .on(.top)))
        }

        // MARK: - Up to a flat face

        @Test func postsGoUpToAFlatFace() throws {
            let roof = Box(60, 40, 4).rotated(25, around: .y).rotated(15).offset(z: 30)
            for (name, post) in [("round", Circle(d: 8).at(x: 5, y: 3).extruded(upTo: roof)), ("slot", Slot(14, 5).rotated(40).extruded(upTo: roof)),
                                 ("ring", Rectangle(12, 9).subtracting { Circle(d: 5) }.extruded(upTo: roof)),
                                 ("level", Rectangle(12, 9).extruded(upTo: Box(20, 20, 3).offset(z: 9)))] {
                #expect(!sketched(post).solids[0].isOpaque, "\(name)")
                try same(name, post)
            }
            // anything else keeps the mesh of the last build
            let dome = Sphere(d: 60).offset(z: 45), bridge = roof.adding { Cylinder(d: 2, h: 20).offset(x: 1, z: 6) }
            let step = Box(30, 30, 5).offset(x: 15, z: 10).adding { Box(30, 30, 5).offset(x: -15, z: 12) }
            for target in [dome, bridge, step, roof.chamfered(1)] as [any Solid] {
                func up(_ s: some Solid) -> Sketched { sketched(Circle(d: 6).extruded(upTo: s)) }
                #expect(up(target).solids.first?.isOpaque == true, "\(type(of: target))")
            }
        }

        // MARK: - The phone stand

        @Test func thePhoneStandFollowsItsSliders() throws {
            var stands: [(String, PhoneStand)] = [("as it is", PhoneStand())]
            for lean in stride(from: 15.0, through: 35, by: 5) { stands.append(("lean \(lean)", PhoneStand(lean: lean))) }
            for width in [50.0, 63, 100] { stands.append(("width \(width)", PhoneStand(width: width))) }
            for height in [70.0, 83, 120] { stands.append(("height \(height)", PhoneStand(height: height))) }
            for phone in [8.0, 16] { stands.append(("phone \(phone)", PhoneStand(phone: phone))) }
            for plug in [8.0, 20] { stands.append(("plug \(plug)", PhoneStand(plug: plug))) }
            for depth in [100.0, 120] { stands.append(("depth \(depth)", PhoneStand(depth: depth))) }
            stands.append(("smallest", PhoneStand(width: 50, height: 70, lean: 15, phone: 8, plug: 8, depth: 80)))
            stands.append(("largest", PhoneStand(width: 100, height: 120, lean: 35, phone: 16, plug: 20, depth: 120)))
            for (name, stand) in stands {
                for (step, rule, solid) in [("shelf", .facing(stand.front), stand.back), ("lip", .facing(stand.up).at(.front), stand.shelved),
                                            ("plug", .facing(stand.up).at(.bottom), stand.lipped)] as [(String, Faces, any Solid)] {
                    let (exact, shown) = plane(rule, solid)
                    let (e, s) = (try #require(exact, "\(name) \(step)"), try #require(shown, "\(name) \(step)"))
                    #expect(length(e.origin - s.origin) < 0.01 && length(e.normal - s.normal) < 1e-9, "\(name) \(step): exact \(e), preview \(s)")
                }
                try same(name, stand)
                #expect(sketched(stand).allParts.allSatisfy { !$0.node.isOpaque })
            }
        }

        // The finding itself, on top of what the preview of the same solids takes without it. In a debug build, as the viewer runs it
        @Test func thePhoneStandIsInstant() {
            func fastest(_ work: () -> Void) -> Double {
                (0..<20).map { _ in
                    let start = DispatchTime.now().uptimeNanoseconds
                    work()
                    return Double(DispatchTime.now().uptimeNanoseconds - start) / 1e6
                }.min()!
            }
            let stand = PhoneStand()
            let whole = fastest { _ = stand.previewJSON() }
            var steps: [String] = []
            for (step, rule, solid) in [("shelf", .facing(stand.front), stand.back), ("lip", .facing(stand.up).at(.front), stand.shelved),
                                        ("plug", .facing(stand.up).at(.bottom), stand.lipped)] as [(String, Faces, any Solid)] {
                var s = sketched(solid)
                guard let node = s.fused() else { continue }
                steps.append("\(step) \(String(format: "%.2f", fastest { _ = rule.pick(in: s, node) }))")
            }
            print("phone stand preview: \(String(format: "%.1f", whole)) ms, of which finding the faces: \(steps.joined(separator: ", ")) ms")
            // many letters: 200 sides that lean, and a test that could take any face
            let words = Extruded(Outline([[0, 0], [60, 0], [0, 60]]), h: 80, both: true).rotated(90, around: .x)
                .cut(onFace: .sloped, depth: 1) { Text("HELLO LETCAD", size: 9) }
            var s = sketched(words)
            if let node = s.fused() {
                for (name, rule) in [("sloped", Faces.sloped), ("any", Faces { $0.area > 50 }), ("one way", .facing([1, 0, 1]))] { print("many letters, \(name): \(fastest { _ = rule.pick(in: s, node) }) ms") }
            }
            #expect(whole < 60)  // it takes a few; room for a busy machine
        }
    }
}
