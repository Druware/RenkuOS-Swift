// A public generic type, used from the app package.
public struct Greeter<Name: CustomStringConvertible> {
    public let names: [Name]
    public init(_ names: [Name]) { self.names = names }
    public func greeting() -> String {
        let parts = names.map(\.description)
        guard parts.count > 1 else { return "Hello, \(parts.first ?? "nobody")!" }
        return "Hello, \(parts.dropLast().joined(separator: ", ")) and \(parts.last!)!"
    }
}
