import Foundation
import KernelBridge

/// Why a file couldn't be read.
public enum ImportError: Error, LocalizedError {
    case importFailed(String)
    public var errorDescription: String? { switch self { case .importFailed(let what): what } }
}

extension Shape {
    private static func read(_ path: String, _ made: OpaquePointer?) throws -> Shape {
        guard let shape = Shape(made) else { throw ImportError.importFailed("\(path) could not be read") }
        return shape
    }

    public static func loadSTEP(fromPath path: String) throws -> Shape { try read(path, kbReadSTEP(path)) }
    public static func loadIGES(fromPath path: String) throws -> Shape { try read(path, kbReadIGES(path)) }
    /// Open Cascade's own format, which keeps a shape exactly.
    public static func loadBREP(fromPath path: String) throws -> Shape { try read(path, kbReadBREP(path)) }
    /// Triangles, with no exact surfaces under them.
    public static func readSTL(from filePath: String) -> Shape? { Shape(kbReadSTL(filePath)) }
}

public enum Exporter {
    public enum ExportError: Error, LocalizedError {
        case exportFailed(String)
        case invalidShape

        public var errorDescription: String? {
            switch self {
            case .exportFailed(let what): what
            case .invalidShape: "The shape has something wrong with it, so it wasn't written"
            }
        }
    }

    private static func write(_ shape: Shape, to url: URL, allowInvalid: Bool = false, _ written: (String) -> Bool) throws {
        guard allowInvalid || shape.isValid else { throw ExportError.invalidShape }
        guard written(url.path) else { throw ExportError.exportFailed("\(url.path) could not be written") }
    }

    public static func writeSTEP(shape: Shape, to url: URL, name: String? = nil) throws {
        try write(shape, to: url) { kbWriteSTEP(shape.made, $0, name) }
    }
    /// `deflection` is how far the triangles may be from the surface, in mm.
    public static func writeSTL(shape: Shape, to url: URL, deflection: Double = 0.1, ascii: Bool = false) throws {
        try write(shape, to: url) { kbWriteSTL(shape.made, $0, deflection, ascii) }
    }
    /// Open Cascade's own format, which keeps a shape exactly.
    public static func writeBREP(shape: Shape, to url: URL, withTriangles: Bool = true, withNormals: Bool = false, allowInvalid: Bool = false) throws {
        try write(shape, to: url, allowInvalid: allowInvalid) { kbWriteBREP(shape.made, $0, withTriangles, withNormals) }
    }
}
