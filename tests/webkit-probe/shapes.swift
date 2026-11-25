// An existential spelled with any (ExistentialAny) and a Sendable type under complete concurrency
// checking.
public protocol ProbeShape: Sendable {
	func area() -> Int
}

public struct ProbeSquare: ProbeShape {
	public let side: Int

	public init(side: Int) { self.side = side }

	public func area() -> Int { side * side }
}

public func probeTotalArea(_ shapes: [any ProbeShape]) -> Int {
	shapes.reduce(0) { $0 + $1.area() }
}
