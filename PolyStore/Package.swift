// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "PolyStore",
    platforms: [
        .iOS(.v17),
        .macOS(.v14)
    ],
    products: [
        .library(name: "PolyCore", targets: ["PolyCore"]),
        .library(name: "PolyObjC", targets: ["PolyObjC"])
    ],
    targets: [
        .target(
            name: "PolyObjC",
            path: "Sources/PolyObjC",
            publicHeadersPath: "include",
            linkerSettings: [
                .linkedLibrary("z"),
                .linkedFramework("Foundation"),
                .linkedFramework("Security"),
                .linkedFramework("UIKit", .when(platforms: [.iOS]))
            ]
        ),
        .target(
            name: "PolyCore",
            dependencies: ["PolyObjC"],
            path: "Sources/PolyCore",
            linkerSettings: [
                .linkedFramework("Foundation"),
                .linkedFramework("Security"),
                .linkedFramework("Network"),
                .linkedFramework("CryptoKit")
            ]
        ),
        .testTarget(
            name: "PolyCoreTests",
            dependencies: ["PolyCore", "PolyObjC"],
            path: "Tests/PolyCoreTests"
        )
    ]
)
