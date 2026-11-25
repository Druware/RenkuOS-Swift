// Module Greeter, file 1 of 2: a public generic type that uses Names.swift's internal helper.
public struct Greeter<Name: CustomStringConvertible> {
	public let names: [Name]
	public init(_ names: [Name]) { self.names = names }
	public func greeting() -> String { "Hello, \(joined(names.map(\.description)))!" }
}
