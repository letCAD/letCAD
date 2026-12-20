import Foundation
import OCCTSwift

// A STEP, IGES or STL file used as a solid: a bought board, a motor, a scan to fit around. A relative path is from the
// folder of the Swift file that names it, so the model finds it wherever it is built.
//
//     Imported("parts/pcb.step").ghost("board")
//     Imported("parts/pcb.step").rotated(90).offset(z: 4)
//
// It is read once and kept while the model runs. The instant preview shows its mesh from the last build.
public struct Imported: Solid, Primitive {
    public typealias Body = Never
    public let url: URL

    public init(_ path: String, relativeTo file: String = #filePath) {
        url = path.hasPrefix("/")
            ? URL(fileURLWithPath: path)
            : URL(fileURLWithPath: file).deletingLastPathComponent().appendingPathComponent(path).standardizedFileURL
    }

    public init(url: URL) { self.url = url }

    func render() -> Rendered {
        switch Imported.load(url) {
        case .success(let shape): Rendered(solids: [shape])
        case .failure(let failed): Rendered(issues: [failed.message])
        }
    }

    func sketch() -> Sketched {
        guard case .success(let shape) = Imported.load(url), let b = shape.tightBounds else {
            return Sketched(issues: ["\(url.lastPathComponent) could not be read"])
        }
        return Sketched(solids: [.opaque(Extent(b))], issues: ["\(url.lastPathComponent) is shown from the last build"])
    }

    struct Failed: Error { let message: String }

    // read once per file and change, however often the model is rebuilt while sliding
    private static let cache = Cache()

    private final class Cache: @unchecked Sendable {
        let lock = NSLock()
        var shapes: [String: (stamp: Date, shape: Shape)] = [:]
    }

    static func load(_ url: URL) -> Result<Shape, Failed> {
        let name = url.lastPathComponent
        guard let stamp = (try? FileManager.default.attributesOfItem(atPath: url.path))?[.modificationDate] as? Date else {
            return .failure(Failed(message: "\(name) was not found at \(url.path)"))
        }
        cache.lock.lock()
        defer { cache.lock.unlock() }
        if let kept = cache.shapes[url.path], kept.stamp == stamp { return .success(kept.shape) }
        let shape: Shape?
        switch url.pathExtension.lowercased() {
        case "step", "stp": shape = try? Shape.loadSTEP(fromPath: url.path)
        case "iges", "igs": shape = try? Shape.loadIGES(fromPath: url.path)
        case "stl": shape = Shape.readSTL(from: url.path)
        default: return .failure(Failed(message: "\(name): only STEP, IGES and STL files can be imported"))
        }
        guard let shape else { return .failure(Failed(message: "\(name) could not be read")) }
        cache.shapes[url.path] = (stamp, shape)
        return .success(shape)
    }
}
