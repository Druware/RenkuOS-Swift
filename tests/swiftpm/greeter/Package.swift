// swift-tools-version: 6.0
// The library package of the local-dep case: app/ depends on it with .package(path:).
import PackageDescription

let package = Package(
    name: "greeter",
    products: [.library(name: "Greeter", targets: ["Greeter"])],
    targets: [.target(name: "Greeter")]
)
