import Foundation
import OCCTSwift

/// A STEP, IGES or STL file used as a solid: a bought board, a motor, a scan to fit around. A relative path is from the
/// folder of the Swift file that names it, so the model finds it wherever it is built.
///
/// ```swift
/// Imported("parts/pcb.step").ghost("board")
/// Imported("parts/pcb.step").rotated(90).offset(z: 4)
/// ```
///
/// It is read once and kept while the model runs. A big STEP or IGES file is also kept on disk in OpenCascade's own
/// format, which loads in a tenth of the time. The instant preview shows its mesh from the last build.
public struct Imported: Solid, Primitive, Sendable {
    public typealias Body = Never
    public let url: URL

    /// The file at `path`, relative to the Swift file that names it.
    public init(_ path: String, relativeTo file: String = #filePath) {
        url = path.hasPrefix("/")
            ? URL(fileURLWithPath: path)
            : URL(fileURLWithPath: file).deletingLastPathComponent().appendingPathComponent(path).standardizedFileURL
    }

    /// The file at `url`.
    public init(url: URL) { self.url = url }

    func render() -> Rendered {
        switch Imported.load(url) {
        case .success(let shape): Rendered(solids: [shape])
        case .failure(let failed): Rendered(issues: [failed.message])
        }
    }

    func sketch() -> Sketched {
        guard case .success(let shape) = Imported.load(url), let b = Imported.box(of: shape, at: url) else {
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
        var boxes: [String: (shape: Shape, box: (min: SIMD3<Double>, max: SIMD3<Double>)?)] = [:]
    }

    // measured once too: the exact box of a detailed file takes longer than the rest of a preview
    private static func box(of shape: Shape, at url: URL) -> (min: SIMD3<Double>, max: SIMD3<Double>)? {
        cache.lock.lock()
        defer { cache.lock.unlock() }
        if let kept = cache.boxes[url.path], kept.shape === shape { return kept.box }
        let box = shape.tightBounds
        cache.boxes[url.path] = (shape, box)
        return box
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
        case "step", "stp": shape = onDisk(url, stamp) { try? Shape.loadSTEP(fromPath: url.path) }
        case "iges", "igs": shape = onDisk(url, stamp) { try? Shape.loadIGES(fromPath: url.path) }
        case "stl": shape = Shape.readSTL(from: url.path)
        default: return .failure(Failed(message: "\(name): only STEP, IGES and STL files can be imported"))
        }
        guard let shape else { return .failure(Failed(message: "\(name) could not be read")) }
        cache.shapes[url.path] = (stamp, shape)
        return .success(shape)
    }

    private static var keptFiles: URL? {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?.appendingPathComponent("letCAD/imported")
    }

    // in the user's caches folder, one file for each imported file; a newer version takes its place. Small ones are quick to read
    static func onDisk(_ url: URL, _ stamp: Date, in folder: URL? = keptFiles, over limit: Int = 1_000_000, _ read: () -> Shape?) -> Shape? {
        let files = FileManager.default
        let size = (try? files.attributesOfItem(atPath: url.path))?[.size] as? Int ?? 0
        guard let folder, size > limit else { return read() }
        // the same for a path every time, unlike Swift's own hash
        let id = url.path.utf8.reduce(UInt64(14_695_981_039_346_656_037)) { ($0 ^ UInt64($1)) &* 1_099_511_628_211 }
        let prefix = "\(url.deletingPathExtension().lastPathComponent)-\(String(id, radix: 16))-"
        let kept = folder.appendingPathComponent("\(prefix)\(size)-\(Int(stamp.timeIntervalSince1970 * 1000)).brep")
        if let shape = try? Shape.loadBREP(fromPath: kept.path), shape.solidCount > 0 { return shape }
        guard let shape = read() else { return nil }
        try? files.createDirectory(at: folder, withIntermediateDirectories: true)
        for old in (try? files.contentsOfDirectory(atPath: folder.path)) ?? [] where old.hasPrefix(prefix) {
            try? files.removeItem(at: folder.appendingPathComponent(old))
        }
        // written aside first, so another build never reads half a file
        let fresh = folder.appendingPathComponent("\(UUID().uuidString).brep")
        if (try? Exporter.writeBREP(shape: shape, to: fresh, withTriangles: false, allowInvalid: true)) != nil {
            try? files.moveItem(at: fresh, to: kept)
        }
        try? files.removeItem(at: fresh)
        return shape
    }

    private static let split = Splits()

    private final class Splits: @unchecked Sendable {
        let lock = NSLock()
        var pieces: [String: (shape: Shape, pieces: [Piece])] = [:]
    }

    /// The separate solids in the file, each with the box around it: the chips on a board, the links of a chain. For a
    /// case made to fit round them, or to show some apart from the others. Empty when the file can't be read.
    ///
    /// ```swift
    /// let chips = Imported("parts/pcb.step").pieces
    /// let tallest = chips.map(\.max.z).max()
    /// Pieces(chips.filter { $0.min.z > 0 }).ghost("top_side")
    /// ```
    public var pieces: [Piece] {
        guard case .success(let shape) = Imported.load(url) else { return [] }
        Imported.split.lock.lock()
        defer { Imported.split.lock.unlock() }
        if let kept = Imported.split.pieces[url.path], kept.shape === shape { return kept.pieces }
        let pieces = shape.subShapes(ofType: .solid).compactMap(Piece.init)
        Imported.split.pieces[url.path] = (shape, pieces)
        return pieces
    }
}

/// One solid of an imported file.
public struct Piece: Solid, Primitive {
    public typealias Body = Never
    let shape: Shape
    /// The corners of the box around it, where the file has it.
    public let min, max: SIMD3<Double>

    init?(_ shape: Shape) {
        guard let b = shape.bounds else { return nil }
        (self.shape, min, max) = (shape, b.min, b.max)
    }

    func render() -> Rendered { Rendered(solids: [shape]) }
    func sketch() -> Sketched { Pieces([self]).sketch() }
}

/// Several of them as one solid, side by side: joining hundreds of chips would take minutes.
public struct Pieces: Solid, Primitive {
    public typealias Body = Never
    let pieces: [Piece]
    /// The pieces, side by side.
    public init(_ pieces: [Piece]) { self.pieces = pieces }

    func render() -> Rendered {
        guard pieces.count > 1 else { return Rendered(solids: pieces.map(\.shape)) }
        guard let all = Shape.compound(pieces.map(\.shape)) else { return Rendered(issues: ["\(pieces.count) imported pieces could not be shown together"]) }
        return Rendered(solids: [all])
    }

    func sketch() -> Sketched {
        guard let first = pieces.first else { return Sketched() }
        let around = pieces.dropFirst().reduce(Extent(min: first.min, max: first.max)) { $0.union(Extent(min: $1.min, max: $1.max)) }
        return Sketched(solids: [.opaque(around)], issues: ["Imported pieces are shown from the last build"])
    }
}
