// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "OrderMyFinder",
    platforms: [.macOS(.v13)],
    products: [
        .library(name: "OrderMyFinderCore", targets: ["OrderMyFinderCore"]),
        .executable(name: "omf", targets: ["omf"]),
    ],
    targets: [
        .target(name: "OrderMyFinderCore"),
        .executableTarget(name: "omf", dependencies: ["OrderMyFinderCore"]),
        .testTarget(
            name: "OrderMyFinderCoreTests",
            dependencies: ["OrderMyFinderCore"],
            resources: [.copy("Fixtures")]
        ),
    ]
)
