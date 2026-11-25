// The stdlib macro @DebugDescription, so -disable-sandbox reaches a real macro plugin run.
@DebugDescription
public struct ProbePoint {
	public var x: Int
	public var y: Int

	public init(x: Int, y: Int) {
		self.x = x
		self.y = y
	}

	public var debugDescription: String { "(\(x), \(y))" }
}
