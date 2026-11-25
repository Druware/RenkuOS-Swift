// swift-tools-version: 6.0
// The c-target case: a C library target with a public header, used from a Swift executable.
import PackageDescription

let package = Package(
    name: "cmix",
    targets: [
        .target(name: "CRing"),
        .executableTarget(name: "cmix", dependencies: ["CRing"]),
    ]
)
