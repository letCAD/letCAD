import Foundation
import LetCADParts
import OCCTSwift
import Testing

// docs/FeatureScript.md: the letCAD half, as it is written there
struct KeyCover: Assembly {

    var outerDiameter = 26     // 1...100
    var height = 4             // 0.5...20
    var innerDiameter = 12     // 1...100 Head pocket diameter
    var slotWidth = 6          // 0.5...50 Insertion slot width
    var wallThickness = 0.5    // 0.2...5
    var keyringHoleWidth = 3   // 1...10
    var keyringHoleOffset = 2  // 0.5...20 Keyring hole offset, from the outer edge

    var notes: [String] {
        if innerDiameter >= outerDiameter { return ["Head pocket must be smaller than the outer diameter."] }
        if slotWidth >= outerDiameter { return ["Slot width must be smaller than the outer diameter."] }
        if wallThickness * 2 >= height { return ["Wall thickness is too large; top and bottom layers would not be intact."] }
        return []
    }

    var body: some Assembly {
        let radius = outerDiameter / 2
        let cutHeight = height - 2 * wallThickness

        if notes.isEmpty {
            Cylinder(d: outerDiameter, h: height)
                .subtracting {
                    // the pocket and the slot, between the top and bottom layers
                    Cylinder(d: innerDiameter, h: cutHeight)
                        .offset(z: wallThickness)
                    Box(outerDiameter, slotWidth, cutHeight)
                        .offset(x: radius, z: wallThickness)

                    Cylinder(d: keyringHoleWidth, h: height)
                        .offset(x: keyringHoleOffset + keyringHoleWidth / 2 - radius)

                    // the top layer on the keyring side, up to 2 mm past the middle
                    Box(radius + 2, innerDiameter + 4, wallThickness)
                        .offset(x: 1 - radius / 2, z: height - wallThickness)
                }
                .part("key-cover")
        }
    }
}

// The script's operations one by one, with OCCTSwift alone. FeatureScript runs only in Onshape, so this stands in for it
private func scripted(_ c: KeyCover) -> Shape? {
    let outerR = c.outerDiameter / 2, innerR = c.innerDiameter / 2, halfSlot = c.slotWidth / 2
    let keyringHoleR = c.keyringHoleWidth / 2
    let keyringX = -(outerR - keyringHoleR - c.keyringHoleOffset)

    func cylinder(x: Double, from bottom: Double, to top: Double, radius: Double) -> Shape? {
        Wire.circle(origin: SIMD3(x, 0, bottom), radius: radius).flatMap { Shape.extrude(profile: $0, direction: SIMD3(0, 0, 1), length: top - bottom) }
    }
    func rectangle(_ first: SIMD2<Double>, _ second: SIMD2<Double>, z: Double, height: Double) -> Shape? {
        let corners = [SIMD3(first.x, first.y, z), SIMD3(second.x, first.y, z), SIMD3(second.x, second.y, z), SIMD3(first.x, second.y, z)]
        return Wire.polygon3D(corners).flatMap { Shape.extrude(profile: $0, direction: SIMD3(0, 0, 1), length: height) }
    }

    guard let body = cylinder(x: 0, from: 0, to: c.height, radius: outerR),
          let pocket = cylinder(x: 0, from: c.wallThickness, to: c.height - c.wallThickness, radius: innerR),
          let slot = rectangle([0, -halfSlot], [outerR + 0.1, halfSlot], z: c.wallThickness, height: c.height - 2 * c.wallThickness),
          let keyring = cylinder(x: keyringX, from: -0.1, to: c.height + 0.1, radius: keyringHoleR),
          let topRemove = rectangle([keyringX - keyringHoleR - c.keyringHoleOffset, -(innerR + 2)], [2, innerR + 2],
                                    z: c.height - c.wallThickness, height: c.wallThickness)
    else { return nil }
    return [pocket, slot, keyring, topRemove].reduce(body) { solid, tool in solid.flatMap { $0 - tool } }
}

@Suite(.serialized) struct FeatureScriptTests {
    // its defaults, and the sizes of letCAD Studio's key cover, where the whole width of the top layer goes
    @Test(arguments: [KeyCover(),
                      KeyCover(outerDiameter: 26.3, height: 4.3, innerDiameter: 24.3, slotWidth: 10, wallThickness: 1, keyringHoleWidth: 6, keyringHoleOffset: 6)])
    func sameSolidAsTheScript(cover: KeyCover) throws {
        let built = cover.build()
        #expect(built.issues.isEmpty && built.parts.count == 1)
        let made = try #require(built["key-cover"]), script = try #require(scripted(cover))
        #expect(made.isValid && made.solidCount == 1)

        let a = try #require(made.volume), b = try #require(script.volume)
        #expect(abs(a - b) < 1e-3, "\(a) vs \(b) mm³")
        #expect((made - script)?.volume ?? 0 < 1e-3)
        #expect((script - made)?.volume ?? 0 < 1e-3)
        let ea = try #require(made.boundingBoxOptimal()), eb = try #require(script.boundingBoxOptimal())
        #expect((0..<3).allSatisfy { abs(ea.min[$0] - eb.min[$0]) < 1e-3 && abs(ea.max[$0] - eb.max[$0]) < 1e-3 })
    }

    @Test(arguments: [(KeyCover(innerDiameter: 26), "Head pocket must be smaller than the outer diameter."),
                      (KeyCover(slotWidth: 26), "Slot width must be smaller than the outer diameter."),
                      (KeyCover(wallThickness: 2), "Wall thickness is too large; top and bottom layers would not be intact.")])
    func sameChecks(cover: KeyCover, message: String) {
        #expect(cover.notes == [message])
        #expect(cover.build().parts.isEmpty)
    }

    // the page shows the code above, not a copy that has drifted
    @Test func pageShowsThisCode() throws {
        let page = try String(contentsOf: URL(filePath: "../../docs/FeatureScript.md", relativeTo: URL(filePath: #filePath)), encoding: .utf8)
        let shown = try #require(page.components(separatedBy: "```swift\nimport LetCAD\n\n").last?.components(separatedBy: "```").first)
        let tested = try String(contentsOfFile: #filePath, encoding: .utf8)
        #expect(shown.hasPrefix("struct KeyCover") && tested.contains(shown))
    }
}
