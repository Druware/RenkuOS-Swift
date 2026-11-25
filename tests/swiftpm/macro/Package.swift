// swift-tools-version: 6.0
// The macro case: a macro target (CompilerPluginSupport) built against the swift-syntax clone that
// run.sh copies next to this package, so nothing is fetched; a library declaring the macro, and an
// executable using it.
import CompilerPluginSupport
import PackageDescription

let package = Package(
    name: "macro",
    dependencies: [.package(path: "../swift-syntax")],
    targets: [
        .macro(
            name: "StringifyMacros",
            dependencies: [
                .product(name: "SwiftSyntaxMacros", package: "swift-syntax"),
                .product(name: "SwiftCompilerPlugin", package: "swift-syntax"),
            ]
        ),
        .target(name: "Stringify", dependencies: ["StringifyMacros"]),
        .executableTarget(name: "client", dependencies: ["Stringify"]),
    ]
)
