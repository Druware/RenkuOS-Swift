// Module Shapes, built on its own by cases.sh modules: a protocol, conforming types and an
// @inlinable generic, which the importing module specializes from the .swiftmodule.
public protocol Shape {
	var area: Double { get }
}

public struct Square: Shape {
	public let side: Double
	public init(side: Double) { self.side = side }
	public var area: Double { side * side }
}

public struct Rectangle: Shape {
	public let width, height: Double
	public init(width: Double, height: Double) { (self.width, self.height) = (width, height) }
	public var area: Double { width * height }
}

@inlinable public func totalArea<S: Sequence>(_ shapes: S) -> Double where S.Element: Shape {
	shapes.reduce(0) { $0 + $1.area }
}
