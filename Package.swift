// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Scratchpad",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(name: "ScratchpadCore", targets: ["ScratchpadCore"]),
        .executable(name: "Scratchpad", targets: ["Scratchpad"])
    ],
    targets: [
        .target(
            name: "ScratchpadCore",
            path: "Sources/ScratchpadCore"
        ),
        .executableTarget(
            name: "Scratchpad",
            dependencies: ["ScratchpadCore"],
            path: "Sources/Scratchpad"
        ),
        .testTarget(
            name: "ScratchpadTests",
            dependencies: ["ScratchpadCore"],
            path: "Tests/ScratchpadTests"
        )
    ]
)
