// Module Greeter, file 2 of 2.
func joined(_ parts: [String]) -> String {
	switch parts.count {
	case 0: return "nobody"
	case 1: return parts[0]
	default: return parts.dropLast().joined(separator: ", ") + " and " + parts.last!
	}
}

public enum Planet: String, CustomStringConvertible, CaseIterable {
	case mercury, venus, earth
	public var description: String { rawValue.prefix(1).uppercased() + rawValue.dropFirst() }
}
