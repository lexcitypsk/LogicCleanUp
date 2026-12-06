// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "LogicCleanUp",
    platforms: [.macOS(.v13)],
    products: [
        .executable(name: "LogicCleanUp", targets: ["LogicCleanUp"]),
        .executable(name: "lcx", targets: ["lcx"]),
    ],
    targets: [
        .target(name: "LogicCleanUpKit", path: "Sources/LogicCleanUpKit"),
        .executableTarget(name: "LogicCleanUp", dependencies: ["LogicCleanUpKit"], path: "Sources/LogicCleanUp"),
        .executableTarget(name: "lcx", dependencies: ["LogicCleanUpKit"], path: "Sources/lcx"),
    ]
)
