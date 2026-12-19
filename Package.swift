// swift-tools-version:5.9
import PackageDescription

var products: [Product] = [
    .library(name: "OrderMyFinderCore", targets: ["OrderMyFinderCore"]),
    .executable(name: "omf", targets: ["omf"]),
]

var targets: [Target] = [
    // The engine: no dependencies, builds on macOS and Linux.
    .target(name: "OrderMyFinderCore"),
    // The same engine from the command line.
    .executableTarget(name: "omf", dependencies: ["OrderMyFinderCore"]),
    .testTarget(
        name: "OrderMyFinderCoreTests",
        dependencies: ["OrderMyFinderCore"],
        resources: [.copy("Fixtures")]
    ),
]

#if os(macOS)
// The Mac app (SwiftUI). `make app` wraps it into "Order My Finder.app".
products.append(.executable(name: "OrderMyFinderApp", targets: ["OrderMyFinderApp"]))
targets.append(.executableTarget(name: "OrderMyFinderApp", dependencies: ["OrderMyFinderCore"]))
#endif

let package = Package(
    name: "OrderMyFinder",
    platforms: [.macOS(.v13)],
    products: products,
    targets: targets
)
