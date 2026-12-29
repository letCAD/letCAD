import Foundation
import Kernel
import Testing

// what only programs that use Kernel themselves ask for, such as letCAD Studio
@Suite struct KernelTests {
    @Test func aDocumentReadsBackAsItWasWritten() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("document-\(UUID().uuidString).step")
        defer { try? FileManager.default.removeItem(at: file) }
        let written = try #require(Document.create()), color = Color(red255: 0x80, green255: 0x20, blue255: 0xff)
        let model = written.newShapeLabel(), lid = written.addShape(try #require(Shape.box(origin: .zero, width: 10, height: 20, depth: 3)), makeAssembly: false)
        written.node(at: model)?.setName("Boîte")
        written.node(at: lid)?.setName("lid")
        written.node(at: lid)?.setColor(color.linearRGB)
        written.node(at: written.addComponent(assemblyLabelId: model, shapeLabelId: lid, translation: (5, 0, 0)))?.setName("the lid")
        written.updateAssemblies()
        try written.write(to: file)

        let read = try Document.loadSTEP(from: file), root = try #require(read.rootNodes.first), use = try #require(root.children.first)
        #expect(read.lengthUnit?.name == "mm" && read.rootNodes.count == 1 && root.children.count == 1)
        #expect(root.name == "Boîte" && root.isAssembly && root.referredNode == nil)
        #expect(use.name == "the lid" && use.referredNode?.name == "lid")
        let bounds = try #require(use.shape?.bounds), found = try #require((use.color ?? use.referredNode?.color)?.sRGB)
        #expect(abs(bounds.min.x - 5) < 1e-3 && abs(bounds.max.x - 15) < 1e-3)
        #expect(abs(found.red - color.red) < 1e-3 && abs(found.green - color.green) < 1e-3 && abs(found.blue - color.blue) < 1e-3)
        #expect(throws: ImportError.self) { try Document.loadSTEP(from: file.appendingPathExtension("missing")) }
    }

    @Test func aCylinderGoesAlongItsDirection() throws {
        let bounds = try #require(Shape.cylinder(at: SIMD3(1, 2, 3), direction: SIMD3(2, 0, 0), radius: 4, height: 10)?.bounds)
        #expect(abs(bounds.min.x - 1) < 1e-3 && abs(bounds.max.x - 11) < 1e-3 && abs(bounds.max.z - 7) < 1e-3)
        #expect(Shape.cylinder(at: .zero, direction: .zero, radius: 4, height: 10) == nil)
    }
}
