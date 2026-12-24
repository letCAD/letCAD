/// Whole numbers in a model are sizes like any other: `let side = 34` is the Double 34.0, as `let side = 34.0` is, and
/// `35 / 2` is 17.5. Swift takes the type of a bare whole number from this name, where a file sees one other than its own.
///
/// It's a module of its own so that letCAD's own code can keep Swift's rule. A file that wants Swift's
/// usual rule back says `private typealias IntegerLiteralType = Int`, and one number is a count with `let count: Int = 6`.
public typealias IntegerLiteralType = Double

// MARK: - Counting
//
// `for i in 0..<6` and `for i in 0..<count` still count in Int. The Double ones are only used where a range of Doubles
// doesn't fit, as in a loop, and hold the whole numbers in the range: 0, 1 and 2 for 0..<2.5

public func ..< (from: Int, to: Int) -> Range<Int> {
    precondition(from <= to, "Range requires lowerBound <= upperBound")
    return Range(uncheckedBounds: (from, to))
}

public func ... (from: Int, to: Int) -> ClosedRange<Int> {
    precondition(from <= to, "Range requires lowerBound <= upperBound")
    return ClosedRange(uncheckedBounds: (from, to))
}

@_disfavoredOverload public func ..< (from: Double, to: Double) -> Range<Int> {
    Int(from.rounded(.up))..<Int(to.rounded(.up))
}

@_disfavoredOverload public func ... (from: Double, to: Double) -> ClosedRange<Int> {
    Int(from.rounded(.up))...Int(to.rounded(.down))
}

/// What is left after dividing, which Swift has for Int only.
public func % (a: Double, b: Double) -> Double { a.truncatingRemainder(dividingBy: b) }

// MARK: - A count with a size
//
// `i * 5` in a loop, `width / points.count`: the result is a size. Only used where Swift has no meaning for them itself.
// Generic because the same operators written with Int make `(0..<3).map { SIMD2($0 * 5, 0) }` ambiguous

@_disfavoredOverload public func + <N: BinaryInteger>(a: N, b: Double) -> Double { Double(a) + b }
@_disfavoredOverload public func + <N: BinaryInteger>(a: Double, b: N) -> Double { a + Double(b) }
@_disfavoredOverload public func - <N: BinaryInteger>(a: N, b: Double) -> Double { Double(a) - b }
@_disfavoredOverload public func - <N: BinaryInteger>(a: Double, b: N) -> Double { a - Double(b) }
@_disfavoredOverload public func * <N: BinaryInteger>(a: N, b: Double) -> Double { Double(a) * b }
@_disfavoredOverload public func * <N: BinaryInteger>(a: Double, b: N) -> Double { a * Double(b) }
@_disfavoredOverload public func / <N: BinaryInteger>(a: N, b: Double) -> Double { Double(a) / b }
@_disfavoredOverload public func / <N: BinaryInteger>(a: Double, b: N) -> Double { a / Double(b) }
