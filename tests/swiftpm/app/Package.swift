// swift-tools-version: 6.0
// The executable package of the local-dep case: it uses the Greeter product of ../greeter.
import PackageDescription

let package = Package(
    name: "app",
    dependencies: [.package(path: "../greeter")],
    targets: [
        .executableTarget(name: "app", dependencies: [.product(name: "Greeter", package: "greeter")]),
    ]
)
